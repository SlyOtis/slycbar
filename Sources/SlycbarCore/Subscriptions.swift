import Foundation
import Kit

public enum Subscriptions {
	static let usage = "usage: slycbar subscriptions [--json]; lists every agent this Mac is logged in to, with the account, the plan and the limits where a local source gives them"

	struct Limit {
		let label: String
		let pct: Double?
		let reset: Double?

		var json: Json { ["label": label, "pct": pct.map { NSNumber(value: $0) } ?? NSNull(), "reset": reset.map { NSNumber(value: $0) } ?? NSNull()] }
	}

	struct Found {
		let agent: String
		var account = ""
		var plan = ""
		var limits: [Limit] = []
		var path = ""
		var note = ""

		var json: Json { ["agent": agent, "account": account, "plan": plan, "limits": limits.map(\.json), "path": path, "note": note] }
	}

	public static func run(_ args: [String]) -> Int32 {
		guard args.allSatisfy({ $0 == "--json" }) else { return Base.fail(usage, 2) }
		let found = all()
		if args.contains("--json") || isatty(1) == 0 {
			Base.say(Base.text(found.map(\.json), pretty: true))
			return 0
		}
		for one in found {
			let limits = one.limits.map { "\($0.label) " + ($0.pct.map { "\(Int($0.rounded()))%" } ?? "?") }.joined(separator: "  ")
			Base.say([one.agent, one.account, one.plan, limits.isEmpty ? one.note : limits].filter { !$0.isEmpty }.joined(separator: "  "))
		}
		return 0
	}

	static func all(home: String = Base.home) -> [Found] {
		[claude(), codex(home), gemini(home), antigravity(home), cursor(home), copilot(home), opencode(home), pi(home), continued(home), cline(home), ollama(home)].flatMap { $0 }
	}

	static func claude() -> [Found] {
		guard let store = Index.open() else { return [] }
		let usage = Accounts.usages(store)
		return store.rows("SELECT email, plan, subscription FROM accounts ORDER BY email").map { row in
			let email = row.text(0)
			let held = usage[email] as? Json ?? [:]
			func limit(_ key: String, _ label: String) -> Limit? {
				guard let slot = held[key] as? Json else { return nil }
				return Limit(label: label, pct: (slot["pct"] as? NSNumber)?.doubleValue, reset: (slot["reset"] as? NSNumber)?.doubleValue)
			}
			let plan = [row.text(1), row.text(2)].first { !$0.isEmpty } ?? ""
			return Found(agent: "Claude", account: email, plan: plan, limits: [limit("five", "5h"), limit("seven", "7d"), limit("fable", "fable")].compactMap { $0 }, path: "keychain " + Base.main)
		}
	}

	static func claims(_ token: String) -> Json {
		let parts = token.split(separator: ".")
		guard parts.count > 1 else { return [:] }
		var body = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
		body += String(repeating: "=", count: (4 - body.count % 4) % 4)
		return Data(base64Encoded: body).flatMap { try? JSONSerialization.jsonObject(with: $0) as? Json } ?? [:]
	}

	static func newest(_ dir: String, _ suffix: String) -> String? {
		let fm = FileManager.default
		guard let walk = fm.enumerator(atPath: dir) else { return nil }
		var best: (String, Date)?
		while let name = walk.nextObject() as? String {
			guard name.hasSuffix(suffix), let at = (try? fm.attributesOfItem(atPath: dir + "/" + name))?[.modificationDate] as? Date else { continue }
			if best.map({ at > $0.1 }) ?? true { best = (dir + "/" + name, at) }
		}
		return best?.0
	}

	static func codex(_ home: String) -> [Found] {
		let path = home + "/.codex/auth.json"
		let auth = Base.json(path)
		guard let tokens = auth["tokens"] as? Json else {
			return auth["OPENAI_API_KEY"] is String ? [Found(agent: "Codex", plan: "api key", path: path, note: "billed by usage")] : []
		}
		let said = claims(tokens["id_token"] as? String ?? "")
		let openai = said["https://api.openai.com/auth"] as? Json ?? [:]
		var found = Found(agent: "Codex", account: said["email"] as? String ?? "", plan: openai["chatgpt_plan_type"] as? String ?? "", path: path)
		if let log = newest(home + "/.codex/sessions", ".jsonl") {
			let lines = Base.read(log).split(separator: "\n").reversed()
			if let line = lines.first(where: { $0.contains("\"rate_limits\"") }), let entry = Base.parse(String(line)) {
				let payload = entry["payload"] as? Json ?? entry
				let rates = (payload["rate_limits"] as? Json) ?? ((payload["info"] as? Json)?["rate_limits"] as? Json) ?? [:]
				let at = (try? FileManager.default.attributesOfItem(atPath: log))?[.modificationDate] as? Date ?? Date()
				for (key, label) in [("primary", "5h"), ("secondary", "7d")] {
					guard let slot = rates[key] as? Json else { continue }
					let reset = (slot["resets_at"] as? NSNumber)?.doubleValue ?? ((slot["resets_in_seconds"] as? NSNumber).map { at.timeIntervalSince1970 + $0.doubleValue })
					let minutes = (slot["window_minutes"] as? NSNumber)?.intValue
					found.limits.append(Limit(label: minutes.map { $0 >= 1440 ? "\($0 / 1440)d" : "\($0 / 60)h" } ?? label, pct: (slot["used_percent"] as? NSNumber)?.doubleValue, reset: reset))
				}
			}
		}
		if found.limits.isEmpty { found.note = "limits show after the next codex session" }
		return [found]
	}

	static func gemini(_ home: String) -> [Found] {
		let dir = home + "/.gemini"
		guard FileManager.default.fileExists(atPath: dir + "/oauth_creds.json") || FileManager.default.fileExists(atPath: dir + "/google_accounts.json") else { return [] }
		let account = Base.json(dir + "/google_accounts.json")["active"] as? String ?? ""
		let picked = ((Base.json(dir + "/settings.json")["security"] as? Json)?["auth"] as? Json)?["selectedType"] as? String ?? ""
		return [Found(agent: "Gemini CLI", account: account, plan: picked, path: dir, note: "no local limit source")]
	}

	static func antigravity(_ home: String) -> [Found] {
		let fm = FileManager.default
		let app = ["/Applications/Antigravity.app", home + "/Applications/Antigravity.app"].first(where: fm.fileExists)
		let state = home + "/Library/Application Support/Antigravity/User/globalStorage/state.vscdb"
		guard app != nil || fm.fileExists(atPath: state) else { return [] }
		return [Found(agent: "Antigravity", account: vscdb(state, "%email%").first ?? "", path: app ?? state, note: "no local limit source")]
	}

	static func vscdb(_ path: String, _ like: String) -> [String] {
		guard FileManager.default.fileExists(atPath: path) else { return [] }
		let out = Base.run("/usr/bin/sqlite3", ["-readonly", path, "SELECT value FROM ItemTable WHERE key LIKE '\(like)' AND key NOT LIKE '%token%' AND length(value) < 200"]).out
		return out.split(separator: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) }.filter { $0.contains("@") || !$0.isEmpty }
	}

	static func cursor(_ home: String) -> [Found] {
		let state = home + "/Library/Application Support/Cursor/User/globalStorage/state.vscdb"
		let email = vscdb(state, "cursorAuth/cachedEmail").first ?? ""
		guard !email.isEmpty else { return [] }
		return [Found(agent: "Cursor", account: email, plan: vscdb(state, "cursorAuth/stripeMembershipType").first ?? "", path: state, note: "no local limit source")]
	}

	static func copilot(_ home: String) -> [Found] {
		for name in ["apps.json", "hosts.json"] {
			let path = home + "/.config/github-copilot/" + name
			let held = Base.json(path)
			guard let entry = held.values.compactMap({ $0 as? Json }).first(where: { $0["oauth_token"] != nil }) else { continue }
			return [Found(agent: "GitHub Copilot", account: entry["user"] as? String ?? "", path: path, note: "no local limit source")]
		}
		return []
	}

	static func providers(_ agent: String, _ path: String) -> [Found] {
		let held = Base.json(path)
		guard !held.isEmpty else { return [] }
		return [Found(agent: agent, plan: held.keys.sorted().joined(separator: ", "), path: path, note: "providers signed in")]
	}

	static func opencode(_ home: String) -> [Found] {
		providers("opencode", home + "/.local/share/opencode/auth.json")
	}

	static func pi(_ home: String) -> [Found] {
		providers("pi", home + "/.pi/agent/auth.json")
	}

	static func continued(_ home: String) -> [Found] {
		let path = home + "/.continue/config.json"
		let models = Base.json(path)["models"] as? [Json] ?? []
		let keyed = Set(models.filter { ($0["apiKey"] as? String)?.isEmpty == false }.compactMap { $0["provider"] as? String })
		guard !keyed.isEmpty else { return [] }
		return [Found(agent: "Continue", plan: keyed.sorted().joined(separator: ", "), path: path, note: "api keys, billed by usage")]
	}

	static func cline(_ home: String) -> [Found] {
		let path = home + "/.cline/data/secrets.json"
		let keyed = Base.json(path).filter { ($0.value as? String)?.isEmpty == false }.keys
		guard !keyed.isEmpty else { return [] }
		return [Found(agent: "Cline", plan: keyed.sorted().joined(separator: ", "), path: path, note: "api keys, billed by usage")]
	}

	static func ollama(_ home: String) -> [Found] {
		guard FileManager.default.fileExists(atPath: home + "/.ollama/models") else { return [] }
		return [Found(agent: "Ollama", plan: "local", path: home + "/.ollama", note: "local models, no limit")]
	}
}

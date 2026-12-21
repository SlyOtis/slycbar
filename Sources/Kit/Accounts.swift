import Foundation
import Store

public enum Accounts {
	public static func secret(_ service: String, _ account: String? = nil) -> String? {
		let found = Base.run("/usr/bin/security", ["find-generic-password", "-s", service] + (account.map { ["-a", $0] } ?? []) + ["-w"])
		return found.code == 0 ? found.out.trimmingCharacters(in: .newlines) : nil
	}

	@discardableResult
	public static func keep(_ service: String, _ account: String, _ value: String) -> Bool {
		let hex = Data(value.utf8).map { String(format: "%02x", $0) }.joined()
		for _ in 0..<3 {
			Base.run("/usr/bin/security", ["-i"], input: "add-generic-password -U -a \"\(account)\" -s \"\(service)\" -X \(hex)\n")
			if secret(service, account) == value {
				return true
			}
		}
		return false
	}

	static func held(_ email: String) -> Bool {
		guard let away = Index.open()?.rows("SELECT CAST(EXTRACT(EPOCH FROM at) AS bigint) FROM account_switches WHERE id > (SELECT max(id) FROM account_switches WHERE email = ?) ORDER BY id LIMIT 1", [email]).first?.int(0) else { return false }
		let format = DateFormatter()
		format.locale = Locale(identifier: "en_US_POSIX")
		format.dateFormat = "EEE MMM d HH:mm:ss yyyy"
		return Base.run("/bin/ps", ["-axo", "lstart=,comm="]).out.split(separator: "\n").contains { line in
			let words = line.split(separator: " ")
			guard words.count > 5, words.last == "claude", let start = format.date(from: words.prefix(5).joined(separator: " ")) else { return false }
			return Int(start.timeIntervalSince1970) < away
		}
	}

	static func owner() -> String {
		for line in Base.run("/usr/bin/security", ["find-generic-password", "-s", Base.main]).out.split(separator: "\n") {
			let text = line.trimmingCharacters(in: .whitespaces)
			if text.hasPrefix("\"acct\"<blob>=\""), text.hasSuffix("\"") {
				return String(text.dropFirst(14).dropLast())
			}
		}
		return ""
	}

	public static func active() -> String {
		(Base.json(Base.config)["oauthAccount"] as? Json)?["emailAddress"] as? String ?? ""
	}

	public static func name(_ email: String) -> String {
		Index.open()?.rows("SELECT name FROM accounts WHERE email = ?", [email]).first?.text(0) ?? email
	}

	static func mark(_ email: String) {
		Index.open()?.exec("UPDATE accounts SET active = (email = ?1) WHERE active <> (email = ?1)", [email])
	}

	static func remember(_ email: String, _ oauth: Json, _ account: Json) {
		keep(Base.store, email, Base.text(["claudeAiOauth": oauth, "oauthAccount": account]))
		Index.open()?.exec("INSERT INTO accounts (email, name, org, plan) VALUES (?, ?, ?, ?) ON CONFLICT (email) DO UPDATE SET name = excluded.name, org = excluded.org, plan = excluded.plan",
			[email, account["displayName"] as? String ?? account["fullName"] as? String ?? email, account["organizationName"] as? String ?? "", account["planDisplayName"] as? String ?? ""])
	}

	static func switched(_ email: String) {
		guard !email.isEmpty, let store = Index.open() else { return }
		if store.rows("SELECT email FROM account_switches ORDER BY id DESC LIMIT 1").first?.text(0) != email {
			store.exec("INSERT INTO account_switches (email, at) VALUES (?, ?)", [email, Tasks.stamp()])
		}
	}

	static func ask(_ path: String, _ token: String) -> (code: Int, text: String) {
		Base.get(Base.api + "/" + path, headers: ["Authorization": "Bearer " + token, "anthropic-beta": "oauth-2025-04-20"])
	}

	static func profile(_ token: String) -> Json? {
		let reply = ask("profile", token)
		guard reply.code == 200, let all = Base.parse(reply.text) else { return nil }
		let account = all["account"] as? Json ?? [:]
		let org = all["organization"] as? Json ?? [:]
		return ["accountUuid": account["uuid"] ?? NSNull(), "emailAddress": account["email"] ?? NSNull(), "displayName": account["display_name"] ?? NSNull(),
			"fullName": account["full_name"] ?? NSNull(), "organizationUuid": org["uuid"] ?? NSNull(), "organizationName": org["name"] ?? NSNull(),
			"planDisplayName": org["plan_display_name"] ?? NSNull()]
	}

	static func save() -> String {
		guard let oauth = secret(Base.main).flatMap(Base.parse)?["claudeAiOauth"] as? Json else { return "" }
		var email = active()
		var fresh = ""
		let known = (secret(Base.store, email).flatMap(Base.parse)?["claudeAiOauth"] as? Json)?["refreshToken"] as? String ?? ""
		if email.isEmpty || known != oauth["refreshToken"] as? String {
			var account = profile(oauth["accessToken"] as? String ?? "")
			if account == nil {
				guard !known.isEmpty, let stored = Base.json(Base.config)["oauthAccount"] as? Json else { return "" }
				account = stored
			}
			if account?["emailAddress"] as? String == email, let stored = Base.json(Base.config)["oauthAccount"] as? Json {
				account = stored
			}
			guard let account, let found = account["emailAddress"] as? String else { return "" }
			email = found
			remember(email, oauth, account)
			fresh = email
		}
		switched(email)
		mark(email)
		return fresh
	}

	public static let usageColumns = "email, five_pct, five_reset, seven_pct, seven_reset, fable_pct, fable_reset, credits_pct, credits_used, credits_limit, credits_currency, credits_places, polled_at, due, retry, wait, error"

	public static func usages(_ store: Store) -> Json {
		var all: Json = [:]
		for found in store.rows("SELECT \(usageColumns) FROM account_usage") {
			func number(_ at: Int) -> Any {
				(found[at] as? Int64).map { NSNumber(value: $0) } ?? (found[at] as? Double).map { NSNumber(value: $0) } ?? NSNull()
			}
			func slot(_ at: Int) -> Any {
				found.has(at) || found.has(at + 1) ? ["pct": number(at), "reset": number(at + 1)] as Json : NSNull()
			}
			var row: Json = [:]
			if found.has(12) {
				row = ["five": slot(1), "seven": slot(3), "fable": slot(5), "at": number(12), "error": found.has(16) ? found.text(16) : NSNull(), "retry": number(14), "wait": number(15), "due": number(13),
					"credits": found.has(10) ? ["pct": number(7), "used": number(8), "limit": number(9), "currency": found.text(10), "places": number(11)] as Json : NSNull()]
			} else {
				for (key, at) in [("due", 13), ("retry", 14), ("wait", 15)] where found.has(at) { row[key] = number(at) }
				if found.has(16) { row["error"] = found.text(16) }
			}
			all[found.text(0)] = row
		}
		return all
	}

	public static func values(_ email: String, _ row: Json) -> [Any?] {
		func slot(_ key: String) -> [Any?] {
			let one = row[key] as? Json
			return [(one?["pct"] as? NSNumber)?.doubleValue, (one?["reset"] as? NSNumber)?.int64Value]
		}
		let credits = row["credits"] as? Json
		return [email] + slot("five") + slot("seven") + slot("fable") + [(credits?["pct"] as? NSNumber)?.doubleValue, (credits?["used"] as? NSNumber)?.doubleValue, (credits?["limit"] as? NSNumber)?.doubleValue,
			credits?["currency"] as? String, (credits?["places"] as? NSNumber)?.int64Value, (row["at"] as? NSNumber)?.int64Value, (row["due"] as? NSNumber)?.int64Value, (row["retry"] as? NSNumber)?.int64Value,
			(row["wait"] as? NSNumber)?.int64Value, row["error"] as? String]
	}

	static func usage(_ email: String, _ change: (inout Json) -> Void) {
		guard let store = Index.open() else { return }
		var row = usages(store)[email] as? Json ?? [:]
		change(&row)
		store.exec("INSERT INTO account_usage (\(usageColumns)) VALUES (" + usageColumns.components(separatedBy: ", ").map { _ in "?" }.joined(separator: ", ") + ") ON CONFLICT (email) DO UPDATE SET " + usageColumns.components(separatedBy: ", ").dropFirst().map { "\($0) = excluded.\($0)" }.joined(separator: ", "), values(email, row))
	}

	static func token(_ email: String) -> String? {
		guard let text = secret(Base.store, email), var stored = Base.parse(text), var oauth = stored["claudeAiOauth"] as? Json else { return nil }
		let now = Base.now
		let exp = oauth["expiresAt"] as? Double ?? 0
		let access = oauth["accessToken"] as? String
		if exp > (now + 1800) * 1000 {
			usage(email) { $0["due"] = Int(exp / 1000 - 1800) }
			return access
		}
		let row = Index.open().flatMap { usages($0)[email] as? Json } ?? [:]
		if (row["retry"] as? Double ?? 0) > now {
			return exp > now * 1000 ? access : nil
		}
		if held(email) {
			usage(email) { $0["error"] = "held by a running Claude Code session" }
			return exp > now * 1000 ? access : nil
		}
		let body = Base.text(["grant_type": "refresh_token", "refresh_token": oauth["refreshToken"] ?? "", "client_id": Base.client, "scope": (oauth["scopes"] as? [String] ?? []).joined(separator: " ")])
		let reply = Base.get(Base.token, headers: ["Content-Type": "application/json"], body: Data(body.utf8))
		guard reply.code == 200, let fresh = Base.parse(reply.text), let next = fresh["access_token"] as? String else {
			usage(email) {
				let wait = min(($0["wait"] as? Double ?? 150) * 2, 3600)
				$0["wait"] = Int(wait)
				$0["retry"] = Int(now + wait)
				$0["error"] = (reply.code == 400 || reply.code == 401 ? "login" : "token") + " · http \(reply.code) · " + String(reply.text.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(300))
			}
			return exp > now * 1000 ? access : nil
		}
		oauth["accessToken"] = next
		oauth["refreshToken"] = fresh["refresh_token"] ?? oauth["refreshToken"] ?? NSNull()
		let expires = (now.rounded(.down) + (fresh["expires_in"] as? Double ?? 0)) * 1000
		oauth["expiresAt"] = Int(expires)
		if let scope = fresh["scope"] as? String {
			oauth["scopes"] = scope.split(separator: " ").map(String.init)
		}
		if let lasts = fresh["refresh_token_expires_in"] as? Double {
			oauth["refreshTokenExpiresAt"] = Int((now.rounded(.down) + lasts) * 1000)
		}
		stored["claudeAiOauth"] = oauth
		guard keep(Base.store, email, Base.text(stored)) else {
			usage(email) { $0["error"] = "keychain · the renewed login could not be written" }
			return next
		}
		usage(email) {
			$0["retry"] = nil
			$0["wait"] = nil
			$0["due"] = Int(expires / 1000 - 1800)
		}
		return next
	}

	static func stamp(_ value: Any?) -> Any {
		guard var text = value as? String else { return NSNull() }
		if let dot = text.firstIndex(of: "."), let zone = text[dot...].firstIndex(where: { $0 == "+" || $0 == "Z" || $0 == "-" }) {
			text.removeSubrange(dot..<zone)
		}
		let format = ISO8601DateFormatter()
		return format.date(from: text).map { Int($0.timeIntervalSince1970) as Any } ?? NSNull()
	}

	static func slot(_ value: Any?, _ key: String) -> Any {
		guard let all = value as? Json else { return NSNull() }
		return ["pct": all[key] ?? NSNull(), "reset": stamp(all["resets_at"])] as Json
	}

	static func poll(_ email: String) {
		let token = email == active() ? (secret(Base.main).flatMap(Base.parse)?["claudeAiOauth"] as? Json)?["accessToken"] as? String : Accounts.token(email)
		guard let token, !token.isEmpty else {
			usage(email) { $0["error"] = $0["error"] as? String ?? "token" }
			return
		}
		let reply = ask("usage", token)
		guard reply.code == 200, let all = Base.parse(reply.text) else {
			usage(email) { $0["error"] = "http \(reply.code)" }
			return
		}
		if let org = Base.parse(ask("profile", token).text)?["organization"] as? Json {
			Index.open()?.exec("UPDATE accounts SET subscription = ?, subscribed_at = ? WHERE email = ?", [org["subscription_status"] as? String ?? "", org["subscription_created_at"] as? String ?? "", email])
		}
		let scoped = (all["limits"] as? [Json] ?? []).first { ((($0["scope"] as? Json)?["model"] as? Json)?["display_name"] as? String) == "Fable" }
		var credits: Any = NSNull()
		if let extra = all["extra_usage"] as? Json, extra["is_enabled"] as? Bool == true {
			credits = ["pct": extra["utilization"] ?? NSNull(), "used": extra["used_credits"] ?? NSNull(), "limit": extra["monthly_limit"] ?? NSNull(),
				"currency": extra["currency"] as? String ?? "USD", "places": extra["decimal_places"] ?? 2] as Json
		}
		usage(email) {
			$0 = ["five": slot(all["five_hour"], "utilization"), "seven": slot(all["seven_day"], "utilization"), "fable": slot(scoped, "percent"),
				"credits": credits, "at": Int(Base.now), "error": NSNull(), "retry": $0["retry"] ?? NSNull(), "wait": $0["wait"] ?? NSNull(), "due": $0["due"] ?? NSNull()]
		}
	}

	public static func sync() {
		guard Base.lock("lock", wait: false, stale: 60) else { return }
		let email = save()
		if !email.isEmpty {
			poll(email)
		}
		Base.unlock("lock")
	}

	public static func refresh(_ only: String) -> Int32 {
		_ = Base.lock("lock", wait: true, stale: 60)
		defer { Base.unlock("lock") }
		_ = save()
		for email in only.isEmpty ? (Index.open()?.rows("SELECT email FROM accounts ORDER BY email").map { $0.text(0) } ?? []) : [only] {
			poll(email)
		}
		return 0
	}

	public static func use(_ email: String) -> Int32 {
		_ = Base.lock("lock", wait: true, stale: 60)
		defer { Base.unlock("lock") }
		guard let stored = secret(Base.store, email).flatMap(Base.parse) else { return Base.fail("no stored login for \(email)") }
		if email == active() {
			return 0
		}
		_ = save()
		var main = secret(Base.main).flatMap(Base.parse) ?? [:]
		main["claudeAiOauth"] = stored["claudeAiOauth"] ?? NSNull()
		let user = owner()
		keep(Base.main, user.isEmpty ? NSUserName() : user, Base.text(main))
		Base.edit(Base.config) { $0["oauthAccount"] = stored["oauthAccount"] ?? NSNull() }
		switched(email)
		mark(email)
		poll(email)
		return 0
	}

	static func items() -> Set<String> {
		var found: Set<String> = []
		for line in Base.run("/usr/bin/security", ["dump-keychain"]).out.split(separator: "\n") {
			let text = line.trimmingCharacters(in: .whitespaces)
			if text.hasPrefix("\"svce\"<blob>=\"Claude Code-credentials-"), text.hasSuffix("\"") {
				found.insert(String(text.dropFirst(14).dropLast()))
			}
		}
		return found
	}

	public static func login() -> Int32 {
		let dir = Base.tray + "/login"
		try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		let before = items()
		let main = secret(Base.main)
		var env = Base.tools()
		env["CLAUDE_CONFIG_DIR"] = dir
		let task = Process()
		task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
		task.arguments = ["claude", "auth", "login", "--claudeai"]
		task.environment = env
		try? task.run()
		task.waitUntilExit()
		let item = items().subtracting(before).sorted().first
		var stored: Json?
		if FileManager.default.fileExists(atPath: dir + "/.credentials.json") {
			stored = Base.json(dir + "/.credentials.json")
		} else if let item {
			stored = secret(item).flatMap(Base.parse)
		} else if let now = secret(Base.main), Base.text(Base.parse(now)?["claudeAiOauth"] ?? NSNull()) != Base.text(main.flatMap(Base.parse)?["claudeAiOauth"] ?? NSNull()) {
			stored = Base.parse(now)
			if let main {
				keep(Base.main, owner(), main)
			}
		}
		guard let oauth = stored?["claudeAiOauth"] as? Json else { return Base.fail("the login wrote no credentials slycbar can find") }
		var account = Base.json(dir + "/.claude.json")["oauthAccount"] as? Json
		if account == nil {
			account = profile(oauth["accessToken"] as? String ?? "")
		}
		guard let account, let email = account["emailAddress"] as? String else { return Base.fail("profile lookup failed") }
		_ = Base.lock("lock", wait: true, stale: 60)
		defer { Base.unlock("lock") }
		remember(email, oauth, account)
		if let item {
			Base.run("/usr/bin/security", ["delete-generic-password", "-s", item])
		}
		Base.write(dir + "/.claude.json", "{}")
		try? FileManager.default.removeItem(atPath: dir + "/.credentials.json")
		poll(email)
		Base.say("added \(email)")
		return 0
	}

	public static func forget(_ email: String) -> Int32 {
		_ = Base.lock("lock", wait: true, stale: 60)
		defer { Base.unlock("lock") }
		if email == active() {
			return Base.fail("switch away from \(email) before forgetting it")
		}
		Base.run("/usr/bin/security", ["delete-generic-password", "-s", Base.store, "-a", email])
		Index.open()?.exec("DELETE FROM accounts WHERE email = ?", [email])
		return 0
	}
}

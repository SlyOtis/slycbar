import Foundation
import Space

enum State {
	static func feed(_ name: String) -> (body: String, at: Double) {
		guard let found = Index.open()?.rows("SELECT body, at FROM feeds WHERE name = ?", [name]).first else { return ("", 0) }
		return (found.text(0), ISO8601DateFormatter().date(from: found.text(1))?.timeIntervalSince1970 ?? 0)
	}

	static func put(_ name: String, _ body: String?) {
		guard let store = Index.open() else { return }
		if let body {
			store.exec("INSERT INTO feeds (name, body, at) VALUES (?, ?, ?) ON CONFLICT (name) DO UPDATE SET body = excluded.body, at = excluded.at", [name, body, ISO8601DateFormatter().string(from: Date())])
		} else {
			store.exec("DELETE FROM feeds WHERE name = ?", [name])
		}
	}

	static func rows(_ text: String) -> [[String]] {
		text.split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
	}

	static func row(_ f: [String]) -> Json {
		func at(_ i: Int) -> Any { i < f.count ? f[i] as Any : NSNull() }
		var all: Json = [:]
		all["kind"] = at(1)
		all["kb"] = f.count > 2 ? Double(f[2]) ?? 0 : 0
		all["action"] = at(3)
		all["target"] = at(4)
		all["why"] = at(5)
		all["group"] = f.count > 6 ? at(6) : at(1)
		all["cpu"] = f.count > 7 ? Double(f[7]).map { $0 as Any } ?? NSNull() : NSNull()
		return all
	}

	static func state() -> Int32 {
		Accounts.sync()
		let fm = FileManager.default
		let manifests = ((try? fm.contentsOfDirectory(atPath: Base.sessions)) ?? []).filter { $0.hasSuffix(".json") }.sorted()
		let pids = manifests.map { String($0.dropLast(5)) }
		var live: [String: Json] = [:]
		if !pids.isEmpty {
			var env = Base.tools()
			env["LC_ALL"] = "C"
			for line in Base.run("/bin/ps", ["-o", "pid=,pcpu=,rss=,comm=", "-p", pids.joined(separator: ",")], env: env).out.split(separator: "\n") {
				let f = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
				guard f.count > 3, let last = f.last, last == "claude" || last.hasSuffix("/claude") else { continue }
				live[f[0]] = ["cpu": (Double(f[1]) ?? 0).rounded(), "kb": Double(f[2]) ?? 0]
			}
		}
		let store = Index.open()
		var bar: Any = NSNull()
		var barAt = 0.0
		if let found = store?.rows("SELECT dir, model, cost, duration_ms, context_pct, five_pct, five_reset, seven_pct, seven_reset, input_at FROM statusline_sessions WHERE input_at IS NOT NULL ORDER BY input_at DESC LIMIT 1").first {
			func number(_ at: Int) -> Any {
				(found[at] as? Int64).map { NSNumber(value: $0) } ?? (found[at] as? Double).map { NSNumber(value: $0) } ?? NSNull()
			}
			func limit(_ at: Int) -> Any {
				found.has(at) || found.has(at + 1) ? ["used_percentage": number(at), "resets_at": number(at + 1)] as Json : NSNull()
			}
			bar = ["dir": found.has(0) ? found.text(0) : NSNull(), "model": found.has(1) ? found.text(1) : NSNull(), "cost": number(2), "ms": number(3), "ctx": number(4), "five": limit(5), "seven": limit(7)] as Json
			barAt = found.real(9)
		}
		let active = Accounts.active()
		let known = store?.rows("SELECT email, name, org, plan, subscription, subscribed_at FROM accounts ORDER BY email") ?? []
		let usage = store.map { Accounts.usages($0) } ?? [:]
		let accounts: [Json] = known.map { found in
			let email = found.text(0)
			var all: Json = ["name": found.text(1), "org": found.text(2), "plan": found.text(3), "subscription": found.text(4), "subscribed": found.text(5)]
			all["email"] = email
			all["active"] = email == active
			for (key, value) in usage[email] as? Json ?? [:] {
				all[key] = value
			}
			if email == active, let from = bar as? Json, let five = from["five"] as? Json, barAt > (all["at"] as? Double ?? 0) {
				let seven = from["seven"] as? Json ?? [:]
				all["five"] = ["pct": five["used_percentage"] ?? NSNull(), "reset": five["resets_at"] ?? NSNull()] as Json
				all["seven"] = ["pct": seven["used_percentage"] ?? NSNull(), "reset": seven["resets_at"] ?? NSNull()] as Json
				all["at"] = Int(barAt)
			}
			return all
		}
		var sessions: [Json] = []
		for name in manifests {
			let all = Base.json(Base.sessions + "/" + name)
			guard let pid = all["pid"] as? Int, let seen = live[String(pid)] else { continue }
			let since = (all["statusUpdatedAt"] as? Double ?? all["startedAt"] as? Double ?? 0) / 1000
			var entry: Json = ["pid": pid, "name": all["name"] ?? NSNull(), "dir": all["cwd"] ?? NSNull(), "status": all["status"] ?? NSNull(), "since": Int(since)]
			for (key, value) in seen {
				entry[key] = value
			}
			sessions.append(entry)
		}
		let res = rows(feed("resources").body)
		let checks: [Json] = res.filter { $0.first == "check" && $0.count > 4 }.map {
			["name": $0[1], "value": Double($0[2]) ?? 0, "limit": Double($0[3]) ?? 0, "over": $0[4] == "over"]
		}
		let agents = res.first { $0.first == "agents" && $0.count > 1 }.flatMap { Double($0[1]) } ?? 0
		let pid = Int(feed("space.pid").body) ?? 0
		let all: Json = ["accounts": accounts, "active": active, "bar": bar, "sessions": sessions,
			"resources": ["at": Int(feed("resources").at), "check": checks, "agents": agents, "rows": res.filter { $0.first == "row" }.map(row)] as Json,
			"space": ["at": Int(feed("space").at), "scanning": Base.alive(pid), "asking": Base.alive(Int(feed("doctor.pid").body) ?? 0),
				"rows": (rows(feed("space").body) + rows(feed("doctor").body)).map(row)] as Json]
		Base.say(Base.text(all, pretty: true))
		return 0
	}

	static func resources() -> Int32 {
		guard let checks = Space.check(path: Base.home, bytes: 0) else { return Base.fail("slybar: df, sysctl or ps read nothing") }
		let tray = feed("pid").body
		var env = Base.tools()
		env["LC_ALL"] = "C"
		var cpu: [String: Double] = [:]
		var procs: [(pid: String, cpu: Double, rss: String, comm: String)] = []
		var agents = 0
		for line in Base.run("/bin/ps", ["-axo", "pid=,pcpu=,rss=,comm=", "-r"], env: env).out.split(separator: "\n") {
			let f = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true).map(String.init)
			guard f.count == 4 else { continue }
			cpu[f[0]] = Double(f[1]) ?? 0
			procs.append((f[0], Double(f[1]) ?? 0, f[2], f[3]))
			if f[3] == "claude" || f[3].hasSuffix("/claude") {
				agents += 1
			}
		}
		var out = checks.map { "check\t\($0.name)\t\($0.value)\t\($0.limit)\t\($0.over ? "over" : "ok")" }
		out.append("agents\t\(agents)")
		for row in Space.running() {
			var used = 0.0
			if row.action == "kill" {
				used = row.target.split(separator: " ").reduce(0) { $0 + (cpu[String($1)] ?? 0) }
			} else if let from = row.target.range(of: "quit app \""), let to = row.target[from.upperBound...].firstIndex(of: "\"") {
				let name = "/" + row.target[from.upperBound..<to] + ".app/"
				used = procs.filter { $0.comm.contains(name) }.reduce(0) { $0 + $1.cpu }
			}
			out.append(["row", row.kind, String(row.kb), row.action, row.target, row.why, row.group.isEmpty ? row.kind : row.group, String(Int(used))].joined(separator: "\t"))
		}
		var heavy = 0
		for proc in procs where proc.cpu >= 10 && proc.pid != tray && heavy < 6 {
			out.append(["row", "running", proc.rss, "kill", proc.pid, (proc.comm as NSString).lastPathComponent, "cpu", String(Int(proc.cpu))].joined(separator: "\t"))
			heavy += 1
		}
		put("resources", out.joined(separator: "\n") + "\n")
		return 0
	}

	static func space() -> Int32 {
		put("space.pid", String(ProcessInfo.processInfo.processIdentifier))
		let out = Space.candidates(days: nil).map { ["row", $0.kind, String($0.kb), $0.action, $0.target, $0.why, $0.group.isEmpty ? $0.kind : $0.group].joined(separator: "\t") }
		put("space", out.isEmpty ? "" : out.joined(separator: "\n") + "\n")
		put("space.pid", nil)
		return 0
	}

	static let deeper = """
	Use the space-n-resources skill. Run `slybar space candidates --json` to see what it already lists, then look deeper than its patterns do on this Mac: temp folders under $TMPDIR and /private/tmp, logs and crash reports under ~/Library/Logs, caches of tools and applications it does not name, old exports, recordings, archives and leftovers of uninstalled software under $HOME. Never list what it already lists, anything a running process holds, a git repository's tracked files, a named docker volume, a model store, or anything under ~/Library/Mobile Documents, Photos or Mail.
	Answer with one JSON array and nothing else. Each item is {"kind": "cache" | "stale" | "redundant" | "data", "target": "<one absolute path that exists>", "why": "<what it is and what removing it costs, one line>", "group": "<a short group name>"}. kind data is anything that loses work the person may want. An empty array when nothing is found.
	"""

	static func diagnose() -> Int32 {
		put("doctor.pid", String(ProcessInfo.processInfo.processIdentifier))
		defer { put("doctor.pid", nil) }
		let said = Base.run("claude", ["-p", deeper, "--output-format", "json", "--allowedTools", "Bash(slybar space *) Bash(du *) Bash(find *) Bash(ls *) Bash(stat *) Read Glob Grep Skill"], dir: Base.home)
		guard said.code == 0, let wrap = try? JSONSerialization.jsonObject(with: Data(said.out.utf8)) as? [String: Any], let text = wrap["result"] as? String,
			let from = text.firstIndex(of: "["), let to = text.lastIndex(of: "]"),
			let found = try? JSONSerialization.jsonObject(with: Data(text[from...to].utf8)) as? [[String: Any]] else { return Base.fail("slybar: claude gave no json array") }
		let roots = [Base.home + "/", "/private/tmp/", "/private/var/folders/"]
		let never = [Base.home, Base.home + "/Projects", Base.home + "/Library", Base.home + "/Documents", Base.home + "/Desktop", Base.home + "/Downloads", Base.home + "/Pictures"]
		var out: [String] = []
		for item in found {
			let target = ((item["target"] as? String) ?? "").replacingOccurrences(of: "\t", with: " ")
			let kind = ["cache", "stale", "redundant", "data"].contains(item["kind"] as? String ?? "") ? item["kind"] as! String : "data"
			guard roots.contains(where: { target.hasPrefix($0) }), !never.contains(target), !target.contains("/../"), FileManager.default.fileExists(atPath: target) else { continue }
			let kb = Base.run("/usr/bin/du", ["-sk", target]).out.split(separator: "\t").first.map(String.init) ?? "0"
			let why = ((item["why"] as? String) ?? "").replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
			let group = "claude: " + ((item["group"] as? String) ?? kind).replacingOccurrences(of: "\t", with: " ")
			out.append(["row", kind, kb, "rm", target, why, group].joined(separator: "\t"))
		}
		put("doctor", out.isEmpty ? "" : out.joined(separator: "\n") + "\n")
		return 0
	}

	static func tree(_ pid: String) -> [String] {
		Base.run("/usr/bin/pgrep", ["-P", pid]).out.split(separator: "\n").flatMap { tree(String($0)) } + [pid]
	}

	static func free(_ targets: [String]) -> Int32 {
		let files = ["resources", "space", "doctor"]
		for target in targets {
			var action = ""
			for file in files where action.isEmpty {
				action = rows(feed(file).body).first { $0.count > 4 && $0[0] == "row" && $0[4] == target }?[3] ?? ""
			}
			switch action {
			case "kill":
				for pid in target.split(separator: " ") {
					for each in tree(String(pid)) {
						if let number = pid_t(each) {
							kill(number, SIGKILL)
						}
					}
				}
			case "rm":
				try? FileManager.default.removeItem(atPath: target)
			case "run":
				_ = Base.shell(target)
			default:
				return Base.fail("no row for \(target)")
			}
			for file in files {
				let kept = rows(feed(file).body).filter { !($0.count > 4 && $0[0] == "row" && $0[4] == target) }.map { $0.joined(separator: "\t") }
				put(file, kept.isEmpty ? "" : kept.joined(separator: "\n") + "\n")
			}
		}
		return 0
	}
}

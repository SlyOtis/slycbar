import Foundation
import Kit
import Space

extension State {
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

	static func groups(_ found: [[String]]) -> [Json] {
		let listed = found.filter { $0.count > 5 && $0[0] == "row" }.map {
			Space.Row(kind: $0[1], kb: Int(Double($0[2]) ?? 0), action: $0[3], target: $0[4], why: $0[5], group: $0.count > 6 ? $0[6] : nil)
		}
		return Space.groups(listed).map {
			["name": $0.name, "cost": $0.cost, "kb": $0.kb, "count": $0.count, "command": $0.command, "targets": $0.targets] as Json
		}
	}

	/// The status line record with the newest input. A record is never written before its input_at, so the ones written before the best are not read.
	static func latest() -> Json? {
		let files = Index.store.names("statusline").filter { $0.hasSuffix(".json") }.map { (name: "statusline/" + $0, at: Index.store.at("statusline/" + $0)) }.sorted { $0.at > $1.at }
		var best: (row: Json, at: Double)?
		for file in files {
			if let best, best.at >= file.at { break }
			let row = Index.store.json(file.name)
			if let at = (row["input_at"] as? NSNumber)?.doubleValue, at > best?.at ?? 0 { best = (row, at) }
		}
		return best?.row
	}

	public static func state() -> Int32 {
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
		var bar: Any = NSNull()
		if let found = latest() {
			func limit(_ key: String) -> Any {
				found[key + "_pct"] != nil || found[key + "_reset"] != nil ? ["used_percentage": found[key + "_pct"] ?? NSNull(), "resets_at": found[key + "_reset"] ?? NSNull()] as Json : NSNull()
			}
			bar = ["dir": found["dir"] ?? NSNull(), "model": found["model"] ?? NSNull(), "cost": found["cost"] ?? NSNull(), "ms": found["duration_ms"] ?? NSNull(), "ctx": found["context_pct"] ?? NSNull(), "five": limit("five"), "seven": limit("seven")] as Json
		}
		let active = Accounts.active()
		let accounts: [Json] = Accounts.known().map { email, found in
			var all: Json = [:]
			for key in ["name", "org", "plan", "subscription", "subscribed"] {
				all[key] = found[key] as? String ?? ""
			}
			all["email"] = email
			all["active"] = email == active
			for (key, value) in found["usage"] as? Json ?? [:] {
				all[key] = value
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
		let subscriptions = Subscriptions.all().filter { $0.agent != "Claude" }.map(\.json)
		let all: Json = ["accounts": accounts, "subscriptions": subscriptions, "local": Local.all(), "active": active, "bar": bar, "sessions": sessions,
			"resources": ["at": Int(feed("resources").at), "check": checks, "agents": agents, "rows": res.filter { $0.first == "row" }.map(row)] as Json,
			"space": ["at": Int(feed("space").at), "scanning": Base.alive(pid), "asking": Base.alive(Int(feed("doctor.pid").body) ?? 0),
				"rows": (rows(feed("space").body) + rows(feed("doctor").body)).map(row),
				"groups": groups(rows(feed("space").body) + rows(feed("doctor").body))] as Json]
		Base.say(Base.text(all, pretty: true))
		return 0
	}

	public static func resources() -> Int32 {
		guard let checks = Space.check(path: Base.home, bytes: 0) else { return Base.fail("slycbar: df, sysctl or ps read nothing") }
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

	public static func space() -> Int32 {
		put("space.pid", String(ProcessInfo.processInfo.processIdentifier))
		defer { put("space.pid", nil) }
		setpriority(PRIO_PROCESS, 0, 10)
		let old = rows(feed("space").body)
		var fresh: [String] = []
		var seen: Set<String> = []
		var last = ""
		func publish(_ complete: Bool) {
			let kept = complete ? [] : old.filter { !seen.contains($0.count > 6 ? $0[6] : "") }.map { $0.joined(separator: "\t") }
			let all = fresh + kept
			put("space", all.isEmpty ? "" : all.joined(separator: "\n") + "\n")
		}
		let complete = Space.scan(days: nil) { row in
			let group = row.group.isEmpty ? row.kind : row.group
			if group != last, !last.isEmpty { publish(false) }
			last = group
			seen.insert(group)
			fresh.append(["row", row.kind, String(row.kb), row.action, row.target, row.why, group].joined(separator: "\t"))
		}
		publish(complete)
		return 0
	}

	static let deeper = """
	Use the space-n-resources skill. Run `slycbar space candidates --json` to see what it already lists, then look deeper than its patterns do on this Mac: temp folders under $TMPDIR and /private/tmp, logs and crash reports under ~/Library/Logs, caches of tools and applications it does not name, old exports, recordings, archives and leftovers of uninstalled software under $HOME. Never list what it already lists, anything a running process holds, a git repository's tracked files, a named docker volume, a model store, or anything under ~/Library/Mobile Documents, Photos or Mail.
	Answer with one JSON array and nothing else. Each item is {"kind": "cache" | "stale" | "redundant" | "data", "target": "<one absolute path that exists>", "why": "<what it is and what removing it costs, one line>", "group": "<a short group name>"}. kind data is anything that loses work the person may want. An empty array when nothing is found.
	"""

	public static func diagnose() -> Int32 {
		put("doctor.pid", String(ProcessInfo.processInfo.processIdentifier))
		defer { put("doctor.pid", nil) }
		let said = Base.run("claude", ["-p", deeper, "--output-format", "json", "--allowedTools", "Bash(slycbar space *) Bash(du *) Bash(find *) Bash(ls *) Bash(stat *) Read Glob Grep Skill"], dir: Base.home)
		guard said.code == 0, let wrap = try? JSONSerialization.jsonObject(with: Data(said.out.utf8)) as? [String: Any], let text = wrap["result"] as? String,
			let from = text.firstIndex(of: "["), let to = text.lastIndex(of: "]"),
			let found = try? JSONSerialization.jsonObject(with: Data(text[from...to].utf8)) as? [[String: Any]] else { return Base.fail("slycbar: claude gave no json array") }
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

	/// Whether the pid is a claude session: it has a manifest under the sessions folder and its process is claude.
	static func session(_ pid: String) -> Bool {
		guard Int(pid) != nil, FileManager.default.fileExists(atPath: Base.sessions + "/" + pid + ".json") else { return false }
		let comm = Base.run("/bin/ps", ["-o", "comm=", "-p", pid]).out.trimmingCharacters(in: .whitespacesAndNewlines)
		return comm == "claude" || comm.hasSuffix("/claude")
	}

	public static func free(_ targets: [String]) -> Int32 {
		let files = ["resources", "space", "doctor"]
		for target in targets {
			var action = ""
			for file in files where action.isEmpty {
				action = rows(feed(file).body).first { $0.count > 4 && $0[0] == "row" && $0[4] == target }?[3] ?? ""
			}
			if action.isEmpty && target.hasPrefix("model ") {
				action = "unload"
			}
			if action.isEmpty && (session(target) || Local.client(target)) {
				action = "kill"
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
			case "unload":
				guard Local.unload(String(target.dropFirst(6))) else { return Base.fail("ollama did not unload \(target.dropFirst(6))") }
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

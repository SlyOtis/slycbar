import Foundation
import Store

enum Tools {
	static func running() -> Bool {
		Base.alive(Int(State.feed("pid").body) ?? 0)
	}

	static func open() -> Int32 {
		if running() {
			Base.notify("tray", "show")
			return 0
		}
		let task = Process()
		task.executableURL = URL(fileURLWithPath: Base.editApp + "/Contents/MacOS/slyed")
		task.arguments = ["tray", "show"]
		task.environment = Base.env.filter { !$0.key.hasPrefix("CLAUDE") || $0.key == "CLAUDE_CONFIG_DIR" }
		task.standardInput = FileHandle.nullDevice
		task.standardOutput = FileHandle.nullDevice
		task.standardError = FileHandle.nullDevice
		do {
			try task.run()
		} catch {
			return Base.fail("Slyed is not installed, run slybar install")
		}
		return 0
	}

	static let defaults: Json = ["font": "Liga Roboto Mono", "ligatures": true, "smoothing": true, "traces": true, "accent": "#b4632f", "read": "#56a8f5", "edited": "#ef8221", "wrote": "#6aab73",
		"context.compact": 400000.0, "context.clear": 150000.0, "agents": true, "meters": true, "stats": true, "warp": true, "chat": true, "graph": false, "drawing": false, "hide.answered": true, "sounds": true, "idle.ask": 30.0, "width": 214.0, "scale": 1.1, "split.preview": 0.5, "split.sides": 0.5, "split.review": 0.5, "split.board": 0.5, "zoom": 1.2, "accept": "cmd+return", "reject": "opt+return", "ask": "ctrl+return",
		"bare": false, "workers": 3.0, "claude.program": "claude", "model.judge": "haiku", "model.planner": "haiku,sonnet,opus", "model.lead": "haiku,sonnet,opus", "model.tester": "haiku,sonnet,opus", "model.worker": "haiku,sonnet,opus", "model.reviewer": "haiku,sonnet,opus", "ollama.address": "http://127.0.0.1:11434", "ollama.context": 32768.0,
		"timeout.planner": 10.0, "timeout.lead": 10.0, "timeout.tester": 10.0, "timeout.worker": 60.0, "timeout.reviewer": 15.0, "timeout.grace": 30.0, "loop.sendbacks": 5.0, "loop.runs": 0.0,
		"memory.owner": "Martin Ottersland", "memory.jobs": 6.0, "memory.batch": 12.0, "memory.roots": Base.home + "/Projects", "memory.state": Base.claude + "/state/memory", "memory.table": false,
		"vectors": true, "vectors.address": "http://127.0.0.1:11434", "vectors.model": "nomic-embed-text", "vectors.memory": true, "vectors.tasks": false, "vectors.symbols": false, "vectors.design": false]

	static func standard(_ key: String) -> Any? {
		defaults[key] ?? (key.hasPrefix("zoom.code.") || key.hasPrefix("zoom.preview.") ? 1.0 as Any? : key.hasPrefix("split.") ? 0.5 as Any? : nil)
	}

	static func stored(_ key: String) -> String? {
		Index.open()?.rows("SELECT value FROM settings WHERE key = ?", [key]).first?.text(0)
	}

	static func text(_ key: String) -> String {
		stored(key).flatMap { $0.isEmpty ? nil : $0 } ?? defaults[key] as? String ?? ""
	}

	static func number(_ key: String) -> Double {
		stored(key).flatMap { Double($0) } ?? defaults[key] as? Double ?? 0
	}

	static func flag(_ key: String) -> Bool {
		stored(key).map { $0 == "true" } ?? defaults[key] as? Bool ?? false
	}

	static func settings(_ args: [String]) -> Int32 {
		guard let store = Index.open() else { return Base.fail("settings: no store at \(Index.database)") }
		var stored: Json = [:]
		for row in store.rows("SELECT key, value FROM settings") {
			let kind = Tools.standard(row.text(0))
			if kind is Bool {
				stored[row.text(0)] = row.text(1) == "true"
			} else if kind is Double {
				stored[row.text(0)] = Double(row.text(1))
			} else {
				stored[row.text(0)] = row.text(1)
			}
		}
		guard let key = args.first else {
			Base.say(Base.text(defaults.merging(stored) { _, set in set }, pretty: true))
			return 0
		}
		guard let standard = Tools.standard(key) else { return Base.fail("unknown setting \(key), one of " + defaults.keys.sorted().joined(separator: ", ")) }
		guard args.count > 1 else {
			Base.say(Base.text(["value": stored[key] ?? standard]))
			return 0
		}
		if standard is Bool {
			guard args[1] == "true" || args[1] == "false" else { return Base.fail("\(key) is true or false") }
			stored[key] = args[1] == "true"
		} else if standard is Double {
			guard let number = Double(args[1]) else { return Base.fail("\(key) is a number") }
			stored[key] = number
		} else if (standard as? String)?.hasPrefix("#") == true {
			guard args[1].range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil else { return Base.fail("\(key) is a colour as #rrggbb") }
			stored[key] = args[1].lowercased()
		} else {
			stored[key] = args[1...].joined(separator: " ")
		}
		let at = ISO8601DateFormatter()
		at.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		let kept = "\(stored[key] ?? "")" != "\(standard)"
		guard kept ? store.exec("INSERT INTO settings (key, value, at) VALUES (?, ?, ?) ON CONFLICT (key) DO UPDATE SET value = excluded.value, at = excluded.at", [key, "\(stored[key] ?? "")", at.string(from: Date())]) : store.exec("DELETE FROM settings WHERE key = ?", [key]) else { return Base.fail("settings: \(key) was not stored, \(store.error)") }
		Base.say(Base.text(defaults.merging(stored) { _, set in set }, pretty: true))
		return 0
	}

	static func widget() -> Int32 {
		if FileManager.default.fileExists(atPath: Base.editApp) {
			Base.run("/usr/bin/open", ["-g", "slycbar://reload"])
		}
		return 0
	}

	static func edit(_ args: [String]) -> Int32 {
		guard var path = args.first else { return Base.fail("usage: slybar edit <path> [line] [end]", 2) }
		if !path.hasPrefix("/") {
			path = FileManager.default.currentDirectoryPath + "/" + path
		}
		guard FileManager.default.fileExists(atPath: path) else { return Base.fail("no file at \(path)") }
		guard FileManager.default.fileExists(atPath: Base.editApp) else { return Base.fail("Slyed is not installed, run slybar install") }
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-_.~")
		var url = "slyed://open?path=" + (path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path)
		if args.count > 1 {
			url += "&line=" + args[1]
		}
		if args.count > 2 {
			url += "&end=" + args[2]
		}
		for _ in 0..<25 where !running() && Base.run("/bin/launchctl", ["print", "gui/\(getuid())/" + Base.agent]).code == 0 {
			Thread.sleep(forTimeInterval: 0.2)
		}
		return Base.run("/usr/bin/open", [url]).code
	}

	static func server(_ args: [String]) -> Int32 {
		guard let path = args.first else { return Base.fail("usage: slybar server <path> [install]", 2) }
		let name = (path as NSString).lastPathComponent.lowercased()
		let ext = name.contains(".") ? (name as NSString).pathExtension : name
		let own = (try? JSONSerialization.jsonObject(with: Data(Base.read(NSHomeDirectory() + "/.slycbar/servers.json").utf8))) as? [Json] ?? []
		let all = own + ((try? JSONSerialization.jsonObject(with: Data(Base.read(Base.here + "/editor/servers.json").utf8))) as? [Json] ?? []).filter { entry in !own.contains { $0["name"] as? String == entry["name"] as? String } }
		guard let entry = all.first(where: { ($0["languages"] as? Json)?[ext] != nil || ($0["languages"] as? Json)?[name] != nil }) else {
			guard Base.run("brew", ["--version"]).code == 0 else { return Base.fail("brew is missing") }
			let found = Base.run("brew", ["search", "/(^|-)\(ext)(-|_)?(language-server|lsp|ls)$/"]).out.split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("==>") }
			Base.say(Base.text(["server": NSNull(), "extension": ext, "brew": found] as Json, pretty: true))
			return 0
		}
		let check = entry["check"] as? String ?? "false"
		let install = entry["install"] as? String ?? "false"
		if args.count > 1, args[1] == "install", Base.shell(check) != 0 {
			_ = Base.shell(install + " >&2", quiet: false)
		}
		Base.say(Base.text(["server": entry["name"] ?? NSNull(), "installed": Base.shell(check) == 0, "install": install] as Json, pretty: true))
		return 0
	}

	static func version() -> String {
		var text = ""
		for skill in ((try? FileManager.default.contentsOfDirectory(atPath: Base.here + "/skills")) ?? []).sorted() {
			for file in ((try? FileManager.default.subpathsOfDirectory(atPath: Base.here + "/skills/" + skill)) ?? []).sorted() {
				text += Base.read(Base.here + "/skills/" + skill + "/" + file)
			}
		}
		let sum = Base.run("/usr/bin/shasum", ["-a", "256"], input: text + "hooks: guard on SessionStart, SubagentStop, PreToolUse of writes, runs with the gate before git push and the declared pull request shape, Grep, SubagentHandback and ExitPlanMode, PostToolUse of writes with the project formatter, runs, Read and WebFetch, PostToolUseFailure of the same call three times in a row; memory on SessionStart, UserPromptSubmit, Stop, AskUserQuestion; mcp: review_open, review_status, review_wait, plan, run, ask, answer; initiator: guard --init on SessionStart, UserPromptSubmit, Stop, PostToolUse of Agent and Task").out
		return "v1.0-" + sum.prefix(12)
	}

	static let hosts = ["claude", "codex", "gemini", "opencode", "desktop", "chatgpt", "antigravity", "cursor"]
	static let about = "Statusline, tray, widget, code editor and machine resources for Claude Code"
	static let full = "slycbar@slycbar"
	static let initiator = "slycbar-init@slycbar"
	static let asks = "Asks once whether slycbar is used in a folder and says when to clear the context; the slybar cli answers"

	static func skills(_ dir: String) {
		let fm = FileManager.default
		for skill in (try? fm.contentsOfDirectory(atPath: Base.here + "/skills")) ?? [] {
			try? fm.removeItem(atPath: dir + "/skills/" + skill)
			try? fm.createDirectory(atPath: dir + "/skills", withIntermediateDirectories: true)
			try? fm.copyItem(atPath: Base.here + "/skills/" + skill, toPath: dir + "/skills/" + skill)
		}
	}

	static func hooks(_ host: String, initiator: Bool = false) -> Json {
		if initiator {
			let hook: Json = ["type": "command", "command": Base.bin, "args": ["guard", "--init"], "timeout": 10]
			return ["SessionStart": [["hooks": [hook]]], "UserPromptSubmit": [["hooks": [hook]]], "Stop": [["hooks": [hook]]],
				"PostToolUse": [["matcher": "Agent|Task", "hooks": [hook]]]]
		}
		if host == "claude" {
			let hook: Json = ["type": "command", "command": Base.bin, "args": ["guard"], "timeout": 5]
			let memory: Json = ["type": "command", "command": Base.bin, "args": ["guard"], "timeout": 10]
			let gated: Json = ["type": "command", "command": Base.bin, "args": ["guard"], "timeout": 900]
			let edit: Json = ["type": "command", "command": Base.bin, "args": ["guard"], "timeout": 30]
			return ["SessionStart": [["hooks": [hook]]], "UserPromptSubmit": [["hooks": [memory]]], "Stop": [["hooks": [memory]]],
				"SubagentStop": [["hooks": [hook]]],
				"PreToolUse": [["matcher": "Edit|Write|MultiEdit|NotebookEdit", "hooks": [hook]], ["matcher": "Bash|mcp__.*|Agent|Task", "hooks": [gated]], ["matcher": "Grep|SubagentHandback", "hooks": [hook]], ["matcher": "ExitPlanMode", "hooks": [hook]], ["matcher": "AskUserQuestion", "hooks": [memory]]],
				"PostToolUse": [["matcher": "Edit|Write|MultiEdit|NotebookEdit", "hooks": [edit]], ["matcher": "Bash|mcp__.*|Agent|Task", "hooks": [hook]], ["matcher": "Read|WebFetch", "hooks": [hook]]],
				"PostToolUseFailure": [["matcher": "Edit|Write|MultiEdit|NotebookEdit|Bash|mcp__.*|Agent|Task|Grep", "hooks": [hook]]]]
		}
		let gemini = host == "gemini"
		let hook: Json = ["type": "command", "command": Base.bin + " guard", "timeout": gemini ? 5000 : 5]
		let gated: Json = ["type": "command", "command": Base.bin + " guard", "timeout": gemini ? 900000 : 900]
		let edit: Json = ["type": "command", "command": Base.bin + " guard", "timeout": gemini ? 30000 : 30]
		let write = gemini ? "write_file|replace" : "Edit|Write|apply_patch"
		let run = gemini ? "run_shell_command|mcp_.*" : "Bash|mcp__.*|Agent"
		return ["SessionStart": [["hooks": [hook]]],
			(gemini ? "BeforeTool" : "PreToolUse"): [["matcher": write, "hooks": [hook]], ["matcher": run, "hooks": [gated]]],
			(gemini ? "AfterTool" : "PostToolUse"): [["matcher": write, "hooks": [edit]], ["matcher": run, "hooks": [hook]]]]
	}

	static func found(_ host: String) -> Bool {
		let fm = FileManager.default
		switch host {
		case "desktop": return fm.fileExists(atPath: Base.home + "/Library/Application Support/Claude")
		case "chatgpt": return fm.fileExists(atPath: "/Applications/ChatGPT.app") || fm.fileExists(atPath: Base.home + "/Applications/ChatGPT.app")
		case "antigravity": return Base.shell("command -v agy") == 0 || fm.fileExists(atPath: Base.home + "/.gemini/config")
		case "cursor": return Base.shell("command -v cursor") == 0 || fm.fileExists(atPath: Base.home + "/.cursor")
		default: return Base.shell("command -v " + host) == 0
		}
	}

	static func table(_ path: String) {
		var kept: [String] = []
		var skip = false
		for line in Base.read(path).split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
			let trimmed = line.trimmingCharacters(in: .whitespaces)
			if trimmed.hasPrefix("[") {
				skip = trimmed == "[mcp_servers.slycbar]" || trimmed.hasPrefix("[mcp_servers.slycbar.")
			}
			if !skip {
				kept.append(line)
			}
		}
		var body = kept.joined(separator: "\n").trimmingCharacters(in: .newlines)
		if !body.isEmpty {
			body += "\n\n"
		}
		body += "[mcp_servers.slycbar]\ncommand = " + Base.text([Base.bin]).dropFirst().dropLast() + "\nargs = [\"mcp\"]\n"
		try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		Base.write(path, body)
	}

	static func merge(_ path: String, _ change: (inout Json) -> Void) -> Bool {
		let text = Base.read(path)
		var all: Json = [:]
		if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
			guard let read = Base.parse(text) else { return false }
			all = read
		}
		change(&all)
		try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		Base.write(path, Base.text(all, pretty: true) + "\n")
		return true
	}

	static func take(_ store: Store, _ roots: [String]) {
		guard !store.held else { return }
		let fm = FileManager.default
		let stamp = Tasks.stamp()
		let keys = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"]
		let folder = (store.path as NSString).deletingLastPathComponent
		let apart = Base.env["SLYCBAR_DB"] != nil && Base.env["SLYCBAR_CACHE"] == nil
		let marked = Set(store.rows("SELECT path FROM legacy_files").map { $0.text(0) })
		var legacy: [(path: String, table: String, sql: String, rows: [[Any?]])] = []
		let usage = "INSERT INTO account_usage (\(Accounts.usageColumns)) SELECT " + (1...17).map { "?\($0)" }.joined(separator: ", ") + " WHERE EXISTS (SELECT 1 FROM accounts WHERE email = ?1) ON CONFLICT DO NOTHING"
		let facts = "INSERT INTO project_facts (project_id, key, name, kind, value) VALUES ((SELECT id FROM projects WHERE root = ?), ?, ?, ?, ?) ON CONFLICT DO NOTHING"
		var sources: [(String, String, String)] = [
			(folder + "/hosts.json", "hosts", "INSERT INTO hosts (host, version, at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING"),
			(folder + "/settings.json", "settings", "INSERT INTO settings (key, value, at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING"),
			(Base.cache + "/impact.json", "transcript_tallies", "INSERT INTO transcript_tallies (path, size, changed, input, cache_write, cache_read, output) VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING"),
			(Base.tray + "/accounts.json", "accounts", "INSERT INTO accounts (email, name, org, plan) VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING"),
			(Base.tray + "/usage.json", "account_usage", usage),
			(Base.tray + "/active", "accounts.active", "UPDATE accounts SET active = true WHERE email = ? AND NOT EXISTS (SELECT 1 FROM accounts WHERE active)"),
		]
		for root in roots {
			sources.append((root + "/.claude/slyed.json", "project_facts", facts))
		}
		for (path, table, sql) in sources where fm.fileExists(atPath: path) && !marked.contains(path) && !(apart && path.hasPrefix(Base.cache)) {
			let lines = table == "accounts.active" ? Base.read(path).split(separator: "\n").map(String.init) : []
			guard let read = table == "accounts.active" ? (lines.count > 1 ? [lines[1]: lines[0]] : [:]) : Base.parse(Base.read(path)) else {
				FileHandle.standardError.write(Data("store: \(path) is not json and is left as it is\n".utf8))
				continue
			}
			var rows: [[Any?]] = []
			for (key, value) in read.sorted(by: { $0.key < $1.key }) {
				switch table {
				case "hosts":
					if let version = value as? String { rows.append([key, version, stamp]) }
				case "accounts":
					guard let one = value as? Json else { continue }
					rows.append([key, one["name"] as? String ?? key, one["org"] as? String ?? "", one["plan"] as? String ?? ""])
				case "account_usage":
					guard let one = value as? Json else { continue }
					rows.append(Accounts.values(key, one))
				case "accounts.active":
					rows.append([key])
				case "project_facts":
					rows += Tasks.flat(value, []).map { [((path as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent, key] + $0 }
				case "settings":
					guard let kind = Tools.standard(key) else { continue }
					var typed: Any?
					if kind is Bool {
						typed = (value as? NSNumber)?.boolValue
					} else if kind is Double {
						typed = (value as? NSNumber)?.doubleValue
					} else {
						typed = value as? String
					}
					if let typed, "\(typed)" != "\(kind)" { rows.append([key, "\(typed)", stamp]) }
				case "transcript_tallies":
					let stamped = ((value as? Json)?["stamp"] as? String ?? "").split(separator: " ").compactMap { Int($0) }
					guard stamped.count == 2 else { continue }
					rows.append([key, stamped[0], stamped[1]] + keys.map { ((value as? Json)?[$0] as? NSNumber)?.doubleValue ?? 0 })
				default:
					continue
				}
			}
			legacy.append((path, table, sql, rows))
		}
		var taken: [String: Int] = [:]
		guard store.transaction({
			for one in legacy where store.rows("SELECT 1 FROM legacy_files WHERE path = ?", [one.path]).isEmpty {
				if one.table == "project_facts" {
					store.exec("INSERT INTO projects (root, state, at) VALUES (?, '', ?) ON CONFLICT DO NOTHING", [((one.path as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent, stamp])
				}
				store.many(one.sql, one.rows)
				store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [one.path, stamp])
				taken[one.path] = one.rows.count
			}
		}) else {
			FileHandle.standardError.write(Data("store: the legacy files failed, \(store.error)\n".utf8))
			return
		}
		for one in legacy where taken[one.path] != nil {
			FileHandle.standardError.write(Data("store: \(one.path) taken in, \(taken[one.path] ?? 0) rows into \(one.table)\n  rm \(one.path)\n".utf8))
		}
		var imported: [String: Int] = [:]
		let plans = Base.cache + "/plans"
		for name in apart ? [] : ((try? fm.contentsOfDirectory(atPath: plans)) ?? []).sorted() where !name.hasPrefix("questions-") {
			let path = plans + "/" + name + "/plan.json"
			guard fm.fileExists(atPath: path), !marked.contains(path), var plan = Base.parse(Base.read(path)), plan["live"] as? Bool != true else { continue }
			plan["changes"] = (plan["changes"] as? [Json] ?? []).compactMap { change -> Json? in
				var kept = change
				guard let proposed = change["proposed"] as? String, fm.fileExists(atPath: proposed) else { return nil }
				kept["proposed"] = Base.read(proposed)
				kept["base"] = (change["base"] as? String).flatMap { fm.fileExists(atPath: $0) ? Base.read($0) : nil }
				return kept
			}
			if let held = plan["plan_id"] as? Int, store.rows("SELECT 1 FROM plans WHERE id = ?", [held]).isEmpty {
				plan["plan_id"] = nil
			}
			guard let made = Review.write(store, nil, plan) else { continue }
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [path, stamp])
			imported[path] = made
			FileHandle.standardError.write(Data("store: \(path) taken in as review \(made)\n  rm -r \(plans)/\(name)\n".utf8))
		}
		let index = Base.cache + "/plans.json"
		if !apart, fm.fileExists(atPath: index), !marked.contains(index), let held = Base.parse(Base.read(index)) {
			for (sid, path) in held {
				if let path = path as? String, let made = imported[path] {
					store.exec("UPDATE reviews SET gated = true WHERE id = ? AND session = ?", [made, sid])
				}
			}
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [index, stamp])
			FileHandle.standardError.write(Data("store: \(index) taken in\n  rm \(index)\n".utf8))
		}
		for name in apart ? [] : ["resources", "space", "doctor"] {
			let path = Base.tray + "/" + name + ".tsv"
			guard fm.fileExists(atPath: path), !marked.contains(path) else { continue }
			store.exec("INSERT INTO feeds (name, body, at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING", [name, Base.read(path), ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Base.modified(path)))])
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [path, stamp])
			FileHandle.standardError.write(Data("store: \(path) taken in as the feed \(name)\n  rm \(path)\n".utf8))
		}
		let switches = Base.tray + "/switches"
		if !apart, fm.fileExists(atPath: switches), !marked.contains(switches) {
			var made = 0
			for line in Base.read(switches).split(separator: "\n") {
				let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
				guard parts.count == 2, let at = Double(parts[0]) else { continue }
				store.exec("INSERT INTO account_switches (email, at) VALUES (?, ?)", [parts[1], ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: at))])
				made += 1
			}
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [switches, stamp])
			FileHandle.standardError.write(Data("store: \(switches) taken in, \(made) rows into account_switches\n  rm \(switches)\n".utf8))
		}
		for name in apart ? [] : ["pid", "space.pid", "doctor.pid"] {
			let path = Base.tray + "/" + name
			guard fm.fileExists(atPath: path), !marked.contains(path) else { continue }
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [path, stamp])
			FileHandle.standardError.write(Data("store: \(path) is rewritten by the process that owns it and is not read\n  rm \(path)\n".utf8))
		}
		let improve = Base.cache + "/improve"
		for name in apart ? [] : ((try? fm.contentsOfDirectory(atPath: improve)) ?? []).sorted() {
			let folder = improve + "/" + name
			guard fm.fileExists(atPath: folder + "/runs.jsonl") || fm.fileExists(atPath: folder + "/started"), !marked.contains(folder) else { continue }
			var counted = 0
			var took = false
			let moved = store.transaction {
				guard store.rows("SELECT 1 FROM legacy_files WHERE path = ?", [folder]).isEmpty else { return }
				took = true
				if fm.fileExists(atPath: folder + "/started") {
					store.exec("INSERT INTO feeds (name, body, at) VALUES (?, '', ?) ON CONFLICT DO NOTHING", ["improve." + name + ".started", ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Base.modified(folder + "/started")))])
				}
				for line in Base.read(folder + "/runs.jsonl").split(separator: "\n") {
					guard let run = Base.parse(String(line)), let root = run["root"] as? String, let project = Index.project(store, root, create: true) else { continue }
					let report = run["report"] as? String ?? ""
					let full = Base.json((report as NSString).deletingPathExtension + ".json")
					let review = Int(run["plan"] as? String ?? "").flatMap { store.rows("SELECT 1 FROM reviews WHERE id = ?", [$0]).isEmpty ? nil : $0 }
					let id = store.rows("INSERT INTO improve_runs (project_id, since, seconds, transcripts, calls, dropped, review_id, report, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id", [project, (run["since"] as? NSNumber)?.doubleValue ?? 0, (run["seconds"] as? NSNumber)?.doubleValue ?? 0, (run["transcripts"] as? NSNumber)?.intValue ?? 0, (run["calls"] as? NSNumber)?.intValue ?? 0, (run["dropped"] as? NSNumber)?.intValue ?? 0, review, Base.read(report), ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: (run["at"] as? NSNumber)?.doubleValue ?? 0))]).first?.int(0) ?? 0
					store.many("INSERT INTO improve_findings (run_id, kind, key, title, count, sessions, seconds, tokens, examples, extra, status, proposal_kind, proposal_name, proposal_path, proposal_code) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", (full["findings"] as? [Json] ?? run["findings"] as? [Json] ?? []).map { found in
						let proposal = found["proposal"] as? Json ?? [:]
						return [id, found["kind"] as? String ?? "", found["key"] as? String ?? "", found["title"] as? String ?? "", (found["count"] as? NSNumber)?.intValue ?? 0, (found["sessions"] as? NSNumber)?.intValue ?? 0, (found["seconds"] as? NSNumber)?.doubleValue ?? 0, (found["tokens"] as? NSNumber)?.doubleValue ?? 0, Base.text(found["examples"] as? [String] ?? []), found["extra"] as? String ?? "", found["status"] as? String ?? "", proposal["kind"] as? String ?? "", proposal["name"] as? String ?? "", proposal["path"] as? String ?? "", proposal["code"] as? String ?? ""]
					})
					counted += 1
				}
				store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [folder, stamp])
			}
			if moved, took {
				FileHandle.standardError.write(Data("store: \(folder) taken in, \(counted) runs into improve_runs\n  rm -r \(folder)\n".utf8))
			}
		}
		let started = Base.cache + "/scout/started"
		if !apart, fm.fileExists(atPath: started), !marked.contains(started) {
			store.exec("INSERT INTO feeds (name, body, at) VALUES ('scout.started', '', ?) ON CONFLICT DO NOTHING", [ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Base.modified(started)))])
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [started, stamp])
			FileHandle.standardError.write(Data("store: \(started) taken in as the feed scout.started\n  rm \(started)\n".utf8))
		}
		var locks = apart ? [] : [Base.cache + "/impact.lock"]
		for root in roots {
			locks += ((try? fm.contentsOfDirectory(atPath: root + "/.git")) ?? []).filter { $0.hasPrefix("slycbar-gate-") && $0.hasSuffix(".lock") }.sorted().map { root + "/.git/" + $0 }
		}
		for path in locks where fm.fileExists(atPath: path) && !marked.contains(path) {
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [path, stamp])
			FileHandle.standardError.write(Data("store: \(path) was a lock, the store holds the locks now and does not read it\n  rm -r \(path)\n".utf8))
		}
		for root in roots {
			let board = root + "/.claude/tasks"
			guard fm.fileExists(atPath: board), !marked.contains(board), let project = Index.project(store, root, create: true) else { continue }
			let focus = board + "/focus"
			let waiting = Set(Tasks.legacy(root).map { Tasks.row(($0 as NSString).lastPathComponent) }.filter { store.rows("SELECT 1 FROM tasks WHERE project_id = ? AND id = ?", [project, $0]).isEmpty })
			var pictures: [(folder: String, name: String)] = []
			let folders = ((try? fm.contentsOfDirectory(atPath: board)) ?? []).filter { !$0.isEmpty && $0.allSatisfy(\.isNumber) && !waiting.contains(Tasks.row($0)) }.sorted { Tasks.row($0) < Tasks.row($1) }
			for folder in folders {
				for name in ((try? fm.contentsOfDirectory(atPath: board + "/" + folder)) ?? []).sorted() where name.lowercased().hasSuffix(".png") && !marked.contains(board + "/" + folder + "/" + name) {
					pictures.append((folder, name))
				}
			}
			var said: [String] = []
			var emptied = false
			let moved = store.transaction {
				if fm.fileExists(atPath: focus), !marked.contains(focus) {
					if store.rows("SELECT 1 FROM task_board_revisions WHERE project_id = ? AND key = 'focus' LIMIT 1", [project]).isEmpty, let held = Base.read(focus).split(separator: "\n").first.map(String.init), Tasks.domains.contains(held) {
						store.exec("INSERT INTO task_board_revisions (project_id, key, agent, at, from_value, to_value) VALUES (?, 'focus', 'upgrade', ?, NULL, ?)", [project, stamp, held])
						said.append("focus \(held)")
					}
					store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [focus, stamp])
				}
				let screens = pictures.isEmpty ? nil : Design.board(store, Design.screens, project: project)
				for picture in pictures {
					let path = board + "/" + picture.folder + "/" + picture.name
					let relative = ".claude/tasks/" + picture.folder + "/" + picture.name
					if let screens {
						if store.rows("SELECT 1 FROM design_images WHERE board_id = ? AND source = ? LIMIT 1", [screens.id, relative]).isEmpty, let data = fm.contents(atPath: path) {
							_ = Design.hold(store, screens, (data, picture.name, relative), Design.screens, "", [:], project: project)
						}
						if let image = store.rows("SELECT id FROM design_images WHERE board_id = ? AND source = ? ORDER BY id LIMIT 1", [screens.id, relative]).first, !store.rows("SELECT 1 FROM tasks WHERE project_id = ? AND id = ?", [project, Tasks.row(picture.folder)]).isEmpty {
							var listed = Tasks.edges(project, Tasks.row(picture.folder), "images")
							if !listed.contains(String(image.int(0))) { listed.append(String(image.int(0))) }
							Tasks.related(project, Tasks.row(picture.folder), ["images": "[" + listed.joined(separator: ", ") + "]"])
						}
					}
					store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [path, stamp])
				}
				if !pictures.isEmpty { said.append("\(pictures.count) images") }
				if waiting.isEmpty {
					store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [board, stamp])
					emptied = true
				}
			}
			if moved, emptied {
				let counted = said.isEmpty ? "" : ", " + said.joined(separator: ", ")
				FileHandle.standardError.write(Data("store: \(board) taken in\(counted)\n  rm -r \(board)\n".utf8))
			}
		}
	}

	static func plugins(_ dir: String, _ carried: String) {
		let fm = FileManager.default
		let server: Json = ["command": Base.bin, "args": ["mcp"]]
		try? fm.createDirectory(atPath: dir + "/.claude-plugin", withIntermediateDirectories: true)
		try? fm.removeItem(atPath: dir + "/skills")
		skills(dir)
		try? fm.createDirectory(atPath: dir + "/hooks", withIntermediateDirectories: true)
		Base.write(dir + "/hooks/hooks.json", Base.text(["hooks": hooks("claude")] as Json, pretty: true))
		Base.write(dir + "/.mcp.json", Base.text(["mcpServers": ["slycbar": server]] as Json, pretty: true))
		Base.write(dir + "/.claude-plugin/plugin.json", Base.text(["name": "slycbar", "version": carried, "description": about, "author": ["name": "Slytech"], "skills": "./skills/"] as Json, pretty: true))
		try? fm.createDirectory(atPath: dir + "/init/.claude-plugin", withIntermediateDirectories: true)
		try? fm.createDirectory(atPath: dir + "/init/hooks", withIntermediateDirectories: true)
		Base.write(dir + "/init/hooks/hooks.json", Base.text(["hooks": hooks("claude", initiator: true)] as Json, pretty: true))
		Base.write(dir + "/init/.claude-plugin/plugin.json", Base.text(["name": "slycbar-init", "version": carried, "description": asks, "author": ["name": "Slytech"]] as Json, pretty: true))
		Base.write(dir + "/.claude-plugin/marketplace.json", Base.text(["name": "slycbar", "description": "The slycbar plugins this checkout carries.", "owner": ["name": "Slytech"],
			"plugins": [["name": "slycbar", "description": about, "source": "./", "version": carried], ["name": "slycbar-init", "description": asks, "source": "./init", "version": carried]]] as Json, pretty: true))
	}

	static func claude(_ step: [String]) -> String? {
		let ran = Base.run("/bin/sh", ["-c", "claude plugin \"$@\" 2>&1", "claude"] + step)
		guard ran.code != 0 else { return nil }
		let said = ran.out.split(separator: "\n").last.map(String.init) ?? ""
		return "plugin: claude plugin \(step.joined(separator: " ")) exited \(ran.code)" + (said.isEmpty ? "" : ", " + said)
	}

	static func switched(_ plugin: String, _ file: String) -> Bool? {
		(Base.json(file)["enabledPlugins"] as? Json)?[plugin] as? Bool
	}

	static func enabled(_ plugin: String, _ root: String) -> Bool {
		switched(plugin, root + "/.claude/settings.local.json") ?? switched(plugin, root + "/.claude/settings.json") ?? switched(plugin, Base.claude + "/settings.json") ?? false
	}

	static func installed(_ plugin: String, _ root: String) -> String? {
		let entries = (Base.json(Base.claude + "/plugins/installed_plugins.json")["plugins"] as? Json)?[plugin] as? [Json] ?? []
		return (entries.first { $0["projectPath"] as? String == root } ?? entries.first { $0["scope"] as? String == "user" })?["version"] as? String
	}

	static func generated(_ plugin: String) -> String? {
		Base.json(Base.plugin + (plugin == initiator ? "/init" : "") + "/.claude-plugin/plugin.json")["version"] as? String
	}

	static func drift(_ plugin: String, _ root: String, _ carried: String) -> String? {
		let held = installed(plugin, root), made = generated(plugin)
		guard held != carried || made != carried else { return nil }
		return "\(plugin) is installed as \(held ?? "nothing") and generated as \(made ?? "nothing") while this checkout carries \(carried)"
	}

	static func scratch(_ env: [String: String], _ home: String, _ own: String) -> Bool {
		env["SLYCBAR_DB"] != nil && home == own
	}

	static func install(_ host: String, _ carried: String) -> Int32 {
		let fm = FileManager.default
		let server: Json = ["command": Base.bin, "args": ["mcp"]]
		switch host {
		case "claude":
			guard Base.run("claude", ["--version"]).code == 0 else { return Base.fail("claude is missing") }
			plugins(Base.plugin, carried)
			var steps = [["marketplace", "add", Base.plugin], ["marketplace", "update", "slycbar"]]
			for plugin in [full, initiator] {
				steps += [["install", plugin, "--scope", "user"], ["update", plugin, "--scope", "user"]]
			}
			for step in steps {
				if let failed = claude(step) { return Base.fail(failed) }
			}
			let user = Base.claude + "/settings.json"
			if switched(full, user) != false, let failed = claude(["disable", full, "--scope", "user"]) { return Base.fail(failed) }
			if switched(initiator, user) != true, let failed = claude(["enable", initiator, "--scope", "user"]) { return Base.fail(failed) }
			if let stale = [full, initiator].compactMap({ drift($0, "", carried) }).first { return Base.fail("plugin: claude ran every step and \(stale)") }
			Base.say("installed \(full) and \(initiator) \(carried) from \(Base.plugin): \(initiator) is on at user level, \(full) is off there and is switched on in a folder by slybar project on")
			return 0
		case "codex", "chatgpt":
			skills(Base.home + "/.agents")
			table(Base.home + "/.codex/config.toml")
			let path = Base.home + "/.codex/hooks.json"
			let merged = merge(path) { all in
				var events = all["hooks"] as? Json ?? [:]
				for (event, groups) in hooks(host) {
					let kept = (events[event] as? [Json] ?? []).filter { group in
						!(group["hooks"] as? [Json] ?? []).contains { ($0["command"] as? String ?? "").hasPrefix(Base.bin + " ") }
					}
					events[event] = kept + (groups as? [Json] ?? [])
				}
				all["hooks"] = events
			}
			guard merged else { return Base.fail("\(path) is not json and is left as it is") }
		case "gemini":
			guard Base.shell("command -v gemini") == 0 else { return Base.fail("gemini is missing") }
			let dir = Base.home + "/.slycbar/gemini"
			try? fm.createDirectory(atPath: dir + "/hooks", withIntermediateDirectories: true)
			skills(dir)
			Base.write(dir + "/hooks/hooks.json", Base.text(["hooks": hooks(host)] as Json, pretty: true))
			Base.write(dir + "/gemini-extension.json", Base.text(["name": "slycbar", "version": String(carried.dropFirst()), "description": about, "mcpServers": ["slycbar": server]] as Json, pretty: true))
			Base.run("gemini", ["extensions", "uninstall", "slycbar"])
			guard Base.run("gemini", ["extensions", "install", dir, "--consent"]).code == 0 else { return Base.fail("gemini extensions install \(dir) failed") }
		case "opencode":
			let dir = Base.home + "/.config/opencode"
			skills(dir)
			let path = dir + (fm.fileExists(atPath: dir + "/opencode.json") || !fm.fileExists(atPath: dir + "/opencode.jsonc") ? "/opencode.json" : "/opencode.jsonc")
			let merged = merge(path) { all in
				var mcp = all["mcp"] as? Json ?? [:]
				var servers = mcp["servers"] as? Json ?? [:]
				servers["slycbar"] = ["type": "local", "command": [Base.bin, "mcp"]] as Json
				mcp["servers"] = servers
				all["mcp"] = mcp
			}
			guard merged else { return Base.fail("\(path) is not plain json and is left as it is, add mcp.servers.slycbar there by hand") }
		case "desktop":
			let path = Base.home + "/Library/Application Support/Claude/claude_desktop_config.json"
			let merged = merge(path) { all in
				var servers = all["mcpServers"] as? Json ?? [:]
				servers["slycbar"] = server
				all["mcpServers"] = servers
			}
			guard merged else { return Base.fail("\(path) is not json and is left as it is") }
		case "antigravity":
			let dir = Base.home + "/.gemini/config"
			skills(dir)
			let path = dir + "/mcp_config.json"
			let merged = merge(path) { all in
				var servers = all["mcpServers"] as? Json ?? [:]
				servers["slycbar"] = server
				all["mcpServers"] = servers
			}
			guard merged else { return Base.fail("\(path) is not json and is left as it is") }
		case "cursor":
			let dir = Base.home + "/.cursor/plugins/local/slycbar"
			try? fm.removeItem(atPath: dir + "/skills")
			try? fm.createDirectory(atPath: dir + "/.cursor-plugin", withIntermediateDirectories: true)
			skills(dir)
			Base.write(dir + "/.cursor-plugin/plugin.json", Base.text(["name": "slycbar", "displayName": "slycbar", "version": String(carried.dropFirst()), "description": about, "author": ["name": "Slytech"]] as Json, pretty: true))
			Base.write(dir + "/mcp.json", Base.text(["mcpServers": ["slycbar": server]] as Json, pretty: true))
		default:
			return Base.fail("no host is \(host)", 2)
		}
		guard Index.open()?.exec("INSERT INTO hosts (host, version, at) VALUES (?, ?, ?) ON CONFLICT (host) DO UPDATE SET version = excluded.version, at = excluded.at", [host, carried, Tasks.stamp()]) == true else { return Base.fail("plugin: no store at \(Index.database)") }
		Base.say("installed slycbar \(carried) for \(host)")
		return 0
	}

	static func plugin(_ args: [String]) -> Int32 {
		let carried = version()
		let usage = "usage: slybar plugin install [" + hosts.map { "--" + $0 }.joined(separator: "] [") + "]|status"
		switch args.first ?? "status" {
		case "install":
			var picked = args.dropFirst().map { String($0.dropFirst(2)) }
			guard args.dropFirst().allSatisfy({ $0.hasPrefix("--") }), picked.allSatisfy(hosts.contains) else { return Base.fail(usage, 2) }
			if picked.isEmpty {
				let found = hosts.filter(Tools.found)
				let flags = "pass " + hosts.map { "--" + $0 }.joined(separator: ", ") + " to pick"
				guard !found.isEmpty else { return Base.fail("none of \(hosts.joined(separator: ", ")) is found on this machine, \(flags)") }
				picked = found
				if found.count > 1 {
					guard isatty(0) != 0, isatty(2) != 0 else { return Base.fail("\(found.joined(separator: ", ")) are installed, \(flags)", 2) }
					for (at, host) in found.enumerated() {
						FileHandle.standardError.write(Data("\(at + 1)  \(host)\n".utf8))
					}
					FileHandle.standardError.write(Data("install for which, numbers separated by spaces, or all: ".utf8))
					let words = (readLine() ?? "").replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
					if !words.contains("all") {
						picked = words.compactMap { Int($0) }.filter { $0 >= 1 && $0 <= found.count }.map { found[$0 - 1] }
						guard !picked.isEmpty, picked.count == words.count else { return Base.fail("no host was picked, \(flags)", 2) }
					}
				}
			}
			for host in picked {
				let code = install(host, carried)
				if code != 0 { return code }
			}
			return 0
		case "status":
			guard let store = Index.open() else { return Base.fail("plugin: no store at \(Index.database)") }
			let installed = Dictionary(uniqueKeysWithValues: store.rows("SELECT host, version FROM hosts").map { ($0.text(0), $0.text(1)) })
			let root = Consent.root(FileManager.default.currentDirectoryPath) ?? FileManager.default.currentDirectoryPath
			let known = [full, initiator].contains { generated($0) != nil || Tools.installed($0, root) != nil }
			guard !installed.isEmpty || known else { return Base.fail("the slycbar plugin is not installed, run slybar plugin install") }
			if known {
				func word(_ held: Bool?) -> String { held.map { $0 ? "on" : "off" } ?? "unset" }
				for plugin in [full, initiator] {
					let here = switched(plugin, root + "/.claude/settings.local.json") ?? switched(plugin, root + "/.claude/settings.json")
					Base.say("\(plugin)  installed \(Tools.installed(plugin, root) ?? "nothing")  generated \(generated(plugin) ?? "nothing")  user \(word(switched(plugin, Base.claude + "/settings.json")))  project \(word(here)) in \(root)")
				}
				let stale = [full, initiator].compactMap { drift($0, root, carried) }
				guard stale.isEmpty else { return Base.fail(stale.joined(separator: "\n") + "\nrun slybar plugin install --claude") }
				Base.say("the slycbar plugin \(carried) is current for claude")
			}
			for host in hosts where host != "claude" {
				guard let version = installed[host] else { continue }
				guard version == carried else { return Base.fail("the plugin installed for \(host) is \(version), this checkout carries \(carried), run slybar plugin install --\(host)") }
				Base.say("the slycbar plugin \(carried) is current for \(host)")
			}
			return 0
		default:
			return Base.fail(usage, 2)
		}
	}
}

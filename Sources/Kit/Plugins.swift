import Foundation
import Store

extension Tools {
	public static let hosts = ["claude", "codex", "gemini", "opencode", "desktop", "chatgpt", "antigravity", "cursor"]
	static let light = "slycbar@slycbar"
	public static let full = "slyed@slycbar"
	static let initiator = "slyed-init@slycbar"
	static let retired = ["slycbar-init@slycbar"]
	/// The parts of Slyed a folder switches on one by one: each is its own plugin and carries only its hooks.
	public static let parts = ["graphs", "memory", "tasks"]
	public static func part(_ name: String) -> String { "slyed-\(name)@slycbar" }
	static var partPlugins: [String] { parts.map(part) }
	static let machineSkills: Set = ["slycbar", "space-n-resources"]
	static let abouts = [
		light: "slycbar: limits of every agent account on this Mac, the disk, cpu and memory guard and the resources skills",
		full: "Slyed: the skills and the slyed MCP server for Claude Code; its hooks come with the parts a folder switches on",
		part("graphs"): "Slyed graphs: the code index and the graph store, reached from the Grep hook",
		part("memory"): "Slyed memory: what the user ruled, recalled at session start and on each prompt",
		part("tasks"): "Slyed tasks: the board, the agents hand back, the review of plans, the push gate, the clear guard, the repeated call guard and the poll note",
		initiator: "Asks once whether Slyed is used in a folder; the slyed cli answers",
	]

	public static func folder(_ plugin: String) -> String {
		String(plugin.split(separator: "@").first ?? "")
	}

	static func side(_ plugin: String) -> Side {
		plugin == light ? .slycbar : .slyed
	}

	public static func version() -> String {
		var text = ""
		for skill in ((try? FileManager.default.contentsOfDirectory(atPath: Base.here + "/skills")) ?? []).sorted() {
			for file in ((try? FileManager.default.subpathsOfDirectory(atPath: Base.here + "/skills/" + skill)) ?? []).sorted() {
				text += Base.read(Base.here + "/skills/" + skill + "/" + file)
			}
		}
		let hooks = ([light, full, initiator] + partPlugins).map { (try? JSONSerialization.data(withJSONObject: Tools.hooks("claude", $0), options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? "" }.joined(separator: "\n")
		let sum = Base.run("/usr/bin/shasum", ["-a", "256"], input: text + hooks + "mcp slyed: review_open, review_status, review_wait, plan, run, ask, answer").out
		return "v2.0-" + sum.prefix(12)
	}

	static func skills(_ dir: String, _ side: Side) {
		let fm = FileManager.default
		try? fm.removeItem(atPath: dir + "/skills")
		try? fm.createDirectory(atPath: dir + "/skills", withIntermediateDirectories: true)
		for skill in (try? fm.contentsOfDirectory(atPath: Base.here + "/skills")) ?? [] where machineSkills.contains(skill) == (side == .slycbar) {
			try? fm.copyItem(atPath: Base.here + "/skills/" + skill, toPath: dir + "/skills/" + skill)
		}
	}

	static func hooks(_ host: String, _ plugin: String) -> Json {
		let side = side(plugin)
		if host == "claude" {
			func call(_ seconds: Int, _ args: [String] = ["guard"]) -> Json { ["type": "command", "command": side.bin, "args": args, "timeout": seconds] }
			if plugin == full { return [:] }
			if let name = parts.first(where: { part($0) == plugin }) {
				func call(_ seconds: Int) -> Json { ["type": "command", "command": side.bin, "args": ["guard", "--part", name], "timeout": seconds] }
				switch name {
				case "graphs": return ["PreToolUse": [["matcher": "Grep", "hooks": [call(5)]]]]
				case "memory": return ["SessionStart": [["hooks": [call(5)]]], "UserPromptSubmit": [["hooks": [call(10)]]], "Stop": [["hooks": [call(10)]]], "PreToolUse": [["matcher": "AskUserQuestion", "hooks": [call(10)]]]]
				default: return ["SessionStart": [["hooks": [call(5)]]], "UserPromptSubmit": [["hooks": [call(10)]]], "Stop": [["hooks": [call(10)]]], "SubagentStop": [["hooks": [call(5)]]],
					"PreToolUse": [["matcher": "Edit|Write|MultiEdit|NotebookEdit", "hooks": [call(5)]], ["matcher": "Bash|mcp__.*|Agent|Task", "hooks": [call(900)]], ["matcher": "SubagentHandback", "hooks": [call(5)]], ["matcher": "ExitPlanMode", "hooks": [call(5)]], ["matcher": "Grep", "hooks": [call(5)]]],
					"PostToolUse": [["matcher": "Edit|Write|MultiEdit|NotebookEdit", "hooks": [call(30)]], ["matcher": "Bash", "hooks": [call(5)]], ["matcher": "Read|WebFetch", "hooks": [call(5)]], ["matcher": "Agent|Task", "hooks": [call(5)]]],
					"PostToolUseFailure": [["matcher": "Edit|Write|MultiEdit|NotebookEdit|Bash|mcp__.*|Agent|Task|Grep", "hooks": [call(5)]]]]
				}
			}
			if plugin == initiator {
				let ask = call(10, ["guard", "--init"])
				return ["SessionStart": [["hooks": [ask]]], "UserPromptSubmit": [["hooks": [ask]]]]
			}
			if side == .slycbar {
				return ["UserPromptSubmit": [["hooks": [call(10)]]], "Stop": [["hooks": [call(10)]]],
					"PreToolUse": [["matcher": "Edit|Write|MultiEdit|NotebookEdit|Bash|mcp__.*|Agent|Task", "hooks": [call(5)]]],
					"PostToolUse": [["matcher": "Agent|Task", "hooks": [call(5)]]]]
			}
			return [:]
		}
		let gemini = host == "gemini"
		func call(_ seconds: Int) -> Json { ["type": "command", "command": side.bin + " guard", "timeout": gemini ? seconds * 1000 : seconds] }
		let write = gemini ? "write_file|replace" : "Edit|Write|apply_patch"
		let run = gemini ? "run_shell_command|mcp_.*" : "Bash|mcp__.*|Agent"
		if side == .slycbar {
			return [(gemini ? "BeforeTool" : "PreToolUse"): [["matcher": write + "|" + run, "hooks": [call(5)]]]]
		}
		return ["SessionStart": [["hooks": [call(5)]]],
			(gemini ? "BeforeTool" : "PreToolUse"): [["matcher": write, "hooks": [call(5)]], ["matcher": run, "hooks": [call(900)]]],
			(gemini ? "AfterTool" : "PostToolUse"): [["matcher": write, "hooks": [call(30)]], ["matcher": run, "hooks": [call(5)]]]]
	}

	public static func found(_ host: String) -> Bool {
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
				skip = ["slycbar", "slyed"].contains { trimmed == "[mcp_servers.\($0)]" || trimmed.hasPrefix("[mcp_servers.\($0).") }
			}
			if !skip {
				kept.append(line)
			}
		}
		var body = kept.joined(separator: "\n").trimmingCharacters(in: .newlines)
		if !body.isEmpty {
			body += "\n\n"
		}
		body += "[mcp_servers.slyed]\ncommand = " + Base.text([Side.slyed.bin]).dropFirst().dropLast() + "\nargs = [\"mcp\"]\n"
		try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		Base.write(path, body)
	}

	public static func merge(_ path: String, _ change: (inout Json) -> Void) -> Bool {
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

	static func plugins(_ dir: String, _ carried: String) {
		let fm = FileManager.default
		for old in [".claude-plugin/plugin.json", "hooks", ".mcp.json", "skills", "init"] {
			try? fm.removeItem(atPath: dir + "/" + old)
		}
		for plugin in [light, full, initiator] + partPlugins {
			let at = dir + "/" + folder(plugin)
			try? fm.removeItem(atPath: at)
			try? fm.createDirectory(atPath: at + "/.claude-plugin", withIntermediateDirectories: true)
			try? fm.createDirectory(atPath: at + "/hooks", withIntermediateDirectories: true)
			var manifest: Json = ["name": folder(plugin), "version": carried, "description": abouts[plugin] ?? "", "author": ["name": "Slytech"]]
			if plugin == light || plugin == full {
				skills(at, side(plugin))
				manifest["skills"] = "./skills/"
			}
			if plugin == full {
				Base.write(at + "/.mcp.json", Base.text(["mcpServers": ["slyed": ["command": Side.slyed.bin, "args": ["mcp"]]]] as Json, pretty: true))
			}
			Base.write(at + "/hooks/hooks.json", Base.text(["hooks": hooks("claude", plugin)] as Json, pretty: true))
			Base.write(at + "/.claude-plugin/plugin.json", Base.text(manifest, pretty: true))
		}
		try? fm.createDirectory(atPath: dir + "/.claude-plugin", withIntermediateDirectories: true)
		Base.write(dir + "/.claude-plugin/marketplace.json", Base.text(["name": "slycbar", "description": "The slycbar and Slyed plugins this checkout carries.", "owner": ["name": "Slytech"],
			"plugins": ([light, full, initiator] + partPlugins).map { ["name": folder($0), "description": abouts[$0] ?? "", "source": "./" + folder($0), "version": carried] as Json }] as Json, pretty: true))
	}

	static func claude(_ step: [String]) -> String? {
		let ran = Base.run("/bin/sh", ["-c", "claude plugin \"$@\" 2>&1", "claude"] + step)
		guard ran.code != 0 else { return nil }
		let said = ran.out.split(separator: "\n").last.map(String.init) ?? ""
		return "plugin: claude plugin \(step.joined(separator: " ")) exited \(ran.code)" + (said.isEmpty ? "" : ", " + said)
	}

	/// The folder of one part answers to one system switch: graphs to index, memory to memory, tasks to tasks.
	public static let systemOf = ["graphs": "index", "memory": "memory", "tasks": "tasks"]

	/// The parts a folder has on now: none until the folder is on, then every part whose system is not switched off.
	public static func on(_ root: String) -> [String] {
		guard let store = Index.open(), let found = store.rows("SELECT id, state FROM projects WHERE root = ?", [root]).first, found.text(1) == "on" else { return [] }
		let off = Set(store.rows("SELECT system FROM project_systems WHERE project_id = ? AND state = 'off'", [found.int(0)]).map { $0.text(0) })
		return parts.filter { !off.contains(systemOf[$0] ?? "") }
	}

	public static func switched(_ plugin: String, _ file: String) -> Bool? {
		(Base.json(file)["enabledPlugins"] as? Json)?[plugin] as? Bool
	}

	public static func enabled(_ plugin: String, _ root: String) -> Bool {
		switched(plugin, root + "/.claude/settings.local.json") ?? switched(plugin, root + "/.claude/settings.json") ?? switched(plugin, Base.claude + "/settings.json") ?? false
	}

	public static func installed(_ plugin: String, _ root: String) -> String? {
		let entries = (Base.json(Base.claude + "/plugins/installed_plugins.json")["plugins"] as? Json)?[plugin] as? [Json] ?? []
		return (entries.first { $0["projectPath"] as? String == root } ?? entries.first { $0["scope"] as? String == "user" })?["version"] as? String
	}

	public static func generated(_ plugin: String) -> String? {
		Base.json(Base.plugin + "/" + folder(plugin) + "/.claude-plugin/plugin.json")["version"] as? String
	}

	public static func drift(_ plugin: String, _ root: String, _ carried: String) -> String? {
		let held = installed(plugin, root), made = generated(plugin)
		guard held != carried || made != carried else { return nil }
		return "\(plugin) is installed as \(held ?? "nothing") and generated as \(made ?? "nothing") while this checkout carries \(carried)"
	}

	public static func scratch(_ env: [String: String], _ home: String, _ own: String) -> Bool {
		env["SLYCBAR_DB"] != nil && home == own
	}

	public static func owned(_ side: Side) -> [String] {
		side == .slycbar ? [light] : [full, initiator] + partPlugins
	}

	static func migrate() {
		let entries = (Base.json(Base.claude + "/plugins/installed_plugins.json")["plugins"] as? Json)?[light] as? [Json] ?? []
		for entry in entries where entry["scope"] as? String != "user" && (entry["version"] as? String ?? "").hasPrefix("v1.") {
			guard let path = entry["projectPath"] as? String, FileManager.default.fileExists(atPath: path) else { continue }
			Base.run("/bin/sh", ["-c", "claude plugin uninstall \"$0\" --scope \"$1\" 2>&1", light, entry["scope"] as? String ?? "local"], dir: path)
		}
		let roots = Index.open()?.rows("SELECT root FROM projects").map { $0.text(0) } ?? []
		for root in roots {
			for file in [root + "/.claude/settings.local.json", root + "/.claude/settings.json"] {
				guard let was = switched(light, file), switched(full, file) == nil else { continue }
				_ = merge(file) { all in
					var plugins = all["enabledPlugins"] as? Json ?? [:]
					plugins[full] = was
					plugins[light] = nil
					all["enabledPlugins"] = plugins
				}
			}
			// A folder that had the one plugin on keeps the parts it has on now: a plugin for each, on or off as the store says.
			for file in [root + "/.claude/settings.local.json", root + "/.claude/settings.json"] {
				guard let was = switched(full, file) else { continue }
				let held = on(root)
				_ = merge(file) { all in
					var plugins = all["enabledPlugins"] as? Json ?? [:]
					for name in parts where plugins[part(name)] == nil { plugins[part(name)] = was && held.contains(name) }
					all["enabledPlugins"] = plugins
				}
			}
		}
	}

	public static func install(_ host: String, _ carried: String, _ side: Side) -> Int32 {
		let fm = FileManager.default
		let server: Json = ["command": Side.slyed.bin, "args": ["mcp"]]
		switch host {
		case "claude":
			guard Base.run("claude", ["--version"]).code == 0 else { return Base.fail("claude is missing") }
			if side == .slyed { migrate() }
			plugins(Base.plugin, carried)
			var steps = [["marketplace", "add", Base.plugin], ["marketplace", "update", "slycbar"]]
			for plugin in owned(side) {
				steps += [["install", plugin, "--scope", "user"], ["update", plugin, "--scope", "user"]]
			}
			for step in steps {
				if let failed = claude(step) { return Base.fail(failed) }
			}
			let user = Base.claude + "/settings.json"
			if side == .slyed {
				for old in retired where (Base.json(Base.claude + "/plugins/installed_plugins.json")["plugins"] as? Json)?[old] != nil {
					_ = claude(["uninstall", old, "--scope", "user"])
				}
				for off in [full] + partPlugins where switched(off, user) != false {
					if let failed = claude(["disable", off, "--scope", "user"]) { return Base.fail(failed) }
				}
				if switched(initiator, user) != true, let failed = claude(["enable", initiator, "--scope", "user"]) { return Base.fail(failed) }
			} else if switched(light, user) != true, let failed = claude(["enable", light, "--scope", "user"]) { return Base.fail(failed) }
			if let stale = owned(side).compactMap({ drift($0, "", carried) }).first { return Base.fail("plugin: claude ran every step and \(stale)") }
			Base.say(side == .slyed
				? "installed \(full), \(initiator) and \(partPlugins.joined(separator: ", ")) \(carried) from \(Base.plugin): \(initiator) is on at user level, the others are off there and are switched on in a folder by slyed project on"
				: "installed \(light) \(carried) from \(Base.plugin): it is on at user level, slycbar plugin off --root <path> or --session <id> switches it off where it is not wanted")
			return 0
		case "codex", "chatgpt":
			skills(Base.home + "/.agents/" + side.rawValue, side)
			if side == .slyed { table(Base.home + "/.codex/config.toml") }
			let path = Base.home + "/.codex/hooks.json"
			let merged = merge(path) { all in
				var events = all["hooks"] as? Json ?? [:]
				for (event, groups) in hooks(host, owned(side)[0]) {
					let kept = (events[event] as? [Json] ?? []).filter { group in
						!(group["hooks"] as? [Json] ?? []).contains { ($0["command"] as? String ?? "").hasPrefix(side.bin + " ") || ($0["command"] as? String ?? "").hasPrefix(Base.home + "/.local/bin/slybar ") }
					}
					events[event] = kept + (groups as? [Json] ?? [])
				}
				all["hooks"] = events
			}
			guard merged else { return Base.fail("\(path) is not json and is left as it is") }
		case "gemini":
			guard Base.shell("command -v gemini") == 0 else { return Base.fail("gemini is missing") }
			let dir = Base.home + "/.slycbar/gemini-" + side.rawValue
			try? fm.createDirectory(atPath: dir + "/hooks", withIntermediateDirectories: true)
			skills(dir, side)
			Base.write(dir + "/hooks/hooks.json", Base.text(["hooks": hooks(host, owned(side)[0])] as Json, pretty: true))
			var manifest: Json = ["name": side.rawValue, "version": String(carried.dropFirst()), "description": abouts[owned(side)[0]] ?? ""]
			if side == .slyed { manifest["mcpServers"] = ["slyed": server] }
			Base.write(dir + "/gemini-extension.json", Base.text(manifest, pretty: true))
			Base.run("gemini", ["extensions", "uninstall", side.rawValue])
			guard Base.run("gemini", ["extensions", "install", dir, "--consent"]).code == 0 else { return Base.fail("gemini extensions install \(dir) failed") }
		case "opencode":
			let dir = Base.home + "/.config/opencode"
			skills(dir + "/" + side.rawValue, side)
			guard side == .slyed else { break }
			let path = dir + (fm.fileExists(atPath: dir + "/opencode.json") || !fm.fileExists(atPath: dir + "/opencode.jsonc") ? "/opencode.json" : "/opencode.jsonc")
			let merged = merge(path) { all in
				var mcp = all["mcp"] as? Json ?? [:]
				var servers = mcp["servers"] as? Json ?? [:]
				servers["slycbar"] = nil
				servers["slyed"] = ["type": "local", "command": [Side.slyed.bin, "mcp"]] as Json
				mcp["servers"] = servers
				all["mcp"] = mcp
			}
			guard merged else { return Base.fail("\(path) is not plain json and is left as it is, add mcp.servers.slyed there by hand") }
		case "desktop", "antigravity":
			if host == "antigravity" { skills(Base.home + "/.gemini/config/" + side.rawValue, side) }
			guard side == .slyed else { break }
			let path = host == "desktop" ? Base.home + "/Library/Application Support/Claude/claude_desktop_config.json" : Base.home + "/.gemini/config/mcp_config.json"
			let merged = merge(path) { all in
				var servers = all["mcpServers"] as? Json ?? [:]
				servers["slycbar"] = nil
				servers["slyed"] = server
				all["mcpServers"] = servers
			}
			guard merged else { return Base.fail("\(path) is not json and is left as it is") }
		case "cursor":
			let dir = Base.home + "/.cursor/plugins/local/" + side.rawValue
			try? fm.createDirectory(atPath: dir + "/.cursor-plugin", withIntermediateDirectories: true)
			skills(dir, side)
			Base.write(dir + "/.cursor-plugin/plugin.json", Base.text(["name": side.rawValue, "displayName": side.rawValue, "version": String(carried.dropFirst()), "description": abouts[owned(side)[0]] ?? "", "author": ["name": "Slytech"]] as Json, pretty: true))
			if side == .slyed { Base.write(dir + "/mcp.json", Base.text(["mcpServers": ["slyed": server]] as Json, pretty: true)) }
		default:
			return Base.fail("no host is \(host)", 2)
		}
		guard Index.open()?.exec("INSERT INTO hosts (host, version, at) VALUES (?, ?, ?) ON CONFLICT (host) DO UPDATE SET version = excluded.version, at = excluded.at", [side.rawValue + ":" + host, carried, Tasks.stamp()]) == true else { return Base.fail("plugin: no store at \(Index.database)") }
		Base.say("installed \(side.rawValue) \(carried) for \(host)")
		return 0
	}
}

import Foundation
import Kit
import Store

extension Tools {
	public static let full = "slyed@slycbar"
	static let initiator = "slyed-init@slycbar"
	static let retired = ["slycbar-init@slycbar"]
	/// The parts of Slyed a folder switches on one by one: each is its own plugin and carries only its hooks.
	public static let parts = ["graphs", "memory", "tasks"]
	public static func part(_ name: String) -> String { "slyed-\(name)@slycbar" }
	static var partPlugins: [String] { parts.map(part) }

	/// The version of the Slyed plugins this checkout carries.
	public static func version() -> String {
		version(Core.suite)
	}

	/// The folder of one part answers to one system switch: graphs to index, memory to memory, tasks to tasks.
	public static let systemOf = ["graphs": "index", "memory": "memory", "tasks": "tasks"]

	/// The parts a folder has on now: none until the folder is on, then every part whose system is not switched off.
	public static func on(_ root: String) -> [String] {
		guard let store = Index.open(), let found = store.rows("SELECT id, state FROM projects WHERE root = ?", [root]).first, found.text(1) == "on" else { return [] }
		let off = Set(store.rows("SELECT system FROM project_systems WHERE project_id = ? AND state = 'off'", [found.int(0)]).map { $0.text(0) })
		return parts.filter { !off.contains(systemOf[$0] ?? "") }
	}

	static func migrate() {
		let entries = (Base.json(Base.claude + "/plugins/installed_plugins.json")["plugins"] as? Json)?[Side.slycbar.plugin] as? [Json] ?? []
		for entry in entries where entry["scope"] as? String != "user" && (entry["version"] as? String ?? "").hasPrefix("v1.") {
			guard let path = entry["projectPath"] as? String, FileManager.default.fileExists(atPath: path) else { continue }
			Base.run("/bin/sh", ["-c", "claude plugin uninstall \"$0\" --scope \"$1\" 2>&1", Side.slycbar.plugin, entry["scope"] as? String ?? "local"], dir: path)
		}
		let roots = Index.open()?.rows("SELECT root FROM projects").map { $0.text(0) } ?? []
		for root in roots {
			for file in [root + "/.claude/settings.local.json", root + "/.claude/settings.json"] {
				guard let was = switched(Side.slycbar.plugin, file), switched(full, file) == nil else { continue }
				_ = merge(file) { all in
					var plugins = all["enabledPlugins"] as? Json ?? [:]
					plugins[full] = was
					plugins[Side.slycbar.plugin] = nil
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
}

extension Core {
	/// The Slyed plugins: the skills and the mcp server in slyed, the question of slyed-init, and a plugin with the hooks of each part.
	public static let suite = Suite(side: .slyed, plugins: [Tools.full, Tools.initiator] + Tools.partPlugins,
		abouts: [
			Tools.full: "Slyed: the skills and the slyed MCP server for Claude Code; its hooks come with the parts a folder switches on",
			Tools.part("graphs"): "Slyed graphs: the code index and the graph store, reached from the Grep hook",
			Tools.part("memory"): "Slyed memory: what the user ruled, recalled at session start and on each prompt",
			Tools.part("tasks"): "Slyed tasks: the board, the agents hand back, the review of plans, the push gate, the clear guard, the repeated call guard and the poll note",
			Tools.initiator: "Asks once whether Slyed is used in a folder; the slyed cli answers",
		],
		skills: [Tools.full: { !["slycbar", "space-n-resources"].contains($0) }], hooks: hooks,
		server: ("slyed", "review_open, review_status, review_wait, plan, run, ask, answer"), retired: Tools.retired,
		on: [Tools.initiator], off: [Tools.full] + Tools.partPlugins, before: Tools.migrate,
		done: { "installed \(Tools.full), \(Tools.initiator) and \(Tools.partPlugins.joined(separator: ", ")) \($0) from \(Base.plugin): \(Tools.initiator) is on at user level, the others are off there and are switched on in a folder by slyed project on" })

	private static func hooks(_ host: String, _ plugin: String) -> Json {
		let bin = Side.slyed.bin
		if host == "claude" {
			if let name = Tools.parts.first(where: { Tools.part($0) == plugin }) {
				func call(_ seconds: Int) -> Json { ["type": "command", "command": bin, "args": ["guard", "--part", name], "timeout": seconds] }
				switch name {
				case "graphs": return ["PreToolUse": [["matcher": "Grep", "hooks": [call(5)]]]]
				case "memory": return ["SessionStart": [["hooks": [call(5)]]], "UserPromptSubmit": [["hooks": [call(10)]]], "Stop": [["hooks": [call(10)]]], "PreToolUse": [["matcher": "AskUserQuestion", "hooks": [call(10)]]]]
				default: return ["SessionStart": [["hooks": [call(5)]]], "UserPromptSubmit": [["hooks": [call(10)]]], "Stop": [["hooks": [call(10)]]], "SubagentStop": [["hooks": [call(5)]]],
					"PreToolUse": [["matcher": "Edit|Write|MultiEdit|NotebookEdit", "hooks": [call(5)]], ["matcher": "Bash|mcp__.*|Agent|Task", "hooks": [call(900)]], ["matcher": "SubagentHandback", "hooks": [call(5)]], ["matcher": "ExitPlanMode", "hooks": [call(5)]], ["matcher": "Grep", "hooks": [call(5)]]],
					"PostToolUse": [["matcher": "Edit|Write|MultiEdit|NotebookEdit", "hooks": [call(30)]], ["matcher": "Bash", "hooks": [call(5)]], ["matcher": "Read|WebFetch", "hooks": [call(5)]], ["matcher": "Agent|Task", "hooks": [call(5)]]],
					"PostToolUseFailure": [["matcher": "Edit|Write|MultiEdit|NotebookEdit|Bash|mcp__.*|Agent|Task|Grep", "hooks": [call(5)]]]]
				}
			}
			if plugin == Tools.initiator {
				let ask: Json = ["type": "command", "command": bin, "args": ["guard", "--init"], "timeout": 10]
				return ["SessionStart": [["hooks": [ask]]], "UserPromptSubmit": [["hooks": [ask]]]]
			}
			return [:]
		}
		let gemini = host == "gemini"
		func call(_ seconds: Int) -> Json { ["type": "command", "command": bin + " guard", "timeout": gemini ? seconds * 1000 : seconds] }
		let write = gemini ? "write_file|replace" : "Edit|Write|apply_patch"
		let run = gemini ? "run_shell_command|mcp_.*" : "Bash|mcp__.*|Agent"
		return ["SessionStart": [["hooks": [call(5)]]],
			(gemini ? "BeforeTool" : "PreToolUse"): [["matcher": write, "hooks": [call(5)]], ["matcher": run, "hooks": [call(900)]]],
			(gemini ? "AfterTool" : "PostToolUse"): [["matcher": write, "hooks": [call(30)]], ["matcher": run, "hooks": [call(5)]]]]
	}
}

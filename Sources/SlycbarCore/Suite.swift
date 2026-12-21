import Foundation
import Kit

extension SlycbarCore {
	/// The slycbar plugin: the skills slycbar and space-n-resources and the machine guard, with no mcp server.
	public static let suite = Suite(side: .slycbar, plugins: [Side.slycbar.plugin],
		abouts: [Side.slycbar.plugin: "slycbar: limits of every agent account on this Mac, the disk, cpu and memory guard and the resources skills"],
		skills: [Side.slycbar.plugin: { ["slycbar", "space-n-resources"].contains($0) }], hooks: hooks, on: [Side.slycbar.plugin],
		done: { "installed \(Side.slycbar.plugin) \($0) from \(Base.plugin): it is on at user level, slycbar plugin off --root <path> or --session <id> switches it off where it is not wanted" })

	private static func hooks(_ host: String, _ plugin: String) -> Json {
		let bin = Side.slycbar.bin
		if host == "claude" {
			func call(_ seconds: Int) -> Json { ["type": "command", "command": bin, "args": ["guard"], "timeout": seconds] }
			return ["UserPromptSubmit": [["hooks": [call(10)]]], "Stop": [["hooks": [call(10)]]],
				"PreToolUse": [["matcher": "Edit|Write|MultiEdit|NotebookEdit|Bash|mcp__.*|Agent|Task", "hooks": [call(5)]]],
				"PostToolUse": [["matcher": "Agent|Task", "hooks": [call(5)]]]]
		}
		let gemini = host == "gemini"
		func call(_ seconds: Int) -> Json { ["type": "command", "command": bin + " guard", "timeout": gemini ? seconds * 1000 : seconds] }
		let write = gemini ? "write_file|replace" : "Edit|Write|apply_patch"
		let run = gemini ? "run_shell_command|mcp_.*" : "Bash|mcp__.*|Agent"
		return [(gemini ? "BeforeTool" : "PreToolUse"): [["matcher": write + "|" + run, "hooks": [call(5)]]]]
	}

	/// install and status are the plugin command of Kit; on and off switch the slycbar plugin in a folder or a session.
	static func plugin(_ args: [String]) -> Int32 {
		guard args.first == "on" || args.first == "off" else { return Tools.plugin(args, suite, more: "|on|off [--root path] [--session id]") }
		let (named, _) = Base.options(Array(args.dropFirst()))
		if let sid = named["session"] { return Side.session(.slycbar, sid, on: args[0] == "on") }
		let folder = named["root"].map(Base.absolute) ?? FileManager.default.currentDirectoryPath
		return Side.folder(.slycbar, Base.root(folder) ?? folder, on: args[0] == "on")
	}
}

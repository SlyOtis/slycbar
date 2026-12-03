import Foundation
import Space

enum Guard {
	static func run() -> Int32 {
		let input = Base.parse(String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)) ?? [:]
		let named = input["hook_event_name"] as? String ?? ""
		let gemini = named == "BeforeTool" || named == "AfterTool"
		let event = named == "BeforeTool" ? "PreToolUse" : named == "AfterTool" ? "PostToolUse" : named
		func deny(_ reason: String) -> String {
			Base.text((gemini ? ["decision": "deny", "reason": reason] : ["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason]]) as Json)
		}
		let tool = input["tool_name"] as? String ?? ""
		let sid = input["session_id"] as? String ?? ""
		let cwd = input["cwd"] as? String ?? ""
		let fields = input["tool_input"] as? Json ?? [:]
		let path = fields["file_path"] as? String ?? fields["notebook_path"] as? String ?? ""
		var texts = [fields["content"], fields["new_string"], fields["new_source"]].compactMap { $0 as? String }
		texts += (fields["edits"] as? [Json] ?? []).compactMap { $0["new_string"] as? String }
		let bytes = texts.reduce(0) { $0 + $1.utf8.count }
		if !gemini, event == "SessionStart" || event == "UserPromptSubmit" || event == "Stop" || (event == "PreToolUse" && tool == "AskUserQuestion") {
			if let said = Context.hook(event, tool, input, Memory.hook(event, input)) {
				Base.say(said)
			}
			guard event == "SessionStart" else { return 0 }
		}
		if event == "PreToolUse", tool == "ExitPlanMode", let reason = Review.gate(sid) {
			Base.say(deny(reason))
			return 0
		}
		if event == "PreToolUse" {
			guard let checks = Space.check(path: path.isEmpty ? Base.home : path, bytes: bytes) else { return Base.fail("slybar guard: the machine could not be read") }
			let over = checks.filter { $0.over }.map { c in
				c.name == "disk" ? "disk \(c.value)M free (limit \(c.limit)M)" : "\(c.name) \(c.value)% used (limit \(c.limit)%)"
			}.joined(separator: ", ")
			if !over.isEmpty {
				if !path.isEmpty, checks.contains(where: { $0.name == "disk" && $0.over }) {
					let reason = "slybar guard: writing \(path) is refused, \(over). Nothing is written until space is freed: run slybar space candidates | slybar space free and hand its groups to the user."
					Base.say(deny(reason))
					return 0
				}
				let told = (Base.env["TMPDIR"] ?? "/tmp") + "/space-n-resources.told." + (sid.isEmpty ? "none" : sid)
				let minutes = Double(Base.env["SPACE_TOLD_MIN"] ?? "") ?? 10
				if Base.now - Base.modified(told) > minutes * 60 {
					Base.write(told, "")
					let context = "slybar guard: the machine is over its limit, \(over). Before starting more work run slybar space running | slybar space free for what can be killed and slybar space candidates | slybar space free for what frees storage, and hand the groups to the user as the space-n-resources skill says."
					Base.say(Base.text(["hookSpecificOutput": ["hookEventName": named, "additionalContext": context]] as Json))
				}
			}
			if !path.isEmpty {
				Review.snap(sid, path, nil)
				return 0
			}
		}
		if event == "PostToolUse", let said = Context.hook(event, tool, input, nil) {
			Base.say(said)
		}
		if event == "PostToolUse", !path.isEmpty {
			Review.snap(sid, path, Review.why(input["transcript_path"] as? String ?? "", input["tool_use_id"] as? String ?? "", path))
			return 0
		}
		guard !sid.isEmpty else { return 0 }
		_ = Space.run(["log", event, tool.isEmpty ? "session" : tool, sid, cwd])
		return 0
	}
}

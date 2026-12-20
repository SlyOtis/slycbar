import Foundation
import Kit
import Space

extension Guard {
	static func machine() -> Int32 {
		let input = Base.parse(String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)) ?? [:]
		let sid = input["session_id"] as? String ?? ""
		guard !Side.silent(.slycbar, sid) else { return 0 }
		let started = Base.now
		let named = input["hook_event_name"] as? String ?? ""
		let gemini = named == "BeforeTool" || named == "AfterTool"
		let event = named == "BeforeTool" ? "PreToolUse" : named == "AfterTool" ? "PostToolUse" : named
		let tool = input["tool_name"] as? String ?? ""
		let cwd = input["cwd"] as? String ?? ""
		let here = cwd.isEmpty ? FileManager.default.currentDirectoryPath : cwd
		let fields = input["tool_input"] as? Json ?? [:]
		let agent = input["agent_id"] as? String ?? ""
		func deny(_ reason: String) -> String {
			Base.text((gemini ? ["decision": "deny", "reason": reason] : ["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason]]) as Json)
		}
		defer {
			if !sid.isEmpty {
				_ = Space.run(["log", event, tool.isEmpty ? "session" : tool, sid, cwd])
			}
		}
		switch event {
		case "PreToolUse":
			let path = fields["file_path"] as? String ?? fields["notebook_path"] as? String ?? ""
			let wrote = !path.isEmpty && tool != "Read"
			var notes: [String] = []
			let again = repeated(sid, agent, tool, fields, false)
			if let reason = again.deny {
				Base.say(deny(reason))
				return 0
			}
			if let warn = again.warn { notes.append(warn) }
			if tool == "Bash", let note = polls(fields) { notes.append(note) }
			var texts = [fields["content"], fields["new_string"], fields["new_source"]].compactMap { $0 as? String }
			texts += (fields["edits"] as? [Json] ?? []).compactMap { $0["new_string"] as? String }
			let bytes = texts.reduce(0) { $0 + $1.utf8.count }
			if let checks = deadline(patience - (Base.now - started), nil as [Space.Check]?, { Space.check(path: path.isEmpty ? Base.home : path, bytes: bytes) }) {
				let over = checks.filter { $0.over }.map { c in
					c.name == "disk" ? "disk \(c.value)M free (limit \(c.limit)M)" : "\(c.name) \(c.value)% used (limit \(c.limit)%)"
				}.joined(separator: ", ")
				if !over.isEmpty {
					let floor = Int(Base.env["SPACE_HARD_FLOOR_MB"] ?? "") ?? 512
					if wrote, checks.contains(where: { $0.name == "disk" && $0.value < floor }) {
						Base.say(deny("slycbar guard: writing \(path) is refused, \(over), under the hard floor of \(floor)M. Nothing is written until space is freed; the space-n-resources skill says what can go."))
						return 0
					}
					let told = (Base.env["TMPDIR"] ?? "/tmp") + "/space-n-resources.told." + (sid.isEmpty ? "none" : sid)
					if !FileManager.default.fileExists(atPath: told) {
						Base.write(told, "")
						notes.append("slycbar guard: the machine is over its limit, \(over). The space-n-resources skill says what can go.")
					}
				}
			}
			if !notes.isEmpty {
				Base.say(Base.text(["hookSpecificOutput": ["hookEventName": named, "additionalContext": notes.joined(separator: "\n\n")]] as Json))
			}
		case "PostToolUseFailure":
			if let hint = repeated(sid, agent, tool, fields, true).warn {
				Base.say(Base.text(["hookSpecificOutput": ["hookEventName": "PostToolUseFailure", "additionalContext": hint]] as Json))
			}
		case "UserPromptSubmit", "Stop", "PostToolUse":
			if let said = Context.hook(event, tool, input, nil, compacts: Consent.state(here) == "on", tasks: Consent.allows(here, "tasks")) {
				Base.say(said)
			}
		default:
			break
		}
		return 0
	}
}

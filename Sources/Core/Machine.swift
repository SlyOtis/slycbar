import Foundation
import Kit
import Space

public enum Side: String {
	case slycbar, slyed

	var other: Side { self == .slycbar ? .slyed : .slycbar }
	var plugin: String { self == .slycbar ? "slycbar@slycbar" : "slyed@slycbar" }
	var bin: String { Base.home + "/.local/bin/" + rawValue }

	static let machine: Set = ["open", "state", "refresh", "use", "login", "forget", "resources", "scan", "diagnose", "free", "warp", "impact", "widget", "agents", "statusline", "space", "subscriptions"]

	static func of(_ command: String) -> Side? {
		machine.contains(command) ? .slycbar : ["", "guard", "install", "plugin", "settings", "help", "--help", "-h"].contains(command) ? nil : .slyed
	}

	static func off(_ side: Side, _ sid: String) -> String {
		Base.cache + "/off/" + side.rawValue + "/" + sid
	}

	static func silent(_ side: Side, _ sid: String) -> Bool {
		!sid.isEmpty && FileManager.default.fileExists(atPath: off(side, sid))
	}

	static func session(_ side: Side, _ sid: String, on: Bool) -> Int32 {
		guard !sid.isEmpty else { return Base.fail("--session takes a session id", 2) }
		let file = off(side, sid)
		if on {
			try? FileManager.default.removeItem(atPath: file)
		} else {
			try? FileManager.default.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
			Base.write(file, "")
		}
		Base.say("\(side.rawValue) is \(on ? "on" : "off") for session \(sid); its hooks \(on ? "run again" : "return at once") from the next event")
		return 0
	}

	static func folder(_ side: Side, _ root: String, on: Bool) -> Int32 {
		let path = root + "/.claude/settings.local.json"
		let merged = Tools.merge(path) { all in
			var plugins = all["enabledPlugins"] as? Json ?? [:]
			plugins[side.plugin] = on
			all["enabledPlugins"] = plugins
		}
		guard merged else { return Base.fail("\(path) is not json and is left as it is") }
		Base.say("\(side.plugin) is \(on ? "on" : "off") in \(root); /reload-plugins applies it to a running session")
		return 0
	}

	static func forward(_ side: Side, _ args: [String]) -> Int32 {
		let own = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().path
		let fm = FileManager.default
		guard let target = [own + "/" + side.rawValue, side.bin].first(where: fm.isExecutableFile) else {
			return Base.fail("\(args.first ?? "") is a \(side.rawValue) command and \(side.rawValue) is not installed, run \(side.rawValue) install from the checkout")
		}
		if URL(fileURLWithPath: CommandLine.arguments[0]).lastPathComponent == "slybar" {
			FileHandle.standardError.write(Data("slybar is now two clis, run \(side.rawValue) \(args.first ?? "")\n".utf8))
		}
		let argv = ([target] + args).map { strdup($0) } + [nil]
		execv(target, argv)
		return Base.fail("\(target) did not start")
	}
}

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
			if tool == "Bash", let reason = polls(fields) {
				Base.say(deny(reason))
				return 0
			}
			var texts = [fields["content"], fields["new_string"], fields["new_source"]].compactMap { $0 as? String }
			texts += (fields["edits"] as? [Json] ?? []).compactMap { $0["new_string"] as? String }
			let bytes = texts.reduce(0) { $0 + $1.utf8.count }
			if let checks = deadline(patience - (Base.now - started), nil as [Space.Check]?, { Space.check(path: path.isEmpty ? Base.home : path, bytes: bytes) }) {
				let over = checks.filter { $0.over }.map { c in
					c.name == "disk" ? "disk \(c.value)M free (limit \(c.limit)M)" : "\(c.name) \(c.value)% used (limit \(c.limit)%)"
				}.joined(separator: ", ")
				if !over.isEmpty {
					if wrote, checks.contains(where: { $0.name == "disk" && $0.over }) {
						Base.say(deny("slycbar guard: writing \(path) is refused, \(over). Nothing is written until space is freed: run slycbar space candidates | slycbar space free and hand its groups to the user."))
						return 0
					}
					let told = (Base.env["TMPDIR"] ?? "/tmp") + "/space-n-resources.told." + (sid.isEmpty ? "none" : sid)
					let minutes = Double(Base.env["SPACE_TOLD_MIN"] ?? "") ?? 10
					if Base.now - Base.modified(told) > minutes * 60 {
						Base.write(told, "")
						notes.append("slycbar guard: the machine is over its limit, \(over). Before starting more work run slycbar space running | slycbar space free for what can be killed and slycbar space candidates | slycbar space free for what frees storage, and hand the groups to the user as the space-n-resources skill says.")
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
			if let said = Context.hook(event, tool, input, nil, compacts: Consent.state(here) == "on") {
				Base.say(said)
			}
		default:
			break
		}
		return 0
	}
}

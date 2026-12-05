import Foundation
import Space

enum Guard {
	static let writes = ["Edit", "Write", "MultiEdit", "NotebookEdit"]
	static let patience = 3.0

	final class Held<T>: @unchecked Sendable {
		var value: T
		var late = false
		let lock = NSLock()
		init(_ value: T) { self.value = value }
	}

	static func deadline<T>(_ seconds: Double, _ late: T, _ work: @escaping () -> T) -> T {
		let held = Held(late)
		let done = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			let value = work()
			held.lock.lock()
			if !held.late { held.value = value }
			held.lock.unlock()
			done.signal()
		}
		if done.wait(timeout: .now() + max(0.05, seconds)) == .timedOut {
			held.lock.lock()
			held.late = true
			held.lock.unlock()
		}
		held.lock.lock()
		defer { held.lock.unlock() }
		return held.value
	}

	static func repeated(_ sid: String, _ agent: String, _ tool: String, _ fields: Json) -> (deny: String?, warn: String?) {
		guard !sid.isEmpty, !tool.isEmpty, let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]) else { return (nil, nil) }
		let key = Compress.fnv(tool + " " + String(decoding: data, as: UTF8.self))
		let folder = Base.cache + "/guard"
		let file = folder + "/" + sid + (agent.isEmpty ? "" : "." + agent) + ".calls"
		try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		let held = Array((Base.read(file).split(separator: "\n").map(String.init) + [key]).suffix(20))
		Base.write(file, held.joined(separator: "\n"))
		let same = held.reversed().prefix { $0 == key }.count
		if same >= 5 { return ("slybar guard: \(tool) has run \(same) times in a row with the same input and the loop is stuck. Change the approach, or hand back with partial: and what remains.", nil) }
		if same >= 3 { return (nil, "slybar guard: \(tool) has run \(same) times in a row with the same input; the same call gives the same answer.") }
		return (nil, nil)
	}

	static let sleeps = Compress.re(#"\bsleep\s+([0-9]+(\.[0-9]+)?)"#)
	static let loops = Compress.re(#"\b(until|while)\b[\s\S]*\bsleep\b"#)

	static func polls(_ fields: Json) -> String? {
		guard let command = fields["command"] as? String, fields["run_in_background"] as? Bool != true else { return nil }
		let bare = Compress.swap(Compress.quotes, command, "''")
		let found = sleeps.matches(in: bare, range: NSRange(bare.startIndex..., in: bare))
		let seconds: [Double] = found.compactMap { one in Range(one.range(at: 1), in: bare).flatMap { Double(String(bare[$0])) } }
		let long = seconds.contains { $0 >= 5 }
		guard long || Compress.hit(loops, bare) else { return nil }
		return "slybar guard: this command polls. A wait is the command itself with run_in_background, whose notification arrives when it ends, or slybar agents wait <agent> <working|blocked|idle> for a session; a sleep or a loop around one burns the window doing nothing."
	}

	static func fence(_ path: String) -> String? {
		let fm = FileManager.default
		var dir = (path as NSString).deletingLastPathComponent
		while dir.count > 1, !fm.fileExists(atPath: dir) {
			dir = (dir as NSString).deletingLastPathComponent
		}
		let found = Base.run("/usr/bin/git", ["-C", dir, "rev-parse", "--show-toplevel", "--git-common-dir", "--abbrev-ref", "HEAD"])
		let said = found.out.split(separator: "\n").map(String.init)
		guard found.code == 0, said.count == 3 else { return nil }
		func real(_ at: String) -> String { URL(fileURLWithPath: at).resolvingSymlinksInPath().path }
		let top = real(said[0])
		let common = real(said[1].hasPrefix("/") ? said[1] : dir + "/" + said[1])
		let primary = (common as NSString).deletingLastPathComponent
		let branch = said[2]
		guard common.hasSuffix("/.git"), primary != top, branch != "HEAD" else { return nil }
		let database = Index.database(primary)
		guard fm.fileExists(atPath: database), let store = Store(database) else { return nil }
		let scope = store.rows("SELECT s.value FROM task_fields t JOIN task_fields s ON s.task_id = t.task_id AND s.key = 'scope' WHERE t.key = 'tree' AND t.value = ?", [branch])
			.flatMap { $0.text(0).filter { !"[]\"' ".contains($0) }.split(separator: ",").map(String.init) }
		guard !scope.isEmpty else { return nil }
		let full = real(dir) + "/" + (path as NSString).lastPathComponent
		let rel = full.hasPrefix(top + "/") ? String(full.dropFirst(top.count + 1)) : path
		guard !rel.hasPrefix(".claude/"), !rel.hasPrefix("test/"), !Tasks.owned(scope, rel) else { return nil }
		return "slybar guard: \(rel) is outside the scope of the tasks on \(branch): \(scope.joined(separator: ", ")). It is not written here; hand it back as a needs: line in your report."
	}

	static func budget(_ input: Json) -> String? {
		let log = input["transcript_path"] as? String ?? ""
		guard !log.isEmpty else { return nil }
		let folder = (log as NSString).deletingPathExtension + "/subagents"
		let live = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { name in
			guard name.hasSuffix(".meta.json"), Base.json(folder + "/" + name)["finished"] as? Bool != true else { return false }
			return Base.now - Base.modified(folder + "/" + name.replacingOccurrences(of: ".meta.json", with: ".jsonl")) < 7200
		}.count
		let five = (((Base.json(Base.tray + "/usage.json")[Accounts.active()] as? Json)?["five"] as? Json)?["pct"] as? NSNumber)?.doubleValue ?? 0
		guard live > 6 || five >= 85 else { return nil }
		return "\(live) agents in flight, 5 h window at \(Int(five))%: wait for one to return"
	}

	static func plain(_ pattern: String) -> String? {
		var name = pattern
		if name.hasPrefix("\\b") { name.removeFirst(2) }
		if name.hasSuffix("\\b") { name.removeLast(2) }
		for lead in ["func ", "fn "] where name.hasPrefix(lead) { name.removeFirst(lead.count) }
		guard name.count >= 4, name.first?.isNumber == false, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else { return nil }
		return name
	}

	static func orient(_ fields: Json, _ cwd: String) -> String? {
		guard let name = plain(fields["pattern"] as? String ?? "") else { return nil }
		let given = fields["path"] as? String ?? ""
		guard let root = Memory.root(given.hasPrefix("/") && FileManager.default.fileExists(atPath: given) ? (given as NSString).deletingLastPathComponent : cwd) else { return nil }
		let database = Index.database(root)
		guard FileManager.default.fileExists(atPath: database), let store = Store(database) else { return nil }
		let defs = store.rows("SELECT f.path, s.line FROM symbols s JOIN files f ON f.id = s.file_id WHERE s.name = ? ORDER BY f.path, s.line LIMIT 6", [name])
		guard !defs.isEmpty else { return nil }
		let refs = store.rows("SELECT count(*) FROM refs WHERE name = ?", [name]).first?.int(0) ?? 0
		return "slybar index already knows \(name): defined at " + defs.map { "\($0.text(0)):\($0.int(1))" }.joined(separator: ", ") + "; \(refs) references. slybar index find \(name) lists every definition and reference with what encloses it; slybar index uses \(name) what reaches it."
	}

	static let reportLine = Compress.re(#"^\s*#\d+\s+\S+.*\(slybar tasks report[^)]*\)"#, [.anchorsMatchLines])
	static let notLooked = Compress.re(#"^\s*not looked:"#, [.anchorsMatchLines, .caseInsensitive])

	static func handback(_ text: String) -> String? {
		let words = text.split(whereSeparator: { $0.isWhitespace }).count
		var missing: [String] = []
		if words > 80, !Compress.hit(reportLine, text) { missing.append("the `#<id> <state> … (slybar tasks report …)` line") }
		if !Compress.hit(notLooked, text) { missing.append("a `not looked:` line") }
		guard !missing.isEmpty else { return nil }
		return "slybar guard: the report is \(words) words and lacks " + missing.joined(separator: " and ") + ". Hand back short: the `#<id> <state> <sentence> (slybar tasks report <id> put …)` line, `not looked:` with what was not read, and nothing the diff, the report and the transcript already carry."
	}

	static func working(_ input: Json) -> Bool {
		if !(Base.env["SLYCBAR_AGENT"] ?? "").isEmpty { return true }
		let agent = input["agent_id"] as? String ?? ""
		return !agent.isEmpty && !(Tasks.store()?.rows("SELECT 1 FROM task_fields WHERE key = 'session' AND value = ?", [agent]).isEmpty ?? true)
	}

	static func last(_ log: String) -> String {
		guard let handle = FileHandle(forReadingAtPath: log) else { return "" }
		defer { handle.closeFile() }
		let size = handle.seekToEndOfFile()
		handle.seek(toFileOffset: size > 262_144 ? size - 262_144 : 0)
		for line in String(decoding: handle.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").reversed() where line.contains("\"assistant\"") {
			guard let content = (Base.parse(String(line))?["message"] as? Json)?["content"] as? [Json] else { continue }
			if let handed = content.first(where: { $0["name"] as? String == "SubagentHandback" }) { return (handed["input"] as? Json)?["message"] as? String ?? "" }
			let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
			if !text.isEmpty { return text }
		}
		return ""
	}

	static func run() -> Int32 {
		let started = Base.now
		let input = Base.parse(String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)) ?? [:]
		let named = input["hook_event_name"] as? String ?? ""
		let gemini = named == "BeforeTool" || named == "AfterTool"
		let event = named == "BeforeTool" ? "PreToolUse" : named == "AfterTool" ? "PostToolUse" : named
		func deny(_ reason: String) -> String {
			Base.text((gemini ? ["decision": "deny", "reason": reason] : ["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason]]) as Json)
		}
		func left() -> Double { patience - (Base.now - started) }
		let tool = input["tool_name"] as? String ?? ""
		let sid = input["session_id"] as? String ?? ""
		let cwd = input["cwd"] as? String ?? ""
		let fields = input["tool_input"] as? Json ?? [:]
		let path = fields["file_path"] as? String ?? fields["notebook_path"] as? String ?? ""
		let wrote = !path.isEmpty && tool != "Read"
		var texts = [fields["content"], fields["new_string"], fields["new_source"]].compactMap { $0 as? String }
		texts += (fields["edits"] as? [Json] ?? []).compactMap { $0["new_string"] as? String }
		let bytes = texts.reduce(0) { $0 + $1.utf8.count }
		if event == "SubagentStop" {
			guard input["stop_hook_active"] as? Bool != true, working(input) else { return 0 }
			let said = input["last_assistant_message"] as? String ?? last(input["agent_transcript_path"] as? String ?? "")
			if !said.isEmpty, let reason = handback(said) {
				Base.say(Base.text(["decision": "block", "reason": reason] as Json))
			}
			return 0
		}
		let here = cwd.isEmpty ? FileManager.default.currentDirectoryPath : cwd
		let extras = Consent.allows(here, "guard")
		if !gemini, event == "SessionStart" || event == "UserPromptSubmit" || event == "Stop" || (event == "PreToolUse" && tool == "AskUserQuestion") {
			if event == "SessionStart", !Consent.asked(here), let ask = Memory.context(event, Consent.question(here)) {
				Base.say(ask)
				return 0
			}
			let recalled = Consent.allows(here, "memory") ? deadline(patience, nil as String?) { Memory.hook(event, input) } : nil
			if let said = extras ? Context.hook(event, tool, input, recalled) : recalled {
				Base.say(said)
			}
			guard event == "SessionStart" else { return 0 }
		}
		if event == "PreToolUse", tool == "ExitPlanMode", let reason = Review.gate(sid) {
			Base.say(deny(reason))
			return 0
		}
		if event == "PreToolUse" {
			var notes: [String] = []
			let again = repeated(sid, input["agent_id"] as? String ?? "", tool, fields)
			if let reason = again.deny {
				Base.say(deny(reason))
				return 0
			}
			if extras, let warn = again.warn { notes.append(warn) }
			if writes.contains(tool), !path.isEmpty, let reason = deadline(left(), nil as String?, { fence(path) }) {
				Base.say(deny(reason))
				return 0
			}
			if tool == "Bash", let reason = polls(fields) {
				Base.say(deny(reason))
				return 0
			}
			if extras, tool == "Agent" || tool == "Task", let said = budget(input) { notes.append(said) }
			if extras, tool == "Grep", Consent.allows(here, "index"), !Consent.ruled(here, "path", Consent.root(here).map { (fields["path"] as? String ?? "").replacingOccurrences(of: $0 + "/", with: "") } ?? "", "index"), let said = deadline(left(), nil as String?, { orient(fields, cwd) }) {
				if Base.env["SLYCBAR_STRICT"] == "1" {
					Base.say(deny(said))
					return 0
				}
				notes.append(said)
			}
			if tool == "SubagentHandback", working(input), let reason = handback(fields["message"] as? String ?? "") {
				Base.say(deny(reason))
				return 0
			}
			if let checks = deadline(left(), nil as [Space.Check]?, { Space.check(path: path.isEmpty ? Base.home : path, bytes: bytes) }) {
				let over = checks.filter { $0.over }.map { c in
					c.name == "disk" ? "disk \(c.value)M free (limit \(c.limit)M)" : "\(c.name) \(c.value)% used (limit \(c.limit)%)"
				}.joined(separator: ", ")
				if !over.isEmpty {
					if wrote, checks.contains(where: { $0.name == "disk" && $0.over }) {
						Base.say(deny("slybar guard: writing \(path) is refused, \(over). Nothing is written until space is freed: run slybar space candidates | slybar space free and hand its groups to the user."))
						return 0
					}
					let told = (Base.env["TMPDIR"] ?? "/tmp") + "/space-n-resources.told." + (sid.isEmpty ? "none" : sid)
					let minutes = Double(Base.env["SPACE_TOLD_MIN"] ?? "") ?? 10
					if extras, Base.now - Base.modified(told) > minutes * 60 {
						Base.write(told, "")
						notes.append("slybar guard: the machine is over its limit, \(over). Before starting more work run slybar space running | slybar space free for what can be killed and slybar space candidates | slybar space free for what frees storage, and hand the groups to the user as the space-n-resources skill says.")
					}
				}
			}
			var special: Json = ["hookEventName": named]
			if !notes.isEmpty { special["additionalContext"] = notes.joined(separator: "\n\n") }
			if special.count > 1 { Base.say(Base.text(["hookSpecificOutput": special] as Json)) }
			if wrote {
				Review.snap(sid, path, nil)
				return 0
			}
		}
		if event == "PostToolUse", tool == "Read" || tool == "WebFetch" {
			if extras, let cut = Compress.offload(tool, input["tool_response"]) {
				Base.say(Base.text(["hookSpecificOutput": ["hookEventName": "PostToolUse", "updatedToolOutput": cut]] as Json))
			}
			return 0
		}
		if extras, event == "PostToolUse", tool == "Bash", let cut = Compress.cut(fields, input["tool_response"]) {
			Base.say(Base.text(["hookSpecificOutput": ["hookEventName": "PostToolUse", "updatedToolOutput": cut]] as Json))
		}
		if extras, event == "PostToolUse", let said = Context.hook(event, tool, input, nil) {
			Base.say(said)
		}
		if event == "PostToolUse", wrote {
			Review.snap(sid, path, Review.why(input["transcript_path"] as? String ?? "", input["tool_use_id"] as? String ?? "", path))
			return 0
		}
		guard !sid.isEmpty else { return 0 }
		_ = Space.run(["log", event, tool.isEmpty ? "session" : tool, sid, cwd])
		return 0
	}
}

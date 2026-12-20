import Foundation
import Store

public enum Context {
	static let far = 0.5
	static let every = 10
	static var dir: String { Base.cache + "/context" }

	static func limit(_ key: String) -> Double {
		let stored = Index.open()?.rows("SELECT value FROM settings WHERE key = ?", [key]).first.flatMap { Double($0.text(0)) }
		return stored ?? (Tools.defaults[key] as? Double) ?? 0
	}

	static func size(_ log: String) -> Int {
		guard let handle = FileHandle(forReadingAtPath: log) else { return 0 }
		defer { try? handle.close() }
		let end = (try? handle.seekToEnd()) ?? 0
		let from = end > 524288 ? end - 524288 : 0
		try? handle.seek(toOffset: from)
		let lines = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n")
		for line in lines.reversed() where line.contains("\"usage\"") && line.contains("\"assistant\"") {
			guard let row = Base.parse(String(line)), row["isSidechain"] as? Bool != true, let usage = (row["message"] as? Json)?["usage"] as? Json else { continue }
			let sum = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].reduce(0) { $0 + (usage[$1] as? Int ?? 0) }
			if sum > 0 { return sum }
		}
		return 0
	}

	public static func running(_ log: String) -> Int {
		let folder = (log as NSString).deletingPathExtension + "/subagents"
		return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { name in
			guard name.hasSuffix(".meta.json"), Base.json(folder + "/" + name)["finished"] as? Bool != true else { return false }
			return Base.now - Base.modified(folder + "/" + name.replacingOccurrences(of: ".meta.json", with: ".jsonl")) < 7200
		}.count
	}

	static let floor = 0.3

	// One formula: both sizes keep (1 - 0.7 * fill) of their stored ceiling, fill being the larger of the 5 hour and 7 day utilization (0 to 1), so a full plan says compact and clear at 30% of the stored sizes.
	static func scaled(_ size: Double, five: Double, seven: Double) -> Int {
		Int(size * (1 - (1 - floor) * min(max(max(five, seven) / 100, 0), 1)))
	}

	static func fill(_ session: String) -> (five: Double, seven: Double) {
		guard let store = Index.open() else { return (0, 0) }
		if let one = store.rows("SELECT five_pct, seven_pct FROM statusline_sessions WHERE session = ?", [session]).first, one.has(0) || one.has(1) { return (one.real(0), one.real(1)) }
		let one = store.rows("SELECT five_pct, seven_pct FROM account_usage WHERE email = ?", [Accounts.active()]).first
		return (one?.real(0) ?? 0, one?.real(1) ?? 0)
	}

	// Clear when nothing needs the chat: the board is idle, or every task in doing, review or testing is on the board with an agent running (agents report on the board, not in the chat).
	static func decide(_ tokens: Int, _ compact: Int, _ clear: Int, held: Bool, idle: Bool, agents: Int) -> String {
		let handed = agents == 0 ? idle || !held : held && !idle
		if tokens >= clear, handed { return "clear" }
		return tokens >= compact ? "compact" : ""
	}

	static func signal(_ log: String, _ session: String) -> (state: String, tokens: Int) {
		let tokens = size(log)
		let used = fill(session)
		let compact = scaled(limit("context.compact"), five: used.five, seven: used.seven)
		let clear = scaled(limit("context.clear"), five: used.five, seven: used.seven)
		guard Double(tokens) >= far * Double(min(compact, clear)) else { return ("", tokens) }
		let held = !Tasks.main.isEmpty && !Tasks.files().isEmpty
		return (decide(tokens, compact, clear, held: held, idle: held && Tasks.idle(), agents: running(log)), tokens)
	}

	public static func hook(_ event: String, _ tool: String, _ input: Json, _ said: String?, compacts: Bool = true, tasks: Bool = true) -> String? {
		let sid = input["session_id"] as? String ?? ""
		guard !sid.isEmpty, let log = input["transcript_path"] as? String, !log.isEmpty else { return said }
		guard ["UserPromptSubmit", "Stop"].contains(event) || (event == "PostToolUse" && ["Agent", "Task"].contains(tool)) else { return said }
		let file = dir + "/" + sid
		let held = Base.read(file).trimmingCharacters(in: .newlines).split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
		let was = held.first ?? ""
		let told = held.count > 1 ? held[1] : ""
		let quiet = held.count > 2 ? Int(held[2]) ?? 0 : 0
		var now = signal(log, sid)
		if !compacts, now.state == "compact" { now.state = "" }
		let speak = event == "UserPromptSubmit" && !now.state.isEmpty && (told != now.state || quiet + 1 >= every)
		let kept = now.state.isEmpty || speak ? 0 : quiet + (event == "UserPromptSubmit" ? 1 : 0)
		let record = [now.state, speak ? now.state : now.state.isEmpty ? "" : told, String(kept)].joined(separator: "\t")
		if record != [was, told, String(quiet)].joined(separator: "\t") {
			try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
			Base.write(file, record)
		}
		guard !now.state.isEmpty, speak || (event == "Stop" && was != now.state) else { return said }
		let k = now.tokens / 1000
		let title = now.state == "clear" ? "clear now (\(k)k)" : "compact now (\(k)k)"
		if event == "Stop" {
			return said ?? Base.text(["systemMessage": title] as Json)
		}
		let line = (now.state == "clear"
			? "slyed context: \(k)k tokens, nothing needs this chat, clear now. First finish and clean up what this session started: "
				+ (tasks ? "land or close what is done, run slyed tasks close remove --apply for landed trees, stop the dev servers, debug binaries and containers nothing needs; agents still out report on the board (slyed tasks report), not here. " : "stop the dev servers, debug binaries and containers nothing needs. ")
				+ "Hand the user /clear alone in a code block."
			: "slyed context: \(k)k tokens, compact now. "
				+ (tasks ? "The board and the reports hold the work, the conversation must not be relied on to distribute tasks. " : "")
				+ "Hand the user /compact alone in a code block.")
			+ "\nBefore it, write the hand over in five parts: what the task is, where it stands now, what was found, what comes next, and what must be kept word for word (paths, ids, commands, absolute dates). "
			+ (tasks ? "Put it on the task this session holds with slyed tasks section <id> \"Hand over\" (the text on stdin), or under a final **Hand over** header in the reply when it holds no task." : "Put it under a final **Hand over** header in the reply.")
		var out = said.flatMap { Base.parse($0) } ?? [:]
		var special = out["hookSpecificOutput"] as? Json ?? ["hookEventName": event]
		let before = special["additionalContext"] as? String ?? ""
		special["additionalContext"] = before.isEmpty ? line : before + "\n\n" + line
		out["hookSpecificOutput"] = special
		out["systemMessage"] = title
		return Base.text(out)
	}
}

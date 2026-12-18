import Foundation
import Store

enum Context {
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

	static func running(_ log: String) -> Int {
		let folder = (log as NSString).deletingPathExtension + "/subagents"
		return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { name in
			guard name.hasSuffix(".meta.json"), Base.json(folder + "/" + name)["finished"] as? Bool != true else { return false }
			return Base.now - Base.modified(folder + "/" + name.replacingOccurrences(of: ".meta.json", with: ".jsonl")) < 7200
		}.count
	}

	static func decide(_ tokens: Int, _ compact: Int, _ clear: Int, held: Bool, idle: Bool, agents: Int) -> String {
		if tokens >= clear, agents == 0, idle || !held { return "clear" }
		return tokens >= compact ? "compact" : ""
	}

	static func signal(_ log: String) -> (state: String, tokens: Int) {
		let tokens = size(log)
		let compact = Int(limit("context.compact"))
		let clear = Int(limit("context.clear"))
		guard Double(tokens) >= far * Double(min(compact, clear)) else { return ("", tokens) }
		let held = !Tasks.main.isEmpty && !Tasks.files().isEmpty
		return (decide(tokens, compact, clear, held: held, idle: held && Tasks.idle(), agents: running(log)), tokens)
	}

	static func hook(_ event: String, _ tool: String, _ input: Json, _ said: String?, compacts: Bool = true) -> String? {
		let sid = input["session_id"] as? String ?? ""
		guard !sid.isEmpty, let log = input["transcript_path"] as? String, !log.isEmpty else { return said }
		guard ["UserPromptSubmit", "Stop"].contains(event) || (event == "PostToolUse" && ["Agent", "Task"].contains(tool)) else { return said }
		let file = dir + "/" + sid
		let held = Base.read(file).trimmingCharacters(in: .newlines).split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
		let was = held.first ?? ""
		let told = held.count > 1 ? held[1] : ""
		let quiet = held.count > 2 ? Int(held[2]) ?? 0 : 0
		var now = signal(log)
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
			? "slybar context: \(k)k tokens and no task in flight, clear now. Hand the user /clear alone in a code block."
			: "slybar context: \(k)k tokens, compact now. The board and the reports hold the work, the conversation must not be relied on to distribute tasks. Hand the user /compact alone in a code block.")
			+ "\nBefore it, write the hand over in five parts: what the task is, where it stands now, what was found, what comes next, and what must be kept word for word (paths, ids, commands, absolute dates). Put it on the task this session holds with slybar tasks section <id> \"Hand over\" (the text on stdin), or under a final **Hand over** header in the reply when it holds no task."
		var out = said.flatMap { Base.parse($0) } ?? [:]
		var special = out["hookSpecificOutput"] as? Json ?? ["hookEventName": event]
		let before = special["additionalContext"] as? String ?? ""
		special["additionalContext"] = before.isEmpty ? line : before + "\n\n" + line
		out["hookSpecificOutput"] = special
		out["systemMessage"] = title
		return Base.text(out)
	}
}

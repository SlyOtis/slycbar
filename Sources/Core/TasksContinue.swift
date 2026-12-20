import Foundation
import Kit

extension Tasks {
	/// `slyed continue`: picks the work back up from the board in a fresh session. A task doing under a session that is gone is stopped here, in code, so the board is true; what is printed is only what is left to hand to an agent.
	static func resume(_ args: [String]) -> Int32 {
		reading {
			guard !main.isEmpty else { return Base.fail("continue: not inside a git repository", 2) }
			guard Consent.allows(main, "tasks") else { return Base.fail("continue: tasks are off for \(main); slyed project on tasks turns them on", 3) }
			let live = Set(Agents.all().flatMap { [$0.id, $0.name] })
			var stopped: [String] = []
			for file in files(status: ["doing"]) where !alive(get(file, "session"), live) {
				put(file, "session", "")
				put(file, "status", "draft")
				stopped.append(get(file, "id"))
			}
			let open = unfinished()
			guard !open.isEmpty else {
				Base.say("continue: no open task on \(name), the board is empty")
				return 0
			}
			let working = open.filter { get($0, "status") != "draft" && get($0, "status") != "blocked" }
			let waiting = questionsOpen()
			let ready = picks(open.count, queue()).chosen.map(\.id)
			Base.say("continue: \(name), \(open.count) open" + (stopped.isEmpty ? "" : ", \(stopped.count) taken back from a session that is gone (\(stopped.joined(separator: " ")))") + (waiting > 0 ? ", \(waiting) questions wait for the user in Slyed" : ""))
			for file in open {
				Base.say("  \(get(file, "id"))\t\(get(file, "status"))\t\(get(file, "domain"))\t\(get(file, "title"))")
			}
			if !ready.isEmpty {
				Base.say("hand to the task agent: " + ready.joined(separator: " ") + "; each brief is slyed tasks brief <id> --for <agent>")
			} else if !working.isEmpty {
				Base.say("agents hold \(working.count) tasks; slyed tasks wait returns at the next change")
			}
			return 0
		}
	}

	private static func questionsOpen() -> Int {
		store()?.rows("SELECT count(*) FROM questions WHERE project_id = ? AND answer IS NULL AND skipped_at IS NULL AND shape NOT IN ('todo', 'decision')", [project]).first?.int(0) ?? 0
	}

	/// `slyed tasks board --open`: opens Slyed on the board, filtered to this project.
	static func openBoard() -> Int32 {
		guard !main.isEmpty else { return Base.fail("board: not inside a git repository", 2) }
		guard FileManager.default.fileExists(atPath: Base.editApp) else { return Base.fail("Slyed is not installed, run slyed install") }
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-_.~")
		let url = "slyed://board?project=" + (main.addingPercentEncoding(withAllowedCharacters: allowed) ?? main)
		guard Base.run("/usr/bin/open", [url]).code == 0 else { return Base.fail("board: the Slyed app did not open") }
		Base.say("board: Slyed opened on the board of \(name)")
		return 0
	}
}

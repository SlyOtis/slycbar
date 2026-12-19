import Foundation
import Kit

enum Reports {
	static func numbers(_ id: String) -> [Int] {
		(Tasks.store()?.rows("SELECT n FROM task_notes WHERE project_id = ? AND task_id = ? ORDER BY n", [Tasks.project, Int(id) ?? -1]) ?? []).map { $0.int(0) }
	}

	static func put(_ id: String, _ args: [String]) -> Int32 {
		guard args.count >= 4 else { return Base.fail("usage: slybar tasks report <id> put <agent> <state> <commit|-> \"<one sentence>\" with the full report on stdin", 2) }
		let body = Tasks.piped().trimmingCharacters(in: .whitespacesAndNewlines)
		guard !body.isEmpty else { return Base.fail("report: the full report is read from stdin and it is empty", 2) }
		guard let store = Tasks.store(), let task = Int(id) else { return Tasks.missing(id) }
		let n = (numbers(id).last ?? 0) + 1
		let sentence = args[3...].joined(separator: " ").replacingOccurrences(of: "\n", with: " ")
		let commit = args[2] == "-" ? "" : args[2]
		let made = store.rows("INSERT INTO task_notes (project_id, task_id, n, agent, state, commit_sha, line, body, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id", [Tasks.project, task, n, args[0], args[1], commit, sentence, body, Tasks.stamp()]).first?.int(0) ?? 0
		Tasks.recorded(store, "report", made)
		Tasks.revise(task, "note", nil, "\(n) \(args[1])", by: args[0])
		if let file = Tasks.find(id) { Tasks.settle(file) }
		Base.say("#\(id) \(args[1]) \(commit.isEmpty ? "-" : String(commit.prefix(9))) \(sentence) (slybar tasks report \(id) \(n))")
		return 0
	}

	static func report(_ args: [String]) -> Int32 {
		guard let id = args.first, Tasks.find(id) != nil else { return Tasks.missing(args.first ?? "") }
		if args.count > 1, args[1] == "put" { return put(id, Array(args.dropFirst(2))) }
		guard args.count < 2 || Int(args[1]) != nil, args.count < 3 else { return Base.fail("usage: slybar tasks report <id> [n] prints a report, slybar tasks report <id> put <agent> <state> <commit|-> \"<one sentence>\" with the full report on stdin writes one", 2) }
		let all = numbers(id)
		guard let n = args.count > 1 ? Int(args[1]) : all.last, all.contains(n), let note = Tasks.store()?.rows("SELECT agent, state, commit_sha, at, line, body FROM task_notes WHERE project_id = ? AND task_id = ? AND n = ?", [Tasks.project, Int(id) ?? -1, n]).first else { return Base.fail("task \(id): no such report, held: " + (all.isEmpty ? "none" : all.map(String.init).joined(separator: " ")), 2) }
		Base.say("---\nagent: \(note.text(0))\nstate: \(note.text(1))\ncommit: \(note.text(2))\ntime: \(note.text(3))\nline: \(note.text(4))\n---\n\n" + note.text(5))
		return 0
	}

	static func index(_ args: [String]) -> Int32 {
		let wanted = Set(args.compactMap { Int($0) })
		var found = 0
		for note in Tasks.store()?.rows("SELECT task_id, n, agent, at, commit_sha, state, line FROM task_notes WHERE project_id = ? ORDER BY task_id, n", [Tasks.project]) ?? [] where wanted.isEmpty || wanted.contains(note.int(0)) {
			let commit = note.text(4)
			Base.say("\(note.int(0))\t\(note.int(1))\t\(note.text(2))\t\(note.text(3))\t\(commit.isEmpty ? "-" : String(commit.prefix(9)))\t\(note.text(5))\t\(note.text(6))")
			found += 1
		}
		if found == 0 { Base.say("reports: none") }
		return 0
	}
}

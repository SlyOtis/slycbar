import Foundation

enum Reports {
	static func dir(_ id: String) -> String {
		Tasks.board + "/" + id + "/reports"
	}

	static func numbers(_ id: String) -> [Int] {
		((try? FileManager.default.contentsOfDirectory(atPath: dir(id))) ?? []).compactMap { $0.hasSuffix(".md") ? Int($0.dropLast(3)) : nil }.sorted()
	}

	static func file(_ id: String, _ n: Int) -> String {
		dir(id) + "/\(n).md"
	}

	static func head(_ path: String, _ key: String) -> String {
		Tasks.get(path, key)
	}

	static func put(_ id: String, _ args: [String]) -> Int32 {
		guard args.count >= 4 else { return Base.fail("usage: slybar tasks report <id> put <agent> <state> <commit|-> \"<one sentence>\" with the full report on stdin", 2) }
		let body = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
		guard !body.isEmpty else { return Base.fail("report: the full report is read from stdin and it is empty", 2) }
		let n = (numbers(id).last ?? 0) + 1
		let sentence = args[3...].joined(separator: " ").replacingOccurrences(of: "\n", with: " ")
		let commit = args[2] == "-" ? "" : args[2]
		try? FileManager.default.createDirectory(atPath: dir(id), withIntermediateDirectories: true)
		Base.write(file(id, n), "---\nagent: \(args[0])\nstate: \(args[1])\ncommit: \(commit)\ntime: \(Tasks.stamp())\nline: \(sentence)\n---\n\n" + body + "\n")
		Base.say("#\(id) \(args[1]) \(commit.isEmpty ? "-" : String(commit.prefix(9))) \(sentence) (slybar tasks report \(id) \(n))")
		return 0
	}

	static func report(_ args: [String]) -> Int32 {
		guard let id = args.first, Tasks.find(id) != nil else { return Tasks.missing(args.first ?? "") }
		if args.count > 1, args[1] == "put" { return put(id, Array(args.dropFirst(2))) }
		let all = numbers(id)
		guard let n = args.count > 1 ? Int(args[1]) : all.last, all.contains(n) else { return Base.fail("task \(id): no such report, held: " + (all.isEmpty ? "none" : all.map(String.init).joined(separator: " ")), 2) }
		Base.say(Base.read(file(id, n)).trimmingCharacters(in: .whitespacesAndNewlines))
		return 0
	}

	static func index(_ args: [String]) -> Int32 {
		var found = 0
		for entry in Tasks.files() {
			let id = Tasks.get(entry, "id")
			guard !id.isEmpty, args.isEmpty || args.contains(id) else { continue }
			for n in numbers(id) {
				let path = file(id, n)
				let commit = head(path, "commit")
				Base.say("\(id)\t\(n)\t\(head(path, "agent"))\t\(head(path, "time"))\t\(commit.isEmpty ? "-" : String(commit.prefix(9)))\t\(head(path, "state"))\t\(head(path, "line"))")
				found += 1
			}
		}
		if found == 0 { Base.say("reports: none") }
		return 0
	}
}

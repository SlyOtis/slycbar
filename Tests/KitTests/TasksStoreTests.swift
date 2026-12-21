import Foundation
import Store
import Testing
@testable import Kit

@Test func theFillerWhyStepEmptiesTheFillerWhyAndKeepsEveryOtherQuestionColumn() throws {
	let path = NSTemporaryDirectory() + "slycbar-why-\(getpid())-\(UInt32.random(in: 0..<100000)).db"
	defer { ["", "-wal", "-shm"].forEach { try? FileManager.default.removeItem(atPath: path + $0) } }
	let before = try #require(Store(path, migrations: Array(Store.migrations.dropLast(9 + 4)), postgres: false))
	#expect(before.version == Store.migrations.count - 9 - 4)
	#expect(before.exec("INSERT INTO projects (root, state, at) VALUES ('/x', '', '2026-01-01T00:00:00Z')"))
	#expect(before.exec("INSERT INTO questions (project_id, session, label, text, asked_at, why, options, summary, unchecked) VALUES (1, 's1', 'Q1', 'a', '2026-01-01T00:00:00Z', 'asked in the chat of session s1', 'a\nb\nc', 'two', 'one')"))
	#expect(before.exec("INSERT INTO questions (project_id, session, label, text, asked_at, why) VALUES (1, 's1', 'Q2', 'b', '2026-01-01T00:00:00Z', 'the name is not in the task or the code')"))
	let after = try #require(Store(path, postgres: false))
	#expect(after.version == Store.migrations.count)
	let held = after.rows("SELECT label, why, coalesce(options, ''), coalesce(summary, ''), coalesce(unchecked, '') FROM questions ORDER BY id").map { [$0.text(0), $0.text(1), $0.text(2), $0.text(3), $0.text(4)] }
	#expect(held == [["Q1", "", "a\nb\nc", "two", "one"], ["Q2", "the name is not in the task or the code", "", "", ""]])
}

@Test(.enabled(if: sqliteStore)) func theLinksStepFillsTheAsksRowOfEveryStoredQuestionOnATaskAndNothingElse() throws {
	let path = NSTemporaryDirectory() + "slycbar-links-\(getpid())-\(UInt32.random(in: 0..<100000)).db"
	defer { ["", "-wal", "-shm"].forEach { try? FileManager.default.removeItem(atPath: path + $0) } }
	let before = try #require(Store(path, migrations: Array(Store.migrations.dropLast(8 + 4))))
	#expect(before.version == Store.migrations.count - 8 - 4)
	#expect(before.exec("INSERT INTO projects (root, state, at) VALUES ('/x', '', '2026-01-01T00:00:00Z')"))
	#expect(before.exec("INSERT INTO tasks (project_id, id, slug, file, words, created_at) VALUES (1, 7, 'a', '7-a.md', '', '2026-01-01T00:00:00Z')"))
	#expect(before.exec("INSERT INTO questions (project_id, task_id, label, text, asked_at) VALUES (1, 7, 'Q1', 'a', '2026-01-02T03:04:05Z')"))
	#expect(before.exec("INSERT INTO questions (project_id, session, label, text, asked_at) VALUES (1, 's1', 'Q1', 'b', '2026-01-01T00:00:00Z')"))
	let after = try #require(Store(path, postgres: false))
	#expect(after.version == Store.migrations.count)
	let held = after.rows("SELECT source_kind, source_id, rel, target_kind, target, path, commit_sha, at FROM links").map { [$0.text(0), String($0.int(1)), $0.text(2), $0.text(3), $0.text(4), $0.text(5), $0.text(6), $0.text(7)] }
	#expect(held == [["question", "1", "asks", "task", "7", "", "", "2026-01-02T03:04:05Z"]])
}

@Test(.enabled(if: sqliteStore)) func theLastStepDropsTheFileColumnOfTasksAndTheFileLinksUnderTheTaskFolder() throws {
	let path = NSTemporaryDirectory() + "slycbar-drop-\(getpid())-\(UInt32.random(in: 0..<100000)).db"
	defer { ["", "-wal", "-shm"].forEach { try? FileManager.default.removeItem(atPath: path + $0) } }
	let before = try #require(Store(path, migrations: Array(Store.migrations.dropLast(5 + 4))))
	#expect(before.exec("INSERT INTO projects (root, state, at) VALUES ('/x', '', '2026-01-01T00:00:00Z')"))
	#expect(before.exec("INSERT INTO tasks (project_id, id, slug, file, words, created_at) VALUES (1, 7, 'a', '7-a.md', 'w', '2026-01-01T00:00:00Z')"))
	for (target, path) in [("57-a", ".claude/tasks/57-a.md"), ("57-a", "/x/.claude/tasks/57-a.md"), ("a", "Sources/a.swift")] {
		#expect(before.exec("INSERT INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at) VALUES (1, 'question', 1, 'names', 'file', ?, ?, '', '2026-01-01T00:00:00Z')", [target, path]))
	}
	let after = try #require(Store(path, postgres: false))
	#expect(after.version == Store.migrations.count)
	#expect(!storeColumns(after, "tasks").contains("file"))
	#expect(after.rows("SELECT words FROM tasks WHERE id = 7").first?.text(0) == "w")
	#expect(after.rows("SELECT path FROM links").map { $0.text(0) } == ["Sources/a.swift"])
}

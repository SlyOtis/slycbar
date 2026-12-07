import Foundation
import Store
import Testing
@testable import Core

@Test func scopeRefusesWhatIsNotARepoPath() {
	#expect(Tasks.outside("Sources/Core/Tasks.swift") == nil)
	#expect(Tasks.outside("web/src/**") == nil)
	#expect(Tasks.outside("/etc/hosts") != nil)
	#expect(Tasks.outside("../lcp/src") != nil)
	#expect(Tasks.outside("GET:/api/tasks") != nil)
	#expect(Tasks.outside("a b") != nil)
	#expect(Tasks.outside("") != nil)
}

@Test func scopeOwnsPathsDirectoriesAndGlobs() {
	#expect(Tasks.owned(["Sources/Core"], "Sources/Core/Tasks.swift"))
	#expect(Tasks.owned(["Sources/Core/Tasks.swift"], "Sources/Core/Tasks.swift"))
	#expect(Tasks.owned(["web/src/**"], "web/src/pages/a.vue"))
	#expect(Tasks.owned(["*.md"], "README.md"))
	#expect(!Tasks.owned(["Sources/Core"], "Sources/CoreTests/a.swift"))
	#expect(Tasks.overlap(["Sources"], ["Sources/Core/Store.swift"]))
	#expect(Tasks.overlap(["Sources/Core/Store.swift"], ["Sources"]))
	#expect(!Tasks.overlap(["Sources/Core"], ["Tests"]))
	#expect(!Tasks.overlap([], ["Tests"]))
}

@Test func stepLinesParse() {
	let one = Tasks.step("Sources/Core/Tasks.swift:246 next skip drafts whose depends are open")
	#expect(one?.path == "Sources/Core/Tasks.swift")
	#expect(one?.line == 246)
	#expect(one?.symbol == "next")
	#expect(one?.what == "skip drafts whose depends are open")
	#expect(Tasks.step("a.go:3 - no symbol here")?.symbol == "")
	#expect(Tasks.step("a.go next what") == nil)
	#expect(Tasks.step("a.go:0 next what") == nil)
	#expect(Tasks.step("../a.go:3 next what") == nil)
}

@Test func titlesAlike() {
	#expect(Tasks.words("The Board of the tasks") == ["board", "tasks"])
	#expect(Tasks.alike("Scope as the one authority", "scope the one authority") == 1)
	#expect(Tasks.alike("Cheaper worktrees with links", "Cheaper worktrees, sparse") >= 0.6)
	#expect(Tasks.alike("Duplicates at take", "Plan steps and alignment") == 0)
	#expect(Tasks.alike("", "anything") == 0)
}

@Test func testFilesAreTold() {
	#expect(Tasks.tested("Tests/CoreTests/TasksTests.swift"))
	#expect(Tasks.tested("internal/service/cv_test.go"))
	#expect(Tasks.tested("web/src/a.spec.ts"))
	#expect(Tasks.tested("test/hurl/a.hurl"))
	#expect(!Tasks.tested("Sources/Core/Tasks.swift"))
	#expect(!Tasks.tested("internal/testing.go"))
}

@Test func sizesHoldDefaultTurns() {
	#expect(Tasks.sized("s")?.turns == 30)
	#expect(Tasks.sized("m")?.turns == 60)
	#expect(Tasks.sized("l")?.turns == 100)
	#expect(Tasks.sized("xl")?.turns == 150)
	#expect(Tasks.sized("xxl") == nil)
	#expect(Tasks.sized("") == nil)
}

@Test func transcriptUsageCountsEachMessageOnce() throws {
	let log = NSTemporaryDirectory() + "slycbar-usage-\(getpid()).jsonl"
	defer { try? FileManager.default.removeItem(atPath: log) }
	let one = #"{"type":"assistant","timestamp":"2026-12-03T10:00:00.000Z","message":{"id":"m1","model":"claude-opus-5-5","usage":{"input_tokens":10,"output_tokens":5,"cache_creation_input_tokens":100,"cache_read_input_tokens":1000}}}"#
	let two = #"{"type":"assistant","timestamp":"2026-12-03T11:00:00.000Z","message":{"id":"m2","model":"claude-sonnet-5","usage":{"input_tokens":1,"output_tokens":2,"cache_creation_input_tokens":3,"cache_read_input_tokens":4}}}"#
	try [one, one, two].joined(separator: "\n").write(toFile: log, atomically: true, encoding: .utf8)
	let all = Tasks.usage(log)
	#expect(all["claude-opus-5-5"]?.turns == 1)
	#expect(all["claude-opus-5-5"]?.tokens == 1115)
	#expect(all["claude-sonnet-5"]?.output == 2)
	let early = Tasks.usage(log, nil, ISO8601DateFormatter().date(from: "2026-12-03T10:30:00Z"))
	#expect(early.keys.sorted() == ["claude-opus-5-5"])
}

@Test func storeHoldsGatesOutcomesAndQuestionShapes() {
	let path = NSTemporaryDirectory() + "slycbar-store-\(getpid()).db"
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	defer {
		["", "-wal", "-shm"].forEach { try? FileManager.default.removeItem(atPath: path + $0) }
	}
	guard let store = Index.open() else {
		Issue.record("store did not open")
		return
	}
	#expect(store.version == Store.migrations.count)
	let tables = Set(store.rows("SELECT name FROM sqlite_master WHERE type = 'table'").map { $0.text(0) })
	#expect(tables.isSuperset(of: ["task_gates", "task_outcomes", "task_outcome_models"]))
	let columns = Set(store.rows("SELECT name FROM pragma_table_info('task_questions')").map { $0.text(0) })
	#expect(columns.isSuperset(of: ["project_id", "task_id", "why", "shape", "choices"]))
	#expect(Index.project(store, "/tmp/one") == nil)
	let one = Index.project(store, "/tmp/one", create: true)
	let two = Index.project(store, "/tmp/two", create: true)
	#expect(one != nil && two != nil && one != two)
	for project in [one, two] {
		#expect(store.exec("INSERT INTO tasks (project_id, id, slug, file, words, created_at) VALUES (?, 1, 'a', '1-a.md', '', '')", [project]))
	}
	#expect(store.rows("SELECT count(*) FROM tasks WHERE id = 1").first?.int(0) == 2)
}

@Test func mutantsFlipOneOperator() {
	#expect(Tasks.flipped("if a == b && c {")?.line == "if a != b && c {")
	#expect(Tasks.flipped("if a == b && c {")?.name == "== to !=")
	#expect(Tasks.flipped("return x >= 3")?.line == "return x < 3")
	#expect(Tasks.flipped("guard !done else {")?.line == "guard done else {")
	#expect(Tasks.flipped("let a = b") == nil)
}

@Test func mutantSpotsAreAddedSourceLines() {
	let diff = "diff --git a/src/a.go b/src/a.go\n--- a/src/a.go\n+++ b/src/a.go\n@@ -3,0 +4,2 @@\n+one\n+two\n@@ -9 +11 @@\n-old\n+new\ndiff --git a/src/a_test.go b/src/a_test.go\n+++ b/src/a_test.go\n@@ -1 +1 @@\n+t\n+++ b/README.md\n@@ -1 +1 @@\n+r"
	let found = Tasks.spots(diff)
	#expect(found.map(\.path) == ["src/a.go", "src/a.go", "src/a.go"])
	#expect(found.map(\.line) == [4, 5, 11])
}

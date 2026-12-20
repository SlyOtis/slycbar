import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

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
	#expect(store.version == storeSteps(store))
	let tables = storeTables(store)
	#expect(tables.isSuperset(of: ["task_gates", "task_outcomes", "task_outcome_models"]))
	let columns = Set(storeColumns(store, "questions"))
	#expect(columns.isSuperset(of: ["project_id", "task_id", "why", "shape", "choices", "suggestion", "options", "summary", "unchecked"]))
	#expect(Index.project(store, "/tmp/one") == nil)
	let one = Index.project(store, "/tmp/one", create: true)
	let two = Index.project(store, "/tmp/two", create: true)
	#expect(one != nil && two != nil && one != two)
	for project in [one, two] {
		#expect(store.exec("INSERT INTO tasks (project_id, id, slug, words, created_at) VALUES (?, 1, 'a', '', '2026-01-01T00:00:00Z')", [project]))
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

@Test func stdinIsReadUntilItGoesQuiet() {
	var ends: [Int32] = [0, 0]
	#expect(pipe(&ends) == 0)
	defer { close(ends[0]); close(ends[1]) }
	let said = "the full report\n"
	_ = said.withCString { write(ends[1], $0, strlen($0)) }
	let began = Date()
	#expect(Tasks.piped(ends[0], 300) == said)
	#expect(Date().timeIntervalSince(began) < 5)
	#expect(Tasks.piped(ends[0], 100) == "")
}

@Test func claimsAreCheckedAgainstTheLastNumberPrinted() {
	#expect(Tasks.holds("12", "building\n12 tests passed\n").ok)
	#expect(Tasks.holds("12", "Executed 11 tests\n").found == "11")
	#expect(!Tasks.holds("12", "Executed 11 tests\n").ok)
	#expect(!Tasks.holds("3", "no numbers here\n").ok)
	#expect(Tasks.holds("2.5", "2.50\n").ok)
}

@Test func intervalsAreWholeMinutesHoursDays() {
	#expect(Tasks.interval("30m") == 1800)
	#expect(Tasks.interval("2h") == 7200)
	#expect(Tasks.interval("1d") == 86400)
	#expect(Tasks.interval("0m") == nil)
	#expect(Tasks.interval("5") == nil)
	#expect(Tasks.interval("xh") == nil)
}

@Test func wavesRespectDependenciesScopeAndLimit() {
	let plan: [(id: String, depends: [String], scope: [String])] = [
		("1", [], ["Sources/Core"]), ("2", [], ["Sources/Core/Tasks.swift"]), ("3", [], ["web"]), ("4", ["1"], ["docs"]), ("5", [], ["api"]), ("6", ["9"], []),
	]
	let made = Tasks.planned(plan, 2, done: [], flight: [])
	#expect(made.waves == [["1", "3"], ["2", "4"], ["5"]])
	#expect(made.blocked == ["6"])
	let busy = Tasks.planned(plan, 3, done: ["9"], flight: [["web"]])
	#expect(busy.waves.first == ["1", "5", "6"])
	#expect(busy.blocked.isEmpty)
}

@Test func propertiesGoStaleWhenCoveredBlobsChange() {
	let held = [(name: "a", path: "x.swift", blob: "1"), (name: "a", path: "y.swift", blob: "2"), (name: "b", path: "z.swift", blob: "3")]
	let now = ["x.swift": "1", "y.swift": "9"]
	let found = Ledger.drifted(held) { now[$0] }
	#expect(found.map(\.path) == ["y.swift", "z.swift"])
	#expect(found.map(\.why) == ["changed", "gone"])
	let same = Ledger.drifted(held) { path in held.first { $0.path == path }?.blob }
	#expect(same.isEmpty)
}

@Test func revisionsAreAppendOnlyAndAcceptsAreKept() throws {
	let path = NSTemporaryDirectory() + "slycbar-append-\(getpid())-\(UInt32.random(in: 0..<100000)).db"
	defer { ["", "-wal", "-shm"].forEach { try? FileManager.default.removeItem(atPath: path + $0) } }
	let store = try #require(Store(path))
	#expect(store.version == storeSteps(store))
	let tables = storeTables(store)
	#expect(tables.isSuperset(of: ["task_accepts", "task_properties", "task_property_blobs", "task_suites", "task_schedules"]))
	#expect(store.exec("INSERT INTO projects (root, state, at) VALUES ('/x', '', '2026-01-01T00:00:00Z')"))
	#expect(store.exec("INSERT INTO tasks (project_id, id, slug, words, created_at) VALUES (1, 1, 'a', '', '2026-01-01T00:00:00Z')"))
	#expect(store.exec("INSERT INTO task_revisions (project_id, task_id, agent, at, key) VALUES (1, 1, 'me', '2026-01-01T00:00:00Z', 'take')"))
	#expect(!store.exec("UPDATE task_revisions SET agent = 'you'"))
	#expect(!store.exec("DELETE FROM task_revisions"))
	#expect(store.exec("INSERT INTO task_accepts (project_id, task_id, who, reason, head, at) VALUES (1, 1, 'martin', 'flaky by nature of the clock', 'abc', '2026-01-01T00:00:00Z')"))
	#expect(store.exec("DELETE FROM tasks WHERE id = 1"))
	#expect(store.rows("SELECT count(*) FROM task_revisions").first?.int(0) == 0)
	#expect(store.rows("SELECT count(*) FROM task_accepts").first?.int(0) == 0)
}

private final class Anchor {}

final class Served {
	let root = NSTemporaryDirectory() + "slycbar-serve-\(getpid())-\(UInt32.random(in: 0..<100000))"
	let pg: String

	init(pg: String = clusterHome()) {
		self.pg = pg
	}

	deinit {
		clusterDiscard(pg)
	}

	var app: String { root + "/app" }
	var checkout: String { git(app, ["rev-parse", "--show-toplevel"]) }
	var env: [String: String] {
		let identity = ["GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com", "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
		let scratch = ["HOME": root + "/home", "SLYCBAR_DB": root + "/store/slycbar.db", "SLYCBAR_CACHE": root + "/cache", "CLAUDE_CONFIG_DIR": root + "/claude", "SLYCBAR_CLAUDE": root + "/fake-claude.sh"].merging(["SLYCBAR_PG": pg]) { $1 }
		return Base.tools().merging(identity) { $1 }.merging(scratch) { $1 }
	}

	@discardableResult
	func git(_ dir: String, _ args: [String]) -> String {
		Base.run("/usr/bin/git", ["-C", dir] + args, env: env).out.trimmingCharacters(in: .whitespacesAndNewlines)
	}

	func slybar(_ args: [String], input: String? = nil, from: String = "", in dir: String? = nil) -> (code: Int32, out: String) {
		let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
		return Base.run(products + "/slyed", args, input: input, dir: dir ?? app, quiet: false, env: env.merging(["SLYCBAR_FROM": from]) { $1 })
	}

	func must(_ args: [String], input: String? = nil) -> String? {
		let ran = slybar(args, input: input)
		guard ran.code == 0 else {
			Issue.record("slybar \(args.joined(separator: " ")) exited \(ran.code): \(ran.out)")
			return nil
		}
		return ran.out
	}

	func commit(_ dir: String, _ file: String) {
		Base.write(dir + "/" + file, file + "\n")
		git(dir, ["add", "-A"])
		git(dir, ["commit", "-q", "-m", file])
	}

	func prepare(_ facts: String) -> Bool {
		try? FileManager.default.createDirectory(atPath: root + "/home", withIntermediateDirectories: true)
		git(root, ["init", "-q", "--bare", "-b", "main", "origin"])
		git(root, ["init", "-q", "-b", "main", "app"])
		try? FileManager.default.createDirectory(atPath: app + "/.claude", withIntermediateDirectories: true)
		commit(app, "a.txt")
		git(app, ["remote", "add", "origin", root + "/origin"])
		git(app, ["push", "-q", "-u", "origin", "main"])
		guard must(["project", "facts", "-"], input: facts) != nil else { return false }
		return must(["project", "off", "scout"]) != nil
	}

	func claude(_ tasks: [Json]) {
		let object = Base.text(["title": "Five files", "spec": "Add the five files so that each one stands alone.", "tasks": tasks] as Json)
		Base.write(root + "/reply.json", Base.text(["result": "Here is the plan.\n" + object + "\nDone."] as Json))
		Base.write(root + "/fake-claude.sh", "#!/bin/sh\ncase \"$*\" in\n*\"--permission-mode plan\"*) cat > /dev/null; cat '\(root)/reply.json' ;;\n*) while [ ! -e '\(root)/release' ]; do sleep 0.2; done ;;\nesac\n")
		try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root + "/fake-claude.sh")
	}

	func entry(_ slug: String, after: [String] = []) -> Json {
		["title": "Make " + slug, "slug": slug, "kind": "feature", "domain": "backend", "size": "s", "words": "Add \(slug).txt", "scope": [slug + ".txt"], "trace": "Sources/Core/Tasks.swift:456 holds take", "depends": after]
	}

	static let given = ["--option", "yes, as the task says", "--option", "no, keep it as it is", "--option", "ask the user again later", "--summary", "yes", "--unchecked", "the task words were not read in full", "--unchecked", "`Tasks.swift` may have changed since"]

	var sheet: Json {
		guard let store = Store(root + "/store/slycbar.db"), let id = store.rows("SELECT id FROM reviews WHERE kind = 'questions'").first?.int(0) else { return [:] }
		return Review.read(store, id)
	}

	func hook(_ event: Json) -> (code: Int32, out: String) {
		slybar(["guard"], input: Base.text(event))
	}

	func transcript(_ reply: String) -> String {
		let path = root + "/log.jsonl"
		let user = Base.text(["type": "user", "uuid": "u1", "message": ["role": "user", "content": "what do we call the column"] as Json] as Json)
		let assistant = Base.text(["type": "assistant", "uuid": "a1", "message": ["role": "assistant", "content": [["type": "text", "text": reply] as Json]] as Json] as Json)
		Base.write(path, user + "\n" + assistant + "\n")
		return path
	}

	func serve(movedBy file: String) -> (code: Int32, out: String, before: String, after: String, status: String, shown: String)? {
		guard prepare("{\"gate\": \"[ ! -e first.txt ] || [ ! -e second.txt ]\"}"),
			must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil,
			must(["tasks", "scope", "1", "first.txt"]) != nil,
			must(["tasks", "section", "1", "Trace"], input: "the first file is added\n") != nil,
			let cut = must(["tasks", "tree", "1"]), let tree = cut.split(separator: "\n").last.map(String.init) else { return nil }
		commit(tree, "first.txt")
		guard must(["tasks", "gate", "1"]) != nil else { return nil }
		commit(app, file)
		let before = git(app, ["rev-parse", "HEAD"])
		let served = slybar(["tasks", "serve", "1"])
		return (served.code, served.out, before, git(app, ["rev-parse", "HEAD"]), slybar(["tasks", "get", "1", "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines), slybar(["tasks", "show", "1"]).out)
	}
}

@Test func serveRunsTheGateAfterMergeAndFailsWhenTheBranchMovedUnderTheTree() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let result = try #require(x.serve(movedBy: "second.txt"))
	#expect(result.code == 5)
	#expect(result.out.contains("the gate fails on main with feat/1-first-file merged"))
	#expect(result.after == result.before)
	#expect(!FileManager.default.fileExists(atPath: x.app + "/first.txt"))
	#expect(result.status == "doing")
	#expect(!result.shown.contains("-> testing"))
}

@Test func serveMergesAndTurnsTheTaskWhenTheBranchMovedByAnUnrelatedFile() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let result = try #require(x.serve(movedBy: "unrelated.txt"))
	#expect(result.code == 0)
	#expect(result.out.contains("merged into main, testing"))
	#expect(result.after != result.before)
	#expect(Base.read(x.app + "/first.txt") == "first.txt\n")
	#expect(Base.read(x.app + "/unrelated.txt") == "unrelated.txt\n")
	#expect(result.shown.contains("doing -> testing"))
}

@Test func aSessionQuestionIsAnsweredByTheSessionOrTheUser() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try FileManager.default.createDirectory(atPath: x.root + "/home", withIntermediateDirectories: true)
	x.git(x.root, ["init", "-q", "-b", "main", "app"])
	x.commit(x.app, "a.txt")
	try #require(x.must(["project", "off", "scout"]) != nil)
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let store = try #require(Store(x.root + "/store/slycbar.db"))
	let project = try #require(store.rows("SELECT id FROM projects").first?.int(0))
	for label in ["Q1", "Q2"] {
		#expect(store.exec("INSERT INTO questions (project_id, session, label, text, asked_at) VALUES (?, 'abc-123', ?, 'which name does the column take', '2026-01-01T00:00:00Z')", [project, label]))
	}
	let session = x.slybar(["tasks", "answer", "abc-123", "Q1", "the", "name", "is", "held"])
	#expect(session.code == 0)
	#expect(session.out.contains("session abc-123: Q1 answered"))
	let held = store.rows("SELECT answer, answered_by FROM questions WHERE project_id = ? AND label = 'Q1'", [project]).first
	#expect(held?.text(0) == "the name is held")
	#expect(held?.text(1) == "session")
	let user = x.slybar(["tasks", "answer", "abc-123", "Q2", "taken", "from", "slyed"], from: "slyed")
	#expect(user.code == 0)
	#expect(store.rows("SELECT answered_by FROM questions WHERE project_id = ? AND label = 'Q2'", [project]).first?.text(0) == "user")
	#expect(x.slybar(["tasks", "answer", "abc-123", "Q1", "again"]).code == 3)
	#expect(x.slybar(["tasks", "answer", "other", "Q2", "again"]).code == 2)
}

private func stored(_ x: Served) -> Store? {
	Store(x.root + "/store/slycbar.db")
}

@Test func aPlanRunBecomesThePlanItsSpecItsTasksAndTheirDependencies() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	x.claude([x.entry("a"), x.entry("b", after: ["a"]), x.entry("c")])
	let made = x.slybar(["tasks", "plan", "add", "three", "files"])
	#expect(made.code == 0)
	#expect(made.out.contains("plan 1: Five files"))
	#expect(made.out.contains("task 2\tb\tMake b"))
	let store = try #require(stored(x))
	#expect(store.rows("SELECT title FROM plans").map { $0.text(0) } == ["Five files"])
	#expect(store.rows("SELECT note FROM plan_nodes WHERE kind = 'spec'").first?.text(0) == "Add the five files so that each one stands alone.")
	#expect(store.rows("SELECT name, target FROM plan_nodes WHERE target_kind = 'task' ORDER BY id").map { "\($0.text(0)) \($0.text(1))" } == ["a 1", "b 2", "c 3"])
	#expect(store.rows("SELECT count(*) FROM links WHERE source_kind = 'plan_node' AND rel = 'depends on'").first?.int(0) == 1)
	let board = try #require(Base.parse("{\"rows\": " + x.slybar(["tasks", "rows", "--json"]).out + "}")?["rows"] as? [Json])
	#expect(board.map { "\($0["id"] ?? "") \($0["status"] ?? "") \($0["depends"] ?? "") \($0["scope"] ?? "") \($0["plan"] ?? "")" } == ["1 draft [] [a.txt] 1", "2 draft [1] [b.txt] 1", "3 draft [] [c.txt] 1"])
	#expect(x.slybar(["tasks", "get", "2", "depends"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "[1]")
	#expect(store.rows("SELECT agent FROM task_sections WHERE heading = 'Trace' AND task_id = 2").first?.text(0) == "plan")
	let sheet = Review.read(store, try #require(store.rows("SELECT id FROM reviews WHERE plan_id = 1").first?.int(0)))
	#expect((sheet["changes"] as? [Json])?.count == 4)
	#expect(sheet["state"] as? String == "open")
	#expect(sheet["plan_id"] as? Int == 1)
	#expect(x.slybar(["tasks", "plan"]).code == 2)
}

@Test func aPlanThatNamesAMissingDependencyIsRefusedWholeAndStoresNothing() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	x.claude([x.entry("a"), x.entry("b", after: ["ghost"])])
	let made = x.slybar(["tasks", "plan", "two files"])
	#expect(made.code == 2)
	let store = try #require(stored(x))
	#expect(store.rows("SELECT count(*) FROM plans").first?.int(0) == 0)
	#expect(store.rows("SELECT count(*) FROM tasks").first?.int(0) == 0)
}

@Test func runStartsOnlyTasksWhoseDependenciesAreDoneAndNeverMoreThanThree() throws {
	let x = Served()
	defer {
		Base.write(x.root + "/release", "")
		Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
		try? FileManager.default.removeItem(atPath: x.root)
	}
	try #require(x.prepare("{}"))
	x.claude([x.entry("a"), x.entry("b", after: ["a"]), x.entry("c"), x.entry("d"), x.entry("e")])
	try #require(x.must(["tasks", "plan", "add", "five", "files"]) != nil)
	let before = x.slybar(["tasks", "run", "1"])
	#expect(before.out.contains("plan 1: not approved in Slyed"))
	#expect(!before.out.contains(": worker "))
	try #require(stored(x)).exec("UPDATE reviews SET state = 'approved' WHERE plan_id = 1")
	let first = x.slybar(["tasks", "run", "1"])
	#expect(first.code == 0)
	#expect(first.out.components(separatedBy: "\n").filter { $0.contains(": worker ") }.count == 3)
	let store = try #require(stored(x))
	func states() -> [String] { store.rows("SELECT status FROM tasks ORDER BY id").map { $0.text(0) } }
	#expect(states() == ["doing", "draft", "doing", "doing", "draft"])
	let sessions = try #require(Base.parse("{\"rows\": " + x.slybar(["tasks", "rows", "--keys", "session", "--json"]).out + "}")?["rows"] as? [Json])
	#expect(sessions.filter { !($0["session"] as? String ?? "").isEmpty }.count == 3)
	let held = x.slybar(["tasks", "run"])
	#expect(held.out.contains("run: nothing to start, 3 of 3 workers running"))
	#expect(held.out.contains("waits: 2\ton 1"))
	#expect(states() == ["doing", "draft", "doing", "doing", "draft"])
	Base.write(x.root + "/release", "")
	for _ in 0..<50 where Base.run("/usr/bin/pgrep", ["-f", x.root + "/fake-claude.sh"]).code == 0 {
		Thread.sleep(forTimeInterval: 0.2)
	}
	let blocked = x.slybar(["tasks", "run"])
	#expect(blocked.out.contains(": worker "))
	#expect(states() == ["doing", "draft", "doing", "doing", "doing"])
	#expect(blocked.out.contains("waits: 2\ton 1"))
	#expect(x.slybar(["tasks", "put", "1", "status", "done"]).code == 0)
	let after = x.slybar(["tasks", "run"])
	#expect(after.out.contains("task 2: worker "))
	#expect(states() == ["done", "doing", "doing", "doing", "doing"])
}

@Test func theMcpListsPlanRunAskAndAnswerAndPlanRunsThroughTheSameCommand() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	x.claude([x.entry("a"), x.entry("b", after: ["a"])])
	let lines = [
		#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#,
		#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"plan","arguments":{"order":"add two files"}}}"#,
	]
	let ran = x.slybar(["mcp"], input: lines.joined(separator: "\n") + "\n")
	let answers = ran.out.split(separator: "\n").compactMap { Base.parse(String($0)) }
	let listed = ((answers.first { $0["id"] as? Int == 1 }?["result"] as? Json)?["tools"] as? [Json])?.compactMap { $0["name"] as? String } ?? []
	#expect(listed.contains("plan") && listed.contains("run") && listed.contains("ask") && listed.contains("answer"))
	let result = answers.first { $0["id"] as? Int == 2 }?["result"] as? Json
	#expect(result?["isError"] as? Bool == false)
	#expect(((result?["content"] as? [Json])?.first?["text"] as? String)?.contains("plan 1: Five files") == true)
	let store = try #require(stored(x))
	#expect(store.rows("SELECT count(*) FROM tasks").first?.int(0) == 2)
}

@Test func aReplyWithANewQuestionLineStoresItWithoutWhyOrOptionsAndPutsTheSheetUpOnce() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let log = x.transcript("The column is not decided.\n\n**Questions**\n\nQ1: should the new column be called label or name here?")
	let stop: Json = ["hook_event_name": "Stop", "session_id": "s1", "cwd": x.checkout, "transcript_path": log]
	#expect(x.hook(stop).code == 0)
	let store = try #require(stored(x))
	#expect(store.rows("SELECT label, session FROM questions").map { "\($0.text(0)) \($0.text(1))" } == ["Q1 s1"])
	let row = try #require(store.rows("SELECT why, coalesce(options, ''), coalesce(summary, ''), coalesce(unchecked, '') FROM questions").first)
	#expect(row.text(0).isEmpty && row.text(1).isEmpty && row.text(2).isEmpty && row.text(3).isEmpty)
	let first = x.sheet
	#expect(first["round"] as? Int == 1)
	let asked = try #require(first["questions"] as? [Json])
	#expect(asked.count == 1)
	#expect((asked[0]["text"] as? String)?.contains("should the new column be called") == true)
	#expect(asked[0]["why"] as? String == "")
	#expect(asked[0]["summary"] as? String == "")
	#expect((asked[0]["options"] as? [String])?.isEmpty == true)
	#expect((asked[0]["unchecked"] as? [String])?.isEmpty == true)
	#expect(x.hook(stop).code == 0)
	#expect(x.sheet["round"] as? Int == 1)
	#expect(store.rows("SELECT count(*) FROM questions").first?.int(0) == 1)
}

@Test func aQuestionHeardNamingATaskHasAnEmptyWhy() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let log = x.transcript("Held.\n\n**Questions**\n\nQ1, on #1: should the new column be called label or name here?")
	#expect(x.hook(["hook_event_name": "Stop", "session_id": "s1", "cwd": x.checkout, "transcript_path": log]).code == 0)
	let store = try #require(stored(x))
	let row = try #require(store.rows("SELECT task_id, why FROM questions").first)
	#expect(row.int(0) == 1)
	#expect(row.text(1).isEmpty)
}

@Test func anAskCarriesThreeOptionsASummaryAndWhatWasNotCheckedOnTheQuestionAndTheSheet() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let ran = x.slybar(["tasks", "ask", "1", "Q1", "which", "name", "does", "the", "column", "take", "--why", "the name is not in the task or the code", "--about", "contract"] + Served.given)
	#expect(ran.code == 0)
	let store = try #require(stored(x))
	let row = try #require(store.rows("SELECT options, summary, unchecked, suggestion FROM questions").first)
	#expect(row.text(0) == "yes, as the task says\nno, keep it as it is\nask the user again later")
	#expect(row.text(1) == "yes")
	#expect(row.text(2) == "the task words were not read in full\n`Tasks.swift` may have changed since")
	#expect(!row.has(3))
	let asked = try #require(x.sheet["questions"] as? [Json])
	#expect(asked[0]["options"] as? [String] == ["yes, as the task says", "no, keep it as it is", "ask the user again later"])
	#expect(asked[0]["summary"] as? String == "yes")
	#expect(asked[0]["unchecked"] as? [String] == ["the task words were not read in full", "`Tasks.swift` may have changed since"])
	#expect(asked[0]["project"] as? String == "app")
	#expect(!(asked[0]["at"] as? String ?? "").isEmpty)
	#expect(asked[0]["suggestion"] == nil)
}

@Test func anAskWithoutThreeOptionsAndASummaryIsRefusedAndAStepOrDecisionTakesNone() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let words = ["tasks", "ask", "1", "Q1", "which", "name", "does", "the", "column", "take", "--why", "the name is not in the task or the code", "--about", "contract"]
	#expect(x.slybar(words).code == 2)
	#expect(x.slybar(words + ["--option", "yes", "--option", "no", "--summary", "two ways"]).code == 2)
	#expect(x.slybar(words + Array(Served.given.prefix(6))).code == 2)
	#expect(x.slybar(["tasks", "ask", "1", "D1", "Called", "the", "file", "a.txt", "--shape", "decision", "--summary", "named"]).code == 2)
	#expect(x.slybar(["tasks", "ask", "s-77", "T1", "Push", "main", "--shape", "todo", "--command", "git push", "--option", "yes"]).code == 2)
	let store = try #require(stored(x))
	#expect(store.rows("SELECT 1 FROM questions").isEmpty)
}

@Test func askSaysInItsOneLineThatTheQuestionIsBeforeTheUserInSlyed() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let ran = x.slybar(["tasks", "ask", "1", "Q1", "which", "name", "does", "the", "column", "take", "--why", "the name is not in the task or the code", "--about", "contract"] + Served.given)
	#expect(ran.code == 0)
	#expect(ran.out.trimmingCharacters(in: .whitespacesAndNewlines) == "task 1: Q1 open, blocked, now before the user in Slyed")
	let asked = try #require(x.sheet["questions"] as? [Json])
	#expect(asked.map { $0["label"] as? String } == ["Q1"])
	#expect(asked.first?["task"] as? String == "1")
}

@Test func theSessionStartTextPointsAtTheTasksSkillOnlyWhenTasksIsOnAndATaskIsOpen() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	func told() -> String {
		let said = Base.parse(x.hook(["hook_event_name": "SessionStart", "session_id": "s1", "cwd": x.checkout]).out)
		return (said?["hookSpecificOutput"] as? Json)?["additionalContext"] as? String ?? ""
	}
	#expect(!told().contains("open on the board"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let on = told()
	#expect(on.contains("1 open on the board"))
	#expect(on.contains("slyed continue"))
	#expect(on.contains("the mcp tool ask, with the id s1"))
	#expect(!on.contains("mcp tool plan"))
	#expect(on.contains("Memory holds the user's answers"))
	try #require(x.must(["project", "off", "tasks"]) != nil)
	#expect(!told().contains("open on the board"))
	#expect(told().contains("Memory holds the user's answers"))
	try #require(x.must(["project", "on", "tasks"]) != nil)
	try #require(x.must(["project", "off", "memory"]) != nil)
	let alone = told()
	#expect(alone.contains("open on the board"))
	#expect(!alone.contains("Memory holds the user's answers"))
}

@Test func aFolderNeverAskedAboutIsToldToAskWhetherSlycbarIsUsedFirst() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try FileManager.default.createDirectory(atPath: x.root + "/home", withIntermediateDirectories: true)
	x.git(x.root, ["init", "-q", "-b", "main", "app"])
	x.commit(x.app, "a.txt")
	let said = Base.parse(x.hook(["hook_event_name": "SessionStart", "session_id": "s1", "cwd": x.checkout]).out)
	let text = (said?["hookSpecificOutput"] as? Json)?["additionalContext"] as? String ?? ""
	#expect(text.contains("Put one question to the user with the AskUserQuestion tool"))
	#expect(text.contains("Which parts of Slyed are on in " + x.checkout))
	#expect(text.contains("slyed project on --parts <the parts picked, lowercase, separated by commas> --root " + x.checkout))
	#expect(text.contains("slyed project off --root " + x.checkout))
	#expect(text.contains("never edit .claude/settings.local.json yourself"))
	#expect(text.contains("takes effect when the session is restarted"))
	#expect(!text.contains("mcp tool plan"))
}

@Test func noSwitchesTheFolderOffInItsLocalSettingsAndKeepsWhatTheFileHeld() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try FileManager.default.createDirectory(atPath: x.root + "/home", withIntermediateDirectories: true)
	x.git(x.root, ["init", "-q", "-b", "main", "app"])
	x.commit(x.app, "a.txt")
	let file = x.app + "/.claude/settings.local.json"
	let none = try #require(x.must(["project", "off", "memory"]))
	#expect(!none.contains("takes effect"))
	#expect(!FileManager.default.fileExists(atPath: file))
	try FileManager.default.createDirectory(atPath: x.app + "/.claude", withIntermediateDirectories: true)
	Base.write(file, "{\"permissions\": {\"allow\": [\"Bash(ls:*)\"]}, \"enabledPlugins\": {\"other@market\": true}}")
	let off = try #require(x.must(["project", "off"]))
	#expect(off.contains("it takes effect when the session is restarted"))
	var held = Base.json(file)
	let plugins = held["enabledPlugins"] as? Json
	#expect(plugins?["slyed@slycbar"] as? Bool == false)
	#expect(plugins?["other@market"] as? Bool == true)
	#expect((held["permissions"] as? Json)?["allow"] as? [String] == ["Bash(ls:*)"])
	#expect(x.slybar(["project"]).out.contains("off"))
	try #require(x.must(["project", "on"]) != nil)
	held = Base.json(file)
	#expect((held["enabledPlugins"] as? Json)?["slyed@slycbar"] as? Bool == true)
	#expect((held["enabledPlugins"] as? Json)?["other@market"] as? Bool == true)
	Base.write(file, "not json")
	let refused = x.slybar(["project", "off"])
	#expect(refused.code == 2)
	#expect(Base.read(file) == "not json")
}

@Test func theMcpAsksAndAnswersAQuestionAndTheSessionRecordsItsDecisionAfterYouDecide() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	func call(_ line: String) -> String? {
		let ran = x.slybar(["mcp"], input: line + "\n")
		return (((Base.parse(ran.out.split(separator: "\n").first.map(String.init) ?? "")?["result"] as? Json)?["content"] as? [Json])?.first?["text"] as? String)
	}
	#expect(call(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"ask","arguments":{"id":1,"label":"Q1","words":"which name does the column take","why":"the name is not in the task or the code","about":"contract","options":["yes, as the task says","no, keep it as it is","ask the user again later"],"summary":"yes","unchecked":["the task words were not read in full"]}}}"#)?.contains("task 1: Q1 open, blocked, now before the user in Slyed") == true)
	#expect((x.sheet["questions"] as? [Json])?.first?["summary"] as? String == "yes")
	#expect(call(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"answer","arguments":{"id":"1","label":"Q1","words":"the column is called label"}}}"#)?.contains("task 1: Q1 answered") == true)
	let store = try #require(stored(x))
	#expect(store.rows("SELECT answer, answered_by FROM questions").map { "\($0.text(0)) \($0.text(1))" } == ["the column is called label session"])
	let project = try #require(store.rows("SELECT id FROM projects").first?.int(0))
	#expect(store.exec("INSERT INTO questions (project_id, session, label, text, asked_at, answer, answered_by, answered_at) VALUES (?, 'abc-123', 'Q2', 'which name does the table take', '2026-01-01T00:00:00Z', 'you decide', 'session', '2026-01-01T00:00:00Z')", [project]))
	let decided = x.slybar(["tasks", "answer", "abc-123", "Q2", "the", "table", "is", "called", "sheet"])
	#expect(decided.code == 0)
	#expect(store.rows("SELECT answer FROM questions WHERE label = 'Q2'").first?.text(0) == "the table is called sheet")
}

@Test func aQuestionSheetCountsItsQuestionsAmongTheDecidedAndTheWaiting() throws {
	let folder = NSTemporaryDirectory() + "slycbar-sheet-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? FileManager.default.removeItem(atPath: folder) }
	try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
	let store = try #require(Store(folder + "/store.db"))
	let project = try #require(Index.project(store, "/repo/app", create: true))
	let now = Tasks.stamp()
	for (label, answer) in [("Q1", nil), ("Q2", nil), ("Q3", "yes")] as [(String, String?)] {
		#expect(store.exec("INSERT INTO questions (project_id, session, label, text, asked_at, answer, answered_by, answered_at) VALUES (?, 's1', ?, ?, ?, ?, 'user', ?)", [project, label, "which name for " + label, now, answer, now]))
	}
	let id = try #require(Review.write(store, nil, ["kind": "questions", "title": "Questions of app", "dir": "/repo/app", "state": "open"] as Json))
	let found = Review.status(store, id)
	#expect(found["pending"] as? Int == 2)
	#expect(found["decided"] as? Int == 1)
	let judged = Review.judge(store, id, ["questions": [["label": "Q1", "task": "s1", "status": "skipped"] as Json]] as Json)
	#expect(judged)
	let asked = try #require(Review.read(store, id)["questions"] as? [Json])
	#expect(asked.map { $0["status"] as? String } == ["skipped", "pending", "answered"])
	#expect(Review.status(store, id)["decided"] as? Int == 2)
}

@Test func askTakesOnlyWhatTheDomainOfTheTaskMayAskAndTakeKnowsTheCheckKind() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "frontend"]) != nil)
	try #require(x.must(["tasks", "take", "Write the usage page", "usage-page", "feature", "documentation"]) != nil)
	try #require(x.must(["tasks", "take", "Rename the second column", "second-column", "bug", "backend"]) != nil)
	func ask(_ id: String, _ about: String) -> (code: Int32, out: String) {
		x.slybar(["tasks", "ask", id, "Q1", "which", "name", "does", "the", "column", "take", "--why", "the name is not in the task or the code", "--about", about] + Served.given)
	}
	#expect(ask("1", "contract").code == 2)
	#expect(ask("2", "name").code == 2)
	#expect(ask("3", "contract").code == 2)
	#expect(ask("3", "behaviour").code == 0)
	#expect(ask("1", "name").code == 0)
	let store = try #require(stored(x))
	#expect(store.rows("SELECT task_id FROM questions ORDER BY task_id").map { $0.int(0) } == [1, 3])
	let check = x.slybar(["tasks", "take", "Check that syncing works", "sync-check", "check", "access"])
	#expect(check.code == 0)
	#expect(x.slybar(["tasks", "get", "4", "type"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "check")
	#expect(x.slybar(["tasks", "take", "Tidy the drawer", "tidy-drawer", "chore", "access"]).code == 2)
}

@Test func treeTakesUpOnlyTheTaskNextNamesAndShowPrintsATreeOnlyOnceItIsCut() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "take", "Rename the second column", "second-column", "bug", "backend"]) != nil)
	let refused = x.slybar(["tasks", "tree", "1"])
	#expect(refused.code == 3)
	#expect(refused.out.contains("task 1: not next, task 2 is"))
	try #require(x.must(["tasks", "scope", "2", "second.txt"]) != nil)
	try #require(x.must(["tasks", "section", "2", "Trace"], input: "the second column is renamed\n") != nil)
	#expect(!x.slybar(["tasks", "show", "2"]).out.contains("tree: fix/2-second-column"))
	try #require(x.must(["tasks", "tree", "2"]) != nil)
	#expect(x.slybar(["tasks", "show", "2"]).out.contains("tree: fix/2-second-column"))
	#expect(!x.slybar(["tasks", "show", "1"]).out.contains("feat/1-first-file"))
	#expect(!x.slybar(["tasks", "board"]).out.contains("\tfeat/1-first-file"))
}

@Test func aSecondTaskCutFromTheSameBaseReusesTheBaselineGateResultInsteadOfRunningTheGateAgain() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let counter = x.root + "/gate-count"
	let gate = "echo ran >> " + counter
	try #require(x.prepare(Base.text(["gate": gate] as Json)))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "take", "Rename the second column", "second-column", "bug", "backend"]) != nil)
	for id in ["1", "2"] {
		try #require(x.must(["tasks", "scope", id, "file-" + id + ".txt"]) != nil)
		try #require(x.must(["tasks", "section", id, "Trace"], input: "the file is added\n") != nil)
	}
	let first = try #require(x.must(["tasks", "tree", "2"]))
	#expect(first.contains("baseline: ") && !first.contains("reused"))
	#expect(Base.read(counter).components(separatedBy: "\n").filter { !$0.isEmpty }.count == 1)
	let second = try #require(x.must(["tasks", "tree", "1"]))
	#expect(second.contains("run once for task 2 and reused"), "\(second)")
	#expect(Base.read(counter).components(separatedBy: "\n").filter { !$0.isEmpty }.count == 1)
	let store = try #require(Store(x.root + "/store/slycbar.db"))
	let rows = store.rows("SELECT task_id, head, status, output FROM task_gates WHERE ran = ? ORDER BY task_id", ["baseline " + gate])
	#expect(rows.map { $0.int(0) } == [1, 2] && Set(rows.map { $0.text(1) }).count == 1 && rows.allSatisfy { $0.text(2) == "passed" } && rows[0].text(3) == "run once for task 2 and reused\n" + rows[1].text(3))
}

@Test func aRepoThatNeverPushesIsReadyAndOnTheBoardWithoutAnIssueAServedLineOrAPullRequest() throws {
	func run(_ facts: String) throws -> (ready: (code: Int32, out: String), board: String) {
		let x = Served()
		defer { try? FileManager.default.removeItem(atPath: x.root) }
		try #require(x.prepare(facts))
		try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
		x.git(x.app, ["branch", "feat/1-first-file"])
		try #require(x.must(["tasks", "put", "1", "status", "done"]) != nil)
		try #require(x.must(["tasks", "section", "1", "Result"], input: "the first file is added\n") != nil)
		return (x.slybar(["tasks", "ready"]), x.slybar(["tasks", "board"]).out)
	}
	let local = try run("{\"local\": true}")
	#expect(local.ready.code == 0)
	#expect(local.ready.out.contains("ready: main, every done task merged"))
	#expect(!local.board.contains("not synced"))
	#expect(!local.board.contains("no PR"))
	let pushing = try run("{}")
	#expect(pushing.ready.code == 3)
	#expect(pushing.ready.out.contains("task 1: no issue"))
	#expect(pushing.ready.out.contains("task 1: no served: line"))
	#expect(pushing.board.contains("not synced\tno PR"))
}

@Test func aSessionThatTookTasksHoldsThemAndAgentsListNamesThem() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try FileManager.default.createDirectory(atPath: x.root + "/claude/sessions", withIntermediateDirectories: true)
	let manifest: Json = ["pid": Int(getpid()), "sessionId": "sess-1", "cwd": x.app, "name": "worker", "status": "idle"]
	Base.write(x.root + "/claude/sessions/\(getpid()).json", Base.text(manifest))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	#expect(x.slybar(["tasks", "get", "1", "session"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "sess-1")
	#expect(x.slybar(["agents", "list"]).out.contains("tasks 1"))
}

@Test func aDoingTaskWithNoSessionIsLetGoOnceItIsQuietAndTreeTakesItUpUnderTheSessionThatAsks() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{\"expire\": 0}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "scope", "1", "first.txt"]) != nil)
	try #require(x.must(["tasks", "section", "1", "Trace"], input: "the first file is added\n") != nil)
	try #require(x.must(["tasks", "tree", "1"]) != nil)
	#expect(x.slybar(["tasks", "get", "1", "session"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "")
	try FileManager.default.createDirectory(atPath: x.root + "/claude/sessions", withIntermediateDirectories: true)
	let manifest: Json = ["pid": Int(getpid()), "sessionId": "sess-2", "cwd": x.app, "name": "worker", "status": "idle"]
	Base.write(x.root + "/claude/sessions/\(getpid()).json", Base.text(manifest))
	let taken = x.slybar(["tasks", "tree", "1"])
	#expect(taken.code == 0)
	#expect(taken.out.contains("doing under session sess-2"))
	#expect(x.slybar(["tasks", "get", "1", "session"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "sess-2")
	try FileManager.default.removeItem(atPath: x.root + "/claude/sessions/\(getpid()).json")
	try #require(x.must(["tasks", "put", "1", "session", ""]) != nil)
	let later = x.slybar(["tasks", "take", "Rename the second column", "second-column", "bug", "backend"])
	#expect(later.out.contains("release: task 1 was quiet"))
	#expect(x.slybar(["tasks", "get", "1", "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "draft")
}

@Test func theBriefLooksUpCodeFromTheTaskAndItsAnswersNotFromWhatIsStillAsked() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "ask", "1", "Q1", "which", "zebrafish", "migration", "does", "it", "take", "--why", "the name is not in the task or the code", "--about", "contract"] + Served.given) != nil)
	let brief = x.slybar(["tasks", "brief", "1"]).out
	#expect(brief.contains("Q1: which zebrafish migration does it take"))
	let looked = brief.components(separatedBy: "\n").first { $0.hasPrefix("code, for") } ?? ""
	#expect(looked.contains("file"))
	#expect(!looked.contains("zebrafish"))
}

@Test func aQuestionAboutSeveralTasksIsStoredOnEachAndAnsweredOnAllByOneAnswer() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "take", "Rename the second column", "second-column", "bug", "backend"]) != nil)
	let log = x.transcript("Both are held.\n\n**Questions**\n\nQ1, on #1 and #2: should the new column be called label or name here?")
	let stop: Json = ["hook_event_name": "Stop", "session_id": "s1", "cwd": x.checkout, "transcript_path": log]
	#expect(x.hook(stop).code == 0)
	let store = try #require(stored(x))
	#expect(store.rows("SELECT task_id, label, session FROM questions ORDER BY task_id").map { "\($0.int(0)) \($0.text(1)) \($0.text(2))" } == ["1 Q1 s1", "2 Q1 s1"])
	#expect(x.slybar(["tasks", "answer", "1", "Q1", "it", "is", "called", "label"]).code == 0)
	#expect(store.rows("SELECT answer FROM questions ORDER BY task_id").map { $0.text(0) } == ["it is called label", "it is called label"])
	#expect(x.slybar(["tasks", "get", "2", "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "draft")
}

private func sessioned(_ x: Served, _ id: String, socket: String = "") {
	let folder = x.root + "/claude/sessions"
	try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
	Base.write(folder + "/\(getpid()).json", Base.text(["pid": Int(getpid()), "sessionId": id, "cwd": x.app, "name": "app", "status": "idle", "messagingSocketPath": socket] as Json))
}

@Test func anAnswerToAWorkerWhoseSessionEndedResumesThatSessionWithTheAnswerAsItsPrompt() throws {
	let x = Served()
	defer {
		Base.write(x.root + "/release", "")
		Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
		try? FileManager.default.removeItem(atPath: x.root)
	}
	try #require(x.prepare("{}"))
	x.claude([x.entry("a")])
	try #require(x.must(["tasks", "plan", "add", "one", "file"]) != nil)
	try #require(stored(x)).exec("UPDATE reviews SET state = 'approved' WHERE plan_id = 1")
	#expect(x.slybar(["tasks", "run", "1"]).out.contains("task 1: worker "))
	let store = try #require(stored(x))
	let worker = x.slybar(["tasks", "get", "1", "session"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
	#expect(!worker.isEmpty)
	Base.write(x.root + "/release", "")
	for _ in 0..<50 where Base.run("/usr/bin/pgrep", ["-f", x.root + "/fake-claude.sh"]).code == 0 {
		Thread.sleep(forTimeInterval: 0.2)
	}
	try #require(x.must(["tasks", "ask", "1", "Q1", "should", "the", "file", "be", "called", "a.txt", "--why", "the name is not in the task or the code", "--about", "contract"] + Served.given) != nil)
	Base.write(x.root + "/fake-claude.sh", "#!/bin/sh\ncase \"$*\" in\n*--resume*) printf '%s\\n' \"$*\" > '\(x.root)/resumed.args'; cat > '\(x.root)/resumed.prompt' ;;\n*) cat > /dev/null ;;\nesac\n")
	try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: x.root + "/fake-claude.sh")
	let answered = x.slybar(["tasks", "answer", "1", "Q1", "yes", "call", "it", "a.txt"], from: "slyed")
	#expect(answered.code == 0)
	#expect(answered.out.contains("task 1: Q1 answered, worker resumed"))
	for _ in 0..<50 where Base.read(x.root + "/resumed.prompt").isEmpty {
		Thread.sleep(forTimeInterval: 0.2)
	}
	let args = Base.read(x.root + "/resumed.args")
	#expect(args.contains("-p"))
	#expect(args.contains("--resume " + worker))
	#expect(!args.contains("--session-id"))
	#expect(Base.read(x.root + "/resumed.prompt").contains("yes call it a.txt"))
	#expect(store.rows("SELECT delivered FROM questions").first?.text(0).hasPrefix("worker resumed") == true)
	#expect(x.slybar(["tasks", "get", "1", "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "doing")
}

@Test func anAnswerGoesToTheRunningSessionOnItsSocketAndIsKeptOnTheTaskWhenNoSessionRuns() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let socket = x.root + "/s"
	let heard = x.root + "/heard.txt"
	let listener = Process()
	listener.executableURL = URL(fileURLWithPath: "/bin/sh")
	listener.arguments = ["-c", "/usr/bin/nc -lU '\(socket)' > '\(heard)'"]
	try listener.run()
	defer { listener.terminate() }
	for _ in 0..<50 where !FileManager.default.fileExists(atPath: socket) {
		Thread.sleep(forTimeInterval: 0.1)
	}
	sessioned(x, "sess-1", socket: socket)
	try #require(x.must(["tasks", "ask", "1", "Q1", "should", "the", "file", "be", "called", "a.txt", "--why", "the name is not in the task or the code", "--about", "contract"] + Served.given) != nil)
	let store = try #require(stored(x))
	#expect(store.rows("SELECT session FROM questions").first?.text(0) == "sess-1")
	let sent = x.slybar(["tasks", "answer", "1", "Q1", "call", "it", "a.txt"], from: "slyed")
	#expect(sent.out.contains("task 1: Q1 answered, sent to the session"))
	for _ in 0..<50 where Base.read(heard).isEmpty {
		Thread.sleep(forTimeInterval: 0.1)
	}
	#expect(Base.read(heard).contains("call it a.txt"))
	try? FileManager.default.removeItem(atPath: x.root + "/claude/sessions/\(getpid()).json")
	try #require(x.must(["tasks", "ask", "1", "Q2", "should", "the", "file", "be", "empty", "--why", "the content is not in the task or the code", "--about", "contract"] + Served.given) != nil)
	let kept = x.slybar(["tasks", "answer", "1", "Q2", "empty"], from: "slyed")
	#expect(kept.out.contains("task 1: Q2 answered, kept on the task"))
	#expect(x.slybar(["tasks", "brief", "1"]).out.contains("A: empty"))
	#expect(x.slybar(["tasks", "answer", "1", "Q1", "again"], from: "slyed").code == 3)
}

@Test func aGateTodoIsStoredListedBesideTheQuestionsAndClosedByTheAnswerCommand() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let ran = x.slybar(["tasks", "ask", "s-77", "T1", "Push", "main", "by", "hand", "--shape", "todo", "--command", "git push origin main", "--link", "https://example.com/runbook"])
	#expect(ran.code == 0)
	#expect(ran.out.contains("session s-77: T1 open as a todo"))
	#expect(x.slybar(["tasks", "ask", "s-77", "T2", "Push", "main", "by", "hand", "--shape", "todo", "--command", "git push origin main", "--link", "https://example.com/runbook"]).code == 3)
	#expect(x.slybar(["tasks", "ask", "s-77", "T2", "Push", "main", "--shape", "todo"]).code == 2)
	let asked = try #require(x.sheet["questions"] as? [Json])
	#expect(asked.count == 1)
	#expect(asked[0]["shape"] as? String == "todo")
	#expect(asked[0]["label"] as? String == "T1")
	#expect(asked[0]["command"] as? String == "git push origin main")
	#expect(asked[0]["link"] as? String == "https://example.com/runbook")
	#expect(asked[0]["status"] as? String == "pending")
	let store = try #require(stored(x))
	#expect(store.rows("SELECT options FROM questions").first?.has(0) == false)
	let done = x.slybar(["tasks", "answer", "s-77", "T1", "--done"], from: "slyed")
	#expect(done.code == 0)
	#expect(done.out.contains("session s-77: T1 done, kept on the question"))
	let row = try #require(store.rows("SELECT answer, outcome, answered_by, delivered FROM questions").first)
	#expect(row.text(0) == "done" && row.text(1) == "done" && row.text(2) == "user" && row.text(3) == "kept on the question")
	#expect(x.slybar(["tasks", "questions"]).code == 3)
}

@Test func aCommandRefusedAfterAnApprovalIsSeenByTheFailureHookAndListedAsATodoOnce() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let refused: Json = ["hook_event_name": "PostToolUseFailure", "session_id": "s1", "cwd": x.checkout, "tool_name": "Bash", "tool_input": ["command": "git push origin main", "description": "Push main to origin"] as Json, "error": "Permission to use Bash with command git push origin main has been denied."]
	#expect(x.hook(refused).code == 0)
	#expect(x.hook(refused).code == 0)
	var failed = refused
	failed["tool_input"] = ["command": "false"] as Json
	failed["error"] = "Exit code 1"
	#expect(x.hook(failed).code == 0)
	let store = try #require(stored(x))
	let rows = store.rows("SELECT label, session, text, shape, command FROM questions")
	#expect(rows.count == 1)
	#expect(rows.first.map { "\($0.text(0)) \($0.text(1)) \($0.text(2)) \($0.text(3)) \($0.text(4))" } == "T1 s1 Push main to origin todo git push origin main")
	let asked = try #require(x.sheet["questions"] as? [Json])
	#expect(asked.first?["shape"] as? String == "todo")
}

@Test func theSameLabelAskedAgainBySessionLeavesOneOpenRowAndALegacyCopyIsListedOnce() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let first = x.transcript("Not decided.\n\n**Questions**\n\nQ1: should the new column be called label or name here?")
	#expect(x.hook(["hook_event_name": "Stop", "session_id": "s1", "cwd": x.checkout, "transcript_path": first]).code == 0)
	let second = x.transcript("Still not decided.\n\n**Questions**\n\nQ1: should the new column rather be called title in the end?")
	#expect(x.hook(["hook_event_name": "Stop", "session_id": "s1", "cwd": x.checkout, "transcript_path": second]).code == 0)
	let store = try #require(stored(x))
	let rows = store.rows("SELECT label, text, session FROM questions WHERE answer IS NULL")
	#expect(rows.count == 1)
	#expect(rows.first?.text(1) == "should the new column rather be called title in the end?")
	sessioned(x, "s2")
	try #require(x.must(["tasks", "ask", "1", "Q4", "which", "name", "does", "the", "file", "take", "--why", "the name is not in the task or the code", "--about", "contract"] + Served.given) != nil)
	let replaced = x.slybar(["tasks", "ask", "1", "Q4", "which", "other", "name", "does", "the", "file", "take", "--why", "the name is not in the task or the code", "--about", "contract"] + Served.given)
	#expect(replaced.out.contains("Q4 replaced"))
	#expect(store.rows("SELECT text FROM questions WHERE label = 'Q4'").map { $0.text(0) } == ["which other name does the file take"])
	#expect(x.slybar(["tasks", "ask", "1", "Q4", "which", "other", "name", "does", "the", "file", "take", "--why", "the name is not in the task or the code", "--about", "contract"] + Served.given).code == 3)
	let project = try #require(store.rows("SELECT id FROM projects").first?.int(0))
	for session in ["s3", "s4"] {
		#expect(store.exec("INSERT INTO questions (project_id, session, label, text, asked_at) VALUES (?, ?, 'Q4', 'Which other name does the file take', '2026-01-01T00:00:00Z')", [project, session]))
	}
	_ = x.slybar(["tasks", "questions"])
	let asked = try #require(x.sheet["questions"] as? [Json])
	#expect(asked.filter { $0["label"] as? String == "Q4" }.count == 1)
	#expect(x.slybar(["tasks", "answer", "1", "Q4", "x.txt"]).code == 0)
	#expect(store.rows("SELECT count(*) FROM questions WHERE label = 'Q4' AND answer IS NULL").first?.int(0) == 0)
}

@Test func aWithdrawnQuestionLeavesTheOpenListAndIsNotHandedToTheNextTaker() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	for (label, words) in [("Q1", "should the file be called a.txt"), ("Q2", "should the file be empty at first")] {
		try #require(x.must(["tasks", "ask", "1", label] + words.split(separator: " ").map(String.init) + ["--why", "the name is not in the task or the code", "--about", "contract"] + Served.given) != nil)
	}
	let withdrawn = x.slybar(["tasks", "answer", "1", "Q1", "--withdrawn"])
	#expect(withdrawn.code == 0)
	#expect(withdrawn.out.contains("task 1: Q1 withdrawn"))
	let store = try #require(stored(x))
	let row = try #require(store.rows("SELECT answer, outcome FROM questions WHERE label = 'Q1'").first)
	#expect(row.text(0) == "withdrawn" && row.text(1) == "withdrawn")
	_ = x.slybar(["tasks", "questions"])
	let asked = try #require(x.sheet["questions"] as? [Json])
	#expect(asked.map { $0["label"] as? String } == ["Q2"])
	let brief = x.slybar(["tasks", "brief", "1"]).out
	#expect(!brief.contains("  Q1: should the file be called"))
	#expect(brief.contains("Q2: should the file be empty at first"))
	#expect(x.slybar(["tasks", "get", "1", "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "blocked")
}

@Test func aDeletedItemLeavesTheOpenListIsKeptAndTheAskerIsToldAndADecisionIsListedWithoutBlocking() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let decided = x.slybar(["tasks", "ask", "1", "D1", "Called", "the", "file", "a.txt", "on", "you", "decide", "--shape", "decision"])
	#expect(decided.code == 0)
	#expect(x.slybar(["tasks", "get", "1", "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "draft")
	try #require(x.must(["tasks", "ask", "1", "Q1", "should", "the", "file", "be", "empty", "at", "first", "--why", "the content is not in the task or the code", "--about", "contract"] + Served.given) != nil)
	let asked = try #require(x.sheet["questions"] as? [Json])
	#expect(asked.map { $0["label"] as? String }.sorted { ($0 ?? "") < ($1 ?? "") } == ["D1", "Q1"])
	#expect(asked.first { $0["label"] as? String == "D1" }?["shape"] as? String == "decision")
	let gone = x.slybar(["tasks", "answer", "1", "Q1", "--deleted"], from: "slyed")
	#expect(gone.code == 0)
	#expect(gone.out.contains("task 1: Q1 deleted, kept on the task"))
	let store = try #require(stored(x))
	let row = try #require(store.rows("SELECT answer, outcome, answered_by, delivered FROM questions WHERE label = 'Q1'").first)
	#expect(row.text(1) == "deleted" && row.text(2) == "user" && row.text(3) == "kept on the task")
	#expect(x.slybar(["tasks", "get", "1", "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "blocked")
	_ = x.slybar(["tasks", "questions"])
	#expect((x.sheet["questions"] as? [Json])?.map { $0["label"] as? String } == ["D1"])
	let stands = x.slybar(["tasks", "answer", "1", "D1", "--done"], from: "slyed")
	#expect(stands.out.contains("task 1: D1 done"))
}

private let numbered = """
**Names**

1. The column is called label.
2. The table is called sheet,
   which the migration creates.
3. The key is called session.

**Values**

4. The default is empty.
5. The limit is nine.
6. The order is oldest first.
7. The prefix is Q.
8. The suffix is none.

**Files**

9. `Sources/Core/Tasks.swift` holds the parse.
10. `Sources/Store/Store.swift` holds the step.
"""

private func replied(_ x: Served, _ questions: String, session: String = "s1") throws -> Store {
	let log = x.transcript(numbered + "\n\n**Questions**\n\n" + questions)
	let stop: Json = ["hook_event_name": "Stop", "session_id": session, "cwd": x.checkout, "transcript_path": log]
	#expect(x.hook(stop).code == 0)
	return try #require(stored(x))
}

@Test func aQuestionOnTwoPointsStoresThosePointsWithItUnderTheirHeaderAndTheTurnItCameFrom() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let store = try replied(x, "Q1, on 2 and 3: are the table and the key named sheet and session, or which ones instead?")
	let row = try #require(store.rows("SELECT point, text, context, turn FROM questions").first)
	#expect(row.text(0) == "2 and 3")
	#expect(row.text(1) == "are the table and the key named sheet and session, or which ones instead?")
	#expect(row.text(2) == "**Names**\n2. The table is called sheet, which the migration creates.\n3. The key is called session.")
	#expect(row.text(3) == "u1")
}

@Test func aQuestionOnARangeStoresEveryPointOfItAcrossHeaders() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let store = try replied(x, "Q1, on 7 to 10: are these the prefix, the suffix and the two files, or which ones instead?")
	let context = try #require(store.rows("SELECT context FROM questions").first?.text(0))
	let lines = context.components(separatedBy: "\n")
	#expect(lines.filter { $0.first?.isNumber == true }.map { String($0.prefix { $0 != "." }) } == ["7", "8", "9", "10"])
	#expect(lines.filter { $0.hasPrefix("**") } == ["**Values**", "**Files**"])
}

@Test func aQuestionOnAPointTheReplyLacksIsStillRecordedWithNoContext() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let store = try replied(x, "Q1, on 12: is the twelfth point named the way the others are here?")
	let row = try #require(store.rows("SELECT point, context, turn FROM questions").first)
	#expect(row.text(0) == "12")
	#expect(row.text(1) == "")
	#expect(row.text(2) == "u1")
}

@Test func theSheetCarriesThePointItsContextAndTheTurnAndLeavesTheTextWithoutThePointer() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	_ = try replied(x, "Q1, on 4 and 5: are the default and the limit the values you want, or which ones instead?")
	let first = try #require((x.sheet["questions"] as? [Json])?.first)
	#expect(first["text"] as? String == "are the default and the limit the values you want, or which ones instead?")
	#expect(first["point"] as? String == "4 and 5")
	#expect(first["context"] as? String == "**Values**\n4. The default is empty.\n5. The limit is nine.")
	#expect(first["turn"] as? String == "u1")
	#expect(first["session"] as? String == "s1")
}

@Test func pointsFillsAStoredQuestionFromItsTranscriptOnceAndAddsNothingTheSecondTime() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let folder = x.root + "/claude/projects/app"
	try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
	let user = Base.text(["type": "user", "uuid": "u9", "message": ["role": "user", "content": "what do we call them"] as Json] as Json)
	let reply = Base.text(["type": "assistant", "uuid": "a9", "message": ["role": "assistant", "content": [["type": "text", "text": numbered + "\n\n**Questions**\n\nQ3, on 4 to 5: are the default and the limit the values you want, or which ones instead?"] as Json]] as Json] as Json)
	Base.write(folder + "/s9.jsonl", user + "\n" + reply + "\n")
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let store = try #require(stored(x))
	let project = try #require(store.rows("SELECT id FROM projects").first?.int(0))
	#expect(store.exec("INSERT INTO questions (project_id, session, label, point, text, asked_at) VALUES (?, 's9', 'Q3', '4 to 5', 'are the default and the limit the values you want, or which ones instead?', '2026-01-01T00:00:00Z')", [project]))
	#expect(store.exec("INSERT INTO questions (project_id, session, label, point, text, asked_at) VALUES (?, 'gone', 'Q1', '2', 'is the table called sheet or something else here?', '2026-01-01T00:00:00Z')", [project]))
	let first = x.slybar(["tasks", "points"])
	#expect(first.code == 0)
	#expect(first.out.contains("points: 1 filled, 1 not found"))
	let row = try #require(store.rows("SELECT context, turn FROM questions WHERE label = 'Q3'").first)
	#expect(row.text(0) == "**Values**\n4. The default is empty.\n5. The limit is nine.")
	#expect(row.text(1) == "u9")
	let second = x.slybar(["tasks", "points"])
	#expect(second.out.contains("points: 0 filled, 1 not found"))
	#expect(store.rows("SELECT context, turn FROM questions WHERE label = 'Q3'").first?.text(0) == row.text(0))
	#expect(store.rows("SELECT count(*) FROM questions").first?.int(0) == 2)
}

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

@Test func askTakesAQuestionOfAnyShapeOnASessionIdWhereNoTaskHoldsIt() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let why = ["--why", "the name is not in the task or the code"]
	let first = x.slybar(["tasks", "ask", "s-77", "Q1", "which", "name", "does", "the", "column", "take"] + why + ["--shape", "choice", "--choices", "label|name"] + Served.given)
	#expect(first.code == 0)
	#expect(first.out.trimmingCharacters(in: .whitespacesAndNewlines) == "session s-77: Q1 open, now before the user in Slyed")
	let again = x.slybar(["tasks", "ask", "s-77", "Q1", "which", "name", "does", "the", "column", "take"] + why + ["--shape", "choice", "--choices", "label|name"] + Served.given)
	#expect(again.code == 3)
	#expect(again.out.contains("session s-77: Q1 is already open"))
	let call = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"ask","arguments":{"id":"s-77","label":"Q2","words":"should the table be emptied before the import runs","why":"the import keeps old rows when it is not emptied","shape":"yes-no","options":["yes, empty it first","no, keep the rows","ask me again after the dry run"],"summary":"empty it or keep it","unchecked":["the import was not read"]}}}"#
	let ran = x.slybar(["mcp"], input: call + "\n")
	let said = (((Base.parse(ran.out.split(separator: "\n").first.map(String.init) ?? "")?["result"] as? Json)?["content"] as? [Json])?.first?["text"] as? String) ?? ""
	#expect(said.contains("session s-77: Q2 open, now before the user in Slyed"))
	let store = try #require(stored(x))
	let held = store.rows("SELECT task_id, session, label, shape, choices, options, summary FROM questions ORDER BY id")
	#expect(held.map { "\($0.has(0)) \($0.text(1)) \($0.text(2)) \($0.text(3))" } == ["false s-77 Q1 choice", "false s-77 Q2 yes-no"])
	#expect(held[0].text(4) == "label|name")
	#expect(held[0].text(5).split(separator: "\n").count == 3)
	#expect(held[1].text(6) == "empty it or keep it")
	let asked = try #require(x.sheet["questions"] as? [Json])
	#expect(asked.map { $0["kind"] as? String } == ["session", "session"])
	#expect(asked.map { $0["task"] as? String } == ["s-77", "s-77"])
	#expect(x.slybar(["tasks", "answer", "s-77", "Q1", "label"]).code == 0)
	#expect(store.rows("SELECT answer FROM questions WHERE label = 'Q1'").first?.text(0) == "label")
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

@Test func aStoredQuestionLinksItsTaskTheFilesAndSymbolsItNamesAndTheAnsweredOneItFollowsAndTheLinksWalkFillsThemTwiceTheSame() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try FileManager.default.createDirectory(atPath: x.app + "/Sources", withIntermediateDirectories: true)
	Base.write(x.app + "/Sources/Gadget.swift", "struct Gadget {\n\tfunc turn() {}\n}\n")
	x.git(x.app, ["add", "-A"])
	x.git(x.app, ["commit", "-q", "-m", "gadget"])
	try #require(x.must(["index"]) != nil)
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let why = ["--why", "the name is not in the task or the code", "--about", "contract"]
	let words = "which name does the column of Sources/Gadget.swift:2 take, and does `Gadget` or `Gadget.turn()` agree, or a `Missing` one"
	#expect(x.slybar(["tasks", "ask", "1", "Q1", words] + why + Served.given).code == 0)
	let store = try #require(stored(x))
	func linked() -> [String] {
		store.rows("SELECT source_id, rel, target_kind, target, path FROM links WHERE source_kind = 'question' ORDER BY source_id, rel, target_kind, target, path").map { "\($0.int(0)) \($0.text(1)) \($0.text(2)) \($0.text(3)) \($0.text(4))" }
	}
	let first = ["1 asks task 1 ", "1 names file 2 Sources/Gadget.swift", "1 names symbol Gadget Sources/Gadget.swift", "1 names symbol Gadget.turn Sources/Gadget.swift"]
	#expect(linked() == first)
	#expect(x.slybar(["tasks", "answer", "1", "Q1", "label"]).code == 0)
	#expect(x.slybar(["tasks", "ask", "1", "Q2", words] + why + Served.given + ["--anyway"]).code == 0)
	let both = first + ["2 asks task 1 ", "2 follows question 1 ", "2 names file 2 Sources/Gadget.swift", "2 names symbol Gadget Sources/Gadget.swift", "2 names symbol Gadget.turn Sources/Gadget.swift"]
	#expect(linked() == both)
	#expect(store.rows("SELECT at FROM links WHERE source_kind = 'question' AND source_id = 1 AND rel = 'asks'").first?.text(0).isEmpty == false)
	#expect(store.exec("DELETE FROM links WHERE source_kind = 'question'"))
	let walked = x.slybar(["tasks", "links"])
	#expect(walked.code == 0)
	#expect(walked.out.trimmingCharacters(in: .whitespacesAndNewlines) == "links: 2 questions, 2 asks, 2 files, 4 symbols, 1 follows")
	#expect(linked() == both)
	let again = x.slybar(["tasks", "links"])
	#expect(again.out == walked.out)
	#expect(linked() == both)
}

@Test func aTaskIsItsIdAndSlugInTheStoreAndTakeWritesNoFile() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let taken = try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend", "the words as said"]))
	#expect(taken.hasPrefix("task 1: feature, backend, Add the first file\n1-first-file\n"))
	#expect(!FileManager.default.fileExists(atPath: x.app + "/.claude/tasks"))
	#expect(x.must(["tasks", "path", "1"])?.trimmingCharacters(in: .whitespacesAndNewlines) == "1-first-file")
	let store = try #require(stored(x))
	#expect(!storeColumns(store, "tasks").contains("file"))
	#expect(store.rows("SELECT words FROM tasks WHERE id = 1").first?.text(0) == "the words as said")
	#expect(x.must(["tasks", "show", "1"])?.contains("words, 1-first-file\n    the words as said") == true)
	let held = x.slybar(["tasks", "take", "Another title", "first-file", "feature", "backend"])
	#expect(held.code == 3)
	#expect(held.out.contains("1-first-file already holds first-file"))
	try #require(x.must(["tasks", "take", "Rename the column", "second-file", "feature", "backend"]) != nil)
	#expect(store.rows("SELECT id, slug FROM tasks ORDER BY id").map { "\($0.int(0)) \($0.text(1))" } == ["1 first-file", "2 second-file"])
	#expect(!FileManager.default.fileExists(atPath: x.app + "/.claude/tasks"))
}

@Test func aTaskWithNoImageHoldsBackReadyAndOneWithAnImageIdInItsImagesFieldDoesNot() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare(Base.text(["images": ["web/"], "local": true] as Json)))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try FileManager.default.createDirectory(atPath: x.app + "/web", withIntermediateDirectories: true)
	x.git(x.app, ["checkout", "-q", "-b", "feat/1-first-file"])
	x.commit(x.app, "web/page.txt")
	x.git(x.app, ["checkout", "-q", "main"])
	try #require(x.must(["tasks", "put", "1", "status", "done"]) != nil)
	try #require(x.must(["tasks", "section", "1", "Result"], input: "the page is added\n") != nil)
	let bare = x.slybar(["tasks", "ready"])
	#expect(bare.out.contains("holds no image"))
	try #require(x.must(["tasks", "put", "1", "images", "[7]"]) != nil)
	#expect(!x.slybar(["tasks", "ready"]).out.contains("holds no image"))
}

@Test func upgradeIsTheOnlyReaderOfATaskFileAndTheFocusFileGoesToTheStoreWithoutIt() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let board = x.app + "/.claude/tasks"
	try FileManager.default.createDirectory(atPath: board + "/3/reports", withIntermediateDirectories: true)
	Base.write(board + "/3-old.md", "---\nid: 3\ntitle: Old\ntype: fix\ndomain: data\n---\nthe old words\n")
	Base.write(board + "/3/reports/1.md", "---\nagent: swift\nstate: done\ncommit: abc\nline: it was done\ntime: 2026-01-01T00:00:00Z\n---\nfull report\n")
	Base.write(board + "/focus", "data\n")
	try #require(x.must(["tasks", "board"]) != nil)
	let store = try #require(stored(x))
	#expect(store.rows("SELECT count(*) FROM tasks").first?.int(0) == 0)
	try #require(x.must(["tasks", "upgrade"]) != nil)
	#expect(store.rows("SELECT id, slug, type, title FROM tasks").map { "\($0.int(0)) \($0.text(1)) \($0.text(2)) \($0.text(3))" } == ["3 old bug Old"])
	#expect(store.rows("SELECT n, agent, line FROM task_notes WHERE task_id = 3").map { "\($0.int(0)) \($0.text(1)) \($0.text(2))" } == ["1 swift it was done"])
	#expect(x.must(["tasks", "path", "3"])?.trimmingCharacters(in: .whitespacesAndNewlines) == "3-old")
	#expect(store.rows("SELECT agent, to_value FROM task_board_revisions WHERE key = 'focus'").map { "\($0.text(0)) \($0.text(1))" } == ["upgrade data"])
	#expect(FileManager.default.fileExists(atPath: board + "/3-old.md"))
}

@Test func upgradeReadsTheBareHeaderOfTheFirstBoard() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let board = x.app + "/.claude/tasks"
	try FileManager.default.createDirectory(atPath: board, withIntermediateDirectories: true)
	Base.write(board + "/4-bare.md", "title: Bare one\nslug: bare\nstate: review\nagent: \npoints: a b\n\nthe words of it\n")
	try #require(x.must(["tasks", "upgrade"]) != nil)
	let store = try #require(stored(x))
	#expect(store.rows("SELECT id, slug, title, status, words FROM tasks").map { "\($0.int(0)) \($0.text(1)) \($0.text(2)) \($0.text(3)) \($0.text(4))" } == ["4 bare Bare one review the words of it"])
}

@Test func questionsStatusMakesTheSheetRowWhenNoneWasMadeAndKeepsItsRoundWhenOneWas() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let store = try #require(stored(x))
	#expect(store.rows("SELECT count(*) FROM reviews WHERE kind = 'questions'").first?.int(0) == 0)
	let first = x.slybar(["tasks", "questions", "status"])
	#expect(!first.out.contains("no questions review"))
	let rows = store.rows("SELECT id, round FROM reviews WHERE kind = 'questions'")
	#expect(rows.count == 1)
	_ = x.slybar(["tasks", "questions", "status"])
	#expect(store.rows("SELECT id, round FROM reviews WHERE kind = 'questions'").map { "\($0.int(0)) \($0.int(1))" } == rows.map { "\($0.int(0)) \($0.int(1))" })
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

@Test func aQuestionNamingATaskFileRecordsNoFileLinkOnlyItsTask() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try FileManager.default.createDirectory(atPath: x.app + "/.claude/tasks", withIntermediateDirectories: true)
	Base.write(x.app + "/.claude/tasks/1-first-file.md", "# first\n")
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let words = "does the plan in .claude/tasks/1-first-file.md name the column of a.txt:1 or not at all"
	#expect(x.slybar(["tasks", "ask", "1", "Q1", words, "--why", "the name is not in the task or the code", "--about", "contract"] + Served.given).code == 0)
	let store = try #require(stored(x))
	let held = store.rows("SELECT rel, target_kind, path FROM links WHERE source_kind = 'question' ORDER BY rel, target_kind, path").map { "\($0.text(0)) \($0.text(1)) \($0.text(2))" }
	#expect(held.contains("asks task "))
	#expect(!held.contains { $0.contains(".claude/tasks/") })
}

private func mcp(_ x: Served, _ tool: String, in dir: String? = nil) -> String? {
	let ran = x.slybar(["mcp"], input: #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(tool)","arguments":{"plan":1}}}"# + "\n", in: dir)
	return ((Base.parse(ran.out.split(separator: "\n").first.map(String.init) ?? "")?["result"] as? Json)?["content"] as? [Json])?.first?["text"] as? String
}

@Test func aFolderThatIsNoGitRepoIsAskedOnTheFirstCallAndHoldsItsAnswerAsAFolder() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try FileManager.default.createDirectory(atPath: x.root + "/plain", withIntermediateDirectories: true)
	try FileManager.default.createDirectory(atPath: x.app, withIntermediateDirectories: true)
	let plain = Base.run("/bin/sh", ["-c", "cd \"$0\" && pwd -P", x.root + "/plain"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
	func call(_ event: String, _ more: Json = [:]) -> (code: Int32, out: String) {
		x.hook(["hook_event_name": event, "session_id": "s1", "cwd": plain].merging(more) { $1 })
	}
	func told(_ event: String) -> String {
		((Base.parse(call(event).out)?["hookSpecificOutput"] as? Json)?["additionalContext"] as? String) ?? ""
	}
	let polling: Json = ["tool_name": "Bash", "tool_input": ["command": "sleep 30"] as Json]
	for event in ["SessionStart", "UserPromptSubmit"] {
		let text = told(event)
		#expect(text.contains("Put one question to the user with the AskUserQuestion tool"))
		#expect(text.contains("Which parts of Slyed are on in " + plain))
		#expect(text.contains("slyed project on --parts <the parts picked, lowercase, separated by commas> --root " + plain))
		#expect(text.contains("slyed project off --root " + plain))
	}
	#expect(call("PreToolUse", polling).out.isEmpty)
	#expect(mcp(x, "review_status", in: plain)?.hasPrefix("slycbar is waiting on the on or off choice in " + plain) == true)
	let off = x.slybar(["project", "off"], in: plain)
	#expect(off.code == 0)
	let held = Base.json(plain + "/.claude/settings.local.json")
	#expect((held["enabledPlugins"] as? Json)?["slyed@slycbar"] as? Bool == false)
	#expect(x.slybar(["project"], in: plain).out.contains("off"))
	let events: [(String, Json)] = [("SessionStart", [:]), ("UserPromptSubmit", ["prompt": "go on"]), ("Stop", [:]), ("SubagentStop", [:]), ("PreToolUse", polling),
		("PreToolUse", ["tool_name": "Write", "tool_input": ["file_path": plain + "/a.txt", "content": "x"] as Json]), ("PostToolUse", ["tool_name": "Bash", "tool_input": ["command": "ls"] as Json, "tool_response": ["stdout": "a", "stderr": ""] as Json])]
	for (event, more) in events {
		let ran = call(event, more)
		#expect(ran.code == 0)
		#expect(ran.out.isEmpty)
	}
	for tool in ["review_status", "ask", "plan"] {
		#expect(mcp(x, tool, in: plain) == "slycbar is off in " + plain)
	}
	#expect(x.slybar(["project", "on"], in: plain).code == 0)
	#expect((Base.json(plain + "/.claude/settings.local.json")["enabledPlugins"] as? Json)?["slyed@slycbar"] as? Bool == true)
	#expect(!told("SessionStart").contains("slyed project off --root"))
	#expect(mcp(x, "review_status", in: plain) == "no review 1")
}

@Test func aRepoSwitchedOffIsSilentToTheHooksAndAMcpStartedBeforeTheAnswerGoesQuietAtTheNextCall() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent + "/slyed"
	let call = #"{"jsonrpc":"2.0","id":\#(1),"method":"tools/call","params":{"name":"review_status","arguments":{"plan":1}}}"#
	let later = call.replacingOccurrences(of: #""id":1"#, with: #""id":2"#)
	let ran = Base.run("/bin/sh", ["-c", "{ echo '\(call)'; sleep 2; \"$0\" project off > /dev/null; echo '\(later)'; } | \"$0\" mcp", products], dir: x.app, env: x.env)
	let said = ran.out.split(separator: "\n").compactMap { Base.parse(String($0)) }
	func text(_ id: Int) -> String? {
		(((said.first { $0["id"] as? Int == id }?["result"] as? Json)?["content"] as? [Json])?.first?["text"] as? String)
	}
	#expect(text(1) == "no review 1")
	#expect(text(2) == "slycbar is off in " + x.checkout)
	for event in ["SessionStart", "UserPromptSubmit", "Stop", "SubagentStop"] {
		let ran = x.hook(["hook_event_name": event, "session_id": "s1", "cwd": x.checkout])
		#expect(ran.code == 0)
		#expect(ran.out.isEmpty)
	}
}

@Test func tasksAnswerWorksWhereTasksAreOffAndTheOtherCommandsStayRefused() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let store = try #require(stored(x))
	let project = try #require(store.rows("SELECT id FROM projects").first?.int(0))
	#expect(store.exec("INSERT INTO questions (project_id, session, label, text, asked_at) VALUES (?, 'abc-123', 'Q1', 'which name does the column take', ?)", [project, Tasks.stamp()]))
	try #require(x.must(["project", "off", "tasks"]) != nil)
	#expect(x.slybar(["tasks", "board"]).code == 3)
	let answered = x.slybar(["tasks", "answer", "abc-123", "Q1", "the", "name", "is", "held"])
	#expect(answered.code == 0)
	#expect(answered.out.contains("session abc-123: Q1 answered"))
	#expect(store.rows("SELECT answer FROM questions WHERE label = 'Q1'").first?.text(0) == "the name is held")
}

@Test func tasksNextWithdrawsTheOpenQuestionsOfEndedSessionsOlderThanADayAndKeepsTheRest() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try FileManager.default.createDirectory(atPath: x.root + "/claude/sessions", withIntermediateDirectories: true)
	Base.write(x.root + "/claude/sessions/\(getpid()).json", Base.text(["sessionId": "live-1", "pid": Int(getpid()), "cwd": x.app, "status": "idle"] as Json))
	let store = try #require(stored(x))
	let project = try #require(store.rows("SELECT id FROM projects").first?.int(0))
	let old = ISO8601DateFormatter().string(from: Date(timeIntervalSinceNow: -3 * 86400))
	let now = Tasks.stamp()
	let held: [(String, String, String, String, Int?)] = [("dead-1", "Q1", "text", old, nil), ("dead-1", "Q2", "text", now, nil), ("live-1", "Q1", "text", old, nil), ("dead-1", "T1", "todo", old, nil), ("dead-2", "Q1", "text", old, 1)]
	for (session, label, shape, at, task) in held {
		#expect(store.exec("INSERT INTO questions (project_id, task_id, session, label, text, asked_at, shape) VALUES (?, ?, ?, ?, 'which name does the column take', ?, ?)", [project, task as Any?, session, label, at, shape]))
	}
	let ran = x.slybar(["tasks", "next"])
	#expect(ran.code == 0)
	#expect(ran.out.contains("withdrawn: Q1 of dead-1"))
	#expect(!ran.out.contains("live-1"))
	let rows = store.rows("SELECT session, label, coalesce(outcome, ''), answer IS NULL FROM questions ORDER BY id").map { "\($0.text(0)) \($0.text(1)) \($0.text(2)) \($0.int(3))" }
	#expect(rows == ["dead-1 Q1 withdrawn 0", "dead-1 Q2  1", "live-1 Q1  1", "dead-1 T1  1", "dead-2 Q1  1"])
}

@Test func aLaterQuestionThatSaysItReplacesAnEarlierOneOfTheSameSessionWithdrawsThatOne() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try FileManager.default.createDirectory(atPath: x.root + "/claude/sessions", withIntermediateDirectories: true)
	Base.write(x.root + "/claude/sessions/\(getpid()).json", Base.text(["sessionId": "asker-1", "pid": Int(getpid()), "cwd": x.app, "status": "idle"] as Json))
	let words = ["--why", "the name is not in the task or the code", "--about", "contract"] + Served.given
	for id in ["1", "asker-1"] {
		#expect(x.slybar(["tasks", "ask", id, "Q1", "which", "name", "does", "the", "column", "take", "in", "the", "table"] + words).code == 0)
		#expect(x.slybar(["tasks", "ask", id, "Q2", "This", "replaces", "Q1:", "which", "name", "does", "the", "view", "take", "instead"] + words).code == 0)
	}
	let store = try #require(stored(x))
	let rows = store.rows("SELECT coalesce(task_id, 0), session, label, coalesce(outcome, ''), answer IS NULL FROM questions ORDER BY id").map { "\($0.int(0)) \($0.text(1)) \($0.text(2)) \($0.text(3)) \($0.int(4))" }
	#expect(rows == ["1 asker-1 Q1 withdrawn 0", "1 asker-1 Q2  1", "0 asker-1 Q1 withdrawn 0", "0 asker-1 Q2  1"])
	#expect(x.slybar(["tasks", "get", "1", "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "blocked")
}

@Test func aHeardLineUnderTwentyCharactersOrWithoutAQuestionMarkIsNotStored() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let log = x.transcript("Held.\n\n**Questions**\n\nQ1: Which name?\nQ2: which name does the column take here for the table\nQ3: should the new column be called label or name here?")
	#expect(x.hook(["hook_event_name": "Stop", "session_id": "s1", "cwd": x.checkout, "transcript_path": log]).code == 0)
	let store = try #require(stored(x))
	#expect(store.rows("SELECT label FROM questions").map { $0.text(0) } == ["Q3"])
}

@Test func aTasksRelationsLiveOnlyAsEdgesAndGetPutAndRowsAnswerFromThem() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "take", "Style the page", "style-page", "feature", "frontend"]) != nil)
	try #require(x.must(["tasks", "put", "2", "depends", "[1]"]) != nil)
	try #require(x.must(["tasks", "put", "2", "parent", "1"]) != nil)
	try #require(x.must(["tasks", "put", "2", "plan", "7"]) != nil)
	func get(_ key: String) -> String { x.slybar(["tasks", "get", "2", key]).out.trimmingCharacters(in: .whitespacesAndNewlines) }
	#expect(get("depends") == "[1]" && get("parent") == "1" && get("plan") == "7" && get("images") == "[]")
	let store = try #require(stored(x))
	let columns = Set(storeColumns(store, "tasks"))
	#expect(columns.isDisjoint(with: ["parent", "depends", "relations", "session", "review", "commits", "images", "repos", "assignee"]))
	let graph = try #require(GraphStore(x.pg, remote: false))
	let project = try #require(store.rows("SELECT id FROM projects").first?.int(0))
	let held = graph.rows("SELECT rel || ':' || target_kind || ':' || target FROM edges WHERE project = $1::int AND source_kind = 'task' AND source = '2' AND rel IN ('depends', 'parent', 'assignee') ORDER BY 1", [project]).map { $0.text(0) }
	#expect(held.contains("parent:task:1") && held.contains("depends:task:1"))
	#expect(graph.rows("SELECT count(*) FROM edges WHERE project = $1::int AND source_kind = 'design' AND rel = 'governs' AND target = '2'", [project]).first?.int(0) == 1)
	let board = try #require(Base.parse("{\"rows\": " + x.slybar(["tasks", "rows", "--json"]).out + "}")?["rows"] as? [Json])
	#expect(board.count == 2 && board[1]["depends"] as? String == "[1]" && board[1]["plan"] as? String == "7" && board[0]["depends"] as? String == "[]" && board[1]["asked"] as? String == "0")
	try #require(x.must(["tasks", "put", "2", "depends", "[]"]) != nil)
	#expect(get("depends") == "[]")
	#expect(x.slybar(["tasks", "show", "2"]).out.contains("  plan: 7"))
}

@Test func aQuestionAndAReportAreNodesWithTheirTextAndTheTasksNeedTheGraphStore() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "ask", "1", "Q1", "which", "name", "does", "the", "column", "take", "--why", "the name is not in the task or the code", "--about", "contract"] + Served.given) != nil)
	try #require(x.must(["tasks", "report", "1", "put", "worker", "done", "-", "all done"], input: "the full report\n") != nil)
	let graph = try #require(GraphStore(x.pg, remote: false))
	#expect(graph.rows("SELECT body FROM texts WHERE kind = 'question'").map { $0.text(0) } == ["which name does the column take"])
	#expect(graph.rows("SELECT body FROM texts WHERE kind = 'report'").map { $0.text(0) } == ["the full report"])
	try #require(x.must(["tasks", "answer", "1", "Q1", "label"]) != nil)
	#expect(graph.rows("SELECT body FROM texts WHERE kind = 'question'").map { $0.text(0) } == ["which name does the column take\n\nlabel"])
	#expect(graph.rows("SELECT count(*) FROM revisions WHERE kind = 'question'").first?.int(0) ?? 0 >= 3)
	let bare = Served()
	defer { try? FileManager.default.removeItem(atPath: bare.root) }
	try FileManager.default.createDirectory(atPath: bare.root + "/home", withIntermediateDirectories: true)
	bare.git(bare.root, ["init", "-q", "-b", "main", "app"])
	bare.commit(bare.app, "a.txt")
	try #require(bare.must(["project", "on"]) != nil)
	let none = Base.run("/bin/sh", ["-c", "exec \"$0\" \"$@\" 2>&1", (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent + "/slyed", "tasks", "board"], dir: bare.app, env: bare.env.filter { $0.key != "SLYCBAR_PG" })
	#expect(none.code == 1 && none.out.contains("tasks: the graph store of") && none.out.contains("is not kept"))
}

@Test func aChangeToARunningTasksWordsOrAnAnswerOrAFileOfItsScopeMarksItStaleOnceAndTheBriefClearsIt() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{\"gate\": \"true\"}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "take", "Write a note", "note-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "scope", "1", "first.txt"]) != nil)
	try #require(x.must(["tasks", "section", "1", "Trace"], input: "first\n") != nil)
	try #require(x.must(["tasks", "scope", "2", "other.txt"]) != nil)
	try #require(x.must(["tasks", "section", "2", "Trace"], input: "other\n") != nil)
	try #require(x.must(["tasks", "tree", "1"]) != nil)
	let store = try #require(stored(x))
	let graph = try #require(GraphStore(x.pg, remote: false))
	let project = try #require(store.rows("SELECT id FROM projects").first?.int(0))
	func stale() -> [String] {
		graph.rows("SELECT source || ' ' || target_kind || ':' || target || ' ' || path FROM edges WHERE project = $1::int AND rel = 'stale since' ORDER BY seq", [project]).map { $0.text(0) }
	}
	#expect(stale().isEmpty)
	try #require(x.must(["tasks", "put", "1", "description", "first words"]) != nil)
	let first = stale()
	#expect(first.count == 1 && first[0].hasPrefix("1 task:1 "))
	try #require(x.must(["tasks", "put", "1", "description", "newer words"]) != nil)
	#expect(stale() == first)
	let brief = try #require(x.must(["tasks", "brief", "1"]))
	#expect(brief.contains("changed\ttask 1 since revision") && brief.contains("description"))
	#expect(stale().isEmpty)
}

@Test(.enabled(if: sqliteStore)) func stepTwentyNineCopiesTheRelationalColumnsToTheGraphAndDropsThem() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try FileManager.default.createDirectory(atPath: x.root + "/home", withIntermediateDirectories: true)
	x.git(x.root, ["init", "-q", "-b", "main", "app"])
	x.commit(x.app, "a.txt")
	let first = try #require(Store(x.root + "/store/slycbar.db", migrations: Array(Store.migrations.prefix(28))))
	var old: Store? = first
	#expect(first.version == 28)
	let project = try #require(Index.project(first, x.checkout, create: true))
	for id in 1...2 {
		#expect(old?.exec("INSERT INTO tasks (project_id, id, slug, words, created_at, title, status, depends, session, assignee, images, commits) VALUES (?, ?, ?, '', 't', ?, 'draft', ?, ?, 'Ann Lee', '[9]', '[]')", [project, id, "t\(id)", "Task \(id)", id == 2 ? "[1]" : "[]", id == 2 ? "abc" : ""]) == true)
	}
	old = nil
	try #require(x.must(["project", "on"]) != nil)
	let store = try #require(stored(x))
	#expect(store.version == storeSteps(store))
	#expect(Set(storeColumns(store, "tasks")).isDisjoint(with: ["depends", "session", "assignee", "images", "commits"]))
	func get(_ id: String, _ key: String) -> String { x.slybar(["tasks", "get", id, key]).out.trimmingCharacters(in: .whitespacesAndNewlines) }
	#expect(get("2", "depends") == "[1]" && get("2", "session") == "abc" && get("1", "assignee") == "Ann Lee" && get("2", "images") == "[9]" && get("1", "depends") == "[]")
}

@Test func servedWorkIsTiedToItsCommitsAndAFileOfAnotherRunningTasksScopeMarksItStale() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{\"gate\": \"true\"}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "take", "Write a note", "note-file", "feature", "backend"]) != nil)
	for id in ["1", "2"] {
		try #require(x.must(["tasks", "scope", id, "first.txt"]) != nil)
		try #require(x.must(["tasks", "section", id, "Trace"], input: "traced\n") != nil)
	}
	let cut = try #require(x.must(["tasks", "tree", "1"]))
	let tree = try #require(cut.split(separator: "\n").last.map(String.init))
	try #require(x.must(["tasks", "tree", "2"]) != nil)
	x.commit(tree, "first.txt")
	try #require(x.must(["tasks", "gate", "1"]) != nil)
	let served = x.slybar(["tasks", "serve", "1"])
	#expect(served.code == 0, "\(served.out)")
	#expect(served.out.contains("stale task 2 since commit"))
	let shown = x.slybar(["tasks", "show", "1"]).out
	let sha = x.git(x.app, ["rev-parse", "feat/1-first-file"])
	#expect(shown.contains("landed\n  \(sha.prefix(9))"))
	let graph = try #require(GraphStore(x.pg, remote: false))
	#expect(graph.rows("SELECT source || ' ' || target FROM edges WHERE rel = 'landed in' AND source_kind = 'task'").map { $0.text(0) } == ["1 \(sha)"])
	#expect(graph.rows("SELECT count(*) FROM nodes WHERE kind = 'commit' AND id = $1::text AND attrs ->> 'at' IS NOT NULL", [sha]).first?.int(0) == 1)
	#expect(graph.rows("SELECT source || ' ' || target_kind || ':' || target FROM edges WHERE rel = 'stale since'").map { $0.text(0) } == ["2 file:first.txt"])
	let brief = try #require(x.must(["tasks", "brief", "2"]))
	#expect(brief.contains("changed\tfile first.txt since commit \(sha.prefix(9))"))
	#expect(graph.rows("SELECT count(*) FROM edges WHERE rel = 'stale since'").first?.int(0) == 0)
}

private func recorded(_ x: Served, _ runs: [(id: String, role: String, start: String, tokens: (Int, Int), turns: Int, outcome: String)]) throws {
	let project = try #require(stored(x)?.rows("SELECT id FROM projects").first?.int(0))
	let graph = try #require(GraphStore(x.pg, remote: false))
	for run in runs {
		let attrs: Json = ["role": run.role, "task": "1", "plan": "", "mode": "work", "model": "haiku", "rung": 0, "escalated": false, "definition": 1, "start": run.start, "end": run.start, "outcome": run.outcome, "reason": "", "tokens_in": run.tokens.0, "tokens_out": run.tokens.1, "tool_calls": 0, "turns": run.turns, "pid": 0, "log": "", "dir": x.app, "after": ""]
		#expect(Roles.begin(graph, project, run.id, attrs, of: ("task", "1")))
	}
}

private func transcribed(_ x: Served, _ session: String, _ lines: [String]) throws {
	let folder = x.root + "/claude/projects/" + x.checkout.map { $0 == "/" || $0 == "." ? "-" : String($0) }.joined()
	try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
	Base.write(folder + "/" + session + ".jsonl", lines.joined(separator: "\n") + "\n")
}

@Test func aReaderThatClosesThePipeEndsTheCommandQuietlyWithExitZero() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
	let ran = Base.run("/bin/bash", ["-c", "\"$1\" tasks board 2>\"$2\" | head -1; echo \"${PIPESTATUS[0]}\"", "bash", products + "/slyed", x.root + "/err"], dir: x.app, quiet: false, env: x.env)
	#expect(ran.out == "focus: \n0\n", "\(ran.out)")
	#expect(!Base.read(x.root + "/err").contains("Broken pipe"))
	#expect(!Base.read(x.root + "/err").contains("NSFileHandleOperationException"))
}

@Test func theMainSectionOfTheBoardIsTheCurrentHeadOfMain() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	x.commit(x.app, "b.txt")
	x.commit(x.app, "c.txt")
	let head = x.git(x.app, ["log", "--oneline", "-1", "main"])
	let board = try #require(x.must(["tasks", "board"]))
	#expect(head.hasSuffix("c.txt"))
	#expect(board.hasSuffix("main\n  \(head)\n"), "\(board)")
}

@Test func rowsListTheLandedCommitsOfADoneTask() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "take", "Write a note", "note-file", "feature", "backend"]) != nil)
	let project = try #require(stored(x)?.rows("SELECT id FROM projects").first?.int(0))
	let graph = try #require(GraphStore(x.pg, remote: false))
	#expect(graph.write(add: [GraphEdge(project, "task", 1, "landed in", "commit", "abc1234"), GraphEdge(project, "task", 1, "landed in", "commit", "def5678")], who: "test"))
	let found = try #require(Base.parse("{\"rows\": " + x.slybar(["tasks", "rows", "--keys", "commits", "--json"]).out + "}")?["rows"] as? [Json])
	#expect(found.map { $0["commits"] as? String } == ["[abc1234, def5678]", "[]"])
}

@Test func costCountsTheRunRecordsOfTheLoopOnceNextToTheSessionLogs() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let worker = UUID().uuidString.lowercased()
	let reviewer = UUID().uuidString.lowercased()
	try recorded(x, [(worker, "worker", "2026-12-09T10:00:00.000Z", (1000, 200), 3, "ok"), (reviewer, "reviewer", "2026-12-09T10:05:00.000Z", (500, 50), 2, "pass")])
	try transcribed(x, worker, [Base.text(["type": "assistant", "message": ["id": "m1", "model": "claude-haiku", "usage": ["input_tokens": 7, "output_tokens": 3]] as Json] as Json)])
	try #require(x.must(["tasks", "put", "1", "session", worker]) != nil)
	let cost = try #require(x.must(["tasks", "cost", "1"]))
	let row = try #require(cost.split(separator: "\n").first { $0.hasPrefix("1\t") }).split(separator: "\t").map(String.init)
	#expect(row[3] == "1500" && row[4] == "250" && row[7] == "5", "\(cost)")
	#expect(cost.contains("total: 1 tasks, in 1500, out 250, cache_write 0, cache_read 0, 5 turns"), "\(cost)")
}

@Test func contextListsTheSessionOfEveryRunOfTheTaskInOrder() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	let first = UUID().uuidString.lowercased()
	let second = UUID().uuidString.lowercased()
	try recorded(x, [(second, "worker", "2026-12-09T10:10:00.000Z", (10, 1), 1, "ok"), (first, "worker", "2026-12-09T10:00:00.000Z", (10, 1), 1, "ok")])
	for (session, path) in [(first, "/x/a.go"), (second, "/x/b.go")] {
		try transcribed(x, session, [Base.text(["type": "assistant", "timestamp": "2026-12-03T09:00:00.000Z", "message": ["id": "m", "content": [["type": "tool_use", "id": "t", "name": "Read", "input": ["file_path": path] as Json] as Json]] as Json] as Json)])
	}
	try #require(x.must(["tasks", "put", "1", "session", second]) != nil)
	let printed = try #require(x.must(["tasks", "context", "1", "--json"]))
	let said = try #require(Base.parse(printed))
	#expect(said["sessions"] as? [String] == [first, second])
	let held = said["lookups"] as? [Json] ?? []
	#expect(held.map { $0["target"] as? String } == ["/x/a.go", "/x/b.go"])
	#expect(held.map { $0["session"] as? String } == [first, second])
	let listed = try #require(x.must(["tasks", "context", "1"]))
	#expect(listed.contains("2 lookups from sessions \(first), \(second)"), "\(listed)")
}

@Test func readyTakesATaskTheLoopMarkedDoneWithoutAResultSectionOrAServedLine() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	x.git(x.app, ["branch", "feat/1-first-file"])
	try #require(x.must(["tasks", "put", "1", "status", "done"]) != nil)
	try #require(x.must(["tasks", "put", "1", "github", "https://github.com/o/r/issues/5"]) != nil)
	let bare = x.slybar(["tasks", "ready"])
	#expect(bare.code == 3 && bare.out.contains("task 1: no Result section") && bare.out.contains("task 1: no served: line"), "\(bare)")
	try recorded(x, [(UUID().uuidString.lowercased(), "reviewer", "2026-12-09T10:05:00.000Z", (500, 50), 2, "pass")])
	let project = try #require(stored(x)?.rows("SELECT id FROM projects").first?.int(0))
	let graph = try #require(GraphStore(x.pg, remote: false))
	#expect(graph.write(add: [GraphEdge(project, "task", 1, "landed in", "commit", "abc1234")], who: "test"))
	let looped = x.slybar(["tasks", "ready"])
	#expect(looped.code == 0 && looped.out.contains("Closes #5") && !looped.out.contains("Result") && !looped.out.contains("served:"), "\(looped)")
}

@Test func sectionPrintsTheLatestTextOfAHeadingWhenStdinIsATerminal() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "section", "1", "Result"], input: "the first text\n") != nil)
	try #require(x.must(["tasks", "section", "1", "Result"], input: "the second text\n") != nil)
	let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
	let shown = Base.run("/usr/bin/script", ["-q", "/dev/null", products + "/slyed", "tasks", "section", "1", "Result"], input: "", dir: x.app, quiet: false, env: x.env)
	#expect(shown.out.contains("the second text") && !shown.out.contains("the first text"), "\(shown)")
	let none = Base.run("/usr/bin/script", ["-q", "/dev/null", products + "/slyed", "tasks", "section", "1", "Trace"], input: "", dir: x.app, quiet: false, env: x.env)
	#expect(none.out.contains("holds no section Trace"), "\(none)")
}

@Test func aReplyIsReadFromItsFirstWholeObjectEvenWithAStrayTail() {
	#expect(Tasks.object("Done.\n{\"tasks\": [{\"title\": \"a } b\"}]}\"}]}")?["tasks"] as? [Json] != nil)
	#expect(Tasks.object("see {this} then {\"note\": \"x\"}")?["note"] as? String == "x")
	#expect(Tasks.object("no object here") == nil)
}

@Test func theDefaultBranchOfARepoIsWhatTheRemoteHeadNamesElseTheCheckedOutBranch() {
	let root = NSTemporaryDirectory() + "slycbar-refs-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? FileManager.default.removeItem(atPath: root) }
	try? FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
	let identity = ["GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com", "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
	@discardableResult func git(_ dir: String, _ args: [String]) -> String {
		Base.run("/usr/bin/git", ["-C", dir] + args, env: Base.tools().merging(identity) { $1 }).out.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	git(root, ["init", "-q", "--bare", "-b", "trunk", "origin"])
	git(root, ["init", "-q", "-b", "master", "app"])
	Base.write(root + "/app/a.txt", "a\n")
	git(root + "/app", ["add", "-A"])
	git(root + "/app", ["commit", "-q", "-m", "a"])
	#expect(Tasks.defaultBranch(of: root + "/app") == "master")
	git(root + "/app", ["remote", "add", "origin", root + "/origin"])
	git(root + "/app", ["push", "-q", "origin", "master:trunk"])
	git(root + "/app", ["fetch", "-q", "origin"])
	git(root + "/app", ["remote", "set-head", "origin", "trunk"])
	#expect(Tasks.defaultBranch(of: root + "/app") == "trunk")
}

@Test func aTaskOfAnUnknownDomainIsTakenInWithAWarningAndQueuesLast() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	let ran = x.slybar(["tasks", "take", "Add the icons", "icons", "feature", "design"])
	#expect(ran.code == 0)
	#expect(ran.out.contains("domain: design is none of frontend data access backend documentation, taken in all the same and queued last"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "documentation"]) != nil)
	let board = x.slybar(["tasks", "next"]).out
	#expect(board.range(of: "documentation")!.lowerBound < board.range(of: "design")!.lowerBound)
}

@Test func aSizeSTaskIsCutWithoutAScopeOrATraceAndTakesTheLightPathOnTheWorkingBranch() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{\"gate\": \"true\"}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend", "--size", "s"]) != nil)
	x.commit(x.app, "first.txt")
	let light = x.slybar(["tasks", "light", "1"])
	#expect(light.code == 0)
	#expect(light.out.contains("gate: passed"))
	#expect(light.out.contains("no tree and no serve"))
	#expect(x.slybar(["tasks", "get", "1", "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "done")
	try #require(x.must(["tasks", "take", "Add the second file", "second-file", "feature", "backend", "--size", "m"]) != nil)
	let refused = x.slybar(["tasks", "light", "2"])
	#expect(refused.code == 3)
	#expect(x.slybar(["tasks", "tree", "2"]).out.contains("declares no scope"))
}

@Test func continueTakesBackATaskOfAGoneSessionAndNamesWhatIsReadyForAnAgent() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(x.prepare("{}"))
	try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
	try #require(x.must(["tasks", "put", "1", "status", "doing"]) != nil)
	try #require(x.must(["tasks", "put", "1", "session", "gone-session"]) != nil)
	let said = try #require(x.must(["continue"]))
	#expect(said.contains("continue: app, 1 open, 1 taken back from a session that is gone (1)"))
	#expect(said.contains("hand to the task agent: 1"))
	#expect(x.slybar(["tasks", "get", "1", "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "draft")
}

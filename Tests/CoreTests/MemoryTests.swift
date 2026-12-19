import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

@Test func memoryMentionsNameCodeNotProse() {
	let found = Memory.mentions("Employee goes. Before that, read `kind` in internal/db/models.go:12 and Store.rows, employee_cv, EmployeeCv, /api/emails/{id}, #12 and abc1234f.", "/repo")
	#expect(found.paths == ["internal/db/models.go"])
	#expect(found.routes == ["/api/emails/:id"])
	#expect(found.tasks == [12])
	#expect(found.shas == ["abc1234f"])
	let names = found.names.filter(\.code).map { ($0.container.map { $0 + "." } ?? "") + $0.name }
	#expect(names == ["kind", "Store.rows", "employee_cv", "EmployeeCv"])
	#expect(!names.contains("Before") && !names.contains("Employee"))
	#expect(found.names.filter { !$0.code }.map(\.name) == ["Employee", "Before"])
}

@Test func memoryLinksRecordsToTheIndex() throws {
	let fm = FileManager.default
	let made = NSTemporaryDirectory() + "slycbar-memory-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: made) }
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	func put(_ path: String, _ text: String) {
		try? fm.createDirectory(atPath: (made + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		fm.createFile(atPath: made + "/" + path, contents: Data(text.utf8))
	}
	Base.run("/usr/bin/git", ["init", "-q", made])
	let root = try #require(Memory.root(made))
	put("internal/db/models.go", "package db\n\ntype EmployeeCv struct {\n\tID int\n}\n\nfunc GetRows() int {\n\treturn 1\n}\n")
	put("web/src/routes.ts", "export const lists = '/emails/lists'\n")
	_ = try #require(Index.refresh(root, full: true))
	let store = try #require(Index.open())
	let project = try #require(Index.project(store, root))
	let records: [(String, String, String)] = [
		("aaaa0001", "Where does the EmployeeCv model live?", "In internal/db/models.go, next to `GetRows`."),
		("aaaa0002", "Which route lists the mailing lists?", "/api/emails/lists, served by the web."),
		("aaaa0003", "How are replies written?", "Short and plain."),
	]
	for (n, q, a) in records {
		store.exec("INSERT INTO memory_records (project_id, n, t, q, a) VALUES (?, ?, ?, ?, ?)", [project, n, "2026-01-01T00:00:00Z", q, a])
	}

	let first = Memory.link(root, store, project)
	#expect(first.records == 3 && first.linked == 2)
	#expect(first.kinds == ["file": 1, "symbol": 1, "route": 1])
	func links(_ n: String) -> [String] {
		store.rows("SELECT l.target_kind || ' ' || l.target || ' ' || l.path FROM links l JOIN memory_records r ON r.id = l.source_id WHERE l.project_id = ? AND l.source_kind = 'record' AND r.project_id = ? AND r.n = ? ORDER BY 1", [project, project, n]).map { $0.text(0) }
	}
	#expect(links("aaaa0001") == ["file internal/db/models.go internal/db/models.go", "symbol EmployeeCv internal/db/models.go", "symbol GetRows internal/db/models.go"])
	#expect(links("aaaa0002") == ["route /api/emails/lists web/src/routes.ts"])
	#expect(links("aaaa0003").isEmpty)

	#expect(Memory.link(root, store, project).records == 0)
	let again = Memory.link(root, store, project, all: true)
	#expect(again.records == 3 && again.linked == 2)
	#expect(store.rows("SELECT count(*) FROM links WHERE project_id = ?", [project]).first?.int(0) == 4)

	let banks = [Memory.Bank(project), Memory.Bank(nil)]
	#expect(Memory.linked(store, project, banks, paths: ["internal/db/models.go"]).map(\.ref) == ["paaaa0001"])
	#expect(Memory.linked(store, project, banks, symbols: ["GetRows"]).map(\.ref) == ["paaaa0001"])

	#expect(Memory.drop(["paaaa0002", "paaaa0003", "--store", root], root) == 0)
	#expect(store.rows("SELECT n FROM memory_records WHERE project_id = ?", [project]).map { $0.text(0) } == ["aaaa0001"])
	#expect(store.rows("SELECT count(*) FROM links WHERE project_id = ?", [project]).first?.int(0) == 3)
}

func scratchStore() throws -> Store {
	try #require(Store(NSTemporaryDirectory() + "slycbar-scratch-\(UUID().uuidString)/slycbar.db"))
}

private final class Anchor {}

private func said(_ args: [String], in dir: String, store: String, claude: String = "") -> (code: Int32, out: String) {
	let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
	var scratch = ["SLYCBAR_DB": store, "HOME": dir + "/home", "SLYCBAR_CACHE": dir + "/cache", "CLAUDE_CONFIG_DIR": dir + "/claude"]
	if !claude.isEmpty {
		scratch["SLYCBAR_CLAUDE"] = claude
	}
	return Base.run(products + "/slybar", ["memory"] + args, dir: dir, env: Base.tools().merging(scratch) { $1 })
}

@Test func memorySynonymsJoinTheKeywordsAndFindTheRecord() throws {
	let store = try scratchStore()
	let bank = Memory.Bank(nil)
	_ = Memory.append(store, bank, [["q": "How are dependencies installed?", "a": "pnpm only.", "k": ["install"], "sem": ["packages", "dependencies", "fetching", "a", "retrieving", "download", "extra"]] as Json], nil, nil)
	let held = try #require(store.rows("SELECT k FROM memory_records").first?.text(0)).split(separator: ",").map(String.init)
	#expect(held.contains("packages") && held.contains("install"))
	#expect(!held.contains("dependencies"))
	#expect(held.count <= Memory.keep)
	#expect(Memory.rank(store, [bank], "retrieving packages", depth: 1).map(\.row.q) == ["How are dependencies installed?"])
	let more = Memory.seeded(["a"], ["b", "c", "d", "e", "f", "g", "h"], "question")
	#expect(more.count == 1 + Memory.seeds)
}

@Test func memoryRefusesAFutureTimestamp() throws {
	let store = try scratchStore()
	_ = Memory.append(store, Memory.Bank(nil), [["q": "Which branch ships?", "a": "main.", "t": "9999-12-31T00:00:00Z"] as Json], nil, nil)
	#expect(try #require(store.rows("SELECT t FROM memory_records").first?.text(0)) <= Memory.now())
}

@Test func memoryGlossaryHoldsTheProjectsWords() throws {
	let store = try scratchStore()
	let bank = Memory.Bank(nil)
	_ = Memory.append(store, bank, [["q": "What does Bar mean in this project?", "a": "The macOS menu bar app.", "c": "glossary"] as Json, ["q": "How is a release tagged?", "a": "Semver.", "c": "git"] as Json], nil, nil)
	let rows = Memory.rows(store, bank).filter { $0.c == "glossary" }
	#expect(rows.map(Memory.term) == ["Bar"])
	#expect(Memory.rank(store, [bank], "bar menu", c: "glossary", depth: 1).map { Memory.term($0.row) } == ["Bar"])
	#expect(Memory.rank(store, [bank], "release tagged", c: "glossary", depth: 1).isEmpty)
	#expect(Memory.domains.contains("glossary"))
}

@Test func memorySearchAndGlossarySayWhenTheyHaveNothingToShow() throws {
	let fm = FileManager.default
	let made = NSTemporaryDirectory() + "slycbar-empty-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: made) }
	try fm.createDirectory(atPath: made, withIntermediateDirectories: true)
	Base.run("/usr/bin/git", ["init", "-q", made])
	let database = made + "/store/slycbar.db"
	let store = try #require(Store(database))
	let top = try #require(Memory.root(made))
	_ = try #require(Index.project(store, top, create: true))
	let found = said(["search", "zzqxnomatch"], in: made, store: database)
	#expect(found.code == 0)
	#expect(found.out.contains("memory: no match, searched ") && found.out.contains("0 rows"))
	let words = said(["glossary"], in: made, store: database)
	#expect(words.code == 0)
	#expect(words.out.contains("memory: no glossary row, searched ") && words.out.contains("0 rows"))
	#expect(said(["search", "zzqxnomatch", "--json"], in: made, store: database).out.isEmpty)
}

@Test func memoryPrivateStoreRefusesLinksToAnotherStore() throws {
	let fm = FileManager.default
	let made = NSTemporaryDirectory() + "slycbar-private-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: made) }
	try fm.createDirectory(atPath: made, withIntermediateDirectories: true)
	let store = try scratchStore()
	let project = try #require(Index.project(store, made, create: true))
	store.exec("INSERT INTO files (project_id, path, language, hash, size, mtime, lines, indexed_at) VALUES (?, 'src/app.go', 'go', 'h', 1, 0, 1, '2026-01-01T00:00:00Z')", [project])
	store.exec("INSERT INTO memory_records (project_id, n, t, q, a) VALUES (NULL, 'g1', '2026-01-01T00:00:00Z', 'Where is the app?', 'In src/app.go.')")
	store.exec("INSERT INTO memory_records (project_id, n, t, q, a) VALUES (?, 'p1', '2026-01-01T00:00:00Z', 'Where is the app entry?', 'In src/app.go.')", [project])
	#expect(Memory.link(made, store, project).linked == 2)
	store.exec("DELETE FROM links")
	store.exec("UPDATE memory_records SET linked_at = ''")
	store.exec("INSERT INTO memory_private (store, at) VALUES ('global', '2026-01-01T00:00:00Z')")
	#expect(Memory.isolated(store, nil) && !Memory.isolated(store, project))
	let done = Memory.link(made, store, project, all: true)
	#expect(done.linked == 1)
	#expect(store.rows("SELECT r.n FROM links l JOIN memory_records r ON r.id = l.source_id").map { $0.text(0) } == ["p1"])
	store.exec("DELETE FROM memory_private")
	store.exec("INSERT INTO memory_private (store, at) VALUES (?, '2026-01-01T00:00:00Z')", [made])
	store.exec("DELETE FROM links")
	#expect(Memory.link(made, store, project, all: true).linked == 1)
	#expect(store.rows("SELECT r.n FROM links l JOIN memory_records r ON r.id = l.source_id").map { $0.text(0) } == ["p1"])
}

@Test func memoryVerificationGoesStaleWhenTheCoveredCodeChanges() throws {
	let fm = FileManager.default
	let made = NSTemporaryDirectory() + "slycbar-proof-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: made) }
	try fm.createDirectory(atPath: made + "/src", withIntermediateDirectories: true)
	Base.run("/usr/bin/git", ["init", "-q", made])
	fm.createFile(atPath: made + "/src/lock.rs", contents: Data("fn hit() {}\n".utf8))
	fm.createFile(atPath: made + "/src/other.rs", contents: Data("fn other() {}\n".utf8))
	let covers = Memory.fingerprint(made, ["src/lock.rs", "src/other.rs"]).joined(separator: "\n")
	#expect(!covers.contains("missing") && Memory.drift(made, covers).isEmpty)
	fm.createFile(atPath: made + "/src/lock.rs", contents: Data("fn hit() { lock(); }\n".utf8))
	#expect(Memory.drift(made, covers) == ["src/lock.rs"])
	try fm.removeItem(atPath: made + "/src/other.rs")
	#expect(Memory.drift(made, covers) == ["src/lock.rs", "src/other.rs"])

	let store = try scratchStore()
	let project = try #require(Index.project(store, made, create: true))
	_ = Memory.append(store, Memory.Bank(project), [["q": "What verifies no_lost_hit?", "a": "Every hit is counted. Verified by Counter.tla, running `true`. It covers src/lock.rs.", "c": "testing", "k": ["verified"], "graph": "architecture"] as Json], made, nil)
	let id = try #require(store.rows("SELECT id FROM memory_records").first?.int(0))
	store.exec("INSERT INTO memory_proofs (record_id, rule, what, model, command, covers, commit_sha, stale, at) VALUES (?, 'no_lost_hit', 'Every hit is counted.', 'Counter.tla', 'true', ?, '', false, '2026-01-01T00:00:00Z')", [id, covers])
	Memory.stale(store, id, true)
	#expect(store.rows("SELECT stale FROM memory_proofs").first?.int(0) == 1)
	#expect(try #require(store.rows("SELECT k FROM memory_records").first?.text(0)).contains("stale"))
	#expect(Evaluate.verify([], [:], true, made, store) == 1)
	#expect(store.rows("SELECT bench, verdict FROM evaluation_runs").map { $0.text(1) } == ["pass"])
	#expect(store.rows("SELECT stale FROM memory_proofs").first?.int(0) == 1)
	#expect(Evaluate.verify([], ["sync": "true"], true, made, store) == 0)
	#expect(store.rows("SELECT stale FROM memory_proofs").first?.int(0) == 0)
	#expect(!(try #require(store.rows("SELECT k FROM memory_records").first?.text(0))).contains("stale"))
	store.exec("UPDATE memory_proofs SET command = 'false'")
	#expect(Evaluate.verify([], [:], true, made, store) == 1)
	#expect(store.rows("SELECT verdict FROM evaluation_runs ORDER BY id").map { $0.text(0) } == ["pass", "pass", "fail"])
}

@Test func memoryRestoreReadsTheLastCommittedFileOnceAndDropsWhatIsGone() throws {
	let fm = FileManager.default
	let made = NSTemporaryDirectory() + "slycbar-restore-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: made) }
	try fm.createDirectory(atPath: made + "/src", withIntermediateDirectories: true)
	try fm.createDirectory(atPath: made + "/.claude", withIntermediateDirectories: true)
	let identity = ["GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com", "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
	func git(_ args: [String]) {
		_ = Base.run("/usr/bin/git", ["-C", made] + args, env: Base.tools().merging(identity) { $1 })
	}
	git(["init", "-q", "-b", "main"])
	fm.createFile(atPath: made + "/src/kept.go", contents: Data("package main\n\nfunc Kept() {}\n".utf8))
	let lines = [
		"{\"n\":null,\"t\":\"2026-09-11T09:02:21Z\",\"p\":null,\"k\":[\"kept\"],\"q\":\"Where does the Kept function live?\",\"a\":\"In src/kept.go.\",\"rel\":{}}",
		"{\"n\":null,\"t\":\"2026-09-11T09:03:21Z\",\"p\":null,\"k\":[\"gone\"],\"q\":\"Where was the Gone helper?\",\"a\":\"In src/gone.go.\",\"rel\":{}}",
		"{\"n\":null,\"t\":\"2026-09-11T09:04:21Z\",\"p\":null,\"k\":[\"replies\"],\"q\":\"How are old replies written?\",\"a\":\"Long and loud.\",\"superseded\":4,\"rel\":{}}",
		"{\"n\":null,\"t\":\"2026-09-11T09:05:21Z\",\"p\":null,\"k\":[\"replies\"],\"q\":\"How are replies written?\",\"a\":\"Short and plain.\",\"superseded\":null,\"rel\":{}}",
		"this is not json",
	]
	fm.createFile(atPath: made + "/.claude/memory.jsonl", contents: Data((lines.joined(separator: "\n") + "\n").utf8))
	git(["add", "-A"])
	git(["commit", "-q", "-m", "memory"])
	try fm.removeItem(atPath: made + "/.claude/memory.jsonl")
	git(["add", "-A"])
	git(["commit", "-q", "-m", "memory moved"])
	let root = try #require(Memory.root(made))
	let database = made + "/store/slycbar.db"
	let store = try #require(Store(database))
	let project = try #require(Index.project(store, root, create: true))
	store.exec("UPDATE projects SET state = 'on' WHERE id = ?", [project])
	func held() -> [String] {
		store.rows("SELECT q FROM memory_records WHERE project_id = ? ORDER BY t", [project]).map { $0.text(0) }
	}
	let dry = said(["restore", root, "--dry"], in: made, store: database).out
	#expect(dry.contains("read 5, kept 2, dropped 2 (1 superseded, 1 naming nothing that exists), already held 0, unusable 1"))
	#expect(held().isEmpty)
	#expect(store.rows("SELECT count(*) FROM search WHERE kind = 'record'").first?.int(0) == 0)
	let first = said(["restore", root], in: made, store: database).out
	#expect(first.contains("read 5, kept 2, dropped 2"))
	#expect(held() == ["Where does the Kept function live?", "How are replies written?"])
	#expect(store.rows("SELECT count(*) FROM search WHERE kind = 'record'").first?.int(0) == 2)
	let second = said(["restore", root], in: made, store: database).out
	#expect(second.contains("read 5, kept 0, dropped 2 (1 superseded, 1 naming nothing that exists), already held 2, unusable 1"))
	#expect(held().count == 2)
}

@Test func memoryDraftsAreDecidedByTheModelAndOnlyTheUndecidedWait() throws {
	let fm = FileManager.default
	let made = NSTemporaryDirectory() + "slycbar-drafts-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: made) }
	try fm.createDirectory(atPath: made, withIntermediateDirectories: true)
	Base.run("/usr/bin/git", ["init", "-q", made])
	let root = try #require(Memory.root(made))
	let database = made + "/store/slycbar.db"
	let store = try #require(Store(database))
	let project = try #require(Index.project(store, root, create: true))
	for (q, a) in [("Which package manager installs dependencies?", "pnpm only."), ("Which branch ships?", "main."), ("How are replies written?", "Short and plain.")] {
		store.exec("INSERT INTO memory_candidates (project_id, q, a, c, k, graph, decision, session, transcript, turn, near, status, ref, reason, at, decided_at) VALUES (?, ?, ?, '', '', 'knowledge', '', 's', '', '', '', 'waiting', '', '', '2026-01-01T00:00:00Z', NULL)", [project, q, a])
	}
	let reply = made + "/reply.json"
	let stub = made + "/claude.sh"
	Base.write(reply, "[{\"id\":1,\"verdict\":\"accept\",\"certain\":true,\"why\":\"\"},{\"id\":2,\"verdict\":\"undecided\",\"certain\":false,\"why\":\"two readings of main\"},{\"id\":3,\"verdict\":\"reject\",\"certain\":true,\"why\":\"restated by a record\"}]")
	Base.write(stub, "#!/bin/sh\ncat > /dev/null\ncat '\(reply)'\n")
	try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub)
	func held() -> [String] {
		store.rows("SELECT id || ' ' || status || ' ' || reason FROM memory_candidates ORDER BY id").map { $0.text(0) }
	}
	let first = said(["judge", "--drafts", "--store", root], in: made, store: database, claude: stub)
	#expect(first.out.contains("drafts: 1 left for the user"))
	#expect(held() == ["1 accepted ", "2 waiting two readings of main", "3 rejected restated by a record"])
	#expect(store.rows("SELECT q FROM memory_records WHERE project_id = ?", [project]).map { $0.text(0) } == ["Which package manager installs dependencies?"])
	Base.write(reply, "[]")
	let again = said(["judge", "--drafts", "--store", root], in: made, store: database, claude: stub)
	#expect(again.out.contains("drafts: 0 left for the user"))
	#expect(held() == ["1 accepted ", "2 waiting two readings of main", "3 rejected restated by a record"])
	#expect(Memory.stores(store).contains { $0.contains("\"waiting\":1") })
}

import Foundation
import Store
import Testing
@testable import Core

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

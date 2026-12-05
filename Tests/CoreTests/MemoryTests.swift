import Foundation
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
	func put(_ path: String, _ text: String) {
		try? fm.createDirectory(atPath: (made + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		fm.createFile(atPath: made + "/" + path, contents: Data(text.utf8))
	}
	Base.run("/usr/bin/git", ["init", "-q", made])
	let root = try #require(Memory.root(made))
	put("internal/db/models.go", "package db\n\ntype EmployeeCv struct {\n\tID int\n}\n\nfunc GetRows() int {\n\treturn 1\n}\n")
	put("web/src/routes.ts", "export const lists = '/emails/lists'\n")
	let records: [Json] = [
		["n": "aaaa0001", "t": "2026-01-01T00:00:00Z", "q": "Where does the EmployeeCv model live?", "a": "In internal/db/models.go, next to `GetRows`."],
		["n": "aaaa0002", "t": "2026-01-02T00:00:00Z", "q": "Which route lists the mailing lists?", "a": "/api/emails/lists, served by the web."],
		["n": "aaaa0003", "t": "2026-01-03T00:00:00Z", "q": "How are replies written?", "a": "Short and plain."],
	]
	put(".claude/memory.jsonl", records.compactMap { Memory.Row($0)?.text }.joined(separator: "\n") + "\n")
	let before = Base.read(root + "/.claude/memory.jsonl")
	_ = try #require(Index.refresh(root, full: true))
	let store = try #require(Index.open(root))

	let first = Memory.link(root, store)
	#expect(first.records == 3 && first.linked == 2)
	#expect(first.kinds == ["file": 1, "symbol": 1, "route": 1])
	func links(_ ref: String) -> [String] {
		store.rows("SELECT kind || ' ' || target || ' ' || path FROM memory_links WHERE ref = ? ORDER BY 1", [ref]).map { $0.text(0) }
	}
	#expect(links("paaaa0001") == ["file internal/db/models.go internal/db/models.go", "symbol EmployeeCv internal/db/models.go", "symbol GetRows internal/db/models.go"])
	#expect(links("paaaa0002") == ["route /api/emails/lists web/src/routes.ts"])
	#expect(links("paaaa0003").isEmpty)

	#expect(Memory.link(root, store).records == 0)
	let again = Memory.link(root, store, all: true)
	#expect(again.records == 3 && again.linked == 2)
	#expect(store.rows("SELECT count(*) FROM memory_links").first?.int(0) == 4)

	let tied = Memory.linked(store, Memory.scope([:], root), paths: ["internal/db/models.go"])
	#expect(tied.map(\.ref) == ["paaaa0001"])
	#expect(Memory.linked(store, Memory.scope([:], root), symbols: ["GetRows"]).map(\.ref) == ["paaaa0001"])
	#expect(Base.read(root + "/.claude/memory.jsonl") == before)

	put(".claude/memory.jsonl", records.prefix(1).compactMap { Memory.Row($0)?.text }.joined(separator: "\n") + "\n")
	#expect(Memory.link(root, store).records == 0)
	#expect(store.rows("SELECT ref FROM memory_records").map { $0.text(0) } == ["paaaa0001"])
	#expect(store.rows("SELECT count(*) FROM memory_links").first?.int(0) == 3)
}

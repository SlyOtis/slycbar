import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

struct GraphQueryTests {
	@Test func pathExplainAndAffectedReadTheStoreEdges() throws {
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let graph = try #require(GraphStore(home, remote: false))
		let symbols = ["a.swift#A", "a.swift#B", "c.swift#C", "d.swift#D", "e.swift#E", "x.swift#X", "y.swift#X"]
		let entries = symbols.map { Retrieve.Entry(project: 9, kind: "symbol", id: $0, attrs: Retrieve.json(["kind": "function"]), body: nil, names: [String($0.split(separator: "#")[1])]) }
		let ties = [("a.swift#A", "B"), ("c.swift#C", "B"), ("c.swift#C", "D"), ("e.swift#E", "C")]
		let edges = ties.map { GraphEdge(9, "symbol", $0.0, "references", "symbol", $0.1, path: $0.1 == "B" ? "a.swift" : $0.1 == "C" ? "c.swift" : "d.swift") } + [GraphEdge(9, "file", "f1", "imports", "file", "f2", path: "f2"), GraphEdge(9, "task", 1, "changes", "file", "f2", path: "f2")]
		#expect(Retrieve.write(graph, entries, add: edges))

		#expect(GraphQuery.resolve(graph, 9, "B").map(\.key) == ["symbol:a.swift#B"])
		#expect(GraphQuery.resolve(graph, 9, "X").count == 2)
		#expect(GraphQuery.resolve(graph, 9, "task:1").map(\.key) == ["task:1"])
		#expect(GraphQuery.resolve(graph, 9, "nothing").isEmpty)

		let a = try #require(GraphQuery.resolve(graph, 9, "A").first)
		let d = try #require(GraphQuery.resolve(graph, 9, "D").first)
		let way = try #require(GraphQuery.path(graph, 9, a, d).steps)
		#expect(way.map(\.to.key) == ["symbol:a.swift#B", "symbol:c.swift#C", "symbol:d.swift#D"])
		#expect(way.map(\.forward) == [true, false, true] && way.map(\.rel) == ["references", "references", "references"])
		#expect(GraphQuery.label(way[1].to) == "C()")
		#expect(GraphQuery.path(graph, 9, a, d, depth: 2).steps == nil)
		#expect(GraphQuery.path(graph, 9, a, GraphQuery.Item(kind: "file", id: "f1")).steps == nil)

		let b = try #require(GraphQuery.resolve(graph, 9, "B").first)
		let tied = GraphQuery.links(graph, 9, b)
		#expect(tied.count == 2 && tied.allSatisfy { !$0.out && $0.rel == "references" })

		let hit = GraphQuery.affected(graph, 9, b, depth: 3, limit: 50)
		#expect(hit.levels.map { $0.map(\.item.key) } == [["symbol:a.swift#A", "symbol:c.swift#C"], ["symbol:e.swift#E"]] && !hit.capped)
		#expect(GraphQuery.affected(graph, 9, b, depth: 3, limit: 1).capped)
		let task = try #require(GraphQuery.resolve(graph, 9, "task:1").first)
		let changed = GraphQuery.affected(graph, 9, task, depth: 2, limit: 50)
		#expect(changed.levels.map { $0.map(\.item.key) } == [["file:f2"], ["file:f1"]] && changed.levels[0][0].forward)
	}
}

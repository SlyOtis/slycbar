import Foundation
import Store
import Testing
@testable import Core

private final class Anchor {}

private func scratch() -> String {
	NSTemporaryDirectory() + "slycbar-pg-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
}

private func discard(_ home: String) {
	let cluster = Cluster(home)
	cluster.stop()
	try? FileManager.default.removeItem(atPath: home)
	try? FileManager.default.removeItem(atPath: cluster.socket)
	try? FileManager.default.removeItem(atPath: home + "-db")
	try? FileManager.default.removeItem(atPath: home + "-home")
}

private func slybar(_ args: [String], _ home: String) -> (code: Int32, out: String) {
	let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
	return Base.run(products + "/slybar", args, env: Base.tools().merging(["SLYCBAR_PG": home, "SLYCBAR_DB": home + "-db/slycbar.db", "HOME": home + "-home"]) { $1 })
}

private func awaited(_ what: () -> Bool) -> Bool {
	for _ in 0..<100 {
		if what() { return true }
		Thread.sleep(forTimeInterval: 0.1)
	}
	return false
}

@Suite(.serialized) struct GraphStoreTests {
	@Test func clusterStartsStopsAndReportsThroughTheCli() throws {
		let home = scratch()
		defer { discard(home) }
		let cluster = Cluster(home)
		#expect(Cluster.installed && !cluster.created && !cluster.ready)
		#expect((Database.status(home)["cluster"] as? String) == "absent")
		#expect(cluster.start())
		#expect(cluster.created && cluster.ready)
		#expect(cluster.socket.utf8.count + 14 <= 103)
		#expect(FileManager.default.fileExists(atPath: cluster.socket + "/.s.PGSQL.\(Cluster.port)"))
		let conf = try String(contentsOfFile: cluster.data + "/postgresql.conf", encoding: .utf8)
		#expect(conf.contains("listen_addresses = ''"))
		let running = Database.status(home)
		#expect((running["cluster"] as? String) == "running" && (running["nodes"] as? Int) == 0 && (running["vectors"] as? Bool) == true && (running["owner"] as? Bool) == false)
		#expect((running["version"] as? String ?? "").hasPrefix("18"))

		let stopped = slybar(["store", "stop"], home)
		#expect(stopped.code == 0 && stopped.out.contains("stopped"), "\(stopped)")
		#expect(!cluster.ready && cluster.held)
		#expect(!cluster.start())
		let again = slybar(["store", "start", "--json"], home)
		#expect(again.code == 0, "\(again)")
		#expect(cluster.ready && !cluster.held)
		let found = try #require(Base.parse(slybar(["store", "status", "--json"], home).out))
		#expect(found["cluster"] as? String == "running" && found["edges"] as? Int == 0 && found["revisions"] as? Int == 0)
		#expect(slybar(["store", "status", "--json"], home + "-none").out.contains("\"absent\""))
		#expect(slybar(["store", "restart"], home).code == 2)
	}

	@Test func ownerServesOtherProcessesOverItsSocket() throws {
		let home = scratch()
		defer { discard(home) }
		let owner = GraphStore.Owner(home, links: nil)
		owner.start()
		let cluster = Cluster(home)
		#expect(awaited { FileManager.default.fileExists(atPath: cluster.owner) })
		let client = try #require(GraphStore(home))
		#expect(client.remote)

		let hard = "a\tb\nc\\d \u{e5}\u{f8} \\N"
		let echoed = client.rows("SELECT $1::text, $2::text, $3::int, $4::float8, $5::bool", [hard, nil, 7, 1.5, true]).first
		#expect(echoed?.text(0) == hard && echoed?.has(1) == false && echoed?.int(2) == 7 && echoed?.real(3) == 1.5 && echoed?.int(4) == 1)
		#expect(client.write(add: [GraphEdge(7001, "task", 1, "depends", "task", 2), GraphEdge(7001, "task", 1, "names", "file", "12", path: "core/a.go")]))
		#expect(client.rows("SELECT count(*) FROM edges WHERE project = 7001").first?.int(0) == 2)
		#expect(client.put(7001, "task", "1", attrs: "{\"title\": \"line\\none\"}"))
		#expect(client.rows("SELECT attrs->>'title' FROM nodes WHERE project = 7001 AND kind = 'task' AND id = '1'").first?.text(0) == "line\none")

		#expect(!client.exec("SELECT nothing FROM nowhere"))
		#expect(!client.error.isEmpty)
		let before = client.counts()
		#expect(!client.batch([("INSERT INTO nodes (project, kind, id) VALUES (7002, 'task', '1')", []), ("INSERT INTO nodes (project, kind, id) VALUES (7002, 'task', '1')", [])]))
		#expect(client.counts().nodes == before.nodes)

		let threads = (0..<8).map { n in
			Thread { _ = GraphStore(home)?.write(add: [GraphEdge(7003, "task", n, "depends", "task", n + 1)]) }
		}
		threads.forEach { $0.start() }
		#expect(awaited { client.rows("SELECT count(*) FROM edges WHERE project = 7003").first?.int(0) == 8 })

		owner.stop()
		#expect(!cluster.ready && !FileManager.default.fileExists(atPath: cluster.owner))
		let alone = try #require(GraphStore(home))
		#expect(!alone.remote && cluster.ready)
		#expect(alone.rows("SELECT count(*) FROM edges WHERE project = 7001").first?.int(0) == 2)
	}

	@Test func migrationsBuildTheTablesOnceAndRevisionsOnlyGrow() throws {
		let home = scratch()
		defer { discard(home) }
		let graph = try #require(GraphStore(home, remote: false))
		#expect(graph.rows("SELECT n FROM version").first?.int(0) == GraphStore.migrations.count)
		let tables = Set(graph.rows("SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'").map { $0.text(0) })
		#expect(["nodes", "edges", "revisions", "blobs", "file_revisions", "names", "texts", "vectors", "version", "imports"].allSatisfy(tables.contains))
		#expect(graph.vectors)
		#expect(graph.rows("SELECT count(*) FROM pg_indexes WHERE tablename = 'edges'").first?.int(0) == 3)
		#expect(graph.rows("SELECT count(*) FROM pg_indexes WHERE tablename = 'texts' AND indexdef LIKE '%gin%'").first?.int(0) == 1)
		#expect(graph.rows("SELECT count(*) FROM pg_indexes WHERE tablename = 'names' AND indexdef LIKE '%gin_trgm_ops%'").first?.int(0) == 1)

		#expect(graph.write(add: [GraphEdge(1, "task", 4, "depends", "task", 3, commit: "abc")], who: "tester"))
		let made = graph.rows("SELECT kind, id, who, change->>'edge', commit_sha FROM revisions ORDER BY rev")
		#expect(made.count == 3)
		#expect(made.last?.text(2) == "tester" && made.last?.text(3) == "add" && made.last?.text(4) == "abc")
		#expect(!graph.exec("UPDATE revisions SET who = 'someone'"))
		#expect(!graph.exec("DELETE FROM revisions"))
		#expect(!graph.exec("TRUNCATE revisions"))
		#expect(graph.counts().revisions == 3)

		#expect(!graph.exec("INSERT INTO edges (project, source_kind, source, rel, target_kind, target) VALUES (1, 'task', '8', 'depends', 'task', '9')"))
		#expect(graph.write(drop: [Drop(1, sourceKind: "task", sources: [4])]))
		#expect(graph.counts().edges == 0 && graph.counts().revisions == 4)
		#expect(graph.write(drop: [Drop(1)]) && graph.counts().revisions == 4)

		#expect(graph.exec("INSERT INTO blobs (hash, content) VALUES ('h1', $1::bytea)", [Data([0, 1, 255])]))
		#expect(graph.exec("INSERT INTO file_revisions (project, path, commit_sha, at, hash) VALUES (1, 'a.go', 'c1', now(), 'h1')"))
		#expect(graph.rows("SELECT content FROM blobs WHERE hash = 'h1'").first?.data(0) == Data([0, 1, 255]))
		#expect(graph.exec("INSERT INTO texts (project, kind, id, body) VALUES (1, 'task', '4', 'the running dogs')"))
		#expect(graph.rows("SELECT count(*) FROM texts WHERE search @@ plainto_tsquery('english', 'run dog')").first?.int(0) == 1)
		#expect(graph.exec("INSERT INTO vectors (project, kind, id, model, embedding) VALUES (1, 'task', '4', 'm', '[1,2,3]')"))
		#expect(graph.rows("SELECT embedding <-> '[1,2,4]' FROM vectors").first?.real(0) == 1)

		let second = try #require(GraphStore(home, remote: false))
		#expect(second.rows("SELECT count(*) FROM version").first?.int(0) == 1 && second.rows("SELECT n FROM version").first?.int(0) == GraphStore.migrations.count)
	}

	@Test func linksOfTheOldStoreAreImportedOnceAsEdgesWithTheirEnds() throws {
		let home = scratch()
		defer { discard(home) }
		let file = NSTemporaryDirectory() + "slycbar-links-\(getpid())-\(UInt32.random(in: 0..<1_000_000))/slycbar.db"
		defer { try? FileManager.default.removeItem(atPath: (file as NSString).deletingLastPathComponent) }
		let old = try #require(Store(file))
		#expect(old.exec("INSERT INTO projects (id, root, state, at) VALUES (1, '/r', 'on', 't')"))
		let rows: [[Any?]] = [
			[1, "task", 5, "depends", "task", "4", "", "", "2026-12-09T10:00:00Z"],
			[1, "task", 5, "changes", "file", "core/a.go", "core/a.go", "abc", "2026-12-09T10:00:01Z"],
			[1, "question", 9, "names", "file", "12", "core/a.go", "", "2026-12-09T10:00:02Z"],
			[1, "record", 3, "mentions", "symbol", "Start", "core/a.go", "", "2026-12-09T10:00:03Z"],
			[1, "concept", 2, "takes", "image", "8", "palette,type", "", "not a time"],
		]
		for row in rows {
			#expect(old.exec("INSERT INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", row))
		}
		let graph = try #require(GraphStore(home, remote: false))
		#expect(graph.importLinks(from: old) == 5)
		let counts = graph.counts()
		#expect(counts.edges == 5 && counts.nodes == 8)
		#expect(graph.rows("SELECT rel, target_kind, target, path, commit_sha FROM edges WHERE source_kind = 'record' AND source = '3'").first?.text(2) == "core/a.go#Start")
		#expect(graph.rows("SELECT target FROM edges WHERE source_kind = 'question'").first?.text(0) == "core/a.go")
		#expect(graph.rows("SELECT path FROM edges WHERE source_kind = 'concept'").first?.text(0) == "palette,type")
		#expect(graph.rows("SELECT to_char(at AT TIME ZONE 'UTC', 'HH24:MI:SS') FROM edges WHERE source_kind = 'task' AND rel = 'changes'").first?.text(0) == "10:00:01")
		#expect(graph.rows("SELECT count(*) FROM revisions WHERE change->>'edge' = 'add' AND who = 'import'").first?.int(0) == 5)
		#expect(graph.importLinks(from: old) == 0)
		#expect(graph.importLinks(from: old, force: true) == 5)
		#expect(graph.counts().edges == 5 && graph.counts().nodes == 8 && graph.counts().revisions == counts.revisions)
		#expect(graph.rows("SELECT rows FROM imports WHERE name = 'links'").first?.int(0) == 5)
	}

	@Test func graphReadsNeighbourhoodsPathsAndTheProjectPageFromTheEdges() throws {
		let home = scratch()
		defer { discard(home) }
		let graph = try #require(GraphStore(home, remote: false))
		let ties = [("a", "b"), ("b", "c"), ("c", "d"), ("d", "a"), ("a", "e")]
		#expect(graph.write(add: ties.map { GraphEdge(5, "task", $0.0, "depends", "task", $0.1) } + [GraphEdge(6, "task", "a", "depends", "task", "z")]))
		#expect(graph.neighbours(5, "task", "a").map(\.id) == ["b", "e"])
		let two = graph.neighbours(5, "task", "a", depth: 2)
		#expect(two.map(\.id) == ["b", "e", "c"] && two.last?.from == "task:b" && two.last?.depth == 2)
		#expect(Set(graph.neighbours(5, "task", "a", depth: 1, both: true).map(\.id)) == ["b", "e", "d"])
		#expect(graph.neighbours(5, "task", "a", depth: 9).map(\.id).count == 4)
		let way = try #require(graph.path(5, from: ("task", "a"), to: ("task", "d")))
		#expect(way.map(\.id) == ["b", "c", "d"] && way.map(\.rel) == ["depends", "depends", "depends"] && way.first?.from == "task:a")
		#expect(graph.path(5, from: ("task", "e"), to: ("task", "a")) == nil)
		#expect(graph.path(5, from: ("task", "a"), to: ("task", "d"), depth: 2) == nil)
		#expect(graph.path(5, from: ("task", "e"), to: ("task", "a"), both: true)?.map(\.id) == ["a"])
		#expect(graph.path(5, from: ("task", "a"), to: ("task", "d"), both: true)?.map(\.id) == ["d"])
		#expect(graph.write(add: [GraphEdge(5, "task", "h", "changes", "file", "f"), GraphEdge(5, "file", "f", "contains", "symbol", "s1"), GraphEdge(5, "file", "f", "contains", "symbol", "s2")]))
		#expect(graph.neighbours(5, "task", "h", depth: 2).map(\.id) == ["f"])
		#expect(graph.neighbours(5, "task", "h", depth: 2, contained: true).map(\.id) == ["f", "s1", "s2"])
		#expect(graph.neighbours(5, "symbol", "s1", depth: 3, both: true).isEmpty)
		#expect(graph.neighbours(5, "symbol", "s1", depth: 3, both: true, contained: true).map(\.id) == ["f", "h", "s2"])
		#expect(graph.path(5, from: ("task", "h"), to: ("symbol", "s2")) == nil)
		#expect(graph.path(5, from: ("task", "h"), to: ("symbol", "s2"), contained: true)?.map(\.id) == ["f", "s2"])

		let database = NSTemporaryDirectory() + "slycbar-read-\(getpid())-\(UInt32.random(in: 0..<1_000_000))/slycbar.db"
		defer { try? FileManager.default.removeItem(atPath: (database as NSString).deletingLastPathComponent) }
		let root = (database as NSString).deletingLastPathComponent + "/app"
		try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
		Index.database = database
		Index.graphed = graph
		defer { Index.graphed = nil }
		let store = try #require(Index.open())
		let project = try #require(Index.project(store, root, create: true))
		let columns = Tasks.fields.filter { $0 != "id" && $0 != "created_at" }
		for id in 1...3 {
			#expect(store.exec("INSERT INTO tasks (project_id, id, slug, words, created_at, \(columns.joined(separator: ", "))) VALUES (?, ?, ?, ?, ?, \(columns.map { _ in "?" }.joined(separator: ", ")))", [project, id, "t\(id)", "", "t"] + columns.map { _ in "" as Any? }))
		}
		Tasks.related(project, 2, ["depends": "[1, 3]", "assignee": "Martin Ottersland", "session": "abc", "title": "ignored"])
		Tasks.related(project, 3, ["parent": "2", "commits": "[\"c1\", \"c2\"]", "images": "[]"])
		#expect(graph.rows("SELECT rel, target_kind, target FROM edges WHERE project = $1::int AND source_kind = 'task' AND source = '2' ORDER BY rel, target", [project]).map { $0.text(0) + ":" + $0.text(1) + ":" + $0.text(2) } == ["assignee:person:Martin Ottersland", "depends:task:1", "depends:task:3", "session:session:abc"])
		Tasks.related(project, 2, ["depends": "[3]"])
		#expect(graph.rows("SELECT target FROM edges WHERE project = $1::int AND source = '2' AND rel = 'depends'", [project]).map { $0.text(0) } == ["3"])
		#expect(graph.rows("SELECT count(*) FROM edges WHERE project = $1::int AND source = '2' AND rel IN ('assignee', 'session')", [project]).first?.int(0) == 2)
		#expect(graph.rows("SELECT count(*) FROM edges WHERE project = $1::int AND source = '3' AND rel = 'commits'", [project]).first?.int(0) == 2)

		let model = Graph.whole(store, project, root, 200)
		#expect(graphWeight(model, "task:2", "task:3", "depends") == 1)
		#expect(graphWeight(model, "task:3", "task:2", "parent") == 1)
		#expect(graphWeight(model, "task:2", "task:1", "depends") == nil)
		#expect(model.edges.filter { $0.rel == "commits" || $0.rel == "assignee" }.isEmpty)
		#expect(graph.write(add: [GraphEdge(project, "task", 1, "changes", "file", "x", path: "core/a.go")]))
		#expect(graphWeight(Graph.whole(store, project, root, 200), "task:1", "file:core/a.go", "changes") == 1)
	}
}

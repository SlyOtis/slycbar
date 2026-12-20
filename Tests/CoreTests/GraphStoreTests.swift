import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

private final class Anchor {}

private let sharedCluster: String = {
	let fm = FileManager.default
	let tmp = NSTemporaryDirectory()
	for name in (try? fm.contentsOfDirectory(atPath: tmp)) ?? [] where name.hasPrefix("slycbar-pg-") {
		guard let pid = Int32(name.dropFirst("slycbar-pg-".count).prefix { $0.isNumber }), kill(pid, 0) != 0, errno == ESRCH else { continue }
		let left = Cluster(tmp + name)
		left.stop()
		try? fm.removeItem(atPath: tmp + name)
		try? fm.removeItem(atPath: left.home)
		try? fm.removeItem(atPath: left.socket)
	}
	let home = tmp + "slycbar-pg-\(getpid())"
	atexit {
		let own = Cluster(NSTemporaryDirectory() + "slycbar-pg-\(getpid())")
		own.stop()
		try? FileManager.default.removeItem(atPath: own.home)
		try? FileManager.default.removeItem(atPath: own.socket)
	}
	if !Cluster(home).start() {
		Issue.record("the shared test cluster did not start at \(home), see \(home)/postgres.log")
	}
	return home
}()

let sqliteStore = (ProcessInfo.processInfo.environment["SLYCBAR_STORE"] ?? "").isEmpty

func storeSteps(_ store: Store) -> Int {
	store.postgres ? Store.tables.count : Store.migrations.count
}

func storeTables(_ store: Store) -> Set<String> {
	Set(store.rows(store.postgres ? "SELECT table_name FROM information_schema.tables WHERE table_schema = current_schema()" : "SELECT name FROM sqlite_master WHERE type = 'table'").map { $0.text(0) })
}

func storeColumns(_ store: Store, _ table: String) -> [String] {
	store.rows(store.postgres ? "SELECT column_name FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = ? ORDER BY ordinal_position" : "SELECT name FROM pragma_table_info(?) ORDER BY cid", [table]).map { $0.text(0) }
}

func clusterHome(alone: Bool = false) -> String {
	let serial = UInt32.random(in: 0..<1_000_000)
	return alone ? NSTemporaryDirectory() + "slycbar-pg-\(getpid())-\(serial)" : sharedCluster + "#t\(serial)"
}

func clusterDiscard(_ home: String) {
	let cluster = Cluster(home)
	if home.contains("#") {
		cluster.drop()
	} else {
		cluster.stop()
		try? FileManager.default.removeItem(atPath: home)
		try? FileManager.default.removeItem(atPath: cluster.socket)
	}
	try? FileManager.default.removeItem(atPath: home + "-db")
	try? FileManager.default.removeItem(atPath: home + "-home")
}

private func slybar(_ args: [String], _ home: String) -> (code: Int32, out: String) {
	let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
	return Base.run(products + "/slyed", args, env: Base.tools().merging(["SLYCBAR_PG": home, "SLYCBAR_DB": home + "-db/slycbar.db", "HOME": home + "-home"]) { $1 })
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
		let home = clusterHome(alone: true)
		defer { clusterDiscard(home) }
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
		let home = clusterHome(alone: true)
		defer { clusterDiscard(home) }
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
		#expect(client.write(put: [GraphNode(7001, "task", "1", attrs: "{\"title\": \"line\\none\"}")]))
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

	@Test func ownerRefillsItsPoolWhenTheServerDropsItsConnections() throws {
		let home = clusterHome(alone: true)
		defer { clusterDiscard(home) }
		let owner = GraphStore.Owner(home, links: nil)
		owner.start()
		let cluster = Cluster(home)
		#expect(awaited { FileManager.default.fileExists(atPath: cluster.owner) })
		let client = try #require(GraphStore(home))
		#expect(client.remote)
		let direct = try #require(GraphStore(home, remote: false))
		#expect(direct.exec("SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE pid <> pg_backend_pid() AND datname = '\(cluster.database)'"))
		let started = Date()
		for _ in 0..<8 { _ = client.rows("SELECT 1") }
		#expect(client.rows("SELECT 1").first?.int(0) == 1)
		#expect(Date().timeIntervalSince(started) < 10)
		owner.stop()
	}

	@Test func migrationsBuildTheTablesOnceAndRevisionsOnlyGrow() throws {
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let graph = try #require(GraphStore(home, remote: false))
		#expect(graph.rows("SELECT n FROM version").first?.int(0) == GraphStore.migrations.count)
		let tables = Set(graph.rows("SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'").map { $0.text(0) })
		#expect(["nodes", "edges", "revisions", "blobs", "file_revisions", "names", "texts", "vectors", "version", "imports"].allSatisfy(tables.contains))
		#expect(graph.vectors)
		#expect(graph.rows("SELECT count(*) FROM pg_indexes WHERE tablename = 'edges'").first?.int(0) == 4)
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
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let file = NSTemporaryDirectory() + "slycbar-links-\(getpid())-\(UInt32.random(in: 0..<1_000_000))/slycbar.db"
		defer { try? FileManager.default.removeItem(atPath: (file as NSString).deletingLastPathComponent) }
		let old = try #require(Store(file, postgres: false))
		#expect(old.exec("INSERT INTO projects (id, root, state, at) VALUES (1, '/r', 'on', '2026-01-01T00:00:00Z')"))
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
		let home = clusterHome()
		defer { clusterDiscard(home) }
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

		let base = NSTemporaryDirectory() + "slycbar-read-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
		defer { try? FileManager.default.removeItem(atPath: base) }
		let root = base + "/app"
		try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
		Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
		Index.graphed = graph
		defer { Index.graphed = nil }
		let store = try #require(Index.open())
		let project = try #require(Index.project(store, root, create: true))
		let columns = Tasks.columns.filter { $0 != "id" && $0 != "created_at" }
		for id in 1...3 {
			#expect(store.exec("INSERT INTO tasks (project_id, id, slug, words, created_at, \(columns.joined(separator: ", "))) VALUES (?, ?, ?, ?, ?, \(columns.map { _ in "?" }.joined(separator: ", ")))", [project, id, "t\(id)", "", "2026-01-01T00:00:00Z"] + columns.map { _ in "" as Any? }))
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

private func captured(_ tool: String, _ args: [String], _ env: [String: String], _ dir: String) -> (code: Int32, out: Data, err: String) {
	let task = Process()
	let out = Pipe()
	let err = Pipe()
	task.executableURL = URL(fileURLWithPath: tool)
	task.arguments = args
	task.environment = env
	task.currentDirectoryURL = URL(fileURLWithPath: dir)
	task.standardOutput = out
	task.standardError = err
	guard (try? task.run()) != nil else { return (127, Data(), "") }
	let data = out.fileHandleForReading.readDataToEndOfFile()
	let text = err.fileHandleForReading.readDataToEndOfFile()
	task.waitUntilExit()
	return (task.terminationStatus, data, String(decoding: text, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
}

extension GraphStoreTests {
	@Test func commitsKeepTheirContentAndCheckOutFromTheStoreAlone() throws {
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let fm = FileManager.default
		let base = NSTemporaryDirectory() + "slycbar-revs-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
		defer { try? fm.removeItem(atPath: base) }
		try fm.createDirectory(atPath: base + "/app/pkg", withIntermediateDirectories: true)
		try fm.createDirectory(atPath: base + "/app/tools", withIntermediateDirectories: true)
		let root = realpath(base + "/app", nil).map { String(cString: $0) } ?? base + "/app"
		var tick = 0
		var identity: [String: String] = [:]
		func git(_ args: [String]) -> Data {
			tick += 1
			let date = "2024-01-01T10:\(String(format: "%02d", tick)):00Z"
			identity = ["GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com", "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com", "GIT_AUTHOR_DATE": date, "GIT_COMMITTER_DATE": date, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
			return captured("/usr/bin/git", args, Base.tools().merging(identity) { $1 }, root).out
		}
		func text(_ data: Data) -> String {
			String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
		}
		func put(_ path: String, _ data: Data, executable: Bool = false) {
			fm.createFile(atPath: root + "/" + path, contents: data, attributes: [.posixPermissions: executable ? 0o755 : 0o644])
		}
		func commit(_ message: String) -> String {
			_ = git(["add", "-A"])
			_ = git(["commit", "-q", "-m", message])
			return text(git(["rev-parse", "HEAD"]))
		}
		let binary = Data((0..<256).map { UInt8($0) } + [0, 255, 0])
		let first = "package pkg\n\nfunc Alpha() int {\n\treturn 1\n}\n"
		let second = "package pkg\n\nfunc Alpha() int {\n\treturn 2\n}\n"
		_ = git(["init", "-q", "-b", "main"])
		put("pkg/a.go", Data(first.utf8))
		put("data.bin", binary)
		put("notes.txt", Data("the quick brown fox\n".utf8))
		put(".env.tst", Data("SECRET=hunter2-unique-9e1f\n".utf8))
		put("big.dat", Data(repeating: 97, count: Index.largest + 1))
		let one = commit("add")
		put("pkg/a.go", Data(second.utf8))
		put(".env.tst", Data("SECRET=rotated-unique-77aa\n".utf8))
		let two = commit("change")
		try fm.removeItem(atPath: root + "/data.bin")
		put("tools/run.sh", Data("#!/bin/sh\necho hi\n".utf8), executable: true)
		let three = commit("delete")

		let file = home + "-db/slycbar.db"
		try fm.createDirectory(atPath: home + "-db", withIntermediateDirectories: true)
		let graph = try #require(GraphStore(home, remote: false))
		Index.graphed = graph
		defer { Index.graphed = nil }
		let store = try #require(Store(file))
		let project = try #require(Index.project(store, root, create: true))
		#expect(store.exec("UPDATE projects SET state = 'on' WHERE id = ?", [project]))
		let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent + "/slyed"
		let env = Base.tools().merging(["SLYCBAR_PG": home, "SLYCBAR_DB": file, "HOME": home + "-home"]) { $1 }
		func cli(_ args: [String]) -> (code: Int32, out: Data, err: String) {
			captured(products, args, env, root)
		}
		func kept(_ sha: String) -> Bool {
			graph.rows("SELECT 1 FROM nodes WHERE project = $1::int AND kind = 'commit' AND id = $2::text AND attrs ->> 'at' IS NOT NULL", [project, sha]).count == 1
		}

		#expect(History.run(store, project, root, [one]) == nil)
		#expect(kept(one) && !kept(two) && !kept(three))
		#expect(graph.rows("SELECT count(*) FROM file_revisions WHERE project = $1::int", [project]).first?.int(0) == 3 + 1)
		#expect(graph.rows("SELECT count(*) FROM blobs").first?.int(0) == 3)
		#expect(graph.rows("SELECT count(*) FROM file_revisions WHERE path = 'big.dat'").first?.int(0) == 0)

		let all = cli(["index", "history", "--all"])
		#expect(all.code == 0, "\(all.err)")
		let progress = text(all.out).split(separator: "\n").filter { $0.contains("commits kept") }
		#expect(progress.count == 1 && progress[0].contains("2/2 commits kept"), "\(text(all.out))")
		#expect(kept(two) && kept(three))
		let counts = graph.counts()
		let again = cli(["index", "history", "--all"])
		#expect(again.code == 0 && !text(again.out).contains("commits kept"))
		#expect(graph.counts().revisions == counts.revisions && graph.counts().files == counts.files && graph.counts().blobs == counts.blobs)
		#expect(graph.rows("SELECT count(*) FROM edges WHERE project = $1::int AND rel = 'parent' AND source_kind = 'commit'", [project]).first?.int(0) == 2)
		#expect(graph.rows("SELECT count(*) FROM edges WHERE project = $1::int AND rel = 'changes' AND source = $2::text", [project, three]).first?.int(0) == 2)

		for (sha, path) in [(one, "pkg/a.go"), (one, "data.bin"), (one, "notes.txt"), (two, "pkg/a.go"), (two, "data.bin"), (three, "pkg/a.go"), (three, "tools/run.sh"), (three, "notes.txt")] {
			let stored = cli(["index", "checkout", path, sha])
			let wanted = captured("/usr/bin/git", ["show", sha + ":" + path], env, root)
			#expect(stored.code == 0 && stored.out == wanted.out && !wanted.out.isEmpty, "\(path) at \(sha.prefix(9)): \(stored.err)")
		}
		#expect(cli(["index", "checkout", "pkg/a.go"]).out == Data(second.utf8))
		#expect(cli(["index", "checkout", "data.bin", String(three.prefix(8))]).code == 1)
		#expect(cli(["index", "checkout", "data.bin", String(three.prefix(8))]).err.contains("not held at"))
		#expect(cli(["index", "checkout", "data.bin"]).err.contains("deleted"))
		#expect(cli(["index", "checkout", "pkg/a.go", "deadbeef"]).err.contains("is not in the store"))
		#expect(cli(["index", "checkout", "pkg/none.go"]).err.contains("has no revision"))
		#expect(cli(["index", "checkout", ".env.tst"]).err.contains("env files are never stored"))
		#expect(cli(["index", "checkout", "big.dat"]).err.contains("has no revision"))

		for sha in [one, two, three] {
			let folder = base + "/tree-" + sha.prefix(8)
			let made = cli(["index", "checkout", "--tree", sha, folder])
			#expect(made.code == 0, "\(made.err)")
			let names = text(git(["ls-tree", "-r", "--name-only", sha])).split(separator: "\n").map(String.init).filter { $0 != ".env.tst" && $0 != "big.dat" }
			let written = (fm.enumerator(atPath: folder)?.allObjects as? [String] ?? []).filter { var folder: ObjCBool = false; return fm.fileExists(atPath: base + "/tree-" + sha.prefix(8) + "/" + $0, isDirectory: &folder) && !folder.boolValue }.sorted()
			#expect(written == names.sorted())
			for name in names {
				#expect(fm.contents(atPath: folder + "/" + name) == captured("/usr/bin/git", ["show", sha + ":" + name], env, root).out, "\(name) at \(sha.prefix(8))")
			}
			#expect(!fm.fileExists(atPath: folder + "/.env.tst"))
		}
		#expect(fm.isExecutableFile(atPath: base + "/tree-" + three.prefix(8) + "/tools/run.sh"))
		#expect(!fm.isExecutableFile(atPath: base + "/tree-" + three.prefix(8) + "/notes.txt"))
		#expect(cli(["index", "checkout", "--tree", three, base + "/tree-" + three.prefix(8)]).err.contains("is not an empty folder"))

		let listed = text(cli(["index", "revisions", "pkg/a.go"]).out).split(separator: "\n").compactMap { Base.parse(String($0)) }
		#expect(listed.map { $0["commit"] as? String } == [two, one] && listed.map { $0["author"] as? String } == ["Test", "Test"] && listed.map { $0["subject"] as? String } == ["change", "add"] && listed.map { $0["deleted"] as? Bool } == [false, false])
		#expect(listed.allSatisfy { ($0["at"] as? String ?? "").hasPrefix("2024-01-01T10:") && ($0["at"] as? String ?? "").hasSuffix("Z") })
		let removed = text(cli(["index", "revisions", "data.bin"]).out).split(separator: "\n").compactMap { Base.parse(String($0)) }
		#expect(removed.map { $0["deleted"] as? Bool } == [true, false] && removed.map { $0["subject"] as? String } == ["delete", "add"])
		#expect(cli(["index", "revisions", "none.txt"]).err.contains("has no revision"))

		let envHash = text(git(["rev-parse", one + ":.env.tst"]))
		#expect(graph.rows("SELECT hash FROM file_revisions WHERE path = '.env.tst' AND commit_sha = $1::text", [one]).first?.text(0) == envHash)
		#expect(graph.rows("SELECT count(*) FROM blobs WHERE hash = $1::text", [envHash]).first?.int(0) == 0)
		for secret in ["hunter2-unique-9e1f", "rotated-unique-77aa"] {
			let held = graph.rows("SELECT (SELECT count(*) FROM blobs WHERE position(convert_to($1::text, 'UTF8') in content) > 0) + (SELECT count(*) FROM texts WHERE body LIKE '%' || $1::text || '%') + (SELECT count(*) FROM nodes WHERE attrs::text LIKE '%' || $1::text || '%') + (SELECT count(*) FROM revisions WHERE change::text LIKE '%' || $1::text || '%') + (SELECT count(*) FROM edges WHERE path || target LIKE '%' || $1::text || '%')", [secret]).first?.int(0)
			#expect(held == 0)
			for name in (try? fm.contentsOfDirectory(atPath: home + "-db")) ?? [] {
				#expect(fm.contents(atPath: home + "-db/" + name)?.range(of: Data(secret.utf8)) == nil, "\(name)")
			}
		}

		#expect(graph.rows("SELECT body FROM texts WHERE kind = 'file' AND id = 'pkg/a.go'").first?.text(0) == second)
		#expect(graph.rows("SELECT id FROM texts WHERE search @@ plainto_tsquery('english', 'quick fox')").map { $0.text(0) } == ["notes.txt"])
		#expect(graph.rows("SELECT count(*) FROM texts WHERE id IN ('data.bin', '.env.tst', 'big.dat')").first?.int(0) == 0)
		#expect(graph.rows("SELECT count(*) FROM texts").first?.int(0) == 3)

		let status = Database.status(home)
		#expect(status["blobs"] as? Int == graph.counts().blobs && status["file_revisions"] as? Int == graph.counts().files)
		#expect(status["blob_bytes"] as? Int == graph.rows("SELECT sum(octet_length(content)) FROM blobs").first?.int(0) && (status["blob_bytes"] as? Int ?? 0) > binary.count)
		#expect(text(cli(["store", "status"]).out).contains("file_revisions"))
	}
}

import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

private final class Anchor {}

private final class Responder {
	let port: UInt16
	private let fd: Int32

	init?() {
		let fd = socket(AF_INET, SOCK_STREAM, 0)
		guard fd >= 0 else { return nil }
		var one: Int32 = 1
		setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
		var address = sockaddr_in()
		address.sin_family = sa_family_t(AF_INET)
		address.sin_addr.s_addr = inet_addr("127.0.0.1")
		address.sin_port = 0
		let bound = withUnsafePointer(to: &address) {
			$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
		}
		guard bound == 0, listen(fd, 8) == 0 else {
			close(fd)
			return nil
		}
		var named = sockaddr_in()
		var length = socklen_t(MemoryLayout<sockaddr_in>.size)
		_ = withUnsafeMutablePointer(to: &named) {
			$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
		}
		self.fd = fd
		port = UInt16(bigEndian: named.sin_port)
		Thread.detachNewThread {
			while true {
				let client = accept(fd, nil, nil)
				if client < 0 { break }
				Responder.serve(client)
			}
		}
	}

	var url: String { "http://127.0.0.1:\(port)/api/embed" }

	func stop() {
		close(fd)
	}

	static func vector(_ text: String) -> [Double] {
		var out = [Double](repeating: 0, count: 8)
		for word in text.lowercased().split(whereSeparator: { !$0.isLetter }) {
			var hash = 5381
			for byte in word.utf8 { hash = (hash &* 33 &+ Int(byte)) & 0xffff }
			out[hash % 8] += 1
		}
		let size = out.reduce(0) { $0 + $1 * $1 }.squareRoot()
		return size == 0 ? [1, 0, 0, 0, 0, 0, 0, 0] : out.map { $0 / size }
	}

	static func serve(_ client: Int32) {
		defer { close(client) }
		var bytes = [UInt8]()
		var chunk = [UInt8](repeating: 0, count: 65536)
		while true {
			let got = read(client, &chunk, chunk.count)
			if got <= 0 { break }
			bytes.append(contentsOf: chunk[0..<got])
			guard let split = String(decoding: bytes, as: UTF8.self).range(of: "\r\n\r\n") else { continue }
			let head = String(String(decoding: bytes, as: UTF8.self)[..<split.lowerBound])
			let want = head.components(separatedBy: "\r\n").compactMap { $0.lowercased().hasPrefix("content-length:") ? Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) : nil }.first ?? 0
			if bytes.count >= head.utf8.count + 4 + want { break }
		}
		let text = String(decoding: bytes, as: UTF8.self)
		let body = text.range(of: "\r\n\r\n").map { String(text[$0.upperBound...]) } ?? ""
		let input = ((try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any])?["input"] as? [String] ?? []
		let answer = Base.text(["embeddings": input.map { vector($0) }])
		let reply = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(answer.utf8.count)\r\nConnection: close\r\n\r\n" + answer
		_ = reply.withCString { write(client, $0, strlen($0)) }
	}
}

private func said(_ x: Served, _ args: [String], embed: String, input: String? = nil) -> (code: Int32, out: String) {
	let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
	return Base.run(products + "/slybar", args, input: input, dir: x.app, env: x.env.merging(["MEMORY_EMBED_URL": embed, "MEMORY_EMBED_MODEL": "stub-embed"]) { $1 })
}

private func quiet() {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	Index.open()?.exec("INSERT OR REPLACE INTO settings (key, value) VALUES ('vectors', 'false')")
}

private func record(_ store: Store, _ project: Int, _ n: String, _ q: String, _ a: String, at: String = "2026-01-01T00:00:00Z") -> Int {
	return store.rows("INSERT INTO memory_records (project_id, n, t, q, a, s) VALUES (?, ?, ?, ?, ?, 'sess-1') RETURNING id", [project, n, at, q, a]).first?.int(0) ?? 0
}

@Suite(.serialized) struct RetrieveTests {
	@Test func aRecordIsANodeWithItsProvenanceAndEveryChangeIsARevision() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{}"))
		Base.write(x.app + "/lib.swift", "// fetches the rows of one list\nfunc fetchRows() -> Int {\n\treturn 1\n}\n")
		x.git(x.app, ["add", "-A"])
		x.git(x.app, ["commit", "-q", "-m", "lib"])
		try #require(x.must(["index", "--full"]) != nil)
		try #require(x.must(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]) != nil)
		let offline = "http://127.0.0.1:1/api/embed"
		let made = said(x, ["memory", "store", "--c", "code", "--k", "rows", "--q", "Where does fetchRows live?", "--a", "In lib.swift, written for #001.", "--session", "sess-1"], embed: offline)
		#expect(made.code == 0 && made.out.contains("Recorded: p"), "\(made)")
		let graph = try #require(GraphStore(home, remote: false))
		let node = try #require(graph.rows("SELECT id, attrs ->> 'question', attrs ->> 'answer', attrs ->> 'domain', attrs ->> 'tags', attrs ->> 'status' FROM nodes WHERE kind = 'record'").first)
		#expect(node.text(1) == "Where does fetchRows live?" && node.text(2) == "In lib.swift, written for #001." && node.text(3) == "code" && node.text(4).contains("rows") && node.text(5) == "active")
		func ties(_ rel: String) -> Set<String> {
			Set(graph.rows("SELECT target_kind || ' ' || target FROM edges WHERE source_kind = 'record' AND source = $1::text AND rel = $2::text", [node.text(0), rel]).map { $0.text(0) })
		}
		#expect(ties("from") == ["session sess-1"])
		#expect(ties("touches") == ["file lib.swift", "symbol lib.swift#fetchRows", "task 1"])
		#expect(ties("mentions") == ties("touches"))
		#expect(graph.rows("SELECT body FROM texts WHERE kind = 'record' AND id = $1::text", [node.text(0)]).first?.text(0).contains("fetchRows") == true)
		#expect(graph.rows("SELECT count(*) FROM revisions WHERE kind = 'record' AND id = $1::text AND change ? 'attrs'", [node.text(0)]).first?.int(0) == 1)
		let first = try #require(made.out.firstMatch(of: #/Recorded: (p[0-9a-f]+)/#).map { String($0.1) })
		let changed = said(x, ["memory", "update", first, "--a", "In lib.swift, written for #1, and read by nothing."], embed: offline)
		#expect(changed.code == 0, "\(changed)")
		let ref = try #require(changed.out.firstMatch(of: #/-> (p[0-9a-f]+)/#).map { String($0.1) })
		#expect(graph.rows("SELECT count(*) FROM revisions WHERE kind = 'record' AND id = $1::text AND change ? 'attrs'", [node.text(0)]).first?.int(0) == 2)
		#expect(graph.rows("SELECT attrs ->> 'answer' FROM nodes WHERE kind = 'record' AND id = $1::text", [node.text(0)]).first?.text(0).hasSuffix("read by nothing.") == true)

		let asked = said(x, ["ask", "fetchRows", "--json"], embed: offline)
		let lines = asked.out.components(separatedBy: "\n").compactMap { Base.parse($0) }
		#expect(asked.code == 0 && lines.contains { $0["kind"] as? String == "symbol" && $0["path"] as? String == "lib.swift" && $0["line"] as? Int == 2 }, "\(asked)")
		#expect(lines.contains { $0["kind"] as? String == "record" && $0["ref"] as? String == ref })
		#expect(said(x, ["memory", "search", "fetchRows"], embed: offline).out.contains("Q  Where does fetchRows live?"))

		let dropped = said(x, ["memory", "drop", ref, "--why", "test"], embed: offline)
		#expect(dropped.code == 0)
		#expect(graph.rows("SELECT attrs ->> 'status' FROM nodes WHERE kind = 'record' AND id = $1::text", [node.text(0)]).first?.text(0) == "dropped")
		#expect(graph.rows("SELECT count(*) FROM texts WHERE kind = 'record'").first?.int(0) == 0)
		#expect(graph.rows("SELECT count(*) FROM names WHERE kind = 'record'").first?.int(0) == 0)
		#expect(graph.rows("SELECT count(*) FROM revisions WHERE kind = 'record' AND id = $1::text AND change ? 'attrs'", [node.text(0)]).first?.int(0) == 3)
	}

	@Test func aSupersedingRecordReplacesAndTheOldOneStopsBeingFound() throws {
		quiet()
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let graph = try #require(GraphStore(home, remote: false))
		let store = try scratchStore()
		store.exec("INSERT INTO projects (root, state, at) VALUES ('/x', '', '2026-01-01T00:00:00Z')")
		let old = record(store, 1, "aaaa0001", "Which branch ships?", "main.")
		let new = record(store, 1, "aaaa0002", "Which branch ships to production?", "release.")
		store.exec("UPDATE memory_records SET replaced_by = ? WHERE id = ?", [new, old])
		Memory.mirror(store, graph, Array(Memory.fetch(store, [old, new]).values))
		#expect(graph.rows("SELECT attrs ->> 'status' FROM nodes WHERE kind = 'record' AND id = $1::text", [String(old)]).first?.text(0) == "replaced")
		#expect(graph.rows("SELECT attrs ->> 'status' FROM nodes WHERE kind = 'record' AND id = $1::text", [String(new)]).first?.text(0) == "active")
		#expect(graph.rows("SELECT source || ' ' || target FROM edges WHERE rel = 'replaces'").map { $0.text(0) } == ["\(new) \(old)"])
		#expect(graph.rows("SELECT id FROM texts WHERE kind = 'record' ORDER BY id").map { $0.text(0) } == [String(new)])
		let found = Retrieve.ask(graph, 1, "which branch ships", kinds: ["record"])
		#expect(found.map(\.id) == [String(new)])
	}

	@Test func aFileRevisionOfWhatARecordTouchesChallengesItAndAnUnrelatedOneDoesNot() throws {
		quiet()
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let graph = try #require(GraphStore(home, remote: false))
		let store = try scratchStore()
		store.exec("INSERT INTO projects (root, state, at) VALUES ('/x', '', '2026-01-01T00:00:00Z')")
		let touching = record(store, 1, "aaaa0001", "How are rows fetched?", "Through fetchRows in lib.swift.")
		let named = record(store, 1, "aaaa0002", "What does other.swift hold?", "The helper that other.swift names in prose.")
		let early = record(store, 1, "aaaa0003", "Who calls the list?", "list.swift does.", at: "2026-12-01T00:00:00Z")
		Memory.mirror(store, graph, Array(Memory.fetch(store, [touching, named, early]).values))
		let edges = [
			GraphEdge(1, "record", touching, "touches", "symbol", "fetchRows", path: "lib.swift"),
			GraphEdge(1, "record", early, "touches", "file", "list.swift", path: "list.swift")
		]
		#expect(graph.write(add: edges))
		#expect(Memory.challenge(store, graph, 1).isEmpty)
		func revise(_ path: String, _ sha: String, _ at: String, _ body: String) {
			graph.exec("INSERT INTO blobs (hash, content) VALUES ($1::text, convert_to($2::text, 'UTF8')) ON CONFLICT DO NOTHING", [sha, body])
			graph.exec("INSERT INTO file_revisions (project, path, commit_sha, at, hash) VALUES (1, $1::text, $2::text, $3::timestamptz, $4::text)", [path, sha, at, sha])
		}
		revise("other.swift", "c-other", "2026-06-01T00:00:00Z", "func helper() {}\n")
		revise("list.swift", "c-old", "2026-06-02T00:00:00Z", "func list() {}\n")
		revise("lib.swift", "c-lib", "2026-06-03T00:00:00Z", "func fetchRows() -> Int { 2 }\n")
		let raised = Memory.challenge(store, graph, 1)
		#expect(raised.map(\.row.id) == [touching])
		#expect(raised.first?.by.map { "\($0.kind) \($0.id) \($0.path)" } == ["commit c-lib lib.swift"])
		#expect(raised.first?.by.first?.what.contains("+func fetchRows() -> Int { 2 }") == true)
		let marked = graph.rows("SELECT source, target_kind, target, path FROM edges WHERE rel = 'challenged by'").map { "\($0.text(0)) \($0.text(1)) \($0.text(2)) \($0.text(3))" }
		#expect(marked == ["\(touching) commit c-lib lib.swift"])
		#expect(Memory.challenge(store, graph, 1).isEmpty)
		revise("lib.swift", "c-lib2", "2026-06-04T00:00:00Z", "func fetchRows() -> Int { 3 }\n")
		#expect(Memory.challenge(store, graph, 1).map(\.row.id) == [touching])
		#expect(graph.rows("SELECT count(*) FROM edges WHERE rel = 'challenged by'").first?.int(0) == 2)
	}

	@Test func aChallengedRecordIsJudgedByTheCheapestModelAndOnlyTheUncertainWaitForTheUser() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{}"))
		let offline = "http://127.0.0.1:1/api/embed"
		for (q, a) in [("Where does fetchRows live?", "In lib.swift."), ("How is the list sorted?", "By name, in sorted.swift.")] {
			try #require(said(x, ["memory", "store", "--c", "code", "--q", q, "--a", a], embed: offline).code == 0)
		}
		let graph = try #require(GraphStore(home, remote: false))
		let ids = graph.rows("SELECT id FROM nodes WHERE kind = 'record' ORDER BY id").map { $0.text(0) }
		try #require(ids.count == 2)
		let project = try #require(graph.rows("SELECT project FROM nodes WHERE kind = 'record' LIMIT 1").first?.int(0))
		#expect(graph.write(add: [GraphEdge(project, "record", ids[0], "touches", "file", "lib.swift", path: "lib.swift"), GraphEdge(project, "record", ids[1], "touches", "file", "sorted.swift", path: "sorted.swift")]))
		#expect(said(x, ["memory", "judge", "--drafts"], embed: offline).out.contains("drafts: 0 left"))
		graph.exec("INSERT INTO blobs (hash, content) VALUES ('h1', convert_to('func fetchRows() {}', 'UTF8')), ('h2', convert_to('func sort() {}', 'UTF8'))")
		graph.exec("INSERT INTO file_revisions (project, path, commit_sha, at, hash) VALUES ($1::int, 'lib.swift', 'c1', '2099-01-01T00:00:00Z', 'h1'), ($1::int, 'sorted.swift', 'c2', '2099-01-02T00:00:00Z', 'h2')", [project])
		Base.write(x.root + "/reply.json", Base.text([["id": Int(ids[0]) ?? 0, "verdict": "revise", "q": "Where does fetchRows live now?", "a": "In lib.swift, rewritten.", "why": "the body changed", "certain": true] as Json, ["id": Int(ids[1]) ?? 0, "verdict": "retire", "why": "sorting may have moved", "certain": false] as Json]))
		Base.write(x.root + "/fake-claude.sh", "#!/bin/sh\ncat > /dev/null\ncat '\(x.root)/reply.json'\n")
		try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: x.root + "/fake-claude.sh")
		let judged = said(x, ["memory", "judge", "--drafts"], embed: offline)
		#expect(judged.code == 0 && judged.out.contains("drafts: 1 left for the user"), "\(judged)")
		let first = try #require(graph.rows("SELECT attrs ->> 'question', attrs ->> 'answer' FROM nodes WHERE kind = 'record' AND id = $1::text", [ids[0]]).first)
		#expect(first.text(0) == "Where does fetchRows live now?" && first.text(1) == "In lib.swift, rewritten.")
		#expect(graph.rows("SELECT count(*) FROM revisions WHERE kind = 'record' AND id = $1::text AND change ? 'attrs'", [ids[0]]).first?.int(0) == 2)
		#expect(graph.rows("SELECT attrs ->> 'status' FROM nodes WHERE kind = 'record' AND id = $1::text", [ids[1]]).first?.text(0) == "active")
		#expect(graph.rows("SELECT count(*) FROM edges WHERE rel = 'challenged by'").first?.int(0) == 2)
		let listed = said(x, ["memory", "challenged", "--json"], embed: offline)
		let rows = listed.out.components(separatedBy: "\n").compactMap { Base.parse($0) }
		#expect(rows.count == 1 && rows[0]["q"] as? String == "How is the list sorted?" && (rows[0]["reason"] as? String ?? "").contains("sorting may have moved"))
		#expect((rows[0]["by"] as? [Json])?.first?["path"] as? String == "sorted.swift")
		let draft = try #require(rows.first?["draft"] as? String)
		#expect(said(x, ["memory", "reject", draft, "--why", "still holds"], embed: offline).code == 0)
		#expect(said(x, ["memory", "challenged", "--json"], embed: offline).out.isEmpty)
		#expect(graph.rows("SELECT attrs ->> 'status' FROM nodes WHERE kind = 'record' AND id = $1::text", [ids[1]]).first?.text(0) == "active")
	}

	@Test func anEmbeddingGoesIntoTheVectorTableAndAnOfflineModelLeavesAPendingMark() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		let answering = try #require(Responder())
		defer {
			answering.stop()
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{}"))
		let offline = "http://127.0.0.1:1/api/embed"
		let first = said(x, ["memory", "store", "--c", "code", "--k", "rows", "--q", "Where does fetchRows live?", "--a", "In lib.swift."], embed: offline)
		#expect(first.code == 0, "\(first)")
		let graph = try #require(GraphStore(home, remote: false))
		#expect(graph.vectors)
		let id = try #require(graph.rows("SELECT id FROM nodes WHERE kind = 'record'").first?.text(0))
		#expect(graph.rows("SELECT count(*) FROM vectors").first?.int(0) == 0)
		#expect(graph.rows("SELECT target_kind || ' ' || target FROM edges WHERE rel = 'pending embedding' AND source_kind = 'record' AND source = $1::text", [id]).map { $0.text(0) } == ["model stub-embed"])

		let ran = said(x, ["memory", "vectorize"], embed: answering.url)
		#expect(ran.code == 0 && ran.out.contains("0 failed"), "\(ran)")
		let held = try #require(graph.rows("SELECT model, vector_dims(embedding) FROM vectors WHERE kind = 'record' AND id = $1::text", [id]).first)
		#expect(held.text(0) == "stub-embed" && held.int(1) == 8)
		#expect(graph.rows("SELECT count(*) FROM edges WHERE rel = 'pending embedding'").first?.int(0) == 0)
		#expect(graph.rows("SELECT count(*) FROM pg_indexes WHERE indexname = 'vectors_hnsw_8'").first?.int(0) == 1)
		let again = said(x, ["memory", "vectorize"], embed: answering.url)
		#expect(again.out.contains("vectors: 0 embedded, 1 already current"), "\(again)")

		let second = said(x, ["memory", "store", "--c", "code", "--q", "Where does the sorting live?", "--a", "In sorted.swift."], embed: answering.url)
		#expect(second.code == 0)
		#expect(graph.rows("SELECT count(*) FROM vectors").first?.int(0) == 2)
		let nearest = graph.rows("SELECT n.attrs ->> 'question' FROM vectors v JOIN nodes n ON n.project = v.project AND n.kind = v.kind AND n.id = v.id WHERE v.model = 'stub-embed' ORDER BY v.embedding::vector(8) <=> $1::vector(8) LIMIT 1", [Retrieve.literal(Responder.vector("where does fetchRows live").map { Float($0) })])
		#expect(nearest.first?.text(0) == "Where does fetchRows live?")
	}

	@Test func askRanksWhatIsStructurallyCloseToTheBestHitAboveWhatIsFarAtTheSameTextScore() throws {
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let graph = try #require(GraphStore(home, remote: false))
		func symbol(_ path: String, _ name: String, _ body: String) -> Retrieve.Entry {
			Retrieve.Entry(project: 1, kind: "symbol", id: path + "#" + name, attrs: "{}", body: body, names: [name])
		}
		let entries = [
			symbol("a.swift", "loadRows", "load rows then parse rows from the list index"),
			symbol("b.swift", "parseRowsNear", "parse rows quietly"),
			symbol("c.swift", "parseRowsFar", "parse rows quietly"),
			symbol("d.swift", "bridge", "unrelated words only")
		]
		let edges = [GraphEdge(1, "symbol", "a.swift#loadRows", "references", "symbol", "parseRowsNear", path: "b.swift"), GraphEdge(1, "symbol", "d.swift#bridge", "references", "symbol", "parseRowsFar", path: "c.swift"), GraphEdge(1, "file", "a.swift", "contains", "symbol", "parseRowsFar", path: "c.swift")]
		#expect(Retrieve.write(graph, entries, add: edges))
		let found = Retrieve.ask(graph, 1, "load and parse rows", kinds: ["symbol"], top: 10)
		let order = found.map(\.id)
		#expect(order.first == "a.swift#loadRows")
		let near = try #require(found.first { $0.id == "b.swift#parseRowsNear" })
		let far = try #require(found.first { $0.id == "c.swift#parseRowsFar" })
		#expect(near.by["text"] == far.by["text"])
		#expect(near.score > far.score && (near.by["near"] ?? 0) > (far.by["near"] ?? 0))
		#expect(order.firstIndex(of: near.id)! < order.firstIndex(of: far.id)!)
		let seeded = Retrieve.ask(graph, 1, "quietly", kinds: ["symbol"], top: 10, seeds: ["symbol:a.swift#loadRows"])
		#expect(seeded.first?.id == "b.swift#parseRowsNear")
	}
}

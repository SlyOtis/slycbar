import Foundation
import Kit
import Store

enum Retrieve {
	static let usage = "usage: slybar ask \"<question>\" [--kind k,k] [--top n] [--json]"
	static let spine: [String] = ["contains", "has", "parent", "merges", "changes", "from", "stale since", "challenged by", "pending embedding"]
	static let hidden: Set<String> = ["session", "turn", "model", "project"]
	static let teleport = 0.25
	static let pull = 0.5
	static let reach = 6000
	static let seeded = 24
	static let switches: [(key: String, kinds: [String])] = [("vectors.memory", ["record"]), ("vectors.tasks", ["task", "plan", "spec", "architecture"]), ("vectors.symbols", ["symbol"]), ("vectors.design", ["design", "concept", "image"])]
	static let boxes = ["architecture", "design", "plan", "spec"]
	static let stamp = "to_char(at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')"

	struct Entry {
		var project: Int
		var kind: String
		var id: String
		var attrs: String
		var body: String?
		var names: [String]
		var live = true
	}

	struct Found {
		var kind: String
		var id: String
		var score = 0.0
		var by: [String: Double] = [:]

		var key: String {
			kind + ":" + id
		}
	}

	static func json(_ value: Any) -> String {
		Base.text(value)
	}

	static func split(_ key: String) -> (kind: String, id: String) {
		let at = key.firstIndex(of: ":") ?? key.endIndex
		return (String(key[..<at]), at == key.endIndex ? "" : String(key[key.index(after: at)...]))
	}

	@discardableResult
	static func write(_ graph: GraphStore, _ entries: [Entry], add edges: [GraphEdge] = [], drop gone: [Drop] = []) -> Bool {
		guard !entries.isEmpty || !edges.isEmpty || !gone.isEmpty else { return true }
		let swept = entries.map { ["project": $0.project, "kind": $0.kind, "id": $0.id] as [String: Any] }
		let kept = entries.filter { $0.live && $0.body != nil }.map { ["project": $0.project, "kind": $0.kind, "id": $0.id, "body": $0.body ?? ""] as [String: Any] }
		let cleared = entries.filter { !$0.live }.map { ["project": $0.project, "kind": $0.kind, "id": $0.id] as [String: Any] }
		let named = entries.filter(\.live).flatMap { entry in Array(Set(entry.names.filter { !$0.isEmpty })).sorted().map { ["project": entry.project, "kind": entry.kind, "id": entry.id, "name": String($0.prefix(240))] as [String: Any] } }
		var more: [(sql: String, args: [Any?])] = []
		more.append(("INSERT INTO texts (project, kind, id, body) SELECT r.project, r.kind, r.id, r.body FROM jsonb_to_recordset($1::jsonb) AS r(project int, kind text, id text, body text) ON CONFLICT (project, kind, id) DO UPDATE SET body = excluded.body WHERE texts.body IS DISTINCT FROM excluded.body", [json(kept)]))
		more.append(("DELETE FROM texts t USING jsonb_to_recordset($1::jsonb) AS r(project int, kind text, id text) WHERE t.project = r.project AND t.kind = r.kind AND t.id = r.id", [json(cleared)]))
		more.append(("DELETE FROM names n USING jsonb_to_recordset($1::jsonb) AS s(project int, kind text, id text) WHERE n.project = s.project AND n.kind = s.kind AND n.id = s.id AND NOT EXISTS (SELECT 1 FROM jsonb_to_recordset($2::jsonb) AS k(project int, kind text, id text, name text) WHERE k.project = n.project AND k.kind = n.kind AND k.id = n.id AND k.name = n.name)", [json(swept), json(named)]))
		more.append(("INSERT INTO names (project, name, kind, id) SELECT k.project, k.name, k.kind, k.id FROM jsonb_to_recordset($1::jsonb) AS k(project int, kind text, id text, name text) ON CONFLICT DO NOTHING", [json(named)]))
		if !cleared.isEmpty, graph.vectors {
			more.append(("DELETE FROM vectors v USING jsonb_to_recordset($1::jsonb) AS r(project int, kind text, id text) WHERE v.project = r.project AND v.kind = r.kind AND v.id = r.id", [json(cleared)]))
		}
		return graph.write(drop: gone, add: edges, put: entries.map { GraphNode($0.project, $0.kind, $0.id, attrs: $0.attrs) }, with: more)
	}

	static func terms(_ question: String) -> [String] {
		Memory.terms(question, 16)
	}

	static func words(_ question: String) -> [String] {
		var seen: Set<String> = []
		return terms(question).flatMap { $0.split { !$0.isLetter && !$0.isNumber } }.map { $0.lowercased() }.filter { $0.count >= 3 && seen.insert($0).inserted }
	}

	static func names(_ graph: GraphStore, _ project: Int, _ question: String, limit: Int) -> [String: Double] {
		let given = terms(question)
		guard !given.isEmpty else { return [:] }
		var out: [String: Double] = [:]
		for row in graph.rows("""
			SELECT kind, id, sum(best) FROM (
				SELECT n.kind, n.id, t.term, max(CASE WHEN lower(n.name) = t.term THEN 1.0 WHEN lower(n.name) LIKE t.term || '%' THEN 0.8 WHEN lower(n.name) LIKE '%' || t.term || '%' THEN 0.5 ELSE similarity(lower(n.name), t.term) END) AS best
				FROM names n JOIN (SELECT jsonb_array_elements_text($2::jsonb) AS term) t ON lower(n.name) LIKE '%' || t.term || '%' OR lower(n.name) % t.term
				WHERE n.project = $1::int GROUP BY n.kind, n.id, t.term
			) x GROUP BY kind, id ORDER BY 3 DESC LIMIT $3::int
			""", [project, json(given), limit]) {
			out[row.text(0) + ":" + row.text(1)] = row.real(2)
		}
		return out
	}

	static func texts(_ graph: GraphStore, _ project: Int, _ question: String, limit: Int) -> [String: Double] {
		let given = words(question)
		guard !given.isEmpty else { return [:] }
		var out: [String: Double] = [:]
		for row in graph.rows("SELECT t.kind, t.id, ts_rank_cd(t.search, q.query) FROM texts t, to_tsquery('english', $2::text) AS q(query) WHERE t.project = $1::int AND t.search @@ q.query ORDER BY 3 DESC LIMIT $3::int", [project, given.joined(separator: " | "), limit]) {
			out[row.text(0) + ":" + row.text(1)] = row.real(2)
		}
		return out
	}

	static func literal(_ vector: [Float]) -> String {
		"[" + vector.map { String($0) }.joined(separator: ",") + "]"
	}

	static func nearest(_ graph: GraphStore, _ project: Int, _ vector: [Float], limit: Int) -> [String: Double] {
		guard graph.vectors, !vector.isEmpty else { return [:] }
		let size = vector.count
		var out: [String: Double] = [:]
		for row in graph.rows("SELECT kind, id, 1 - (embedding::vector(\(size)) <=> $2::vector(\(size))) FROM vectors WHERE project = $1::int AND model = $3::text AND vector_dims(embedding) = \(size) ORDER BY embedding::vector(\(size)) <=> $2::vector(\(size)) LIMIT $4::int", [project, literal(vector), Memory.embedModel, limit]) {
			out[row.text(0) + ":" + row.text(1)] = row.real(2)
		}
		return out
	}

	static func cosines(_ graph: GraphStore, _ kind: String, _ ids: [String], _ vector: [Float]) -> [String: Double] {
		guard graph.vectors, !vector.isEmpty, !ids.isEmpty else { return [:] }
		let size = vector.count
		var out: [String: Double] = [:]
		for from in stride(from: 0, to: ids.count, by: 500) {
			let part = Array(ids[from..<min(from + 500, ids.count)])
			for row in graph.rows("SELECT id, max(1 - (embedding::vector(\(size)) <=> $2::vector(\(size)))) FROM vectors WHERE kind = $1::text AND model = $3::text AND vector_dims(embedding) = \(size) AND id IN (SELECT jsonb_array_elements_text($4::jsonb)) GROUP BY id", [kind, literal(vector), Memory.embedModel, json(part)]) {
				out[row.text(0)] = row.real(1)
			}
		}
		return out
	}

	static func spread(_ graph: GraphStore, _ project: Int, _ start: [String: Double]) -> [String: Double] {
		let total = start.values.reduce(0, +)
		guard total > 0 else { return [:] }
		var members = Set(start.keys)
		var pairs: Set<[String]> = []
		var frontier = Array(members)
		for _ in 0..<2 {
			guard !frontier.isEmpty, members.count < reach else { break }
			let asked = frontier.map { key -> [String: String] in
				let one = split(key)
				return ["kind": one.kind, "id": one.id]
			}
			var next: Set<String> = []
			for row in graph.rows("SELECT e.source_kind, e.source, e.target_kind, e.target FROM edges e WHERE e.project = $1::int AND e.rel NOT IN (SELECT jsonb_array_elements_text($3::jsonb)) AND ((e.source_kind, e.source) IN (SELECT f.kind, f.id FROM jsonb_to_recordset($2::jsonb) AS f(kind text, id text)) OR (e.target_kind, e.target) IN (SELECT f.kind, f.id FROM jsonb_to_recordset($2::jsonb) AS f(kind text, id text))) LIMIT 20000", [project, json(asked), json(spine)]) {
				let from = row.text(0) + ":" + row.text(1)
				let to = row.text(2) + ":" + row.text(3)
				guard from != to else { continue }
				pairs.insert([from, to].sorted())
				for key in [from, to] where members.insert(key).inserted {
					next.insert(key)
				}
			}
			frontier = Array(next)
		}
		var around: [String: [String]] = [:]
		for pair in pairs {
			around[pair[0], default: []].append(pair[1])
			around[pair[1], default: []].append(pair[0])
		}
		let first = start.mapValues { $0 / total }
		var rank = first
		for _ in 0..<30 {
			var next = first.mapValues { $0 * teleport }
			for (key, value) in rank {
				let nearby = around[key] ?? []
				if nearby.isEmpty {
					next[key, default: 0] += (1 - teleport) * value
					continue
				}
				let share = (1 - teleport) * value / Double(nearby.count)
				for other in nearby {
					next[other, default: 0] += share
				}
			}
			rank = next
		}
		return rank
	}

	static func normal(_ scores: [String: Double]) -> [String: Double] {
		guard let top = scores.values.max(), top > 0 else { return [:] }
		return scores.filter { $0.value > 0 }.mapValues { $0 / top }
	}

	static func ask(_ graph: GraphStore, _ project: Int, _ question: String, kinds: [String] = [], top: Int = 8, seeds: [String] = [], meaning: [Float]? = nil) -> [Found] {
		let width = max(top * 4, 40)
		var found: [String: Found] = [:]
		func take(_ name: String, _ scores: [String: Double]) {
			for (key, value) in scores {
				let one = split(key)
				found[key, default: Found(kind: one.kind, id: one.id)].by[name] = value
			}
		}
		take("names", normal(names(graph, project, question, limit: width)))
		take("text", normal(texts(graph, project, question, limit: width)))
		if let meaning {
			take("meaning", normal(nearest(graph, project, meaning, limit: width).mapValues { max(0, ($0 - Memory.affinity) / (1 - Memory.affinity)) }))
		}
		for key in Array(found.keys) {
			let sum = found[key]?.by.values.reduce(0, +) ?? 0
			found[key]?.score = sum
		}
		var start: [String: Double] = [:]
		for hit in found.values.sorted(by: { $0.score != $1.score ? $0.score > $1.score : $0.key < $1.key }).prefix(seeded) {
			start[hit.key] = hit.score
		}
		let held = Set(seeds)
		for key in held {
			start[key, default: 0] += 1
		}
		let ranked = normal(spread(graph, project, start))
		let neighbours = ranked.filter { $0.value >= 0.3 && found[$0.key] == nil && !held.contains($0.key) }.keys.map { key -> [String: String] in
			let one = split(key)
			return ["kind": one.kind, "id": one.id]
		}
		if !neighbours.isEmpty {
			for row in graph.rows("SELECT n.kind, n.id FROM nodes n WHERE n.project = $1::int AND (n.kind, n.id) IN (SELECT f.kind, f.id FROM jsonb_to_recordset($2::jsonb) AS f(kind text, id text)) AND coalesce(n.attrs ->> 'status', 'active') = 'active' AND n.attrs ->> 'gone' IS NULL", [project, json(neighbours)]) {
				found[row.text(0) + ":" + row.text(1)] = Found(kind: row.text(0), id: row.text(1))
			}
		}
		for key in found.keys {
			let near = (ranked[key] ?? 0) * pull
			found[key]?.score += near
			if near > 0.005 { found[key]?.by["near"] = near }
		}
		let wanted = Set(kinds)
		return Array(found.values.filter { wanted.isEmpty ? !hidden.contains($0.kind) : wanted.contains($0.kind) }.filter { $0.score > 0 }.sorted { $0.score != $1.score ? $0.score > $1.score : $0.key < $1.key }.prefix(top))
	}

	static func place(_ store: Store, _ project: Int, _ hit: Found) -> (path: String, line: Int)? {
		switch hit.kind {
		case "file":
			return (hit.id, 0)
		case "symbol":
			let parts = hit.id.components(separatedBy: "#")
			guard parts.count == 2 else { return nil }
			let line = store.rows("SELECT s.line FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND f.path = ? AND s.name = ? ORDER BY s.line LIMIT 1", [project, parts[0], parts[1]]).first?.int(0) ?? 0
			return (parts[0], line)
		default:
			return nil
		}
	}

	static func why(_ hit: Found) -> String {
		hit.by.sorted { $0.key < $1.key }.map { "\($0.key) \(Memory.number(($0.value * 100).rounded() / 100))" }.joined(separator: ", ")
	}

	static func edges(_ graph: GraphStore, _ project: Int, _ hit: Found) -> [(rel: String, kind: String, id: String)] {
		var seen: Set<String> = []
		return graph.neighbours(project, hit.kind, hit.id, both: true).filter { !spine.contains($0.rel) && !hidden.contains($0.kind) && seen.insert($0.rel + $0.kind + $0.id).inserted }.prefix(3).map { ($0.rel, $0.kind, $0.id) }
	}

	static func source(_ graph: GraphStore, _ project: Int, _ path: String) -> [String]? {
		graph.rows("SELECT b.content FROM file_revisions f JOIN blobs b ON b.hash = f.hash WHERE f.project = $1::int AND f.path = $2::text ORDER BY f.at DESC, f.seq DESC LIMIT 1", [project, path]).first.map { String(decoding: $0.data(0), as: UTF8.self).components(separatedBy: "\n") }
	}

	static func described(_ lines: [String]?, _ line: Int, _ end: Int) -> String {
		guard let lines, line >= 1, line <= lines.count else { return "" }
		let head = line - 1
		let before = head > 0 ? lines[head - 1].trimmingCharacters(in: .whitespaces) : ""
		let doc = ["//", "#", "*", "--", "\"\"\"", "/*"].contains { before.hasPrefix($0) } ? before : ""
		return String((doc + "\n" + lines[head..<min(head + 12, lines.count, max(end, line))].joined(separator: "\n")).prefix(1200))
	}

	@discardableResult
	static func index(_ store: Store, _ graph: GraphStore, _ project: Int, limit: Int = 300) -> Int {
		let known = Dictionary(graph.rows("SELECT id, attrs ->> 'hash' FROM nodes WHERE project = $1::int AND kind = 'file' AND attrs ->> 'hash' IS NOT NULL", [project]).map { ($0.text(0), $0.text(1)) }, uniquingKeysWith: { first, _ in first })
		let stale = store.rows("SELECT id, path, hash, language FROM files WHERE project_id = ?", [project]).filter { known[$0.text(1)] != $0.text(2) }
		let progress = stale.isEmpty ? nil : Progress.root(project).map { Progress($0, "mapping", total: min(stale.count, limit)) }
		defer { progress?.end() }
		let marks = { (count: Int) in Array(repeating: "?", count: count).joined(separator: ", ") }
		for from in stride(from: 0, to: min(stale.count, limit), by: 100) {
			let part = Array(stale[from..<min(from + 100, min(stale.count, limit))])
			let ids = part.map { $0.int(0) as Any? }
			var entries = part.map { Entry(project: project, kind: "file", id: $0.text(1), attrs: json(["hash": $0.text(2), "language": $0.text(3)]), body: nil, names: [$0.text(1), ($0.text(1) as NSString).lastPathComponent]) }
			var current: [String: [String]] = [:]
			var made: Set<String> = []
			var sources: [String: [String]] = [:]
			for symbol in store.rows("SELECT f.path, s.kind, s.name, s.container, s.line, s.end_line, s.signature FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.id IN (\(marks(ids.count))) AND s.kind IN (\(Index.named)) ORDER BY f.path, s.line", ids) {
				let path = symbol.text(0)
				let id = path + "#" + symbol.text(2)
				guard made.insert(id).inserted else { continue }
				current[path, default: []].append(id)
				if sources[path] == nil { progress?.step(path); sources[path] = source(graph, project, path) ?? [] }
				let container = symbol.has(3) ? symbol.text(3) : ""
				let body = symbol.text(1) + " " + (container.isEmpty ? "" : container + ".") + symbol.text(2) + "\n" + symbol.text(6) + "\n" + described(sources[path], symbol.int(4), symbol.int(5))
				entries.append(Entry(project: project, kind: "symbol", id: id, attrs: json(["kind": symbol.text(1), "container": container, "signature": symbol.text(6), "digest": Memory.digest(body)]), body: body, names: [symbol.text(2)] + (container.isEmpty ? [] : [container + "." + symbol.text(2)])))
			}
			let paths = part.map { $0.text(1) }
			for old in graph.rows("SELECT id FROM nodes WHERE project = $1::int AND kind = 'symbol' AND split_part(id, '#', 1) IN (SELECT jsonb_array_elements_text($2::jsonb)) AND attrs ->> 'gone' IS NULL", [project, json(paths)]) where !made.contains(old.text(0)) {
				entries.append(Entry(project: project, kind: "symbol", id: old.text(0), attrs: json(["gone": true]), body: nil, names: [], live: false))
			}
			var edges: [GraphEdge] = []
			for link in store.rows("SELECT ff.path, tf.path, l.imports FROM file_links l JOIN files ff ON ff.id = l.from_id JOIN files tf ON tf.id = l.to_id WHERE l.project_id = ? AND l.from_id IN (\(marks(ids.count)))", [project as Any?] + ids) {
				edges.append(GraphEdge(project, "file", link.text(0), link.int(2) > 0 ? "imports" : "references", "file", link.text(1), path: link.text(1)))
			}
			for call in store.rows("SELECT cf.path, c.name, tf.path, t.name FROM refs r JOIN symbols c ON c.id = r.caller_id JOIN files cf ON cf.id = c.file_id JOIN symbols t ON t.id = r.symbol_id JOIN files tf ON tf.id = t.file_id WHERE cf.id IN (\(marks(ids.count))) AND c.kind IN (\(Index.named)) AND t.kind IN (\(Index.named)) AND c.id != t.id GROUP BY cf.path, c.name, tf.path, t.name", ids) {
				edges.append(GraphEdge(project, "symbol", call.text(0) + "#" + call.text(1), "references", "symbol", call.text(3), path: call.text(2)))
			}
			write(graph, entries, add: edges, drop: [Drop(project, sourceKind: "file", sources: paths, rels: ["imports", "references"]), Drop(project, sourceKind: "symbol", sources: current.values.flatMap { $0 } + entries.filter { !$0.live }.map(\.id), rels: ["references"])])
		}
		var more: [Entry] = []
		for task in store.rows("SELECT id, title, description, words FROM tasks WHERE project_id = ?", [project]) {
			let body = [task.text(1), task.text(2), task.text(3)].filter { !$0.isEmpty }.joined(separator: "\n")
			more.append(Entry(project: project, kind: "task", id: String(task.int(0)), attrs: json(["title": task.text(1), "digest": Memory.digest(body)]), body: body, names: [task.text(1), "#" + String(task.int(0))]))
		}
		for concept in store.rows("SELECT id, name, spec FROM design_concepts WHERE project_id = ?", [project]) {
			let body = concept.text(1) + "\n" + concept.text(2)
			more.append(Entry(project: project, kind: "concept", id: String(concept.int(0)), attrs: json(["name": concept.text(1), "digest": Memory.digest(body)]), body: body, names: [concept.text(1)]))
		}
		for image in store.rows("SELECT i.id, i.name, i.note, coalesce((SELECT string_agg(p.text, chr(10)) FROM design_pins p WHERE p.image_id = i.id), '') FROM design_images i JOIN design_boards b ON b.id = i.board_id WHERE b.project_id = ?", [project]) {
			let body = [image.text(2), image.text(3)].filter { !$0.isEmpty }.joined(separator: "\n")
			guard !body.isEmpty else { continue }
			more.append(Entry(project: project, kind: "image", id: String(image.int(0)), attrs: json(["name": image.text(1), "digest": Memory.digest(body)]), body: body, names: [image.text(1)]))
		}
		for from in stride(from: 0, to: more.count, by: 200) {
			write(graph, Array(more[from..<min(from + 200, more.count)]))
		}
		graph.exec("INSERT INTO names (project, name, kind, id) SELECT n.project, n.kind || ' ' || n.id, n.kind, n.id FROM nodes n WHERE n.project = $1::int AND n.kind IN ('architecture', 'design', 'plan', 'spec') AND n.attrs ->> 'text' IS NOT NULL UNION SELECT n.project, left(trim(both '# ' from split_part(n.attrs ->> 'text', E'\\n', 1)), 120), n.kind, n.id FROM nodes n WHERE n.project = $1::int AND n.kind IN ('architecture', 'design', 'plan', 'spec') AND trim(both '# ' from split_part(n.attrs ->> 'text', E'\\n', 1)) <> '' ON CONFLICT DO NOTHING", [project])
		vectorize(graph, kinds: wanted().filter { $0 != "record" }, project: project)
		return max(stale.count - limit, 0)
	}

	struct Embedded {
		var made = 0
		var held = 0
		var failed = 0
	}

	static func wanted() -> [String] {
		Tools.flag("vectors") ? switches.filter { Tools.flag($0.key) }.flatMap(\.kinds) : []
	}

	@discardableResult
	static func vectorize(_ graph: GraphStore, kinds: [String], project: Int? = nil, patient: Bool = false, say: (String) -> Void = { _ in }) -> Embedded {
		var done = Embedded()
		guard graph.vectors, !kinds.isEmpty else { return done }
		let model = Memory.embedModel
		let deadline = Date().addingTimeInterval(patient ? 3600 : 3)
		let have = "FROM nodes n JOIN texts t ON t.project = n.project AND t.kind = n.kind AND t.id = n.id LEFT JOIN vectors v ON v.project = n.project AND v.kind = n.kind AND v.id = n.id AND v.model = $2::text WHERE n.kind IN (SELECT jsonb_array_elements_text($1::jsonb)) AND ($3::int IS NULL OR n.project = $3::int) AND t.body <> ''"
		let todo = have + " AND (v.id IS NULL OR v.at < n.at OR EXISTS (SELECT 1 FROM edges e WHERE e.project = n.project AND e.source_kind = n.kind AND e.source = n.id AND e.rel = 'pending embedding'))"
		let args: [Any?] = [json(kinds), model, project]
		let total = graph.rows("SELECT count(*) " + todo, args).first?.int(0) ?? 0
		done.held = (graph.rows("SELECT count(*) " + have, args).first?.int(0) ?? 0) - total
		let feed = total == 0 ? nil : project.flatMap(Progress.root).map { Progress($0, "vectors", total: total) }
		defer { feed?.end() }
		var progress = 0
		var indexed = false
		while true {
			let batch = graph.rows("SELECT n.project, n.kind, n.id, left(t.body, 4000) " + todo + " ORDER BY n.project, n.kind, n.id LIMIT 32", args)
			guard !batch.isEmpty else { break }
			guard let made = Memory.embed(batch.map { $0.text(3) }, "search_document: ", deadline.timeIntervalSinceNow) else {
				done.failed += total - progress
				graph.write(add: batch.map { GraphEdge($0.int(0), $0.text(1), $0.text(2), "pending embedding", "model", model) })
				say("vectors: \(model) did not answer at \(Memory.embedURL), \(total - progress) left pending")
				break
			}
			let rows = zip(batch, made).map { ["project": $0.int(0), "kind": $0.text(1), "id": $0.text(2), "embedding": literal($1)] as [String: Any] }
			let gone = Dictionary(grouping: batch, by: { $0.int(0) }).flatMap { project, rows in Dictionary(grouping: rows, by: { $0.text(1) }).map { Drop(project, sourceKind: $0.key, sources: $0.value.map { $0.text(2) }, rels: ["pending embedding"]) } }
			guard graph.write(drop: gone, with: [("INSERT INTO vectors (project, kind, id, model, embedding) SELECT r.project, r.kind, r.id, $2::text, r.embedding::vector FROM jsonb_to_recordset($1::jsonb) AS r(project int, kind text, id text, embedding text) ON CONFLICT (project, kind, id, model) DO UPDATE SET embedding = excluded.embedding, at = now()", [json(rows), model])]) else {
				done.failed += total - progress
				say("vectors: the graph store did not take the batch: " + graph.error)
				break
			}
			let size = made[0].count
			if size <= 2000, !indexed {
				indexed = true
				graph.exec("CREATE INDEX IF NOT EXISTS vectors_hnsw_\(size) ON vectors USING hnsw ((embedding::vector(\(size))) vector_cosine_ops) WHERE vector_dims(embedding) = \(size)")
			}
			progress += batch.count
			feed?.step(batch.last.map { $0.text(1) + " " + $0.text(2) } ?? "", by: batch.count)
			done.made += batch.count
			say("embedded \(progress) of \(total)")
		}
		return done
	}

	static func kinds(_ named: [String: String]) -> [String] {
		(named["kind"] ?? "").split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
	}

	static func shown(_ store: Store, _ project: Int, _ hit: Found) -> String {
		guard hit.kind == "record", let row = store.rows("SELECT project_id, n FROM memory_records WHERE id = ?", [Int(hit.id) ?? 0]).first else { return hit.id }
		return (row.has(0) ? "p" : "g") + row.text(1)
	}

	static func run(_ args: [String]) -> Int32 {
		let (named, rest) = Memory.options(args)
		let question = rest.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
		guard !question.isEmpty else { return Base.fail(usage, 2) }
		let dir = FileManager.default.currentDirectoryPath
		guard let top = Memory.root(dir), let store = Index.open(), let project = Index.project(store, top) else { return Base.fail("ask: no index for \(dir), run slybar index", 1) }
		guard let graph = Index.graph() else { return Base.fail("ask: the graph store of \(Index.database) is not kept, SLYCBAR_PG names its folder", 1) }
		Memory.imported(store, graph)
		index(store, graph, project)
		let vector = graph.vectors ? Memory.embed([String(question.prefix(2000))], "search_query: ", 3)?.first : nil
		let found = ask(graph, project, question, kinds: kinds(named), top: Int(named["top"] ?? "") ?? 8, meaning: vector)
		for hit in found {
			let at = place(store, project, hit)
			let reason = why(hit)
			let near = edges(graph, project, hit)
			let label = shown(store, project, hit)
			if named["json"] != nil {
				var item: Json = ["kind": hit.kind, "id": hit.id, "score": (hit.score * 1000).rounded() / 1000, "why": reason, "edges": near.map { ["rel": $0.rel, "kind": $0.kind, "id": $0.id] }]
				if let at {
					item["path"] = at.path
					if at.line > 0 { item["line"] = at.line }
				}
				if hit.kind == "record" { item["ref"] = label }
				Base.say(Base.text(item))
				continue
			}
			var line = "[\(Memory.number((hit.score * 100).rounded() / 100))] \(hit.kind) \(label)"
			if let at { line += "  " + at.path + (at.line > 0 ? ":\(at.line)" : "") }
			Base.say(line + "  " + reason)
			for edge in near {
				Base.say("  \(edge.rel) \(edge.kind) \(edge.id)")
			}
		}
		if found.isEmpty, named["json"] == nil { Base.say("ask: no match in the graph of \(Memory.tag(top))") }
		return 0
	}
}

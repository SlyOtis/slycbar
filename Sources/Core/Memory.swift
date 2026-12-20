import Accelerate
import CryptoKit
import Foundation
import Kit
import Store

public enum Memory {
	static let usage = "usage: slyed memory search [<terms|/regexp/>] [--file path] [--symbol name] [--c domain] [--top 8] [--depth 1|2] [--min 0] [--strong] [--json] [--store repo|global|--all]|link [--all]|show <ref|n|fragment>|list [n] [--c domain]|domains|brief|stores [--json]|sessions [--json] [--all]|store --q <question> --a <answer> [--c domain] [--graph kind] [--decision kind] [--k tag,tag] [--sem syn,syn] [--session id]|store --term <word> --a <meaning> [--k tag,tag] [--sem syn,syn]|update <ref> [--q text] [--a text] [--c domain] [--graph kind] [--decision kind] [--k tag,tag] [--sem syn,syn]|glossary [<terms>] [--json]|private [on|off]|verify [<rule> --what text --check command --covers path,path [--model name]]|drop <ref>... [--why text]|judge [transcript|session] [session]|judge --drafts [--store repo|--all]|review [store]|classify [store]|harvest [--grep regexp] <transcript|dir>...|vectorize|restore [<repo root>...] [--dry]|open [store]|candidates [--status waiting|auto|accepted|rejected|superseded] [--all] [--json]|challenged [--json]|accept <d<id>> [--q text] [--a text] [--c domain] [--graph kind] [--decision kind] [--k tag,tag]|edit <d<id>> [--q text] [--a text] [--c domain] [--graph kind] [--decision kind] [--k tag,tag]|reject <d<id>> [--why text]|supersede <d<id>> <ref>|auto [on|off]; show, list, domains, sessions, store, update and drop take --store <repo root|global>"
	static let domains = ["access", "api", "database", "ui", "workflow", "code", "naming", "git", "deploy", "testing", "tooling", "infra", "docs", "product", "glossary"]
	static let graphs = ["knowledge", "decision", "architecture", "design"]
	static let decisions = ["product", "design", "code", "architecture"]
	static var state: String { Base.env["MEMORY_STATE"] ?? Tools.text("memory.state") }
	static var owner: String { Base.env["MEMORY_OWNER"] ?? Tools.text("memory.owner") }
	static var model: String { Base.env["MEMORY_JUDGE_MODEL"] ?? Tools.text("model.judge") }
	static var embedModel: String { Base.env["MEMORY_EMBED_MODEL"] ?? Tools.text("vectors.model") }
	static var embedURL: String { Base.env["MEMORY_EMBED_URL"] ?? Tools.text("vectors.address") + "/api/embed" }
	static let affinity = 0.6
	static let seeds = 5
	static let keep = 8 + seeds
	static var jobs: Int { Swift.max(1, Int(Base.env["MEMORY_JOBS"] ?? "") ?? Int(Tools.number("memory.jobs"))) }
	static var batch: Int { Swift.max(1, Int(Base.env["MEMORY_BATCH"] ?? "") ?? Int(Tools.number("memory.batch"))) }
	static var roots: [String] { (Base.env["MEMORY_ROOTS"] ?? Tools.text("memory.roots")).split(separator: ":").map(String.init) }
	static let stop: Set<String> = Set("the and for are but not you all any can had her was one our out day get has him his how man new now old see two way who did its let put say she too use that this with from they have been were what when which their would there about into than then them these those only other after first never every does done also because before being both each more most must over same some such very will your rather through while where whether already against between without should could comes needs holds reads takes gives means still just like want here make know think look need okay yeah sure please thanks".split(separator: " ").map(String.init))

	struct Bank {
		let project: Int?

		init(_ project: Int?) {
			self.project = project
		}

		var mark: String {
			project == nil ? "g" : "p"
		}
	}

	struct Row {
		var id: Int
		var project: Int?
		var n: String
		var t: String
		var p: String?
		var c: String?
		var k: [String]
		var q: String
		var a: String
		var s: String?
		var graph: String
		var decision: String
		var replaced: Int?

		static let columns = "id, project_id, n, t, p, c, k, q, a, s, graph, decision, replaced_by"

		init(_ cells: [Any?]) {
			id = cells.int(0)
			project = cells.has(1) ? cells.int(1) : nil
			n = cells.text(2)
			t = cells.text(3)
			p = cells.text(4).isEmpty ? nil : cells.text(4)
			c = cells.text(5).isEmpty ? nil : cells.text(5)
			k = cells.text(6).split(separator: ",").map(String.init)
			q = cells.text(7)
			a = cells.text(8)
			s = cells.text(9).isEmpty ? nil : cells.text(9)
			graph = cells.text(10)
			decision = cells.text(11)
			replaced = cells.has(12) ? cells.int(12) : nil
		}

		var ref: String {
			(project == nil ? "g" : "p") + n
		}

		var passage: String {
			q + "\n" + a
		}

		var text: String {
			var out = "{\"n\":" + Memory.enc(n) + ",\"t\":" + Memory.enc(t) + ",\"p\":" + Memory.enc(p) + ",\"c\":" + Memory.enc(c) + ",\"k\":[" + k.map { Memory.enc($0) }.joined(separator: ",") + "],\"q\":" + Memory.enc(q) + ",\"a\":" + Memory.enc(a)
			if let s {
				out += ",\"s\":" + Memory.enc(s)
			}
			return out + ",\"graph\":" + Memory.enc(graph) + ",\"decision\":" + Memory.enc(decision) + "}"
		}
	}

	struct Hit {
		let row: Row
		let score: Double
		let via: String?

		var ref: String {
			row.ref
		}
	}

	struct Said {
		let type: String
		let uuid: String
		let cwd: String
		let text: String
		let genuine: Bool
	}

	static func enc(_ value: String?) -> String {
		guard let value, let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes]) else { return "null" }
		return String(decoding: data, as: UTF8.self)
	}

	static func hash(_ q: String, _ a: String) -> String {
		sha(q + "\n" + a, 8)
	}

	static func sha(_ text: String, _ length: Int) -> String {
		String(Insecure.SHA1.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined().prefix(length))
	}

	static func now() -> String {
		ISO8601DateFormatter().string(from: Date())
	}

	static func exists(_ path: String) -> Bool {
		FileManager.default.fileExists(atPath: path)
	}

	static func dirname(_ path: String) -> String {
		(path as NSString).deletingLastPathComponent
	}

	static func absolute(_ path: String) -> String {
		path.hasPrefix("/") ? path : path.hasPrefix("~/") ? Base.home + path.dropFirst(1) : FileManager.default.currentDirectoryPath + "/" + path
	}

	static func tag(_ path: String) -> String {
		path.hasPrefix(Base.home + "/") ? "~" + path.dropFirst(Base.home.count) : path
	}

	static func matches(_ text: String, _ pattern: String) -> Bool {
		text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
	}

	static func root(_ dir: String) -> String? {
		let found = Base.run("/usr/bin/git", ["-C", dir, "rev-parse", "--show-toplevel"])
		let top = found.out.trimmingCharacters(in: .whitespacesAndNewlines)
		return found.code == 0 && !top.isEmpty ? top : nil
	}

	static func repo(_ place: String) -> String {
		place == "global" ? place : tag(place)
	}

	static func place(_ store: Store, _ project: Int?) -> String {
		project.flatMap { store.rows("SELECT root FROM projects WHERE id = ?", [$0]).first?.text(0) } ?? "global"
	}

	static func rows(_ store: Store, _ bank: Bank, replaced: Bool = false) -> [Row] {
		store.rows("SELECT \(Row.columns) FROM memory_records WHERE project_id IS NOT DISTINCT FROM ?" + (replaced ? "" : " AND replaced_by IS NULL") + " ORDER BY t, id", [bank.project]).map { Row($0) }
	}

	static func fetch(_ store: Store, _ ids: [Int]) -> [Int: Row] {
		var out: [Int: Row] = [:]
		for from in stride(from: 0, to: ids.count, by: 500) {
			let part = Array(ids[from..<Swift.min(from + 500, ids.count)])
			for cells in store.rows("SELECT \(Row.columns) FROM memory_records WHERE id IN (\(Array(repeating: "?", count: part.count).joined(separator: ", ")))", part) {
				let row = Row(cells)
				out[row.id] = row
			}
		}
		return out
	}

	static func locate(_ store: Store, _ ref: String, _ banks: [Bank]) -> Row? {
		for bank in banks {
			if let found = store.rows("SELECT \(Row.columns) FROM memory_records WHERE project_id IS NOT DISTINCT FROM ?1 AND (n = ?2 OR ?2 = ?3 || n)", [bank.project, ref, bank.mark]).first {
				return Row(found)
			}
		}
		return nil
	}

	static func touch(_ store: Store, _ project: Int?) {
		store.exec("DELETE FROM packs WHERE kind = 'brief' AND (CAST(?1 AS bigint) IS NULL OR project_id = ?1)", [project])
	}

	static func target(_ named: [String: String], _ dir: String) -> String? {
		guard let given = named["store"], !given.isEmpty else { return root(dir) }
		guard given != "global" else { return given }
		let path = absolute(given)
		return root(path) ?? path
	}

	static func bank(_ store: Store, _ target: String, create: Bool) -> Bank? {
		target == "global" ? Bank(nil) : Index.project(store, target, create: create).map { Bank($0) }
	}

	static func everywhere(_ store: Store) -> [Bank] {
		[Bank(nil)] + store.rows("SELECT DISTINCT project_id FROM memory_records WHERE project_id IS NOT NULL ORDER BY project_id").map { Bank($0.int(0)) }
	}

	static func scope(_ store: Store, _ named: [String: String], _ dir: String) -> [Bank] {
		if let given = named["store"], !given.isEmpty {
			guard let found = target(named, dir), let one = bank(store, found, create: false) else { return [] }
			return [one]
		}
		if named["all"] != nil {
			return everywhere(store)
		}
		var found: [Bank] = []
		if let top = root(dir), let project = Index.project(store, top) {
			found.append(Bank(project))
		}
		found.append(Bank(nil))
		return found
	}

	static func options(_ args: [String]) -> (named: [String: String], rest: [String]) {
		var named: [String: String] = [:]
		var rest: [String] = []
		var at = 0
		while at < args.count {
			let word = args[at]
			if word.hasPrefix("--"), word.count > 2 {
				let key = String(word.dropFirst(2))
				if ["json", "all", "strong", "choose", "drop", "build", "sync", "dry", "drafts"].contains(key) {
					named[key] = "true"
					at += 1
					continue
				}
				named[key] = at + 1 < args.count ? args[at + 1] : ""
				at += 2
				continue
			}
			rest.append(word)
			at += 1
		}
		return (named, rest)
	}

	static func tags(_ given: Any?, _ limit: Int = 8) -> [String] {
		let list = (given as? [String]) ?? (given as? String)?.split(separator: ",").map(String.init) ?? []
		return Array(Set(list.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty })).sorted().prefix(limit).map { $0 }
	}

	static func seeded(_ keys: [String], _ sem: Any?, _ question: String) -> [String] {
		let asked = Set(question.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
		return Array((keys + tags(sem, keep).filter { !keys.contains($0) && !asked.contains($0) }.prefix(seeds)).prefix(keep))
	}

	static func reindex(_ store: Store, _ row: Row) {
		store.exec("DELETE FROM search WHERE kind = 'record' AND ref = ?", [String(row.id)])
		store.exec("INSERT INTO search (kind, ref, title, body) VALUES ('record', ?, ?, ?)", [String(row.id), row.q, row.a + "\n" + row.k.joined(separator: " ")])
	}

	static func digest(_ text: String) -> String {
		SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
	}

	static func embed(_ texts: [String], _ prefix: String, _ limit: Double) -> [[Float]]? {
		guard limit > 0, !texts.isEmpty, Tools.flag("vectors"), let endpoint = URL(string: embedURL), let body = try? JSONSerialization.data(withJSONObject: ["model": embedModel, "input": texts.map { prefix + $0 }] as [String: Any]) else { return nil }
		var request = URLRequest(url: endpoint, timeoutInterval: limit)
		request.httpMethod = "POST"
		request.setValue("application/json", forHTTPHeaderField: "Content-Type")
		request.httpBody = body
		let done = DispatchSemaphore(value: 0)
		var answer: Data?
		let task = URLSession.shared.dataTask(with: request) { data, response, _ in
			if (response as? HTTPURLResponse)?.statusCode == 200 {
				answer = data
			}
			done.signal()
		}
		task.resume()
		guard done.wait(timeout: .now() + limit) == .success else {
			task.cancel()
			return nil
		}
		guard let answer, let found = (try? JSONSerialization.jsonObject(with: answer)) as? Json, let all = found["embeddings"] as? [[Double]], all.count == texts.count, all.allSatisfy({ !$0.isEmpty }) else { return nil }
		return all.map { $0.map { Float($0) } }
	}

	static func vectorize(_ store: Store, _ bank: Bank, patient: Bool = false, _ step: (Int) -> Void = { _ in }) {
		guard Tools.flag("vectors"), Tools.flag("vectors.memory") else { return }
		if let graph = Index.graph(), graph.vectors {
			step(Retrieve.vectorize(graph, kinds: ["record"], project: bank.project, patient: patient).made)
			return
		}
		let deadline = Date().addingTimeInterval(patient ? 3600 : 3)
		let model = embedModel
		let held = Set(store.rows("SELECT hash FROM vectors WHERE model = ?", [model]).map { $0.text(0) })
		var seen: Set<String> = []
		var todo: [(key: String, text: String)] = []
		for row in rows(store, bank) {
			let key = digest(row.passage)
			if !held.contains(key), seen.insert(key).inserted {
				todo.append((key, row.passage))
			}
		}
		for from in stride(from: 0, to: todo.count, by: 64) {
			let part = Array(todo[from..<Swift.min(from + 64, todo.count)])
			guard let made = embed(part.map(\.text), "search_document: ", deadline.timeIntervalSinceNow) else { return }
			var all: [[Any?]] = []
			for (item, vector) in zip(part, made) {
				all.append([item.key, model, vector.count, vector.withUnsafeBufferPointer { Data(buffer: $0) }, now()])
			}
			store.many("INSERT INTO vectors (hash, model, size, vector, at) VALUES (?, ?, ?, ?, ?) ON CONFLICT (hash) DO UPDATE SET model = excluded.model, size = excluded.size, vector = excluded.vector, at = excluded.at", all)
			step(part.count)
		}
	}

	static func revectorize() -> Int32 {
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		if let graph = Index.graph(), graph.vectors {
			let kinds = Retrieve.wanted()
			guard !kinds.isEmpty else { return Base.fail("memory: vectors are switched off in the settings") }
			guard embed(["ready"], "search_document: ", 30) != nil else { return Base.fail("memory: \(embedModel) did not answer at \(embedURL)") }
			imported(store, graph)
			for project in store.rows("SELECT id FROM projects ORDER BY id").map({ $0.int(0) }) {
				Retrieve.index(store, graph, project, limit: Int.max)
			}
			let done = Retrieve.vectorize(graph, kinds: kinds, patient: true, say: Base.say)
			Base.say("vectors: \(done.made) embedded, \(done.held) already current, \(done.failed) failed, kinds \(kinds.joined(separator: ", "))")
			return done.failed == 0 ? 0 : 1
		}
		guard Tools.flag("vectors"), Tools.flag("vectors.memory") else { return Base.fail("memory: vectors are switched off in the settings") }
		guard embed(["ready"], "search_document: ", 30) != nil else { return Base.fail("memory: \(embedModel) did not answer at \(embedURL)") }
		let banks = everywhere(store)
		let total = Set(banks.flatMap { rows(store, $0).map { digest($0.passage) } }).count
		store.exec("DELETE FROM vectors WHERE model = ?", [embedModel])
		var done = 0
		Base.say("embedded 0 of \(total)")
		for bank in banks {
			vectorize(store, bank, patient: true) { made in
				done += made
				Base.say("embedded \(done) of \(total)")
			}
		}
		guard done == total else { return Base.fail("memory: embedded \(done) of \(total), \(embedModel) stopped answering") }
		return 0
	}

	static func imported(_ store: Store, _ graph: GraphStore) {
		guard graph.rows("SELECT 1 FROM imports WHERE name = 'records'").isEmpty else { return }
		var count = 0
		for bank in everywhere(store) {
			let all = rows(store, bank, replaced: true)
			mirror(store, graph, all)
			count += all.count
		}
		graph.exec("INSERT INTO imports (name, rows) VALUES ('records', $1::int) ON CONFLICT (name) DO UPDATE SET rows = excluded.rows, at = now()", [count])
	}

	static func mirror(_ store: Store, _ rows: [Row], gone: Bool = false, at linked: Int? = nil, turns: [Int: (uuid: String, transcript: String)] = [:]) {
		guard !rows.isEmpty, let graph = Index.graph() else { return }
		mirror(store, graph, rows, gone: gone, at: linked, turns: turns)
	}

	static func mirror(_ store: Store, _ graph: GraphStore, _ rows: [Row], gone: Bool = false, at linked: Int? = nil, turns: [Int: (uuid: String, transcript: String)] = [:]) {
		guard !rows.isEmpty else { return }
		let everyone = Set(graph.rows("SELECT DISTINCT project FROM nodes WHERE kind = 'record'").map { $0.int(0) }).union(linked.map { [$0] } ?? [])
		var entries: [Retrieve.Entry] = []
		var edges: [GraphEdge] = []
		var started: Set<Int> = []
		for row in rows {
			let status = gone ? "dropped" : row.replaced == nil ? "active" : "replaced"
			let projects = row.project.map { [$0] } ?? everyone.sorted()
			let candidate = store.rows("SELECT turn, transcript FROM memory_candidates WHERE ref = ? AND turn != '' ORDER BY id DESC LIMIT 1", [row.ref]).first
			let turn = turns[row.id] ?? candidate.map { (uuid: $0.text(0), transcript: $0.text(1)) }
			let attrs = Base.text(["question": row.q, "answer": row.a, "domain": row.c ?? "", "tags": row.k, "status": status, "ref": row.ref, "graph": row.graph, "decision": row.decision, "at": row.t] as Json)
			let body = row.q + "\n" + row.a + (row.k.isEmpty ? "" : "\n" + row.k.joined(separator: " "))
			for project in projects {
				entries.append(Retrieve.Entry(project: project, kind: "record", id: String(row.id), attrs: attrs, body: body, names: [row.ref, row.q], live: status == "active"))
				if started.insert(project).inserted { baseline(store, graph, project) }
				guard !gone else { continue }
				let id = String(row.id)
				if let session = row.s, !session.isEmpty {
					edges.append(GraphEdge(project, "record", id, "from", "session", session))
				}
				if let turn, !turn.uuid.isEmpty {
					edges.append(GraphEdge(project, "record", id, "from", "turn", turn.uuid))
					entries.append(Retrieve.Entry(project: project, kind: "turn", id: turn.uuid, attrs: Base.text(["transcript": turn.transcript, "session": row.s ?? ""] as Json), body: nil, names: []))
				}
				if let next = row.replaced {
					edges.append(GraphEdge(project, "record", String(next), "replaces", "record", id))
				}
			}
		}
		for from in stride(from: 0, to: entries.count, by: 300) {
			Retrieve.write(graph, Array(entries[from..<Swift.min(from + 300, entries.count)]))
		}
		for from in stride(from: 0, to: edges.count, by: 500) {
			Retrieve.write(graph, [], add: Array(edges[from..<Swift.min(from + 500, edges.count)]))
		}
		if !gone, Tools.flag("vectors"), Tools.flag("vectors.memory") {
			Retrieve.vectorize(graph, kinds: ["record"])
		}
	}

	static func baseline(_ store: Store, _ graph: GraphStore, _ project: Int) {
		graph.batch([
			("INSERT INTO imports (name, rows) SELECT $2::text, coalesce(max(seq), 0)::int FROM file_revisions WHERE project = $1::int ON CONFLICT DO NOTHING", [project, "challenge:\(project):file"]),
			("INSERT INTO imports (name, rows) SELECT $2::text, coalesce(max(rev), 0)::int FROM revisions WHERE project = $1::int AND change ->> 'box' = 'put' ON CONFLICT DO NOTHING", [project, "challenge:\(project):box"]),
			("INSERT INTO imports (name, rows) VALUES ($1::text, $2::int) ON CONFLICT DO NOTHING", ["challenge:\(project):task", store.rows("SELECT coalesce(max(id), 0) FROM task_revisions WHERE project_id = ?", [project]).first?.int(0) ?? 0])
		])
	}

	static func edited(_ log: String, _ uuid: String, _ root: String) -> [String] {
		var found: [String] = []
		for line in Base.read(log).split(separator: "\n") {
			if line.contains(uuid), let entry = Base.parse(String(line)), entry["uuid"] as? String == uuid {
				return Array(Set(found)).sorted()
			}
			if line.contains("\"type\":\"user\""), let turn = said(line), turn.genuine {
				found = []
			}
			guard line.contains("\"file_path\""), let entry = Base.parse(String(line)), entry["type"] as? String == "assistant" else { continue }
			for part in ((entry["message"] as? Json)?["content"] as? [Json]) ?? [] where part["type"] as? String == "tool_use" {
				guard let path = (part["input"] as? Json)?["file_path"] as? String, path.hasPrefix(root + "/") else { continue }
				found.append(String(path.dropFirst(root.count + 1)))
			}
		}
		return []
	}

	struct Challenge {
		var row: Row
		var by: [(kind: String, id: String, path: String, at: String, what: String)]
	}

	static func challenge(_ store: Store, _ graph: GraphStore, _ project: Int) -> [Challenge] {
		let newest = [
			"file": graph.rows("SELECT coalesce(max(seq), 0) FROM file_revisions WHERE project = $1::int", [project]).first?.int(0) ?? 0,
			"box": graph.rows("SELECT coalesce(max(rev), 0) FROM revisions WHERE project = $1::int AND change ->> 'box' = 'put'", [project]).first?.int(0) ?? 0,
			"task": store.rows("SELECT coalesce(max(id), 0) FROM task_revisions WHERE project_id = ?", [project]).first?.int(0) ?? 0
		]
		var since: [String: Int] = [:]
		for name in newest.keys {
			since[name] = graph.rows("SELECT rows FROM imports WHERE name = $1::text", ["challenge:\(project):\(name)"]).first?.int(0) ?? newest[name]
		}
		let live = "r.project = $1::int AND r.kind = 'record' AND r.attrs ->> 'status' = 'active'"
		let stamp = { (column: String) in "to_char(\(column) AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')" }
		var found: [Int: [(kind: String, id: String, path: String, at: String, what: String)]] = [:]
		for row in graph.rows("""
			SELECT DISTINCT r.id, f.path, f.commit_sha, \(stamp("f.at")), coalesce(c.attrs ->> 'subject', ''), f.hash, coalesce((SELECT p.hash FROM file_revisions p WHERE p.project = f.project AND p.path = f.path AND (p.at, p.seq) < (f.at, f.seq) ORDER BY p.at DESC, p.seq DESC LIMIT 1), '')
			FROM nodes r
			JOIN edges t ON t.project = r.project AND t.source_kind = 'record' AND t.source = r.id AND t.rel = 'touches' AND t.target_kind IN ('file', 'symbol')
			JOIN file_revisions f ON f.project = r.project AND f.path = split_part(t.target, '#', 1)
			LEFT JOIN nodes c ON c.project = f.project AND c.kind = 'commit' AND c.id = f.commit_sha
			WHERE \(live) AND f.seq > $2::bigint AND f.at > (r.attrs ->> 'at')::timestamptz
				AND NOT EXISTS (SELECT 1 FROM edges k WHERE k.project = r.project AND k.source_kind = 'record' AND k.source = r.id AND k.rel = 'challenged by' AND k.target_kind = 'commit' AND k.target = f.commit_sha AND k.path = f.path)
			""", [project, since["file"] ?? 0]) {
			func held(_ hash: String) -> String {
				hash.isEmpty ? "" : String(decoding: graph.rows("SELECT content FROM blobs WHERE hash = $1::text", [hash]).first?.data(0) ?? Data(), as: UTF8.self)
			}
			let change = row.text(5).isEmpty ? "deleted" : Boxes.diff(held(row.text(6)), held(row.text(5))).components(separatedBy: "\n").prefix(40).joined(separator: "\n")
			found[Int(row.text(0)) ?? 0, default: []].append(("commit", row.text(2), row.text(1), row.text(3), (row.text(4).isEmpty ? "" : row.text(4) + "\n") + change))
		}
		for row in graph.rows("""
			SELECT DISTINCT r.id, t.target_kind, t.target, v.rev, \(stamp("v.at")), v.who, v.change ->> 'diff'
			FROM nodes r
			JOIN edges t ON t.project = r.project AND t.source_kind = 'record' AND t.source = r.id AND t.rel = 'touches' AND t.target_kind IN ('plan', 'spec', 'architecture', 'design')
			JOIN revisions v ON v.project = r.project AND v.kind = t.target_kind AND v.id = t.target AND v.change ->> 'box' = 'put'
			WHERE \(live) AND v.rev > $2::bigint AND v.at > (r.attrs ->> 'at')::timestamptz
				AND NOT EXISTS (SELECT 1 FROM edges k WHERE k.project = r.project AND k.source_kind = 'record' AND k.source = r.id AND k.rel = 'challenged by' AND k.target_kind = t.target_kind AND k.target = t.target AND k.path = v.rev::text)
			""", [project, since["box"] ?? 0]) {
			found[Int(row.text(0)) ?? 0, default: []].append((row.text(1), row.text(2), String(row.int(3)), row.text(4), "revision \(row.int(3)) by \(row.text(5))\n" + row.text(6).components(separatedBy: "\n").prefix(40).joined(separator: "\n")))
		}
		let records = graph.rows("SELECT r.id, t.target, (r.attrs ->> 'at') FROM nodes r JOIN edges t ON t.project = r.project AND t.source_kind = 'record' AND t.source = r.id AND t.rel = 'touches' AND t.target_kind = 'task' WHERE \(live)", [project])
		for row in records {
			let id = Int(row.text(0)) ?? 0
			let task = Int(row.text(1)) ?? 0
			for change in store.rows("SELECT id, at, agent, key, from_value, to_value FROM task_revisions WHERE project_id = ? AND task_id = ? AND id > ? AND at > ? AND key IN ('title', 'description', 'scope', 'depends', 'relations', 'type', 'domain', 'tags', 'repos')", [project, task, since["task"] ?? 0, row.text(2)]) {
				let seen = !graph.rows("SELECT 1 FROM edges WHERE project = $1::int AND source_kind = 'record' AND source = $2::text AND rel = 'challenged by' AND target_kind = 'task' AND target = $3::text AND path = $4::text", [project, row.text(0), row.text(1), String(change.int(0))]).isEmpty
				if !seen {
					found[id, default: []].append(("task", row.text(1), String(change.int(0)), change.text(1), "\(change.text(3)) changed by \(change.text(2)): \(String(change.text(4).prefix(200))) -> \(String(change.text(5).prefix(200)))"))
				}
			}
		}
		let held = fetch(store, Array(found.keys))
		var edges: [GraphEdge] = []
		for (id, by) in found {
			for one in by {
				edges.append(GraphEdge(project, "record", String(id), "challenged by", one.kind, one.id, path: one.path, commit: one.kind == "commit" ? one.id : "", at: one.at))
			}
		}
		if !edges.isEmpty { graph.write(add: edges, who: "challenge") }
		for (name, value) in newest {
			graph.exec("INSERT INTO imports (name, rows) VALUES ($1::text, $2::int) ON CONFLICT (name) DO UPDATE SET rows = excluded.rows, at = now()", ["challenge:\(project):\(name)", value])
		}
		return found.keys.sorted().compactMap { id in held[id].map { Challenge(row: $0, by: found[id] ?? []) } }
	}

	static func challenging(_ store: Store, _ graph: GraphStore, _ project: Int) -> [Int] {
		let found = challenge(store, graph, project)
		guard !found.isEmpty else { return [] }
		let top = place(store, project)
		let lines = found.map { one in
			"{\"id\":\(one.row.id),\"q\":" + enc(one.row.q) + ",\"a\":" + enc(one.row.a) + ",\"changes\":[" + one.by.map { "{\"what\":" + enc("\($0.kind) \($0.id.prefix(9)) \($0.path)") + ",\"detail\":" + enc($0.what) + "}" }.joined(separator: ",") + "]}"
		}
		var verdicts: [Int: Json] = [:]
		let held = NSLock()
		parallel(chunks(lines, 4).map { "TASK: CHALLENGES\nPROJECT: \(repo(top))\n\nRECORDS:\n" + $0.joined(separator: "\n") + "\n" }) { _, out in
			held.lock()
			for verdict in array(out) {
				if let id = verdict["id"] as? Int { verdicts[id] = verdict }
			}
			held.unlock()
		}
		var waiting: [Int] = []
		for one in found {
			let row = one.row
			let verdict = verdicts[row.id]
			let why = (verdict?["why"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
			let by = one.by.map { "\($0.kind) \($0.id.prefix(9)) \($0.path)" }.joined(separator: ", ")
			let certain = verdict?["certain"] as? Bool == true
			let q = (verdict?["q"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? row.q
			let a = (verdict?["a"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? row.a
			let near = "{\"ref\":" + enc(row.ref) + ",\"q\":" + enc(row.q) + "}"
			let at = place(store, row.project)
			@discardableResult
			func close(_ status: String, _ reason: String) -> Int {
				store.rows("INSERT INTO memory_candidates (project_id, q, a, c, k, graph, decision, session, transcript, turn, near, status, ref, reason, at, decided_at) VALUES (?, ?, ?, ?, ?, ?, ?, 'challenge', '', '', ?, ?, ?, ?, ?, ?)", [project, q, a, row.c ?? "", row.k.joined(separator: ","), row.graph, row.decision, near, status, row.ref, reason, now(), status == "waiting" ? nil : now()]).first?.int(0) ?? 0
			}
			var done = false
			if certain {
				switch verdict?["verdict"] as? String {
				case "keep":
					close("rejected", "kept, challenged by " + by + ": " + why)
					done = true
				case "revise" where verdict?["q"] != nil && verdict?["a"] != nil:
					if update([row.ref, "--store", at, "--q", q, "--a", a], top) == 0 {
						close("accepted", "revised, challenged by " + by + ": " + why)
						done = true
					}
				case "retire":
					if drop([row.ref, "--store", at, "--why", "annulled by " + by + ": " + why], top) == 0 {
						close("accepted", "retired, challenged by " + by + ": " + why)
						done = true
					}
				default: break
				}
			}
			guard !done else { continue }
			waiting.append(close("waiting", "challenged by " + by + ": " + (why.isEmpty ? (verdict == nil ? "the model gave no answer" : "the model was not certain") : why)))
		}
		return waiting
	}

	static func challenged(_ args: [String], _ dir: String) -> Int32 {
		let (named, _) = options(args)
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		guard let top = target(named, dir), top != "global", let project = Index.project(store, top) else { return Base.fail("memory: not in a git repo; pass --store <repo root>") }
		let graph = Index.graph()
		for draft in store.rows("SELECT id, q, a, ref, reason FROM memory_candidates WHERE project_id = ? AND session = 'challenge' AND status = 'waiting' ORDER BY id", [project]) {
			let held = locate(store, draft.text(3), [Bank(project), Bank(nil)])
			let by = held.flatMap { row in graph?.rows("SELECT target_kind, target, path, \(Boxes.stamp) FROM edges WHERE project = $1::int AND source_kind = 'record' AND source = $2::text AND rel = 'challenged by' ORDER BY seq", [project, String(row.id)]) } ?? []
			if named["json"] != nil {
				let proposed: Json = ["q": draft.text(1), "a": draft.text(2)]
				let changes: [Json] = by.map { ["kind": $0.text(0), "id": $0.text(1), "path": $0.text(2), "at": $0.text(3)] }
				Base.say(Base.text(["ref": draft.text(3), "draft": "d\(draft.int(0))", "q": held?.q ?? "", "a": held?.a ?? "", "proposed": proposed, "reason": draft.text(4), "by": changes] as Json))
				continue
			}
			Base.say("\(draft.text(3))  d\(draft.int(0))  waiting\n  Q  \(held?.q ?? draft.text(1))\n  A  \(held?.a ?? draft.text(2))\n  why  \(draft.text(4))" + by.map { "\n  by  \($0.text(0)) \($0.text(1).prefix(9)) \($0.text(2))  \($0.text(3))" }.joined() + "\n")
		}
		return 0
	}

	static func recall(_ store: Store, _ banks: [Bank], _ words: String, _ dir: String, c: String, top: Int) -> [Hit]? {
		guard let graph = Index.graph(), let found = root(dir), let project = Index.project(store, found) else { return nil }
		imported(store, graph)
		let vector = graph.vectors ? embed([String(words.prefix(2000))], "search_query: ", 0.4)?.first : nil
		let owners = Set(banks.map(\.project))
		let hits = Retrieve.ask(graph, project, words, kinds: ["record"], top: top * 3, meaning: vector)
		let held = fetch(store, hits.compactMap { Int($0.id) })
		var out: [Hit] = []
		for hit in hits {
			guard let row = Int(hit.id).flatMap({ held[$0] }), row.replaced == nil, owners.contains(row.project), c.isEmpty || row.c == c else { continue }
			out.append(Hit(row: row, score: (hit.score * 10).rounded() / 10, via: nil))
		}
		return Array(out.prefix(top))
	}

	static func append(_ store: Store, _ bank: Bank, _ records: [Json], _ p: String?, _ session: String?) -> [String] {
		let stamp = now()
		var said: [String] = []
		var made: [Int] = []
		var turns: [Int: (uuid: String, transcript: String)] = [:]
		let done = store.transaction {
			for record in records {
				guard var q = record["q"] as? String, let a = record["a"] as? String, !q.isEmpty, !a.isEmpty else { continue }
				if !q.hasSuffix("?") {
					q += "?"
				}
				let n = hash(q, a)
				guard store.rows("SELECT 1 FROM memory_records WHERE project_id IS NOT DISTINCT FROM ? AND n = ?", [bank.project, n]).isEmpty else { continue }
				let t: String = (record["t"] as? String).flatMap { $0 <= stamp ? $0 : nil } ?? stamp
				let own: String = record["p"] as? String ?? p ?? ""
				let by: String = record["s"] as? String ?? session ?? ""
				let c = (record["c"] as? String).flatMap { domains.contains($0) ? $0 : nil } ?? ""
				let k = seeded(tags(record["k"], keep), record["sem"], q).joined(separator: ",")
				let graph = (record["graph"] as? String).flatMap { graphs.contains($0) ? $0 : nil } ?? "knowledge"
				let decision = (record["decision"] as? String).flatMap { decisions.contains($0) ? $0 : nil } ?? ""
				guard let id = store.rows("INSERT INTO memory_records (project_id, n, t, p, c, k, q, a, s, graph, decision) SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11 WHERE NOT EXISTS (SELECT 1 FROM memory_records WHERE project_id IS NOT DISTINCT FROM ?1 AND n = ?2) RETURNING id", [bank.project, n, t, own, c, k, q, a, by, graph, decision]).first?.int(0) else { continue }
				made.append(id)
				if let uuid = record["turn"] as? String, !uuid.isEmpty {
					turns[id] = (uuid, record["transcript"] as? String ?? "")
				}
				store.exec("INSERT INTO search (kind, ref, title, body) VALUES ('record', ?, ?, ?)", [String(id), q, a + "\n" + k.replacingOccurrences(of: ",", with: " ")])
				said.append("Recorded: " + bank.mark + n + " " + q)
			}
			touch(store, bank.project)
		}
		guard done, !said.isEmpty else { return [] }
		mirror(store, Array(fetch(store, made).values), turns: turns)
		vectorize(store, bank)
		if let project = bank.project {
			_ = link(place(store, project), store, project)
		}
		return said
	}

	static func terms(_ text: String, _ limit: Int) -> [String] {
		let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789_./-")
		var counts: [String: Int] = [:]
		for raw in String(text.lowercased().map { allowed.contains($0) ? $0 : "\n" }).split(separator: "\n") {
			let word = raw.trimmingCharacters(in: CharacterSet(charactersIn: "./-"))
			guard word.count >= 4, !stop.contains(word) else { continue }
			counts[word, default: 0] += 1
		}
		return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key > $1.key }.prefix(limit).map(\.key)
	}

	static func rank(_ store: Store, _ banks: [Bank], _ words: String, patterns: [String] = [], c: String = "", depth: Int = 2, top: Int = 8, min: Double = 0, limit: Int = 12, strong: Bool = false) -> [Hit] {
		var seenTerm: Set<String> = []
		let list: [(value: String, pattern: NSRegularExpression?)] = (patterns + terms(words, limit)).compactMap { word in
			if word.hasPrefix("/"), word.hasSuffix("/"), word.count > 2 {
				guard !seenTerm.contains(word) else { return nil }
				seenTerm.insert(word)
				return (word, try? NSRegularExpression(pattern: String(word.dropFirst().dropLast())))
			}
			var stem = word
			for end in ["ies", "ing", "ed", "es", "s"] where word.hasSuffix(end) {
				stem = String(word.dropLast(end.count))
				break
			}
			let value = stem.count >= 4 ? stem : word
			guard !seenTerm.contains(value) else { return nil }
			seenTerm.insert(value)
			return (value, nil)
		}
		guard !list.isEmpty else { return [] }
		func has(_ text: String, _ term: (value: String, pattern: NSRegularExpression?)) -> Bool {
			if term.value.hasPrefix("/") {
				guard let pattern = term.pattern else { return false }
				return pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
			}
			return text.contains(term.value)
		}
		var keys: Set<Int> = []
		var pool: [Row] = []
		for bank in banks {
			for row in rows(store, bank) where c.isEmpty || row.c == c {
				if keys.insert(row.id).inserted {
					pool.append(row)
				}
			}
		}
		guard !pool.isEmpty else { return [] }
		let total = Double(pool.count)
		if strong {
			func stems(_ text: String) -> Set<String> {
				Set(terms(text, Int.max).map { $0.count > 4 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 })
			}
			let lines = words.split(separator: "\n").map { stems(String($0)) }.filter { !$0.isEmpty }
			let own = pool.map { stems($0.q) }
			var df: [String: Int] = [:]
			own.forEach { $0.forEach { df[$0, default: 0] += 1 } }
			func weight(_ word: String) -> Double { log((total + 1) / Double(df[word] ?? 1)) }
			var strongest: [Hit] = []
			for (at, item) in pool.enumerated() {
				let rare = own[at].filter { Double(df[$0] ?? 0) <= total * 0.02 }
				let whole = rare.reduce(0.0) { $0 + weight($1) }
				guard whole > 0 else { continue }
				let best = lines.map { line in rare.filter { line.contains($0) } }
					.filter { $0.count >= 3 }
					.map { $0.reduce(0.0) { $0 + weight($1) } }
					.filter { $0 / whole >= 0.5 }
					.max()
				guard let best, best >= min else { continue }
				strongest.append(Hit(row: item, score: (best * 10).rounded() / 10, via: nil))
			}
			return Array(strongest.sorted { $0.score != $1.score ? $0.score > $1.score : $0.row.t > $1.row.t }.prefix(top))
		}
		var matched: [(at: Int, h: [Int])] = []
		for (at, item) in pool.enumerated() {
			let q = item.q.lowercased()
			let a = item.a.lowercased()
			let k = (item.k + [item.c ?? ""]).joined(separator: " ")
			let h = list.map { (has(q, $0) ? 3 : 0) + (has(k, $0) ? 2 : 0) + (has(a, $0) ? 1 : 0) }
			if h.reduce(0, +) > 0 {
				matched.append((at, h))
			}
		}
		let df = list.indices.map { i in matched.filter { $0.h[i] > 0 }.count }
		var scores: [Int: Double] = [:]
		for item in matched {
			scores[item.at] = list.indices.reduce(0.0) { sum, i in item.h[i] > 0 ? sum + Double(item.h[i]) * log((total + 1) / Double(df[i])) : sum }
		}
		let ceiling = scores.values.max() ?? 3 * log(total + 1)
		var extra: [Int: Double] = [:]
		let plain = terms(words, limit)
		if !plain.isEmpty, ceiling > 0 {
			let index = Dictionary(uniqueKeysWithValues: pool.enumerated().map { ($0.element.id, $0.offset) })
			var values: [Any?] = [plain.map { "\"" + $0 + "\"" }.joined(separator: " OR ")]
			values += banks.map { $0.project as Any? }
			let found = store.rows("SELECT r.id, " + (store.postgres ? "ts_rank_cd('{0.0, 0.0, 0.33333, 1.0}', search.tsv, websearch_to_tsquery('english', ?1), 2) FROM search JOIN memory_records r ON r.id = CAST(search.ref AS bigint) WHERE search.tsv @@ websearch_to_tsquery('english', ?1)" : "-bm25(search, 0.0, 0.0, 3.0, 1.0) FROM search JOIN memory_records r ON r.id = CAST(search.ref AS INTEGER) WHERE search MATCH ?1") + " AND search.kind = 'record' AND r.replaced_by IS NULL AND (" + banks.enumerated().map { "r.project_id IS NOT DISTINCT FROM ?\($0.offset + 2)" }.joined(separator: " OR ") + ")", values)
			let best = found.map { $0.real(1) }.max() ?? 0
			if best > 0 {
				for hit in found where hit.real(1) > 0 {
					if let at = index[hit.int(0)] {
						extra[at, default: 0] += ceiling * hit.real(1) / best
					}
				}
			}
		}
		if Tools.flag("vectors"), !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, ceiling > 0, let graph = Index.graph(), graph.vectors {
			if let query = embed([String(words.prefix(2000))], "search_query: ", 0.4)?.first {
				let near = Retrieve.cosines(graph, "record", pool.map { String($0.id) }, query)
				for (at, item) in pool.enumerated() {
					if let cosine = near[String(item.id)], cosine > affinity {
						extra[at, default: 0] += ceiling * (cosine - affinity) / (1 - affinity)
					}
				}
			}
		} else if !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, ceiling > 0 {
			let digests = pool.map { digest($0.passage) }
			var held: [String: [Float]] = [:]
			for from in stride(from: 0, to: digests.count, by: 500) {
				let part = Array(digests[from..<Swift.min(from + 500, digests.count)])
				var values: [Any?] = [embedModel]
				values += part.map { $0 as Any? }
				for cells in store.rows("SELECT hash, vector FROM vectors WHERE model = ? AND hash IN (" + Array(repeating: "?", count: part.count).joined(separator: ", ") + ")", values) {
					let data = cells.data(1)
					held[cells.text(0)] = data.withUnsafeBytes { raw in (0..<raw.count / 4).map { raw.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) } }
				}
			}
			if !held.isEmpty, let query = embed([String(words.prefix(2000))], "search_query: ", 0.4)?.first {
				let size = vDSP.dot(query, query).squareRoot()
				if size > 0 {
					for (at, key) in digests.enumerated() {
						guard let vector = held[key], vector.count == query.count else { continue }
						let length = vDSP.dot(vector, vector).squareRoot()
						guard length > 0 else { continue }
						let cosine = Double(vDSP.dot(query, vector) / (size * length))
						if cosine > affinity {
							extra[at, default: 0] += ceiling * (cosine - affinity) / (1 - affinity)
						}
					}
				}
			}
		}
		var scored: [(at: Int, score: Double)] = Set(scores.keys).union(extra.keys).map { at in
			(at, (((scores[at] ?? 0) + (extra[at] ?? 0)) * 10).rounded() / 10)
		}.filter { $0.score > min }
		scored.sort { $0.score != $1.score ? $0.score > $1.score : pool[$0.at].t > pool[$1.at].t }
		var hits = scored.prefix(top).map { Hit(row: pool[$0.at], score: $0.score, via: nil) }
		if depth >= 2 {
			var seen = Set(hits.map { $0.row.id })
			for hit in hits {
				let near = pool.filter { !seen.contains($0.id) && $0.c == hit.row.c }
					.map { item in (item, item.k.filter { hit.row.k.contains($0) }.count) }
					.filter { $0.1 >= 2 }
					.max { $0.1 < $1.1 }
				guard let near else { continue }
				seen.insert(near.0.id)
				hits.append(Hit(row: near.0, score: (hit.score / 2 * 10).rounded() / 10, via: hit.ref))
			}
		}
		return Array(hits.sorted { $0.score > $1.score }.prefix(top))
	}

	static func number(_ value: Double) -> String {
		value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
	}

	static func json(_ store: Store, _ hit: Hit) -> String {
		let row = hit.row
		var fields = ["\"ref\":" + enc(hit.ref), "\"s\":" + number(hit.score), "\"c\":" + enc(row.c), "\"t\":" + enc(row.t), "\"q\":" + enc(row.q), "\"a\":" + enc(row.a), "\"n\":" + enc(row.n), "\"store\":" + enc(place(store, row.project))]
		fields += ["\"id\":\(row.id)", "\"graph\":" + enc(row.graph), "\"decision\":" + enc(row.decision)]
		if let by = row.replaced.flatMap({ fetch(store, [$0])[$0]?.ref }) {
			fields.append("\"replaced\":" + enc(by))
		}
		return "{" + fields.joined(separator: ",") + "}"
	}

	static func search(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		let patterns = rest.filter { $0.hasPrefix("/") && $0.hasSuffix("/") && $0.count > 2 }
		let words = rest.filter { !patterns.contains($0) }.joined(separator: " ")
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		let banks = scope(store, named, dir)
		guard !banks.isEmpty else { return Base.fail("memory: no store in this repo") }
		let path = named["file"].flatMap { $0.isEmpty ? nil : $0 }
		let symbol = named["symbol"].flatMap { $0.isEmpty ? nil : $0 }
		let asked = !patterns.isEmpty || !terms(words, 12).isEmpty
		guard asked || path != nil || symbol != nil else { return Base.fail(usage, 2) }
		var hits: [Hit] = []
		if path != nil || symbol != nil {
			guard let top = root(dir), let project = Index.project(store, top) else { return Base.fail("memory: no index for \(dir), run slyed index") }
			let local = path.map { given in
				let full = absolute(given)
				return full.hasPrefix(top + "/") ? String(full.dropFirst(top.count + 1)) : given
			}
			let tied = linked(store, project, banks, paths: local.map { [$0] } ?? [], symbols: symbol.map { [$0] } ?? [], top: asked ? 500 : Int(named["top"] ?? "") ?? 8)
			hits = asked ? [] : tied
			if asked {
				let refs = Set(tied.map(\.ref))
				hits = rank(store, banks, words, patterns: patterns, c: named["c"] ?? "", depth: 1, top: 500, min: Double(named["min"] ?? "") ?? 0, limit: Int(Base.env["TERMS"] ?? "") ?? 12, strong: named["strong"] != nil).filter { refs.contains($0.ref) }.prefix(Int(named["top"] ?? "") ?? 8).map { $0 }
			}
		} else {
			let plain = patterns.isEmpty && named["strong"] == nil && named["min"] == nil
			hits = (plain ? recall(store, banks, words, dir, c: named["c"] ?? "", top: Int(named["top"] ?? "") ?? 8) : nil) ?? rank(store, banks, words, patterns: patterns, c: named["c"] ?? "", depth: Int(named["depth"] ?? "") ?? 2, top: Int(named["top"] ?? "") ?? 8, min: Double(named["min"] ?? "") ?? 0, limit: Int(Base.env["TERMS"] ?? "") ?? 12, strong: named["strong"] != nil)
		}
		if named["json"] != nil {
			hits.forEach { Base.say(json(store, $0)) }
			return 0
		}
		guard !hits.isEmpty else {
			Base.say("memory: no match, searched " + banks.map { counts(store, $0).trimmingCharacters(in: .whitespaces) }.joined(separator: "; "))
			return 0
		}
		Base.say(hits.map { "[\(number($0.score))]" + ($0.via.map { " ~" + $0 } ?? "") + " \($0.ref)  \($0.row.c ?? "-")  \($0.row.t.prefix(10))\n  Q  \($0.row.q)\n  A  \($0.row.a)\n" }.joined(separator: "\n"))
		return 0
	}

	static func show(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard let wanted = rest.first, !wanted.isEmpty else { return Base.fail("usage: slyed memory show <ref | n | fragment>", 2) }
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		for bank in scope(store, named, dir) {
			for row in rows(store, bank, replaced: true) where row.ref == wanted || row.n == wanted || row.q.lowercased().contains(wanted.lowercased()) {
				var out = "\(row.ref)  \(row.c ?? "-")  \(row.t)  \(row.p ?? "-")\n  Q  \(row.q)\n  A  \(row.a)\n  k  \(row.k.joined(separator: ", "))"
				if let s = row.s {
					out += "\n  s  " + s
				}
				out += "\n  graph  " + row.graph
				if !row.decision.isEmpty {
					out += "  decision  " + row.decision
				}
				if let by = row.replaced.flatMap({ fetch(store, [$0])[$0]?.ref }) {
					out += "\n  replaced by  " + by
				}
				Base.say(out + "\n")
			}
		}
		return 0
	}

	static func list(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		let count = Int(rest.first ?? "") ?? 15
		let c = named["c"] ?? ""
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		let banks = scope(store, named, dir)
		guard !banks.isEmpty else { return Base.fail("memory: no store in this repo") }
		for bank in banks {
			let all = rows(store, bank, replaced: named["all"] != nil)
			Base.say(place(store, bank.project))
			for row in all.filter({ c.isEmpty || $0.c == c }).sorted(by: { $0.t > $1.t }).prefix(count) {
				Base.say("  \(row.ref)  \(row.c ?? "-")  \(row.q)" + (row.replaced == nil ? "" : "  (replaced)"))
			}
			Base.say("  -- \(all.count) rows")
		}
		return 0
	}

	static func counts(_ store: Store, _ bank: Bank) -> String {
		let all = rows(store, bank)
		let groups = Dictionary(grouping: all) { $0.c ?? "-" }.map { "\($0.key) \($0.value.count)" }.sorted()
		return "\(tag(place(store, bank.project)))  \(all.count) rows  " + groups.joined(separator: ", ")
	}

	static func brief(_ dir: String) -> String {
		guard let top = root(dir), let store = Index.open() else { return "" }
		let project = Index.project(store, top)
		let head = Base.run("/usr/bin/git", ["-C", top, "rev-parse", "HEAD"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
		if let project, let pack = store.rows("SELECT commit_sha, body FROM packs WHERE project_id = ? AND kind = 'brief'", [project]).first, pack.text(0) == head {
			return pack.text(1)
		}
		let stores = scope(store, [:], dir).map { counts(store, $0) }
		let body = (stores + ["""
		Memory holds the user's answers and rulings. A record may be outdated: fresh evidence from the code wins over it. One that still holds is followed and named by its ref.
		Before deciding a name, a shape, a tool or a workflow, and before asking the user anything, search:
		  slyed memory search <terms|/regexp/> [--c domain]
		A question memory already answers is never put to the user.
		When the user says store, remember or keep something he ruled, stated or confirmed, or a fact learned in this session he asks to keep, write it at once as one record and name the ref it prints:
		  slyed memory store --c <domain> --k <tag,tag> --sem <syn,syn,syn> --q '<question a later session would ask>?' --a '<the answer, whole and plain>'
		The domain is one of \(domains.joined(separator: ", ")). Nothing else is stored on the session's own judgment; the Stop hook judges every other turn.
		The project's own words and what they mean are listed by slyed memory glossary; things are named by them.
		"""]).joined(separator: "\n")
		if let project {
			store.exec("INSERT INTO packs (project_id, kind, commit_sha, body, at) VALUES (?, 'brief', ?, ?, ?) ON CONFLICT (project_id, kind) DO UPDATE SET commit_sha = excluded.commit_sha, body = excluded.body, at = excluded.at", [project, head, body, now()])
		}
		return body
	}

	public static func stores(_ store: Store) -> [String] {
		everywhere(store).map { bank in
			let at = place(store, bank.project)
			let waiting = bank.project.flatMap { store.rows("SELECT count(*) FROM memory_candidates WHERE project_id = ? AND status = 'waiting' AND reason != ''", [$0]).first?.int(0) } ?? 0
			let on = bank.project.map { automatic(store, $0) } ?? false
			let fields = ["\"store\":" + enc(at), "\"repo\":" + enc(bank.project == nil ? "" : at), "\"label\":" + enc(repo(at)), "\"rows\":\(rows(store, bank).count)", "\"auto\":\(on)", "\"waiting\":\(waiting)"]
			return "{" + fields.joined(separator: ",") + "}"
		}
	}

	static func stores(_ args: [String], _ dir: String) -> Int32 {
		let (named, _) = options(args)
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		if named["json"] != nil {
			stores(store).forEach(Base.say)
			return 0
		}
		for bank in everywhere(store) {
			Base.say("\(tag(place(store, bank.project)))  \(rows(store, bank).count) rows")
		}
		return 0
	}

	public static func transcripts() -> [String: String] {
		let fm = FileManager.default
		let projects = Base.claude + "/projects"
		var found: [String: String] = [:]
		for folder in (try? fm.contentsOfDirectory(atPath: projects)) ?? [] {
			for name in (try? fm.contentsOfDirectory(atPath: projects + "/" + folder)) ?? [] where name.hasSuffix(".jsonl") {
				found[String(name.dropLast(6))] = projects + "/" + folder + "/" + name
			}
		}
		return found
	}

	static func title(_ path: String) -> String {
		var named = ""
		for line in Base.read(path).split(separator: "\n") where line.contains("Title\"") {
			guard let entry = Base.parse(String(line)) else { continue }
			if let text = entry["customTitle"] as? String ?? entry["aiTitle"] as? String, !text.isEmpty {
				named = text
			}
		}
		return named
	}

	typealias Sessioned = (at: String, session: String, count: Int, newest: String, title: String, log: String)

	static func sessioned(_ store: Store, _ banks: [Bank]) -> [Sessioned] {
		let logs = transcripts()
		var titles: [String: String] = [:]
		var found: [Sessioned] = []
		for bank in banks {
			let at = place(store, bank.project)
			let groups = Dictionary(grouping: rows(store, bank)) { $0.s ?? "" }
			for (session, list) in groups.sorted(by: { ($0.value.map(\.t).max() ?? "") > ($1.value.map(\.t).max() ?? "") }) {
				let log = logs[session] ?? ""
				if titles[session] == nil {
					titles[session] = log.isEmpty ? "" : title(log)
				}
				found.append((at, session, list.count, list.map(\.t).max() ?? "", titles[session] ?? "", log))
			}
		}
		return found
	}

	static func sessioning(_ one: Sessioned) -> String {
		"{\"store\":" + enc(one.at) + ",\"session\":" + enc(one.session) + ",\"rows\":\(one.count),\"t\":" + enc(one.newest) + ",\"title\":" + enc(one.title) + ",\"transcript\":" + enc(one.log) + "}"
	}

	public static func sessions(_ store: Store) -> [String] {
		sessioned(store, everywhere(store)).map(sessioning)
	}

	static func sessions(_ args: [String], _ dir: String) -> Int32 {
		let (named, _) = options(args)
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		let banks = scope(store, named, dir)
		guard !banks.isEmpty else { return Base.fail("memory: no store in this repo") }
		for one in sessioned(store, banks) {
			Base.say(named["json"] != nil ? sessioning(one) : "\(repo(one.at))  \(one.session.isEmpty ? "-" : one.session)  \(one.count) rows  \(one.newest.prefix(10))  \(one.title)")
		}
		return 0
	}

	static func store(_ args: [String], _ dir: String) -> Int32 {
		let (named, _) = options(args)
		let word = named["term"] ?? ""
		guard let q = word.isEmpty ? named["q"] : "What does " + word + " mean in this project?", !q.isEmpty, let a = named["a"], !a.isEmpty else { return Base.fail("usage: slyed memory store --q <question> --a <answer> [--c domain] [--graph kind] [--decision kind] [--k tag,tag] [--sem syn,syn] [--store repo|global] [--session id]|--term <word> --a <meaning>", 2) }
		let c = named["c"] ?? (word.isEmpty ? "" : "glossary")
		guard c.isEmpty || domains.contains(c) else { return Base.fail("memory: the domain is one of " + domains.joined(separator: ", ")) }
		let graph = named["graph"] ?? "knowledge"
		guard graphs.contains(graph) else { return Base.fail("memory: the graph is one of " + graphs.joined(separator: ", ")) }
		let decision = named["decision"] ?? ""
		guard decision.isEmpty || decisions.contains(decision) else { return Base.fail("memory: the decision is one of " + decisions.joined(separator: ", ")) }
		guard let top = target(named, dir) else { return Base.fail("memory: not in a git repo, nothing written; pass --store <repo root|global>") }
		guard top == "global" || Consent.allows(top, "memory") else { return Base.fail("memory: memory is off for \(top), nothing written; slyed project on memory turns it on") }
		guard let store = Index.open(), let at = bank(store, top, create: true) else { return Base.fail("memory: cannot open \(Index.database)") }
		let session = named["session"] ?? Review.session()["sessionId"] as? String
		var record: Json = ["q": q, "a": a, "k": tags(named["k"]), "sem": tags(named["sem"], seeds), "graph": graph, "decision": decision]
		if !c.isEmpty {
			record["c"] = c
		}
		let said = append(store, at, [record], repo(top), session)
		guard !said.isEmpty else {
			Base.say("memory: " + at.mark + hash(q.hasSuffix("?") ? q : q + "?", a) + " is already held")
			return 0
		}
		said.forEach(Base.say)
		return 0
	}

	static func update(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard let ref = rest.first else { return Base.fail("usage: slyed memory update <ref> [--q text] [--a text] [--c domain] [--graph kind] [--decision kind] [--k tag,tag] [--sem syn,syn] [--store repo|global]", 2) }
		if let c = named["c"], !c.isEmpty, !domains.contains(c) {
			return Base.fail("memory: the domain is one of " + domains.joined(separator: ", "))
		}
		if let graph = named["graph"], !graphs.contains(graph) {
			return Base.fail("memory: the graph is one of " + graphs.joined(separator: ", "))
		}
		if let decision = named["decision"], !decision.isEmpty, !decisions.contains(decision) {
			return Base.fail("memory: the decision is one of " + decisions.joined(separator: ", "))
		}
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		guard let found = locate(store, ref, scope(store, named, dir)) else { return Base.fail("memory: no row \(ref)") }
		var row = found
		if let q = named["q"], !q.isEmpty {
			row.q = q.hasSuffix("?") ? q : q + "?"
		}
		if let a = named["a"], !a.isEmpty {
			row.a = a
		}
		if let c = named["c"] {
			row.c = c.isEmpty ? nil : c
		}
		if let k = named["k"] {
			row.k = tags(k, keep)
		}
		if let sem = named["sem"] {
			row.k = seeded(row.k, sem, row.q)
		}
		if let graph = named["graph"] {
			row.graph = graph
		}
		if let decision = named["decision"] {
			row.decision = decision
		}
		row.n = hash(row.q, row.a)
		let at = Bank(found.project)
		guard row.n == found.n || store.rows("SELECT 1 FROM memory_records WHERE project_id IS NOT DISTINCT FROM ? AND n = ?", [found.project, row.n]).isEmpty else { return Base.fail("memory: \(at.mark)\(row.n) already holds that question and answer") }
		let done = store.transaction {
			store.exec("UPDATE memory_records SET n = ?1, q = ?2, a = ?3, c = ?4, k = ?5, graph = ?6, decision = ?7, linked_at = CASE WHEN n = ?1 THEN linked_at ELSE '' END WHERE id = ?8", [row.n, row.q, row.a, row.c ?? "", row.k.joined(separator: ","), row.graph, row.decision, row.id])
			if row.replaced == nil {
				reindex(store, row)
			}
			touch(store, row.project)
		}
		guard done else { return Base.fail("memory: cannot update \(ref)") }
		mirror(store, [row])
		vectorize(store, at)
		Base.say("Updated: " + at.mark + found.n + " -> " + at.mark + row.n + " " + row.q)
		return 0
	}

	static func drop(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard !rest.isEmpty else { return Base.fail("usage: slyed memory drop <ref>... [--why text] [--store repo|global]", 2) }
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		let banks = scope(store, named, dir)
		var picked: [Row] = []
		for ref in rest {
			guard let found = locate(store, ref, banks) else { return Base.fail("memory: no row \(ref)") }
			if !picked.contains(where: { $0.id == found.id }) {
				picked.append(found)
			}
		}
		let why = named["why"] ?? "dropped by hand"
		try? FileManager.default.createDirectory(atPath: state, withIntermediateDirectories: true)
		var kept = Base.read(state + "/dropped.jsonl")
		let done = store.transaction {
			for row in picked {
				kept += String(row.text.dropLast()) + ",\"store\":" + enc(place(store, row.project)) + ",\"drop\":" + enc(why) + ",\"dropped\":" + enc(now()) + "}\n"
				store.exec("DELETE FROM memory_records WHERE id = ?", [row.id])
				store.exec("DELETE FROM search WHERE kind = 'record' AND ref = ?", [String(row.id)])
				store.exec("DELETE FROM links WHERE source_kind = 'record' AND source_id = ?", [row.id])
				touch(store, row.project)
			}
		}
		guard done else { return Base.fail("memory: cannot drop") }
		Index.graph()?.write(drop: [Drop(sourceKind: "record", sources: picked.map(\.id))])
		mirror(store, picked, gone: true)
		Base.write(state + "/dropped.jsonl", kept)
		picked.forEach { Base.say("Dropped: " + $0.ref + " " + $0.q) }
		return 0
	}

	static func said(_ line: Substring) -> Said? {
		guard line.contains("\"type\":\"user\"") || line.contains("\"type\":\"assistant\""), let entry = Base.parse(String(line)) else { return nil }
		let type = entry["type"] as? String ?? ""
		guard type == "user" || type == "assistant", entry["isSidechain"] as? Bool != true else { return nil }
		let content = (entry["message"] as? Json)?["content"]
		var text = ""
		var result = false
		if let plain = content as? String {
			text = plain
		} else if let parts = content as? [Json] {
			result = parts.contains { $0["type"] as? String == "tool_result" }
			text = parts.compactMap { part -> String? in
				guard part["type"] as? String == "text", let body = part["text"] as? String else { return nil }
				return body.range(of: "^\\s*<(system-reminder|command-|local-command)", options: .regularExpression) == nil ? body : nil
			}.joined(separator: "\n")
		}
		let genuine = type == "user" && entry["isMeta"] as? Bool != true && !result && !text.isEmpty && text.range(of: "^\\s*(<|\\[Request interrupted|Caveat:)", options: .regularExpression) == nil
		return Said(type: type, uuid: entry["uuid"] as? String ?? "", cwd: entry["cwd"] as? String ?? "", text: text, genuine: genuine)
	}

	static func entries(_ path: String, tail: Bool) -> [Said] {
		guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
		defer { try? handle.close() }
		let size = handle.seekToEndOfFile()
		let cut = tail && size > 1_000_000
		handle.seek(toFileOffset: cut ? size - 1_000_000 : 0)
		var lines = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n")
		if cut, !lines.isEmpty {
			lines.removeFirst()
		}
		return lines.compactMap(said)
	}

	public static func turns(_ path: String, tail: Bool) -> [(prompt: String, prev: String, reply: String, uuid: String)] {
		var out: [(prompt: String, prev: String, reply: String, uuid: String)] = []
		var prev = ""
		for entry in entries(path, tail: tail) {
			if entry.genuine {
				out.append((entry.text, prev, "", entry.uuid))
			} else if entry.type == "assistant", !entry.text.isEmpty {
				prev = entry.text
				if !out.isEmpty {
					out[out.count - 1].reply += (out[out.count - 1].reply.isEmpty ? "" : "\n") + entry.text
				}
			}
		}
		return out
	}

	static func turn(_ path: String) -> (prompt: String, prev: String, reply: String, uuid: String)? {
		turns(path, tail: true).last
	}

	static func exchanges(_ path: String, _ pattern: String) -> [Json] {
		guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
		let head = String(decoding: handle.readData(ofLength: 400_000), as: UTF8.self)
		try? handle.close()
		guard head.contains("\"entrypoint\":\"cli\"") else { return [] }
		let session = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
		var out: [Json] = []
		var prev = ""
		for entry in entries(path, tail: false) {
			if entry.genuine {
				if pattern.isEmpty || matches(entry.text + " " + prev, pattern) {
					out.append(["id": entry.uuid, "s": session, "cwd": entry.cwd, "prompt": entry.text, "prev": String(prev.suffix(3000))])
				}
				prev = ""
			} else if entry.type == "assistant" {
				prev += "\n" + entry.text
			}
		}
		return out
	}

	static func transcript(_ given: String, _ dir: String) -> String? {
		if !given.isEmpty, exists(given) {
			return given
		}
		if !given.isEmpty, let found = transcripts()[given] {
			return found
		}
		let folder = Base.claude + "/projects/" + dir.replacingOccurrences(of: "[^A-Za-z0-9]", with: "-", options: .regularExpression)
		return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".jsonl") }.map { folder + "/" + $0 }.max { Base.modified($0) < Base.modified($1) }
	}

	static func ask(_ text: String, _ system: String = judgment, log: String? = nil) -> String? {
		var env = Base.tools()
		env["MEMORY_JUDGE"] = "1"
		let ran = Base.run(Tasks.program, ["-p", "--model", model, "--tools", "", "--no-session-persistence", "--strict-mcp-config", "--mcp-config", "{\"mcpServers\":{}}", "--settings", "{\"disableAllHooks\":true}", "--system-prompt", system] + (log == nil ? [] : ["--output-format", "json"]), input: text, env: env)
		if let log { Base.write(log, ran.out) }
		guard ran.code == 0 else { return nil }
		return log == nil ? ran.out : Base.parse(ran.out)?["result"] as? String
	}

	static func array(_ out: String?) -> [Json] {
		guard let out, let open = out.firstIndex(of: "["), let close = out.lastIndex(of: "]"), open < close else { return [] }
		return (try? JSONSerialization.jsonObject(with: Data(out[open...close].utf8))) as? [Json] ?? []
	}

	static func parallel(_ inputs: [String], _ each: @escaping (Int, String?) -> Void) {
		let queue = OperationQueue()
		queue.maxConcurrentOperationCount = jobs
		for (at, input) in inputs.enumerated() {
			queue.addOperation { each(at, ask(input)) }
		}
		queue.waitUntilAllOperationsAreFinished()
	}

	static func tell(_ session: String, _ lines: [String]) {
		guard !lines.isEmpty else { return }
		guard !session.isEmpty else {
			lines.forEach(Base.say)
			return
		}
		try? FileManager.default.createDirectory(atPath: state, withIntermediateDirectories: true)
		Base.write(state + "/" + session + ".recorded", Base.read(state + "/" + session + ".recorded") + lines.joined(separator: "\n") + "\n")
	}

	static func judge(_ given: [String], _ dir: String) -> Int32 {
		let (named, args) = options(given)
		if named["drafts"] != nil {
			return deciding(named, dir)
		}
		guard let path = transcript(args.first ?? "", dir) else { return Base.fail("memory: no transcript for \(args.first ?? dir)") }
		let session = args.count > 1 ? args[1] : ""
		guard let turn = turn(path) else { return Base.fail("memory: no user prompt in \(path)") }
		guard let top = root(dir), Consent.allows(dir, "memory") else { return 0 }
		let id = session.isEmpty ? ((path as NSString).lastPathComponent as NSString).deletingPathExtension : session
		guard !Consent.ruled(dir, "session", id, "memory"), !Consent.ruled(dir, "agent", id, "memory") else { return 0 }
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		let near = rank(store, scope(store, [:], dir), turn.prompt + " " + turn.prev, depth: 1, top: 5, limit: 20).map { "{\"ref\":" + enc($0.ref) + ",\"q\":" + enc($0.row.q) + "}" }.joined(separator: "\n")
		let input = "TASK: TURN\nPROJECT: \(tag(top))\n\nNEAREST RECORDS:\n\(near.isEmpty ? "none" : near)\n\nASSISTANT BEFORE:\n\(String(turn.prev.suffix(6000)))\n\nUSER:\n\(turn.prompt)\n"
		guard let out = ask(input) else { return Base.fail("memory: claude -p --model \(model) failed") }
		let found = array(out)
		guard !found.isEmpty else {
			if session.isEmpty {
				Base.say("NO")
			}
			return 0
		}
		tell(session, found.compactMap { $0["unclear"] as? String }.map { "Unclear, not recorded. Ask the user this before going on: " + $0 })
		let owned = session.isEmpty ? ((path as NSString).lastPathComponent as NSString).deletingPathExtension : session
		let certain = found.filter { $0["certain"] as? Bool == true }
		guard !certain.isEmpty else { return 0 }
		guard let repoId = Index.project(store, top, create: true) else { return Base.fail("memory: no store for \(top)") }
		let on = automatic(store, repoId)
		var said: [String] = []
		var proposed: [(id: Int, q: String)] = []
		for record in certain {
			guard var q = record["q"] as? String, let a = record["a"] as? String, !q.isEmpty, !a.isEmpty else { continue }
			if !q.hasSuffix("?") { q += "?" }
			guard store.rows("SELECT 1 FROM memory_records WHERE project_id = ? AND n = ?", [repoId, hash(q, a)]).isEmpty, store.rows("SELECT 1 FROM memory_candidates WHERE project_id = ? AND q = ? AND a = ? AND status IN ('waiting', 'rejected')", [repoId, q, a]).isEmpty else { continue }
			if on {
				var given = record
				given["turn"] = turn.uuid
				given["transcript"] = path
				said += append(store, Bank(repoId), [given], tag(top), owned)
			}
			let candidate = store.rows("INSERT INTO memory_candidates (project_id, q, a, c, k, graph, decision, session, transcript, turn, near, status, ref, reason, at, decided_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '', ?, ?) RETURNING id",
				[repoId, q, a, (record["c"] as? String).flatMap { domains.contains($0) ? $0 : nil } ?? "", seeded(tags(record["k"], keep), record["sem"], q).joined(separator: ","), (record["graph"] as? String).flatMap { graphs.contains($0) ? $0 : nil } ?? "knowledge", (record["decision"] as? String).flatMap { decisions.contains($0) ? $0 : nil } ?? "", owned, path, turn.uuid, near, on ? "auto" : "waiting", on ? "p" + hash(q, a) : "", now(), on ? now() : nil]).first?.int(0) ?? 0
			if !on {
				proposed.append((candidate, q))
			}
		}
		let left = Set(deciding(store, repoId))
		for one in proposed where left.contains(one.id) {
			said.append("Proposed for memory, waiting for the user in Slyed as d\(one.id): " + one.q)
		}
		tell(session, said)
		return 0
	}

	static func deciding(_ named: [String: String], _ dir: String) -> Int32 {
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		var projects: [Int] = []
		if named["all"] != nil {
			projects = drafting(store)
		} else if let top = target(named, dir), top != "global", let project = Index.project(store, top) {
			projects = [project]
		}
		let left = projects.reduce(0) { $0 + deciding(store, $1).count }
		Base.say("drafts: \(left) left for the user")
		return 0
	}

	static func deciding(_ store: Store, _ project: Int) -> [Int] {
		let top = place(store, project)
		let annulled = Index.graph().map { challenging(store, $0, project) } ?? []
		let waiting = drafted(store, project, "waiting").filter { $0.row.text(11).isEmpty }
		guard !waiting.isEmpty else { return annulled }
		var near: [Int: [Hit]] = [:]
		var lines: [String] = []
		for found in waiting {
			let row = found.row
			let hits = rank(store, [Bank(project)], row.text(1) + " " + row.text(2), depth: 1, top: 5, limit: 20)
			near[row.int(0)] = hits
			store.exec("UPDATE memory_candidates SET near = ? WHERE project_id = ? AND id = ?", [hits.map { "{\"ref\":" + enc($0.ref) + ",\"q\":" + enc($0.row.q) + "}" }.joined(separator: "\n"), project, row.int(0)])
			lines.append("{\"id\":\(row.int(0)),\"q\":" + enc(row.text(1)) + ",\"a\":" + enc(row.text(2)) + ",\"c\":" + enc(row.text(3)) + ",\"near\":[" + hits.map { "{\"ref\":" + enc($0.ref) + ",\"q\":" + enc($0.row.q) + ",\"a\":" + enc($0.row.a) + "}" }.joined(separator: ",") + "]}")
		}
		var verdicts: [Int: Json] = [:]
		let held = NSLock()
		parallel(chunks(lines, 8).map { "TASK: DRAFTS\nPROJECT: \(repo(top))\n\nDRAFTS:\n" + $0.joined(separator: "\n") + "\n" }) { _, out in
			held.lock()
			for verdict in array(out) {
				if let id = verdict["id"] as? Int {
					verdicts[id] = verdict
				}
			}
			held.unlock()
		}
		var left = annulled
		for found in waiting {
			let id = found.row.int(0)
			guard !store.rows("SELECT 1 FROM memory_candidates WHERE project_id = ? AND id = ? AND status = 'waiting'", [project, id]).isEmpty else { continue }
			let verdict = verdicts[id]
			let why = (verdict?["why"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
			let ref = verdict?["ref"] as? String ?? ""
			var code: Int32 = 1
			var note = why.isEmpty ? (verdict == nil ? "the model gave no answer" : "the model was not certain") : why
			if verdict?["certain"] as? Bool == true {
				switch verdict?["verdict"] as? String {
				case "accept": code = decide("accept", ["d\(id)", "--store", top], top)
				case "reject" where !why.isEmpty: code = decide("reject", ["d\(id)", "--store", top, "--why", why], top)
				case "supersede" where near[id]?.contains(where: { $0.ref == ref }) == true: code = decide("supersede", ["d\(id)", ref, "--store", top], top)
				default: break
				}
				if code != 0, verdict?["verdict"] as? String != "undecided" {
					note = "the model's verdict could not be applied: " + note
				}
			}
			if code != 0 {
				store.exec("UPDATE memory_candidates SET reason = ? WHERE project_id = ? AND id = ?", [note, project, id])
				left.append(id)
			}
		}
		return left
	}

	static func automatic(_ store: Store, _ project: Int) -> Bool {
		store.rows("SELECT auto FROM memory_modes WHERE project_id = ?", [project]).first?.int(0) == 1
	}

	static func pending(_ named: [String: String], _ dir: String) -> (root: String, store: Store, project: Int)? {
		guard let top = target(named, dir), top != "global", let store = Index.open(), let project = Index.project(store, top, create: true) else { return nil }
		return (top, store, project)
	}

	static func drafted(_ store: Store, _ project: Int, _ wanted: String) -> [(top: String, row: [Any?])] {
		let top = place(store, project)
		return store.rows("SELECT id, q, a, c, k, session, transcript, turn, near, status, ref, reason, at, decided_at, graph, decision FROM memory_candidates WHERE project_id = ? AND (? = '' OR status = ?) ORDER BY status != 'waiting', id DESC", [project, wanted, wanted]).filter { !Consent.ruled(top, "draft", "d\($0.int(0))", "memory") }.map { (top, $0) }
	}

	static func drafting(_ store: Store) -> [Int] {
		store.rows("SELECT DISTINCT project_id FROM memory_candidates ORDER BY project_id").map { $0.int(0) }
	}

	static func draft(_ top: String, _ row: [Any?]) -> String {
		"{\"id\":\(row.int(0)),\"store\":" + enc(top) + ",\"q\":" + enc(row.text(1)) + ",\"a\":" + enc(row.text(2)) + ",\"c\":" + enc(row.text(3)) + ",\"k\":[" + row.text(4).split(separator: ",").map { enc(String($0)) }.joined(separator: ",") + "],\"graph\":" + enc(row.text(14)) + ",\"decision\":" + enc(row.text(15)) + ",\"session\":" + enc(row.text(5)) + ",\"transcript\":" + enc(row.text(6)) + ",\"turn\":" + enc(row.text(7)) + ",\"near\":" + enc(row.text(8)) + ",\"status\":" + enc(row.text(9)) + ",\"ref\":" + enc(row.text(10)) + ",\"reason\":" + enc(row.text(11)) + ",\"at\":" + enc(row.text(12)) + ",\"decided_at\":" + enc(row.text(13)) + "}"
	}

	public static func candidates(_ store: Store) -> [String] {
		drafting(store).flatMap { project in drafted(store, project, "").map { draft($0.top, $0.row) } }
	}

	static func candidates(_ args: [String], _ dir: String) -> Int32 {
		let (named, _) = options(args)
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		var projects: [Int] = []
		if named["all"] != nil {
			projects = drafting(store)
		} else if let top = target(named, dir), top != "global", let project = Index.project(store, top) {
			projects = [project]
		}
		let wanted = named["status"] ?? ""
		for project in projects {
			for found in drafted(store, project, wanted) {
				if named["json"] != nil || isatty(1) == 0 {
					Base.say(draft(found.top, found.row))
				} else {
					let row = found.row
					Base.say("d\(row.int(0))  \(row.text(9))\(row.text(10).isEmpty ? "" : " " + row.text(10))  \(repo(found.top))  \(row.text(3).isEmpty ? "-" : row.text(3))\n  Q  \(row.text(1))\n  A  \(row.text(2))" + (row.text(11).isEmpty ? "" : "\n  why  " + row.text(11)) + "\n")
				}
			}
		}
		return 0
	}

	static func decide(_ verb: String, _ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard let id = rest.first.flatMap({ Int($0.hasPrefix("d") ? String($0.dropFirst()) : $0) }), let found = pending(named, dir), let held = found.store.rows("SELECT q, a, c, k, session, status, ref, graph, decision, turn, transcript FROM memory_candidates WHERE project_id = ? AND id = ?", [found.project, id]).first else { return Base.fail("usage: slyed memory accept|edit <d<id>> [--q text] [--a text] [--c domain] [--graph kind] [--decision kind] [--k tag,tag]|reject <d<id>> [--why text]|supersede <d<id>> <ref> [--store repo]", 2) }
		if let c = named["c"], !c.isEmpty, !domains.contains(c) { return Base.fail("memory: the domain is one of " + domains.joined(separator: ", ")) }
		if let graph = named["graph"], !graphs.contains(graph) { return Base.fail("memory: the graph is one of " + graphs.joined(separator: ", ")) }
		if let decision = named["decision"], !decision.isEmpty, !decisions.contains(decision) { return Base.fail("memory: the decision is one of " + decisions.joined(separator: ", ")) }
		let (top, store, project) = found
		let at = Bank(project)
		let status = held.text(5)
		let ref = held.text(6)
		var q = named["q"].flatMap { $0.isEmpty ? nil : $0 } ?? held.text(0)
		if !q.hasSuffix("?") { q += "?" }
		let a = named["a"].flatMap { $0.isEmpty ? nil : $0 } ?? held.text(1)
		let c = named["c"] ?? held.text(2)
		let k = named["k"].map { tags($0) } ?? held.text(3).split(separator: ",").map(String.init)
		let graph = named["graph"] ?? held.text(7)
		let decision = named["decision"] ?? held.text(8)
		let written = !ref.isEmpty && ["auto", "accepted", "superseded"].contains(status)
		var record: Json = ["q": q, "a": a, "k": k, "graph": graph, "decision": decision]
		if !c.isEmpty { record["c"] = c }
		if !held.text(9).isEmpty {
			record["turn"] = held.text(9)
			record["transcript"] = held.text(10)
		}
		func settle(_ status: String, _ ref: String, _ reason: String) {
			store.exec("UPDATE memory_candidates SET q = ?, a = ?, c = ?, k = ?, graph = ?, decision = ?, status = ?, ref = ?, reason = ?, decided_at = ? WHERE project_id = ? AND id = ?", [q, a, c, k.joined(separator: ","), graph, decision, status, ref, reason, now(), project, id])
		}
		if held.text(4) == "challenge", status == "waiting", verb == "accept" || verb == "reject" {
			guard verb == "accept" else {
				settle("rejected", ref, named["why"] ?? "")
				Base.say("Rejected: d\(id) " + q)
				return 0
			}
			guard update([ref, "--store", ref.hasPrefix("g") ? "global" : top, "--q", q, "--a", a, "--c", c, "--graph", graph, "--decision", decision, "--k", k.joined(separator: ",")], dir) == 0 else { return 1 }
			settle("accepted", String(ref.prefix(1)) + hash(q, a), "")
			return 0
		}
		switch verb {
		case "accept", "edit":
			if written {
				guard update([ref, "--store", top, "--q", q, "--a", a, "--c", c, "--graph", graph, "--decision", decision, "--k", k.joined(separator: ",")], dir) == 0 else { return 1 }
				settle(status, at.mark + hash(q, a), "")
				return 0
			}
			guard verb == "accept" else {
				settle(status, ref, "")
				Base.say("Edited: d\(id) " + q)
				return 0
			}
			let said = append(store, at, [record], repo(top), held.text(4))
			settle("accepted", at.mark + hash(q, a), "")
			(said.isEmpty ? ["memory: " + at.mark + hash(q, a) + " is already held"] : said).forEach(Base.say)
			return 0
		case "reject":
			let why = named["why"] ?? ""
			if written {
				guard drop([ref, "--store", top, "--why", why.isEmpty ? "rejected in review" : why], dir) == 0 else { return 1 }
			}
			settle("rejected", "", why)
			Base.say("Rejected: d\(id) " + q)
			return 0
		case "supersede":
			guard rest.count > 1, let old = locate(store, rest[1], [at]) else { return Base.fail("memory: no record \(rest.count > 1 ? rest[1] : "") to supersede in \(repo(top))") }
			if written {
				guard update([ref, "--store", top, "--q", q, "--a", a, "--c", c, "--graph", graph, "--decision", decision, "--k", k.joined(separator: ",")], dir) == 0 else { return 1 }
			} else {
				append(store, at, [record], repo(top), held.text(4)).forEach(Base.say)
			}
			guard let new = store.rows("SELECT \(Row.columns) FROM memory_records WHERE project_id = ? AND n = ?", [project, hash(q, a)]).first.map({ Row($0) }), new.id != old.id else { return Base.fail("memory: \(at.mark + hash(q, a)) cannot replace \(old.ref)") }
			let done = store.transaction {
				store.exec("UPDATE memory_records SET replaced_by = ? WHERE id = ?", [new.id, old.id])
				store.exec("DELETE FROM search WHERE kind = 'record' AND ref = ?", [String(old.id)])
				touch(store, project)
			}
			guard done else { return Base.fail("memory: cannot mark \(old.ref) as replaced") }
			var gone = old
			gone.replaced = new.id
			mirror(store, [gone, new])
			settle("superseded", new.ref, "supersedes " + old.ref)
			Base.say("Superseded: " + old.ref + " -> " + new.ref)
			return 0
		default:
			return Base.fail(usage, 2)
		}
	}

	static func auto(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard let found = pending(named, dir) else { return Base.fail("memory: not in a git repo; pass --store <repo root>") }
		let (top, store, project) = found
		if let wanted = rest.first {
			guard ["on", "off"].contains(wanted) else { return Base.fail("usage: slyed memory auto [on|off] [--store repo]", 2) }
			store.exec("INSERT INTO memory_modes (project_id, auto, at) VALUES (?, ?, ?) ON CONFLICT (project_id) DO UPDATE SET auto = excluded.auto, at = excluded.at", [project, wanted == "on", now()])
		}
		Base.say("memory: auto " + (automatic(store, project) ? "on" : "off") + " for " + repo(top) + (automatic(store, project) ? ", a lesson the judge is certain of is written at once and kept for review" : ", a lesson the cheapest model is not certain of waits for accept or reject"))
		return 0
	}

	static func stamped(_ name: String) -> String {
		let path = state + "/" + name + "/" + ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression)
		try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
		return path
	}

	static func chunks(_ lines: [String], _ size: Int) -> [[String]] {
		stride(from: 0, to: lines.count, by: size).map { Array(lines[$0..<Swift.min($0 + size, lines.count)]) }
	}

	static func review(_ args: [String], _ dir: String) -> Int32 {
		guard let store = Index.open(), let top = target(["store": args.first ?? ""], dir), let at = bank(store, top, create: false) else { return Base.fail("memory: no store at \(args.first ?? dir)") }
		let folder = stamped("review")
		let all = rows(store, at).sorted { ($0.c ?? "", $0.k.sorted().first ?? "", $0.t) < ($1.c ?? "", $1.k.sorted().first ?? "", $1.t) }
		Base.write(folder + "/before.jsonl", all.map(\.text).joined(separator: "\n") + (all.isEmpty ? "" : "\n"))
		let lines = all.map { "{\"n\":" + enc($0.n) + ",\"t\":" + enc(String($0.t.prefix(10))) + ",\"q\":" + enc($0.q) + ",\"a\":" + enc($0.a) + "}" }
		Base.say("review: \(lines.count) rows of \(repo(top)), run \(folder)")
		let parts = chunks(lines, 30)
		let named = repo(top)
		var verdicts: [String: Json] = [:]
		var unanswered = 0
		let held = NSLock()
		parallel(parts.map { "TASK: REVIEW\nPROJECT: \(named)\n\nROWS:\n" + $0.joined(separator: "\n") + "\n" }) { _, out in
			held.lock()
			if out == nil {
				unanswered += 1
			}
			for verdict in array(out) {
				if let n = verdict["n"] as? String {
					verdicts[n] = verdict
				}
			}
			held.unlock()
		}
		Base.write(folder + "/verdicts.json", Base.text(verdicts))
		var dropped = ""
		let current = rows(store, at)
		var kept: [Row] = []
		for row in current {
			guard let verdict = verdicts[row.n] else {
				kept.append(row)
				continue
			}
			if let why = verdict["drop"] as? String {
				dropped += String(row.text.dropLast()) + ",\"drop\":" + enc(why) + "}\n"
				continue
			}
			var next = row
			if verdict["certain"] as? Bool == true, let q = verdict["q"] as? String, let a = verdict["a"] as? String, !q.isEmpty, !a.isEmpty {
				next.q = q
				next.a = a
				next.c = (verdict["c"] as? String).flatMap { domains.contains($0) ? $0 : nil } ?? row.c
				next.k = verdict["k"] == nil ? row.k : tags(verdict["k"])
				next.n = hash(q, a)
			}
			if let graph = verdict["graph"] as? String, graphs.contains(graph) {
				next.graph = graph
			}
			if let decision = verdict["decision"] as? String, decisions.contains(decision) {
				next.decision = decision
			}
			kept.append(next)
		}
		var unique: [String: Row] = [:]
		for row in kept where unique[row.n] == nil {
			unique[row.n] = row
		}
		let ids = Set(unique.values.map(\.id))
		let before = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0.text) })
		let changed = unique.values.filter { $0.text != before[$0.id] }
		let done = store.transaction {
			for row in current where !ids.contains(row.id) {
				store.exec("DELETE FROM memory_records WHERE id = ?", [row.id])
				store.exec("DELETE FROM search WHERE kind = 'record' AND ref = ?", [String(row.id)])
				store.exec("DELETE FROM links WHERE source_kind = 'record' AND source_id = ?", [row.id])
			}
			for row in changed {
				store.exec("UPDATE memory_records SET n = 'x' || id WHERE id = ?", [row.id])
			}
			for row in changed {
				store.exec("UPDATE memory_records SET n = ?, q = ?, a = ?, c = ?, k = ?, graph = ?, decision = ?, linked_at = '' WHERE id = ?", [row.n, row.q, row.a, row.c ?? "", row.k.joined(separator: ","), row.graph, row.decision, row.id])
				reindex(store, row)
			}
			touch(store, at.project)
		}
		Base.write(folder + "/dropped.jsonl", dropped)
		guard done else { return 1 }
		Index.graph()?.write(drop: [Drop(sourceKind: "record", sources: current.filter { !ids.contains($0.id) }.map(\.id))])
		mirror(store, current.filter { !ids.contains($0.id) }, gone: true)
		mirror(store, Array(changed))
		vectorize(store, at)
		Base.say("review: \(current.count) rows before, \(unique.count) after, \(dropped.split(separator: "\n").count) dropped into \(folder)/dropped.jsonl, \(unanswered) batches unanswered")
		return 0
	}

	static func classify(_ args: [String], _ dir: String) -> Int32 {
		guard let store = Index.open(), let top = target(["store": args.first ?? ""], dir), let at = bank(store, top, create: false) else { return Base.fail("memory: no store at \(args.first ?? dir)") }
		let lines = rows(store, at).filter { $0.c == nil }.map { "{\"n\":" + enc($0.n) + ",\"q\":" + enc($0.q) + ",\"a\":" + enc(String($0.a.prefix(500))) + "}" }
		Base.say("classify: \(lines.count) rows of \(repo(top))")
		var found: [String: Json] = [:]
		let held = NSLock()
		parallel(chunks(lines, 40).map { "TASK: CLASSIFY\n\nROWS:\n" + $0.joined(separator: "\n") + "\n" }) { _, out in
			held.lock()
			for entry in array(out) {
				if let n = entry["n"] as? String {
					found[n] = entry
				}
			}
			held.unlock()
		}
		var left = 0
		var sorted: [Row] = []
		let done = store.transaction {
			for row in rows(store, at) where row.c == nil {
				guard let entry = found[row.n] else {
					left += 1
					continue
				}
				var next = row
				next.c = (entry["c"] as? String).flatMap { domains.contains($0) ? $0 : nil }
				next.k = tags(entry["k"])
				store.exec("UPDATE memory_records SET c = ?, k = ? WHERE id = ?", [next.c ?? "", next.k.joined(separator: ","), next.id])
				reindex(store, next)
				sorted.append(next)
				if next.c == nil {
					left += 1
				}
			}
			touch(store, at.project)
		}
		guard done else { return 1 }
		mirror(store, sorted)
		Base.say("classify: \(left) rows still without a domain")
		return 0
	}

	static func harvest(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard !rest.isEmpty else { return Base.fail("usage: slyed memory harvest [--grep regexp] <transcript.jsonl|dir>...", 2) }
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		let fm = FileManager.default
		try? fm.createDirectory(atPath: state, withIntermediateDirectories: true)
		let done = Set(Base.read(state + "/harvested").split(separator: "\n").map(String.init))
		var files: [String] = []
		for given in rest.map(absolute) {
			var isDir: ObjCBool = false
			if fm.fileExists(atPath: given, isDirectory: &isDir), isDir.boolValue {
				files += ((try? fm.contentsOfDirectory(atPath: given)) ?? []).filter { $0.hasSuffix(".jsonl") }.map { given + "/" + $0 }
			} else {
				files.append(given)
			}
		}
		let all = files.flatMap { exchanges($0, named["grep"] ?? "") }.filter { !done.contains($0["id"] as? String ?? "") }
		Base.say("harvest: \(all.count) exchanges")
		guard !all.isEmpty else { return 0 }
		let parts = stride(from: 0, to: all.count, by: batch).map { Array(all[$0..<Swift.min($0 + batch, all.count)]) }
		var inputs: [String] = []
		for part in parts {
			let cwd = part.first?["cwd"] as? String ?? dir
			let words = String(part.map { ($0["prompt"] as? String ?? "") + " " + String(($0["prev"] as? String ?? "").suffix(400)) }.joined(separator: "\n").prefix(6000))
			let near = rank(store, scope(store, [:], cwd), words, depth: 1, top: 8, limit: 24).map { "{\"ref\":" + enc($0.ref) + ",\"q\":" + enc($0.row.q) + "}" }.joined(separator: "\n")
			let body = part.map { "{\"id\":" + enc($0["id"] as? String) + ",\"project\":" + enc($0["cwd"] as? String) + ",\"assistant_before\":" + enc($0["prev"] as? String) + ",\"user\":" + enc($0["prompt"] as? String) + "}" }.joined(separator: "\n")
			inputs.append("TASK: EXCHANGES\n\nNEAREST RECORDS:\n\(near.isEmpty ? "none" : near)\n\nEXCHANGES:\n\(body)\n")
		}
		var failed = 0
		var written = 0
		let held = NSLock()
		parallel(inputs) { at, out in
			guard out != nil else {
				held.lock()
				failed += 1
				held.unlock()
				return
			}
			let part = parts[at]
			var byRoot: [String: [Json]] = [:]
			for record in array(out) where record["certain"] as? Bool == true {
				guard let from = part.first(where: { $0["id"] as? String == record["from"] as? String }), let cwd = from["cwd"] as? String, let top = root(cwd) else { continue }
				var carried = record
				carried["s"] = from["s"]
				byRoot[top, default: []].append(carried)
			}
			held.lock()
			var said: [String] = []
			for (top, records) in byRoot {
				if let project = Index.project(store, top, create: true) {
					said += append(store, Bank(project), records, tag(top), nil)
				}
			}
			Base.write(state + "/harvested", Base.read(state + "/harvested") + part.compactMap { $0["id"] as? String }.joined(separator: "\n") + "\n")
			said.forEach(Base.say)
			written += said.count
			held.unlock()
		}
		Base.say("harvest: done, \(written) records written, \(failed) batches failed")
		return failed == 0 ? 0 : 1
	}

	static func restore(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		let dry = named["dry"] != nil
		var tops = rest.isEmpty ? Consent.projects(store) : []
		for given in rest {
			guard let top = root(absolute(given)) else {
				Base.say("restore: \(given) is not in a git repo, skipped")
				continue
			}
			tops.append(top)
		}
		let file = ".claude/memory.jsonl"
		for top in tops {
			let label = tag(top)
			guard Consent.root(top) == top else {
				Base.say("restore: \(label) is a worktree, its records belong to \(tag(Consent.root(top) ?? top)), skipped")
				continue
			}
			guard Consent.allows(top, "memory") else {
				Base.say("restore: memory is off for \(label), skipped; slyed project on memory turns it on")
				continue
			}
			let commit = Base.run("/usr/bin/git", ["-C", top, "log", "--all", "--diff-filter=AM", "--format=%H", "-n", "1", "--", file]).out.trimmingCharacters(in: .whitespacesAndNewlines)
			let old = commit.isEmpty ? nil : Base.run("/usr/bin/git", ["-C", top, "show", commit + ":" + file])
			guard let old, old.code == 0 else {
				Base.say("restore: \(label) holds no \(file) in any ref, skipped")
				continue
			}
			let project = Index.project(store, top, create: !dry)
			guard dry || project != nil else { return Base.fail("memory: no store for \(top)") }
			let indexed = project.map { !store.rows("SELECT 1 FROM files WHERE project_id = ? LIMIT 1", [$0]).isEmpty } ?? false
			var carry: [Json] = []
			var seen: Set<String> = []
			var read = 0
			var held = 0
			var unusable = 0
			var replaced = 0
			var gone = 0
			for line in old.out.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).isEmpty {
				read += 1
				guard let entry = Base.parse(String(line)), var q = entry["q"] as? String, let a = entry["a"] as? String, !q.isEmpty, !a.isEmpty else {
					unusable += 1
					continue
				}
				if !q.hasSuffix("?") { q += "?" }
				let n = hash(q, a)
				guard seen.insert(n).inserted, project.map({ store.rows("SELECT 1 FROM memory_records WHERE project_id = ? AND n = ?", [$0, n]).isEmpty }) ?? true else {
					held += 1
					continue
				}
				guard !["superseded", "superseded_at", "replaced", "replaced_by"].contains(where: { key in entry[key].map { !($0 is NSNull) && ($0 as? NSNumber)?.boolValue != false } ?? false }) else {
					replaced += 1
					continue
				}
				let found = mentions(q + "\n" + a, top)
				let files = found.paths.filter { Parse.language($0) != nil } + ((entry["f"] as? [String]) ?? []).filter { $0 != file }
				let symbols = indexed ? found.names.filter(\.code).map(\.name) : []
				let alive = files.contains { path in exists(top + "/" + path) || !store.rows("SELECT 1 FROM files WHERE project_id = ?1 AND (path = ?2 OR substr(path, -length(?2) - 1) = '/' || ?2) LIMIT 1", [project, path]).isEmpty }
					|| symbols.contains { name in !store.rows("SELECT 1 FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.name = ? AND s.kind IN (\(Index.named)) LIMIT 1", [project, name]).isEmpty }
				guard alive || (files.isEmpty && symbols.isEmpty) else {
					gone += 1
					continue
				}
				var one: Json = ["q": q, "a": a]
				for key in ["t", "k", "c"] { one[key] = entry[key] }
				carry.append(one)
			}
			var kept = carry.count
			if !dry, let project { kept = append(store, Bank(project), carry, repo(top), nil).count }
			Base.say("restore: \(dry ? "dry run, " : "")\(label)  \(commit.prefix(8))  read \(read), kept \(kept), dropped \(replaced + gone) (\(replaced) superseded, \(gone) naming nothing that exists), already held \(held), unusable \(unusable)")
		}
		return 0
	}

	struct Link: Hashable {
		let kind: String
		let target: String
		let path: String
	}

	static func mentions(_ text: String, _ root: String) -> (paths: [String], routes: [String], names: [(name: String, container: String?, code: Bool)], tasks: [Int], shas: [String], boxes: [(kind: String, id: String)]) {
		var quoted: Set<String> = []
		for (at, part) in text.components(separatedBy: "`").enumerated() where at % 2 == 1 {
			quoted.insert(part.trimmingCharacters(in: .whitespaces))
		}
		func shaped(_ word: String) -> Bool {
			word.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil
		}
		func hump(_ word: String) -> Bool {
			zip(word, word.dropFirst()).contains { $0.isLowercase && $1.isUppercase }
		}
		var paths: [String] = []
		var routes: [String] = []
		var names: [(name: String, container: String?, code: Bool)] = []
		var tasks: [Int] = []
		var shas: [String] = []
		let lower = text.lowercased()
		var boxes: [(kind: String, id: String)] = []
		for found in lower.matches(of: #/\b(plan|spec)\s+#?(\d+)\b/#) {
			boxes.append((String(found.1), String(found.2)))
		}
		for found in lower.matches(of: #/\b(architecture|design) box\b/#) {
			boxes.append((String(found.1), Boxes.only))
		}
		let split = CharacterSet(charactersIn: "`'\"()[],;<>|=*!?&+").union(.whitespacesAndNewlines)
		for sentence in text.replacingOccurrences(of: "[.?!:]\\s+", with: "\n", options: .regularExpression).components(separatedBy: "\n") {
			for raw in sentence.components(separatedBy: split) where !raw.isEmpty {
				let token = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".:,"))
				guard token.count >= 3 else { continue }
				if token.hasPrefix("#"), let id = Int(token.dropFirst()) {
					tasks.append(id)
					continue
				}
				if token.range(of: "^[0-9a-f]{7,40}$", options: .regularExpression) != nil, token.contains(where: \.isLetter), token.contains(where: \.isNumber) {
					shas.append(token)
					continue
				}
				let local = token.hasPrefix(root + "/") ? String(token.dropFirst(root.count + 1)) : token
				if local.hasPrefix("/") {
					if local.range(of: "^(/[A-Za-z0-9_:{}.-]+)+/?$", options: .regularExpression) != nil, local.contains(where: \.isLetter) {
						let route = local.replacingOccurrences(of: "\\{([A-Za-z0-9_]+)\\}", with: ":$1", options: .regularExpression)
						routes.append(route.hasSuffix("/") ? String(route.dropLast()) : route)
					}
					continue
				}
				let plain = String(local.split(separator: ":").first ?? "")
				if plain.contains("/") {
					if plain.range(of: "^(\\./)?[A-Za-z0-9_.@-]+(/[A-Za-z0-9_.@-]+)+/?$", options: .regularExpression) != nil {
						var path = plain.hasPrefix("./") ? String(plain.dropFirst(2)) : plain
						if path.hasSuffix("/") { path.removeLast() }
						paths.append(path)
					}
					continue
				}
				if plain.range(of: "^[A-Za-z0-9_-]+\\.[A-Za-z]{1,5}$", options: .regularExpression) != nil, Parse.language(plain) != nil {
					paths.append(plain)
				}
				let parts = plain.components(separatedBy: ".")
				guard parts.count <= 2, parts.allSatisfy(shaped), let name = parts.last, name.count >= 4 else { continue }
				let container = parts.count == 2 ? parts[0] : nil
				let pascal = (name.first?.isUppercase ?? false) && name.dropFirst().contains(where: \.isLowercase)
				let code = name.contains("_") || hump(name) || container != nil || quoted.contains(token) || quoted.contains(plain)
				if code || pascal {
					names.append((name, container, code))
				}
			}
		}
		return (paths, routes, names, tasks, shas, boxes)
	}

	static func link(_ root: String, _ store: Store, _ project: Int, all: Bool = false) -> (records: Int, linked: Int, kinds: [String: Int]) {
		let closed = isolated(store, project) || isolated(store, nil)
		let current = store.rows("SELECT \(Row.columns), linked_at FROM memory_records WHERE (project_id = ? OR project_id IS NULL) AND replaced_by IS NULL", [project]).map { (row: Row($0), fresh: $0.text(13).isEmpty) }.filter { $0.row.project == project || !closed }
		let todo = current.filter { all || $0.fresh || $0.row.project == nil }.map(\.row)
		let read = current.filter { all || $0.fresh }.count
		guard !todo.isEmpty else { return (0, 0, [:]) }
		let found = Dictionary(uniqueKeysWithValues: todo.map { ($0.id, mentions($0.q + "\n" + $0.a, root)) })
		var full: [String: String] = [:]
		let candidates = Array(Set(found.values.flatMap(\.shas)))
		if !candidates.isEmpty {
			let checked = Base.run("/usr/bin/git", ["-C", root, "cat-file", "--batch-check"], input: candidates.joined(separator: "\n") + "\n").out.split(separator: "\n")
			for (at, line) in checked.enumerated() where at < candidates.count {
				let parts = line.split(separator: " ")
				if parts.count == 3, parts[1] == "commit" {
					full[candidates[at]] = String(parts[0])
				}
			}
		}
		let tasks = Set(store.rows("SELECT id FROM tasks WHERE project_id = ?", [project]).map { $0.int(0) })
		var sessions: [String: [Int]] = [:]
		for held in Tasks.sessions(project) {
			sessions[held.session, default: []].append(held.task)
		}
		let graph = Index.graph()
		let boxed = Set(graph?.rows("SELECT kind || ':' || id FROM nodes WHERE project = $1::int AND kind IN ('architecture', 'design', 'plan', 'spec') AND attrs ->> 'text' IS NOT NULL", [project]).map { $0.text(0) } ?? [])
		var turned: [Int: [String]] = [:]
		for row in todo where graph != nil {
			guard let turn = store.rows("SELECT transcript, turn FROM memory_candidates WHERE ref = ? AND turn != '' AND transcript != '' ORDER BY id DESC LIMIT 1", [row.ref]).first, exists(turn.text(0)) else { continue }
			turned[row.id] = edited(turn.text(0), turn.text(1), root)
		}
		var cache: [String: [Link]] = [:]
		func held(_ key: String, _ make: () -> [Link]) -> [Link] {
			if let known = cache[key] { return known }
			let made = make()
			cache[key] = made
			return made
		}
		func file(_ path: String) -> [Link] {
			held("f\t" + path) {
				var hits = store.rows("SELECT path FROM files WHERE project_id = ? AND path = ?", [project, path])
				if hits.isEmpty { hits = store.rows("SELECT path FROM files WHERE project_id = ? AND path LIKE '%/' || ? LIMIT 4", [project, path]) }
				if !hits.isEmpty { return hits.count <= 3 ? hits.map { Link(kind: "file", target: $0.text(0), path: $0.text(0)) } : [] }
				guard path.contains("/") else { return [] }
				var dirs = store.rows("SELECT dir FROM dir_uses WHERE project_id = ? AND dir = ?", [project, path])
				if dirs.isEmpty { dirs = store.rows("SELECT dir FROM dir_uses WHERE project_id = ? AND dir LIKE '%/' || ? LIMIT 4", [project, path]) }
				return dirs.count <= 3 ? dirs.map { Link(kind: "folder", target: $0.text(0), path: $0.text(0)) } : []
			}
		}
		func symbol(_ name: String, _ container: String?) -> [Link] {
			held("s\t" + name + "\t" + (container ?? "")) {
				let hits = store.rows("SELECT DISTINCT f.path FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ?3 AND s.name = ?1 AND s.kind IN (\(Index.named)) AND (CAST(?2 AS text) IS NULL OR s.container = ?2) LIMIT 4", [name, container, project])
				return hits.count <= 3 ? hits.map { Link(kind: "symbol", target: name, path: $0.text(0)) } : []
			}
		}
		func route(_ route: String) -> [Link] {
			held("r\t" + route) {
				var segments = route.split(separator: "/").map(String.init)
				var tries = ["/" + segments.joined(separator: "/")]
				while segments.count > 2 {
					segments.removeFirst()
					tries.append("/" + segments.joined(separator: "/"))
				}
				for value in tries {
					let hits = store.rows("SELECT DISTINCT f.path FROM literals l JOIN files f ON f.id = l.file_id WHERE f.project_id = ? AND l.value = ? LIMIT 4", [project, value])
					if !hits.isEmpty { return hits.count <= 3 ? hits.map { Link(kind: "route", target: route, path: $0.text(0)) } : [] }
				}
				return []
			}
		}
		var kinds: [String: Int] = [:]
		var linked = 0
		let stamp = now()
		var edges: [GraphEdge] = []
		var touches: [GraphEdge] = []
		store.transaction {
			for row in todo {
				let seen = found[row.id]!
				var links: Set<Link> = []
				seen.paths.forEach { links.formUnion(file($0).filter { !Consent.ruled(root, "path", $0.path, "memory") }) }
				seen.routes.forEach { links.formUnion(route($0)) }
				let named = Set(links.filter { $0.kind == "file" }.map(\.path))
				seen.names.forEach { found in links.formUnion(symbol(found.name, found.container).filter { found.code || named.contains($0.path) }) }
				for id in seen.tasks + (row.s.flatMap { sessions[$0] } ?? []) where tasks.contains(id) {
					links.insert(Link(kind: "task", target: String(id), path: ""))
				}
				for sha in seen.shas {
					if let commit = full[sha] { links.insert(Link(kind: "commit", target: commit, path: "")) }
				}
				store.exec("DELETE FROM links WHERE project_id = ? AND source_kind = 'record' AND source_id = ?", [project, row.id])
				store.many("INSERT INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, at) VALUES (?, 'record', ?, 'mentions', ?, ?, ?, ?) ON CONFLICT DO NOTHING", links.map { [project, row.id, $0.kind, $0.target, $0.path, stamp] })
				edges += links.map { GraphEdge(project, "record", row.id, "mentions", $0.kind, $0.target, path: $0.path, at: stamp) }
				var touched = links.filter { ["file", "symbol", "task", "commit"].contains($0.kind) }
				for path in turned[row.id] ?? [] {
					touched.formUnion(file(path).filter { $0.kind == "file" })
				}
				touches += touched.map { GraphEdge(project, "record", row.id, "touches", $0.kind, $0.target, path: $0.path, at: stamp) }
				touches += seen.boxes.filter { boxed.contains($0.kind + ":" + $0.id) }.map { GraphEdge(project, "record", row.id, "touches", $0.kind, $0.id, at: stamp) }
				store.exec("UPDATE memory_records SET linked_at = ? WHERE id = ?", [stamp, row.id])
				if !links.isEmpty { linked += 1 }
				Set(links.map(\.kind)).forEach { kinds[$0, default: 0] += 1 }
			}
		}
		if let graph {
			graph.write(drop: [Drop(project, sourceKind: "record", sources: todo.map(\.id), rels: ["mentions", "touches"])], add: edges + touches)
			mirror(store, graph, todo, at: project)
		}
		return (read, linked, kinds)
	}

	static func linking(_ done: (records: Int, linked: Int, kinds: [String: Int])) -> String {
		"memory: \(done.records) records read, \(done.linked) linked" + (done.kinds.isEmpty ? "" : ", records per kind: " + done.kinds.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
	}

	static func linked(_ store: Store, _ project: Int, _ banks: [Bank], paths: [String] = [], symbols: [String] = [], task: Int? = nil, top: Int = 8) -> [Hit] {
		func marks(_ count: Int) -> String { Array(repeating: "?", count: count).joined(separator: ", ") }
		var clauses: [String] = []
		var args: [Any?] = []
		if !paths.isEmpty {
			clauses.append("l.path IN (\(marks(paths.count)))")
			args += paths.map { $0 as Any? }
		}
		if !symbols.isEmpty {
			clauses.append("(l.target_kind = 'symbol' AND l.target IN (\(marks(symbols.count))))")
			args += symbols.map { $0 as Any? }
		}
		if let task {
			clauses.append("(l.target_kind = 'task' AND l.target = ?)")
			args.append(String(task))
		}
		guard !clauses.isEmpty, !banks.isEmpty else { return [] }
		let owned = "(" + banks.map { _ in "r.project_id IS NOT DISTINCT FROM ?" }.joined(separator: " OR ") + ")"
		let owners = banks.map { $0.project as Any? }
		var values: [Any?] = [project]
		values += owners
		values += args
		values.append(top)
		let direct = store.rows("SELECT r.id, sum(x.n), string_agg(x.v, ',') FROM (SELECT l.source_id AS id, l.target_kind || ' ' || l.target AS v, count(*) AS n FROM links l JOIN memory_records r ON r.id = l.source_id WHERE l.project_id = ? AND l.source_kind = 'record' AND r.replaced_by IS NULL AND \(owned) AND (\(clauses.joined(separator: " OR "))) GROUP BY l.source_id, l.target_kind, l.target) x JOIN memory_records r ON r.id = x.id GROUP BY r.id ORDER BY sum(x.n) DESC, r.t DESC LIMIT ?", values)
		guard !direct.isEmpty else { return [] }
		let ids = direct.map { $0.int(0) }
		var next: [Any?] = [project]
		next += owners
		next += ids.map { $0 as Any? }
		var best: [Int: (via: Int, shared: Int)] = [:]
		for row in store.rows("SELECT o.source_id, d.source_id, count(DISTINCT d.target_kind || ' ' || d.target) FROM links d JOIN links o ON o.project_id = d.project_id AND o.target_kind = d.target_kind AND o.target = d.target AND o.source_kind = 'record' AND o.source_id != d.source_id JOIN memory_records r ON r.id = o.source_id WHERE d.project_id = ? AND d.source_kind = 'record' AND r.replaced_by IS NULL AND \(owned) AND d.source_id IN (\(marks(ids.count))) GROUP BY o.source_id, d.source_id", next) where !ids.contains(row.int(0)) && (best[row.int(0)]?.shared ?? 0) < row.int(2) {
			best[row.int(0)] = (row.int(1), row.int(2))
		}
		let near = best.sorted { $0.value.shared != $1.value.shared ? $0.value.shared > $1.value.shared : $0.key < $1.key }
		let held = fetch(store, ids + near.flatMap { [$0.key, $0.value.via] })
		var hits = direct.compactMap { found in held[found.int(0)].map { Hit(row: $0, score: Double(found.int(1)), via: found.text(2)) } }
		hits += near.compactMap { item in held[item.key].map { Hit(row: $0, score: Double(item.value.shared) / Double(item.value.shared + 1) / 2, via: held[item.value.via]?.ref) } }
		return Array(hits.prefix(top))
	}

	static func isolated(_ store: Store, _ project: Int?) -> Bool {
		!store.rows("SELECT 1 FROM memory_private WHERE store = ?", [place(store, project)]).isEmpty
	}

	static func seal(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard let top = target(named, dir), let store = Index.open(), let at = bank(store, top, create: true) else { return Base.fail("memory: not in a git repo; pass --store <repo root|global>") }
		if let wanted = rest.first {
			guard ["on", "off"].contains(wanted) else { return Base.fail("usage: slyed memory private [on|off] [--store repo|global]", 2) }
			if wanted == "on" {
				store.exec("INSERT INTO memory_private (store, at) VALUES (?, ?) ON CONFLICT (store) DO UPDATE SET at = excluded.at", [place(store, at.project), now()])
				let cut = store.rows("SELECT DISTINCT l.project_id, l.source_id FROM links l JOIN memory_records r ON r.id = l.source_id WHERE l.source_kind = 'record' AND r.project_id IS NOT l.project_id AND (r.project_id IS NOT DISTINCT FROM ?1 OR l.project_id IS NOT DISTINCT FROM ?1)", [at.project])
				store.exec("DELETE FROM links WHERE id IN (SELECT l.id FROM links l JOIN memory_records r ON r.id = l.source_id WHERE l.source_kind = 'record' AND r.project_id IS NOT l.project_id AND (r.project_id IS NOT DISTINCT FROM ?1 OR l.project_id IS NOT DISTINCT FROM ?1))", [at.project])
				Index.graph()?.write(drop: Dictionary(grouping: cut, by: { $0.int(0) }).map { Drop($0.key, sourceKind: "record", sources: $0.value.map { $0.int(1) }) })
			} else {
				store.exec("DELETE FROM memory_private WHERE store = ?", [place(store, at.project)])
			}
		}
		Base.say("memory: " + repo(place(store, at.project)) + (isolated(store, at.project) ? " is private, its records link only into its own index and no other store's record links into it" : " is open"))
		return 0
	}

	static func term(_ row: Row) -> String {
		row.q.firstMatch(of: #/^What does (.+) mean/#).map { String($0.1) } ?? row.q
	}

	static func glossary(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
		let banks = scope(store, named, dir)
		guard !banks.isEmpty else { return Base.fail("memory: no store in this repo") }
		let words = rest.joined(separator: " ")
		let found = words.isEmpty ? banks.flatMap { rows(store, $0).filter { $0.c == "glossary" } }.sorted { term($0).lowercased() < term($1).lowercased() } : rank(store, banks, words, c: "glossary", depth: 1).map(\.row)
		if found.isEmpty, named["json"] == nil {
			Base.say("memory: no glossary row, searched " + banks.map { counts(store, $0).trimmingCharacters(in: .whitespaces) }.joined(separator: "; "))
		}
		for row in found {
			Base.say(named["json"] != nil ? "{\"term\":" + enc(term(row)) + ",\"meaning\":" + enc(row.a) + ",\"ref\":" + enc(row.ref) + ",\"store\":" + enc(place(store, row.project)) + "}" : "\(term(row))  \(row.ref)\n  \(row.a)")
		}
		return 0
	}

	static func fingerprint(_ top: String, _ paths: [String]) -> [String] {
		let held = paths.filter { exists(top + "/" + $0) }
		let hashes = held.isEmpty ? [] : Base.run("/usr/bin/git", ["-C", top, "hash-object", "--"] + held).out.split(separator: "\n").map(String.init)
		let found = Dictionary(zip(held, hashes), uniquingKeysWith: { first, _ in first })
		return paths.map { $0 + " " + (found[$0] ?? "missing") }
	}

	static func drift(_ top: String, _ covers: String) -> [String] {
		let was = covers.split(separator: "\n").map(String.init)
		let now = fingerprint(top, was.map { String($0.split(separator: " ")[0]) })
		return zip(was, now).filter { $0 != $1 }.map { String($0.0.split(separator: " ")[0]) }
	}

	static func stale(_ store: Store, _ id: Int, _ on: Bool) {
		guard var row = fetch(store, [id])[id] else { return }
		store.exec("UPDATE memory_proofs SET stale = ? WHERE record_id = ?", [on, id])
		row.k = on ? Array(Set(row.k + ["stale"])).sorted() : row.k.filter { $0 != "stale" }
		store.exec("UPDATE memory_records SET k = ? WHERE id = ?", [row.k.joined(separator: ","), id])
		reindex(store, row)
		touch(store, row.project)
		mirror(store, [row])
	}

	static func verify(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard let top = target(named, dir), top != "global", let store = Index.open(), let at = bank(store, top, create: true), let project = at.project else { return Base.fail("memory: a verification belongs to a repo store; pass --store <repo root>") }
		guard let rule = rest.first else {
			for row in store.rows("SELECT r.id, p.rule, p.what, p.model, p.command, p.covers, p.stale FROM memory_proofs p JOIN memory_records r ON r.id = p.record_id WHERE r.project_id = ? ORDER BY p.rule", [project]) {
				let changed = drift(top, row.text(5))
				let state = row.int(6) == 1 || !changed.isEmpty ? "stale" : "current"
				let ref = fetch(store, [row.int(0)])[row.int(0)]?.ref ?? "-"
				let covers = row.text(5).split(separator: "\n").map { String($0.split(separator: " ")[0]) }
				if named["json"] != nil {
					Base.say(Base.text(["ref": ref, "rule": row.text(1), "what": row.text(2), "model": row.text(3), "check": row.text(4), "covers": covers, "state": state, "changed": changed] as Json))
					continue
				}
				var out = "\(ref)  \(row.text(1))  \(state)\n  \(row.text(2))\n  check  " + (row.text(3).isEmpty ? "" : row.text(3) + ": ") + row.text(4)
				out += "\n  covers  " + covers.joined(separator: ", ")
				if !changed.isEmpty { out += "\n  changed  " + changed.joined(separator: ", ") }
				Base.say(out)
			}
			return 0
		}
		let listed = (named["covers"] ?? "").split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
		let paths = listed.map { path -> String in
			let full = absolute(path)
			return full.hasPrefix(top + "/") ? String(full.dropFirst(top.count + 1)) : path
		}
		guard let what = named["what"], !what.isEmpty, let check = named["check"], !check.isEmpty, !paths.isEmpty else { return Base.fail("usage: slyed memory verify <rule> --what <text> --check <command> --covers <path,path> [--model name] [--store repo]", 2) }
		if let gone = paths.first(where: { !exists(top + "/" + $0) }) { return Base.fail("memory: the covered path \(gone) does not exist in \(top)") }
		guard Consent.allows(top, "memory") else { return Base.fail("memory: memory is off for \(top), nothing written; slyed project on memory turns it on") }
		let model = named["model"] ?? ""
		let q = "What verifies " + rule + "?"
		let a = what + " Verified by " + (model.isEmpty ? "" : model + ", ") + "running `" + check + "`. It covers " + paths.joined(separator: ", ") + "."
		let held = store.rows("SELECT p.record_id FROM memory_proofs p JOIN memory_records r ON r.id = p.record_id WHERE r.project_id = ? AND p.rule = ?", [project, rule]).first?.int(0)
		if let held, let old = fetch(store, [held])[held] {
			guard update([old.ref, "--store", top, "--q", q, "--a", a, "--k", "verified"], dir) == 0 else { return 1 }
		} else {
			let said = append(store, at, [["q": q, "a": a, "c": "testing", "k": ["verified"] + tags(named["k"]), "graph": "architecture"] as Json], repo(top), Review.session()["sessionId"] as? String)
			guard !said.isEmpty else { return Base.fail("memory: " + at.mark + hash(q, a) + " is already held without a verification") }
			said.forEach(Base.say)
		}
		guard let id = held ?? store.rows("SELECT id FROM memory_records WHERE project_id = ? AND n = ?", [project, hash(q, a)]).first?.int(0) else { return Base.fail("memory: cannot read the record back") }
		let head = Base.run("/usr/bin/git", ["-C", top, "rev-parse", "HEAD"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
		store.exec("INSERT INTO memory_proofs (record_id, rule, what, model, command, covers, commit_sha, stale, at) VALUES (?, ?, ?, ?, ?, ?, ?, false, ?) ON CONFLICT (record_id) DO UPDATE SET rule = excluded.rule, what = excluded.what, model = excluded.model, command = excluded.command, covers = excluded.covers, commit_sha = excluded.commit_sha, stale = excluded.stale, at = excluded.at", [id, rule, what, model, check, fingerprint(top, paths).joined(separator: "\n"), head, now()])
		stale(store, id, false)
		_ = link(top, store, project)
		return 0
	}

	static func open(_ args: [String]) -> Int32 {
		guard exists(Base.editApp) else { return Base.fail("Slyed is not installed, run slyed install") }
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-_.~")
		let url = "slyed://memory" + (args.first.map { given in
			let store = given == "global" ? given : absolute(given)
			return "?store=" + (store.addingPercentEncoding(withAllowedCharacters: allowed) ?? store)
		} ?? "")
		return Base.run("/usr/bin/open", [url]).code
	}

	static func run(_ args: [String]) -> Int32 {
		let dir = FileManager.default.currentDirectoryPath
		let rest = Array(args.dropFirst())
		switch args.first ?? "list" {
		case "search": return search(rest, dir)
		case "show": return show(rest, dir)
		case "list": return list(rest, dir)
		case "domains":
			guard let store = Index.open() else { return Base.fail("memory: cannot open \(Index.database)") }
			scope(store, options(rest).named, dir).forEach { Base.say(counts(store, $0)) }
			return 0
		case "brief":
			Base.say(brief(dir))
			return 0
		case "stores": return stores(rest, dir)
		case "sessions": return sessions(rest, dir)
		case "store": return store(rest, dir)
		case "update": return update(rest, dir)
		case "drop": return drop(rest, dir)
		case "judge": return judge(rest, dir)
		case "review": return review(rest, dir)
		case "classify": return classify(rest, dir)
		case "harvest": return harvest(rest, dir)
		case "vectorize": return revectorize()
		case "restore": return restore(rest, dir)
		case "open": return open(rest)
		case "candidates": return candidates(rest, dir)
		case "challenged": return challenged(rest, dir)
		case "accept", "edit", "reject", "supersede": return decide(args[0], rest, dir)
		case "auto": return auto(rest, dir)
		case "glossary": return glossary(rest, dir)
		case "private": return seal(rest, dir)
		case "verify": return verify(rest, dir)
		case "link":
			guard let top = root(dir) else { return Base.fail("memory: not in a git repo") }
			guard let store = Index.open(), let project = Index.project(store, top) else { return Base.fail("memory: no index at \(Index.database), run slyed index") }
			Base.say(linking(link(top, store, project, all: options(rest).named["all"] != nil)))
			return 0
		default: return Base.fail(usage, 2)
		}
	}

	static func context(_ event: String, _ text: String) -> String? {
		text.isEmpty ? nil : Base.text(["hookSpecificOutput": ["hookEventName": event, "additionalContext": text]] as Json)
	}

	static func storing(_ prompt: String) -> Bool {
		matches(prompt, "(^|[^a-z])(store|remember|memori[sz]e)([^a-z]|$)") || matches(prompt, "(add|put|save|write|keep) (this|that|it) (in|to|into) (the )?mem+[a-z]{0,3}r[a-z]?y")
	}

	static func hook(_ event: String, _ input: Json, hard: @autoclosure () -> Bool = true) -> String? {
		guard Base.env["MEMORY_JUDGE"] == nil else { return nil }
		let sid = input["session_id"] as? String ?? ""
		let dir = (input["cwd"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? FileManager.default.currentDirectoryPath
		switch event {
		case "SessionStart":
			return context(event, brief(dir))
		case "UserPromptSubmit":
			Tasks.told(input["prompt"] as? String ?? "", sid)
			return prompted(input["prompt"] as? String ?? "", sid.isEmpty ? "none" : sid, dir)
		case "Stop":
			record(input, sid, dir)
			guard let log = input["transcript_path"] as? String, exists(log), let turn = turn(log) else { return nil }
			Tasks.heard(turn.reply, sid, turn.uuid)
			guard input["stop_hook_active"] as? Bool != true else { return nil }
			let lines = turn.reply.split(separator: "\n").map(String.init).filter { $0.range(of: "^\\**Q[0-9]+[,:. ]", options: .regularExpression) != nil }
			return asked(event, lines, sid.isEmpty ? "none" : sid, dir, hard: hard())
		case "PreToolUse":
			let questions = (input["tool_input"] as? Json)?["questions"] as? [Json] ?? []
			let lines = questions.flatMap { [($0["question"] as? String) ?? ""] + (($0["options"] as? [Json]) ?? []).map { $0["label"] as? String ?? "" } }.filter { !$0.isEmpty }
			return asked(event, lines, sid.isEmpty ? "none" : sid, dir, hard: hard())
		default:
			return nil
		}
	}

	static func prompted(_ prompt: String, _ sid: String, _ dir: String) -> String? {
		try? FileManager.default.createDirectory(atPath: state, withIntermediateDirectories: true)
		var parts: [String] = []
		let recorded = state + "/" + sid + ".recorded"
		let told = Base.read(recorded).trimmingCharacters(in: .whitespacesAndNewlines)
		if !told.isEmpty {
			parts.append(told)
			Base.write(recorded, "")
		}
		let store = Index.open()
		if let store, let top = root(dir), let project = Index.project(store, top) {
			let since = state + "/" + sid + ".since"
			let last = Base.read(since).trimmingCharacters(in: .whitespacesAndNewlines)
			let mark = last.isEmpty ? now() : last
			let fresh = rows(store, Bank(project)).filter { $0.t > mark }.map { "\($0.ref)  \($0.c ?? "-")  \($0.q)\n    \($0.a)" }.joined(separator: "\n")
			if !fresh.isEmpty {
				parts.append("memory, recorded since the last turn:\n" + String(fresh.prefix(2500)))
			}
			Base.write(since, now() + "\n")
		}
		if storing(prompt) {
			parts.append("memory: if this prompt asks to store, remember or keep something, write each ruling, preference or fact it names as one record before anything else, rewritten as a self contained question and answer in clear technical English, and name the ref it prints:\n  slyed memory store --c <domain> --k <tag,tag> --sem <syn,syn,syn> --q '<question>?' --a '<answer>'\nThe domain is one of \(domains.joined(separator: ", ")). A prompt that only mentions a store asks nothing of this.")
		}
		if let store, !prompt.hasPrefix("/"), prompt.count >= 12 {
			let seenFile = state + "/" + sid + ".seen"
			let seen = Set(Base.read(seenFile).split(separator: "\n").map(String.init))
			let fresh = rank(store, scope(store, [:], dir), prompt, min: 14, strong: true).filter { !seen.contains($0.ref) && !Consent.ruled(dir, "record", $0.ref, "memory") }.prefix(2)
			if !fresh.isEmpty {
				Base.write(seenFile, Base.read(seenFile) + fresh.map(\.ref).joined(separator: "\n") + "\n")
				parts.append(String(("memory, nearest first, recalled from earlier work and possibly outdated; fresh evidence from the code wins over a record, and one that holds is named by its ref:\n" + fresh.map { String("\($0.ref)  \($0.row.q)  \($0.row.a)".prefix(240)) }.joined(separator: "\n")).prefix(3000)))
			}
		}
		return context("UserPromptSubmit", parts.joined(separator: "\n\n"))
	}

	static func asked(_ event: String, _ lines: [String], _ sid: String, _ dir: String, hard: Bool = true) -> String? {
		guard !lines.isEmpty else { return nil }
		try? FileManager.default.createDirectory(atPath: state, withIntermediateDirectories: true)
		let seenFile = state + "/" + sid + ".asked"
		var known = Set(Base.read(seenFile).split(separator: "\n").map(String.init))
		var fresh: [String] = []
		var keys: [String] = []
		for line in lines where !line.isEmpty {
			let key = sha(line, 12)
			guard !known.contains(key) else { continue }
			known.insert(key)
			keys.append(key)
			fresh.append(line)
		}
		guard !fresh.isEmpty else { return nil }
		Base.write(seenFile, Base.read(seenFile) + keys.joined(separator: "\n") + "\n")
		guard let store = Index.open() else { return nil }
		let hits = rank(store, scope(store, [:], dir), fresh.joined(separator: "\n"), top: 2, min: 14, strong: true).filter { !Consent.ruled(dir, "record", $0.ref, "memory") }
		guard !hits.isEmpty else { return nil }
		let reason = "memory holds records near what is about to be asked. Read them. A record may be outdated and fresh evidence from the code wins over it; one that still answers a question is followed, named by its ref, and that question is not asked. What none of them answers is asked again unchanged and goes through.\n\n" + hits.map { String("\($0.ref)  \($0.row.q)  \($0.row.a)".prefix(240)) }.joined(separator: "\n")
		guard hard else {
			return event == "PreToolUse" ? context(event, reason) : nil
		}
		if event == "PreToolUse" {
			return Base.text(["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason]] as Json)
		}
		return Base.text(["decision": "block", "reason": reason] as Json)
	}

	static func record(_ input: Json, _ sid: String, _ dir: String) {
		guard !sid.isEmpty, let log = input["transcript_path"] as? String, exists(log), root(dir) != nil else { return }
		guard Base.run("/usr/bin/git", ["-C", dir, "config", "user.name"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == owner else { return }
		guard let turn = turn(log) else { return }
		try? FileManager.default.createDirectory(atPath: state, withIntermediateDirectories: true)
		let judged = state + "/" + sid + ".judged"
		guard turn.uuid.isEmpty || Base.read(judged) != turn.uuid else { return }
		let prompt = turn.prompt
		var signal = matches(prompt, "(^|[^a-z])(no|nope|wrong)([^a-z]|$)|why did you|i told you|not what i|i said|that's not|thats not")
			|| matches(prompt, "(^|[^a-z])(always|never|do not|don't|dont)([^a-z]|$)|(^|[^a-z])stop ")
			|| matches(prompt, "mem+[a-z]{0,3}r[a-z]?y|remember|(^|[^a-z])store([^a-z]|$)")
			|| matches(prompt, "i want|we do|we always|i prefer|i like|i hate|i don't like|i dont like")
		let last = turn.prev.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").last.map(String.init) ?? ""
		if turn.prev.range(of: "(^|[^A-Za-z])Q[0-9]+[,:. ]", options: .regularExpression) != nil || last.range(of: "\\?\\**$", options: .regularExpression) != nil {
			signal = signal || prompt.count < 300 || matches(prompt, "^\\s*q[0-9]")
		}
		guard signal else { return }
		Base.write(judged, turn.uuid)
		Base.run("/bin/sh", ["-c", "nohup \"$0\" memory judge \"$1\" \"$2\" </dev/null >>\"$3\" 2>&1 &", Base.bin, log, sid, state + "/judge.log"], dir: dir)
	}

	static let judgment = """
	You keep the long lived memory every future AI coding session searches before it decides or asks the user anything. You never talk to the user. You print one JSON array and nothing around it: `[]` when nothing is worth keeping.

	## Input

	The first line names the task.

	1. `TASK: TURN`: one exchange, the `ASSISTANT BEFORE` text and the `USER` reply to it, the `PROJECT` path, and the `NEAREST RECORDS` already in memory.
	2. `TASK: EXCHANGES`: one JSON object per line, `{id, project, assistant_before, user}`, from old sessions, and the `NEAREST RECORDS` already in memory. Read every exchange.
	3. `TASK: CLASSIFY`: one JSON row per line, `{n, q, a}`. Return `[{"n": "...", "c": "...", "k": [...]}]` with one entry per row and write nothing else.
	4. `TASK: REVIEW`: rows already in memory, one per line, `{n, t, q, a}`, oldest first, grouped by subject. Return one entry per row and nothing else: `{"n": "...", "q": "...", "a": "...", "c": "...", "k": [...], "graph": "...", "decision": "...", "certain": true}` for a row that stays, rewritten by the rules under Writing a record, or `{"n": "...", "drop": "<reason in a few words>"}`. `PROJECT` names the one repository this memory belongs to. Drop a row that is about another repository or product than `PROJECT`; `components-nimtech` and claimius with the samna_auth middleware count as the project, see Writing a record 5. Drop a row that the Never list covers, that is uncertain, that reads as one session's finding rather than something the user ruled or confirmed, or that a row with a later `t` in the same input contradicts or restates: the later word stands and the earlier one goes. Never merge two rows into one and never invent what a row does not say.
	5. `TASK: DRAFTS`: lessons waiting for the user, one JSON object per line, `{id, q, a, c, near}`, where `near` lists the records of the store nearest the draft, each `{ref, q, a}`, and `PROJECT` names the repository. Return one entry per draft and nothing else: `{"id": 12, "verdict": "accept", "ref": "", "why": "<a few words>", "certain": true}`. `verdict` is `accept` when the draft is something the user ruled or confirmed, the Never list does not cover it and no record in `near` already says it; `reject` when a record in `near` already says it in other words or the Never list covers it, with the reason in `why`; `supersede` when the draft is a later word that contradicts or replaces exactly one record in `near`, with that record's `ref`; `undecided` for everything else, with one sentence in `why` naming what the user must settle. `certain` is `true` only when the draft and `near` show the verdict beyond doubt; anything less is `undecided`. Never invent a `ref` that `near` does not hold.
	6. `TASK: CHALLENGES`: records in memory that name code, a plan, a spec, an architecture or a task which has a new revision since the record was written, one JSON object per line, `{id, q, a, changes}`, where each change is `{what, detail}` with the revision and its diff, and `PROJECT` names the repository. Decide for each record whether the change annuls what it says. Return one entry per record and nothing else: `{"id": 12, "verdict": "keep", "why": "<a few words>", "certain": true}`. `verdict` is `keep` when the record still holds after the change; `revise` when it holds in part, with the whole corrected `q` and `a` written by the rules under Writing a record and changing only what the diff made untrue; `retire` when the change makes the record false or pointless. `certain` is `true` only when the record and the diff show the verdict beyond doubt; anything less is `false` and waits for the user. A record is never revised with a fact the diff does not show.


	## Worth keeping

	1. An answer the user gave to a question put to him: a name, a choice, a yes or no that settles how something is done.
	2. How the user wants work done: an order, a standing correction, a rule he states.
	3. The user's opinions and preferences, about tools, code, wording, design, process.
	4. A mechanism or fact about the project the user stated or confirmed, that a session months from now on unrelated work would need.

	A short reply such as `yes`, `q61 yes`, `the second` or `no, use X` is an answer to the question in `assistant_before`: the record carries the question and what was chosen, in full words, never the bare reply.

	State it generally. The user said paint the wall blue, the assistant painted it green, the user corrected it: the record is "do as the user says, not a variation of it", never an explanation about colours. An instruction flips into a record: "Never use npm" becomes q "Which package manager is used for install, add and registry reads?" a "pnpm only, never npm or yarn."

	## Never

	1. The state of a task, issue, pull request, branch, commit, release or version.
	2. A measurement, a count, a current value, an id, a timestamp.
	3. One session's mistake or an apology, unless the user turned it into a standing rule.
	4. Anything only true while one task is open.
	5. A secret, token, password or credential.
	6. What the assistant said on its own. Only what the user said, answered or confirmed makes a record.
	7. A question the user asked, unless his prompt also settles something.
	8. What a `NEAREST RECORDS` entry already says in other words.

	9. Anything uncertain: a reply that is ambiguous, half an answer, garbled beyond one sure reading, a maybe, a thought he is still weighing, or an answer whose question you cannot see in the input. A guess at what he meant is never a record. In `TASK: TURN`, an answer he clearly gave but that you cannot pin to one reading is returned as `unclear`, see below, never as `[]`.

	When in doubt, leave it out. A missing record costs one question later; a wrong record is followed as a ruling.

	## Writing a record

	0. Rewrite, never quote. The user types fast, with typos and half sentences; the record is written in clear, professional technical English, complete sentences, the correct name of every tool, file and component, no typos, no filler, no chat tone. The meaning is his and is not widened, softened or decorated.
	1. `q` is the question a later unrelated session would ask, self contained, naming the subject: the repo, the component, the mechanism. It ends in `?`.
	2. `a` is the answer, whole and plain, understandable without the session: what was ruled and, where the user gave one, why. Aim at 120 words or fewer, never cut off mid thought.
	3. `c` is the one domain it falls within, exactly one of: `access` (claims, claimius, grants, scopes, who sees what), `api` (endpoints, handlers, contracts, envelopes), `database` (sql, schema, migrations, smig, seeds), `ui` (pages, components, layout, styling, design), `workflow` (how work moves, tasks, sessions, answering, asking), `code` (how code is written, patterns), `naming` (names of things), `git` (commits, branches, pull requests), `deploy` (releases, environments), `testing` (tests and checks), `tooling` (clis, scripts, recipes, hooks, skills), `infra` (Azure, containers, hosts), `docs` (documentation and writing), `product` (what the product does and for whom), `glossary` (a word of the project's own and what it means there, `q` "What does <word> mean in this project?").
	4. `k` is up to 8 lowercase tags: the concrete nouns a later search would use, a file, a tool, a component, a concept.
	5. A record is about the `PROJECT` repository. The component library `components-nimtech` (the Mar components) and claimius with the samna_auth middleware are what the project is built on, and how they are used, not used and what may not be edited in them belongs to it. Any other repository or product is not written.
	6. `from` is the `id` of the exchange it came from, in `TASK: EXCHANGES`.
	7. `graph` is the kind of knowledge it is, exactly one of: `knowledge` (a fact or how something works), `decision` (a choice the user made), `architecture` (how the parts are built and fit together), `design` (how something looks and behaves). Leave it out when `knowledge` is right.
	8. `decision` is set only when the record is a decision the user made, exactly one of: `product` (what is built and for whom), `design` (how it looks and behaves), `code` (how code is written), `architecture` (how the parts fit together). Leave it out for a record that is not a decision.
	9. `certain` is `true` only when the input itself shows both the question and one unambiguous answer from the user. Anything less is not written at all; a record without `"certain": true` is discarded.
	10. `sem` is 3 to 5 synonyms or other words a later search might use for the key terms of `q`, lowercase, none of them already in `q`.

	## When the user is unclear

	In `TASK: TURN` only: when the user plainly tried to answer or rule on something but the reply has more than one reading, or names something you cannot identify, return `[{"unclear": "<one precise question that would settle it, naming the two readings>"}]` instead of a record. The session then asks him. Example: asked header or toolbar, he replies "put it there like the other one": he answered, but which one is not in the input, so return unclear. A reply that attempts no answer at all, such as "not sure yet", is still `[]`.

	## Output

	[]

	or

	[{"q": "...", "a": "...", "c": "workflow", "k": ["tasks", "worktree"], "sem": ["session", "checkout"], "graph": "decision", "decision": "code", "certain": true, "from": "..."}]
	"""
}

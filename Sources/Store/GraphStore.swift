import Foundation

public struct GraphEdge {
	public var project: Int
	public var sourceKind: String
	public var source: String
	public var rel: String
	public var targetKind: String
	public var target: String
	public var path: String
	public var commit: String
	public var at: String
	public var origin: String
	public var by: String

	public init(_ project: Int, _ sourceKind: String, _ source: Any, _ rel: String, _ targetKind: String, _ target: Any, path: String = "", commit: String = "", at: String = "", origin: String = "", by: String = "") {
		self.project = project
		self.sourceKind = sourceKind
		self.source = "\(source)"
		self.rel = rel
		self.targetKind = targetKind
		self.target = (targetKind == "file" || targetKind == "folder") && !path.isEmpty ? path : targetKind == "symbol" && !path.isEmpty ? path + "#" + "\(target)" : "\(target)"
		self.path = path
		self.commit = commit
		self.at = at
		self.origin = origin
		self.by = by
	}
}

public struct GraphNode {
	public var project: Int
	public var kind: String
	public var id: String
	public var attrs: String

	public init(_ project: Int, _ kind: String, _ id: String, attrs: String) {
		self.project = project
		self.kind = kind
		self.id = id
		self.attrs = attrs
	}
}

public struct Drop {
	public var project: Int?
	public var sourceKind: String?
	public var sources: [String]?
	public var rels: [String]?
	public var targetKind: String?
	public var targets: [String]?

	public init(_ project: Int? = nil, sourceKind: String? = nil, sources: [Any]? = nil, rels: [String]? = nil, targetKind: String? = nil, targets: [Any]? = nil) {
		self.project = project
		self.sourceKind = sourceKind
		self.sources = sources?.map { "\($0)" }
		self.rels = rels
		self.targetKind = targetKind
		self.targets = targets?.map { "\($0)" }
	}
}

public struct Hop {
	public let depth: Int
	public let rel: String
	public let kind: String
	public let id: String
	public let path: String
	public let from: String
}

public final class GraphStore {
	public static let migrations: [String] = [
		"""
		CREATE TABLE nodes (
			project integer NOT NULL,
			kind text NOT NULL,
			id text NOT NULL,
			attrs jsonb NOT NULL DEFAULT '{}',
			at timestamptz NOT NULL DEFAULT now(),
			PRIMARY KEY (project, kind, id)
		);
		CREATE TABLE edges (
			seq bigint GENERATED ALWAYS AS IDENTITY,
			project integer NOT NULL,
			source_kind text NOT NULL,
			source text NOT NULL,
			rel text NOT NULL,
			target_kind text NOT NULL,
			target text NOT NULL,
			path text NOT NULL DEFAULT '',
			commit_sha text NOT NULL DEFAULT '',
			at timestamptz NOT NULL DEFAULT now(),
			PRIMARY KEY (project, source_kind, source, rel, target_kind, target, path),
			FOREIGN KEY (project, source_kind, source) REFERENCES nodes ON DELETE CASCADE,
			FOREIGN KEY (project, target_kind, target) REFERENCES nodes ON DELETE CASCADE
		);
		CREATE INDEX edges_in ON edges (project, target_kind, target, rel);
		CREATE INDEX edges_seq ON edges (seq);
		CREATE TABLE revisions (
			rev bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
			project integer NOT NULL,
			kind text NOT NULL,
			id text NOT NULL,
			at timestamptz NOT NULL DEFAULT now(),
			who text NOT NULL,
			change jsonb NOT NULL,
			commit_sha text NOT NULL DEFAULT ''
		);
		CREATE INDEX revisions_node ON revisions (project, kind, id, rev);
		CREATE INDEX revisions_commit ON revisions (project, commit_sha) WHERE commit_sha <> '';
		CREATE FUNCTION revisions_frozen() RETURNS trigger LANGUAGE plpgsql AS $$
		BEGIN
			RAISE EXCEPTION 'revisions are append only';
		END
		$$;
		CREATE TRIGGER revisions_rows BEFORE UPDATE OR DELETE ON revisions FOR EACH ROW EXECUTE FUNCTION revisions_frozen();
		CREATE TRIGGER revisions_all BEFORE TRUNCATE ON revisions FOR EACH STATEMENT EXECUTE FUNCTION revisions_frozen();
		CREATE TABLE imports (
			name text PRIMARY KEY,
			rows integer NOT NULL,
			at timestamptz NOT NULL DEFAULT now()
		);
		""",
		"""
		CREATE EXTENSION IF NOT EXISTS pg_trgm;
		CREATE TABLE blobs (
			hash text PRIMARY KEY,
			content bytea NOT NULL
		);
		CREATE TABLE file_revisions (
			project integer NOT NULL,
			path text NOT NULL,
			commit_sha text NOT NULL,
			at timestamptz NOT NULL,
			hash text NOT NULL REFERENCES blobs(hash),
			PRIMARY KEY (project, path, commit_sha)
		);
		CREATE INDEX file_revisions_at ON file_revisions (project, path, at DESC);
		CREATE INDEX file_revisions_hash ON file_revisions (hash);
		CREATE TABLE names (
			project integer NOT NULL,
			name text NOT NULL,
			kind text NOT NULL,
			id text NOT NULL,
			PRIMARY KEY (project, name, kind, id),
			FOREIGN KEY (project, kind, id) REFERENCES nodes ON DELETE CASCADE
		);
		CREATE INDEX names_node ON names (project, kind, id);
		CREATE INDEX names_prefix ON names (project, lower(name) text_pattern_ops);
		CREATE INDEX names_trigram ON names USING gin (lower(name) gin_trgm_ops);
		CREATE TABLE texts (
			project integer NOT NULL,
			kind text NOT NULL,
			id text NOT NULL,
			body text NOT NULL,
			search tsvector GENERATED ALWAYS AS (to_tsvector('english', body)) STORED,
			PRIMARY KEY (project, kind, id),
			FOREIGN KEY (project, kind, id) REFERENCES nodes ON DELETE CASCADE
		);
		CREATE INDEX texts_search ON texts USING gin (search);
		""",
		"""
		DO $$
		BEGIN
			IF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'vector') THEN
				CREATE EXTENSION IF NOT EXISTS vector;
				CREATE TABLE vectors (
					project integer NOT NULL,
					kind text NOT NULL,
					id text NOT NULL,
					model text NOT NULL,
					embedding vector NOT NULL,
					at timestamptz NOT NULL DEFAULT now(),
					PRIMARY KEY (project, kind, id, model),
					FOREIGN KEY (project, kind, id) REFERENCES nodes ON DELETE CASCADE
				);
			END IF;
		END
		$$;
		""",
		"""
		ALTER TABLE file_revisions DROP CONSTRAINT file_revisions_hash_fkey;
		ALTER TABLE file_revisions ADD COLUMN mode text NOT NULL DEFAULT '100644';
		ALTER TABLE file_revisions ADD COLUMN seq bigint GENERATED ALWAYS AS IDENTITY;
		CREATE INDEX file_revisions_commit ON file_revisions (project, commit_sha);
		""",
		"""
		CREATE INDEX IF NOT EXISTS nodes_kind ON nodes (kind, project);
		CREATE INDEX IF NOT EXISTS edges_rel ON edges (source_kind, rel, project);
		CREATE INDEX IF NOT EXISTS revisions_box ON revisions (project, (change ->> 'box'), rev);
		CREATE INDEX IF NOT EXISTS file_revisions_seq ON file_revisions (project, seq);
		DO $$
		BEGIN
			IF to_regclass('vectors') IS NOT NULL THEN
				CREATE INDEX IF NOT EXISTS vectors_kind ON vectors (kind, model, id);
				EXECUTE format('ALTER ROLE %I IN DATABASE %I SET hnsw.iterative_scan = relaxed_order', current_user, current_database());
			END IF;
		END
		$$;
		""",
		"""
		ALTER TABLE edges ADD COLUMN IF NOT EXISTS props jsonb NOT NULL DEFAULT '{"origin": "unknown"}'
		"""
	]

	static let shape = "project int, source_kind text, source text, rel text, target_kind text, target text, path text, commit_sha text, at text, props jsonb"
	public static let origins: Set<String> = ["user", "agent", "index", "history"]

	static let walk = """
		WITH RECURSIVE walk (depth, rel, kind, id, path, trail, rels, seq) AS (
			SELECT 1, e.rel, n.kind, n.id, e.path, ARRAY[$2::text || ':' || $3::text], ARRAY[e.rel], e.seq
			FROM edges e CROSS JOIN LATERAL (SELECT CASE WHEN e.source_kind = $2::text AND e.source = $3::text THEN e.target_kind ELSE e.source_kind END AS kind, CASE WHEN e.source_kind = $2::text AND e.source = $3::text THEN e.target ELSE e.source END AS id) n
			WHERE e.project = $1::int AND ((e.source_kind = $2::text AND e.source = $3::text) OR ($5::bool AND e.target_kind = $2::text AND e.target = $3::text)) AND ($7::bool OR e.rel <> 'contains')
			UNION ALL
			SELECT w.depth + 1, e.rel, n.kind, n.id, e.path, w.trail || (w.kind || ':' || w.id), w.rels || e.rel, e.seq
			FROM walk w JOIN edges e ON e.project = $1::int AND ((e.source_kind = w.kind AND e.source = w.id) OR ($5::bool AND e.target_kind = w.kind AND e.target = w.id)) AND ($7::bool OR e.rel <> 'contains')
			CROSS JOIN LATERAL (SELECT CASE WHEN e.source_kind = w.kind AND e.source = w.id THEN e.target_kind ELSE e.source_kind END AS kind, CASE WHEN e.source_kind = w.kind AND e.source = w.id THEN e.target ELSE e.source END AS id) n
			WHERE w.depth < $4::int AND (w.kind || ':' || w.id) <> $6::text AND NOT (n.kind || ':' || n.id) = ANY (w.trail || (w.kind || ':' || w.id))
		)
		"""

	public static var agent: String {
		ProcessInfo.processInfo.environment["SLYCBAR_AGENT"].flatMap { $0.isEmpty ? nil : $0 } ?? "session"
	}

	public static let relational = ["parent": "task", "depends": "task", "relations": "task", "session": "session", "review": "review", "commits": "commit", "images": "image", "repos": "repo", "assignee": "person"]
	public static let single: Set<String> = ["parent", "session", "review", "assignee"]
	public static let whole: Set<String> = ["session", "review", "assignee"]

	public static func relation(_ project: Int, _ task: Int, _ key: String, _ value: String, origin: String = "", by: String = "") -> [GraphEdge] {
		guard let kind = relational[key] else { return [] }
		let targets = whole.contains(key) ? [value.trimmingCharacters(in: .whitespaces)] : value.filter { !"[]\"' ".contains($0) }.split(separator: ",").map(String.init)
		return targets.filter { !$0.isEmpty }.map { GraphEdge(project, "task", task, key, kind, $0, origin: origin, by: by) }
	}

	public func carry(_ held: [Row], _ keys: [String]) -> Bool {
		var edges: [GraphEdge] = []
		for row in held {
			for (at, key) in keys.enumerated() {
				edges += GraphStore.relation(row.int(0), row.int(1), key, row.text(at + 2))
			}
		}
		let present = Set(rows("SELECT project || ' ' || source || ' ' || rel FROM edges WHERE source_kind = 'task' AND rel IN (SELECT jsonb_array_elements_text($1::jsonb))", [(try? JSONSerialization.data(withJSONObject: keys)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"]).map { $0.text(0) })
		let missing = edges.filter { !present.contains("\($0.project) \($0.source) \($0.rel)") }
		return missing.isEmpty || write(add: missing, who: "import")
	}

	public static func home(_ database: String) -> String? {
		if let set = ProcessInfo.processInfo.environment["SLYCBAR_PG"], !set.isEmpty { return set }
		return database == NSHomeDirectory() + "/.slycbar/slycbar.db" ? NSHomeDirectory() + "/.slycbar/pg" : nil
	}

	public let cluster: Cluster
	public private(set) var remote = false
	public private(set) var error = ""
	public private(set) var held = false
	public private(set) var refused = false
	public private(set) var steps = (from: 0, to: 0)
	var direct: Connection?
	private var line: Int32 = -1
	private var lines: Lines?
	private let lock = NSLock()
	private var found = false

	public init?(_ home: String, start: Bool = true, remote: Bool = true) {
		signal(SIGPIPE, SIG_IGN)
		cluster = Cluster(home)
		if remote, let fd = GraphStore.dial(cluster.owner) {
			line = fd
			lines = Lines(fd)
			self.remote = true
			return
		}
		guard let made = GraphStore.connect(cluster) ?? (start && cluster.start() ? GraphStore.connect(cluster) : nil), migrate(made) else { return nil }
		direct = made
	}

	deinit {
		if line >= 0 { close(line) }
	}

	static func connect(_ cluster: Cluster) -> Connection? {
		if let made = Connection(cluster.info) { return made }
		guard Connection.problem(cluster.info).contains("does not exist"), let admin = Connection(cluster.info.replacingOccurrences(of: "dbname=" + cluster.database, with: "dbname=postgres")) else { return nil }
		_ = admin.script("CREATE DATABASE " + cluster.database)
		return Connection(cluster.info)
	}

	private func migrate(_ made: Connection) -> Bool {
		let known = GraphStore.migrations.count
		let at = made.script("SELECT n FROM version").cells.first?.first.flatMap { $0.flatMap { Int($0) } }
		steps = (at ?? 0, known)
		if at == known { return true }
		if Store.live(cluster.home), !Store.installed {
			Store.mismatch(cluster.home, at ?? 0, known)
			held = true
			return made.script("SET default_transaction_read_only = on").error == nil
		}
		guard made.script("SELECT pg_advisory_lock(31)").error == nil else { return false }
		defer { _ = made.script("SELECT pg_advisory_unlock(31)") }
		guard made.script("CREATE TABLE IF NOT EXISTS version (n integer NOT NULL); INSERT INTO version SELECT 0 WHERE NOT EXISTS (SELECT 1 FROM version)").error == nil else { return false }
		guard let current = made.script("SELECT n FROM version").cells.first?.first.flatMap({ $0.flatMap { Int($0) } }), current <= GraphStore.migrations.count else { return false }
		for (at, sql) in GraphStore.migrations.enumerated() where at >= current {
			let done = made.script(sql + ";\nUPDATE version SET n = \(at + 1)")
			guard done.error == nil else {
				error = done.error ?? ""
				return false
			}
		}
		return true
	}

	static func dial(_ path: String) -> Int32? {
		var address = sockaddr_un()
		address.sun_family = sa_family_t(AF_UNIX)
		address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
		guard path.utf8.count < 104 else { return nil }
		withUnsafeMutableBytes(of: &address.sun_path) { room in
			path.utf8CString.withUnsafeBytes { room.copyMemory(from: $0) }
		}
		let fd = socket(AF_UNIX, SOCK_STREAM, 0)
		guard fd >= 0 else { return nil }
		let done = withUnsafePointer(to: &address) {
			$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
		}
		guard done == 0 else {
			close(fd)
			return nil
		}
		return fd
	}

	static func text(_ value: Any?) -> String? {
		guard let value else { return nil }
		if Mirror(reflecting: value).displayStyle == .optional {
			return text(Mirror(reflecting: value).children.first?.value)
		}
		switch value {
		case let text as String: return text
		case let flag as Bool: return flag ? "true" : "false"
		case let number as Double where number.rounded() == number && abs(number) < 1e15: return String(Int64(number))
		case let data as Data: return "\\x" + data.map { String(format: "%02x", $0) }.joined()
		default: return "\(value)"
		}
	}

	func call(_ steps: [(sql: String, args: [Any?])]) -> Reply {
		let steps = steps.map { (sql: $0.sql, args: $0.args.map { GraphStore.text($0) }) }
		lock.lock()
		defer { lock.unlock() }
		if let direct { return direct.batch(steps) }
		let reply = ask(steps)
		guard reply.error == "owner gone" else { return reply }
		remote = false
		guard cluster.start(), let made = GraphStore.connect(cluster), migrate(made) else { return reply }
		direct = made
		return made.batch(steps)
	}

	private func ask(_ steps: [(sql: String, args: [String?])]) -> Reply {
		guard let lines, Wire.send(line, Wire.request(steps)), let head = lines.next() else { return Reply(error: "owner gone") }
		let part = Wire.fields(head)
		guard part.first == "ok", part.count == 4 else { return Reply(error: part.count > 1 ? part[1] ?? "failed" : "owner gone") }
		var reply = Reply()
		reply.changed = Int(part[1] ?? "") ?? 0
		reply.types = part[3] ?? ""
		for _ in 0..<(Int(part[2] ?? "") ?? 0) {
			guard let row = lines.next() else { return Reply(error: "owner gone") }
			reply.cells.append(Wire.fields(row))
		}
		return reply
	}

	public func rows(_ sql: String, _ args: [Any?] = []) -> [Row] {
		let reply = call([(sql, args)])
		error = reply.error ?? ""
		if held, error.contains("read-only transaction") { refused = true }
		return reply.rows
	}

	@discardableResult
	public func exec(_ sql: String, _ args: [Any?] = []) -> Bool {
		batch([(sql, args)])
	}

	@discardableResult
	public func batch(_ steps: [(sql: String, args: [Any?])]) -> Bool {
		let reply = call(steps)
		error = reply.error ?? ""
		if held, error.contains("read-only transaction") { refused = true }
		return reply.error == nil
	}

	static func adds(_ edges: [GraphEdge], _ who: String) -> [(sql: String, args: [Any?])] {
		guard !edges.isEmpty else { return [] }
		let stamp = ISO8601DateFormatter()
		let body = edges.map { edge in
			var row: [String: Any] = ["project": edge.project, "source_kind": edge.sourceKind, "source": edge.source, "rel": edge.rel, "target_kind": edge.targetKind, "target": edge.target, "path": edge.path, "commit_sha": edge.commit, "at": stamp.date(from: edge.at) == nil ? "" : edge.at]
			if origins.contains(edge.origin) { row["props"] = ["origin": edge.origin, "by": edge.by] }
			return row
		}
		let json = (try? JSONSerialization.data(withJSONObject: body)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
		return [
			("""
			WITH ends AS (
				SELECT e.project, e.source_kind AS kind, e.source AS id FROM jsonb_to_recordset($1::jsonb) AS e(\(shape))
				UNION
				SELECT e.project, e.target_kind, e.target FROM jsonb_to_recordset($1::jsonb) AS e(\(shape))
			), made AS (
				INSERT INTO nodes (project, kind, id) SELECT project, kind, id FROM ends ON CONFLICT DO NOTHING RETURNING project, kind, id
			)
			INSERT INTO revisions (project, kind, id, who, change) SELECT project, kind, id, $2::text, '{"node": "create"}'::jsonb FROM made
			""", [json, who]),
			("""
			WITH made AS (
				INSERT INTO edges (project, source_kind, source, rel, target_kind, target, path, commit_sha, at, props)
				SELECT e.project, e.source_kind, e.source, e.rel, e.target_kind, e.target, e.path, e.commit_sha, coalesce(nullif(e.at, '')::timestamptz, now()), coalesce(e.props, '{"origin": "unknown"}'::jsonb) FROM jsonb_to_recordset($1::jsonb) AS e(\(shape))
				ON CONFLICT DO NOTHING RETURNING project, source_kind, source, rel, target_kind, target, commit_sha, at
			)
			INSERT INTO revisions (project, kind, id, at, who, change, commit_sha) SELECT project, source_kind, source, at, $2::text, jsonb_build_object('edge', 'add', 'rel', rel, 'kind', target_kind, 'id', target), commit_sha FROM made
			""", [json, who])
		]
	}

	static func drops(_ gone: [Drop], _ who: String) -> [(sql: String, args: [Any?])] {
		func list(_ items: [String]?) -> String? {
			items.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.map { String(decoding: $0, as: UTF8.self) }
		}
		return gone.filter { $0.sources != nil || $0.targets != nil }.map { drop in
			("""
			WITH gone AS (
				DELETE FROM edges e WHERE ($1::int IS NULL OR e.project = $1::int)
					AND ($2::text IS NULL OR e.source_kind = $2::text)
					AND ($3::jsonb IS NULL OR e.source IN (SELECT jsonb_array_elements_text($3::jsonb)))
					AND ($4::jsonb IS NULL OR e.rel IN (SELECT jsonb_array_elements_text($4::jsonb)))
					AND ($5::text IS NULL OR e.target_kind = $5::text)
					AND ($6::jsonb IS NULL OR e.target IN (SELECT jsonb_array_elements_text($6::jsonb)))
				RETURNING e.project, e.source_kind, e.source, e.rel, e.target_kind, e.target, e.commit_sha
			)
			INSERT INTO revisions (project, kind, id, who, change, commit_sha) SELECT project, source_kind, source, $7::text, jsonb_build_object('edge', 'drop', 'rel', rel, 'kind', target_kind, 'id', target), commit_sha FROM gone
			""", [drop.project, drop.sourceKind, list(drop.sources), list(drop.rels), drop.targetKind, list(drop.targets), who])
		}
	}

	static func puts(_ nodes: [GraphNode], _ who: String) -> [(sql: String, args: [Any?])] {
		guard !nodes.isEmpty else { return [] }
		let body = nodes.map { ["project": $0.project, "kind": $0.kind, "id": $0.id, "attrs": $0.attrs] as [String: Any] }
		let json = (try? JSONSerialization.data(withJSONObject: body)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
		return [("""
		WITH given AS (
			SELECT g.project, g.kind, g.id, g.attrs::jsonb AS attrs FROM jsonb_to_recordset($1::jsonb) AS g(project int, kind text, id text, attrs text)
		), old AS (
			SELECT n.project, n.kind, n.id, n.attrs FROM nodes n JOIN given g ON g.project = n.project AND g.kind = n.kind AND g.id = n.id
		), up AS (
			INSERT INTO nodes (project, kind, id, attrs) SELECT project, kind, id, attrs FROM given
			ON CONFLICT (project, kind, id) DO UPDATE SET attrs = excluded.attrs, at = now() WHERE nodes.attrs IS DISTINCT FROM excluded.attrs
			RETURNING project, kind, id, attrs
		)
		INSERT INTO revisions (project, kind, id, who, change) SELECT up.project, up.kind, up.id, $2::text, jsonb_build_object('attrs', up.attrs, 'was', (SELECT o.attrs FROM old o WHERE o.project = up.project AND o.kind = up.kind AND o.id = up.id)) FROM up
		""", [json, who])]
	}

	@discardableResult
	public func write(drop gone: [Drop] = [], add: [GraphEdge] = [], put nodes: [GraphNode] = [], with more: [(sql: String, args: [Any?])] = [], who: String = GraphStore.agent) -> Bool {
		let steps = GraphStore.drops(gone, who) + GraphStore.adds(add, who) + GraphStore.puts(nodes, who) + more
		return steps.isEmpty || batch(steps)
	}

	public func neighbours(_ project: Int, _ kind: String, _ id: String, depth: Int = 1, both: Bool = false, contained: Bool = false) -> [Hop] {
		rows(GraphStore.walk + "SELECT depth, rel, kind, id, path, trail[cardinality(trail)] FROM walk ORDER BY depth, seq", [project, kind, id, depth, both, "", contained]).map {
			Hop(depth: $0.int(0), rel: $0.text(1), kind: $0.text(2), id: $0.text(3), path: $0.text(4), from: $0.text(5))
		}
	}

	public func path(_ project: Int, from: (kind: String, id: String), to: (kind: String, id: String), depth: Int = 6, both: Bool = false, contained: Bool = false) -> [Hop]? {
		guard let found = rows(GraphStore.walk + "SELECT to_jsonb(trail || (kind || ':' || id)), to_jsonb(rels) FROM walk WHERE kind = $8::text AND id = $9::text ORDER BY depth LIMIT 1", [project, from.kind, from.id, depth, both, to.kind + ":" + to.id, contained, to.kind, to.id]).first,
			let trail = (try? JSONSerialization.jsonObject(with: Data(found.text(0).utf8))) as? [String], let rels = (try? JSONSerialization.jsonObject(with: Data(found.text(1).utf8))) as? [String] else { return nil }
		return trail.dropFirst().enumerated().map { at, key in
			let cut = key.firstIndex(of: ":") ?? key.endIndex
			return Hop(depth: at + 1, rel: rels[at], kind: String(key[..<cut]), id: String(key[key.index(after: cut)...]), path: "", from: trail[at])
		}
	}

	public func counts() -> (nodes: Int, edges: Int, revisions: Int, blobs: Int, files: Int, bytes: Int) {
		let row = rows("SELECT (SELECT count(*) FROM nodes), (SELECT count(*) FROM edges), (SELECT count(*) FROM revisions), (SELECT count(*) FROM blobs), (SELECT count(*) FROM file_revisions), (SELECT coalesce(sum(octet_length(content)), 0) FROM blobs)").first
		return (row?.int(0) ?? 0, row?.int(1) ?? 0, row?.int(2) ?? 0, row?.int(3) ?? 0, row?.int(4) ?? 0, row?.int(5) ?? 0)
	}

	public var vectors: Bool {
		if !found {
			found = rows("SELECT to_regclass('vectors') IS NOT NULL").first?.int(0) == 1
		}
		return found
	}

	public var version: String {
		rows("SHOW server_version").first?.text(0) ?? ""
	}

	@discardableResult
	public func importLinks(from store: Store, force: Bool = false) -> Int? {
		if !force, !rows("SELECT 1 FROM imports WHERE name = 'links'").isEmpty { return 0 }
		let edges = store.rows("SELECT project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at FROM links ORDER BY id").map {
			GraphEdge($0.int(0), $0.text(1), $0.int(2), $0.text(3), $0.text(4), $0.text(5), path: $0.text(6), commit: $0.text(7), at: $0.text(8))
		}
		let steps = GraphStore.adds(edges, "import") + [("INSERT INTO imports (name, rows) VALUES ('links', $1::int) ON CONFLICT (name) DO UPDATE SET rows = excluded.rows, at = now()", [edges.count])]
		return batch(steps) ? edges.count : nil
	}

	public final class Owner {
		let cluster: Cluster
		let links: Store?
		let size = 4
		let queue = DispatchQueue(label: "slycbar.graph")
		let waiting = NSCondition()
		var free: [Connection] = []
		var live = 0
		var listener: Int32 = -1
		var running = false

		public init(_ home: String, links: Store?) {
			cluster = Cluster(home)
			self.links = links
		}

		public func start() {
			running = true
			queue.async { self.open() }
		}

		public func tick() {
			queue.async {
				if self.running, !self.cluster.held, !self.cluster.ready { self.open() }
			}
		}

		public func stop() {
			running = false
			queue.sync {
				if self.listener >= 0 {
					close(self.listener)
					self.listener = -1
					unlink(self.cluster.owner)
				}
				self.waiting.lock()
				self.free = []
				self.waiting.broadcast()
				self.waiting.unlock()
				self.cluster.stop()
			}
		}

		func open() {
			guard running, let first = GraphStore(cluster.home, remote: false), let made = first.direct, !first.held else { return }
			var pool = [made]
			while pool.count < size, let more = Connection(cluster.info) { pool.append(more) }
			waiting.lock()
			free = pool
			live = pool.count
			waiting.broadcast()
			waiting.unlock()
			if let links { first.importLinks(from: links) }
			guard listener < 0 else { return }
			signal(SIGPIPE, SIG_IGN)
			unlink(cluster.owner)
			var address = sockaddr_un()
			address.sun_family = sa_family_t(AF_UNIX)
			address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
			guard cluster.owner.utf8.count < 104 else { return }
			withUnsafeMutableBytes(of: &address.sun_path) { room in
				cluster.owner.utf8CString.withUnsafeBytes { room.copyMemory(from: $0) }
			}
			let fd = socket(AF_UNIX, SOCK_STREAM, 0)
			let bound = withUnsafePointer(to: &address) {
				$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
			}
			guard fd >= 0, bound == 0, listen(fd, 32) == 0 else {
				if fd >= 0 { close(fd) }
				return
			}
			chmod(cluster.owner, 0o600)
			listener = fd
			Thread.detachNewThread {
				while true {
					let client = accept(fd, nil, nil)
					if client < 0 { break }
					Thread.detachNewThread { self.serve(client) }
				}
			}
		}

		func take() -> Connection? {
			waiting.lock()
			defer { waiting.unlock() }
			while free.isEmpty {
				guard running else { return nil }
				if live < size {
					live += 1
					waiting.unlock()
					let made = Connection(cluster.info)
					waiting.lock()
					if let made { return made }
					live -= 1
				}
				guard waiting.wait(until: Date().addingTimeInterval(15)) else { return nil }
			}
			return free.removeLast()
		}

		func give(_ used: Connection) {
			waiting.lock()
			guard used.lib.status(used.conn) == 0 else {
				live -= 1
				waiting.signal()
				waiting.unlock()
				return
			}
			free.append(used)
			waiting.signal()
			waiting.unlock()
		}

		func serve(_ client: Int32) {
			defer { close(client) }
			let lines = Lines(client)
			while let head = lines.next() {
				let part = Wire.fields(head)
				guard part.count == 2, part[0] == "B", let count = Int(part[1] ?? "") else { return }
				var steps: [(sql: String, args: [String?])] = []
				for _ in 0..<count {
					guard let row = lines.next() else { return }
					let cells = Wire.fields(row)
					steps.append((cells.first.flatMap { $0 } ?? "", Array(cells.dropFirst())))
				}
				guard let used = take() else {
					guard Wire.send(client, Wire.failed("no connection")) else { return }
					continue
				}
				let reply = used.batch(steps)
				give(used)
				guard Wire.send(client, Wire.reply(reply)) else { return }
			}
		}
	}
}

final class Lines {
	let fd: Int32
	var bytes: [UInt8] = []
	var start = 0

	init(_ fd: Int32) {
		self.fd = fd
	}

	func next() -> String? {
		var scanned = start
		while true {
			if let end = bytes[scanned...].firstIndex(of: 10) {
				let text = String(decoding: bytes[start..<end], as: UTF8.self)
				start = end + 1
				if start > 1 << 20 {
					bytes.removeFirst(start)
					start = 0
				}
				return text
			}
			scanned = bytes.count
			var chunk = [UInt8](repeating: 0, count: 1 << 16)
			let got = read(fd, &chunk, chunk.count)
			guard got > 0 else { return nil }
			bytes.append(contentsOf: chunk[0..<got])
		}
	}
}

enum Wire {
	static func escape(_ text: String?) -> String {
		guard let text else { return "\\N" }
		return text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\t", with: "\\t").replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\r", with: "\\r")
	}

	static func unescape(_ text: Substring) -> String? {
		if text == "\\N" { return nil }
		guard text.contains("\\") else { return String(text) }
		var out = String.UnicodeScalarView()
		var escaped = false
		for scalar in text.unicodeScalars {
			if escaped {
				out.append(scalar == "t" ? "\t" : scalar == "n" ? "\n" : scalar == "r" ? "\r" : scalar)
				escaped = false
			} else if scalar == "\\" {
				escaped = true
			} else {
				out.append(scalar)
			}
		}
		return String(out)
	}

	static func fields(_ line: String) -> [String?] {
		line.split(separator: "\t", omittingEmptySubsequences: false).map(unescape)
	}

	static func request(_ steps: [(sql: String, args: [String?])]) -> Data {
		var text = "B\t\(steps.count)\n"
		for step in steps {
			text += ([escape(step.sql)] + step.args.map(escape)).joined(separator: "\t") + "\n"
		}
		return Data(text.utf8)
	}

	static func reply(_ reply: Reply) -> Data {
		if let error = reply.error { return failed(error) }
		var text = "ok\t\(reply.changed)\t\(reply.cells.count)\t\(reply.types)\n"
		for row in reply.cells {
			text += row.map(escape).joined(separator: "\t") + "\n"
		}
		return Data(text.utf8)
	}

	static func failed(_ message: String) -> Data {
		Data(("err\t" + escape(message) + "\n").utf8)
	}

	static func send(_ fd: Int32, _ data: Data) -> Bool {
		var sent = 0
		return data.withUnsafeBytes { raw in
			while sent < raw.count {
				let wrote = write(fd, raw.baseAddress! + sent, raw.count - sent)
				if wrote <= 0 { return false }
				sent += wrote
			}
			return true
		}
	}
}

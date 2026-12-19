import CryptoKit
import Foundation
import Kit
import Store

enum History {
	struct Recorded {
		var skipped = false
		var branch = ""
		var files = 0
		var blobs = 0
		var symbols = 0
	}

	struct Event {
		var sha: String
		var at: String
		var branch: String
		var event: String
		var symbol: String
		var kind: String
		var path: String
		var from: String?
	}

	struct Change {
		var path: String
		var hash: String
		var mode: String
		var size: Int
		var keep: Bool
	}

	struct Revision {
		var sha: String
		var parents: [String]
		var at: String
		var author: String
		var subject: String
		var changes: [Change]
	}

	struct Tally {
		var commits = 0
		var revisions = 0
		var blobs = 0
		var bytes = 0
	}

	static let modes: Set<String> = ["100644", "100755", "120000"]
	static let emptyTree = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
	static let searchable = 262_144
	static let batchCommits = 100
	static let batchBytes = 4_000_000
	static let chain = "WITH RECURSIVE chain (sha, depth) AS (SELECT $2::text, 0 UNION ALL SELECT e.target, c.depth + 1 FROM chain c JOIN edges e ON e.project = $1::int AND e.source_kind = 'commit' AND e.source = c.sha AND e.rel = 'parent' AND e.target_kind = 'commit') "

	static func sql(_ language: String, _ container: String, _ name: String, _ kind: String) -> String {
		"CASE \(language) " + Parse.groups.sorted { $0.key < $1.key }.map { "WHEN '\($0.key)' THEN '\($0.value)'" }.joined(separator: " ") + " ELSE \(language) END || ':' || coalesce(\(container), '') || '.' || \(name) || ':' || \(kind)"
	}

	static func resolve(_ store: Store, _ project: Int) {
		store.exec("INSERT INTO symbol_keys (project_id, key) SELECT DISTINCT CAST(?1 AS bigint), \(sql("f.language", "s.container", "s.name", "s.kind")) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ?1 AND s.key_id IS NULL ON CONFLICT DO NOTHING", [project])
		store.exec("UPDATE symbols SET key_id = k.id FROM files f, symbol_keys k WHERE f.id = symbols.file_id AND f.project_id = ?1 AND symbols.key_id IS NULL AND k.project_id = ?1 AND k.key = \(sql("f.language", "symbols.container", "symbols.name", "symbols.kind"))", [project])
	}

	static func target(_ query: String) -> (name: String, container: String?) {
		let parts = query.replacingOccurrences(of: "::", with: ".").components(separatedBy: ".")
		return (parts.last ?? query, parts.count > 1 ? parts[parts.count - 2] : nil)
	}

	static func report(_ sha: String, _ done: Recorded) -> String {
		"history: \(sha.prefix(9)) \(done.branch) \(done.files) files, \(done.blobs) parsed, \(done.symbols) symbols"
	}

	static func objects(_ root: String, _ flag: String, _ hashes: [String]) -> [UInt8]? {
		let out = NSTemporaryDirectory() + "slycbar-blobs-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
		defer { try? FileManager.default.removeItem(atPath: out) }
		guard Base.run("/bin/sh", ["-c", "exec /usr/bin/git -C \"$0\" cat-file \"$2\" > \"$1\"", root, out, flag], input: hashes.joined(separator: "\n") + "\n").code == 0 else { return nil }
		return [UInt8](FileManager.default.contents(atPath: out) ?? Data())
	}

	static func blobs(_ root: String, _ hashes: [String]) -> [(hash: String, data: Data)]? {
		guard let bytes = objects(root, "--batch", hashes) else { return nil }
		var out: [(hash: String, data: Data)] = []
		var at = 0
		while at < bytes.count, let newline = bytes[at...].firstIndex(of: 10) {
			let head = String(decoding: bytes[at..<newline], as: UTF8.self).split(separator: " ")
			guard head.count == 3, head[1] == "blob", let size = Int(head[2]), newline + 1 + size <= bytes.count else {
				at = newline + 1
				continue
			}
			out.append((String(head[0]), Data(bytes[(newline + 1)..<(newline + 1 + size)])))
			at = newline + 1 + size + 1
		}
		return out
	}

	static func sizes(_ root: String, _ hashes: [String]) -> [String: Int]? {
		guard let bytes = objects(root, "--batch-check", hashes) else { return nil }
		var out: [String: Int] = [:]
		for line in String(decoding: bytes, as: UTF8.self).split(separator: "\n") {
			let head = line.split(separator: " ")
			if head.count == 3, let size = Int(head[2]) { out[String(head[0])] = size }
		}
		return out
	}

	static func revision(_ root: String, _ sha: String) -> Revision? {
		let meta = Base.run("/usr/bin/git", ["-C", root, "log", "-1", "--format=%P%x00%ct%x00%an%x00%s", sha])
		let fields = meta.out.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
		guard meta.code == 0, fields.count >= 4, let time = Double(fields[1]) else { return nil }
		let parents = fields[0].split(separator: " ").map(String.init)
		let listing = Base.run("/usr/bin/git", ["-C", root, "diff-tree", "-r", "-z", "--no-renames", parents.first ?? emptyTree, sha])
		guard listing.code == 0 else { return nil }
		let words = listing.out.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
		var entries: [(path: String, was: (mode: String, hash: String), now: (mode: String, hash: String))] = []
		for at in stride(from: 0, to: words.count - 1, by: 2) {
			let head = words[at].dropFirst().split(separator: " ")
			guard head.count == 5 else { continue }
			entries.append((words[at + 1], (String(head[0]), String(head[2])), (String(head[1]), String(head[3]))))
		}
		let asked = Set(entries.flatMap { [$0.was, $0.now] }.filter { modes.contains($0.mode) }.map(\.hash)).sorted()
		guard let sizes = asked.isEmpty ? [:] : sizes(root, asked) else { return nil }
		func held(_ side: (mode: String, hash: String), _ path: String) -> Bool {
			modes.contains(side.mode) && (sizes[side.hash] ?? Int.max) <= Index.largest && !Consent.ruled(root, "path", path, "index") && !Consent.ruled(root, "node", path, "index")
		}
		var changes: [Change] = []
		for entry in entries {
			if held(entry.now, entry.path) {
				changes.append(Change(path: entry.path, hash: entry.now.hash, mode: entry.now.mode, size: sizes[entry.now.hash] ?? 0, keep: Parse.language(entry.path) != "env"))
			} else if held(entry.was, entry.path) {
				changes.append(Change(path: entry.path, hash: "", mode: "", size: 0, keep: false))
			}
		}
		return Revision(sha: sha, parents: parents, at: ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: time)), author: fields[2], subject: fields[3].trimmingCharacters(in: .newlines), changes: changes)
	}

	static func keep(_ graph: GraphStore, _ project: Int, _ root: String, _ items: [Revision]) -> Tally? {
		var last: [String: (at: String, sha: String, change: Change)] = [:]
		for item in items {
			for change in item.changes where last[change.path].map({ $0.at <= item.at }) ?? true {
				last[change.path] = (item.at, item.sha, change)
			}
		}
		let wanted = Set(items.flatMap { $0.changes.filter(\.keep).map(\.hash) }).sorted()
		let held = Set(graph.rows("SELECT hash FROM blobs WHERE hash IN (SELECT jsonb_array_elements_text($1::jsonb))", [Base.text(wanted)]).map { $0.text(0) })
		let fresh = wanted.filter { !held.contains($0) }
		let searched = Set(last.values.filter { $0.change.keep && $0.change.size <= searchable }.map(\.change.hash))
		let load = Set(fresh).union(searched).sorted()
		guard let loaded = load.isEmpty ? [] : blobs(root, load) else { return nil }
		let data = Dictionary(loaded.map { ($0.hash, $0.data) }, uniquingKeysWith: { first, _ in first })
		guard fresh.allSatisfy({ data[$0] != nil }) else { return nil }
		var steps: [(sql: String, args: [Any?])] = fresh.map { ("INSERT INTO blobs (hash, content) VALUES ($1::text, $2::bytea) ON CONFLICT DO NOTHING", [$0, data[$0]]) }
		let rows = items.flatMap { item in item.changes.map { ["path": $0.path, "commit_sha": item.sha, "at": item.at, "hash": $0.hash, "mode": $0.mode] as [String: Any] } }
		if !rows.isEmpty {
			steps.append(("INSERT INTO file_revisions (project, path, commit_sha, at, hash, mode) SELECT $1::int, r.path, r.commit_sha, r.at, r.hash, r.mode FROM jsonb_to_recordset($2::jsonb) AS r(path text, commit_sha text, at timestamptz, hash text, mode text) ON CONFLICT DO NOTHING", [project, Base.text(rows)]))
			let texts = last.map { path, found -> [String: Any] in
				let body = found.change.keep && found.change.size <= searchable ? data[found.change.hash].flatMap { $0.contains(0) ? nil : String(data: $0, encoding: .utf8) } : nil
				return ["path": path, "commit_sha": found.sha, "body": body.map { $0 as Any } ?? NSNull()]
			}
			steps.append(("""
			WITH batch AS (
				SELECT c.path, c.commit_sha, c.body FROM jsonb_to_recordset($2::jsonb) AS c(path text, commit_sha text, body text)
			), newest AS (
				SELECT DISTINCT ON (f.path) f.path, f.commit_sha FROM file_revisions f WHERE f.project = $1::int AND f.path IN (SELECT path FROM batch) ORDER BY f.path, f.at DESC, f.seq DESC
			), gone AS (
				DELETE FROM texts t USING batch b JOIN newest n ON n.path = b.path AND n.commit_sha = b.commit_sha WHERE t.project = $1::int AND t.kind = 'file' AND t.id = b.path AND b.body IS NULL RETURNING t.id
			)
			INSERT INTO texts (project, kind, id, body) SELECT $1::int, 'file', b.path, b.body FROM batch b JOIN newest n ON n.path = b.path AND n.commit_sha = b.commit_sha WHERE b.body IS NOT NULL
			ON CONFLICT (project, kind, id) DO UPDATE SET body = excluded.body WHERE texts.body IS DISTINCT FROM excluded.body
			""", [project, Base.text(texts)]))
		}
		var edges: [GraphEdge] = []
		for item in items {
			edges += item.changes.map { GraphEdge(project, "commit", item.sha, "changes", "file", $0.path, path: $0.path, commit: item.sha, at: item.at) }
			edges += item.parents.enumerated().map { GraphEdge(project, "commit", item.sha, $0.offset == 0 ? "parent" : "merges", "commit", $0.element, commit: item.sha, at: item.at) }
		}
		let nodes = items.map { GraphNode(project, "commit", $0.sha, attrs: Base.text(["author": $0.author, "at": $0.at, "subject": $0.subject, "parents": $0.parents] as Json)) }
		guard graph.write(add: edges, put: nodes, with: steps) else { return nil }
		return Tally(commits: items.count, revisions: rows.count, blobs: fresh.count, bytes: fresh.reduce(0) { $0 + (data[$1]?.count ?? 0) })
	}

	static func run(_ store: Store, _ project: Int, _ root: String, _ shas: [String]) -> String? {
		let graph = Index.graph()
		let stored = Set(graph?.rows("SELECT id FROM nodes WHERE project = $1::int AND kind = 'commit' AND attrs ->> 'at' IS NOT NULL AND id IN (SELECT jsonb_array_elements_text($2::jsonb))", [project, Base.text(shas)]).map { $0.text(0) } ?? [])
		let todo = graph == nil ? 0 : shas.filter { !stored.contains($0) }.count
		var pending: [Revision] = []
		var weight = 0
		var total = Tally()
		func flush() -> Bool {
			guard let graph, !pending.isEmpty else { return true }
			guard let made = keep(graph, project, root, pending) else {
				_ = Base.fail("history: the graph store did not take the batch\(graph.error.isEmpty ? "" : ": " + graph.error)")
				return false
			}
			total.commits += made.commits
			total.revisions += made.revisions
			total.blobs += made.blobs
			total.bytes += made.bytes
			pending = []
			weight = 0
			Base.say("history: \(total.commits)/\(todo) commits kept, \(total.revisions) file revisions, \(total.blobs) new blobs, \(total.bytes) bytes")
			return true
		}
		for sha in shas {
			guard let done = record(store, project, root, sha) else { return sha }
			if !done.skipped { Base.say(report(sha, done)) }
			guard graph != nil, !stored.contains(sha) else { continue }
			guard let made = revision(root, sha) else { return sha }
			pending.append(made)
			weight += made.changes.reduce(0) { $0 + $1.size }
			if pending.count >= batchCommits || weight >= batchBytes, !flush() { return sha }
		}
		guard flush() else { return shas.last }
		if let graph, total.commits > 0 { _ = Memory.challenging(store, graph, project) }
		return nil
	}

	static func record(_ store: Store, _ project: Int, _ root: String, _ sha: String) -> Recorded? {
		if store.rows("SELECT 1 FROM commits WHERE project_id = ? AND sha = ?", [project, sha]).first != nil { return Recorded(skipped: true) }
		let meta = Base.run("/usr/bin/git", ["-C", root, "log", "-1", "--format=%P%n%ct", sha])
		let fields = meta.out.components(separatedBy: "\n")
		guard meta.code == 0, fields.count >= 2, let time = Double(fields[1]) else { return nil }
		let parent = fields[0].split(separator: " ").first.map(String.init) ?? ""
		let held = Base.run("/usr/bin/git", ["-C", root, "branch", "--contains", sha, "--format=%(HEAD)%(refname:short)"]).out.split(separator: "\n").filter { $0.count > 1 && !$0.dropFirst().hasPrefix("(") }
		let branch = (held.first { $0.hasPrefix("*") } ?? held.first).map { String($0.dropFirst()) } ?? Base.run("/usr/bin/git", ["-C", root, "rev-parse", "--abbrev-ref", "HEAD"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
		let listing = Base.run("/usr/bin/git", ["-C", root, "ls-tree", "-r", "-l", "-z", sha])
		guard listing.code == 0 else { return nil }
		var entries: [(path: String, hash: String)] = []
		for entry in listing.out.split(separator: "\0") {
			guard let tab = entry.firstIndex(of: "\t") else { continue }
			let head = entry[..<tab].split(separator: " ")
			guard head.count == 4, head[1] == "blob", head[0] != "120000", let size = Int(head[3]), size <= Index.largest else { continue }
			let path = String(entry[entry.index(after: tab)...])
			guard Parse.language(path) != nil, !path.split(separator: "/").contains(where: { Index.skipped.contains(String($0)) }), !Consent.ruled(root, "path", path, "index"), !Consent.ruled(root, "node", path, "index") else { continue }
			entries.append((path, String(head[2])))
		}
		var ids: [String: Int] = [:]
		var named: [String: String] = [:]
		for entry in entries where named[entry.hash] == nil { named[entry.hash] = entry.path }
		let hashes = named.keys.sorted()
		for start in stride(from: 0, to: hashes.count, by: 500) {
			for row in store.rows("SELECT hash, id FROM blobs WHERE hash IN (\(hashes[start..<min(start + 500, hashes.count)].map { "'\($0)'" }.joined(separator: ",")))") {
				ids[row.text(0)] = row.int(1)
			}
		}
		let fresh = hashes.filter { ids[$0] == nil }
		guard let contents = fresh.isEmpty ? [] : blobs(root, fresh) else { return nil }
		var parsed = [(parsed: Parsed, bodies: [String], digest: String, fresh: Bool)?](repeating: nil, count: contents.count)
		parsed.withUnsafeMutableBufferPointer { buffer in
			let slots = buffer
			DispatchQueue.concurrentPerform(iterations: contents.count) { at in
				let path = named[contents[at].hash] ?? ""
				let digest = Index.digest(contents[at].data)
				let hit = Cache.get(store, digest, path)
				let found = hit ?? Parse.run(path, contents[at].data)
				let lines = Parse.lines([UInt8](contents[at].data))
				slots[at] = (found, found.symbols.map { symbol in
					var hasher = SHA256()
					if found.language == "env" {
						hasher.update(data: Data(symbol.name.utf8))
					} else {
						let from = max(symbol.line - 1, 0)
						for line in from..<max(from, min(symbol.end, lines.count)) {
							hasher.update(data: lines[line])
							hasher.update(data: [10])
						}
					}
					return hasher.finalize().map { String(format: "%02x", $0) }.joined()
				}, digest, hit == nil)
			}
		}
		let stamp = Tasks.stamp()
		var done = Recorded(branch: branch)
		let stored = store.transaction {
			store.exec("INSERT INTO commits (project_id, sha, branch, parent, at) VALUES (?, ?, ?, ?, ?)", [project, sha, branch, parent, ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: time))])
			Cache.put(store, contents.indices.compactMap { at in parsed[at].flatMap { $0.fresh ? (hash: $0.digest, path: named[contents[at].hash] ?? "", parsed: $0.parsed) : nil } })
			for (at, item) in contents.enumerated() {
				guard let found = parsed[at] else { continue }
				let id = store.rows("INSERT INTO blobs (hash, language, size, lines, parsed_at) VALUES (?, ?, ?, ?, ?) RETURNING id", [item.hash, found.parsed.language, item.data.count, found.parsed.lines, stamp]).first?.int(0) ?? 0
				ids[item.hash] = id
				store.many("INSERT INTO blob_symbols (blob_id, kind, name, container, line, end_line, signature, body) VALUES (?, ?, ?, ?, ?, ?, ?, ?)", found.parsed.symbols.enumerated().map { [id, $0.element.kind, $0.element.name, $0.element.container, $0.element.line, $0.element.end, $0.element.signature, found.bodies[$0.offset]] })
				done.blobs += 1
				done.symbols += found.parsed.symbols.count
			}
			store.many("INSERT INTO trees (project_id, commit_sha, path, blob_id) VALUES (?, ?, ?, ?)", entries.compactMap { entry in ids[entry.hash].map { [project, sha, entry.path, $0] } })
			done.files = entries.filter { ids[$0.hash] != nil }.count
			store.exec("INSERT INTO symbol_keys (project_id, key) SELECT DISTINCT CAST(?1 AS bigint), \(sql("b.language", "bs.container", "bs.name", "bs.kind")) FROM trees t JOIN blobs b ON b.id = t.blob_id JOIN blob_symbols bs ON bs.blob_id = b.id WHERE t.project_id = ?1 AND t.commit_sha = ?2 ON CONFLICT DO NOTHING", [project, sha])
		}
		return stored ? done : nil
	}

	static func definitions(_ store: Store, _ project: Int, _ sha: String, _ query: String) -> [Row] {
		let (name, container) = target(query)
		return store.rows("SELECT bs.kind, bs.container, bs.name, t.path, bs.line, bs.end_line, bs.signature FROM trees t JOIN blob_symbols bs ON bs.blob_id = t.blob_id WHERE t.project_id = ? AND t.commit_sha = ? AND bs.name = ? AND (CAST(? AS text) IS NULL OR bs.container = ? OR t.path LIKE '%' || ? || '%') ORDER BY t.path, bs.line", [project, sha, name, container, container, container])
	}

	static func files(_ store: Store, _ project: Int, _ sha: String, _ dir: String?) -> [Row] {
		store.rows("SELECT t.path, b.language, b.lines FROM trees t JOIN blobs b ON b.id = t.blob_id WHERE t.project_id = ?1 AND t.commit_sha = ?2 AND (CAST(?3 AS text) IS NULL OR t.path = ?3 OR t.path LIKE ?3 || '/%') ORDER BY t.path", [project, sha, dir])
	}

	static func events(_ store: Store, _ project: Int, _ query: String) -> [Event] {
		let (name, container) = target(query)
		var parents: [String: String] = [:]
		var commits: [(sha: String, branch: String, parent: String, at: String)] = []
		for row in store.rows("SELECT sha, branch, parent, at FROM commits WHERE project_id = ?", [project]) {
			parents[row.text(0)] = row.text(2)
			commits.append((row.text(0), row.text(1), row.text(2), row.text(3)))
		}
		var depths: [String: Int] = [:]
		func depth(_ sha: String) -> Int {
			if let known = depths[sha] { return known }
			let parent = parents[sha] ?? ""
			let value = parents[parent] == nil ? 0 : depth(parent) + 1
			depths[sha] = value
			return value
		}
		let order = commits.sorted { ($0.at, depth($0.sha), $0.sha) < ($1.at, depth($1.sha), $1.sha) }
		var held: [String: [String: [String: [String]]]] = [:]
		var shown: [String: (kind: String, label: String)] = [:]
		for row in store.rows("SELECT t.commit_sha, \(sql("b.language", "bs.container", "bs.name", "bs.kind")), bs.kind, bs.container, bs.name, t.path, bs.body FROM trees t JOIN blobs b ON b.id = t.blob_id JOIN blob_symbols bs ON bs.blob_id = t.blob_id WHERE t.project_id = ? AND bs.name = ? AND (CAST(? AS text) IS NULL OR bs.container = ? OR t.path LIKE '%' || ? || '%')", [project, name, container, container, container]) {
			held[row.text(0), default: [:]][row.text(1), default: [:]][row.text(5), default: []].append(row.text(6))
			shown[row.text(1)] = (row.text(2), (row.has(3) ? row.text(3) + "." : "") + row.text(4))
		}
		var out: [Event] = []
		for (at, commit) in order.enumerated() {
			let base: String?
			if parents[commit.parent] != nil {
				base = commit.parent
			} else if commit.parent.isEmpty {
				base = ""
			} else {
				base = order[..<at].last { $0.at < commit.at }?.sha
			}
			guard let base else { continue }
			let before = held[base] ?? [:]
			let after = held[commit.sha] ?? [:]
			for key in Set(before.keys).union(after.keys).sorted() {
				let was = (before[key] ?? [:]).mapValues { $0.sorted().joined(separator: ",") }
				let now = (after[key] ?? [:]).mapValues { $0.sorted().joined(separator: ",") }
				let gone = Set(was.keys).subtracting(now.keys).sorted()
				let new = Set(now.keys).subtracting(was.keys).sorted()
				func emit(_ event: String, _ path: String, _ from: String? = nil) {
					out.append(Event(sha: commit.sha, at: commit.at, branch: commit.branch, event: event, symbol: shown[key]?.label ?? key, kind: shown[key]?.kind ?? "", path: path, from: from))
				}
				if !gone.isEmpty, !new.isEmpty {
					emit("moved", new.joined(separator: ", "), gone.joined(separator: ", "))
					if gone.map({ was[$0] ?? "" }).sorted() != new.map({ now[$0] ?? "" }).sorted() { emit("changed", new.joined(separator: ", ")) }
				} else if !new.isEmpty {
					emit("added", new.joined(separator: ", "))
				} else if !gone.isEmpty {
					emit("removed", gone.joined(separator: ", "))
				}
				for path in Set(was.keys).intersection(now.keys).sorted() where was[path] != now[path] {
					emit("changed", path)
				}
			}
		}
		return out
	}

	static func history(_ args: [String], _ root: String) -> Int32 {
		let (named, words) = Memory.options(args)
		let count = words.first.flatMap { Int($0) } ?? 30
		guard let store = Index.open(), let project = Index.project(store, root, create: true) else { return Base.fail("index: cannot open \(Index.database)", 1) }
		let revs = Base.run("/usr/bin/git", ["-C", root, "rev-list"] + (named["all"] != nil ? ["--reverse", "--topo-order"] : ["-n", String(count)]) + ["HEAD"])
		guard revs.code == 0 else { return Base.fail("index: \(root) has no commits to record", 1) }
		if Index.graph() == nil { Base.say("history: the graph store of \(Index.database) is not kept, file content is not recorded; SLYCBAR_PG names a cluster") }
		if let failed = run(store, project, root, revs.out.split(separator: "\n").map(String.init)) { return Base.fail("index: cannot record \(failed)", 1) }
		return 0
	}

	static func commit(_ graph: GraphStore, _ project: Int, _ word: String) -> String? {
		let word = word.lowercased()
		guard (4...40).contains(word.count), word.allSatisfy({ $0.isHexDigit }) else {
			_ = Base.fail("index: \(word) is not a commit hash, give at least 4 hex digits", 1)
			return nil
		}
		let found = graph.rows("SELECT id FROM nodes WHERE project = $1::int AND kind = 'commit' AND attrs ->> 'at' IS NOT NULL AND id LIKE $2::text || '%' ORDER BY id LIMIT 2", [project, word]).map { $0.text(0) }
		guard found.count == 1 else {
			_ = Base.fail(found.isEmpty ? "index: commit \(word) is not in the store, run slybar index history" : "index: \(word) names more than one commit", 1)
			return nil
		}
		return found[0]
	}

	static func checkout(_ args: [String], _ root: String) -> Int32 {
		let (named, words) = Memory.options(args)
		let tree = named["tree"]
		guard tree == nil ? (1...2).contains(words.count) : words.count == 1 else { return Base.fail(Index.usage, 2) }
		guard let (_, project) = Index.opened(root) else { return 1 }
		guard let graph = Index.graph() else { return Base.fail("index: the graph store of \(Index.database) is not kept, SLYCBAR_PG names its folder", 1) }
		let fm = FileManager.default
		if let tree {
			guard let sha = commit(graph, project, tree) else { return 1 }
			if let gap = graph.rows(chain + "SELECT c.sha FROM chain c LEFT JOIN nodes n ON n.project = $1::int AND n.kind = 'commit' AND n.id = c.sha WHERE n.attrs ->> 'at' IS NULL LIMIT 1", [project, sha]).first {
				return Base.fail("index: the history of \(sha.prefix(9)) is not whole in the store, \(gap.text(0).prefix(9)) is missing, run slybar index history --all", 1)
			}
			let folder = words[0]
			var directory: ObjCBool = false
			if fm.fileExists(atPath: folder, isDirectory: &directory), !directory.boolValue || !((try? fm.contentsOfDirectory(atPath: folder)) ?? []).isEmpty { return Base.fail("index: \(folder) is not an empty folder", 1) }
			let files = graph.rows(chain + "SELECT DISTINCT ON (f.path) f.path, f.hash, f.mode FROM chain c JOIN file_revisions f ON f.project = $1::int AND f.commit_sha = c.sha ORDER BY f.path, c.depth", [project, sha]).filter { !$0.text(1).isEmpty }
			var absent = 0
			for file in files {
				guard !file.text(0).split(separator: "/").contains("..") else { return Base.fail("index: \(file.text(0)) leaves \(folder)", 1) }
				guard let held = graph.rows("SELECT content FROM blobs WHERE hash = $1::text", [file.text(1)]).first else {
					absent += 1
					continue
				}
				let target = folder + "/" + file.text(0)
				try? fm.createDirectory(atPath: (target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
				if file.text(2) == "120000" {
					guard (try? fm.createSymbolicLink(atPath: target, withDestinationPath: String(decoding: held.data(0), as: UTF8.self))) != nil else { return Base.fail("index: cannot write \(target)", 1) }
				} else {
					guard fm.createFile(atPath: target, contents: held.data(0), attributes: [.posixPermissions: file.text(2) == "100755" ? 0o755 : 0o644]) else { return Base.fail("index: cannot write \(target)", 1) }
				}
			}
			Base.say("checkout: \(files.count - absent) files of \(sha.prefix(9)) written to \(folder)" + (absent > 0 ? ", \(absent) not held, env files are never stored" : ""))
			return 0
		}
		let path = words[0].hasPrefix("./") ? String(words[0].dropFirst(2)) : words[0]
		let row: Row?
		if words.count > 1 {
			guard let sha = commit(graph, project, words[1]) else { return 1 }
			row = graph.rows(chain + "SELECT f.hash, f.commit_sha FROM chain c JOIN file_revisions f ON f.project = $1::int AND f.commit_sha = c.sha AND f.path = $3::text ORDER BY c.depth LIMIT 1", [project, sha, path]).first
		} else {
			row = graph.rows("SELECT hash, commit_sha FROM file_revisions WHERE project = $1::int AND path = $2::text ORDER BY at DESC, seq DESC LIMIT 1", [project, path]).first
		}
		guard let row else { return Base.fail("index: \(path) has no revision in the store" + (words.count > 1 ? " at \(words[1])" : ""), 1) }
		guard !row.text(0).isEmpty else { return Base.fail("index: \(path) is not held at \(row.text(1).prefix(9)), it was deleted there or is over \(Index.largest) bytes", 1) }
		guard let held = graph.rows("SELECT content FROM blobs WHERE hash = $1::text", [row.text(0)]).first else {
			return Base.fail("index: the content of \(path) at \(row.text(1).prefix(9)) is not stored" + (Parse.language(path) == "env" ? ", env files are never stored" : ""), 1)
		}
		FileHandle.standardOutput.write(held.data(0))
		return 0
	}

	static func revisions(_ args: [String], _ root: String) -> Int32 {
		let (named, words) = Memory.options(args)
		guard words.count == 1 else { return Base.fail(Index.usage, 2) }
		guard let (_, project) = Index.opened(root) else { return 1 }
		guard let graph = Index.graph() else { return Base.fail("index: the graph store of \(Index.database) is not kept, SLYCBAR_PG names its folder", 1) }
		let path = words[0].hasPrefix("./") ? String(words[0].dropFirst(2)) : words[0]
		let found = graph.rows("SELECT f.commit_sha, to_char(f.at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"'), coalesce(n.attrs ->> 'author', ''), coalesce(n.attrs ->> 'subject', ''), f.hash FROM file_revisions f LEFT JOIN nodes n ON n.project = f.project AND n.kind = 'commit' AND n.id = f.commit_sha WHERE f.project = $1::int AND f.path = $2::text ORDER BY f.at DESC, f.seq DESC", [project, path])
		guard !found.isEmpty else { return Base.fail("index: \(path) has no revision in the store", 1) }
		let piped = named["json"] != nil || isatty(1) == 0
		for row in found {
			if piped {
				Base.say(Base.text(["commit": row.text(0), "at": row.text(1), "author": row.text(2), "subject": row.text(3), "hash": row.text(4), "deleted": row.text(4).isEmpty] as Json))
			} else {
				Base.say("\(row.text(0).prefix(9))\t\(row.text(1))\t\(row.text(2))\t\(row.text(3))" + (row.text(4).isEmpty ? "\tdeleted" : ""))
			}
		}
		return 0
	}

	static func at(_ args: [String], _ root: String) -> Int32 {
		let (named, words) = Memory.options(args)
		guard words.count >= 2, words[1] == "find" && words.count == 3 || words[1] == "files" && words.count <= 3 else { return Base.fail(Index.usage, 2) }
		guard let (store, project) = Index.opened(root) else { return 1 }
		let resolved = Base.run("/usr/bin/git", ["-C", root, "rev-parse", "--verify", "--quiet", words[0] + "^{commit}"])
		let sha = resolved.out.trimmingCharacters(in: .whitespacesAndNewlines)
		guard resolved.code == 0, !sha.isEmpty else { return Base.fail("index: \(words[0]) is no commit of \(root)", 1) }
		guard store.rows("SELECT 1 FROM commits WHERE project_id = ? AND sha = ?", [project, sha]).first != nil else { return Base.fail("index: \(sha.prefix(9)) is not recorded, run slybar index history", 1) }
		let piped = named["json"] != nil || isatty(1) == 0
		let limit = Int(named["limit"] ?? "")
		if words[1] == "find" {
			let defs = definitions(store, project, sha, words[2])
			for (at, row) in defs.prefix(limit ?? 200).enumerated() {
				if piped {
					var item: Json = ["commit": sha, "kind": row.text(0), "name": row.text(2), "path": row.text(3), "line": row.int(4), "end": row.int(5), "signature": row.text(6)]
					if row.has(1) { item["container"] = row.text(1) }
					Base.say(Base.text(item))
				} else {
					if at == 0 { Base.say("definitions \(defs.count) at \(sha.prefix(9))") }
					Base.say("  \(at + 1)\t\(row.text(0))\t\(row.has(1) ? row.text(1) + "." : "")\(row.text(2))\t\(row.text(3)):\(row.int(4))-\(row.int(5))\t\(row.text(6))")
				}
			}
			return defs.isEmpty ? 1 : 0
		}
		let dir = words.count > 2 ? words[2].trimmingCharacters(in: CharacterSet(charactersIn: "/")) : nil
		let all = files(store, project, sha, dir)
		for row in all.prefix(limit ?? all.count) {
			Base.say(piped ? Base.text(["commit": sha, "path": row.text(0), "language": row.text(1), "lines": row.int(2)] as Json) : row.text(0))
		}
		return all.isEmpty ? 1 : 0
	}

	static func log(_ args: [String], _ root: String) -> Int32 {
		let (named, words) = Memory.options(args)
		guard let query = words.first else { return Base.fail(Index.usage, 2) }
		guard let (store, project) = Index.opened(root) else { return 1 }
		guard store.rows("SELECT 1 FROM commits WHERE project_id = ?", [project]).first != nil else { return Base.fail("index: no commit of \(root) is recorded, run slybar index history", 1) }
		let piped = named["json"] != nil || isatty(1) == 0
		let found = events(store, project, query)
		for event in found.suffix(Int(named["limit"] ?? "") ?? 50) {
			if piped {
				var item: Json = ["commit": event.sha, "at": event.at, "branch": event.branch, "event": event.event, "symbol": event.symbol, "kind": event.kind, "path": event.path]
				if let from = event.from { item["from"] = from }
				Base.say(Base.text(item))
			} else {
				Base.say("\(event.sha.prefix(9))\t\(event.at)\t\(event.branch)\t\(event.event)\t\(event.symbol)\t\(event.from.map { $0 + " -> " } ?? "")\(event.path)")
			}
		}
		return found.isEmpty ? 1 : 0
	}
}

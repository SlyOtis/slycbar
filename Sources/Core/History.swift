import CryptoKit
import Foundation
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

	static func sql(_ language: String, _ container: String, _ name: String, _ kind: String) -> String {
		"CASE \(language) " + Parse.groups.sorted { $0.key < $1.key }.map { "WHEN '\($0.key)' THEN '\($0.value)'" }.joined(separator: " ") + " ELSE \(language) END || ':' || coalesce(\(container), '') || '.' || \(name) || ':' || \(kind)"
	}

	static func resolve(_ store: Store, _ project: Int) {
		store.exec("INSERT OR IGNORE INTO symbol_keys (project_id, key) SELECT DISTINCT ?1, \(sql("f.language", "s.container", "s.name", "s.kind")) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ?1 AND s.key_id IS NULL", [project])
		store.exec("UPDATE symbols SET key_id = k.id FROM files f, symbol_keys k WHERE f.id = symbols.file_id AND f.project_id = ?1 AND symbols.key_id IS NULL AND k.project_id = ?1 AND k.key = \(sql("f.language", "symbols.container", "symbols.name", "symbols.kind"))", [project])
	}

	static func target(_ query: String) -> (name: String, container: String?) {
		let parts = query.replacingOccurrences(of: "::", with: ".").components(separatedBy: ".")
		return (parts.last ?? query, parts.count > 1 ? parts[parts.count - 2] : nil)
	}

	static func report(_ sha: String, _ done: Recorded) -> String {
		"history: \(sha.prefix(9)) \(done.branch) \(done.files) files, \(done.blobs) parsed, \(done.symbols) symbols"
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
		var contents: [(hash: String, data: Data)] = []
		if !fresh.isEmpty {
			let out = NSTemporaryDirectory() + "slycbar-blobs-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
			defer { try? FileManager.default.removeItem(atPath: out) }
			guard Base.run("/bin/sh", ["-c", "exec /usr/bin/git -C \"$0\" cat-file --batch > \"$1\"", root, out], input: fresh.joined(separator: "\n") + "\n").code == 0 else { return nil }
			let bytes = [UInt8](FileManager.default.contents(atPath: out) ?? Data())
			var at = 0
			while at < bytes.count, let newline = bytes[at...].firstIndex(of: 10) {
				let head = String(decoding: bytes[at..<newline], as: UTF8.self).split(separator: " ")
				guard head.count == 3, head[1] == "blob", let size = Int(head[2]), newline + 1 + size <= bytes.count else {
					at = newline + 1
					continue
				}
				contents.append((String(head[0]), Data(bytes[(newline + 1)..<(newline + 1 + size)])))
				at = newline + 1 + size + 1
			}
		}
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
				store.exec("INSERT INTO blobs (hash, language, size, lines, parsed_at) VALUES (?, ?, ?, ?, ?)", [item.hash, found.parsed.language, item.data.count, found.parsed.lines, stamp])
				let id = store.last
				ids[item.hash] = id
				store.many("INSERT INTO blob_symbols (blob_id, kind, name, container, line, end_line, signature, body) VALUES (?, ?, ?, ?, ?, ?, ?, ?)", found.parsed.symbols.enumerated().map { [id, $0.element.kind, $0.element.name, $0.element.container, $0.element.line, $0.element.end, $0.element.signature, found.bodies[$0.offset]] })
				done.blobs += 1
				done.symbols += found.parsed.symbols.count
			}
			store.many("INSERT INTO trees (project_id, commit_sha, path, blob_id) VALUES (?, ?, ?, ?)", entries.compactMap { entry in ids[entry.hash].map { [project, sha, entry.path, $0] } })
			done.files = entries.filter { ids[$0.hash] != nil }.count
			store.exec("INSERT OR IGNORE INTO symbol_keys (project_id, key) SELECT DISTINCT ?1, \(sql("b.language", "bs.container", "bs.name", "bs.kind")) FROM trees t JOIN blobs b ON b.id = t.blob_id JOIN blob_symbols bs ON bs.blob_id = b.id WHERE t.project_id = ?1 AND t.commit_sha = ?2", [project, sha])
		}
		return stored ? done : nil
	}

	static func definitions(_ store: Store, _ project: Int, _ sha: String, _ query: String) -> [Row] {
		let (name, container) = target(query)
		return store.rows("SELECT bs.kind, bs.container, bs.name, t.path, bs.line, bs.end_line, bs.signature FROM trees t JOIN blob_symbols bs ON bs.blob_id = t.blob_id WHERE t.project_id = ? AND t.commit_sha = ? AND bs.name = ? AND (? IS NULL OR bs.container = ? OR t.path LIKE '%' || ? || '%') ORDER BY t.path, bs.line", [project, sha, name, container, container, container])
	}

	static func files(_ store: Store, _ project: Int, _ sha: String, _ dir: String?) -> [Row] {
		store.rows("SELECT t.path, b.language, b.lines FROM trees t JOIN blobs b ON b.id = t.blob_id WHERE t.project_id = ?1 AND t.commit_sha = ?2 AND (?3 IS NULL OR t.path = ?3 OR t.path LIKE ?3 || '/%') ORDER BY t.path", [project, sha, dir])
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
		for row in store.rows("SELECT t.commit_sha, \(sql("b.language", "bs.container", "bs.name", "bs.kind")), bs.kind, bs.container, bs.name, t.path, bs.body FROM trees t JOIN blobs b ON b.id = t.blob_id JOIN blob_symbols bs ON bs.blob_id = t.blob_id WHERE t.project_id = ? AND bs.name = ? AND (? IS NULL OR bs.container = ? OR t.path LIKE '%' || ? || '%')", [project, name, container, container, container]) {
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
		let (_, words) = Memory.options(args)
		let count = words.first.flatMap { Int($0) } ?? 30
		guard let store = Index.open(), let project = Index.project(store, root, create: true) else { return Base.fail("index: cannot open \(Index.database)", 1) }
		let revs = Base.run("/usr/bin/git", ["-C", root, "rev-list", "-n", String(count), "HEAD"])
		guard revs.code == 0 else { return Base.fail("index: \(root) has no commits to record", 1) }
		for sha in revs.out.split(separator: "\n").map(String.init) {
			guard let done = record(store, project, root, sha) else { return Base.fail("index: cannot record \(sha)", 1) }
			if !done.skipped { Base.say(report(sha, done)) }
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

import AppKit
import SwiftUI
import SQLite3

final class Index {
	var db: OpaquePointer?
	var filled: [String: Int] = [:]
	var scanning: Set<String> = []
	let queue = DispatchQueue(label: "no.slytech.slyed.index", qos: .userInitiated)
	let fleeting = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
	static let sources: Set<String> = ["swift", "go", "rs", "ts", "tsx", "mts", "js", "jsx", "mjs", "cjs", "vue", "svelte", "py", "rb", "java", "kt", "c", "h", "cpp", "hpp", "m", "mm", "cs", "php", "lua", "zig", "dart", "ex", "exs", "scala", "sh", "tengo"]
	static let loose: Set<String> = ["const", "let", "var", "val"]
	static let declared = try? NSRegularExpression(pattern: "^([ \\t]*)(?:(?:export|default|public|private|internal|fileprivate|open|static|final|async|pub|override|abstract|declare|unsafe|extern|inline|virtual|mutating|nonisolated)[ \\t]+)*(func|function|fn|def|class|struct|enum|protocol|interface|type|trait|extension|impl|module|const|let|var|val)[ \\t]+(?:\\([^)\\n]*\\)[ \\t]*)?([A-Za-z_$][\\w$]*)", options: [.anchorsMatchLines])

	init() {
		queue.async {
			try? FileManager.default.createDirectory(atPath: cache, withIntermediateDirectories: true)
			guard sqlite3_open(cache + "/index.sqlite", &self.db) == SQLITE_OK else {
				self.db = nil
				return
			}
			["PRAGMA journal_mode = WAL", "PRAGMA synchronous = NORMAL", "PRAGMA temp_store = MEMORY", "PRAGMA mmap_size = 268435456",
				"CREATE TABLE IF NOT EXISTS files (id INTEGER PRIMARY KEY, root TEXT NOT NULL, path TEXT NOT NULL, name TEXT NOT NULL, stamp REAL NOT NULL DEFAULT 0)",
				"CREATE UNIQUE INDEX IF NOT EXISTS files_path ON files (root, path)",
				"CREATE VIRTUAL TABLE IF NOT EXISTS names USING fts5(path, tokenize = 'trigram')",
				"CREATE TABLE IF NOT EXISTS symbols (id INTEGER PRIMARY KEY, file INTEGER NOT NULL, name TEXT NOT NULL, kind TEXT NOT NULL, line INTEGER NOT NULL)",
				"CREATE INDEX IF NOT EXISTS symbols_file ON symbols (file)",
				"CREATE VIRTUAL TABLE IF NOT EXISTS marks USING fts5(name, tokenize = 'trigram')"].forEach { self.ask($0) }
		}
	}

	func bind(_ statement: OpaquePointer?, _ args: [Any]) {
		for (at, arg) in args.enumerated() {
			if let number = arg as? Int {
				sqlite3_bind_int64(statement, Int32(at + 1), Int64(number))
			} else if let number = arg as? Double {
				sqlite3_bind_double(statement, Int32(at + 1), number)
			} else {
				sqlite3_bind_text(statement, Int32(at + 1), arg as? String ?? "", -1, fleeting)
			}
		}
	}

	@discardableResult
	func ask(_ sql: String, _ args: [Any] = []) -> [[String]] {
		var statement: OpaquePointer?
		guard db != nil, sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
		defer { sqlite3_finalize(statement) }
		bind(statement, args)
		var found: [[String]] = []
		let wide = sqlite3_column_count(statement)
		while sqlite3_step(statement) == SQLITE_ROW {
			found.append((0..<wide).map { sqlite3_column_text(statement, $0).map { String(cString: $0) } ?? "" })
		}
		return found
	}

	func each(_ sql: String, _ sets: [[Any]]) {
		var statement: OpaquePointer?
		guard db != nil, sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
		for args in sets {
			bind(statement, args)
			sqlite3_step(statement)
			sqlite3_reset(statement)
		}
		sqlite3_finalize(statement)
	}

	func put(_ root: String, _ paths: [String]) {
		queue.sync {
			var hasher = Hasher()
			hasher.combine(paths)
			let sum = hasher.finalize()
			guard db != nil, filled[root] != sum else { return }
			let had = Set(ask("SELECT path FROM files WHERE root = ?", [root]).map { $0[0] })
			let kept = Set(paths)
			let gone = had.subtracting(kept).map { [root, $0] as [Any] }
			ask("BEGIN")
			let owned = "(SELECT id FROM files WHERE root = ? AND path = ?)"
			each("DELETE FROM marks WHERE rowid IN (SELECT id FROM symbols WHERE file IN " + owned + ")", gone)
			each("DELETE FROM symbols WHERE file IN " + owned, gone)
			each("DELETE FROM names WHERE rowid IN " + owned, gone)
			each("DELETE FROM files WHERE root = ? AND path = ?", gone)
			var file: OpaquePointer?
			var name: OpaquePointer?
			if sqlite3_prepare_v2(db, "INSERT INTO files (root, path, name) VALUES (?, ?, ?)", -1, &file, nil) == SQLITE_OK,
				sqlite3_prepare_v2(db, "INSERT INTO names (rowid, path) VALUES (?, ?)", -1, &name, nil) == SQLITE_OK {
				for path in paths where !had.contains(path) {
					bind(file, [root, path, (path as NSString).lastPathComponent])
					sqlite3_step(file)
					sqlite3_reset(file)
					bind(name, [Int(sqlite3_last_insert_rowid(db)), path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : path])
					sqlite3_step(name)
					sqlite3_reset(name)
				}
			}
			sqlite3_finalize(file)
			sqlite3_finalize(name)
			ask("COMMIT")
			filled[root] = sum
		}
		scan(root)
	}

	static func symbols(_ text: String) -> [(String, String, Int)] {
		guard let declared else { return [] }
		let whole = text as NSString
		var found: [(String, String, Int)] = []
		var line = 1
		var at = 0
		for match in declared.matches(in: text, range: NSRange(location: 0, length: whole.length)) {
			var seek = NSRange(location: at, length: match.range.location - at)
			while seek.length > 0 {
				let hit = whole.range(of: "\n", options: .literal, range: seek)
				guard hit.location != NSNotFound else { break }
				line += 1
				seek = NSRange(location: hit.location + 1, length: match.range.location - hit.location - 1)
			}
			at = match.range.location
			let kind = whole.substring(with: match.range(at: 2))
			if loose.contains(kind), match.range(at: 1).length > 0 { continue }
			found.append((whole.substring(with: match.range(at: 3)), kind, line))
			if found.count >= 400 { break }
		}
		return found
	}

	func keep(_ batch: [(Int, Double, [(String, String, Int)])]) {
		guard db != nil, !batch.isEmpty else { return }
		ask("BEGIN")
		each("DELETE FROM marks WHERE rowid IN (SELECT id FROM symbols WHERE file = ?)", batch.map { [$0.0] })
		each("DELETE FROM symbols WHERE file = ?", batch.map { [$0.0] })
		var symbol: OpaquePointer?
		var mark: OpaquePointer?
		if sqlite3_prepare_v2(db, "INSERT INTO symbols (file, name, kind, line) VALUES (?, ?, ?, ?)", -1, &symbol, nil) == SQLITE_OK,
			sqlite3_prepare_v2(db, "INSERT INTO marks (rowid, name) VALUES (?, ?)", -1, &mark, nil) == SQLITE_OK {
			for (file, _, symbols) in batch {
				for (name, kind, line) in symbols {
					bind(symbol, [file, name, kind, line])
					sqlite3_step(symbol)
					sqlite3_reset(symbol)
					bind(mark, [Int(sqlite3_last_insert_rowid(db)), name])
					sqlite3_step(mark)
					sqlite3_reset(mark)
				}
			}
		}
		sqlite3_finalize(symbol)
		sqlite3_finalize(mark)
		each("UPDATE files SET stamp = ? WHERE id = ?", batch.map { [$0.1, $0.0] })
		ask("COMMIT")
	}

	func scan(_ root: String) {
		queue.async {
			guard self.db != nil, !self.scanning.contains(root) else { return }
			self.scanning.insert(root)
			let known = self.ask("SELECT id, path, stamp FROM files WHERE root = ?", [root])
			DispatchQueue.global(qos: .utility).async {
				let fm = FileManager.default
				var batch: [(Int, Double, [(String, String, Int)])] = []
				for row in known where Index.sources.contains((row[1] as NSString).pathExtension.lowercased()) {
					guard let id = Int(row[0]), let facts = try? fm.attributesOfItem(atPath: row[1]), let changed = facts[.modificationDate] as? Date, (facts[.size] as? NSNumber)?.intValue ?? 0 < 512000 else { continue }
					let stamp = changed.timeIntervalSince1970
					guard abs(stamp - (Double(row[2]) ?? 0)) > 0.01, let data = fm.contents(atPath: row[1]) else { continue }
					batch.append((id, stamp, Index.symbols(String(decoding: data, as: UTF8.self))))
					if batch.count >= 200 {
						let held = batch
						batch = []
						self.queue.async { self.keep(held) }
					}
				}
				let held = batch
				self.queue.async {
					self.keep(held)
					self.scanning.remove(root)
				}
			}
		}
	}

	func get(_ root: String, _ text: String, _ limit: Int) -> [String] {
		queue.sync {
			let q = text.lowercased()
			guard !q.isEmpty else {
				return ask("SELECT path FROM files WHERE root = ? ORDER BY path LIMIT ?", [root, limit]).map { $0[0] }
			}
			var found: [String] = []
			if q.count > 2 {
				found = ask("SELECT f.path FROM names JOIN files f ON f.id = names.rowid WHERE names MATCH ? AND f.root = ? LIMIT 400", ["\"" + q.replacingOccurrences(of: "\"", with: "\"\"") + "\"", root]).map { $0[0] }
			}
			if found.count < limit {
				let held = Set(found)
				let apart = "%" + q.map { "%_\\".contains($0) ? "\\" + String($0) : String($0) }.joined(separator: "%") + "%"
				found += ask("SELECT path FROM files WHERE root = ? AND substr(path, ?) LIKE ? ESCAPE '\\' LIMIT 400", [root, root.count + 2, apart]).map { $0[0] }.filter { !held.contains($0) }
			}
			var ranked: [(Int, String)] = []
			for path in found {
				let name = (path as NSString).lastPathComponent.lowercased()
				if let hit = name.range(of: q) {
					ranked.append((name.distance(from: name.startIndex, to: hit.lowerBound) * 10 + name.count, path))
				} else {
					ranked.append((10000 + path.count, path))
				}
			}
			ranked.sort { $0.0 < $1.0 }
			var best = ranked.prefix(limit).map { $0.1 }
			if best.count < limit, q.count > 3 {
				let letters = Array(q.filter { $0 != "\"" })
				let grams = Set((0..<max(0, letters.count - 2)).map { String(letters[$0..<$0 + 3]) })
				let near = ask("SELECT f.path FROM names JOIN files f ON f.id = names.rowid WHERE names MATCH ? AND f.root = ? ORDER BY bm25(names) LIMIT ?", [grams.sorted().map { "\"" + $0 + "\"" }.joined(separator: " OR "), root, limit * 2]).map { $0[0] }
				best += near.filter { !best.contains($0) }.prefix(limit - best.count)
			}
			return best
		}
	}

	func getSymbols(_ root: String, _ text: String, _ limit: Int) -> [[String]] {
		queue.sync {
			let q = text.lowercased()
			guard q.count > 2 else { return [] }
			let found = ask("SELECT s.name, s.kind, f.path, s.line FROM marks JOIN symbols s ON s.id = marks.rowid JOIN files f ON f.id = s.file WHERE marks MATCH ? AND f.root = ? LIMIT 300", ["\"" + q.replacingOccurrences(of: "\"", with: "\"\"") + "\"", root])
			return Array(found.map { row -> (Int, [String]) in
				let name = row[0].lowercased()
				return (name == q ? 0 : name.hasPrefix(q) ? name.count : 1000 + name.count, row)
			}.sorted { $0.0 < $1.0 }.prefix(limit).map { $0.1 })
		}
	}
}

import AppKit
import SwiftUI
import SQLite3

struct Inspection {
	struct Link: Identifiable {
		var id: String
		var title: String
		var path: String
		var line: Int
		var count: Int
		var symbol: Int
	}

	struct Symbol: Identifiable {
		var id: Int
		var kind: String
		var name: String
		var line: Int
		var refs: Int
		var files: Int
		var unused: Bool
		var callers: [Link] = []
		var calls: [Link] = []
		var changes: [Int] = []
	}

	struct Value: Identifiable {
		var id: String
		var kind: String
		var value: String
		var lines: String
		var places: Int
		var files: Int
		var elsewhere: [Link] = []
	}

	struct Dependency: Identifiable {
		var id: String
		var name: String
		var version: String
		var manifest: String
		var line: Int
		var here: Int
		var files: Int
		var uses: Int
	}

	static let runs = "SELECT coalesce(u.refs_in, 0) FROM index_runs r LEFT JOIN index_run_uses u ON u.run_id = r.id AND u.path = ?2 WHERE r.project_id = (SELECT id FROM projects WHERE root = ?1) AND r.id IN (SELECT DISTINCT run_id FROM index_run_uses) ORDER BY r.id DESC LIMIT 30"
	static let symbolChanges = "SELECT c.at FROM task_change_symbols x JOIN task_changes c ON c.id = x.change_id JOIN symbols s ON s.name = x.name JOIN files f ON f.id = s.file_id AND f.path = c.path WHERE c.project_id = (SELECT id FROM projects WHERE root = ?1) AND s.id = ?2"
	static let named = "'function','method','type','component','table','view','sql_function'"

	var root = ""
	var relative = ""
	var problem = ""
	var symbols: [Symbol] = []
	var constants: [Symbol] = []
	var values: [Value] = []
	var dependencies: [Dependency] = []
	var commits: [Int] = []
	var changes: [Int] = []
	var refs: [Int] = []
	var tasks: [Link] = []
	var millis = 0.0

	static func stamp(_ text: String) -> Double? {
		if let date = ISO8601DateFormatter().date(from: text) { return date.timeIntervalSince1970 }
		let day = DateFormatter()
		day.dateFormat = "yyyy-MM-dd"
		return day.date(from: String(text.prefix(10)))?.timeIntervalSince1970
	}

	static func weeks(_ stamps: [Double], _ count: Int = 26) -> [Int] {
		var out = [Int](repeating: 0, count: count)
		let now = Date().timeIntervalSince1970
		for stamp in stamps {
			let back = Int((now - stamp) / 604800)
			if back >= 0, back < count { out[count - 1 - back] += 1 }
		}
		return out
	}

	static func commits(_ root: String, _ relative: String) -> [Double] {
		String(decoding: git(root, ["log", "--since=26 weeks ago", "--format=%ct", "--", relative]).out, as: UTF8.self).split(separator: "\n").compactMap { Double($0) }
	}

	static func load(_ path: String) -> Inspection {
		let started = Date()
		var out = Inspection()
		out.root = projectRoot(path)
		out.relative = path.hasPrefix(out.root + "/") ? String(path.dropFirst(out.root.count + 1)) : (path as NSString).lastPathComponent
		guard library() != nil else {
			out.problem = "no index at " + database + ", Index Now builds it"
			return out
		}
		let root = out.root
		func rows(_ sql: String, _ args: [String] = []) -> [[String]] {
			var found: [[String]] = []
			each(sql, [root] + args) { found.append($0) }
			return found
		}
		guard !rows("SELECT id FROM projects WHERE root = ?1").isEmpty else {
			out.problem = "no index at " + database + ", Index Now builds it"
			return out
		}
		guard let file = rows("SELECT id FROM files WHERE project_id = (SELECT id FROM projects WHERE root = ?1) AND path = ?2", [out.relative]).first?.first else {
			out.problem = out.relative + " is not in the index, Index Now adds it"
			return out
		}
		let n = { (text: String) in Int(text) ?? 0 }
		var callers: [Int: [Link]] = [:]
		var calls: [Int: [Link]] = [:]
		var changed: [Int: [Double]] = [:]
		for row in rows("SELECT r.symbol_id, c.id, coalesce(c.container || '.', '') || c.name, f.path, c.line, count(*) FROM refs r JOIN symbols c ON c.id = r.caller_id JOIN files f ON f.id = c.file_id JOIN symbols s ON s.id = r.symbol_id WHERE s.file_id = ?2 GROUP BY r.symbol_id, c.id ORDER BY 6 DESC", [file]) {
			callers[n(row[0]), default: []].append(Link(id: "c\(row[0]):\(row[1])", title: row[2], path: row[3], line: n(row[4]), count: n(row[5]), symbol: n(row[1])))
		}
		for row in rows("SELECT r.caller_id, t.id, coalesce(t.container || '.', '') || t.name, f.path, t.line, count(*) FROM refs r JOIN symbols t ON t.id = r.symbol_id JOIN files f ON f.id = t.file_id JOIN symbols s ON s.id = r.caller_id WHERE s.file_id = ?2 GROUP BY r.caller_id, t.id ORDER BY 6 DESC", [file]) {
			calls[n(row[0]), default: []].append(Link(id: "t\(row[0]):\(row[1])", title: row[2], path: row[3], line: n(row[4]), count: n(row[5]), symbol: n(row[1])))
		}
		for row in rows("SELECT s.id, f.path, min(r.line), count(*) FROM refs r JOIN files f ON f.id = r.file_id JOIN symbols s ON s.id = r.symbol_id WHERE s.file_id = ?2 AND s.kind IN ('const', 'variable') GROUP BY s.id, f.path ORDER BY 4 DESC", [file]) {
			calls[n(row[0]), default: []].append(Link(id: "u\(row[0]):\(row[1])", title: row[1], path: row[1], line: n(row[2]), count: n(row[3]), symbol: 0))
		}
		for row in rows("SELECT s.id, c.at FROM task_change_symbols x JOIN task_changes c ON c.id = x.change_id JOIN symbols s ON s.name = x.name AND s.file_id = ?2 WHERE c.project_id = (SELECT id FROM projects WHERE root = ?1) AND c.path = ?3", [file, out.relative]) {
			if let at = stamp(row[1]) { changed[n(row[0]), default: []].append(at) }
		}
		for row in rows("SELECT s.id, s.kind, coalesce(s.container || '.', '') || s.name, s.line, coalesce(u.refs, 0), coalesce(u.files, 0), coalesce(CAST(u.unused AS integer), 0) FROM symbols s LEFT JOIN symbol_uses u ON u.symbol_id = s.id WHERE s.file_id = ?2 AND s.kind IN (\(named), 'const', 'variable') ORDER BY s.line", [file]) {
			let id = n(row[0])
			let symbol = Symbol(id: id, kind: row[1], name: row[2], line: n(row[3]), refs: n(row[4]), files: n(row[5]), unused: row[6] == "1", callers: callers[id] ?? [], calls: calls[id] ?? [], changes: weeks(changed[id] ?? []))
			if ["const", "variable"].contains(row[1]) { out.constants.append(symbol) } else { out.symbols.append(symbol) }
		}
		for row in rows("SELECT l.kind, l.value, (SELECT string_agg(CAST(x.line AS text), ',' ORDER BY x.line) FROM (SELECT DISTINCT m.line FROM literals m WHERE m.file_id = l.file_id AND m.kind = l.kind AND m.value = l.value) x), u.places, u.files FROM literals l JOIN literal_uses u ON u.project_id = (SELECT id FROM projects WHERE root = ?1) AND u.kind = l.kind AND u.value = l.value WHERE l.file_id = ?2 GROUP BY l.kind, l.value, l.file_id, u.places, u.files ORDER BY u.files DESC, u.places DESC LIMIT 60", [file]) {
			let elsewhere = rows("SELECT f.path, l.line FROM literals l JOIN files f ON f.id = l.file_id WHERE f.project_id = (SELECT id FROM projects WHERE root = ?1) AND l.kind = ?2 AND l.value = ?3 AND l.file_id != ?4 ORDER BY f.path LIMIT 6", [row[0], row[1], file]).map { Link(id: $0[0] + ":" + $0[1], title: $0[0], path: $0[0], line: n($0[1]), count: 1, symbol: 0) }
			out.values.append(Value(id: row[0] + ":" + row[1], kind: row[0], value: row[1], lines: row[2], places: n(row[3]), files: n(row[4]), elsewhere: elsewhere))
		}
		for row in rows("SELECT d.name, d.version, m.path, d.line, i.uses, coalesce(u.files, 0), coalesce(u.uses, 0) FROM imports i JOIN dependencies d ON d.id = i.dependency_id JOIN files m ON m.id = d.file_id LEFT JOIN dependency_uses u ON u.dependency_id = d.id WHERE i.file_id = ?2 ORDER BY u.files DESC", [file]) {
			out.dependencies.append(Dependency(id: row[0] + row[2], name: row[0], version: row[1], manifest: row[2], line: n(row[3]), here: n(row[4]), files: n(row[5]), uses: n(row[6])))
		}
		for row in rows("SELECT i.to_module, i.uses, (SELECT count(DISTINCT o.file_id) FROM imports o JOIN files p ON p.id = o.file_id WHERE p.project_id = (SELECT id FROM projects WHERE root = ?1) AND o.to_module = i.to_module), (SELECT coalesce(sum(o.uses), 0) FROM imports o JOIN files p ON p.id = o.file_id WHERE p.project_id = (SELECT id FROM projects WHERE root = ?1) AND o.to_module = i.to_module) FROM imports i WHERE i.file_id = ?2 AND i.to_module IS NOT NULL AND i.dependency_id IS NULL", [file]) {
			out.dependencies.append(Dependency(id: "std:" + row[0], name: row[0], version: "", manifest: "", line: 0, here: n(row[1]), files: n(row[2]), uses: n(row[3])))
		}
		for row in rows("SELECT DISTINCT t.slug, t.id FROM task_changes c JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id WHERE c.project_id = (SELECT id FROM projects WHERE root = ?1) AND c.path = ?2 ORDER BY t.id DESC", [out.relative]) {
			out.tasks.append(Link(id: row[1], title: row[0], path: "", line: 1, count: 0, symbol: 0))
		}
		out.commits = weeks(commits(out.root, out.relative))
		out.changes = weeks(rows("SELECT at FROM task_changes WHERE project_id = (SELECT id FROM projects WHERE root = ?1) AND path = ?2", [out.relative]).compactMap { stamp($0[0]) })
		out.refs = rows(runs, [out.relative]).map { n($0[0]) }.reversed()
		out.millis = Date().timeIntervalSince(started) * 1000
		return out
	}
}

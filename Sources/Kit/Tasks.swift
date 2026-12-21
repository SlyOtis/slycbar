import Foundation
import Store

public enum Tasks {
	public static func primary(_ dir: String? = nil) -> String {
		let first = Base.run("/usr/bin/git", ["worktree", "list", "--porcelain"], dir: dir).out.split(separator: "\n").first.map(String.init) ?? ""
		return first.hasPrefix("worktree ") ? String(first.dropFirst(9)) : ""
	}
	public static let main: String = primary()
	public static let fields = ["id", "parent", "depends", "relations", "plan", "title", "type", "domain", "size", "status", "tree", "session", "review", "blocked_from", "retries", "github", "assignee", "description", "tags", "scope", "repos", "skills", "base", "commits", "created_at", "updated_at", "images", "fanout"]
	public static let columns = fields.filter { GraphStore.relational[$0] == nil && $0 != "plan" }
	private static var held: Int?
	public static var project: Int { held ?? 0 }

	public static func store(_ create: Bool = false) -> Store? {
		guard !main.isEmpty, let store = Index.open() else { return nil }
		if held == nil { held = Index.project(store, main, create: create) }
		return held == nil ? nil : store
	}
	public static func row(_ file: String) -> Int {
		Int(file.prefix { $0.isNumber }) ?? 0
	}

	// What one command has read of the tasks: a task's columns come in one row, a list of tasks in one query,
	// every edge field of every task in one graph query, the worktrees in one `git worktree list`.
	// It lives only inside `reading`, on the thread that opened it; a write through `set`, `create`, `related`
	// and `git` keeps it true.
	public final class Snapshot {
		public var rows: [Int: [String: String]] = [:]
		public var slugs: [Int: String] = [:]
		public var whole = false
		public var lists: [String: [Int]] = [:]
		public var ties: [Int: [String: [String]]]?
		public var worktrees: [(path: String, branch: String)]?
	}

	private static let slot = "slycbar.tasks.reading"

	public static var snapshot: Snapshot? {
		Thread.current.threadDictionary[slot] as? Snapshot
	}

	public static func reading<T>(_ body: () -> T) -> T {
		guard snapshot == nil else { return body() }
		Thread.current.threadDictionary[slot] = Snapshot()
		defer { Thread.current.threadDictionary.removeObject(forKey: slot) }
		return body()
	}

	public static func forget() {
		if snapshot != nil { Thread.current.threadDictionary[slot] = Snapshot() }
	}

	private static func cell(_ held: Any?) -> String {
		(held as? String) ?? (held as? Int64).map { String($0) } ?? (held as? Double).map { String($0) } ?? ""
	}

	public static func fetch(_ clause: String, _ args: [Any?]) -> [(id: Int, slug: String, fields: [String: String])] {
		guard let store = store() else { return [] }
		return store.rows("SELECT slug, " + columns.joined(separator: ", ") + " FROM tasks WHERE project_id = ?" + clause, [project] + args).map { one in
			var made: [String: String] = [:]
			for (at, column) in columns.enumerated() { made[column] = cell(one[at + 1]) }
			return (one.int(1), one.text(0), made)
		}.sorted { $0.id < $1.id }
	}

	public static func name(_ id: Int) -> String {
		"\(id)-\(snapshot?.slugs[id] ?? "")"
	}

	public static func list(_ key: String, _ clause: String, _ args: [Any?], _ keep: ([String: String]) -> Bool) -> [String] {
		guard snapshot != nil else {
			return (store()?.rows("SELECT id, slug FROM tasks WHERE project_id = ?" + clause, [project] + args) ?? []).sorted { $0.int(0) < $1.int(0) }.map { "\($0.int(0))-\($0.text(1))" }
		}
		if snapshot?.whole == true, let held = snapshot?.rows {
			return held.filter { keep($0.value) }.keys.sorted().map(name)
		}
		if let ids = snapshot?.lists[key] { return ids.map(name) }
		let found = fetch(clause, args)
		for one in found {
			snapshot?.rows[one.id] = one.fields
			snapshot?.slugs[one.id] = one.slug
		}
		snapshot?.lists[key] = found.map(\.id)
		if clause.isEmpty { snapshot?.whole = true }
		return found.map { name($0.id) }
	}

	public static func files() -> [String] {
		list("", "", []) { _ in true }
	}

	private static func values(_ task: Int, fresh: Bool = false) -> [String: String] {
		if !fresh, let held = snapshot?.rows[task] { return held }
		if !fresh, snapshot?.whole == true { return [:] }
		guard let one = fetch(" AND id = ?", [task]).first else { return [:] }
		if snapshot != nil {
			snapshot?.rows[task] = one.fields
			snapshot?.slugs[task] = one.slug
		}
		return one.fields
	}

	public static func get(_ file: String, _ key: String, fresh: Bool = false) -> String {
		guard fields.contains(key) else { return "" }
		let task = row(file)
		guard GraphStore.relational[key] != nil || key == "plan" else {
			return values(task, fresh: fresh)[key] ?? ""
		}
		_ = store()
		if fresh { snapshot?.ties = nil }
		let held = tied(task, key)
		return GraphStore.single.contains(key) || key == "plan" ? held.first ?? "" : "[" + held.joined(separator: ", ") + "]"
	}

	private static func tied(_ task: Int, _ key: String) -> [String] {
		guard snapshot != nil else { return edges(project, task, key) }
		if snapshot?.ties == nil {
			let pairs = GraphStore.relational.sorted { $0.key < $1.key }.map { "('\($0.key)', '\($0.value)')" }.joined(separator: ", ")
			var held: [Int: [String: [String]]] = [:]
			for edge in Index.graph()?.rows("SELECT seq, source, rel, target FROM edges WHERE project = $1::int AND source_kind = 'task' AND (rel, target_kind) IN (\(pairs)) UNION ALL SELECT seq, target, 'plan', source FROM edges WHERE project = $1::int AND source_kind = 'plan' AND rel = 'planned' AND target_kind = 'task' ORDER BY 1", [project]) ?? [] {
				if let at = Int(edge.text(1)) { held[at, default: [:]][edge.text(2), default: []].append(edge.text(3)) }
			}
			snapshot?.ties = held
		}
		return snapshot?.ties?[task]?[key] ?? []
	}

	public static func edges(_ project: Int, _ task: Int, _ key: String, graph: GraphStore? = Index.graph()) -> [String] {
		guard let graph else { return [] }
		if key == "plan" {
			return graph.rows("SELECT source FROM edges WHERE project = $1::int AND source_kind = 'plan' AND rel = 'planned' AND target_kind = 'task' AND target = $2::text ORDER BY seq", [project, task]).map { $0.text(0) }
		}
		return graph.rows("SELECT target FROM edges WHERE project = $1::int AND source_kind = 'task' AND source = $2::text AND rel = $3::text AND target_kind = $4::text ORDER BY seq", [project, task, key, GraphStore.relational[key]]).map { $0.text(0) }
	}

	public static func sessions(_ project: Int, _ only: [String]? = nil) -> [(task: Int, session: String)] {
		(Index.graph()?.rows("SELECT source, target FROM edges WHERE project = $1::int AND source_kind = 'task' AND rel = 'session' AND target_kind = 'session' AND ($2::jsonb IS NULL OR target IN (SELECT jsonb_array_elements_text($2::jsonb))) ORDER BY source::int", [project, only.map { Base.text($0) }]) ?? []).compactMap { held in Int(held.text(0)).map { ($0, held.text(1)) } }
	}

	public static func stamp() -> String {
		ISO8601DateFormatter().string(from: Date())
	}

	public static func idle(_ entries: [(at: Int, file: String)]? = nil) -> Bool {
		if let entries { return !entries.contains { ["doing", "review", "testing"].contains(get($0.file, "status")) } }
		return store()?.rows("SELECT 1 FROM tasks WHERE project_id = ? AND status IN ('doing', 'review', 'testing') LIMIT 1", [project]).isEmpty ?? true
	}
}

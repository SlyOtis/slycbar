import Foundation
import Store

enum Tasks {
	static let domains = ["frontend", "data", "access", "backend", "documentation"]
	static let kinds = ["feature", "bug", "check"]
	static let askable = ["frontend": ["name", "component"], "data": ["name", "drop"], "access": ["holder", "level"], "backend": ["contract"]]
	static let usage = "usage: slybar tasks board|next [n]|show <id>|section <id> <heading>|focus [<domain>|none]|take \"<title>\" <slug> <feature|bug|check> <domain> [words] [--size s|m|l|xl] [--anyway]|plan \"<the order in words>\"|run [<plan id>]|scope <id> [path|glob ...]|steps <id>|align <id>|label <id> <feature|bug|check> <domain> [s|m|l|xl]|stop <id>|tree <id> [id ...]|serve [id ...]|pass [--at <iso>|--in <n>m|h|d] [--every <n>m|h|d]|pass --list|pass --cancel|accept <id> <who> \"<reason of at least 6 words>\"|ask <id|session> <Q<n>> <words> --why \"<at least 6 words>\" [--about <topic>] [--shape text|yes-no|choice] [--choices \"a|b\"] --option <answer> --option <answer> --option <answer> --summary \"<one line>\" [--unchecked \"<line>\" ...] [--anyway]|ask <id|session> <T<n>> <what the step does> --shape todo [--command \"<exact command>\"] [--link <url>]|ask <id|session> <D<n>> <what was decided> --shape decision|answer <id|session> <Q<n>|T<n>|D<n>> <words> [--withdrawn|--done|--dismissed|--deleted]|questions [status|wait [seconds]]|points|links|report <id> [n]|report <id> put <agent> <state> <commit|-> \"<sentence>\"|reports [id ...]|ready|land <id>|close [stop|remove|keep] [--apply]|get <id> <key>|put <id> <key> [value]|path <id>|rebranch <id> <number>|audit|upgrade|backfill|brief <id> [--for <agent>]|gate <id> [--cause code|env|data|scope] [--all|--claims]|cost [id]|agents|wait [id|status|all] [seconds, 1 to 3600]|regrade [days]|fanout <id> <n>|fanout waves [limit]|mutate <id> [most]|context <id> [--json] [--show <n>]|solution <id> [--json]|activity <id> [n] [--json]|events [--since <id>] [--json]|rows [--keys <key,key>] [--status <state,state>] [--agent <session>] [--project <root|name>] [--json]|target <id> --url <u> --selector <s> [--source <file:line>] [--browser <b> --tab <t> --pid <p>] [--rect <x,y,width,height>] [--styles <digest>] [--shot <png>]|where <id> [--json]|ledger [<id>]|ledger drift|ledger <id> add <name> \"<what it keeps, at least 6 words>\" <path ...>|ledger <id> sync <name>|ledger <id> retire <name>"

	static func primary(_ dir: String? = nil) -> String {
		let first = Base.run("/usr/bin/git", ["worktree", "list", "--porcelain"], dir: dir).out.split(separator: "\n").first.map(String.init) ?? ""
		return first.hasPrefix("worktree ") ? String(first.dropFirst(9)) : ""
	}
	static let main: String = primary()
	static var board: String { main + "/.claude/tasks" }
	static var name: String { (main as NSString).lastPathComponent }
	static let facts: Json = facts(of: main)

	private struct Slots { var items: [Int: Any] = [:] }

	static func flat(_ value: Any, _ path: [String]) -> [[Any?]] {
		let name = path.joined(separator: "\u{1f}")
		switch value {
		case let map as Json: return map.isEmpty ? [[name, "map", ""]] : map.sorted { $0.key < $1.key }.flatMap { flat($0.value, path + [$0.key]) }
		case let list as [Any]: return list.isEmpty ? [[name, "array", ""]] : list.enumerated().flatMap { flat($1, path + ["[\($0)]"]) }
		case let number as NSNumber: return CFGetTypeID(number) == CFBooleanGetTypeID() ? [[name, "bool", number.boolValue ? "true" : "false"]] : [[name, "number", "\(number)"]]
		case let text as String: return [[name, "string", text]]
		default: return []
		}
	}

	private static func place(_ node: inout Any?, _ path: ArraySlice<String>, _ leaf: Any) {
		guard let step = path.first else {
			node = leaf
			return
		}
		if step.hasPrefix("["), let at = Int(step.dropFirst().dropLast()) {
			var list = node as? Slots ?? Slots()
			var child = list.items[at]
			place(&child, path.dropFirst(), leaf)
			list.items[at] = child
			node = list
		} else {
			var map = node as? Json ?? [:]
			var child = map[step]
			place(&child, path.dropFirst(), leaf)
			map[step] = child
			node = map
		}
	}

	private static func plain(_ node: Any) -> Any {
		if let list = node as? Slots { return list.items.sorted { $0.key < $1.key }.map { plain($0.value) } }
		if let map = node as? Json { return map.mapValues(plain) }
		return node
	}

	static func facts(of root: String) -> Json {
		guard !root.isEmpty, let store = Index.open() else { return [:] }
		if !store.reading { Tools.take(store, [root]) }
		guard let project = Index.project(store, root) else { return [:] }
		var tree: Json = [:]
		for row in store.rows("SELECT key, name, kind, value FROM project_facts WHERE project_id = ? ORDER BY key, name", [project]) {
			let leaf: Any
			switch row.text(2) {
			case "bool": leaf = row.text(3) == "true"
			case "number": leaf = Int(row.text(3)) ?? Double(row.text(3)) ?? 0
			case "map": leaf = Json()
			case "array": leaf = [Any]()
			default: leaf = row.text(3)
			}
			var node = tree[row.text(0)]
			place(&node, row.text(1).split(separator: "\u{1f}").map(String.init)[...], leaf)
			tree[row.text(0)] = node
		}
		return tree.mapValues(plain)
	}

	static func facts(put values: Json, of root: String) -> Bool {
		guard let store = Index.open(), !store.reading else { return false }
		Tools.take(store, [root])
		guard let project = Index.project(store, root, create: true) else { return false }
		return store.transaction {
			for (key, value) in values {
				store.exec("DELETE FROM project_facts WHERE project_id = ? AND key = ?", [project, key])
				store.many("INSERT INTO project_facts (project_id, key, name, kind, value) VALUES (?, ?, ?, ?, ?)", flat(value, []).map { [project, key] + $0 })
			}
		}
	}
	static func branch(_ facts: Json) -> String { (facts["branch"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "main" }
	static var dev: String { branch(facts) }
	static var serving: String { (facts["dev"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "just dev" }
	static var local: Bool { facts["local"] as? Bool == true }

	@discardableResult
	static func git(_ args: [String], _ dir: String? = nil) -> (code: Int32, out: String) {
		let ran = Base.run("/usr/bin/git", args, dir: dir ?? main)
		if snapshot != nil, let first = args.first, ["worktree", "checkout", "switch", "branch"].contains(first), args.dropFirst().first != "list" { snapshot?.worktrees = nil }
		return (ran.code, ran.out.trimmingCharacters(in: .whitespacesAndNewlines))
	}

	static let fields = ["id", "parent", "depends", "relations", "plan", "title", "type", "domain", "size", "status", "tree", "session", "review", "blocked_from", "retries", "github", "assignee", "description", "tags", "scope", "repos", "skills", "base", "commits", "created_at", "updated_at", "images", "fanout"]
	static let columns = fields.filter { GraphStore.relational[$0] == nil && $0 != "plan" }
	private static var held: Int?
	static var project: Int { held ?? 0 }

	static func store(_ create: Bool = false) -> Store? {
		guard !main.isEmpty, let store = Index.open() else { return nil }
		if held == nil { held = Index.project(store, main, create: create) }
		return held == nil ? nil : store
	}

	static var agent: String {
		Base.env["SLYCBAR_AGENT"].flatMap { $0.isEmpty ? nil : $0 } ?? "session"
	}

	static func row(_ file: String) -> Int {
		Int(file.prefix { $0.isNumber }) ?? 0
	}

	static func legacy(_ root: String) -> [String] {
		let folder = root + "/.claude/tasks"
		return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { name in
			let digits = name.prefix { $0.isNumber }
			return !digits.isEmpty && name.dropFirst(digits.count).hasPrefix("-") && name.hasSuffix(".md")
		}.sorted { row($0) < row($1) }.map { folder + "/" + $0 }
	}

	// What one command has read of the tasks: a task's columns come in one row, a list of tasks in one query,
	// every edge field of every task in one graph query, the worktrees in one `git worktree list`.
	// It lives only inside `reading`, on the thread that opened it; a write through `set`, `create`, `related`
	// and `git` keeps it true.
	private final class Snapshot {
		var rows: [Int: [String: String]] = [:]
		var slugs: [Int: String] = [:]
		var whole = false
		var lists: [String: [Int]] = [:]
		var ties: [Int: [String: [String]]]?
		var worktrees: [(path: String, branch: String)]?
	}

	private static let slot = "slycbar.tasks.reading"

	private static var snapshot: Snapshot? {
		Thread.current.threadDictionary[slot] as? Snapshot
	}

	static func reading<T>(_ body: () -> T) -> T {
		guard snapshot == nil else { return body() }
		Thread.current.threadDictionary[slot] = Snapshot()
		defer { Thread.current.threadDictionary.removeObject(forKey: slot) }
		return body()
	}

	private static func forget() {
		if snapshot != nil { Thread.current.threadDictionary[slot] = Snapshot() }
	}

	private static func cell(_ held: Any?) -> String {
		(held as? String) ?? (held as? Int64).map { String($0) } ?? (held as? Double).map { String($0) } ?? ""
	}

	private static func fetch(_ clause: String, _ args: [Any?]) -> [(id: Int, slug: String, fields: [String: String])] {
		guard let store = store() else { return [] }
		return store.rows("SELECT slug, " + columns.joined(separator: ", ") + " FROM tasks WHERE project_id = ?" + clause, [project] + args).map { one in
			var made: [String: String] = [:]
			for (at, column) in columns.enumerated() { made[column] = cell(one[at + 1]) }
			return (one.int(1), one.text(0), made)
		}.sorted { $0.id < $1.id }
	}

	private static func name(_ id: Int) -> String {
		"\(id)-\(snapshot?.slugs[id] ?? "")"
	}

	private static func list(_ key: String, _ clause: String, _ args: [Any?], _ keep: ([String: String]) -> Bool) -> [String] {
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

	static func files() -> [String] {
		list("", "", []) { _ in true }
	}

	static func files(status statuses: [String]) -> [String] {
		guard !statuses.isEmpty else { return [] }
		return list("status " + statuses.joined(separator: ","), " AND status IN (" + statuses.map { _ in "?" }.joined(separator: ", ") + ")", statuses) { statuses.contains($0["status"] ?? "") }
	}

	static func unfinished() -> [String] {
		list("unfinished", " AND status <> 'done'", []) { $0["status"] != "done" }
	}

	static func files(tree branch: String) -> [String] {
		list("tree " + branch, " AND tree = ?", [branch]) { $0["tree"] == branch }
	}

	static func byTree() -> [String: [String]] {
		Dictionary(grouping: files(), by: { get($0, "tree") })
	}

	static func find(_ id: String) -> String? {
		let task = Int(id) ?? -1
		guard snapshot != nil else {
			return store()?.rows("SELECT id, slug FROM tasks WHERE project_id = ? AND id = ?", [project, task]).first.map { "\($0.int(0))-\($0.text(1))" }
		}
		if snapshot?.rows[task] == nil, snapshot?.whole != true, let one = fetch(" AND id = ?", [task]).first {
			snapshot?.rows[task] = one.fields
			snapshot?.slugs[task] = one.slug
		}
		return snapshot?.rows[task] == nil ? nil : name(task)
	}

	static func missing(_ id: String) -> Int32 {
		Base.fail("task \(id): not in the task store \(Index.database), slybar tasks upgrade takes .claude/tasks in", 2)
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

	static func get(_ file: String, _ key: String, fresh: Bool = false) -> String {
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

	static func edges(_ project: Int, _ task: Int, _ key: String, graph: GraphStore? = Index.graph()) -> [String] {
		guard let graph else { return [] }
		if key == "plan" {
			return graph.rows("SELECT source FROM edges WHERE project = $1::int AND source_kind = 'plan' AND rel = 'planned' AND target_kind = 'task' AND target = $2::text ORDER BY seq", [project, task]).map { $0.text(0) }
		}
		return graph.rows("SELECT target FROM edges WHERE project = $1::int AND source_kind = 'task' AND source = $2::text AND rel = $3::text AND target_kind = $4::text ORDER BY seq", [project, task, key, GraphStore.relational[key]]).map { $0.text(0) }
	}

	static func members(_ project: Int, _ plan: Int) -> [Int] {
		(Index.graph()?.rows("SELECT target FROM edges WHERE project = $1::int AND source_kind = 'plan' AND source = $2::text AND rel = 'planned' AND target_kind = 'task' ORDER BY seq", [project, plan]) ?? []).compactMap { Int($0.text(0)) }
	}

	static func sessions(_ project: Int, _ only: [String]? = nil) -> [(task: Int, session: String)] {
		(Index.graph()?.rows("SELECT source, target FROM edges WHERE project = $1::int AND source_kind = 'task' AND rel = 'session' AND target_kind = 'session' AND ($2::jsonb IS NULL OR target IN (SELECT jsonb_array_elements_text($2::jsonb))) ORDER BY source::int", [project, only.map { Base.text($0) }]) ?? []).compactMap { held in Int(held.text(0)).map { ($0, held.text(1)) } }
	}

	static func stamp() -> String {
		ISO8601DateFormatter().string(from: Date())
	}

	// A field revision by the same actor within ten minutes of its last one on the same task and field folds into
	// that row: the value it moved to and its time follow, the value it came from stays. Status, session and
	// review stay one row per change, since the cycle time, reopens and rejections count those rows.
	static let burst: TimeInterval = 600
	static let unfolded: Set<String> = ["id", "status", "session", "review"]

	@discardableResult
	static func revise(_ task: Int, _ key: String, _ from: String?, _ to: String?, by: String = agent) -> Int {
		guard let store = store() else { return 0 }
		let now = stamp()
		if fields.contains(key), !unfolded.contains(key), let last = store.rows("SELECT id, agent, CASE WHEN at >= ? THEN 1 ELSE 0 END FROM task_revisions WHERE project_id = ? AND task_id = ? AND key = ? ORDER BY id DESC LIMIT 1", [ISO8601DateFormatter().string(from: Date().addingTimeInterval(-burst)), project, task, key]).first,
			last.text(1) == by, last.int(2) == 1, store.exec("UPDATE task_revisions SET to_value = ?, at = ? WHERE id = ?", [to, now, last.int(0)]) {
			return last.int(0)
		}
		return store.rows("INSERT INTO task_revisions (project_id, task_id, agent, at, key, from_value, to_value) VALUES (?, ?, ?, ?, ?, ?, ?) RETURNING id", [project, task, by, now, key, from, to]).first?.int(0) ?? 0
	}

	// One row per task write, read after an id by `slybar tasks events`: created, field, edge, status, claimed, released.
	static func event(_ store: Store, _ project: Int, _ task: Int, _ kind: String, _ field: String = "", _ old: String? = nil, _ new: String? = nil, by: String = agent) {
		store.exec("INSERT INTO task_events (project, task, kind, field, old, new, by, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)", [project, task, kind, field, old, new, by, stamp()])
	}

	// Who wrote a task edge: an agent when SLYCBAR_AGENT names one, the user's command otherwise.
	static var origin: String {
		Base.env["SLYCBAR_AGENT"].flatMap { $0.isEmpty ? nil : $0 } == nil ? "user" : "agent"
	}

	static func governed(_ task: Int, _ domain: String) {
		let held = domain == "frontend"
		Index.graph()?.write(drop: held ? [] : [Drop(project, sourceKind: "design", sources: [Boxes.only], rels: ["governs"], targetKind: "task", targets: [task])], add: held ? [GraphEdge(project, "design", Boxes.only, "governs", "task", task, origin: origin, by: agent)] : [])
	}

	static func set(_ store: Store, _ task: Int, _ key: String, _ value: String, was: String? = nil) {
		guard fields.contains(key), key != "id" else { return }
		guard columns.contains(key) else {
			related(project, task, [key: value], was: was.map { [key: $0] } ?? [:])
			return
		}
		if store.exec("UPDATE tasks SET \(key) = ? WHERE project_id = ? AND id = ?", [value, project, task]) {
			snapshot?.rows[task]?[key] = value
			snapshot?.lists = [:]
			if key != "updated_at" { event(store, project, task, key == "status" ? "status" : "field", key, was, value) }
		}
		if key == "domain" { governed(task, value) }
	}

	// The events go to the store of the graph Tasks itself opened; a caller with a graph of its own writes the edges only.
	static func related(_ project: Int, _ task: Int, _ values: [String: String], graph: GraphStore? = Index.graph(), was: [String: String] = [:], logged: Bool = true) {
		let held = values.filter { GraphStore.relational[$0.key] != nil || $0.key == "plan" }
		guard !held.isEmpty, let graph else { return }
		var edges: [GraphEdge] = []
		var gone: [Drop] = []
		for (key, value) in held {
			let named = value.trimmingCharacters(in: .whitespaces)
			if key == "plan" {
				gone.append(Drop(project, sourceKind: "plan", rels: ["planned"], targetKind: "task", targets: [task]))
				if !named.isEmpty { edges.append(GraphEdge(project, "plan", named, "planned", "task", task, origin: origin, by: agent)) }
			} else {
				edges += GraphStore.relation(project, task, key, value, origin: origin, by: agent)
			}
		}
		let rels = held.keys.filter { $0 != "plan" }
		if !rels.isEmpty { gone.append(Drop(project, sourceKind: "task", sources: [task], rels: Array(rels))) }
		let wrote = graph.write(drop: gone, add: edges)
		snapshot?.ties = nil
		guard wrote, logged, graph === Index.graphed, let store = Index.open() else { return }
		for (key, value) in held.sorted(by: { $0.key < $1.key }) {
			let kind = key != "session" ? "edge" : value.trimmingCharacters(in: .whitespaces).isEmpty ? "released" : "claimed"
			event(store, project, task, kind, key, was[key], value)
		}
	}

	static let watched = ["title", "description", "scope"]

	static func changed(_ file: String, _ revision: Int, _ what: String) {
		guard ["doing", "review"].contains(get(file, "status")), let graph = Index.graph() else { return }
		let task = row(file)
		let session = get(file, "session")
		let sid = Review.session()["sessionId"] as? String ?? ""
		guard session.isEmpty || session != sid else { return }
		let words = "Task \(task) changed in revision \(revision): \(what). Stop what you are doing, re-read it with slybar tasks brief \(task) and work from the latest."
		Base.say(Boxes.mark(graph, project, task, session, ("task", String(task), String(revision)), commit: "", who: agent, since: "revision \(revision)", words: words))
	}

	static func put(_ file: String, _ key: String, _ value: String) {
		guard let store = store(), fields.contains(key) else { return }
		let task = row(file)
		let was = get(file, key, fresh: true)
		guard was != value else { return }
		set(store, task, key, value, was: was)
		set(store, task, "updated_at", stamp())
		let revision = revise(task, key, was, value)
		if watched.contains(key) { changed(file, revision, key + " is now " + String(value.prefix(160))) }
		if key == "status" {
			settle(file)
			if value == "done" {
				ProcessReview.closed(file)
				if get(file, "domain") == "frontend", Consent.allows(main, "design") { _ = Design.run(["capture", get(file, "id")]) }
			}
		}
	}

	static func slug(_ file: String) -> String {
		String(file.drop { $0.isNumber }.dropFirst())
	}

	static func issue(_ file: String) -> String {
		(get(file, "github") as NSString).lastPathComponent
	}

	static func pull(_ file: String) -> String {
		get(file, "tags").filter { !"[] ".contains($0) }.split(separator: ",").first { $0.hasPrefix("pr-") }.map { String($0.dropFirst(3)) } ?? ""
	}

	static func trees() -> [(path: String, branch: String)] {
		if let held = snapshot?.worktrees { return held }
		var found: [(String, String)] = []
		var path = ""
		for line in git(["worktree", "list", "--porcelain"]).out.split(separator: "\n") {
			if line.hasPrefix("worktree ") {
				path = String(line.dropFirst(9))
			}
			if line.hasPrefix("branch refs/heads/") {
				found.append((path, String(line.dropFirst(18))))
			}
		}
		snapshot?.worktrees = found
		return found
	}

	static func checkout(_ branch: String) -> String {
		trees().first { $0.branch == branch }?.path ?? ""
	}

	static func dirty(_ tree: String) -> [Substring] {
		git(["status", "--porcelain"], tree).out.split(separator: "\n")
	}

	static func exists(_ branch: String) -> Bool {
		git(["show-ref", "--verify", "--quiet", "refs/heads/" + branch]).code == 0
	}

	static func heads() -> Set<String> {
		Set(git(["for-each-ref", "--format=%(refname)", "refs/heads"]).out.split(separator: "\n").map { String($0.dropFirst(11)) })
	}

	static func processes() -> [(pid: pid_t, command: String)] {
		Base.run("/bin/ps", ["-axww", "-o", "pid=,command="]).out.split(separator: "\n").compactMap { line in
			let text = line.drop { $0 == " " }
			guard let space = text.firstIndex(of: " "), let pid = pid_t(text[..<space]) else { return nil }
			return (pid, String(text[text.index(after: space)...]))
		}
	}

	static func stack() -> [pid_t] {
		let running = processes().filter { $0.command == serving || $0.command.range(of: "^(?:" + serving + ")$", options: .regularExpression) != nil }.map(\.pid).sorted()
		guard !running.isEmpty else { return [] }
		var here: Set<pid_t> = []
		var pid: pid_t = 0
		for line in Base.run("/usr/sbin/lsof", ["-a", "-d", "cwd", "-Fpn", "-p", running.map(String.init).joined(separator: ",")]).out.split(separator: "\n") {
			if line.hasPrefix("p") { pid = pid_t(line.dropFirst()) ?? 0 }
			if line == "n" + main { here.insert(pid) }
		}
		return running.filter(here.contains)
	}

	static func interrupt(_ pid: pid_t) {
		let group = getpgid(pid)
		if group > 0 {
			kill(-group, SIGINT)
		}
	}

	static func shell(_ command: String, _ dir: String, _ extra: [String: String] = [:]) {
		Base.run("/bin/bash", ["-c", command], dir: dir, env: Base.tools().merging(extra) { _, new in new })
	}

	static func unneeded() {
		var lines: [String] = []
		let others = trees().filter { $0.path != main }
		let owners = others.isEmpty ? [:] : byTree()
		for tree in others {
			guard dirty(tree.path).isEmpty, git(["rev-list", "--count", dev + ".." + tree.branch]).out == "0" else { continue }
			let held = owners[tree.branch] ?? []
			if held.allSatisfy({ get($0, "status") == "done" }) {
				lines.append("  git -C \"\(main)\" worktree remove \"\(tree.path)\"")
			}
		}
		if !lines.isEmpty {
			Base.say("no longer needed: clean, wholly on \(dev) and every task of it testing or done; the branch stays and tree brings the tree back")
			lines.forEach(Base.say)
		}
	}

	static func kept(_ key: String, _ of: Int? = nil) -> String {
		(of == nil ? store() : Index.open())?.rows("SELECT to_value FROM task_board_revisions WHERE project_id = ? AND key = ? ORDER BY id DESC LIMIT 1", [of ?? project, key]).first?.text(0) ?? ""
	}

	static func keep(_ key: String, _ value: String?, by: String = agent) {
		guard let store = store(true) else { return }
		let was = store.rows("SELECT to_value FROM task_board_revisions WHERE project_id = ? AND key = ? ORDER BY id DESC LIMIT 1", [project, key]).first
		guard was == nil ? value != nil : was?.text(0) != (value ?? "") else { return }
		store.exec("INSERT INTO task_board_revisions (project_id, key, agent, at, from_value, to_value) VALUES (?, ?, ?, ?, ?, ?)", [project, key, by, stamp(), was.flatMap { $0[0] as? String }, value])
	}

	static func place(_ file: String, _ focus: String? = nil) -> Int {
		let domain = get(file, "domain")
		if !domain.isEmpty, domain == focus ?? kept("focus") { return 0 }
		if domain == "documentation" { return 7 }
		return (domains.firstIndex(of: domain) ?? 5) + 1
	}

	static func queue(_ focus: String? = nil) -> [(at: Int, file: String)] {
		reading {
			let front = focus ?? kept("focus")
			return unfinished().map { file in
				(place(file, front), get(file, "type") == "bug" ? 0 : 1, row(file), file)
			}.sorted { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }.map { ($0.0, $0.3) }
		}
	}

	static func named(_ kind: String, _ domain: String) -> String? {
		guard kinds.contains(kind) else { return "kind: \(kind) is none of " + kinds.joined(separator: " ") }
		guard domains.contains(domain) else { return "domain: \(domain) is none of " + domains.joined(separator: " ") }
		return nil
	}

	static func run(_ args: [String]) -> Int32 {
		reading { routed(args) }
	}

	private static func routed(_ args: [String]) -> Int32 {
		guard !main.isEmpty else { return Base.fail("tasks: not inside a git repository", 2) }
		guard args.first == "answer" || Consent.allows(main, "tasks") else { return Base.fail("tasks: tasks are off for \(main); slybar project on tasks turns them on", 3) }
		guard let graph = Index.graph() else { return Base.fail("tasks: the graph store of \(Index.database) is not kept, SLYCBAR_PG names its folder", 1) }
		if let store = store() { imports(graph, store) }
		let rest = Array(args.dropFirst())
		switch args.first ?? "" {
		case "board": return showBoard()
		case "next": return next(max(Int(rest.first ?? "") ?? 1, 1))
		case "focus": return focus(rest.first ?? "")
		case "take": return take(rest)
		case "plan": return plan(rest)
		case "run": return distribute(rest)
		case "scope": return scope(rest)
		case "steps": return steps(rest)
		case "align": return align(rest)
		case "label": return label(rest)
		case "stop": return stop(rest)
		case "tree": return tree(rest)
		case "serve": return serve(rest)
		case "pass": return rest.isEmpty ? pass() : schedule(rest)
		case "accept": return accept(rest)
		case "activity": return activity(rest)
		case "events": return events(rest)
		case "rows": return rows(rest)
		case "target": return Targets.target(rest)
		case "where": return Targets.located(rest)
		case "ledger": return Ledger.run(rest)
		case "ask": return ask(rest)
		case "answer": return answer(rest)
		case "questions": return questions(rest)
		case "points": return points()
		case "links": return links()
		case "report":
			if rest.count >= 4, rest[1] == "put", rest[3] == "done", let code = graded(rest[0]) { return code }
			return Reports.report(rest)
		case "regrade": return regrade(rest)
		case "fanout": return fanout(rest)
		case "mutate": return mutate(rest)
		case "context": return Trail.lookups(rest)
		case "solution": return Trail.chain(rest)
		case "reports": return Reports.index(rest)
		case "ready": return ready()
		case "land": return land(rest)
		case "close": return close(rest)
		case "get":
			guard rest.count == 2 else { return Base.fail(usage, 2) }
			guard let file = find(rest[0]) else { return missing(rest[0]) }
			Base.say(get(file, rest[1]))
			return 0
		case "put":
			guard rest.count >= 2 else { return Base.fail(usage, 2) }
			guard let file = find(rest[0]) else { return missing(rest[0]) }
			put(file, rest[1], rest.dropFirst(2).joined(separator: " "))
			return 0
		case "path":
			guard rest.count == 1 else { return Base.fail(usage, 2) }
			guard let file = find(rest[0]) else { return missing(rest[0]) }
			Base.say(file)
			return 0
		case "section": return section(rest)
		case "show": return show(rest)
		case "rebranch": return rebranch(rest)
		case "audit": return audit()
		case "upgrade": return upgrade()
		case "backfill": return backfill()
		case "brief": return brief(rest)
		case "gate": return gate(rest)
		case "cost": return cost(rest)
		case "agents": return roster()
		case "wait": return watch(rest)
		default: return Base.fail(usage, 2)
		}
	}

	static func idle(_ entries: [(at: Int, file: String)]? = nil) -> Bool {
		if let entries { return !entries.contains { ["doing", "review", "testing"].contains(get($0.file, "status")) } }
		return store()?.rows("SELECT 1 FROM tasks WHERE project_id = ? AND status IN ('doing', 'review', 'testing') LIMIT 1", [project]).isEmpty ?? true
	}

	static let common: Set<String> = ["a", "an", "and", "are", "as", "at", "be", "by", "for", "from", "in", "into", "is", "it", "its", "of", "on", "or", "so", "that", "the", "their", "then", "this", "to", "was", "when", "where", "which", "with", "without", "every"]

	static func items(_ file: String, _ key: String) -> [String] {
		get(file, key).filter { !"[]\"' ".contains($0) }.split(separator: ",").map(String.init)
	}

	static func words(_ title: String) -> [String] {
		Set(title.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty && !common.contains($0) }).sorted()
	}

	static func alike(_ title: String, _ other: String) -> Double {
		let want = words(title)
		let have = words(other)
		guard !want.isEmpty, !have.isEmpty else { return 0 }
		return Double(want.filter(have.contains).count) / Double(max(want.count, have.count))
	}

	static func outside(_ path: String) -> String? {
		if path.isEmpty { return "scope: an empty path" }
		if path.hasPrefix("/") { return "scope is repo relative: \(path) starts at the filesystem root" }
		if path.contains("..") { return "scope stays inside the repo: \(path) climbs out" }
		if path.contains(":") { return "scope is a path on disk, not a route or a url: \(path); a route belongs in the Scope prose and the file that serves it is the path" }
		if path.contains(" ") { return "one path per argument: \"\(path)\" holds a space" }
		return nil
	}

	static func owned(_ scope: [String], _ path: String) -> Bool {
		covers(scope, path) || scope.contains { path == $0 || path.hasPrefix($0 + "/") }
	}

	static func overlap(_ scope: [String], _ other: [String]) -> Bool {
		scope.contains { owned(other, $0) } || other.contains { owned(scope, $0) }
	}

	static func step(_ text: String) -> (path: String, line: Int, symbol: String, what: String)? {
		let parts = text.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 2).map(String.init)
		guard let at = parts.first, let colon = at.lastIndex(of: ":"), let line = Int(at[at.index(after: colon)...]), line > 0 else { return nil }
		let path = String(at[..<colon])
		guard outside(path) == nil else { return nil }
		let symbol = parts.count > 1 && parts[1] != "-" ? parts[1] : ""
		return (path, line, symbol, parts.count > 2 ? parts[2].trimmingCharacters(in: .whitespaces) : "")
	}

	static let longest = 3600

	static func piped(_ fd: Int32 = 0, _ idle: Int32 = 10_000) -> String {
		var data = Data()
		var watch = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
		var chunk = [UInt8](repeating: 0, count: 65536)
		while poll(&watch, 1, idle) > 0 {
			let count = read(fd, &chunk, chunk.count)
			guard count > 0 else { break }
			data.append(contentsOf: chunk[..<count])
		}
		return String(decoding: data, as: UTF8.self)
	}

	static func logged(_ session: String) -> String? {
		for project in (try? FileManager.default.contentsOfDirectory(atPath: Base.claude + "/projects")) ?? [] {
			let log = Base.claude + "/projects/" + project + "/" + session + ".jsonl"
			if FileManager.default.fileExists(atPath: log) { return log }
		}
		return nil
	}

	static func alive(_ session: String, _ live: Set<String>) -> Bool {
		guard !session.isEmpty else { return false }
		if live.contains(session) { return true }
		return logged(session).map { Date().timeIntervalSince1970 - Base.modified($0) < 30 * 60 } ?? false
	}

	static func release() {
		let days = facts["expire"] as? Int ?? 14
		let live = Set(Agents.all().flatMap { [$0.id, $0.name] })
		let iso = ISO8601DateFormatter()
		for file in files(status: ["doing"]) {
			let session = get(file, "session")
			guard !alive(session, live) else { continue }
			let revised = store()?.rows("SELECT max(at) FROM task_revisions WHERE project_id = ? AND task_id = ?", [project, row(file)]).first?.text(0) ?? ""
			let last = max(iso.date(from: revised)?.timeIntervalSince1970 ?? 0, session.isEmpty ? 0 : logged(session).map(Base.modified) ?? 0)
			guard last > 0, Date().timeIntervalSince1970 - last > Double(days) * 86400 else { continue }
			let branch = get(file, "tree")
			put(file, "session", "")
			put(file, "status", "draft")
			Base.say("release: task \(get(file, "id")) was quiet \(Int((Date().timeIntervalSince1970 - last) / 86400)) days under \(session.isEmpty ? "no session" : session), draft again, \(branch) kept; slybar tasks tree \(get(file, "id")) takes it up")
		}
	}

	static func withdraw(_ live: Set<String>) {
		guard let store = store() else { return }
		let before = ISO8601DateFormatter().string(from: Date(timeIntervalSinceNow: -86400))
		for held in store.rows("SELECT id, session, label FROM questions WHERE project_id = ? AND task_id IS NULL AND answer IS NULL AND shape NOT IN ('todo', 'decision') AND asked_at < ? ORDER BY id", [project, before]) where !live.contains(held.text(1)) {
			store.exec("UPDATE questions SET answer = 'withdrawn', answered_by = ?, answered_at = ?, outcome = 'withdrawn' WHERE project_id = ? AND id = ?", [agent, stamp(), project, held.int(0)])
			recorded(store, "question", held.int(0))
			Base.say("withdrawn: \(held.text(2)) of \(held.text(1).isEmpty ? "no session" : held.text(1)), its session is gone and no task waits on it")
		}
	}

	static func finished(_ file: String) -> Date? {
		guard get(file, "status") == "done" else { return nil }
		let at = store()?.rows("SELECT at FROM task_revisions WHERE project_id = ? AND task_id = ? AND key = 'status' AND to_value = 'done' ORDER BY id DESC LIMIT 1", [project, row(file)]).first?.text(0) ?? get(file, "updated_at")
		return ISO8601DateFormatter().date(from: at)
	}

	static func picks(_ n: Int, _ entries: [(at: Int, file: String)]) -> (chosen: [(id: String, at: Int)], waiting: [String]) {
		var chosen: [(id: String, at: Int)] = []
		var waiting: [String] = []
		var others = 0
		var held: [(id: String, scope: [String])] = entries.filter { get($0.file, "status") == "doing" }.map { (get($0.file, "id"), items($0.file, "scope")) }
		for entry in entries {
			let file = entry.file
			let domain = get(file, "domain")
			let id = get(file, "id")
			if domain != "documentation" {
				others += 1
			}
			if get(file, "status") == "draft", chosen.count < n, domain != "documentation" || others == 0 {
				let blocking = items(file, "depends").map { $0.filter(\.isNumber) }.filter { dep in find(dep).map { get($0, "status") != "done" } ?? true }
				let scope = items(file, "scope")
				if !blocking.isEmpty {
					waiting.append("waits: \(id)\ton \(blocking.joined(separator: " "))")
				} else if let other = held.first(where: { overlap($0.scope, scope) }) {
					waiting.append("overlaps: \(id)\twith \(other.id)")
				} else {
					chosen.append((id, entry.at))
					held.append((id, scope))
				}
			}
		}
		return (chosen, waiting)
	}

	static func next(_ n: Int = 1) -> Int32 {
		due()
		let live = Set(Agents.all().flatMap { [$0.id, $0.name] })
		withdraw(live)
		let focus = kept("focus")
		Base.say("focus: " + focus)
		Base.say("queue")
		var others = 0
		var papers = 0
		var running: [(Int, String)] = []
		var resume: [String] = []
		let entries = queue(focus)
		let picked = picks(n, entries)
		for entry in entries {
			let file = entry.file
			let state = get(file, "status")
			let domain = get(file, "domain")
			let id = get(file, "id")
			Base.say("  \(id)\t\(get(file, "type"))\t\(domain.isEmpty ? "no domain" : domain)\t\(state)\t\(get(file, "title"))")
			if domain == "documentation" {
				papers += 1
			} else {
				others += 1
			}
			if state == "doing" {
				let session = get(file, "session")
				let line = "\(id)\t\(domain.isEmpty ? "no domain" : domain)\t\(session.isEmpty ? "no session" : session)"
				running.append((entry.at, line))
				if !alive(session, live) { resume.append("resume: " + line) }
			}
		}
		if others + papers == 0 {
			Base.say("  none")
		}
		for one in picked.chosen {
			guard let file = find(one.id) else { continue }
			Base.say("next: \(one.id)\t\(get(file, "type"))\t\(get(file, "domain"))")
		}
		if picked.chosen.isEmpty {
			Base.say("next: none")
		}
		picked.waiting.forEach(Base.say)
		resume.forEach(Base.say)
		for entry in running where entry.0 > picked.chosen.first?.at ?? 9 {
			Base.say("stop: \(entry.1)\tbehind \(picked.chosen.first?.id ?? "")")
		}
		if papers > 0, others > 0 {
			Base.say("held: \(papers) documentation, until the \(others) other open are done")
		}
		if idle(entries) {
			Base.say("clear: no task is doing, in review or in testing, the board holds every task")
		}
		if Consent.allows(main, "scout"), Scout.due() {
			Base.say(Improve.start(main, ["scout", "fetch"], "scout") ? "scout: the daily fetch of the sources started in the background, slybar scout search reads it" : "scout: due and did not start")
		}
		if Improve.due(main) {
			Base.say(Improve.start(main, ["improve"], Improve.feed(main)) ? "improve: started in the background for \(name), the run is stored, slybar improve history lists it" : "improve: due for \(name) and did not start")
		}
		return 0
	}

	static func focus(_ domain: String) -> Int32 {
		switch domain {
		case "":
			Base.say("focus: " + kept("focus"))
			return 0
		case "none":
			keep("focus", nil)
			Base.say("focus: none")
			return 0
		case "documentation":
			return Base.fail("focus: documentation runs last and is never the focus", 2)
		default:
			guard domains.contains(domain) else { return Base.fail("usage: slybar tasks focus [" + domains.dropLast().joined(separator: "|") + "|none]", 2) }
			keep("focus", domain)
			return next()
		}
	}

	static func take(_ given: [String]) -> Int32 {
		let anyway = given.contains("--anyway")
		var args = given.filter { $0 != "--anyway" }
		var size = ""
		if let at = args.firstIndex(of: "--size"), at + 1 < args.count {
			size = args[at + 1]
			args.removeSubrange(at...(at + 1))
		}
		guard args.count >= 4 else { return Base.fail("usage: slybar tasks take \"<title>\" <slug> <feature|bug|check> <" + domains.joined(separator: "|") + "> [words] [--size s|m|l|xl] [--anyway]", 2) }
		let (title, slug, kind, domain) = (args[0], args[1], args[2], args[3])
		if let why = named(kind, domain) { return Base.fail(why, 2) }
		if !size.isEmpty, sized(size) == nil { return Base.fail("size: \(size) is none of " + sizes.joined(separator: " "), 2) }
		guard let store = store(true) else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		guard let made = create(store, title, slug, kind, domain, size, args.dropFirst(4).joined(separator: " "), anyway: anyway) else { return 3 }
		Base.say("task \(made.id): \(kind), \(domain), \(title)")
		Base.say(made.handle)
		made.follows.forEach(Base.say)
		release()
		return next()
	}

	static func create(_ store: Store, _ title: String, _ slug: String, _ kind: String, _ domain: String, _ size: String, _ words: String, anyway: Bool) -> (id: Int, handle: String, follows: [String])? {
		if let held = files().first(where: { Tasks.slug($0) == slug }) {
			Base.say("task: \(held) already holds \(slug)")
			return nil
		}
		if !anyway {
			let lower = title.lowercased()
			if let same = files().first(where: { get($0, "title").lowercased() == lower }) {
				Base.say("task \(get(same, "id")) already carries the title \"\(title)\"; edit that task, or take --anyway")
				return nil
			}
			if let landed = git(["log", "--format=%h %s", "-F", "-i", "--grep", title]).out.split(separator: "\n").first(where: { $0.lowercased().contains(lower) }) {
				Base.say("\"\(title)\" is already in the history: \(landed); a title that says what is new, or take --anyway")
				return nil
			}
			if let near = files().first(where: { get($0, "status") != "done" && alike(title, get($0, "title")) >= 0.6 }) {
				Base.say("looks like task \(get(near, "id")): \(get(near, "title")); take --anyway boards it beside it")
				return nil
			}
		}
		let week = Date().addingTimeInterval(-7 * 86400)
		let follows = files().filter { alike(title, get($0, "title")) >= 0.6 && (finished($0).map { $0 >= week } ?? false) }.map { "follows #\(get($0, "id")): \(get($0, "title"))" }
		let id = (store.rows("SELECT coalesce(max(id), 0) FROM tasks WHERE project_id = ?", [project]).first?.int(0) ?? 0) + 1
		let now = stamp()
		let values = ["depends": "[]", "relations": "[]", "title": title, "type": kind, "domain": domain, "size": size, "status": "draft", "tree": "\(kind == "bug" ? "fix" : "feat")/\(id)-\(slug)", "session": Review.session()["sessionId"] as? String ?? "",
			"assignee": git(["config", "user.name"]).out, "tags": "[]", "scope": "[]", "repos": "[]", "skills": "[]", "commits": "[]", "updated_at": now, "images": "[]"]
		let inserted = columns.filter { $0 != "id" && $0 != "created_at" }
		if store.exec("INSERT INTO tasks (project_id, id, slug, words, created_at, \(inserted.joined(separator: ", "))) VALUES (?, ?, ?, ?, ?, \(inserted.map { _ in "?" }.joined(separator: ", ")))", [project, id, slug, words, now] + inserted.map { (values[$0] ?? "") as Any? }) {
			snapshot?.rows[id] = Dictionary(uniqueKeysWithValues: columns.map { ($0, $0 == "id" ? String(id) : $0 == "created_at" ? now : values[$0] ?? "") })
			snapshot?.slugs[id] = slug
			snapshot?.lists = [:]
		}
		related(project, id, values, logged: false)
		Index.graph()?.write(add: [GraphEdge(project, "architecture", Boxes.only, "governs", "task", id, origin: origin, by: agent)])
		if domain == "frontend" { governed(id, domain) }
		revise(id, "take", nil, title)
		event(store, project, id, "created", "", nil, title)
		return (id, "\(id)-\(slug)", follows)
	}

	static var program: String { Base.env["SLYCBAR_CLAUDE"].flatMap { $0.isEmpty ? nil : $0 } ?? Tools.text("claude.program") }
	static var workers: Int { Int(Tools.number("workers")) }

	static var runs: String { Base.cache + "/runs" }

	static let planning = """
	You are in plan mode in the primary checkout of a repo and you plan the work of one order. Read the code the order touches, in full where it is decided, and write nothing: no file, no commit, and never call ExitPlanMode. Your last message is one JSON object and nothing around it:
	{"title": "<the plan in one line>", "spec": "<what is to be built and why, plain text, the contract it must not break and the mechanism it reuses>", "tasks": [{"title": "<one line>", "slug": "<lowercase words joined by hyphens>", "kind": "feature" | "bug" | "check", "domain": "frontend" | "data" | "access" | "backend" | "documentation", "size": "s" | "m" | "l" | "xl", "words": "<what the task does, plain text>", "scope": ["<repo relative path or glob the task owns>"], "trace": "<what you read: path:line and what it does there, and the code the task builds on>", "depends": ["<slug of a task of this plan that is done first>"]}]}
	One task is one unit of work on one surface, and no two tasks that run side by side own the same path. A task states every path it owns in scope and the slugs it needs done first in depends, an empty list for none. A name no part of the order or the code holds is said as new in the spec.
	"""

	static func plan(_ args: [String]) -> Int32 {
		let parts = Order.split(args)
		let order = Order.compose(parts.words, about: parts.about)
		guard !parts.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return Base.fail("usage: slybar tasks plan \"<the order in words>\" [--about \"<label>: <value>\"]", 2) }
		guard let store = store(true) else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		let rung = Roles.rung("planner", 0)
		let began = Roles.now()
		let rules = Index.graph().map { held in Roles.listed(held, project, "rule").filter(\.on).compactMap { rule in Boxes.text(held, project, "rule", rule.id).map { "# " + rule.id + "\n\n" + $0 } } } ?? []
		let ran = Base.run(program, ["-p", "--model", rung.model, "--permission-mode", "plan", "--permission-prompts", "none", "--setting-sources", "project", "--output-format", "json"] + (rules.isEmpty ? [] : ["--append-system-prompt", rules.joined(separator: "\n\n")]), input: planning + "\n\nORDER:\n" + order, dir: main, env: rung.env)
		guard ran.code == 0, let wrap = Base.parse(ran.out), let text = wrap["result"] as? String, let drawn = object(text) else { return Base.fail("plan: claude gave no json object") }
		let given = drawn["tasks"] as? [Json] ?? []
		guard !said(drawn, "title").isEmpty, !said(drawn, "spec").isEmpty, !given.isEmpty else { return Base.fail("plan: the json holds no title, spec or tasks") }
		let slugs = given.map { said($0, "slug") }
		if let failed = checked(given) { return Base.fail(failed.message, failed.code) }
		guard let made = taken(store, given, by: "plan") else { return Base.fail("plan: a task was not taken") }
		guard let plan = Graph.fresh(store, project, main, said(drawn, "title"), nil) else { return Base.fail("plan: the plan was not stored") }
		Base.say(String(plan))
		_ = Graph.plan(store, project, main, ["node", String(plan), "plan spec"], ["kind": "spec", "note": said(drawn, "spec")], [])
		let ids = made.ids
		let graph = Boxes.opened(store)
		if !attach(graph, store, plan, given, ids, spec: said(drawn, "spec"), who: "plan") {
			_ = Base.fail("plan: the graph store did not take the boxes: " + (graph?.error ?? ""))
		}
		let transcript = projects.map { $0 + "/" + (wrap["session_id"] as? String ?? "") + ".jsonl" }.first { FileManager.default.fileExists(atPath: $0) } ?? ""
		if let graph, !Roles.recorded(graph, project, role: "planner", mode: "draft", of: ("plan", String(plan)), model: rung.spec, start: began, wrap: wrap, log: transcript, reason: "spec written, \(given.count) tasks") {
			_ = Base.fail("plan: the planner run was not recorded: " + graph.error)
		}
		var changes: [Json] = [["title": "The spec", "why": "1. What is to be built and why.", "path": "/plan-\(plan)/spec", "contents": "# " + said(drawn, "title") + "\n\n" + said(drawn, "spec") + "\n"]]
		for (at, one) in given.enumerated() {
			let id = ids[slugs[at]] ?? 0
			let needs = (one["depends"] as? [String] ?? []).compactMap { ids[$0].map { "#" + String($0) } }
			let body = ["# " + said(one, "title"), "", "\(said(one, "kind")), \(said(one, "domain")), size \(said(one, "size")), after " + (needs.isEmpty ? "nothing" : needs.joined(separator: " ")), "scope: " + (one["scope"] as? [String] ?? []).joined(separator: " "), "", said(one, "words"), "", "## Trace", said(one, "trace")].joined(separator: "\n") + "\n"
			changes.append(["title": "Task \(id): " + said(one, "title"), "why": "1. The task as it is drafted.", "path": "/plan-\(plan)/tasks/\(id)-\(slugs[at])", "contents": body])
		}
		let (found, failed) = Review.open(store, ["title": "Plan \(plan): " + said(drawn, "title"), "dir": main, "plan_id": plan, "changes": changes], nil)
		Base.say("plan \(plan): \(said(drawn, "title"))")
		for (at, slug) in slugs.enumerated() {
			Base.say("task \(ids[slug] ?? 0)\t\(slug)\t" + said(given[at], "title"))
		}
		if let failed { return Base.fail("plan: the review was not opened: " + failed) }
		Base.say("review: \(found?["plan"] as? Int ?? 0)" + (found?["editor"] == nil ? "" : ", Slyed did not open it"))
		Base.say("approve every hunk in Slyed, then slybar tasks run \(plan)")
		return 0
	}

	static func said(_ one: Json, _ key: String) -> String {
		(one[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
	}

	static func object(_ text: String) -> Json? {
		let chars = Array(text)
		var start = 0
		while let from = chars[start...].firstIndex(of: "{") {
			var depth = 0
			var quoted = false
			var escaped = false
			for at in from..<chars.count {
				let c = chars[at]
				if escaped { escaped = false; continue }
				if quoted { if c == "\\" { escaped = true } else if c == "\"" { quoted = false }; continue }
				if c == "\"" { quoted = true } else if c == "{" { depth += 1 } else if c == "}" {
					depth -= 1
					if depth == 0 {
						if let parsed = Base.parse(String(chars[from...at])) { return parsed }
						break
					}
				}
			}
			start = from + 1
		}
		return nil
	}

	static func launch(_ dir: String, _ args: [String], prompt: String, log: String, env: [String: String]? = nil) -> Int? {
		let started = Base.run("/bin/sh", ["-c", "src=\"$1\"; out=\"$2\"; shift 2; nohup \"$@\" < \"$src\" >> \"$out\" 2>&1 & echo $!", "sh", prompt, log, program] + args, dir: dir, env: env)
		return started.code == 0 ? Int(started.out.trimmingCharacters(in: .whitespacesAndNewlines)) : nil
	}

	static func checked(_ given: [Json]) -> (message: String, code: Int32)? {
		let slugs = given.map { said($0, "slug") }
		for (at, one) in given.enumerated() {
			let slug = slugs[at]
			let scope = one["scope"] as? [String] ?? []
			let needs = one["depends"] as? [String] ?? []
			guard !said(one, "title").isEmpty, !said(one, "words").isEmpty, !said(one, "trace").isEmpty else { return ("plan: task \(at + 1) lacks a title, words or trace", 1) }
			guard slug.firstMatch(of: #/^[a-z0-9]+(-[a-z0-9]+)*$/#) != nil, slugs.filter({ $0 == slug }).count == 1 else { return ("plan: task \(at + 1) slug \"\(slug)\" is not lowercase words joined by hyphens, or is named twice", 1) }
			if let held = files().first(where: { Tasks.slug($0) == slug }) { return ("plan: \(held) already holds \(slug)", 1) }
			if let why = named(said(one, "kind"), said(one, "domain")) { return (why, 2) }
			guard sized(said(one, "size")) != nil else { return ("plan: task \(at + 1) size \(said(one, "size")) is none of " + sizes.joined(separator: " "), 2) }
			guard !scope.isEmpty else { return ("plan: task \(at + 1) owns no path", 2) }
			for path in scope {
				if let why = outside(path) { return ("plan: task \(at + 1): " + why, 2) }
			}
			guard needs.allSatisfy({ slugs.contains($0) && $0 != slug }) else { return ("plan: task \(at + 1) depends on a slug that is not another task of the plan", 2) }
		}
		return nil
	}

	static func taken(_ store: Store, _ given: [Json], by: String) -> (ids: [String: Int], handles: [String: String])? {
		var ids: [String: Int] = [:]
		var filed: [String: String] = [:]
		for one in given {
			let slug = said(one, "slug")
			guard let made = create(store, said(one, "title"), slug, said(one, "kind"), said(one, "domain"), said(one, "size"), said(one, "words"), anyway: true) else { return nil }
			ids[slug] = made.id
			filed[slug] = made.handle
			put(made.handle, "scope", "[" + (one["scope"] as? [String] ?? []).joined(separator: ", ") + "]")
			for (heading, key) in [("Trace", "trace"), ("Look", "look")] where !said(one, key).isEmpty {
				sectioned(made.id, heading, said(one, key), by: by)
			}
		}
		for one in given {
			put(filed[said(one, "slug")] ?? "", "depends", "[" + (one["depends"] as? [String] ?? []).compactMap { ids[$0].map(String.init) }.joined(separator: ", ") + "]")
		}
		return (ids, filed)
	}

	static func attach(_ graph: GraphStore?, _ store: Store, _ plan: Int, _ given: [Json], _ ids: [String: Int], spec: String, who: String) -> Bool {
		for one in given {
			_ = Graph.plan(store, project, main, ["node", String(plan), said(one, "slug")], ["kind": "task", "note": said(one, "title"), "task": String(ids[said(one, "slug")] ?? 0)], [])
		}
		for one in given {
			for need in one["depends"] as? [String] ?? [] {
				_ = Graph.plan(store, project, main, ["edge", String(plan), said(one, "slug"), need], ["rel": "depends on"], [])
			}
		}
		guard let graph else { return true }
		let title = store.rows("SELECT title FROM plans WHERE id = ? AND project_id = ?", [plan, project]).first?.text(0) ?? ""
		let held = members(project, plan)
		let outline = (held + given.compactMap { ids[said($0, "slug")] }.filter { !held.contains($0) }).compactMap { id -> (id: Int, title: String, after: [Int])? in
			store.rows("SELECT title FROM tasks WHERE project_id = ? AND id = ?", [project, id]).first.map { (id, $0.text(0), edges(project, id, "depends").compactMap { Int($0) }) }
		}
		return Boxes.plan(graph, project, plan, title, spec, tasks: outline, who: who, commit: Boxes.head(main))
	}

	static func working() -> [String] {
		reading {
			let held = files(status: ["doing"]).filter { !get($0, "session").isEmpty }
			guard !held.isEmpty else { return [] }
			let commands = processes().map(\.command)
			return held.filter { file in commands.contains { $0.contains(get(file, "session")) } }.map { get($0, "id") }
		}
	}

	static func distribute(_ args: [String]) -> Int32 {
		guard args.count <= 1 else { return Base.fail("usage: slybar tasks run [<plan id>]", 2) }
		guard let store = store(), let exe = Bundle.main.executablePath else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		let held = store.rows("SELECT id FROM plans WHERE project_id = ? ORDER BY id", [project]).map { $0.int(0) }
		let chosen = args.first.map { text in held.filter { String($0) == text } } ?? held
		guard !chosen.isEmpty else { return Base.fail(args.isEmpty ? "run: no plan on \(name)" : "run: no plan \(args[0]) on \(name)", 2) }
		var drafts: [(id: String, depends: [String], scope: [String])] = []
		for plan in chosen {
			let ids = members(project, plan).map(String.init)
			guard Review.approved(store, plan) else {
				Base.say("plan \(plan): not approved in Slyed, slybar review \(store.rows("SELECT id FROM reviews WHERE plan_id = ? ORDER BY id DESC", [plan]).first?.int(0) ?? 0) status")
				continue
			}
			drafts += ids.compactMap { id in find(id).flatMap { get($0, "status") == "draft" ? (id, items($0, "depends").map { $0.filter(\.isNumber) }, items($0, "scope")) : nil } }
		}
		let live = working()
		let flying = files(status: ["doing", "review", "testing"]).map { items($0, "scope") }
		let done = Set(files(status: ["done"]).map { String(row($0)) })
		let wave = planned(drafts, max(workers - live.count, 0), done: done, flight: flying).waves.first ?? []
		for waiting in drafts where !wave.contains(waiting.id) {
			let behind = waiting.depends.filter { !done.contains($0) }
			Base.say("waits: \(waiting.id)\t" + (behind.isEmpty ? "for a free worker or for the scope it meets" : "on " + behind.joined(separator: " ")))
		}
		guard !wave.isEmpty else {
			Base.say("run: nothing to start, \(live.count) of \(workers) workers running")
			return 0
		}
		try? FileManager.default.createDirectory(atPath: runs, withIntermediateDirectories: true)
		for id in wave {
			guard let file = find(id) else { continue }
			guard tree([id], planned: true) == 0 else { continue }
			let work = checkout(get(file, "tree"))
			let said = Base.run(exe, ["tasks", "brief", id], dir: work)
			guard said.code == 0, !said.out.isEmpty else {
				Base.say("task \(id): the brief is empty, no worker started")
				continue
			}
			let session = UUID().uuidString.lowercased()
			let prompt = runs + "/" + name + "-" + id + ".prompt"
			let log = runs + "/" + name + "-" + id + ".log"
			Base.write(prompt, said.out)
			let rung = Roles.rung("worker", 0)
			guard let pid = launch(work, ["-p", "--agent", "task", "--permission-mode", "acceptEdits", "--permission-prompts", "none", "--allowedTools", "Bash", "--session-id", session, "--model", rung.model, "--output-format", "stream-json", "--verbose"], prompt: prompt, log: log, env: rung.env) else {
				Base.say("task \(id): no worker started")
				continue
			}
			put(file, "session", session)
			Base.write(runs + "/" + name + "-" + id + ".session", session)
			Base.say("task \(id): worker \(pid) on session \(session) in \(work), log \(log)")
		}
		return 0
	}

	static func label(_ args: [String]) -> Int32 {
		guard args.count == 3 || args.count == 4 else { return Base.fail("usage: slybar tasks label <id> <feature|bug|check> <" + domains.joined(separator: "|") + "> [" + sizes.joined(separator: "|") + "]", 2) }
		if let why = named(args[1], args[2]) { return Base.fail(why, 2) }
		if args.count == 4, sized(args[3]) == nil { return Base.fail("size: \(args[3]) is none of " + sizes.joined(separator: " "), 2) }
		guard let file = find(args[0]) else { return missing(args[0]) }
		put(file, "type", args[1])
		put(file, "domain", args[2])
		if args.count == 4 { put(file, "size", args[3]) }
		Base.say("task \(args[0]): \(args[1]), \(args[2])" + (args.count == 4 ? ", size \(args[3])" : ""))
		return 0
	}

	static func scope(_ args: [String]) -> Int32 {
		guard let id = args.first else { return Base.fail("usage: slybar tasks scope <id> [path|glob ...]", 2) }
		guard let file = find(id) else { return missing(id) }
		let paths = Array(args.dropFirst())
		guard !paths.isEmpty else {
			let ruled = facts["ledger"] as? Bool == true ? store() : nil
			for entry in items(file, "scope") {
				let names = ruled.map { Ledger.covering($0, entry) } ?? []
				Base.say(entry + (ruled == nil ? "" : "\t" + (names.isEmpty ? "NO RULE" : names.joined(separator: " "))))
			}
			return 0
		}
		for path in paths {
			if let why = outside(path) { return Base.fail(why, 2) }
		}
		put(file, "scope", "[" + paths.joined(separator: ", ") + "]")
		Base.say("task \(id): scope \(paths.joined(separator: " "))")
		return 0
	}

	static func steps(_ args: [String]) -> Int32 {
		guard args.count == 1 else { return Base.fail("usage: slybar tasks steps <id> with one path:line symbol what per line on stdin, symbol - for none", 2) }
		guard let file = find(args[0]), let store = store() else { return missing(args[0]) }
		let task = row(file)
		let said = isatty(0) == 1 ? "" : piped()
		let lines = said.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
		guard !lines.isEmpty else {
			let held = store.rows("SELECT path, line, symbol, what FROM task_steps WHERE project_id = ? AND task_id = ? ORDER BY n", [project, task])
			(held.isEmpty ? ["task \(args[0]): no steps"] : held.map { "\($0.text(0)):\($0.int(1)) \($0.text(2).isEmpty ? "-" : $0.text(2)) \($0.text(3))" }).forEach(Base.say)
			if facts["ledger"] as? Bool == true {
				Ledger.seams(store, held.map { ($0.text(0), $0.text(2)) }).forEach(Base.say)
			}
			return 0
		}
		var planned: [[Any?]] = []
		for (at, line) in lines.enumerated() {
			guard let one = step(line) else { return Base.fail("steps: line \(at + 1) is not path:line symbol what: \(line)", 2) }
			planned.append([project, task, at + 1, one.path, one.line, one.symbol, one.what])
		}
		store.transaction {
			store.exec("DELETE FROM task_steps WHERE project_id = ? AND task_id = ?", [project, task])
			store.many("INSERT INTO task_steps (project_id, task_id, n, path, line, symbol, what) VALUES (?, ?, ?, ?, ?, ?, ?)", planned)
		}
		revise(task, "steps", nil, "\(planned.count) steps")
		Base.say("task \(args[0]): \(planned.count) steps")
		if facts["ledger"] as? Bool == true {
			Ledger.seams(store, planned.map { ($0[3] as? String ?? "", $0[5] as? String ?? "") }).forEach(Base.say)
		}
		return 0
	}

	static func footprint(_ file: String) -> (paths: Set<String>, symbols: Set<String>) {
		guard let store = store() else { return ([], []) }
		let task = row(file)
		var paths: Set<String> = []
		for entry in items(file, "scope") {
			let found = store.rows("SELECT path FROM files WHERE project_id = ?2 AND (path = ?1 OR path LIKE ?1 || '/%')", [entry, project]).map { $0.text(0) } + (entry.contains { "*?[".contains($0) } ? store.rows("SELECT path FROM files WHERE project_id = ?", [project]).map { $0.text(0) }.filter { fnmatch(entry, $0, 0) == 0 } : [])
			paths.formUnion(found.isEmpty ? [entry] : found)
		}
		paths.formUnion(store.rows("SELECT path FROM task_steps WHERE project_id = ?2 AND task_id = ?1 UNION SELECT path FROM task_changes WHERE project_id = ?2 AND task_id = ?1", [task, project]).map { $0.text(0) })
		let symbols = store.rows("SELECT symbol FROM task_steps WHERE project_id = ?2 AND task_id = ?1 AND symbol != '' UNION SELECT x.name FROM task_change_symbols x JOIN task_changes c ON c.id = x.change_id WHERE c.project_id = ?2 AND c.task_id = ?1", [task, project]).map { $0.text(0) }
		return (paths, Set(symbols))
	}

	static func aligned(_ file: String) -> [String] {
		let mine = footprint(file)
		let me = get(file, "id")
		let since = Date().addingTimeInterval(-14 * 86400)
		var lines: [String] = []
		for other in files() where get(other, "id") != me {
			if get(other, "status") == "done" {
				guard let at = finished(other), at >= since else { continue }
			}
			let theirs = footprint(other)
			let shared = mine.paths.intersection(theirs.paths).sorted()
			let named = mine.symbols.filter { one in theirs.symbols.contains { one == $0 || one.hasSuffix("." + $0) || $0.hasSuffix("." + one) } }.sorted()
			guard !shared.isEmpty || !named.isEmpty else { continue }
			lines.append("  #\(get(other, "id"))\t\(get(other, "status"))\t\(get(other, "title"))")
			shared.prefix(6).forEach { lines.append("    file \($0)") }
			if shared.count > 6 { lines.append("    and \(shared.count - 6) files more") }
			named.prefix(6).forEach { lines.append("    symbol \($0)") }
		}
		return lines
	}

	static func align(_ args: [String]) -> Int32 {
		guard args.count == 1 else { return Base.fail("usage: slybar tasks align <id>", 2) }
		guard let file = find(args[0]) else { return missing(args[0]) }
		let lines = aligned(file)
		Base.say(lines.isEmpty ? "align: no open task and none done in the last 14 days shares a file or a symbol with \(args[0])" : "align: \(args[0]) shares with")
		lines.forEach(Base.say)
		return 0
	}

	static func stop(_ args: [String]) -> Int32 {
		guard let id = args.first else { return Base.fail(usage, 2) }
		guard let file = find(id) else { return missing(id) }
		let state = get(file, "status")
		guard state == "doing" else {
			Base.say("task \(id): is \(state), only a task that is doing is stopped")
			return 3
		}
		let branch = get(file, "tree")
		let tree = checkout(branch)
		let left = tree.isEmpty ? 0 : dirty(tree).count
		put(file, "session", "")
		put(file, "status", "draft")
		Base.say("task \(id): stopped, draft again, \(branch) kept with \(left) uncommitted files; slybar tasks tree \(id) takes it up")
		release()
		return 0
	}

	static func tree(_ args: [String], planned: Bool = false) -> Int32 {
		guard let id = args.first else { return Base.fail(usage, 2) }
		guard let file = find(id) else { return missing(id) }
		let branch = get(file, "tree")
		guard !branch.isEmpty else {
			Base.say("task \(id): no branch in its tree line")
			return 2
		}
		if !planned, get(file, "status") == "draft", let front = picks(1, queue()).chosen.first, front.id != id {
			Base.say("task \(id): not next, task \(front.id) is; slybar tasks next names the order, slybar tasks tree \(front.id) takes it up")
			return 3
		}
		let sid = Review.session()["sessionId"] as? String ?? ""
		func hold(_ held: String) {
			if !sid.isEmpty { put(held, "session", sid) }
		}
		let others = Array(args.dropFirst())
		if let code = unready([id] + others) { return code }
		var tree = checkout(branch)
		let existed = !tree.isEmpty
		if !existed {
			let tail = branch.split(separator: "/", maxSplits: 1).last.map(String.init) ?? branch
			tree = (main as NSString).deletingLastPathComponent + "/" + name + "-" + String(tail.drop { $0.isNumber }.drop { $0 == "-" })
		}
		if existed, others.isEmpty {
			if get(file, "status") == "doing" {
				guard !sid.isEmpty, get(file, "session") != sid else {
					Base.say("tree: \(tree) exists")
					return 2
				}
				hold(file)
				Base.say("task \(id): doing under session \(sid), taken up in \((tree as NSString).lastPathComponent) on \(branch)")
				Base.say(tree)
				return 0
			}
			put(file, "status", "doing")
			hold(file)
			Base.say("task \(id): doing again in \((tree as NSString).lastPathComponent) on \(branch)")
			_ = align([id])
			Base.say(tree)
			return 0
		}
		if existed {
			Base.say("tree: \(tree) exists on \(branch)")
		} else {
			git(["fetch", "-q", "origin", "main"])
			if !exists(dev) {
				git(["branch", "-q", dev, "origin/main"])
				Base.say("branch: \(dev) cut from origin/main")
			}
			let scopes = ([id] + others).compactMap(find).flatMap { items($0, "scope") }
			let sparse = facts["sparse"] as? Bool == true
			let add = ["worktree", "add", "-q"] + (sparse ? ["--no-checkout"] : [])
			let added: Int32
			if exists(branch) {
				added = git(add + [tree, branch]).code
			} else if git(["ls-remote", "--exit-code", "--heads", "origin", branch]).code == 0 {
				added = git(add + ["--track", "-b", branch, tree, "origin/" + branch]).code
			} else {
				added = git(add + ["-b", branch, tree, dev]).code
			}
			guard added == 0 else { return Base.fail("tree: \(tree) was not cut on \(branch)", 4) }
			Base.say("tree: \(tree) on \(branch) from \(dev)")
			if sparse {
				let kept = scopes + (facts["gate_paths"] as? [String] ?? [])
				git(["sparse-checkout", "set", "--no-cone"] + kept, tree)
				git(["read-tree", "-mu", "HEAD"], tree)
				Base.say("sparse: only \(kept.joined(separator: " ")) checked out")
			}
			link(tree).forEach(Base.say)
			for command in facts["cut"] as? [String] ?? [] {
				shell(command, tree, ["MAIN": main, "TREE": tree])
				Base.say("cut: \(command)")
			}
			Base.say("nothing of its own beyond the checkout and those links")
			if get(file, "base").isEmpty {
				put(file, "base", git(["merge-base", "HEAD", dev], tree).out)
			}
			baseline(file, get(file, "base"))
			put(file, "status", "doing")
			hold(file)
			Base.say("task \(id): doing")
		}
		for other in others {
			guard let joined = find(other) else { continue }
			put(joined, "tree", branch)
			put(joined, "base", git(["rev-parse", "HEAD"], tree).out)
			put(joined, "status", "doing")
			hold(joined)
			Base.say("task \(other): doing in \((tree as NSString).lastPathComponent) on \(branch)")
		}
		_ = align([id])
		Base.say(tree)
		return 0
	}

	static func unready(_ ids: [String]) -> Int32? {
		for one in ids {
			guard let held = find(one) else { return missing(one) }
			if items(held, "scope").isEmpty {
				Base.say("task \(one): declares no scope; slybar tasks scope \(one) <path ...> lists the paths it owns, the authority serve, next and brief read")
				return 3
			}
			if store()?.rows("SELECT 1 FROM task_sections WHERE project_id = ? AND task_id = ? AND heading = 'Trace' LIMIT 1", [project, row(held)]).isEmpty ?? true {
				Base.say("task \(one): no Trace section; slybar tasks section \(one) Trace writes it from stdin")
				return 3
			}
		}
		return nil
	}

	static func fanout(_ args: [String]) -> Int32 {
		guard facts["fanout"] as? Bool == true else { return Base.fail("fanout: off for \(name), .claude/slyed.json turns it on with \"fanout\": true", 2) }
		if args.first == "waves" { return waves(Array(args.dropFirst())) }
		guard args.count == 2, let count = Int(args[1]), (2...6).contains(count) else { return Base.fail("usage: slybar tasks fanout <id> <n>, n from 2 to 6|fanout waves [limit]", 2) }
		let id = args[0]
		guard let file = find(id) else { return missing(id) }
		let branch = get(file, "tree")
		guard !branch.isEmpty else {
			Base.say("task \(id): no branch in its tree line")
			return 2
		}
		guard items(file, "fanout").isEmpty else {
			Base.say("task \(id): already fanned out to " + items(file, "fanout").joined(separator: " "))
			return 3
		}
		guard checkout(branch).isEmpty else {
			Base.say("task \(id): \(branch) is already checked out at \(checkout(branch)), a fanned task starts from no tree")
			return 3
		}
		if let code = unready([id]) { return code }
		git(["fetch", "-q", "origin", "main"])
		if !exists(dev) {
			git(["branch", "-q", dev, "origin/main"])
			Base.say("branch: \(dev) cut from origin/main")
		}
		let tail = branch.split(separator: "/", maxSplits: 1).last.map(String.init) ?? branch
		let stem = (main as NSString).deletingLastPathComponent + "/" + name + "-" + String(tail.drop { $0.isNumber }.drop { $0 == "-" })
		var made: [String] = []
		for k in 1...count {
			let attempt = branch + "-\(k)"
			let tree = stem + "-\(k)"
			guard git(["worktree", "add", "-q", "-b", attempt, tree, dev]).code == 0 else { return Base.fail("fanout: \(tree) was not cut on \(attempt)", 4) }
			link(tree).forEach(Base.say)
			for command in facts["cut"] as? [String] ?? [] {
				shell(command, tree, ["MAIN": main, "TREE": tree])
			}
			Base.say("tree \(k): \(tree) on \(attempt) from \(dev)")
			made.append(attempt)
		}
		if get(file, "base").isEmpty {
			put(file, "base", git(["rev-parse", dev]).out)
		}
		put(file, "fanout", "[" + made.joined(separator: ", ") + "]")
		put(file, "status", "doing")
		Base.say("task \(id): doing in \(count) trees; slybar tasks gate \(id) gates each, slybar tasks serve \(id) takes the one that passed with the smallest diff")
		return 0
	}

	static func planned(_ plan: [(id: String, depends: [String], scope: [String])], _ limit: Int, done: Set<String>, flight: [[String]]) -> (waves: [[String]], blocked: [String]) {
		var pending = plan
		var finished = done
		var waves: [[String]] = []
		while !pending.isEmpty {
			var taken: [[String]] = waves.isEmpty ? flight : []
			var wave: [String] = []
			for one in pending where wave.count < limit && one.depends.allSatisfy(finished.contains) && !taken.contains(where: { overlap($0, one.scope) }) {
				wave.append(one.id)
				taken.append(one.scope)
			}
			guard !wave.isEmpty else { break }
			waves.append(wave)
			finished.formUnion(wave)
			pending.removeAll { wave.contains($0.id) }
		}
		return (waves, pending.map(\.id))
	}

	static func waves(_ args: [String]) -> Int32 {
		let limit = args.first.flatMap { Int($0) } ?? facts["wave"] as? Int ?? 3
		guard args.count <= 1, limit > 0 else { return Base.fail("usage: slybar tasks fanout waves [limit]", 2) }
		let open = queue().map(\.file)
		let drafts = open.filter { get($0, "status") == "draft" }.map { (get($0, "id"), items($0, "depends").map { $0.filter(\.isNumber) }, items($0, "scope")) }
		let done = Set(files(status: ["done"]).map { String(row($0)) })
		let flying = open.filter { ["doing", "review", "testing"].contains(get($0, "status")) }
		let made = planned(drafts, limit, done: done, flight: flying.map { items($0, "scope") })
		Base.say("waves: \(drafts.count) draft tasks, at most \(limit) a wave, a task after what it depends on, none beside a task whose scope it meets")
		if !flying.isEmpty { Base.say("now: " + flying.map { get($0, "id") }.joined(separator: " ")) }
		for (at, wave) in made.waves.enumerated() { Base.say("wave \(at + 1): " + wave.joined(separator: " ")) }
		if made.waves.isEmpty { Base.say("wave 1: none") }
		if !made.blocked.isEmpty { Base.say("blocked: " + made.blocked.joined(separator: " ") + ", each waits on a task that is neither done nor in a wave") }
		return 0
	}

	static func spread(_ file: String, _ branch: String) -> Int {
		let base = get(file, "base")
		return git(["diff", "--numstat", (base.isEmpty ? dev : base) + "..." + branch]).out.split(separator: "\n").reduce(0) { sum, line in
			let cols = line.split(separator: "\t")
			return sum + (cols.count >= 2 ? (Int(cols[0]) ?? 0) + (Int(cols[1]) ?? 0) : 0)
		}
	}

	static func fanGate(_ file: String, _ attempts: [String]) -> Int32 {
		var passed = 0
		for (at, attempt) in attempts.enumerated() {
			let tree = checkout(attempt)
			guard !tree.isEmpty else {
				Base.say("attempt \(at + 1) \(attempt): no tree")
				continue
			}
			guard dirty(tree).isEmpty else {
				Base.say("attempt \(at + 1) \(attempt): uncommitted changes, not gated")
				continue
			}
			let head = git(["rev-parse", "HEAD"], tree).out
			guard let ran = locked("\(gating) in \((tree as NSString).lastPathComponent)", { execute(tree) }) else { return Base.fail("gate: another gate has held the lock for thirty minutes", 4) }
			let status = ran.code == 0 ? "passed" : "failed"
			record(file, gating, ran.code, "code", head, ran.out, status)
			Base.say("attempt \(at + 1) \(attempt): \(status), exit \(ran.code), \(spread(file, attempt)) lines changed, at \(head.prefix(9))")
			if ran.code == 0 { passed += 1 }
		}
		return passed > 0 ? 0 : 1
	}

	static func pick(_ file: String) -> Int32? {
		let id = get(file, "id")
		let attempts = items(file, "fanout")
		var passed: [(branch: String, lines: Int)] = []
		for attempt in attempts where exists(attempt) {
			let head = git(["rev-parse", attempt]).out
			if store()?.rows("SELECT 1 FROM task_gates WHERE project_id = ? AND task_id = ? AND ran = ? AND head = ? AND status = 'passed' LIMIT 1", [project, row(file), gating, head]).isEmpty == false {
				passed.append((attempt, spread(file, attempt)))
			}
		}
		guard let chosen = passed.min(by: { $0.lines < $1.lines }) else {
			Base.say("task \(id): no attempt of \(attempts.joined(separator: " ")) passed the gate at its head; slybar tasks gate \(id), nothing served")
			return 3
		}
		put(file, "tree", chosen.branch)
		put(file, "fanout", "")
		Base.say("fanout: task \(id) takes \(chosen.branch), gate passed with \(chosen.lines) lines changed, the smallest of \(passed.count) that passed")
		let others = attempts.filter { $0 != chosen.branch }
		if !others.isEmpty { Base.say("the other attempts go") }
		for other in others {
			let tree = checkout(other)
			if !tree.isEmpty { Base.say("  git -C \"\(main)\" worktree remove \"\(tree)\"") }
			if exists(other) { Base.say("  git -C \"\(main)\" branch -D \(other)") }
		}
		return nil
	}

	static func regrade(_ args: [String]) -> Int32 {
		guard facts["regrade"] as? Bool == true else { return Base.fail("regrade: off for \(name), .claude/slyed.json turns it on with \"regrade\": true", 2) }
		let days = args.isEmpty ? 7 : Int(args[0]) ?? 0
		guard args.count <= 1, days > 0 else { return Base.fail("usage: slybar tasks regrade [days]", 2) }
		guard !gating.isEmpty else { return Base.fail("regrade: no gate, .claude/slyed.json names it once as \"gate\": \"<command>\"", 2) }
		guard let store = store() else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		let since = Date().addingTimeInterval(-Double(days) * 86400)
		let ran = "regrade " + gating
		var count = 0
		var failed = 0
		for file in files() {
			guard let at = finished(file), at >= since else { continue }
			count += 1
			let id = get(file, "id")
			let sha = store.rows("SELECT commit_sha FROM task_changes WHERE project_id = ? AND task_id = ? ORDER BY at DESC, id DESC LIMIT 1", [project, row(file)]).first?.text(0) ?? items(file, "commits").last ?? ""
			guard !sha.isEmpty else {
				Base.say("\(id)\tno commit recorded, skipped")
				continue
			}
			let short = String(sha.prefix(9))
			guard git(["cat-file", "-e", sha + "^{commit}"]).code == 0 else {
				Base.say("\(id)\t\(short) is not in this history, skipped")
				continue
			}
			if let held = store.rows("SELECT status FROM task_gates WHERE project_id = ? AND task_id = ? AND ran = ? AND head = ? ORDER BY id DESC LIMIT 1", [project, row(file), ran, sha]).first {
				Base.say("\(id)\t\(short)\t\(ran): already \(held.text(0))")
				if held.text(0) != "passed" { failed += 1 }
				continue
			}
			var result: (code: Int32, out: String) = (0, "")
			guard locked("regrade of task \(id) at \(short)", { detached(id, "regrade", sha) { result = execute($0) } }) == true else {
				Base.say("\(id)\t\(short)\tnot run, no detached worktree or the gate lock was held thirty minutes")
				continue
			}
			let status = result.code == 0 ? "passed" : "failed"
			record(file, ran, result.code, "code", sha, result.out, status)
			if result.code != 0 { failed += 1 }
			Base.say("\(id)\t\(short)\t\(ran): \(status), exit \(result.code)")
		}
		Base.say(count == 0 ? "regrade: no task done in the last \(days) days" : "regrade: \(count) tasks done in the last \(days) days, \(failed) fail at their last commit")
		return failed > 0 ? 1 : 0
	}

	static let flips = [(" == ", " != ", "== to !="), (" != ", " == ", "!= to =="), (" && ", " || ", "&& to ||"), (" || ", " && ", "|| to &&"), (" < ", " >= ", "< to >="), (" >= ", " < ", ">= to <")]

	static func flipped(_ line: String) -> (line: String, name: String)? {
		for (from, to, named) in flips {
			if let at = line.range(of: from) { return (line.replacingCharacters(in: at, with: to), named) }
		}
		guard let at = line.range(of: "[( ]![A-Za-z_(]", options: .regularExpression) else { return nil }
		let found = line[at]
		return (line.replacingCharacters(in: at, with: String(found.prefix(1)) + String(found.suffix(1))), "drop !")
	}

	static func spots(_ diff: String) -> [(path: String, line: Int)] {
		var out: [(String, Int)] = []
		var path = ""
		var line = 0
		for text in diff.components(separatedBy: "\n") {
			if text.hasPrefix("+++ ") {
				path = text.hasPrefix("+++ b/") ? String(text.dropFirst(6)) : ""
			} else if text.hasPrefix("@@") {
				let added = text.split(separator: " ").dropFirst(2).first ?? ""
				line = max((Int(added.dropFirst().split(separator: ",").first ?? "") ?? 0) - 1, 0)
			} else if text.hasPrefix("+") {
				line += 1
				if !path.isEmpty, !tested(path), path.range(of: "\\.(rs|go|ts|js|svelte|vue|swift|sh)$", options: .regularExpression) != nil {
					out.append((path, line))
				}
			} else if !text.hasPrefix("-") {
				line += 1
			}
		}
		return out
	}

	static func mutate(_ args: [String]) -> Int32 {
		guard facts["mutate"] as? Bool == true else { return Base.fail("mutate: off for \(name), .claude/slyed.json turns it on with \"mutate\": true", 2) }
		let most = args.count == 2 ? Int(args[1]) ?? 0 : 8
		guard (1...2).contains(args.count), most > 0 else { return Base.fail("usage: slybar tasks mutate <id> [most mutants, 8]", 2) }
		let id = args[0]
		guard let file = find(id) else { return missing(id) }
		guard !gating.isEmpty else { return Base.fail("mutate: no gate, .claude/slyed.json names it once as \"gate\": \"<command>\", so nothing can say a mutant is caught", 2) }
		let branch = get(file, "tree")
		guard !branch.isEmpty, exists(branch) else {
			Base.say("task \(id): no branch \(branch) to mutate")
			return 3
		}
		let base = get(file, "base").isEmpty ? git(["merge-base", dev, branch]).out : get(file, "base")
		let found = spots(git(["diff", "-U0", "--no-renames", base, branch]).out)
		guard !found.isEmpty else {
			Base.say("task \(id): changes no source line a test could cover")
			return 0
		}
		let head = git(["rev-parse", branch]).out
		var tried = 0
		var clean = true
		var survived: [String] = []
		let made = locked("mutate of task \(id) at \(head.prefix(9))") {
			detached(id, "mutate", head) { path in
				guard execute(path).code == 0 else {
					clean = false
					return
				}
				for spot in found where tried < most {
					let full = path + "/" + spot.path
					let before = Base.read(full)
					var lines = before.components(separatedBy: "\n")
					guard spot.line >= 1, spot.line <= lines.count, let flip = flipped(lines[spot.line - 1]) else { continue }
					lines[spot.line - 1] = flip.line
					Base.write(full, lines.joined(separator: "\n"))
					tried += 1
					let passed = execute(path).code == 0
					Base.write(full, before)
					if passed { survived.append("\(spot.path):\(spot.line) \(flip.name): no test fails") }
				}
			}
		}
		guard made == true else { return Base.fail("mutate: no detached worktree at \(head.prefix(9)) or the gate lock was held thirty minutes", 4) }
		guard clean else {
			Base.say("task \(id): the gate fails at \(head.prefix(9)) before any mutation, nothing to probe")
			return 3
		}
		record(file, "mutate " + gating, survived.isEmpty ? 0 : 1, "code", head, survived.joined(separator: "\n"), survived.isEmpty ? "passed" : "survived")
		Base.say("task \(id): \(tried) mutants on the changed lines at \(head.prefix(9)), \(survived.count) survived")
		survived.forEach { Base.say("  " + $0) }
		return survived.isEmpty ? 0 : 1
	}

	static func graded(_ id: String) -> Int32? {
		guard facts["grade"] as? Bool == true, let file = find(id), ["l", "xl"].contains(get(file, "size")), let store = store() else { return nil }
		let branch = get(file, "tree")
		let held = !branch.isEmpty && exists(branch)
		var changed: Set<String> = []
		if held {
			let base = get(file, "base")
			changed.formUnion(git(["diff", "--name-only", base.isEmpty ? git(["merge-base", dev, branch]).out : base, branch]).out.split(separator: "\n").map(String.init))
			let tree = checkout(branch)
			if !tree.isEmpty { changed.formUnion(dirty(tree).map { String($0.dropFirst(3)) }) }
		}
		var checks: [(line: String, touched: Bool)] = store.rows("SELECT n, path, line, symbol, what FROM task_steps WHERE project_id = ? AND task_id = ? ORDER BY n", [project, row(file)]).map { s in
			("step \(s.int(0)) \(s.text(1)):\(s.int(2)) \(s.text(3).isEmpty ? "-" : s.text(3)) \(s.text(4))", changed.contains(s.text(1)))
		}
		checks += items(file, "scope").map { entry in ("scope \(entry)", changed.contains { owned([entry], $0) }) }
		guard !checks.isEmpty else {
			Base.say("grade: task \(id) is size \(get(file, "size")) and holds no steps and no scope to hold the diff to; slybar tasks steps \(id), done refused")
			return 3
		}
		let untouched = checks.filter { !$0.touched }
		record(file, "grade", untouched.isEmpty ? 0 : 1, "scope", held ? git(["rev-parse", branch]).out : "", checks.map { ($0.touched ? "touched " : "untouched ") + $0.line }.joined(separator: "\n"), untouched.isEmpty ? "passed" : "failed")
		Base.say("grade: \(checks.count - untouched.count) of \(checks.count) steps and scope entries touched by the diff of \(branch.isEmpty ? "no branch" : branch)")
		guard !untouched.isEmpty else { return nil }
		untouched.forEach { Base.say("  untouched " + $0.line) }
		Base.say("grade: done refused; touch each in the diff, or report another state saying why")
		return 3
	}

	static func serve(_ args: [String]) -> Int32 {
		var ids = args
		if ids.isEmpty {
			ids = files(status: ["review", "testing", "done"]).filter { !get($0, "tree").isEmpty }.map { get($0, "id") }
		}
		for id in ids {
			guard let file = find(id) else { return missing(id) }
			if !items(file, "fanout").isEmpty, let code = pick(file) { return code }
			let work = get(file, "tree")
			guard !work.isEmpty else {
				Base.say("task \(id): no branch in its tree line, nothing served")
				return 3
			}
			let tree = checkout(work)
			if !tree.isEmpty, !dirty(tree).isEmpty {
				Base.say("task \(id): \(tree) has uncommitted changes, nothing served")
				return 3
			}
			let scope = files(tree: work).flatMap { items($0, "scope") }
			let stray = git(["diff", "--name-only", dev + "..." + work]).out.split(separator: "\n").map(String.init).filter { !$0.hasPrefix(".claude/") && !$0.hasPrefix("test/") && !owned(scope, $0) }
			if !stray.isEmpty {
				Base.say("task \(id): \(work) commits files outside the scope of its tree's tasks, nothing served")
				stray.forEach { Base.say("  " + $0) }
				return 3
			}
			let state = git(["merge-base", "--is-ancestor", work, dev]).code == 0 ? "" : gated(work)
			if !state.isEmpty {
				Base.say("task \(id): \(state); a pass counts only at the HEAD it ran on, slybar tasks gate \(id), nothing served")
				return 3
			}
		}
		git(["fetch", "-q", "origin", "main"])
		if exists(dev) {
			guard git(["checkout", "-q", dev]).code == 0 else { return Base.fail("branch: \(dev) does not check out on the primary checkout", 4) }
		} else {
			git(["checkout", "-q", "-b", dev, "origin/main"])
			Base.say("branch: \(dev) cut from origin/main")
		}
		let before = git(["rev-parse", "HEAD"]).out
		if git(["merge", "-q", "--no-edit", "origin/main"]).code != 0 {
			git(["merge", "--abort"])
			Base.say("branch: origin/main does not merge into \(dev), still at \(git(["rev-parse", "--short", "HEAD"]).out)")
			return 4
		}
		Base.say("base: \(dev) with \(git(["log", "--oneline", "-1", "origin/main"]).out)")
		for id in ids {
			guard let file = find(id) else { continue }
			let work = get(file, "tree")
			let held = git(["rev-parse", "HEAD"]).out
			let moved = git(["merge-base", "--is-ancestor", held, work]).code != 0
			if git(["merge", "-q", "--no-edit", work]).code != 0 {
				git(["merge", "--abort"])
				Base.say("task \(id): \(work) does not merge into \(dev), which stays at \(git(["rev-parse", "--short", "HEAD"]).out)")
				return 5
			}
			if moved, !gating.isEmpty, git(["rev-parse", "HEAD"]).out != held {
				guard let ran = locked("\(gating) in \((main as NSString).lastPathComponent)", { execute(main) }) else { return Base.fail("gate: another gate has held the lock for thirty minutes", 4) }
				if ran.code != 0 {
					git(["reset", "-q", "--merge", held])
					Base.say("task \(id): the gate fails on \(dev) with \(work) merged, \(dev) is back at \(git(["rev-parse", "--short", "HEAD"]).out); merge \(dev) into the tree and run slybar tasks gate \(id)")
					Base.say(ran.out)
					return 5
				}
			}
			put(file, "status", "testing")
			Base.say("task \(id): \(work) merged into \(dev), testing")
		}
		if let index = Index.open(), Index.project(index, main) != nil, let summary = Index.refresh(main) {
			Base.say(Index.report(summary))
		}
		let head = git(["rev-parse", "HEAD"]).out
		for id in ids {
			guard let file = find(id) else { continue }
			let work = get(file, "tree")
			let base = get(file, "base")
			let made = changes(file, [(base.isEmpty ? "origin/main" : base) + ".." + work], work)
			graph(file, head)
			landed(file, ids)
			Base.say("task \(id): \(made) changed files recorded, graph at \(head.prefix(9))")
		}
		_ = pass()
		for id in ids {
			guard let file = find(id) else { continue }
			let work = get(file, "tree")
			let tree = checkout(work)
			guard !tree.isEmpty, tree != main, dirty(tree).isEmpty, !files(tree: work).contains(where: { get($0, "status") != "done" }) else { continue }
			if git(["worktree", "remove", tree]).code == 0 {
				Base.say("tree: \(tree) removed, \(work) is merged into \(dev)")
			}
		}
		unneeded()
		for entry in facts["after"] as? [Json] ?? [] {
			let paths = entry["paths"] as? [String] ?? []
			guard !paths.isEmpty, !git(["diff", "--name-only", before, "HEAD", "--"] + paths).out.isEmpty else { continue }
			Base.say(entry["say"] as? String ?? "")
			Base.say("  " + (entry["run"] as? String ?? ""))
			if entry["restart"] as? Bool == true {
				for pid in stack() {
					interrupt(pid)
					Base.say("stack: \(serving) stopped in \(name)")
				}
			}
		}
		Base.say(stack().isEmpty ? "start: \(serving)" : "stack: left running in \(name)")
		return 0
	}

	static func pass() -> Int32 {
		var count = 0
		for file in files(status: ["testing"]) {
			put(file, "status", "done")
			Base.say("task \(get(file, "id")): done")
			count += 1
		}
		if count == 0 {
			Base.say("no task is in testing")
		}
		return 0
	}

	static func interval(_ text: String) -> Int? {
		guard let unit = text.last, let count = Int(text.dropLast()), count > 0, let each = ["m": 60, "h": 3600, "d": 86400][unit] else { return nil }
		return count * each
	}

	static func schedule(_ given: [String]) -> Int32 {
		guard let store = store(true) else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		let iso = ISO8601DateFormatter()
		if given == ["--list"] {
			let held = store.rows("SELECT id, due, every, agent FROM task_schedules WHERE project_id = ? AND ran_at IS NULL ORDER BY due, id", [project])
			(held.isEmpty ? ["pass: nothing scheduled"] : held.map { "pass \($0.int(0))\t\($0.text(1))\t" + ($0.int(2) > 0 ? "every \($0.int(2)) s" : "once") + "\t\($0.text(3))" }).forEach(Base.say)
			return 0
		}
		if given == ["--cancel"] {
			let held = store.rows("SELECT count(*) FROM task_schedules WHERE project_id = ? AND ran_at IS NULL", [project]).first?.int(0) ?? 0
			store.exec("UPDATE task_schedules SET ran_at = ? WHERE project_id = ? AND ran_at IS NULL", [stamp(), project])
			Base.say("pass: \(held) scheduled runs cancelled")
			return 0
		}
		var at: Date?
		var every = 0
		var rest = given
		while rest.count >= 2 {
			switch rest[0] {
			case "--in": at = interval(rest[1]).map { Date().addingTimeInterval(TimeInterval($0)) }
			case "--at": at = iso.date(from: rest[1])
			case "--every": every = interval(rest[1]) ?? 0
			default: return Base.fail(usage, 2)
			}
			rest.removeFirst(2)
		}
		guard rest.isEmpty, let due = at ?? (every > 0 ? Date().addingTimeInterval(TimeInterval(every)) : nil), due > Date() else { return Base.fail("usage: slybar tasks pass [--at <iso, in the future>|--in <n>m|h|d] [--every <n>m|h|d]|pass --list|pass --cancel", 2) }
		store.exec("INSERT INTO task_schedules (project_id, kind, due, every, agent, at) VALUES (?, 'pass', ?, ?, ?, ?)", [project, iso.string(from: due), every, agent, stamp()])
		Base.say("pass: scheduled for \(iso.string(from: due))" + (every > 0 ? ", then every \(every) s" : "") + "; slybar tasks next and board run it when due")
		return 0
	}

	static func due() {
		guard let store = store() else { return }
		let iso = ISO8601DateFormatter()
		let now = stamp()
		for held in store.rows("SELECT id, every FROM task_schedules WHERE project_id = ? AND ran_at IS NULL AND due <= ? ORDER BY due, id", [project, now]) {
			store.exec("UPDATE task_schedules SET ran_at = ? WHERE id = ?", [now, held.int(0)])
			if held.int(1) > 0 {
				store.exec("INSERT INTO task_schedules (project_id, kind, due, every, agent, at) VALUES (?, 'pass', ?, ?, 'schedule', ?)", [project, iso.string(from: Date().addingTimeInterval(TimeInterval(held.int(1)))), held.int(1), now])
			}
			Base.say("schedule: pass due")
			_ = pass()
		}
	}

	@discardableResult
	static func question(_ file: String?, _ text: String, _ why: String, _ shape: String, _ choices: [String], label: String? = nil, session: String = "", point: String = "", context: String = "", turn: String = "", command: String = "", link: String = "", options: [String] = [], summary: String = "", unchecked: [String] = []) -> String {
		guard let store = store() else { return "" }
		let task = file.map(row)
		let prefix = ["todo": "T", "decision": "D"][shape] ?? "Q"
		let kept = task == nil ? store.rows("SELECT label FROM questions WHERE project_id = ? AND task_id IS NULL AND session = ?", [project, session]) : store.rows("SELECT label FROM questions WHERE project_id = ? AND task_id IS NOT NULL", [project])
		let label = label ?? prefix + String((kept.compactMap { $0.text(0).hasPrefix(prefix) ? Int($0.text(0).dropFirst()) : nil }.max() ?? 0) + 1)
		let id: Int
		if !session.isEmpty, let again = store.rows("SELECT id FROM questions WHERE project_id = ? AND session = ? AND label = ? AND task_id IS NOT DISTINCT FROM ? AND answer IS NULL", [project, session, label, task]).first {
			store.exec("UPDATE questions SET point = ?, context = ?, turn = ?, text = ?, asked_by = ?, asked_at = ?, why = ?, shape = ?, choices = ?, command = ?, link = ?, options = ?, summary = ?, unchecked = ?, delivered = NULL WHERE id = ?", [point, context, turn, text, agent, stamp(), why, shape, choices.joined(separator: "|"), command, link, options.isEmpty ? nil : options.joined(separator: "\n"), summary.isEmpty ? nil : summary, unchecked.isEmpty ? nil : unchecked.joined(separator: "\n"), again.int(0)])
			id = again.int(0)
		} else {
			id = store.rows("INSERT INTO questions (project_id, task_id, session, label, point, context, turn, text, asked_by, asked_at, why, shape, choices, command, link, options, summary, unchecked) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id", [project, task, session, label, point, context, turn, text, agent, stamp(), why, shape, choices.joined(separator: "|"), command, link, options.isEmpty ? nil : options.joined(separator: "\n"), summary.isEmpty ? nil : summary, unchecked.isEmpty ? nil : unchecked.joined(separator: "\n")]).first?.int(0) ?? 0
		}
		linked(store, id)
		recorded(store, "question", id)
		if !session.isEmpty, let named = text.firstMatch(of: #/(?i)^\s*this replaces (Q\d+)\b/#).map({ String($0.1).uppercased() }), named != label {
			for held in store.rows("SELECT task_id FROM questions WHERE project_id = ? AND session = ? AND label = ? AND answer IS NULL", [project, session, named]) {
				reply(store, held.has(0) ? held.int(0) : nil, session, named, "withdrawn", by: agent, outcome: "withdrawn")
			}
		}
		if let file, let task {
			revise(task, "question", nil, label + ": " + text)
			if !["todo", "decision"].contains(shape) {
				put(file, "status", "blocked")
				put(file, "blocked_from", label)
			}
		}
		return label
	}

	static func ask(_ given: [String]) -> Int32 {
		var args = given
		func flag(_ name: String) -> String? {
			guard let at = args.firstIndex(of: name), at + 1 < args.count else { return nil }
			let value = args[at + 1]
			args.removeSubrange(at...(at + 1))
			return value
		}
		let why = flag("--why") ?? ""
		let about = flag("--about") ?? ""
		let shape = flag("--shape") ?? "text"
		let choices = (flag("--choices") ?? "").split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
		let command = flag("--command") ?? ""
		let link = flag("--link") ?? ""
		func each(_ name: String) -> [String] {
			var found: [String] = []
			while let value = flag(name) { found.append(value.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)) }
			return found.filter { !$0.isEmpty }
		}
		let options = each("--option")
		let summary = (flag("--summary") ?? "").components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
		let unchecked = each("--unchecked")
		let anyway = args.contains("--anyway")
		args.removeAll { $0 == "--anyway" }
		guard args.count >= 3 else { return Base.fail("usage: slybar tasks ask <id|session> <Q<n>> <words, one sentence that stands on its own: what it is about, with the names, values or files it concerns, so someone who has not read the chat can answer it> --why \"<at least 6 words>\" [--shape text|yes-no|choice] [--choices \"a|b\"] --option <answer> --option <answer> --option <answer> --summary \"<one line>\" [--unchecked \"<what was not checked>\" ...] [--anyway]; a step the user does by hand: slybar tasks ask <id|session> <T<n>> <what the step does> --shape todo [--command \"<exact command>\"] [--link <url>]", 2) }
		guard ["text", "yes-no", "choice", "todo", "decision"].contains(shape) else { return Base.fail("ask: --shape \(shape) is not a shape, it is text, yes-no, choice, todo or decision", 2) }
		if shape == "choice", choices.count < 2 { return Base.fail("ask: --shape choice needs --choices with at least two entries, \"a|b\"", 2) }
		if shape != "choice", !choices.isEmpty { return Base.fail("ask: --choices belongs to --shape choice, and the shape is \(shape)", 2) }
		if shape != "todo", !command.isEmpty || !link.isEmpty { return Base.fail("ask: --command and --link belong to --shape todo, and the shape is \(shape)", 2) }
		if ["todo", "decision"].contains(shape), !options.isEmpty || !summary.isEmpty || !unchecked.isEmpty { return Base.fail("ask: --option, --summary and --unchecked belong to a question, and the shape is \(shape)", 2) }
		if !["todo", "decision"].contains(shape), options.count != 3 || summary.isEmpty { return Base.fail("ask: a question carries three --option, one --summary line and a --unchecked line for each thing not checked", 2) }
		guard let store = store() else { return missing(args[0]) }
		let asker = Review.session()["sessionId"] as? String ?? ""
		if shape == "todo" || shape == "decision" {
			guard shape == "decision" || !command.isEmpty || !link.isEmpty else { return Base.fail("ask: --shape todo needs --command, the exact command the user runs, or --link, or both", 2) }
			let mark = shape == "todo" ? "T" : "D"
			guard args[1].hasPrefix(mark), Int(args[1].dropFirst()) != nil else { return Base.fail("ask: a \(shape) is labelled \(mark)<n>, and \(args[1]) is not", 2) }
			let file = find(args[0])
			let owner = file.map { asker.isEmpty ? get($0, "session") : asker } ?? args[0]
			let text = args.dropFirst(2).joined(separator: " ")
			if !store.rows("SELECT 1 FROM questions WHERE project_id = ? AND shape = ? AND answer IS NULL AND session = ? AND command = ? AND link = ? AND text = ?", [project, shape, owner, command, link, text]).isEmpty {
				Base.say("\(args[0]): that \(shape) is already open")
				return 3
			}
			let label = question(file, text, "", shape, [], label: args[1], session: owner, command: command, link: link)
			Base.say("\(file == nil ? "session " : "task ")\(args[0]): \(label) " + (shape == "todo" ? "open as a todo for the user" : "recorded as a decision for the user to see") + ", " + (questions([], quiet: true) == 0 ? "now before the user in Slyed" : "Slyed did not open it, slybar tasks questions opens it"))
			return 0
		}
		guard why.split(separator: " ").count >= 6 else { return Base.fail("ask: --why says in at least six words what cannot be decided without the answer", 2) }
		let file = find(args[0])
		if let file {
			let domain = get(file, "domain")
			let topics = get(file, "type") == "bug" && domain != "documentation" ? ["behaviour"] : askable[domain] ?? []
			guard !topics.isEmpty else { return Base.fail(domain.isEmpty ? "ask: task \(args[0]) has no domain, slybar tasks label \(args[0]) sets it" : "ask: \(domain) asks nothing, it is written from what was built", 2) }
			guard topics.contains(about) else { return Base.fail("ask: task \(args[0]) is \(get(file, "type")) in \(domain), which asks only about " + topics.joined(separator: " or ") + "; --about names what the question is about, and the rest the code or an earlier ruling answers", 2) }
		}
		let task = file.map(row)
		let text = args.dropFirst(2).joined(separator: " ")
		let owner = file.map { asker.isEmpty ? get($0, "session") : asker } ?? args[0]
		let held = store.rows("SELECT text, session FROM questions WHERE project_id = ? AND task_id IS NOT DISTINCT FROM ? AND label = ? AND answer IS NULL AND (task_id IS NOT NULL OR session = ?)", [project, task, args[1], owner]).first
		let replaced = held.map { !owner.isEmpty && $0.text(1) == owner && $0.text(0) != text } ?? false
		if held != nil, !replaced {
			Base.say("\(file == nil ? "session " : "task ")\(args[0]): \(args[1]) is already open")
			return 3
		}
		let near = prior(store, text)
		if !anyway, let same = near.first, same.score >= 0.85 {
			Base.say("answered before as \(same.ref), \(Memory.number(same.score)) alike, so it is not asked again:")
			Base.say("  Q " + same.q)
			Base.say("  A " + same.a)
			Base.say("slybar tasks ask ... --anyway asks it all the same")
			return 3
		}
		question(file, text, why, shape, choices, label: args[1], session: owner, options: options, summary: summary, unchecked: unchecked)
		Base.say("\(file == nil ? "session " : "task ")\(args[0]): \(args[1]) " + (replaced ? "replaced" : "open") + (file == nil ? ", " : ", blocked, ") + (questions([], quiet: true) == 0 ? "now before the user in Slyed" : "Slyed did not open it, slybar tasks questions opens it"))
		if !near.isEmpty {
			Base.say("answered before")
			near.prefix(4).forEach { Base.say("  \($0.ref)  \(Memory.number($0.score))  Q \($0.q)\n    A \($0.a)") }
		}
		return 0
	}

	static func prior(_ store: Store, _ text: String) -> [(ref: String, q: String, a: String, score: Double, id: Int?)] {
		let answered = store.rows("SELECT task_id, label, text, answer, id FROM questions WHERE project_id = ? AND task_id IS NOT NULL AND answer IS NOT NULL AND shape NOT IN ('todo', 'decision') AND outcome IS NULL", [project]).map { (ref: "#\($0.int(0)) \($0.text(1))", q: $0.text(2), a: $0.text(3), score: alike(text, $0.text(2)), id: $0.int(4) as Int?) }.filter { $0.score >= 0.5 }
		let spoken = store.rows("SELECT session, label, text, answer, id FROM questions WHERE project_id = ? AND task_id IS NULL AND answer IS NOT NULL AND shape NOT IN ('todo', 'decision') AND outcome IS NULL", [project]).map { (ref: "session \($0.text(0).prefix(8)) \($0.text(1))", q: $0.text(2), a: $0.text(3), score: alike(text, $0.text(2)), id: $0.int(4) as Int?) }.filter { $0.score >= 0.5 }
		let held = Memory.rank(store, Memory.scope(store, [:], main), text, top: 3, strong: true).map { (ref: $0.ref, q: $0.row.q, a: $0.row.a, score: alike(text, $0.row.q), id: nil as Int?) }
		return (answered + spoken + held).sorted { $0.score > $1.score }
	}

	static func linked(_ store: Store, _ id: Int) {
		guard let asked = store.rows("SELECT task_id, text, context FROM questions WHERE project_id = ? AND id = ?", [project, id]).first else { return }
		let said = asked.text(1) + "\n" + asked.text(2)
		let now = stamp()
		var links: [[Any?]] = []
		if asked.has(0) {
			links.append([project, id, "asks", "task", String(asked.int(0)), "", now])
		}
		for found in said.matches(of: #/[\w.@\-\/]+\.[A-Za-z][A-Za-z0-9]{0,5}(?::(\d+))?/#) {
			let written = String(found.0).split(separator: ":", maxSplits: 1)[0]
			let relative = written.hasPrefix(main + "/") ? String(written.dropFirst(main.count + 1)) : String(written)
			guard !relative.hasPrefix("/"), let path = Resolver.normal(relative), !path.isEmpty, !path.contains(".claude/tasks/") else { continue }
			var folder: ObjCBool = false
			var at: String?
			if FileManager.default.fileExists(atPath: main + "/" + path, isDirectory: &folder), !folder.boolValue {
				at = path
			} else {
				let held = store.rows("SELECT path FROM files WHERE project_id = ?1 AND (path = ?2 OR substr(path, length(path) - length(?2)) = '/' || ?2)", [project, path])
				at = held.count == 1 && FileManager.default.fileExists(atPath: main + "/" + held[0].text(0)) ? held[0].text(0) : nil
			}
			if let at {
				links.append([project, id, "names", "file", found.1.map(String.init) ?? "", at, now])
			}
		}
		for span in said.matches(of: #/`([^`\n]+)`/#) {
			let token = String(span.1).trimmingCharacters(in: .whitespaces)
			let written = token.hasSuffix("()") ? String(token.dropLast(2)) : token
			guard Docs.matches(Docs.named, written), Parse.language(written) == nil, !Parse.document(written) else { continue }
			let (name, container) = History.target(written)
			guard name.utf8.count >= 3 else { continue }
			for defined in store.rows("SELECT DISTINCT f.path FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.name = ? AND s.kind IN (\(Index.named)) AND (CAST(? AS TEXT) IS NULL OR s.container = ?) ORDER BY f.path LIMIT 5", [project, name, container, container]) {
				links.append([project, id, "names", "symbol", written, defined.text(0), now])
			}
		}
		if let earlier = prior(store, asked.text(1)).first(where: { ($0.id ?? id) < id && $0.score >= 0.85 }), let before = earlier.id {
			links.append([project, id, "follows", "question", String(before), "", now])
		}
		store.transaction {
			store.exec("DELETE FROM links WHERE project_id = ? AND source_kind = 'question' AND source_id = ?", [project, id])
			store.many("INSERT INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at) VALUES (?, 'question', ?, ?, ?, ?, ?, '', ?) ON CONFLICT DO NOTHING", links)
		}
		Index.graph()?.write(drop: [Drop(project, sourceKind: "question", sources: [id])], add: links.map { GraphEdge(project, "question", id, $0[2] as? String ?? "", $0[3] as? String ?? "", $0[4] as? String ?? "", path: $0[5] as? String ?? "", at: now) })
	}

	static func links() -> Int32 {
		guard let store = store() else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		let every = store.rows("SELECT id FROM questions WHERE project_id = ? ORDER BY id", [project])
		for held in every {
			linked(store, held.int(0))
		}
		let kept = Dictionary(uniqueKeysWithValues: store.rows("SELECT target_kind, count(*) FROM links WHERE project_id = ? AND source_kind = 'question' GROUP BY target_kind", [project]).map { ($0.text(0), $0.int(1)) })
		Base.say("links: \(every.count) questions, \(kept["task"] ?? 0) asks, \(kept["file"] ?? 0) files, \(kept["symbol"] ?? 0) symbols, \(kept["question"] ?? 0) follows")
		return 0
	}

	@discardableResult
	static func reply(_ store: Store, _ task: Int?, _ session: String, _ label: String, _ words: String, by: String, outcome: String? = nil) -> Int? {
		guard let task else {
			guard let asked = store.rows("SELECT id, text, shape FROM questions WHERE project_id = ? AND task_id IS NULL AND session = ? AND label = ? AND (answer IS NULL OR (answer = 'you decide' AND answered_by = 'session'))", [project, session, label]).first else { return nil }
			store.exec("UPDATE questions SET answer = ?, answered_by = ?, answered_at = ?, outcome = ? WHERE project_id = ? AND id = ?", [words, by, stamp(), outcome ?? (asked.text(2) == "todo" ? "done" : nil), project, asked.int(0)])
			recorded(store, "question", asked.int(0))
			for same in store.rows("SELECT task_id, session FROM questions WHERE project_id = ? AND label = ? AND answer IS NULL AND id != ? AND lower(trim(text)) = lower(trim(?))", [project, label, asked.int(0), asked.text(1)]) {
				reply(store, same.has(0) ? same.int(0) : nil, same.text(1), label, words, by: by, outcome: outcome)
			}
			return asked.int(0)
		}
		guard let asked = store.rows("SELECT id, answer IS NULL, text, shape FROM questions WHERE project_id = ? AND task_id = ? AND label = ? AND (answer IS NULL OR (answer = 'you decide' AND answered_by = 'session'))", [project, task, label]).first, let file = find(String(task)) else { return nil }
		store.exec("UPDATE questions SET answer = ?, answered_by = ?, answered_at = ?, outcome = ? WHERE project_id = ? AND id = ?", [words, by, stamp(), outcome ?? (asked.text(3) == "todo" ? "done" : nil), project, asked.int(0)])
		recorded(store, "question", asked.int(0))
		let revision = revise(task, "answer", nil, label + ": " + words, by: by)
		changed(file, revision, "the answer to \(label) is " + String(words.prefix(160)))
		if asked.int(1) == 1, !["todo", "decision"].contains(asked.text(3)), outcome != "deleted", store.rows("SELECT 1 FROM questions WHERE project_id = ? AND task_id = ? AND answer IS NULL AND shape NOT IN ('todo', 'decision')", [project, task]).isEmpty {
			put(file, "blocked_from", "")
			put(file, "status", "draft")
		}
		for same in store.rows("SELECT task_id, session FROM questions WHERE project_id = ? AND label = ? AND answer IS NULL AND id != ? AND lower(trim(text)) = lower(trim(?))", [project, label, asked.int(0), asked.text(2)]) {
			reply(store, same.has(0) ? same.int(0) : nil, same.text(1), label, words, by: by, outcome: outcome)
		}
		return asked.int(0)
	}

	static func deliver(_ store: Store, _ id: Int, _ words: String, _ outcome: String?) -> String {
		guard let held = store.rows("SELECT task_id, session, text, shape, asked_by FROM questions WHERE project_id = ? AND id = ?", [project, id]).first else { return "" }
		let task = held.has(0) ? held.int(0) : nil
		let file = task.flatMap { find(String($0)) }
		let owners = [held.text(1), file.map { get($0, "session") } ?? ""].filter { !$0.isEmpty }
		let asked = "\"" + String(held.text(2).prefix(100)) + "\""
		let by = ["", "session", "upgrade"].contains(held.text(4)) ? "" : held.text(4)
		let kind = ["todo": "step", "decision": "decision"][held.text(3)] ?? "question"
		var message = "The user answered the question \(asked): " + words
		switch (outcome, kind) {
		case ("deleted", _): message = "The user deleted the \(kind) \(asked). You decide whether the work on it stops; if the task should close, record that as a new item with slybar tasks ask, nothing closes by itself."
		case ("dismissed", _): message = "The user dismissed the step \(asked), it is not to be done."
		case ("done", "decision"): message = "The user let your decision \(asked) stand."
		case (_, "step"): message = "The user did the step \(asked) by hand."
		case (_, "decision"): message = "The user corrected your decision \(asked): " + words
		default: break
		}
		if !by.isEmpty { message += " It was asked by your subagent \(by), pass it on to it." }
		var found = ""
		if let one = Agents.all().first(where: { owners.contains($0.id) }), !one.socket.isEmpty, Agents.post(one.socket, message) {
			found = "sent to the session"
		} else if let task, let file, let worker = owners.last, Base.read(runs + "/" + name + "-\(task).session").trimmingCharacters(in: .whitespacesAndNewlines) == worker {
			let work = checkout(get(file, "tree"))
			let prompt = runs + "/" + name + "-\(task).reply"
			Base.write(prompt, message + "\n" + (outcome == "deleted" ? "Decide whether task \(task) goes on." : "Continue task \(task) from where you stopped."))
			if Base.run("/usr/bin/pgrep", ["-f", worker]).code == 0 {
				found = "kept on the task, the worker is still running"
			} else if !work.isEmpty, let pid = launch(work, ["-p", "--agent", "task", "--permission-mode", "acceptEdits", "--permission-prompts", "none", "--allowedTools", "Bash", "--resume", worker, "--model", Roles.rung("worker", 0).model], prompt: prompt, log: runs + "/" + name + "-\(task).log", env: Roles.rung("worker", 0).env) {
				put(file, "status", "doing")
				found = "worker resumed, pid \(pid)"
			}
		}
		found = found.isEmpty ? (task == nil ? "kept on the question" : "kept on the task") : found
		store.exec("UPDATE questions SET delivered = ? WHERE project_id = ? AND id = ?", [found, project, id])
		recorded(store, "question", id)
		return found
	}

	static func answer(_ given: [String]) -> Int32 {
		let ends = ["withdrawn", "done", "dismissed", "deleted"]
		let outcome = ends.first { given.contains("--" + $0) }
		let args = given.filter { !ends.map { "--" + $0 }.contains($0) }
		guard args.count >= (outcome == nil ? 3 : 2) else { return Base.fail("usage: slybar tasks answer <id|session> <Q<n>|T<n>|D<n>> <words> [--withdrawn|--done|--dismissed|--deleted]; --withdrawn closes a question that no longer needs an answer, --done and --dismissed close a todo, --done lets a decision stand, --deleted is the user's delete", 2) }
		guard let store = store() else { return missing(args[0]) }
		let file = find(args[0])
		guard file != nil || !store.rows("SELECT 1 FROM questions WHERE project_id = ? AND task_id IS NULL AND session = ? LIMIT 1", [project, args[0]]).isEmpty else { return missing(args[0]) }
		let said = args.dropFirst(2).joined(separator: " ")
		let words = said.isEmpty ? outcome ?? "" : said
		let by = Base.env["SLYCBAR_FROM"] == "slyed" ? "user" : agent
		let kind = file == nil ? "session " : "task "
		guard let id = reply(store, file.map(row), args[0], args[1], words, by: by, outcome: outcome) else {
			Base.say(kind + "\(args[0]): \(args[1]) is not open")
			return 3
		}
		let went = by == "user" && outcome != "withdrawn" ? deliver(store, id, words, outcome) : ""
		Base.say(kind + "\(args[0]): \(args[1]) " + (outcome ?? "answered") + (went.isEmpty ? "" : ", " + went))
		return 0
	}

	static func open(_ store: Store, _ session: String, _ label: String) -> (task: Int?, session: String)? {
		for scope in [session, ""] {
			if let found = store.rows("SELECT task_id, session, asked_at FROM questions WHERE project_id = ? AND label = ? AND answer IS NULL AND (? = '' OR session = ?) ORDER BY 3 DESC LIMIT 1", [project, label, scope, scope]).first {
				return (found.has(0) ? found.int(0) : nil, found.text(1))
			}
		}
		return nil
	}

	static func asking(_ every: [String]) -> [(label: String, point: String, text: String, context: String)] {
		guard let end = every.lastIndex(where: { $0.firstMatch(of: #/^\s*\**Questions\**\s*$/#) != nil }) else { return [] }
		return every[(end + 1)...].compactMap { line in
			guard let found = line.firstMatch(of: #/^\s*\**(Q\d+)\**[,:.]?\s*(?:on\s+([^:]{1,80}):)?\s*(.+)$/#) else { return nil }
			let point = found.2.map(String.init) ?? ""
			let text = String(found.3).trimmingCharacters(in: CharacterSet(charactersIn: " \t*"))
			guard text.count >= 8 else { return nil }
			return (String(found.1), point, text, context(every[..<end], point))
		}
	}

	static func context(_ above: ArraySlice<String>, _ point: String) -> String {
		let span = #/(\d+)(?:\s*(?:to|through|[-–—])\s*(\d+))?/#
		let named = point.matches(of: span)
		guard !named.isEmpty, point.replacing(span, with: "").replacing(#/\band\b|[\s,&+]/#, with: "").isEmpty else { return "" }
		var held: [Int: (header: String, text: String)] = [:]
		var header = ""
		var open: Int?
		for line in above {
			if let bold = line.firstMatch(of: #/^\s*\*\*(.+?)\*\*:?\s*$/#) {
				header = String(bold.1)
				open = nil
			} else if let item = line.firstMatch(of: #/^\s*(\d+)[.)]\s+(.+)$/#), let number = Int(item.1) {
				open = number
				held[number] = (header, String(item.2).trimmingCharacters(in: .whitespaces))
			} else if let number = open, !line.trimmingCharacters(in: .whitespaces).isEmpty {
				held[number]?.text += " " + line.trimmingCharacters(in: .whitespaces)
			} else {
				open = nil
			}
		}
		var out: [String] = []
		var under = ""
		var seen: Set<Int> = []
		for match in named {
			let from = Int(match.1) ?? 0
			let to = match.2.flatMap { Int($0) } ?? from
			for number in from...max(from, min(to, from + 50)) where seen.insert(number).inserted {
				guard let kept = held[number] else { continue }
				if kept.header != under {
					under = kept.header
					if !under.isEmpty { out.append("**" + under + "**") }
				}
				out.append("\(number). " + kept.text)
			}
		}
		return out.joined(separator: "\n")
	}

	static func heard(_ said: String, _ session: String, _ turn: String) {
		guard !main.isEmpty, !session.isEmpty, let store = store() else { return }
		let every = said.components(separatedBy: "\n")
		var added = 0
		for (label, point, text, context) in asking(every) {
			guard text.count >= 20, text.contains("?") else { continue }
			let same = store.rows("SELECT text, answer IS NULL, task_id FROM questions WHERE project_id = ? AND session = ? AND label = ?", [project, session, label])
			guard same.isEmpty || (same.allSatisfy { $0.int(1) == 1 } && !same.contains { $0.text(0) == text }) else { continue }
			guard store.rows("SELECT 1 FROM questions WHERE project_id = ? AND label = ? AND answer IS NULL AND lower(trim(text)) = lower(trim(?))", [project, label, text]).isEmpty else { continue }
			guard (prior(store, text).first?.score ?? 0) < 0.85 else { continue }
			let named = (point + " " + text).matches(of: #/#(\d+)/#).map { String($0.1) }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.compactMap(find).filter { store.rows("SELECT 1 FROM questions WHERE project_id = ? AND task_id = ? AND label = ? AND NOT (session = ? AND answer IS NULL)", [project, row($0), label, session]).isEmpty }
			if !same.isEmpty {
				for held in same {
					question(held.has(2) ? find(String(held.int(2))) : nil, text, "", "text", [], label: label, session: session, point: point, context: context, turn: turn)
				}
			} else if !named.isEmpty {
				for file in named {
					question(file, text, "", "text", [], label: label, session: session, point: point, context: context, turn: turn)
				}
			} else {
				question(nil, text, "", "text", [], label: label, session: session, point: point, context: context, turn: turn)
			}
			added += 1
		}
		if added > 0, Consent.allows(main, "tasks") {
			_ = questions([], quiet: true)
		}
		for held in store.rows("SELECT task_id, label FROM questions WHERE project_id = ? AND session = ? AND answer = 'you decide' AND answered_by = 'session'", [project, session]) {
			let label = held.text(1)
			guard let decided = every.first(where: { $0.range(of: "\\b" + label + "\\b", options: .regularExpression) != nil && !$0.trimmingCharacters(in: .whitespaces).hasSuffix("?") })?.trimmingCharacters(in: .whitespaces) else { continue }
			let words = "you decide; decided: " + decided
			if held.has(0) {
				store.exec("UPDATE questions SET answer = ? WHERE project_id = ? AND task_id = ? AND label = ? AND answer = 'you decide'", [words, project, held.int(0), label])
			} else {
				store.exec("UPDATE questions SET answer = ? WHERE project_id = ? AND task_id IS NULL AND session = ? AND label = ? AND answer = 'you decide'", [words, project, session, label])
			}
			for question in store.rows("SELECT id FROM questions WHERE project_id = ? AND label = ? AND answer = ?", [project, label, words]) {
				recorded(store, "question", question.int(0))
			}
		}
	}

	static func points() -> Int32 {
		guard let store = store() else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		let logs = Memory.transcripts()
		var read: [String: [(prompt: String, prev: String, reply: String, uuid: String)]] = [:]
		var filled = 0
		var bare = 0
		var lost = 0
		for held in store.rows("SELECT id, session, label, text FROM questions WHERE answer IS NULL AND point != '' AND turn = '' ORDER BY id") {
			guard let log = logs[held.text(1)] else {
				lost += 1
				continue
			}
			if read[log] == nil { read[log] = Memory.turns(log, tail: false) }
			var found: (uuid: String, context: String)?
			for turn in read[log] ?? [] {
				if let one = asking(turn.reply.components(separatedBy: "\n")).first(where: { $0.label == held.text(2) && $0.text == held.text(3) }) {
					found = (turn.uuid, one.context)
				}
			}
			guard let found else {
				lost += 1
				continue
			}
			store.exec("UPDATE questions SET context = ?, turn = ? WHERE id = ?", [found.context, found.uuid, held.int(0)])
			recorded(store, "question", held.int(0))
			if found.context.isEmpty { bare += 1 } else { filled += 1 }
		}
		Base.say("points: \(filled) filled, \(lost) not found" + (bare > 0 ? ", \(bare) found their reply without the points it names" : ""))
		return 0
	}

	static let refused = "permission to use .{0,300}denied|hook.{0,60}(blocking error|blocked|denied|refused)|blocked by .{0,60}hook|denied by .{0,60}(permission|classifier|hook|rule|policy)|classifier.{0,80}(denied|blocked|refused)"

	static func gated(_ tool: String, _ fields: Json, _ error: String, _ session: String) {
		guard !main.isEmpty, !session.isEmpty, tool == "Bash", let command = fields["command"] as? String, !command.isEmpty, error.range(of: refused, options: [.regularExpression, .caseInsensitive]) != nil, let store = store() else { return }
		guard store.rows("SELECT 1 FROM questions WHERE project_id = ? AND shape = 'todo' AND answer IS NULL AND session = ? AND command = ?", [project, session, command]).isEmpty else { return }
		let described = (fields["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
		let text = String((described.isEmpty ? "Run by hand: " + (command.components(separatedBy: "\n").first ?? command) : described).prefix(120))
		let link = error.firstMatch(of: #/https?:\/\/[^\s)>"']+/#).map { String($0.0) } ?? ""
		question(nil, text, String((error.components(separatedBy: "\n").first ?? "").prefix(200)), "todo", [], session: session, command: command, link: link)
		_ = questions([], quiet: true)
	}

	static func told(_ typed: String, _ session: String) {
		let prompt = typed.replacing(#/(?s)<(agent-message|task-notification|cross-session-message|system-reminder)\b.*?<\/\1>/#, with: "")
		guard !main.isEmpty, !session.isEmpty, let store = store() else { return }
		let marks = prompt.matches(of: #/(?i)\bq(\d+)\b[,:.]?/#)
		var named: Set<String> = []
		for (at, mark) in marks.enumerated() {
			let label = "Q" + String(mark.1)
			let end = at + 1 < marks.count ? marks[at + 1].range.lowerBound : prompt.endIndex
			let words = String(prompt[mark.range.upperBound..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
			guard !words.isEmpty, let found = open(store, session, label) else { continue }
			if reply(store, found.task, found.session, label, words, by: "user") != nil { named.insert(label) }
		}
		guard prompt.range(of: "\\byou decide\\b", options: [.regularExpression, .caseInsensitive]) != nil else { return }
		for held in store.rows("SELECT task_id, label FROM questions WHERE project_id = ? AND session = ? AND answer IS NULL", [project, session]) where !named.contains(held.text(1)) {
			reply(store, held.has(0) ? held.int(0) : nil, session, held.text(1), "you decide", by: "session")
		}
	}

	static func flowing(_ session: String) -> String {
		"""
		Work moves through the slycbar mcp. An order for new work goes to the mcp tool plan: slycbar runs plan mode and puts the plan before the user in Slyed, and the approved plan is run by the mcp tool run. take, tree and serve are not driven by hand for new work.
		A question to the user is never written in the reply. Every question goes through the mcp tool ask, with its Q<n> label, a sentence that stands on its own, why it is asked in one line, three options, a one-line summary and what was not checked. The sentence says what the question is about, with the names, values or files it concerns, so someone who has not read the reply can answer it, and never names its task: the task is the id the question is asked on, and Slyed shows it from there. slycbar puts it before the user in Slyed; the reply names only the label and that the question is in Slyed. When the user says you decide, record what you decided with the mcp tool answer, with the id \(session.isEmpty ? "of this session" : session), the Q<n> label and the decision. A question you asked that later work settled is closed with the mcp tool answer and outcome withdrawn, never left open. A step the user has to do by hand, because a hook or the permission check refused it, is recorded with the mcp tool ask, shape todo, a T<n> label, the exact command or the link, and what the step does in a few words; the user ticks it off in Slyed, or you close it with the mcp tool answer and outcome done. A choice you made on the user's you decide is recorded as a decision with the mcp tool ask, shape decision, a D<n> label and what you decided; it does not block you, and the user sees it in Slyed and may correct it.
		"""
	}

	static func listed(_ store: Store, _ root: String) -> [Json] {
		guard let project = Index.project(store, root) else { return [] }
		let name = (root as NSString).lastPathComponent
		var asked: [(key: String, row: Json)] = []
		let since = ISO8601DateFormatter().string(from: Date(timeIntervalSinceNow: -14 * 86400))
		func key(_ label: String, _ text: String) -> String {
			label + "\u{1F}" + text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
		}
		func state(_ answer: String, _ skipped: Bool) -> String {
			answer.isEmpty ? (skipped ? "skipped" : "pending") : "answered"
		}
		for open in store.rows("SELECT q.task_id, q.label, q.text, q.why, q.shape, q.choices, coalesce(q.answer, ''), q.point, coalesce(q.options, ''), coalesce(q.summary, ''), coalesce(q.unchecked, ''), q.session, q.asked_by, q.asked_at, q.command, q.link, coalesce(q.outcome, ''), coalesce(q.delivered, ''), q.context, q.turn, t.type, t.domain, t.title, q.skipped_at FROM questions q JOIN tasks t ON t.project_id = q.project_id AND t.id = q.task_id WHERE q.project_id = ? AND (q.answer IS NULL OR (q.answered_at >= ? AND coalesce(q.outcome, '') NOT IN ('withdrawn', 'dismissed', 'deleted'))) ORDER BY q.answer IS NOT NULL, q.task_id, q.id", [project, since]) {
			asked.append((key(open.text(1), open.text(2)), ["label": open.text(1), "task": String(open.int(0)), "kind": open.text(20), "domain": open.text(21), "title": open.text(22), "text": open.text(2), "point": open.text(7), "context": open.text(18), "turn": open.text(19), "why": open.text(3), "shape": open.text(4), "choices": open.text(5).split(separator: "|").map(String.init), "status": state(open.text(6), open.has(23)), "answer": open.text(6), "options": open.text(8).split(separator: "\n").map(String.init), "summary": open.text(9), "unchecked": open.text(10).split(separator: "\n").map(String.init), "project": name, "session": open.text(11).isEmpty ? Tasks.edges(project, open.int(0), "session").first ?? "" : open.text(11), "agent": open.text(12), "at": open.text(13), "command": open.text(14), "link": open.text(15), "outcome": open.text(16), "delivered": open.text(17)]))
		}
		for open in store.rows("SELECT session, label, text, point, coalesce(answer, ''), asked_at, coalesce(options, ''), coalesce(summary, ''), coalesce(unchecked, ''), shape, choices, command, link, coalesce(outcome, ''), coalesce(delivered, ''), context, turn, skipped_at FROM questions WHERE project_id = ? AND task_id IS NULL AND (answer IS NULL OR (answered_at >= ? AND coalesce(outcome, '') NOT IN ('withdrawn', 'dismissed', 'deleted'))) ORDER BY answer IS NOT NULL, asked_at, id", [project, since]) {
			asked.append((key(open.text(1), open.text(2)), ["label": open.text(1), "task": open.text(0), "kind": "session", "domain": "", "title": "asked in the chat " + String(open.text(5).prefix(10)), "text": open.text(2), "point": open.text(3), "context": open.text(15), "turn": open.text(16), "why": "", "shape": open.text(9), "choices": open.text(10).split(separator: "|").map(String.init), "status": state(open.text(4), open.has(17)), "answer": open.text(4), "options": open.text(6).split(separator: "\n").map(String.init), "summary": open.text(7), "unchecked": open.text(8).split(separator: "\n").map(String.init), "project": name, "session": open.text(0), "agent": "", "at": open.text(5), "command": open.text(11), "link": open.text(12), "outcome": open.text(13), "delivered": open.text(14)]))
		}
		asked.sort { ($0.row["status"] as? String == "answered" ? 1 : 0) < ($1.row["status"] as? String == "answered" ? 1 : 0) }
		var seen: Set<String> = []
		return asked.filter { seen.insert($0.key).inserted }.map(\.row)
	}

	static func questions(_ args: [String], quiet: Bool = false) -> Int32 {
		switch args.first ?? "" {
		case "status", "wait":
			if args.first == "wait", args.count > 1, !(1...longest).contains(Int(args[1]) ?? 0) { return Base.fail("questions wait: seconds is a whole number from 1 to \(longest), 600 by default", 2) }
			guard let store = store(), let id = store.rows("SELECT id FROM reviews WHERE kind = 'questions' AND dir = ?", [main]).first?.int(0) ?? Review.sheet(store, main, Review.session()["sessionId"] as? String ?? "") else { return Base.fail("tasks: the questions review was not stored", 4) }
			return Review.review([String(id)] + args)
		case "":
			let asked = store().map { listed($0, main) } ?? []
			guard asked.contains(where: { $0["status"] as? String == "pending" }) else {
				if !quiet { Base.say("no open questions on \(name)") }
				return 3
			}
			guard let store = store(), let id = Review.sheet(store, main, Review.session()["sessionId"] as? String ?? "") else { return Base.fail("tasks: the questions review was not stored", 4) }
			guard Review.show(id) == 0 else { return quiet ? 1 : Base.fail("Slyed did not open the questions") }
			if !quiet { Base.say("\(asked.filter { $0["status"] as? String == "pending" }.count) open and \(asked.filter { $0["status"] as? String == "answered" }.count) answered questions on \(name), review \(id)") }
			return 0
		default:
			return Base.fail(usage, 2)
		}
	}

	static func ready() -> Int32 {
		git(["fetch", "-q", "origin", "main"])
		guard exists(dev) else {
			Base.say("branch: \(dev) does not exist, nothing is merged into it")
			return 2
		}
		let shown = facts["images"] as? [String] ?? []
		let runs = Index.graph().map { Roles.runs($0, project) } ?? []
		var lacking = false
		var closes: [String] = []
		var count = 0
		for file in files() {
			let id = get(file, "id")
			let state = get(file, "status")
			if state == "testing" {
				Base.say("task \(id): in testing, the complete suites have not passed for it")
				lacking = true
				count += 1
				continue
			}
			let work = get(file, "tree")
			guard state == "done", !work.isEmpty, pull(file).isEmpty else { continue }
			let number = get(file, "github").isEmpty ? "" : issue(file)
			count += 1
			if git(["merge-base", "--is-ancestor", work, dev]).code != 0 {
				Base.say("task \(id): \(work) is not merged into \(dev) at its newest commit")
				lacking = true
			}
			for line in Ledger.stale(row(file), dev) {
				Base.say("task \(id): " + line)
				lacking = true
			}
			let result = (store()?.rows("SELECT body FROM task_sections WHERE project_id = ? AND task_id = ? AND heading = 'Result'", [project, row(file)]) ?? []).map { $0.text(0) }
			let looped = runs.last { $0.task == id && $0.role == "reviewer" }?.outcome == "pass" && !(Index.graph()?.rows("SELECT 1 FROM edges WHERE project = $1::int AND source_kind = 'task' AND source = $2::text AND rel = 'landed in' AND target_kind = 'commit' LIMIT 1", [project, row(file)]) ?? []).isEmpty
			if result.isEmpty, !looped {
				Base.say("task \(id): no Result section in the store")
				lacking = true
			}
			if !local, !looped, !result.contains(where: { $0.components(separatedBy: "\n").contains { $0.hasPrefix("served: ") } }) {
				Base.say("task \(id): no served: line from the tester in its Result section")
				lacking = true
			}
			let base = get(file, "base")
			if !shown.isEmpty, items(file, "images").isEmpty, !git(["diff", "--name-only", base.isEmpty ? "origin/main" : base, work, "--"] + shown).out.isEmpty {
				Base.say("task \(id): touches \(shown.joined(separator: " ")) and holds no image, slybar design add <file> --board screens, then slybar tasks put \(id) images [<image id>]")
				lacking = true
			}
			if !local, number.isEmpty {
				Base.say("task \(id): no issue, the sync has not run for it")
				lacking = true
			} else if !number.isEmpty {
				closes.append("Closes #" + number)
			}
			Base.say("task \(id): \(get(file, "title"))")
		}
		if count == 0 {
			Base.say("no task is done and waiting for a pull request")
			return 2
		}
		if !lacking, !gating.isEmpty {
			let said = suite(git(["rev-parse", dev]).out)
			if !said.isEmpty {
				Base.say(said)
				lacking = true
			}
		}
		if lacking {
			Base.say("not ready")
			return 3
		}
		Base.say("ready: \(dev)" + (local ? ", every done task merged" : ", \(git(["rev-list", "--count", "origin/main.." + dev]).out) commits over origin/main"))
		closes.forEach(Base.say)
		return 0
	}

	static func land(_ args: [String]) -> Int32 {
		guard let id = args.first else { return Base.fail(usage, 2) }
		guard let file = find(id) else { return missing(id) }
		let branch = get(file, "tree")
		let tree = branch.isEmpty ? "" : checkout(branch)
		git(["fetch", "-q", "origin", "main"])
		if !tree.isEmpty, !dirty(tree).isEmpty {
			Base.say("tree: \(tree) has uncommitted changes")
			return 3
		}
		if !branch.isEmpty, exists(branch), git(["rev-list", "--count", "origin/main.." + branch]).out != "0" {
			Base.say("task \(id): \(branch) has commits that are not on origin/main, push main first")
			return 4
		}
		let waiting = Loop.stage(file, Index.graph().map { Roles.runs($0, project) } ?? []).name == "land"
		let stale = Ledger.stale(row(file), "origin/main")
		if !stale.isEmpty {
			stale.forEach { Base.say("task \(id): " + $0) }
			Base.say("task \(id): not landed, covered code changed without a recheck")
			return 3
		}
		let said = suite(git(["rev-parse", "origin/main"]).out)
		if !said.isEmpty {
			Base.say("task \(id): not landed, \(said)")
			return 4
		}
		if !tree.isEmpty {
			git(["worktree", "remove", tree])
			Base.say("tree: \(tree) removed")
		}
		if !branch.isEmpty {
			if exists(branch) {
				git(["branch", "-q", "-D", branch])
			}
			git(["push", "-q", "origin", "--delete", branch])
		}
		landed(file, [id])
		put(file, "tree", "")
		put(file, "session", "")
		put(file, "status", "done")
		if waiting { ProcessReview.closed(file, landing: true) }
		Base.say("task \(id): done and landed, \(branch.isEmpty ? "no branch" : branch) removed")
		Base.say("main: " + git(["log", "--oneline", "-1", "origin/main"]).out)
		return 0
	}

	static func close(_ given: [String]) -> Int32 {
		let apply = given.contains("--apply")
		let args = given.filter { $0 != "--apply" }
		let mode = args.first ?? "stop"
		guard args.count <= 1, ["stop", "remove", "keep"].contains(mode) else { return Base.fail("usage: slybar tasks close [stop|remove|keep] [--apply]", 2) }
		Base.say(apply ? "close: applied" : "close: preview, nothing is changed; --apply does it")
		Base.say("trees")
		let owners = byTree()
		for tree in trees() where tree.path != main {
			let short = (tree.path as NSString).lastPathComponent
			if !dirty(tree.path).isEmpty {
				Base.say("  \(short): uncommitted changes, kept")
				continue
			}
			let held = owners[tree.branch] ?? []
			if let open = held.last(where: { get($0, "status") != "done" }) {
				Base.say("  \(short): task \(get(open, "id")) is \(get(open, "status")), kept")
				continue
			}
			if held.isEmpty {
				Base.say("  \(short): task unknown, kept")
				continue
			}
			if apply { git(["worktree", "remove", tree.path]) }
			Base.say("  \(short): \(apply ? "removed" : "would be removed"), \(tree.branch) stays")
		}
		Base.say("branches")
		let named = Set(owners.keys)
		var swept = 0
		for branch in git(["for-each-ref", "--format=%(refname:short)", "refs/heads/feat", "refs/heads/fix"]).out.split(separator: "\n").map(String.init) where named.contains(branch) {
			let held = owners[branch] ?? []
			let tree = checkout(branch)
			guard held.allSatisfy({ get($0, "status") == "done" }), git(["rev-list", "--count", dev + ".." + branch]).out == "0", tree.isEmpty || !apply && dirty(tree).isEmpty else { continue }
			if apply { git(["branch", "-q", "-d", branch]) }
			Base.say("  \(branch): \(apply ? "deleted" : "would be deleted"), every task of it done and wholly on \(dev)")
			swept += 1
		}
		if swept == 0 { Base.say("  none to delete") }
		Base.say("stack")
		if mode == "keep" {
			Base.say("  left as it is")
			return 0
		}
		let pids = stack()
		if apply { pids.forEach(interrupt) }
		Base.say(pids.isEmpty ? "  \(serving) was not running in \(name)" : "  \(serving) \(apply ? "stopped" : "would be stopped") in \(name)")
		Base.say(mode)
		for command in facts[mode] as? [String] ?? [] {
			if apply { shell(command, main) }
			Base.say("  " + (apply ? "" : "would run ") + command)
		}
		return 0
	}

	static func rebranch(_ args: [String]) -> Int32 {
		guard args.count == 2 else { return Base.fail(usage, 2) }
		guard let file = find(args[0]) else { return missing(args[0]) }
		let old = get(file, "tree")
		let fresh = (old.split(separator: "/").first.map(String.init) ?? "feat") + "/" + args[1] + "-" + slug(file)
		guard old != fresh else { return 0 }
		if git(["ls-remote", "--exit-code", "--heads", "origin", old]).code == 0 {
			Base.say("task \(get(file, "id")): \(old) is on origin and keeps its name")
			return 0
		}
		if exists(old) {
			git(["branch", "-m", old, fresh])
		}
		put(file, "tree", fresh)
		Base.say("task \(get(file, "id")): branch \(fresh)")
		return 0
	}

	static func showBoard() -> Int32 {
		due()
		let focus = kept("focus")
		Base.say("focus: " + focus)
		Base.say("tasks")
		let branches = heads()
		func row(_ file: String) {
			let number = get(file, "github").isEmpty ? "" : issue(file)
			let pr = pull(file)
			let domain = get(file, "domain")
			let branch = get(file, "tree")
			Base.say("  \(get(file, "id"))\t\(get(file, "type"))\t\(domain.isEmpty ? "no domain" : domain)\t\(get(file, "status"))\t\(get(file, "title"))\t\(branches.contains(branch) || !get(file, "base").isEmpty ? branch : "")" + (local ? "" : "\t\(number.isEmpty ? "not synced" : "issue " + number)\t\(pr.isEmpty ? "no PR" : "PR " + pr)"))
		}
		let open = queue(focus).map(\.file)
		let merged = files(status: ["done"]).filter { !get($0, "tree").isEmpty }
		(open + merged).forEach(row)
		if open.isEmpty, merged.isEmpty {
			Base.say("  none")
		}
		Base.say("trees")
		for tree in trees() where tree.path != main {
			let ahead = git(["rev-list", "--count", dev + ".." + tree.branch])
			Base.say("  \((tree.path as NSString).lastPathComponent)\t\(tree.branch)\t\(ahead.code == 0 ? ahead.out : "0") not on \(dev)\t\(dirty(tree.path).isEmpty ? "clean" : "uncommitted")")
		}
		unneeded()
		Base.say("served")
		let head = git(["rev-parse", "--abbrev-ref", "HEAD"]).out
		if head == dev {
			Base.say("  on \(head), \(git(["rev-list", "--count", "origin/main..HEAD"]).out) commits over origin/main")
			let merges = git(["log", "--merges", "--format=  %s", "origin/main..HEAD"]).out
			if !merges.isEmpty {
				Base.say("  " + merges)
			}
		} else {
			Base.say("  on \(head), not on \(dev)")
		}
		Base.say("  \(serving) is \(stack().isEmpty ? "not running" : "running") in \(name)")
		Base.say("main")
		git(["fetch", "-q", "origin", "main"])
		Base.say("  " + git(["log", "--oneline", "-1", dev]).out)
		return 0
	}

	static func front(_ text: String) -> (fields: [(key: String, value: String)], body: String) {
		let lines = text.components(separatedBy: "\n")
		guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return ([], text) }
		var fields: [(key: String, value: String)] = []
		for line in lines[1..<end] {
			if line.hasPrefix(" ") || line.hasPrefix("-"), !fields.isEmpty {
				fields[fields.count - 1].value += (fields[fields.count - 1].value.isEmpty ? "" : "\n") + line
			} else if let colon = line.firstIndex(of: ":") {
				fields.append((String(line[..<colon]), String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)))
			}
		}
		return (fields, lines[(end + 1)...].joined(separator: "\n"))
	}

	static func sectioned(_ task: Int, _ heading: String, _ body: String, by: String) {
		store()?.exec("INSERT INTO task_sections (project_id, task_id, heading, body, agent, at) VALUES (?, ?, ?, ?, ?, ?)", [project, task, heading, body, by, stamp()])
		let revision = revise(task, "section", nil, heading, by: by)
		if heading == "Criteria", let file = find(String(task)) { changed(file, revision, "the criteria were written") }
	}

	static func section(_ args: [String]) -> Int32 {
		guard args.count >= 2 else { return Base.fail("usage: slybar tasks section <id> <heading> with the section read from stdin, or printed when stdin is a terminal", 2) }
		guard let file = find(args[0]) else { return missing(args[0]) }
		let heading = args.dropFirst().joined(separator: " ")
		if isatty(0) == 1 {
			guard let held = store()?.rows("SELECT body FROM task_sections WHERE project_id = ? AND task_id = ? AND heading = ? ORDER BY id DESC LIMIT 1", [project, row(file), heading]).first else { return Base.fail("section: task \(args[0]) holds no section \(heading)", 1) }
			Base.say(held.text(0))
			return 0
		}
		let body = piped().trimmingCharacters(in: .whitespacesAndNewlines)
		guard !body.isEmpty else { return Base.fail("section: the section is read from stdin and it is empty", 2) }
		sectioned(row(file), heading, body, by: agent)
		Base.say("task \(args[0]): \(heading) written by \(agent)")
		return 0
	}

	static func show(_ args: [String]) -> Int32 {
		guard let id = args.first else { return Base.fail("usage: slybar tasks show <id>", 2) }
		guard let file = find(id), let store = store() else { return missing(id) }
		let task = row(file)
		func list(_ title: String, _ lines: [String]) {
			Base.say(title)
			(lines.isEmpty ? ["  none"] : lines).forEach(Base.say)
		}
		func indent(_ text: String) -> String {
			text.components(separatedBy: "\n").map { "    " + $0 }.joined(separator: "\n")
		}
		let cut = exists(get(file, "tree")) || !get(file, "base").isEmpty
		list("definition", fields.map { "  \($0): \($0 == "tree" && !cut ? "" : get(file, $0))" })
		list("words, " + file, store.rows("SELECT words FROM tasks WHERE project_id = ? AND id = ?", [project, task]).map { indent($0.text(0)) })
		list("questions", store.rows("SELECT label, text, asked_by, asked_at, answer, answered_by, answered_at FROM questions WHERE project_id = ? AND task_id = ? ORDER BY id", [project, task]).map { q in
			"  \(q.text(0))\t\(q.text(2))\t\(q.text(3))\t\(q.text(1))" + (q.has(4) ? "\n    answered by \(q.text(5)) at \(q.text(6)): \(q.text(4))" : "\n    open")
		})
		list("sections", store.rows("SELECT heading, agent, at, body FROM task_sections WHERE project_id = ? AND task_id = ? ORDER BY id", [project, task]).map { "  ## \($0.text(0))\t\($0.text(1))\t\($0.text(2))\n" + indent($0.text(3)) })
		list("notes", store.rows("SELECT n, agent, at, state, commit_sha, line FROM task_notes WHERE project_id = ? AND task_id = ? ORDER BY n", [project, task]).map { "  \($0.int(0))\t\($0.text(1))\t\($0.text(2))\t\($0.text(3))\t\($0.text(4).isEmpty ? "-" : String($0.text(4).prefix(9)))\t\($0.text(5))" })
		list("accepted", store.rows("SELECT who, at, head, reason FROM task_accepts WHERE project_id = ? AND task_id = ? ORDER BY id", [project, task]).map { "  \($0.text(0))\t\($0.text(1))\t\($0.text(2).prefix(9))\t\($0.text(3))" })
		list("properties", store.rows("SELECT p.name, p.commit_sha, p.at, p.says, (SELECT string_agg(path, ' ') FROM task_property_blobs WHERE property_id = p.id) FROM task_properties p WHERE p.project_id = ? AND p.task_id = ? ORDER BY p.id", [project, task]).map { "  \($0.text(0))\t\($0.text(1).prefix(9))\t\($0.text(2))\t\($0.text(3))\t\($0.text(4))" })
		list("changes", store.rows("SELECT id, commit_sha, at, author, path, added, removed, subject FROM task_changes WHERE project_id = ? AND task_id = ? ORDER BY at, id", [project, task]).map { c in
			(["  \(c.text(1).prefix(9))\t\(c.text(2))\t\(c.text(3))\t\(c.text(4))\t+\(c.int(5)) -\(c.int(6))\t\(c.text(7))"] + store.rows("SELECT kind, name, line, end_line FROM task_change_symbols WHERE change_id = ? ORDER BY line", [c.int(0)]).map { "    \($0.text(0)) \($0.text(1))\t\(c.text(4)):\($0.int(2))-\($0.int(3))" }).joined(separator: "\n")
		})
		let graph = Index.graph()
		list("graph", (graph?.rows("SELECT CASE rel WHEN 'changes' THEN 'file' ELSE rel END, target, commit_sha, to_char(at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') FROM edges WHERE project = $1::int AND source_kind = 'task' AND source = $2::text AND rel IN ('parent', 'depends', 'relations', 'changes') ORDER BY 1, 2", [project, task]) ?? []).map { "  \($0.text(0))\t\($0.text(1))\t\($0.text(2).prefix(9))\t\($0.text(3))" })
		list("landed", (graph?.rows("SELECT e.target, coalesce(c.attrs ->> 'subject', ''), coalesce(c.attrs ->> 'at', '') FROM edges e LEFT JOIN nodes c ON c.project = e.project AND c.kind = 'commit' AND c.id = e.target WHERE e.project = $1::int AND e.source_kind = 'task' AND e.source = $2::text AND e.rel = 'landed in' AND e.target_kind = 'commit' ORDER BY e.seq", [project, task]) ?? []).map { "  \($0.text(0).prefix(9))\t\($0.text(2))\t\($0.text(1))" })
		list("revisions", store.rows("SELECT at, agent, key, from_value, to_value FROM task_revisions WHERE project_id = ? AND task_id = ? ORDER BY id", [project, task]).map { "  \($0.text(0))\t\($0.text(1))\t\($0.text(2))\t\($0.has(3) ? $0.text(3) : "-") -> \($0.has(4) ? $0.text(4) : "-")" })
		return 0
	}

	static func globs(_ rule: String) -> [String] {
		let raw = front(Base.read(rule)).fields.first { $0.key == "paths" }?.value ?? ""
		return raw.components(separatedBy: CharacterSet(charactersIn: "[],\n")).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -\"'")) }.filter { !$0.isEmpty }
	}

	static func covers(_ globs: [String], _ path: String) -> Bool {
		globs.contains { $0.hasSuffix("/**") ? path.hasPrefix(String($0.dropLast(2))) : fnmatch($0, path, 0) == 0 }
	}

	static func brief(_ args: [String]) -> Int32 {
		var rest = args
		var role = ""
		if let at = rest.firstIndex(of: "--for"), at + 1 < rest.count {
			role = rest[at + 1] == "task" ? "" : rest[at + 1]
			rest.removeSubrange(at...(at + 1))
		}
		guard let id = rest.first else { return Base.fail("usage: slybar tasks brief <id> [--for <agent>]", 2) }
		guard let file = find(id), let store = store() else { return missing(id) }
		let task = row(file)
		let limit = 8000
		var size = 0
		var full = false
		var heading = ""
		var omitted: [String] = []
		func say(_ line: String, whole: Bool = false) {
			let line = whole || line.count <= 240 ? line : String(line.prefix(239)) + "…"
			if !line.hasPrefix(" ") { heading = line.split(whereSeparator: { ",\t".contains($0) }).first.map(String.init) ?? line }
			guard !full, size + line.utf8.count + 1 <= limit else {
				full = true
				if !omitted.contains(heading) { omitted.append(heading) }
				return
			}
			Base.say(line)
			size += line.utf8.count + 1
		}
		func first(_ text: String) -> String {
			text.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }?.trimmingCharacters(in: .whitespaces) ?? ""
		}
		func marks(_ count: Int) -> String {
			count == 0 ? "NULL" : Array(repeating: "?", count: count).joined(separator: ", ")
		}
		let words = store.rows("SELECT words FROM tasks WHERE project_id = ? AND id = ?", [project, task]).first?.text(0) ?? ""
		let asked = store.rows("SELECT label, text, answer, context FROM questions WHERE project_id = ? AND task_id = ? AND coalesce(outcome, '') NOT IN ('withdrawn', 'dismissed', 'deleted') ORDER BY answer IS NOT NULL, id", [project, task])
		let sections = store.rows("SELECT heading, body, agent FROM task_sections WHERE project_id = ? AND task_id = ? ORDER BY id", [project, task])
		let text = ([get(file, "title"), words] + asked.filter { $0.has(2) }.flatMap { [$0.text(1), $0.text(2)] }).joined(separator: "\n")
		var tokens: [String] = []
		for raw in (text + "\n" + sections.filter { $0.text(0).hasPrefix("Scope") }.map { $0.text(1) }.joined(separator: "\n")).components(separatedBy: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./-:").inverted) {
			let token = (raw.split(separator: ":").first.map(String.init) ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "./-"))
			if token.count >= 3, !tokens.contains(token) { tokens.append(token) }
		}
		let paths = tokens.filter { $0.contains("/") && $0.contains(".") }
		let names = tokens.filter { token in !token.contains("/") && !token.contains(".") && text.contains(token) && (token.contains("_") || zip(token, token.dropFirst()).contains { $0.isLowercase && $1.isUppercase } || (token.first?.isUppercase ?? false) && token.dropFirst().contains { $0.isLowercase } && token.count >= 6) }
		let nouns = Memory.terms(text, 8).filter { noun in !names.contains { $0.lowercased() == noun } && !noun.contains("/") && !noun.contains(".") }
		let declared = items(file, "scope")
		var scope = declared
		func add(_ path: String) {
			if declared.isEmpty, !path.isEmpty, !scope.contains(path) { scope.append(path) }
		}
		var code: [(line: String, path: String)] = []
		store.rows("SELECT path FROM task_changes WHERE project_id = ? AND task_id = ? GROUP BY path ORDER BY count(*) DESC LIMIT 12", [project, task]).forEach { add($0.text(0)) }
		let graph = Boxes.opened(store)
		if let graph {
			Retrieve.index(store, graph, project)
			for hit in Retrieve.ask(graph, project, String(text.prefix(2000)), kinds: ["file", "symbol"], top: 16, seeds: ["task:\(task)"]) {
				guard let at = Retrieve.place(store, project, hit) else { continue }
				code.append(("  \(hit.kind) \(hit.id.components(separatedBy: "#").last ?? hit.id)\t\(at.path)" + (at.line > 0 ? ":\(at.line)" : "") + "\t" + Retrieve.why(hit), at.path))
				if (hit.by["names"] ?? 0) >= 0.8 { add(at.path) }
			}
		}
		let rules = ((try? FileManager.default.contentsOfDirectory(atPath: main + "/.claude/rules")) ?? []).filter { $0.hasSuffix(".md") }.sorted().map { (name: ".claude/rules/" + $0, globs: globs(main + "/.claude/rules/" + $0)) }
		var mine = rules
		var reach: [String] = []
		if !role.isEmpty {
			let defined = Base.read(main + "/.claude/agents/" + role + ".md")
			guard !defined.isEmpty else { return Base.fail("brief: no agent \(role) in .claude/agents", 2) }
			mine = rules.filter { defined.contains(($0.name as NSString).lastPathComponent) }
			reach = mine.flatMap(\.globs)
		}
		let cut = role.isEmpty ? scope : scope.filter { covers(reach, $0) }
		say("task \(id)\t\(get(file, "type"))\t\(get(file, "domain"))\t\(get(file, "status"))\t\(get(file, "tree"))\t\(get(file, "title"))")
		say("base \(get(file, "base").prefix(9))\tgithub \(get(file, "github").isEmpty ? "-" : issue(file))\tparent \(get(file, "parent"))\tdepends \(get(file, "depends"))\trelations \(get(file, "relations"))\tcreated \(get(file, "created_at"))")
		say("commit: one line, no trailer, " + (get(file, "github").isEmpty ? "the subject alone, the task holds no issue" : "#\(issue(file)): <subject>"))
		say(role.isEmpty ? "for: the orchestrator, the whole task" : "for: \(role), \(cut.count) of \(scope.count) scope files, the rules it names")
		if let budget = sized(get(file, "size")) {
			say("budget: " + (["\(budget.turns) turns", budget.model, budget.effort].filter { !$0.isEmpty }.joined(separator: ", ")))
			say("partial: at \(budget.turns * 4 / 5) turns, stop and hand back partial: with what remains")
		} else {
			say("budget: no size, slybar tasks label \(id) <feature|bug|check> <domain> <" + sizes.joined(separator: "|") + ">")
		}
		say("words")
		words.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.forEach { say("  " + $0, whole: true) }
		if let graph {
			Boxes.brief(graph, store, project, task, (limit - size) / 4).forEach { say($0, whole: true) }
		}
		let open = asked.filter { !$0.has(2) }
		if !open.isEmpty {
			say("questions open")
			open.forEach { q in
				say("  \(q.text(0)): \(q.text(1))")
				q.text(3).components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.forEach { say("    " + $0) }
			}
		}
		let settled = asked.filter { $0.has(2) }
		if !settled.isEmpty {
			say("questions answered")
			for q in settled {
				say("  \(q.text(0)) Q: \(q.text(1))")
				q.text(3).components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.forEach { say("    " + $0) }
				say("    A: " + q.text(2))
			}
		}
		let review = sections.filter { $0.text(0).hasPrefix("Review") }
		if !review.isEmpty {
			say("review rejections")
			review.forEach { section in section.text(1).components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.prefix(8).forEach { say("  " + $0, whole: true) } }
		}
		for (name, title) in [("Stopped", "handoff, what the last agent left"), ("Trace", "trace, what the code read showed"), ("Look", "look, the tools to use and where to look"), ("Criteria", "criteria, what the reviewer tests the task against"), ("Revision", "revision, what the project lead changed after the last review")] {
			guard let section = sections.last(where: { $0.text(0) == name }) else { continue }
			say(title)
			section.text(1).components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.forEach { say("  " + $0, whole: true) }
		}
		if ["doing", "review", "testing", "blocked"].contains(get(file, "status")) {
			let results = sections.filter { $0.text(0).hasPrefix("Result") }.map { "  ## \($0.text(0)) by \($0.text(2)): " + first($0.text(1)) } + store.rows("SELECT n, agent, state, line FROM task_notes WHERE project_id = ? AND task_id = ? ORDER BY n DESC LIMIT 3", [project, task]).map { "  report \($0.int(0)) \($0.text(1)) \($0.text(2)): \($0.text(3))" } + store.rows("SELECT ran, status, exit, cause, head, output FROM task_gates WHERE project_id = ? AND task_id = ? ORDER BY id DESC LIMIT 3", [project, task]).map { "  gate \($0.text(1)) exit \($0.int(2)) \($0.text(3)) at \($0.text(4).prefix(9)), \($0.text(0)): " + ($0.text(5).components(separatedBy: "\n").last { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? "") }
			if !results.isEmpty {
				say("results waiting")
				results.forEach { say($0) }
			}
		}
		var landed: [String] = []
		for number in [id] + (get(file, "github").isEmpty ? [] : [issue(file)]) {
			landed += git(["log", "--oneline", "-5", "-E", "--grep", "#\(number)([^0-9]|$)", dev]).out.split(separator: "\n").map(String.init)
		}
		if !cut.isEmpty, !get(file, "created_at").isEmpty {
			landed += git(["log", "--oneline", "-5", "--since=" + get(file, "created_at"), dev, "--"] + cut).out.split(separator: "\n").map(String.init)
		}
		var seen: Set<String> = []
		landed = landed.filter { seen.insert($0).inserted }
		if !landed.isEmpty {
			say("landed")
			landed.prefix(8).forEach { say("  " + $0) }
		}
		say(declared.isEmpty ? "scope, inferred, none declared" : "scope")
		if cut.isEmpty { say("  none found") }
		cut.prefix(12).forEach { say("  " + $0) }
		let planned = store.rows("SELECT path, line, symbol, what FROM task_steps WHERE project_id = ? AND task_id = ? ORDER BY n", [project, task]).filter { role.isEmpty || covers(reach, $0.text(0)) }
		if !planned.isEmpty {
			say("steps")
			planned.forEach { say("  \($0.text(0)):\($0.int(1)) \($0.text(2).isEmpty ? "-" : $0.text(2)) \($0.text(3))") }
		}
		var instructions = rules.filter { rule in mine.contains { $0.name == rule.name } && (rule.globs.isEmpty ? !role.isEmpty : cut.contains { covers(rule.globs, $0) }) }.map(\.name)
		for path in cut {
			var dir = (path as NSString).deletingLastPathComponent
			while true {
				for name in ["AGENTS.md", "CLAUDE.md"] {
					let found = dir.isEmpty ? name : dir + "/" + name
					if !instructions.contains(found), FileManager.default.fileExists(atPath: main + "/" + found) { instructions.append(found) }
				}
				if dir.isEmpty { break }
				dir = (dir as NSString).deletingLastPathComponent
			}
		}
		say("instructions")
		say("  " + (instructions.isEmpty ? "none" : instructions.joined(separator: " ")))
		if get(file, "domain") == "frontend", let spec = Design.spec(store, project, nil) {
			say("design, the chosen spec, slybar design get")
			Design.lines(spec).forEach { say("  " + $0) }
		}
		let shown = role.isEmpty ? code : code.filter { covers(reach, $0.path) }
		say("code, for " + (paths + names + nouns).joined(separator: " "))
		if shown.isEmpty { say("  none in the index") }
		shown.prefix(16).forEach { say($0.line) }
		let touched = store.rows("SELECT c.task_id, c.commit_sha, c.at, c.path, coalesce((SELECT string_agg(d.name, ',') FROM (SELECT DISTINCT name FROM task_change_symbols WHERE change_id = c.id) d), '') FROM task_changes c WHERE c.project_id = ? AND c.task_id != ? AND (c.path IN (\(marks(cut.count))) OR c.id IN (SELECT change_id FROM task_change_symbols WHERE name IN (\(marks(names.count))))) ORDER BY c.at DESC LIMIT 10", [project, task] + cut.map { $0 as Any? } + names.map { $0 as Any? })
		if !touched.isEmpty {
			say("touched before")
			var told: Set<Int> = []
			for c in touched {
				say("  #\(c.int(0)) \(c.text(1).prefix(9)) \(c.text(2).prefix(10)) \(c.text(3))" + (c.text(4).isEmpty ? "" : " " + c.text(4)))
				if told.insert(c.int(0)).inserted, let result = store.rows("SELECT body FROM task_sections WHERE project_id = ? AND task_id = ? AND heading LIKE 'Result%' ORDER BY id DESC LIMIT 1", [project, c.int(0)]).first {
					say("    result: " + first(result.text(0)))
				}
			}
		}
		var related: [(id: Int, why: String)] = []
		for link in graph?.rows("SELECT rel, target FROM edges WHERE project = $1::int AND source_kind = 'task' AND source = $2::text AND target_kind = 'task' AND rel IN ('parent', 'depends', 'relations') UNION SELECT rel, source FROM edges WHERE project = $1::int AND source_kind = 'task' AND target_kind = 'task' AND target = $2::text AND rel IN ('parent', 'depends', 'relations')", [project, task]) ?? [] {
			if let other = Int(link.text(1)), other != task, !related.contains(where: { $0.id == other }) { related.append((other, link.text(0))) }
		}
		if !related.isEmpty {
			say("related")
			for other in related.prefix(6) {
				guard let path = find(String(other.id)) else { continue }
				say("  #\(other.id) \(get(path, "status")) \(get(path, "title"))\t\(other.why)")
				if other.why == "depends" {
					let delivered = store.rows("SELECT DISTINCT path FROM task_changes WHERE project_id = ? AND task_id = ? ORDER BY path LIMIT 8", [project, other.id]).map { $0.text(0) }
					if !delivered.isEmpty { say("    changed " + delivered.joined(separator: " ")) }
				}
				for s in store.rows("SELECT heading, body FROM task_sections WHERE project_id = ? AND task_id = ? ORDER BY heading LIKE 'Result%' DESC, id DESC LIMIT 3", [project, other.id]) {
					say("    ## \(s.text(0)): " + first(s.text(1)))
				}
				for n in store.rows("SELECT n, agent, state, line FROM task_notes WHERE project_id = ? AND task_id = ? ORDER BY n DESC LIMIT 2", [project, other.id]) {
					say("    report \(n.int(0)) \(n.text(1)) \(n.text(2)): \(n.text(3))")
				}
			}
		}
		let recalled = graph.map { Retrieve.ask($0, project, String(text.prefix(2000)), kinds: ["record"], top: 8, seeds: ["task:\(task)"] + cut.map { "file:" + $0 }) } ?? []
		let held = Memory.fetch(store, recalled.compactMap { Int($0.id) })
		let hits = recalled.compactMap { hit in Int(hit.id).flatMap { held[$0] }.flatMap { $0.replaced == nil && ($0.project == nil || $0.project == project) && !Consent.ruled(main, "record", $0.ref, "memory") ? (row: $0, hit: hit) : nil } }
		if !hits.isEmpty {
			say("memory")
			for found in hits {
				say("  [\(Memory.number((found.hit.score * 100).rounded() / 100))] \(found.row.ref) Q " + found.row.q)
				say("    A " + found.row.a)
			}
		}
		let moves = store.rows("SELECT at, agent, key, to_value FROM task_revisions WHERE project_id = ? AND task_id = ? AND key IN ('status', 'gate', 'note', 'question', 'answer', 'section', 'accept') ORDER BY id DESC LIMIT 6", [project, task])
		if !moves.isEmpty {
			say("activity, slybar tasks activity \(id)")
			moves.reversed().forEach { say("  \($0.text(0).prefix(16)) \($0.text(1)) \($0.text(2)) \($0.has(3) ? $0.text(3) : "-")") }
		}
		say("commits")
		for path in cut.prefix(4) {
			let log = git(["log", "-2", "--format=%h %cs %s", dev, "--", path]).out
			guard !log.isEmpty else { continue }
			say("  " + path)
			log.split(separator: "\n").forEach { say("    " + $0) }
		}
		Base.say("brief: \(size) bytes" + (full ? ", cut at \(limit), left out: " + omitted.joined(separator: ", ") : ""))
		return 0
	}

	static func changes(_ file: String, _ revisions: [String], _ from: String) -> Int {
		guard let store = store(), !revisions.isEmpty, !from.isEmpty else { return 0 }
		let task = row(file)
		var count = 0
		for line in git(["log", "--no-merges", "--format=%H%x09%an%x09%aI%x09%s"] + revisions).out.split(separator: "\n") {
			let parts = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
			guard parts.count == 4, store.rows("SELECT 1 FROM task_changes WHERE project_id = ? AND task_id = ? AND commit_sha = ? LIMIT 1", [project, task, parts[0]]).isEmpty else { continue }
			var hunks: [String: [(start: Int, end: Int)]] = [:]
			var path = ""
			for diff in git(["show", "-U0", "--no-renames", "--format=", parts[0]]).out.split(separator: "\n") {
				if diff.hasPrefix("+++ ") {
					path = diff.hasPrefix("+++ b/") ? String(diff.dropFirst(6)) : ""
					continue
				}
				guard diff.hasPrefix("@@ "), !path.isEmpty, let plus = diff.split(separator: " ").dropFirst(2).first, plus.hasPrefix("+") else { continue }
				let span = plus.dropFirst().split(separator: ",").compactMap { Int($0) }
				guard let start = span.first else { continue }
				hunks[path, default: []].append((start, start + max(span.count > 1 ? span[1] : 1, 1) - 1))
			}
			store.transaction {
				for stat in git(["show", "--numstat", "--no-renames", "--format=", parts[0]]).out.split(separator: "\n") {
					let cols = stat.split(separator: "\t", maxSplits: 2).map(String.init)
					guard cols.count == 3 else { continue }
					guard let change = store.rows("INSERT INTO task_changes (project_id, task_id, commit_sha, author, at, subject, path, added, removed) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING RETURNING id", [project, task, parts[0], parts[1], parts[2], parts[3], cols[2], Int(cols[0]) ?? 0, Int(cols[1]) ?? 0]).first?.int(0) else { continue }
					var seen: Set<String> = []
					var symbols: [[Any?]] = []
					for hunk in hunks[cols[2]] ?? [] {
						for found in store.rows("SELECT s.kind, coalesce(s.container || '.', '') || s.name, s.line, s.end_line FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND f.path = ? AND s.kind IN ('function','method','type','const','variable','component') AND s.line <= ? AND s.end_line >= ? ORDER BY s.line", [project, cols[2], hunk.end, hunk.start]) where seen.insert(found.text(1) + ":\(found.int(2))").inserted {
							symbols.append([change, found.text(0), found.text(1), found.int(2), found.int(3)])
						}
					}
					store.many("INSERT INTO task_change_symbols (change_id, kind, name, line, end_line) VALUES (?, ?, ?, ?, ?)", symbols)
					count += 1
				}
			}
		}
		if count > 0 {
			revise(task, "changes", nil, "\(count) changed files from \(from)")
			Trail.solution(store, project, task)
		}
		return count
	}

	static func graph(_ file: String, _ head: String) {
		guard let store = store() else { return }
		let task = row(file)
		let now = stamp()
		let links: [[Any?]] = store.rows("SELECT DISTINCT path FROM task_changes WHERE project_id = ? AND task_id = ?", [project, task]).map { [project, task, "changes", "file", $0.text(0), $0.text(0), head, now] }
		store.transaction {
			store.exec("DELETE FROM links WHERE project_id = ? AND source_kind = 'task' AND source_id = ?", [project, task])
			store.many("INSERT INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at) VALUES (?, 'task', ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING", links)
		}
		Index.graph()?.write(drop: [Drop(project, sourceKind: "task", sources: [task], rels: ["changes"])], add: links.map { GraphEdge(project, "task", task, $0[2] as? String ?? "", $0[3] as? String ?? "", $0[4] as? String ?? "", path: $0[5] as? String ?? "", commit: head, at: now) })
	}

	static func upgrade() -> Int32 {
		guard let store = store(true) else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		var taken = 0
		var held = 0
		var renamed = 0
		for path in legacy(main) {
			let name = (path as NSString).lastPathComponent
			let task = row(name)
			guard store.rows("SELECT 1 FROM tasks WHERE project_id = ? AND id = ?", [project, task]).isEmpty else {
				held += 1
				continue
			}
			let parsed = front(Base.read(path))
			var values = parsed.fields.filter { $0.key != "questions" }
			if let at = values.firstIndex(where: { $0.key == "type" && $0.value == "fix" }) {
				values[at].value = "bug"
				renamed += 1
			}
			if !values.contains(where: { $0.key == "id" }) {
				values.insert(("id", String(task)), at: 0)
			}
			let at = values.first { $0.key == "updated_at" }?.value ?? stamp()
			let open: [(String, String)] = (parsed.fields.first { $0.key == "questions" }?.value ?? "").components(separatedBy: "\n").compactMap { line in
				let item = line.trimmingCharacters(in: .whitespaces)
				guard item.hasPrefix("- ") else { return nil }
				let text = item.dropFirst(2).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
				guard let cut = text.range(of: ": ") else { return nil }
				return (String(text[..<cut.lowerBound]), String(text[cut.upperBound...]))
			}
			var words: [String] = []
			var sections: [(heading: String, lines: [String])] = []
			for line in parsed.body.components(separatedBy: "\n") {
				if line.hasPrefix("## ") {
					sections.append((String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces), []))
				} else if sections.isEmpty {
					words.append(line)
				} else {
					sections[sections.count - 1].lines.append(line)
				}
			}
			var answered: [(label: String, text: String, answer: String)] = []
			for section in sections where section.heading == "Answers" {
				for line in section.lines {
					if line.hasPrefix("- "), let cut = line.range(of: ": ") {
						answered.append((String(line[line.index(line.startIndex, offsetBy: 2)..<cut.lowerBound]), String(line[cut.upperBound...]), ""))
					} else if line.hasPrefix("  "), !answered.isEmpty {
						let last = answered.count - 1
						answered[last].answer += (answered[last].answer.isEmpty ? "" : "\n") + line.trimmingCharacters(in: .whitespaces)
					}
				}
			}
			let kept = sections.filter { $0.heading != "Answers" || answered.isEmpty }
			let notes = ((try? FileManager.default.contentsOfDirectory(atPath: board + "/\(task)/reports")) ?? []).compactMap { entry -> [Any?]? in
				guard entry.hasSuffix(".md"), let n = Int(entry.dropLast(3)) else { return nil }
				let note = front(Base.read(board + "/\(task)/reports/" + entry))
				func field(_ key: String) -> String { note.fields.first { $0.key == key }?.value ?? "" }
				return [project, task, n, field("agent"), field("state"), field("commit"), field("line"), note.body.trimmingCharacters(in: .whitespacesAndNewlines), field("time")]
			}
			let inserted = columns.filter { column in column != "id" && column != "created_at" && values.contains { $0.key == column } }
			store.transaction {
				store.exec("INSERT INTO tasks (project_id, id, slug, words, created_at\(inserted.map { ", " + $0 }.joined())) VALUES (?, ?, ?, ?, ?\(inserted.map { _ in ", ?" }.joined()))", [project, task, slug((name as NSString).deletingPathExtension), words.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), values.first { $0.key == "created_at" }?.value ?? at] + inserted.map { column in (values.first { $0.key == column }?.value ?? "") as Any? })
				store.many("INSERT INTO questions (project_id, task_id, label, text, asked_by, asked_at) VALUES (?, ?, ?, ?, 'upgrade', ?)", open.map { [project, task, $0.0, $0.1, at] })
				store.many("INSERT INTO questions (project_id, task_id, label, text, asked_by, asked_at, answer, answered_by, answered_at) VALUES (?, ?, ?, ?, 'upgrade', ?, ?, 'upgrade', ?)", answered.map { [project, task, $0.label, $0.text, at, $0.answer, at] })
				store.many("INSERT INTO task_sections (project_id, task_id, heading, body, agent, at) VALUES (?, ?, ?, ?, 'upgrade', ?)", kept.map { [project, task, $0.heading, $0.lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), at] })
				store.many("INSERT INTO task_notes (project_id, task_id, n, agent, state, commit_sha, line, body, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", notes)
			}
			forget()
			related(project, task, Dictionary(values.map { ($0.key, $0.value) }, uniquingKeysWith: { $1 }))
			revise(task, "upgrade", nil, name, by: "upgrade")
			taken += 1
		}
		for file in files() where get(file, "type") == "fix" {
			put(file, "type", "bug")
			renamed += 1
		}
		Base.say("store: \(store.path)")
		Base.say("taken: \(taken) task files into the store, \(held) were already there; the files are left as they are")
		var bare: [String] = []
		for file in files() {
			if get(file, "status") != "done", get(file, "domain").isEmpty {
				bare.append("  \(get(file, "id"))\t\(get(file, "type"))\t\(get(file, "title"))")
			}
		}
		Base.say("kind: \(renamed) tasks moved from fix to bug in the store")
		Base.say("no domain: \(bare.count) open, each takes slybar tasks label <id> <feature|bug|check> <domain>")
		bare.forEach(Base.say)
		return backfill()
	}

	static func merged(_ subject: String) -> String? {
		for lead in ["Merge branch '", "Merge remote-tracking branch 'origin/"] where subject.hasPrefix(lead) {
			return subject.dropFirst(lead.count).split(separator: "'", maxSplits: 1).first.map(String.init)
		}
		guard subject.hasPrefix("Merge pull request #"), let from = subject.range(of: " from ") else { return nil }
		let source = subject[from.upperBound...].split(separator: " ", maxSplits: 1).first ?? ""
		return source.split(separator: "/", maxSplits: 1).dropFirst().first.map(String.init)
	}

	static func backfill() -> Int32 {
		guard let store = store() else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		let empty = files().filter { store.rows("SELECT 1 FROM task_changes WHERE project_id = ? AND task_id = ? LIMIT 1", [project, row($0)]).isEmpty }
		guard !empty.isEmpty else {
			Base.say("backfill: every task holds change records")
			return 0
		}
		var merges: [String: [(String, String)]] = [:]
		for line in git(["log", "--merges", "--format=%P%x09%s", dev]).out.split(separator: "\n") {
			let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
			let parents = (parts.first ?? "").split(separator: " ").map(String.init)
			guard parts.count == 2, parents.count >= 2, let branch = merged(parts[1]) else { continue }
			merges[branch, default: []].append((parents[0], parents[1]))
		}
		let subjects: [(sha: String, at: Int, subject: String)] = git(["log", "--no-merges", "--format=%H%x09%ct%x09%s", dev]).out.split(separator: "\n").compactMap { line in
			let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
			guard parts.count == 3, parts[2].contains("#") else { return nil }
			return (parts[0], Int(parts[1]) ?? 0, parts[2])
		}
		let counted = "SELECT count(DISTINCT task_id || ' ' || commit_sha), count(*) FROM task_changes WHERE project_id = ?"
		let before = store.rows(counted, [project]).first
		let head = git(["rev-parse", dev]).out
		var found = 0
		var none: [String] = []
		for file in empty {
			let id = get(file, "id")
			let branch = get(file, "tree")
			let base = get(file, "base")
			let created = ISO8601DateFormatter().date(from: get(file, "created_at")).map { Int($0.timeIntervalSince1970) } ?? 0
			let since = max(created, base.isEmpty ? 0 : Int(git(["log", "-1", "--format=%ct", base]).out) ?? 0)
			let window = "--since=" + ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval(since)))
			var shas: [String] = []
			if !branch.isEmpty {
				for ref in ["refs/heads/" + branch, "refs/remotes/origin/" + branch] where git(["rev-parse", "--verify", "-q", ref]).code == 0 {
					shas += git(["rev-list", "--no-merges", "--first-parent", window, (base.isEmpty ? dev : base) + ".." + ref]).out.split(separator: "\n").map(String.init)
				}
				for (left, right) in merges[branch] ?? [] {
					shas += git(["rev-list", "--no-merges", "--first-parent", window, left + ".." + right]).out.split(separator: "\n").map(String.init)
				}
			}
			let numbers = (get(file, "github").isEmpty ? [] : [issue(file)]) + (branch.contains("/\(id)-") ? [id] : [])
			for commit in subjects where commit.at >= since && numbers.contains(where: { number in commit.subject.components(separatedBy: "#" + number).dropFirst().contains { !($0.first?.isNumber ?? false) } }) {
				shas.append(commit.sha)
			}
			var seen: Set<String> = []
			shas = shas.filter { !$0.isEmpty && seen.insert($0).inserted }
			guard !shas.isEmpty, changes(file, ["--no-walk"] + shas, "history") > 0 else {
				none.append(id)
				continue
			}
			graph(file, head)
			found += 1
		}
		let after = store.rows(counted, [project]).first
		Base.say("backfill: \(empty.count) tasks without change records, \(found) now hold them")
		Base.say("commits: \((after?.int(0) ?? 0) - (before?.int(0) ?? 0)) task commits, \((after?.int(1) ?? 0) - (before?.int(1) ?? 0)) changed files recorded")
		Base.say("nothing found: \(none.count)" + (none.isEmpty ? "" : ", " + none.joined(separator: " ")))
		if found > 0, let summary = Index.refresh(main) {
			Base.say(Index.report(summary))
		}
		return 0
	}

	static func audit() -> Int32 {
		let fm = FileManager.default
		git(["fetch", "-q", "origin", "main"])
		Base.say("old system")
		let old = main + "/.claude/skills/tasks"
		Base.say("  .claude/skills/tasks: " + (fm.fileExists(atPath: old) ? "still here, the plugin replaces it" : "gone"))
		var naming: [String] = []
		for path in ["CLAUDE.md", ".claude/agents", ".claude/rules", ".claude/hooks", ".claude/skills"] {
			let full = main + "/" + path
			let names = (fm.subpaths(atPath: full) ?? []).map { path + "/" + $0 }
			for name in (names.isEmpty ? [path] : names) where !name.hasPrefix(".claude/skills/tasks/") {
				let text = Base.read(main + "/" + name)
				if text.contains("skills/tasks/scripts") || text.contains("take.sh") || text.contains("tree.sh") || text.contains("serve.sh") || text.contains("board.sh") {
					naming.append(name)
				}
			}
		}
		Base.say("  names its scripts: " + (naming.isEmpty ? "nothing" : naming.joined(separator: " ")))
		Base.say("tasks")
		var open = 0
		var landable: [String] = []
		let branches = heads()
		for file in files() {
			let state = get(file, "status")
			let branch = get(file, "tree")
			guard state != "done" || !branch.isEmpty else { continue }
			if state == "done", checkout(branch).isEmpty, !branches.contains(branch) || git(["rev-list", "--count", "origin/main.." + branch]).out == "0" {
				landable.append(get(file, "id"))
				continue
			}
			open += 1
			var found: [String] = []
			if get(file, "type") == "fix" { found.append("kind fix") }
			if state != "done", get(file, "domain").isEmpty { found.append("no domain") }
			if branch.isEmpty {
				found.append("no branch")
			} else if !branches.contains(branch) {
				found.append(git(["ls-remote", "--exit-code", "--heads", "origin", branch]).code == 0 ? "branch only on origin" : "branch never cut or gone")
			} else {
				let base = get(file, "base")
				let made = git(["rev-list", "--count", (base.isEmpty ? dev : base) + ".." + branch]).out
				let ahead = git(["rev-list", "--count", dev + ".." + branch]).out
				let landed = git(["rev-list", "--count", "origin/main.." + branch]).out
				found.append("\(made) commits")
				found.append(ahead == "0" ? (landed == "0" ? "all on origin/main" : "all on \(dev), not pushed") : "\(ahead) not on \(dev)")
				found.append("last " + git(["log", "-1", "--format=%cs", branch]).out)
			}
			if !(store()?.rows("SELECT 1 FROM task_sections WHERE project_id = ? AND task_id = ? AND heading = 'Result'", [project, row(file)]) ?? []).isEmpty { found.append("has a result") }
			let asked = store()?.rows("SELECT count(*) FROM questions WHERE project_id = ? AND task_id = ? AND answer IS NULL", [project, row(file)]).first?.int(0) ?? 0
			if asked > 0 { found.append("\(asked) open questions") }
			Base.say("  \(get(file, "id"))\t\(state)\t\(branch.isEmpty ? "-" : branch)\t\(found.joined(separator: ", "))\t\(get(file, "title"))")
		}
		if open == 0 {
			Base.say("  none open")
		}
		if !landable.isEmpty {
			Base.say("done with a branch line, no worktree, nothing off origin/main: \(landable.count), each takes slybar tasks land <id>")
			Base.say("  " + landable.joined(separator: " "))
		}
		Base.say("worktrees")
		var listed = 0
		let owners = byTree()
		for tree in trees() where tree.path != main {
			listed += 1
			let held = owners[tree.branch] ?? []
			let live = held.filter { get($0, "status") != "done" }.map { get($0, "id") }
			let ahead = git(["rev-list", "--count", dev + ".." + tree.branch]).out
			let changed = dirty(tree.path).count
			let verdict = held.isEmpty ? "no task names it" : live.isEmpty ? "every task of it done" : "holds " + live.joined(separator: " ")
			Base.say("  \(tree.path)\t\(tree.branch)\t\(ahead) not on \(dev)\t\(changed) uncommitted\tlast \(git(["log", "-1", "--format=%cs", tree.branch]).out)\t\(verdict)")
		}
		if listed == 0 {
			Base.say("  none")
		}
		unneeded()
		Base.say("branches")
		let named = Set(owners.keys)
		let loose = git(["for-each-ref", "--format=%(refname:short)", "refs/heads/feat", "refs/heads/fix"]).out.split(separator: "\n").map(String.init).filter { !named.contains($0) }
		for branch in loose {
			Base.say("  \(branch)\tno task names it\t\(git(["rev-list", "--count", dev + ".." + branch]).out) not on \(dev)\tlast \(git(["log", "-1", "--format=%cs", branch]).out)")
		}
		if loose.isEmpty {
			Base.say("  none without a task")
		}
		Base.say("left behind")
		let ids = Set(files().map { get($0, "id") })
		var left: [String] = []
		for name in ((try? fm.contentsOfDirectory(atPath: board)) ?? []).sorted() {
			if name.hasSuffix(".tmp") { left.append("  .claude/tasks/\(name)\ttemporary file") }
			if !name.isEmpty, name.allSatisfy(\.isNumber), !ids.contains(name) { left.append("  .claude/tasks/\(name)/\tfolder of a task that has no file") }
		}
		for name in ((try? fm.contentsOfDirectory(atPath: main + "/.claude")) ?? []).sorted() where name.hasSuffix(".tmp") || name == "board.jsonl" || name == "lcp.json" {
			left.append("  .claude/\(name)\t" + (name.hasSuffix(".tmp") ? "temporary file" : "file of the old system"))
		}
		for path in legacy(main) where find(String(row((path as NSString).lastPathComponent))) == nil { left.append("  .claude/tasks/\((path as NSString).lastPathComponent)\ttask file not in the store, slybar tasks upgrade takes it in") }
		if facts.isEmpty { left.append("  .claude/slyed.json\tmissing, the slyed-init skill writes it") }
		(left.isEmpty ? ["  nothing"] : left).forEach(Base.say)
		return 0
	}

	static func link(_ tree: String) -> [String] {
		var said: [String] = []
		if facts["links"] == nil {
			let heavy = git(["ls-files", "--others", "--ignored", "--exclude-standard", "--directory"]).out.split(separator: "\n").map(String.init).filter { $0.range(of: "(^|/)(node_modules|vendor|target|\\.venv)/$", options: .regularExpression) != nil }.map { String($0.dropLast()) }
			for dir in heavy where !FileManager.default.fileExists(atPath: tree + "/" + dir) {
				try? FileManager.default.createDirectory(atPath: ((tree + "/" + dir) as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
				try? FileManager.default.createSymbolicLink(atPath: tree + "/" + dir, withDestinationPath: main + "/" + dir)
				said.append("\(dir): the primary checkout's, linked and excluded")
			}
			let raw = git(["rev-parse", "--git-path", "info/exclude"], tree).out
			let exclude = raw.hasPrefix("/") ? raw : tree + "/" + raw
			let held = Base.read(exclude)
			let absent = heavy.map { "/" + $0 }.filter { !held.components(separatedBy: "\n").contains($0) }
			if !absent.isEmpty {
				try? FileManager.default.createDirectory(atPath: (exclude as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
				Base.write(exclude, held + (held.isEmpty || held.hasSuffix("\n") ? "" : "\n") + absent.joined(separator: "\n") + "\n")
			}
		}
		for one in facts["links"] as? [String] ?? [] {
			if FileManager.default.fileExists(atPath: main + "/" + one) {
				try? FileManager.default.createDirectory(atPath: ((tree + "/" + one) as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
				try? FileManager.default.createSymbolicLink(atPath: tree + "/" + one, withDestinationPath: main + "/" + one)
				said.append("\(one): the primary checkout's")
			} else {
				said.append("\(one): none on the primary checkout")
			}
		}
		return said
	}

	static let sizes = ["s", "m", "l", "xl"]

	static func sized(_ size: String) -> (turns: Int, model: String, effort: String)? {
		let turns = ["s": 30, "m": 60, "l": 100, "xl": 150]
		guard let fallback = turns[size] else { return nil }
		let held = (facts["sizes"] as? Json)?[size] as? Json ?? [:]
		return ((held["turns"] as? Int) ?? fallback, held["model"] as? String ?? "", held["effort"] as? String ?? "")
	}

	static var gating: String { facts["gate"] as? String ?? "" }

	static func locked<T>(_ what: String, _ body: () -> T) -> T? {
		guard let store = Index.open() else { return nil }
		let common = git(["rev-parse", "--git-common-dir"]).out
		let stem = "gate " + (common.hasPrefix("/") ? common : main + "/" + common) + " "
		let slots = max(facts["slots"] as? Int ?? 1, 1)
		var waited = 0
		while true {
			for slot in 0..<slots {
				let name = stem + "\(slot)"
				let mine = "\(getpid())\n" + what
				var made = store.exec("INSERT INTO feeds (name, body, at) VALUES (?, ?, ?)", [name, mine, stamp()])
				if !made {
					let held = State.feed(name).body
					if let pid = Int32(held.split(separator: "\n").first ?? ""), pid > 0, kill(pid, 0) != 0 {
						store.exec("DELETE FROM feeds WHERE name = ? AND body = ?", [name, held])
						made = store.exec("INSERT INTO feeds (name, body, at) VALUES (?, ?, ?)", [name, mine, stamp()])
					}
				}
				guard made else { continue }
				defer { store.exec("DELETE FROM feeds WHERE name = ?", [name]) }
				return body()
			}
			if waited == 0 { Base.say("waiting for one of \(slots) slots, held by " + (0..<slots).map { State.feed(stem + "\($0)").body.split(separator: "\n").dropFirst().joined(separator: " ") }.filter { !$0.isEmpty }.joined(separator: "; ")) }
			waited += 1
			if waited >= 1800 { return nil }
			sleep(1)
		}
	}

	static func execute(_ dir: String, _ only: [String] = []) -> (code: Int32, out: String) {
		let ran = Base.run("/bin/bash", ["-c", "exec 2>&1; " + gating + only.map { " '" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined()], dir: dir)
		return (ran.code, ran.out.components(separatedBy: "\n").suffix(30).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
	}

	static func narrowed(_ file: String, _ tree: String) -> [String] {
		guard facts["gate_args"] as? Bool == true, let exe = Bundle.main.executablePath else { return [] }
		let base = get(file, "base")
		let changed = (git(["diff", "--name-only", base.isEmpty ? dev : base], tree).out + "\n" + git(["ls-files", "--others", "--exclude-standard"], tree).out).split(separator: "\n").map(String.init)
		guard !changed.isEmpty else { return [] }
		let found = Base.run(exe, ["index", "tests"] + changed + ["--json"], dir: tree)
		guard found.code == 0, let listed = Base.parse(found.out)?["tests"] as? [Json] else { return [] }
		let reached = listed.compactMap { $0["path"] as? String }
		let own = changed.filter { tested($0) }
		return Array(Set(reached + own)).filter { FileManager.default.fileExists(atPath: tree + "/" + $0) }.sorted()
	}

	static func suite(_ head: String) -> String {
		guard !gating.isEmpty, let store = store() else { return "" }
		if store.rows("SELECT 1 FROM task_suites WHERE project_id = ? AND head = ? AND ran = ? AND status = 'passed' LIMIT 1", [project, head, gating]).first != nil {
			Base.say("suite: \(gating) passed at \(head.prefix(9)) before")
			return ""
		}
		var result: (code: Int32, out: String) = (0, "")
		guard locked("suite \(gating) at \(head.prefix(9))", { detached("suite", "suite", head) { result = execute($0) } }) == true else { return "suite: no detached worktree at \(head.prefix(9)) or the queue held thirty minutes" }
		let status = result.code == 0 ? "passed" : "failed"
		store.exec("INSERT INTO task_suites (project_id, head, ran, exit, output, status, at) VALUES (?, ?, ?, ?, ?, ?, ?)", [project, head, gating, Int(result.code), result.out, status, stamp()])
		Base.say("suite: \(gating) \(status), exit \(result.code), at \(head.prefix(9))")
		if result.code != 0 { Base.say(result.out) }
		return result.code == 0 ? "" : "suite: \(gating) fails at \(head.prefix(9))"
	}

	static func detached(_ id: String, _ kind: String, _ base: String, _ body: (String) -> Void) -> Bool {
		let path = NSTemporaryDirectory() + "slycbar-\(kind)-\(name)-\(id)"
		git(["worktree", "remove", "--force", path])
		git(["worktree", "prune"])
		guard git(["worktree", "add", "-q", "--detach", path, base]).code == 0 else { return false }
		_ = link(path)
		body(path)
		git(["worktree", "remove", "--force", path])
		return true
	}

	static func record(_ file: String, _ ran: String, _ exit: Int32, _ cause: String, _ head: String, _ output: String, _ status: String, uncommitted: String = "") {
		store()?.exec("INSERT INTO task_gates (project_id, task_id, ran, exit, cause, head, output, status, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", [project, row(file), ran, Int(exit), cause, head, output, status, stamp()])
		revise(row(file), "gate", nil, "\(status) exit \(exit) \(cause) at \(head.prefix(9))\(uncommitted), \(ran)")
	}

	static func baseline(_ file: String, _ base: String) {
		guard !gating.isEmpty, !base.isEmpty else { return }
		let id = get(file, "id")
		let ran = "baseline " + gating
		func kept() -> Row? {
			store()?.rows("SELECT task_id, exit, cause, output, status FROM task_gates WHERE project_id = ? AND ran = ? AND head = ? ORDER BY id LIMIT 1", [project, ran, base]).first
		}
		var held = kept()
		if held == nil {
			var result: (code: Int32, out: String) = (0, "")
			let made = locked("baseline \(gating) of task \(id) at \(base.prefix(9))") { () -> Bool in
				held = kept()
				return held != nil || detached(id, "baseline", base) { result = execute($0) }
			}
			guard made == true else {
				Base.say("baseline: not run, no detached worktree at \(base.prefix(9)) or the gate lock was held thirty minutes")
				return
			}
			if held == nil {
				record(file, ran, result.code, result.code == 0 ? "code" : "env", base, result.out, result.code == 0 ? "passed" : "failed")
				Base.say("baseline: \(gating) \(result.code == 0 ? "passes" : "fails, exit \(result.code); a later failure is env, not code,") at \(base.prefix(9))")
				return
			}
		}
		guard let held else { return }
		record(file, ran, Int32(held.int(1)), held.text(2), base, "run once for task \(held.int(0)) and reused\n" + held.text(3), held.text(4))
		Base.say("baseline: \(gating) \(held.text(4) == "passed" ? "passes" : "fails, exit \(held.int(1)); a later failure is env, not code,") at \(base.prefix(9)), run once for task \(held.int(0)) and reused")
	}

	static func tested(_ path: String) -> Bool {
		path.range(of: "(^|/)(tests?|__tests__|spec)/|[._-](test|spec)\\.[A-Za-z]+$|_test\\.go$|tests?\\.swift$", options: [.regularExpression, .caseInsensitive]) != nil
	}

	static func prove(_ file: String, _ tree: String) -> (ok: Bool, line: String) {
		let base = get(file, "base")
		guard !base.isEmpty else { return (false, "unproved: a bug with no base sha, so the gate cannot show its test fails before the fix") }
		let changed = (git(["diff", "--name-only", base], tree).out + "\n" + git(["ls-files", "--others", "--exclude-standard"], tree).out).split(separator: "\n").map(String.init)
		let tests = Array(Set(changed.filter { tested($0) && FileManager.default.fileExists(atPath: tree + "/" + $0) })).sorted()
		guard !tests.isEmpty else { return (false, "unproved: the diff since \(base.prefix(9)) adds or changes no test; add the test that fails before the fix and passes after it") }
		var failed = false
		let made = locked("prove \(gating) of task \(get(file, "id")) at \(base.prefix(9))") {
			detached(get(file, "id"), "prove", base) { path in
				for test in tests {
					try? FileManager.default.createDirectory(atPath: ((path + "/" + test) as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
					try? FileManager.default.removeItem(atPath: path + "/" + test)
					try? FileManager.default.copyItem(atPath: tree + "/" + test, toPath: path + "/" + test)
				}
				failed = execute(path).code != 0
			}
		}
		guard made == true else { return (false, "unproved: no detached worktree at \(base.prefix(9)) or the gate lock was held thirty minutes") }
		let named = tests.joined(separator: ", ")
		return failed ? (true, "proved: on \(base.prefix(9)) without the fix the gate fails with \(named), and it passes now") : (false, "unproved: with the fix taken out the gate still passes on \(base.prefix(9)), \(named) reproduce nothing; make the test fail without the fix")
	}

	static func failedAtBase(_ file: String) -> Bool {
		store()?.rows("SELECT status FROM task_gates WHERE project_id = ? AND task_id = ? AND ran = ? ORDER BY id DESC LIMIT 1", [project, row(file), "baseline " + gating]).first?.text(0) == "failed"
	}

	static func gated(_ work: String) -> String {
		guard !gating.isEmpty, let store = store() else { return "" }
		let held = files(tree: work)
		let ids = held.map { String(row($0)) }.joined(separator: ", ")
		let head = git(["rev-parse", work]).out
		guard let last = store.rows("SELECT status, head FROM task_gates WHERE project_id = ? AND ran = ? AND task_id IN (\(ids)) ORDER BY head = ? DESC, id DESC LIMIT 1", [project, gating, head]).first else { return "the gate has not run on \(work)" }
		if last.text(0) == "unproved" { return "the last gate on \(work) is unproved; slybar tasks accept <id> <who> \"<reason>\" records a proof the user accepted" }
		if !["passed", "accepted"].contains(last.text(0)) { return "the last gate on \(work) is \(last.text(0))" }
		if last.text(1) != head { return "the gate is stale: passed at \(last.text(1).prefix(9)) and \(work) is at \(head.prefix(9))" }
		for file in held where !claims(file).isEmpty {
			let said = store.rows("SELECT status, head FROM task_gates WHERE project_id = ? AND task_id = ? AND ran = 'claims' ORDER BY id DESC LIMIT 1", [project, row(file)]).first
			if said?.text(0) != "passed" || said?.text(1) != head { return "the claims of task \(get(file, "id")) are not checked at \(head.prefix(9)), slybar tasks gate \(get(file, "id")) --claims" }
		}
		return ""
	}

	static func claims(_ file: String) -> [(number: String, label: String, command: String)] {
		let body = store()?.rows("SELECT body FROM task_sections WHERE project_id = ? AND task_id = ? AND heading = 'Result' ORDER BY id DESC LIMIT 1", [project, row(file)]).first?.text(0) ?? ""
		return body.components(separatedBy: "\n").compactMap { line in
			let text = line.trimmingCharacters(in: .whitespaces)
			guard text.hasPrefix("claim: "), let cut = text.range(of: " := ") else { return nil }
			let head = text[text.index(text.startIndex, offsetBy: 7)..<cut.lowerBound].split(separator: " ", maxSplits: 1).map(String.init)
			guard let number = head.first, Double(number) != nil else { return nil }
			return (number, head.count > 1 ? head[1] : "", String(text[cut.upperBound...]).trimmingCharacters(in: .whitespaces))
		}
	}

	static func holds(_ number: String, _ output: String) -> (ok: Bool, found: String) {
		let last = output.components(separatedBy: "\n").last { $0.contains { $0.isNumber } } ?? ""
		let found = last.range(of: "-?[0-9]+(\\.[0-9]+)?", options: .regularExpression).map { String(last[$0]) } ?? ""
		return (!found.isEmpty && Double(found) == Double(number), found)
	}

	static func verify(_ file: String, _ tree: String, _ head: String) -> Int32 {
		let held = claims(file)
		guard !held.isEmpty else {
			Base.say("claims: the Result section of task \(get(file, "id")) states none; a line `claim: <number> <words> := <command>` states one")
			return 0
		}
		var lines: [String] = []
		var failed = 0
		for claim in held {
			let ran = Base.run("/bin/bash", ["-c", "exec 2>&1; " + claim.command], dir: tree)
			let told = holds(claim.number, ran.out)
			if !told.ok { failed += 1 }
			lines.append("\(told.ok ? "holds" : "fails") \(claim.number) \(claim.label): \(claim.command) printed \(told.found.isEmpty ? "no number" : told.found)")
		}
		record(file, "claims", failed == 0 ? 0 : 1, "code", head, lines.joined(separator: "\n"), failed == 0 ? "passed" : "failed")
		Base.say("claims: \(held.count - failed) of \(held.count) hold at \(head.prefix(9))")
		lines.forEach { Base.say("  " + $0) }
		return failed == 0 ? 0 : 1
	}

	static func accepted(_ file: String, _ head: String) -> (who: String, at: String, reason: String)? {
		store()?.rows("SELECT who, at, reason FROM task_accepts WHERE project_id = ? AND task_id = ? AND head = ? ORDER BY id DESC LIMIT 1", [project, row(file), head]).first.map { ($0.text(0), $0.text(1), $0.text(2)) }
	}

	static func activity(_ given: [String]) -> Int32 {
		let json = given.contains("--json")
		let args = given.filter { $0 != "--json" }
		guard let id = args.first, args.count <= 2, args.count < 2 || Int(args[1]) != nil else { return Base.fail("usage: slybar tasks activity <id> [n] [--json]", 2) }
		guard let file = find(id), let store = store() else { return missing(id) }
		let held = store.rows("SELECT id, at, agent, key, from_value, to_value FROM (SELECT id, at, agent, key, from_value, to_value FROM task_revisions WHERE project_id = ? AND task_id = ? ORDER BY id DESC LIMIT ?) ORDER BY id", [project, row(file), args.count > 1 ? Int(args[1]) ?? 50 : 50])
		for one in held {
			if json {
				Base.say(Base.text(["v": 1, "id": one.int(0), "ts": one.text(1), "actor": one.text(2), "kind": one.text(3), "task": row(file), "data": ["from": one.has(4) ? one.text(4) : NSNull(), "to": one.has(5) ? one.text(5) : NSNull()] as Json] as Json))
			} else {
				Base.say("\(one.text(1))\t\(one.text(2))\t\(one.text(3))\t\(one.has(4) ? one.text(4) : "-") -> \(one.has(5) ? one.text(5) : "-")")
			}
		}
		if held.isEmpty { Base.say("activity: none") }
		return 0
	}

	static func events(_ given: [String]) -> Int32 {
		let json = given.contains("--json")
		let args = given.filter { $0 != "--json" }
		guard let since = args.isEmpty ? 0 : args.count == 2 && args[0] == "--since" ? Int(args[1]) : nil else { return Base.fail("usage: slybar tasks events [--since <id>] [--json]", 2) }
		guard let store = store() else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		let held = store.rows("SELECT id, task, kind, field, old, new, by, at FROM task_events WHERE project = ? AND id > ? ORDER BY id", [project, since])
		for one in held {
			if json {
				Base.say(Base.text(["id": one.int(0), "task": one.int(1), "kind": one.text(2), "field": one.text(3), "old": one.has(4) ? one.text(4) : NSNull(), "new": one.has(5) ? one.text(5) : NSNull(), "by": one.text(6), "at": one.text(7)] as Json))
			} else {
				Base.say("\(one.int(0))\t\(one.int(1))\t\(one.text(2))\t\(one.text(3).isEmpty ? "-" : one.text(3))\t\(one.has(4) ? one.text(4) : "-") -> \(one.has(5) ? one.text(5) : "-")\t\(one.text(6))\t\(one.text(7))")
			}
		}
		if held.isEmpty, !json { Base.say("events: none after \(since)") }
		return 0
	}

	static func accept(_ args: [String]) -> Int32 {
		let reason = args.dropFirst(2).joined(separator: " ")
		guard args.count >= 3 else { return Base.fail("usage: slybar tasks accept <id> <who> \"<reason of at least 6 words>\"", 2) }
		guard reason.split(separator: " ").count >= 6 else { return Base.fail("accept: the reason says in at least six words why the proof is accepted without a failing test", 2) }
		guard let file = find(args[0]), let store = store() else { return missing(args[0]) }
		let branch = get(file, "tree")
		let tree = branch.isEmpty ? "" : checkout(branch)
		let head = tree.isEmpty ? (branch.isEmpty || !exists(branch) ? "" : git(["rev-parse", branch]).out) : git(["rev-parse", "HEAD"], tree).out
		guard !head.isEmpty else {
			Base.say("task \(args[0]): no tree and no branch to take a head from")
			return 3
		}
		let last = store.rows("SELECT status FROM task_gates WHERE project_id = ? AND task_id = ? AND ran = ? AND head = ? ORDER BY id DESC LIMIT 1", [project, row(file), gating, head]).first?.text(0) ?? ""
		guard last == "unproved" || last == "accepted" else {
			Base.say("task \(args[0]): the gate at \(head.prefix(9)) is \(last.isEmpty ? "not run" : last), only an unproved result is accepted; slybar tasks gate \(args[0])")
			return 3
		}
		let now = stamp()
		store.exec("INSERT INTO task_accepts (project_id, task_id, who, reason, head, at) VALUES (?, ?, ?, ?, ?, ?)", [project, row(file), args[1], reason, head, now])
		record(file, gating, 0, "code", head, "accepted by \(args[1]) at \(now): \(reason)", "accepted")
		revise(row(file), "accept", nil, "\(args[1]): \(reason)")
		Base.say("task \(args[0]): proof accepted by \(args[1]) at \(head.prefix(9)), the gate reads accepted and serve lets it through")
		return 0
	}

	static func gate(_ given: [String]) -> Int32 {
		var args = given
		var cause = "code"
		if let at = args.firstIndex(of: "--cause"), at + 1 < args.count {
			cause = args[at + 1]
			args.removeSubrange(at...(at + 1))
		}
		let all = args.contains("--all")
		let only = args.contains("--claims")
		args.removeAll { $0 == "--all" || $0 == "--claims" }
		guard args.count == 1 else { return Base.fail("usage: slybar tasks gate <id> [--cause code|env|data|scope] [--all|--claims]", 2) }
		guard ["code", "env", "data", "scope"].contains(cause) else { return Base.fail("gate: --cause \(cause) is none of code env data scope", 2) }
		let id = args[0]
		guard let file = find(id) else { return missing(id) }
		guard !gating.isEmpty || only else { return Base.fail("gate: no gate, .claude/slyed.json names it once as \"gate\": \"<command>\"", 2) }
		let attempts = items(file, "fanout")
		if !attempts.isEmpty { return fanGate(file, attempts) }
		let branch = get(file, "tree")
		let tree = branch.isEmpty ? "" : checkout(branch)
		guard !tree.isEmpty else {
			Base.say("task \(id): no tree checked out on \(branch.isEmpty ? "no branch" : branch); slybar tasks tree \(id) cuts it")
			return 3
		}
		let head = git(["rev-parse", "HEAD"], tree).out
		if only { return verify(file, tree, head) }
		let reached = all ? [] : narrowed(file, tree)
		if !reached.isEmpty { Base.say("gate: \(reached.count) test files reached by the change, not the whole suite; --all runs the whole") }
		guard let ran = locked("\(gating) in \((tree as NSString).lastPathComponent)", { execute(tree, reached) }) else { return Base.fail("gate: another gate has held the lock for thirty minutes", 4) }
		let told = ran.code != 0 && cause == "code" && failedAtBase(file) ? "env" : cause
		var status = ran.code == 0 ? "passed" : "failed"
		var proved = ""
		if ran.code == 0, get(file, "type") == "bug" {
			let check = prove(file, tree)
			proved = check.line
			if !check.ok, let held = accepted(file, head) {
				proved = "proved by acceptance: \(held.who) at \(held.at): \(held.reason); \(check.line)"
				status = "accepted"
			} else if !check.ok {
				status = "unproved"
			}
		}
		let uncommitted = dirty(tree).isEmpty ? "" : " with uncommitted changes"
		record(file, gating, ran.code, told, head, ran.out, status, uncommitted: uncommitted)
		if !ran.out.isEmpty { Base.say(ran.out) }
		Base.say("gate: \(status), exit \(ran.code), cause \(told), at \(head.prefix(9))\(uncommitted) in \(tree)" + (told == "env" && cause == "code" ? ", it failed at base as well" : ""))
		if !proved.isEmpty { Base.say(proved) }
		if status == "failed", told == "code" { return retried(file) }
		guard ["passed", "accepted"].contains(status) else { return status == "unproved" ? 3 : 1 }
		return claims(file).isEmpty ? 0 : verify(file, tree, head)
	}

	static func retried(_ file: String) -> Int32 {
		let id = get(file, "id")
		let coded = (store()?.rows("SELECT output FROM task_gates WHERE project_id = ? AND task_id = ? AND ran = ? AND cause = 'code' AND status = 'failed' ORDER BY id DESC LIMIT 2", [project, row(file), gating]) ?? []).map { $0.text(0) }
		let most = facts["retries"] as? Int ?? 3
		let spent = (Int(get(file, "retries")) ?? 0) + 1
		if coded.count == 2, !coded[0].isEmpty, coded[0] == coded[1] {
			let label = question(file, "How should task \(id) go on when the same failure came back twice?", "the two newest code results carry the same output, so the next retry would meet it again", "text", [])
			put(file, "retries", "")
			Base.say("task \(id): failed the same way twice, blocked on \(label); its answer returns it to draft")
			return 3
		}
		if spent > most {
			let label = question(file, "How should task \(id) go on now that its \(most) retries are spent?", "it failed \(most) times with cause code and every output is recorded in its gate results", "text", [])
			put(file, "retries", "")
			Base.say("task \(id): spent its \(most) retries, blocked on \(label); its answer returns it to draft")
			return 3
		}
		put(file, "retries", String(spent))
		Base.say("retries: \(spent) of \(most) spent")
		return 1
	}

	struct Spent {
		var input = 0
		var output = 0
		var cacheWrite = 0
		var cacheRead = 0
		var turns = 0
		var tokens: Int { input + output + cacheWrite + cacheRead }

		mutating func add(_ other: Spent) {
			input += other.input
			output += other.output
			cacheWrite += other.cacheWrite
			cacheRead += other.cacheRead
			turns += other.turns
		}
	}

	struct Outcome {
		var used: [(agent: String, model: String, spent: Spent)] = []
		var seconds: Int?
		var gateRuns = 0
		var gateFirst = ""
		var reopens = 0
		var rejections = 0
		var added = 0
		var removed = 0
		var firstPass: Bool?

		var total: Spent { used.reduce(into: Spent()) { $0.add($1.spent) } }
	}

	static let projects: [String] = {
		let prefix = main.map { $0 == "/" || $0 == "." ? "-" : String($0) }.joined()
		return ((try? FileManager.default.contentsOfDirectory(atPath: Base.claude + "/projects")) ?? []).filter { $0.hasPrefix(prefix) }.map { Base.claude + "/projects/" + $0 }
	}()

	static let logs: [(id: String, type: String, log: String, head: String, from: Date, to: Date)] = {
		let fm = FileManager.default
		var found: [(String, String, String, String, Date, Date)] = []
		for project in projects {
			for session in (try? fm.contentsOfDirectory(atPath: project)) ?? [] {
				let dir = project + "/" + session + "/subagents"
				for meta in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where meta.hasSuffix(".meta.json") {
					let log = dir + "/" + String(meta.dropLast(10)) + ".jsonl"
					guard let type = Base.json(dir + "/" + meta)["agentType"] as? String, let held = try? fm.attributesOfItem(atPath: log) else { continue }
					let head = String(decoding: FileHandle(forReadingAtPath: log)?.readData(ofLength: 4096) ?? Data(), as: UTF8.self)
					found.append((String(meta.dropFirst(6).dropLast(10)), type, log, head, held[.creationDate] as? Date ?? .distantPast, held[.modificationDate] as? Date ?? .distantFuture))
				}
			}
		}
		return found
	}()

	private static var parsed: [String: [String: Spent]] = [:]

	static func usage(_ log: String, _ from: Date? = nil, _ to: Date? = nil) -> [String: Spent] {
		if from == nil, to == nil, let held = parsed[log] { return held }
		let iso = ISO8601DateFormatter()
		iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		var seen: Set<String> = []
		var out: [String: Spent] = [:]
		for line in Base.read(log).split(separator: "\n") where line.contains("\"usage\"") && line.contains("\"assistant\"") {
			guard let entry = Base.parse(String(line)), entry["type"] as? String == "assistant", let message = entry["message"] as? Json, let used = message["usage"] as? Json else { continue }
			if let at = (entry["timestamp"] as? String).flatMap(iso.date) {
				if let from, at < from { continue }
				if let to, at > to { continue }
			}
			guard seen.insert(message["id"] as? String ?? UUID().uuidString).inserted else { continue }
			let model = message["model"] as? String ?? "unknown"
			guard model != "<synthetic>" else { continue }
			var one = out[model, default: Spent()]
			one.add(Spent(input: used["input_tokens"] as? Int ?? 0, output: used["output_tokens"] as? Int ?? 0, cacheWrite: used["cache_creation_input_tokens"] as? Int ?? 0, cacheRead: used["cache_read_input_tokens"] as? Int ?? 0, turns: 1))
			out[model] = one
		}
		if from == nil, to == nil {
			parsed[log] = out
		}
		return out
	}

	static func named(_ file: String) -> [String] {
		let session = get(file, "session")
		let noted = (store()?.rows("SELECT DISTINCT agent FROM task_notes WHERE project_id = ? AND task_id = ?", [project, row(file)]) ?? []).map { $0.text(0) }
		let own = session.isEmpty || UUID(uuidString: session) != nil ? [] : [logs.first { $0.id == session }?.type ?? session]
		return Array(Set(noted + own)).sorted()
	}

	static func outcome(_ file: String, runs held: [Run]? = nil) -> Outcome {
		var made = Outcome()
		guard let store = store() else { return made }
		let task = row(file)
		let id = get(file, "id")
		let iso = ISO8601DateFormatter()
		let doing = store.rows("SELECT min(at) FROM task_revisions WHERE project_id = ? AND task_id = ? AND key = 'status' AND to_value = 'doing'", [project, task]).first?.text(0) ?? ""
		let from = iso.date(from: doing) ?? iso.date(from: get(file, "created_at"))
		let to = finished(file)
		if let from, let to, to >= from { made.seconds = Int(to.timeIntervalSince(from)) }
		let session = get(file, "session")
		let ran = (held ?? Index.graph().map { Roles.runs($0, project) } ?? []).filter { $0.task == id && !$0.open }
		made.used += ran.map { ($0.role, $0.model, Spent(input: $0.number("tokens_in") - $0.number("cache_write") - $0.number("cache_read"), output: $0.number("tokens_out"), cacheWrite: $0.number("cache_write"), cacheRead: $0.number("cache_read"), turns: $0.number("turns"))) }
		if UUID(uuidString: session) != nil, !ran.contains(where: { $0.id == session }) {
			for project in projects where FileManager.default.fileExists(atPath: project + "/" + session + ".jsonl") {
				made.used += usage(project + "/" + session + ".jsonl", from, to).map { ("session", $0.key, $0.value) }
			}
		}
		let names = Set(named(file))
		for log in logs where log.id == session || names.contains(log.type) && (from.map { log.to >= $0 } ?? true) && (to.map { log.from <= $0 } ?? true) {
			guard log.id == session || log.head.contains(file) || log.head.range(of: "(task |#|tasks/)\(id)([^0-9]|$)", options: .regularExpression) != nil else { continue }
			made.used += usage(log.log).map { (log.type, $0.key, $0.value) }
		}
		let gates = store.rows("SELECT status FROM task_gates WHERE project_id = ? AND task_id = ? AND ran = ? ORDER BY id", [project, task, gating])
		made.gateRuns = gates.count
		made.gateFirst = gates.first?.text(0) ?? ""
		made.reopens = store.rows("SELECT count(*) FROM task_revisions WHERE project_id = ? AND task_id = ? AND key = 'status' AND from_value IN ('testing', 'done') AND to_value IN ('draft', 'doing', 'review', 'blocked')", [project, task]).first?.int(0) ?? 0
		made.rejections = store.rows("SELECT (SELECT count(*) FROM task_sections WHERE project_id = ?2 AND task_id = ?1 AND heading LIKE 'Review%') + (SELECT count(*) FROM task_revisions WHERE project_id = ?2 AND task_id = ?1 AND key = 'review' AND to_value = 'changes')", [task, project]).first?.int(0) ?? 0
		let lines = store.rows("SELECT coalesce(sum(added), 0), coalesce(sum(removed), 0) FROM task_changes WHERE project_id = ? AND task_id = ?", [project, task]).first
		made.added = lines?.int(0) ?? 0
		made.removed = lines?.int(1) ?? 0
		if get(file, "status") == "done" { made.firstPass = made.reopens == 0 && made.rejections == 0 && !["failed", "unproved"].contains(made.gateFirst) }
		return made
	}

	static func settle(_ file: String) {
		guard let store = store() else { return }
		let task = row(file)
		let made = outcome(file)
		var grouped: [String: (agent: String, model: String, spent: Spent)] = [:]
		for one in made.used {
			grouped[one.agent + "\t" + one.model, default: (one.agent, one.model, Spent())].spent.add(one.spent)
		}
		store.transaction {
			store.exec("INSERT INTO task_outcomes (project_id, task_id, seconds, turns, gate_runs, gate_first, reopens, rejections, lines_added, lines_removed, first_pass, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (project_id, task_id) DO UPDATE SET seconds = excluded.seconds, turns = excluded.turns, gate_runs = excluded.gate_runs, gate_first = excluded.gate_first, reopens = excluded.reopens, rejections = excluded.rejections, lines_added = excluded.lines_added, lines_removed = excluded.lines_removed, first_pass = excluded.first_pass, at = excluded.at", [project, task, made.seconds, made.total.turns, made.gateRuns, made.gateFirst, made.reopens, made.rejections, made.added, made.removed, made.firstPass, stamp()])
			store.exec("DELETE FROM task_outcome_models WHERE project_id = ? AND task_id = ?", [project, task])
			store.many("INSERT INTO task_outcome_models (project_id, task_id, agent, model, input, output, cache_write, cache_read, turns) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", grouped.values.map { [project, task, $0.agent, $0.model, $0.spent.input, $0.spent.output, $0.spent.cacheWrite, $0.spent.cacheRead, $0.spent.turns] })
		}
	}

	static func cost(_ args: [String]) -> Int32 {
		guard let store = store() else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		let chosen: [String]
		if let id = args.first {
			guard let file = find(id) else { return missing(id) }
			chosen = [file]
		} else {
			chosen = files()
		}
		let kept = Set(store.rows("SELECT task_id FROM task_outcomes WHERE project_id = ?", [project]).map { $0.int(0) })
		let runs = Index.graph().map { Roles.runs($0, project) } ?? []
		Base.say("task\tstatus\tsize\tin\tout\tcache_write\tcache_read\tturns\tseconds\tgates\tfirst_gate\treopens\trejections\tlines\tfirst_pass\tstored")
		var sum = Spent()
		for file in chosen {
			let made = outcome(file, runs: runs)
			let all = made.total
			sum.add(all)
			let size = get(file, "size")
			Base.say("\(get(file, "id"))\t\(get(file, "status"))\t\(size.isEmpty ? "-" : size)\t\(all.input)\t\(all.output)\t\(all.cacheWrite)\t\(all.cacheRead)\t\(all.turns)\t\(made.seconds.map(String.init) ?? "-")\t\(made.gateRuns)\t\(made.gateFirst.isEmpty ? "-" : made.gateFirst)\t\(made.reopens)\t\(made.rejections)\t+\(made.added) -\(made.removed)\t\(made.firstPass.map { $0 ? "yes" : "no" } ?? "-")\t\(kept.contains(row(file)) ? "yes" : "no")")
			if args.first != nil {
				for one in made.used.sorted(by: { $0.spent.tokens > $1.spent.tokens }) {
					Base.say("  \(one.agent)\t\(one.model)\tin \(one.spent.input)\tout \(one.spent.output)\tcache_write \(one.spent.cacheWrite)\tcache_read \(one.spent.cacheRead)\tturns \(one.spent.turns)")
				}
			}
		}
		Base.say("total: \(chosen.count) tasks, in \(sum.input), out \(sum.output), cache_write \(sum.cacheWrite), cache_read \(sum.cacheRead), \(sum.turns) turns")
		if args.first == nil, let graph = Boxes.opened(store) {
			let planned = Roles.runs(graph, project).filter { $0.task.isEmpty }
			if !planned.isEmpty { Base.say("plans: \(planned.count) loop runs on no task, in \(planned.reduce(0) { $0 + $1.number("tokens_in") - $1.number("cache_write") - $1.number("cache_read") }), out \(planned.reduce(0) { $0 + $1.number("tokens_out") }), cache_write \(planned.reduce(0) { $0 + $1.number("cache_write") }), cache_read \(planned.reduce(0) { $0 + $1.number("cache_read") })") }
		}
		return 0
	}

	static func roster() -> Int32 {
		_ = store()
		let runs = Index.graph().map { Roles.runs($0, project) } ?? []
		var held: [String: (tasks: Int, done: Int, passed: Int, rejections: Int, tokens: Int)] = [:]
		for file in files() {
			let names = named(file)
			guard !names.isEmpty else { continue }
			let made = outcome(file, runs: runs)
			for name in names {
				var one = held[name, default: (0, 0, 0, 0, 0)]
				one.tasks += 1
				one.done += made.firstPass == nil ? 0 : 1
				one.passed += made.firstPass == true ? 1 : 0
				one.rejections += made.rejections
				one.tokens += made.used.filter { $0.agent == name }.reduce(0) { $0 + $1.spent.tokens }
				held[name] = one
			}
		}
		guard !held.isEmpty else {
			Base.say("agents: no task names an agent in its notes or its session")
			return 0
		}
		Base.say("agent\ttasks\tdone\tfirst pass\trate\trejections\ttokens")
		for (name, one) in held.sorted(by: { $0.value.tasks > $1.value.tasks }) {
			Base.say("\(name)\t\(one.tasks)\t\(one.done)\t\(one.passed)\t\(one.done == 0 ? "-" : String(one.passed * 100 / one.done) + "%")\t\(one.rejections)\t\(one.tokens)")
		}
		return 0
	}

	static func watch(_ args: [String]) -> Int32 {
		guard let store = store() else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		let target = args.first ?? "all"
		let seconds = args.count > 1 ? Int(args[1]) ?? 0 : 300
		guard args.count <= 2, (1...longest).contains(seconds) else { return Base.fail("wait: seconds is a whole number from 1 to \(longest), 300 by default", 2) }
		let states = ["draft", "doing", "review", "testing", "blocked", "done"]
		guard target == "all" || states.contains(target) || find(target) != nil else { return Base.fail("usage: slybar tasks wait [id|" + states.joined(separator: "|") + "|all] [seconds]", 2) }
		var seen = store.rows("SELECT coalesce(max(id), 0) FROM task_revisions WHERE project_id = ?", [project]).first?.int(0) ?? 0
		var board = store.rows("SELECT coalesce(max(id), 0) FROM task_board_revisions WHERE project_id = ?", [project]).first?.int(0) ?? 0
		let end = Date().addingTimeInterval(TimeInterval(seconds))
		while Date() < end {
			sleep(1)
			var lines: [String] = []
			for r in store.rows("SELECT r.id, r.task_id, r.agent, r.at, r.key, r.from_value, r.to_value, coalesce(f.status, '') FROM task_revisions r LEFT JOIN tasks f ON f.project_id = r.project_id AND f.id = r.task_id WHERE r.project_id = ? AND r.id > ? ORDER BY r.id", [project, seen]) {
				seen = r.int(0)
				guard target == "all" || String(r.int(1)) == target || r.text(7) == target || (r.text(4) == "status" && r.text(6) == target) else { continue }
				lines.append("task \(r.int(1))\t\(r.text(4))\t\(r.has(5) ? r.text(5) : "-") -> \(r.has(6) ? r.text(6) : "-")\t\(r.text(2))\t\(r.text(3))")
			}
			for r in store.rows("SELECT id, key, from_value, to_value, agent, at FROM task_board_revisions WHERE project_id = ? AND id > ? ORDER BY id", [project, board]) {
				board = r.int(0)
				if target == "all" { lines.append("board\t\(r.text(1))\t\(r.has(2) ? r.text(2) : "-") -> \(r.has(3) ? r.text(3) : "-")\t\(r.text(4))\t\(r.text(5))") }
			}
			if !lines.isEmpty {
				lines.forEach(Base.say)
				return 0
			}
		}
		Base.say("wait: nothing changed for \(target) in \(seconds) s")
		return 1
	}

	static func rows(_ args: [String]) -> Int32 {
		let (named, rest) = Memory.options(args)
		guard rest.isEmpty, let store = store() else { return Base.fail("usage: slybar tasks rows [--keys <key,key>] [--status <state,state>] [--agent <session>] [--project <root|name>] [--json]", 2) }
		let keys = named["keys"].map { $0.split(separator: ",").map(String.init) } ?? fields.filter { $0 != "id" }
		guard keys.allSatisfy({ (fields.contains($0) || $0 == "targets") && $0 != "id" }) else { return Base.fail("rows: --keys names none of the keys of a task: " + fields.joined(separator: " ") + " targets", 2) }
		var home = project
		if let wanted = named["project"] {
			let found = wanted.isEmpty ? [] : store.rows("SELECT id, root FROM projects WHERE root = ?1 OR substr(root, length(root) - length(?1)) = '/' || ?1 ORDER BY root", [wanted])
			guard found.count == 1 else { return Base.fail(found.isEmpty ? "rows: no project \(wanted) in the store" : "rows: \(wanted) names \(found.count) projects: " + found.map { $0.text(1) }.joined(separator: " "), 2) }
			home = found[0].int(0)
		}
		var clause = ""
		var given: [Any?] = [home]
		if let wanted = named["status"] {
			let states = wanted.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
			guard !states.isEmpty else { return Base.fail("rows: --status names none of draft, doing, review, testing, blocked, done", 2) }
			clause += " AND status IN (" + states.map { _ in "?" }.joined(separator: ", ") + ")"
			given += states
		}
		if let wanted = named["agent"] {
			guard !wanted.isEmpty else { return Base.fail("rows: --agent names the session that holds the tasks", 2) }
			let held = (Index.graph()?.rows("SELECT source FROM edges WHERE project = $1::int AND source_kind = 'task' AND rel = 'session' AND target_kind = 'session' AND target = $2::text", [home, wanted]) ?? []).compactMap { Int($0.text(0)) }
			clause += held.isEmpty ? " AND 0 = 1" : " AND id IN (" + held.map { _ in "?" }.joined(separator: ", ") + ")"
			given += held
		}
		let kept = keys.filter { columns.contains($0) }
		var held: [Int: [String: [String]]] = [:]
		let ties = keys.filter { GraphStore.relational[$0] != nil }
		if let graph = Index.graph() {
			if !ties.isEmpty {
				for edge in graph.rows("SELECT source, CASE rel WHEN 'landed in' THEN 'commits' ELSE rel END, target FROM edges WHERE project = $1::int AND source_kind = 'task' AND rel IN (SELECT jsonb_array_elements_text($2::jsonb)) ORDER BY seq", [home, Base.text(ties.map { $0 == "commits" ? "landed in" : $0 })]) {
					if let task = Int(edge.text(0)) { held[task, default: [:]][edge.text(1), default: []].append(edge.text(2)) }
				}
			}
			if keys.contains("plan") {
				for edge in graph.rows("SELECT target, source FROM edges WHERE project = $1::int AND source_kind = 'plan' AND rel = 'planned' AND target_kind = 'task' ORDER BY seq", [home]) {
					if let task = Int(edge.text(0)) { held[task, default: [:]]["plan", default: []].append(edge.text(1)) }
				}
			}
		}
		let targets = keys.contains("targets") ? Dictionary(grouping: Index.graph().map { Targets.held($0, home) } ?? [], by: \.task).mapValues { Base.text($0.map(Targets.row)) } : [:]
		let asked = Dictionary(store.rows("SELECT task_id, count(*) FROM questions WHERE project_id = ? AND task_id IS NOT NULL AND answer IS NULL GROUP BY task_id", [home]).map { ($0.int(0), $0.int(1)) }, uniquingKeysWith: { first, _ in first })
		var found: [Json] = []
		for one in store.rows("SELECT id" + kept.map { ", CAST(\($0) AS TEXT)" }.joined() + " FROM tasks WHERE project_id = ?" + clause + " ORDER BY id", given) {
			var made: Json = ["id": String(one.int(0)), "asked": String(asked[one.int(0)] ?? 0)]
			for (at, key) in kept.enumerated() { made[key] = one.text(at + 1) }
			if keys.contains("targets") { made["targets"] = targets[one.int(0)] ?? "[]" }
			for key in keys where columns.contains(key) == false && key != "targets" {
				let targets = held[one.int(0)]?[key] ?? []
				made[key] = GraphStore.single.contains(key) || key == "plan" ? targets.first ?? "" : "[" + targets.joined(separator: ", ") + "]"
			}
			found.append(made)
		}
		if named["json"] != nil {
			Base.say(Base.text(found))
			return 0
		}
		Base.say((["id", "asked"] + keys).joined(separator: "\t"))
		for made in found {
			Base.say((["id", "asked"] + keys).map { (made[$0] as? String ?? "").replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\t"))
		}
		return 0
	}

	static func recorded(_ store: Store, _ kind: String, _ id: Int) {
		guard let graph = Index.graph() else { return }
		var project = 0
		let node = String(id)
		var attrs: Json = [:]
		var body = ""
		var edges: [GraphEdge] = []
		switch kind {
		case "question":
			guard let one = store.rows("SELECT project_id, task_id, session, label, text, answer, answered_by, answered_at, asked_by, asked_at, shape, outcome, delivered, skipped_at FROM questions WHERE id = ?", [id]).first else { return }
			project = one.int(0)
			attrs = ["label": one.text(3), "task": one.has(1) ? String(one.int(1)) : "", "session": one.text(2), "shape": one.text(10), "status": one.has(5) ? "answered" : "open", "outcome": one.text(11), "asked_by": one.text(8), "asked_at": one.text(9), "answered_by": one.text(6), "answered_at": one.text(7), "delivered": one.text(12), "skipped_at": one.text(13)]
			body = one.text(4) + (one.has(5) ? "\n\n" + one.text(5) : "")
		case "review":
			guard let one = store.rows("SELECT kind, title, dir, state, round, plan_id, rev, coalesce(verdict, '') FROM reviews WHERE id = ?", [id]).first, let found = Index.project(store, one.text(2)) else { return }
			project = found
			attrs = ["kind": one.text(0), "title": one.text(1), "state": one.text(3), "round": one.int(4), "plan": one.has(5) ? String(one.int(5)) : "", "rev": one.int(6), "verdict": one.text(7)]
			body = ([one.text(1)] + store.rows("SELECT title, why FROM review_changes WHERE review_id = ? ORDER BY n", [id]).map { $0.text(0) + "\n" + $0.text(1) } + store.rows("SELECT text FROM review_comments WHERE review_id = ? ORDER BY id", [id]).map { $0.text(0) }).joined(separator: "\n")
			if one.has(5) { edges.append(GraphEdge(found, "review", id, "of", "plan", one.int(5))) }
		default:
			guard let one = store.rows("SELECT project_id, task_id, n, agent, state, commit_sha, line, body, at FROM task_notes WHERE id = ?", [id]).first else { return }
			project = one.int(0)
			attrs = ["task": String(one.int(1)), "n": one.int(2), "agent": one.text(3), "state": one.text(4), "commit": one.text(5), "line": one.text(6), "at": one.text(8)]
			body = one.text(7)
			edges.append(GraphEdge(project, "report", node, "of", "task", one.int(1)))
		}
		graph.write(add: edges, put: [GraphNode(project, kind, node, attrs: Base.text(attrs))], with: [("INSERT INTO texts (project, kind, id, body) VALUES ($1::int, $2::text, $3::text, $4::text) ON CONFLICT (project, kind, id) DO UPDATE SET body = excluded.body", [project, kind, node, body])], who: agent)
	}

	static func imports(_ graph: GraphStore, _ store: Store) {
		guard graph.rows("SELECT 1 FROM imports WHERE name = 'records'").isEmpty else { return }
		let questions = store.rows("SELECT id FROM questions ORDER BY id").map { $0.int(0) }
		let reviews = store.rows("SELECT id FROM reviews ORDER BY id").map { $0.int(0) }
		let notes = store.rows("SELECT id FROM task_notes ORDER BY id").map { $0.int(0) }
		questions.forEach { recorded(store, "question", $0) }
		reviews.forEach { recorded(store, "review", $0) }
		notes.forEach { recorded(store, "report", $0) }
		graph.exec("INSERT INTO imports (name, rows) VALUES ('records', $1::int) ON CONFLICT (name) DO UPDATE SET rows = excluded.rows, at = now()", [questions.count + reviews.count + notes.count])
	}

	static func landed(_ file: String, _ served: [String]) {
		guard let store = store(), let graph = Index.graph() else { return }
		let task = row(file)
		let shas = store.rows("SELECT commit_sha FROM task_changes WHERE project_id = ? AND task_id = ? GROUP BY commit_sha ORDER BY min(at), min(id)", [project, task]).map { $0.text(0) }
		guard !shas.isEmpty else { return }
		if let failed = History.run(store, project, main, shas) { Base.say("history: \(failed.prefix(9)) was not recorded") }
		let plans = edges(project, task, "plan")
		graph.write(add: shas.flatMap { sha in [GraphEdge(project, "task", task, "landed in", "commit", sha, origin: "history", by: agent), GraphEdge(project, "task", task, "commits", "commit", sha, origin: "history", by: agent)] + plans.map { GraphEdge(project, "plan", $0, "landed in", "commit", sha, origin: "history", by: agent) } }, who: agent)
		snapshot?.ties = nil
		let held = Set(served)
		let others = files(status: ["doing", "review"]).filter { !held.contains(get($0, "id")) }
		guard !others.isEmpty else { return }
		var touched: [String: [String]] = [:]
		for change in store.rows("SELECT commit_sha, path FROM task_changes WHERE project_id = ? AND task_id = ? ORDER BY id", [project, task]) { touched[change.text(0), default: []].append(change.text(1)) }
		for other in others {
			let scope = items(other, "scope")
			for sha in shas {
				for path in touched[sha] ?? [] where owned(scope, path) {
					let words = "A file in the scope of task \(get(other, "id")), \(path), changed in commit \(sha.prefix(9)) from task \(get(file, "id")). Stop what you are doing, re-read it with slybar tasks brief \(get(other, "id")) and work from the latest."
					Base.say(Boxes.mark(graph, project, row(other), get(other, "session"), ("file", path, path), commit: sha, who: agent, since: "commit \(sha.prefix(9))", words: words))
				}
			}
		}
	}
}

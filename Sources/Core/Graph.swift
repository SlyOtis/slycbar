import Foundation
import Kit
import Store

enum Graph {
	static let usage = "usage: slybar graph find <terms|/regexp/> [--file path] [--symbol name] [--task id] [--top n] [--store repo|global|--all]|box <file|dir|symbol>|repo|work [--top n]|project|external|all|plan new <title> [--task id]|plan node <plan> <name> [--kind k] [--note text] [--file path|--symbol name|--dependency name|--task id] [--state planned|built]|plan edge <plan> <from name> <to name> [--rel label]|plan drop <plan>|plan list|plan <id>|path <a> <b> [--depth n]|explain <node>|affected <node> [--depth n] [--limit n]; a node is a file path, a symbol name, task:<id>, a commit sha prefix or kind:id; every graph command takes [--json|--d2|--mermaid] [--out path] [--render] [--limit n] [--depth n]; --render needs --d2 and --out and runs d2; json in a pipe"
	static let clouds = ["dependency", "external"]
	static let cylinders = ["store", "database", "table"]
	static let order = ["project", "plan", "dir", "file", "symbol", "dependency", "external", "task", "record"]
	static let calling = ["function", "method", "sql_function"]

	struct Node {
		var id: String
		var kind: String
		var label: String
		var parent = ""
		var layer = 0
		var form = ""
		var note = ""
		var path = ""
		var line: Int?
		var state = ""
	}

	struct Frame {
		var project = 0
		var name = ""
		var root = ""
		var packages: Set<String> = []

		init() {}

		init(_ store: Store, _ project: Int) {
			self.project = project
			root = store.rows("SELECT root FROM projects WHERE id = ?", [project]).first?.text(0) ?? ""
			name = (root as NSString).lastPathComponent
			packages = Set(store.rows("SELECT DISTINCT f.path FROM dependencies d JOIN files f ON f.id = d.file_id WHERE f.project_id = ?", [project]).map { Index.dir($0.text(0)) })
		}

		func place(_ dir: String) -> Int {
			dir == "." ? (packages.contains(".") ? 1 : 0) : place(Index.dir(dir)) + 1
		}

		func layer(_ kind: String, _ path: String) -> Int? {
			switch kind {
			case "file": return place(Index.dir(path)) + 1
			case "symbol": return path.isEmpty ? nil : place(Index.dir(path)) + 2
			case "dependency": return path.isEmpty ? nil : place(Index.dir(path)) + 1
			case "task": return 1
			default: return nil
			}
		}
	}

	struct Edge {
		var from: String
		var to: String
		var rel: String
		var weight: Int
	}

	struct Model {
		var title: String
		var nodes: [Node] = []
		var edges: [Edge] = []
		var places: [String: Int] = [:]
		var joins: [String: Int] = [:]
		var frame = Frame()
		var root = ""

		init(_ title: String) {
			self.title = title
		}

		init(_ title: String, _ store: Store, _ project: Int) {
			self.title = title
			frame = Frame(store, project)
		}

		func has(_ id: String) -> Bool {
			places[id] != nil
		}

		mutating func node(_ id: String, _ kind: String, _ label: String, parent: String = "", form: String = "", note: String = "", path: String = "", line: Int? = nil, state: String = "", layer: Int? = nil) {
			guard places[id] == nil else { return }
			let below = places[parent].map { nodes[$0].layer + 1 }
			places[id] = nodes.count
			nodes.append(Node(id: id, kind: kind, label: label, parent: parent, layer: layer ?? below ?? 0, form: form, note: note, path: path, line: line, state: state))
			edge(parent, id, "contains")
		}

		@discardableResult
		mutating func top() -> String {
			let id = "project:\(frame.project)"
			node(id, "project", frame.name, path: frame.root)
			return id
		}

		mutating func container(_ dir: String) -> String {
			dir == "." && !frame.packages.contains(".") ? top() : self.dir(dir)
		}

		mutating func edge(_ from: String, _ to: String, _ rel: String, _ weight: Int = 1) {
			guard !from.isEmpty, from != to, weight > 0 else { return }
			let key = from + "\t" + to + "\t" + rel
			if let at = joins[key] {
				edges[at].weight += weight
				return
			}
			joins[key] = edges.count
			edges.append(Edge(from: from, to: to, rel: rel, weight: weight))
		}

		@discardableResult
		mutating func dir(_ path: String, note: String = "") -> String {
			guard path != "." || frame.packages.contains(".") else { return top() }
			let id = "dir:" + path
			guard places[id] == nil else { return id }
			let up = path == "." ? top() : container(Index.dir(path))
			node(id, frame.packages.contains(path) ? "package" : "dir", path == "." ? frame.name : path, parent: up, note: note, path: path)
			return id
		}

		@discardableResult
		mutating func file(_ path: String) -> String {
			let id = "file:" + path
			guard places[id] == nil else { return id }
			node(id, "file", (path as NSString).lastPathComponent, parent: container(Index.dir(path)), path: path)
			return id
		}

		@discardableResult
		mutating func symbol(_ row: Row) -> String {
			let id = "symbol:\(row.int(0))"
			guard places[id] == nil else { return id }
			node(id, "symbol", (row.has(2) ? row.text(2) + "." : "") + row.text(1), parent: file(row.text(5)), form: row.text(3), note: row.text(3) + " " + String(row.text(6).prefix(160)), path: row.text(5), line: row.int(4))
			return id
		}

		@discardableResult
		mutating func dependency(_ name: String, _ info: (version: String, path: String, line: Int)?) -> String {
			let id = "dependency:" + name
			guard places[id] == nil else { return id }
			let up = info.map { container(Index.dir($0.path)) } ?? top()
			node(id, "dependency", name, parent: up, note: info?.version ?? "", path: info?.path ?? "", line: info?.line)
			return id
		}

		mutating func retain(_ wanted: Set<String>) {
			var kept = wanted
			for id in wanted {
				var up = places[id].map { nodes[$0].parent } ?? ""
				while !up.isEmpty, kept.insert(up).inserted {
					up = places[up].map { nodes[$0].parent } ?? ""
				}
			}
			nodes = nodes.filter { kept.contains($0.id) }
			edges = edges.filter { kept.contains($0.from) && kept.contains($0.to) }
			places = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($0.element.id, $0.offset) })
			joins = Dictionary(uniqueKeysWithValues: edges.enumerated().map { ($0.element.from + "\t" + $0.element.to + "\t" + $0.element.rel, $0.offset) })
		}

		mutating func use(_ from: String, _ to: String, _ weight: Int) {
			let form = places[to].map { nodes[$0].form } ?? ""
			edge(from, to, Graph.calling.contains(form) ? "calls" : "uses", weight)
		}

		mutating func limit(_ count: Int) {
			guard nodes.count > count else { return }
			var degree: [String: Int] = [:]
			var tied: Set<String> = []
			for edge in edges {
				degree[edge.from, default: 0] += 1
				degree[edge.to, default: 0] += 1
				if edge.rel != "contains" {
					tied.insert(edge.from)
					tied.insert(edge.to)
				}
			}
			let all = nodes
			func tier(_ node: Node) -> Int {
				switch node.kind {
				case "symbol": return !tied.contains(node.id) ? 3 : ["const", "variable"].contains(node.form) ? 2 : 1
				case "file": return 1
				case "command", "skill": return 2
				default: return 0
				}
			}
			let ranked = all.indices.sorted { a, b in
				let (x, y) = (tier(all[a]), tier(all[b]))
				if x != y { return x < y }
				let (p, q) = (degree[all[a].id] ?? 0, degree[all[b].id] ?? 0)
				return p != q ? p > q : a < b
			}
			retain(Set(ranked.prefix(count).map { all[$0].id }))
		}

		mutating func depth(_ count: Int) {
			let base = places[root].map { nodes[$0].layer } ?? 0
			retain(Set(nodes.filter { $0.layer <= base + count }.map(\.id)))
		}

		var json: Json {
			let listed: [Json] = nodes.map { node in
				["id": node.id, "kind": node.kind, "label": node.label, "parent": node.parent, "layer": node.layer, "form": node.form, "note": node.note, "path": node.path, "line": node.line.map { $0 as Any } ?? NSNull(), "state": node.state]
			}
			let tied: [Json] = edges.map { edge in
				["from": edge.from, "to": edge.to, "rel": edge.rel, "weight": edge.weight]
			}
			return ["title": title, "root": root, "nodes": listed, "edges": tied]
		}
	}

	static func columns(_ s: String = "s", _ f: String = "f") -> String {
		"\(s).id, \(s).name, \(s).container, \(s).kind, \(s).line, \(f).path, \(s).signature"
	}

	static func marks(_ count: Int) -> String {
		Array(repeating: "?", count: count).joined(separator: ", ")
	}

	static func score(_ terms: [String], _ expression: String) -> String {
		terms.map { _ in "(CASE WHEN strpos(lower(\(expression)), ?) > 0 THEN 1 ELSE 0 END)" }.joined(separator: " + ")
	}

	static func relative(_ given: String, _ root: String) -> String {
		let full = Memory.absolute(given)
		return full.hasPrefix(root + "/") ? String(full.dropFirst(root.count + 1)) : given
	}

	static func task(_ store: Store, _ project: Int, _ model: inout Model, _ id: Int) -> String {
		let key = "task:\(id)"
		guard !model.has(key) else { return key }
		let row = store.rows("SELECT coalesce(nullif(t.title, ''), t.slug), t.status FROM tasks t WHERE t.project_id = ? AND t.id = ?", [project, id]).first
		let up = model.top()
		model.node(key, "task", ("#\(id) " + (row?.text(0) ?? "")).trimmingCharacters(in: .whitespaces), parent: up, note: row?.text(1) ?? "")
		for solved in store.rows("SELECT s.id, s.commit_sha, s.contexts, s.tools, p.id, p.title FROM solutions s LEFT JOIN plans p ON p.id = s.plan_id WHERE s.project_id = ? AND s.task_id = ? ORDER BY s.id", [project, id]) {
			let made = "solution:\(solved.int(0))"
			model.node(made, "solution", String(solved.text(1).prefix(9)), parent: up, note: "\(solved.int(2)) lookups " + solved.text(3))
			model.edge(made, key, "solves")
			if solved.has(4) {
				model.node("plan:\(solved.int(4))", "plan", solved.text(5), layer: 0)
				model.edge(made, "plan:\(solved.int(4))", "follows")
			}
		}
		return key
	}

	static func record(_ model: inout Model, _ hit: Memory.Hit) -> String {
		let key = "record:" + hit.ref
		let up = model.top()
		model.node(key, "record", String(hit.row.q.prefix(120)), parent: up, note: hit.row.a)
		return key
	}

	static func records(_ model: inout Model, _ hits: [Memory.Hit], _ center: String) {
		let made = hits.map { record(&model, $0) }
		for (hit, id) in zip(hits, made) {
			let near = hit.score < 1 ? hit.via.map { "record:" + $0 } : nil
			let to = near.flatMap { model.has($0) ? $0 : nil } ?? center
			model.edge(id, to, "mentions")
		}
	}

	static func tie(_ model: inout Model, _ from: String, _ to: String, _ refs: Int, _ imports: Int) {
		model.edge(from, to, "imports", imports)
		model.edge(from, to, "calls", refs)
	}

	static func reach(_ store: Store, _ project: Int, _ model: inout Model, _ id: Int, _ top: Int) {
		for row in store.rows("SELECT \(columns("c", "cf")) FROM refs r JOIN symbols c ON c.id = r.caller_id JOIN files cf ON cf.id = c.file_id WHERE cf.project_id = ? AND r.symbol_id = ? GROUP BY c.id, cf.path ORDER BY count(*) DESC LIMIT ?", [project, id, top]) {
			model.symbol(row)
		}
		for row in store.rows("SELECT \(columns("t", "tf")) FROM refs r JOIN symbols t ON t.id = r.symbol_id JOIN files tf ON tf.id = t.file_id WHERE tf.project_id = ? AND r.caller_id = ? GROUP BY t.id, tf.path ORDER BY count(*) DESC LIMIT ?", [project, id, top]) {
			model.symbol(row)
		}
	}

	static func relate(_ store: Store, _ model: inout Model) {
		let ids = model.nodes.filter { $0.kind == "symbol" }.compactMap { Int($0.id.dropFirst("symbol:".count)) }
		guard !ids.isEmpty else { return }
		let list = ids.map(String.init).joined(separator: ",")
		for row in store.rows("SELECT caller_id, symbol_id, count(*) FROM refs WHERE caller_id IN (\(list)) AND symbol_id IN (\(list)) GROUP BY caller_id, symbol_id") {
			model.use("symbol:\(row.int(0))", "symbol:\(row.int(1))", row.int(2))
		}
	}

	static func locate(_ store: Store, _ project: Int, _ kind: String, _ target: String) -> (path: String, line: Int?) {
		switch kind {
		case "file":
			return (target, nil)
		case "symbol":
			let parts = target.replacingOccurrences(of: "::", with: ".").components(separatedBy: ".")
			let container = parts.count > 1 ? parts[parts.count - 2] : nil
			guard let row = store.rows("SELECT f.path, s.line FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.name = ? AND s.kind IN (\(Index.named)) AND (CAST(? AS text) IS NULL OR s.container = ?) ORDER BY s.exported DESC, f.path, s.line LIMIT 1", [project, parts.last ?? target, container, container]).first else { return ("", nil) }
			return (row.text(0), row.int(1))
		case "dependency":
			guard let row = store.rows("SELECT m.path, d.line FROM dependencies d JOIN files m ON m.id = d.file_id WHERE m.project_id = ? AND d.name = ? ORDER BY m.path, d.line LIMIT 1", [project, target]).first else { return ("", nil) }
			return (row.text(0), row.int(1))
		default:
			return ("", nil)
		}
	}

	@discardableResult
	static func planned(_ store: Store, _ project: Int, _ model: inout Model, _ row: Row, _ parent: String) -> String {
		let id = "node:\(row.int(0))"
		let place = locate(store, project, row.text(4), row.text(5))
		model.node(id, row.text(1), row.text(2), parent: parent, note: row.text(3), path: place.path, line: place.line, state: row.text(6), layer: model.frame.layer(row.text(4), place.path))
		return id
	}

	static func outside(_ store: Store, _ project: Int, _ model: inout Model, per: String, center: String = "", within: String = "", args: [Any?] = [], loose: Bool) {
		let key = per == "dir" ? "f.dir" : per == "file" ? "f.path" : "''"
		let group = per == "all" ? "d.name" : key + ", d.name"
		var declared: [String: (version: String, path: String, line: Int)] = [:]
		for row in store.rows("SELECT d.name, d.version, m.path, d.line FROM dependencies d JOIN files m ON m.id = d.file_id WHERE m.project_id = ? ORDER BY m.path, d.line", [project]) where declared[row.text(0)] == nil {
			declared[row.text(0)] = (row.text(1), row.text(2), row.int(3))
		}
		for row in store.rows("SELECT \(key), d.name, count(*) FROM imports i JOIN files f ON f.id = i.file_id JOIN dependencies d ON d.id = i.dependency_id WHERE f.project_id = ?1\(within) GROUP BY \(group)", [project] + args) {
			let from = per == "dir" ? model.dir(row.text(0)) : per == "file" ? model.file(row.text(0)) : center
			let used = model.dependency(row.text(1), declared[row.text(1)])
			model.edge(from, used, "imports", row.int(2))
		}
		guard loose else { return }
		for row in store.rows("SELECT \(key), i.to_module, count(*) FROM imports i JOIN files f ON f.id = i.file_id WHERE f.project_id = ?1 AND i.to_module IS NOT NULL AND i.dependency_id IS NULL AND i.to_module NOT LIKE '.%' AND i.to_module NOT LIKE '@/%' AND i.to_module NOT LIKE '~/%'\(within) GROUP BY \(per == "all" ? "i.to_module" : key + ", i.to_module")", [project] + args) {
			let from = per == "dir" ? model.dir(row.text(0)) : per == "file" ? model.file(row.text(0)) : center
			let up = model.top()
			model.node("external:" + row.text(1), "external", row.text(1), parent: up)
			model.edge(from, "external:" + row.text(1), "imports", row.int(2))
		}
	}

	static func plans(_ store: Store, _ project: Int, _ model: inout Model, _ terms: [String], _ paths: [String], _ names: [String], _ tasks: [Int]) {
		if !terms.isEmpty {
			let bound: [Any?] = terms
			for row in store.rows("SELECT p.id, p.title, p.task_id, (\(score(terms, "p.title"))) AS hit FROM plans p WHERE p.project_id = ? AND (\(score(terms, "p.title"))) > 0 ORDER BY hit DESC, p.id DESC LIMIT 4", bound + [project] + bound) {
				let id = "plan:\(row.int(0))"
				model.node(id, "plan", row.text(1), layer: 0)
				if row.has(2) {
					let from = Graph.task(store, project, &model, row.int(2))
					model.edge(id, from, "mentions")
				}
			}
		}
		var clauses: [String] = []
		var values: [Any?] = [project]
		if !paths.isEmpty {
			clauses.append("(n.target_kind = 'file' AND n.target IN (\(marks(paths.count))))")
			values += paths.map { $0 as Any? }
		}
		if !names.isEmpty {
			clauses.append("(n.target_kind = 'symbol' AND n.target IN (\(marks(names.count))))")
			values += names.map { $0 as Any? }
		}
		if !tasks.isEmpty {
			clauses.append("(n.target_kind = 'task' AND n.target IN (\(marks(tasks.count))))")
			values += tasks.map { String($0) as Any? }
		}
		guard !clauses.isEmpty else { return }
		for row in store.rows("SELECT p.id, p.title, n.id, n.kind, n.name, n.note, n.target_kind, n.target, n.state FROM plan_nodes n JOIN plans p ON p.id = n.plan_id WHERE p.project_id = ? AND (\(clauses.joined(separator: " OR "))) ORDER BY p.id DESC, n.id LIMIT 40", values) {
			let plan = "plan:\(row.int(0))"
			model.node(plan, "plan", row.text(1), layer: 0)
			planned(store, project, &model, Array(row.dropFirst(2)), plan)
		}
	}

	static func find(_ store: Store, _ project: Int, _ root: String, _ here: String, _ words: [String], _ named: [String: String]) -> Model? {
		let patterns = words.filter { $0.hasPrefix("/") && $0.hasSuffix("/") && $0.count > 2 }
		let text = words.filter { !patterns.contains($0) }.joined(separator: " ")
		let terms = Memory.terms(text, 12)
		let file = named["file"].flatMap { $0.isEmpty ? nil : relative($0, root) }
		let name = named["symbol"].flatMap { $0.isEmpty ? nil : $0 }
		var wanted: Int?
		if let given = named["task"] {
			guard let id = Int(given) else {
				_ = Base.fail(usage, 2)
				return nil
			}
			wanted = id
		}
		guard !terms.isEmpty || !patterns.isEmpty || file != nil || name != nil || wanted != nil else {
			_ = Base.fail(usage, 2)
			return nil
		}
		let top = Int(named["top"] ?? "") ?? 8
		let banks = Memory.scope(store, named, here)
		var model = Model("find " + words.joined(separator: " "), store, project)
		var hits: [Memory.Hit] = []
		var held: Set<String> = []
		func take(_ list: [Memory.Hit]) {
			for hit in list where held.insert(hit.ref).inserted { hits.append(hit) }
		}
		if !terms.isEmpty || !patterns.isEmpty {
			take(Memory.rank(store, banks, text, patterns: patterns, top: top))
		}
		let bound: [Any?] = terms
		var files: [(id: Int, path: String)] = []
		var symbols: [Row] = []
		if !terms.isEmpty {
			for row in store.rows("SELECT f.id, f.path, (\(score(terms, "f.path"))) AS hit FROM files f WHERE f.project_id = ? AND (\(score(terms, "f.path"))) > 0 ORDER BY hit DESC, length(f.path) LIMIT ?", bound + [project] + bound + [top]) {
				files.append((row.int(0), row.text(1)))
			}
			symbols += store.rows("SELECT \(columns()), (\(score(terms, "s.name"))) AS hit FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.kind IN (\(Index.named)) AND (\(score(terms, "s.name"))) > 0 ORDER BY hit DESC, length(s.name), f.path LIMIT ?", bound + [project] + bound + [top])
		}
		if let file, let row = store.rows("SELECT id, path FROM files WHERE project_id = ? AND path = ?", [project, file]).first, !files.contains(where: { $0.id == row.int(0) }) {
			files.append((row.int(0), row.text(1)))
		}
		if let name {
			symbols += store.rows("SELECT \(columns()) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.name = ? AND s.kind IN (\(Index.named)) ORDER BY f.path, s.line LIMIT 6", [project, name])
		}
		var seen: Set<Int> = []
		symbols = symbols.filter { seen.insert($0.int(0)).inserted }
		for seed in files {
			let id = model.file(seed.path)
			for row in store.rows("SELECT f.path, l.refs, l.imports FROM file_links l JOIN files f ON f.id = l.to_id WHERE l.project_id = ? AND l.from_id = ? ORDER BY l.refs + l.imports DESC, f.path LIMIT 6", [project, seed.id]) {
				let other = model.file(row.text(0))
				tie(&model, id, other, row.int(1), row.int(2))
			}
			for row in store.rows("SELECT f.path, l.refs, l.imports FROM file_links l JOIN files f ON f.id = l.from_id WHERE l.project_id = ? AND l.to_id = ? ORDER BY l.refs + l.imports DESC, f.path LIMIT 6", [project, seed.id]) {
				let other = model.file(row.text(0))
				tie(&model, other, id, row.int(1), row.int(2))
			}
		}
		for seed in symbols {
			model.symbol(seed)
			reach(store, project, &model, seed.int(0), 6)
		}
		var tasks: [Int] = wanted.map { [$0] } ?? []
		if !terms.isEmpty {
			for row in store.rows("SELECT t.id, (\(score(terms, "t.title || ' ' || t.slug"))) AS hit FROM tasks t WHERE t.project_id = ? AND (\(score(terms, "t.title || ' ' || t.slug"))) > 0 ORDER BY hit DESC, t.id DESC LIMIT ?", bound + [project] + bound + [top]) where !tasks.contains(row.int(0)) {
				tasks.append(row.int(0))
			}
		}
		for id in tasks {
			_ = Graph.task(store, project, &model, id)
		}
		if let wanted {
			let from = Graph.task(store, project, &model, wanted)
			for row in store.rows("SELECT target, count(*) FROM task_contexts WHERE project_id = ? AND task_id = ? AND tool = 'Read' GROUP BY target", [project, wanted]) {
				let target = row.text(0)
				let inside = target.hasPrefix(root + "/") ? String(target.dropFirst(root.count + 1)) : target.hasPrefix(root + "-") ? String(target.drop { $0 != "/" }.dropFirst()) : ""
				guard !inside.isEmpty, !store.rows("SELECT 1 FROM files WHERE project_id = ? AND path = ?", [project, inside]).isEmpty else { continue }
				let to = model.file(inside)
				model.edge(from, to, "read", row.int(1))
			}
		}
		var paths = files.map(\.path)
		if let file, !paths.contains(file) { paths.append(file) }
		if !paths.isEmpty {
			var values: [Any?] = [project]
			values += paths.map { $0 as Any? }
			for row in store.rows("SELECT c.task_id, c.path, count(DISTINCT c.commit_sha) FROM task_changes c WHERE c.project_id = ? AND c.path IN (\(marks(paths.count))) GROUP BY c.task_id, c.path ORDER BY max(c.at) DESC LIMIT 20", values) {
				let from = Graph.task(store, project, &model, row.int(0))
				let to = model.file(row.text(1))
				model.edge(from, to, "changed", row.int(2))
			}
		}
		var names = Set(symbols.map { $0.text(1) })
		if let name { names.insert(name) }
		let sorted = names.sorted()
		take(Memory.linked(store, project, banks, paths: paths, symbols: sorted, task: wanted, top: top))
		for hit in hits {
			let id = record(&model, hit)
			for link in (Index.graph()?.neighbours(project, "record", String(hit.row.id)) ?? []).filter({ ["file", "folder", "symbol", "task"].contains($0.kind) }) {
				switch link.kind {
				case "file":
					let other = model.file(link.path)
					model.edge(id, other, "mentions")
				case "folder":
					let other = model.dir(link.path)
					model.edge(id, other, "mentions")
				case "symbol":
					guard let row = store.rows("SELECT \(columns()) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND f.path = ? AND s.name = ? AND s.kind IN (\(Index.named)) ORDER BY s.line LIMIT 1", [project, link.path, link.path.isEmpty ? link.id : String(link.id.dropFirst(link.path.count + 1))]).first else { continue }
					let other = model.symbol(row)
					model.edge(id, other, "mentions")
				default:
					let other = Graph.task(store, project, &model, Int(link.id) ?? 0)
					model.edge(id, other, "mentions")
				}
			}
		}
		relate(store, &model)
		plans(store, project, &model, terms, paths, sorted, tasks)
		return model
	}

	static func fileBox(_ store: Store, _ project: Int, _ banks: [Memory.Bank], _ file: Row) -> Model {
		let path = file.text(1)
		var model = Model(path, store, project)
		let center = model.file(path)
		model.root = center
		for row in store.rows("SELECT \(columns()) FROM symbols s JOIN files f ON f.id = s.file_id JOIN symbol_uses u ON u.symbol_id = s.id WHERE u.project_id = ? AND s.file_id = ? AND s.kind IN (\(Index.named)) AND (s.kind NOT IN ('const','variable') OR u.outside > 0) ORDER BY s.kind IN ('const','variable'), u.refs + u.calls DESC, s.line LIMIT 12", [project, file.int(0)]) {
			model.symbol(row)
			reach(store, project, &model, row.int(0), 4)
		}
		relate(store, &model)
		for row in store.rows("SELECT f.path, l.refs, l.imports FROM file_links l JOIN files f ON f.id = l.to_id WHERE l.project_id = ? AND l.from_id = ? ORDER BY l.refs + l.imports DESC, f.path LIMIT 20", [project, file.int(0)]) {
			let other = model.file(row.text(0))
			tie(&model, center, other, row.int(1), row.int(2))
		}
		for row in store.rows("SELECT f.path, l.refs, l.imports FROM file_links l JOIN files f ON f.id = l.from_id WHERE l.project_id = ? AND l.to_id = ? ORDER BY l.refs + l.imports DESC, f.path LIMIT 20", [project, file.int(0)]) {
			let other = model.file(row.text(0))
			tie(&model, other, center, row.int(1), row.int(2))
		}
		for row in store.rows("SELECT i.to_dir, count(*) FROM imports i JOIN files f ON f.id = i.file_id WHERE f.project_id = ? AND i.file_id = ? AND i.to_dir IS NOT NULL GROUP BY i.to_dir", [project, file.int(0)]) {
			let other = model.dir(row.text(0))
			model.edge(center, other, "imports", row.int(1))
		}
		outside(store, project, &model, per: "all", center: center, within: " AND f.id = ?2", args: [file.int(0)], loose: true)
		for row in store.rows("SELECT c.task_id, count(DISTINCT c.commit_sha) FROM task_changes c WHERE c.project_id = ? AND c.path = ? GROUP BY c.task_id ORDER BY max(c.at) DESC LIMIT 10", [project, path]) {
			let from = Graph.task(store, project, &model, row.int(0))
			model.edge(from, center, "changed", row.int(1))
		}
		let up = model.top()
		for row in store.rows("SELECT r.id, r.tokens, r.count FROM recurrences r JOIN recurrence_uses u ON u.recurrence_id = r.id WHERE u.project_id = ? AND u.path = ? GROUP BY r.id ORDER BY r.tokens * r.count DESC, r.id LIMIT 8", [project, path]) {
			let made = "recurrence:\(row.int(0))"
			model.node(made, "recurrence", "\(row.int(1)) tokens in \(row.int(2)) places", parent: up)
			for place in store.rows("SELECT DISTINCT path FROM recurrence_uses WHERE recurrence_id = ? AND project_id = ? ORDER BY path LIMIT 12", [row.int(0), project]) {
				let held = model.file(place.text(0))
				model.edge(made, held, "repeats")
			}
		}
		records(&model, Memory.linked(store, project, banks, paths: [path], top: 12), center)
		return model
	}

	static func dirBox(_ store: Store, _ project: Int, _ banks: [Memory.Bank], _ dir: String) -> Model {
		var model = Model(dir, store, project)
		let center = model.dir(dir)
		model.root = center
		func within(_ alias: String) -> String {
			"(\(alias).dir = ?2 OR \(alias).dir LIKE ?2 || '/%')"
		}
		var members: [String] = []
		for row in store.rows("SELECT f.path FROM files f JOIN file_uses u ON u.file_id = f.id WHERE f.project_id = ?1 AND f.dir = ?2 ORDER BY u.used_by + u.importers DESC, f.path LIMIT 12", [project, dir]) {
			members.append(row.text(0))
			model.file(row.text(0))
		}
		for row in store.rows("SELECT dir FROM dir_uses WHERE project_id = ?1 AND depth = ?3 AND dir LIKE ?2 || '/%' ORDER BY files DESC, dir LIMIT 12", [project, dir, dir.split(separator: "/").count + 1]) {
			model.dir(row.text(0))
		}
		for row in store.rows("SELECT b.dir, sum(l.refs), sum(l.imports) FROM file_links l JOIN files a ON a.id = l.from_id JOIN files b ON b.id = l.to_id WHERE l.project_id = ?1 AND \(within("a")) AND NOT \(within("b")) GROUP BY b.dir ORDER BY sum(l.refs) + sum(l.imports) DESC LIMIT 20", [project, dir]) {
			let other = model.dir(row.text(0))
			tie(&model, center, other, row.int(1), row.int(2))
		}
		for row in store.rows("SELECT a.dir, sum(l.refs), sum(l.imports) FROM file_links l JOIN files a ON a.id = l.from_id JOIN files b ON b.id = l.to_id WHERE l.project_id = ?1 AND \(within("b")) AND NOT \(within("a")) GROUP BY a.dir ORDER BY sum(l.refs) + sum(l.imports) DESC LIMIT 20", [project, dir]) {
			let other = model.dir(row.text(0))
			tie(&model, other, center, row.int(1), row.int(2))
		}
		for row in store.rows("SELECT i.to_dir, count(*) FROM imports i JOIN files f ON f.id = i.file_id WHERE f.project_id = ?1 AND \(within("f")) AND i.to_dir IS NOT NULL AND NOT (i.to_dir = ?2 OR i.to_dir LIKE ?2 || '/%') GROUP BY i.to_dir ORDER BY count(*) DESC LIMIT 20", [project, dir]) {
			let other = model.dir(row.text(0))
			model.edge(center, other, "imports", row.int(1))
		}
		for row in store.rows("SELECT f.dir, count(*) FROM imports i JOIN files f ON f.id = i.file_id WHERE f.project_id = ?1 AND (i.to_dir = ?2 OR i.to_dir LIKE ?2 || '/%') AND NOT \(within("f")) GROUP BY f.dir ORDER BY count(*) DESC LIMIT 20", [project, dir]) {
			let other = model.dir(row.text(0))
			model.edge(other, center, "imports", row.int(1))
		}
		outside(store, project, &model, per: "all", center: center, within: " AND \(within("f"))", args: [dir], loose: true)
		for row in store.rows("SELECT c.task_id, count(DISTINCT c.commit_sha) FROM task_changes c WHERE c.project_id = ?1 AND c.path LIKE ?2 || '/%' GROUP BY c.task_id ORDER BY max(c.at) DESC LIMIT 10", [project, dir]) {
			let from = Graph.task(store, project, &model, row.int(0))
			model.edge(from, center, "changed", row.int(1))
		}
		records(&model, Memory.linked(store, project, banks, paths: [dir] + members, top: 12), center)
		return model
	}

	static func symbolBox(_ store: Store, _ project: Int, _ banks: [Memory.Bank], _ given: String) -> Model? {
		let parts = given.replacingOccurrences(of: "::", with: ".").components(separatedBy: ".")
		let name = parts.last ?? given
		let container = parts.count > 1 ? parts[parts.count - 2] : nil
		let defs = store.rows("SELECT \(columns()), s.file_id FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.name = ? AND s.kind IN (\(Index.named)) AND (CAST(? AS text) IS NULL OR s.container = ? OR f.path LIKE '%' || ? || '%') ORDER BY f.path, s.line LIMIT 4", [project, name, container, container, container])
		guard !defs.isEmpty else {
			_ = Base.fail("graph: \(given) is no file, folder or symbol in the index")
			return nil
		}
		var model = Model(given, store, project)
		var first = ""
		for def in defs {
			let center = model.symbol(def)
			if first.isEmpty {
				first = center
				model.root = center
			}
			reach(store, project, &model, def.int(0), 10)
			for row in store.rows("SELECT f.path, count(*) FROM refs r JOIN files f ON f.id = r.file_id WHERE f.project_id = ? AND r.symbol_id = ? AND r.caller_id IS NULL GROUP BY f.path ORDER BY count(*) DESC LIMIT 6", [project, def.int(0)]) {
				let from = model.file(row.text(0))
				model.edge(from, center, "calls", row.int(1))
			}
			outside(store, project, &model, per: "all", center: center, within: " AND f.id = ?2", args: [def.int(7)], loose: true)
			for row in store.rows("SELECT c.task_id, count(DISTINCT c.commit_sha) FROM task_change_symbols x JOIN task_changes c ON c.id = x.change_id WHERE c.project_id = ? AND c.path = ? AND x.name = ? GROUP BY c.task_id ORDER BY max(c.at) DESC LIMIT 10", [project, def.text(5), name]) {
				let from = Graph.task(store, project, &model, row.int(0))
				model.edge(from, center, "changed", row.int(1))
			}
		}
		relate(store, &model)
		records(&model, Memory.linked(store, project, banks, symbols: [name], top: 12), first)
		return model
	}

	static func box(_ store: Store, _ project: Int, _ root: String, _ here: String, _ given: String) -> Model? {
		let banks = Memory.scope(store, [:], here)
		let absolute = given.hasPrefix("/") ? given : here + "/" + given
		let local = Resolver.normal(absolute.hasPrefix(root + "/") ? String(absolute.dropFirst(root.count + 1)) : given) ?? given
		for path in [local, given] {
			if let file = store.rows("SELECT id, path FROM files WHERE project_id = ? AND path = ?", [project, path]).first {
				return fileBox(store, project, banks, file)
			}
			if !store.rows("SELECT 1 FROM dir_uses WHERE project_id = ? AND dir = ?", [project, path]).isEmpty {
				return dirBox(store, project, banks, path)
			}
		}
		return symbolBox(store, project, banks, given)
	}

	static func repo(_ store: Store, _ project: Int, _ root: String, _ limit: Int) -> Model {
		var model = Model((root as NSString).lastPathComponent, store, project)
		var known: Set<String> = []
		model.top()
		for row in store.rows("SELECT f.dir, count(*), sum(f.lines) FROM files f WHERE f.project_id = ? GROUP BY f.dir ORDER BY f.dir", [project]) {
			known.insert(row.text(0))
			model.dir(row.text(0), note: "\(row.int(1)) files, \(row.int(2)) lines")
		}
		for row in store.rows("SELECT a.dir, b.dir, sum(l.refs), sum(l.imports) FROM file_links l JOIN files a ON a.id = l.from_id JOIN files b ON b.id = l.to_id WHERE l.project_id = ? AND a.dir != b.dir GROUP BY a.dir, b.dir", [project]) {
			let from = model.dir(row.text(0)), to = model.dir(row.text(1))
			tie(&model, from, to, row.int(2), row.int(3))
		}
		for row in store.rows("SELECT g.dir, i.to_dir, count(*) FROM imports i JOIN files g ON g.id = i.file_id WHERE g.project_id = ? AND i.to_dir IS NOT NULL AND g.dir != i.to_dir GROUP BY g.dir, i.to_dir", [project]) where known.contains(row.text(1)) {
			let from = model.dir(row.text(0)), to = model.dir(row.text(1))
			model.edge(from, to, "imports", row.int(2))
		}
		for row in store.rows("SELECT f.path FROM files f JOIN file_uses u ON u.file_id = f.id WHERE f.project_id = ? ORDER BY u.used_by + u.importers DESC, f.path LIMIT ?", [project, limit]) {
			model.file(row.text(0))
		}
		for row in store.rows("SELECT \(columns()) FROM symbols s JOIN files f ON f.id = s.file_id JOIN symbol_uses u ON u.symbol_id = s.id WHERE u.project_id = ? AND s.kind IN (\(Index.named)) AND (s.kind NOT IN ('const','variable') OR u.outside > 0) ORDER BY s.kind IN ('const','variable'), u.refs + u.calls DESC, f.path, s.line LIMIT ?", [project, limit]) {
			model.symbol(row)
		}
		relate(store, &model)
		outside(store, project, &model, per: "dir", loose: false)
		return model
	}

	static func external(_ store: Store, _ project: Int, _ root: String) -> Model {
		var model = Model("external " + (root as NSString).lastPathComponent, store, project)
		outside(store, project, &model, per: "dir", loose: true)
		return model
	}

	static func depends(_ store: Store, _ named: [String: [Int]]) -> [(from: Int, to: Int)] {
		var found: [(from: Int, to: Int)] = []
		for row in store.rows("SELECT DISTINCT f.project_id, d.name FROM dependencies d JOIN files f ON f.id = d.file_id") {
			let last = (row.text(1).split(separator: "/").last.map(String.init) ?? row.text(1)).lowercased()
			for other in named[last] ?? [] where other != row.int(0) {
				found.append((row.int(0), other))
			}
		}
		return found
	}

	static func all(_ store: Store) -> Model {
		var model = Model("projects")
		var named: [String: [Int]] = [:]
		for row in store.rows("SELECT p.id, p.root, (SELECT count(*) FROM files f WHERE f.project_id = p.id) FROM projects p ORDER BY p.root") {
			let name = (row.text(1) as NSString).lastPathComponent
			model.node("project:\(row.int(0))", "project", name, note: "\(row.int(2)) files", path: row.text(1))
			named[name.lowercased(), default: []].append(row.int(0))
		}
		for tie in depends(store, named) {
			model.edge("project:\(tie.from)", "project:\(tie.to)", "depends")
		}
		return model
	}

	static func whole(_ store: Store, _ project: Int, _ root: String, _ limit: Int) -> Model {
		var model = Model((root as NSString).lastPathComponent, store, project)
		let head = model.top()
		var named: [String: [Int]] = [:]
		for row in store.rows("SELECT id, root FROM projects") {
			named[(row.text(1) as NSString).lastPathComponent.lowercased(), default: []].append(row.int(0))
		}
		func other(_ id: Int) -> String {
			let key = "project:\(id)"
			if let row = store.rows("SELECT root FROM projects WHERE id = ?", [id]).first {
				model.node(key, "project", (row.text(0) as NSString).lastPathComponent, path: row.text(0), layer: 0)
			}
			return key
		}
		for tie in depends(store, named) where tie.from == project || tie.to == project {
			let from = tie.from == project ? head : other(tie.from)
			let to = tie.to == project ? head : other(tie.to)
			model.edge(from, to, "depends")
		}
		for row in store.rows("SELECT id FROM tasks WHERE project_id = ? ORDER BY id DESC LIMIT ?", [project, limit]) {
			let key = Graph.task(store, project, &model, row.int(0))
			for name in Tasks.edges(project, row.int(0), "repos") {
				for id in named[(name.split(separator: "/").last.map(String.init) ?? name).lowercased()] ?? [] where id != project {
					let to = other(id)
					model.edge(key, to, "spans")
				}
			}
		}
		for row in store.rows("SELECT id, title, task_id FROM plans WHERE project_id = ? ORDER BY id DESC LIMIT ?", [project, limit]) {
			let key = "plan:\(row.int(0))"
			model.node(key, "plan", row.text(1), layer: 0)
			if row.has(2) {
				let to = Graph.task(store, project, &model, row.int(2))
				model.edge(key, to, "mentions")
			}
		}
		var sources: [String: String] = [:]
		for row in store.rows("SELECT id, text, task_id, answer IS NULL FROM questions WHERE project_id = ? ORDER BY id DESC LIMIT ?", [project, limit]) {
			let key = "question:\(row.int(0))"
			sources["question:\(row.int(0))"] = key
			model.node(key, "question", String(row.text(1).prefix(90)), parent: head, note: row.int(3) == 1 ? "open" : "answered")
			if row.has(2) {
				let to = Graph.task(store, project, &model, row.int(2))
				model.edge(key, to, "asks")
			}
		}
		for row in store.rows("SELECT id, n, q, a FROM memory_records WHERE project_id = ? AND replaced_by IS NULL ORDER BY id DESC LIMIT ?", [project, limit]) {
			let key = "record:p" + row.text(1)
			model.node(key, "record", String(row.text(2).prefix(120)), parent: head, note: row.text(3))
			sources["record:\(row.int(0))"] = key
		}
		for row in Index.graph()?.rows("SELECT source_kind, source, rel, target_kind, target, path FROM edges WHERE project = $1::int AND source_kind IN ('task', 'record', 'question') AND target_kind IN ('task', 'question', 'file', 'folder', 'symbol') ORDER BY seq DESC LIMIT $2::int", [project, limit * 20]) ?? [] {
			let from = row.text(0) == "task" ? "task:" + row.text(1) : sources[row.text(0) + ":" + row.text(1)] ?? ""
			guard model.has(from) else { continue }
			switch row.text(3) {
			case "task":
				let to = "task:" + row.text(4)
				if model.has(to) { model.edge(from, to, row.text(2)) }
			case "question":
				let to = "question:" + row.text(4)
				if model.has(to) { model.edge(from, to, row.text(2)) }
			case "file":
				guard !row.text(5).isEmpty else { continue }
				let to = model.file(row.text(5))
				model.edge(from, to, row.text(2))
			case "folder":
				guard !row.text(5).isEmpty else { continue }
				let to = model.dir(row.text(5))
				model.edge(from, to, row.text(2))
			case "symbol":
				guard let found = store.rows("SELECT \(columns()) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND f.path = ? AND s.name = ? AND s.kind IN (\(Index.named)) ORDER BY s.line LIMIT 1", [project, row.text(5), row.text(5).isEmpty ? row.text(4) : String(row.text(4).dropFirst(row.text(5).count + 1))]).first else { continue }
				let to = model.symbol(found)
				model.edge(from, to, row.text(2))
			default:
				continue
			}
		}
		let fm = FileManager.default
		for name in ((try? fm.contentsOfDirectory(atPath: root + "/.claude/agents")) ?? []).filter({ $0.hasSuffix(".md") }).sorted() {
			model.node("agent:" + name, "agent", (name as NSString).deletingPathExtension, parent: head, path: ".claude/agents/" + name)
		}
		for name in ((try? fm.contentsOfDirectory(atPath: root + "/.claude/skills")) ?? []).sorted() where fm.fileExists(atPath: root + "/.claude/skills/" + name + "/SKILL.md") {
			model.node("skill:" + name, "skill", name, parent: head, path: ".claude/skills/" + name + "/SKILL.md")
		}
		return model
	}

	static func hang(_ model: inout Model, _ owner: String, _ key: String, _ seen: Trail.Seen, _ span: (String, String) -> String) {
		let tools = Dictionary(grouping: seen.uses.values, by: \.tool).map { (name: $0.key, uses: $0.value, count: $0.value.reduce(0) { $0 + $1.count }) }.sorted { ($1.count, $0.name) < ($0.count, $1.name) }
		for tool in tools {
			let id = "tool:" + key + ":" + tool.name
			let parts = tool.name.components(separatedBy: "__")
			let from = tool.uses.map(\.from).filter { !$0.isEmpty }.min() ?? "", to = tool.uses.map(\.to).max() ?? ""
			model.node(id, "tool", parts.count > 2 && parts[0] == "mcp" ? parts.dropFirst().joined(separator: " ") : tool.name, parent: owner, note: "\(tool.count) calls · " + span(from, to))
			model.edge(owner, id, "calls", tool.count)
			for use in tool.uses.filter({ !$0.kind.isEmpty }).sorted(by: { ($1.count, $0.target) < ($0.count, $1.target) }).prefix(10) {
				let note = "\(use.count) " + use.rel + " · " + span(use.from, use.to)
				var target = use.kind + ":" + use.target
				switch use.kind {
				case "file", "dir":
					model.node(target, use.kind, (use.target as NSString).lastPathComponent, parent: id, note: note, path: use.target)
				case "command", "agent":
					target = use.kind + ":" + key + ":" + use.target
					model.node(target, use.kind, use.target, parent: id, note: note)
				default:
					model.node(target, use.kind, use.target, parent: id, note: note)
				}
				model.edge(id, target, use.rel, use.count)
			}
		}
	}

	static func work(_ store: Store, _ project: Int, _ root: String, _ top: Int) -> Model {
		var model = Model("work " + (root as NSString).lastPathComponent, store, project)
		let head = model.top()
		let fm = FileManager.default
		let fine = ISO8601DateFormatter()
		fine.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		let plain = ISO8601DateFormatter()
		let short = DateFormatter()
		short.dateFormat = "MM-dd HH:mm"
		func moment(_ at: String) -> String {
			(fine.date(from: at) ?? plain.date(from: at)).map(short.string) ?? ""
		}
		func span(_ from: String, _ to: String) -> String {
			let a = moment(from), b = moment(to)
			return a == b || b.isEmpty ? a : a.prefix(5) == b.prefix(5) ? a + "–" + b.suffix(5) : a + " – " + b
		}
		for tree in Consent.worktrees(root, store) {
			let path = tree["path"] as? String ?? "", branch = tree["branch"] as? String ?? ""
			let id = "worktree:" + path
			let facts = ["ahead \(tree["ahead"] as? Int ?? 0)", "behind \(tree["behind"] as? Int ?? 0)"] + ((tree["dirty"] as? Int ?? 0) > 0 ? ["\(tree["dirty"] as? Int ?? 0) dirty"] : []) + (tree["merged"] as? Bool == true ? ["merged"] : [])
			model.node(id, "worktree", branch.isEmpty ? (path as NSString).lastPathComponent : branch, parent: head, note: facts.joined(separator: " · ") + " · " + (tree["subject"] as? String ?? ""), path: path, state: tree["stale"] as? Bool == true ? "stale" : "")
			if let held = tree["task"] as? Json, let number = held["id"] as? Int {
				model.edge(id, task(store, project, &model, number), "builds")
			}
			let primary = tree["primary"] as? String ?? ""
			if !primary.isEmpty, !branch.isEmpty {
				for line in Base.run("/usr/bin/git", ["-C", root, "diff", "--numstat", "--no-renames", primary + "..." + branch]).out.split(separator: "\n").prefix(24) {
					let parts = line.split(separator: "\t").map(String.init)
					guard parts.count == 3 else { continue }
					let file = "file:" + parts[2]
					model.node(file, "file", (parts[2] as NSString).lastPathComponent, parent: id, note: "+" + parts[0] + " -" + parts[1] + " on " + branch, path: parts[2])
					model.edge(id, file, "changes", (Int(parts[0]) ?? 0) + (Int(parts[1]) ?? 0))
				}
			}
		}
		let live = Dictionary(Agents.all().map { ($0.id, $0.name) }) { first, _ in first }
		let folder = Base.claude + "/projects/" + String(root.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
		let logs = ((try? fm.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".jsonl") }.map { name in
			(name: String(name.dropLast(6)), at: ((try? fm.attributesOfItem(atPath: folder + "/" + name))?[.modificationDate] as? Date) ?? .distantPast)
		}.sorted { $0.at > $1.at }.prefix(top)
		for log in logs {
			let seen = Trail.calls(folder + "/" + log.name + ".jsonl", root)
			guard seen.total > 0 else { continue }
			let id = "session:" + log.name
			let name = live[log.name] ?? ""
			let held = name.isEmpty ? [] : Tasks.sessions(project, [name]).map(\.task)
			let tasks = held.map { task(store, project, &model, $0) }
			model.node(id, "session", name.isEmpty ? (seen.slug.isEmpty ? String(log.name.prefix(8)) : seen.slug) : name, parent: tasks.first ?? head, note: seen.model + " · \(seen.total) calls · " + span(seen.from, seen.to), state: name.isEmpty ? "" : "live")
			for other in tasks.dropFirst() {
				model.edge(other, id, "worked by")
			}
			hang(&model, id, log.name, seen, span)
			let side = folder + "/" + log.name + "/subagents"
			var spawned: [String: Trail.Seen] = [:]
			for meta in ((try? fm.contentsOfDirectory(atPath: side)) ?? []).filter({ $0.hasSuffix(".meta.json") }) {
				let kind = Base.json(side + "/" + meta)["agentType"] as? String ?? "general-purpose"
				let ran = Trail.calls(side + "/" + String(meta.dropLast(10)) + ".jsonl", root)
				var sum = spawned[kind] ?? Trail.Seen()
				sum.model = ran.model.isEmpty ? sum.model : ran.model
				sum.from = [sum.from, ran.from].filter { !$0.isEmpty }.min() ?? ""
				sum.to = max(sum.to, ran.to)
				sum.total += ran.total
				for (key, use) in ran.uses {
					var joined = sum.uses[key] ?? Trail.Use(tool: use.tool, kind: use.kind, target: use.target, rel: use.rel, from: use.from)
					joined.count += use.count
					joined.from = min(joined.from, use.from)
					joined.to = max(joined.to, use.to)
					sum.uses[key] = joined
				}
				spawned[kind] = sum
			}
			for (kind, sum) in spawned.sorted(by: { $0.key < $1.key }) where sum.total > 0 {
				let agent = "agent:" + log.name + ":" + kind
				model.node(agent, "agent", kind, parent: id, note: sum.model + " · \(sum.total) calls · " + span(sum.from, sum.to))
				model.edge(id, agent, "spawns")
				hang(&model, agent, log.name + ":" + kind, sum, span)
			}
		}
		return model
	}

	static func fresh(_ store: Store, _ project: Int, _ root: String, _ title: String, _ task: Int?) -> Int? {
		let sha = Base.run("/usr/bin/git", ["-C", root, "rev-parse", "HEAD"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
		guard let made = store.rows("INSERT INTO plans (project_id, title, task_id, commit_sha, at) VALUES (?, ?, ?, ?, ?) RETURNING id", [project, title, task, sha, Tasks.stamp()]).first?.int(0) else { return nil }
		if let task { Index.graph()?.write(add: [GraphEdge(project, "task", task, "plan", "plan", made, commit: sha)]) }
		return made
	}

	static func plan(_ store: Store, _ project: Int, _ root: String, _ args: [String], _ named: [String: String], _ given: Set<String>) -> Int32 {
		func found(_ text: String) -> (id: Int, title: String)? {
			guard let id = Int(text), let row = store.rows("SELECT id, title FROM plans WHERE id = ? AND project_id = ?", [id, project]).first else {
				_ = Base.fail("graph: no plan \(text)")
				return nil
			}
			return (id, row.text(1))
		}
		func ruled(_ id: Int) -> Bool {
			!store.rows("SELECT 1 FROM tasks WHERE project_id = ? AND id = ?", [project, id]).isEmpty
		}
		guard let first = args.first else { return Base.fail(usage, 2) }
		switch first {
		case "new":
			let title = args.dropFirst().joined(separator: " ")
			guard !title.isEmpty else { return Base.fail(usage, 2) }
			var task: Int?
			if let text = named["task"] {
				guard let id = Int(text), ruled(id) else { return Base.fail("graph: no task \(text)") }
				task = id
			}
			guard let made = fresh(store, project, root, title, task) else { return Base.fail("graph: cannot write the plan") }
			Base.say(String(made))
			return 0
		case "node":
			guard args.count >= 3 else { return Base.fail(usage, 2) }
			guard let plan = found(args[1]) else { return 1 }
			let name = args.dropFirst(2).joined(separator: " ")
			let targets = ["file", "symbol", "dependency", "task"].filter { named[$0] != nil }
			guard targets.count <= 1 else { return Base.fail(usage, 2) }
			var target: (kind: String, value: String)?
			if let kind = targets.first {
				let value = named[kind] ?? ""
				guard !value.isEmpty else { return Base.fail(usage, 2) }
				if kind == "task" {
					guard let id = Int(value), ruled(id) else { return Base.fail("graph: no task \(value)") }
					target = (kind, String(id))
				} else {
					target = (kind, kind == "file" ? relative(value, root) : value)
				}
			}
			if let state = named["state"], !["planned", "built"].contains(state) { return Base.fail(usage, 2) }
			if let kind = named["kind"], kind.isEmpty { return Base.fail(usage, 2) }
			if let held = store.rows("SELECT id FROM plan_nodes WHERE plan_id = ? AND name = ?", [plan.id, name]).first {
				var sets: [String] = []
				var values: [Any?] = []
				if let kind = named["kind"] {
					sets.append("kind = ?")
					values.append(kind)
				}
				if let note = named["note"] {
					sets.append("note = ?")
					values.append(note)
				}
				if let target {
					sets += ["target_kind = ?", "target = ?"]
					values += [target.kind, target.value]
				}
				if let state = named["state"] {
					sets.append("state = ?")
					values.append(state)
				}
				if !sets.isEmpty {
					values.append(held.int(0))
					guard store.exec("UPDATE plan_nodes SET " + sets.joined(separator: ", ") + " WHERE id = ?", values) else { return Base.fail("graph: cannot write the node") }
				}
				Base.say("graph: node \(name) updated in plan \(plan.id)")
				return 0
			}
			guard store.exec("INSERT INTO plan_nodes (plan_id, kind, name, note, target_kind, target, state) VALUES (?, ?, ?, ?, ?, ?, ?)", [plan.id, named["kind"] ?? "component", name, named["note"] ?? "", target?.kind ?? "", target?.value ?? "", named["state"] ?? "planned"]) else { return Base.fail("graph: cannot write the node") }
			Base.say("graph: node \(name) added to plan \(plan.id)")
			return 0
		case "edge":
			guard args.count == 4 else { return Base.fail(usage, 2) }
			guard let plan = found(args[1]) else { return 1 }
			let ends = [args[2], args[3]].map { store.rows("SELECT id FROM plan_nodes WHERE plan_id = ? AND name = ?", [plan.id, $0]).first?.int(0) }
			guard let from = ends[0] else { return Base.fail("graph: plan \(plan.id) has no node named \(args[2])") }
			guard let to = ends[1] else { return Base.fail("graph: plan \(plan.id) has no node named \(args[3])") }
			let rel = named["rel"].flatMap { $0.isEmpty ? nil : $0 } ?? "uses"
			guard store.exec("INSERT INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at) VALUES (?, 'plan_node', ?, ?, 'plan_node', ?, '', '', ?) ON CONFLICT DO NOTHING", [project, from, rel, String(to), Tasks.stamp()]) else { return Base.fail("graph: cannot write the edge") }
			Index.graph()?.write(add: [GraphEdge(project, "plan_node", from, rel, "plan_node", to)])
			Base.say("graph: \(args[2]) \(rel) \(args[3]) in plan \(plan.id)")
			return 0
		case "drop":
			guard args.count == 2 else { return Base.fail(usage, 2) }
			guard let plan = found(args[1]) else { return 1 }
			let nodes = store.rows("SELECT id FROM plan_nodes WHERE plan_id = ?", [plan.id]).map { $0.int(0) }
			let done = store.transaction {
				store.exec("DELETE FROM links WHERE project_id = ?1 AND ((source_kind = 'plan_node' AND source_id IN (SELECT id FROM plan_nodes WHERE plan_id = ?2)) OR (target_kind = 'plan_node' AND CAST(target AS INTEGER) IN (SELECT id FROM plan_nodes WHERE plan_id = ?2)))", [project, plan.id])
				store.exec("DELETE FROM plan_nodes WHERE plan_id = ?", [plan.id])
				store.exec("DELETE FROM plans WHERE id = ? AND project_id = ?", [plan.id, project])
			}
			guard done else { return Base.fail("graph: cannot drop plan \(plan.id)") }
			Index.graph()?.write(drop: [Drop(project, sourceKind: "plan_node", sources: nodes), Drop(project, targetKind: "plan_node", targets: nodes), Drop(project, targetKind: "plan", targets: [plan.id])])
			Base.say("graph: plan \(plan.id) dropped")
			return 0
		case "list":
			let piped = given.contains("--json") || isatty(1) == 0
			for row in store.rows("SELECT p.id, p.title, p.task_id, p.at, (SELECT count(*) FROM plan_nodes n WHERE n.plan_id = p.id), (SELECT count(*) FROM links l WHERE l.project_id = p.project_id AND l.source_kind = 'plan_node' AND l.source_id IN (SELECT id FROM plan_nodes n WHERE n.plan_id = p.id)) FROM plans p WHERE p.project_id = ? ORDER BY p.id", [project]) {
				let task: Any = row.has(2) ? row.int(2) as Any : NSNull()
				Base.say(piped ? Base.text(["id": row.int(0), "title": row.text(1), "task": task, "nodes": row.int(4), "edges": row.int(5), "at": row.text(3)] as Json) : "\(row.int(0))\t\(row.text(1))\t\(row.has(2) ? "#" + String(row.int(2)) : "-")\t\(row.int(4)) nodes\t\(row.int(5)) edges\t\(row.text(3))")
			}
			return 0
		default:
			guard args.count == 1, let plan = found(first) else { return args.count == 1 ? 1 : Base.fail(usage, 2) }
			var model = Model(plan.title, store, project)
			model.node("plan:\(plan.id)", "plan", plan.title, layer: 0)
			for row in store.rows("SELECT id, kind, name, note, target_kind, target, state FROM plan_nodes WHERE plan_id = ? ORDER BY id", [plan.id]) {
				planned(store, project, &model, row, "plan:\(plan.id)")
			}
			for row in store.rows("SELECT l.source_id, l.target, l.rel FROM links l WHERE l.project_id = ?1 AND l.source_kind = 'plan_node' AND l.target_kind = 'plan_node' AND l.source_id IN (SELECT id FROM plan_nodes WHERE plan_id = ?2) ORDER BY l.id", [project, plan.id]) {
				model.edge("node:\(row.int(0))", "node:\(row.text(1))", row.text(2))
			}
			return emit(model, named, given)
		}
	}

	static func d2(_ model: Model) -> String {
		func quote(_ text: String) -> String {
			"'" + text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "'", with: "''") + "'"
		}
		var held: [String: [Int]] = [:]
		var tops: [Int] = []
		for (at, node) in model.nodes.enumerated() {
			if model.has(node.parent) {
				held[node.parent, default: []].append(at)
			} else {
				tops.append(at)
			}
		}
		var paths: [String: String] = [:]
		func block(_ at: Int, _ indent: String, _ above: String) -> [String] {
			let node = model.nodes[at]
			let path = above.isEmpty ? "n\(at)" : above + ".n\(at)"
			paths[node.id] = path
			var style: [String] = []
			if clouds.contains(node.kind) {
				style.append("shape: cloud")
			} else if cylinders.contains(node.kind) {
				style.append("shape: cylinder")
			}
			if node.state == "planned" {
				style.append("style.stroke-dash: 3")
			}
			let inner = (held[node.id] ?? []).flatMap { block($0, indent + "\t", path) }
			guard !style.isEmpty || !inner.isEmpty else { return [indent + "n\(at): " + quote(node.label)] }
			return [indent + "n\(at): " + quote(node.label) + " {"] + style.map { indent + "\t" + $0 } + inner + [indent + "}"]
		}
		var out = ["direction: right"]
		for at in tops { out += block(at, "", "") }
		for edge in model.edges where edge.rel != "contains" {
			guard let from = paths[edge.from], let to = paths[edge.to] else { continue }
			out.append(from + " -> " + to + ": " + quote(edge.rel))
		}
		return out.joined(separator: "\n")
	}

	static func mermaid(_ model: Model) -> String {
		func quote(_ text: String) -> String {
			"\"" + (text.isEmpty ? " " : text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\"", with: "#quot;")) + "\""
		}
		func shape(_ at: Int) -> String {
			let node = model.nodes[at]
			if clouds.contains(node.kind) { return "n\(at)([" + quote(node.label) + "])" }
			if cylinders.contains(node.kind) { return "n\(at)[(" + quote(node.label) + ")]" }
			return "n\(at)[" + quote(node.label) + "]"
		}
		var held: [String: [Int]] = [:]
		var tops: [Int] = []
		for (at, node) in model.nodes.enumerated() {
			if model.has(node.parent) {
				held[node.parent, default: []].append(at)
			} else {
				tops.append(at)
			}
		}
		func block(_ at: Int, _ indent: String) -> [String] {
			guard let inner = held[model.nodes[at].id] else { return [indent + shape(at)] }
			return [indent + "subgraph n\(at)[" + quote(model.nodes[at].label) + "]"] + inner.flatMap { block($0, indent + "\t") } + [indent + "end"]
		}
		var out = ["flowchart LR"]
		for at in tops { out += block(at, "\t") }
		let places = Dictionary(uniqueKeysWithValues: model.nodes.enumerated().map { ($0.element.id, $0.offset) })
		for edge in model.edges where edge.rel != "contains" {
			guard let from = places[edge.from], let to = places[edge.to] else { continue }
			out.append("\tn\(from) -->|" + quote(edge.rel) + "| n\(to)")
		}
		for (at, node) in model.nodes.enumerated() where node.state == "planned" {
			out.append("\tstyle n\(at) stroke-dasharray: 5 5")
		}
		return out.joined(separator: "\n")
	}

	static func describe(_ model: Model) -> String {
		var names: [String: String] = [:]
		for node in model.nodes { names[node.id] = ["file", "dir", "package"].contains(node.kind) ? node.path : node.label }
		var ties: [String: [String]] = [:]
		for edge in model.edges where edge.rel != "contains" {
			let weight = edge.weight > 1 ? " x\(edge.weight)" : ""
			ties[edge.from, default: []].append("-> " + edge.rel + " " + (names[edge.to] ?? edge.to) + weight)
			ties[edge.to, default: []].append("<- " + edge.rel + " " + (names[edge.from] ?? edge.from) + weight)
		}
		var kinds: [String] = []
		for node in model.nodes where !kinds.contains(node.kind) { kinds.append(node.kind) }
		kinds.sort { (order.firstIndex(of: $0) ?? order.count, $0) < (order.firstIndex(of: $1) ?? order.count, $1) }
		var out: [String] = model.title.isEmpty ? [] : [model.title]
		for kind in kinds {
			let list = model.nodes.filter { $0.kind == kind }
			out.append("\(kind) \(list.count)")
			for node in list {
				var line = "  " + (names[node.id] ?? node.label)
				if !node.path.isEmpty, !["file", "dir", "package"].contains(kind) {
					line += "  " + node.path + (node.line.map { ":\($0)" } ?? "")
				}
				if let up = names[node.parent] {
					line += "  in " + up
				}
				if !node.state.isEmpty {
					line += "  [" + node.state + "]"
				}
				let note = node.note.replacingOccurrences(of: "\n", with: " ")
				if !note.isEmpty {
					line += "  " + String(note.prefix(120))
				}
				let near = ties[node.id] ?? []
				if !near.isEmpty {
					line += "  " + near.prefix(8).joined(separator: "; ") + (near.count > 8 ? "; +\(near.count - 8)" : "")
				}
				out.append(line)
			}
		}
		return out.joined(separator: "\n")
	}

	static func d2Binary() -> String? {
		(Base.tools()["PATH"] ?? "").split(separator: ":").map { String($0) + "/d2" }.first { FileManager.default.isExecutableFile(atPath: $0) }
	}

	static func emit(_ drawn: Model, _ named: [String: String], _ given: Set<String>) -> Int32 {
		var model = drawn
		if let depth = Int(named["depth"] ?? "") { model.depth(depth) }
		if let limit = Int(named["limit"] ?? "") { model.limit(limit) }
		let out = named["out"].map { Memory.absolute($0) }
		let body: String
		if given.contains("--d2") {
			body = d2(model)
		} else if given.contains("--mermaid") {
			body = mermaid(model)
		} else if given.contains("--json") || out != nil || isatty(1) == 0 {
			body = Base.text(model.json, pretty: out != nil)
		} else {
			body = describe(model)
		}
		guard let out else {
			Base.say(body)
			return 0
		}
		try? FileManager.default.createDirectory(atPath: Memory.dirname(out), withIntermediateDirectories: true)
		do {
			try (body + "\n").write(toFile: out, atomically: true, encoding: .utf8)
		} catch {
			return Base.fail("graph: cannot write \(out)")
		}
		Base.say("graph: \(model.nodes.count) nodes, \(model.edges.count) edges written to \(Memory.tag(out))")
		guard given.contains("--render") else { return 0 }
		guard let binary = d2Binary() else { return Base.fail("graph: d2 is not installed; brew install d2") }
		let svg = (out as NSString).deletingPathExtension + ".svg"
		guard Base.run(binary, [out, svg], quiet: false).code == 0 else { return Base.fail("graph: d2 failed on \(out)") }
		Base.say("graph: svg written to \(Memory.tag(svg))")
		return 0
	}

	static func run(_ args: [String]) -> Int32 {
		let flags: Set<String> = ["--json", "--d2", "--mermaid", "--render"]
		let given = Set(args.filter { flags.contains($0) })
		let (named, words) = Memory.options(args.filter { !flags.contains($0) })
		guard let command = words.first, (["find", "box", "repo", "work", "external", "all", "plan", "project"] + GraphQuery.commands).contains(command) else { return Base.fail(usage, 2) }
		guard !(given.contains("--d2") && given.contains("--mermaid")) else { return Base.fail(usage, 2) }
		if let limit = named["limit"], (Int(limit) ?? 0) < 1 { return Base.fail(usage, 2) }
		if let depth = named["depth"], (Int(depth) ?? 0) < 1 { return Base.fail(usage, 2) }
		if let out = named["out"], out.isEmpty { return Base.fail(usage, 2) }
		if given.contains("--render") {
			guard given.contains("--d2"), let out = named["out"], !out.hasSuffix(".svg") else { return Base.fail("graph: --render needs --d2 and --out <path.d2>", 2) }
			guard d2Binary() != nil else { return Base.fail("graph: d2 is not installed; brew install d2") }
		}
		let rest = Array(words.dropFirst())
		guard let store = Index.open() else { return Base.fail("graph: no store at \(Index.database)") }
		if command == "all" {
			return emit(all(store), named, given)
		}
		let here = FileManager.default.currentDirectoryPath
		let root = Index.root(here)
		let writes = command == "plan" && ["new", "node", "edge"].contains(rest.first ?? "")
		guard let project = Index.project(store, root, create: writes) else { return Base.fail("graph: no index of \(root) in \(Index.database), run slybar index") }
		if GraphQuery.commands.contains(command) {
			return GraphQuery.run(store, project, root, command, rest, named, given)
		}
		switch command {
		case "find":
			guard let model = find(store, project, root, here, rest, named) else { return 1 }
			return emit(model, named, given)
		case "box":
			guard let target = rest.first, rest.count == 1 else { return Base.fail(usage, 2) }
			guard let model = box(store, project, root, here, target) else { return 1 }
			return emit(model, named, given)
		case "repo":
			return emit(repo(store, project, root, Int(named["limit"] ?? "") ?? 200), named, given)
		case "work":
			return emit(work(store, project, root, Int(named["top"] ?? "") ?? 6), named, given)
		case "project":
			return emit(whole(store, project, root, Int(named["limit"] ?? "") ?? 200), named, given)
		case "external":
			return emit(external(store, project, root), named, given)
		default:
			return plan(store, project, root, rest, named, given)
		}
	}
}

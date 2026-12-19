import Foundation
import Kit
import Store

enum GraphQuery {
	static let commands = ["path", "explain", "affected"]
	static let depending = ["references", "imports", "calls", "changes", "depends", "depends on"]
	static let starting = ["task", "commit"]
	static let reach = 6
	static let widest = 100_000

	struct Item {
		var kind: String
		var id: String
		var attrs: Json = [:]

		var key: String {
			kind + ":" + id
		}
	}

	struct Step {
		var from: Item
		var to: Item
		var rel: String
		var forward: Bool
	}

	struct Link {
		var rel: String
		var out: Bool
		var other: Item
	}

	struct Reach {
		var item: Item
		var rel: String
		var via: Item
		var forward: Bool
	}

	static func item(_ row: Row) -> Item {
		Item(kind: row.text(0), id: row.text(1), attrs: Base.parse(row.text(2)) ?? [:])
	}

	static func resolve(_ graph: GraphStore, _ project: Int, _ given: String, local: String = "") -> [Item] {
		let live = "attrs ->> 'gone' IS NULL"
		if let cut = given.firstIndex(of: ":"), cut != given.startIndex {
			let found = graph.rows("SELECT kind, id, attrs::text FROM nodes WHERE project = $1::int AND kind = $2::text AND (id = $3::text OR (kind = 'commit' AND length($3::text) >= 4 AND id LIKE lower($3::text) || '%')) AND \(live) ORDER BY id LIMIT 20", [project, String(given[..<cut]), String(given[given.index(after: cut)...])]).map(item)
			if !found.isEmpty { return found }
		}
		let exact = graph.rows("SELECT kind, id, attrs::text FROM nodes WHERE project = $1::int AND id IN ($2::text, $3::text) AND \(live) ORDER BY kind, id", [project, given, local.isEmpty ? given : local]).map(item)
		if !exact.isEmpty { return exact }
		if (4...40).contains(given.count), given.allSatisfy(\.isHexDigit) {
			let commits = graph.rows("SELECT kind, id, attrs::text FROM nodes WHERE project = $1::int AND kind = 'commit' AND id LIKE lower($2::text) || '%' ORDER BY id LIMIT 20", [project, given]).map(item)
			if !commits.isEmpty { return commits }
		}
		for match in ["n.name = $2::text", "lower(n.name) = lower($2::text)"] {
			let named = graph.rows("SELECT DISTINCT d.kind, d.id, d.attrs::text FROM names n JOIN nodes d ON d.project = n.project AND d.kind = n.kind AND d.id = n.id WHERE n.project = $1::int AND \(match) AND d.attrs ->> 'gone' IS NULL ORDER BY d.kind, d.id LIMIT 40", [project, given]).map(item)
			if !named.isEmpty { return named }
		}
		return []
	}

	static func label(_ item: Item) -> String {
		func said(_ key: String) -> String {
			String((item.attrs[key] as? String)?.split(separator: "\n").first?.prefix(60) ?? "")
		}
		let title = said("title").isEmpty ? said("subject").isEmpty ? said("name") : said("subject") : said("title")
		switch item.kind {
		case "symbol":
			let name = item.id.firstIndex(of: "#").map { String(item.id[item.id.index(after: $0)...]) } ?? item.id
			let container = said("container")
			return (container.isEmpty ? "" : container + ".") + name + (Graph.calling.contains(said("kind")) ? "()" : "")
		case "file", "folder":
			return item.id
		case "commit":
			return "commit:" + String(item.id.prefix(9)) + (title.isEmpty ? "" : " " + title)
		default:
			return item.key + (title.isEmpty ? "" : " " + title)
		}
	}

	static func place(_ store: Store?, _ project: Int, _ item: Item) -> String {
		if let store, let at = Retrieve.place(store, project, Retrieve.Found(kind: item.kind, id: item.id)) {
			return at.path + (at.line > 0 ? ":\(at.line)" : "")
		}
		if item.kind == "symbol", let cut = item.id.firstIndex(of: "#") { return String(item.id[..<cut]) }
		return item.attrs["path"] as? String ?? ""
	}

	static func attrs(_ graph: GraphStore, _ project: Int, _ keys: [String]) -> [String: Json] {
		let asked = keys.map { key -> [String: String] in
			let one = Retrieve.split(key)
			return ["kind": one.kind, "id": one.id]
		}
		var out: [String: Json] = [:]
		for row in graph.rows("SELECT kind, id, attrs::text FROM nodes WHERE project = $1::int AND (kind, id) IN (SELECT f.kind, f.id FROM jsonb_to_recordset($2::jsonb) AS f(kind text, id text))", [project, Retrieve.json(asked)]) {
			out[row.text(0) + ":" + row.text(1)] = Base.parse(row.text(2)) ?? [:]
		}
		return out
	}

	static func around(_ graph: GraphStore, _ project: Int, _ keys: [String]) -> [(source: String, rel: String, target: String)] {
		let asked = Retrieve.json(keys.map { key -> [String: String] in
			let one = Retrieve.split(key)
			return ["kind": one.kind, "id": one.id]
		})
		return graph.rows("SELECT e.source_kind || ':' || e.source, e.rel, e.target_kind || ':' || e.target FROM edges e WHERE e.project = $1::int AND e.rel <> 'contains' AND ((e.source_kind, e.source) IN (SELECT f.kind, f.id FROM jsonb_to_recordset($2::jsonb) AS f(kind text, id text)) OR (e.target_kind, e.target) IN (SELECT f.kind, f.id FROM jsonb_to_recordset($2::jsonb) AS f(kind text, id text))) ORDER BY e.seq LIMIT $3::int", [project, asked, widest]).map { ($0.text(0), $0.text(1), $0.text(2)) }
	}

	static func path(_ graph: GraphStore, _ project: Int, _ from: Item, _ to: Item, depth: Int = reach) -> (steps: [Step]?, capped: Bool) {
		struct Side {
			var came: [String: (prior: String, rel: String, forward: Bool)] = [:]
			var level: [String: Int]
			var frontier: [String]
			var depth = 0
		}
		var sides = [Side(level: [from.key: 0], frontier: [from.key]), Side(level: [to.key: 0], frontier: [to.key])]
		var meet: String?
		var capped = false
		while meet == nil, !sides[0].frontier.isEmpty, !sides[1].frontier.isEmpty, sides[0].depth + sides[1].depth < min(depth, reach) {
			guard sides[0].level.count + sides[1].level.count < widest else {
				capped = true
				break
			}
			let at = sides[0].frontier.count <= sides[1].frontier.count ? 0 : 1
			let held = Set(sides[at].frontier)
			let next = sides[at].depth + 1
			var fresh: [String] = []
			for edge in around(graph, project, sides[at].frontier) {
				for (near, far, forward) in [(edge.source, edge.target, true), (edge.target, edge.source, false)] where held.contains(near) && sides[at].level[far] == nil {
					sides[at].level[far] = next
					sides[at].came[far] = (near, edge.rel, forward)
					fresh.append(far)
				}
			}
			guard graph.error.isEmpty else { return (nil, false) }
			sides[at].frontier = fresh
			sides[at].depth = next
			let other = sides[1 - at].level
			meet = fresh.filter { other[$0] != nil }.min { (other[$0] ?? 0) < (other[$1] ?? 0) }
		}
		guard let meet else { return (nil, capped) }
		var chain: [(from: String, to: String, rel: String, forward: Bool)] = []
		var at = meet
		while let came = sides[0].came[at] {
			chain.insert((came.prior, at, came.rel, came.forward), at: 0)
			at = came.prior
		}
		at = meet
		while let came = sides[1].came[at] {
			chain.append((at, came.prior, came.rel, !came.forward))
			at = came.prior
		}
		let known = attrs(graph, project, chain.map(\.to))
		var steps: [Step] = []
		var last = from
		for hop in chain {
			let one = Retrieve.split(hop.to)
			let next = Item(kind: one.kind, id: one.id, attrs: known[hop.to] ?? [:])
			steps.append(Step(from: last, to: next, rel: hop.rel, forward: hop.forward))
			last = next
		}
		return (steps, false)
	}

	static func links(_ graph: GraphStore, _ project: Int, _ item: Item) -> [Link] {
		let mine = "e.source_kind = $2::text AND e.source = $3::text"
		return graph.rows("SELECT e.rel, CASE WHEN \(mine) THEN 1 ELSE 0 END, n.kind, n.id, n.attrs::text FROM edges e CROSS JOIN LATERAL (SELECT CASE WHEN \(mine) THEN e.target_kind ELSE e.source_kind END AS kind, CASE WHEN \(mine) THEN e.target ELSE e.source END AS id) o JOIN nodes n ON n.project = e.project AND n.kind = o.kind AND n.id = o.id WHERE e.project = $1::int AND ((\(mine)) OR (e.target_kind = $2::text AND e.target = $3::text)) ORDER BY e.rel, 2 DESC, n.kind, n.id", [project, item.kind, item.id]).map {
			Link(rel: $0.text(0), out: $0.int(1) == 1, other: Item(kind: $0.text(2), id: $0.text(3), attrs: Base.parse($0.text(4)) ?? [:]))
		}
	}

	static func affected(_ graph: GraphStore, _ project: Int, _ item: Item, depth: Int, limit: Int) -> (levels: [[Reach]], capped: Bool) {
		let back = "SELECT e.source_kind, e.source, n.attrs::text, e.rel, e.target_kind, e.target FROM edges e JOIN nodes n ON n.project = e.project AND n.kind = e.source_kind AND n.id = e.source WHERE e.project = $1::int AND e.rel IN (SELECT jsonb_array_elements_text($3::jsonb)) AND (e.target_kind, e.target) IN (SELECT f.kind, f.id FROM jsonb_to_recordset($2::jsonb) AS f(kind text, id text)) AND n.attrs ->> 'gone' IS NULL ORDER BY e.target_kind, e.target, e.rel, e.source_kind, e.source"
		let ahead = "SELECT e.target_kind, e.target, n.attrs::text, e.rel, e.source_kind, e.source FROM edges e JOIN nodes n ON n.project = e.project AND n.kind = e.target_kind AND n.id = e.target WHERE e.project = $1::int AND e.rel = 'changes' AND (e.source_kind, e.source) IN (SELECT f.kind, f.id FROM jsonb_to_recordset($2::jsonb) AS f(kind text, id text)) ORDER BY e.target_kind, e.target"
		var seen: Set<String> = [item.key]
		var levels: [[Reach]] = []
		var frontier = [item]
		var count = 0
		var capped = false
		for level in 1...max(1, depth) where !frontier.isEmpty && !capped {
			let held = Dictionary(frontier.map { ($0.key, $0) }) { first, _ in first }
			let asked = Retrieve.json(frontier.map { ["kind": $0.kind, "id": $0.id] })
			let walks: [(sql: String, args: [Any?], forward: Bool)] = (level == 1 && starting.contains(item.kind) ? [(ahead, [project, asked], true)] : []) + [(back, [project, asked, Retrieve.json(depending)], false)]
			var found: [Reach] = []
			for walk in walks where !capped {
				for row in graph.rows(walk.sql, walk.args) {
					let other = Item(kind: row.text(0), id: row.text(1), attrs: Base.parse(row.text(2)) ?? [:])
					guard seen.insert(other.key).inserted else { continue }
					guard count < limit else {
						capped = true
						break
					}
					count += 1
					found.append(Reach(item: other, rel: row.text(3), via: held[row.text(4) + ":" + row.text(5)] ?? item, forward: walk.forward))
				}
			}
			if !found.isEmpty { levels.append(found) }
			frontier = found.map(\.item)
		}
		return (levels, capped)
	}

	static func arrow(_ rel: String, _ forward: Bool) -> String {
		forward ? "--" + rel + "-->" : "<--" + rel + "--"
	}

	static func shown(_ item: Item, _ at: String = "") -> Json {
		var out: Json = ["key": item.key, "kind": item.kind, "id": item.id, "label": label(item)]
		if !at.isEmpty { out["at"] = at }
		return out
	}

	static func run(_ store: Store, _ project: Int, _ root: String, _ command: String, _ rest: [String], _ named: [String: String], _ given: Set<String>) -> Int32 {
		let drawn = given.contains("--d2") || given.contains("--mermaid")
		guard rest.count == (command == "path" ? 2 : 1) else { return Base.fail(Graph.usage, 2) }
		guard command == "path" || !drawn else { return Base.fail("graph: --d2 and --mermaid draw graph path only", 2) }
		guard named["out"] == nil || drawn else { return Base.fail("graph: --out on graph \(command) needs --d2 or --mermaid", 2) }
		guard let graph = Index.graph() else { return Base.fail("graph: the graph store of \(Index.database) is not kept, SLYCBAR_PG names its folder") }
		var ends: [Item] = []
		for word in rest {
			let found = resolve(graph, project, word, local: Graph.relative(word, root))
			guard !found.isEmpty else { return Base.fail("graph: \(word) is no node of the graph store" + (graph.error.isEmpty ? "" : ": " + graph.error)) }
			guard found.count == 1 else { return Base.fail("graph: \(word) names \(found.count) nodes, give one of\n" + found.map { "  " + $0.key + "  " + label($0) }.joined(separator: "\n"), 2) }
			ends.append(found[0])
		}
		let json = given.contains("--json") || isatty(1) == 0
		switch command {
		case "path":
			let (from, to) = (ends[0], ends[1])
			guard from.key != to.key else { return Base.fail("graph: \(rest[0]) and \(rest[1]) are the same node \(from.key)") }
			let depth = min(Int(named["depth"] ?? "") ?? reach, reach)
			let found = path(graph, project, from, to, depth: depth)
			guard let steps = found.steps else {
				return Base.fail(graph.error.isEmpty ? "No path within \(depth) hops between \(label(from)) and \(label(to))" + (found.capped ? ", the search stopped at \(widest) nodes" : "") : "graph: " + graph.error)
			}
			let nodes = [from] + steps.map(\.to)
			if drawn {
				var model = Graph.Model("path \(label(from)) \(label(to))")
				for node in nodes {
					model.node(node.key, node.kind, label(node), path: place(nil, project, node))
				}
				for step in steps {
					if step.forward {
						model.edge(step.from.key, step.to.key, step.rel)
					} else {
						model.edge(step.to.key, step.from.key, step.rel)
					}
				}
				var kept = named
				kept["depth"] = nil
				kept["limit"] = nil
				return Graph.emit(model, kept, given)
			}
			if json {
				Base.say(Base.text(["from": from.key, "to": to.key, "hops": steps.count, "nodes": nodes.map { shown($0, place(store, project, $0)) }, "steps": steps.map { ["from": $0.from.key, "to": $0.to.key, "rel": $0.rel, "direction": $0.forward ? "out" : "in"] }] as Json))
				return 0
			}
			Base.say("Shortest path (\(steps.count) hop\(steps.count == 1 ? "" : "s")):")
			Base.say(label(from))
			for step in steps {
				Base.say("  " + arrow(step.rel, step.forward) + " " + label(step.to))
			}
			return 0
		case "explain":
			let one = ends[0]
			let at = place(store, project, one)
			let tied = links(graph, project, one)
			let outs = tied.filter(\.out).count
			var rels: [String] = []
			for link in tied where !rels.contains(link.rel) { rels.append(link.rel) }
			if json {
				var body = shown(one, at)
				body["attrs"] = one.attrs
				body["in"] = tied.count - outs
				body["out"] = outs
				body["edges"] = Dictionary(uniqueKeysWithValues: rels.map { rel in (rel, tied.filter { $0.rel == rel }.map { ["direction": $0.out ? "out" : "in", "key": $0.other.key, "label": label($0.other)] as Json }) })
				Base.say(Base.text(body))
				return 0
			}
			Base.say(label(one))
			Base.say("  kind " + one.kind + (one.kind == "symbol" && !((one.attrs["kind"] as? String) ?? "").isEmpty ? " (\(one.attrs["kind"] as? String ?? ""))" : ""))
			if !at.isEmpty { Base.say("  source " + at) }
			Base.say("  degree in \(tied.count - outs), out \(outs)")
			for rel in rels {
				let group = tied.filter { $0.rel == rel }
				Base.say(rel + " (\(group.count))")
				for link in group {
					Base.say("  " + (link.out ? "-->" : "<--") + " " + label(link.other))
				}
			}
			return 0
		default:
			let one = ends[0]
			let depth = Int(named["depth"] ?? "") ?? 3
			let limit = Int(named["limit"] ?? "") ?? 200
			let found = affected(graph, project, one, depth: depth, limit: limit)
			guard graph.error.isEmpty else { return Base.fail("graph: " + graph.error) }
			let total = found.levels.reduce(0) { $0 + $1.count }
			if json {
				Base.say(Base.text(["root": one.key, "label": label(one), "depth": depth, "count": total, "capped": found.capped, "levels": found.levels.enumerated().map { at, level in ["depth": at + 1, "nodes": level.map { reach -> Json in
					var node = shown(reach.item)
					node["rel"] = reach.rel
					node["via"] = reach.via.key
					node["direction"] = reach.forward ? "in" : "out"
					return node
				}] as Json }] as Json))
				return 0
			}
			Base.say("Affected by \(label(one)): \(total) node\(total == 1 ? "" : "s") within \(depth) hop\(depth == 1 ? "" : "s")" + (found.capped ? ", capped at --limit \(limit)" : ""))
			for (at, level) in found.levels.enumerated() {
				Base.say("depth \(at + 1) (\(level.count))")
				for reach in level {
					Base.say("  " + label(reach.item) + "  " + arrow(reach.rel, !reach.forward) + " " + label(reach.via))
				}
			}
			return 0
		}
	}
}

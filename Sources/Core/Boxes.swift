import Foundation
import Kit
import Store

enum Boxes {
	static let usage = "usage: slybar box list|show <kind> [<id>] [--at <revision>]|put <kind> [<id>] [--who <who>]|revisions <kind> [<id>]|diff <kind> [<id>] <from> <to>|new plan \"<title>\"; kind is architecture, design, plan or spec, plan and spec take the plan id, put reads the text from stdin, list, show and revisions take --json"
	static let kinds = ["architecture", "design", "plan", "spec"]
	static let whole = ["architecture", "design"]
	static let only = "1"
	static let purpose = "The architecture of the project as a whole: the choices every plan, spec and task works within. A change to it by the user stops the sessions doing tasks under it, slybar box put architecture."
	static let stamp = "to_char(at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')"

	struct Written {
		let rev: Int
		let created: Bool
		let changed: Bool
		let diff: String
	}

	static func specLine(_ plan: String) -> String {
		"The spec of plan \(plan): what is to be built and why, the contract it must not break and the mechanism it reuses, slybar box put spec \(plan)."
	}

	static func name(_ kind: String, _ id: String) -> String {
		whole.contains(kind) ? kind : kind + " " + id
	}

	static func head(_ root: String) -> String {
		let found = Base.run("/usr/bin/git", ["-C", root, "rev-parse", "--verify", "--quiet", "HEAD"])
		return found.code == 0 ? found.out.trimmingCharacters(in: .whitespacesAndNewlines) : ""
	}

	static func who(_ named: [String: String]) -> String {
		if let given = named["who"], !given.isEmpty { return given }
		if Base.env["SLYCBAR_FROM"] == "slyed" { return "user" }
		return Base.env["SLYCBAR_AGENT"].flatMap { $0.isEmpty ? nil : $0 } ?? Review.session()["sessionId"] as? String ?? "session"
	}

	static func diff(_ old: String, _ new: String) -> String {
		let a = old.isEmpty ? [] : old.components(separatedBy: "\n")
		let b = new.isEmpty ? [] : new.components(separatedBy: "\n")
		var removed: Set<Int> = []
		var inserted: Set<Int> = []
		for step in b.difference(from: a) {
			switch step {
			case .remove(let at, _, _): removed.insert(at)
			case .insert(let at, _, _): inserted.insert(at)
			}
		}
		var ops: [(mark: Character, line: String)] = []
		var i = 0
		var j = 0
		while i < a.count || j < b.count {
			if i < a.count, removed.contains(i) {
				ops.append(("-", a[i]))
				i += 1
			} else if j < b.count, inserted.contains(j) {
				ops.append(("+", b[j]))
				j += 1
			} else {
				ops.append((" ", a[i]))
				i += 1
				j += 1
			}
		}
		let changed = ops.indices.filter { ops[$0].mark != " " }
		var out: [String] = []
		var at = 0
		while at < changed.count {
			var end = at
			while end + 1 < changed.count, changed[end + 1] - changed[end] <= 7 { end += 1 }
			let from = max(changed[at] - 3, 0)
			let slice = ops[from...min(changed[end] + 3, ops.count - 1)]
			let before = ops[..<from]
			let oldStart = before.filter { $0.mark != "+" }.count
			let newStart = before.filter { $0.mark != "-" }.count
			let oldCount = slice.filter { $0.mark != "+" }.count
			let newCount = slice.filter { $0.mark != "-" }.count
			out.append("@@ -\(oldCount == 0 ? oldStart : oldStart + 1),\(oldCount) +\(newCount == 0 ? newStart : newStart + 1),\(newCount) @@")
			out += slice.map { String($0.mark) + $0.line }
			at = end + 1
		}
		return out.joined(separator: "\n")
	}

	static func apply(_ diff: String, to old: String) -> String? {
		let a = old.isEmpty ? [] : old.components(separatedBy: "\n")
		let lines = diff.isEmpty ? [] : diff.components(separatedBy: "\n")
		var out: [String] = []
		var at = 0
		var n = 0
		while n < lines.count {
			guard let head = lines[n].firstMatch(of: #/^@@ -(\d+),(\d+) \+\d+,\d+ @@$/#), let start = Int(head.1), let count = Int(head.2) else { return nil }
			let first = count == 0 ? start : start - 1
			guard first >= at, first <= a.count else { return nil }
			out += a[at..<first]
			at = first
			n += 1
			while n < lines.count, !lines[n].hasPrefix("@@ ") {
				let line = lines[n]
				let rest = String(line.dropFirst())
				switch line.first {
				case " ", "-":
					guard at < a.count, a[at] == rest else { return nil }
					if line.first == " " { out.append(rest) }
					at += 1
				case "+": out.append(rest)
				default: return nil
				}
				n += 1
			}
		}
		out += a[at...]
		return out.joined(separator: "\n")
	}

	static func latest(_ graph: GraphStore, _ project: Int, _ kind: String, _ id: String, at: Int? = nil) -> (rev: Int, at: String, who: String, commit: String)? {
		graph.rows("SELECT rev, \(stamp), who, commit_sha FROM revisions WHERE project = $1::int AND kind = $2::text AND id = $3::text AND change ->> 'box' = 'put' AND ($4::bigint IS NULL OR rev <= $4::bigint) ORDER BY rev DESC LIMIT 1", [project, kind, id, at]).first.map { ($0.int(0), $0.text(1), $0.text(2), $0.text(3)) }
	}

	static func text(_ graph: GraphStore, _ project: Int, _ kind: String, _ id: String, at: Int? = nil) -> String? {
		let found = graph.rows("SELECT change ->> 'diff' FROM revisions WHERE project = $1::int AND kind = $2::text AND id = $3::text AND change ->> 'box' = 'put' AND ($4::bigint IS NULL OR rev <= $4::bigint) ORDER BY rev", [project, kind, id, at])
		guard !found.isEmpty else { return nil }
		var text = ""
		for row in found {
			guard let next = apply(row.text(0), to: text) else { return nil }
			text = next
		}
		return text
	}

	static func shape(_ project: Int, _ kind: String, _ id: String) -> [GraphEdge] {
		var edges = [GraphEdge(project, "project", project, "has", kind, id)]
		switch kind {
		case "spec": edges += [GraphEdge(project, "plan", id, "specified by", "spec", id), GraphEdge(project, "spec", id, "derived from", "plan", id)]
		case "plan": edges.append(GraphEdge(project, "plan", id, "derived from", "architecture", only))
		default: break
		}
		return edges
	}

	static func put(_ graph: GraphStore, _ project: Int, _ kind: String, _ id: String, _ text: String, who: String, commit: String) -> Written? {
		let prev = graph.rows("SELECT attrs ->> 'text' FROM nodes WHERE project = $1::int AND kind = $2::text AND id = $3::text", [project, kind, id]).first.flatMap { $0.has(0) ? $0.text(0) : nil }
		if prev == text { return latest(graph, project, kind, id).map { Written(rev: $0.rev, created: false, changed: false, diff: "") } }
		guard kind == "architecture" || start(graph, project, commit: commit) else { return nil }
		let change = diff(prev ?? "", text)
		let step = ("""
			WITH up AS (
				UPDATE nodes SET attrs = attrs || $4::jsonb, at = now() WHERE project = $1::int AND kind = $2::text AND id = $3::text AND coalesce(attrs ->> 'text', '') = $5::text RETURNING project, kind, id, attrs
			), body AS (
				INSERT INTO texts (project, kind, id, body) SELECT project, kind, id, attrs ->> 'text' FROM up ON CONFLICT (project, kind, id) DO UPDATE SET body = excluded.body
			)
			INSERT INTO revisions (project, kind, id, who, change, commit_sha) SELECT project, kind, id, $6::text, jsonb_build_object('box', 'put', 'diff', $7::text), $8::text FROM up
			""", [project, kind, id, Base.text(["text": text] as Json), prev ?? "", who, change, commit] as [Any?])
		guard graph.write(drop: [Drop(project, sourceKind: kind, sources: [id], rels: ["stale since"])], add: shape(project, kind, id), with: [step], who: who),
			graph.rows("SELECT attrs ->> 'text' FROM nodes WHERE project = $1::int AND kind = $2::text AND id = $3::text", [project, kind, id]).first?.text(0) == text,
			let made = latest(graph, project, kind, id) else { return nil }
		return Written(rev: made.rev, created: prev == nil, changed: true, diff: change)
	}

	static func start(_ graph: GraphStore, _ project: Int, commit: String) -> Bool {
		guard graph.rows("SELECT 1 FROM nodes WHERE project = $1::int AND kind = 'architecture' AND id = $2::text AND attrs ->> 'text' IS NOT NULL", [project, only]).isEmpty else { return true }
		return put(graph, project, "architecture", only, purpose, who: "slycbar", commit: commit) != nil
	}

	static func plan(_ graph: GraphStore, _ project: Int, _ plan: Int, _ title: String, _ spec: String, tasks: [(id: Int, title: String, after: [Int])], who: String, commit: String) -> Bool {
		let id = String(plan)
		let outline = (["# " + title, ""] + tasks.map { "- #\($0.id) \($0.title)" + ($0.after.isEmpty ? "" : ", after " + $0.after.map { "#\($0)" }.joined(separator: " ")) }).joined(separator: "\n") + "\n"
		guard put(graph, project, "plan", id, outline, who: who, commit: commit) != nil, put(graph, project, "spec", id, spec.isEmpty ? specLine(id) : spec, who: who, commit: commit) != nil else { return false }
		return graph.write(add: tasks.flatMap { [GraphEdge(project, "plan", id, "planned", "task", $0.id), GraphEdge(project, "spec", id, "governs", "task", $0.id), GraphEdge(project, "architecture", only, "governs", "task", $0.id)] }, who: who)
	}

	static func message(_ kind: String, _ id: String, _ rev: Int, _ diff: String) -> String {
		let lines = diff.components(separatedBy: "\n")
		let sample = lines.filter { $0.hasPrefix("+") || $0.hasPrefix("-") }.prefix(4).map { String($0.prefix(120)) }.joined(separator: " | ")
		let shown = name(kind, id)
		return "The user changed the \(shown) box in revision \(rev): \(lines.filter { $0.hasPrefix("+") }.count) lines added, \(lines.filter { $0.hasPrefix("-") }.count) removed (\(sample)). Stop what you are doing, re-read it with slybar box show \(shown) and work from the latest text; slybar tasks brief names the change."
	}

	static func nudge(_ graph: GraphStore, _ store: Store, _ project: Int, _ kind: String, _ id: String, _ made: Written, who: String, commit: String) -> [String] {
		var tasks: [(id: Int, session: String)] = []
		for task in graph.rows("SELECT target FROM edges WHERE project = $1::int AND source_kind = $2::text AND source = $3::text AND rel IN ('planned', 'governs') AND target_kind = 'task'", [project, kind, id]).compactMap({ Int($0.text(0)) }) {
			guard !store.rows("SELECT 1 FROM tasks WHERE project_id = ? AND id = ? AND status IN ('doing', 'review')", [project, task]).isEmpty else { continue }
			let session = Tasks.edges(project, task, "session").first ?? ""
			guard session != who else { continue }
			tasks.append((task, session))
		}
		let near = graph.rows("SELECT source_kind, source FROM edges WHERE project = $1::int AND rel = 'derived from' AND target_kind = $2::text AND target = $3::text UNION SELECT target_kind, target FROM edges WHERE project = $1::int AND rel = 'derived from' AND source_kind = $2::text AND source = $3::text", [project, kind, id]).map { ($0.text(0), $0.text(1)) }
		let held = Set(graph.rows("SELECT source_kind || ':' || source FROM edges WHERE project = $1::int AND rel = 'stale since' AND target_kind = $2::text AND target = $3::text", [project, kind, id]).map { $0.text(0) })
		let edges = (tasks.map { ("task", String($0.id)) } + near).filter { !held.contains($0.0 + ":" + $0.1) }.map { GraphEdge(project, $0.0, $0.1, "stale since", kind, id, path: String(made.rev), commit: commit) }
		guard edges.isEmpty || graph.write(add: edges, who: who) else { return ["box: the stale edges were not written: " + graph.error] }
		var lines = near.map { "stale \(name($0.0, $0.1)) since revision \(made.rev)" }
		guard who == "user" else { return lines + tasks.map { "stale task \($0.id) since revision \(made.rev)" } }
		let words = message(kind, id, made.rev, made.diff)
		let live = Agents.all()
		for task in tasks {
			lines.append("stale task \(task.id) since revision \(made.rev), " + tell(live, task.session, words))
		}
		return lines
	}

	static func tell(_ live: [Agents.One], _ session: String, _ words: String) -> String {
		let found = live.first { !session.isEmpty && ($0.id == session || $0.name == session) }
		return found.map { !$0.socket.isEmpty && Agents.post($0.socket, words) } == true ? "message sent to the session \(found?.name ?? "")" : "no session took the message"
	}

	static func mark(_ graph: GraphStore, _ project: Int, _ task: Int, _ session: String, _ target: (kind: String, id: String, path: String), commit: String, who: String, since: String, words: String) -> String {
		let held = !graph.rows("SELECT 1 FROM edges WHERE project = $1::int AND source_kind = 'task' AND source = $2::text AND rel = 'stale since' AND target_kind = $3::text AND target = $4::text LIMIT 1", [project, task, target.kind, target.id]).isEmpty
		guard held || graph.write(add: [GraphEdge(project, "task", task, "stale since", target.kind, target.id, path: target.path, commit: commit)], who: who) else { return "stale task \(task): the stale edge was not written: " + graph.error }
		return "stale task \(task) since \(since), " + tell(Agents.all(), session, words)
	}

	static func brief(_ graph: GraphStore, _ store: Store, _ project: Int, _ task: Int, _ room: Int) -> [String] {
		var out: [String] = []
		func shown(_ kind: String, _ id: String) {
			guard let body = text(graph, project, kind, id), let made = latest(graph, project, kind, id) else { return }
			let held = name(kind, id)
			out.append("\(held)\trevision \(made.rev) by \(made.who) \(made.at), slybar box show \(held)")
			var size = 0
			for line in body.components(separatedBy: "\n") where !line.trimmingCharacters(in: .whitespaces).isEmpty {
				guard size + line.utf8.count + 3 <= room else {
					out.append("  cut here, slybar box show \(held) holds the rest")
					return
				}
				out.append("  " + line)
				size += line.utf8.count + 3
			}
		}
		for spec in graph.rows("SELECT source FROM edges WHERE project = $1::int AND source_kind = 'spec' AND rel = 'governs' AND target_kind = 'task' AND target = $2::text ORDER BY seq", [project, task]) {
			shown("spec", spec.text(0))
		}
		if !graph.rows("SELECT 1 FROM edges WHERE project = $1::int AND source_kind = 'architecture' AND source = $2::text AND rel = 'governs' AND target_kind = 'task' AND target = $3::text", [project, only, task]).isEmpty, text(graph, project, "architecture", only) != purpose {
			shown("architecture", only)
		}
		let stale = graph.rows("SELECT target_kind, target, path, commit_sha FROM edges WHERE project = $1::int AND source_kind = 'task' AND source = $2::text AND rel = 'stale since' ORDER BY seq", [project, task])
		for edge in stale where edge.text(0) == "task" {
			out.append("changed\ttask \(edge.text(1)) since revision \(edge.text(2)), work from the latest")
			var size = 0
			for held in store.rows("SELECT at, agent, key, from_value, to_value FROM task_revisions WHERE project_id = ? AND task_id = ? AND id >= ? ORDER BY id", [project, task, Int(edge.text(2)) ?? 0]) {
				let line = "  \(held.text(0)) \(held.text(1)) \(held.text(2)): " + (held.has(3) ? String(held.text(3).prefix(160)) : "-") + " -> " + (held.has(4) ? String(held.text(4).prefix(160)) : "-")
				guard size + line.utf8.count + 1 <= room else {
					out.append("  cut here, slybar tasks activity \(task) holds the rest")
					break
				}
				out.append(line)
				size += line.utf8.count + 1
			}
		}
		for edge in stale where edge.text(0) == "file" {
			out.append("changed\tfile \(edge.text(1)) since commit \(edge.text(3).prefix(9)), work from the latest")
			var size = 0
			for put in graph.rows("SELECT f.commit_sha, coalesce((SELECT p.hash FROM file_revisions p WHERE p.project = f.project AND p.path = f.path AND (p.at, p.seq) < (f.at, f.seq) ORDER BY p.at DESC, p.seq DESC LIMIT 1), ''), f.hash FROM file_revisions f WHERE f.project = $1::int AND f.path = $2::text AND (f.at, f.seq) >= (SELECT s.at, s.seq FROM file_revisions s WHERE s.project = $1::int AND s.path = $2::text AND s.commit_sha = $3::text LIMIT 1) ORDER BY f.at, f.seq", [project, edge.text(1), edge.text(3)]) {
				func held(_ hash: String) -> String {
					hash.isEmpty ? "" : String(decoding: graph.rows("SELECT content FROM blobs WHERE hash = $1::text", [hash]).first?.data(0) ?? Data(), as: UTF8.self)
				}
				out.append("  commit \(put.text(0).prefix(9))")
				for line in diff(held(put.text(1)), held(put.text(2))).components(separatedBy: "\n") {
					guard size + line.utf8.count + 5 <= room else {
						out.append("    cut here, slybar index revisions \(edge.text(1)) holds the rest")
						break
					}
					out.append("    " + line)
					size += line.utf8.count + 5
				}
			}
		}
		for edge in stale where edge.text(0) != "task" && edge.text(0) != "file" {
			out.append("changed\t\(name(edge.text(0), edge.text(1))) since revision \(edge.text(2)), work from the latest")
			var size = 0
			for put in graph.rows("SELECT rev, who, change ->> 'diff' FROM revisions WHERE project = $1::int AND kind = $2::text AND id = $3::text AND change ->> 'box' = 'put' AND rev >= $4::bigint ORDER BY rev", [project, edge.text(0), edge.text(1), edge.text(2)]) {
				out.append("  revision \(put.int(0)) by \(put.text(1))")
				for line in put.text(2).components(separatedBy: "\n") {
					guard size + line.utf8.count + 5 <= room else {
						out.append("    cut here, slybar box revisions \(name(edge.text(0), edge.text(1))) holds the rest")
						break
					}
					out.append("    " + line)
					size += line.utf8.count + 5
				}
			}
		}
		if !stale.isEmpty { graph.write(drop: [Drop(project, sourceKind: "task", sources: [task], rels: ["stale since"])]) }
		return out
	}

	@discardableResult
	static func imports(_ graph: GraphStore, _ store: Store) -> Int? {
		guard graph.rows("SELECT 1 FROM imports WHERE name = 'boxes'").isEmpty else { return 0 }
		var count = 0
		for held in store.rows("SELECT id, root FROM projects ORDER BY id") {
			let project = held.int(0)
			let commit = head(held.text(1))
			guard start(graph, project, commit: commit) else { return nil }
			count += 1
			let every = store.rows("SELECT id FROM tasks WHERE project_id = ? ORDER BY id", [project]).map { $0.int(0) }
			guard every.isEmpty || graph.write(add: every.map { GraphEdge(project, "architecture", only, "governs", "task", $0) }, who: "import") else { return nil }
			for old in store.rows("SELECT id, title FROM plans WHERE project_id = ? ORDER BY id", [project]) {
				let spec = store.rows("SELECT note FROM plan_nodes WHERE plan_id = ? AND kind = 'spec' ORDER BY id LIMIT 1", [old.int(0)]).first?.text(0) ?? ""
				var tasks: [(id: Int, title: String, after: [Int])] = []
				for node in store.rows("SELECT target FROM plan_nodes WHERE plan_id = ? AND target_kind = 'task' ORDER BY id", [old.int(0)]) {
					guard let id = Int(node.text(0)), let task = store.rows("SELECT title FROM tasks WHERE project_id = ? AND id = ?", [project, id]).first else { continue }
					tasks.append((id, task.text(0), Tasks.edges(project, id, "depends", graph: graph).compactMap { Int($0) }))
				}
				guard plan(graph, project, old.int(0), old.text(1), spec, tasks: tasks, who: "import", commit: commit) else { return nil }
				count += 2
			}
			let design = Design.box(graph, store, project, held.text(1))
			if !design.isEmpty {
				guard put(graph, project, "design", only, design, who: "import", commit: commit) != nil else { return nil }
				count += 1
			}
		}
		guard graph.exec("INSERT INTO imports (name, rows) VALUES ('boxes', $1::int) ON CONFLICT (name) DO UPDATE SET rows = excluded.rows, at = now()", [count]) else { return nil }
		return count
	}

	static func opened(_ store: Store) -> GraphStore? {
		guard let graph = Index.graph() else { return nil }
		imports(graph, store)
		return graph
	}

	static func target(_ words: [String]) -> (kind: String, id: String, rest: [String])? {
		guard let kind = words.first, kinds.contains(kind) else { return nil }
		if whole.contains(kind) { return (kind, only, Array(words.dropFirst())) }
		guard words.count > 1, Int(words[1]) != nil else { return nil }
		return (kind, words[1], Array(words.dropFirst(2)))
	}

	static func first(_ text: String) -> String {
		String((text.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "# ")).prefix(80))
	}

	static func counts(_ diff: String) -> (added: Int, removed: Int) {
		let lines = diff.components(separatedBy: "\n")
		return (lines.filter { $0.hasPrefix("+") }.count, lines.filter { $0.hasPrefix("-") }.count)
	}

	static func run(_ args: [String]) -> Int32 {
		guard !Tasks.main.isEmpty else { return Base.fail("box: not inside a git repository", 2) }
		let (named, words) = Memory.options(args)
		guard let verb = words.first, ["list", "show", "put", "revisions", "diff", "new"].contains(verb) else { return Base.fail(usage, 2) }
		guard let store = Tasks.store(["put", "new"].contains(verb)) else { return Base.fail("box: no project for \(Tasks.main) in \(Index.database), slybar box put creates it", 1) }
		guard let graph = opened(store) else { return Base.fail("box: the graph store of \(Index.database) is not kept, SLYCBAR_PG names its folder", 1) }
		let project = Tasks.project
		let json = named["json"] != nil
		let rest = Array(words.dropFirst())
		let commit = head(Tasks.main)
		if verb == "list" {
			guard rest.isEmpty else { return Base.fail(usage, 2) }
			let found = graph.rows("SELECT n.kind, n.id, coalesce(r.rev, 0), coalesce(r.at, ''), coalesce(r.who, ''), n.attrs ->> 'text' FROM nodes n LEFT JOIN LATERAL (SELECT rev, \(stamp) AS at, who FROM revisions v WHERE v.project = n.project AND v.kind = n.kind AND v.id = n.id AND v.change ->> 'box' = 'put' ORDER BY rev DESC LIMIT 1) r ON true WHERE n.project = $1::int AND n.kind IN ('architecture', 'design', 'plan', 'spec') AND n.attrs ->> 'text' IS NOT NULL ORDER BY array_position(ARRAY['architecture', 'design', 'plan', 'spec'], n.kind), CASE WHEN n.id ~ '^[0-9]+$' THEN n.id::int ELSE 0 END", [project])
			for row in found {
				if json {
					Base.say(Base.text(["kind": row.text(0), "id": row.text(1), "revision": row.int(2), "at": row.text(3), "who": row.text(4), "title": first(row.text(5))] as Json))
				} else {
					Base.say("\(row.text(0))\t\(row.text(1))\t\(row.int(2))\t\(row.text(3))\t\(row.text(4))\t\(first(row.text(5)))")
				}
			}
			return 0
		}
		if verb == "new" {
			guard rest.count == 2, rest[0] == "plan", !rest[1].trimmingCharacters(in: .whitespaces).isEmpty else { return Base.fail(usage, 2) }
			guard let made = Graph.fresh(store, project, Tasks.main, rest[1], nil) else { return Base.fail("graph: cannot write the plan") }
			Base.say(String(made))
			guard plan(graph, project, made, rest[1], "", tasks: [], who: who(named), commit: commit) else { return Base.fail("box: the graph store did not take the plan: " + graph.error, 1) }
			return 0
		}
		if verb == "diff" {
			guard let (kind, id, ends) = target(rest), ends.count == 2, let from = Int(ends[0]), let to = Int(ends[1]) else { return Base.fail(usage, 2) }
			guard let before = from == 0 ? "" : text(graph, project, kind, id, at: from), let after = text(graph, project, kind, id, at: to) else { return Base.fail("box: \(name(kind, id)) has no revision at \(from == 0 ? to : from) or before", 1) }
			Base.say("--- \(name(kind, id))@\(from)\n+++ \(name(kind, id))@\(to)\n" + diff(before, after))
			return 0
		}
		guard let (kind, id, extra) = target(rest), extra.isEmpty else { return Base.fail(usage, 2) }
		if verb == "revisions" {
			let found = graph.rows("SELECT rev, \(stamp), who, commit_sha, change ->> 'diff' FROM revisions WHERE project = $1::int AND kind = $2::text AND id = $3::text AND change ->> 'box' = 'put' ORDER BY rev", [project, kind, id])
			guard !found.isEmpty else { return Base.fail("box: \(name(kind, id)) has no revision", 1) }
			for row in found {
				let (added, removed) = counts(row.text(4))
				if json {
					Base.say(Base.text(["revision": row.int(0), "at": row.text(1), "who": row.text(2), "commit": row.text(3), "added": added, "removed": removed] as Json))
				} else {
					Base.say("\(row.int(0))\t\(row.text(1))\t\(row.text(2))\t\(row.text(3).prefix(9))\t+\(added) -\(removed)")
				}
			}
			return 0
		}
		if verb == "show" {
			let at = named["at"].flatMap { Int($0) }
			guard named["at"] == nil || at != nil else { return Base.fail(usage, 2) }
			guard let body = text(graph, project, kind, id, at: at), let made = latest(graph, project, kind, id, at: at) else { return Base.fail("box: \(name(kind, id)) has no revision" + (at.map { " at \($0) or before" } ?? ""), 1) }
			let landed = kind == "plan" ? graph.rows("SELECT target FROM edges WHERE project = $1::int AND source_kind = 'plan' AND source = $2::text AND rel = 'landed in' AND target_kind = 'commit' ORDER BY seq", [project, id]).map { $0.text(0) } : []
			if json {
				Base.say(Base.text(["kind": kind, "id": id, "revision": made.rev, "at": made.at, "who": made.who, "commit": made.commit, "text": body].merging(kind == "plan" ? ["landed": landed] : [:]) { $1 } as Json))
			} else {
				FileHandle.standardOutput.write(Data((body + (landed.isEmpty ? "" : (body.hasSuffix("\n") ? "" : "\n") + "landed: " + landed.map { String($0.prefix(9)) }.joined(separator: " ") + "\n")).utf8))
			}
			return 0
		}
		guard isatty(0) == 0 else { return Base.fail("box: the text is read from stdin", 2) }
		let body = Tasks.piped()
		guard !body.isEmpty else { return Base.fail("box: the text is read from stdin and it is empty", 2) }
		if kind == "plan" || kind == "spec", graph.rows("SELECT 1 FROM nodes WHERE project = $1::int AND kind = 'plan' AND id = $2::text AND attrs ->> 'text' IS NOT NULL", [project, id]).isEmpty { return Base.fail("box: no plan \(id), slybar box new plan makes one", 1) }
		let by = who(named)
		guard let made = put(graph, project, kind, id, body, who: by, commit: commit) else { return Base.fail("box: the graph store did not take \(name(kind, id)): " + graph.error, 1) }
		guard made.changed else {
			Base.say("\(name(kind, id)): unchanged at revision \(made.rev)")
			return 0
		}
		let (added, removed) = counts(made.diff)
		Base.say("\(name(kind, id)): revision \(made.rev) by \(by), +\(added) -\(removed)")
		if !made.created { nudge(graph, store, project, kind, id, made, who: by, commit: commit).forEach(Base.say) }
		return 0
	}
}

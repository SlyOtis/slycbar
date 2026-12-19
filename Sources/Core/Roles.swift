import Foundation
import Kit
import Store

struct Run {
	let id: String
	let project: Int
	let attrs: Json

	func text(_ key: String) -> String { attrs[key] as? String ?? "" }
	func number(_ key: String) -> Int { attrs[key] as? Int ?? 0 }
	var role: String { text("role") }
	var task: String { text("task") }
	var plan: String { text("plan") }
	var model: String { text("model") }
	var start: String { text("start") }
	var end: String { text("end") }
	var outcome: String { text("outcome") }
	var reason: String { text("reason") }
	var log: String { text("log") }
	var after: String { text("after") }
	var rung: Int { number("rung") }
	var pid: Int { number("pid") }
	var escalated: Bool { attrs["escalated"] as? Bool == true }
	var open: Bool { end.isEmpty }
	var criteria: [Json] { attrs["criteria"] as? [Json] ?? [] }
	var causes: [String] { attrs["causes"] as? [String] ?? [] }
	var verdicts: [Json] { outcome == "timeout" ? [["id": "timeout", "pass": false, "cause": causes.first ?? "", "note": "the \(role) run on \(model) was stopped past its cap of \(Roles.shown(Roles.cap(role))) minutes"] as Json] : criteria }
}

enum Roles {
	static let names = ["planner", "lead", "tester", "worker", "reviewer"]
	static let causes = ["code", "criteria", "missing tool", "change needed elsewhere", "model", "environment"]
	static let automatic: Set<String> = ["slycbar", "loop"]

	static let planner = """
	---
	name: planner
	description: Plans one part of a feature that was too large for the project lead to divide, in words, and writes no code.
	---
	You are the planner. You are given one part of a plan with the spec and the architecture it sits in. Read the code the part touches, in full where it is decided, and write no file and no code. State what the part is to build and why, the contract it must not break and the mechanism it reuses, in plain text a project lead can divide into tasks. A name that no part of the order or the code holds is said as new.
	"""

	static let lead = """
	---
	name: lead
	description: Divides a plan into tasks, names the tools to use and where to look for each, and writes no code.
	---
	You are the project lead. You divide the work of one plan into tasks, best effort: one task is one unit of work on one surface, and no two tasks that run side by side own the same path. For every task you name the tools to use, such as the repo's justfile recipes, its skills and slybar index find when the code index is on, and where to look, as files and symbols from the index, and why. You never write code and never edit a file. A part of the plan that is too large to divide is handed to a planner as a part. When a review sends a task back to you, read the reviewer's result and check whether a tool is missing, whether a change is needed elsewhere, whether the criteria are wrong, or whether the task is; then revise the task, make new tasks, or ask for new criteria.
	"""

	static let tester = """
	---
	name: tester
	description: Writes the test criteria of a task before any work, as checks a reviewer can run or verify, and writes no code.
	---
	You are the tester. Before any work on a task begins you write the criteria its finished work is judged against: commands with the result each must give, and statements a reviewer can confirm in the diff. A criterion can fail, can be checked by someone who has not seen the work, and names a path, a symbol, a command or a number. Every behaviour, error case and test the task's words name has a criterion of its own. A criterion is a command with the result it must give, or a statement that can be checked in the diff of the task's commits against its base. A criterion never depends on the state of the working tree after a commit (git status, git diff HEAD), on a fixed line number, on a literal input or a count the task did not name, or on the exact number of tests. When the reviewer fails a criterion with the cause criteria, you are given only that criterion and the reviewer's reason, and you replace it or drop it; the criteria that passed are not yours to touch. Read the task and the code it touches. Run nothing that changes a file and write no file.
	"""

	static let worker = """
	---
	name: worker
	description: Builds one task in its worktree and hands back with a note.
	---
	You are the worker of one task, launched fresh for it. Read every file you will edit in full before the first edit, change only what the task's scope owns, and match the nearest existing implementation. Follow the look section for the tools and the places to read, and build to the criteria. Run slybar tasks gate <id> before you hand back, commit in the worktree with a one line message and no trailer, written as the commit line of the brief says, and hand back with slybar tasks report <id> put worker <done|partial> <commit> "<one sentence>" with the full report on stdin: what changed, what you did not do and what you could not find. Git config is never changed: commit with the identity git already resolves. When the work cannot be committed, or waits on a name or a choice only the user holds, hand back partial at once and say why.
	"""

	static let reviewer = """
	---
	name: reviewer
	description: Tests a finished task against the criteria the tester wrote and answers pass or fail for each with a cause, and edits nothing.
	---
	You are the reviewer. You get the whole task, the diff of its branch, the worker's note and the gate result. Test the work against the criteria and nothing else: run each command criterion in the tree and compare with what is expected, and confirm each statement in the diff. A failure names its cause from the fixed set you are given. You write no file and never fix what you find.
	"""

	static func defaults(_ role: String) -> String {
		["planner": planner, "lead": lead, "tester": tester, "worker": worker, "reviewer": reviewer][role] ?? ""
	}

	static func rungs(_ role: String) -> [String] {
		Tools.text("model." + role).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
	}

	static func rung(_ role: String, _ at: Int) -> (spec: String, model: String, env: [String: String]) {
		let held = rungs(role)
		return rung(spec: held.isEmpty ? "" : held[min(max(at, 0), held.count - 1)])
	}

	static func rung(spec: String) -> (spec: String, model: String, env: [String: String]) {
		guard spec.hasPrefix("ollama:") else { return (spec, spec, Base.tools()) }
		return (spec, String(spec.dropFirst(7)), Base.tools().merging(["ANTHROPIC_BASE_URL": Tools.text("ollama.address"), "ANTHROPIC_AUTH_TOKEN": "ollama", "ANTHROPIC_API_KEY": "", "OLLAMA_CONTEXT_LENGTH": String(Int(Tools.number("ollama.context")))]) { $1 })
	}

	static func now() -> String {
		let iso = ISO8601DateFormatter()
		iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		return iso.string(from: Date())
	}

	static func moment(_ text: String) -> Date? {
		let iso = ISO8601DateFormatter()
		iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		return iso.date(from: text)
	}

	static func cap(_ role: String) -> Double {
		Tools.number("timeout." + role)
	}

	static func shown(_ number: Double) -> String {
		String(format: "%g", number)
	}

	static func open(_ graph: GraphStore, _ project: Int, _ root: String) -> Bool {
		let commit = Boxes.head(root)
		let held = Base.read(root + "/.claude/agents/task.md")
		for role in names where Boxes.text(graph, project, "agent", role) == nil {
			guard Boxes.put(graph, project, "agent", role, role == "worker" && !held.isEmpty ? held : defaults(role), who: "slycbar", commit: commit) != nil else { return false }
		}
		if graph.rows("SELECT 1 FROM imports WHERE name = $1::text", ["agents " + String(project)]).isEmpty {
			var count = 0
			for file in ((try? FileManager.default.contentsOfDirectory(atPath: root + "/.claude/agents")) ?? []).filter({ $0.hasSuffix(".md") }).sorted() {
				let role = String(file.dropLast(3))
				guard !names.contains(role), role != "task", Boxes.text(graph, project, "agent", role) == nil else { continue }
				guard Boxes.put(graph, project, "agent", role, Base.read(root + "/.claude/agents/" + file), who: "import", commit: commit) != nil else { return false }
				count += 1
			}
			guard graph.exec("INSERT INTO imports (name, rows) VALUES ($1::text, $2::int) ON CONFLICT (name) DO UPDATE SET rows = excluded.rows, at = now()", ["agents " + String(project), count]) else { return false }
		}
		guard graph.rows("SELECT 1 FROM imports WHERE name = $1::text", ["rules " + String(project)]).isEmpty else { return true }
		var count = 0
		let files = ["CLAUDE.md"] + (((try? FileManager.default.subpathsOfDirectory(atPath: root + "/.claude/rules")) ?? []).filter { $0.hasSuffix(".md") }.sorted().map { ".claude/rules/" + $0 })
		for file in files {
			let text = Base.read(root + "/" + file)
			guard !text.isEmpty, Boxes.text(graph, project, "rule", file) == nil else { continue }
			guard Boxes.put(graph, project, "rule", file, text, who: "import", commit: commit) != nil else { return false }
			count += 1
		}
		return graph.exec("INSERT INTO imports (name, rows) VALUES ($1::text, $2::int) ON CONFLICT (name) DO UPDATE SET rows = excluded.rows, at = now()", ["rules " + String(project), count])
	}

	static func change(_ graph: GraphStore, _ project: Int, _ role: String, _ text: String, who: String, commit: String, propose: Bool = false, kind: String = "agent") -> (rev: Int, proposed: Bool, id: String)? {
		if let held = Boxes.latest(graph, project, kind, role), propose || automatic.contains(who) && !automatic.contains(held.who) {
			let n = (graph.rows("SELECT count(*) FROM nodes WHERE project = $1::int AND kind = $2::text AND id LIKE $3::text", [project, kind, role + "~%"]).first?.int(0) ?? 0) + 1
			let id = role + "~" + String(n)
			guard Boxes.put(graph, project, kind, id, text, who: who, commit: commit) != nil, graph.write(add: [GraphEdge(project, kind, role, "proposed", kind, id, path: String(held.rev))], who: who) else { return nil }
			return (held.rev, true, id)
		}
		return Boxes.put(graph, project, kind, role, text, who: who, commit: commit).map { ($0.rev, false, role) }
	}

	static func proposals(_ graph: GraphStore, _ project: Int, _ role: String, kind: String = "agent") -> [String] {
		graph.rows("SELECT target FROM edges WHERE project = $1::int AND source_kind = $2::text AND source = $3::text AND rel = 'proposed' ORDER BY seq", [project, kind, role]).map { $0.text(0) }
	}

	static func accept(_ graph: GraphStore, _ project: Int, _ role: String, who: String, commit: String, kind: String = "agent") -> Int? {
		guard let id = proposals(graph, project, role, kind: kind).last, let text = Boxes.text(graph, project, kind, id), let made = Boxes.put(graph, project, kind, role, text, who: who, commit: commit),
			graph.write(drop: [Drop(project, sourceKind: kind, sources: [role], rels: ["proposed"], targetKind: kind, targets: [id])], who: who) else { return nil }
		return made.rev
	}

	static func on(_ graph: GraphStore, _ project: Int, _ kind: String, _ id: String) -> Bool {
		graph.rows("SELECT 1 FROM edges WHERE project = $1::int AND source_kind = 'project' AND source = $2::text AND rel = 'left out' AND target_kind = $3::text AND target = $4::text", [project, String(project), kind, id]).isEmpty
	}

	static func switched(_ graph: GraphStore, _ project: Int, _ kind: String, _ id: String, _ on: Bool, who: String) -> Bool {
		guard Boxes.latest(graph, project, kind, id) != nil else { return false }
		return on ? graph.write(drop: [Drop(project, sourceKind: "project", sources: [project], rels: ["left out"], targetKind: kind, targets: [id])], who: who) : graph.write(add: [GraphEdge(project, "project", project, "left out", kind, id)], who: who)
	}

	static func listed(_ graph: GraphStore, _ project: Int, _ kind: String) -> [(id: String, rev: Int, at: String, who: String, proposed: Int, on: Bool)] {
		graph.rows("SELECT id FROM nodes WHERE project = $1::int AND kind = $2::text AND id NOT LIKE '%~%' ORDER BY id", [project, kind]).compactMap { row in
			Boxes.latest(graph, project, kind, row.text(0)).map { (row.text(0), $0.rev, $0.at, $0.who, proposals(graph, project, row.text(0), kind: kind).count, on(graph, project, kind, row.text(0))) }
		}
	}

	static func agents(_ held: [(role: String, text: String)]) -> String {
		var all: Json = [:]
		for (role, text) in held {
			let front = Tasks.front(text)
			var one: Json = ["description": front.fields.first { $0.key == "description" }?.value ?? role, "prompt": front.body.trimmingCharacters(in: .whitespacesAndNewlines)]
			if let tools = front.fields.first(where: { $0.key == "tools" })?.value, !tools.isEmpty {
				one["tools"] = tools.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
			}
			all[role] = one
		}
		return Base.text(all)
	}

	static func written(_ graph: GraphStore, _ project: Int, _ role: String, _ dir: String) -> (path: String, rev: Int, rules: String)? {
		guard on(graph, project, "agent", role), let text = Boxes.text(graph, project, "agent", role), let held = Boxes.latest(graph, project, "agent", role) else { return nil }
		var definitions: [(role: String, text: String)] = [(role, text)]
		for other in listed(graph, project, "agent") where other.on && !names.contains(other.id) {
			if let more = Boxes.text(graph, project, "agent", other.id) { definitions.append((other.id, more)) }
		}
		try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		Base.write(dir + "/agents.json", agents(definitions))
		let rules = listed(graph, project, "rule").filter(\.on).compactMap { rule in Boxes.text(graph, project, "rule", rule.id).map { "# " + rule.id + "\n\n" + $0 } }
		if !rules.isEmpty { Base.write(dir + "/rules.md", rules.joined(separator: "\n\n")) }
		return (dir + "/agents.json", held.rev, rules.isEmpty ? "" : dir + "/rules.md")
	}

	static func runs(_ graph: GraphStore, _ project: Int? = nil) -> [Run] {
		graph.rows("SELECT project, id, attrs::text FROM nodes WHERE kind = 'run' AND ($1::int IS NULL OR project = $1::int) ORDER BY attrs ->> 'start', id", [project]).compactMap { row in
			Base.parse(row.text(2)).map { Run(id: row.text(1), project: row.int(0), attrs: $0) }
		}
	}

	static func begin(_ graph: GraphStore, _ project: Int, _ id: String, _ attrs: Json, of: (kind: String, id: String)) -> Bool {
		let role = attrs["role"] as? String ?? ""
		var edges = [GraphEdge(project, "run", id, "of", of.kind, of.id), GraphEdge(project, "run", id, "by", "agent", role, path: String(attrs["definition"] as? Int ?? 0))]
		if let after = attrs["after"] as? String, !after.isEmpty { edges.append(GraphEdge(project, "run", id, "after", "run", after)) }
		return graph.write(add: edges, put: [GraphNode(project, "run", id, attrs: Base.text(attrs))], who: role)
	}

	static func spent(_ usage: Json) -> (input: Int, output: Int, cacheWrite: Int, cacheRead: Int) {
		let write = usage["cache_creation_input_tokens"] as? Int ?? 0
		let read = usage["cache_read_input_tokens"] as? Int ?? 0
		return ((usage["input_tokens"] as? Int ?? 0) + write + read, usage["output_tokens"] as? Int ?? 0, write, read)
	}

	static func recorded(_ graph: GraphStore, _ project: Int, id: String = UUID().uuidString.lowercased(), role: String, mode: String, of: (kind: String, id: String), model: String, start: String, wrap: Json, log: String, reason: String, outcome: String = "ok") -> Bool {
		let used = spent(wrap["usage"] as? Json ?? [:])
		let attrs: Json = ["role": role, "task": of.kind == "task" ? of.id : "", "plan": of.kind == "plan" ? of.id : "", "mode": mode, "model": model, "rung": 0, "escalated": false, "definition": Boxes.latest(graph, project, "agent", role)?.rev ?? 0, "start": start, "end": now(), "outcome": outcome, "reason": reason, "tokens_in": used.input, "tokens_out": used.output, "cache_write": used.cacheWrite, "cache_read": used.cacheRead, "tool_calls": Loop.heard(log).tools, "turns": wrap["num_turns"] as? Int ?? 0, "pid": 0, "log": log, "dir": Tasks.main, "after": ""]
		return begin(graph, project, id, attrs, of: of)
	}

	static func put(_ graph: GraphStore, _ run: Run, _ more: Json) -> Bool {
		graph.write(put: [GraphNode(run.project, "run", run.id, attrs: Base.text(run.attrs.merging(more) { $1 }))], who: run.role)
	}

	static func statistics(_ held: [Run]) -> [(role: String, model: String, runs: Int, passed: Int, escalated: Int, tokensIn: Int, tokensOut: Int, seconds: Int)] {
		var grouped: [String: (runs: Int, passed: Int, escalated: Int, tokensIn: Int, tokensOut: Int, seconds: Int)] = [:]
		for run in held where !run.open {
			var one = grouped[run.role + "\t" + run.model, default: (0, 0, 0, 0, 0, 0)]
			one.runs += 1
			one.passed += ["ok", "pass"].contains(run.outcome) ? 1 : 0
			one.escalated += run.escalated ? 1 : 0
			one.tokensIn += run.number("tokens_in")
			one.tokensOut += run.number("tokens_out")
			one.seconds += Int(max((moment(run.end) ?? Date()).timeIntervalSince(moment(run.start) ?? Date()), 0))
			grouped[run.role + "\t" + run.model] = one
		}
		return grouped.sorted { $0.key < $1.key }.map { entry in
			let cut = entry.key.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
			return (cut[0], cut[1], entry.value.runs, entry.value.passed, entry.value.escalated, entry.value.tokensIn, entry.value.tokensOut, entry.value.seconds)
		}
	}
}

import Foundation
import Store

enum Loop {
	static let usage = "usage: slybar loop on|off|status [--here]|step|tick|agent list|show <role> [--at <revision>]|put <role> [--who <who>]|accept <role>"

	static let reading = ["--permission-mode", "dontAsk", "--permission-prompts", "none", "--allowedTools", "Read", "Grep", "Glob", "Bash", "--disallowedTools", "Edit", "Write", "MultiEdit", "NotebookEdit"]
	static let working = ["--permission-mode", "acceptEdits", "--permission-prompts", "none", "--allowedTools", "Bash"]

	static let planning = """
	You plan one part of a larger plan, and you write no file and no code. Read the part, the spec and the architecture below and the code the part touches. Your last message is one JSON object and nothing around it:
	{"spec": "<what the part is to build and why, plain text, the contract it must not break and the mechanism it reuses>"}
	A name no part of the order or the code holds is said as new in the spec.
	"""

	static let dividing = """
	You divide one plan into tasks, best effort, and you write no file and no code. Read the plan, the spec and the architecture below and the code the plan touches; slybar index find <name> says where a symbol is defined and used. Your last message is one JSON object and nothing around it:
	{"tasks": [{"title": "<one line>", "slug": "<lowercase words joined by hyphens>", "kind": "feature" | "bug" | "check", "domain": "frontend" | "data" | "access" | "backend" | "documentation", "size": "s" | "m" | "l" | "xl", "words": "<what the task does, plain text>", "scope": ["<repo relative path or glob the task owns>"], "trace": "<what you read: path:line and what it does there>", "look": "<the tools to use and where to look: files and symbols from the index, and why>", "depends": ["<slug of a task of this plan that is done first>"]}], "parts": [{"title": "<one line>", "order": "<a part too large to divide here, in words>"}]}
	One task is one unit of work on one surface, and no two tasks that run side by side own the same path. A part is handed to a planner and becomes a plan of its own. tasks and parts may each be empty, never both.
	"""

	static let revising = """
	A task failed its review. You are the project lead: you write no file and no code. Read the task and the reviewer's result below and check whether a tool is missing, whether a change is needed elsewhere, whether the criteria are wrong, or whether the task is. Your last message is one JSON object and nothing around it:
	{"revise": {"words": "<what the task does now>", "scope": ["<path>"], "trace": "<what you read>", "look": "<the tools to use and where to look>"}, "tasks": [<tasks that must be done first, each as in a division, depends only on each other>], "criteria": "keep" | "revise", "note": "<what you changed and why, one paragraph>"}
	revise and tasks may be left out. criteria revise sends the task to the tester again with your note.
	"""

	static let testing = """
	You write the test criteria of one task before any work is done, and you write no file. Read the task below and the code it touches. Your last message is one JSON object and nothing around it:
	{"criteria": [{"run": "<a command a reviewer runs in the task's tree>", "expect": "<what it prints or the exit status it returns>"} | {"confirm": "<a statement a reviewer confirms in the diff>"}]}
	Every criterion can fail, can be checked by someone who has not seen the work, and names a path, a symbol, a command or a number. At least one.
	"""

	static let reviewing = """
	You review one finished task against the criteria the tester wrote for it, and you write no file. Your working directory is the task's tree. Run each run criterion's command and compare it with what is expected, and confirm each confirm statement in the diff below. Your last message is one JSON object and nothing around it:
	{"criteria": [{"id": "C1", "pass": true | false, "cause": "<only when pass is false: code, criteria, missing tool, change needed elsewhere, model or environment>", "note": "<what you ran or read and what you saw>"}]}
	cause: code is work that is wrong; criteria is a criterion that is wrong or cannot be run; missing tool is a tool the worker lacked; change needed elsewhere is a fix that belongs in another file or task; model is a worker model too weak for the task; environment is the machine or the gate failing through no fault of the work. Every criterion has one entry.
	"""

	struct Heard {
		var text = ""
		var seen = false
		var failed = false
		var tokensIn = 0
		var tokensOut = 0
		var turns = 0
		var tools = 0
	}

	static func run(_ args: [String]) -> Int32 {
		let rest = Array(args.dropFirst())
		switch args.first ?? "" {
		case "tick": return tick()
		case "status": return rest == ["--here"] ? status() : everywhere()
		case "on", "off", "step", "agent":
			guard !Tasks.main.isEmpty else { return Base.fail("loop: not inside a git repository", 2) }
			guard Consent.allows(Tasks.main, "tasks") else { return Base.fail("loop: tasks are off for \(Tasks.main); slybar project on tasks turns them on", 3) }
			switch args[0] {
			case "on": return switched(true)
			case "off": return switched(false)
			case "step": return step()
			default: return agent(rest)
			}
		default: return Base.fail(usage, 2)
		}
	}

	static func switched(_ on: Bool) -> Int32 {
		guard let store = Tasks.store(true), let graph = Boxes.opened(store) else { return Base.fail("loop: the stores of \(Index.database) do not open", 4) }
		guard !on || Roles.open(graph, Tasks.project, Tasks.main) else { return Base.fail("loop: the agent definitions were not stored: " + graph.error, 4) }
		Tasks.keep("loop", on ? "on" : "off")
		Base.say("loop: \(on ? "on" : "off") for \(Tasks.name)")
		return 0
	}

	static func agent(_ args: [String]) -> Int32 {
		let (named, words) = Memory.options(args)
		guard let store = Tasks.store(true), let graph = Boxes.opened(store), Roles.open(graph, Tasks.project, Tasks.main) else { return Base.fail("loop: the stores of \(Index.database) do not open", 4) }
		let project = Tasks.project
		switch words.first ?? "" {
		case "list":
			for row in graph.rows("SELECT id FROM nodes WHERE project = $1::int AND kind = 'agent' AND id NOT LIKE '%~%' ORDER BY id", [project]) {
				guard let held = Boxes.latest(graph, project, "agent", row.text(0)) else { continue }
				Base.say("\(row.text(0))\t\(held.rev)\t\(held.at)\t\(held.who)\t\(Roles.proposals(graph, project, row.text(0)).count) proposed")
			}
			return 0
		case "show":
			let at = named["at"].flatMap { Int($0) }
			guard words.count == 2, named["at"] == nil || at != nil, let text = Boxes.text(graph, project, "agent", words[1], at: at) else { return Base.fail("loop: no agent \(words.count > 1 ? words[1] : "")", 1) }
			FileHandle.standardOutput.write(Data(text.utf8))
			return 0
		case "put":
			guard words.count == 2, isatty(0) == 0 else { return Base.fail(usage, 2) }
			let body = Tasks.piped()
			guard !body.isEmpty else { return Base.fail("loop: the definition is read from stdin and it is empty", 2) }
			let by = Boxes.who(named)
			guard let made = Roles.change(graph, project, words[1], body, who: by, commit: Boxes.head(Tasks.main)) else { return Base.fail("loop: the graph store did not take \(words[1]): " + graph.error, 1) }
			Base.say(made.proposed ? "\(words[1]): proposed, waits behind revision \(made.rev), slybar loop agent accept \(words[1])" : "\(words[1]): revision \(made.rev) by \(by)")
			return 0
		case "accept":
			guard words.count == 2 else { return Base.fail(usage, 2) }
			guard let rev = Roles.accept(graph, project, words[1], who: Boxes.who(named), commit: Boxes.head(Tasks.main)) else { return Base.fail("loop: \(words[1]) has no proposed revision", 1) }
			Base.say("\(words[1]): revision \(rev)")
			return 0
		default: return Base.fail(usage, 2)
		}
	}

	static func tick() -> Int32 {
		guard let store = Index.open(), let exe = Bundle.main.executablePath else { return Base.fail("loop: the store of \(Index.database) does not open", 4) }
		guard Base.lock("loop tick", wait: false, stale: 3600) else { return 0 }
		defer { Base.unlock("loop tick") }
		for row in store.rows("SELECT id, root FROM projects ORDER BY id") where Tasks.kept("loop", row.int(0)) == "on" && FileManager.default.fileExists(atPath: row.text(1)) {
			Base.say(Base.run(exe, ["loop", "step"], dir: row.text(1)).out.trimmingCharacters(in: .whitespacesAndNewlines))
		}
		return 0
	}

	static func step() -> Int32 {
		guard let store = Tasks.store(), let graph = Boxes.opened(store), let exe = Bundle.main.executablePath else { return Base.fail("loop: no project for \(Tasks.main) in \(Index.database)", 1) }
		guard Tasks.kept("loop") == "on" else {
			Base.say("loop: off for \(Tasks.name)")
			return 0
		}
		guard Base.lock("loop " + Tasks.main, wait: false, stale: 1800) else {
			Base.say("loop: a step of \(Tasks.name) is running")
			return 0
		}
		defer { Base.unlock("loop " + Tasks.main) }
		guard Roles.open(graph, Tasks.project, Tasks.main) else { return Base.fail("loop: the agent definitions were not stored: " + graph.error, 4) }
		harvest(graph, store)
		advance(graph, store, exe)
		return 0
	}

	static func heard(_ log: String) -> Heard {
		var one = Heard()
		for line in Base.read(log).split(separator: "\n") where line.hasPrefix("{") {
			guard let entry = Base.parse(String(line)) else { continue }
			switch entry["type"] as? String {
			case "assistant":
				one.tools += ((entry["message"] as? Json)?["content"] as? [Json] ?? []).filter { $0["type"] as? String == "tool_use" }.count
			case "result":
				let used = entry["usage"] as? Json ?? [:]
				one.seen = true
				one.failed = entry["is_error"] as? Bool == true
				one.text = entry["result"] as? String ?? ""
				one.turns = entry["num_turns"] as? Int ?? 0
				one.tokensIn = (used["input_tokens"] as? Int ?? 0) + (used["cache_creation_input_tokens"] as? Int ?? 0) + (used["cache_read_input_tokens"] as? Int ?? 0)
				one.tokensOut = used["output_tokens"] as? Int ?? 0
			default: break
			}
		}
		return one
	}

	static func harvest(_ graph: GraphStore, _ store: Store) {
		for run in Roles.runs(graph, Tasks.project) where run.open && !Base.alive(run.pid) {
			let said = heard(run.log)
			let result: (String, String, Json) = !said.seen ? ("died", "the log holds no result", Json()) : said.failed ? ("error", String(said.text.prefix(200)), Json()) : settle(run, said, graph, store)
			_ = Roles.finish(graph, run, ["end": Roles.now(), "outcome": result.0, "reason": result.1, "tokens_in": said.tokensIn, "tokens_out": said.tokensOut, "tool_calls": said.tools, "turns": said.turns].merging(result.2) { $1 })
			Base.say("run \(run.id.prefix(8)): \(run.role) \(run.model) \(result.0), \(result.1)")
		}
	}

	static func settle(_ run: Run, _ said: Heard, _ graph: GraphStore, _ store: Store) -> (String, String, Json) {
		let project = Tasks.project
		let parsed = Tasks.object(said.text)
		let task = Int(run.task) ?? 0
		switch run.role {
		case "worker":
			let noted = !store.rows("SELECT 1 FROM task_notes WHERE project_id = ? AND task_id = ? AND at >= ?", [project, task, run.start]).isEmpty
			return ("ok", noted ? "handed back with a note" : "handed back without a note", [:])
		case "planner":
			guard let spec = parsed.map({ Tasks.said($0, "spec") }), !spec.isEmpty, Boxes.put(graph, project, "spec", run.plan, spec, who: "planner", commit: Boxes.head(Tasks.main)) != nil else { return ("unparsed", "the reply holds no spec", [:]) }
			return ("ok", "spec written", [:])
		case "tester":
			guard let items = parsed?["criteria"] as? [Json], !items.isEmpty else { return ("unparsed", "the reply holds no criteria", [:]) }
			var lines: [String] = []
			for (at, item) in items.enumerated() {
				if let command = item["run"] as? String, let expect = item["expect"] as? String, !command.isEmpty, !expect.isEmpty {
					lines.append("C\(at + 1) run: \(command)\n    expect: \(expect)")
				} else if let statement = item["confirm"] as? String, !statement.isEmpty {
					lines.append("C\(at + 1) confirm: \(statement)")
				} else {
					return ("unparsed", "criterion \(at + 1) is neither a run with an expect nor a confirm", [:])
				}
			}
			Tasks.sectioned(task, "Criteria", lines.joined(separator: "\n"), by: "tester")
			return ("ok", "\(items.count) criteria", [:])
		case "lead":
			guard let parsed else { return ("unparsed", "the reply holds no json object", [:]) }
			return run.text("mode") == "divide" ? divided(run, parsed, graph, store) : revised(run, parsed, graph, store)
		default:
			return judged(run, parsed, graph, store)
		}
	}

	static func divided(_ run: Run, _ parsed: Json, _ graph: GraphStore, _ store: Store) -> (String, String, Json) {
		let project = Tasks.project
		let plan = Int(run.plan) ?? 0
		let given = parsed["tasks"] as? [Json] ?? []
		let parts = parsed["parts"] as? [Json] ?? []
		guard !given.isEmpty || !parts.isEmpty else { return ("unparsed", "the reply holds no tasks and no parts", [:]) }
		guard given.allSatisfy({ !Tasks.said($0, "look").isEmpty }) else { return ("unparsed", "a task names no tools and no place to look", [:]) }
		guard parts.allSatisfy({ !Tasks.said($0, "title").isEmpty && !Tasks.said($0, "order").isEmpty }) else { return ("unparsed", "a part holds no title or no order", [:]) }
		if let failed = Tasks.checked(given) { return ("unparsed", failed.message, [:]) }
		guard let made = Tasks.taken(store, given, by: "lead") else { return ("unparsed", "a task was not taken", [:]) }
		let spec = Boxes.text(graph, project, "spec", run.plan) ?? ""
		guard given.isEmpty || Tasks.attach(graph, store, plan, given, made.ids, spec: spec, who: "lead") else { return ("unparsed", "the graph store did not take the plan: " + graph.error, [:]) }
		let commit = Boxes.head(Tasks.main)
		var children: [Int] = []
		for part in parts {
			guard Graph.plan(store, project, Tasks.main, ["new", Tasks.said(part, "title")], [:], []) == 0 else { continue }
			let child = store.last
			guard Boxes.plan(graph, project, child, Tasks.said(part, "title"), "", tasks: [], who: "lead", commit: commit),
				Boxes.put(graph, project, "plan", String(child), "# " + Tasks.said(part, "title") + "\n\n" + Tasks.said(part, "order") + "\n", who: "lead", commit: commit) != nil,
				graph.write(add: [GraphEdge(project, "plan", child, "derived from", "plan", plan)], who: "lead") else { continue }
			children.append(child)
		}
		return ("ok", "\(made.ids.count) tasks, \(children.count) parts", ["tasks": made.ids.values.sorted(), "parts": children])
	}

	static func revised(_ run: Run, _ parsed: Json, _ graph: GraphStore, _ store: Store) -> (String, String, Json) {
		let project = Tasks.project
		guard let file = Tasks.find(run.task), !Tasks.said(parsed, "note").isEmpty else { return ("unparsed", "the reply holds no note", [:]) }
		let criteria = parsed["criteria"] as? String ?? "keep"
		let added = parsed["tasks"] as? [Json] ?? []
		let change = parsed["revise"] as? Json
		guard ["keep", "revise"].contains(criteria) else { return ("unparsed", "criteria is keep or revise", [:]) }
		if let failed = Tasks.checked(added) { return ("unparsed", failed.message, [:]) }
		if let paths = change?["scope"] as? [String] {
			guard !paths.isEmpty, paths.allSatisfy({ Tasks.outside($0) == nil }) else { return ("unparsed", "the revised scope is empty or outside the repo", [:]) }
		}
		let task = Int(run.task) ?? 0
		if let change {
			if let paths = change["scope"] as? [String] { Tasks.put(file, "scope", "[" + paths.joined(separator: ", ") + "]") }
			for (heading, key) in [("Trace", "trace"), ("Look", "look")] where !Tasks.said(change, key).isEmpty {
				Tasks.sectioned(task, heading, Tasks.said(change, key), by: "lead")
			}
		}
		Tasks.sectioned(task, "Revision", Tasks.said(parsed, "note") + (change.map { Tasks.said($0, "words") }.flatMap { $0.isEmpty ? nil : "\nwords now: " + $0 } ?? ""), by: "lead")
		var ids: [Int] = []
		if !added.isEmpty {
			guard let made = Tasks.taken(store, added, by: "lead"), Tasks.attach(graph, store, Int(run.plan) ?? 0, added, made.ids, spec: Boxes.text(graph, project, "spec", run.plan) ?? "", who: "lead") else { return ("unparsed", "the new tasks were not taken", [:]) }
			ids = made.ids.values.sorted()
			Tasks.put(file, "depends", "[" + (Tasks.items(file, "depends").map { $0.filter(\.isNumber) } + ids.map(String.init)).joined(separator: ", ") + "]")
		}
		Tasks.put(file, "session", "")
		Tasks.put(file, "status", "draft")
		return ("ok", "revised\(ids.isEmpty ? "" : ", \(ids.count) new tasks"), criteria \(criteria)", ["criteria": criteria, "tasks": ids])
	}

	static func judged(_ run: Run, _ parsed: Json?, _ graph: GraphStore, _ store: Store) -> (String, String, Json) {
		let project = Tasks.project
		let task = Int(run.task) ?? 0
		let body = store.rows("SELECT body FROM task_sections WHERE project_id = ? AND task_id = ? AND heading = 'Criteria' ORDER BY id DESC LIMIT 1", [project, task]).first?.text(0) ?? ""
		let wanted = body.components(separatedBy: "\n").compactMap { $0.firstMatch(of: #/^(C\d+) /#).map { String($0.1) } }
		guard let items = parsed?["criteria"] as? [Json], !wanted.isEmpty else { return ("unparsed", "the reply holds no criteria", [:]) }
		var verdicts: [Json] = []
		for id in wanted {
			guard let item = items.first(where: { $0["id"] as? String == id }), let pass = item["pass"] as? Bool else { return ("unparsed", "no verdict for \(id)", [:]) }
			let cause = item["cause"] as? String ?? ""
			guard pass || Roles.causes.contains(cause) else { return ("unparsed", "\(id) fails with the cause \"\(cause)\", none of " + Roles.causes.joined(separator: ", "), [:]) }
			verdicts.append(["id": id, "pass": pass, "cause": pass ? "" : cause, "note": Tasks.said(item, "note")])
		}
		if !Tasks.gating.isEmpty, let gate = store.rows("SELECT status, cause FROM task_gates WHERE project_id = ? AND task_id = ? AND ran = ? ORDER BY id DESC LIMIT 1", [project, task, Tasks.gating]).first, !["passed", "accepted"].contains(gate.text(0)) {
			verdicts.append(["id": "gate", "pass": false, "cause": gate.text(1) == "env" ? "environment" : "code", "note": "the gate is \(gate.text(0))"])
		}
		let failed = verdicts.filter { $0["pass"] as? Bool == false }
		let causes = Array(Set(failed.compactMap { $0["cause"] as? String })).sorted()
		if !failed.isEmpty {
			Tasks.sectioned(task, "Review", "reviewer \(run.model): " + failed.map { "\($0["id"] ?? "") (\($0["cause"] ?? "")) \($0["note"] ?? "")" }.joined(separator: "; "), by: "reviewer")
		}
		return (failed.isEmpty ? "pass" : "fail", failed.isEmpty ? "\(verdicts.count) criteria pass" : failed.map { "\($0["id"] ?? "") \($0["cause"] ?? "")" }.joined(separator: ", "), ["criteria": verdicts, "causes": causes])
	}

	static func rung(_ role: String, _ task: String, _ plan: String, _ held: [Run], rungs: Int) -> (index: Int, escalated: Bool) {
		let mine = held.filter { $0.role == role && $0.task == task && $0.plan == plan }
		guard let last = mine.last else { return (0, false) }
		let top = max(rungs - 1, 0)
		guard role == "worker" else { return (last.rung + (mine.suffix(2).count == 2 && mine.suffix(2).allSatisfy { $0.outcome == "unparsed" && $0.rung == last.rung } && last.rung < top ? 1 : 0), false) }
		let reviews = held.filter { review in review.role == "reviewer" && review.task == task && mine.contains { $0.id == review.after && $0.rung == last.rung } }
		var codes: [String: Int] = [:]
		for review in reviews {
			for item in review.criteria where item["pass"] as? Bool == false && item["cause"] as? String == "code" { codes[item["id"] as? String ?? "", default: 0] += 1 }
		}
		let up = (reviews.last.map { $0.after == last.id && $0.causes.contains("model") } ?? false || codes.values.contains { $0 >= 2 }) && last.rung < top
		return (last.rung + (up ? 1 : 0), up)
	}

	static func stage(_ file: String, _ held: [Run]) -> (name: String, run: Run?) {
		switch Tasks.get(file, "status") {
		case "done": return ("done", nil)
		case "blocked": return ("blocked", nil)
		default: break
		}
		guard let tail = held.filter({ $0.task == Tasks.get(file, "id") }).last else { return ("criteria", nil) }
		if tail.open { return ("running", tail) }
		switch (tail.role, tail.outcome) {
		case ("tester", "ok"): return ("work", tail)
		case ("tester", _): return ("criteria", tail)
		case ("lead", "ok"): return (tail.text("criteria") == "revise" ? "criteria" : "work", tail)
		case ("lead", _): return ("revise", tail)
		case ("worker", "ok"): return ("review", tail)
		case ("worker", _): return ("work", tail)
		case ("reviewer", "pass"): return ("serve", tail)
		case ("reviewer", "fail"): return ("revise", tail)
		default: return ("review", tail)
		}
	}

	static func standing(_ graph: GraphStore, _ plan: Int, _ files: [String]) -> String {
		if !files.isEmpty { return files.allSatisfy { Tasks.get($0, "status") == "done" } ? "closed" : "tasks" }
		let spec = Boxes.text(graph, Tasks.project, "spec", String(plan)) ?? ""
		guard !spec.isEmpty, spec != Boxes.specLine(String(plan)) else {
			return graph.rows("SELECT 1 FROM edges WHERE project = $1::int AND source_kind = 'plan' AND source = $2::text AND rel = 'derived from' AND target_kind = 'plan' LIMIT 1", [Tasks.project, String(plan)]).isEmpty ? "spec" : "plan"
		}
		return "divide"
	}

	static func plans(_ store: Store) -> [(id: Int, title: String, files: [String])] {
		store.rows("SELECT id, title FROM plans WHERE project_id = ? ORDER BY id", [Tasks.project]).map { plan in
			(plan.int(0), plan.text(1), Tasks.members(Tasks.project, plan.int(0)).compactMap { Tasks.find(String($0)) })
		}
	}

	static func stale(_ graph: GraphStore, _ task: String) -> Bool {
		!graph.rows("SELECT 1 FROM edges WHERE project = $1::int AND source_kind = 'task' AND source = $2::text AND rel = 'stale since' LIMIT 1", [Tasks.project, task]).isEmpty
	}

	static func begin(_ graph: GraphStore, _ role: String, plan: Int, task: String, mode: String, brief: String, dir: String, held: [Run], after: String?) -> Run? {
		let project = Tasks.project
		let (index, escalated) = rung(role, task, String(plan), held, rungs: Roles.rungs(role).count)
		let chosen = Roles.rung(role, index)
		if chosen.spec.hasPrefix("ollama:"), Base.get(Tools.text("ollama.address") + "/api/version").code != 200 {
			Base.say("waits: \(role) on \(chosen.spec), ollama at \(Tools.text("ollama.address")) does not answer")
			return nil
		}
		let id = UUID().uuidString.lowercased()
		let folder = Tasks.runs + "/" + id
		guard let definition = Roles.written(graph, project, role, folder) else { return nil }
		Base.write(folder + "/prompt", brief)
		guard let pid = Tasks.launch(dir, ["-p", "--agents", definition.path, "--agent", role, "--session-id", id, "--model", chosen.model, "--output-format", "stream-json", "--verbose"] + (role == "worker" ? working : reading), prompt: folder + "/prompt", log: folder + "/log", env: chosen.env) else {
			Base.say("\(role): not started for \(task.isEmpty ? "plan \(plan)" : "task \(task)")")
			return nil
		}
		let attrs: Json = ["role": role, "task": task, "plan": String(plan), "mode": mode, "model": chosen.spec, "rung": index, "escalated": escalated, "definition": definition.rev, "start": Roles.now(), "end": "", "outcome": "", "reason": "", "tokens_in": 0, "tokens_out": 0, "tool_calls": 0, "turns": 0, "pid": pid, "log": folder + "/log", "dir": dir, "after": after ?? ""]
		guard Roles.begin(graph, project, id, attrs, of: task.isEmpty ? ("plan", String(plan)) : ("task", task)) else { return nil }
		Base.say("\(role): \(chosen.spec) started for \(task.isEmpty ? "plan \(plan)" : "task \(task)")\(escalated ? ", a rung up" : ""), pid \(pid), log \(folder)/log")
		return Run(id: id, project: project, attrs: attrs)
	}

	static func briefed(_ exe: String, _ id: String) -> String {
		Base.run(exe, ["tasks", "brief", id], dir: Tasks.main).out
	}

	static func boxes(_ graph: GraphStore, _ plan: Int) -> String {
		let project = Tasks.project
		return ["PLAN \(plan): " + (Boxes.text(graph, project, "plan", String(plan)) ?? ""), "SPEC:\n" + (Boxes.text(graph, project, "spec", String(plan)) ?? ""), "ARCHITECTURE:\n" + (Boxes.text(graph, project, "architecture", Boxes.only) ?? "")].joined(separator: "\n\n")
	}

	static func advance(_ graph: GraphStore, _ store: Store, _ exe: String) {
		let everything = Roles.runs(graph)
		var free = Tasks.workers - everything.filter { $0.open && Base.alive($0.pid) }.count
		var held = everything.filter { $0.project == Tasks.project }
		let all = plans(store)
		var candidates: [(id: String, depends: [String], scope: [String], plan: Int)] = []
		for plan in all {
			if store.rows("SELECT 1 FROM reviews WHERE plan_id = ? LIMIT 1", [plan.id]).first != nil, !Review.approved(store, plan.id) { continue }
			let outline = held.filter { $0.task.isEmpty && $0.plan == String(plan.id) }
			if outline.last?.open == true { continue }
			switch standing(graph, plan.id, plan.files) {
			case "plan":
				guard free > 0, let run = begin(graph, "planner", plan: plan.id, task: "", mode: "plan", brief: planning + "\n\n" + boxes(graph, plan.id), dir: Tasks.main, held: held, after: nil) else { continue }
				held.append(run)
				free -= 1
			case "divide":
				let spent = plan.files.map { "- #\(Tasks.get($0, "id")) \(Tasks.get($0, "title"))" }.joined(separator: "\n")
				guard free > 0, let run = begin(graph, "lead", plan: plan.id, task: "", mode: "divide", brief: dividing + "\n\n" + boxes(graph, plan.id) + (spent.isEmpty ? "" : "\n\nTASKS SO FAR:\n" + spent), dir: Tasks.main, held: held, after: nil) else { continue }
				held.append(run)
				free -= 1
			case "tasks":
				for file in plan.files {
					let id = Tasks.get(file, "id")
					let found = stage(file, held)
					switch found.name {
					case "running":
						guard let tail = found.run, tail.role == "worker", stale(graph, id) else { continue }
						kill(pid_t(tail.pid), SIGTERM)
						_ = Roles.finish(graph, tail, ["end": Roles.now(), "outcome": "stale", "reason": "a box this task hangs on changed"])
						Tasks.put(file, "session", "")
						Tasks.put(file, "status", "draft")
						Base.say("task \(id): stopped, a box it hangs on changed; it is briefed again and started again")
					case "serve":
						Base.say("task \(id): reviewed and passed, served")
						if Tasks.serve([id]) != 0 { Base.say("task \(id): serve refused, tried again at the next step") }
					case "review":
						let work = Tasks.checkout(Tasks.get(file, "tree"))
						guard free > 0, !work.isEmpty else { continue }
						if !Tasks.gating.isEmpty { _ = Tasks.gate([id]) }
						let gate = Tasks.store()?.rows("SELECT status, exit, cause, head, output FROM task_gates WHERE project_id = ? AND task_id = ? AND ran = ? ORDER BY id DESC LIMIT 1", [Tasks.project, Tasks.row(file), Tasks.gating]).first.map { "gate \($0.text(0)), exit \($0.int(1)), cause \($0.text(2)), at \($0.text(3).prefix(9))\n" + $0.text(4) } ?? "no gate runs"
						let base = Tasks.get(file, "base")
						let diff = String(Tasks.git(["diff", base.isEmpty ? Tasks.dev : base, Tasks.get(file, "tree")]).out.prefix(30000))
						let note = store.rows("SELECT agent, state, line, body FROM task_notes WHERE project_id = ? AND task_id = ? ORDER BY n DESC LIMIT 1", [Tasks.project, Tasks.row(file)]).first.map { "\($0.text(0)) \($0.text(1)): \($0.text(2))\n\($0.text(3))" } ?? "none"
						let criteria = store.rows("SELECT body FROM task_sections WHERE project_id = ? AND task_id = ? AND heading = 'Criteria' ORDER BY id DESC LIMIT 1", [Tasks.project, Tasks.row(file)]).first?.text(0) ?? ""
						guard let run = begin(graph, "reviewer", plan: plan.id, task: id, mode: "review", brief: reviewing + "\n\nTASK:\n" + briefed(exe, id) + "\n\nCRITERIA:\n" + criteria + "\n\nWORKER NOTE:\n" + note + "\n\nGATE:\n" + gate + "\n\nDIFF:\n" + diff, dir: work, held: held, after: found.run?.id) else { continue }
						held.append(run)
						free -= 1
					case "revise":
						let reviewed = held.last { $0.role == "reviewer" && $0.task == id }
						var result = ""
						if let reviewed {
							for item in reviewed.criteria {
								let mark: String = item["pass"] as? Bool == true ? "pass" : "fail"
								result += "\(item["id"] ?? "") \(mark) \(item["cause"] ?? "") \(item["note"] ?? "")\n"
							}
							result += "causes: " + reviewed.causes.joined(separator: ", ") + "\nreviewer model: " + reviewed.model
						}
						guard free > 0, let run = begin(graph, "lead", plan: plan.id, task: id, mode: "revise", brief: revising + "\n\nTASK:\n" + briefed(exe, id) + "\n\nREVIEWER RESULT:\n" + result, dir: Tasks.main, held: held, after: found.run?.id) else { continue }
						held.append(run)
						free -= 1
					case "criteria":
						let dividing = held.last { $0.role == "lead" && $0.text("mode") == "divide" && $0.plan == String(plan.id) && ($0.attrs["tasks"] as? [Int])?.contains(Int(id) ?? -1) == true }
						guard free > 0, let run = begin(graph, "tester", plan: plan.id, task: id, mode: "criteria", brief: testing + "\n\nTASK:\n" + briefed(exe, id), dir: Tasks.main, held: held, after: found.run?.id ?? dividing?.id) else { continue }
						held.append(run)
						free -= 1
					case "work":
						candidates.append((id, Tasks.items(file, "depends").map { $0.filter(\.isNumber) }, Tasks.items(file, "scope"), plan.id))
					default: continue
					}
				}
			default: continue
			}
		}
		let done = Set(Tasks.files().filter { Tasks.get($0, "status") == "done" }.map { Tasks.get($0, "id") })
		let flying = Tasks.files().filter { file in ["doing", "review", "testing"].contains(Tasks.get(file, "status")) && !candidates.contains { $0.id == Tasks.get(file, "id") } }.map { Tasks.items($0, "scope") }
		let wave = Tasks.planned(candidates.map { (id: $0.id, depends: $0.depends, scope: $0.scope) }, max(free, 0), done: done, flight: flying).waves.first ?? []
		for id in wave {
			guard let file = Tasks.find(id), let chosen = candidates.first(where: { $0.id == id }) else { continue }
			if Tasks.get(file, "status") == "draft", Tasks.tree([id], planned: true) != 0 { continue }
			let work = Tasks.checkout(Tasks.get(file, "tree"))
			guard !work.isEmpty, let run = begin(graph, "worker", plan: chosen.plan, task: id, mode: "work", brief: briefed(exe, id), dir: work, held: held, after: stage(file, held).run?.id) else { continue }
			held.append(run)
			Tasks.put(file, "session", run.id)
		}
	}

	static func status() -> Int32 {
		guard let store = Tasks.store(), let graph = Boxes.opened(store) else { return Base.fail("loop: the stores of \(Index.database) do not open", 4) }
		let held = Roles.runs(graph, Tasks.project)
		Base.say("loop\t\(Tasks.name)\t\(Tasks.kept("loop") == "on" ? "on" : "off")\tworkers \(Tasks.workers)\tladder " + Roles.names.map { $0 + " " + Roles.rungs($0).joined(separator: ">") }.joined(separator: ", "))
		for plan in plans(store) {
			let place = standing(graph, plan.id, plan.files)
			var counts: [String: Int] = [:]
			for file in plan.files { counts[stage(file, held).name, default: 0] += 1 }
			let order = ["criteria", "work", "running", "review", "revise", "serve", "blocked", "done"]
			let landed = graph.rows("SELECT target FROM edges WHERE project = $1::int AND source_kind = 'plan' AND source = $2::text AND rel = 'landed in' AND target_kind = 'commit' ORDER BY seq", [Tasks.project, plan.id]).map { String($0.text(0).prefix(9)) }
			Base.say("plan \(plan.id)\t\(plan.title)\t\(place)\t" + (plan.files.isEmpty ? "no tasks" : order.filter { counts[$0] != nil }.map { "\($0) \(counts[$0] ?? 0)" }.joined(separator: ", ")) + (landed.isEmpty ? "" : "\tlanded " + landed.joined(separator: " ")))
		}
		let iso = ISO8601DateFormatter()
		iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		Base.say("running")
		for run in held where run.open {
			Base.say("  \(run.role)\t\(run.model)\t\(run.task.isEmpty ? "plan " + run.plan : "task " + run.task)\tsince \(run.start.prefix(19))\t\(Int(Date().timeIntervalSince(iso.date(from: run.start) ?? Date()))) s\t\(Base.alive(run.pid) ? "alive" : "gone")")
		}
		Base.say("last runs")
		for run in held.suffix(10).reversed() {
			Base.say("  \(run.start.prefix(19))\t\(run.role)\t\(run.model)\t\(run.task.isEmpty ? "plan " + run.plan : "task " + run.task)\t\(run.open ? "running" : run.outcome)\t\(run.reason)\(run.escalated ? "\ta rung up" : "")")
		}
		Base.say("statistics, role model runs ok escalated in out seconds")
		for line in Roles.statistics(held) {
			Base.say("  \(line.role)\t\(line.model)\t\(line.runs)\t\(line.passed)\t\(line.escalated)\t\(line.tokensIn)\t\(line.tokensOut)\t\(line.seconds)")
		}
		return 0
	}

	static func everywhere() -> Int32 {
		guard let store = Index.open(), let exe = Bundle.main.executablePath else { return Base.fail("loop: the store of \(Index.database) does not open", 4) }
		let used = Set(Index.graph()?.rows("SELECT DISTINCT project FROM nodes WHERE kind = 'run'").map { $0.int(0) } ?? [])
		var shown = 0
		for row in store.rows("SELECT id, root FROM projects ORDER BY id") where (Tasks.kept("loop", row.int(0)) == "on" || used.contains(row.int(0))) && FileManager.default.fileExists(atPath: row.text(1)) {
			Base.say(Base.run(exe, ["loop", "status", "--here"], dir: row.text(1)).out.trimmingCharacters(in: .whitespacesAndNewlines))
			shown += 1
		}
		if shown == 0 { Base.say("loop: no project has the loop on and none has a run") }
		return 0
	}
}

import Foundation
import Kit
import Store

enum Loop {
	static let usage = "usage: slyed loop on|off|status [--here [--json]]|runs [--here] [--plan n] [--task n] [--json]|step|tick|agent|rule list|show <id> [--at <revision>]|put <id> [--who <who>]|accept <id>|on <id>|off <id>"

	static let fetching = 60.0
	static var pushing: Bool { Tasks.facts["push"] as? Bool == true }

	static let reading = ["--permission-mode", "dontAsk", "--permission-prompts", "none", "--allowedTools", "Read", "Grep", "Glob", "Bash", "--disallowedTools", "Edit", "Write", "MultiEdit", "NotebookEdit"]
	static let working = ["--permission-mode", "acceptEdits", "--permission-prompts", "none", "--allowedTools", "Bash"]

	static let planning = """
	You plan one part of a larger plan, and you write no file and no code. Read the part, the spec and the architecture below and the code the part touches. Your last message is one JSON object and nothing around it:
	{"spec": "<what the part is to build and why, plain text, the contract it must not break and the mechanism it reuses>"}
	A name no part of the order or the code holds is said as new in the spec.
	"""

	static let dividing = """
	You divide one plan into tasks, best effort, and you write no file and no code. Read the plan, the spec and the architecture below and the code the plan touches; Your last message is one JSON object and nothing around it:
	{"tasks": [{"title": "<one line>", "slug": "<lowercase words joined by hyphens>", "kind": "feature" | "bug" | "check", "domain": "frontend" | "data" | "access" | "backend" | "documentation", "size": "s" | "m" | "l" | "xl", "words": "<what the task does, plain text>", "scope": ["<repo relative path or glob the task owns>"], "trace": "<what you read: path:line and what it does there>", "look": "<the tools to use and where to look: files and symbols from the index, and why>", "depends": ["<slug of a task of this plan that is done first>"]}], "parts": [{"title": "<one line>", "order": "<a part too large to divide here, in words>"}]}
	One task is one unit of work on one surface, and no two tasks that run side by side own the same path. A part is handed to a planner and becomes a plan of its own. tasks and parts may each be empty, never both.
	"""

	static let checking = """
	You check the division of one plan whose tasks the planner drafted, and you write no file and no code. Read the plan, the spec and the architecture below, every task, and the code each task touches; For every task you name the tools to use and where to look, and you may split a task by narrowing it and adding the rest as a new task, or merge two tasks into one. A plan of one task is checked the same way. Your last message is one JSON object and nothing around it:
	{"tasks": [{"task": <id of a task below>, "look": "<the tools to use and where to look: files and symbols from the index, and why>", "words": "<what the task does now, only when it changes>", "scope": ["<repo relative path or glob>"], "trace": "<what you read, only when it adds to the task's>"}], "add": [{"title": "<one line>", "slug": "<lowercase words joined by hyphens>", "kind": "feature" | "bug" | "check", "domain": "frontend" | "data" | "access" | "backend" | "documentation", "size": "s" | "m" | "l" | "xl", "words": "<what the task does, plain text>", "scope": ["<repo relative path or glob the task owns>"], "trace": "<what you read: path:line and what it does there>", "look": "<the tools to use and where to look>", "depends": ["<slug of a task in add that is done first>"]}], "merge": [{"into": <task id>, "from": <task id>}], "note": "<what you changed and why, or that the division stands, one paragraph>"}
	Every task that is not merged into another has one entry in tasks, with a look; scope is left out unless it changes; add and merge may be left out. One task is one unit of work on one surface, and no two tasks that run side by side own the same path.
	"""

	static let retesting = """
	You replace the criteria of one task that its reviewer failed with the cause criteria, and you write no file. The work is not run again: the criteria that passed stay as they are and are not yours to touch. Read the task below, the failed criteria with the reviewer's reason for each, and the code the task touches. Your last message is one JSON object and nothing around it:
	{"criteria": [{"id": "<id of a failed criterion>", "run": "<a command a reviewer runs in the task's tree>", "expect": "<what it prints or the exit status it returns>"} | {"id": "<id of a failed criterion>", "confirm": "<a statement a reviewer confirms in the diff>"} | {"id": "<id of a failed criterion>", "drop": true}]}
	Every failed criterion has exactly one entry: the criterion that replaces it, or drop when the task needs none in its place. A replacement can fail, can be checked by someone who has not seen the work, and does not depend on what made the criterion it replaces fail.
	"""

	static let revising = """
	A task failed its review. You are the project lead: you write no file and no code. Read the task and the reviewer's result below and check whether a tool is missing, whether a change is needed elsewhere, whether the criteria are wrong, or whether the task is. Your last message is one JSON object and nothing around it:
	{"revise": {"words": "<what the task does now>", "scope": ["<repo relative path or glob, nothing else>"], "trace": "<what you read>", "look": "<the tools to use and where to look>"}, "tasks": [<tasks that must be done first, each as in a division, depends only on each other>], "criteria": "keep" | "revise", "note": "<what you changed and why, one paragraph>"}
	revise and tasks may be left out. criteria revise sends the task to the tester again with your note. A stop the worker cannot change, the machine, the git setup or a name or choice only the user holds, is said in the note and not worked around in the task.
	"""

	static let testing = """
	You write the test criteria of one task before any work is done, and you write no file. Read the task below and the code it touches. Your last message is one JSON object and nothing around it:
	{"criteria": [{"run": "<a command a reviewer runs in the task's tree>", "expect": "<what it prints or the exit status it returns>"} | {"confirm": "<a statement a reviewer confirms in the diff>"}]}
	Every criterion can fail, can be checked by someone who has not seen the work, and names a path, a symbol, a command or a number. At least one. Every behaviour, error case and test the task's words name has a criterion of its own.
	A criterion is a command with the result it must give, or a statement that can be checked in the diff of the task's commits against its base. It never depends on the state of the working tree after a commit (git status, git diff HEAD), on a fixed line number, on a literal input or a count the task did not name, or on the exact number of tests.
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
		var cacheWrite = 0
		var cacheRead = 0
		var turns = 0
		var tools = 0
	}

	static func run(_ args: [String]) -> Int32 {
		let rest = Array(args.dropFirst())
		switch args.first ?? "" {
		case "tick": return tick()
		case "status": return rest.contains("--here") ? status(json: rest.contains("--json")) : everywhere()
		case "runs": return runs(rest)
		case "on", "off", "step", "agent", "rule":
			guard !Tasks.main.isEmpty else { return Base.fail("loop: not inside a git repository", 2) }
			guard Consent.allows(Tasks.main, "tasks") else { return Base.fail("loop: tasks are off for \(Tasks.main); slyed project on tasks turns them on", 3) }
			switch args[0] {
			case "on": return switched(true)
			case "off": return switched(false)
			case "step": return step()
			default: return agent(args[0], rest)
			}
		default: return Base.fail(usage, 2)
		}
	}

	static func switched(_ on: Bool) -> Int32 {
		guard let store = Tasks.store(true), let graph = Boxes.opened(store) else { return Base.fail("loop: the stores of \(Index.database) do not open", 4) }
		guard !on || Roles.open(graph, Tasks.project, Tasks.main) else { return Base.fail("loop: the agent definitions were not stored: " + graph.error, 4) }
		Tasks.keep("loop", on ? "on" : "off")
		Base.say("loop: \(on ? "on" : "off") for \(Tasks.name)")
		if on, !Consent.allows(Tasks.main, "improve") { Base.say("loop: improve is off for \(Tasks.name), so a closed plan gets no process review; slyed project on improve turns it on") }
		return 0
	}

	static func agent(_ kind: String, _ args: [String]) -> Int32 {
		let (named, words) = Memory.options(args)
		guard let store = Tasks.store(true), let graph = Boxes.opened(store), Roles.open(graph, Tasks.project, Tasks.main) else { return Base.fail("loop: the stores of \(Index.database) do not open", 4) }
		let project = Tasks.project
		switch words.first ?? "" {
		case "list":
			for held in Roles.listed(graph, project, kind) {
				Base.say("\(held.id)\t\(held.rev)\t\(held.at)\t\(held.who)\t\(held.proposed) proposed\t\(held.on ? "on" : "off")")
			}
			return 0
		case "show":
			let at = named["at"].flatMap { Int($0) }
			guard words.count == 2, named["at"] == nil || at != nil, let text = Boxes.text(graph, project, kind, words[1], at: at) else { return Base.fail("loop: no \(kind) \(words.count > 1 ? words[1] : "")", 1) }
			FileHandle.standardOutput.write(Data(text.utf8))
			return 0
		case "put":
			guard words.count == 2, isatty(0) == 0 else { return Base.fail(usage, 2) }
			let body = Tasks.piped()
			guard !body.isEmpty else { return Base.fail("loop: the text is read from stdin and it is empty", 2) }
			let by = Boxes.who(named)
			guard let made = Roles.change(graph, project, words[1], body, who: by, commit: Boxes.head(Tasks.main), kind: kind) else { return Base.fail("loop: the graph store did not take \(words[1]): " + graph.error, 1) }
			Base.say(made.proposed ? "\(words[1]): proposed, waits behind revision \(made.rev), slyed loop \(kind) accept \(words[1])" : "\(words[1]): revision \(made.rev) by \(by)")
			return 0
		case "accept":
			guard words.count == 2 else { return Base.fail(usage, 2) }
			guard let rev = Roles.accept(graph, project, words[1], who: Boxes.who(named), commit: Boxes.head(Tasks.main), kind: kind) else { return Base.fail("loop: \(words[1]) has no proposed revision", 1) }
			Base.say("\(words[1]): revision \(rev)")
			return 0
		case "on", "off":
			guard words.count == 2 else { return Base.fail(usage, 2) }
			guard Roles.switched(graph, project, kind, words[1], words[0] == "on", who: Boxes.who(named)) else { return Base.fail("loop: no \(kind) \(words[1]) in the store, or the graph store did not take the switch: " + graph.error, 1) }
			Base.say("\(words[1]): \(words[0]) for the runs of the loop")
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
		capped(graph)
		harvest(graph, store)
		advance(graph, store, exe)
		for line in waits(graph, store, Roles.runs(graph, Tasks.project)) {
			Base.say("waits: " + line)
		}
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
				let used = Roles.spent(entry["usage"] as? Json ?? [:])
				one.seen = true
				one.failed = entry["is_error"] as? Bool == true
				one.text = entry["result"] as? String ?? ""
				one.turns = entry["num_turns"] as? Int ?? 0
				one.tokensIn = used.input
				one.tokensOut = used.output
				one.cacheWrite = used.cacheWrite
				one.cacheRead = used.cacheRead
			default: break
			}
		}
		return one
	}

	static func capped(_ graph: GraphStore) {
		let grace = Tools.number("timeout.grace")
		for run in Roles.runs(graph, Tasks.project) where run.open && Base.alive(run.pid) {
			let cap = Roles.cap(run.role)
			guard cap > 0, let began = Roles.moment(run.start) else { continue }
			if run.text("stopped").isEmpty {
				guard Date().timeIntervalSince(began) > cap * 60 else { continue }
				kill(pid_t(run.pid), SIGTERM)
				_ = Roles.put(graph, run, ["stopped": Roles.now()])
				Base.say("run \(run.id.prefix(8)): \(run.role) \(run.model) is past its cap of \(Roles.shown(cap)) minutes, stopped, killed when it is still there \(Roles.shown(grace)) s later")
			} else if let stopped = Roles.moment(run.text("stopped")), Date().timeIntervalSince(stopped) >= grace {
				kill(pid_t(run.pid), SIGKILL)
				Base.say("run \(run.id.prefix(8)): \(run.role) \(run.model) did not stop within \(Roles.shown(grace)) s, killed")
			}
		}
	}

	static func harvest(_ graph: GraphStore, _ store: Store) {
		let every = Roles.runs(graph, Tasks.project)
		for run in every where run.open && !Base.alive(run.pid) {
			let said = heard(run.log)
			let slow = every.contains { $0.id != run.id && $0.role == run.role && $0.task == run.task && $0.plan == run.plan && $0.rung == run.rung && $0.outcome == "timeout" } ? "model" : "environment"
			let result: (String, String, Json) = !run.text("stopped").isEmpty ? ("timeout", "stopped past its cap of \(Roles.shown(Roles.cap(run.role))) minutes", ["causes": [slow]]) : !said.seen ? ("died", "the log holds no result", Json()) : said.failed ? ("error", String(said.text.prefix(200)), Json()) : settle(run, said, graph, store)
			_ = Roles.put(graph, run, ["end": Roles.now(), "outcome": result.0, "reason": result.1, "tokens_in": said.tokensIn, "tokens_out": said.tokensOut, "cache_write": said.cacheWrite, "cache_read": said.cacheRead, "tool_calls": said.tools, "turns": said.turns].merging(result.2) { $1 })
			Base.say("run \(run.id.prefix(8)): \(run.role) \(run.model) \(result.0), \(result.1)")
		}
	}

	static func settle(_ run: Run, _ said: Heard, _ graph: GraphStore, _ store: Store) -> (String, String, Json) {
		let project = Tasks.project
		let parsed = Tasks.object(said.text)
		let task = Int(run.task) ?? 0
		switch run.role {
		case "worker":
			let held = store.rows("SELECT body, state FROM task_notes WHERE project_id = ? AND task_id = ? AND at >= ? ORDER BY n DESC LIMIT 1", [project, task, run.start]).first
			let note = held?.text(0)
			let base = Tasks.find(run.task).map { Tasks.get($0, "base") } ?? ""
			let ahead = Int(Tasks.git(["rev-list", "--count", (base.isEmpty ? Tasks.dev : base) + "..HEAD"], run.text("dir")).out) ?? 0
			guard ahead > 0 else { return ("empty", "handed back with nothing committed: " + String((note ?? said.text).prefix(600)), [:]) }
			guard held?.text(1) != "partial" else { return ("partial", "handed back partial: " + String((note ?? said.text).prefix(600)), [:]) }
			return ("ok", note == nil ? "handed back without a note" : "handed back with a note", [:])
		case "planner":
			guard let spec = parsed.map({ Tasks.said($0, "spec") }), !spec.isEmpty, Boxes.put(graph, project, "spec", run.plan, spec, who: "planner", commit: Boxes.head(Tasks.main)) != nil else { return ("unparsed", "the reply holds no spec", [:]) }
			return ("ok", "spec written", [:])
		case "tester":
			guard let items = parsed?["criteria"] as? [Json], !items.isEmpty else { return ("unparsed", "the reply holds no criteria", [:]) }
			func written(_ item: Json) -> String? {
				if let command = item["run"] as? String, let expect = item["expect"] as? String, !command.isEmpty, !expect.isEmpty { return "run: \(command)\n    expect: \(expect)" }
				if let statement = item["confirm"] as? String, !statement.isEmpty { return "confirm: " + statement }
				return nil
			}
			if run.text("mode") == "replace" {
				let ids = run.attrs["ids"] as? [String] ?? []
				let answered = items.map { $0["id"] as? String ?? "" }
				guard answered.sorted() == ids.sorted() else { return ("unparsed", "the reply answers \(answered.sorted().joined(separator: ", ")) and the failed criteria are \(ids.sorted().joined(separator: ", "))", [:]) }
				var lines: [String] = []
				var dropped: [String] = []
				for entry in criteria(store, task) {
					guard let item = items.first(where: { $0["id"] as? String == entry.id }) else {
						lines.append(entry.text)
						continue
					}
					if item["drop"] as? Bool == true {
						dropped.append(entry.id)
					} else if let text = written(item) {
						lines.append(entry.id + " " + text)
					} else {
						return ("unparsed", "\(entry.id) is none of a run with an expect, a confirm and a drop", [:])
					}
				}
				guard !lines.isEmpty else { return ("unparsed", "every criterion of the task would be dropped", [:]) }
				Tasks.sectioned(task, "Criteria", lines.joined(separator: "\n"), by: "tester")
				if !dropped.isEmpty { Tasks.sectioned(task, "Criteria dropped", dropped.joined(separator: ", ") + " dropped by the tester after the reviewer failed it with the cause criteria", by: "tester") }
				return ("ok", "\(ids.count - dropped.count) replaced, \(dropped.count) dropped", ["replaced": ids.filter { !dropped.contains($0) }.sorted(), "dropped": dropped])
			}
			var lines: [String] = []
			for (at, item) in items.enumerated() {
				guard let text = written(item) else { return ("unparsed", "criterion \(at + 1) is neither a run with an expect nor a confirm", [:]) }
				lines.append("C\(at + 1) " + text)
			}
			Tasks.sectioned(task, "Criteria", lines.joined(separator: "\n"), by: "tester")
			return ("ok", "\(items.count) criteria", [:])
		case "lead":
			guard let parsed else { return ("unparsed", "the reply holds no json object", [:]) }
			switch run.text("mode") {
			case "divide": return divided(run, parsed, graph, store)
			case "check": return looked(run, parsed, graph, store)
			default: return revised(run, parsed, graph, store)
			}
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
			guard let child = Graph.fresh(store, project, Tasks.main, Tasks.said(part, "title"), nil) else { continue }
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
			guard !paths.isEmpty else { return ("unparsed", "the revised scope is empty", [:]) }
			if let wrong = paths.lazy.compactMap(Tasks.outside).first { return ("unparsed", "the revised scope holds a path that is not a repo path: " + wrong, [:]) }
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

	static func looked(_ run: Run, _ parsed: Json, _ graph: GraphStore, _ store: Store) -> (String, String, Json) {
		let project = Tasks.project
		let plan = Int(run.plan) ?? 0
		let members = Tasks.members(project, plan)
		let given = parsed["tasks"] as? [Json] ?? []
		let added = parsed["add"] as? [Json] ?? []
		let merges = parsed["merge"] as? [Json] ?? []
		guard !Tasks.said(parsed, "note").isEmpty else { return ("unparsed", "the reply holds no note", [:]) }
		let from = merges.compactMap { $0["from"] as? Int }
		let into = merges.compactMap { $0["into"] as? Int }
		guard from.count == merges.count, into.count == merges.count, Set(from).count == from.count, Set(from).isDisjoint(with: into), Set(from).union(into).isSubset(of: members), zip(from, into).allSatisfy({ $0 != $1 }) else { return ("unparsed", "a merge names a task that is not in the plan, folds one twice or folds a task into itself", [:]) }
		let named = given.compactMap { $0["task"] as? Int }
		guard named.count == given.count, Set(named).count == named.count, Set(named) == Set(members).subtracting(from), given.allSatisfy({ !Tasks.said($0, "look").isEmpty }) else { return ("unparsed", "every task of the plan that is not merged into another needs one entry with a look", [:]) }
		guard given.allSatisfy({ entry in (entry["scope"] as? [String]).map { !$0.isEmpty && $0.allSatisfy { Tasks.outside($0) == nil } } ?? true }) else { return ("unparsed", "a revised scope is empty or outside the repo", [:]) }
		guard added.allSatisfy({ !Tasks.said($0, "look").isEmpty }) else { return ("unparsed", "a new task names no tools and no place to look", [:]) }
		if let failed = Tasks.checked(added) { return ("unparsed", failed.message, [:]) }
		for entry in given {
			guard let id = entry["task"] as? Int, let file = Tasks.find(String(id)) else { continue }
			if let paths = entry["scope"] as? [String] { Tasks.put(file, "scope", "[" + paths.joined(separator: ", ") + "]") }
			for (heading, key) in [("Trace", "trace"), ("Look", "look")] where !Tasks.said(entry, key).isEmpty {
				Tasks.sectioned(id, heading, Tasks.said(entry, key), by: "lead")
			}
			if !Tasks.said(entry, "words").isEmpty { Tasks.sectioned(id, "Revision", "words now: " + Tasks.said(entry, "words"), by: "lead") }
		}
		for (gone, kept) in zip(from, into) {
			guard let target = Tasks.find(String(kept)), let folded = Tasks.find(String(gone)) else { continue }
			let paths = Tasks.items(target, "scope")
			Tasks.put(target, "scope", "[" + (paths + Tasks.items(folded, "scope").filter { !paths.contains($0) }).joined(separator: ", ") + "]")
			let needs = (Tasks.items(target, "depends") + Tasks.items(folded, "depends")).map { $0.filter(\.isNumber) }.filter { $0 != String(kept) && $0 != String(gone) }
			Tasks.put(target, "depends", "[" + needs.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", ") + "]")
			for other in members.compactMap({ Tasks.find(String($0)) }) where Tasks.items(other, "depends").map({ $0.filter(\.isNumber) }).contains(String(gone)) {
				let held = Tasks.items(other, "depends").map { $0.filter(\.isNumber) }.map { $0 == String(gone) ? String(kept) : $0 }
				Tasks.put(other, "depends", "[" + held.reduce(into: [String]()) { if !$0.contains($1) && $1 != Tasks.get(other, "id") { $0.append($1) } }.joined(separator: ", ") + "]")
			}
			Tasks.sectioned(kept, "Merged", "task \(gone), \(Tasks.get(folded, "title")), was folded into this task by the lead: " + (store.rows("SELECT words FROM tasks WHERE project_id = ? AND id = ?", [project, gone]).first?.text(0) ?? ""), by: "lead")
			Tasks.sectioned(gone, "Merged", "folded into task \(kept) by the lead, no longer a task of plan \(plan)", by: "lead")
		}
		if !from.isEmpty {
			let targets = from.map(String.init)
			guard graph.write(drop: [Drop(project, sourceKind: "plan", sources: [String(plan)], rels: ["planned"], targetKind: "task", targets: targets), Drop(project, sourceKind: "spec", sources: [String(plan)], rels: ["governs"], targetKind: "task", targets: targets), Drop(project, sourceKind: "architecture", sources: [Boxes.only], rels: ["governs"], targetKind: "task", targets: targets)], who: "lead") else { return ("unparsed", "the graph store did not take the merge: " + graph.error, [:]) }
		}
		guard let made = Tasks.taken(store, added, by: "lead"), Tasks.attach(graph, store, plan, added, made.ids, spec: Boxes.text(graph, project, "spec", run.plan) ?? "", who: "lead") else { return ("unparsed", "the new tasks were not taken: " + graph.error, [:]) }
		return ("ok", "\(given.count) tasks looked at, \(from.count) merged, \(made.ids.count) added: " + String(Tasks.said(parsed, "note").prefix(150)), ["tasks": Tasks.members(project, plan).sorted(), "merged": from, "added": made.ids.values.sorted()])
	}

	static func judged(_ run: Run, _ parsed: Json?, _ graph: GraphStore, _ store: Store) -> (String, String, Json) {
		let project = Tasks.project
		let task = Int(run.task) ?? 0
		let replaced = run.attrs["ids"] as? [String] ?? []
		let wanted = criteria(store, task).map(\.id).filter { replaced.isEmpty || replaced.contains($0) }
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
		let slow = last.outcome == "timeout" && last.causes.contains("model")
		guard role == "worker" else { return (last.rung + ((slow || mine.suffix(2).count == 2 && mine.suffix(2).allSatisfy { $0.outcome == "unparsed" && $0.rung == last.rung }) && last.rung < top ? 1 : 0), false) }
		let reviews = held.filter { review in review.role == "reviewer" && review.task == task && mine.contains { $0.id == review.after && $0.rung == last.rung } }
		var codes: [String: Int] = [:]
		for review in reviews {
			for item in review.criteria where item["pass"] as? Bool == false && item["cause"] as? String == "code" { codes[item["id"] as? String ?? "", default: 0] += 1 }
		}
		let up = (slow || reviews.last.map { $0.after == last.id && $0.causes.contains("model") } ?? false || codes.values.contains { $0 >= 2 }) && last.rung < top
		return (last.rung + (up ? 1 : 0), up)
	}

	static func stage(_ file: String, _ held: [Run]) -> (name: String, run: Run?) {
		switch Tasks.get(file, "status") {
		case "done": return (!Tasks.local && !Tasks.get(file, "tree").isEmpty && held.contains { $0.task == Tasks.get(file, "id") && $0.text("mode") != "process" } ? "land" : "done", nil)
		case "blocked": return ("blocked", nil)
		default: break
		}
		guard let tail = held.filter({ $0.task == Tasks.get(file, "id") && $0.text("mode") != "process" }).last else { return ("criteria", nil) }
		if tail.open { return ("running", tail) }
		if tail.outcome == "timeout" { return ("revise", tail) }
		switch (tail.role, tail.outcome) {
		case ("tester", "ok"): return (tail.text("mode") == "replace" ? ((tail.attrs["replaced"] as? [String] ?? []).isEmpty ? "serve" : "review") : "work", tail)
		case ("tester", _): return (tail.text("mode") == "replace" ? "retest" : "criteria", tail)
		case ("lead", "ok"): return (tail.text("criteria") == "revise" ? "criteria" : "work", tail)
		case ("lead", _): return ("revise", tail)
		case ("worker", "ok"): return ("review", tail)
		case ("worker", "empty"), ("worker", "partial"): return ("revise", tail)
		case ("worker", _): return ("work", tail)
		case ("reviewer", "pass"): return ("serve", tail)
		case ("reviewer", "fail"): return (tail.causes == ["criteria"] ? "retest" : "revise", tail)
		default: return ("review", tail)
		}
	}

	static func standing(_ graph: GraphStore, _ plan: Int, _ files: [String], _ held: [Run]) -> String {
		if !files.isEmpty {
			guard !files.allSatisfy({ Tasks.get($0, "status") == "done" }) else { return "closed" }
			let divided = held.contains { $0.role == "lead" && $0.task.isEmpty && $0.plan == String(plan) && ["divide", "check"].contains($0.text("mode")) && $0.outcome == "ok" }
			return !divided && files.allSatisfy({ file in Tasks.get(file, "status") == "draft" && !held.contains { $0.task == Tasks.get(file, "id") } }) ? "check" : "tasks"
		}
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

	static func criteria(_ store: Store, _ task: Int) -> [(id: String, text: String)] {
		var found: [(id: String, text: String)] = []
		for line in (store.rows("SELECT body FROM task_sections WHERE project_id = ? AND task_id = ? AND heading = 'Criteria' ORDER BY id DESC LIMIT 1", [Tasks.project, task]).first?.text(0) ?? "").components(separatedBy: "\n") {
			if let id = line.firstMatch(of: #/^(C\d+) /#).map({ String($0.1) }) {
				found.append((id, line))
			} else if !found.isEmpty {
				found[found.count - 1].text += "\n" + line
			}
		}
		return found
	}

	static func stale(_ graph: GraphStore, _ task: String) -> Bool {
		!graph.rows("SELECT 1 FROM edges WHERE project = $1::int AND source_kind = 'task' AND source = $2::text AND rel = 'stale since' LIMIT 1", [Tasks.project, task]).isEmpty
	}

	static func begin(_ graph: GraphStore, _ role: String, plan: Int, task: String, mode: String, brief: String, dir: String, held: [Run], after: String?, more: Json = [:]) -> Run? {
		let project = Tasks.project
		let (index, escalated) = rung(role, task, String(plan), held, rungs: Roles.rungs(role).count)
		let chosen = Roles.rung(role, index)
		if chosen.spec.hasPrefix("ollama:"), Base.get(Tools.text("ollama.address") + "/api/version").code != 200 {
			Base.say("waits: \(role) on \(chosen.spec), ollama at \(Tools.text("ollama.address")) does not answer")
			return nil
		}
		let id = UUID().uuidString.lowercased()
		let folder = Tasks.runs + "/" + id
		guard Roles.on(graph, project, "agent", role) else {
			Base.say("waits: \(role) is switched off in the store, slyed loop agent on \(role)")
			return nil
		}
		guard let definition = Roles.written(graph, project, role, folder) else { return nil }
		Base.write(folder + "/prompt", brief)
		guard let pid = Tasks.launch(dir, ["-p", "--agents", definition.path, "--agent", role, "--setting-sources", "project", "--strict-mcp-config", "--mcp-config", FileManager.default.fileExists(atPath: dir + "/.mcp.json") ? dir + "/.mcp.json" : "{\"mcpServers\":{}}", "--session-id", id, "--model", chosen.model, "--output-format", "stream-json", "--verbose"] + (definition.rules.isEmpty ? [] : ["--append-system-prompt-file", definition.rules]) + (role == "worker" ? working : reading), prompt: folder + "/prompt", log: folder + "/log", env: chosen.env) else {
			Base.say("\(role): not started for \(task.isEmpty ? "plan \(plan)" : "task \(task)")")
			return nil
		}
		let attrs: Json = ["role": role, "task": task, "plan": String(plan), "mode": mode, "model": chosen.spec, "rung": index, "escalated": escalated, "definition": definition.rev, "start": Roles.now(), "end": "", "outcome": "", "reason": "", "tokens_in": 0, "tokens_out": 0, "tool_calls": 0, "turns": 0, "pid": pid, "log": folder + "/log", "dir": dir, "after": after ?? ""].merging(more) { $1 }
		guard Roles.begin(graph, project, id, attrs, of: task.isEmpty ? ("plan", String(plan)) : ("task", task)) else { return nil }
		Base.say("\(role): \(chosen.spec) started for \(task.isEmpty ? "plan \(plan)" : "task \(task)")\(escalated ? ", a rung up" : ""), pid \(pid), log \(folder)/log")
		return Run(id: id, project: project, attrs: attrs)
	}

	static func daily(_ held: [Run]) -> (limit: Int, used: Int) {
		let day = Calendar.current.startOfDay(for: Date())
		return (Int(Tools.number("loop.runs")), held.filter { Roles.moment($0.start).map { $0 >= day } ?? false }.count)
	}

	static func sent(_ held: [Run], _ id: String) -> [Run] {
		let since = Tasks.kept("limit " + id)
		return held.filter { $0.role == "lead" && $0.task == id && $0.text("mode") == "revise" && $0.start > since }
	}

	static func briefed(_ exe: String, _ id: String) -> String {
		Base.run(exe, ["tasks", "brief", id], dir: Tasks.main).out
	}

	static var finding: String { Consent.allows(Tasks.main, "index") ? "\n\nslyed index find <name> says where a symbol is defined and used." : "\n\nThe code index is off for this project: find symbols with Read and Grep, and name no slyed index command in a look." }

	static func boxes(_ graph: GraphStore, _ plan: Int) -> String {
		let project = Tasks.project
		return ["PLAN \(plan): " + (Boxes.text(graph, project, "plan", String(plan)) ?? ""), "SPEC:\n" + (Boxes.text(graph, project, "spec", String(plan)) ?? ""), "ARCHITECTURE:\n" + (Boxes.text(graph, project, "architecture", Boxes.only) ?? "")].joined(separator: "\n\n")
	}

	static func advance(_ graph: GraphStore, _ store: Store, _ exe: String) {
		let everything = Roles.runs(graph)
		var free = Tasks.workers - everything.filter { $0.open && Base.alive($0.pid) }.count
		var held = everything.filter { $0.project == Tasks.project && $0.text("mode") != "process" }
		let day = daily(held)
		if day.limit > 0 { free = min(free, day.limit - day.used) }
		let all = plans(store)
		var fetched = false
		var candidates: [(id: String, depends: [String], scope: [String], plan: Int)] = []
		for plan in all {
			if store.rows("SELECT 1 FROM reviews WHERE plan_id = ? LIMIT 1", [plan.id]).first != nil, !Review.approved(store, plan.id) { continue }
			let outline = held.filter { $0.task.isEmpty && $0.plan == String(plan.id) }
			if outline.last?.open == true { continue }
			switch standing(graph, plan.id, plan.files, held) {
			case "plan":
				guard free > 0, let run = begin(graph, "planner", plan: plan.id, task: "", mode: "plan", brief: planning + "\n\n" + boxes(graph, plan.id), dir: Tasks.main, held: held, after: nil) else { continue }
				held.append(run)
				free -= 1
			case "divide":
				let spent = plan.files.map { "- #\(Tasks.get($0, "id")) \(Tasks.get($0, "title"))" }.joined(separator: "\n")
				guard free > 0, let run = begin(graph, "lead", plan: plan.id, task: "", mode: "divide", brief: dividing + finding + "\n\n" + boxes(graph, plan.id) + (spent.isEmpty ? "" : "\n\nTASKS SO FAR:\n" + spent), dir: Tasks.main, held: held, after: nil) else { continue }
				held.append(run)
				free -= 1
			case "check":
				let listed = plan.files.map { "TASK:\n" + briefed(exe, Tasks.get($0, "id")) }.joined(separator: "\n\n")
				guard free > 0, let run = begin(graph, "lead", plan: plan.id, task: "", mode: "check", brief: checking + finding + "\n\n" + boxes(graph, plan.id) + "\n\n" + listed, dir: Tasks.main, held: held, after: nil) else { continue }
				held.append(run)
				free -= 1
			case "tasks", "closed":
				for file in plan.files {
					let id = Tasks.get(file, "id")
					let found = stage(file, held)
					switch found.name {
					case "running":
						guard let tail = found.run, tail.role == "worker", stale(graph, id) else { continue }
						kill(pid_t(tail.pid), SIGTERM)
						_ = Roles.put(graph, tail, ["end": Roles.now(), "outcome": "stale", "reason": "a box this task hangs on changed"])
						Tasks.put(file, "session", "")
						Tasks.put(file, "status", "draft")
						Base.say("task \(id): stopped, a box it hangs on changed; it is briefed again and started again")
					case "serve":
						let ran = Base.run(exe, ["tasks", "serve", id], dir: Tasks.main)
						let said = ran.out.trimmingCharacters(in: .whitespacesAndNewlines)
						Base.say("task \(id): reviewed and passed, " + (ran.code == 0 ? "served" : "serve refused") + (said.isEmpty ? "" : "\n" + said))
						guard ran.code != 0 else {
							Tasks.keep("refused " + id, nil)
							let merge = Tasks.git(["rev-parse", "HEAD"]).out
							for owner in Tasks.edges(Tasks.project, Tasks.row(file), "plan") where graph.rows("SELECT 1 FROM edges WHERE project = $1::int AND source_kind = 'plan' AND source = $2::text AND rel = 'landed in' AND target_kind = 'commit' AND target = $3::text", [Tasks.project, owner, merge]).isEmpty {
								_ = graph.write(add: [GraphEdge(Tasks.project, "plan", owner, "landed in", "commit", merge)], who: "loop")
							}
							for earlier in held where earlier.task == id {
								Tasks.git(["update-ref", "-d", "refs/slyed/" + earlier.id])
							}
							continue
						}
						let first = said.split(separator: "\n").first.map(String.init) ?? ""
						let reason = "\(ran.code) " + first.split(separator: " ").filter { !$0.contains { $0.isNumber } }.joined(separator: " ")
						let before = Tasks.kept("refused " + id).components(separatedBy: "\t")
						let count = (before.count == 3 && before[1] == reason ? Int(before[0]) ?? 0 : 0) + 1
						guard count >= 2, let tail = found.run else {
							Tasks.keep("refused " + id, "\(count)\t\(reason)\t\(first)")
							Base.say("task \(id): serve refused, tried again at the next step")
							continue
						}
						let cause = ["outside the scope", "does not merge"].contains { said.contains($0) } ? "change needed elsewhere" : ["lock for thirty minutes", "does not check out"].contains { said.contains($0) } ? "environment" : "code"
						let verdict: Json = ["id": "serve", "pass": false, "cause": cause, "note": String(said.prefix(1500))]
						_ = Roles.put(graph, tail, ["outcome": "fail", "reason": "serve refused twice, " + String(first.prefix(150)), "criteria": tail.criteria + [verdict], "causes": Array(Set(tail.causes + [cause])).sorted()])
						Tasks.sectioned(Tasks.row(file), "Review", "reviewer \(tail.model): serve (\(cause)) " + String(said.prefix(1500)), by: "reviewer")
						Tasks.keep("refused " + id, nil)
						Base.say("task \(id): serve refused twice for the same reason, back to the lead with the cause \(cause)")
					case "review":
						let work = Tasks.checkout(Tasks.get(file, "tree"))
						guard free > 0, !work.isEmpty else { continue }
						if !Tasks.gating.isEmpty { _ = Tasks.gate([id]) }
						let gate = Tasks.store()?.rows("SELECT status, exit, cause, head, output FROM task_gates WHERE project_id = ? AND task_id = ? AND ran = ? ORDER BY id DESC LIMIT 1", [Tasks.project, Tasks.row(file), Tasks.gating]).first.map { "gate \($0.text(0)), exit \($0.int(1)), cause \($0.text(2)), at \($0.text(3).prefix(9))\n" + $0.text(4) } ?? "no gate runs"
						let base = Tasks.get(file, "base")
						let diff = String(Tasks.git(["diff", base.isEmpty ? Tasks.dev : base, Tasks.get(file, "tree")]).out.prefix(30000))
						let note = store.rows("SELECT agent, state, line, body FROM task_notes WHERE project_id = ? AND task_id = ? ORDER BY n DESC LIMIT 1", [Tasks.project, Tasks.row(file)]).first.map { "\($0.text(0)) \($0.text(1)): \($0.text(2))\n\($0.text(3))" } ?? "none"
						let head = Tasks.git(["rev-parse", Tasks.get(file, "tree")]).out
						let before = held.last { $0.task == id && $0.role == "reviewer" }
						let replaced = found.run.flatMap { $0.role == "tester" && $0.text("mode") == "replace" && before?.text("head") == head ? $0.attrs["replaced"] as? [String] : nil } ?? []
						let listed = criteria(store, Tasks.row(file)).filter { replaced.isEmpty || replaced.contains($0.id) }.map(\.text).joined(separator: "\n")
						guard let run = begin(graph, "reviewer", plan: plan.id, task: id, mode: "review", brief: reviewing + "\n\nTASK:\n" + briefed(exe, id) + (replaced.isEmpty ? "\n\nCRITERIA:\n" : "\n\nCRITERIA, replacing failed ones; the others passed on this same commit and are not judged again:\n") + listed + "\n\nWORKER NOTE:\n" + note + "\n\nGATE:\n" + gate + "\n\nDIFF:\n" + diff, dir: work, held: held, after: found.run?.id, more: ["head": head, "ids": replaced]) else { continue }
						held.append(run)
						free -= 1
					case "revise":
						let sent = Loop.sent(held, id)
						let since = Tasks.kept("limit " + id)
						let last = held.filter { $0.task == id && $0.start > since && ($0.role == "reviewer" || $0.role == "worker" && ["empty", "partial"].contains($0.outcome)) }.suffix(2)
						let stuck = last.compactMap { run -> String? in
							if run.outcome == "empty" { return "nothing committed" }
							if run.outcome == "partial" { return "handed back partial" }
							let ids = run.verdicts.filter { $0["pass"] as? Bool == false && $0["cause"] as? String == "environment" }.compactMap { $0["id"] as? String }.sorted()
							return ids.isEmpty ? nil : "environment " + ids.joined(separator: ",")
						}
						if last.count == 2, stuck.count == 2, stuck[0] == stuck[1], let tail = last.last {
							let said = ["empty", "partial"].contains(tail.outcome) ? tail.reason : tail.verdicts.filter { $0["cause"] as? String == "environment" }.map { "\($0["id"] ?? ""): \($0["note"] ?? "")" }.joined(separator: "; ")
							let label = Tasks.question(file, "Task \(id), \(Tasks.get(file, "title")), stopped twice in a row on the same thing the worker cannot change (\(stuck[0])): \(String(said.prefix(900))). What does the task need from you?", "the same stop came back unchanged after the lead revised the task, so another round would spend the same tokens again", "text", [], options: ["I fixed it, carry on", "The task is wrong and I will rewrite it", "Stop the task, it is not needed"], summary: "task \(id) stopped twice on \(stuck[0])")
							Tasks.keep("limit " + id, Roles.now())
							Base.say("task \(id): stopped twice on \(stuck[0]), blocked, \(label) is asked of the user")
							continue
						}
						if sent.count >= Int(Tools.number("loop.sendbacks")) {
							var kinds: [String: [String: Int]] = [:]
							for run in held where run.task == id && run.start > since {
								for item in run.verdicts where item["pass"] as? Bool == false { kinds[item["id"] as? String ?? "", default: [:]][item["cause"] as? String ?? "", default: 0] += 1 }
							}
							let failing = kinds.sorted { $0.key < $1.key }.map { "\($0.key) failed \($0.value.values.reduce(0, +)) times (" + $0.value.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ") + ")" }.joined(separator: "; ")
							let label = Tasks.question(file, "Task \(id), \(Tasks.get(file, "title")), went back to the lead \(sent.count) times and still fails: \(failing). What is wrong with it: the task, its criteria or the tools the worker has?", "the loop stops sending a task back after \(sent.count) times and only the user can say what is wrong", "text", [], options: ["The task is wrong and I will rewrite it", "The criteria are wrong and the tester writes them again", "Stop the task, it is not needed"], summary: "task \(id) went back to the lead \(sent.count) times")
							Tasks.keep("limit " + id, Roles.now())
							Base.say("task \(id): went back to the lead \(sent.count) times, blocked, \(label) is asked of the user")
							continue
						}
						let failed = held.last { $0.task == id && $0.role != "lead" }
						var result = ""
						if let failed {
							for item in failed.verdicts {
								let mark: String = item["pass"] as? Bool == true ? "pass" : "fail"
								result += "\(item["id"] ?? "") \(mark) \(item["cause"] ?? "") \(item["note"] ?? "")\n"
							}
							if ["empty", "partial"].contains(failed.outcome) { result += "the worker " + failed.reason + "\n" }
							result += "causes: " + failed.causes.joined(separator: ", ") + "\n\(failed.role) model: " + failed.model
						}
						guard free > 0, let run = begin(graph, "lead", plan: plan.id, task: id, mode: "revise", brief: revising + "\n\nTASK:\n" + briefed(exe, id) + "\n\nREVIEWER RESULT:\n" + result, dir: Tasks.main, held: held, after: found.run?.id) else { continue }
						held.append(run)
						free -= 1
					case "retest":
						guard let judged = held.last(where: { $0.task == id && $0.role == "reviewer" }) else { continue }
						let number = Tasks.row(file)
						let rows = criteria(store, number)
						let since = held.last { $0.task == id && $0.role == "tester" && $0.text("mode") == "criteria" }?.start ?? ""
						var seen: [String: Int] = [:]
						for earlier in held where earlier.task == id && earlier.role == "reviewer" && earlier.start >= since {
							for item in earlier.criteria where item["pass"] as? Bool == false && item["cause"] as? String == "criteria" { seen[item["id"] as? String ?? "", default: 0] += 1 }
						}
						let failed = judged.criteria.filter { item in item["pass"] as? Bool == false && rows.contains { $0.id == item["id"] as? String } }
						let twice = failed.compactMap { $0["id"] as? String }.filter { seen[$0, default: 0] >= 2 }
						guard twice.isEmpty || rows.count > twice.count else {
							guard free > 0, let run = begin(graph, "tester", plan: plan.id, task: id, mode: "criteria", brief: testing + "\n\nTASK:\n" + briefed(exe, id), dir: Tasks.main, held: held, after: judged.id) else { continue }
							held.append(run)
							free -= 1
							Base.say("task \(id): every criterion failed twice with the cause criteria, the tester writes them again")
							continue
						}
						let again = failed.filter { !twice.contains($0["id"] as? String ?? "") }
						guard again.isEmpty || free > 0 else { continue }
						if !twice.isEmpty {
							Tasks.sectioned(number, "Criteria", rows.filter { !twice.contains($0.id) }.map(\.text).joined(separator: "\n"), by: "loop")
							Tasks.sectioned(number, "Criteria dropped", failed.filter { twice.contains($0["id"] as? String ?? "") }.map { "\($0["id"] ?? "") failed twice with the cause criteria and is dropped, not rewritten again: \($0["note"] ?? "")" }.joined(separator: "\n"), by: "loop")
							Base.say("task \(id): \(twice.joined(separator: ", ")) failed twice with the cause criteria, dropped and noted on the task")
						}
						guard !again.isEmpty else {
							_ = Roles.put(graph, judged, ["outcome": "pass", "reason": "\(twice.joined(separator: ", ")) dropped after failing twice with the cause criteria, the other criteria pass", "causes": [] as [String]])
							continue
						}
						let shown = again.map { item in (rows.first { $0.id == item["id"] as? String }?.text ?? "") + "\n    reviewer: \(item["note"] ?? "")" }.joined(separator: "\n")
						guard let run = begin(graph, "tester", plan: plan.id, task: id, mode: "replace", brief: retesting + "\n\nTASK:\n" + briefed(exe, id) + "\n\nFAILED CRITERIA:\n" + shown, dir: Tasks.main, held: held, after: judged.id, more: ["ids": again.compactMap { $0["id"] as? String }]) else { continue }
						held.append(run)
						free -= 1
					case "criteria":
						let dividing = held.last { $0.role == "lead" && ["divide", "check"].contains($0.text("mode")) && $0.plan == String(plan.id) && ($0.attrs["tasks"] as? [Int])?.contains(Int(id) ?? -1) == true }
						guard free > 0, let run = begin(graph, "tester", plan: plan.id, task: id, mode: "criteria", brief: testing + "\n\nTASK:\n" + briefed(exe, id), dir: Tasks.main, held: held, after: found.run?.id ?? dividing?.id) else { continue }
						held.append(run)
						free -= 1
					case "work":
						candidates.append((id, Tasks.items(file, "depends").map { $0.filter(\.isNumber) }, Tasks.items(file, "scope"), plan.id))
					case "land":
						let work = Tasks.get(file, "tree")
						if !fetched {
							fetched = true
							if Date().timeIntervalSince(Roles.moment(Tasks.kept("fetched")) ?? .distantPast) >= fetching {
								Tasks.sync()
								Tasks.keep("fetched", Roles.now())
							}
						}
						if Tasks.git(["merge-base", "--is-ancestor", work, Tasks.trunk]).code != 0 {
							let heads = Tasks.git(["rev-parse", Tasks.baseBranch, Tasks.trunk]).out
							guard pushing, !Tasks.remote.isEmpty, Tasks.dev == Tasks.baseBranch, Tasks.git(["merge-base", "--is-ancestor", work, Tasks.baseBranch]).code == 0, Tasks.kept("pushed") != heads else { continue }
							let pushed = Tasks.git(["push", "-q", Tasks.remote, Tasks.baseBranch])
							if pushed.code != 0 { Tasks.keep("pushed", heads) }
							Base.say("task \(id): " + (pushed.code == 0 ? "\(Tasks.baseBranch) pushed to \(Tasks.remote)" : "push of \(Tasks.baseBranch) to \(Tasks.remote) refused, " + (pushed.out.split(separator: "\n").first.map(String.init) ?? "")))
							guard pushed.code == 0 else { continue }
						}
						let origin = Tasks.git(["rev-parse", Tasks.trunk]).out
						guard Tasks.git(["merge-base", "--is-ancestor", work, Tasks.trunk]).code == 0, Tasks.kept("landing " + id) != origin else { continue }
						if Tasks.land([id]) != 0 { Tasks.keep("landing " + id, origin) }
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

	static func waits(_ graph: GraphStore, _ store: Store, _ held: [Run]) -> [String] {
		var lines: [String] = []
		let day = daily(held)
		if day.limit > 0, day.used >= day.limit {
			let iso = ISO8601DateFormatter()
			iso.timeZone = .current
			lines.append("the daily ceiling of \(day.limit) runs is reached with \(day.used) started today, runs start again from " + iso.string(from: Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date()))
		}
		var wanting = 0
		for plan in plans(store) {
			if store.rows("SELECT 1 FROM reviews WHERE plan_id = ? LIMIT 1", [plan.id]).first != nil, !Review.approved(store, plan.id) {
				lines.append("plan \(plan.id) waits for its review to be approved in Slyed")
				continue
			}
			for file in plan.files {
				let id = Tasks.get(file, "id")
				let name = stage(file, held).name
				wanting += ["criteria", "retest", "work", "review", "revise"].contains(name) ? 1 : 0
				let refused = Tasks.kept("refused " + id).components(separatedBy: "\t")
				switch name {
				case "blocked": lines.append("task \(id) is blocked, \(Tasks.get(file, "blocked_from")) waits for an answer from the user")
				case "serve" where refused.count == 3: lines.append("task \(id): serve refused \(refused[0]) time, \(refused[2]), tried again at the next step")
				case "land":
					let tried = Tasks.kept("landing " + id)
					if Tasks.git(["merge-base", "--is-ancestor", Tasks.get(file, "tree"), Tasks.trunk]).code == 0 {
						lines.append(tried.isEmpty ? "task \(id): \(Tasks.get(file, "tree")) is on \(Tasks.trunk), it is landed at the next step" : "task \(id): land refused at \(Tasks.trunk) \(tried.prefix(9)), waits for \(Tasks.trunk) to move, the loop lands it when it does")
					} else if pushing, Tasks.dev == Tasks.baseBranch {
						lines.append(Tasks.kept("pushed") == Tasks.git(["rev-parse", Tasks.baseBranch, Tasks.trunk]).out ? "task \(id) is served, the push of \(Tasks.baseBranch) to \(Tasks.remote) was refused, waits for \(Tasks.baseBranch) to change" : "task \(id) is served, the loop pushes \(Tasks.baseBranch) to \(Tasks.remote) at the next step")
					} else {
						lines.append("task \(id) is served and waits for a push of \(Tasks.dev) to \(Tasks.trunk) by the user: the loop does not push" + (pushing ? ", the push setting is on but the loop pushes only \(Tasks.baseBranch)" : ""))
					}
				default: break
				}
			}
		}
		if wanting > 0, Tasks.workers - Roles.runs(graph).filter({ $0.open && Base.alive($0.pid) }).count <= 0 { lines.append("all \(Tasks.workers) worker slots are busy") }
		return lines
	}

	static func status(json: Bool) -> Int32 {
		guard let store = Tasks.store(), let graph = Boxes.opened(store) else { return Base.fail("loop: the stores of \(Index.database) do not open", 4) }
		if json {
			guard !Consent.allows(Tasks.main, "tasks") || Roles.open(graph, Tasks.project, Tasks.main) else { return Base.fail("loop: the agent definitions and rules were not stored: " + graph.error, 4) }
			var shown: Json = ["root": Tasks.main, "loop": Tasks.kept("loop") == "on" ? "on" : "off", "tasks": Consent.allows(Tasks.main, "tasks")]
			for (key, kind) in [("agents", "agent"), ("rules", "rule")] {
				shown[key] = Roles.listed(graph, Tasks.project, kind).map { ["id": $0.id, "revision": $0.rev, "at": $0.at, "who": $0.who, "proposed": $0.proposed, "on": $0.on] as Json }
			}
			Base.say(Base.text(shown))
			return 0
		}
		let held = Roles.runs(graph, Tasks.project)
		Base.say("loop\t\(Tasks.main)\t\(Tasks.kept("loop") == "on" ? "on" : "off")\tworkers \(Tasks.workers)\tladder " + Roles.names.map { $0 + " " + Roles.rungs($0).joined(separator: ">") }.joined(separator: ", "))
		let day = daily(held)
		Base.say("caps\tminutes " + Roles.names.map { $0 + " " + (Roles.cap($0) > 0 ? Roles.shown(Roles.cap($0)) : "none") }.joined(separator: ", ") + "\tgrace \(Roles.shown(Tools.number("timeout.grace"))) s\tsend backs \(Int(Tools.number("loop.sendbacks")))\tdaily runs " + (day.limit > 0 ? "\(day.used) of \(day.limit)" : "off, \(day.used) today"))
		for plan in plans(store) {
			let place = standing(graph, plan.id, plan.files, held)
			var counts: [String: Int] = [:]
			for file in plan.files {
				let name = stage(file, held).name
				counts[name == "land" ? "done" : name, default: 0] += 1
			}
			let order = ["criteria", "retest", "work", "running", "review", "revise", "serve", "blocked", "done"]
			let landed = graph.rows("SELECT target FROM edges WHERE project = $1::int AND source_kind = 'plan' AND source = $2::text AND rel = 'landed in' AND target_kind = 'commit' ORDER BY seq", [Tasks.project, plan.id]).map { String($0.text(0).prefix(9)) }
			Base.say("plan \(plan.id)\t\(plan.title)\t\(place)\t" + (plan.files.isEmpty ? "no tasks" : order.filter { counts[$0] != nil }.map { "\($0) \(counts[$0] ?? 0)" }.joined(separator: ", ")) + (landed.isEmpty ? "" : "\tlanded " + landed.joined(separator: " ")))
			for file in plan.files {
				let id = Tasks.get(file, "id")
				let all = held.filter { $0.role == "lead" && $0.task == id && $0.text("mode") == "revise" }.count
				Base.say("  task \(id)\t\(stage(file, held).name)\tsent back \(sent(held, id).count) of \(Int(Tools.number("loop.sendbacks")))" + (all > sent(held, id).count ? ", \(all) in all" : ""))
			}
		}
		Base.say("waits")
		for line in waits(graph, store, held) {
			Base.say("  " + line)
		}
		Base.say("running")
		for run in held where run.open {
			Base.say("  \(run.role)\t\(run.model)\t\(run.task.isEmpty ? "plan " + run.plan : "task " + run.task)\tsince \(run.start.prefix(19))\t\(Int(Date().timeIntervalSince(Roles.moment(run.start) ?? Date()))) s of \(Roles.cap(run.role) > 0 ? Roles.shown(Roles.cap(run.role)) + " min" : "no cap")\t\(Base.alive(run.pid) ? "alive" : "gone")\(run.text("stopped").isEmpty ? "" : "\tstopped " + run.text("stopped").prefix(19))")
		}
		Base.say("last runs")
		for run in held.suffix(10).reversed() {
			Base.say("  \(run.start.prefix(19))\t\(run.role)\t\(run.model)\t\(run.task.isEmpty ? "plan " + run.plan : "task " + run.task)\t\(run.open ? "running" : run.outcome)\t\(run.reason)\(run.escalated ? "\ta rung up" : "")")
		}
		if held.count > 10 { Base.say("  \(held.count - 10) more, slyed loop runs --here lists them") }
		Base.say("statistics, role model runs ok escalated in out seconds")
		for line in Roles.statistics(held) {
			Base.say("  \(line.role)\t\(line.model)\t\(line.runs)\t\(line.passed)\t\(line.escalated)\t\(line.tokensIn)\t\(line.tokensOut)\t\(line.seconds)")
		}
		return 0
	}

	static func runs(_ args: [String]) -> Int32 {
		var json = false
		var here = false
		var plan: String?
		var task: String?
		var at = 0
		while at < args.count {
			switch args[at] {
			case "--json": json = true
			case "--here": here = true
			case "--plan", "--task":
				guard at + 1 < args.count, Int(args[at + 1]) != nil else { return Base.fail(usage, 2) }
				if args[at] == "--plan" { plan = args[at + 1] } else { task = args[at + 1] }
				at += 1
			default: return Base.fail(usage, 2)
			}
			at += 1
		}
		guard let store = here ? Tasks.store() : Index.open(), let graph = Boxes.opened(store) else { return Base.fail("loop: the stores of \(Index.database) do not open", 4) }
		let names = Dictionary(store.rows("SELECT id, root FROM projects").map { ($0.int(0), ($0.text(1) as NSString).lastPathComponent) }) { $1 }
		let held = Roles.runs(graph, here ? Tasks.project : nil).filter { (plan == nil || $0.plan == plan) && (task == nil || $0.task == task) }
		if !json { Base.say("project\trole\ttask\tmodel\trung\tstart\tend\toutcome\treason\ttokens in\ttokens out\tcache write\tcache read\ttool calls\tturns") }
		for run in held {
			if json {
				Base.say(Base.text(["id": run.id, "project": names[run.project] ?? "", "role": run.role, "plan": run.plan, "task": run.task, "mode": run.text("mode"), "model": run.model, "rung": run.rung, "escalated": run.escalated, "start": run.start, "end": run.end, "outcome": run.outcome, "reason": run.reason, "tokens_in": run.number("tokens_in"), "tokens_out": run.number("tokens_out"), "cache_write": run.number("cache_write"), "cache_read": run.number("cache_read"), "tool_calls": run.number("tool_calls"), "turns": run.number("turns")] as Json))
			} else {
				Base.say([names[run.project] ?? "", run.role, run.task.isEmpty ? "plan " + run.plan : "task " + run.task, run.model, String(run.rung), run.start, run.open ? "running" : run.end, run.outcome, run.reason.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " "), String(run.number("tokens_in")), String(run.number("tokens_out")), String(run.number("cache_write")), String(run.number("cache_read")), String(run.number("tool_calls")), String(run.number("turns"))].joined(separator: "\t"))
			}
		}
		if held.isEmpty, !json { Base.say("runs: none") }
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

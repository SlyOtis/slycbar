import Foundation
import Kit
import Store

enum ProcessReview {
	static let usage = "usage: slybar review process task|plan <id> [--json]|--list [task|plan <id>] [--json]|--accept <proposal>|--reject <proposal>"
	static let limit = 400
	static let incidents = 12
	static let checks = try! NSRegularExpression(pattern: "\\b(just (test|build|lint|check)|swift (test|build)|go (test|build|vet)|pnpm (test|build|lint|check|typecheck)|cargo (test|build|check)|make (test|build)|slybar tasks gate|vue-tsc|tsc|eslint)\\b")
	static let corrections = try! NSRegularExpression(pattern: "^\\W*(no|nope|stop|wrong|why did you|that is not|that's not|not what|i said|i told you|don't|do not|never|you (did not|didn't|forgot|missed|should|were))\\b", options: .caseInsensitive)
	static let classes: [(name: String, pattern: NSRegularExpression)] = [
		("missing tool", "No such tool|tool .* (is not|isn't) available|not an available tool"),
		("unknown command", "command not found|unknown (sub)?command|unrecognized (command|option)|no such subcommand|usage: "),
		("missing file", "does not exist|no such file|ENOENT|cannot find (the )?(file|path)|not found"),
		("timeout", "timed out|timeout|deadline exceeded"),
		("build error", "error:|compilation (failed|error)|cannot find .* in scope|SyntaxError|undefined:|Build failed"),
		("test failure", "FAIL|failed|assertion|Issue recorded"),
	].map { ($0.0, try! NSRegularExpression(pattern: $0.1, options: .caseInsensitive)) }

	static let judging = """
	You review the process of one closed task or plan of a software project as a reviewer who was not there. You are given the TRAIL, numbered lines each starting with the run it belongs to in brackets, then the DEFINITIONS of the agents of the project and the BRIEF of the work. Find where the AI went wrong, which tool, file or fact was missing, and which passage of which agent definition or brief was too weak or absent. You use no tool and never talk to the user. Your last message is one JSON object and nothing around it:
	{"wrong": [{"run": "<run label>", "line": <trail line number>, "what": "<what went wrong and why, one sentence>"}], "missing": [{"run": "<run label>", "line": <trail line number>, "kind": "tool" | "file" | "fact", "name": "<the tool, file or fact that was missing>", "words": "<three to six words to search existing skills or tools for this job, or empty>", "q": "<only for a fact: the question the next session would ask>", "a": "<only for a fact: the answer the trail shows>"}], "weak": [{"run": "<run label>", "line": <trail line number>, "target": "definition" | "brief", "role": "<the agent role, for a definition>", "was": "<the exact passage of the definition or brief that was too weak, or empty when it says nothing of it>", "add": "<the passage that replaces it, or the line added when was is empty>"}]}
	Every entry names a run label and the number of a TRAIL line of that run that shows it; an entry that cites anything else is dropped. A missing or a weak entry rests on a run that failed, whose run line ends in anything but ok or pass, and cites a line of that run; one that cites a line of a run that did not fail, or of a session, is dropped. Each run line gives the run start and end; an entry about the order of runs that those times contradict is not given. A fact is stated in the trail, never guessed. A list stays empty when the trail shows nothing for it.
	"""

	struct Trail {
		var lines: [(run: String, text: String)] = []
		var labels: Set<String> { Set(lines.map(\.run)) }

		mutating func add(_ run: String, _ text: String) {
			guard lines.count < ProcessReview.limit else { return }
			lines.append((run, String(text.replacingOccurrences(of: "\n", with: " ").prefix(260))))
		}

		var text: String {
			lines.enumerated().map { "\($0.offset + 1)\t[\($0.element.run)] \($0.element.text)" }.joined(separator: "\n")
		}
	}

	struct Folded {
		var verdict = ""
		var calls = 0
		var failed = 0
		var nothing = 0
		var refused = 0
		var edits = 0
		var repairs = 0
		var classes: [String: Int] = [:]
	}

	struct Gathered {
		var trail = Trail()
		var parsed: [Improve.Parsed] = []
		var roles = Set<String>()
		var failed: [String: String] = [:]
		var runs = 0
		var sessions = 0
		var calls = 0
	}

	static func run(_ args: [String]) -> Int32 {
		let json = args.contains("--json")
		let words = args.filter { $0 != "--json" }
		guard !Tasks.main.isEmpty else { return Base.fail("review: not inside a git repository", 2) }
		guard let store = Tasks.store(), let graph = Boxes.opened(store) else { return Base.fail("review: no project for \(Tasks.main) in \(Index.database), or its graph store does not open", 1) }
		switch words.first ?? "" {
		case "--list":
			guard words.count == 1 || words.count == 3 && ["task", "plan"].contains(words[1]) && Int(words[2]) != nil else { return Base.fail(usage, 2) }
			return list(store, graph, json, subject: words.count == 3 ? words[1] + " " + words[2] : nil)
		case "--accept", "--reject":
			guard words.count == 2 else { return Base.fail(usage, 2) }
			return settle(graph, words[1], accept: words[0] == "--accept")
		case "task", "plan":
			guard words.count == 2, let id = Int(words[1]) else { return Base.fail(usage, 2) }
			guard Consent.allows(Tasks.main, "improve") else { return Base.fail("review: the improve pass is off for \(Tasks.main); slybar project on improve turns it on", 3) }
			return review(store, graph, words[0], id, json)
		default: return Base.fail(usage, 2)
		}
	}

	static func closed(_ file: String, landing: Bool = false) {
		guard Consent.allows(Tasks.main, "improve") else { return }
		let asked = Tasks.facts(of: Tasks.main)["improve"] as? Bool == true
		let id = Tasks.get(file, "id")
		if asked, !landing { Improve.start(Tasks.main, ["review", "process", "task", id], "process.task." + id) }
		let held = Index.graph().map { Roles.runs($0, Tasks.project) } ?? []
		for plan in Tasks.edges(Tasks.project, Tasks.row(file), "plan").compactMap({ Int($0) }) where (asked || Tasks.kept("loop") == "on") && Tasks.members(Tasks.project, plan).allSatisfy({ Tasks.find(String($0)).map { Tasks.get($0, "status") == "done" && Loop.stage($0, held).name == "done" } ?? true }) {
			Improve.start(Tasks.main, ["review", "process", "plan", String(plan)], "process.plan." + String(plan))
		}
	}

	static func classify(_ call: Improve.Call) -> String {
		if !call.refused.isEmpty { return "refused" }
		if call.empty { return "found nothing" }
		return classes.first { $0.pattern.firstMatch(in: call.error, range: NSRange(call.error.startIndex..., in: call.error)) != nil }?.name ?? "other"
	}

	static func bad(_ call: Improve.Call) -> Bool {
		call.failed || call.empty || !call.refused.isEmpty
	}

	static func fold(_ trail: inout Trail, _ label: String, _ parsed: Improve.Parsed, to: Double) {
		let calls = to > 0 ? parsed.calls.filter { $0.at <= to } : parsed.calls
		var made = Folded(calls: calls.count)
		var last: Int?
		var shown = 0
		for (at, call) in calls.enumerated() {
			if call.tool == "Bash", checks.firstMatch(in: call.command, range: NSRange(call.command.startIndex..., in: call.command)) != nil { last = at }
			if Improve.editors.contains(call.tool) { made.edits += 1 }
			guard bad(call) else { continue }
			let name = classify(call)
			made.classes[name, default: 0] += 1
			made.failed += call.failed ? 1 : 0
			made.nothing += call.empty ? 1 : 0
			made.refused += call.refused.isEmpty ? 0 : 1
			let retry = calls[(at + 1)..<min(calls.count, at + 5)].first { $0.tool == call.tool && !bad($0) }
			made.repairs += retry == nil ? 0 : 1
			guard shown < incidents else { continue }
			shown += 1
			let what = String((call.command.isEmpty ? call.shape : call.command).prefix(100))
			let why = call.refused.isEmpty ? call.error : call.refused
			let then = retry.map { ", then " + String(($0.command.isEmpty ? $0.shape : $0.command).prefix(80)) + " worked (\($0.file):\($0.line))" } ?? ", no retry of it worked within 4 calls"
			trail.add(label, "\(name): \(what) (\(call.file):\(call.line)) \(why)\(then)")
		}
		let tail = last.map { calls[($0 + 1)...] } ?? []
		if let last {
			made.verdict = calls[last].failed ? "broken" : tail.contains { Improve.editors.contains($0.tool) } ? "unchecked after an edit" : tail.contains { $0.failed || !$0.refused.isEmpty } ? "broken after the check" : "checked"
		} else {
			made.verdict = made.edits == 0 ? "read only" : "unchecked"
		}
		for prompt in parsed.prompts where (to == 0 || prompt.at <= to) && corrections.firstMatch(in: prompt.text, range: NSRange(prompt.text.startIndex..., in: prompt.text)) != nil {
			trail.add(label, "the user corrected it (\(prompt.file):\(prompt.line)): " + String(prompt.text.prefix(200)))
		}
		for asked in parsed.questions.prefix(6) where to == 0 || asked.at <= to {
			trail.add(label, "it asked (\(asked.file):\(asked.line)): \(String(asked.text.prefix(160)))" + (asked.answer.isEmpty ? ", no answer read" : " -> " + String(asked.answer.prefix(120))))
		}
		trail.add(label, "verdict \(made.verdict): \(made.calls) calls, \(made.failed) failed, \(made.nothing) found nothing, \(made.refused) refused, \(made.repairs) repaired, \(made.edits) edits" + (made.classes.isEmpty ? "" : ", classes " + made.classes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")))
	}

	static func transcript(_ gathered: inout Gathered, _ label: String, _ path: String, from: Double, to: Double, main: Bool) {
		guard FileManager.default.fileExists(atPath: path) else {
			gathered.trail.add(label, "no transcript at \(path)")
			return
		}
		let parsed = Improve.parse(path, label: label, cutoff: from, main: main)
		fold(&gathered.trail, label, parsed, to: to)
		gathered.calls += parsed.calls.count
		gathered.parsed.append(parsed)
	}

	static func held(_ graph: GraphStore, _ kind: String, _ id: String) -> [(id: String, attrs: Json)] {
		let project = Tasks.project
		return graph.neighbours(project, kind, id, depth: 1, both: true).filter { $0.kind == "run" && $0.rel == "of" }.compactMap { hop in
			graph.rows("SELECT attrs::text FROM nodes WHERE project = $1::int AND kind = 'run' AND id = $2::text", [project, hop.id]).first.flatMap { Base.parse($0.text(0)) }.map { (hop.id, $0) }
		}.filter { $0.attrs["mode"] as? String != "process" }.sorted { ($0.attrs["start"] as? String ?? "") < ($1.attrs["start"] as? String ?? "") }
	}

	static func work(_ graph: GraphStore, _ kind: String, _ id: String, _ gathered: inout Gathered) {
		for found in held(graph, kind, id) {
			gathered.runs += 1
			let run = "r\(gathered.runs)"
			let attrs = found.attrs
			let role = attrs["role"] as? String ?? ""
			gathered.roles.insert(role)
			if !(attrs["end"] as? String ?? "").isEmpty, !["ok", "pass"].contains(attrs["outcome"] as? String ?? "") { gathered.failed[run] = found.id }
			gathered.trail.add(run, "\(role) \(attrs["model"] as? String ?? "") rung \(attrs["rung"] as? Int ?? 0)\(attrs["escalated"] as? Bool == true ? " a rung up" : ""), \(attrs["start"] as? String ?? "") to \((attrs["end"] as? String ?? "").isEmpty ? "now" : attrs["end"] as? String ?? ""), \((attrs["end"] as? String ?? "").isEmpty ? "still open" : attrs["outcome"] as? String ?? "") \(attrs["reason"] as? String ?? ""), definition revision \(attrs["definition"] as? Int ?? 0), \(attrs["tokens_in"] as? Int ?? 0) in \(attrs["tokens_out"] as? Int ?? 0) out, \(attrs["tool_calls"] as? Int ?? 0) tool calls, \(attrs["turns"] as? Int ?? 0) turns, for \(kind) \(id)" + (attrs["mode"] as? String == "draft" ? ", drafted by slybar tasks plan with its own prompt, so it is not judged by the planner definition and no planner revision follows from it" : ""))
			for item in attrs["criteria"] as? [Json] ?? [] where item["pass"] as? Bool == false {
				gathered.trail.add(run, "criterion \(item["id"] as? String ?? "") failed, cause \(item["cause"] as? String ?? ""): \(item["note"] as? String ?? "")")
			}
			transcript(&gathered, run, attrs["log"] as? String ?? "", from: 0, to: 0, main: false)
		}
	}

	static func task(_ store: Store, _ graph: GraphStore, _ file: String, _ gathered: inout Gathered) {
		let project = Tasks.project
		let task = Tasks.row(file)
		let id = Tasks.get(file, "id")
		let label = "t" + id
		let iso = ISO8601DateFormatter()
		let doing = store.rows("SELECT min(at) FROM task_revisions WHERE project_id = ? AND task_id = ? AND key = 'status' AND to_value = 'doing'", [project, task]).first?.text(0) ?? ""
		let from = (iso.date(from: doing) ?? iso.date(from: Tasks.get(file, "created_at")))?.timeIntervalSince1970 ?? 0
		let to = Tasks.finished(file)?.timeIntervalSince1970 ?? 0
		gathered.trail.add(label, "task \(id) \(Tasks.get(file, "title")), \(Tasks.get(file, "status")), \(Tasks.get(file, "type")) \(Tasks.get(file, "domain")) \(Tasks.get(file, "size")), scope \(Tasks.get(file, "scope"))")
		for row in store.rows("SELECT at, agent, key, from_value, to_value FROM task_revisions WHERE project_id = ? AND task_id = ? AND key IN ('status', 'review', 'accept', 'scope') ORDER BY id LIMIT 12", [project, task]) {
			gathered.trail.add(label, "revision \(row.text(0)) by \(row.text(1)): \(row.text(2)) \(row.has(3) ? row.text(3) : "-") -> \(row.has(4) ? row.text(4) : "-")")
		}
		for row in store.rows("SELECT heading, agent, body FROM task_sections WHERE project_id = ? AND task_id = ? AND (heading LIKE 'Review%' OR heading LIKE 'Revision%') ORDER BY id LIMIT 6", [project, task]) {
			gathered.trail.add(label, "\(row.text(0)) by \(row.text(1)): \(String(row.text(2).prefix(300)))")
		}
		for row in store.rows("SELECT agent, state, line, body FROM task_notes WHERE project_id = ? AND task_id = ? ORDER BY n LIMIT 6", [project, task]) {
			gathered.trail.add(label, "note by \(row.text(0)) \(row.text(1)): \(row.text(2)) | \(String(row.text(3).prefix(400)))")
		}
		for row in store.rows("SELECT status, exit, cause, head, output FROM task_gates WHERE project_id = ? AND task_id = ? ORDER BY id LIMIT 6", [project, task]) {
			gathered.trail.add(label, "gate \(row.text(0)), exit \(row.int(1)), cause \(row.text(2)), at \(row.text(3).prefix(9)): \(String(row.text(4).suffix(200)))")
		}
		for row in store.rows("SELECT label, text, asked_by, answer FROM questions WHERE project_id = ? AND task_id = ? ORDER BY id LIMIT 8", [project, task]) {
			gathered.trail.add(label, "question \(row.text(0)) by \(row.text(2)): \(String(row.text(1).prefix(200)))" + (row.has(3) ? " -> " + String(row.text(3).prefix(160)) : ", unanswered"))
		}
		work(graph, "task", id, &gathered)
		let session = Tasks.get(file, "session")
		let own = Set(held(graph, "task", id).map(\.id))
		guard !session.isEmpty, !own.contains(session) else { return }
		let names = Set(Tasks.named(file))
		var paths = Tasks.projects.map { $0 + "/" + session + ".jsonl" }.filter { FileManager.default.fileExists(atPath: $0) }.map { (path: $0, main: true) }
		for log in Tasks.logs where log.id == session || names.contains(log.type) && log.to.timeIntervalSince1970 >= from && (to == 0 || log.from.timeIntervalSince1970 <= to) && log.head.range(of: "(task |#|tasks/)\(id)([^0-9]|$)", options: .regularExpression) != nil {
			paths.append((log.log, false))
		}
		for found in paths {
			gathered.sessions += 1
			transcript(&gathered, "s\(gathered.sessions)", found.path, from: from, to: to, main: found.main)
		}
	}

	static func definitions(_ graph: GraphStore) -> [String: (text: String, rev: Int)] {
		let project = Tasks.project
		var out: [String: (text: String, rev: Int)] = [:]
		for row in graph.rows("SELECT id FROM nodes WHERE project = $1::int AND kind = 'agent' AND id NOT LIKE '%~%' ORDER BY id", [project]) {
			guard let text = Boxes.text(graph, project, "agent", row.text(0)), let made = Boxes.latest(graph, project, "agent", row.text(0)) else { continue }
			out[row.text(0)] = (text, made.rev)
		}
		return out
	}

	static func cited(_ item: Json, _ trail: Trail) -> Int? {
		guard let run = item["run"] as? String, let line = (item["line"] as? NSNumber)?.intValue, trail.lines.indices.contains(line - 1), trail.lines[line - 1].run == run else { return nil }
		return line
	}

	static func inspired(_ words: String) -> String {
		guard !words.isEmpty, Consent.allows(Tasks.main, "scout"), let scout = Scout.store() else { return "" }
		let hits = Scout.rank(scout, words, top: 3)
		return hits.isEmpty ? "" : "inspiration for \"\(words)\": " + hits.map { "\($0.item["title"] as? String ?? "") (\($0.item["score"] as? Int ?? 0) stars) \($0.item["url"] as? String ?? "")" }.joined(separator: "; ")
	}

	static func revised(_ text: String, was: String, add: String) -> String? {
		let given = was.trimmingCharacters(in: .whitespacesAndNewlines)
		if given.isEmpty { return text + (text.hasSuffix("\n") ? "" : "\n") + add + "\n" }
		guard let range = text.range(of: given), given.matches(of: #/slybar [a-z]+(?: [a-z]+)?/#).allSatisfy({ add.contains($0.output) }) else { return nil }
		return text.replacingCharacters(in: range, with: add)
	}

	static func review(_ store: Store, _ graph: GraphStore, _ kind: String, _ id: Int, _ json: Bool) -> Int32 {
		let started = Date()
		let project = Tasks.project
		var gathered = Gathered()
		var title = ""
		var files: [String] = []
		if kind == "task" {
			guard let file = Tasks.find(String(id)) else { return Tasks.missing(String(id)) }
			title = Tasks.get(file, "title")
			files = [file]
		} else {
			guard let plan = store.rows("SELECT title FROM plans WHERE project_id = ? AND id = ?", [project, id]).first else { return Base.fail("review: no plan \(id) for \(Tasks.main)", 1) }
			title = plan.text(0)
			files = Tasks.members(project, id).compactMap { Tasks.find(String($0)) }
			gathered.trail.add("p\(id)", "plan \(id) \(title), \(files.count) tasks, spec: \(String((Boxes.text(graph, project, "spec", String(id)) ?? "").prefix(200)))")
			work(graph, "plan", String(id), &gathered)
		}
		for file in files { Self.task(store, graph, file, &gathered) }
		let root = Tasks.main
		var findings = Improve.bash(gathered.parsed, root: root) + Improve.chains(gathered.parsed, root: root, rel: Improve.relative(root)) + Improve.refusals(gathered.parsed, root: root) + Improve.slow(gathered.parsed, root: root)
		for found in findings {
			let run = found.examples.first.map { String($0.prefix { $0 != ":" }) } ?? ""
			gathered.trail.add(gathered.trail.labels.contains(run) ? run : gathered.trail.lines.first?.run ?? "t\(id)", "repeated \(found.kind) x\(found.count): \(String(found.title.prefix(160)))")
		}
		guard gathered.trail.lines.count > 1 else { return Base.fail("review: nothing is recorded of \(kind) \(id)", 1) }
		let known = definitions(graph)
		let tasks = files.isEmpty ? "NULL" : files.map { String(Tasks.row($0)) }.joined(separator: ", ")
		let brief = store.rows("SELECT heading, body FROM task_sections WHERE project_id = ? AND task_id IN (\(tasks)) AND heading IN ('Trace', 'Look', 'Criteria', 'Words') ORDER BY id", [project]).map { "## \($0.text(0))\n" + String($0.text(1).prefix(1500)) }.joined(separator: "\n")
		let given: [String] = known.sorted { $0.key < $1.key }.map { "## \($0.key) (revision \($0.value.rev))\n" + String($0.value.text.prefix(3000)) }
		var input = "SUBJECT: \(kind) \(id) \(title)\n\nTRAIL:\n" + gathered.trail.text
		input += "\n\nDEFINITIONS:\n" + (given.isEmpty ? "none stored" : given.joined(separator: "\n"))
		input += "\n\nBRIEF:\n" + (brief.isEmpty ? "none" : brief) + "\n"
		let began = Roles.now()
		let call = UUID().uuidString.lowercased()
		let folder = Tasks.runs + "/" + call
		try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		let out = Memory.ask(input, judging, log: folder + "/log")
		let said = out.flatMap { Tasks.object($0) }
		if !Roles.recorded(graph, project, id: call, role: "reviewer", mode: "process", of: (kind, String(id)), model: Memory.model, start: began, wrap: Base.json(folder + "/log"), log: folder + "/log", reason: "reviewed \(kind) \(id), \(gathered.trail.lines.count) trail lines", outcome: out == nil ? "error" : said == nil ? "unparsed" : "ok") {
			_ = Base.fail("review: the process review run was not recorded: " + graph.error)
		}
		guard out != nil else { return Base.fail("review: claude -p --model \(Memory.model) failed") }
		guard let said else { return Base.fail("review: the model answered no json object") }
		var dropped = 0
		func entries(_ key: String) -> [(item: Json, line: Int)] {
			(said[key] as? [Json] ?? []).compactMap { item in
				guard let line = cited(item, gathered.trail) else {
					dropped += 1
					return nil
				}
				return (item, line)
			}
		}
		let subject = "\(kind) \(id)"
		let wrong = entries("wrong").filter { !Tasks.said($0.item, "what").isEmpty }
		var drafts: [(q: String, a: String, keys: [String])] = []
		var made: [(finding: Int, id: String, role: String, text: String)] = []
		var seen = Set<String>()
		var counts: [String: Int] = [:]
		func cite(_ line: Int, _ run: String, _ more: Json = [:]) -> String {
			Base.text((["failed_run": ["run": gathered.trail.lines[line - 1].run, "id": run, "line": line, "text": String(gathered.trail.lines[line - 1].text.prefix(160))] as Json] as Json).merging(more) { $1 })
		}
		for (item, line) in entries("missing") {
			let name = Tasks.said(item, "name")
			let what = Tasks.said(item, "kind")
			guard let failed = gathered.failed[gathered.trail.lines[line - 1].run], ["tool", "file", "fact"].contains(what), !name.isEmpty, seen.insert("missing \(what) \(name)").inserted else {
				dropped += 1
				continue
			}
			let hits = inspired(Tasks.said(item, "words"))
			findings.append(Improve.Finding(kind: "missing", key: "missing \(what) \(name)", title: "missing \(what): \(name)", count: 1, sessions: gathered.runs + gathered.sessions, examples: ["trail \(line)"], extra: cite(line, failed, hits.isEmpty ? [:] : ["inspired": hits])))
			var q = Tasks.said(item, "q")
			let a = Tasks.said(item, "a")
			if what == "fact", !q.isEmpty, !a.isEmpty, Consent.allows(root, "memory") {
				if !q.hasSuffix("?") { q += "?" }
				drafts.append((q, a, Array(Improve.bag(q + " " + name).sorted().prefix(6))))
			}
		}
		for (item, line) in entries("weak") {
			let target = Tasks.said(item, "target")
			let role = Tasks.said(item, "role")
			let was = Tasks.said(item, "was")
			let add = Tasks.said(item, "add")
			guard let failed = gathered.failed[gathered.trail.lines[line - 1].run], ["definition", "brief"].contains(target), !add.isEmpty, seen.insert("weak \(target) \(role) \(was) \(add)").inserted else {
				dropped += 1
				continue
			}
			var finding = Improve.Finding(kind: "weak", key: "weak \(target == "definition" ? role : "brief") " + String((was.isEmpty ? add : was).prefix(60)), title: "the \(target == "definition" ? role + " definition" : "brief"): " + (was.isEmpty ? "says nothing of it, add: " + add : String(was.prefix(100)) + " -> " + add), count: 1, sessions: gathered.runs + gathered.sessions, examples: ["trail \(line)"], extra: cite(line, failed))
			if target == "definition" {
				guard let held = known[role], let text = revised(held.text, was: was, add: add) else {
					dropped += 1
					continue
				}
				counts[role, default: (graph.rows("SELECT count(*) FROM nodes WHERE project = $1::int AND kind = 'agent' AND id LIKE $2::text", [project, role + "~%"]).first?.int(0) ?? 0)] += 1
				let proposal = role + "~" + String(counts[role] ?? 1)
				finding.proposal = Improve.Proposal(kind: "definition", name: proposal, path: "", code: add)
				made.append((findings.count, proposal, role, text))
			} else {
				finding.proposal = Improve.Proposal(kind: "brief", name: subject, path: "", code: add)
			}
			findings.append(finding)
		}
		let analysis = Improve.Analysis(root: root, since: 0, transcripts: gathered.runs + gathered.sessions, bytes: 0, calls: gathered.calls, findings: findings, title: "process review of \(subject) \(title): \(gathered.runs) runs, \(gathered.sessions) sessions, \(gathered.trail.lines.count) trail lines, \(gathered.calls) tool calls, model \(Memory.model)")
		let seconds = Date().timeIntervalSince(started)
		var text = Improve.render(analysis, seconds: seconds)
		guard let pass = Improve.record(store, project, analysis, seconds: seconds, text: text, review: nil) else { return Base.fail("review: the findings were not stored, \(store.error)") }
		let ids = Dictionary(store.rows("SELECT key, id FROM improve_findings WHERE run_id = ? ORDER BY id", [pass]).map { ($0.text(0), $0.int(1)) }, uniquingKeysWith: { a, _ in a })
		var kept: [Int] = []
		for found in findings {
			if let at = ids[found.key] { kept.append(at) }
		}
		var saved: [Int] = []
		for draft in drafts {
			guard store.rows("SELECT 1 FROM memory_records WHERE project_id = ? AND n = ?", [project, Memory.hash(draft.q, draft.a)]).isEmpty, store.rows("SELECT 1 FROM memory_candidates WHERE project_id = ? AND q = ? AND a = ? AND status IN ('waiting', 'rejected')", [project, draft.q, draft.a]).isEmpty else { continue }
			saved.append(store.rows("INSERT INTO memory_candidates (project_id, q, a, c, k, graph, decision, session, transcript, turn, near, status, ref, reason, at, decided_at) VALUES (?, ?, ?, '', ?, 'knowledge', '', ?, '', '', '', 'waiting', '', '', ?, NULL) RETURNING id", [project, draft.q, draft.a, draft.keys.joined(separator: ","), "process review " + subject, Memory.now()]).first?.int(0) ?? 0)
		}
		let number = (graph.rows("SELECT count(*) FROM nodes WHERE project = $1::int AND kind = 'process review' AND id LIKE $2::text", [project, subject + "#%"]).first?.int(0) ?? 0) + 1
		let node = subject + "#" + String(number)
		let commit = Boxes.head(root)
		var edges = [GraphEdge(project, "process review", node, "of", kind, id)]
		for found in kept { edges.append(GraphEdge(project, "process review", node, "found", "finding", found)) }
		for one in made {
			guard let at = ids[findings[one.finding].key], Roles.change(graph, project, one.role, one.text, who: "process review", commit: commit, propose: true)?.id == one.id else { return Base.fail("review: the proposed revision \(one.id) was not stored, \(graph.error)") }
			edges += [GraphEdge(project, "agent", one.id, "derived from", "finding", at), GraphEdge(project, "process review", node, "proposed", "agent", one.id)]
		}
		let attrs: Json = ["subject": subject, "title": title, "at": Tasks.stamp(), "model": Memory.model, "runs": gathered.runs, "sessions": gathered.sessions, "lines": gathered.trail.lines.count, "wrong": wrong.map { ["run": $0.item["run"] as? String ?? "", "line": $0.line, "what": Tasks.said($0.item, "what")] as Json }, "dropped": dropped, "findings": kept, "drafts": saved, "proposals": made.map(\.id), "improve": pass, "trail": gathered.trail.text]
		guard graph.write(add: edges, put: [GraphNode(project, "process review", node, attrs: Base.text(attrs))], who: "process review") else { return Base.fail("review: the review node was not stored, \(graph.error)") }
		if json {
			Base.say(Base.text(["review": node, "subject": subject, "runs": gathered.runs, "sessions": gathered.sessions, "trail": gathered.trail.lines.map { "[\($0.run)] \($0.text)" }, "wrong": attrs["wrong"] ?? [], "dropped": dropped, "findings": kept.map { id in ["id": id, "key": store.rows("SELECT key FROM improve_findings WHERE id = ?", [id]).first?.text(0) ?? "", "extra": store.rows("SELECT extra FROM improve_findings WHERE id = ?", [id]).first?.text(0) ?? ""] as Json }, "drafts": saved, "proposals": made.map(\.id), "improve": pass] as Json))
			return 0
		}
		text += "\nwrong\n" + (wrong.isEmpty ? "  none\n" : wrong.map { "  \($0.item["run"] as? String ?? "") line \($0.line): \(Tasks.said($0.item, "what"))\n" }.joined())
		text += "dropped: \(dropped) entries that cite no line of the trail\n"
		text += "drafts: " + (saved.isEmpty ? "none" : saved.map { "d\($0)" }.joined(separator: ", ") + ", waiting for slybar memory accept or reject") + "\n"
		text += "proposals: " + (made.isEmpty ? "none" : made.map { $0.id }.joined(separator: ", ") + ", slybar review process --accept <proposal> or --reject <proposal>") + "\n"
		text += "review: \(node), improve run \(pass)"
		Base.say(text)
		return 0
	}

	static func list(_ store: Store, _ graph: GraphStore, _ json: Bool, subject: String?) -> Int32 {
		let project = Tasks.project
		let held = graph.rows("SELECT id, attrs::text FROM nodes WHERE project = $1::int AND kind = 'process review' AND ($2::text IS NULL OR attrs ->> 'subject' = $2::text) ORDER BY attrs ->> 'at', id", [project, subject])
		guard !held.isEmpty || subject == nil else { return Base.fail("review: no process review of \(subject ?? "") for \(Tasks.main)", 1) }
		for row in held {
			guard let attrs = Base.parse(row.text(1)) else { continue }
			let open = graph.rows("SELECT count(*) FROM edges p JOIN edges o ON o.project = p.project AND o.source_kind = 'agent' AND o.rel = 'proposed' AND o.target_kind = 'agent' AND o.target = p.target WHERE p.project = $1::int AND p.source_kind = 'process review' AND p.source = $2::text AND p.rel = 'proposed'", [project, row.text(0)]).first?.int(0) ?? 0
			let found = (attrs["findings"] as? [Int])?.count ?? 0
			let drafted = (attrs["drafts"] as? [Int])?.count ?? 0
			let proposed = (attrs["proposals"] as? [String])?.count ?? 0
			let wrong = (attrs["wrong"] as? [Json])?.count ?? 0
			guard subject != nil else {
				if json {
					Base.say(Base.text(["review": row.text(0), "subject": attrs["subject"] as? String ?? "", "at": attrs["at"] as? String ?? "", "runs": attrs["runs"] as? Int ?? 0, "wrong": wrong, "findings": found, "drafts": drafted, "proposals": proposed, "open": open] as Json))
				} else {
					Base.say("\(row.text(0))\t\(attrs["at"] as? String ?? "")\t\(attrs["runs"] as? Int ?? 0) runs\t\(wrong) wrong\t\(found) findings\t\(drafted) drafts\t\(proposed) proposals, \(open) open")
				}
				continue
			}
			let findings = (attrs["findings"] as? [Int] ?? []).compactMap { store.rows("SELECT id, kind, key, title, extra, status, proposal_name, proposal_code FROM improve_findings WHERE id = ?", [$0]).first }
			let trail = (attrs["trail"] as? String ?? "").components(separatedBy: "\n")
			if json {
				Base.say(Base.text(["review": row.text(0), "subject": attrs["subject"] as? String ?? "", "at": attrs["at"] as? String ?? "", "model": attrs["model"] as? String ?? "", "runs": attrs["runs"] as? Int ?? 0, "sessions": attrs["sessions"] as? Int ?? 0, "trail": trail, "wrong": attrs["wrong"] ?? [], "dropped": attrs["dropped"] as? Int ?? 0, "findings": findings.map { ["id": $0.int(0), "kind": $0.text(1), "key": $0.text(2), "title": $0.text(3), "extra": $0.text(4), "status": $0.text(5), "proposal": $0.text(6), "code": $0.text(7)] as Json }, "drafts": attrs["drafts"] ?? [], "proposals": attrs["proposals"] ?? [], "open": open, "improve": attrs["improve"] as? Int ?? 0] as Json))
				continue
			}
			Base.say("\(row.text(0))\t\(attrs["at"] as? String ?? "")\t\(attrs["runs"] as? Int ?? 0) runs\t\(attrs["sessions"] as? Int ?? 0) sessions\tmodel \(attrs["model"] as? String ?? "")\t\(open) proposals open, improve run \(attrs["improve"] as? Int ?? 0)")
			Base.say("wrong" + ((attrs["wrong"] as? [Json] ?? []).isEmpty ? "\n  none" : ""))
			for item in attrs["wrong"] as? [Json] ?? [] {
				Base.say("  \(item["run"] as? String ?? "") line \(item["line"] as? Int ?? 0): \(item["what"] as? String ?? "")")
			}
			Base.say("dropped: \(attrs["dropped"] as? Int ?? 0) entries that cite no line of the trail")
			Base.say("findings" + (findings.isEmpty ? "\n  none" : ""))
			for item in findings {
				Base.say("  #\(item.int(0)) \(item.text(1)): \(item.text(3))")
				if !item.text(4).isEmpty { Base.say("    " + item.text(4)) }
				if !item.text(6).isEmpty { Base.say("    proposal \(item.text(6)): \(item.text(7))") }
			}
			Base.say("drafts: " + ((attrs["drafts"] as? [Int] ?? []).isEmpty ? "none" : (attrs["drafts"] as? [Int] ?? []).map { "d\($0)" }.joined(separator: ", ")))
			Base.say("proposals: " + ((attrs["proposals"] as? [String] ?? []).isEmpty ? "none" : (attrs["proposals"] as? [String] ?? []).joined(separator: ", ") + ", slybar loop agent show <proposal> reads one"))
			Base.say("trail")
			trail.forEach { Base.say("  " + $0) }
		}
		return 0
	}

	static func settle(_ graph: GraphStore, _ proposal: String, accept: Bool) -> Int32 {
		let project = Tasks.project
		let role = String(proposal.prefix { $0 != "~" })
		guard proposal.contains("~"), let edge = graph.rows("SELECT path FROM edges WHERE project = $1::int AND source_kind = 'agent' AND source = $2::text AND rel = 'proposed' AND target_kind = 'agent' AND target = $3::text", [project, role, proposal]).first else { return Base.fail("review: no proposed revision \(proposal)", 1) }
		var line = "\(proposal): rejected"
		if accept {
			guard let text = Boxes.text(graph, project, "agent", proposal), let held = Boxes.latest(graph, project, "agent", role) else { return Base.fail("review: \(role) holds no revision to put \(proposal) after", 1) }
			guard edge.text(0).isEmpty || Int(edge.text(0)) == held.rev else { return Base.fail("review: \(role) is at revision \(held.rev) and \(proposal) was made against revision \(edge.text(0)); reject it and review again", 1) }
			guard let put = Boxes.put(graph, project, "agent", role, text, who: "user", commit: Boxes.head(Tasks.main)) else { return Base.fail("review: the graph store did not take \(role): " + graph.error, 1) }
			line = "\(role): revision \(put.rev) by user"
		}
		guard graph.write(drop: [Drop(project, sourceKind: "agent", sources: [role], rels: ["proposed"], targetKind: "agent", targets: [proposal])], who: "user") else { return Base.fail("review: the proposal was not settled, \(graph.error)", 1) }
		Base.say(line)
		return 0
	}
}

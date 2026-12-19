import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

private final class Anchor {}

private func held(_ id: String, _ role: String, task: String = "1", plan: String = "1", rung: Int = 0, outcome: String = "ok", after: String = "", criteria: [Json] = [], causes: [String] = []) -> Run {
	Run(id: id, project: 1, attrs: ["role": role, "task": task, "plan": plan, "rung": rung, "outcome": outcome, "after": after, "criteria": criteria, "causes": causes, "end": "e"])
}

private func rung(_ role: String, _ task: String, _ plan: String, _ held: [Run]) -> (index: Int, escalated: Bool) {
	Loop.rung(role, task, plan, held, rungs: 3)
}

private func failing(_ id: String, _ cause: String) -> Json {
	["id": id, "pass": false, "cause": cause, "note": "n"]
}

private func task(_ slug: String, _ number: Int) -> Json {
	["title": "Make " + slug, "slug": slug, "kind": "feature", "domain": "backend", "size": "s", "words": "Add task-\(number).txt", "scope": ["task-\(number).txt"], "trace": "Sources/Core/Tasks.swift:456 holds take", "look": "slybar index find take, Sources/Core/Tasks.swift", "depends": []]
}

private func replied(_ x: Served, _ name: String, _ object: Json) {
	let result = Base.text(["type": "result", "subtype": "success", "is_error": false, "num_turns": 1, "result": Base.text(object), "usage": ["input_tokens": 1, "output_tokens": 1] as Json] as Json)
	Base.write(x.root + "/reply-" + name, result + "\n")
}

@discardableResult
private func driven(_ x: Served, _ steps: Int = 80, until done: () -> Bool) -> String {
	var said = ""
	for _ in 0..<steps where !done() {
		said += x.slybar(["loop", "step"]).out
		for _ in 0..<300 {
			guard Base.run("/usr/bin/pgrep", ["-f", x.root + "/fake-claude.sh"]).code == 0 else { break }
			Thread.sleep(forTimeInterval: 0.1)
		}
	}
	return said
}

private func stubbed(_ x: Served) throws {
	let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
	func reply(_ name: String, _ object: Json) {
		let said = Base.text(["type": "assistant", "message": ["role": "assistant", "content": [["type": "tool_use", "id": "t1", "name": "Read", "input": [:] as Json] as Json]] as Json] as Json)
		let result = Base.text(["type": "result", "subtype": "success", "is_error": false, "num_turns": 3, "result": "Done.\n" + Base.text(object), "usage": ["input_tokens": 10, "output_tokens": 5, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 20] as Json] as Json)
		Base.write(x.root + "/reply-" + name, said + "\n" + result + "\n")
	}
	reply("lead-divide", ["tasks": [task("one", 1), task("two", 2)], "parts": [] as [Json]])
	reply("lead-revise", ["revise": ["look": "read task-1.txt and the reviewer's note"] as Json, "criteria": "keep", "note": "the first try was too weak, the same task goes to a stronger model"] as Json)
	reply("tester", ["criteria": [["run": "test -f task-1.txt", "expect": "exit 0"] as Json, ["confirm": "the diff adds one file"] as Json]])
	reply("reviewer-fail", ["criteria": [["id": "C1", "pass": true, "note": "exit 0"] as Json, ["id": "C2", "pass": false, "cause": "model", "note": "the file holds nothing"] as Json]])
	reply("reviewer-pass", ["criteria": [["id": "C1", "pass": true, "note": "exit 0"] as Json, ["id": "C2", "pass": true, "note": "one file"] as Json]])
	let script = """
	#!/bin/sh
	ROOT='\(x.root)'
	role=""; model=""; agents=""; sid=""; sources=""; rules=""
	while [ $# -gt 0 ]; do
		case "$1" in
			--agent) role="$2"; shift ;;
			--model) model="$2"; shift ;;
			--agents) agents="$2"; shift ;;
			--setting-sources) sources="$2"; shift ;;
			--append-system-prompt-file) rules="$2"; shift ;;
			--session-id) sid="$2"; shift ;;
		esac
		shift
	done
	cat > "$ROOT/in-$$"
	id=$(sed -n 's/^task \\([0-9][0-9]*\\)[[:space:]].*/\\1/p' "$ROOT/in-$$" | head -1)
	echo "$role|$model|$id|$agents" >> "$ROOT/calls.log"
	echo "$role|$sources|$rules" >> "$ROOT/flags.log"
	cp "$ROOT/in-$$" "$ROOT/prompt-$role-$id"
	case "$role" in
		lead)
			plan=$(sed -n 's/^PLAN \\([0-9][0-9]*\\):.*/\\1/p' "$ROOT/in-$$" | head -1)
			f="$ROOT/reply-lead-divide-$plan"; [ -e "$f" ] || f="$ROOT/reply-lead-divide"
			if grep -q 'You divide one plan' "$ROOT/in-$$"; then cat "$f"; elif grep -q 'You check the division' "$ROOT/in-$$"; then cat "$ROOT/reply-lead-check"; else cat "$ROOT/reply-lead-revise"; fi ;;
		planner) cat "$ROOT/reply-planner" ;;
		"") cat "$ROOT/reply-plan" ;;
		tester)
			f="$ROOT/reply-tester-replace-$id"
			if grep -q 'You replace the criteria' "$ROOT/in-$$" && [ -e "$f" ]; then cat "$f"; else cat "$ROOT/reply-tester"; fi ;;
		worker)
			[ -e "$ROOT/deaf" ] && trap '' TERM
			while [ -e "$ROOT/hold" ]; do sleep 0.2; done
			if [ -e "$ROOT/empty-$id" ]; then
				echo built > "task-$id.txt"
				echo "git has no identity here" | '\(products)/slybar' tasks report "$id" put worker partial none "nothing committed, git has no identity here" > /dev/null
				cat "$ROOT/reply-lead-revise"; rm -f "$ROOT/in-$$"; exit 0
			fi
			echo built > "task-$id.txt"
			[ -e "$ROOT/stray-$id" ] && { echo x > "stray-$id.txt"; git add "stray-$id.txt"; }
			git add "task-$id.txt" && git commit -q -m "task $id"
			git update-ref "refs/slyed/$sid" HEAD
			echo "what changed" | '\(products)/slybar' tasks report "$id" put worker "$([ -e "$ROOT/partial-$id" ] && echo partial || echo done)" "$(git rev-parse HEAD)" "built task $id" > /dev/null
			cat "$ROOT/reply-lead-revise" ;;
		reviewer)
			n=$(cat "$ROOT/seen-$id" 2>/dev/null || echo 0); n=$((n + 1)); echo $n > "$ROOT/seen-$id"
			[ -e "$ROOT/late-$id" ] && { mkdir -p test; echo $n > test/late.txt; git add test/late.txt; git commit -q -m "late $n"; }
			if [ -e "$ROOT/reply-reviewer-$id-$n" ]; then cat "$ROOT/reply-reviewer-$id-$n"
			elif [ "$id" = 1 ] && [ "$n" = 1 ] && [ ! -e "$ROOT/passes" ]; then cat "$ROOT/reply-reviewer-fail"; else cat "$ROOT/reply-reviewer-pass"; fi ;;
	esac
	rm -f "$ROOT/in-$$"
	"""
	Base.write(x.root + "/fake-claude.sh", script + "\n")
	try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: x.root + "/fake-claude.sh")
}

@Suite(.serialized) struct LoopTests {
	@Test func aDefinitionEditedByHandIsNeverOverwrittenByAnAutomaticChangeAndTheChangeWaitsAsAProposal() throws {
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let root = NSTemporaryDirectory() + "slycbar-roles-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
		defer { try? FileManager.default.removeItem(atPath: root) }
		try FileManager.default.createDirectory(atPath: root + "/.claude/agents", withIntermediateDirectories: true)
		Base.write(root + "/.claude/agents/task.md", "---\nname: task\ndescription: the repo's own worker\n---\nBuild it the way the repo does.\n")
		Base.write(root + "/.claude/agents/swift.md", "---\nname: swift\ndescription: Swift specialist\n---\nOwns Sources.\n")
		Base.write(root + "/.claude/agents/tester.md", "---\nname: tester\ndescription: writes tests\n---\nWrites the test.\n")
		try FileManager.default.createDirectory(atPath: root + "/.claude/rules", withIntermediateDirectories: true)
		Base.write(root + "/CLAUDE.md", "Build with just build.\n")
		Base.write(root + "/.claude/rules/code.md", "No comments.\n")
		let graph = try #require(GraphStore(home, remote: false))
		#expect(Roles.open(graph, 1, root))
		for role in Roles.names {
			#expect(Boxes.text(graph, 1, "agent", role) != nil && Boxes.latest(graph, 1, "agent", role)?.who == "slycbar", "\(role)")
		}
		#expect(Boxes.text(graph, 1, "agent", "worker")?.contains("Build it the way the repo does.") == true)
		#expect(Boxes.text(graph, 1, "agent", "tester")?.contains("You are the tester.") == true)
		#expect(Boxes.text(graph, 1, "agent", "swift") == "---\nname: swift\ndescription: Swift specialist\n---\nOwns Sources.\n" && Boxes.latest(graph, 1, "agent", "swift")?.who == "import")
		#expect(Boxes.text(graph, 1, "agent", "task") == nil)
		let counts = graph.counts()
		#expect(Roles.open(graph, 1, root) && graph.counts().revisions == counts.revisions)
		Base.write(root + "/.claude/agents/late.md", "late\n")
		#expect(Roles.open(graph, 1, root) && Boxes.text(graph, 1, "agent", "late") == nil)
		let rules = Roles.listed(graph, 1, "rule")
		#expect(Set(rules.map(\.id)) == ["CLAUDE.md", ".claude/rules/code.md"] && rules.allSatisfy { $0.on && $0.who == "import" })
		#expect(Boxes.text(graph, 1, "rule", ".claude/rules/code.md") == "No comments.\n")
		Base.write(root + "/.claude/rules/late.md", "late\n")
		#expect(Roles.open(graph, 1, root) && Boxes.text(graph, 1, "rule", ".claude/rules/late.md") == nil)
		let first = try #require(Roles.written(graph, 1, "worker", root + "/run-1"))
		#expect(Set(Base.parse(Base.read(first.path))?.keys.map { $0 } ?? []) == ["worker", "swift"] && first.rules == root + "/run-1/rules.md")
		#expect(Base.read(first.rules).contains("# CLAUDE.md\n\nBuild with just build.") && Base.read(first.rules).contains("# .claude/rules/code.md\n\nNo comments."))
		#expect(Roles.switched(graph, 1, "agent", "swift", false, who: "user") && Roles.switched(graph, 1, "rule", "CLAUDE.md", false, who: "user") && !Roles.switched(graph, 1, "rule", "nothing", false, who: "user"))
		#expect(!Roles.on(graph, 1, "agent", "swift") && Roles.on(graph, 1, "agent", "worker") && !Roles.on(graph, 1, "rule", "CLAUDE.md"))
		let second = try #require(Roles.written(graph, 1, "worker", root + "/run-2"))
		#expect(Set(Base.parse(Base.read(second.path))?.keys.map { $0 } ?? []) == ["worker"] && !Base.read(second.rules).contains("CLAUDE.md") && Base.read(second.rules).contains("No comments."))
		#expect(Roles.switched(graph, 1, "rule", ".claude/rules/code.md", false, who: "user") && Roles.written(graph, 1, "worker", root + "/run-3")?.rules == "")
		#expect(Roles.switched(graph, 1, "agent", "worker", false, who: "user") && Roles.written(graph, 1, "worker", root + "/run-4") == nil)
		#expect(Roles.switched(graph, 1, "agent", "worker", true, who: "user") && Roles.on(graph, 1, "agent", "worker"))

		let seeded = try #require(Boxes.latest(graph, 1, "agent", "lead"))
		let machine = try #require(Roles.change(graph, 1, "lead", "the loop made this\n", who: "loop", commit: "c1"))
		#expect(!machine.proposed && machine.rev > seeded.rev && Boxes.text(graph, 1, "agent", "lead") == "the loop made this\n")
		let hand = try #require(Roles.change(graph, 1, "lead", "the user wrote this\n", who: "user", commit: "c2"))
		#expect(!hand.proposed && Boxes.text(graph, 1, "agent", "lead") == "the user wrote this\n")
		let waiting = try #require(Roles.change(graph, 1, "lead", "the loop wants this\n", who: "loop", commit: "c3"))
		#expect(waiting.proposed && waiting.rev == hand.rev)
		#expect(Boxes.text(graph, 1, "agent", "lead") == "the user wrote this\n" && Boxes.latest(graph, 1, "agent", "lead")?.who == "user")
		#expect(Roles.proposals(graph, 1, "lead") == ["lead~1"] && Boxes.text(graph, 1, "agent", "lead~1") == "the loop wants this\n")
		#expect(graph.rows("SELECT source_kind || ':' || source || ' ' || rel || ' ' || target_kind || ':' || target FROM edges WHERE rel = 'proposed'").map { $0.text(0) } == ["agent:lead proposed agent:lead~1"])
		_ = try #require(Roles.change(graph, 1, "lead", "and this\n", who: "loop", commit: "c4"))
		#expect(Roles.proposals(graph, 1, "lead") == ["lead~1", "lead~2"] && Boxes.text(graph, 1, "agent", "lead") == "the user wrote this\n")
		let taken = try #require(Roles.accept(graph, 1, "lead", who: "user", commit: "c5"))
		#expect(Boxes.text(graph, 1, "agent", "lead") == "and this\n" && Boxes.latest(graph, 1, "agent", "lead")?.rev == taken && Roles.proposals(graph, 1, "lead") == ["lead~1"])
		let revisions = graph.rows("SELECT who FROM revisions WHERE project = 1 AND kind = 'agent' AND id = 'lead' AND change ->> 'box' = 'put' ORDER BY rev").map { $0.text(0) }
		#expect(revisions == ["slycbar", "loop", "user", "user"])
		let reviewed = try #require(Roles.change(graph, 1, "lead", "by the process review\n", who: "process review", commit: "c6", propose: true))
		#expect(reviewed.proposed && reviewed.id == "lead~3" && reviewed.rev == taken && Boxes.text(graph, 1, "agent", "lead") == "and this\n")
		#expect(graph.rows("SELECT path FROM edges WHERE rel = 'proposed' AND target = 'lead~3'").map { $0.text(0) } == [String(taken)])

		let run = ["role": "worker", "task": "4", "plan": "1", "model": "haiku", "rung": 0, "definition": 7, "start": "2026-12-09T10:00:00.000Z", "end": "", "outcome": "", "after": "run-a", "pid": 1] as Json
		#expect(Roles.begin(graph, 1, "run-b", run, of: ("task", "4")))
		#expect(Roles.begin(graph, 1, "run-a", run.merging(["after": ""]) { $1 }, of: ("task", "4")))
		let ties = Set(graph.rows("SELECT source_kind || ':' || source || ' ' || rel || ' ' || target_kind || ':' || target || ' ' || path FROM edges WHERE source_kind = 'run'").map { $0.text(0) })
		#expect(ties == ["run:run-b of task:4 ", "run:run-b by agent:worker 7", "run:run-b after run:run-a ", "run:run-a of task:4 ", "run:run-a by agent:worker 7"])
		let open = try #require(Roles.runs(graph, 1).first { $0.id == "run-b" })
		#expect(open.open && open.role == "worker" && open.after == "run-a" && open.pid == 1)
		#expect(Roles.put(graph, open, ["end": "2026-12-09T10:01:00.000Z", "outcome": "ok", "tokens_in": 30, "tokens_out": 5]))
		let closed = try #require(Roles.runs(graph, 1).first { $0.id == "run-b" })
		#expect(!closed.open && closed.outcome == "ok" && closed.number("tokens_in") == 30 && Roles.runs(graph, 2).isEmpty)
		#expect(graph.rows("SELECT count(*) FROM revisions WHERE kind = 'run' AND id = 'run-b' AND change ->> 'attrs' IS NOT NULL").first?.int(0) == 2)
		let line = Roles.statistics([closed]).first
		#expect(line?.role == "worker" && line?.model == "haiku" && line?.runs == 1 && line?.passed == 1 && line?.seconds == 60 && line?.tokensIn == 30)
	}

	@Test func aWorkerMovesOneRungUpWhenAReviewNamesTheModelOrTheSameCriterionFailsTwiceWithCodeOnOneRung() throws {
		#expect(rung("worker", "1", "1", []) == (0, false))
		let first = held("w1", "worker")
		#expect(rung("worker", "1", "1", [first]) == (0, false))
		let model = [first, held("r1", "reviewer", after: "w1", criteria: [failing("C2", "model")], causes: ["model"])]
		#expect(rung("worker", "1", "1", model) == (1, true))
		let one = [first, held("r1", "reviewer", after: "w1", criteria: [failing("C1", "code")], causes: ["code"])]
		#expect(rung("worker", "1", "1", one) == (0, false))
		let twice = one + [held("w2", "worker"), held("r2", "reviewer", after: "w2", criteria: [failing("C1", "code")], causes: ["code"])]
		#expect(rung("worker", "1", "1", twice) == (1, true))
		let other = one + [held("w2", "worker"), held("r2", "reviewer", after: "w2", criteria: [failing("C2", "code")], causes: ["code"])]
		#expect(rung("worker", "1", "1", other) == (0, false))
		let moved = twice + [held("w3", "worker", rung: 1)]
		#expect(rung("worker", "1", "1", moved) == (1, false))
		let top = [held("w1", "worker", rung: 2), held("r1", "reviewer", after: "w1", criteria: [failing("C2", "model")], causes: ["model"])]
		#expect(rung("worker", "1", "1", top) == (2, false))
		#expect(rung("worker", "2", "1", model) == (0, false))
		let parsed = [held("t1", "tester", outcome: "unparsed")]
		#expect(rung("tester", "1", "1", parsed) == (0, false))
		#expect(rung("tester", "1", "1", parsed + [held("t2", "tester", outcome: "unparsed")]) == (1, false))
		#expect(rung("tester", "1", "1", parsed + [held("t2", "tester", outcome: "unparsed"), held("t3", "tester", rung: 1)]) == (1, false))
		#expect(rung("reviewer", "1", "1", [held("v1", "reviewer", outcome: "fail"), held("v2", "reviewer", outcome: "unparsed")]) == (0, false))
		#expect(rung("worker", "1", "1", [held("w1", "worker", rung: 1), held("r1", "reviewer", after: "w1", criteria: [failing("C2", "model")], causes: ["model"])]) == (2, true))
		#expect(rung("worker", "1", "1", [held("w1", "worker", outcome: "timeout", causes: ["environment"])]) == (0, false))
		#expect(rung("worker", "1", "1", [held("w1", "worker", outcome: "timeout", causes: ["environment"]), held("w2", "worker", outcome: "timeout", causes: ["model"])]) == (1, true))
		#expect(rung("worker", "1", "1", [held("w1", "worker", rung: 2, outcome: "timeout", causes: ["model"])]) == (2, false))
		#expect(rung("tester", "1", "1", [held("t1", "tester", outcome: "timeout", causes: ["model"])]) == (1, false))
		#expect(rung("tester", "1", "1", [held("t1", "tester", outcome: "timeout", causes: ["environment"])]) == (0, false))
		#expect(Tools.defaults["timeout.worker"] as? Double == 60 && Tools.defaults["timeout.planner"] as? Double == 10 && Tools.defaults["timeout.lead"] as? Double == 10 && Tools.defaults["timeout.tester"] as? Double == 10 && Tools.defaults["timeout.reviewer"] as? Double == 15)
		#expect(Tools.defaults["timeout.grace"] as? Double == 30 && Tools.defaults["loop.sendbacks"] as? Double == 5 && Tools.defaults["loop.runs"] as? Double == 0)
	}

	@Test func oneLoopTakesAPlanFromTheLeadThroughTheTesterTheWorkerAndTheReviewerAndMovesAFailedTaskARungUp() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)

		func every() -> [Run] { GraphStore(home, remote: false).map { Roles.runs($0) } ?? [] }
		#expect(x.slybar(["box", "new", "plan", "Two files"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "1")
		#expect(x.slybar(["loop", "step"]).out.contains("loop: off"))
		#expect(x.slybar(["loop", "tick"], in: x.root).code == 0 && every().isEmpty)
		let on = x.slybar(["loop", "on"])
		#expect(on.code == 0 && on.out.contains("loop: on for app"), "\(on)")
		#expect(x.slybar(["loop", "rule", "put", "house", "--who", "user"], input: "Say hi in every note.\n").code == 0)
		#expect(x.slybar(["loop", "agent", "list"]).out.components(separatedBy: "\n").filter { !$0.isEmpty }.map { String($0.prefix(while: { $0 != "\t" })) } == ["lead", "planner", "reviewer", "tester", "worker"])
		#expect(x.slybar(["loop", "tick"], in: x.root).code == 0 && every().isEmpty)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt and task-2.txt, one task each.\n").code == 0)

		func waited() {
			for _ in 0..<300 {
				guard Base.run("/usr/bin/pgrep", ["-f", x.root + "/fake-claude.sh"]).code == 0 else { break }
				Thread.sleep(forTimeInterval: 0.1)
			}
		}
		func states() -> [String] { ["1", "2"].map { x.slybar(["tasks", "get", $0, "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) } }
		var steps = 0
		while steps < 30, states() != ["done", "done"] {
			let ran = x.slybar(["loop", "tick"], in: x.root)
			#expect(ran.code == 0, "\(ran)")
			waited()
			steps += 1
		}
		#expect(states() == ["done", "done"], "after \(steps) steps: \(x.slybar(["loop", "status"], in: x.root).out)")
		#expect(Base.read(x.app + "/task-1.txt") == "built\n" && Base.read(x.app + "/task-2.txt") == "built\n")

		let runs = every()
		func of(_ role: String, _ task: String? = nil) -> [Run] { runs.filter { $0.role == role && (task == nil || $0.task == task) } }
		#expect(of("lead").map { $0.text("mode") } == ["divide", "revise"] && of("tester").count == 2 && of("worker").count == 3 && of("reviewer").count == 3)
		#expect(runs.allSatisfy { !$0.open && $0.number("turns") == 3 && $0.number("tokens_in") == 30 && $0.number("tokens_out") == 5 && $0.number("tool_calls") == 1 })
		#expect(of("worker", "1").map { $0.model } == ["haiku", "sonnet"] && of("worker", "1").map { $0.rung } == [0, 1] && of("worker", "1").map { $0.escalated } == [false, true])
		#expect(of("worker", "2").map { $0.model } == ["haiku"] && of("worker", "2").map { $0.escalated } == [false])
		#expect(of("reviewer", "1").map { $0.outcome } == ["fail", "pass"] && of("reviewer", "1").first?.causes == ["model"] && of("reviewer", "2").map { $0.outcome } == ["pass"])
		#expect(of("lead").first?.model == "haiku" && of("tester").allSatisfy { $0.model == "haiku" } && of("reviewer").allSatisfy { $0.model == "haiku" && !$0.escalated })
		let graph = try #require(GraphStore(home, remote: false))
		for run in runs {
			#expect(run.number("definition") == Boxes.latest(graph, run.project, "agent", run.role)?.rev && run.number("definition") > 0, "\(run.role)")
		}
		let chain = of("worker", "1")
		#expect(chain[1].after == of("lead")[1].id && of("lead")[1].after == of("reviewer", "1")[0].id && of("reviewer", "1")[0].after == chain[0].id && chain[0].after == of("tester", "1")[0].id && of("tester", "1")[0].after == of("lead")[0].id)
		let ties = Set(graph.rows("SELECT source || ' ' || rel || ' ' || target_kind || ':' || target || ' ' || path FROM edges WHERE source_kind = 'run'").map { $0.text(0) })
		#expect(ties.contains("\(chain[1].id) of task:1 ") && ties.contains("\(chain[1].id) by agent:worker \(chain[1].number("definition"))") && ties.contains("\(chain[1].id) after run:\(of("lead")[1].id) ") && ties.contains("\(of("lead")[0].id) of plan:1 "))
		let calls = Base.read(x.root + "/calls.log").components(separatedBy: "\n").filter { !$0.isEmpty }.map { $0.components(separatedBy: "|").prefix(3).joined(separator: "|") }
		#expect(calls.filter { $0.hasPrefix("worker|") }.sorted() == ["worker|haiku|1", "worker|haiku|2", "worker|sonnet|1"])
		let written = Base.read(x.root + "/cache/runs/\(chain[1].id)/agents.json")
		#expect((Base.parse(written)?["worker"] as? Json)?["prompt"] as? String == Boxes.text(graph, chain[1].project, "agent", "worker").map { Tasks.front($0).body.trimmingCharacters(in: .whitespacesAndNewlines) })
		let flags = Base.read(x.root + "/flags.log").components(separatedBy: "\n").filter { !$0.isEmpty }
		#expect(flags.count == runs.count && flags.allSatisfy { $0.contains("|project|") && $0.hasSuffix("/rules.md") })
		#expect(Base.read(x.root + "/cache/runs/\(chain[1].id)/rules.md").contains("# house\n\nSay hi in every note."))
		let shown = try #require(Base.parse(x.slybar(["loop", "status", "--here", "--json"]).out))
		#expect(shown["loop"] as? String == "on" && shown["tasks"] as? Bool == true && (shown["agents"] as? [Json])?.count == 5 && (shown["rules"] as? [Json])?.map { $0["id"] as? String } == ["house"] && (shown["rules"] as? [Json])?.first?["on"] as? Bool == true)
		#expect(x.slybar(["loop", "rule", "off", "house"]).code == 0 && x.slybar(["loop", "rule", "list"]).out.hasSuffix("\toff\n") && x.slybar(["loop", "rule", "off", "nothing"]).code == 1)
		let worker = Base.read(x.root + "/prompt-worker-1")
		#expect(worker.contains("criteria, what the reviewer tests the task against") && worker.contains("C1 run: test -f task-1.txt") && worker.contains("look, the tools to use and where to look") && worker.contains("revision, what the project lead changed after the last review") && worker.contains("the first try was too weak"))
		#expect(worker.contains("review rejections") && worker.contains("C2 (model) the file holds nothing"))
		let review = Base.read(x.root + "/prompt-reviewer-1")
		#expect(review.contains("DIFF:") && review.contains("+built") && review.contains("CRITERIA:\nC1 run: test -f task-1.txt") && review.contains("gate passed") && review.contains("WORKER NOTE:\nworker done"))
		#expect(Base.read(x.root + "/prompt-lead-").contains("PLAN 1:") && Base.read(x.root + "/prompt-lead-").contains("Add task-1.txt and task-2.txt, one task each."))

		let status = x.slybar(["loop", "status"], in: x.root).out
		#expect(status.contains("/app\ton\tworkers 3") && status.contains("plan 1\tTwo files\tclosed\tdone 2"))
		#expect(status.contains("worker\tsonnet\ttask 1\tok\thanded back with a note\ta rung up") && status.contains("reviewer\thaiku\ttask 1\tfail\tC2 model"))
		#expect(status.contains("  worker\thaiku\t2\t2\t0\t60\t10\t") && status.contains("  worker\tsonnet\t1\t1\t1\t30\t5\t"))
		#expect(!status.contains("more, slybar loop runs"))
		let listed = x.slybar(["loop", "runs", "--here"]).out.components(separatedBy: "\n").filter { !$0.isEmpty }
		#expect(listed.first == "project\trole\ttask\tmodel\trung\tstart\tend\toutcome\treason\ttokens in\ttokens out\tcache write\tcache read\ttool calls\tturns" && listed.count == runs.count + 1)
		#expect(listed.contains { $0.hasPrefix("app\tworker\ttask 1\tsonnet\t1\t") && $0.hasSuffix("\tok\thanded back with a note\t30\t5\t0\t20\t1\t3") })
		#expect(x.slybar(["loop", "runs", "--here", "--task", "1"]).out.components(separatedBy: "\n").filter { !$0.isEmpty }.count == runs.filter { $0.task == "1" }.count + 1)
		let json = x.slybar(["loop", "runs", "--plan", "1", "--json"], in: x.root).out.components(separatedBy: "\n").compactMap { Base.parse($0) }
		#expect(json.count == runs.count && json.allSatisfy { $0["project"] as? String == "app" && $0["tokens_in"] as? Int == 30 } && json.filter { $0["role"] as? String == "worker" && $0["task"] as? String == "1" }.map { $0["model"] as? String } == ["haiku", "sonnet"])
		#expect(x.slybar(["loop", "runs", "--task", "x"], in: x.root).code == 2)
		#expect(x.slybar(["loop", "off"]).out.contains("loop: off for app") && x.slybar(["loop", "step"]).out.contains("loop: off"))
	}

	@Test func aUserChangeToTheSpecStopsTheRunningWorkersAndEachTaskIsBriefedAgainAndStartedAgain() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)
		Base.write(x.root + "/hold", "")
		func every() -> [Run] { GraphStore(home, remote: false).map { Roles.runs($0) } ?? [] }
		func ticked(_ done: () -> Bool) {
			var rounds = 0
			while rounds < 360, !done() {
				_ = x.slybar(["loop", "tick"], in: x.root)
				Thread.sleep(forTimeInterval: 0.25)
				rounds += 1
			}
		}
		#expect(x.slybar(["box", "new", "plan", "Two files"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt and task-2.txt, one task each.\n").code == 0)
		ticked { every().filter { $0.role == "worker" && $0.open && Base.alive($0.pid) }.count == 2 }
		#expect(every().filter { $0.role == "worker" && $0.open }.count == 2)
		let changed = x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt and task-2.txt, one task each.\nEach file holds the word built.\n", from: "slyed")
		#expect(changed.code == 0 && changed.out.contains("stale task 1 since revision") && changed.out.contains("stale task 2 since revision"), "\(changed)")
		#expect(x.slybar(["loop", "tick"], in: x.root).code == 0)
		let stopped = every().filter { $0.role == "worker" }
		#expect(stopped.count == 2 && stopped.allSatisfy { !$0.open && $0.outcome == "stale" && $0.reason == "a box this task hangs on changed" })
		#expect(["1", "2"].map { x.slybar(["tasks", "get", $0, "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) } == ["draft", "draft"])
		try? FileManager.default.removeItem(atPath: x.root + "/hold")
		ticked { every().filter { $0.role == "worker" && $0.outcome == "ok" }.count == 2 }
		let again = every().filter { $0.role == "worker" }
		#expect(again.count == 4 && again.filter { $0.outcome == "ok" }.allSatisfy { $0.rung == 0 && !$0.escalated && stopped.map(\.id).contains($0.after) })
		let prompt = Base.read(x.root + "/prompt-worker-1")
		#expect(prompt.contains("changed\tspec 1 since revision") && prompt.contains("+Each file holds the word built."))
	}

	@Test func aLeadHandsAPartThatIsTooLargeToAPlannerWhichMakesAChildPlanTheLeadThenDivides() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)
		replied(x, "lead-divide-1", ["tasks": [task("one", 1)], "parts": [["title": "The second half", "order": "Add task-2.txt on its own"] as Json]])
		replied(x, "planner", ["spec": "Add task-2.txt holding the word built, and nothing else."])
		replied(x, "lead-divide-2", ["tasks": [task("two", 2)], "parts": [] as [Json]])
		func every() -> [Run] { GraphStore(home, remote: false).map { Roles.runs($0) } ?? [] }
		#expect(x.slybar(["box", "new", "plan", "Two files"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt and task-2.txt.\n").code == 0)
		var rounds = 0
		while rounds < 240, every().filter({ $0.role == "lead" && $0.text("mode") == "divide" && $0.outcome == "ok" }).count < 2 {
			_ = x.slybar(["loop", "tick"], in: x.root)
			Thread.sleep(forTimeInterval: 0.25)
			rounds += 1
		}
		let runs = every()
		let graph = try #require(GraphStore(home, remote: false))
		#expect(runs.filter { $0.role == "planner" }.map { $0.plan } == ["2"] && runs.filter { $0.role == "planner" }.first?.outcome == "ok")
		#expect(runs.filter { $0.role == "lead" }.map { $0.plan } == ["1", "2"] && runs.filter { $0.role == "lead" }.allSatisfy { $0.outcome == "ok" })
		#expect(graph.rows("SELECT source_kind || ':' || source || ' ' || rel || ' ' || target_kind || ':' || target FROM edges WHERE rel = 'derived from' AND source_kind = 'plan'").map { $0.text(0) }.sorted() == ["plan:1 derived from architecture:1", "plan:2 derived from architecture:1", "plan:2 derived from plan:1"])
		#expect(Boxes.text(graph, 1, "spec", "2") == "Add task-2.txt holding the word built, and nothing else." && Boxes.latest(graph, 1, "spec", "2")?.who == "planner")
		#expect(Boxes.text(graph, 1, "plan", "2")?.hasPrefix("# The second half") == true)
		let tasks = graph.rows("SELECT source_kind || ':' || source || ' ' || rel || ' ' || target_kind || ':' || target FROM edges WHERE rel = 'planned' ORDER BY seq").map { $0.text(0) }
		#expect(tasks == ["plan:1 planned task:1", "plan:2 planned task:2"])
		let planner = Base.read(x.root + "/prompt-planner-")
		#expect(planner.contains("PLAN 2: # The second half") && planner.contains("Add task-2.txt on its own"))
	}

	@Test func aLocalRungThatDoesNotAnswerStartsNoRunAndSaysWhatTheRoleWaitsOn() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{}"))
		try stubbed(x)
		let local = Roles.rung(spec: "ollama:qwen3.5:9b")
		#expect(local.model == "qwen3.5:9b" && local.spec == "ollama:qwen3.5:9b")
		#expect(Roles.rung(spec: "haiku").model == "haiku" && Roles.rung(spec: "haiku").env["ANTHROPIC_AUTH_TOKEN"] == Base.tools()["ANTHROPIC_AUTH_TOKEN"])
		#expect(x.slybar(["settings", "model.lead", "ollama:qwen3.5:9b,haiku"]).code == 0)
		#expect(x.slybar(["settings", "ollama.address", "http://127.0.0.1:1"]).code == 0)
		#expect(x.slybar(["box", "new", "plan", "Two files"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt.\n").code == 0)
		let ran = x.slybar(["loop", "step"])
		#expect(ran.out.contains("waits: lead on ollama:qwen3.5:9b, ollama at http://127.0.0.1:1 does not answer"), "\(ran)")
		#expect(GraphStore(home, remote: false).map { Roles.runs($0).isEmpty } == true)
		#expect(x.slybar(["loop", "status"], in: x.root).out.contains("lead ollama:qwen3.5:9b>haiku"))
	}

	@Test func anAgentSwitchedOffInTheStoreStartsNoRunAndARuleSwitchedOffIsLeftOutOfTheRunsThatStart() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{}"))
		try stubbed(x)
		#expect(x.slybar(["box", "new", "plan", "Two files"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt.\n").code == 0)
		#expect(x.slybar(["loop", "rule", "put", "house", "--who", "user"], input: "Say hi in every note.\n").code == 0)
		#expect(x.slybar(["loop", "rule", "off", "house"]).code == 0 && x.slybar(["loop", "agent", "off", "lead"]).code == 0)
		let list = x.slybar(["loop", "agent", "list"]).out
		#expect(list.contains("lead\t") && list.components(separatedBy: "\n").first { $0.hasPrefix("lead\t") }?.hasSuffix("\toff") == true && list.components(separatedBy: "\n").first { $0.hasPrefix("worker\t") }?.hasSuffix("\ton") == true)
		let waiting = x.slybar(["loop", "step"])
		#expect(waiting.out.contains("waits: lead is switched off in the store"), "\(waiting)")
		#expect(GraphStore(home, remote: false).map { Roles.runs($0).isEmpty } == true)
		#expect(x.slybar(["loop", "agent", "on", "lead"]).code == 0)
		let started = x.slybar(["loop", "step"])
		#expect(started.out.contains("lead: haiku started for plan 1"), "\(started)")
		for _ in 0..<300 {
			guard Base.run("/usr/bin/pgrep", ["-f", x.root + "/fake-claude.sh"]).code == 0 else { break }
			Thread.sleep(forTimeInterval: 0.1)
		}
		#expect(Base.read(x.root + "/flags.log").components(separatedBy: "\n").filter { !$0.isEmpty } == ["lead|project|"])
	}

	@Test func aRunPastItsCapIsStoppedThenKilledAfterTheGraceAndGoesBackToTheLeadAsAnEnvironmentFailureThenAModelFailure() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)
		replied(x, "lead-divide-1", ["tasks": [task("one", 1)], "parts": [] as [Json]])
		Base.write(x.root + "/hold", "")
		Base.write(x.root + "/deaf", "")
		func every() -> [Run] { GraphStore(home, remote: false).map { Roles.runs($0) } ?? [] }
		#expect(x.slybar(["settings", "timeout.worker", "0.005"]).code == 0 && x.slybar(["settings", "timeout.grace", "0.3"]).code == 0)
		#expect(x.slybar(["box", "new", "plan", "One file"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt.\n").code == 0)
		var said = ""
		var rounds = 0
		while rounds < 480, every().filter({ $0.role == "worker" }).count < 3 {
			said += x.slybar(["loop", "step"]).out
			Thread.sleep(forTimeInterval: 0.25)
			rounds += 1
		}
		let workers = every().filter { $0.role == "worker" }
		#expect(workers.count >= 3, "after \(rounds) rounds: \(said)")
		let first = workers[0]
		#expect(first.outcome == "timeout" && first.causes == ["environment"] && first.reason == "stopped past its cap of 0.005 minutes" && !Base.alive(first.pid))
		#expect(!first.text("stopped").isEmpty && (Roles.moment(first.end)?.timeIntervalSince(Roles.moment(first.text("stopped")) ?? Date()) ?? 0) >= 0.3)
		#expect(said.contains("is past its cap of 0.005 minutes, stopped") && said.contains("did not stop within 0.3 s, killed"))
		#expect(workers[1].outcome == "timeout" && workers[1].causes == ["model"] && workers[1].rung == 0 && !workers[1].escalated)
		#expect(workers[2].rung == 1 && workers[2].escalated && workers[2].model == "sonnet")
		let leads = every().filter { $0.role == "lead" && $0.text("mode") == "revise" }
		#expect(leads.count >= 2 && leads[0].after == first.id && leads[1].after == workers[1].id)
		#expect(Base.read(x.root + "/prompt-lead-1").contains("timeout fail model the worker run on haiku was stopped past its cap of 0.005 minutes"))
		let status = x.slybar(["loop", "status"], in: x.root).out
		#expect(status.contains("caps\tminutes planner 10, lead 10, tester 10, worker 0.005, reviewer 15\tgrace 0.3 s\tsend backs 5\tdaily runs off") && status.contains("  task 1\t") && status.contains("sent back 2 of 5"))
		#expect(status.contains("\tworker\thaiku\ttask 1\ttimeout\tstopped past its cap of 0.005 minutes"))
	}

	@Test func aServeRefusedTwiceForTheSameReasonGoesBackToTheLeadWithTheRefusalAndATaskSentBackTooOftenIsBlockedWithAQuestion() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)
		replied(x, "lead-divide-1", ["tasks": [task("one", 1), task("two", 2), task("three", 3)], "parts": [] as [Json]])
		for marker in ["passes", "stray-1", "late-2"] { Base.write(x.root + "/" + marker, "") }
		func every() -> [Run] { GraphStore(home, remote: false).map { Roles.runs($0) } ?? [] }
		func states() -> [String] { ["1", "2", "3"].map { x.slybar(["tasks", "get", $0, "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) } }
		#expect(x.slybar(["settings", "loop.sendbacks", "1"]).code == 0)
		#expect(x.slybar(["box", "new", "plan", "Three files"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt, task-2.txt and task-3.txt.\n").code == 0)
		let said = driven(x) { states() == ["blocked", "blocked", "done"] }
		#expect(states() == ["blocked", "blocked", "done"], "\(said)")
		#expect(said.components(separatedBy: "task 1: serve refused, tried again at the next step").count - 1 == 2 && said.components(separatedBy: "task 2: serve refused, tried again at the next step").count - 1 == 2)
		#expect(said.contains("task 1: serve refused twice for the same reason, back to the lead with the cause change needed elsewhere") && said.contains("task 2: serve refused twice for the same reason, back to the lead with the cause code"))
		let runs = every()
		func of(_ role: String, _ task: String) -> [Run] { runs.filter { $0.role == role && $0.task == task } }
		let reviewed = of("reviewer", "1")
		#expect(reviewed.count == 2 && reviewed.allSatisfy { $0.outcome == "fail" && $0.causes == ["change needed elsewhere"] && $0.criteria.last?["id"] as? String == "serve" && ($0.criteria.last?["note"] as? String)?.contains("commits files outside the scope") == true })
		#expect(of("reviewer", "2").allSatisfy { $0.outcome == "fail" && $0.causes == ["code"] && ($0.criteria.last?["note"] as? String)?.contains("the gate is stale") == true } && of("reviewer", "2").count == 2)
		#expect(of("reviewer", "3").map { $0.outcome } == ["pass"] && of("lead", "3").isEmpty)
		#expect(of("lead", "1").count == 1 && of("lead", "2").count == 1 && of("lead", "1").first?.text("mode") == "revise" && of("lead", "1").first?.after == reviewed.first?.id)
		let brief = Base.read(x.root + "/prompt-lead-1")
		#expect(brief.contains("REVIEWER RESULT:\nC1 pass") && brief.contains("serve fail change needed elsewhere task 1:") && brief.contains("commits files outside the scope") && brief.contains("stray-1.txt"))
		#expect(Base.read(x.root + "/prompt-lead-2").contains("serve fail code task 2: the gate is stale"))
		let store = try #require(Store(x.root + "/store/slycbar.db"))
		let asked = store.rows("SELECT task_id, label, shape, text, summary FROM questions ORDER BY task_id").map { "\($0.int(0)) \($0.text(1)) \($0.text(2))" }
		#expect(asked == ["1 Q1 text", "2 Q2 text"])
		let questions = store.rows("SELECT text FROM questions ORDER BY task_id").map { $0.text(0) }
		#expect(questions[0].contains("went back to the lead 1 times and still fails: serve failed 2 times (change needed elsewhere 2).") && questions[1].contains("serve failed 2 times (code 2).") && questions[0].contains("Make one"))
		let status = x.slybar(["loop", "status"], in: x.root).out
		#expect(status.contains("  task 1\tblocked\tsent back 0 of 1, 1 in all") && status.contains("  task 2\tblocked\tsent back 0 of 1, 1 in all") && status.contains("  task 3\tland\tsent back 0 of 1\n"))
		#expect(status.contains("task 1 is blocked, Q1 waits for an answer from the user"))
		#expect(x.slybar(["tasks", "answer", "1", "Q1", "the scope is wrong, widen it"]).code == 0)
		#expect(x.slybar(["tasks", "get", "1", "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "draft")
		#expect(x.slybar(["loop", "status"], in: x.root).out.contains("  task 1\trevise\tsent back 0 of 1, 1 in all"))
	}

	@Test func aDailyCeilingOfRunsStopsNewRunsAndStatusSaysWhenTheyStartAgain() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)
		func every() -> [Run] { GraphStore(home, remote: false).map { Roles.runs($0) } ?? [] }
		#expect(x.slybar(["settings", "loop.runs", "2"]).code == 0)
		#expect(x.slybar(["box", "new", "plan", "Two files"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt and task-2.txt.\n").code == 0)
		let said = driven(x, 8) { false }
		#expect(every().count == 2, "\(every().map { $0.role })")
		#expect(every().map { $0.role } == ["lead", "tester"])
		let iso = ISO8601DateFormatter()
		iso.timeZone = .current
		let next = iso.string(from: Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date())
		#expect(said.contains("waits: the daily ceiling of 2 runs is reached with 2 started today, runs start again from " + next))
		let status = x.slybar(["loop", "status"], in: x.root).out
		#expect(status.contains("\tdaily runs 2 of 2") && status.contains("waits\n  the daily ceiling of 2 runs is reached with 2 started today, runs start again from " + next))
		#expect(x.slybar(["settings", "loop.runs", "0"]).code == 0)
		driven(x, 3) { false }
		#expect(every().count > 2)
		#expect(x.slybar(["loop", "status"], in: x.root).out.contains("\tdaily runs off, \(every().count) today"))
	}

	@Test func aServedTaskWaitsForAPushOfMainTheLoopFetchesAtMostOnceAMinuteAndLandsOnItsOwnWhenTheRemoteMainMoved() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)
		replied(x, "lead-divide-1", ["tasks": [task("one", 1)], "parts": [] as [Json]])
		Base.write(x.root + "/passes", "")
		let before = x.git(x.root + "/origin", ["rev-parse", "main"])
		#expect(x.slybar(["box", "new", "plan", "One file"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt.\n").code == 0)
		func field(_ key: String) -> String { x.slybar(["tasks", "get", "1", key]).out.trimmingCharacters(in: .whitespacesAndNewlines) }
		let said = driven(x) { field("status") == "done" }
		#expect(field("status") == "done" && field("tree") == "feat/1-one")
		#expect(said.contains("waits: task 1 is served and waits for a push of main to origin/main by the user: the loop does not push"), "\(said)")
		#expect(x.slybar(["loop", "status"], in: x.root).out.contains("plan 1\tOne file\tclosed\tdone 1") && x.slybar(["loop", "status"], in: x.root).out.contains("  task 1\tland\t"))
		let first = driven(x, 1) { false }
		#expect(first.contains("waits: task 1 is served and waits for a push of main to origin/main by the user: the loop does not push") && !first.contains("main pushed"))
		#expect(x.git(x.root + "/origin", ["rev-parse", "main"]) == before && field("tree") == "feat/1-one")
		x.git(x.app, ["push", "-q", x.root + "/origin", "main"])
		#expect(x.git(x.root + "/origin", ["rev-parse", "main"]) == x.git(x.app, ["rev-parse", "main"]) && x.git(x.app, ["rev-parse", "origin/main"]) == before)
		let throttled = driven(x, 1) { false }
		#expect(!throttled.contains("done and landed") && field("tree") == "feat/1-one" && x.git(x.app, ["rev-parse", "origin/main"]) == before, "\(throttled)")
		x.git(x.app, ["fetch", "-q", "origin"])
		let ready = x.slybar(["loop", "status"], in: x.root).out
		#expect(ready.contains("task 1: feat/1-one is on origin/main, it is landed at the next step") && !ready.contains("land refused"), "\(ready)")
		let landed = driven(x, 1) { false }
		#expect(landed.contains("task 1: done and landed"), "\(landed)")
		#expect(field("tree") == "" && field("status") == "done")
		let commits = field("commits")
		#expect(commits != "[]" && x.slybar(["tasks", "show", "1"]).out.contains("  commits: " + commits) && commits.dropFirst().dropLast().split(separator: ",").allSatisfy { x.slybar(["tasks", "show", "1"]).out.contains("  " + $0.trimmingCharacters(in: .whitespaces).prefix(9) + "\t") })
		#expect(x.git(x.app, ["branch", "--list", "feat/1-one"]).isEmpty && x.git(x.root + "/origin", ["branch", "--list", "feat/1-one"]).isEmpty)
		#expect(x.git(x.root + "/origin", ["rev-parse", "main"]) == x.git(x.app, ["rev-parse", "main"]))
		let after = x.slybar(["loop", "status"], in: x.root).out
		#expect(after.contains("  task 1\tdone\t") && !after.contains("waits for feat/1-one"))
	}

	@Test func aProjectWhoseFactsSayNothingIsPushedKeepsDoneThroughServe() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\", \"local\": true}"))
		try stubbed(x)
		replied(x, "lead-divide-1", ["tasks": [task("one", 1)], "parts": [] as [Json]])
		Base.write(x.root + "/passes", "")
		#expect(x.slybar(["box", "new", "plan", "One file"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt.\n").code == 0)
		func field(_ key: String) -> String { x.slybar(["tasks", "get", "1", key]).out.trimmingCharacters(in: .whitespacesAndNewlines) }
		driven(x) { field("status") == "done" }
		x.git(x.app, ["push", "-q", "origin", "main"])
		let more = driven(x, 2) { false }
		#expect(field("status") == "done" && field("tree") == "feat/1-one" && !more.contains("land"))
		#expect(x.slybar(["loop", "status"], in: x.root).out.contains("  task 1\tdone\t"))
	}

	@Test func aProjectWithNoRemoteNeverServesSoTheLoopSendsTheTaskBackAndBlocksItWithAQuestion() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\", \"local\": true}"))
		x.git(x.app, ["remote", "remove", "origin"])
		try stubbed(x)
		replied(x, "lead-divide-1", ["tasks": [task("one", 1)], "parts": [] as [Json]])
		Base.write(x.root + "/passes", "")
		#expect(x.slybar(["settings", "loop.sendbacks", "1"]).code == 0)
		#expect(x.slybar(["box", "new", "plan", "One file"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt.\n").code == 0)
		func field(_ key: String) -> String { x.slybar(["tasks", "get", "1", key]).out.trimmingCharacters(in: .whitespacesAndNewlines) }
		let said = driven(x) { field("status") == "blocked" }
		#expect(said.contains("origin/main does not merge into main"), "\(said)")
		#expect(field("status") == "blocked")
	}

	@Test func aWorkerThatHandsBackPartialGoesToTheLeadNotTheReviewerAndTwiceIsAskedOfTheUser() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)
		replied(x, "lead-divide-1", ["tasks": [task("one", 1)], "parts": [] as [Json]])
		Base.write(x.root + "/partial-1", "")
		#expect(x.slybar(["box", "new", "plan", "One file"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt.\n").code == 0)
		func field(_ key: String) -> String { x.slybar(["tasks", "get", "1", key]).out.trimmingCharacters(in: .whitespacesAndNewlines) }
		let said = driven(x) { field("status") == "blocked" }
		#expect(field("status") == "blocked" && said.contains("task 1: stopped twice on handed back partial, blocked, Q1 is asked of the user"), "\(said)")
		let runs = GraphStore(home, remote: false).map { Roles.runs($0) } ?? []
		#expect(runs.filter { $0.role == "reviewer" }.isEmpty)
		#expect(runs.filter { $0.role == "worker" }.map(\.outcome) == ["partial", "partial"])
		#expect(Base.read(x.root + "/prompt-lead-1").contains("the worker handed back partial"))
	}

	@Test func aWorkerThatHandsBackWithNothingCommittedIsNotReviewedAndTheSameStopTwiceIsAskedOfTheUser() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)
		replied(x, "lead-divide-1", ["tasks": [task("one", 1)], "parts": [] as [Json]])
		Base.write(x.root + "/empty-1", "")
		#expect(x.slybar(["box", "new", "plan", "One file"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt.\n").code == 0)
		func field(_ key: String) -> String { x.slybar(["tasks", "get", "1", key]).out.trimmingCharacters(in: .whitespacesAndNewlines) }
		let said = driven(x) { field("status") == "blocked" }
		#expect(field("status") == "blocked" && said.contains("task 1: stopped twice on nothing committed, blocked, Q1 is asked of the user"), "\(said)")
		let runs = GraphStore(home, remote: false).map { Roles.runs($0) } ?? []
		#expect(runs.filter { $0.role == "reviewer" }.isEmpty)
		#expect(runs.filter { $0.role == "worker" }.map(\.outcome) == ["empty", "empty"] && runs.filter { $0.role == "worker" }.allSatisfy { $0.reason.contains("nothing committed") })
		#expect(runs.filter { $0.role == "lead" && $0.text("mode") == "revise" }.count == 1)
		#expect(Base.read(x.root + "/prompt-lead-1").contains("the worker handed back with nothing committed"))
		let store = try #require(Store(x.root + "/store/slycbar.db"))
		#expect(store.rows("SELECT text FROM questions WHERE task_id = 1").first?.text(0).contains("nothing committed") == true)
	}

	@Test func aReviewFailedWithTheCauseCriteriaSendsOnlyTheFailedCriteriaToTheTesterAndTheWorkerIsNotRunAgainAndACriterionFailingTwiceIsDropped() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)
		replied(x, "lead-divide-1", ["tasks": [task("one", 1), task("two", 2)], "parts": [] as [Json]])
		let failing: Json = ["criteria": [["id": "C1", "pass": true, "note": "exit 0"] as Json, ["id": "C2", "pass": false, "cause": "criteria", "note": "the confirm names no file"] as Json]]
		replied(x, "reviewer-1-1", failing)
		replied(x, "reviewer-2-1", failing)
		replied(x, "reviewer-1-2", ["criteria": [["id": "C2", "pass": true, "note": "task-1.txt is added"] as Json]])
		replied(x, "reviewer-2-2", ["criteria": [["id": "C2", "pass": false, "cause": "criteria", "note": "still names no file"] as Json]])
		replied(x, "tester-replace-1", ["criteria": [["id": "C2", "confirm": "the diff of the task's commits against its base adds task-1.txt"] as Json]])
		replied(x, "tester-replace-2", ["criteria": [["id": "C2", "confirm": "the diff of the task's commits against its base adds task-2.txt"] as Json]])
		func every() -> [Run] { GraphStore(home, remote: false).map { Roles.runs($0) } ?? [] }
		func states() -> [String] { ["1", "2"].map { x.slybar(["tasks", "get", $0, "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) } }
		#expect(x.slybar(["box", "new", "plan", "Two files"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt and task-2.txt.\n").code == 0)
		let said = driven(x) { states() == ["done", "done"] }
		#expect(states() == ["done", "done"], "\(said)\n\(x.slybar(["loop", "status"], in: x.root).out)")
		let runs = every()
		func of(_ role: String, _ task: String) -> [Run] { runs.filter { $0.role == role && $0.task == task } }
		#expect(of("worker", "1").count == 1 && of("worker", "2").count == 1 && runs.filter { $0.role == "lead" }.map { $0.text("mode") } == ["divide"])
		#expect(of("tester", "1").map { $0.text("mode") } == ["criteria", "replace"] && of("tester", "2").map { $0.text("mode") } == ["criteria", "replace"])
		#expect(of("tester", "1").last?.after == of("reviewer", "1").first?.id && of("reviewer", "1").last?.after == of("tester", "1").last?.id)
		#expect(of("tester", "1").last?.attrs["replaced"] as? [String] == ["C2"] && of("tester", "1").last?.attrs["dropped"] as? [String] == [])
		#expect(of("reviewer", "1").map { $0.outcome } == ["fail", "pass"] && of("reviewer", "1").map { $0.criteria.count } == [2, 1] && of("reviewer", "1").last?.text("head") == of("reviewer", "1").first?.text("head"))
		#expect(of("reviewer", "2").map { $0.outcome } == ["fail", "pass"] && of("reviewer", "2").last?.reason.contains("C2 dropped after failing twice with the cause criteria") == true)
		let replacing = Base.read(x.root + "/prompt-tester-1")
		#expect(replacing.contains("You replace the criteria") && replacing.contains("FAILED CRITERIA:\nC2 confirm: the diff adds one file\n    reviewer: the confirm names no file") && !(replacing.components(separatedBy: "FAILED CRITERIA:\n").last ?? "").contains("C1"))
		let rechecking = Base.read(x.root + "/prompt-reviewer-1")
		#expect(rechecking.contains("CRITERIA, replacing failed ones; the others passed on this same commit and are not judged again:\nC2 confirm: the diff of the task's commits against its base adds task-1.txt") && !(rechecking.components(separatedBy: "CRITERIA, replacing").last?.components(separatedBy: "WORKER NOTE:").first ?? "").contains("C1"))
		let shown = x.slybar(["tasks", "show", "2"]).out
		let kept = (shown.components(separatedBy: "## Criteria\t").last ?? "").components(separatedBy: "\n  ## ").first ?? ""
		#expect(kept.contains("C1 run: test -f task-1.txt") && !kept.contains("C2"), "\(kept)")
		#expect(shown.contains("## Criteria dropped\tloop") && shown.contains("C2 failed twice with the cause criteria and is dropped, not rewritten again: still names no file"))
		#expect(said.contains("task 2: C2 failed twice with the cause criteria, dropped and noted on the task") && !said.contains("went back to the lead"))
		#expect(x.slybar(["loop", "status"], in: x.root).out.contains("  1 more, slybar loop runs --here lists them"))
		let words = Roles.defaults("tester") + Loop.testing
		#expect(["git status", "git diff HEAD", "fixed line number", "literal input", "exact number of tests", "diff of the task's commits against its base"].allSatisfy { words.contains($0) })
	}

	@Test func aPlanWhoseTasksCameFromThePlannerGetsOneLeadRunThatWritesTheLookMergesAndSplitsAndThePlannerRunIsRecorded() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)
		let drawn = Base.text(["title": "Three files", "spec": "Add the three files so that each one stands alone.", "tasks": [x.entry("a"), x.entry("b"), x.entry("c")]] as Json)
		let session = UUID().uuidString.lowercased()
		let folder = x.root + "/claude/projects/" + x.checkout.map { $0 == "/" || $0 == "." ? "-" : String($0) }.joined()
		try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		let used = Base.text(["type": "assistant", "message": ["role": "assistant", "content": [["type": "tool_use", "id": "t1", "name": "Bash", "input": [:] as Json] as Json]] as Json] as Json)
		Base.write(folder + "/" + session + ".jsonl", used + "\n" + used + "\n")
		Base.write(x.root + "/reply-plan", Base.text(["result": "Here is the plan.\n" + drawn + "\nDone.", "usage": ["input_tokens": 7, "output_tokens": 3] as Json, "num_turns": 2, "session_id": session] as Json))
		let made = x.slybar(["tasks", "plan", "three", "files"])
		#expect(made.code == 0 && made.out.contains("task 3\tc"), "\(made)")
		let store = try #require(Store(x.root + "/store/slycbar.db"))
		let review = try #require(store.rows("SELECT id FROM reviews WHERE plan_id = 1").first?.int(0))
		var sheet = Review.read(store, review)
		sheet["changes"] = (sheet["changes"] as? [Json] ?? []).map { $0.merging(["status": "accepted"]) { $1 } }
		Review.write(store, review, sheet)
		replied(x, "lead-check", ["tasks": [["task": 1, "look": "slybar index find take, a.txt and b.txt belong together"] as Json, ["task": 3, "look": "slybar index find take, Sources/Core/Tasks.swift", "scope": ["c.txt", "c-more.txt"]] as Json], "add": [task("d", 4)], "merge": [["into": 1, "from": 2] as Json], "note": "b is folded into a, c keeps a wider scope and d is split off c"] as Json)
		func every() -> [Run] { GraphStore(home, remote: false).map { Roles.runs($0) } ?? [] }
		#expect(x.slybar(["loop", "on"]).code == 0)
		driven(x, 6) { every().contains { $0.role == "lead" && $0.outcome == "ok" } && every().contains { $0.role == "tester" } }
		let runs = every()
		let leads = runs.filter { $0.role == "lead" }
		#expect(leads.count == 1 && leads[0].text("mode") == "check" && leads[0].outcome == "ok" && leads[0].task.isEmpty && leads[0].plan == "1", "\(leads.map { $0.outcome + $0.reason })")
		#expect(leads[0].attrs["tasks"] as? [Int] == [1, 3, 4] && leads[0].attrs["merged"] as? [Int] == [2] && leads[0].attrs["added"] as? [Int] == [4])
		let prompt = Base.read(x.root + "/prompt-lead-1")
		#expect(prompt.contains("You check the division of one plan") && prompt.contains("PLAN 1:") && prompt.contains("TASK:\n") && prompt.contains("Make a") && prompt.contains("Make b") && prompt.contains("Make c"))
		let planner = runs.filter { $0.role == "planner" }
		#expect(planner.count == 1 && planner[0].plan == "1" && planner[0].outcome == "ok" && planner[0].text("mode") == "draft" && !planner[0].open && planner[0].number("tokens_in") == 7 && planner[0].number("tokens_out") == 3 && planner[0].number("turns") == 2 && planner[0].number("tool_calls") == 2 && planner[0].log == folder + "/" + session + ".jsonl")
		let graph = try #require(GraphStore(home, remote: false))
		#expect(graph.rows("SELECT target FROM edges WHERE source_kind = 'plan' AND source = '1' AND rel = 'planned' ORDER BY target").map { $0.text(0) } == ["1", "3", "4"])
		let one = x.slybar(["tasks", "show", "1"]).out
		#expect(one.contains("## Look\tlead") && one.contains("a.txt and b.txt belong together") && one.contains("## Merged\tlead") && one.contains("  scope: [a.txt, b.txt]"), "\(one)")
		#expect(x.slybar(["tasks", "show", "3"]).out.contains("  scope: [c.txt, c-more.txt]") && x.slybar(["tasks", "show", "3"]).out.contains("## Look\tlead"))
		#expect(x.slybar(["tasks", "show", "4"]).out.contains("## Look\tlead") && x.slybar(["tasks", "show", "2"]).out.contains("folded into task 1 by the lead, no longer a task of plan 1"))
		#expect(runs.filter { $0.role == "tester" }.allSatisfy { ["1", "3", "4"].contains($0.task) } && runs.filter { $0.role == "tester" }.first?.after == leads[0].id)
		let listed = x.slybar(["loop", "runs", "--here", "--plan", "1"]).out
		#expect(listed.contains("app\tplanner\tplan 1\t") && listed.contains("\t7\t3\t0\t0\t2\t2"))
	}

	@Test func aServedTaskIsPushedByTheLoopOnlyWhenTheProjectSwitchedItOnAndTheMergeCommitIsALandedCommitOfThePlan() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\", \"push\": true}"))
		try stubbed(x)
		replied(x, "lead-divide-1", ["tasks": [task("one", 1)], "parts": [] as [Json]])
		Base.write(x.root + "/passes", "")
		Base.write(x.root + "/hold", "")
		func field(_ key: String) -> String { x.slybar(["tasks", "get", "1", key]).out.trimmingCharacters(in: .whitespacesAndNewlines) }
		func every() -> [Run] { GraphStore(home, remote: false).map { Roles.runs($0) } ?? [] }
		#expect(x.slybar(["box", "new", "plan", "One file"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt.\n").code == 0)
		var rounds = 0
		while rounds < 240, every().filter({ $0.role == "worker" && $0.open && Base.alive($0.pid) }).isEmpty {
			_ = x.slybar(["loop", "step"])
			Thread.sleep(forTimeInterval: 0.25)
			rounds += 1
		}
		x.commit(x.app, "other.txt")
		x.git(x.app, ["update-ref", "refs/slyed/not-a-run", "HEAD"])
		try? FileManager.default.removeItem(atPath: x.root + "/hold")
		let said = driven(x) { field("status") == "done" }
		#expect(field("status") == "done" && said.contains("task 1: reviewed and passed, served"), "\(said)")
		let merge = x.git(x.app, ["rev-parse", "main"])
		#expect(x.git(x.app, ["rev-list", "--parents", "-n", "1", merge]).split(separator: " ").count == 3)
		let graph = try #require(GraphStore(home, remote: false))
		let landed = graph.rows("SELECT target FROM edges WHERE source_kind = 'plan' AND source = '1' AND rel = 'landed in' AND target_kind = 'commit'").map { $0.text(0) }
		#expect(landed.contains(merge) && landed.count == Set(landed).count && landed.count >= 2, "\(landed)")
		#expect(x.slybar(["loop", "status"], in: x.root).out.contains("landed ") && x.slybar(["loop", "status"], in: x.root).out.contains(String(merge.prefix(9))))
		#expect(x.git(x.app, ["for-each-ref", "--format=%(refname)", "refs/slyed"]) == "refs/slyed/not-a-run")
		#expect(field("tree") == "feat/1-one" && x.git(x.root + "/origin", ["rev-parse", "main"]) != merge)
		let pushed = driven(x, 1) { false }
		#expect(pushed.contains("task 1: main pushed to origin") && pushed.contains("task 1: done and landed"), "\(pushed)")
		#expect(x.git(x.root + "/origin", ["rev-parse", "main"]) == merge && field("tree") == "" && field("status") == "done")
		#expect(x.git(x.app, ["branch", "--list", "feat/1-one"]).isEmpty && x.git(x.root + "/origin", ["branch", "--list", "feat/1-one"]).isEmpty)
	}

	@Test func theProcessReviewOfAPlanStartsInTheBackgroundWhenTheLastTaskOfALoopRunPlanIsDoneAndLanded() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			Base.run("/usr/bin/pkill", ["-f", x.root + "/fake-claude.sh"])
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)
		replied(x, "lead-divide-1", ["tasks": [task("one", 1), task("two", 2)], "parts": [] as [Json]])
		Base.write(x.root + "/passes", "")
		func states() -> [String] { ["1", "2"].map { x.slybar(["tasks", "get", $0, "status"]).out.trimmingCharacters(in: .whitespacesAndNewlines) } }
		func started() -> [String] { (Store(x.root + "/store/slycbar.db")?.rows("SELECT name FROM feeds WHERE name LIKE 'process.%.started' ORDER BY name") ?? []).map { $0.text(0) } }
		#expect(x.slybar(["box", "new", "plan", "Two files"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add task-1.txt and task-2.txt.\n").code == 0)
		driven(x) { states() == ["done", "done"] }
		#expect(states() == ["done", "done"])
		#expect(started().filter { $0.hasPrefix("process.plan") }.isEmpty, "\(started())")
		x.git(x.app, ["push", "-q", "origin", "main"])
		x.git(x.app, ["fetch", "-q", "origin"])
		driven(x, 2) { false }
		#expect(x.slybar(["tasks", "get", "1", "tree"]).out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && x.slybar(["tasks", "get", "2", "tree"]).out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
		#expect(started().filter { $0.hasPrefix("process.plan") } == ["process.plan.1.started"], "\(started())")
	}
}

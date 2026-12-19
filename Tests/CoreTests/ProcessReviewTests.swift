import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

private let worker = "Read every file you will edit in full before the first edit"

private func stubbed(_ x: Served) throws {
	let script = #"""
	#!/bin/sh
	ROOT='\#(x.root)'
	echo "$*" >> "$ROOT/calls.log"
	cat > "$ROOT/prompt"
	pick() { sed -n "s/^\([0-9][0-9]*\)[[:space:]]*\[\([a-z0-9]*\)\] $1.*/\1 \2/p" "$ROOT/prompt" | head -1; }
	wrong=""; missing=""; weak=""
	add() { eval "v=\$$1"; if [ -n "$v" ]; then eval "$1=\"\$v,\$2\""; else eval "$1=\"\$2\""; fi; }
	set -- $(pick "missing file: Read"); [ -n "$1" ] && add wrong "{\"run\":\"$2\",\"line\":$1,\"what\":\"read a path that does not exist before it looked for it\"}"
	[ -n "$1" ] && add wrong "{\"run\":\"s1\",\"line\":9999,\"what\":\"cites nothing\"}"
	set -- $(pick "criterion C1 failed"); [ -n "$1" ] && add missing "{\"run\":\"$2\",\"line\":$1,\"kind\":\"fact\",\"name\":\"where first.txt belongs\",\"words\":\"\",\"q\":\"Where does first.txt live in this repo\",\"a\":\"In Sources, not in the repo root.\"}"
	set -- $(pick "criterion C1 failed"); [ -n "$1" ] && add missing "{\"run\":\"$2\",\"line\":$1,\"kind\":\"tool\",\"name\":\"slybar index find\",\"words\":\"index symbols code search\",\"q\":\"\",\"a\":\"\"}"
	set -- $(pick "build error: just build"); [ -n "$1" ] && add missing "{\"run\":\"$2\",\"line\":$1,\"kind\":\"tool\",\"name\":\"a tool nobody lacked\",\"words\":\"\",\"q\":\"\",\"a\":\"\"}"
	set -- $(pick "criterion C1 failed"); [ -n "$1" ] && add weak "{\"run\":\"$2\",\"line\":$1,\"target\":\"definition\",\"role\":\"worker\",\"was\":\"\#(worker)\",\"add\":\"\#(worker), and find a symbol with slybar index find, never by guessing its path\"}"
	[ -n "$1" ] && add weak "{\"run\":\"$2\",\"line\":$1,\"target\":\"definition\",\"role\":\"worker\",\"was\":\"a passage that is not there\",\"add\":\"x\"}"
	body="{\"wrong\": [$wrong], \"missing\": [$missing], \"weak\": [$weak]}"
	escaped=$(printf '%s' "$body" | sed 's/\\/\\\\/g; s/"/\\"/g')
	echo "{\"type\":\"result\",\"is_error\":false,\"num_turns\":1,\"result\":\"Here is the review. $escaped\",\"usage\":{\"input_tokens\":5,\"cache_creation_input_tokens\":20,\"cache_read_input_tokens\":30,\"output_tokens\":7}}"
	"""#
	Base.write(x.root + "/fake-claude.sh", script + "\n")
	try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: x.root + "/fake-claude.sh")
}

private func fixture(_ x: Served, _ session: String) throws {
	let stamped = ISO8601DateFormatter()
	stamped.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
	let now = stamped.string(from: Date())
	var n = 0
	func use(_ name: String, _ input: Json) -> String {
		n += 1
		return Base.text(["type": "assistant", "timestamp": now, "message": ["id": "m\(n)", "usage": ["input_tokens": 10, "output_tokens": 5], "content": [["type": "tool_use", "id": "t\(n)", "name": name, "input": input] as Json]] as Json] as Json)
	}
	func result(_ text: String, error: Bool = false) -> String {
		Base.text(["type": "user", "timestamp": now, "message": ["content": [["type": "tool_result", "tool_use_id": "t\(n)", "is_error": error, "content": text] as Json]] as Json] as Json)
	}
	let said = { (text: String) in Base.text(["type": "user", "timestamp": now, "message": ["role": "user", "content": text] as Json] as Json) }
	let lines = [
		said("please add the first file to the repo and name it first.txt"),
		use("Read", ["file_path": "/nowhere/Missing.swift"]), result("File does not exist.", error: true),
		use("Read", ["file_path": "/nowhere/first.txt"]), result("one line"),
		use("Grep", ["pattern": "firstFile", "path": "."]), result("No files found"),
		use("Grep", ["pattern": "first", "path": "."]), result("first.txt"),
		use("Bash", ["command": "rm -rf build"]), result("Permission to use Bash with command rm -rf build has been denied.", error: true),
		said("no, that is not what I asked, the file belongs in Sources and not in the repo root"),
		use("Edit", ["file_path": "/nowhere/Sources/first.txt"]), result("edited"),
		use("Bash", ["command": "swift test"]), result("Exit code 1\nerror: cannot find 'x' in scope", error: true),
		use("Bash", ["command": "swift test"]), result("Test run with 3 tests passed"),
	]
	let project = x.root + "/claude/projects/" + x.checkout.map { $0 == "/" || $0 == "." ? "-" : String($0) }.joined()
	try FileManager.default.createDirectory(atPath: project, withIntermediateDirectories: true)
	Base.write(project + "/" + session + ".jsonl", lines.joined(separator: "\n") + "\n")
	let log = [
		Base.text(["type": "assistant", "message": ["id": "w1", "content": [["type": "tool_use", "id": "b1", "name": "Bash", "input": ["command": "just build"]] as Json]] as Json] as Json),
		Base.text(["type": "user", "message": ["content": [["type": "tool_result", "tool_use_id": "b1", "is_error": true, "content": "Exit code 1\nerror: cannot find 'y' in scope"] as Json]] as Json] as Json),
	]
	Base.write(x.root + "/worker.log", log.joined(separator: "\n") + "\n")
}

private func memory(_ x: Served) -> [(String, String)] {
	(Store(x.root + "/store/slycbar.db")?.rows("SELECT q, status FROM memory_candidates ORDER BY id") ?? []).map { ($0.text(0), $0.text(1)) }
}

@Suite(.serialized) struct ProcessReviewTests {
	@Test func aClosedTaskIsReviewedFromItsTrailAndTheResultIsStoredAndAProposedDefinitionWaitsForTheUser() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		try stubbed(x)
		#expect(x.slybar(["project", "on", "scout"]).code == 0)
		#expect(x.slybar(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]).code == 0)
		#expect(x.slybar(["tasks", "put", "1", "status", "doing"]).code == 0)
		let session = UUID().uuidString.lowercased()
		#expect(x.slybar(["tasks", "put", "1", "session", session]).code == 0)
		try fixture(x, session)
		let seeded = try #require(Store(x.root + "/store/slycbar.db"))
		seeded.exec("INSERT INTO scout_items (key, source, kind, title, url, link, image, score, description, language, topics, readme, hash, mark, note, first_seen, last_seen) VALUES ('a/indexer', 's', 'repo', 'a/indexer', 'https://github.com/a/indexer', '', '', 1200, 'index symbols for code search across a repo', 'Swift', '', '', '', '', '', '', '')")
		#expect(x.slybar(["box", "new", "plan", "Two files"]).code == 0)
		let seed = x.slybar(["loop", "agent", "list"])
		#expect(seed.code == 0 && seed.out.contains("worker\t"), "\(seed)")
		let was = x.slybar(["loop", "agent", "show", "worker"]).out
		let before = x.slybar(["loop", "agent", "list"]).out

		let graph = try #require(GraphStore(home, remote: false))
		let project = try #require(seeded.rows("SELECT id FROM projects WHERE root = ?", [x.checkout]).first?.int(0))
		let definition = try #require(Boxes.latest(graph, project, "agent", "worker")?.rev)
		let base: Json = ["task": "1", "plan": "", "mode": "work", "model": "haiku", "rung": 0, "escalated": false, "definition": definition, "pid": 0, "after": "", "tokens_in": 30, "tokens_out": 5, "tool_calls": 2, "turns": 3]
		#expect(Roles.begin(graph, project, "run-w", base.merging(["role": "worker", "start": "2026-12-09T10:00:00.000Z", "end": "2026-12-09T10:01:00.000Z", "outcome": "ok", "reason": "handed back with a note", "log": x.root + "/worker.log"]) { $1 }, of: ("task", "1")))
		#expect(Roles.begin(graph, project, "run-r", base.merging(["role": "reviewer", "start": "2026-12-09T10:05:00.000Z", "end": "2026-12-09T10:06:00.000Z", "outcome": "fail", "reason": "C1 missing tool", "log": x.root + "/none.log", "after": "run-w", "criteria": [["id": "C1", "pass": false, "cause": "missing tool", "note": "the reviewer could not find where the file lives"] as Json], "causes": ["missing tool"]]) { $1 }, of: ("task", "1")))

		let run = x.slybar(["review", "process", "task", "1", "--json"])
		#expect(run.code == 0, "\(run)")
		let said = try #require(Base.parse(run.out))
		#expect(said["review"] as? String == "task 1#1" && said["runs"] as? Int == 2 && said["sessions"] as? Int == 1)
		let trail = (said["trail"] as? [String] ?? []).joined(separator: "\n")
		#expect(trail.contains("[r1] ") && trail.contains("missing file: Read /nowhere/Missing.swift") && trail.contains("then Read /nowhere/first.txt worked"))
		#expect(trail.contains("[s1] found nothing: Grep") && trail.contains("refused: rm -rf build"))
		#expect(trail.contains("[r2] criterion C1 failed, cause missing tool") && trail.contains("[r2] reviewer haiku") && trail.contains("[r2] no transcript"))
		#expect(trail.contains("[r1] build error: just build"))
		#expect(trail.contains("[s1] the user corrected it") && trail.contains("[s1] verdict checked: 8 calls, 3 failed, 1 found nothing, 1 refused"))
		#expect((said["wrong"] as? [Json] ?? []).count == 1 && (said["dropped"] as? Int ?? 0) >= 2)
		let calls = Base.read(x.root + "/calls.log")
		#expect(calls.contains("-p") && calls.contains("--model ") && calls.contains("--tools") && calls.contains("--no-session-persistence"))
		#expect(calls.contains("--output-format json"))
		let own = Roles.runs(graph, project).filter { $0.text("mode") == "process" }
		#expect(own.count == 1 && own[0].role == "reviewer" && own[0].task == "1" && own[0].plan.isEmpty && own[0].outcome == "ok" && !own[0].open, "\(own.map(\.attrs))")
		#expect(own[0].number("tokens_in") == 55 && own[0].number("tokens_out") == 7 && own[0].number("cache_write") == 20 && own[0].number("cache_read") == 30 && own[0].number("turns") == 1 && own[0].number("tool_calls") == 0 && FileManager.default.fileExists(atPath: own[0].log))
		#expect(x.slybar(["loop", "runs", "--here", "--task", "1"]).out.contains("\treviewer\ttask 1\t") && trail.contains("to 2026-12-09T10:01:00.000Z"))
		let prompt = Base.read(x.root + "/prompt")
		#expect(prompt.contains("DEFINITIONS:") && prompt.contains("## worker (revision \(definition))") && prompt.contains(worker))

		#expect(memory(x).map(\.0) == ["Where does first.txt live in this repo?"] && memory(x).map(\.1) == ["waiting"])
		let found = seeded.rows("SELECT kind, key, extra, proposal_kind, proposal_name FROM improve_findings ORDER BY id")
		let tool = try #require(found.first { $0.text(1) == "missing tool slybar index find" })
		let cited = try #require(Base.parse(tool.text(2)))
		#expect(tool.text(0) == "missing" && (cited["inspired"] as? String)?.contains("inspiration for \"index symbols code search\"") == true && tool.text(2).contains("a/indexer") && tool.text(2).contains("https://github.com/a/indexer"))
		#expect((cited["failed_run"] as? Json)?["run"] as? String == "r2" && (cited["failed_run"] as? Json)?["id"] as? String == "run-r" && ((cited["failed_run"] as? Json)?["text"] as? String)?.contains("criterion C1 failed") == true)
		#expect(!found.contains { $0.text(1) == "missing tool a tool nobody lacked" })
		let weak = try #require(found.first { $0.text(0) == "weak" })
		#expect((Base.parse(weak.text(2))?["failed_run"] as? Json)?["id"] as? String == "run-r")
		#expect(weak.text(3) == "definition" && weak.text(4) == "worker~1")
		#expect(found.filter { $0.text(0) == "weak" }.count == 1)
		#expect(seeded.rows("SELECT count(*) FROM improve_runs WHERE since = 0").first?.int(0) == 1)
		#expect(x.slybar(["improve", "history"]).code == 1)

		let after = x.slybar(["loop", "agent", "list"]).out
		#expect(x.slybar(["loop", "agent", "show", "worker"]).out == was && after.contains("worker\t\(definition)\t") && after.contains("slycbar\t1 proposed") && before.contains("slycbar\t0 proposed"))
		#expect(Roles.proposals(graph, project, "worker") == ["worker~1"])
		let proposal = try #require(Boxes.text(graph, project, "agent", "worker~1"))
		#expect(proposal.contains(worker + ", and find a symbol with slybar index find") && proposal != was)
		let ties = Set(graph.rows("SELECT source_kind || ':' || source || ' ' || rel || ' ' || target_kind || ':' || target || ' ' || path FROM edges WHERE source_kind IN ('process review', 'agent')").map { $0.text(0) })
		#expect(ties.contains("process review:task 1#1 of task:1 ") && ties.contains("process review:task 1#1 proposed agent:worker~1 ") && ties.contains("agent:worker proposed agent:worker~1 \(definition)"))
		#expect(ties.contains { $0.hasPrefix("agent:worker~1 derived from finding:") } && ties.filter { $0.hasPrefix("process review:task 1#1 found finding:") }.count == found.count)
		let node = try #require(graph.rows("SELECT attrs::text FROM nodes WHERE kind = 'process review' AND id = 'task 1#1'").first.flatMap { Base.parse($0.text(0)) })
		#expect(node["subject"] as? String == "task 1" && (node["drafts"] as? [Int])?.count == 1 && node["proposals"] as? [String] == ["worker~1"])
		let listed = x.slybar(["review", "process", "--list", "--json"])
		let line = try #require(Base.parse(listed.out.trimmingCharacters(in: .whitespacesAndNewlines)))
		#expect(listed.code == 0 && line["review"] as? String == "task 1#1" && line["proposals"] as? Int == 1 && line["open"] as? Int == 1 && line["findings"] as? Int == found.count && line["drafts"] as? Int == 1)

		let detail = x.slybar(["review", "process", "--list", "task", "1"])
		#expect(detail.code == 0 && detail.out.contains("task 1#1\t") && detail.out.contains("read a path that does not exist before it looked for it") && detail.out.contains("missing tool: slybar index find") && detail.out.contains("proposal worker~1: " + worker + ", and find a symbol with slybar index find") && detail.out.contains("proposals: worker~1") && detail.out.contains("missing file: Read /nowhere/Missing.swift"), "\(detail)")
		let whole = try #require(Base.parse(x.slybar(["review", "process", "--list", "task", "1", "--json"]).out.trimmingCharacters(in: .whitespacesAndNewlines)))
		#expect((whole["wrong"] as? [Json])?.first?["what"] as? String == "read a path that does not exist before it looked for it" && (whole["findings"] as? [Json])?.count == found.count && (whole["findings"] as? [Json])?.contains { $0["proposal"] as? String == "worker~1" } == true && whole["proposals"] as? [String] == ["worker~1"] && (whole["trail"] as? [String])?.isEmpty == false)
		#expect(x.slybar(["review", "process", "--list", "plan", "9"]).code == 1 && x.slybar(["review", "process", "--list", "task"]).code == 2)

		let taken = x.slybar(["review", "process", "--accept", "worker~1"])
		#expect(taken.code == 0 && taken.out.contains("worker: revision") && taken.out.contains("by user"), "\(taken)")
		#expect(Boxes.text(graph, project, "agent", "worker") == proposal && Boxes.latest(graph, project, "agent", "worker")?.who == "user" && Roles.proposals(graph, project, "worker").isEmpty)
		#expect(x.slybar(["review", "process", "--accept", "worker~1"]).code == 1)
		#expect(Base.parse(x.slybar(["review", "process", "--list", "--json"]).out.trimmingCharacters(in: .whitespacesAndNewlines))?["open"] as? Int == 0)

		let again = x.slybar(["review", "process", "task", "1"])
		#expect(again.code == 0 && again.out.contains("review: task 1#2") && again.out.contains("proposals: worker~2"), "\(again)")
		#expect(memory(x).count == 1)
		let reviews = x.slybar(["review", "process", "--list", "--json"]).out.split(separator: "\n").compactMap { Base.parse(String($0)) }
		#expect(reviews.map { $0["runs"] as? Int } == [2, 2] && Roles.runs(graph, project).filter { $0.text("mode") == "process" }.count == 2)
		let hand = x.slybar(["loop", "agent", "put", "worker", "--who", "user"], input: "the user wrote this by hand\n")
		#expect(hand.code == 0)
		let refused = x.slybar(["review", "process", "--accept", "worker~2"])
		#expect(refused.code == 1 && Boxes.text(graph, project, "agent", "worker") == "the user wrote this by hand\n", "\(refused)")
		#expect(x.slybar(["review", "process", "--reject", "worker~2"]).out.contains("worker~2: rejected") && Roles.proposals(graph, project, "worker").isEmpty && Boxes.text(graph, project, "agent", "worker") == "the user wrote this by hand\n")
		#expect(x.slybar(["review", "process", "--reject", "worker~2"]).code == 1)

		#expect(Roles.begin(graph, project, "run-p", base.merging(["role": "lead", "plan": "1", "task": "", "mode": "divide", "start": "2026-12-09T09:00:00.000Z", "end": "2026-12-09T09:01:00.000Z", "outcome": "ok", "reason": "2 tasks", "log": x.root + "/none.log"]) { $1 }, of: ("plan", "1")))
		let planned = x.slybar(["review", "process", "plan", "1"])
		#expect(planned.code == 0 && planned.out.contains("process review of plan 1") && planned.out.contains("review: plan 1#1"), "\(planned)")
		#expect(x.slybar(["review", "process", "task", "9"]).code != 0 && x.slybar(["review", "process", "nonsense"]).code == 2)
	}

	@Test func aProposedChangeThatLosesASlybarCommandOfTheTextItReplacesIsDropped() {
		let text = "Build it. Hand back with slybar tasks report <id> put worker done.\n"
		#expect(ProcessReview.revised(text, was: "Hand back with slybar tasks report <id> put worker done.", add: "Report partial, not done.") == nil)
		#expect(ProcessReview.revised(text, was: "Hand back with slybar tasks report <id> put worker done.", add: "Hand back with slybar tasks report <id> put worker done or partial.") == "Build it. Hand back with slybar tasks report <id> put worker done or partial.\n")
		#expect(ProcessReview.revised(text, was: "", add: "Read first.") == text + "Read first.\n")
	}

	@Test func closingATaskStartsItsProcessReviewInTheBackgroundOnlyWhenTheProjectAsksForIt() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\"}"))
		func started() -> [String] { (Store(x.root + "/store/slycbar.db")?.rows("SELECT name FROM feeds WHERE name LIKE 'process.%.started'") ?? []).map { $0.text(0) } }
		#expect(x.slybar(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]).code == 0)
		#expect(x.slybar(["tasks", "put", "1", "status", "doing"]).code == 0)
		#expect(x.slybar(["tasks", "put", "1", "status", "done"]).code == 0)
		#expect(started().isEmpty)
		#expect(x.slybar(["project", "facts", "-"], input: "{\"improve\": true}").code == 0)
		#expect(x.slybar(["tasks", "put", "1", "status", "doing"]).code == 0)
		#expect(x.slybar(["tasks", "put", "1", "status", "done"]).code == 0)
		#expect(started() == ["process.task.1.started"])
	}
}

@Suite(.serialized) struct ProcessReviewLandingTests {
	@Test func aPlanIsReviewedOnlyOnceItsLastTaskIsLandedWhereTheLoopLandsTasks() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{\"gate\": \"true\", \"improve\": true}"))
		func started() -> [String] { (Store(x.root + "/store/slycbar.db")?.rows("SELECT name FROM feeds WHERE name LIKE 'process.%.started' ORDER BY name") ?? []).map { $0.text(0) } }
		#expect(x.slybar(["box", "new", "plan", "One file"]).code == 0)
		#expect(x.slybar(["tasks", "take", "Add the first file", "first-file", "feature", "backend"]).code == 0)
		#expect(x.slybar(["tasks", "put", "1", "plan", "1"]).code == 0)
		#expect(x.slybar(["tasks", "put", "1", "tree", "feat/1-first-file"]).code == 0)
		#expect(x.slybar(["loop", "on"]).code == 0)
		let seeded = try #require(Store(x.root + "/store/slycbar.db"))
		let graph = try #require(GraphStore(home, remote: false))
		let project = try #require(seeded.rows("SELECT id FROM projects WHERE root = ?", [x.checkout]).first?.int(0))
		let run: Json = ["role": "worker", "task": "1", "plan": "1", "mode": "work", "model": "haiku", "rung": 0, "escalated": false, "definition": 0, "pid": 0, "after": "", "tokens_in": 1, "tokens_out": 1, "tool_calls": 0, "turns": 1, "start": "2026-12-09T10:00:00.000Z", "end": "2026-12-09T10:01:00.000Z", "outcome": "ok", "reason": "handed back with a note", "log": ""]
		#expect(Roles.begin(graph, project, "run-w", run, of: ("task", "1")))
		#expect(x.slybar(["tasks", "put", "1", "status", "doing"]).code == 0)
		#expect(x.slybar(["tasks", "put", "1", "status", "done"]).code == 0)
		#expect(started() == ["process.task.1.started"])
		let landed = x.slybar(["tasks", "land", "1"])
		#expect(landed.code == 0 && landed.out.contains("task 1: done and landed"), "\(landed)")
		#expect(started() == ["process.plan.1.started", "process.task.1.started"])
	}
}

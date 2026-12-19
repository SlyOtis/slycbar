import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

@Test func improveShapesCommands() {
	#expect(Improve.shape("cd /Users/x/repo && just test 2>&1 | tail -20") == "just test")
	#expect(Improve.shape("git -C /tmp/a status --short; git log --oneline -5 | head") == "git status && git log")
	#expect(Improve.shape("FOO=1 timeout 60 nimp people employee get 12 | jq '.data'") == "nimp people employee")
	#expect(Improve.shape("echo 'a && b; c' && smig up --env=.env") == "smig up")
	#expect(Improve.shape("bash .claude/skills/memory/scripts/memory.sh search tasks") == "memory.sh search tasks")
	#expect(Improve.shape("cd /tmp") == "(shell)")
}

@Test func improveClassifiesRefusals() {
	#expect(Improve.refusal("PreToolUse:Agent hook error: [$HOME/.claude/hooks/read_gate.sh]: DENIED by read_gate: the brief names files at /a/b.go") == "hook read_gate.sh: the brief names files at <path>")
	#expect(Improve.refusal("PreToolUse:Write hook error: md_guard: /x/y.md is a markdown file") == "hook md_guard: <path> is a markdown file")
	#expect(Improve.refusal("Permission for this action was denied by the Claude Code auto mode classifier. Reason: [Undermining Oversight] x") == "classifier: Undermining Oversight")
	#expect(Improve.refusal("Permission to use Bash with command cd /a && just dev has been denied.") == "permission: Bash just dev")
	#expect(Improve.refusal("Exit code 1") == "")
}

@Test func improveClustersRepeatedRulings() {
	let items = [
		Improve.Said(file: "p/a.jsonl", line: 1, session: "a", text: "never write markdown files without review in slyed first"),
		Improve.Said(file: "p/b.jsonl", line: 9, session: "b", text: "never write markdown files without the review in slyed"),
		Improve.Said(file: "p/b.jsonl", line: 12, session: "b", text: "start the local server and continue with the database task"),
	]
	let groups = Improve.cluster(items, threshold: 0.5)
	#expect(groups.count == 1)
	#expect(groups.first?.count == 2)
}

@Test func improveFindsRepeatedSequencesAcrossSessions() throws {
	let dir = FileManager.default.temporaryDirectory.appendingPathComponent("improve-\(UUID().uuidString)").path
	let project = dir + "/-repo"
	try FileManager.default.createDirectory(atPath: project, withIntermediateDirectories: true)
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	defer {
		try? FileManager.default.removeItem(atPath: dir)
	}
	let stamp = ISO8601DateFormatter().string(from: Date())
	func use(_ id: String, _ message: String, _ name: String, _ input: Json) -> String {
		Base.text(["type": "assistant", "timestamp": stamp, "message": ["id": message, "usage": ["input_tokens": 10, "output_tokens": 90], "content": [["type": "tool_use", "id": id, "name": name, "input": input]]]])
	}
	func result(_ id: String, _ text: String, error: Bool = false) -> String {
		Base.text(["type": "user", "timestamp": stamp, "message": ["content": [["type": "tool_result", "tool_use_id": id, "is_error": error, "content": text]]]])
	}
	for session in ["s1", "s2", "s3"] {
		var lines: [String] = [#"{"type":"mode","mode":"normal"}"#]
		for round in 0..<2 {
			let tag = session + String(round)
			lines += [use(tag + "a", tag + "m1", "Bash", ["command": "cd /x && just build"]), result(tag + "a", "ok")]
			lines += [use(tag + "b", tag + "m2", "Bash", ["command": "just test 2>&1 | tail -5"]), result(tag + "b", "ok")]
			lines += [use(tag + "c", tag + "m3", "Agent", ["prompt": "x"]), result(tag + "c", "PreToolUse:Agent hook error: [/h/read_gate.sh]: DENIED by read_gate: unread /a/b", error: true)]
			lines += [use(tag + "d", tag + "m4", "Agent", ["prompt": "x"]), result(tag + "d", "ok")]
		}
		try lines.joined(separator: "\n").write(toFile: project + "/" + session + ".jsonl", atomically: true, encoding: .utf8)
	}
	let analysis = Improve.analyse("/repo", [project], since: 1)
	#expect(analysis.transcripts == 3)
	#expect(analysis.calls == 24)
	let sequence = analysis.findings.first { $0.kind == "sequence" && $0.title == "just build ⟶ just test" }
	#expect(sequence?.count == 6)
	#expect(sequence?.sessions == 3)
	#expect(sequence?.tokens == 1200)
	#expect(sequence?.proposal.kind == "script")
	let refusal = analysis.findings.first { $0.kind == "refusal" }
	#expect(refusal?.count == 6)
	#expect(refusal?.extra.hasPrefix("6 relaunched") == true)
	#expect(refusal?.proposal.kind == "memory")
	let plan = Improve.proposals(analysis)
	let changes = plan["changes"] as? [Json] ?? []
	#expect(changes.contains { $0["path"] as? String == "/repo" })
	#expect(changes.allSatisfy { ($0["path"] as? String ?? "").hasPrefix("/") && $0["contents"] is String })
	#expect(changes.allSatisfy { !($0["why"] as? String ?? "").isEmpty && !($0["keys"] as? [String] ?? []).isEmpty })
	let store = try #require(Store(dir + "/store.db"))
	let placed = Review.place(store, plan, nil)
	#expect(placed.failed == nil)
	#expect(Review.check(Review.read(store, placed.id ?? 0)) == nil)
}

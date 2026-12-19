import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

@Test func contextAndReports() throws {
	let fm = FileManager.default
	let fx = "/tmp/slycbar-context-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: fx) }
	try fm.createDirectory(atPath: fx, withIntermediateDirectories: true)
	let log = fx + "/s.jsonl"
	let rows = [
		"{\"type\":\"assistant\",\"message\":{\"usage\":{\"input_tokens\":10,\"cache_creation_input_tokens\":200,\"cache_read_input_tokens\":300000,\"output_tokens\":5}}}",
		"{\"type\":\"user\",\"message\":{\"content\":\"hi\"}}",
		"{\"type\":\"assistant\",\"isSidechain\":true,\"message\":{\"usage\":{\"input_tokens\":1,\"cache_creation_input_tokens\":1,\"cache_read_input_tokens\":999999,\"output_tokens\":5}}}",
		"{\"type\":\"assistant\",\"message\":{\"usage\":{\"input_tokens\":4,\"cache_creation_input_tokens\":96,\"cache_read_input_tokens\":450000,\"output_tokens\":5}}}",
	]
	try (rows.joined(separator: "\n") + "\n").write(toFile: log, atomically: true, encoding: .utf8)
	#expect(Context.size(log) == 450100)
	#expect(Context.size(fx + "/none.jsonl") == 0)
	#expect(Context.limit("context.compact") > Context.limit("context.clear"))
	#expect(Context.limit("context.clear") > 0)
	let parsed = Tasks.front("---\nid: 12\nquestions:\n  - \"Q1: which way\"\ntitle: T\n---\n\nwords\n\n## Trace\n\nx\n")
	#expect(parsed.fields.map(\.key) == ["id", "questions", "title"])
	#expect(parsed.fields[1].value == "  - \"Q1: which way\"")
	#expect(parsed.body == "\nwords\n\n## Trace\n\nx\n")
	let store = try #require(Store(fx + "/x.db"))
	#expect(store.exec("INSERT INTO projects (root, state, at) VALUES ('/x', '', '2026-01-01T00:00:00Z')"))
	#expect(store.exec("INSERT INTO tasks (project_id, id, slug, words, created_at) VALUES (1, 12, 'a', 'words', '2026-01-01T00:00:00Z')"))
	#expect(store.exec("INSERT INTO task_notes (project_id, task_id, n, agent, state, commit_sha, line, body, at) VALUES (1, 12, 1, 'go', 'done', '', 'one', 'full', '2026-01-01T00:00:00Z')"))
	#expect(!store.exec("INSERT INTO task_notes (project_id, task_id, n, agent, state, commit_sha, line, body, at) VALUES (1, 12, 1, 'go', 'done', '', 'one', 'full', '2026-01-01T00:00:00Z')"))
}

@Test func clearNeedsNothingInFlightAndTheAdviceIsOneAtASize() throws {
	let fm = FileManager.default
	let fx = "/tmp/slycbar-flight-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: fx) }
	try fm.createDirectory(atPath: fx + "/s/subagents", withIntermediateDirectories: true)
	let log = fx + "/s.jsonl"
	#expect(Context.running(log) == 0)
	try "{\"agentType\":\"swift\"}".write(toFile: fx + "/s/subagents/agent-a.meta.json", atomically: true, encoding: .utf8)
	try "{}\n".write(toFile: fx + "/s/subagents/agent-a.jsonl", atomically: true, encoding: .utf8)
	try "{\"agentType\":\"swift\",\"finished\":true}".write(toFile: fx + "/s/subagents/agent-b.meta.json", atomically: true, encoding: .utf8)
	try "{}\n".write(toFile: fx + "/s/subagents/agent-b.jsonl", atomically: true, encoding: .utf8)
	#expect(Context.running(log) == 1)
	#expect(Context.decide(450_000, 400_000, 150_000, held: true, idle: true, agents: 1) == "compact")
	#expect(Context.decide(450_000, 400_000, 150_000, held: true, idle: true, agents: 0) == "clear")
	#expect(Context.decide(450_000, 400_000, 150_000, held: true, idle: false, agents: 0) == "compact")
	#expect(Context.decide(200_000, 400_000, 150_000, held: true, idle: true, agents: 2) == "")
	#expect(Context.decide(200_000, 400_000, 150_000, held: false, idle: false, agents: 0) == "clear")
	#expect(Context.decide(450_000, 400_000, 150_000, held: false, idle: false, agents: 0) == "clear")
	#expect(Context.decide(200_000, 400_000, 150_000, held: false, idle: false, agents: 1) == "")
	#expect(Context.decide(450_000, 400_000, 150_000, held: false, idle: false, agents: 1) == "compact")
	#expect(Context.decide(200_000, 400_000, 150_000, held: true, idle: false, agents: 0) == "")
	#expect(Context.decide(200_000, 400_000, 150_000, held: true, idle: true, agents: 0) == "clear")
	#expect(Context.decide(149_999, 400_000, 150_000, held: false, idle: false, agents: 0) == "")
	for _ in 0..<5 { #expect(Context.decide(450_000, 400_000, 150_000, held: true, idle: true, agents: 1) == "compact") }
}

@Test func clearIsSaidWithAgentsOutOnlyWhenTheBoardHoldsTheWork() {
	#expect(Context.decide(200_000, 400_000, 150_000, held: true, idle: false, agents: 2) == "clear")
	#expect(Context.decide(200_000, 400_000, 150_000, held: true, idle: true, agents: 2) == "")
	#expect(Context.decide(200_000, 400_000, 150_000, held: false, idle: false, agents: 2) == "")
	#expect(Context.decide(449_999, 400_000, 150_000, held: true, idle: false, agents: 1) == "clear")
	#expect(Context.decide(149_999, 400_000, 150_000, held: true, idle: false, agents: 1) == "")
}

@Test func theSizesFollowTheLargerOfTheFiveHourAndSevenDayUtilization() {
	#expect(Context.scaled(400_000, five: 0, seven: 0) == 400_000)
	#expect(Context.scaled(150_000, five: 50, seven: 0) == 97_500)
	#expect(Context.scaled(150_000, five: 10, seven: 50) == 97_500)
	#expect(Context.scaled(150_000, five: 100, seven: 20) == 45_000)
	#expect(Context.scaled(150_000, five: 250, seven: 0) == 45_000)
	#expect(Context.scaled(150_000, five: -5, seven: -5) == 150_000)
	let clear = Context.scaled(150_000, five: 80, seven: 0)
	#expect(Context.decide(clear, Context.scaled(400_000, five: 80, seven: 0), clear, held: false, idle: false, agents: 0) == "clear")
	#expect(Context.decide(clear - 1, Context.scaled(400_000, five: 80, seven: 0), clear, held: false, idle: false, agents: 0) == "")
}

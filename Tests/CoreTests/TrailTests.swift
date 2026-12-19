import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

let trailBlock = """
func Collect(rows []string, cap int) []string {
	kept := []string{}
	for n, row := range rows {
		if n >= %@ {
			break
		}
		if len(row) > 3 {
			kept = append(kept, strings.ToUpper(row))
		}
	}
	return kept
}
"""

func trailSource(_ package: String, _ marker: Int, _ bound: String) -> String {
	"package \(package)\n\nvar Marker = \(marker)\n\n" + trailBlock.replacingOccurrences(of: "%@", with: bound) + "\n"
}

func trailProject(_ files: [String: String]) throws -> (root: String, store: Store, project: Int) {
	let fm = FileManager.default
	let root = NSTemporaryDirectory() + "slycbar-trail-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
	for (path, text) in files {
		try? fm.createDirectory(atPath: (root + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		fm.createFile(atPath: root + "/" + path, contents: Data(text.utf8))
	}
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	_ = try #require(Index.refresh(root))
	let store = try #require(Index.open())
	let project = try #require(Index.project(store, root))
	return (root, store, project)
}

func trailTask(_ store: Store, _ project: Int, _ id: Int, session: String = "", status: String = "doing", graph: GraphStore? = nil) {
	#expect(store.exec("INSERT INTO tasks (project_id, id, slug, words, created_at, status, title) VALUES (?, ?, ?, '', '2026-01-01T00:00:00Z', ?, 'trail')", [project, id, "trail-\(id)", status]))
	Tasks.related(project, id, ["session": session], graph: graph)
}

func trailTexts(_ source: String, _ language: String) -> [String] {
	Trail.tokens(Array(source.utf8), language).map(\.text)
}

@Test func trailTokensDropCommentsAndWhitespace() {
	let go = Trail.tokens(Array("// lead\nfunc a(x int) { /* b\nc */ return \"s // t\" }\n".utf8), "go")
	#expect(go.map(\.text) == ["func", "a", "(", "x", "int", ")", "{", "return", "\"s // t\"", "}"])
	#expect(go.map(\.line) == [2, 2, 2, 2, 2, 2, 2, 3, 3, 3])
	#expect(trailTexts("let r = 'a' + 0x1F_ff + 3.5\n", "go") == ["let", "r", "=", "'a'", "+", "0x1F_ff", "+", "3.5"])
	#expect(trailTexts("fn f<'a>(x: &'a str) -> char { 'z' }\n", "rust") == ["fn", "f", "<", "'", "a", ">", "(", "x", ":", "&", "'", "a", "str", ")", "-", ">", "char", "{", "'z'", "}"])
	#expect(trailTexts("n=$#\necho \"a # b\" # tail\n# whole\nx='it''s'\n", "shell") == ["n", "=", "$", "#", "echo", "\"a # b\"", "x", "=", "'it'", "'s'"])
	#expect(trailTexts("select 1 -- why\nfrom t where n = 'a--b'\n", "sql") == ["select", "1", "from", "t", "where", "n", "=", "'a--b'"])
	#expect(trailTexts("<!-- x --><p>{#if a}</p>\n", "svelte") == ["<", "p", ">", "{", "#", "if", "a", "}", "<", "/", "p", ">"])
	#expect(trailTexts("let a = \"\"\"\nx \"y\"\n\"\"\"\nlet b = 1 // done\n", "swift") == ["let", "a", "=", "\"\"\"\nx \"y\"\n\"\"\"", "let", "b", "=", "1"])
}

@Test func trailRecurFindsTheCopiedBlockAndNotTheNearCopy() throws {
	let sources = [
		"trail/alpha.go": trailSource("alpha", 1, "cap"),
		"trail/beta.go": trailSource("beta", 2, "cap"),
		"trail/gamma.go": trailSource("gamma", 3, "bound"),
		"trail/lone.go": "package lone\n\nfunc Quiet() int { return 7 }\n"
	]
	let (root, store, project) = try trailProject(sources)
	let block = Trail.tokens(Array(trailBlock.replacingOccurrences(of: "%@", with: "cap").utf8), "go").count
	let near = Trail.tokens(Array(trailBlock.replacingOccurrences(of: "%@", with: "bound").utf8), "go").count
	#expect(block == near && block > 40)
	let done = Trail.recur(store, project, root, min: 40)
	#expect(done.files == 4 && done.found == 1)
	let held = store.rows("SELECT r.tokens, r.count, r.hash, r.sample FROM recurrences r WHERE r.id IN (SELECT recurrence_id FROM recurrence_uses WHERE project_id = ?)", [project])
	#expect(held.count == 1)
	#expect(held.first?.int(0) == block && held.first?.int(1) == 2)
	#expect(held.first?.text(3).hasPrefix("func Collect(rows []string, cap int) []string {") == true)
	let uses = store.rows("SELECT path, line, end_line FROM recurrence_uses WHERE project_id = ? ORDER BY path", [project])
	#expect(uses.map { $0.text(0) } == ["trail/alpha.go", "trail/beta.go"])
	#expect(uses.map { $0.int(1) } == [5, 5] && uses.map { $0.int(2) } == [16, 16])
	let again = Trail.recur(store, project, root, min: 40)
	#expect(again.found == 1)
	#expect(store.rows("SELECT count(*) FROM recurrences r WHERE r.hash = ?", [held.first?.text(2)]).first?.int(0) == 1)
	#expect(store.rows("SELECT count(*) FROM recurrence_uses WHERE project_id = ?", [project]).first?.int(0) == 2)
	let wide = Trail.recur(store, project, root, min: block + 1)
	#expect(wide.found == 0)
	#expect(store.rows("SELECT count(*) FROM recurrence_uses WHERE project_id = ?", [project]).first?.int(0) == 0)
	#expect(store.rows("SELECT count(*) FROM recurrences WHERE hash = ?", [held.first?.text(2)]).first?.int(0) == 0)
	Trail.recur(store, project, root, min: 40)
	let model = try #require(Graph.box(store, project, root, root, "trail/beta.go"))
	let node = try #require(model.nodes.first { $0.kind == "recurrence" })
	#expect(node.label == "\(block) tokens in 2 places")
	#expect(model.edges.contains { $0.from == node.id && $0.to == "file:trail/alpha.go" && $0.rel == "repeats" })
	#expect(model.edges.contains { $0.from == node.id && $0.to == "file:trail/beta.go" && $0.rel == "repeats" })
}

@Test func trailContextsReadTheTranscriptOnce() throws {
	let (root, store, project) = try trailProject(["trail/ctx.go": "package ctx\n\nfunc Idle() int { return 2 }\n"])
	func call(_ at: String, _ name: String, _ input: String) -> String {
		"{\"type\":\"assistant\",\"timestamp\":\"\(at)\",\"message\":{\"id\":\"m\",\"content\":[{\"type\":\"text\",\"text\":\"ok\"},{\"type\":\"tool_use\",\"id\":\"t\",\"name\":\"\(name)\",\"input\":\(input)}]}}"
	}
	let lines = [
		"{\"type\":\"user\",\"message\":{\"content\":\"go\"}}",
		call("2026-12-03T09:00:00.000Z", "Grep", "{\"pattern\":\"early\"}"),
		call("2026-12-03T11:00:00.000Z", "Read", "{\"file_path\":\"\(root)/trail/ctx.go\"}"),
		call("2026-12-03T11:01:00.000Z", "Grep", "{\"pattern\":\"Idle\",\"path\":\"trail\"}"),
		call("2026-12-03T11:02:00.000Z", "Bash", "{\"command\":\"slybar memory search idle 2>&1 | head\"}"),
		call("2026-12-03T11:03:00.000Z", "Bash", "{\"command\":\"ls -la\"}"),
		call("2026-12-03T11:04:00.000Z", "Skill", "{\"skill\":\"slycbar\"}"),
		call("2026-12-03T11:05:00.000Z", "WebFetch", "{\"url\":\"https://example.com/a\"}"),
		call("2026-12-03T11:06:00.000Z", "WebSearch", "{\"query\":\"trail swift\"}"),
		call("2026-12-03T11:07:00.000Z", "Glob", "{\"pattern\":\"**/*.go\"}"),
		call("2026-12-03T11:08:00.000Z", "Edit", "{\"file_path\":\"\(root)/trail/ctx.go\"}"),
		call("2026-12-03T11:09:00.000Z", "Read", "{\"file_path\":\"\(root)/trail/ctx.go\"}")
	]
	let log = NSTemporaryDirectory() + "slycbar-trail-\(getpid())-\(UInt32.random(in: 0..<1_000_000)).jsonl"
	try (lines.joined(separator: "\n") + "\n").write(toFile: log, atomically: true, encoding: .utf8)
	defer { try? FileManager.default.removeItem(atPath: log) }
	let home = clusterHome()
	defer { clusterDiscard(home) }
	let graph = try #require(GraphStore(home, remote: false))
	trailTask(store, project, 7, session: log, graph: graph)
	#expect(store.exec("INSERT INTO task_revisions (project_id, task_id, agent, at, key, from_value, to_value) VALUES (?, 7, 'a', '2026-12-03T10:00:00Z', 'status', 'draft', 'doing')", [project]))
	let first = try #require(Trail.contexts(store, project, 7, graph: graph))
	#expect(first.rows == 8)
	#expect(first.tools == ["Read": 2, "Grep": 1, "Bash": 2, "Skill": 1, "WebFetch": 1, "WebSearch": 1, "Glob": 1, "Edit": 1])
	let held = store.rows("SELECT tool, target, transcript, start, length FROM task_contexts WHERE project_id = ? AND task_id = 7 ORDER BY id", [project])
	#expect(held.map { $0.text(0) } == ["Read", "Grep", "Bash", "Skill", "WebFetch", "WebSearch", "Glob", "Read"])
	#expect(held.map { $0.text(1) }[1...4] == ["Idle", "slybar memory search idle 2>&1 | head", "slycbar", "https://example.com/a"])
	let bytes = Array(try Data(contentsOf: URL(fileURLWithPath: log)))
	for (row, line) in zip(held, [lines[2], lines[3], lines[4], lines[6], lines[7], lines[8], lines[9], lines[11]]) {
		#expect(row.text(2) == log)
		#expect(String(decoding: bytes[row.int(3)..<(row.int(3) + row.int(4))], as: UTF8.self) == line)
	}
	let second = try #require(Trail.contexts(store, project, 7, graph: graph))
	#expect(second.rows == 8)
	#expect(store.rows("SELECT count(*) FROM task_contexts WHERE project_id = ? AND task_id = 7", [project]).first?.int(0) == 8)
	trailTask(store, project, 9, session: "")
	#expect(Trail.contexts(store, project, 9) == nil)
	#expect(Trail.transcript("") == nil)
}

@Test func trailSolutionChainsPlanLookupsAndCommits() throws {
	let (_, store, project) = try trailProject(["trail/sol.go": "package sol\n\nfunc Idle() int { return 3 }\n"])
	trailTask(store, project, 8)
	for (title, at) in [("first plan", "2026-01-01T00:00:00Z"), ("second plan", "2026-01-02T00:00:00Z")] {
		#expect(store.exec("INSERT INTO plans (project_id, title, task_id, commit_sha, at) VALUES (?, ?, 8, '', ?)", [project, title, at]))
	}
	let newest = store.rows("SELECT max(id) FROM plans").first?.int(0) ?? 0
	for tool in ["Read", "Read", "Grep"] {
		#expect(store.exec("INSERT INTO task_contexts (project_id, task_id, session, tool, target, transcript, start, length, at) VALUES (?, 8, '', ?, 't', '', 0, 1, '2026-01-01T00:00:00Z')", [project, tool]))
	}
	for (sha, path) in [("aaaaaaaaaaaa1", "trail/sol.go"), ("aaaaaaaaaaaa1", "trail/other.go"), ("bbbbbbbbbbbb2", "trail/sol.go")] {
		#expect(store.exec("INSERT INTO task_changes (project_id, task_id, commit_sha, author, at, subject, path, added, removed) VALUES (?, 8, ?, 'me', '2026-12-03T12:00:00Z', 'subject', ?, 1, 0)", [project, sha, path]))
	}
	#expect(store.exec("INSERT INTO solutions (project_id, task_id, plan_id, commit_sha, contexts, tools, at) VALUES (?, 8, NULL, 'aaaaaaaaaaaa1', 9, 'Bash:1', '2026-01-01T00:00:00Z')", [project]))
	#expect(Trail.solution(store, project, 8) == 1)
	#expect(Trail.solution(store, project, 8) == 0)
	let rows = store.rows("SELECT commit_sha, plan_id, contexts, tools FROM solutions WHERE project_id = ? AND task_id = 8 ORDER BY id", [project])
	#expect(rows.map { $0.text(0) } == ["aaaaaaaaaaaa1", "bbbbbbbbbbbb2"])
	#expect(rows[0].has(1) == false && rows[0].int(2) == 9 && rows[0].text(3) == "Bash:1")
	#expect(rows[1].int(1) == newest && rows[1].int(2) == 3 && rows[1].text(3) == "")
	var model = Graph.Model("t", store, project)
	let task = Graph.task(store, project, &model, 8)
	let made = try #require(model.nodes.first { $0.kind == "solution" && $0.label == "bbbbbbbbb" })
	#expect(model.edges.contains { $0.from == made.id && $0.to == task && $0.rel == "solves" })
	#expect(model.edges.contains { $0.from == made.id && $0.to == "plan:\(newest)" && $0.rel == "follows" })
	let bare = try #require(model.nodes.first { $0.kind == "solution" && $0.label == "aaaaaaaaa" })
	#expect(!model.edges.contains { $0.from == bare.id && $0.rel == "follows" })
}

@Test func trailSolutionCountsToolsOfTheTranscript() throws {
	let (_, store, project) = try trailProject(["trail/tool.go": "package tool\n\nfunc Idle() int { return 4 }\n"])
	let log = NSTemporaryDirectory() + "slycbar-trail-\(getpid())-\(UInt32.random(in: 0..<1_000_000)).jsonl"
	let line = { (name: String, input: String) in "{\"type\":\"assistant\",\"timestamp\":\"2026-12-03T11:00:00.000Z\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"name\":\"\(name)\",\"input\":\(input)}]}}" }
	try [line("Read", "{\"file_path\":\"/x/a.go\"}"), line("Edit", "{}"), line("Edit", "{}"), line("Bash", "{\"command\":\"ls\"}")].joined(separator: "\n").write(toFile: log, atomically: true, encoding: .utf8)
	defer { try? FileManager.default.removeItem(atPath: log) }
	let home = clusterHome()
	defer { clusterDiscard(home) }
	let graph = try #require(GraphStore(home, remote: false))
	trailTask(store, project, 10, session: log, graph: graph)
	#expect(store.exec("INSERT INTO task_changes (project_id, task_id, commit_sha, author, at, subject, path, added, removed) VALUES (?, 10, 'cccccccccccc3', 'me', '2026-12-03T12:00:00Z', 's', 'trail/tool.go', 1, 0)", [project]))
	#expect(Trail.solution(store, project, 10, graph: graph) == 1)
	let row = try #require(store.rows("SELECT contexts, tools, plan_id FROM solutions WHERE project_id = ? AND task_id = 10", [project]).first)
	#expect(row.int(0) == 1 && row.text(1) == "Edit:2,Bash:1,Read:1" && !row.has(2))
}

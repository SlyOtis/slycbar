import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

@Test func aUnifiedDiffReplaysToTheTextItCameFrom() {
	let texts = ["", "one\n", "one\ntwo\nthree\n", "one\nTWO\nthree\nfour", "zero\none\nTWO\nthree\nfour\n", "a\na\na\nb\na\na\n", "a\na\nb\na\na\na\n", "\n\n", "x"]
	for old in texts {
		for new in texts {
			let change = Boxes.diff(old, new)
			#expect(change.isEmpty == (old == new))
			#expect(Boxes.apply(change, to: old) == new, "\(old.debugDescription) to \(new.debugDescription)")
		}
	}
	let far = (1...40).map { "line \($0)" }.joined(separator: "\n") + "\n"
	let moved = far.replacingOccurrences(of: "line 3\n", with: "three\n").replacingOccurrences(of: "line 38\n", with: "thirty eight\n")
	let change = Boxes.diff(far, moved)
	#expect(change.components(separatedBy: "\n").filter { $0.hasPrefix("@@") }.count == 2)
	#expect(change.contains("-line 3\n+three") && !change.contains("line 20"))
	#expect(Boxes.apply(change, to: far) == moved)
	#expect(Boxes.apply(change, to: "something else\n") == nil)
}

@Suite(.serialized) struct BoxTests {
	@Test func everyWriteKeepsWhoWhenTheDiffAndTheCommitAndTheTextReplaysAtAnyRevision() throws {
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let graph = try #require(GraphStore(home, remote: false))
		let first = "alpha\nbeta\ngamma\n"
		let second = "alpha\nBETA\ngamma\ndelta\n"
		let third = "alpha\ngamma\n"
		let one = try #require(Boxes.put(graph, 1, "architecture", "1", first, who: "user", commit: "c1"))
		let two = try #require(Boxes.put(graph, 1, "architecture", "1", second, who: "agent-x", commit: "c2"))
		let same = try #require(Boxes.put(graph, 1, "architecture", "1", second, who: "user", commit: "c3"))
		let three = try #require(Boxes.put(graph, 1, "architecture", "1", third, who: "sess-9", commit: "c4"))
		#expect(one.created && one.changed && !two.created && two.changed)
		#expect(!same.changed && same.rev == two.rev)
		#expect(one.rev < two.rev && two.rev < three.rev)
		let kept = graph.rows("SELECT rev, who, commit_sha, change ->> 'diff' FROM revisions WHERE project = 1 AND kind = 'architecture' AND id = '1' AND change ->> 'box' = 'put' ORDER BY rev")
		#expect(kept.map { $0.int(0) } == [one.rev, two.rev, three.rev])
		#expect(kept.map { $0.text(1) } == ["user", "agent-x", "sess-9"] && kept.map { $0.text(2) } == ["c1", "c2", "c4"])
		#expect(kept[1].text(3) == Boxes.diff(first, second) && kept[1].text(3).contains("-beta\n+BETA") && kept[0].text(3).hasPrefix("@@ -0,0 +1,"))
		#expect(Boxes.text(graph, 1, "architecture", "1") == third)
		#expect(Boxes.text(graph, 1, "architecture", "1", at: three.rev) == third)
		#expect(Boxes.text(graph, 1, "architecture", "1", at: two.rev) == second)
		#expect(Boxes.text(graph, 1, "architecture", "1", at: two.rev - 1) == first)
		#expect(Boxes.text(graph, 1, "architecture", "1", at: one.rev) == first)
		#expect(Boxes.text(graph, 1, "architecture", "1", at: one.rev - 1) == nil)
		#expect(graph.rows("SELECT attrs ->> 'text' FROM nodes WHERE project = 1 AND kind = 'architecture'").first?.text(0) == third)
		#expect(graph.rows("SELECT body FROM texts WHERE project = 1 AND kind = 'architecture' AND id = '1'").first?.text(0) == third)
		#expect(graph.rows("SELECT count(*) FROM texts WHERE kind = 'architecture'").first?.int(0) == 1)
		#expect(graph.rows("SELECT count(*) FROM edges WHERE project = 1 AND source_kind = 'project' AND rel = 'has' AND target_kind = 'architecture'").first?.int(0) == 1)
		#expect(!graph.exec("UPDATE revisions SET change = '{}' WHERE change ->> 'box' = 'put'"))
		#expect(Boxes.latest(graph, 1, "architecture", "1")?.who == "sess-9" && Boxes.latest(graph, 1, "architecture", "1", at: two.rev)?.commit == "c2")

		let plan = try #require(Boxes.put(graph, 1, "plan", "3", "# the plan\n", who: "plan", commit: "c5"))
		let spec = try #require(Boxes.put(graph, 1, "spec", "3", "the spec\n", who: "plan", commit: "c5"))
		#expect(plan.created && spec.created)
		let ties = Set(graph.rows("SELECT source_kind || ':' || source || ' ' || rel || ' ' || target_kind || ':' || target FROM edges WHERE project = 1 AND source_kind IN ('plan', 'spec', 'project')").map { $0.text(0) })
		#expect(ties == ["project:1 has architecture:1", "project:1 has plan:3", "project:1 has spec:3", "plan:3 derived from architecture:1", "plan:3 specified by spec:3", "spec:3 derived from plan:3"])
		#expect(Boxes.text(graph, 1, "plan", "3") == "# the plan\n" && Boxes.text(graph, 1, "spec", "3") == "the spec\n")
		let fresh = try #require(GraphStore(home, remote: false))
		#expect(Boxes.put(fresh, 2, "plan", "1", "# other\n", who: "plan", commit: "")?.created == true)
		#expect(Boxes.text(fresh, 2, "architecture", "1") == Boxes.purpose)
		#expect(Boxes.latest(fresh, 2, "architecture", "1")?.who == "slycbar")
	}

	@Test func thePlansTheirSpecsTheDesignAndAnEmptyArchitectureAreImportedOnce() throws {
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let file = NSTemporaryDirectory() + "slycbar-boxes-\(getpid())-\(UInt32.random(in: 0..<1_000_000))/slycbar.db"
		defer { try? FileManager.default.removeItem(atPath: (file as NSString).deletingLastPathComponent) }
		let store = try #require(Store(file))
		let graph = try #require(GraphStore(home, remote: false))
		let project = try #require(Index.project(store, "/tmp/slycbar-boxes-root", create: true))
		let columns = Tasks.columns.filter { $0 != "id" && $0 != "created_at" }
		for id in 1...3 {
			#expect(store.exec("INSERT INTO tasks (project_id, id, slug, words, created_at, \(columns.joined(separator: ", "))) VALUES (?, ?, ?, ?, ?, \(columns.map { _ in "?" }.joined(separator: ", ")))", [project, id, "t\(id)", "", "2026-01-01T00:00:00Z"] + columns.map { _ in "" as Any? }))
		}
		#expect(store.exec("UPDATE tasks SET title = 'First' WHERE project_id = ? AND id = 1", [project]))
		#expect(store.exec("UPDATE tasks SET title = 'Second' WHERE project_id = ? AND id = 2", [project]))
		#expect(store.exec("UPDATE tasks SET title = 'Third' WHERE project_id = ? AND id = 3", [project]))
		Tasks.related(project, 2, ["depends": "[1]"], graph: graph)
		Tasks.related(project, 3, ["depends": "[1, 2]"], graph: graph)
		let shipped = try #require(store.rows("INSERT INTO plans (project_id, title, task_id, commit_sha, at) VALUES (?, 'Ship it', NULL, 'abc', '2026-01-01T00:00:00Z') RETURNING id", [project]).first?.int(0))
		let bare = try #require(store.rows("INSERT INTO plans (project_id, title, task_id, commit_sha, at) VALUES (?, 'Bare plan', NULL, 'abc', '2026-01-01T00:00:00Z') RETURNING id", [project]).first?.int(0))
		let held: [[Any?]] = [[shipped, "spec", "plan spec", "Build it so that each part stands alone.", "", ""], [shipped, "task", "t1", "First", "task", "1"], [shipped, "task", "t2", "Second", "task", "2"], [bare, "task", "t3", "Third", "task", "3"]]
		for node in held {
			#expect(store.exec("INSERT INTO plan_nodes (plan_id, kind, name, note, target_kind, target, state) VALUES (?, ?, ?, ?, ?, ?, 'planned')", node))
		}
		#expect(store.exec("INSERT INTO design_concepts (project_id, name, chosen, palette, spec, at, entry) VALUES (?, 'paper', true, 'a,b', '{\"concept\": \"paper\", \"colors\": {\"background\": \"#ffffff\"}}', '2026-01-01T00:00:00Z', '')", [project]))

		#expect(Boxes.imports(graph, store) == 6)
		#expect(Boxes.text(graph, project, "architecture", "1") == Boxes.purpose)
		#expect(Boxes.text(graph, project, "plan", String(shipped)) == "# Ship it\n\n- #1 First\n- #2 Second, after #1\n")
		#expect(Boxes.text(graph, project, "plan", String(bare)) == "# Bare plan\n\n- #3 Third, after #1 #2\n")
		#expect(Boxes.text(graph, project, "spec", String(shipped)) == "Build it so that each part stands alone.")
		#expect(Boxes.text(graph, project, "spec", String(bare)) == Boxes.specLine(String(bare)))
		#expect(Boxes.text(graph, project, "design", "1")?.hasPrefix("design concept paper") == true)
		#expect(graph.rows("SELECT count(*) FROM revisions WHERE change ->> 'box' = 'put' AND who = 'import'").first?.int(0) == 5)
		let ties = Set(graph.rows("SELECT source_kind || ':' || source || ' ' || rel || ' ' || target_kind || ':' || target FROM edges WHERE project = $1::int AND rel IN ('planned', 'governs')", [project]).map { $0.text(0) })
		#expect(ties == ["plan:\(shipped) planned task:1", "plan:\(shipped) planned task:2", "plan:\(bare) planned task:3", "spec:\(shipped) governs task:1", "spec:\(shipped) governs task:2", "spec:\(bare) governs task:3", "architecture:1 governs task:1", "architecture:1 governs task:2", "architecture:1 governs task:3"])
		#expect(graph.rows("SELECT body FROM texts WHERE project = $1::int AND kind = 'spec' AND id = $2::text", [project, String(shipped)]).first?.text(0) == "Build it so that each part stands alone.")
		#expect(graph.rows("SELECT count(*) FROM texts WHERE project = $1::int", [project]).first?.int(0) == 6)
		#expect(graph.rows("SELECT rows FROM imports WHERE name = 'boxes'").first?.int(0) == 6)
		let counts = graph.counts()
		#expect(Boxes.imports(graph, store) == 0)
		#expect(graph.counts().revisions == counts.revisions && graph.counts().edges == counts.edges)
	}

	@Test func aUserPutStopsTheSessionsDoingTasksUnderTheBoxAndTheNextBriefCarriesTheChange() throws {
		let home = clusterHome()
		let x = Served(pg: home)
		defer {
			clusterDiscard(home)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{}"))
		x.claude([x.entry("a"), x.entry("b", after: ["a"])])
		try #require(x.must(["tasks", "plan", "add", "two", "files"]) != nil)
		#expect(x.slybar(["box", "new", "plan", "A second plan"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == "2")
		let listed = x.slybar(["box", "list"]).out.components(separatedBy: "\n").filter { !$0.isEmpty }.map { $0.components(separatedBy: "\t") }
		#expect(listed.map { $0[0] + " " + $0[1] } == ["architecture 1", "plan 1", "plan 2", "spec 1", "spec 2"])
		#expect(listed[1][5] == "Five files" && listed[2][5] == "A second plan")
		let rows = x.slybar(["box", "list", "--json"]).out.components(separatedBy: "\n").compactMap { Base.parse($0) }
		#expect(rows.count == 5 && rows[0]["kind"] as? String == "architecture" && rows[0]["who"] as? String == "slycbar")
		#expect(x.slybar(["box", "show", "spec", "1"]).out == "Add the five files so that each one stands alone.")
		let outline = x.slybar(["box", "show", "plan", "1"]).out
		#expect(outline.contains("- #1 Make a\n") && outline.contains("- #2 Make b, after #1\n"))
		#expect(x.slybar(["box", "show", "spec", "9"]).code == 1)
		#expect(x.slybar(["box", "put", "spec", "9"], input: "text\n").code == 1)
		#expect(x.slybar(["box", "put", "design"], input: "").code == 2)
		#expect(x.slybar(["box", "show", "wall"]).code == 2)

		let store = try #require(Store(x.root + "/store/slycbar.db"))
		let project = try #require(store.rows("SELECT id FROM projects").first?.int(0))
		let graph = try #require(GraphStore(home, remote: false))
		func stale() -> Set<String> {
			Set(graph.rows("SELECT source_kind || ':' || source || ' ' || target_kind || ':' || target || ' ' || path FROM edges WHERE project = $1::int AND rel = 'stale since'", [project]).map { $0.text(0) })
		}
		func revision(_ out: String) -> Int {
			out.firstMatch(of: #/revision (\d+) by/#).flatMap { Int($0.1) } ?? 0
		}
		#expect(stale().isEmpty)

		let agent = x.slybar(["box", "put", "spec", "1", "--who", "agent-a"], input: "Add the five files so that each one stands alone.\nEach file is named in the plan.\n")
		let before = revision(agent.out)
		#expect(before > 0 && !agent.out.contains("message sent"))
		#expect(stale() == ["plan:1 spec:1 \(before)"])

		#expect(store.exec("UPDATE tasks SET status = 'doing' WHERE project_id = ? AND id = 1", [project]))
		try #require(x.must(["tasks", "put", "1", "session", "sess-1"]) != nil)
		let socket = x.root + "/s"
		let heard = x.root + "/heard.txt"
		let listener = Process()
		listener.executableURL = URL(fileURLWithPath: "/bin/sh")
		listener.arguments = ["-c", "/usr/bin/nc -lU '\(socket)' > '\(heard)'"]
		try listener.run()
		defer { listener.terminate() }
		for _ in 0..<50 where !FileManager.default.fileExists(atPath: socket) {
			Thread.sleep(forTimeInterval: 0.1)
		}
		try FileManager.default.createDirectory(atPath: x.root + "/claude/sessions", withIntermediateDirectories: true)
		Base.write(x.root + "/claude/sessions/\(getpid()).json", Base.text(["pid": Int(getpid()), "sessionId": "sess-1", "cwd": x.app, "name": "app", "status": "idle", "messagingSocketPath": socket] as Json))

		let user = x.slybar(["box", "put", "spec", "1"], input: "Add the five files so that each one stands alone.\nEach file is named in the plan and holds one line.\nNothing else is added.\n", from: "slyed")
		let changed = revision(user.out)
		#expect(user.code == 0 && changed > before, "\(user)")
		#expect(user.out.contains("spec 1: revision \(changed) by user, +2 -1"))
		#expect(user.out.contains("stale task 1 since revision \(changed), message sent to the session app"))
		#expect(!user.out.contains("stale task 2"))
		for _ in 0..<50 where Base.read(heard).isEmpty {
			Thread.sleep(forTimeInterval: 0.1)
		}
		let told = Base.read(heard)
		#expect(told.contains("The user changed the spec 1 box in revision \(changed): 2 lines added, 1 removed"))
		#expect(told.contains("Each file is named in the plan and holds one line.") && told.contains("slybar box show spec 1"))
		#expect(stale() == ["plan:1 spec:1 \(before)", "task:1 spec:1 \(changed)"])

		let session = x.slybar(["box", "put", "spec", "1", "--who", "agent-b"], input: "Add the five files so that each one stands alone.\nEach file is named in the plan and holds one line.\nNothing else is added.\nThe tests name every file.\n")
		#expect(session.out.contains("stale task 1 since revision \(revision(session.out))") && !session.out.contains("message sent"))
		#expect(stale() == ["plan:1 spec:1 \(before)", "task:1 spec:1 \(changed)"])
		let wider = x.slybar(["box", "put", "architecture", "--who", "agent-b"], input: "One module per surface.\n")
		let architecture = revision(wider.out)
		#expect(stale() == ["plan:1 spec:1 \(before)", "task:1 spec:1 \(changed)", "plan:1 architecture:1 \(architecture)", "plan:2 architecture:1 \(architecture)", "task:1 architecture:1 \(architecture)"])
		let replanned = x.slybar(["box", "put", "plan", "1"], input: "# Five files\n\n- #1 Make a\n")
		let outlined = revision(replanned.out)
		#expect(replanned.code == 0 && outlined > architecture)
		#expect(stale() == ["task:1 spec:1 \(changed)", "plan:2 architecture:1 \(architecture)", "task:1 architecture:1 \(architecture)", "spec:1 plan:1 \(outlined)", "architecture:1 plan:1 \(outlined)"])
		let last = x.slybar(["box", "put", "spec", "1", "--who", "agent-b"], input: "Add the five files.\n")
		let final = revision(last.out)
		#expect(last.code == 0 && final > outlined)
		#expect(stale() == ["task:1 spec:1 \(changed)", "plan:2 architecture:1 \(architecture)", "task:1 architecture:1 \(architecture)", "architecture:1 plan:1 \(outlined)", "plan:1 spec:1 \(final)"])

		let revisions = x.slybar(["box", "revisions", "spec", "1"]).out.components(separatedBy: "\n").filter { !$0.isEmpty }.map { $0.components(separatedBy: "\t") }
		#expect(revisions.count == 5 && revisions.map { $0[2] } == ["import", "agent-a", "user", "agent-b", "agent-b"])
		#expect(revisions[2][4] == "+2 -1" && revisions[2][3].count == 9)
		let json = x.slybar(["box", "revisions", "spec", "1", "--json"]).out.components(separatedBy: "\n").compactMap { Base.parse($0) }
		#expect(json.map { $0["revision"] as? Int } == revisions.map { Int($0[0]) } && json[2]["who"] as? String == "user" && json[2]["added"] as? Int == 2)
		#expect(x.slybar(["box", "show", "spec", "1", "--at", String(before)]).out == "Add the five files so that each one stands alone.\nEach file is named in the plan.\n")
		#expect(x.slybar(["box", "show", "spec", "1", "--at", String(changed)]).out == "Add the five files so that each one stands alone.\nEach file is named in the plan and holds one line.\nNothing else is added.\n")
		#expect(x.slybar(["box", "show", "spec", "1"]).out == "Add the five files.\n")
		#expect(x.slybar(["box", "show", "spec", "1", "--at", "1"]).code == 1)
		let shown = Base.parse(x.slybar(["box", "show", "spec", "1", "--at", String(changed), "--json"]).out)
		#expect(shown?["revision"] as? Int == changed && shown?["who"] as? String == "user" && (shown?["text"] as? String ?? "").hasSuffix("Nothing else is added.\n"))
		let between = x.slybar(["box", "diff", "spec", "1", String(before), String(changed)]).out
		#expect(between.hasPrefix("--- spec 1@\(before)\n+++ spec 1@\(changed)\n@@ ") && between.contains("-Each file is named in the plan.\n+Each file is named in the plan and holds one line.\n+Nothing else is added."))
		#expect(x.slybar(["box", "diff", "architecture", "0", String(architecture)]).out.contains("+One module per surface."))
		#expect(x.slybar(["box", "put", "spec", "1"], input: "Add the five files.\n").out.contains("unchanged at revision \(final)"))

		let lines = x.slybar(["tasks", "brief", "1"]).out.components(separatedBy: "\n")
		#expect(lines.contains { $0.hasPrefix("spec 1\trevision \(final) by agent-b ") } && lines.contains("  Add the five files."))
		#expect(lines.contains { $0.hasPrefix("architecture\trevision \(architecture) by agent-b ") } && lines.contains("  One module per surface."))
		#expect(lines.contains("changed\tspec 1 since revision \(changed), work from the latest"))
		#expect(lines.contains("changed\tarchitecture since revision \(architecture), work from the latest"))
		#expect(lines.contains("    +Nothing else is added.") && lines.contains("    -Nothing else is added."))
		#expect(lines.filter { $0.hasPrefix("  revision ") }.count >= 4)
		#expect(stale() == ["plan:2 architecture:1 \(architecture)", "architecture:1 plan:1 \(outlined)", "plan:1 spec:1 \(final)"])
		let again = x.slybar(["tasks", "brief", "1"]).out
		#expect(!again.contains("changed\t") && again.contains("spec 1\trevision \(final)"))
		let draft = x.slybar(["tasks", "brief", "2"]).out
		#expect(draft.contains("spec 1\trevision \(final)") && !draft.contains("changed\t"))
	}
}

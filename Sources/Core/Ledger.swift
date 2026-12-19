import Foundation
import Kit
import Store

enum Ledger {
	static let usage = "usage: slybar tasks ledger [<id>]|drift|<id> add <name> \"<what it keeps, at least 6 words>\" <path ...>|<id> sync <name>|<id> retire <name>"

	static func blob(_ rev: String, _ path: String) -> String? {
		let found = Tasks.git(["rev-parse", "--verify", "-q", rev + ":" + path])
		return found.code == 0 ? found.out : nil
	}

	static func drifted(_ held: [(name: String, path: String, blob: String)], _ now: (String) -> String?) -> [(name: String, path: String, why: String)] {
		held.compactMap { one in
			guard let current = now(one.path) else { return (one.name, one.path, "gone") }
			return current == one.blob ? nil : (one.name, one.path, "changed")
		}
	}

	static func held(_ store: Store, _ task: Int? = nil) -> [(name: String, path: String, blob: String)] {
		store.rows("SELECT p.name, b.path, b.blob FROM task_properties p JOIN task_property_blobs b ON b.property_id = p.id WHERE p.project_id = ?1 AND (CAST(?2 AS bigint) IS NULL OR p.task_id = ?2) ORDER BY p.name, b.path", [Tasks.project, task]).map { ($0.text(0), $0.text(1), $0.text(2)) }
	}

	static func current(_ file: String) -> String {
		let branch = Tasks.get(file, "tree")
		let tree = branch.isEmpty ? "" : Tasks.checkout(branch)
		return tree.isEmpty ? Tasks.git(["rev-parse", Tasks.exists(Tasks.dev) ? Tasks.dev : "HEAD"]).out : Tasks.git(["rev-parse", "HEAD"], tree).out
	}

	static func stale(_ task: Int, _ rev: String) -> [String] {
		guard let store = Tasks.store() else { return [] }
		return drifted(held(store, task)) { blob(rev, $0) }.map { "property \($0.name): \($0.path) \($0.why) since it was recorded, slybar tasks ledger \(task) sync \($0.name) once the recheck passes" }
	}

	static func covering(_ store: Store, _ entry: String) -> [String] {
		Array(Set(store.rows("SELECT p.name, b.path FROM task_properties p JOIN task_property_blobs b ON b.property_id = p.id WHERE p.project_id = ?", [Tasks.project]).filter { Tasks.owned([entry], $0.text(1)) }.map { $0.text(0) })).sorted()
	}

	static func seams(_ store: Store, _ steps: [(path: String, symbol: String)]) -> [String] {
		func tail(_ symbol: String) -> String { symbol.components(separatedBy: ".").last ?? symbol }
		var lines: [String] = []
		for from in steps where !from.symbol.isEmpty {
			for to in steps where !to.symbol.isEmpty && (to.path != from.path || tail(to.symbol) != tail(from.symbol)) {
				guard store.rows("SELECT 1 FROM refs r JOIN symbols c ON c.id = r.caller_id JOIN files cf ON cf.id = c.file_id JOIN symbols t ON t.id = r.symbol_id JOIN files tf ON tf.id = t.file_id WHERE cf.project_id = ? AND cf.path = ? AND c.name = ? AND tf.path = ? AND t.name = ? LIMIT 1", [Tasks.project, from.path, tail(from.symbol), to.path, tail(to.symbol)]).first != nil else { continue }
				let ruled = Array(Set(store.rows("SELECT p.name FROM task_properties p WHERE p.project_id = ?1 AND EXISTS (SELECT 1 FROM task_property_blobs b WHERE b.property_id = p.id AND b.path = ?2) AND EXISTS (SELECT 1 FROM task_property_blobs b WHERE b.property_id = p.id AND b.path = ?3)", [Tasks.project, from.path, to.path]).map { $0.text(0) })).sorted()
				lines.append("seam: \(from.path) \(from.symbol) -> \(to.path) \(to.symbol)\t" + (ruled.isEmpty ? "NO RULE" : ruled.joined(separator: " ")))
			}
		}
		return lines
	}

	static func run(_ args: [String]) -> Int32 {
		guard let store = Tasks.store() else { return Base.fail("tasks: the store at \(Index.database) does not open", 4) }
		let json = args.contains("--json")
		let rest = args.filter { $0 != "--json" }
		if rest.first == "drift" {
			let found = drifted(held(store)) { blob(Tasks.exists(Tasks.dev) ? Tasks.dev : "HEAD", $0) }
			if json {
				Base.say(Base.text(["drift": found.map { ["property": $0.name, "path": $0.path, "why": $0.why] as Json }] as Json))
			} else {
				Base.say(found.isEmpty ? "ledger: every property still covers the code it was recorded on" : "ledger: \(found.count) covered files changed without a recheck")
				found.forEach { Base.say("  \($0.name)\t\($0.path)\t\($0.why)") }
			}
			return found.isEmpty ? 0 : 1
		}
		if rest.isEmpty || rest.count == 1 {
			let task = rest.first.flatMap { Tasks.find($0) }.map { Tasks.row($0) }
			if let given = rest.first, task == nil { return Tasks.missing(given) }
			let loose = drifted(held(store, task)) { blob(Tasks.exists(Tasks.dev) ? Tasks.dev : "HEAD", $0) }
			let rows = store.rows("SELECT p.id, p.name, p.task_id, p.says, p.commit_sha, p.at FROM task_properties p WHERE p.project_id = ?1 AND (CAST(?2 AS bigint) IS NULL OR p.task_id = ?2) ORDER BY p.id", [Tasks.project, task])
			for one in rows {
				let paths = store.rows("SELECT path FROM task_property_blobs WHERE property_id = ? ORDER BY path", [one.int(0)]).map { $0.text(0) }
				let late = loose.filter { $0.name == one.text(1) }
				Base.say("\(one.text(1))\t#\(one.int(2))\t\(late.isEmpty ? "holds" : "stale")\t\(String(one.text(4).prefix(9)))\t\(one.text(5))\t\(one.text(3))")
				paths.forEach { path in Base.say("  \(path)" + (late.first { $0.path == path }.map { "\t" + $0.why } ?? "")) }
			}
			if rows.isEmpty { Base.say("ledger: no property recorded") }
			return 0
		}
		guard rest.count >= 3, let file = Tasks.find(rest[0]) else { return rest.count >= 3 ? Tasks.missing(rest[0]) : Base.fail(usage, 2) }
		let task = Tasks.row(file)
		let rev = current(file)
		switch rest[1] {
		case "add":
			let says = rest.count > 3 ? rest[3] : ""
			let paths = Array(rest.dropFirst(4))
			guard !paths.isEmpty, says.split(separator: " ").count >= 6 else { return Base.fail(usage, 2) }
			for path in paths {
				if let why = Tasks.outside(path) { return Base.fail(why, 2) }
				guard blob(rev, path) != nil else { return Base.fail("ledger: \(path) is not in \(rev.prefix(9))", 2) }
			}
			guard store.rows("SELECT 1 FROM task_properties WHERE project_id = ? AND name = ?", [Tasks.project, rest[2]]).isEmpty else {
				Base.say("ledger: \(rest[2]) is recorded; slybar tasks ledger \(rest[0]) sync \(rest[2]) after the recheck")
				return 3
			}
			store.transaction {
				let id = store.rows("INSERT INTO task_properties (project_id, task_id, name, says, commit_sha, agent, at) VALUES (?, ?, ?, ?, ?, ?, ?) RETURNING id", [Tasks.project, task, rest[2], says, rev, Tasks.agent, Tasks.stamp()]).first?.int(0) ?? 0
				store.many("INSERT INTO task_property_blobs (property_id, path, blob) VALUES (?, ?, ?)", paths.map { [id, $0, blob(rev, $0)] })
			}
			Tasks.revise(task, "property", nil, "\(rest[2]) covers \(paths.joined(separator: " "))")
			Base.say("task \(rest[0]): property \(rest[2]) covers \(paths.count) files at \(rev.prefix(9))")
			return 0
		case "sync":
			guard let one = store.rows("SELECT id FROM task_properties WHERE project_id = ? AND name = ?", [Tasks.project, rest[2]]).first else {
				Base.say("ledger: no property \(rest[2])")
				return 3
			}
			let paths = store.rows("SELECT path FROM task_property_blobs WHERE property_id = ?", [one.int(0)]).map { $0.text(0) }
			if let lost = paths.first(where: { blob(rev, $0) == nil }) { return Base.fail("ledger: \(lost) is not in \(rev.prefix(9)), retire the property or add it again", 2) }
			store.transaction {
				store.many("UPDATE task_property_blobs SET blob = ? WHERE property_id = ? AND path = ?", paths.map { [blob(rev, $0), one.int(0), $0] })
				store.exec("UPDATE task_properties SET commit_sha = ?, at = ? WHERE id = ?", [rev, Tasks.stamp(), one.int(0)])
			}
			Tasks.revise(task, "property", nil, "\(rest[2]) synced at \(rev.prefix(9))")
			Base.say("task \(rest[0]): property \(rest[2]) holds on the code at \(rev.prefix(9))")
			return 0
		case "retire":
			guard store.exec("DELETE FROM task_properties WHERE project_id = ? AND task_id = ? AND name = ?", [Tasks.project, task, rest[2]]) else { return Base.fail(usage, 2) }
			Tasks.revise(task, "property", nil, "\(rest[2]) retired")
			Base.say("task \(rest[0]): property \(rest[2]) retired")
			return 0
		default:
			return Base.fail(usage, 2)
		}
	}
}

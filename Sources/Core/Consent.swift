import Foundation
import Kit
import Store

public enum Consent {
	static let usage = "usage: slyed project [--root path] [--json]|on [<system>...|--parts graphs,memory,tasks] [--plugins name@market,...] [--reply <rules>]|off [<system>...]|ask|rule add <kind> <target> [--systems a,b]|rule drop <id>|rules [--json]|facts [key [json]|-]|worktrees [--all] [--json]|worktrees drop <path>...|import [--all]; every command takes --root path, json in a pipe; systems: memory, index, tasks, improve, scout, guard, changelog, design; kinds: path, session, task, record, draft, agent, node, image, board, item, source"
	static let systems = ["memory", "index", "tasks", "improve", "scout", "guard", "changelog", "design"]
	/// The systems each part of Slyed answers to; the five that have no hook of their own go with tasks.
	static let group = ["graphs": ["index"], "memory": ["memory"], "tasks": ["tasks", "improve", "scout", "guard", "changelog", "design"]]
	static let kinds = ["path", "session", "task", "record", "draft", "agent", "node", "image", "board", "item", "source"]
	private static var known: [String: (state: String, off: Set<String>, rules: [(kind: String, target: String, systems: [String])])] = [:]
	private static let lock = NSLock()

	static func store() -> Store? {
		Index.open()
	}

	static func root(_ dir: String) -> String? {
		let fm = FileManager.default
		var at = dir
		while at.count > 1 {
			var folder: ObjCBool = false
			if fm.fileExists(atPath: at + "/.git", isDirectory: &folder) {
				guard !folder.boolValue else { return at }
				let link = Base.read(at + "/.git").trimmingCharacters(in: .whitespacesAndNewlines)
				if link.hasPrefix("gitdir: "), let cut = link.range(of: "/.git/worktrees/") {
					return String(link[link.index(link.startIndex, offsetBy: 8)..<cut.lowerBound])
				}
				return at
			}
			at = (at as NSString).deletingLastPathComponent
		}
		return nil
	}

	static func held(_ root: String) -> (state: String, off: Set<String>, rules: [(kind: String, target: String, systems: [String])]) {
		guard let store = store() else { return ("on", [], []) }
		lock.lock()
		let cached = known[root]
		lock.unlock()
		if !store.reading, let cached { return cached }
		// A folder is on only through the answer to the init question: files or tasks in it switch nothing on.
		let state = store.rows("SELECT state FROM projects WHERE root = ?", [root]).first?.text(0) ?? ""
		let off = Set(store.rows("SELECT system FROM project_systems WHERE project_id = (SELECT id FROM projects WHERE root = ?) AND state = 'off'", [root]).map { $0.text(0) })
		let rules = store.rows("SELECT kind, target, systems FROM project_rules WHERE project_id = (SELECT id FROM projects WHERE root = ?)", [root]).map { (kind: $0.text(0), target: $0.text(1), systems: $0.text(2).split(separator: ",").map(String.init)) }
		let found = (state, off, rules)
		if !store.reading {
			lock.lock()
			known[root] = found
			lock.unlock()
		}
		return found
	}

	static func allows(_ dir: String, _ system: String) -> Bool {
		let found = held(root(dir) ?? dir)
		return found.state == "on" && !found.off.contains(system)
	}

	static func state(_ dir: String) -> String {
		let root = root(dir) ?? dir
		lock.lock()
		known[root] = nil
		lock.unlock()
		return held(root).state
	}

	static func ruled(_ dir: String, _ kind: String, _ target: String, _ system: String) -> Bool {
		guard let root = root(dir) else { return false }
		return held(root).rules.contains { rule in
			rule.kind == kind && (rule.systems.isEmpty || rule.systems.contains(system)) && (rule.target == target || ["path", "node"].contains(kind) && target.hasPrefix(rule.target + "/"))
		}
	}

	static func question(_ dir: String) -> String {
		let root = root(dir) ?? dir
		return "Slyed has not been set up for \(root). Put one question to the user with the AskUserQuestion tool, never as plain text in your reply: the question \"Which parts of Slyed are on in \(root)?\", the header \"Slyed\", multiSelect true, and exactly three options, \"Graphs\" (the code index and the graph store, reached with slyed index and slyed graph), \"Memory\" (what the user ruled, recalled at session start and on each prompt) and \"Tasks\" (the board, the agents it hands work to, the review of plans and the push gate); none picked means Slyed stays silent in this folder. Then, when parts are picked, put a second question the same way, \"Which reply and output formatting rules does \(root) follow?\", the header \"Reply rules\", with the rules files you find under the user and the project .claude folders as options and an other option; run slyed project on --parts <the parts picked, lowercase, separated by commas> --root \(root) --reply <the rules named> (leave --reply out when the user names none), which also writes the project deletion permissions into .claude/settings.local.json. Run slyed project off --root \(root) when none is picked, never edit .claude/settings.local.json yourself. On on, pass on to the user the line it prints about loading the plugins. On off, tell the user that Slyed is switched off for this folder and that it takes effect when the session is restarted. After that, carry on with what the user asked for in this prompt. Until the answer, Slyed does nothing in this folder and creates nothing here."
	}

	static func reload(_ dir: String) -> String {
		let root = root(dir) ?? dir
		let first = Tools.parts.contains(where: { Tools.enabled(Tools.part($0), root) }) ? "" : "Run slyed project on --root \(root) first, it switches the plugin on for this folder. "
		return "Slyed is on in \(root) and its full plugin is not loaded in this session. \(first)Tell the user in one line that the full Slyed plugin is set up for this folder and that /reload-plugins loads it into this session now, or claude --continue after a restart. Then carry on with what the user asked for."
	}

	static func show(_ root: String, _ piped: Bool) {
		let found = held(root)
		let facts = Tasks.facts(of: root)
		let rules = store()?.rows("SELECT id, kind, target, systems, at FROM project_rules WHERE project_id = (SELECT id FROM projects WHERE root = ?) ORDER BY id", [root]) ?? []
		if piped {
			Base.say(Base.text(["root": root, "state": found.state.isEmpty ? "unasked" : found.state, "systems": Dictionary(uniqueKeysWithValues: systems.map { ($0, found.state == "on" && !found.off.contains($0)) }),
				"parts": Dictionary(uniqueKeysWithValues: Tools.parts.map { ($0, found.state == "on" && !found.off.contains(Tools.systemOf[$0] ?? "")) }),
				"reply": facts["reply"] as? String ?? "", "plugins": facts["plugins"] as? [String] ?? [], "allow": Permissions.managed(root).allow,
				"rules": rules.map { ["id": $0.int(0), "kind": $0.text(1), "target": $0.text(2), "systems": $0.text(3).split(separator: ",").map(String.init), "at": $0.text(4)] as Json }] as Json))
			return
		}
		Base.say("\(root)  " + (found.state.isEmpty ? "not asked yet, every system waits" : found.state))
		for name in Tools.parts {
			Base.say("  part \(name)  " + (found.state == "on" && !found.off.contains(Tools.systemOf[name] ?? "") ? "on" : "off"))
		}
		for system in systems {
			Base.say("  \(system)  " + (found.state == "on" && !found.off.contains(system) ? "on" : "off"))
		}
		if let reply = facts["reply"] as? String { Base.say("  reply rules  \(reply)") }
		for plugin in facts["plugins"] as? [String] ?? [] { Base.say("  plugin  \(plugin)") }
		for entry in Permissions.managed(root).allow { Base.say("  allow  \(entry)") }
		for rule in rules {
			Base.say("  rule \(rule.int(0))  \(rule.text(1)) \(rule.text(2))  left out of " + (rule.text(3).isEmpty ? "every system" : rule.text(3)))
		}
	}

	static let moved = [
		{ () -> String in
			let columns = Tasks.columns.filter { $0 != "id" && $0 != "created_at" }
			return "INSERT INTO tasks (project_id, id, slug, words, created_at, " + columns.joined(separator: ", ") + ") SELECT ?1, t.id, t.slug, t.words, t.created_at, " + columns.map { "coalesce((SELECT f.value FROM old.task_fields f WHERE f.task_id = t.id AND f.key = '\($0)'), '')" }.joined(separator: ", ") + " FROM old.tasks t"
		}(),
		"INSERT INTO task_revisions (project_id, task_id, agent, at, key, from_value, to_value) SELECT ?1, task_id, agent, at, key, from_value, to_value FROM old.task_revisions ORDER BY id",
		"INSERT INTO task_board_revisions (project_id, key, agent, at, from_value, to_value) SELECT ?1, key, agent, at, from_value, to_value FROM old.task_board_revisions ORDER BY id",
		"INSERT INTO questions (project_id, task_id, session, label, point, text, asked_by, asked_at, answer, answered_by, answered_at, why, shape, choices) SELECT ?1, task_id, session, label, point, text, asked_by, asked_at, answer, answered_by, answered_at, why, shape, choices FROM old.task_questions ORDER BY id",
		"INSERT INTO questions (project_id, task_id, session, label, point, text, asked_at, answer, answered_by, answered_at) SELECT ?1, NULL, session, label, point, text, asked_at, answer, answered_by, answered_at FROM old.session_questions ORDER BY id",
		"INSERT INTO task_sections (project_id, task_id, heading, body, agent, at) SELECT ?1, task_id, heading, body, agent, at FROM old.task_sections ORDER BY id",
		"INSERT INTO task_notes (project_id, task_id, n, agent, state, commit_sha, line, body, at) SELECT ?1, task_id, n, agent, state, commit_sha, line, body, at FROM old.task_notes ORDER BY id",
		"INSERT INTO task_changes (project_id, task_id, commit_sha, author, at, subject, path, added, removed) SELECT ?1, task_id, commit_sha, author, at, subject, path, added, removed FROM old.task_changes ORDER BY id",
		"INSERT INTO task_change_symbols (change_id, kind, name, line, end_line) SELECT n.id, s.kind, s.name, s.line, s.end_line FROM old.task_change_symbols s JOIN old.task_changes o ON o.id = s.change_id JOIN main.task_changes n ON n.project_id = ?1 AND n.task_id = o.task_id AND n.commit_sha = o.commit_sha AND n.path = o.path",
		"INSERT OR IGNORE INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at) SELECT ?1, 'task', task_id, CASE rel WHEN 'file' THEN 'changes' ELSE rel END, CASE rel WHEN 'file' THEN 'file' ELSE 'task' END, target, CASE rel WHEN 'file' THEN target ELSE '' END, commit_sha, at FROM old.task_links",
		"INSERT INTO task_steps (project_id, task_id, n, path, line, symbol, what) SELECT ?1, task_id, n, path, line, symbol, what FROM old.task_steps",
		"INSERT INTO task_gates (project_id, task_id, ran, exit, cause, head, output, status, at) SELECT ?1, task_id, ran, exit, cause, head, output, status, at FROM old.task_gates ORDER BY id",
		"INSERT INTO task_outcomes (project_id, task_id, seconds, turns, gate_runs, gate_first, reopens, rejections, lines_added, lines_removed, first_pass, at) SELECT ?1, task_id, seconds, turns, gate_runs, gate_first, reopens, rejections, lines_added, lines_removed, first_pass, at FROM old.task_outcomes",
		"INSERT INTO task_outcome_models (project_id, task_id, agent, model, input, output, cache_write, cache_read, turns) SELECT ?1, task_id, agent, model, input, output, cache_write, cache_read, turns FROM old.task_outcome_models",
		"INSERT INTO changelog_targets (project_id, folder, at) SELECT ?1, folder, at FROM old.changelog_targets",
		"INSERT INTO changelog_entries (project_id, version, description, written_path, written_at, at) SELECT ?1, version, description, written_path, written_at, at FROM old.changelog_entries ORDER BY id",
		"INSERT OR IGNORE INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at) SELECT ?1, 'changelog_entry', n.id, CASE i.included WHEN 1 THEN 'includes' ELSE 'excludes' END, 'task', i.task_id, '', '', n.at FROM old.changelog_items i JOIN old.changelog_entries o ON o.id = i.entry_id JOIN main.changelog_entries n ON n.project_id = ?1 AND n.version = o.version",
		"INSERT INTO changelog_lines (entry_id, n, text, route, task_id, origin, status, comment, at) SELECT n.id, l.n, l.text, l.route, l.task_id, l.origin, l.status, l.comment, l.at FROM old.changelog_lines l JOIN old.changelog_entries o ON o.id = l.entry_id JOIN main.changelog_entries n ON n.project_id = ?1 AND n.version = o.version ORDER BY l.id",
		"INSERT INTO design_boards (project_id, name, kind, round, at) SELECT ?1, name, kind, round, at FROM old.design_boards ORDER BY id",
		"INSERT INTO design_images (board_id, name, source, hash, width, height, image, thumb, palette, note, round, at) SELECT n.id, i.name, i.source, i.hash, i.width, i.height, i.image, i.thumb, i.palette, i.note, i.round, i.at FROM old.design_images i JOIN old.design_boards o ON o.id = i.board_id JOIN main.design_boards n ON n.project_id = ?1 AND n.name = o.name ORDER BY i.id",
		"INSERT INTO design_pins (image_id, n, x, y, w, h, text, status, round, at) SELECT m.id, p.n, p.x, p.y, p.w, p.h, p.text, p.status, p.round, p.at FROM old.design_pins p JOIN old.design_images i ON i.id = p.image_id JOIN old.design_boards o ON o.id = i.board_id JOIN main.design_boards n ON n.project_id = ?1 AND n.name = o.name JOIN main.design_images m ON m.board_id = n.id AND m.hash = i.hash ORDER BY p.id",
		"INSERT INTO design_concepts (project_id, name, chosen, palette, spec, at) SELECT ?1, name, chosen, palette, spec, at FROM old.design_concepts ORDER BY id",
		"INSERT OR IGNORE INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at) SELECT ?1, 'concept', c.id, 'takes', 'image', m.id, x.takes, '', c.at FROM old.design_concept_images x JOIN old.design_concepts oc ON oc.id = x.concept_id JOIN main.design_concepts c ON c.project_id = ?1 AND c.name = oc.name JOIN old.design_images i ON i.id = x.image_id JOIN old.design_boards o ON o.id = i.board_id JOIN main.design_boards n ON n.project_id = ?1 AND n.name = o.name JOIN main.design_images m ON m.board_id = n.id AND m.hash = i.hash",
	]

	static let shared = [
		"/.slycbar/projects.db": [
			"INSERT INTO projects (root, state, at) SELECT root, state, at FROM old.projects WHERE true ON CONFLICT (root) DO UPDATE SET state = excluded.state, at = excluded.at",
			"INSERT OR REPLACE INTO project_systems (project_id, system, state, at) SELECT p.id, s.system, s.state, s.at FROM old.project_systems s JOIN main.projects p ON p.root = s.root",
			"INSERT OR IGNORE INTO project_rules (project_id, kind, target, systems, at) SELECT p.id, r.kind, r.target, r.systems, r.at FROM old.project_rules r JOIN main.projects p ON p.root = r.root ORDER BY r.id",
		],
		"/.slycbar/scout.db": [
			"INSERT OR IGNORE INTO scout_sources (kind, name, query, active, at) SELECT kind, name, query, active, at FROM old.scout_sources ORDER BY id",
			"INSERT OR IGNORE INTO scout_items (id, key, source, kind, title, url, link, image, score, description, language, topics, readme, hash, mark, note, first_seen, last_seen) SELECT id, key, source, kind, title, url, link, image, score, description, language, topics, readme, hash, mark, note, first_seen, last_seen FROM old.scout_items",
			"INSERT OR IGNORE INTO scout_scores (item_id, day, score) SELECT item_id, day, score FROM old.scout_scores",
			"INSERT INTO scout_runs (at, seconds, fresh, changed, same, failed) SELECT at, seconds, fresh, changed, same, failed FROM old.scout_runs WHERE NOT EXISTS (SELECT 1 FROM main.scout_runs) ORDER BY id",
		],
	]

	static func take(_ store: Store, _ path: String, _ statements: [String], _ project: Int?, after: (() -> Void)? = nil) -> Bool {
		guard store.exec("ATTACH DATABASE ? AS old", [path]) else { return false }
		defer { store.run("DETACH DATABASE old") }
		let done = store.transaction {
			for sql in statements {
				store.exec(sql, project.map { [$0] } ?? [])
			}
		}
		if done { after?() }
		return done
	}

	static func adopt(_ store: Store, _ roots: [String]) -> Int32 {
		let fm = FileManager.default
		var failed = false
		for (file, statements) in shared.sorted(by: { $0.key < $1.key }) where fm.fileExists(atPath: Base.home + file) {
			let done = take(store, Base.home + file, statements, nil)
			failed = failed || !done
			Base.say("project: ~\(file) " + (done ? "taken in" : "failed, \(store.error)"))
			if done { Base.say("  rm \(Base.home + file) \(Base.home + file)-shm \(Base.home + file)-wal") }
		}
		for root in roots {
			let path = root + "/.claude/slycbar.db"
			guard fm.fileExists(atPath: path) else { continue }
			guard let project = Index.project(store, root, create: true) else {
				failed = true
				continue
			}
			if store.rows("SELECT 1 FROM tasks WHERE project_id = ?1 UNION ALL SELECT 1 FROM design_boards WHERE project_id = ?1 UNION ALL SELECT 1 FROM changelog_entries WHERE project_id = ?1 LIMIT 1", [project]).isEmpty {
				guard take(store, path, moved, project, after: {
					let keys = GraphStore.relational.keys.sorted().map { "'" + $0 + "'" }.joined(separator: ", ")
					for held in store.rows("SELECT task_id, key, value FROM old.task_fields WHERE key IN (\(keys))") {
						Tasks.related(project, held.int(0), [held.text(1): held.text(2)])
					}
				}) else {
					failed = true
					Base.say("project: \(root) failed, \(store.error)")
					continue
				}
				Index.graph()?.importLinks(from: store, force: true)
			}
			known[root] = nil
			let summary = Index.refresh(root, full: true)
			Base.say("project: \(root) taken in, \(store.rows("SELECT count(*) FROM tasks WHERE project_id = ?", [project]).first?.int(0) ?? 0) tasks" + (summary.map { ", " + Index.report($0) } ?? ""))
			Base.say("  rm \(path) \(path)-shm \(path)-wal")
		}
		return failed ? 1 : 0
	}

	static func linked(_ root: String) -> [[String: String]] {
		let listed = Base.run("/usr/bin/git", ["-C", root, "worktree", "list", "--porcelain"])
		guard listed.code == 0 else { return [] }
		var found: [[String: String]] = []
		for block in listed.out.components(separatedBy: "\n\n") {
			var one: [String: String] = [:]
			for line in block.split(separator: "\n") {
				let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
				one[String(parts[0])] = parts.count > 1 ? String(parts[1]) : ""
			}
			if one["worktree"] != nil { found.append(one) }
		}
		return Array(found.dropFirst())
	}

	private struct Facts {
		var made: [String]
		var apart: [Int]
		var merged: Bool
	}

	private static var facts: [String: (key: String, byHead: [String: Facts])] = [:]

	private static func touched(_ path: String) -> Double {
		var info = stat()
		guard stat(path, &info) == 0 else { return 0 }
		return Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
	}

	private static func sweep(_ dir: String) -> String {
		var latest = touched(dir), count = 0
		if let walk = FileManager.default.enumerator(atPath: dir) {
			for case let name as String in walk {
				latest = max(latest, touched(dir + "/" + name))
				count += 1
			}
		}
		return "\(latest)#\(count)"
	}

	/// One string that changes when a ref, a HEAD, the packed refs, the stash or the list of linked worktrees of the repo moves; the same string means the same refs.
	public static func stamp(_ repo: String) -> String {
		let fm = FileManager.default
		var own = repo + "/.git"
		var folder: ObjCBool = false
		guard fm.fileExists(atPath: own, isDirectory: &folder) else { return "" }
		if !folder.boolValue {
			let link = Base.read(own).trimmingCharacters(in: .whitespacesAndNewlines)
			guard link.hasPrefix("gitdir: ") else { return "" }
			let target = String(link.dropFirst(8))
			own = target.hasPrefix("/") ? target : repo + "/" + target
		}
		var common = own
		let shared = Base.read(own + "/commondir").trimmingCharacters(in: .whitespacesAndNewlines)
		if !shared.isEmpty {
			common = shared.hasPrefix("/") ? shared : own + "/" + shared
		}
		return [own + "/HEAD", own + "/logs/HEAD", common + "/HEAD", common + "/packed-refs", common + "/logs/refs/stash"].map { "\(touched($0))" }.joined(separator: "|") + "|" + sweep(common + "/refs") + "|" + sweep(common + "/worktrees")
	}

	private static func gather(_ root: String, _ heads: [String], _ lister: (String) -> Facts) -> [String: Facts] {
		var found: [String: Facts] = [:]
		var made: [String: [String]] = [:]
		let logged = Base.run("/usr/bin/git", ["-C", root, "log", "--no-walk=unsorted", "--format=%H%x1f%h%x1f%cI%x1f%s%x1e"] + heads).out
		for record in logged.components(separatedBy: "\u{1e}") {
			let parts = record.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\u{1f}")
			if parts.count > 1 { made[parts[0]] = Array(parts.dropFirst()) }
		}
		var apart: [String: [Int]] = [:]
		for line in Base.run("/usr/bin/git", ["-C", root, "for-each-ref", "--format=%(objectname) %(ahead-behind:HEAD)", "refs/heads"]).out.split(separator: "\n") {
			let parts = line.split(separator: " ").map(String.init)
			if parts.count == 3, let ahead = Int(parts[1]), let behind = Int(parts[2]) { apart[parts[0]] = [behind, ahead] }
		}
		for head in heads {
			guard let when = made[head], let counts = apart[head] else {
				found[head] = lister(head)
				continue
			}
			found[head] = Facts(made: when, apart: counts, merged: counts[1] == 0)
		}
		return found
	}

	public static func worktrees(_ root: String, _ store: Store) -> [[String: Any]] {
		let project = Index.project(store, root)
		let primary = Base.run("/usr/bin/git", ["-C", root, "branch", "--show-current"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
		let list = linked(root)
		let heads = Array(Set(list.compactMap { $0["HEAD"] }.filter { !$0.isEmpty })).sorted()
		let key = stamp(root) + "\n" + heads.joined(separator: " ")
		lock.lock()
		let kept = facts[root]?.key == key ? facts[root]?.byHead : nil
		lock.unlock()
		let byHead = kept ?? gather(root, heads) { sha in
			let made = Base.run("/usr/bin/git", ["-C", root, "log", "-1", "--format=%h%x1f%cI%x1f%s", sha]).out.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\u{1f}")
			let apart = Base.run("/usr/bin/git", ["-C", root, "rev-list", "--left-right", "--count", "HEAD..." + sha]).out.split(whereSeparator: { $0 == "\t" || $0 == " " || $0 == "\n" }).map { Int($0) ?? 0 }
			return Facts(made: made, apart: apart, merged: Base.run("/usr/bin/git", ["-C", root, "merge-base", "--is-ancestor", sha, "HEAD"]).code == 0)
		}
		if kept == nil {
			lock.lock()
			facts[root] = (key, byHead)
			lock.unlock()
		}
		var changed = [Int](repeating: 0, count: list.count)
		let slots = NSLock()
		DispatchQueue.concurrentPerform(iterations: list.count) { at in
			guard list[at]["prunable"] == nil else { return }
			let count = Base.run("/usr/bin/git", ["-C", list[at]["worktree"] ?? "", "status", "--porcelain"]).out.split(separator: "\n").count
			slots.lock()
			changed[at] = count
			slots.unlock()
		}
		return list.enumerated().map { at, one in
			let path = one["worktree"] ?? "", sha = one["HEAD"] ?? ""
			let branch = (one["branch"] ?? "").replacingOccurrences(of: "refs/heads/", with: "")
			let prunable = one["prunable"] != nil
			let fact = byHead[sha] ?? Facts(made: [""], apart: [], merged: false)
			let made = fact.made, apart = fact.apart, merged = fact.merged
			let dirty = changed[at]
			let task = project.flatMap { id in
				branch.isEmpty ? nil : store.rows("SELECT id, status FROM tasks WHERE project_id = ? AND tree = ? ORDER BY id DESC", [id, branch]).first
			}
			var entry: Json = ["repo": root, "path": path, "branch": branch, "head": made[0], "date": made.count > 1 ? made[1] : "", "subject": made.count > 2 ? made[2] : "", "ahead": apart.count == 2 ? apart[1] : 0, "behind": apart.count == 2 ? apart[0] : 0, "primary": primary, "merged": merged, "dirty": dirty, "prunable": prunable, "task": NSNull(),
				"stale": prunable || (dirty == 0 && merged && (task.map { $0.text(1) == "done" } ?? true))]
			if let task { entry["task"] = ["id": task.int(0), "status": task.text(1)] as Json }
			return entry
		}
	}

	public static func projects(_ store: Store) -> [String] {
		store.rows("SELECT root FROM projects ORDER BY root").map { $0.text(0) }.filter { FileManager.default.fileExists(atPath: $0) }
	}

	static func trees(_ words: [String], _ named: [String: String], _ piped: Bool) -> Int32 {
		guard let store = store() else { return Base.fail("project: no store at \(Index.database)") }
		let current = root(named["root"].map(Memory.absolute) ?? FileManager.default.currentDirectoryPath)
		let known = projects(store)
		if words.first == "drop" {
			guard words.count > 1 else { return Base.fail(usage, 2) }
			var failed = false
			for given in words.dropFirst() {
				let path = Memory.absolute(given)
				var owner: (repo: String, prunable: Bool)?
				for repo in Array(Set(known + (current.map { [$0] } ?? []))).sorted() where owner == nil {
					if let one = linked(repo).first(where: { $0["worktree"] == path }) { owner = (repo, one["prunable"] != nil) }
				}
				guard let owner else {
					Base.say("project: no linked worktree at \(path) in any project")
					failed = true
					continue
				}
				let ran = Base.run("/bin/sh", ["-c", owner.prunable ? "/usr/bin/git -C \"$0\" worktree prune 2>&1" : "/usr/bin/git -C \"$0\" worktree remove \"$1\" 2>&1", owner.repo, path])
				if ran.code == 0 {
					Base.say("project: " + (owner.prunable ? "pruned the record of " : "removed ") + path)
				} else {
					Base.say(ran.out.trimmingCharacters(in: .whitespacesAndNewlines))
					failed = true
				}
			}
			return failed ? 1 : 0
		}
		guard words.isEmpty else { return Base.fail(usage, 2) }
		guard named["all"] != nil || current != nil else { return Base.fail("project: not inside a git repository; pass --root <path> or --all", 2) }
		for repo in named["all"] != nil ? known : [current!] {
			let found = worktrees(repo, store)
			if piped {
				found.forEach { Base.say(Base.text($0)) }
				continue
			}
			guard !found.isEmpty else { continue }
			Base.say(repo)
			for one in found {
				let task = one["task"] as? Json
				let flags = [(one["ahead"] as? Int ?? 0) > 0 ? "ahead \(one["ahead"] ?? 0)" : "", (one["behind"] as? Int ?? 0) > 0 ? "behind \(one["behind"] ?? 0)" : "", one["merged"] as? Bool == true ? "merged" : "", (one["dirty"] as? Int ?? 0) > 0 ? "dirty \(one["dirty"] ?? 0)" : "", one["prunable"] as? Bool == true ? "prunable" : "", task.map { "task \($0["id"] ?? 0) \($0["status"] ?? "")" } ?? "", one["stale"] as? Bool == true ? "stale" : ""].filter { !$0.isEmpty }
				Base.say("  \((one["branch"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "(detached)")  \(Memory.tag(one["path"] as? String ?? ""))  \(String((one["date"] as? String ?? "").prefix(10)))  \(one["head"] ?? "")" + (flags.isEmpty ? "" : "  " + flags.joined(separator: ", ")))
			}
		}
		return 0
	}

	static func run(_ args: [String]) -> Int32 {
		let (named, words) = Memory.options(Array(args.dropFirst()))
		let piped = named["json"] != nil || isatty(1) == 0
		if args.first == "import", named["all"] != nil {
			guard let store = store() else { return Base.fail("project: no store at \(Index.database)") }
			let found = Base.run("/usr/bin/find", Memory.roots + ["-maxdepth", "6", "-name", "slycbar.db", "-path", "*/.claude/slycbar.db", "-not", "-path", "*/node_modules/*"]).out.split(separator: "\n").map { Memory.dirname(Memory.dirname(String($0))) }
			return adopt(store, found.sorted())
		}
		if args.first == "worktrees" {
			return trees(words, named, piped)
		}
		let folder = named["root"].map(Memory.absolute) ?? FileManager.default.currentDirectoryPath
		let root = root(folder) ?? folder
		guard let store = store() else { return Base.fail("project: no store at \(Index.database)") }
		if args.first == "import" {
			return adopt(store, [root])
		}
		let changing = ["on", "off", "rule"].contains(args.first ?? "")
		let project = Index.project(store, root, create: changing) ?? 0
		defer { if changing { Base.notify("project", root) } }
		let stamp = Tasks.stamp()
		switch args.first ?? "" {
		case "", "--json", "--root":
			show(root, piped)
			return 0
		case "ask":
			Base.say(question(root))
			return 0
		case "facts":
			var given: Json?
			if words == ["-"] {
				guard let read = Base.parse(String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)) else { return Base.fail("project: the facts on stdin are a json object", 2) }
				given = read
			} else if words.count > 1 {
				guard let value = try? JSONSerialization.jsonObject(with: Data(words[1...].joined(separator: " ").utf8), options: .fragmentsAllowed) else { return Base.fail("project: \(words[0]) is given as json", 2) }
				given = [words[0]: value]
			}
			guard let given else {
				let held = Tasks.facts(of: root)
				Base.say(words.first.map { Base.text(["value": held[$0] ?? NSNull()] as Json) } ?? Base.text(held, pretty: true))
				return 0
			}
			guard Tasks.facts(put: given, of: root) else { return Base.fail("project: the facts were not stored, \(store.error)") }
			Base.say(Base.text(Tasks.facts(of: root), pretty: true))
			return 0
		case "on", "off":
			if let sid = named["session"] { return Side.session(.slyed, sid, on: args[0] == "on") }
			var picked = words.filter { systems.contains($0) }
			guard picked.count == words.count else { return Base.fail("project: the systems are " + systems.joined(separator: ", "), 2) }
			// --parts names the parts the init question was answered with: their systems go on, the systems of the others off.
			var left: [String] = []
			if let given = named["parts"] {
				let chosen = given.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
				guard args[0] == "on", chosen.allSatisfy(Tools.parts.contains), !chosen.isEmpty else { return Base.fail("project: --parts goes with on and names parts of " + Tools.parts.joined(separator: ", "), 2) }
				picked = systems.filter { system in chosen.contains { group[$0]?.contains(system) == true } }
				left = systems.filter { !picked.contains($0) }
			}
			let was = held(root).state
			let settings = root + "/.claude/settings.local.json"
			let excluded = args[0] == "off" && picked.isEmpty
			let included = args[0] == "on"
			let set = Tools.switched(Tools.full, settings)
			guard let chosen = Permissions.choice(root, named) else { return Base.fail("project: --plugins takes plugin names as name@marketplace, separated by commas", 2) }
			var wrote = Permissions.managed(root)
			let granted = included && (picked.isEmpty || named["parts"] != nil)
			if excluded || (included ? set != true : set == false) || (granted && Permissions.pending(settings, root, chosen.plugins)) {
				guard Tools.merge(settings, { all in
					var plugins = all["enabledPlugins"] as? Json ?? [:]
					plugins[Tools.full] = excluded ? false : included ? true : nil
					all["enabledPlugins"] = plugins.isEmpty ? nil : plugins
					if excluded || granted { Permissions.write(&all, root, chosen.plugins, &wrote, on: granted) }
				}) else { return Base.fail("project: \(settings) is not json and is left as it is, nothing changed", 2) }
			}
			store.transaction {
				if excluded {
					store.exec("INSERT INTO projects (root, state, at) VALUES (?, 'off', ?) ON CONFLICT (root) DO UPDATE SET state = 'off', at = excluded.at", [root, stamp])
					return
				}
				if was != "on" {
					store.exec("INSERT INTO projects (root, state, at) VALUES (?, 'on', ?) ON CONFLICT (root) DO UPDATE SET state = 'on', at = excluded.at", [root, stamp])
					if args[0] == "on", !picked.isEmpty, was.isEmpty {
						for system in systems where !picked.contains(system) {
							store.exec("INSERT INTO project_systems (project_id, system, state, at) VALUES ((SELECT id FROM projects WHERE root = ?), ?, 'off', ?) ON CONFLICT (project_id, system) DO UPDATE SET state = excluded.state, at = excluded.at", [root, system, stamp])
						}
					}
				}
				for system in picked {
					store.exec("INSERT INTO project_systems (project_id, system, state, at) VALUES ((SELECT id FROM projects WHERE root = ?), ?, ?, ?) ON CONFLICT (project_id, system) DO UPDATE SET state = excluded.state, at = excluded.at", [root, system, args[0], stamp])
				}
				for system in left {
					store.exec("INSERT INTO project_systems (project_id, system, state, at) VALUES ((SELECT id FROM projects WHERE root = ?), ?, 'off', ?) ON CONFLICT (project_id, system) DO UPDATE SET state = excluded.state, at = excluded.at", [root, system, stamp])
				}
			}
			if excluded || granted || named["plugins"] != nil || named["reply"] != nil {
				guard Permissions.store(root, chosen.plugins, chosen.reply, wrote) else { return Base.fail("project: the plugins, the reply rules and the permissions slyed wrote were not stored, \(store.error)") }
			}
			known[root] = nil
			if excluded || included || set != nil {
				let partsOn = Tools.on(root)
				_ = Tools.merge(settings) { all in
					var plugins = all["enabledPlugins"] as? Json ?? [:]
					for name in Tools.parts {
						let key = Tools.part(name)
						plugins[key] = partsOn.contains(name) ? true : (plugins[key] != nil || excluded ? false : nil)
					}
					all["enabledPlugins"] = plugins.isEmpty ? nil : plugins
				}
			}
			show(root, piped)
			if excluded {
				Base.say("project: Slyed is switched off for \(root), \(settings) holds enabledPlugins \(Tools.full) false; it takes effect when the session is restarted")
			} else if included, was != "on" || set != true, Tools.generated(Tools.full) != nil || Tools.installed(Tools.full, root) != nil {
				let carried = Tools.version()
				if let stale = Tools.owned(.slyed).compactMap({ Tools.drift($0, root, carried) }).first {
					guard !Tools.scratch(Base.env, Base.home, NSHomeDirectory()) else {
						Base.say("project: \(settings) holds enabledPlugins \(Tools.full) true, and \(stale); run slyed plugin install --claude, then /reload-plugins in this session")
						return 0
					}
					guard Tools.install("claude", carried, .slyed) == 0 else { return Base.fail("project: \(root) is on and \(settings) holds enabledPlugins \(Tools.full) true, and the plugin install failed at the step named above") }
				}
				Base.say("project: the full Slyed plugin is switched on for \(root), \(settings) holds enabledPlugins \(Tools.full) true; tell the user that /reload-plugins loads it into this session now, or claude --continue after a restart")
			}
			return 0
		case "rule":
			if words.first == "add", words.count >= 3, kinds.contains(words[1]) {
				let parts = (named["systems"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
				guard parts.allSatisfy(systems.contains) else { return Base.fail("project: the systems are " + systems.joined(separator: ", "), 2) }
				let target = words[1] == "path" ? (Memory.absolute(words[2]).hasPrefix(root + "/") ? String(Memory.absolute(words[2]).dropFirst(root.count + 1)) : words[2]) : words[2...].joined(separator: " ")
				store.exec("INSERT INTO project_rules (project_id, kind, target, systems, at) VALUES (?, ?, ?, ?, ?) ON CONFLICT (project_id, kind, target) DO UPDATE SET systems = excluded.systems, at = excluded.at", [project, words[1], target, parts.joined(separator: ","), stamp])
				Base.say("project: \(words[1]) \(target) left out of " + (parts.isEmpty ? "every system" : parts.joined(separator: ", ")))
				return 0
			}
			if words.first == "drop", words.count == 2, let id = Int(words[1]) {
				store.exec("DELETE FROM project_rules WHERE id = ? AND project_id = ?", [id, project])
				Base.say("project: rule \(id) dropped, the item is included again")
				return 0
			}
			return Base.fail(usage, 2)
		case "rules":
			for rule in store.rows("SELECT id, kind, target, systems FROM project_rules WHERE project_id = (SELECT id FROM projects WHERE root = ?) ORDER BY id", [root]) {
				Base.say(piped ? Base.text(["id": rule.int(0), "kind": rule.text(1), "target": rule.text(2), "systems": rule.text(3).split(separator: ",").map(String.init)] as Json) : "\(rule.int(0))  \(rule.text(1))  \(rule.text(2))  " + (rule.text(3).isEmpty ? "every system" : rule.text(3)))
			}
			return 0
		default: return Base.fail(usage, 2)
		}
	}
}

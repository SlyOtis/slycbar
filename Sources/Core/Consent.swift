import Foundation

enum Consent {
	static let usage = "usage: slybar project [--root path] [--json]|on [<system>...]|off [<system>...]|ask|rule add <kind> <target> [--systems a,b]|rule drop <id>|rules [--json]; every command takes --root path, json in a pipe; systems: memory, index, tasks, improve, scout, guard, changelog, design, slides; kinds: path, session, task, record, draft, agent, node, image, board, item, source"
	static let systems = ["memory", "index", "tasks", "improve", "scout", "guard", "changelog", "design", "slides"]
	static let kinds = ["path", "session", "task", "record", "draft", "agent", "node", "image", "board", "item", "source"]
	static let path = Base.env["SLYCBAR_PROJECTS"] ?? Base.home + "/.slycbar/projects.db"
	static let migrations: [String] = [
		"""
		CREATE TABLE projects (
			root TEXT PRIMARY KEY,
			state TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE TABLE project_systems (
			root TEXT NOT NULL,
			system TEXT NOT NULL,
			state TEXT NOT NULL,
			at TEXT NOT NULL,
			PRIMARY KEY (root, system)
		);
		CREATE TABLE project_rules (
			id INTEGER PRIMARY KEY,
			root TEXT NOT NULL,
			kind TEXT NOT NULL,
			target TEXT NOT NULL,
			systems TEXT NOT NULL,
			at TEXT NOT NULL,
			UNIQUE (root, kind, target)
		);
		"""
	]

	private static var opened: Store?
	private static var known: [String: (state: String, off: Set<String>, rules: [(kind: String, target: String, systems: [String])])] = [:]

	static func store() -> Store? {
		if let opened { return opened }
		opened = Store(path, migrations: migrations)
		return opened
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
		if let found = known[root] { return found }
		guard let store = store() else { return ("on", [], []) }
		var state = store.rows("SELECT state FROM projects WHERE root = ?", [root]).first?.text(0) ?? ""
		if state.isEmpty, [root + "/.claude/slycbar.db", root + "/.claude/slyed.json"].contains(where: { FileManager.default.fileExists(atPath: $0) }) || !Base.read(root + "/.claude/memory.jsonl").isEmpty {
			store.exec("INSERT OR IGNORE INTO projects (root, state, at) VALUES (?, 'on', ?)", [root, Tasks.stamp()])
			state = "on"
		}
		let off = Set(store.rows("SELECT system FROM project_systems WHERE root = ? AND state = 'off'", [root]).map { $0.text(0) })
		let rules = store.rows("SELECT kind, target, systems FROM project_rules WHERE root = ?", [root]).map { (kind: $0.text(0), target: $0.text(1), systems: $0.text(2).split(separator: ",").map(String.init)) }
		known[root] = (state, off, rules)
		return known[root]!
	}

	static func allows(_ dir: String, _ system: String) -> Bool {
		guard let root = root(dir) else { return true }
		let found = held(root)
		return found.state == "on" && !found.off.contains(system)
	}

	static func asked(_ dir: String) -> Bool {
		guard let root = root(dir) else { return true }
		return !held(root).state.isEmpty
	}

	static func ruled(_ dir: String, _ kind: String, _ target: String, _ system: String) -> Bool {
		guard let root = root(dir) else { return false }
		return held(root).rules.contains { rule in
			rule.kind == kind && (rule.systems.isEmpty || rule.systems.contains(system)) && (rule.target == target || ["path", "node"].contains(kind) && target.hasPrefix(rule.target + "/"))
		}
	}

	static func question(_ dir: String) -> String {
		let root = root(dir) ?? dir
		return "slycbar has not been set up for \(root). Before any other work, ask the user one question under Questions, naming this repo: which parts of slycbar to turn on here, as choices: memory (the judge, drafts and recall of rulings), index (the code store, code graph and Grep context), tasks (the task board), improve (the daily improve pass), scout (the feed search for repos), guard (output compression and hints beyond the safety denies), changelog, design, slides (decks and illustrations from markdown and svg in Slyed); or none, which leaves the repo excluded. Until the answer, slycbar creates nothing here. Write the answer with slybar project on <parts> --root \(root), or slybar project off --root \(root) for none."
	}

	static func show(_ root: String, _ piped: Bool) {
		let found = held(root)
		let rules = store()?.rows("SELECT id, kind, target, systems, at FROM project_rules WHERE root = ? ORDER BY id", [root]) ?? []
		if piped {
			Base.say(Base.text(["root": root, "state": found.state.isEmpty ? "unasked" : found.state, "systems": Dictionary(uniqueKeysWithValues: systems.map { ($0, found.state == "on" && !found.off.contains($0)) }),
				"rules": rules.map { ["id": $0.int(0), "kind": $0.text(1), "target": $0.text(2), "systems": $0.text(3).split(separator: ",").map(String.init), "at": $0.text(4)] as Json }] as Json))
			return
		}
		Base.say("\(root)  " + (found.state.isEmpty ? "not asked yet, every system waits" : found.state))
		for system in systems {
			Base.say("  \(system)  " + (found.state == "on" && !found.off.contains(system) ? "on" : "off"))
		}
		for rule in rules {
			Base.say("  rule \(rule.int(0))  \(rule.text(1)) \(rule.text(2))  left out of " + (rule.text(3).isEmpty ? "every system" : rule.text(3)))
		}
	}

	static func run(_ args: [String]) -> Int32 {
		let (named, words) = Memory.options(Array(args.dropFirst()))
		let piped = named["json"] != nil || isatty(1) == 0
		guard let root = root(named["root"].map(Memory.absolute) ?? FileManager.default.currentDirectoryPath) else { return Base.fail("project: not inside a git repository; pass --root <path>", 2) }
		guard let store = store() else { return Base.fail("project: no store at \(path)") }
		let changing = ["on", "off", "rule"].contains(args.first ?? "")
		defer { if changing { Base.notify("project", root) } }
		let stamp = Tasks.stamp()
		switch args.first ?? "" {
		case "", "--json", "--root":
			show(root, piped)
			return 0
		case "ask":
			Base.say(question(root))
			return 0
		case "on", "off":
			let picked = words.filter { systems.contains($0) }
			guard picked.count == words.count else { return Base.fail("project: the systems are " + systems.joined(separator: ", "), 2) }
			let was = held(root).state
			store.transaction {
				if args[0] == "off", picked.isEmpty {
					store.exec("INSERT INTO projects (root, state, at) VALUES (?, 'off', ?) ON CONFLICT (root) DO UPDATE SET state = 'off', at = excluded.at", [root, stamp])
					return
				}
				if was != "on" {
					store.exec("INSERT INTO projects (root, state, at) VALUES (?, 'on', ?) ON CONFLICT (root) DO UPDATE SET state = 'on', at = excluded.at", [root, stamp])
					if args[0] == "on", !picked.isEmpty, was.isEmpty {
						for system in systems where !picked.contains(system) {
							store.exec("INSERT OR REPLACE INTO project_systems (root, system, state, at) VALUES (?, ?, 'off', ?)", [root, system, stamp])
						}
					}
				}
				for system in picked {
					store.exec("INSERT OR REPLACE INTO project_systems (root, system, state, at) VALUES (?, ?, ?, ?)", [root, system, args[0], stamp])
				}
			}
			known[root] = nil
			show(root, piped)
			return 0
		case "rule":
			if words.first == "add", words.count >= 3, kinds.contains(words[1]) {
				let parts = (named["systems"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
				guard parts.allSatisfy(systems.contains) else { return Base.fail("project: the systems are " + systems.joined(separator: ", "), 2) }
				let target = words[1] == "path" ? (Memory.absolute(words[2]).hasPrefix(root + "/") ? String(Memory.absolute(words[2]).dropFirst(root.count + 1)) : words[2]) : words[2...].joined(separator: " ")
				store.exec("INSERT INTO project_rules (root, kind, target, systems, at) VALUES (?, ?, ?, ?, ?) ON CONFLICT (root, kind, target) DO UPDATE SET systems = excluded.systems, at = excluded.at", [root, words[1], target, parts.joined(separator: ","), stamp])
				Base.say("project: \(words[1]) \(target) left out of " + (parts.isEmpty ? "every system" : parts.joined(separator: ", ")))
				return 0
			}
			if words.first == "drop", words.count == 2, let id = Int(words[1]) {
				store.exec("DELETE FROM project_rules WHERE id = ? AND root = ?", [id, root])
				Base.say("project: rule \(id) dropped, the item is included again")
				return 0
			}
			return Base.fail(usage, 2)
		case "rules":
			for rule in store.rows("SELECT id, kind, target, systems FROM project_rules WHERE root = ? ORDER BY id", [root]) {
				Base.say(piped ? Base.text(["id": rule.int(0), "kind": rule.text(1), "target": rule.text(2), "systems": rule.text(3).split(separator: ",").map(String.init)] as Json) : "\(rule.int(0))  \(rule.text(1))  \(rule.text(2))  " + (rule.text(3).isEmpty ? "every system" : rule.text(3)))
			}
			return 0
		default: return Base.fail(usage, 2)
		}
	}
}

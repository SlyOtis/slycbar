import Kit
import Foundation
import Store

extension Tools {
	static func running() -> Bool {
		Base.alive(Int(State.feed("pid").body) ?? 0)
	}

	static func open() -> Int32 {
		if running() {
			Base.notify("tray", "show")
			return 0
		}
		let task = Process()
		task.executableURL = URL(fileURLWithPath: Base.barApp + "/Contents/MacOS/slycbar")
		task.arguments = ["show"]
		task.environment = Base.env.filter { !$0.key.hasPrefix("CLAUDE") || $0.key == "CLAUDE_CONFIG_DIR" }
		task.standardInput = FileHandle.nullDevice
		task.standardOutput = FileHandle.nullDevice
		task.standardError = FileHandle.nullDevice
		do {
			try task.run()
		} catch {
			return Base.fail("slycbar.app is not installed, run slycbar install")
		}
		return 0
	}

	static func settings(_ args: [String]) -> Int32 {
		guard let store = Index.open() else { return Base.fail("settings: no store at \(Index.database)") }
		var stored: Json = [:]
		for row in store.rows("SELECT key, value FROM settings") {
			let kind = Tools.standard(row.text(0))
			if kind is Bool {
				stored[row.text(0)] = row.text(1) == "true"
			} else if kind is Double {
				stored[row.text(0)] = Double(row.text(1))
			} else {
				stored[row.text(0)] = row.text(1)
			}
		}
		guard let key = args.first else {
			Base.say(Base.text(defaults.merging(stored) { _, set in set }, pretty: true))
			return 0
		}
		guard let standard = Tools.standard(key) else { return Base.fail("unknown setting \(key), one of " + defaults.keys.sorted().joined(separator: ", ")) }
		guard args.count > 1 else {
			Base.say(Base.text(["value": stored[key] ?? standard]))
			return 0
		}
		if standard is Bool {
			guard args[1] == "true" || args[1] == "false" else { return Base.fail("\(key) is true or false") }
			stored[key] = args[1] == "true"
		} else if standard is Double {
			guard let number = Double(args[1]) else { return Base.fail("\(key) is a number") }
			stored[key] = number
		} else if (standard as? String)?.hasPrefix("#") == true {
			guard args[1].range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil else { return Base.fail("\(key) is a colour as #rrggbb") }
			stored[key] = args[1].lowercased()
		} else {
			stored[key] = args[1...].joined(separator: " ")
		}
		let at = ISO8601DateFormatter()
		at.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		let kept = "\(stored[key] ?? "")" != "\(standard)"
		guard kept ? store.exec("INSERT INTO settings (key, value, at) VALUES (?, ?, ?) ON CONFLICT (key) DO UPDATE SET value = excluded.value, at = excluded.at", [key, "\(stored[key] ?? "")", at.string(from: Date())]) : store.exec("DELETE FROM settings WHERE key = ?", [key]) else { return Base.fail("settings: \(key) was not stored, \(store.error)") }
		Base.say(Base.text(defaults.merging(stored) { _, set in set }, pretty: true))
		return 0
	}

	static func widget() -> Int32 {
		if FileManager.default.fileExists(atPath: Base.editApp) {
			Base.run("/usr/bin/open", ["-g", "slycbar://reload"])
		}
		return 0
	}

	static func edit(_ args: [String]) -> Int32 {
		guard var path = args.first else { return Base.fail("usage: slyed edit <path> [line] [end]", 2) }
		if !path.hasPrefix("/") {
			path = FileManager.default.currentDirectoryPath + "/" + path
		}
		guard FileManager.default.fileExists(atPath: path) else { return Base.fail("no file at \(path)") }
		guard FileManager.default.fileExists(atPath: Base.editApp) else { return Base.fail("Slyed is not installed, run slyed install") }
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-_.~")
		var url = "slyed://open?path=" + (path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path)
		if args.count > 1 {
			url += "&line=" + args[1]
		}
		if args.count > 2 {
			url += "&end=" + args[2]
		}
		for _ in 0..<25 where !running() && Base.run("/bin/launchctl", ["print", "gui/\(getuid())/" + Base.agent]).code == 0 {
			Thread.sleep(forTimeInterval: 0.2)
		}
		return Base.run("/usr/bin/open", [url]).code
	}

	static func server(_ args: [String]) -> Int32 {
		guard let path = args.first else { return Base.fail("usage: slyed server <path> [install]", 2) }
		let name = (path as NSString).lastPathComponent.lowercased()
		let ext = name.contains(".") ? (name as NSString).pathExtension : name
		let own = (try? JSONSerialization.jsonObject(with: Data(Base.read(NSHomeDirectory() + "/.slycbar/servers.json").utf8))) as? [Json] ?? []
		let all = own + ((try? JSONSerialization.jsonObject(with: Data(Base.read(Base.here + "/editor/servers.json").utf8))) as? [Json] ?? []).filter { entry in !own.contains { $0["name"] as? String == entry["name"] as? String } }
		guard let entry = all.first(where: { ($0["languages"] as? Json)?[ext] != nil || ($0["languages"] as? Json)?[name] != nil }) else {
			guard Base.run("brew", ["--version"]).code == 0 else { return Base.fail("brew is missing") }
			let found = Base.run("brew", ["search", "/(^|-)\(ext)(-|_)?(language-server|lsp|ls)$/"]).out.split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("==>") }
			Base.say(Base.text(["server": NSNull(), "extension": ext, "brew": found] as Json, pretty: true))
			return 0
		}
		let check = entry["check"] as? String ?? "false"
		let install = entry["install"] as? String ?? "false"
		if args.count > 1, args[1] == "install", Base.shell(check) != 0 {
			_ = Base.shell(install + " >&2", quiet: false)
		}
		Base.say(Base.text(["server": entry["name"] ?? NSNull(), "installed": Base.shell(check) == 0, "install": install] as Json, pretty: true))
		return 0
	}

	/// A store that is not the home store, read without its own cache, is a scratch store: the legacy files of the real home are not read into it.
	static func apart(_ path: String, _ env: [String: String] = Base.env, _ home: String = Base.home) -> Bool {
		env["SLYCBAR_CACHE"] == nil && (env["SLYCBAR_DB"] != nil || path != home + "/.slycbar/slycbar.db")
	}

	static func take(_ store: Store, _ roots: [String]) {
		guard !store.held else { return }
		let fm = FileManager.default
		let stamp = Tasks.stamp()
		let keys = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"]
		let folder = (store.path as NSString).deletingLastPathComponent
		let apart = Tools.apart(store.path)
		let marked = Set(store.rows("SELECT path FROM legacy_files").map { $0.text(0) })
		var legacy: [(path: String, table: String, sql: String, rows: [[Any?]])] = []
		let usage = "INSERT INTO account_usage (\(Accounts.usageColumns)) SELECT " + (1...17).map { "?\($0)" }.joined(separator: ", ") + " WHERE EXISTS (SELECT 1 FROM accounts WHERE email = ?1) ON CONFLICT DO NOTHING"
		let facts = "INSERT INTO project_facts (project_id, key, name, kind, value) VALUES ((SELECT id FROM projects WHERE root = ?), ?, ?, ?, ?) ON CONFLICT DO NOTHING"
		var sources: [(String, String, String)] = [
			(folder + "/hosts.json", "hosts", "INSERT INTO hosts (host, version, at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING"),
			(folder + "/settings.json", "settings", "INSERT INTO settings (key, value, at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING"),
			(Base.cache + "/impact.json", "transcript_tallies", "INSERT INTO transcript_tallies (path, size, changed, input, cache_write, cache_read, output) VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING"),
			(Base.tray + "/accounts.json", "accounts", "INSERT INTO accounts (email, name, org, plan) VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING"),
			(Base.tray + "/usage.json", "account_usage", usage),
			(Base.tray + "/active", "accounts.active", "UPDATE accounts SET active = true WHERE email = ? AND NOT EXISTS (SELECT 1 FROM accounts WHERE active)"),
		]
		for root in roots {
			sources.append((root + "/.claude/slyed.json", "project_facts", facts))
		}
		for (path, table, sql) in sources where fm.fileExists(atPath: path) && !marked.contains(path) && !(apart && path.hasPrefix(Base.cache)) {
			let lines = table == "accounts.active" ? Base.read(path).split(separator: "\n").map(String.init) : []
			guard let read = table == "accounts.active" ? (lines.count > 1 ? [lines[1]: lines[0]] : [:]) : Base.parse(Base.read(path)) else {
				FileHandle.standardError.write(Data("store: \(path) is not json and is left as it is\n".utf8))
				continue
			}
			var rows: [[Any?]] = []
			for (key, value) in read.sorted(by: { $0.key < $1.key }) {
				switch table {
				case "hosts":
					if let version = value as? String { rows.append([key, version, stamp]) }
				case "accounts":
					guard let one = value as? Json else { continue }
					rows.append([key, one["name"] as? String ?? key, one["org"] as? String ?? "", one["plan"] as? String ?? ""])
				case "account_usage":
					guard let one = value as? Json else { continue }
					rows.append(Accounts.values(key, one))
				case "accounts.active":
					rows.append([key])
				case "project_facts":
					rows += Tasks.flat(value, []).map { [((path as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent, key] + $0 }
				case "settings":
					guard let kind = Tools.standard(key) else { continue }
					var typed: Any?
					if kind is Bool {
						typed = (value as? NSNumber)?.boolValue
					} else if kind is Double {
						typed = (value as? NSNumber)?.doubleValue
					} else {
						typed = value as? String
					}
					if let typed, "\(typed)" != "\(kind)" { rows.append([key, "\(typed)", stamp]) }
				case "transcript_tallies":
					let stamped = ((value as? Json)?["stamp"] as? String ?? "").split(separator: " ").compactMap { Int($0) }
					guard stamped.count == 2 else { continue }
					rows.append([key, stamped[0], stamped[1]] + keys.map { ((value as? Json)?[$0] as? NSNumber)?.doubleValue ?? 0 })
				default:
					continue
				}
			}
			legacy.append((path, table, sql, rows))
		}
		var taken: [String: Int] = [:]
		guard store.transaction({
			for one in legacy where store.rows("SELECT 1 FROM legacy_files WHERE path = ?", [one.path]).isEmpty {
				if one.table == "project_facts" {
					store.exec("INSERT INTO projects (root, state, at) VALUES (?, '', ?) ON CONFLICT DO NOTHING", [((one.path as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent, stamp])
				}
				store.many(one.sql, one.rows)
				store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [one.path, stamp])
				taken[one.path] = one.rows.count
			}
		}) else {
			FileHandle.standardError.write(Data("store: the legacy files failed, \(store.error)\n".utf8))
			return
		}
		for one in legacy where taken[one.path] != nil {
			FileHandle.standardError.write(Data("store: \(one.path) taken in, \(taken[one.path] ?? 0) rows into \(one.table)\n  rm \(one.path)\n".utf8))
		}
		var imported: [String: Int] = [:]
		let plans = Base.cache + "/plans"
		for name in apart ? [] : ((try? fm.contentsOfDirectory(atPath: plans)) ?? []).sorted() where !name.hasPrefix("questions-") {
			let path = plans + "/" + name + "/plan.json"
			guard fm.fileExists(atPath: path), !marked.contains(path), var plan = Base.parse(Base.read(path)), plan["live"] as? Bool != true else { continue }
			plan["changes"] = (plan["changes"] as? [Json] ?? []).compactMap { change -> Json? in
				var kept = change
				guard let proposed = change["proposed"] as? String, fm.fileExists(atPath: proposed) else { return nil }
				kept["proposed"] = Base.read(proposed)
				kept["base"] = (change["base"] as? String).flatMap { fm.fileExists(atPath: $0) ? Base.read($0) : nil }
				return kept
			}
			if let held = plan["plan_id"] as? Int, store.rows("SELECT 1 FROM plans WHERE id = ?", [held]).isEmpty {
				plan["plan_id"] = nil
			}
			guard let made = Review.write(store, nil, plan) else { continue }
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [path, stamp])
			imported[path] = made
			FileHandle.standardError.write(Data("store: \(path) taken in as review \(made)\n  rm -r \(plans)/\(name)\n".utf8))
		}
		let index = Base.cache + "/plans.json"
		if !apart, fm.fileExists(atPath: index), !marked.contains(index), let held = Base.parse(Base.read(index)) {
			for (sid, path) in held {
				if let path = path as? String, let made = imported[path] {
					store.exec("UPDATE reviews SET gated = true WHERE id = ? AND session = ?", [made, sid])
				}
			}
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [index, stamp])
			FileHandle.standardError.write(Data("store: \(index) taken in\n  rm \(index)\n".utf8))
		}
		for name in apart ? [] : ["resources", "space", "doctor"] {
			let path = Base.tray + "/" + name + ".tsv"
			guard fm.fileExists(atPath: path), !marked.contains(path) else { continue }
			store.exec("INSERT INTO feeds (name, body, at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING", [name, Base.read(path), ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Base.modified(path)))])
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [path, stamp])
			FileHandle.standardError.write(Data("store: \(path) taken in as the feed \(name)\n  rm \(path)\n".utf8))
		}
		let switches = Base.tray + "/switches"
		if !apart, fm.fileExists(atPath: switches), !marked.contains(switches) {
			var made = 0
			for line in Base.read(switches).split(separator: "\n") {
				let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
				guard parts.count == 2, let at = Double(parts[0]) else { continue }
				store.exec("INSERT INTO account_switches (email, at) VALUES (?, ?)", [parts[1], ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: at))])
				made += 1
			}
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [switches, stamp])
			FileHandle.standardError.write(Data("store: \(switches) taken in, \(made) rows into account_switches\n  rm \(switches)\n".utf8))
		}
		for name in apart ? [] : ["pid", "space.pid", "doctor.pid"] {
			let path = Base.tray + "/" + name
			guard fm.fileExists(atPath: path), !marked.contains(path) else { continue }
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [path, stamp])
			FileHandle.standardError.write(Data("store: \(path) is rewritten by the process that owns it and is not read\n  rm \(path)\n".utf8))
		}
		let improve = Base.cache + "/improve"
		for name in apart ? [] : ((try? fm.contentsOfDirectory(atPath: improve)) ?? []).sorted() {
			let folder = improve + "/" + name
			guard fm.fileExists(atPath: folder + "/runs.jsonl") || fm.fileExists(atPath: folder + "/started"), !marked.contains(folder) else { continue }
			var counted = 0
			var took = false
			let moved = store.transaction {
				guard store.rows("SELECT 1 FROM legacy_files WHERE path = ?", [folder]).isEmpty else { return }
				took = true
				if fm.fileExists(atPath: folder + "/started") {
					store.exec("INSERT INTO feeds (name, body, at) VALUES (?, '', ?) ON CONFLICT DO NOTHING", ["improve." + name + ".started", ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Base.modified(folder + "/started")))])
				}
				for line in Base.read(folder + "/runs.jsonl").split(separator: "\n") {
					guard let run = Base.parse(String(line)), let root = run["root"] as? String, let project = Index.project(store, root, create: true) else { continue }
					let report = run["report"] as? String ?? ""
					let full = Base.json((report as NSString).deletingPathExtension + ".json")
					let review = Int(run["plan"] as? String ?? "").flatMap { store.rows("SELECT 1 FROM reviews WHERE id = ?", [$0]).isEmpty ? nil : $0 }
					let id = store.rows("INSERT INTO improve_runs (project_id, since, seconds, transcripts, calls, dropped, review_id, report, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id", [project, (run["since"] as? NSNumber)?.doubleValue ?? 0, (run["seconds"] as? NSNumber)?.doubleValue ?? 0, (run["transcripts"] as? NSNumber)?.intValue ?? 0, (run["calls"] as? NSNumber)?.intValue ?? 0, (run["dropped"] as? NSNumber)?.intValue ?? 0, review, Base.read(report), ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: (run["at"] as? NSNumber)?.doubleValue ?? 0))]).first?.int(0) ?? 0
					store.many("INSERT INTO improve_findings (run_id, kind, key, title, count, sessions, seconds, tokens, examples, extra, status, proposal_kind, proposal_name, proposal_path, proposal_code) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", (full["findings"] as? [Json] ?? run["findings"] as? [Json] ?? []).map { found in
						let proposal = found["proposal"] as? Json ?? [:]
						return [id, found["kind"] as? String ?? "", found["key"] as? String ?? "", found["title"] as? String ?? "", (found["count"] as? NSNumber)?.intValue ?? 0, (found["sessions"] as? NSNumber)?.intValue ?? 0, (found["seconds"] as? NSNumber)?.doubleValue ?? 0, (found["tokens"] as? NSNumber)?.doubleValue ?? 0, Base.text(found["examples"] as? [String] ?? []), found["extra"] as? String ?? "", found["status"] as? String ?? "", proposal["kind"] as? String ?? "", proposal["name"] as? String ?? "", proposal["path"] as? String ?? "", proposal["code"] as? String ?? ""]
					})
					counted += 1
				}
				store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [folder, stamp])
			}
			if moved, took {
				FileHandle.standardError.write(Data("store: \(folder) taken in, \(counted) runs into improve_runs\n  rm -r \(folder)\n".utf8))
			}
		}
		let started = Base.cache + "/scout/started"
		if !apart, fm.fileExists(atPath: started), !marked.contains(started) {
			store.exec("INSERT INTO feeds (name, body, at) VALUES ('scout.started', '', ?) ON CONFLICT DO NOTHING", [ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Base.modified(started)))])
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [started, stamp])
			FileHandle.standardError.write(Data("store: \(started) taken in as the feed scout.started\n  rm \(started)\n".utf8))
		}
		var locks = apart ? [] : [Base.cache + "/impact.lock"]
		for root in roots {
			locks += ((try? fm.contentsOfDirectory(atPath: root + "/.git")) ?? []).filter { $0.hasPrefix("slycbar-gate-") && $0.hasSuffix(".lock") }.sorted().map { root + "/.git/" + $0 }
		}
		for path in locks where fm.fileExists(atPath: path) && !marked.contains(path) {
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [path, stamp])
			FileHandle.standardError.write(Data("store: \(path) was a lock, the store holds the locks now and does not read it\n  rm -r \(path)\n".utf8))
		}
		for root in roots {
			let board = root + "/.claude/tasks"
			guard fm.fileExists(atPath: board), !marked.contains(board), let project = Index.project(store, root, create: true) else { continue }
			let focus = board + "/focus"
			let waiting = Set(Tasks.legacy(root).map { Tasks.row(($0 as NSString).lastPathComponent) }.filter { store.rows("SELECT 1 FROM tasks WHERE project_id = ? AND id = ?", [project, $0]).isEmpty })
			var pictures: [(folder: String, name: String)] = []
			let folders = ((try? fm.contentsOfDirectory(atPath: board)) ?? []).filter { !$0.isEmpty && $0.allSatisfy(\.isNumber) && !waiting.contains(Tasks.row($0)) }.sorted { Tasks.row($0) < Tasks.row($1) }
			for folder in folders {
				for name in ((try? fm.contentsOfDirectory(atPath: board + "/" + folder)) ?? []).sorted() where name.lowercased().hasSuffix(".png") && !marked.contains(board + "/" + folder + "/" + name) {
					pictures.append((folder, name))
				}
			}
			var said: [String] = []
			var emptied = false
			let moved = store.transaction {
				if fm.fileExists(atPath: focus), !marked.contains(focus) {
					if store.rows("SELECT 1 FROM task_board_revisions WHERE project_id = ? AND key = 'focus' LIMIT 1", [project]).isEmpty, let held = Base.read(focus).split(separator: "\n").first.map(String.init), Tasks.domains.contains(held) {
						store.exec("INSERT INTO task_board_revisions (project_id, key, agent, at, from_value, to_value) VALUES (?, 'focus', 'upgrade', ?, NULL, ?)", [project, stamp, held])
						said.append("focus \(held)")
					}
					store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [focus, stamp])
				}
				let screens = pictures.isEmpty ? nil : Design.board(store, Design.screens, project: project)
				for picture in pictures {
					let path = board + "/" + picture.folder + "/" + picture.name
					let relative = ".claude/tasks/" + picture.folder + "/" + picture.name
					if let screens {
						if store.rows("SELECT 1 FROM design_images WHERE board_id = ? AND source = ? LIMIT 1", [screens.id, relative]).isEmpty, let data = fm.contents(atPath: path) {
							_ = Design.hold(store, screens, (data, picture.name, relative), Design.screens, "", [:], project: project)
						}
						if let image = store.rows("SELECT id FROM design_images WHERE board_id = ? AND source = ? ORDER BY id LIMIT 1", [screens.id, relative]).first, !store.rows("SELECT 1 FROM tasks WHERE project_id = ? AND id = ?", [project, Tasks.row(picture.folder)]).isEmpty {
							var listed = Tasks.edges(project, Tasks.row(picture.folder), "images")
							if !listed.contains(String(image.int(0))) { listed.append(String(image.int(0))) }
							Tasks.related(project, Tasks.row(picture.folder), ["images": "[" + listed.joined(separator: ", ") + "]"])
						}
					}
					store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [path, stamp])
				}
				if !pictures.isEmpty { said.append("\(pictures.count) images") }
				if waiting.isEmpty {
					store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [board, stamp])
					emptied = true
				}
			}
			if moved, emptied {
				let counted = said.isEmpty ? "" : ", " + said.joined(separator: ", ")
				FileHandle.standardError.write(Data("store: \(board) taken in\(counted)\n  rm -r \(board)\n".utf8))
			}
		}
	}

}

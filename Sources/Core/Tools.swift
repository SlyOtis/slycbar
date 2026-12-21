import Kit
import Foundation
import Store

extension Tools {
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

	static func take(_ store: Store, _ roots: [String]) {
		guard !store.held else { return }
		take(store, facts: roots, Tasks.flat)
		let fm = FileManager.default
		let stamp = Tasks.stamp()
		let apart = Tools.apart(store.path)
		let marked = Set(store.rows("SELECT path FROM legacy_files").map { $0.text(0) })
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

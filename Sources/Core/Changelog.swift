import Foundation
import Store

enum Changelog {
	static let usage = "usage: slybar changelog [<range>] [--version v] [--json]|folder <path>|entry <version> [--description text]|include <version> <task> on|off|add <version> --text <line> [--route /path] [--task id]|line <id> [--text t] [--route r] [--status pending|accepted|rejected] [--comment text] [--n place]|propose <version> with [{\"text\",\"route\",\"task\"}] on stdin|write <version>; json in a pipe"
	static let statuses = ["pending", "accepted", "rejected"]

	static func piped(_ named: [String: String]) -> Bool {
		named["json"] != nil || isatty(1) == 0
	}

	static func tag(_ ref: String) -> String {
		Tasks.git(["describe", "--tags", "--abbrev=0", "--match", "v[0-9]*", ref]).out
	}

	static func next(_ tag: String) -> String {
		guard !tag.isEmpty else { return "v0.1.0" }
		var parts = tag.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
		let digits = parts[parts.count - 1].prefix { $0.isNumber }
		parts[parts.count - 1] = String((Int(digits) ?? 0) + 1)
		return parts.joined(separator: ".")
	}

	static func folder(_ store: Store) -> String {
		store.rows("SELECT folder FROM changelog_targets WHERE project_id = ?", [Tasks.project]).first?.text(0) ?? ""
	}

	static func example(_ folder: String) -> (file: String, fields: [(key: String, value: String)], body: String)? {
		guard !folder.isEmpty else { return nil }
		let dir = Tasks.main + "/" + folder
		let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".md") }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
		guard let newest = names.last else { return nil }
		let parsed = Tasks.front(Base.read(dir + "/" + newest))
		return (dir + "/" + newest, parsed.fields, parsed.body)
	}

	static func entry(_ store: Store, _ version: String, create: Bool) -> Int? {
		if let id = store.rows("SELECT id FROM changelog_entries WHERE project_id = ? AND version = ?", [Tasks.project, version]).first?.int(0) { return id }
		guard create else { return nil }
		store.exec("INSERT INTO changelog_entries (project_id, version, description, at) VALUES (?, ?, '', ?)", [Tasks.project, version, Tasks.stamp()])
		return store.last
	}

	static func routes(_ store: Store) -> [String] {
		store.rows("SELECT DISTINCT l.value FROM literals l JOIN files f ON f.id = l.file_id WHERE f.project_id = ? AND l.kind = 'string' AND l.value LIKE '/%' AND f.path LIKE '%router%' AND f.path NOT LIKE '%.spec.%' AND f.path NOT LIKE '%.test.%' AND l.value NOT LIKE '%:%' AND l.value NOT LIKE '%[%' AND (l.value = '/' OR l.value NOT LIKE '%/') ORDER BY l.value", [Tasks.project]).map { $0.text(0) }
	}

	static func context(_ given: String, _ wanted: String, _ store: Store) -> Json {
		let head = Tasks.dev
		let newest = given.isEmpty ? tag(head) : ""
		let range = given.isEmpty ? (newest.isEmpty ? head : newest + ".." + head) : given
		let latest = given.isEmpty ? newest : (range.contains("..") ? range.components(separatedBy: "..")[0] : "")
		let version = wanted.isEmpty ? next(latest) : wanted
		var commits: [String: (subject: String, author: String, at: String)] = [:]
		var order: [String] = []
		for line in Tasks.git(["log", "--no-merges", "--format=%H%x09%an%x09%aI%x09%s", range]).out.split(separator: "\n") {
			let parts = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
			guard parts.count == 4 else { continue }
			commits[parts[0]] = (parts[3], parts[1], parts[2])
			order.append(parts[0])
		}
		let marks = Array(repeating: "?", count: max(order.count, 1)).joined(separator: ", ")
		let changes = order.isEmpty ? [] : store.rows("SELECT c.task_id, c.commit_sha, c.path, c.added, c.removed FROM task_changes c JOIN tasks s ON s.project_id = c.project_id AND s.id = c.task_id AND s.status = 'done' WHERE c.project_id = ? AND c.commit_sha IN (\(marks)) ORDER BY c.task_id, c.at, c.path", [Tasks.project as Any?] + order.map { $0 as Any? })
		let id = entry(store, version, create: false)
		let left = Set((id.map { store.rows("SELECT CAST(target AS INTEGER) FROM links WHERE project_id = ? AND source_kind = 'changelog_entry' AND source_id = ? AND rel = 'excludes' AND target_kind = 'task'", [Tasks.project, $0]) } ?? []).map { $0.int(0) })
		var held: Set<String> = []
		var items: [Json] = []
		for (task, rows) in Dictionary(grouping: changes, by: { $0.int(0) }).sorted(by: { $0.key < $1.key }) where !Consent.ruled(Tasks.main, "task", String(task), "changelog") {
			let one = store.rows("SELECT title, type, domain FROM tasks WHERE project_id = ? AND id = ?", [Tasks.project, task]).first
			let fields = ["title": one?.text(0) ?? "", "type": one?.text(1) ?? "", "domain": one?.text(2) ?? ""]
			let result = store.rows("SELECT body FROM task_sections WHERE project_id = ? AND task_id = ? AND heading LIKE 'Result%' ORDER BY id DESC LIMIT 1", [Tasks.project, task]).first?.text(0) ?? ""
			var shas: [String] = []
			var files: [String: [Json]] = [:]
			for row in rows {
				if !shas.contains(row.text(1)) { shas.append(row.text(1)) }
				files[row.text(1), default: []].append(["path": row.text(2), "added": row.int(3), "removed": row.int(4)])
				held.insert(row.text(1))
			}
			items.append(["task": task, "kind": fields["type"] ?? "", "domain": fields["domain"] ?? "", "title": fields["title"] ?? "", "result": result.trimmingCharacters(in: .whitespacesAndNewlines), "included": !left.contains(task),
				"commits": shas.map { sha in ["sha": sha, "subject": commits[sha]?.subject ?? "", "author": commits[sha]?.author ?? "", "at": commits[sha]?.at ?? "", "files": files[sha] ?? []] as Json }])
		}
		let loose: [Json] = order.filter { !held.contains($0) }.map { ["sha": $0, "subject": commits[$0]?.subject ?? "", "author": commits[$0]?.author ?? "", "at": commits[$0]?.at ?? ""] }
		let target = folder(store)
		var out: Json = ["repo": Tasks.main, "branch": head, "tag": latest, "range": range, "version": version, "folder": target, "routes": routes(store), "items": items, "loose": loose]
		if let found = example(target) {
			out["example"] = ["file": found.file, "stem": ((found.file as NSString).lastPathComponent as NSString).deletingPathExtension, "keys": found.fields.map(\.key), "values": found.fields.map(\.value), "linked": found.body.range(of: "(?m)^- \\[.*\\]\\(/", options: .regularExpression) != nil] as Json
		}
		var written: Json = ["version": version, "description": "", "lines": [] as [Json]]
		if let id, let row = store.rows("SELECT description, coalesce(written_path, ''), coalesce(written_at, '') FROM changelog_entries WHERE project_id = ? AND id = ?", [Tasks.project, id]).first {
			written["description"] = row.text(0)
			written["written"] = row.text(1)
			written["written_at"] = row.text(2)
			written["lines"] = store.rows("SELECT id, n, text, route, coalesce(task_id, 0), origin, status, comment FROM changelog_lines WHERE entry_id = ? ORDER BY n, id", [id]).map { ["id": $0.int(0), "n": $0.int(1), "text": $0.text(2), "route": $0.text(3), "task": $0.int(4), "origin": $0.text(5), "status": $0.text(6), "comment": $0.text(7)] as Json }
		}
		out["entry"] = written
		return out
	}

	static func show(_ args: [String], _ store: Store) -> Int32 {
		let (named, rest) = Memory.options(args)
		let found = context(rest.first ?? "", named["version"] ?? "", store)
		if piped(named) {
			Base.say(Base.text(found))
			return 0
		}
		let items = found["items"] as? [Json] ?? []
		let loose = found["loose"] as? [Json] ?? []
		Base.say("changelog \(found["version"] as? String ?? "")  range \(found["range"] as? String ?? "")  folder \((found["folder"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "not picked, slybar changelog folder <path>")")
		for item in items {
			Base.say("\((item["included"] as? Bool ?? true) ? "+" : "-") #\(item["task"] as? Int ?? 0)  \(item["kind"] as? String ?? "")  \(item["domain"] as? String ?? "")  \(item["title"] as? String ?? "")  \((item["commits"] as? [Json] ?? []).count) commits")
		}
		if !loose.isEmpty {
			Base.say("commits no task holds")
			loose.forEach { Base.say("  \(String(($0["sha"] as? String ?? "").prefix(9))) \($0["subject"] as? String ?? "")") }
		}
		for line in (found["entry"] as? Json)?["lines"] as? [Json] ?? [] {
			Base.say("line \(line["id"] as? Int ?? 0)  \(line["status"] as? String ?? "")  \(line["origin"] as? String ?? "")  \(line["text"] as? String ?? "")" + ((line["route"] as? String ?? "").isEmpty ? "" : "  " + (line["route"] as? String ?? "")))
		}
		return 0
	}

	static func line(_ args: [String], _ store: Store) -> Int32 {
		let (named, rest) = Memory.options(args)
		guard let id = rest.first.flatMap({ Int($0) }), store.rows("SELECT 1 FROM changelog_lines l JOIN changelog_entries e ON e.id = l.entry_id WHERE e.project_id = ? AND l.id = ?", [Tasks.project, id]).first != nil else { return Base.fail("usage: slybar changelog line <id> [--text t] [--route r] [--status pending|accepted|rejected] [--comment text] [--n place]", 2) }
		if let status = named["status"], !statuses.contains(status) { return Base.fail("changelog: the status is one of " + statuses.joined(separator: ", "), 2) }
		for key in ["text", "route", "status", "comment"] {
			if let value = named[key] { store.exec("UPDATE changelog_lines SET \(key) = ?, at = ? WHERE id = ? AND entry_id IN (SELECT id FROM changelog_entries WHERE project_id = ?)", [value, Tasks.stamp(), id, Tasks.project]) }
		}
		if let n = named["n"].flatMap({ Int($0) }) { store.exec("UPDATE changelog_lines SET n = ?, at = ? WHERE id = ? AND entry_id IN (SELECT id FROM changelog_entries WHERE project_id = ?)", [n, Tasks.stamp(), id, Tasks.project]) }
		Base.say("changelog: line \(id) " + (named["status"] ?? "changed"))
		return 0
	}

	static func add(_ version: String, _ lines: [Json], origin: String, _ store: Store) -> [Int] {
		guard let id = entry(store, version, create: true) else { return [] }
		var n = store.rows("SELECT coalesce(max(n), 0) FROM changelog_lines WHERE entry_id = ?", [id]).first?.int(0) ?? 0
		var made: [Int] = []
		store.transaction {
			for line in lines {
				let text = (line["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
				guard !text.isEmpty else { continue }
				n += 1
				let task = (line["task"] as? Int) ?? Int(line["task"] as? String ?? "")
				store.exec("INSERT INTO changelog_lines (entry_id, n, text, route, task_id, origin, status, comment, at) VALUES (?, ?, ?, ?, ?, ?, ?, '', ?)", [id, n, text, line["route"] as? String ?? "", task, origin, origin == "user" ? "accepted" : "pending", Tasks.stamp()])
				made.append(store.last)
			}
		}
		return made
	}

	static func propose(_ version: String, _ store: Store) -> Int32 {
		let given = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
		let lines = Memory.array(given)
		guard !lines.isEmpty else { return Base.fail("changelog: propose reads a JSON array of {\"text\", \"route\", \"task\"} on stdin and it held none", 2) }
		let made = add(version, lines, origin: "draft", store)
		Base.say("changelog: \(made.count) lines proposed for \(version), waiting in Slyed")
		return 0
	}

	static func quoted(_ value: String) -> String {
		value.contains(":") && !value.hasPrefix("\"") ? "\"" + value.replacingOccurrences(of: "\"", with: "\\\"") + "\"" : value
	}

	static func write(_ version: String, _ store: Store) -> Int32 {
		let target = folder(store)
		guard !target.isEmpty else { return Base.fail("changelog: no folder picked, slybar changelog folder <path>", 2) }
		guard let id = entry(store, version, create: false), let row = store.rows("SELECT description FROM changelog_entries WHERE project_id = ? AND id = ?", [Tasks.project, id]).first else { return Base.fail("changelog: nothing written for \(version) yet", 2) }
		let lines = store.rows("SELECT text, route FROM changelog_lines WHERE entry_id = ? AND status = 'accepted' ORDER BY n, id", [id])
		guard !lines.isEmpty else { return Base.fail("changelog: \(version) has no accepted line", 2) }
		let found = example(target)
		let stem = found.map { (($0.file as NSString).lastPathComponent as NSString).deletingPathExtension } ?? ""
		let format = ISO8601DateFormatter()
		format.timeZone = .current
		let now = format.string(from: Date())
		let keys = found?.fields ?? [("key", stem), ("name", stem), ("description", "")]
		let head = keys.map { field -> String in
			let raw = field.value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
			let value = field.key == "description" ? row.text(0) : raw == stem ? version : raw.range(of: "^\\d{4}-\\d{2}-\\d{2}T", options: .regularExpression) != nil ? now : raw
			return field.key + ": " + quoted(value)
		}
		let body = lines.map { $0.text(1).isEmpty ? "- " + $0.text(0) : "- [" + $0.text(0) + "](" + $0.text(1) + ")" }
		let path = Tasks.main + "/" + target + "/" + version + ".md"
		try? FileManager.default.createDirectory(atPath: Tasks.main + "/" + target, withIntermediateDirectories: true)
		Base.write(path, (["---"] + head + ["---", ""] + body).joined(separator: "\n") + "\n")
		store.exec("UPDATE changelog_entries SET written_path = ?, written_at = ? WHERE project_id = ? AND id = ?", [target + "/" + version + ".md", now, Tasks.project, id])
		Base.say("changelog: wrote \(target)/\(version).md, \(lines.count) lines")
		return 0
	}

	static func run(_ args: [String]) -> Int32 {
		guard !Tasks.main.isEmpty else { return Base.fail("changelog: not inside a git repository", 2) }
		guard Consent.allows(Tasks.main, "changelog") else { return Base.fail("changelog: the changelog is off for \(Tasks.main); slybar project on changelog turns it on", 3) }
		guard let store = Tasks.store(true) else { return Base.fail("changelog: no store at \(Index.database)") }
		let changing = ["folder", "entry", "include", "add", "line", "propose", "write"].contains(args.first ?? "")
		defer { if changing { Base.notify("changelog", Tasks.main) } }
		let rest = Array(args.dropFirst())
		let (named, words) = Memory.options(rest)
		switch args.first ?? "" {
		case "folder":
			guard let path = words.first, !path.isEmpty else { return Base.fail(usage, 2) }
			let local = path.hasPrefix(Tasks.main + "/") ? String(path.dropFirst(Tasks.main.count + 1)) : path
			store.exec("INSERT INTO changelog_targets (project_id, folder, at) VALUES (?, ?, ?) ON CONFLICT (project_id) DO UPDATE SET folder = excluded.folder, at = excluded.at", [Tasks.project, local, Tasks.stamp()])
			Base.say("changelog: folder \(local)")
			return 0
		case "entry":
			guard let version = words.first, let id = entry(store, version, create: true) else { return Base.fail(usage, 2) }
			if let text = named["description"] { store.exec("UPDATE changelog_entries SET description = ? WHERE project_id = ? AND id = ?", [text, Tasks.project, id]) }
			Base.say("changelog: entry \(version)")
			return 0
		case "include":
			guard words.count == 3, let task = Int(words[1]), ["on", "off"].contains(words[2]), let id = entry(store, words[0], create: true) else { return Base.fail(usage, 2) }
			store.transaction {
				store.exec("DELETE FROM links WHERE project_id = ? AND source_kind = 'changelog_entry' AND source_id = ? AND target_kind = 'task' AND target = ?", [Tasks.project, id, String(task)])
				store.exec("INSERT INTO links (project_id, source_kind, source_id, rel, target_kind, target, at) VALUES (?, 'changelog_entry', ?, ?, 'task', ?, ?)", [Tasks.project, id, words[2] == "on" ? "includes" : "excludes", String(task), Tasks.stamp()])
			}
			Base.say("changelog: #\(task) \(words[2] == "on" ? "included" : "left out")")
			return 0
		case "add":
			guard let version = words.first, let text = named["text"], !text.isEmpty else { return Base.fail(usage, 2) }
			let made = add(version, [["text": text, "route": named["route"] ?? "", "task": named["task"] ?? ""]], origin: "user", store)
			Base.say("changelog: line \(made.first ?? 0)")
			return made.isEmpty ? 1 : 0
		case "line": return line(rest, store)
		case "propose":
			guard let version = words.first else { return Base.fail(usage, 2) }
			return propose(version, store)
		case "write":
			guard let version = words.first else { return Base.fail(usage, 2) }
			return write(version, store)
		case "help": return Base.fail(usage, 2)
		default: return show(args, store)
		}
	}
}

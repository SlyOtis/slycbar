import Foundation
import Kit
import Store

public enum Changelog {
	static let usage = "usage: slyed changelog [<range>] [--version v] [--json]|folder <path>|entry <version> [--description text] [--not-before YYYY-MM-DD[THH:MM]|none]|include <version> <task> on|off|add <version> --text <line> [--route /path] [--task id]|line <id> [--text t] [--route r] [--status pending|accepted|rejected] [--comment text] [--n place]|draft <commit|range|#task> [--version v] [--path dir]... [--json]|propose <version> with [{\"text\",\"route\",\"task\"}] on stdin, or --changes <folder> of files with bump: patch|minor|major and the line as body|write <version>; json in a pipe; .claude/changelog.json {parsers:[{message|body, group|skip}], order, kinds} replaces the built in groups"
	static let statuses = ["pending", "accepted", "rejected"]
	static let bumps = ["patch", "minor", "major"]

	static func piped(_ named: [String: String]) -> Bool {
		named["json"] != nil || isatty(1) == 0
	}

	static func tag(_ ref: String, _ root: String) -> String {
		Tasks.git(["describe", "--tags", "--abbrev=0", "--match", "v[0-9]*", ref], root).out
	}

	static func next(_ tag: String) -> String {
		guard !tag.isEmpty else { return "v0.1.0" }
		var parts = tag.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
		let digits = parts[parts.count - 1].prefix { $0.isNumber }
		parts[parts.count - 1] = String((Int(digits) ?? 0) + 1)
		return parts.joined(separator: ".")
	}

	static func folder(_ store: Store, _ project: Int) -> String {
		store.rows("SELECT folder FROM changelog_targets WHERE project_id = ?", [project]).first?.text(0) ?? ""
	}

	static func example(_ folder: String, _ root: String) -> (file: String, fields: [(key: String, value: String)], body: String)? {
		guard !folder.isEmpty else { return nil }
		let dir = root + "/" + folder
		let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".md") }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
		guard let newest = names.last else { return nil }
		let parsed = Tasks.front(Base.read(dir + "/" + newest))
		return (dir + "/" + newest, parsed.fields, parsed.body)
	}

	static func entry(_ store: Store, _ project: Int, _ version: String, create: Bool) -> Int? {
		if let id = store.rows("SELECT id FROM changelog_entries WHERE project_id = ? AND version = ?", [project, version]).first?.int(0) { return id }
		guard create else { return nil }
		return store.rows("INSERT INTO changelog_entries (project_id, version, description, at) VALUES (?, ?, '', ?) RETURNING id", [project, version, Tasks.stamp()]).first?.int(0) ?? 0
	}

	static func routes(_ store: Store, _ project: Int) -> [String] {
		store.rows("SELECT DISTINCT l.value FROM literals l JOIN files f ON f.id = l.file_id WHERE f.project_id = ? AND l.kind = 'string' AND l.value LIKE '/%' AND f.path LIKE '%router%' AND f.path NOT LIKE '%.spec.%' AND f.path NOT LIKE '%.test.%' AND l.value NOT LIKE '%:%' AND l.value NOT LIKE '%[%' AND (l.value = '/' OR l.value NOT LIKE '%/') ORDER BY l.value", [project]).map { $0.text(0) }
	}

	static func context(_ root: String, _ project: Int, _ given: String, _ wanted: String, _ store: Store) -> Json {
		let head = Tasks.branch(Tasks.facts(of: root), of: root)
		let newest = given.isEmpty ? tag(head, root) : ""
		let range = given.isEmpty ? (newest.isEmpty ? head : newest + ".." + head) : given
		let latest = given.isEmpty ? newest : (range.contains("..") ? range.components(separatedBy: "..")[0] : "")
		let version = wanted.isEmpty ? next(latest) : wanted
		var commits: [String: (subject: String, author: String, at: String)] = [:]
		var order: [String] = []
		for line in Tasks.git(["log", "--no-merges", "--format=%H%x09%an%x09%aI%x09%s", range], root).out.split(separator: "\n") {
			let parts = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
			guard parts.count == 4 else { continue }
			commits[parts[0]] = (parts[3], parts[1], parts[2])
			order.append(parts[0])
		}
		let marks = Array(repeating: "?", count: max(order.count, 1)).joined(separator: ", ")
		let changes = order.isEmpty ? [] : store.rows("SELECT c.task_id, c.commit_sha, c.path, c.added, c.removed FROM task_changes c JOIN tasks s ON s.project_id = c.project_id AND s.id = c.task_id AND s.status = 'done' WHERE c.project_id = ? AND c.commit_sha IN (\(marks)) ORDER BY c.task_id, c.at, c.path", [project as Any?] + order.map { $0 as Any? })
		let id = entry(store, project, version, create: false)
		let left = Set((id.map { store.rows("SELECT CAST(target AS INTEGER) FROM links WHERE project_id = ? AND source_kind = 'changelog_entry' AND source_id = ? AND rel = 'excludes' AND target_kind = 'task'", [project, $0]) } ?? []).map { $0.int(0) })
		var held: Set<String> = []
		var items: [Json] = []
		for (task, rows) in Dictionary(grouping: changes, by: { $0.int(0) }).sorted(by: { $0.key < $1.key }) where !Consent.ruled(root, "task", String(task), "changelog") {
			let one = store.rows("SELECT title, type, domain FROM tasks WHERE project_id = ? AND id = ?", [project, task]).first
			let fields = ["title": one?.text(0) ?? "", "type": one?.text(1) ?? "", "domain": one?.text(2) ?? ""]
			let result = store.rows("SELECT body FROM task_sections WHERE project_id = ? AND task_id = ? AND heading LIKE 'Result%' ORDER BY id DESC LIMIT 1", [project, task]).first?.text(0) ?? ""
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
		let target = folder(store, project)
		var out: Json = ["repo": root, "branch": head, "tag": latest, "range": range, "version": version, "folder": target, "routes": routes(store, project), "items": items, "loose": loose]
		if let found = example(target, root) {
			out["example"] = ["file": found.file, "stem": ((found.file as NSString).lastPathComponent as NSString).deletingPathExtension, "keys": found.fields.map(\.key), "values": found.fields.map(\.value), "linked": found.body.range(of: "(?m)^- \\[.*\\]\\(/", options: .regularExpression) != nil] as Json
		}
		var written: Json = ["version": version, "description": "", "not_before": "", "lines": [] as [Json]]
		if let id, let row = store.rows("SELECT description, coalesce(written_path, ''), written_at, not_before FROM changelog_entries WHERE project_id = ? AND id = ?", [project, id]).first {
			written["description"] = row.text(0)
			written["written"] = row.text(1)
			written["written_at"] = row.text(2)
			written["not_before"] = row.text(3)
			written["lines"] = store.rows("SELECT id, n, text, route, coalesce(task_id, 0), origin, status, comment FROM changelog_lines WHERE entry_id = ? ORDER BY n, id", [id]).map { ["id": $0.int(0), "n": $0.int(1), "text": $0.text(2), "route": $0.text(3), "task": $0.int(4), "origin": $0.text(5), "status": $0.text(6), "comment": $0.text(7)] as Json }
		}
		out["entry"] = written
		return out
	}

	public static func read(_ dir: String, _ version: String, _ store: Store) -> [String: Any]? {
		let root = Tasks.primary(dir)
		guard !root.isEmpty, Consent.allows(root, "changelog") else { return nil }
		return context(root, Index.project(store, root) ?? 0, "", version, store)
	}

	static func show(_ args: [String], _ store: Store) -> Int32 {
		let (named, rest) = Memory.options(args)
		let found = context(Tasks.main, Tasks.project, rest.first ?? "", named["version"] ?? "", store)
		if piped(named) {
			Base.say(Base.text(found))
			return 0
		}
		let items = found["items"] as? [Json] ?? []
		let loose = found["loose"] as? [Json] ?? []
		Base.say("changelog \(found["version"] as? String ?? "")  range \(found["range"] as? String ?? "")  folder \((found["folder"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "not picked, slyed changelog folder <path>")")
		if let held = (found["entry"] as? Json)?["not_before"] as? String, !held.isEmpty {
			Base.say("not written before \(held)")
		}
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
		guard let id = rest.first.flatMap({ Int($0) }), store.rows("SELECT 1 FROM changelog_lines l JOIN changelog_entries e ON e.id = l.entry_id WHERE e.project_id = ? AND l.id = ?", [Tasks.project, id]).first != nil else { return Base.fail("usage: slyed changelog line <id> [--text t] [--route r] [--status pending|accepted|rejected] [--comment text] [--n place]", 2) }
		if let status = named["status"], !statuses.contains(status) { return Base.fail("changelog: the status is one of " + statuses.joined(separator: ", "), 2) }
		for key in ["text", "route", "status", "comment"] {
			if let value = named[key] { store.exec("UPDATE changelog_lines SET \(key) = ?, at = ? WHERE id = ? AND entry_id IN (SELECT id FROM changelog_entries WHERE project_id = ?)", [value, Tasks.stamp(), id, Tasks.project]) }
		}
		if let n = named["n"].flatMap({ Int($0) }) { store.exec("UPDATE changelog_lines SET n = ?, at = ? WHERE id = ? AND entry_id IN (SELECT id FROM changelog_entries WHERE project_id = ?)", [n, Tasks.stamp(), id, Tasks.project]) }
		Base.say("changelog: line \(id) " + (named["status"] ?? "changed"))
		return 0
	}

	static func add(_ version: String, _ lines: [Json], origin: String, _ store: Store) -> [Int] {
		guard let id = entry(store, Tasks.project, version, create: true) else { return [] }
		var n = store.rows("SELECT coalesce(max(n), 0) FROM changelog_lines WHERE entry_id = ?", [id]).first?.int(0) ?? 0
		var made: [Int] = []
		store.transaction {
			for line in lines {
				let text = (line["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
				guard !text.isEmpty else { continue }
				n += 1
				let task = (line["task"] as? Int) ?? Int(line["task"] as? String ?? "")
				made.append(store.rows("INSERT INTO changelog_lines (entry_id, n, text, route, task_id, origin, status, comment, at) VALUES (?, ?, ?, ?, ?, ?, ?, '', ?) RETURNING id", [id, n, text, line["route"] as? String ?? "", task, origin, origin == "user" ? "accepted" : "pending", Tasks.stamp()]).first?.int(0) ?? 0)
			}
		}
		return made
	}

	static func sets(_ dir: String) -> (lines: [Json], files: [String], bump: String, error: String) {
		let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".md") && $0 != "README.md" }.sorted()
		var lines: [Json] = []
		var files: [String] = []
		var top = -1
		for name in names {
			let parsed = Tasks.front(Base.read(dir + "/" + name))
			let fields = Dictionary(parsed.fields.map { ($0.key, $0.value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))) }, uniquingKeysWith: { $1 })
			guard let kind = bumps.firstIndex(of: fields["bump"] ?? "") else { return ([], [], "", "\(name) names no bump, it is one of " + bumps.joined(separator: ", ")) }
			let text = parsed.body.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
			guard !text.isEmpty else { return ([], [], "", "\(name) holds no line") }
			lines.append(["text": text, "route": fields["route"] ?? "", "task": fields["task"] ?? ""])
			files.append(dir + "/" + name)
			top = max(top, kind)
		}
		return (lines, files, top < 0 ? "" : bumps[top], "")
	}

	static func propose(_ version: String, _ folder: String?, _ store: Store) -> Int32 {
		guard let folder else {
			let given = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
			let lines = Memory.array(given)
			guard !lines.isEmpty else { return Base.fail("changelog: propose reads a JSON array of {\"text\", \"route\", \"task\"} on stdin and it held none", 2) }
			let made = add(version, lines, origin: "draft", store)
			Base.say("changelog: \(made.count) lines proposed for \(version), waiting in Slyed")
			return 0
		}
		let dir = folder.hasPrefix("/") ? folder : Tasks.main + "/" + folder
		let found = sets(dir)
		guard found.error.isEmpty else { return Base.fail("changelog: " + found.error, 2) }
		guard !found.lines.isEmpty else { return Base.fail("changelog: \(folder) holds no change file", 2) }
		let known = Set((entry(store, Tasks.project, version, create: false).map { store.rows("SELECT text FROM changelog_lines WHERE entry_id = ?", [$0]) } ?? []).map { $0.text(0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
		let made = add(version, found.lines.filter { !known.contains(($0["text"] as? String ?? "").lowercased()) }, origin: "draft", store)
		Base.say("changelog: \(made.count) lines proposed for \(version) from \(folder), bump \(found.bump), waiting in Slyed")
		found.files.forEach { Base.say("rm " + $0) }
		return 0
	}

	static func until(_ stamp: String) -> Date? {
		let format = DateFormatter()
		format.locale = Locale(identifier: "en_US_POSIX")
		format.timeZone = .current
		for shape in ["yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
			format.dateFormat = shape
			if let date = format.date(from: stamp) { return date }
		}
		return nil
	}

	static func early(_ stamp: String, _ now: Date) -> Bool {
		until(stamp).map { now < $0 } ?? false
	}

	static let order = ["Features", "Bug Fixes", "Refactor", "Documentation", "Performance", "Styling", "Testing", "Miscellaneous Tasks", "Security", "Revert", "Other"]
	static let kinds = ["feature": "Features", "bug": "Bug Fixes"]
	static let parsers: [(field: String, pattern: String, group: String?)] = [
		("message", "^Merge ", nil),
		("message", "^feat", "Features"),
		("message", "^fix", "Bug Fixes"),
		("message", "^doc", "Documentation"),
		("message", "^perf", "Performance"),
		("message", "^refactor", "Refactor"),
		("message", "^style", "Styling"),
		("message", "^test", "Testing"),
		("message", "^chore\\(release\\): prepare for", nil),
		("message", "^chore\\(deps.*\\)", nil),
		("message", "^chore\\(pr\\)", nil),
		("message", "^chore\\(pull\\)", nil),
		("message", "^(chore(\\(release\\))?: ?)?(bump|release|version)\\b.*\\bv?\\d+\\.\\d+\\.\\d+", nil),
		("message", "^v?\\d+\\.\\d+\\.\\d+$", nil),
		("message", "^chore|^ci", "Miscellaneous Tasks"),
		("body", "security", "Security"),
		("message", "^revert", "Revert"),
	]
	static let diffLimit = 60000
	static let diffLeast = 2000
	static let resultLimit = 3000

	typealias Rules = (parsers: [(field: String, pattern: String, group: String?)], order: [String], kinds: [String: String])
	static let builtin: Rules = (parsers, order, kinds)

	static func rules(_ file: String) -> (rules: Rules?, error: String) {
		guard FileManager.default.fileExists(atPath: file) else { return (builtin, "") }
		guard let config = Base.parse(Base.read(file)) else { return (nil, "\(file) is not a json object") }
		var found: [(field: String, pattern: String, group: String?)] = []
		for (at, one) in (config["parsers"] as? [Json] ?? []).enumerated() {
			let field = one["body"] != nil ? "body" : "message"
			guard let pattern = one[field] as? String, (try? NSRegularExpression(pattern: pattern)) != nil else { return (nil, "\(file): parser \(at + 1) has no message or body that is a regular expression") }
			let skip = one["skip"] as? Bool == true
			guard skip || one["group"] is String else { return (nil, "\(file): parser \(at + 1) names no group and does not skip") }
			found.append((field, pattern, skip ? nil : one["group"] as? String))
		}
		return ((found, config["order"] as? [String] ?? [], config["kinds"] as? [String: String] ?? [:]), "")
	}

	static func group(_ subject: String, _ body: String, _ rules: Rules) -> String? {
		for parser in rules.parsers where (parser.field == "body" ? body : subject).range(of: parser.pattern, options: [.regularExpression, .caseInsensitive]) != nil {
			return parser.group
		}
		return "Other"
	}

	static func grouped(_ commits: [Json], _ held: [String: String], _ rules: Rules) -> (groups: [(name: String, commits: [Json])], skipped: [Json]) {
		var groups: [String: [Json]] = [:]
		var seen: [String] = []
		var skipped: [Json] = []
		for commit in commits {
			guard let found = group(commit["subject"] as? String ?? "", commit["body"] as? String ?? "", rules) else {
				skipped.append(commit)
				continue
			}
			let name = rules.kinds[held[commit["sha"] as? String ?? ""] ?? ""] ?? found
			if groups[name] == nil { seen.append(name) }
			groups[name, default: []].append(commit)
		}
		return ((rules.order + seen.filter { !rules.order.contains($0) }).compactMap { name in groups[name].map { (name, $0) } }, skipped)
	}

	static func history(_ args: [String], _ paths: [String], _ dir: String) -> [Json]? {
		let ran = Tasks.git(["log", "--no-merges", "--format=%H%x1f%an%x1f%aI%x1f%s%x1f%b%x1e"] + args + (paths.isEmpty ? [] : ["--"] + paths), dir)
		guard ran.code == 0 else { return nil }
		return ran.out.components(separatedBy: "\u{1e}").compactMap { record in
			let parts = record.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\u{1f}")
			guard parts.count == 5, !parts[0].isEmpty else { return nil }
			return ["sha": parts[0], "author": parts[1], "at": parts[2], "subject": parts[3], "body": parts[4].trimmingCharacters(in: .whitespacesAndNewlines)]
		}
	}

	static func parts(_ diff: String) -> [(path: String, text: String)] {
		var out: [(path: String, text: String)] = []
		for chunk in ("\n" + diff).components(separatedBy: "\ndiff --git ").dropFirst() {
			let head = chunk.prefix { $0 != "\n" }
			guard let at = head.range(of: " b/", options: .backwards) else { continue }
			out.append((String(head[at.upperBound...]), "diff --git " + chunk))
		}
		return out
	}

	static func changes(_ sha: String, _ paths: [String], _ dir: String) -> (files: [(path: String, added: Int, removed: Int)], diffs: [(path: String, text: String)]) {
		let tail = paths.isEmpty ? [] : ["--"] + paths
		let files = Tasks.git(["show", "--format=", "--numstat", "--no-renames", sha] + tail, dir).out.split(separator: "\n").compactMap { line -> (path: String, added: Int, removed: Int)? in
			let cells = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
			return cells.count == 3 ? (cells[2], Int(cells[0]) ?? 0, Int(cells[1]) ?? 0) : nil
		}
		return (files, parts(Tasks.git(["show", "--format=", "--no-color", "--no-renames", "-U3", sha] + tail, dir).out))
	}

	static func cut(_ diffs: [(path: String, text: String)], _ budget: Int) -> (text: String, cut: [Json]) {
		var texts = diffs.map(\.text)
		var gone = Set<Int>()
		var total = texts.reduce(0) { $0 + $1.count }
		while total > budget {
			let live = texts.indices.filter { !gone.contains($0) }
			guard let big = live.max(by: { texts[$0].count < texts[$1].count }), let last = live.last else { break }
			let size = texts[big].count
			if size > diffLeast {
				let head = String(texts[big].prefix(max(diffLeast, size - (total - budget))))
				texts[big] = head.lastIndex(of: "\n").map { String(head[..<$0]) } ?? head
				total -= size - texts[big].count
			} else {
				total -= texts[last].count
				texts[last] = ""
				gone.insert(last)
			}
		}
		var named: [Json] = []
		for (at, one) in diffs.enumerated() where texts[at].count < one.text.count {
			named.append(["path": one.path, "kept": texts[at].count, "size": one.text.count])
		}
		let text = diffs.indices.filter { !texts[$0].isEmpty }.map { texts[$0] + (texts[$0].count < diffs[$0].text.count ? "\n[cut]" : "") }.joined(separator: "\n")
		return (text, named)
	}

	static func parse(_ answer: String, _ routes: [String], _ existing: [String], _ tasks: Set<Int>) -> (lines: [Json], skipped: String) {
		var seen = Set(existing.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
		var lines: [Json] = []
		for line in Memory.array(answer) {
			let text = (line["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
			guard !text.isEmpty, seen.insert(text.lowercased()).inserted else { continue }
			let route = line["route"] as? String ?? ""
			var made: Json = ["text": text, "route": routes.contains(route) ? route : "", "group": line["group"] as? String ?? ""]
			if let task = (line["task"] as? Int) ?? Int((line["task"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "# "))), tasks.contains(task) {
				made["task"] = task
			}
			lines.append(made)
		}
		var outside = answer
		if let open = answer.firstIndex(of: "["), let close = answer.lastIndex(of: "]"), open < close {
			outside = String(answer[..<open]) + "\n" + String(answer[answer.index(after: close)...])
		}
		let sentence = outside.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && !$0.hasPrefix("```") }.joined(separator: " ")
		return (lines, lines.isEmpty ? sentence : "")
	}

	static func draft(_ args: [String], _ store: Store) -> Int32 {
		var paths: [String] = []
		var others: [String] = []
		var at = 0
		while at < args.count {
			if args[at] == "--path", at + 1 < args.count {
				let path = args[at + 1]
				paths.append(path.hasPrefix(Tasks.main + "/") ? String(path.dropFirst(Tasks.main.count + 1)) : path)
				at += 2
			} else {
				others.append(args[at])
				at += 1
			}
		}
		let (named, rest) = Memory.options(others)
		guard let target = rest.first else { return Base.fail(usage, 2) }
		let loaded = rules(Tasks.main + "/.claude/changelog.json")
		guard let shape = loaded.rules else { return Base.fail("changelog: " + loaded.error, 2) }
		var task = 0
		var found: [Json]?
		if target.hasPrefix("#") {
			guard let number = Int(target.dropFirst()), store.rows("SELECT 1 FROM tasks WHERE project_id = ? AND id = ?", [Tasks.project, number]).first != nil else { return Base.fail("changelog: no task \(target)", 2) }
			guard !Consent.ruled(Tasks.main, "task", String(number), "changelog") else { return Base.fail("changelog: \(target) is left out of the changelog", 3) }
			let shas = store.rows("SELECT commit_sha FROM task_changes WHERE project_id = ? AND task_id = ? GROUP BY commit_sha ORDER BY min(at)", [Tasks.project, number]).map { $0.text(0) }
			guard !shas.isEmpty else { return Base.fail("changelog: \(target) holds no commit", 2) }
			task = number
			found = history(["--no-walk=unsorted"] + shas, paths, Tasks.main)
		} else {
			found = history(target.contains("..") ? ["--reverse", target] : ["--no-walk", target], paths, Tasks.main)
		}
		guard let commits = found else { return Base.fail("changelog: git cannot read \(target)", 2) }
		let marks = Array(repeating: "?", count: max(commits.count, 1)).joined(separator: ", ")
		var held: [String: Int] = [:]
		var info: [Int: Json] = [:]
		for row in commits.isEmpty ? [] : store.rows("SELECT c.commit_sha, c.task_id, t.title, t.type FROM task_changes c JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id WHERE c.project_id = ? AND c.commit_sha IN (\(marks)) GROUP BY c.commit_sha, c.task_id, t.title, t.type ORDER BY c.task_id = ? DESC, c.task_id", [Tasks.project as Any?] + commits.map { $0["sha"] as Any? } + [task]) where held[row.text(0)] == nil && !Consent.ruled(Tasks.main, "task", String(row.int(1)), "changelog") {
			held[row.text(0)] = row.int(1)
			if info[row.int(1)] == nil {
				let result = store.rows("SELECT body FROM task_sections WHERE project_id = ? AND task_id = ? AND heading LIKE 'Result%' ORDER BY id DESC LIMIT 1", [Tasks.project, row.int(1)]).first?.text(0) ?? ""
				info[row.int(1)] = ["task": row.int(1), "title": row.text(2), "kind": row.text(3), "result": String(result.trimmingCharacters(in: .whitespacesAndNewlines).prefix(resultLimit))]
			}
		}
		let sorted = grouped(commits, held.mapValues { info[$0]?["kind"] as? String ?? "" }, shape)
		let kept = sorted.groups.flatMap(\.commits)
		var counts: [String: (added: Int, removed: Int)] = [:]
		var names: [String] = []
		var patches: [String: String] = [:]
		for commit in kept {
			let one = changes(commit["sha"] as? String ?? "", paths, Tasks.main)
			for file in one.files {
				if counts[file.path] == nil { names.append(file.path) }
				counts[file.path] = ((counts[file.path]?.added ?? 0) + file.added, (counts[file.path]?.removed ?? 0) + file.removed)
			}
			for diff in one.diffs { patches[diff.path, default: ""] += (patches[diff.path] == nil ? "" : "\n") + diff.text }
		}
		let patch = cut(names.map { ($0, patches[$0] ?? "") }, diffLimit)
		let base = context(Tasks.main, Tasks.project, target.contains("..") ? target : "", named["version"] ?? "", store)
		let version = base["version"] as? String ?? ""
		let routes = base["routes"] as? [String] ?? []
		let existing = ((base["entry"] as? Json)?["lines"] as? [Json] ?? []).map { $0["text"] as? String ?? "" }
		var answer: (lines: [Json], skipped: String) = ([], "Every commit in \(target) is a merge, a version bump or a dependency chore.")
		if !kept.isEmpty {
			var input = ["CHANGE: \(target)", "VERSION: \(version)", "", "COMMITS, grouped as git-cliff groups them"]
			for group in sorted.groups {
				input.append("## " + group.name)
				for commit in group.commits {
					let sha = commit["sha"] as? String ?? ""
					input.append("- \(sha.prefix(9)) \(commit["subject"] as? String ?? "")" + (held[sha].map { "  [task #\($0)]" } ?? ""))
					let body = (commit["body"] as? String ?? "").components(separatedBy: "\n").filter { !$0.isEmpty }.map { "    " + $0 }
					input.append(contentsOf: body)
				}
			}
			input.append("")
			input.append("TASKS")
			for item in info.values.sorted(by: { ($0["task"] as? Int ?? 0) < ($1["task"] as? Int ?? 0) }) {
				input.append("#\(item["task"] as? Int ?? 0) \(item["kind"] as? String ?? ""): \(item["title"] as? String ?? "")")
				if let result = item["result"] as? String, !result.isEmpty { input.append("Result: " + result) }
			}
			input.append("")
			input.append("FILES")
			input.append(contentsOf: names.map { "\($0) +\(counts[$0]?.added ?? 0) -\(counts[$0]?.removed ?? 0)" })
			input.append("")
			input.append("CUT" + (patch.cut.isEmpty ? " none" : ""))
			input.append(contentsOf: patch.cut.map { "\($0["path"] as? String ?? "") kept \($0["kept"] as? Int ?? 0) of \($0["size"] as? Int ?? 0)" })
			input.append("")
			input.append("DIFF")
			input.append(patch.text)
			input.append("")
			input.append("ROUTES")
			input.append(contentsOf: routes)
			input.append("")
			input.append("THE ENTRY ALREADY HAS")
			input.append(contentsOf: existing.map { "- " + $0 })
			guard let reply = Memory.ask(input.joined(separator: "\n"), drafting)?.trimmingCharacters(in: .whitespacesAndNewlines), reply.contains("[") else { return Base.fail("changelog: claude -p did not answer with a JSON array") }
			answer = parse(reply, routes, existing, Set(info.keys))
		} else if commits.isEmpty {
			answer.skipped = "No commit in \(target)" + (paths.isEmpty ? "." : " touches " + paths.joined(separator: ", ") + ".")
		}
		let made = answer.lines.isEmpty ? [] : add(version, answer.lines, origin: "draft", store)
		let printed: [Json] = zip(made, answer.lines).map { ["id": $0, "text": $1["text"] as? String ?? "", "route": $1["route"] as? String ?? "", "task": $1["task"] as? Int ?? 0, "group": $1["group"] as? String ?? ""] }
		if piped(named) {
			Base.say(Base.text(["version": version, "lines": printed, "skipped": answer.skipped, "material": ["commits": kept.count, "files": names.count, "cut": patch.cut] as Json] as Json))
			return 0
		}
		if printed.isEmpty {
			Base.say("changelog: no line for \(target) in \(version)" + (answer.skipped.isEmpty ? "" : ", " + answer.skipped))
			return 0
		}
		Base.say("changelog: \(printed.count) lines proposed for \(version), waiting in Slyed")
		for line in printed {
			Base.say("line \(line["id"] as? Int ?? 0)  \(line["text"] as? String ?? "")" + ((line["route"] as? String ?? "").isEmpty ? "" : "  " + (line["route"] as? String ?? "")))
		}
		return 0
	}

	static func compare(_ remote: String, _ tags: [String], _ version: String) -> String? {
		guard let match = try? NSRegularExpression(pattern: "github\\.com[:/]([^/]+)/([^/]+?)(?:\\.git)?/?$").firstMatch(in: remote, range: NSRange(remote.startIndex..., in: remote)),
			let owner = Range(match.range(at: 1), in: remote), let repo = Range(match.range(at: 2), in: remote),
			let previous = tags.filter({ $0 != version && $0.compare(version, options: .numeric) == .orderedAscending }).max(by: { $0.compare($1, options: .numeric) == .orderedAscending }) else { return nil }
		return "[Compare \(previous)...\(version)](https://github.com/\(remote[owner])/\(remote[repo])/compare/\(previous)...\(version))"
	}

	static let drafting = """
	You write the lines of one changelog entry for an app, from one change. You never talk to the user. You print one JSON array and nothing around it, except when the array is empty: then one plain sentence follows it.

	## Input

	1. `CHANGE` and `VERSION`: what was asked for and the version the lines go under.
	2. `COMMITS`: the commits of the change grouped by kind, each with its short sha, its subject, its body and the task that holds it. A group is how the commit was filed, never what a line says.
	3. `TASKS`: the tasks that hold the commits, with their kind, title and Result.
	4. `FILES` with lines added and removed, then `CUT`, the files whose diff was shortened or left out to fit, then `DIFF`.
	5. `ROUTES`: the router paths of the app, one per line.
	6. `THE ENTRY ALREADY HAS`: the lines already in the entry.

	## What a line says

	1. One line is one capability, in the present tense, naming what the app now does. `The news page places the posts of the last year and orders them by weight` is a line. `Refactor GetLayout` is not.
	2. Only what a person using the app can see earns a line. A commit subject is written for a contributor and is not the line. A rename, a test, a dependency bump, a refactor, a rule or a reshaped table with no surface is invisible and earns none.
	3. A line carries the router path of the page it is about, copied exactly from `ROUTES`, when `ROUTES` holds one, and an empty string when it does not. Never write a path `ROUTES` does not hold.
	4. Order the lines by what a reader cares about most, not by commit order.
	5. The house voice applies to every line: no hyphens as punctuation, no em dashes, no parentheses, no identifiers a person outside the code would not recognise, so no function, file, table, flag or package names.
	6. Never a line `THE ENTRY ALREADY HAS` already says, in other words or not.
	7. Never invent a benefit to fill the entry. One commit may earn several lines and a whole change may earn none.

	## Answer

	`[{"text": "...", "route": "/path or empty", "task": 12, "group": "Features"}]`

	`task` is the number of the task in `TASKS` the line comes from, or an empty string. `group` is the group of the commit the line comes from.

	When the change is invisible, print `[]` and on the next line one sentence, without brackets, saying what the change contains. Never invent a benefit in that sentence.
	"""

	static func quoted(_ value: String) -> String {
		value.contains(":") && !value.hasPrefix("\"") ? "\"" + value.replacingOccurrences(of: "\"", with: "\\\"") + "\"" : value
	}

	static func write(_ version: String, _ store: Store) -> Int32 {
		let target = folder(store, Tasks.project)
		guard !target.isEmpty else { return Base.fail("changelog: no folder picked, slyed changelog folder <path>", 2) }
		guard let id = entry(store, Tasks.project, version, create: false), let row = store.rows("SELECT description, not_before FROM changelog_entries WHERE project_id = ? AND id = ?", [Tasks.project, id]).first else { return Base.fail("changelog: nothing written for \(version) yet", 2) }
		guard !early(row.text(1), Date()) else { return Base.fail("changelog: \(version) is not written before \(row.text(1)), slyed changelog entry \(version) --not-before none lifts it", 3) }
		let lines = store.rows("SELECT text, route FROM changelog_lines WHERE entry_id = ? AND status = 'accepted' ORDER BY n, id", [id])
		guard !lines.isEmpty else { return Base.fail("changelog: \(version) has no accepted line", 2) }
		let found = example(target, Tasks.main)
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
		let link = compare(Tasks.git(["remote", "get-url", "origin"]).out, Tasks.git(["tag", "-l", "v[0-9]*"]).out.split(separator: "\n").map(String.init), version)
		let body = lines.map { $0.text(1).isEmpty ? "- " + $0.text(0) : "- [" + $0.text(0) + "](" + $0.text(1) + ")" } + (link.map { ["", $0] } ?? [])
		let path = Tasks.main + "/" + target + "/" + version + ".md"
		try? FileManager.default.createDirectory(atPath: Tasks.main + "/" + target, withIntermediateDirectories: true)
		Base.write(path, (["---"] + head + ["---", ""] + body).joined(separator: "\n") + "\n")
		store.exec("UPDATE changelog_entries SET written_path = ?, written_at = ? WHERE project_id = ? AND id = ?", [target + "/" + version + ".md", now, Tasks.project, id])
		Base.say("changelog: wrote \(target)/\(version).md, \(lines.count) lines")
		return 0
	}

	static func run(_ args: [String]) -> Int32 {
		guard !Tasks.main.isEmpty else { return Base.fail("changelog: not inside a git repository", 2) }
		guard Consent.allows(Tasks.main, "changelog") else { return Base.fail("changelog: the changelog is off for \(Tasks.main); slyed project on changelog turns it on", 3) }
		guard let store = Tasks.store(true) else { return Base.fail("changelog: no store at \(Index.database)") }
		let changing = ["folder", "entry", "include", "add", "line", "draft", "propose", "write"].contains(args.first ?? "")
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
			guard let version = words.first, let id = entry(store, Tasks.project, version, create: true) else { return Base.fail(usage, 2) }
			if let text = named["description"] { store.exec("UPDATE changelog_entries SET description = ? WHERE project_id = ? AND id = ?", [text, Tasks.project, id]) }
			if let held = named["not-before"] {
				guard held.isEmpty || held == "none" || until(held) != nil else { return Base.fail("changelog: --not-before is YYYY-MM-DD or YYYY-MM-DDTHH:MM in local time, or none", 2) }
				store.exec("UPDATE changelog_entries SET not_before = ? WHERE project_id = ? AND id = ?", [held == "none" ? "" : held, Tasks.project, id])
			}
			Base.say("changelog: entry \(version)")
			return 0
		case "include":
			guard words.count == 3, let task = Int(words[1]), ["on", "off"].contains(words[2]), let id = entry(store, Tasks.project, words[0], create: true) else { return Base.fail(usage, 2) }
			store.transaction {
				store.exec("DELETE FROM links WHERE project_id = ? AND source_kind = 'changelog_entry' AND source_id = ? AND target_kind = 'task' AND target = ?", [Tasks.project, id, String(task)])
				store.exec("INSERT INTO links (project_id, source_kind, source_id, rel, target_kind, target, at) VALUES (?, 'changelog_entry', ?, ?, 'task', ?, ?)", [Tasks.project, id, words[2] == "on" ? "includes" : "excludes", String(task), Tasks.stamp()])
			}
			Index.graph()?.write(drop: [Drop(Tasks.project, sourceKind: "changelog_entry", sources: [id], targetKind: "task", targets: [task])], add: [GraphEdge(Tasks.project, "changelog_entry", id, words[2] == "on" ? "includes" : "excludes", "task", task)])
			Base.say("changelog: #\(task) \(words[2] == "on" ? "included" : "left out")")
			return 0
		case "add":
			guard let version = words.first, let text = named["text"], !text.isEmpty else { return Base.fail(usage, 2) }
			let made = add(version, [["text": text, "route": named["route"] ?? "", "task": named["task"] ?? ""]], origin: "user", store)
			Base.say("changelog: line \(made.first ?? 0)")
			return made.isEmpty ? 1 : 0
		case "line": return line(rest, store)
		case "draft": return draft(rest, store)
		case "propose":
			guard let version = words.first else { return Base.fail(usage, 2) }
			return propose(version, named["changes"], store)
		case "write":
			guard let version = words.first else { return Base.fail(usage, 2) }
			return write(version, store)
		case "help": return Base.fail(usage, 2)
		default: return show(args, store)
		}
	}
}

import Foundation

enum Tasks {
	static let domains = ["frontend", "data", "access", "backend", "documentation"]
	static let usage = "usage: slybar tasks board|next|focus [<domain>|none]|take \"<title>\" <slug> <feature|bug> <domain> [words]|label <id> <feature|bug> <domain>|stop <id>|tree <id> [id ...]|serve [id ...]|pass|ask <id> <Q<n>> <words>|answer <id> <Q<n>> <words>|questions [status|wait [seconds]]|report <id> [n]|report <id> put <agent> <state> <commit|-> \"<sentence>\"|reports [id ...]|ready|land <id>|close [stop|remove|keep]|get <id> <key>|put <id> <key> [value]|path <id>|rebranch <id> <number>|audit|upgrade"

	static let main: String = {
		let first = Base.run("/usr/bin/git", ["worktree", "list", "--porcelain"]).out.split(separator: "\n").first.map(String.init) ?? ""
		return first.hasPrefix("worktree ") ? String(first.dropFirst(9)) : ""
	}()
	static var board: String { main + "/.claude/tasks" }
	static var name: String { (main as NSString).lastPathComponent }
	static let facts: Json = Base.json(main + "/.claude/slyed.json")
	static var dev: String { (facts["branch"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "main" }
	static var serving: String { (facts["dev"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "just dev" }

	@discardableResult
	static func git(_ args: [String], _ dir: String? = nil) -> (code: Int32, out: String) {
		let ran = Base.run("/usr/bin/git", args, dir: dir ?? main)
		return (ran.code, ran.out.trimmingCharacters(in: .whitespacesAndNewlines))
	}

	static func number(_ name: String) -> Int {
		Int(name.prefix { $0.isNumber }) ?? 0
	}

	static func files() -> [String] {
		((try? FileManager.default.contentsOfDirectory(atPath: board)) ?? []).filter { name in
			let digits = name.prefix { $0.isNumber }
			return !digits.isEmpty && name.dropFirst(digits.count).hasPrefix("-") && name.hasSuffix(".md")
		}.sorted { number($0) < number($1) }.map { board + "/" + $0 }
	}

	static func find(_ id: String) -> String? {
		if id.hasPrefix("/") {
			return FileManager.default.fileExists(atPath: id) ? id : nil
		}
		return files().first { ($0 as NSString).lastPathComponent.hasPrefix(id + "-") }
	}

	static func missing(_ id: String) -> Int32 {
		Base.fail("task \(id): no file under .claude/tasks", 2)
	}

	static func get(_ file: String, _ key: String) -> String {
		var seen = 0
		for line in Base.read(file).components(separatedBy: "\n") {
			if line == "---" {
				seen += 1
				if seen > 1 { break }
				continue
			}
			if seen == 1, line.hasPrefix(key + ":") {
				return String(line.dropFirst(key.count + 1)).trimmingCharacters(in: .whitespaces)
			}
		}
		return ""
	}

	static func stamp() -> String {
		ISO8601DateFormatter().string(from: Date())
	}

	static func put(_ file: String, _ key: String, _ value: String) {
		var lines = Base.read(file).components(separatedBy: "\n")
		let row = value.isEmpty ? key + ":" : key + ": " + value
		var seen = 0
		var found = false
		var kind = -1
		for (at, line) in lines.enumerated() {
			if line == "---" {
				seen += 1
				if seen > 1 { break }
				continue
			}
			guard seen == 1 else { continue }
			if line.hasPrefix(key + ":") {
				lines[at] = row
				found = true
			} else if line.hasPrefix("updated_at:") {
				lines[at] = "updated_at: " + stamp()
			}
			if line.hasPrefix("type:") {
				kind = at
			}
		}
		if !found, kind >= 0 {
			lines.insert(row, at: kind + 1)
		}
		Base.write(file, lines.joined(separator: "\n"))
	}

	static func slug(_ file: String) -> String {
		let stem = ((file as NSString).lastPathComponent as NSString).deletingPathExtension
		return String(stem.drop { $0.isNumber }.dropFirst())
	}

	static func issue(_ file: String) -> String {
		(get(file, "github") as NSString).lastPathComponent
	}

	static func pull(_ file: String) -> String {
		get(file, "tags").filter { !"[] ".contains($0) }.split(separator: ",").first { $0.hasPrefix("pr-") }.map { String($0.dropFirst(3)) } ?? ""
	}

	static func trees() -> [(path: String, branch: String)] {
		var found: [(String, String)] = []
		var path = ""
		for line in git(["worktree", "list", "--porcelain"]).out.split(separator: "\n") {
			if line.hasPrefix("worktree ") {
				path = String(line.dropFirst(9))
			}
			if line.hasPrefix("branch refs/heads/") {
				found.append((path, String(line.dropFirst(18))))
			}
		}
		return found
	}

	static func checkout(_ branch: String) -> String {
		trees().first { $0.branch == branch }?.path ?? ""
	}

	static func dirty(_ tree: String) -> [Substring] {
		git(["status", "--porcelain"], tree).out.split(separator: "\n")
	}

	static func exists(_ branch: String) -> Bool {
		git(["show-ref", "--verify", "--quiet", "refs/heads/" + branch]).code == 0
	}

	static func stack() -> [pid_t] {
		Base.run("/usr/bin/pgrep", ["-fx", serving]).out.split(separator: "\n").compactMap { pid_t($0) }.filter { pid in
			Base.run("/usr/sbin/lsof", ["-a", "-p", String(pid), "-d", "cwd", "-Fn"]).out.split(separator: "\n").contains { $0 == "n" + main }
		}
	}

	static func interrupt(_ pid: pid_t) {
		let group = getpgid(pid)
		if group > 0 {
			kill(-group, SIGINT)
		}
	}

	static func shell(_ command: String, _ dir: String, _ extra: [String: String] = [:]) {
		Base.run("/bin/bash", ["-c", command], dir: dir, env: Base.tools().merging(extra) { _, new in new })
	}

	static func unneeded() {
		var lines: [String] = []
		for tree in trees() where tree.path != main {
			guard dirty(tree.path).isEmpty, git(["rev-list", "--count", dev + ".." + tree.branch]).out == "0" else { continue }
			let held = files().filter { get($0, "tree") == tree.branch }
			if held.allSatisfy({ get($0, "status") == "done" }) {
				lines.append("  git -C \"\(main)\" worktree remove \"\(tree.path)\"")
			}
		}
		if !lines.isEmpty {
			Base.say("no longer needed: clean, wholly on \(dev) and every task of it testing or done; the branch stays and tree brings the tree back")
			lines.forEach(Base.say)
		}
	}

	static func focused() -> String {
		Base.read(board + "/focus").split(separator: "\n").first.map(String.init) ?? ""
	}

	static func place(_ file: String) -> Int {
		let domain = get(file, "domain")
		if !domain.isEmpty, domain == focused() { return 0 }
		if domain == "documentation" { return 7 }
		return (domains.firstIndex(of: domain) ?? 5) + 1
	}

	static func queue() -> [(at: Int, file: String)] {
		files().filter { get($0, "status") != "done" }.map { file in
			(place(file), get(file, "type") == "bug" ? 0 : 1, number((file as NSString).lastPathComponent), file)
		}.sorted { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }.map { ($0.0, $0.3) }
	}

	static func named(_ kind: String, _ domain: String) -> Int32? {
		guard ["feature", "bug"].contains(kind) else { return Base.fail("kind: \(kind) is neither feature nor bug", 2) }
		guard domains.contains(domain) else { return Base.fail("domain: \(domain) is none of " + domains.joined(separator: " "), 2) }
		return nil
	}

	static func run(_ args: [String]) -> Int32 {
		guard !main.isEmpty else { return Base.fail("tasks: not inside a git repository", 2) }
		let rest = Array(args.dropFirst())
		switch args.first ?? "" {
		case "board": return showBoard()
		case "next": return next()
		case "focus": return focus(rest.first ?? "")
		case "take": return take(rest)
		case "label": return label(rest)
		case "stop": return stop(rest)
		case "tree": return tree(rest)
		case "serve": return serve(rest)
		case "pass": return pass()
		case "ask": return ask(rest)
		case "answer": return answer(rest)
		case "questions": return questions(rest)
		case "report": return Reports.report(rest)
		case "reports": return Reports.index(rest)
		case "ready": return ready()
		case "land": return land(rest)
		case "close": return close(rest.first ?? "stop")
		case "get":
			guard rest.count == 2 else { return Base.fail(usage, 2) }
			guard let file = find(rest[0]) else { return missing(rest[0]) }
			Base.say(get(file, rest[1]))
			return 0
		case "put":
			guard rest.count >= 2 else { return Base.fail(usage, 2) }
			guard let file = find(rest[0]) else { return missing(rest[0]) }
			put(file, rest[1], rest.dropFirst(2).joined(separator: " "))
			return 0
		case "path":
			guard rest.count == 1 else { return Base.fail(usage, 2) }
			guard let file = find(rest[0]) else { return missing(rest[0]) }
			Base.say(file)
			return 0
		case "rebranch": return rebranch(rest)
		case "audit": return audit()
		case "upgrade": return upgrade()
		default: return Base.fail(usage, 2)
		}
	}

	static func idle() -> Bool {
		!queue().contains { ["doing", "review", "testing"].contains(get($0.file, "status")) }
	}

	static func next() -> Int32 {
		Base.say("focus: " + focused())
		Base.say("queue")
		var chosen = ""
		var front = 9
		var others = 0
		var papers = 0
		var running: [(Int, String)] = []
		for entry in queue() {
			let file = entry.file
			let state = get(file, "status")
			let domain = get(file, "domain")
			let id = get(file, "id")
			Base.say("  \(id)\t\(get(file, "type"))\t\(domain.isEmpty ? "no domain" : domain)\t\(state)\t\(get(file, "title"))")
			if domain == "documentation" {
				papers += 1
			} else {
				others += 1
			}
			if state == "draft", chosen.isEmpty, domain != "documentation" || others == 0 {
				chosen = id
				front = entry.at
			}
			if state == "doing" {
				let session = get(file, "session")
				running.append((entry.at, "\(id)\t\(domain.isEmpty ? "no domain" : domain)\t\(session.isEmpty ? "no session" : session)"))
			}
		}
		if others + papers == 0 {
			Base.say("  none")
		}
		if let file = find(chosen), !chosen.isEmpty {
			Base.say("next: \(chosen)\t\(get(file, "type"))\t\(get(file, "domain"))")
		} else {
			Base.say("next: none")
		}
		for entry in running where entry.0 > front {
			Base.say("stop: \(entry.1)\tbehind \(chosen)")
		}
		if papers > 0, others > 0 {
			Base.say("held: \(papers) documentation, until the \(others) other open are done")
		}
		if idle() {
			Base.say("clear: no task is doing, in review or in testing, the board holds every task")
		}
		return 0
	}

	static func focus(_ domain: String) -> Int32 {
		switch domain {
		case "":
			Base.say("focus: " + focused())
			return 0
		case "none":
			try? FileManager.default.removeItem(atPath: board + "/focus")
			Base.say("focus: none")
			return 0
		case "documentation":
			return Base.fail("focus: documentation runs last and is never the focus", 2)
		default:
			guard domains.contains(domain) else { return Base.fail("usage: slybar tasks focus [" + domains.dropLast().joined(separator: "|") + "|none]", 2) }
			try? FileManager.default.createDirectory(atPath: board, withIntermediateDirectories: true)
			Base.write(board + "/focus", domain + "\n")
			return next()
		}
	}

	static func take(_ args: [String]) -> Int32 {
		guard args.count >= 4 else { return Base.fail("usage: slybar tasks take \"<title>\" <slug> <feature|bug> <" + domains.joined(separator: "|") + "> [words]", 2) }
		let (title, slug, kind, domain) = (args[0], args[1], args[2], args[3])
		if let code = named(kind, domain) { return code }
		try? FileManager.default.createDirectory(atPath: board, withIntermediateDirectories: true)
		if let held = files().first(where: { Tasks.slug($0) == slug }) {
			Base.say("task: \((held as NSString).lastPathComponent) already holds \(slug)")
			return 3
		}
		let id = (files().last.map { number(($0 as NSString).lastPathComponent) } ?? 0) + 1
		let file = "\(board)/\(id)-\(slug).md"
		let now = stamp()
		let rows = ["---", "id: \(id)", "parent:", "depends: []", "relations: []", "title: \(title)", "type: \(kind)", "domain: \(domain)", "size:", "status: draft", "tree: \(kind == "bug" ? "fix" : "feat")/\(id)-\(slug)",
			"session:", "review:", "blocked_from:", "retries:", "github:", "assignee: \(git(["config", "user.name"]).out)", "description:", "tags: []", "scope: []", "repos: []", "skills: []", "base:", "commits: []",
			"created_at: \(now)", "updated_at: \(now)", "questions: []", "images: []", "---", "", args.dropFirst(4).joined(separator: " "), ""]
		Base.write(file, rows.joined(separator: "\n"))
		Base.say("task \(id): \(kind), \(domain), \(title)")
		Base.say(file)
		return next()
	}

	static func label(_ args: [String]) -> Int32 {
		guard args.count == 3 else { return Base.fail("usage: slybar tasks label <id> <feature|bug> <" + domains.joined(separator: "|") + ">", 2) }
		if let code = named(args[1], args[2]) { return code }
		guard let file = find(args[0]) else { return missing(args[0]) }
		put(file, "type", args[1])
		put(file, "domain", args[2])
		Base.say("task \(args[0]): \(args[1]), \(args[2])")
		return 0
	}

	static func stop(_ args: [String]) -> Int32 {
		guard let id = args.first else { return Base.fail(usage, 2) }
		guard let file = find(id) else { return missing(id) }
		let state = get(file, "status")
		guard state == "doing" else {
			Base.say("task \(id): is \(state), only a task that is doing is stopped")
			return 3
		}
		let branch = get(file, "tree")
		let tree = checkout(branch)
		let left = tree.isEmpty ? 0 : dirty(tree).count
		put(file, "session", "")
		put(file, "status", "draft")
		Base.say("task \(id): stopped, draft again, \(branch) kept with \(left) uncommitted files; slybar tasks tree \(id) takes it up")
		return 0
	}

	static func tree(_ args: [String]) -> Int32 {
		guard let id = args.first else { return Base.fail(usage, 2) }
		guard let file = find(id) else { return missing(id) }
		let branch = get(file, "tree")
		guard !branch.isEmpty else {
			Base.say("task \(id): no branch in its tree line")
			return 2
		}
		let others = Array(args.dropFirst())
		for other in others where find(other) == nil {
			return missing(other)
		}
		var tree = checkout(branch)
		let existed = !tree.isEmpty
		if !existed {
			let tail = branch.split(separator: "/", maxSplits: 1).last.map(String.init) ?? branch
			tree = (main as NSString).deletingLastPathComponent + "/" + name + "-" + String(tail.drop { $0.isNumber }.drop { $0 == "-" })
		}
		if existed, others.isEmpty {
			if get(file, "status") == "doing" {
				Base.say("tree: \(tree) exists")
				return 2
			}
			put(file, "status", "doing")
			Base.say("task \(id): doing again in \((tree as NSString).lastPathComponent) on \(branch)")
			Base.say(tree)
			return 0
		}
		if existed {
			Base.say("tree: \(tree) exists on \(branch)")
		} else {
			git(["fetch", "-q", "origin", "main"])
			if !exists(dev) {
				git(["branch", "-q", dev, "origin/main"])
				Base.say("branch: \(dev) cut from origin/main")
			}
			let added: Int32
			if exists(branch) {
				added = git(["worktree", "add", "-q", tree, branch]).code
			} else if git(["ls-remote", "--exit-code", "--heads", "origin", branch]).code == 0 {
				added = git(["worktree", "add", "-q", "--track", "-b", branch, tree, "origin/" + branch]).code
			} else {
				added = git(["worktree", "add", "-q", "-b", branch, tree, dev]).code
			}
			guard added == 0 else { return Base.fail("tree: \(tree) was not cut on \(branch)", 4) }
			Base.say("tree: \(tree) on \(branch) from \(dev)")
			for link in facts["links"] as? [String] ?? [] {
				if FileManager.default.fileExists(atPath: main + "/" + link) {
					try? FileManager.default.createDirectory(atPath: ((tree + "/" + link) as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
					try? FileManager.default.createSymbolicLink(atPath: tree + "/" + link, withDestinationPath: main + "/" + link)
					Base.say("\(link): the primary checkout's")
				} else {
					Base.say("\(link): none on the primary checkout")
				}
			}
			for command in facts["cut"] as? [String] ?? [] {
				shell(command, tree, ["MAIN": main, "TREE": tree])
				Base.say("cut: \(command)")
			}
			Base.say("nothing of its own beyond the checkout and those links")
			if get(file, "base").isEmpty {
				put(file, "base", git(["merge-base", "HEAD", dev], tree).out)
			}
			put(file, "status", "doing")
			Base.say("task \(id): doing")
		}
		for other in others {
			guard let joined = find(other) else { continue }
			put(joined, "tree", branch)
			put(joined, "base", git(["rev-parse", "HEAD"], tree).out)
			put(joined, "status", "doing")
			Base.say("task \(other): doing in \((tree as NSString).lastPathComponent) on \(branch)")
		}
		Base.say(tree)
		return 0
	}

	static func serve(_ args: [String]) -> Int32 {
		var ids = args
		if ids.isEmpty {
			ids = files().filter { !get($0, "tree").isEmpty && ["review", "testing", "done"].contains(get($0, "status")) }.map { get($0, "id") }
		}
		for id in ids {
			guard let file = find(id) else { return missing(id) }
			let work = get(file, "tree")
			guard !work.isEmpty else {
				Base.say("task \(id): no branch in its tree line, nothing served")
				return 3
			}
			let tree = checkout(work)
			if !tree.isEmpty, !dirty(tree).isEmpty {
				Base.say("task \(id): \(tree) has uncommitted changes, nothing served")
				return 3
			}
		}
		git(["fetch", "-q", "origin", "main"])
		if exists(dev) {
			guard git(["checkout", "-q", dev]).code == 0 else { return Base.fail("branch: \(dev) does not check out on the primary checkout", 4) }
		} else {
			git(["checkout", "-q", "-b", dev, "origin/main"])
			Base.say("branch: \(dev) cut from origin/main")
		}
		let before = git(["rev-parse", "HEAD"]).out
		if git(["merge", "-q", "--no-edit", "origin/main"]).code != 0 {
			git(["merge", "--abort"])
			Base.say("branch: origin/main does not merge into \(dev), still at \(git(["rev-parse", "--short", "HEAD"]).out)")
			return 4
		}
		Base.say("base: \(dev) with \(git(["log", "--oneline", "-1", "origin/main"]).out)")
		for id in ids {
			guard let file = find(id) else { continue }
			let work = get(file, "tree")
			if git(["merge", "-q", "--no-edit", work]).code != 0 {
				git(["merge", "--abort"])
				Base.say("task \(id): \(work) does not merge into \(dev), which stays at \(git(["rev-parse", "--short", "HEAD"]).out)")
				return 5
			}
			put(file, "status", "testing")
			Base.say("task \(id): \(work) merged into \(dev), testing")
		}
		if FileManager.default.fileExists(atPath: Index.database(main)), let summary = Index.refresh(main) {
			Base.say(Index.report(summary))
		}
		_ = pass()
		unneeded()
		for entry in facts["after"] as? [Json] ?? [] {
			let paths = entry["paths"] as? [String] ?? []
			guard !paths.isEmpty, !git(["diff", "--name-only", before, "HEAD", "--"] + paths).out.isEmpty else { continue }
			Base.say(entry["say"] as? String ?? "")
			Base.say("  " + (entry["run"] as? String ?? ""))
			if entry["restart"] as? Bool == true {
				for pid in stack() {
					interrupt(pid)
					Base.say("stack: \(serving) stopped in \(name)")
				}
			}
		}
		Base.say(stack().isEmpty ? "start: \(serving)" : "stack: left running in \(name)")
		return 0
	}

	static func pass() -> Int32 {
		var count = 0
		for file in files() where get(file, "status") == "testing" {
			put(file, "status", "done")
			Base.say("task \(get(file, "id")): done")
			count += 1
		}
		if count == 0 {
			Base.say("no task is in testing")
		}
		return 0
	}

	static func ask(_ args: [String]) -> Int32 {
		guard args.count >= 3 else { return Base.fail("usage: slybar tasks ask <id> <Q<n>> <words>", 2) }
		guard let file = find(args[0]) else { return missing(args[0]) }
		let mark = "  - \"" + args[1] + ": "
		var lines = Base.read(file).components(separatedBy: "\n")
		if lines.contains(where: { $0.hasPrefix(mark) }) {
			Base.say("task \(args[0]): \(args[1]) is already open")
			return 3
		}
		let row = mark + args.dropFirst(2).joined(separator: " ").replacingOccurrences(of: "\"", with: "'") + "\""
		guard let at = lines.firstIndex(where: { $0 == "questions: []" || $0 == "questions:" }) else { return Base.fail("task \(args[0]): no questions line in its frontmatter", 2) }
		lines[at] = "questions:"
		lines.insert(row, at: at + 1)
		Base.write(file, lines.joined(separator: "\n"))
		put(file, "status", "blocked")
		put(file, "blocked_from", args[1])
		Base.say("task \(args[0]): \(args[1]) open, blocked")
		return 0
	}

	static func answer(_ args: [String]) -> Int32 {
		guard args.count >= 3 else { return Base.fail("usage: slybar tasks answer <id> <Q<n>> <words>", 2) }
		guard let file = find(args[0]) else { return missing(args[0]) }
		let mark = "  - \"" + args[1] + ": "
		var lines = Base.read(file).components(separatedBy: "\n")
		guard let at = lines.firstIndex(where: { $0.hasPrefix(mark) && $0.hasSuffix("\"") }) else {
			Base.say("task \(args[0]): \(args[1]) is not open")
			return 3
		}
		let asked = String(lines[at].dropFirst(mark.count).dropLast())
		lines.remove(at: at)
		let open = lines.contains { $0.hasPrefix("  - \"") }
		if !open, let head = lines.firstIndex(of: "questions:") {
			lines[head] = "questions: []"
		}
		while lines.last == "" {
			lines.removeLast()
		}
		if !lines.contains("## Answers") {
			lines += ["", "## Answers", ""]
		}
		lines += ["- \(args[1]): \(asked)", "  " + args.dropFirst(2).joined(separator: " "), ""]
		Base.write(file, lines.joined(separator: "\n"))
		if !open {
			put(file, "blocked_from", "")
			put(file, "status", "draft")
		}
		put(file, "id", get(file, "id"))
		Base.say("task \(args[0]): \(args[1]) answered")
		return 0
	}

	static func questions(_ args: [String]) -> Int32 {
		let path = Base.cache + "/plans/questions-" + name + "/plan.json"
		switch args.first ?? "" {
		case "status", "wait":
			return Review.review([path] + args)
		case "":
			var asked: [Json] = []
			for file in files() {
				var seen = 0
				var open = false
				for line in Base.read(file).components(separatedBy: "\n") {
					if line == "---" {
						seen += 1
						if seen > 1 { break }
						continue
					}
					guard seen == 1 else { continue }
					if line == "questions:" {
						open = true
					} else if open, line.hasPrefix("  - \""), line.hasSuffix("\""), let cut = line.range(of: ": ") {
						asked.append(["label": String(line.dropFirst(5)[..<cut.lowerBound]), "task": get(file, "id"), "kind": get(file, "type"), "domain": get(file, "domain"), "title": get(file, "title"), "text": String(line[cut.upperBound...].dropLast()), "status": "pending", "answer": ""])
					} else if open {
						open = false
					}
				}
			}
			guard !asked.isEmpty else {
				Base.say("no open questions on \(name)")
				return 3
			}
			let round = (Base.json(path)["round"] as? Int ?? 0) + 1
			try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
			let found = Review.session()
			Base.write(path, Base.text(["title": "Questions of \(name)", "dir": main, "session": found["sessionId"] ?? "", "state": "open", "round": round, "questions": asked] as Json, pretty: true))
			guard Review.show(path) == 0 else { return Base.fail("Slyed did not open the questions") }
			Base.say("\(asked.count) open questions on \(name), at \(path)")
			return 0
		default:
			return Base.fail(usage, 2)
		}
	}

	static func ready() -> Int32 {
		git(["fetch", "-q", "origin", "main"])
		guard exists(dev) else {
			Base.say("branch: \(dev) does not exist, nothing is merged into it")
			return 2
		}
		let shown = facts["images"] as? [String] ?? []
		var lacking = false
		var closes: [String] = []
		var count = 0
		for file in files() {
			let id = get(file, "id")
			let state = get(file, "status")
			if state == "testing" {
				Base.say("task \(id): in testing, the complete suites have not passed for it")
				lacking = true
				count += 1
				continue
			}
			let work = get(file, "tree")
			guard state == "done", !work.isEmpty, pull(file).isEmpty else { continue }
			let number = get(file, "github").isEmpty ? "" : issue(file)
			count += 1
			if git(["merge-base", "--is-ancestor", work, dev]).code != 0 {
				Base.say("task \(id): \(work) is not merged into \(dev) at its newest commit")
				lacking = true
			}
			let text = Base.read(file).components(separatedBy: "\n")
			if !text.contains("## Result") {
				Base.say("task \(id): no ## Result in the task file")
				lacking = true
			}
			if !text.contains(where: { $0.hasPrefix("served: ") }) {
				Base.say("task \(id): no served: line from the tester under ## Result")
				lacking = true
			}
			let base = get(file, "base")
			let images = ((try? FileManager.default.contentsOfDirectory(atPath: board + "/" + id)) ?? []).filter { $0.hasSuffix(".png") }
			if !shown.isEmpty, images.isEmpty, !git(["diff", "--name-only", base.isEmpty ? "origin/main" : base, work, "--"] + shown).out.isEmpty {
				Base.say("task \(id): touches \(shown.joined(separator: " ")) and has no image under .claude/tasks/\(id)/")
				lacking = true
			}
			if number.isEmpty {
				Base.say("task \(id): no issue, the sync has not run for it")
				lacking = true
			} else {
				closes.append("Closes #" + number)
			}
			Base.say("task \(id): \(get(file, "title"))")
		}
		if count == 0 {
			Base.say("no task is done and waiting for a pull request")
			return 2
		}
		if lacking {
			Base.say("not ready")
			return 3
		}
		Base.say("ready: \(dev), \(git(["rev-list", "--count", "origin/main.." + dev]).out) commits over origin/main")
		closes.forEach(Base.say)
		return 0
	}

	static func land(_ args: [String]) -> Int32 {
		guard let id = args.first else { return Base.fail(usage, 2) }
		guard let file = find(id) else { return missing(id) }
		let branch = get(file, "tree")
		let tree = branch.isEmpty ? "" : checkout(branch)
		git(["fetch", "-q", "origin", "main"])
		if !tree.isEmpty, !dirty(tree).isEmpty {
			Base.say("tree: \(tree) has uncommitted changes")
			return 3
		}
		if !branch.isEmpty, exists(branch), git(["rev-list", "--count", "origin/main.." + branch]).out != "0" {
			Base.say("task \(id): \(branch) has commits that are not on origin/main, push main first")
			return 4
		}
		if !tree.isEmpty {
			git(["worktree", "remove", tree])
			Base.say("tree: \(tree) removed")
		}
		if !branch.isEmpty {
			if exists(branch) {
				git(["branch", "-q", "-D", branch])
			}
			git(["push", "-q", "origin", "--delete", branch])
		}
		put(file, "tree", "")
		put(file, "session", "")
		put(file, "status", "done")
		Base.say("task \(id): done and landed, \(branch.isEmpty ? "no branch" : branch) removed")
		Base.say("main: " + git(["log", "--oneline", "-1", "origin/main"]).out)
		return 0
	}

	static func close(_ mode: String) -> Int32 {
		guard ["stop", "remove", "keep"].contains(mode) else { return Base.fail("usage: slybar tasks close [stop|remove|keep]", 2) }
		Base.say("trees")
		for tree in trees() where tree.path != main {
			let short = (tree.path as NSString).lastPathComponent
			if !dirty(tree.path).isEmpty {
				Base.say("  \(short): uncommitted changes, kept")
				continue
			}
			let held = files().filter { get($0, "tree") == tree.branch }
			if let open = held.last(where: { get($0, "status") != "done" }) {
				Base.say("  \(short): task \(get(open, "id")) is \(get(open, "status")), kept")
				continue
			}
			if held.isEmpty {
				Base.say("  \(short): task unknown, kept")
				continue
			}
			git(["worktree", "remove", tree.path])
			Base.say("  \(short): removed, \(tree.branch) stays")
		}
		Base.say("stack")
		if mode == "keep" {
			Base.say("  left as it is")
			return 0
		}
		let pids = stack()
		pids.forEach(interrupt)
		Base.say(pids.isEmpty ? "  \(serving) was not running in \(name)" : "  \(serving) stopped in \(name)")
		Base.say(mode)
		for command in facts[mode] as? [String] ?? [] {
			shell(command, main)
			Base.say("  " + command)
		}
		return 0
	}

	static func rebranch(_ args: [String]) -> Int32 {
		guard args.count == 2 else { return Base.fail(usage, 2) }
		guard let file = find(args[0]) else { return missing(args[0]) }
		let old = get(file, "tree")
		let fresh = (old.split(separator: "/").first.map(String.init) ?? "feat") + "/" + args[1] + "-" + slug(file)
		guard old != fresh else { return 0 }
		if git(["ls-remote", "--exit-code", "--heads", "origin", old]).code == 0 {
			Base.say("task \(get(file, "id")): \(old) is on origin and keeps its name")
			return 0
		}
		if exists(old) {
			git(["branch", "-m", old, fresh])
		}
		put(file, "tree", fresh)
		Base.say("task \(get(file, "id")): branch \(fresh)")
		return 0
	}

	static func showBoard() -> Int32 {
		Base.say("focus: " + focused())
		Base.say("tasks")
		func row(_ file: String) {
			let number = get(file, "github").isEmpty ? "" : issue(file)
			let pr = pull(file)
			let domain = get(file, "domain")
			Base.say("  \(get(file, "id"))\t\(get(file, "type"))\t\(domain.isEmpty ? "no domain" : domain)\t\(get(file, "status"))\t\(get(file, "title"))\t\(get(file, "tree"))\t\(number.isEmpty ? "not synced" : "issue " + number)\t\(pr.isEmpty ? "no PR" : "PR " + pr)")
		}
		let open = queue().map(\.file)
		let merged = files().filter { get($0, "status") == "done" && !get($0, "tree").isEmpty }
		(open + merged).forEach(row)
		if open.isEmpty, merged.isEmpty {
			Base.say("  none")
		}
		Base.say("trees")
		for tree in trees() where tree.path != main {
			let ahead = git(["rev-list", "--count", dev + ".." + tree.branch])
			Base.say("  \((tree.path as NSString).lastPathComponent)\t\(tree.branch)\t\(ahead.code == 0 ? ahead.out : "0") not on \(dev)\t\(dirty(tree.path).isEmpty ? "clean" : "uncommitted")")
		}
		unneeded()
		Base.say("served")
		let head = git(["rev-parse", "--abbrev-ref", "HEAD"]).out
		if head == dev {
			Base.say("  on \(head), \(git(["rev-list", "--count", "origin/main..HEAD"]).out) commits over origin/main")
			let merges = git(["log", "--merges", "--format=  %s", "origin/main..HEAD"]).out
			if !merges.isEmpty {
				Base.say("  " + merges)
			}
		} else {
			Base.say("  on \(head), not on \(dev)")
		}
		Base.say("  \(serving) is \(stack().isEmpty ? "not running" : "running") in \(name)")
		Base.say("main")
		git(["fetch", "-q", "origin", "main"])
		Base.say("  " + git(["log", "--oneline", "-1", "origin/main"]).out)
		return 0
	}

	static func upgrade() -> Int32 {
		var renamed = 0
		var bare: [String] = []
		for file in files() {
			if get(file, "type") == "fix" {
				var lines = Base.read(file).components(separatedBy: "\n")
				if let at = lines.firstIndex(of: "type: fix") {
					lines[at] = "type: bug"
					Base.write(file, lines.joined(separator: "\n"))
					renamed += 1
				}
			}
			if get(file, "status") != "done", get(file, "domain").isEmpty {
				bare.append("  \(get(file, "id"))\t\(get(file, "type"))\t\(get(file, "title"))")
			}
		}
		Base.say("kind: \(renamed) task files moved from fix to bug")
		Base.say("no domain: \(bare.count) open, each takes slybar tasks label <id> <feature|bug> <domain>")
		bare.forEach(Base.say)
		return 0
	}

	static func audit() -> Int32 {
		let fm = FileManager.default
		git(["fetch", "-q", "origin", "main"])
		Base.say("old system")
		let old = main + "/.claude/skills/tasks"
		Base.say("  .claude/skills/tasks: " + (fm.fileExists(atPath: old) ? "still here, the plugin replaces it" : "gone"))
		var naming: [String] = []
		for path in ["CLAUDE.md", ".claude/agents", ".claude/rules", ".claude/hooks", ".claude/skills"] {
			let full = main + "/" + path
			let names = (fm.subpaths(atPath: full) ?? []).map { path + "/" + $0 }
			for name in (names.isEmpty ? [path] : names) where !name.hasPrefix(".claude/skills/tasks/") {
				let text = Base.read(main + "/" + name)
				if text.contains("skills/tasks/scripts") || text.contains("take.sh") || text.contains("tree.sh") || text.contains("serve.sh") || text.contains("board.sh") {
					naming.append(name)
				}
			}
		}
		Base.say("  names its scripts: " + (naming.isEmpty ? "nothing" : naming.joined(separator: " ")))
		Base.say("tasks")
		var open = 0
		var landable: [String] = []
		for file in files() {
			let state = get(file, "status")
			let branch = get(file, "tree")
			guard state != "done" || !branch.isEmpty else { continue }
			if state == "done", checkout(branch).isEmpty, !exists(branch) || git(["rev-list", "--count", "origin/main.." + branch]).out == "0" {
				landable.append(get(file, "id"))
				continue
			}
			open += 1
			var found: [String] = []
			if get(file, "type") == "fix" { found.append("kind fix") }
			if state != "done", get(file, "domain").isEmpty { found.append("no domain") }
			if branch.isEmpty {
				found.append("no branch")
			} else if !exists(branch) {
				found.append(git(["ls-remote", "--exit-code", "--heads", "origin", branch]).code == 0 ? "branch only on origin" : "branch never cut or gone")
			} else {
				let base = get(file, "base")
				let made = git(["rev-list", "--count", (base.isEmpty ? dev : base) + ".." + branch]).out
				let ahead = git(["rev-list", "--count", dev + ".." + branch]).out
				let landed = git(["rev-list", "--count", "origin/main.." + branch]).out
				found.append("\(made) commits")
				found.append(ahead == "0" ? (landed == "0" ? "all on origin/main" : "all on \(dev), not pushed") : "\(ahead) not on \(dev)")
				found.append("last " + git(["log", "-1", "--format=%cs", branch]).out)
			}
			let text = Base.read(file).components(separatedBy: "\n")
			if text.contains("## Result") { found.append("has a result") }
			let asked = text.filter { $0.hasPrefix("  - \"Q") }.count
			if asked > 0 { found.append("\(asked) open questions") }
			Base.say("  \(get(file, "id"))\t\(state)\t\(branch.isEmpty ? "-" : branch)\t\(found.joined(separator: ", "))\t\(get(file, "title"))")
		}
		if open == 0 {
			Base.say("  none open")
		}
		if !landable.isEmpty {
			Base.say("done with a branch line, no worktree, nothing off origin/main: \(landable.count), each takes slybar tasks land <id>")
			Base.say("  " + landable.joined(separator: " "))
		}
		Base.say("worktrees")
		var listed = 0
		for tree in trees() where tree.path != main {
			listed += 1
			let held = files().filter { get($0, "tree") == tree.branch }
			let live = held.filter { get($0, "status") != "done" }.map { get($0, "id") }
			let ahead = git(["rev-list", "--count", dev + ".." + tree.branch]).out
			let changed = dirty(tree.path).count
			let verdict = held.isEmpty ? "no task names it" : live.isEmpty ? "every task of it done" : "holds " + live.joined(separator: " ")
			Base.say("  \(tree.path)\t\(tree.branch)\t\(ahead) not on \(dev)\t\(changed) uncommitted\tlast \(git(["log", "-1", "--format=%cs", tree.branch]).out)\t\(verdict)")
		}
		if listed == 0 {
			Base.say("  none")
		}
		unneeded()
		Base.say("branches")
		let named = Set(files().map { get($0, "tree") })
		let loose = git(["for-each-ref", "--format=%(refname:short)", "refs/heads/feat", "refs/heads/fix"]).out.split(separator: "\n").map(String.init).filter { !named.contains($0) }
		for branch in loose {
			Base.say("  \(branch)\tno task names it\t\(git(["rev-list", "--count", dev + ".." + branch]).out) not on \(dev)\tlast \(git(["log", "-1", "--format=%cs", branch]).out)")
		}
		if loose.isEmpty {
			Base.say("  none without a task")
		}
		Base.say("left behind")
		let ids = Set(files().map { get($0, "id") })
		var left: [String] = []
		for name in ((try? fm.contentsOfDirectory(atPath: board)) ?? []).sorted() {
			if name.hasSuffix(".tmp") { left.append("  .claude/tasks/\(name)\ttemporary file") }
			if !name.isEmpty, name.allSatisfy(\.isNumber), !ids.contains(name) { left.append("  .claude/tasks/\(name)/\tfolder of a task that has no file") }
		}
		for name in ((try? fm.contentsOfDirectory(atPath: main + "/.claude")) ?? []).sorted() where name.hasSuffix(".tmp") || name == "board.jsonl" || name == "lcp.json" {
			left.append("  .claude/\(name)\t" + (name.hasSuffix(".tmp") ? "temporary file" : "file of the old system"))
		}
		if !fm.fileExists(atPath: main + "/.claude/slyed.json") { left.append("  .claude/slyed.json\tmissing, the slyed-init skill writes it") }
		(left.isEmpty ? ["  nothing"] : left).forEach(Base.say)
		return 0
	}
}

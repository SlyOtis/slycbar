import Foundation

enum Review {
	static let usage = "usage: slybar review <plan.json|-> [status|wait [seconds]|verify|put]; a plan carries watch {name: path} that wakes a wait and head, the commit it was put up on; .claude/slyed.json labels true or {open, sent, approved} mirrors the state on the pull request of the branch"
	static let longest = 3600
	static let index = Base.cache + "/plans.json"

	static func parent(_ pid: Int32) -> Int32 {
		var info = kinfo_proc()
		var size = MemoryLayout<kinfo_proc>.stride
		var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
		guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
		return info.kp_eproc.e_ppid
	}

	static func session() -> Json {
		var pid = getpid()
		for _ in 0..<8 where pid > 1 {
			let found = Base.json(Base.sessions + "/\(pid).json")
			if found["sessionId"] is String {
				return found
			}
			pid = parent(pid)
		}
		return [:]
	}

	static func absolute(_ path: String) -> String {
		path.hasPrefix("/") ? path : FileManager.default.currentDirectoryPath + "/" + path
	}

	static func check(_ plan: Json) -> String? {
		let changes = plan["changes"] as? [Json] ?? []
		guard !changes.isEmpty else { return "the plan has no changes" }
		for (at, change) in changes.enumerated() {
			let n = at + 1
			guard let target = change["path"] as? String, target.hasPrefix("/") else { return "change \(n) needs an absolute path" }
			guard let proposed = change["proposed"] as? String, proposed.hasPrefix("/") else { return "change \(n) needs an absolute proposed path or its contents" }
			guard FileManager.default.fileExists(atPath: proposed) else { return "change \(n): no proposed file at \(proposed)" }
			if let base = change["base"] as? String, !base.isEmpty, !FileManager.default.fileExists(atPath: base) { return "change \(n): no base file at \(base)" }
		}
		return nil
	}

	static func place(_ given: Json, _ path: String) -> String? {
		let fm = FileManager.default
		let dir = (path as NSString).deletingLastPathComponent
		try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
		let old = Base.json(path)
		let before = old["changes"] as? [Json] ?? []
		var plan = given
		var changes = plan["changes"] as? [Json] ?? []
		for at in changes.indices {
			var change = changes[at]
			let target = change["path"] as? String ?? ""
			let prior = before.first { $0["path"] as? String == target && !target.isEmpty }
			let was = prior.flatMap { $0["proposed"] as? String }.map { Base.read($0) }
			if let contents = change["contents"] as? String {
				var proposed = change["proposed"] as? String ?? ""
				if !proposed.hasPrefix("/") {
					proposed = dir + "/proposed/\(at + 1)-" + (target.isEmpty ? "change" : (target as NSString).lastPathComponent)
				}
				try? fm.createDirectory(atPath: (proposed as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
				guard (try? contents.write(toFile: proposed, atomically: true, encoding: .utf8)) != nil else { return "change \(at + 1): the proposed file \(proposed) was not written" }
				change["proposed"] = proposed
				change["contents"] = nil
			}
			let same = was.map { $0 == Base.read(change["proposed"] as? String ?? "") } ?? false
			if change["status"] == nil {
				change["status"] = same ? prior?["status"] ?? "pending" : "pending"
			}
			if change["comments"] == nil {
				change["comments"] = prior?["comments"] ?? []
			}
			if !same {
				change["status"] = "pending"
				change["comments"] = (change["comments"] as? [Json] ?? []).filter { $0["status"] == nil || !($0["text"] as? String ?? "").isEmpty }.map { entry -> Json in
					var kept = entry
					kept["status"] = nil
					return kept
				}
			}
			changes[at] = change
		}
		plan["changes"] = changes
		plan["head"] = head(plan)
		if plan["comments"] == nil {
			plan["comments"] = old["comments"] ?? []
		}
		if plan["title"] == nil, let title = old["title"] {
			plan["title"] = title
		}
		plan["round"] = before.isEmpty ? plan["round"] ?? 1 : (old["round"] as? Int ?? 1) + 1
		plan["state"] = "open"
		plan["run"] = nil
		Base.write(path, Base.text(plan, pretty: true))
		return nil
	}

	static func own(_ path: String) {
		var plan = Base.json(path)
		let found = session()
		var changed = false
		if (plan["session"] as? String ?? "").isEmpty, let sid = found["sessionId"] as? String {
			plan["session"] = sid
			changed = true
		}
		if (plan["dir"] as? String ?? "").isEmpty {
			plan["dir"] = found["cwd"] as? String ?? FileManager.default.currentDirectoryPath
			changed = true
		}
		if plan["state"] == nil {
			plan["state"] = "open"
			changed = true
		}
		if plan["head"] == nil {
			plan["head"] = head(plan)
			changed = true
		}
		if changed {
			Base.write(path, Base.text(plan, pretty: true))
		}
		guard let sid = found["sessionId"] as? String ?? plan["session"] as? String, !sid.isEmpty else { return }
		Base.edit(index) { $0[sid] = path }
		try? FileManager.default.removeItem(atPath: told(sid))
	}

	static func record(_ path: String) {
		var plan = Base.json(path)
		guard let sid = plan["session"] as? String, !sid.isEmpty, var changes = plan["changes"] as? [Json] else { return }
		let fm = FileManager.default
		let ref = "refs/slyed/" + sid + ".plan"
		var tips: [String: String] = [:]
		for at in changes.indices {
			let target = changes[at]["path"] as? String ?? ""
			let proposed = changes[at]["proposed"] as? String ?? ""
			var dir = (target as NSString).deletingLastPathComponent
			while dir.count > 1, !fm.fileExists(atPath: dir) {
				dir = (dir as NSString).deletingLastPathComponent
			}
			var env = Base.tools()
			func git(_ args: [String]) -> (code: Int32, out: String) {
				let found = Base.run("/usr/bin/git", ["-C", dir] + args, env: env)
				return (found.code, found.out.trimmingCharacters(in: .whitespacesAndNewlines))
			}
			let top = git(["rev-parse", "--show-toplevel"])
			let store = git(["rev-parse", "--absolute-git-dir"])
			guard top.code == 0, store.code == 0, target.hasPrefix(top.out + "/"), fm.fileExists(atPath: proposed) else { continue }
			let index = store.out + "/slyed/" + sid + ".plan.index"
			try? fm.createDirectory(atPath: store.out + "/slyed", withIntermediateDirectories: true)
			env["GIT_INDEX_FILE"] = index
			var parent = tips[top.out] ?? ""
			if parent.isEmpty {
				parent = git(["rev-parse", "-q", "--verify", "HEAD^{commit}"]).out
				try? fm.removeItem(atPath: index)
				guard !parent.isEmpty, git(["read-tree", parent]).code == 0 else { continue }
			}
			let blob = git(["hash-object", "-w", "--", proposed])
			guard blob.code == 0, git(["update-index", "--add", "--cacheinfo", "100644," + blob.out + "," + String(target.dropFirst(top.out.count + 1))]).code == 0 else { continue }
			let tree = git(["write-tree"])
			let said = [changes[at]["title"] as? String ?? "", changes[at]["why"] as? String ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
			let made = git(["commit-tree", tree.out, "-p", parent, "-m", said.isEmpty ? (target as NSString).lastPathComponent : said])
			guard tree.code == 0, made.code == 0 else { continue }
			tips[top.out] = made.out
			changes[at]["commit"] = made.out
			_ = git(["update-ref", ref, made.out])
		}
		guard !tips.isEmpty else { return }
		plan["changes"] = changes
		Base.write(path, Base.text(plan, pretty: true))
	}

	static func told(_ sid: String) -> String {
		(Base.env["TMPDIR"] ?? "/tmp") + "/slycbar.plan." + sid
	}

	static func status(_ path: String) -> Json {
		let plan = Base.json(path)
		let changes = plan["changes"] as? [Json] ?? []
		let rows: [Json] = changes.enumerated().map { at, change in
			["change": at + 1, "title": change["title"] ?? "", "path": change["path"] ?? "", "proposed": change["proposed"] ?? "", "status": change["status"] ?? "pending", "edited": change["edited"] ?? false, "comments": change["comments"] ?? []]
		}
		let asked = plan["questions"] as? [Json] ?? []
		let decided = rows.filter { ($0["status"] as? String ?? "pending") != "pending" }.count + asked.filter { ($0["status"] as? String ?? "pending") != "pending" }.count
		let hunks = (path as NSString).deletingLastPathComponent + "/hunks.jsonl"
		let current = head(plan)
		return ["plan": path, "title": plan["title"] ?? "", "state": plan["state"] ?? "open", "round": plan["round"] ?? 1, "session": plan["session"] ?? "", "decided": decided, "pending": rows.count + asked.count - decided,
			"comments": plan["comments"] ?? [], "run": plan["run"] ?? NSNull(), "changes": rows, "focus": plan["focus"] ?? [], "groups": plan["groups"] ?? [], "view": plan["view"] ?? "sides", "questions": plan["questions"] ?? [], "watch": plan["watch"] ?? [:] as Json, "head": plan["head"] ?? "", "current": current, "stale": !(plan["head"] as? String ?? "").isEmpty && plan["head"] as? String != current, "hunks": FileManager.default.fileExists(atPath: hunks) ? hunks : NSNull()]
	}

	static func repo(_ plan: Json) -> String {
		var dir = ((plan["changes"] as? [Json])?.first?["path"] as? String).map { ($0 as NSString).deletingLastPathComponent } ?? plan["dir"] as? String ?? ""
		while dir.count > 1, !FileManager.default.fileExists(atPath: dir) {
			dir = (dir as NSString).deletingLastPathComponent
		}
		return dir
	}

	static func head(_ plan: Json) -> String {
		let dir = repo(plan)
		return dir.isEmpty ? "" : Base.run("/usr/bin/git", ["-C", dir, "rev-parse", "-q", "--verify", "HEAD"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
	}

	static func labels(_ given: Any?, _ state: String) -> (add: String, remove: [String])? {
		guard given as? Bool == true || given is Json else { return nil }
		let names = ["open": "review/open", "sent": "review/sent", "approved": "review/approved"].merging((given as? Json ?? [:]).compactMapValues { $0 as? String }) { $1 }
		let now = names[state == "revising" ? "open" : state] ?? ""
		guard !now.isEmpty else { return nil }
		return (now, names.values.filter { $0 != now }.sorted())
	}

	static func mirror(_ path: String) {
		var plan = Base.json(path)
		let dir = repo(plan)
		guard !dir.isEmpty, let root = Consent.root(dir), let set = labels(Tasks.facts(of: root)["labels"], plan["state"] as? String ?? "open"), plan["label"] as? String != set.add else { return }
		let branch = Base.run("/usr/bin/git", ["-C", dir, "branch", "--show-current"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !branch.isEmpty else { return }
		Base.run("gh", ["label", "create", set.add], dir: dir)
		guard Base.run("gh", ["pr", "edit", branch, "--add-label", set.add] + set.remove.flatMap { ["--remove-label", $0] }, dir: dir).code == 0 else {
			_ = Base.fail("review: gh could not put \(set.add) on the pull request of \(branch)")
			return
		}
		plan["label"] = set.add
		Base.write(path, Base.text(plan, pretty: true))
	}

	static func bound(_ given: Any?) -> Int? {
		guard let given else { return 600 }
		guard let seconds = (given as? NSNumber)?.doubleValue ?? (given as? String).flatMap({ Double($0) }), seconds > 0, seconds < 1e9 else { return nil }
		return Int(seconds.rounded(.up))
	}

	static func wait(_ path: String, _ seconds: Int) -> Json {
		let limit = max(1, min(seconds, longest))
		let end = Base.now + Double(limit)
		let plan = Base.json(path)
		let watched = (plan["watch"] as? [String: String] ?? [:]).mapValues { $0.hasPrefix("/") ? $0 : (plan["dir"] as? String ?? "") + "/" + $0 }
		let before = watched.mapValues(Base.modified)
		while Base.now < end {
			let state = Base.json(path)["state"] as? String ?? "open"
			if state == "sent" || state == "approved" {
				mirror(path)
				return status(path)
			}
			let woke = watched.keys.sorted().filter { Base.modified(watched[$0] ?? "") != before[$0] }
			if !woke.isEmpty {
				var found = status(path)
				found["woke"] = woke
				return found
			}
			Thread.sleep(forTimeInterval: min(1, max(0.05, end - Base.now)))
		}
		var found = status(path)
		found["waited"] = limit
		return found
	}

	static func show(_ path: String) -> Int32 {
		guard Base.env["SLYCBAR_CACHE"] == nil else { return 0 }
		guard FileManager.default.fileExists(atPath: Base.editApp) else { return Base.fail("Slyed is not installed, run slybar install") }
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-_.~")
		return Base.run("/usr/bin/open", ["slyed://review?plan=" + (path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path)]).code
	}

	static func fresh() -> String {
		let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
		return Base.cache + "/plans/" + stamp + "-" + String(getpid()) + "/plan.json"
	}

	static func open(_ given: Json?, _ target: String) -> (Json?, String?) {
		let path = target.isEmpty ? fresh() : absolute(target)
		if let given {
			if let failed = place(given, path) { return (nil, failed) }
		} else {
			guard FileManager.default.fileExists(atPath: path) else { return (nil, "no plan at \(path)") }
			let plan = Base.json(path)
			guard !plan.isEmpty else { return (nil, "the plan at \(path) is not a json object") }
			if (plan["changes"] as? [Json] ?? []).contains(where: { $0["contents"] is String }), let failed = place(plan, path) { return (nil, failed) }
		}
		if let failed = check(Base.json(path)) { return (nil, failed) }
		own(path)
		record(path)
		mirror(path)
		let code = show(path)
		var found = status(path)
		if code != 0 {
			found["editor"] = "not opened"
		}
		return (found, nil)
	}

	static func review(_ args: [String]) -> Int32 {
		guard let first = args.first else { return Base.fail(usage, 2) }
		let verb = args.count > 1 ? args[1] : ""
		if first == "-" || verb == "put" {
			guard args.count <= 2 else { return Base.fail(usage, 2) }
			guard let given = Base.parse(String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)) else { return Base.fail("the plan on stdin is not a json object") }
			let (found, failed) = open(given, first == "-" ? "" : first)
			if let failed { return Base.fail(failed) }
			Base.say(Base.text(found ?? [:], pretty: true))
			return 0
		}
		let path = absolute(first)
		switch verb {
		case "":
			let (found, failed) = open(nil, path)
			if let failed { return Base.fail(failed) }
			return found?["editor"] == nil ? 0 : Base.fail("Slyed did not open the plan")
		case "status":
			guard FileManager.default.fileExists(atPath: path) else { return Base.fail("no plan at \(path)") }
			Base.say(Base.text(status(path), pretty: true))
			return 0
		case "wait":
			guard FileManager.default.fileExists(atPath: path) else { return Base.fail("no plan at \(path)") }
			guard let seconds = bound(args.count > 2 ? args[2] : nil) else { return Base.fail("review: wait takes a number of seconds above 0, \(longest) at most", 2) }
			Base.say(Base.text(wait(path, seconds), pretty: true))
			return 0
		case "verify":
			guard FileManager.default.fileExists(atPath: path) else { return Base.fail("no plan at \(path)") }
			return verify(path)
		default:
			return Base.fail(usage, 2)
		}
	}

	static let auditing = """
	You review one plan of proposed file changes as a reader who has none of the author's context. You never talk to the user. You print one JSON array and nothing around it.

	## Input

	`PLAN`, then one `CHANGE` per file with its `TITLE`, its `WHY`, the `CURRENT` lines of the file and the `PROPOSED` lines, each line with its number.

	## Answer

	`[{"change": 1, "side": "proposed", "line": 12, "end": 14, "severity": "blocker", "text": "..."}]`

	1. `change` is the number of the change. `side` is `base` for a line of `CURRENT`, `proposed` for a line of `PROPOSED` and `change` for the whole change, with `line` 0. `line` and `end` are the numbers shown against that side.
	2. A `blocker` is a defect that breaks behaviour, a contract, access or data, and `text` says what breaks and why. A `nit` is anything else worth the author's time.
	3. Say nothing about style the neighbouring code does not already hold, and nothing the diff does not touch.
	4. An empty array is a valid answer.
	"""

	static func notes(_ reply: String, _ count: Int) -> (blockers: [Json], nits: [Json], notes: [Int: [Json]]) {
		var blockers: [Json] = []
		var nits: [Json] = []
		var notes: [Int: [Json]] = [:]
		for one in Memory.array(reply) {
			guard let n = (one["change"] as? Int) ?? Int(one["change"] as? String ?? ""), n >= 1, n <= count, let text = (one["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { continue }
			let line = one["line"] as? Int ?? 0
			let blocker = one["severity"] as? String == "blocker"
			let side = one["side"] as? String ?? (line > 0 ? "proposed" : "change")
			let end = one["end"] as? Int ?? line
			let found: Json = ["change": n, "side": side, "line": line, "end": end, "text": text]
			if blocker { blockers.append(found) } else { nits.append(found) }
			notes[n - 1, default: []].append(["side": side, "line": line, "end": end, "text": (blocker ? "blocker: " : "nit: ") + text, "by": "verify"])
		}
		return (blockers, nits, notes)
	}

	static func verify(_ path: String) -> Int32 {
		var plan = Base.json(path)
		if let failed = check(plan) { return Base.fail(failed) }
		let changes = plan["changes"] as? [Json] ?? []
		func numbered(_ file: String) -> [String] {
			Base.read(file).components(separatedBy: "\n").prefix(2000).enumerated().map { "\($0 + 1) \($1)" }
		}
		var input = ["PLAN: " + (plan["title"] as? String ?? ""), "ROUND: \(plan["round"] as? Int ?? 1)"]
		for (at, change) in changes.enumerated() {
			let target = change["path"] as? String ?? ""
			let current = (change["base"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? target
			input += ["", "CHANGE \(at + 1): \(target)", "TITLE: " + (change["title"] as? String ?? ""), "WHY: " + (change["why"] as? String ?? ""), "CURRENT"] + numbered(current) + ["PROPOSED"] + numbered(change["proposed"] as? String ?? "")
		}
		guard let reply = Memory.ask(input.joined(separator: "\n"), auditing) else { return Base.fail("review: claude -p did not answer") }
		let heard = notes(reply, changes.count)
		var kept = changes
		for at in kept.indices {
			kept[at]["comments"] = (kept[at]["comments"] as? [Json] ?? []).filter { $0["by"] as? String != "verify" } + (heard.notes[at] ?? [])
		}
		plan["changes"] = kept
		Base.write(path, Base.text(plan, pretty: true))
		let verdict: Json = ["reviewer": "independent", "round": plan["round"] as? Int ?? 1, "head": plan["head"] ?? "", "status": heard.blockers.isEmpty ? "pass" : "block", "blockers": heard.blockers, "nits": heard.nits, "at": ISO8601DateFormatter().string(from: Date())]
		let file = (path as NSString).deletingLastPathComponent + "/review.json"
		Base.write(file, Base.text(verdict, pretty: true))
		Base.say(Base.text(verdict.merging(["file": file]) { $1 }, pretty: true))
		return 0
	}

	static func why(_ log: String, _ id: String, _ path: String) -> String {
		guard let handle = FileHandle(forReadingAtPath: log) else { return "" }
		let size = handle.seekToEndOfFile()
		handle.seek(toFileOffset: size > 400000 ? size - 400000 : 0)
		let lines = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n")
		handle.closeFile()
		var seen = false
		for line in lines.reversed() {
			guard let entry = Base.parse(String(line)), let role = entry["type"] as? String else { continue }
			let content = (entry["message"] as? Json)?["content"]
			let blocks = content as? [Json] ?? []
			if role == "user" {
				if seen, content is String || blocks.contains(where: { $0["type"] as? String == "text" }) { return "" }
				continue
			}
			guard role == "assistant" else { continue }
			if !seen {
				seen = blocks.contains { $0["type"] as? String == "tool_use" && (id.isEmpty ? ($0["input"] as? Json)?["file_path"] as? String == path : $0["id"] as? String == id) }
				guard seen else { continue }
			}
			let said = (blocks.last(where: { $0["type"] as? String == "text" })?["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
			if !said.isEmpty {
				return String(said.suffix(1000))
			}
		}
		return ""
	}

	static func snap(_ sid: String, _ path: String, _ why: String?) {
		guard !sid.isEmpty, path.hasPrefix("/") else { return }
		let fm = FileManager.default
		var dir = (path as NSString).deletingLastPathComponent
		while dir.count > 1, !fm.fileExists(atPath: dir) {
			dir = (dir as NSString).deletingLastPathComponent
		}
		var env = Base.tools()
		func git(_ args: [String]) -> (code: Int32, out: String) {
			let found = Base.run("/usr/bin/git", ["-C", dir] + args, env: env)
			return (found.code, found.out.trimmingCharacters(in: .whitespacesAndNewlines))
		}
		let store = git(["rev-parse", "--absolute-git-dir"])
		guard store.code == 0 else { return }
		let ref = "refs/slyed/" + sid
		var parent = git(["rev-parse", "-q", "--verify", ref + "^{commit}"])
		if parent.code != 0 {
			parent = git(["rev-parse", "-q", "--verify", "HEAD^{commit}"])
		}
		let index = store.out + "/slyed/" + sid + ".index"
		try? fm.createDirectory(atPath: store.out + "/slyed", withIntermediateDirectories: true)
		env["GIT_INDEX_FILE"] = index
		if !fm.fileExists(atPath: index), parent.code == 0 {
			guard git(["read-tree", parent.out]).code == 0 else { return }
		}
		_ = git(["add", "-A", "--", path])
		let tree = git(["write-tree"])
		guard tree.code == 0 else { return }
		if parent.code == 0, git(["rev-parse", parent.out + "^{tree}"]).out == tree.out { return }
		let said = why.map { $0.isEmpty ? (path as NSString).lastPathComponent : $0 } ?? "base"
		let made = git(["commit-tree", tree.out] + (parent.code == 0 ? ["-p", parent.out] : []) + ["-m", said])
		guard made.code == 0 else {
			_ = Base.fail("slybar guard: no snapshot of \(path) on \(ref), git commit-tree failed, the repository may have no user.name and user.email")
			return
		}
		_ = git(["update-ref", ref, made.out])
	}

	static func off() -> Bool {
		if let set = Base.env["SLYCBAR_PLAN"] {
			return set == "off"
		}
		return Base.read(Base.here + "/.env").split(separator: "\n").contains { $0.trimmingCharacters(in: .whitespaces) == "SLYCBAR_PLAN=off" }
	}

	static func gate(_ sid: String) -> String? {
		guard !sid.isEmpty, !off() else { return nil }
		let fm = FileManager.default
		let path = Base.json(index)[sid] as? String ?? ""
		let plan = path.isEmpty ? [:] : Base.json(path)
		let changes = plan["changes"] as? [Json] ?? []
		guard !changes.isEmpty else {
			if fm.fileExists(atPath: told(sid)) {
				try? fm.removeItem(atPath: told(sid))
				return nil
			}
			Base.write(told(sid), "")
			return "slycbar: this plan was not put up for review. Present the intended changes as their proposed file contents with the slycbar review_open tool, or slybar review - with the plan on stdin, then wait with review_wait or slybar review <plan> wait, revise on the feedback, and call ExitPlanMode once every change is accepted. A plan that changes no file calls ExitPlanMode again."
		}
		let marks = changes.map { $0["status"] as? String ?? "pending" }
		let state = plan["state"] as? String ?? "open"
		if state == "approved" || marks.allSatisfy({ $0 == "accepted" }) {
			Base.edit(index) { $0[sid] = nil }
			return nil
		}
		let accepted = marks.filter { $0 == "accepted" }.count
		let rejected = marks.filter { $0 == "rejected" }.count
		return "slycbar: the review of \(plan["title"] as? String ?? "the plan") at \(path) is \(state), round \(plan["round"] as? Int ?? 1): \(accepted) accepted, \(rejected) rejected, \(marks.count - accepted - rejected) pending. Wait for it with review_wait or slybar review \(path) wait, read the feedback with review_status, revise with review_open and this plan path, and call ExitPlanMode once every change is accepted."
	}

	static let guide = "slycbar puts a plan of real file changes before the user in Slyed, the slycbar editor. In plan mode, present the intended changes as their full proposed file contents with review_open, never as prose alone: one change per file, in the order the work is done, with title, why, the absolute target path and the contents. Slyed numbers the changes 1, 2, 3 and splits each into its diff hunks, numbered 2.1, 2.2 within change 2; write the why of a change as a numbered list with one line per hunk in file order, and use these numbers whenever you refer to a change. Slyed shows every hunk of every file in one diff, and the user accepts or rejects each hunk, with or without a comment. Call review_wait right after review_open, in the same turn, and call it again when it returns with waited set: nothing comes back until the user has decided every hunk. The result holds, in each change's comments, one entry per hunk in file order with side, line, end, status accepted or rejected, and text when the user commented. When the state is sent, revise the plan as a whole on those entries and call review_open again with the same plan path and every change; a change whose contents did not change keeps its verdicts. When the user asks to see only some of the changes, read the hunks file named by review_status, work out which hunks they mean from the two files at those lines, and call review_open with the plan path and focus; Slyed then shows those open, the rest collapsed, and the review is done when the hunks in focus are decided. When the user asks to compare two files, two versions of an api or two applications, put the comparison up the same way: one change per pair of files with base the left file, proposed the right file, path the right file and no contents, after bringing both sides to the same shape first where that removes noise, such as sorted keys and one formatting for json, and for two folders one change per file that differs. Then read the hunks file, sort the hunks into groups by what they mean, such as breaking changes, additions, documentation only and noise, with a title for each, collapse the groups the user did not ask about, and send them with review_open, the plan path and groups. The user can select lines in the diff and ask a question about them; it arrives as a message and, in a review, as a comment on that change with question true, side, line and end. Answer it by setting answer on that comment and calling review_open with the plan path and that change as only its path and its comments; Slyed shows the question and the answer under those lines. A comment of your own with side, line, end and text is shown the same way, as a note under the lines it is about. When the user asks for single view or side by side, call review_open with the plan path and view single or sides. When the state is approved, every hunk in focus is accepted: apply exactly that and do not open the review again. Call ExitPlanMode only then; a hook refuses it before."

	static let tools: [Json] = [
		["name": "review_open", "description": "Put a plan of proposed file changes up for review in Slyed, or revise one. Each change carries the full proposed file contents; slycbar writes them beside the plan file and never touches the target. With plan and no changes it opens that plan again. Returns the plan path and its status.",
			"inputSchema": ["type": "object", "properties": [
				"plan": ["type": "string", "description": "Absolute path of the plan file. Omit for a new plan; pass it to revise a plan."],
				"title": ["type": "string", "description": "What the plan does, one line."],
				"changes": ["type": "array", "description": "One entry per file, in the order the work is done. Slyed numbers them from 1 and their hunks 1.1, 1.2.", "items": ["type": "object", "properties": [
					"title": ["type": "string"], "why": ["type": "string", "description": "A numbered list, one line per hunk of this file in file order."], "path": ["type": "string", "description": "Absolute path of the target file."],
					"contents": ["type": "string", "description": "The full proposed contents of the file."], "proposed": ["type": "string", "description": "Absolute path of a file that already holds the proposed contents, instead of contents."],
					"base": ["type": "string", "description": "Absolute path of the left side when it is not the target's current contents."],
					"diff": ["type": "array", "items": ["type": "string"], "description": "How git aligns this change: one of histogram (the default), patience, minimal, myers, and any of ignore-all-space, ignore-space-change, ignore-space-at-eol, ignore-blank-lines, ignore-cr-at-eol."],
					"comments": ["type": "array", "description": "The change's comments with an answer field filled for each question; omit to keep them."]] as Json, "required": ["path"]] as Json],
				"comments": ["type": "array", "description": "Plan wide comments with answers; omit to keep them."],
				"focus": ["type": "array", "items": ["type": "string"], "description": "Hunk numbers such as 1.4 and 2.1, read from the hunks file. Slyed shows these open and asks a verdict on these only; every other hunk is listed collapsed. An empty list puts every hunk in focus. Pass it with plan and no changes to refocus an open review."],
				"groups": ["type": "array", "description": "Named groups of hunks, shown in this order in place of the file order, each under its title. A collapsed group lists its hunks closed and asks no verdict on them. Hunks in no group follow under Everything else, collapsed. Pass it with plan and no changes to regroup an open review.", "items": ["type": "object", "properties": ["title": ["type": "string"], "hunks": ["type": "array", "items": ["type": "string"]], "collapsed": ["type": "boolean"]] as Json, "required": ["title", "hunks"]] as Json],
				"view": ["type": "string", "enum": ["single", "sides"], "description": "sides, the default, shows the current lines left and the proposed right; single shows each hunk as one column. Pass it with plan and no changes to switch an open review."],
				"watch": ["type": "object", "description": "Named targets as name to path of a file or folder. review_wait returns early with woke set to the names whose target changed while it waited, and a plan is still bound by the seconds of the wait. Pass it with plan and no changes to set them on an open review.", "additionalProperties": ["type": "string"]]] as Json] as Json],
		["name": "review_status", "description": "Read a review: state (open, sent, revising, approved), round, every change with its status and comments, the plan wide comments, the focus, the view, and hunks, the path of a jsonl file Slyed writes within seconds of opening with one line per hunk: hunk, change, path, side, line, end, added, removed. Questions carry question true.",
			"inputSchema": ["type": "object", "properties": ["plan": ["type": "string", "description": "Absolute path of the plan file."]] as Json, "required": ["plan"]] as Json,
			"annotations": ["readOnlyHint": true]],
		["name": "review_wait", "description": "Wait until the user has decided every hunk in Slyed, state sent or approved, then return the review: each change with its status and one comment entry per hunk carrying side, line, end, status and text. A change with edited true had its proposed lines changed by the user in Slyed: the file at its proposed path is what was accepted, so read it and write exactly that, never the contents sent. Returns after seconds with waited set when the user is not done; call it again.",
			"inputSchema": ["type": "object", "properties": ["plan": ["type": "string", "description": "Absolute path of the plan file."], "seconds": ["type": "integer", "description": "How long to wait, 600 by default, at most 3600."]] as Json, "required": ["plan"]] as Json,
			"annotations": ["readOnlyHint": true]],
		["name": "plan", "description": "Plan an order through slycbar: it runs Claude Code in plan mode in the primary checkout, stores the plan, its spec and its draft tasks with their dependencies, and puts the plan up in Slyed for approval. Returns the plan id, the task ids and the review path. Nothing is started before the user has approved every hunk.",
			"inputSchema": ["type": "object", "properties": ["order": ["type": "string", "description": "The order in words."]] as Json, "required": ["order"]] as Json],
		["name": "run", "description": "Distribute an approved plan: slycbar cuts the tree of each draft task whose dependencies are done and starts a Claude Code worker with the repo's task agent on its brief, at most three at a time. A task whose dependency is not done waits for a later run. With no id it takes every plan of the repo.",
			"inputSchema": ["type": "object", "properties": ["id": ["type": "integer", "description": "The plan id; omit for every approved plan."]] as Json]],
		["name": "ask", "description": "Put a question to the user through slycbar: it is recorded on a task as Q<n>, blocks the task and is put before the user in Slyed; with the id of a session where no task holds the question it is recorded on the session and blocks nothing. It is put with the three options, the summary and the list of what was not checked that you give with it. A question memory or an earlier answer already settles is not asked and the answer is returned. Returns the one line slybar tasks ask prints.",
			"inputSchema": ["type": "object", "properties": [
				"id": ["type": ["integer", "string"], "description": "The task the question belongs to, or the session id when no task holds it; a question of any shape takes a session id as a todo does."],
				"label": ["type": "string", "description": "The question's label, Q<n>, the next number of the task; T<n> for a todo."],
				"words": ["type": "string", "description": "The question, one sentence that stands on its own: what it is about, with the names, values or files it concerns, so someone who has not read the chat can answer it; the task as #<id> when it has one."],
				"why": ["type": "string", "description": "At least six words on what cannot be decided without the answer; a todo needs none."],
				"about": ["type": "string", "enum": ["name", "component", "drop", "holder", "level", "contract", "behaviour"], "description": "What the question is about; the task's domain asks only some of these: frontend name or component, data name or drop, access holder or level, backend contract, a bug behaviour, documentation nothing; a todo and a question on a session id need none."],
				"shape": ["type": "string", "enum": ["text", "yes-no", "choice", "todo", "decision"], "description": "text by default. todo is a step the user has to do by hand, because a hook or the permission check refused it: it is listed beside the questions with a tick, and needs command or link and the label T<n>. decision is something you decided on your own, for example on the user saying you decide: it is shown to the user to see and correct, never blocks you, and takes the label D<n>."],
				"command": ["type": "string", "description": "With the shape todo, the exact command the user runs."],
				"link": ["type": "string", "description": "With the shape todo, the link the user opens."],
				"choices": ["type": "array", "items": ["type": "string"], "description": "At least two, with the shape choice."],
				"options": ["type": "array", "items": ["type": "string"], "minItems": 3, "maxItems": 3, "description": "The three answers the user could give, each one or two plain sentences in the words the user would use, the most likely first; for the shape yes-no each starts with yes or no, for the shape choice with one of the choices. A question needs them; a todo and a decision take none."],
				"summary": ["type": "string", "description": "One short line that says what the three options come to and how they differ. A question needs it; a todo and a decision take none."],
				"unchecked": ["type": "array", "items": ["type": "string"], "description": "One short line for each thing the options rest on that you did not check: a file not read, a behaviour assumed, a fact from memory that may be stale; empty when there is none."],
				"anyway": ["type": "boolean", "description": "Ask it although an earlier answer is close."]] as Json, "required": ["id", "label", "words"]] as Json],
		["name": "answer", "description": "Record an answer to an open question: the user's, or the session's own decision when the user said you decide. The id is a task id, or the session id for a question asked in the chat. Returns the one line slybar tasks answer prints.",
			"inputSchema": ["type": "object", "properties": [
				"id": ["type": "string", "description": "The task id, or the session id."],
				"label": ["type": "string", "description": "The question's label, Q<n>."],
				"words": ["type": "string", "description": "The answer."],
				"outcome": ["type": "string", "enum": ["withdrawn", "done", "dismissed"], "description": "withdrawn closes a question that later work settled and needs no answer; done closes a todo the step of which is done; dismissed closes a todo that is not to be done."]] as Json, "required": ["id", "label"]] as Json],
	]

	static func call(_ name: String, _ args: Json) -> (String, Bool) {
		let plan = args["plan"] as? String ?? ""
		switch name {
		case "review_open":
			var given: Json?
			if let changes = args["changes"] as? [Json], !changes.isEmpty {
				let prior = plan.isEmpty ? [] : Base.json(absolute(plan))["changes"] as? [Json] ?? []
				var built: Json = ["changes": changes.map { change -> Json in
					guard change["contents"] == nil, change["proposed"] == nil, let old = prior.first(where: { $0["path"] as? String == change["path"] as? String }) else { return change }
					return old.merging(change) { _, mine in mine }
				}]
				for key in ["title", "comments", "focus", "groups", "view", "watch"] where args[key] != nil {
					built[key] = args[key]
				}
				if !plan.isEmpty {
					var old = Base.json(absolute(plan))
					old["changes"] = nil
					old["comments"] = nil
					old["round"] = nil
					old["focus"] = nil
					old["groups"] = nil
					built.merge(old) { mine, _ in mine }
				}
				given = built
			} else if plan.isEmpty {
				return ("review_open needs changes, or the plan path of an existing plan", true)
			} else if args["focus"] != nil || args["groups"] != nil || args["view"] != nil || args["watch"] != nil {
				var old = Base.json(absolute(plan))
				guard !old.isEmpty else { return ("no plan at \(plan)", true) }
				for key in ["focus", "groups", "view", "watch"] where args[key] != nil {
					old[key] = args[key]
				}
				Base.write(absolute(plan), Base.text(old, pretty: true))
			}
			let (found, failed) = open(given, plan)
			if let failed { return (failed, true) }
			return (Base.text(found ?? [:], pretty: true), false)
		case "review_status":
			guard FileManager.default.fileExists(atPath: absolute(plan)) else { return ("no plan at \(plan)", true) }
			return (Base.text(status(absolute(plan)), pretty: true), false)
		case "review_wait":
			guard FileManager.default.fileExists(atPath: absolute(plan)) else { return ("no plan at \(plan)", true) }
			guard let seconds = bound(args["seconds"]) else { return ("seconds is a number above 0, \(longest) at most", true) }
			return (Base.text(wait(absolute(plan), seconds), pretty: true), false)
		case "plan", "run", "ask", "answer":
			guard let exe = Bundle.main.executablePath else { return ("slybar is not at a path", true) }
			let id = (args["id"] as? Int).map(String.init) ?? args["id"] as? String ?? ""
			var rest = [id]
			switch name {
			case "plan": rest = [args["order"] as? String ?? ""]
			case "run": rest = id.isEmpty ? [] : [id]
			case "ask":
				rest += [args["label"] as? String ?? "", args["words"] as? String ?? "", "--why", args["why"] as? String ?? "", "--about", args["about"] as? String ?? ""]
				if let shape = args["shape"] as? String { rest += ["--shape", shape] }
				if let choices = args["choices"] as? [String], !choices.isEmpty { rest += ["--choices", choices.joined(separator: "|")] }
				for option in args["options"] as? [String] ?? [] { rest += ["--option", option] }
				if let summary = args["summary"] as? String { rest += ["--summary", summary] }
				for line in args["unchecked"] as? [String] ?? [] { rest += ["--unchecked", line] }
				if args["anyway"] as? Bool == true { rest.append("--anyway") }
				for key in ["command", "link"] where args[key] != nil { rest += ["--" + key, args[key] as? String ?? ""] }
			default:
				rest += [args["label"] as? String ?? "", args["words"] as? String ?? ""]
				if let outcome = args["outcome"] as? String { rest.append("--" + outcome) }
			}
			let ran = Base.run("/bin/sh", ["-c", "exec 2>&1; exec \"$@\"", "sh", exe, "tasks", name] + rest)
			return (ran.out.trimmingCharacters(in: .whitespacesAndNewlines), ran.code != 0)
		default:
			return ("unknown tool \(name)", true)
		}
	}

	static func mcp() -> Int32 {
		let lock = NSLock()
		let send = { (message: Json) in
			var body = message
			body["jsonrpc"] = "2.0"
			lock.lock()
			FileHandle.standardOutput.write(Data((Base.text(body) + "\n").utf8))
			lock.unlock()
		}
		let group = DispatchGroup()
		while let line = readLine() {
			guard let message = Base.parse(line), let method = message["method"] as? String, let id = message["id"] else { continue }
			let params = message["params"] as? Json ?? [:]
			switch method {
			case "initialize":
				send(["id": id, "result": ["protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18", "capabilities": ["tools": [:] as Json], "serverInfo": ["name": "slycbar", "version": Tools.version()], "instructions": guide] as Json])
			case "ping":
				send(["id": id, "result": [:] as Json])
			case "tools/list":
				send(["id": id, "result": ["tools": tools]])
			case "tools/call":
				group.enter()
				DispatchQueue.global().async {
					let (text, failed) = call(params["name"] as? String ?? "", params["arguments"] as? Json ?? [:])
					send(["id": id, "result": ["content": [["type": "text", "text": text]], "isError": failed] as Json])
					group.leave()
				}
			default:
				send(["id": id, "error": ["code": -32601, "message": "Method not found"] as Json])
			}
		}
		group.wait()
		return 0
	}

	static func compare(_ args: [String]) -> Int32 {
		guard args.count == 2 else { return Base.fail("usage: slybar compare <path> <path>", 2) }
		let paths = args.map { $0.hasPrefix("/") ? $0 : FileManager.default.currentDirectoryPath + "/" + $0 }
		for path in paths where !FileManager.default.fileExists(atPath: path) {
			return Base.fail("no file at \(path)")
		}
		guard FileManager.default.fileExists(atPath: Base.editApp) else { return Base.fail("Slyed is not installed, run slybar install") }
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-_.~")
		let a = paths[0].addingPercentEncoding(withAllowedCharacters: allowed) ?? paths[0]
		let b = paths[1].addingPercentEncoding(withAllowedCharacters: allowed) ?? paths[1]
		return Base.run("/usr/bin/open", ["slyed://compare?a=" + a + "&b=" + b]).code
	}
}

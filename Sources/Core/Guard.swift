import Foundation
import Kit
import CryptoKit
import Store
import Space

enum Guard {
	static let writes = ["Edit", "Write", "MultiEdit", "NotebookEdit"]
	/// The tools the repeated call guard never held: a plan, a question and a hand back are asked once by design.
	static let unrepeated = ["ExitPlanMode", "AskUserQuestion", "SubagentHandback"]
	static let patience = 3.0

	final class Held<T>: @unchecked Sendable {
		var value: T
		var late = false
		let lock = NSLock()
		init(_ value: T) { self.value = value }
	}

	static func deadline<T>(_ seconds: Double, _ late: T, _ work: @escaping () -> T) -> T {
		let held = Held(late)
		let done = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			let value = work()
			held.lock.lock()
			if !held.late { held.value = value }
			held.lock.unlock()
			done.signal()
		}
		if done.wait(timeout: .now() + max(0.05, seconds)) == .timedOut {
			held.lock.lock()
			held.late = true
			held.lock.unlock()
		}
		held.lock.lock()
		defer { held.lock.unlock() }
		return held.value
	}

	static func repeated(_ sid: String, _ agent: String, _ tool: String, _ fields: Json, _ failed: Bool) -> (deny: String?, warn: String?) {
		guard !sid.isEmpty, !tool.isEmpty, let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]) else { return (nil, nil) }
		let key = Compress.fnv(tool + " " + String(decoding: data, as: UTF8.self))
		let folder = Base.cache + "/guard"
		let file = folder + "/" + sid + (agent.isEmpty ? "" : "." + agent) + ".calls"
		try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		var held = Base.read(file).split(separator: "\n").map(String.init)
		if failed {
			guard let at = held.lastIndex(of: key) else { return (nil, nil) }
			held[at] += "!"
		} else {
			held = Array((held + [key]).suffix(20))
		}
		Base.write(file, held.joined(separator: "\n"))
		let run = held.reversed().prefix { $0.hasSuffix("!") ? $0.dropLast() == key : $0 == key }
		if failed {
			guard run.prefix(while: { $0.hasSuffix("!") }).count == 3 else { return (nil, nil) }
			let given = ["command", "file_path", "notebook_path", "pattern", "path", "description", "prompt"].compactMap { fields[$0] as? String }.first ?? ""
			return (nil, "slyed guard: \(tool)\(given.isEmpty ? "" : " " + String(given.prefix(120))) has failed 3 times in a row with the same input. Stop repeating it and change the approach.")
		}
		let same = run.count
		if same >= 5 { return ("slyed guard: \(tool) has run \(same) times in a row with the same input and the loop is stuck. Change the approach, or hand back with partial: and what remains.", nil) }
		if same >= 3 { return (nil, "slyed guard: \(tool) has run \(same) times in a row with the same input; the same call gives the same answer.") }
		return (nil, nil)
	}

	static let sleeps = Compress.re(#"\bsleep\s+([0-9]+(\.[0-9]+)?)"#)
	static let loops = Compress.re(#"\b(until|while)\b[\s\S]*\bsleep\b"#)

	static func polls(_ fields: Json) -> String? {
		guard let command = fields["command"] as? String, fields["run_in_background"] as? Bool != true else { return nil }
		let bare = Compress.swap(Compress.quotes, command, "''")
		let found = sleeps.matches(in: bare, range: NSRange(bare.startIndex..., in: bare))
		let seconds: [Double] = found.compactMap { one in Range(one.range(at: 1), in: bare).flatMap { Double(String(bare[$0])) } }
		let long = seconds.contains { $0 >= 5 }
		guard long || Compress.hit(loops, bare) else { return nil }
		return "slyed guard: this command polls. A wait is the command itself with run_in_background, whose notification arrives when it ends, or slycbar agents wait <agent> <working|blocked|idle> for a session; a sleep or a loop around one burns the window doing nothing."
	}

	/// The linked worktree a path sits in: its folder, top, the primary checkout and the branch, nil outside one.
	static func linked(_ path: String) -> (dir: String, top: String, primary: String, branch: String)? {
		let fm = FileManager.default
		var dir = (path as NSString).deletingLastPathComponent
		while dir.count > 1, !fm.fileExists(atPath: dir) {
			dir = (dir as NSString).deletingLastPathComponent
		}
		let found = Base.run("/usr/bin/git", ["-C", dir, "rev-parse", "--show-toplevel", "--git-common-dir", "--abbrev-ref", "HEAD"])
		let said = found.out.split(separator: "\n").map(String.init)
		guard found.code == 0, said.count == 3 else { return nil }
		func real(_ at: String) -> String { URL(fileURLWithPath: at).resolvingSymlinksInPath().path }
		let top = real(said[0])
		let common = real(said[1].hasPrefix("/") ? said[1] : dir + "/" + said[1])
		let primary = (common as NSString).deletingLastPathComponent
		guard common.hasSuffix("/.git"), primary != top, said[2] != "HEAD" else { return nil }
		return (dir, top, primary, said[2])
	}

	/// True in a task agent, or in the worktree of a task: the place the hand-back, plan and fence rules hold.
	static func tasked(_ input: Json, _ dir: String) -> Bool {
		if working(input) { return true }
		guard let tree = linked(dir + "/x"), let store = Index.open(), let project = Index.project(store, tree.primary) else { return false }
		return !store.rows("SELECT 1 FROM tasks WHERE project_id = ? AND tree = ? LIMIT 1", [project, tree.branch]).isEmpty
	}

	static func fence(_ path: String) -> String? {
		func real(_ at: String) -> String { URL(fileURLWithPath: at).resolvingSymlinksInPath().path }
		guard let tree = linked(path), let store = Index.open(), let project = Index.project(store, tree.primary) else { return nil }
		let (dir, top, branch) = (tree.dir, tree.top, tree.branch)
		let scope = store.rows("SELECT scope FROM tasks WHERE project_id = ? AND tree = ?", [project, branch])
			.flatMap { $0.text(0).filter { !"[]\"' ".contains($0) }.split(separator: ",").map(String.init) }
		guard !scope.isEmpty else { return nil }
		let full = real(dir) + "/" + (path as NSString).lastPathComponent
		let rel = full.hasPrefix(top + "/") ? String(full.dropFirst(top.count + 1)) : path
		guard !rel.hasPrefix(".claude/"), !rel.hasPrefix("test/"), !Tasks.owned(scope, rel) else { return nil }
		return "slyed guard: \(rel) is outside the scope of the tasks on \(branch): \(scope.joined(separator: ", ")). It is not written here; hand it back as a needs: line in your report."
	}

	/// The review of every markdown file is opt-in: the project fact `docs` set to true.
	static func reviewing(_ dir: String) -> Bool {
		guard let found = project(dir) else { return false }
		return Tasks.facts(of: found.root)["docs"] as? Bool == true
	}

	static func budget(_ input: Json) -> String? {
		let log = input["transcript_path"] as? String ?? ""
		guard !log.isEmpty else { return nil }
		let live = Context.running(log)
		let five = Index.open()?.rows("SELECT five_pct FROM account_usage WHERE email = ?", [Accounts.active()]).first?.real(0) ?? 0
		guard live > 6 || five >= 85 else { return nil }
		return "\(live) agents in flight, 5 h window at \(Int(five))%: wait for one to return"
	}

	static func plain(_ pattern: String) -> String? {
		var name = pattern
		if name.hasPrefix("\\b") { name.removeFirst(2) }
		if name.hasSuffix("\\b") { name.removeLast(2) }
		for lead in ["func ", "fn "] where name.hasPrefix(lead) { name.removeFirst(lead.count) }
		guard name.count >= 4, name.first?.isNumber == false, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else { return nil }
		return name
	}

	static func orient(_ fields: Json, _ cwd: String) -> String? {
		guard let name = plain(fields["pattern"] as? String ?? "") else { return nil }
		let given = fields["path"] as? String ?? ""
		guard let root = Memory.root(given.hasPrefix("/") && FileManager.default.fileExists(atPath: given) ? (given as NSString).deletingLastPathComponent : cwd) else { return nil }
		guard let store = Index.open(), let project = Index.project(store, root) else { return nil }
		let defs = store.rows("SELECT f.path, s.line FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.name = ? ORDER BY f.path, s.line LIMIT 6", [project, name])
		guard !defs.isEmpty else { return nil }
		let refs = store.rows("SELECT count(*) FROM refs r JOIN files f ON f.id = r.file_id WHERE f.project_id = ? AND r.name = ?", [project, name]).first?.int(0) ?? 0
		return "slyed index already knows \(name): defined at " + defs.map { "\($0.text(0)):\($0.int(1))" }.joined(separator: ", ") + "; \(refs) references. slyed index find \(name) lists every definition and reference with what encloses it; slyed index uses \(name) what reaches it."
	}

	static let reportLine = Compress.re(#"^\s*#\d+\s+\S+.*\(slyed tasks report[^)]*\)"#, [.anchorsMatchLines])
	static let notLooked = Compress.re(#"^\s*not looked:"#, [.anchorsMatchLines, .caseInsensitive])

	static func handback(_ text: String) -> String? {
		let words = text.split(whereSeparator: { $0.isWhitespace }).count
		var missing: [String] = []
		if words > 80, !Compress.hit(reportLine, text) { missing.append("the `#<id> <state> … (slyed tasks report …)` line") }
		if !Compress.hit(notLooked, text) { missing.append("a `not looked:` line") }
		guard !missing.isEmpty else { return nil }
		return "slyed guard: the report is \(words) words and lacks " + missing.joined(separator: " and ") + ". Hand back short: the `#<id> <state> <sentence> (slyed tasks report <id> put …)` line, `not looked:` with what was not read, and nothing the diff, the report and the transcript already carry."
	}

	static func unheld(_ reply: String) -> String? {
		let lines = reply.components(separatedBy: "\n")
		func section(_ head: Regex<Substring>) -> [String] {
			guard let at = lines.lastIndex(where: { $0.firstMatch(of: head) != nil }) else { return [] }
			return Array(lines[(at + 1)...].prefix { $0.firstMatch(of: #/^\s*\*\*[^*]+\*\*:?\s*$/#) == nil })
		}
		var points: [(number: Int, text: String)] = []
		for line in section(#/^\s*\*\*Not done\*\*:?\s*$/#) {
			if let found = line.firstMatch(of: #/^\s*(\d+)\.\s+(.*)$/#) {
				points.append((Int(found.1) ?? 0, String(found.2)))
			} else if !points.isEmpty, !line.trimmingCharacters(in: .whitespaces).isEmpty {
				points[points.count - 1].text += " " + line.trimmingCharacters(in: .whitespaces)
			}
		}
		var named: Set<Int> = []
		for line in section(#/^\s*\*\*Questions\*\*:?\s*$/#) {
			guard let found = line.firstMatch(of: #/^\s*\**Q\d+\**[,:.]?\s*on\s+([^:]{1,80}):/#) else { continue }
			named.formUnion(found.1.matches(of: #/\d+/#).compactMap { Int($0.output) })
		}
		let waits = #/(?i)waits on|waiting on|blocked|your (?:review|decision|verdict|answer|word)|Q\d+/#
		let loose = points.filter { !named.contains($0.number) && $0.text.firstMatch(of: waits) == nil }
		guard !loose.isEmpty else { return nil }
		return "slyed guard: the reply stops with **Not done** points that nothing blocks: " + loose.map { "\($0.number). \($0.text)" }.joined(separator: "; ") + ". Carry on with these now, in parallel where they are independent. A point that truly cannot move is restated with what it waits on and the `Q<n>` of a question about it, put through the mcp tool `ask` and not written in the reply."
	}

	static func working(_ input: Json) -> Bool {
		if !(Base.env["SLYCBAR_AGENT"] ?? "").isEmpty { return true }
		let agent = input["agent_id"] as? String ?? ""
		return !agent.isEmpty && Tasks.store() != nil && !Tasks.sessions(Tasks.project, [agent]).isEmpty
	}

	static func last(_ log: String) -> String {
		guard let handle = FileHandle(forReadingAtPath: log) else { return "" }
		defer { handle.closeFile() }
		let size = handle.seekToEndOfFile()
		handle.seek(toFileOffset: size > 262_144 ? size - 262_144 : 0)
		for line in String(decoding: handle.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").reversed() where line.contains("\"assistant\"") {
			guard let content = (Base.parse(String(line))?["message"] as? Json)?["content"] as? [Json] else { continue }
			if let handed = content.first(where: { $0["name"] as? String == "SubagentHandback" }) { return (handed["input"] as? Json)?["message"] as? String ?? "" }
			let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
			if !text.isEmpty { return text }
		}
		return ""
	}

	static let heredoc = Compress.re(#"<<-?[ \t]*['"]?[A-Za-z_][A-Za-z0-9_]*"#)
	static let heredocLead = Compress.re(#"^<<-?[ \t]*['"]?"#)
	static let editing = Compress.re(#"(^|[ \t])(g?sed)([ \t].*)?[ \t](-[a-zA-Z]*i|--in-place)|(^|[ \t])perl([ \t].*)?[ \t]-[a-zA-Z0-9]*i|^[ \t]*tee([ \t]|$)"#, [.dotMatchesLineSeparators])
	static let redirect = Compress.re(#">>?[ \t]*[^ \t<>()]+"#)

	static func bare(_ text: String) -> String {
		var scalars = text.unicodeScalars
		while scalars.last == "\n" { scalars.removeLast() }
		return String(scalars)
	}

	static func sha(_ text: String) -> String {
		SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
	}

	static func shelled(_ command: String, _ cwd: String) -> String? {
		var skip = ""
		var kept: [String] = []
		for line in command.components(separatedBy: "\n") {
			if !skip.isEmpty {
				if String(line.drop(while: { $0 == "\t" })) == skip { skip = "" }
				continue
			}
			kept.append(line)
			if let found = heredoc.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)), let at = Range(found.range, in: line) {
				skip = Compress.swap(heredocLead, String(line[at]), "")
			}
		}
		var found: [String] = []
		for line in kept.joined(separator: "\n").replacingOccurrences(of: ">|", with: ">").components(separatedBy: CharacterSet(charactersIn: ";&|\n")) {
			if Compress.hit(editing, line) {
				found += line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
			}
			for one in redirect.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
				guard var target = Range(one.range, in: line).map({ String(line[$0]) }) else { continue }
				target.removeFirst()
				if target.hasPrefix(">") { target.removeFirst() }
				found.append(String(target.drop(while: { $0 == " " || $0 == "\t" })))
			}
		}
		for word in found {
			let target = word.filter { !"\"'`".contains($0) }
			guard target.hasSuffix(".md") || target.contains("/.nimpress/") || target.hasPrefix(".nimpress/") else { continue }
			let full = target.hasPrefix("/") || target.hasPrefix("~") || cwd.isEmpty ? target : cwd + "/" + target
			return full
		}
		return nil
	}

	static func docs(_ tool: String, _ fields: Json, _ path: String, _ cwd: String, _ log: String) -> (ask: Bool, reason: String)? {
		if tool == "Bash" {
			guard let command = fields["command"] as? String, let target = shelled(command, cwd) else { return nil }
			return (false, "slyed guard: this command writes \(target), a markdown or documentation file, from the shell. A .md file is written only with the Write or Edit tool and exactly the contents accepted in a Slyed review: put the full proposed contents up with review_open or `slyed review -`, wait with review_wait, and write once the change is accepted. The md-review agent does this for a batch of files.")
		}
		if path.isEmpty || ["/.claude/state/", "/.claude/projects/"].contains(where: { path.contains($0) }) || path.hasSuffix("/.claude/md_open") { return nil }
		let settings = path.range(of: "/.claude/settings").map { path.hasSuffix(".json") && path.distance(from: $0.upperBound, to: path.endIndex) >= 5 } ?? false
		if !settings, path.contains("/.claude/") || path.hasSuffix("/CLAUDE.md") || path == "CLAUDE.md" {
			var folder: ObjCBool = false
			if FileManager.default.fileExists(atPath: log, isDirectory: &folder), !folder.boolValue {
				let loaded = (try? Data(contentsOf: URL(fileURLWithPath: log), options: .mappedIfSafe)).map { $0.range(of: Data(#""name":"Skill","input":{"skill":"agent-markdown""#.utf8)) != nil } ?? false
				if !loaded { return (false, "slyed guard: \(path) is an instruction file. Load the agent-markdown skill with the Skill tool first, then write the change the way it says.") }
			}
		}
		guard path.hasSuffix(".md") || path.contains("/.nimpress/") else {
			return path.contains("/.claude/") ? (true, "slyed guard: \(path) is an instruction file. Allow this edit?") : nil
		}
		func swap(_ text: String, _ edit: Json) -> String {
			let old = edit["old_string"] as? String ?? ""
			let new = edit["new_string"] as? String ?? ""
			if old.isEmpty { return new }
			if edit["replace_all"] as? Bool == true { return text.replacingOccurrences(of: old, with: new, options: .literal) }
			guard let at = text.range(of: old, options: .literal) else { return text }
			return text.replacingCharacters(in: at, with: new)
		}
		let current = bare(Base.read(path))
		let intended: String
		switch tool {
		case "Write": intended = fields["content"] as? String ?? ""
		case "Edit": intended = swap(current, fields)
		case "MultiEdit": intended = (fields["edits"] as? [Json] ?? []).reduce(current) { swap($0, $1) }
		default: intended = ""
		}
		let want = sha(bare(intended))
		for held in Index.open()?.rows("SELECT c.proposed FROM review_changes c JOIN reviews r ON r.id = c.review_id WHERE c.path = ? AND (c.status = 'accepted' OR r.state = 'approved')", [path]) ?? [] where sha(bare(held.text(0))) == want {
			return nil
		}
		return (false, "slyed guard: \(path) is a markdown or documentation file and nothing accepted in Slyed matches what this call would write. Put the full proposed contents of every such file up for review first, with review_open or `slyed review -`, wait with review_wait, revise on what comes back, and write a file only once its change is accepted, with exactly the accepted contents. The md-review agent does this for a batch of files.")
	}

	static let usage = "usage: slyed guard [sizes|registry|pr <body-file> [--title text]] [--root path]; with no command it is the hook and reads its event on stdin, and --init says the slycbar-init plugin is the caller; .claude/guard.json declares sizes {path: bytes}, registry {file, items, shape, unique} and pr {title: {pattern, max}, body: {max, sections: [{name, max}], match, forbid, boxes}}; .claude/slyed.json gate runs before a git push and format {extension: command} after an edit"

	static func project(_ dir: String) -> (top: String, root: String)? {
		guard FileManager.default.fileExists(atPath: dir) else { return nil }
		let top = Tasks.git(["rev-parse", "--show-toplevel"], dir).out
		guard !top.isEmpty, let root = Consent.root(top) else { return nil }
		return (top, root)
	}

	static let heredocs = Compress.re(#"\$\(\s*cat\s+<<-?\s*['"]?([A-Za-z_][A-Za-z0-9_]*)['"]?[ \t]*\n([\s\S]*?)\n[ \t]*\1[ \t]*\n?[ \t]*\)"#)

	static func tokens(_ command: String) -> [[String]] {
		let text = NSMutableString(string: command)
		let found = heredocs.matches(in: command, range: NSRange(command.startIndex..., in: command))
		var bodies = [String](repeating: "", count: found.count)
		for (at, one) in found.enumerated().reversed() {
			bodies[at] = (command as NSString).substring(with: one.range(at: 2))
			text.replaceCharacters(in: one.range, with: "\u{1}\(at)\u{1}")
		}
		let chars = Array(String(text))
		var commands: [[String]] = []
		var words: [String] = []
		var word = ""
		var open = false
		var quote: Character?
		var at = 0
		while at < chars.count {
			let c = chars[at]
			at += 1
			if let q = quote {
				if c == q {
					quote = nil
				} else if q == "\"", c == "\\", at < chars.count, "\"\\$`".contains(chars[at]) {
					word.append(chars[at])
					at += 1
				} else {
					word.append(c)
				}
				continue
			}
			switch c {
			case "'", "\"":
				quote = c
				open = true
			case "\\":
				if at < chars.count {
					if chars[at] != "\n" {
						word.append(chars[at])
						open = true
					}
					at += 1
				}
			case " ", "\t", "\n", ";", "|", "&":
				if open { words.append(word) }
				word = ""
				open = false
				if !" \t".contains(c), !words.isEmpty {
					commands.append(words)
					words = []
				}
			default:
				word.append(c)
				open = true
			}
		}
		if open { words.append(word) }
		if !words.isEmpty { commands.append(words) }
		return commands.map { $0.map { word in bodies.enumerated().reduce(word) { $0.replacingOccurrences(of: "\u{1}\($1.offset)\u{1}", with: $1.element) } } }
	}

	static func kind(_ value: Any?) -> String {
		switch value {
		case is String: return "string"
		case let number as NSNumber: return CFGetTypeID(number) == CFBooleanGetTypeID() ? "boolean" : "number"
		case is [Any]: return "array"
		case is Json: return "object"
		case is NSNull: return "null"
		default: return "missing"
		}
	}

	static func shaped(_ shape: Any, _ value: Any?, _ at: String) -> [String] {
		switch shape {
		case let spec as String:
			let seen = kind(value)
			let wanted = spec.split(separator: "|").map(String.init)
			guard value != nil, wanted.contains(where: { $0 == seen || $0 == "any" || $0 == value as? String }) else { return ["\(at) is \(seen), expected \(spec)"] }
			return []
		case let fields as Json:
			guard let object = value as? Json else { return ["\(at) is \(kind(value)), expected an object"] }
			return fields.keys.sorted().flatMap { key -> [String] in
				let name = key.hasSuffix("?") ? String(key.dropLast()) : key
				guard let held = object[name] else { return key.hasSuffix("?") ? [] : ["\(at).\(name) is missing"] }
				return shaped(fields[key] as Any, held, at + "." + name)
			}
		case let items as [Any]:
			guard let array = value as? [Any] else { return ["\(at) is \(kind(value)), expected an array"] }
			guard let one = items.first else { return [] }
			return array.enumerated().flatMap { shaped(one, $1, "\(at)[\($0)]") }
		default:
			return []
		}
	}

	static func registry(_ top: String, _ rule: Json) -> [String] {
		let file = rule["file"] as? String ?? ""
		guard var node = try? JSONSerialization.jsonObject(with: Data(Base.read(top + "/" + file).utf8)) else { return ["\(file) is not json"] }
		for key in (rule["items"] as? String ?? "").split(separator: ".") {
			guard let next = (node as? Json)?[String(key)] else { return ["\(file) has no \(rule["items"] as? String ?? "")"] }
			node = next
		}
		guard let items = node as? [Any] else { return ["\(file) \(rule["items"] as? String ?? "") is \(kind(node)), expected an array"] }
		var problems = items.enumerated().flatMap { shaped(rule["shape"] as Any, $1, "\(file) items[\($0)]") }
		if let key = rule["unique"] as? String {
			var seen = Set<String>()
			for (at, item) in items.enumerated() {
				guard let value = (item as? Json)?[key] as? String, !seen.insert(value).inserted else { continue }
				problems.append("\(file) items[\(at)].\(key) \(value) is held twice")
			}
		}
		return problems
	}

	static func sizes(_ top: String, _ budgets: Json) -> [String] {
		budgets.keys.sorted().compactMap { path in
			guard let limit = (budgets[path] as? NSNumber)?.intValue else { return "\(path): the budget is not a number of bytes" }
			guard let size = (try? FileManager.default.attributesOfItem(atPath: top + "/" + path))?[.size] as? NSNumber else { return "\(path): missing, its budget is \(limit) bytes" }
			return size.intValue > limit ? "\(path): \(size.intValue) bytes, \(size.intValue - limit) over its budget of \(limit)" : nil
		}
	}

	static func shape(_ title: String?, _ body: String?, _ rules: Json) -> [String] {
		var problems: [String] = []
		if let title, let want = rules["title"] as? Json {
			if let pattern = want["pattern"] as? String {
				if let match = try? NSRegularExpression(pattern: pattern) {
					if !Compress.hit(match, title) { problems.append("the title \"\(title)\" does not match \(pattern)") }
				} else {
					problems.append("title.pattern \(pattern) is not a regular expression")
				}
			}
			if let most = want["max"] as? Int, title.count > most { problems.append("the title has \(title.count) characters, the limit is \(most)") }
		}
		guard let body, let want = rules["body"] as? Json else { return problems }
		let text = Compress.swap(Compress.re(#"<!--[\s\S]*?-->"#), body, "").replacingOccurrences(of: "\r\n", with: "\n")
		if let most = want["max"] as? Int, text.count > most { problems.append("the body has \(text.count) characters, the limit is \(most)") }
		for (key, wanted) in [("match", true), ("forbid", false)] {
			for pattern in want[key] as? [String] ?? [] {
				guard let match = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else {
					problems.append("body.\(key) \(pattern) is not a regular expression")
					continue
				}
				if Compress.hit(match, text) != wanted { problems.append(wanted ? "the body does not match \(pattern)" : "the body matches \(pattern), which this project forbids") }
			}
		}
		var found: [(name: String, text: String)] = []
		for line in text.components(separatedBy: "\n") {
			if line.hasPrefix("## ") {
				found.append((String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces), ""))
			} else if !found.isEmpty {
				found[found.count - 1].text += line + "\n"
			}
		}
		var last = -1
		for spec in want["sections"] as? [Json] ?? [] {
			let name = spec["name"] as? String ?? ""
			guard let at = found.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) else {
				problems.append("the body has no \"## \(name)\" section")
				continue
			}
			if at < last { problems.append("\"## \(name)\" is out of order") }
			last = max(last, at)
			let own = found[at].text.trimmingCharacters(in: .whitespacesAndNewlines)
			if own.isEmpty {
				problems.append("\"## \(name)\" is empty")
			} else if let most = spec["max"] as? Int, own.count > most {
				problems.append("\"## \(name)\" has \(own.count) characters, the limit is \(most)")
			}
		}
		if want["boxes"] as? Bool == true {
			let boxes = Compress.re(#"^\s*[-*]\s+\[[ xX]\]"#, [.anchorsMatchLines]).numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
			let open = Compress.re(#"^\s*[-*]\s+\[ \]"#, [.anchorsMatchLines]).numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
			if boxes == 0 { problems.append("the body has no checklist box") }
			if open > 0 { problems.append("\(open) checklist boxes are not ticked") }
		}
		return problems
	}

	static func pulled(_ command: String, _ cwd: String) -> String? {
		guard let found = project(cwd), let rules = Base.json(found.root + "/.claude/guard.json")["pr"] as? Json else { return nil }
		for words in tokens(command) where words.count > 2 && words[0] == "gh" && words[1] == "pr" && ["create", "edit"].contains(words[2]) {
			var title: String?
			var body: String?
			var at = 3
			while at < words.count {
				let pair = words[at].hasPrefix("--") ? words[at].split(separator: "=", maxSplits: 1).map(String.init) : []
				let name = pair.first ?? words[at]
				let value = pair.count == 2 ? pair[1] : at + 1 < words.count ? words[at + 1] : ""
				let step = pair.count == 2 ? 1 : 2
				switch name {
				case "--title", "-t":
					title = value
					at += step
				case "--body", "-b":
					body = value
					at += step
				case "--body-file", "-F":
					body = value == "-" ? nil : Base.read(value.hasPrefix("/") ? value : cwd + "/" + value)
					at += step
				default:
					at += 1
				}
			}
			var problems = shape(title, body, rules)
			if words[2] == "create" {
				if rules["title"] != nil, title == nil { problems.append("the title is not given with --title") }
				if rules["body"] != nil, body == nil { problems.append("the body is not given with --body or --body-file, a body from stdin or --fill cannot be checked") }
			}
			if !problems.isEmpty { return "slyed guard: this pull request breaks the shape the project declares in .claude/guard.json: " + problems.joined(separator: "; ") + "." }
		}
		return nil
	}

	static func pushed(_ command: String, _ cwd: String) -> String? {
		for words in tokens(command) where words.first == "git" && words.contains("push") && !words.contains("--dry-run") && !words.contains("--delete") {
			let dir = words.firstIndex(of: "-C").flatMap { $0 + 1 < words.count ? words[$0 + 1] : nil }.map { $0.hasPrefix("/") ? $0 : cwd + "/" + $0 } ?? cwd
			guard let found = project(dir), let gate = Tasks.facts(of: found.root)["gate"] as? String, !gate.isEmpty else { continue }
			let state = Compress.fnv(Tasks.git(["rev-parse", "HEAD"], found.top).out + Tasks.git(["status", "--porcelain"], found.top).out)
			let mark = Tasks.git(["rev-parse", "--absolute-git-dir"], found.top).out + "/slycbar-gate"
			if Base.read(mark) == state { continue }
			let ran = Base.run("/bin/sh", ["-c", gate + " 2>&1"], dir: found.top)
			if ran.code == 0 {
				Base.write(mark, state)
				continue
			}
			return "slyed guard: the gate of this project, `\(gate)`, exited \(ran.code), so nothing is pushed. Fix what it names and push again. Its last lines:\n" + ran.out.split(separator: "\n").suffix(30).joined(separator: "\n")
		}
		return nil
	}

	static func format(_ path: String) -> String? {
		guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path), let found = project((path as NSString).deletingLastPathComponent),
			let command = (Tasks.facts(of: found.root)["format"] as? Json)?[(path as NSString).pathExtension] as? String, !command.isEmpty else { return nil }
		let ran = Base.run("/bin/sh", ["-c", command + " \"$0\" 2>&1", path], dir: found.top)
		return ran.code == 0 ? nil : "slyed guard: `\(command)` exited \(ran.code) on \(path):\n" + ran.out.split(separator: "\n").suffix(20).joined(separator: "\n")
	}

	static func run(_ args: [String]) -> Int32 {
		let (named, rest) = Memory.options(args)
		let dir = named["root"] ?? FileManager.default.currentDirectoryPath
		let verb = rest.first ?? ""
		if verb.isEmpty { return hook(initiator: named["init"] != nil, part: named["part"] ?? "") }
		guard ["sizes", "registry", "pr"].contains(verb) else { return Base.fail(usage, 2) }
		guard let found = project(dir) else { return Base.fail("guard: \(dir) is not inside a git repository", 2) }
		let rules = Base.json(found.root + "/.claude/guard.json")
		var problems: [String] = []
		switch verb {
		case "sizes":
			guard let budgets = rules["sizes"] as? Json, !budgets.isEmpty else { return Base.fail("guard: .claude/guard.json declares no sizes", 2) }
			problems = sizes(found.top, budgets)
		case "registry":
			guard let rule = rules["registry"] as? Json else { return Base.fail("guard: .claude/guard.json declares no registry", 2) }
			problems = registry(found.top, rule)
		default:
			guard let file = rest.dropFirst().first, let declared = rules["pr"] as? Json else { return Base.fail(rules["pr"] == nil ? "guard: .claude/guard.json declares no pr" : usage, 2) }
			problems = shape(named["title"], Base.read(file.hasPrefix("/") ? file : dir + "/" + file), declared)
		}
		guard problems.isEmpty else { return Base.fail(problems.map { "guard \(verb): " + $0 }.joined(separator: "\n")) }
		Base.say("guard \(verb): within what .claude/guard.json declares")
		return 0
	}

	static var loads: String { Base.cache + "/loaded" }

	static func initiate(_ event: String, _ tool: String, _ input: Json, _ here: String, _ mark: String) -> Int32 {
		let fm = FileManager.default
		let root = Consent.root(here) ?? here
		let held = Consent.state(here)
		guard held != "off" else { return 0 }
		let opens = event == "SessionStart" || event == "UserPromptSubmit"
		if !mark.isEmpty, Tools.parts.contains(where: { Tools.enabled(Tools.part($0), root) }) {
			for _ in 0..<10 where !fm.fileExists(atPath: mark) {
				Thread.sleep(forTimeInterval: 0.1)
			}
		}
		let loaded = !mark.isEmpty && fm.fileExists(atPath: mark)
		if held == "on", loaded { return 0 }
		// Said once: the marker is the session's, or the folder's when the event carries no session id, and always lives under the cache.
		let once = mark.isEmpty ? loads + "/folder-" + Compress.fnv(root) : mark
		func say(_ kind: String, _ text: String) {
			try? fm.createDirectory(atPath: loads, withIntermediateDirectories: true)
			Base.write(once + kind, "")
			Base.say(text)
		}
		if held.isEmpty, opens {
			if !loaded, !fm.fileExists(atPath: once + ".asked"), let ask = Memory.context(event, Consent.question(here)) { say(".asked", ask) }
			return 0
		}
		if held == "on", opens, !fm.fileExists(atPath: once + ".told"), let said = Memory.context(event, Consent.reload(here)) {
			say(".told", said)
		}
		return 0
	}

	static func hook(initiator: Bool = false, part: String = "") -> Int32 {
		let started = Base.now
		let input = Base.parse(String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)) ?? [:]
		let named = input["hook_event_name"] as? String ?? ""
		let gemini = named == "BeforeTool" || named == "AfterTool"
		let event = named == "BeforeTool" ? "PreToolUse" : named == "AfterTool" ? "PostToolUse" : named
		func deny(_ reason: String) -> String {
			Base.text((gemini ? ["decision": "deny", "reason": reason] : ["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason]]) as Json)
		}
		func ask(_ reason: String) -> String {
			Base.text(["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "ask", "permissionDecisionReason": reason]] as Json)
		}
		func left() -> Double { patience - (Base.now - started) }
		let tool = input["tool_name"] as? String ?? ""
		let sid = input["session_id"] as? String ?? ""
		let cwd = input["cwd"] as? String ?? ""
		let here = cwd.isEmpty ? FileManager.default.currentDirectoryPath : cwd
		let mark = sid.isEmpty ? "" : loads + "/" + sid
		guard !Side.silent(.slyed, sid) else { return 0 }
		if initiator { return initiate(event, tool, input, here, mark) }
		if !mark.isEmpty, ["SessionStart", "UserPromptSubmit", "Stop"].contains(event), !FileManager.default.fileExists(atPath: mark) {
			try? FileManager.default.createDirectory(atPath: loads, withIntermediateDirectories: true)
			Base.write(mark, "")
		}
		let mine = { (name: String) in part.isEmpty || part == name }
		let tasksOn = mine("tasks") && Consent.allows(here, "tasks"), memoryOn = mine("memory"), graphsOn = mine("graphs")
		// The clear guard, the repeated call guard and the poll note steer a session: they belong to the tasks part and to the call without a part.
		let steers = mine("tasks")
		let held = Consent.state(here)
		if held != "on" {
			if part.isEmpty, held.isEmpty, event == "SessionStart" || event == "UserPromptSubmit", let ask = Memory.context(event, Consent.question(here)) {
				Base.say(ask)
			}
			return 0
		}
		let fields = input["tool_input"] as? Json ?? [:]
		let path = fields["file_path"] as? String ?? fields["notebook_path"] as? String ?? ""
		let wrote = !path.isEmpty && tool != "Read"
		if event == "SubagentStop" {
			guard tasksOn, input["stop_hook_active"] as? Bool != true, working(input) else { return 0 }
			let said = input["last_assistant_message"] as? String ?? last(input["agent_transcript_path"] as? String ?? "")
			if !said.isEmpty, let reason = handback(said) {
				Base.say(Base.text(["decision": "block", "reason": reason] as Json))
			}
			return 0
		}
		let extras = Consent.allows(here, "guard")
		let asking = event == "PreToolUse" && tool == "AskUserQuestion"
		if !gemini, event == "SessionStart" || event == "UserPromptSubmit" || event == "Stop" || asking {
			guard !asking || memoryOn else { return 0 }
			let remembers = Consent.allows(here, "memory")
			if tasksOn, !remembers, event == "UserPromptSubmit" {
				Tasks.told(input["prompt"] as? String ?? "", sid)
			}
			let ended = tasksOn && event == "Stop" && input["stop_hook_active"] as? Bool != true ? (input["transcript_path"] as? String).flatMap { Memory.turn($0) } : nil
			if !remembers, let ended {
				Tasks.heard(ended.reply, sid, ended.uuid)
			}
			var recalled = remembers && memoryOn ? deadline(patience, nil as String?) { Memory.hook(event, input, hard: tasked(input, here)) } : nil
			if tasksOn, event == "SessionStart", Consent.root(here) != nil, let pointer = Tasks.flowing(sid) {
				let held = ((recalled.flatMap { Base.parse($0) })?["hookSpecificOutput"] as? Json)?["additionalContext"] as? String
				recalled = Memory.context(event, [held, pointer].compactMap { $0 }.joined(separator: "\n"))
			}
			if let ended, tasked(input, here), let loose = unheld(ended.reply) {
				Base.say(Base.text(["decision": "block", "reason": loose] as Json))
				return 0
			}
			if steers, let said = Context.hook(event, tool, input, recalled, tasks: Consent.allows(here, "tasks")) {
				recalled = said
			}
			if let said = recalled {
				Base.say(said)
			}
			guard event == "SessionStart" else { return 0 }
		}
		if event == "PostToolUseFailure" {
			if steers, let hint = repeated(sid, input["agent_id"] as? String ?? "", tool, fields, true).warn {
				Base.say(Base.text(["hookSpecificOutput": ["hookEventName": "PostToolUseFailure", "additionalContext": hint]] as Json))
			}
			if tasksOn {
				Tasks.gated(tool, fields, input["error"] as? String ?? "", sid)
			}
			return 0
		}
		if event == "PreToolUse", tool == "ExitPlanMode", tasksOn, tasked(input, here), let store = Index.open(), let reason = Review.gate(store, sid) {
			Base.say(deny(reason))
			return 0
		}
		if event == "PreToolUse" {
			var notes: [String] = []
			if steers {
				if !unrepeated.contains(tool) {
					let again = repeated(sid, input["agent_id"] as? String ?? "", tool, fields, false)
					if let reason = again.deny {
						Base.say(deny(reason))
						return 0
					}
					if let warn = again.warn { notes.append(warn) }
				}
				if tool == "Bash", let note = polls(fields) { notes.append(note) }
			}
			if tasksOn, tool == "Bash" || writes.contains(tool), let found = docs(tool, fields, path, cwd, input["transcript_path"] as? String ?? ""), reviewing(here) {
				Base.say(found.ask ? ask(found.reason) : deny(found.reason))
				return 0
			}
			if tasksOn, tool == "Bash", extras, let command = fields["command"] as? String, let reason = pulled(command, here) ?? pushed(command, here) {
				Base.say(deny(reason))
				return 0
			}
			if tasksOn, writes.contains(tool), !path.isEmpty, let reason = deadline(left(), nil as String?, { fence(path) }) {
				Base.say(deny(reason))
				return 0
			}
			if tasksOn, extras, tool == "Agent" || tool == "Task", let said = budget(input) { notes.append(said) }
			if graphsOn, tool == "Grep", Consent.allows(here, "index"), !Consent.ruled(here, "path", Consent.root(here).map { (fields["path"] as? String ?? "").replacingOccurrences(of: $0 + "/", with: "") } ?? "", "index"), let said = deadline(left(), nil as String?, { orient(fields, cwd) }) {
				if Base.env["SLYCBAR_STRICT"] == "1" {
					Base.say(deny(said))
					return 0
				}
				notes.append(said)
			}
			if tasksOn, tool == "SubagentHandback", working(input), let reason = handback(fields["message"] as? String ?? "") {
				Base.say(deny(reason))
				return 0
			}
			var special: Json = ["hookEventName": named]
			if !notes.isEmpty { special["additionalContext"] = notes.joined(separator: "\n\n") }
			if special.count > 1 { Base.say(Base.text(["hookSpecificOutput": special] as Json)) }
			if tasksOn, wrote {
				Review.snap(sid, path, nil)
				return 0
			}
		}
		if event == "PostToolUse", tool == "Agent" || tool == "Task" {
			if steers, let said = Context.hook(event, tool, input, nil, tasks: Consent.allows(here, "tasks")) {
				Base.say(said)
			}
			return 0
		}
		guard tasksOn else { return 0 }
		if event == "PostToolUse", tool == "Read" || tool == "WebFetch" {
			if extras, let cut = Compress.offload(tool, input["tool_response"]) {
				Base.say(Base.text(["hookSpecificOutput": ["hookEventName": "PostToolUse", "updatedToolOutput": cut]] as Json))
			}
			return 0
		}
		if extras, event == "PostToolUse", tool == "Bash", let cut = Compress.cut(fields, input["tool_response"]) {
			Base.say(Base.text(["hookSpecificOutput": ["hookEventName": "PostToolUse", "updatedToolOutput": cut]] as Json))
		}
		if event == "PostToolUse", wrote {
			if extras, let failed = format(path) {
				Base.say(Base.text(["hookSpecificOutput": ["hookEventName": "PostToolUse", "additionalContext": failed]] as Json))
			}
			Review.snap(sid, path, Review.why(input["transcript_path"] as? String ?? "", input["tool_use_id"] as? String ?? "", path))
			return 0
		}
		return 0
	}
}

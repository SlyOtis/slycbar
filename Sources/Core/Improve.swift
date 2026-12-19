import Foundation
import Kit
import Store

enum Improve {
	static let usage = "usage: slyed improve [--since <days>] [--plan]|history [<run>]"
	static let filters: Set<String> = ["head", "tail", "wc", "sort", "uniq", "cut", "tr", "grep", "rg", "sed", "awk", "jq", "column", "tee", "xargs", "cat", "less", "fold", "nl", "rev", "paste", "fmt"]
	static let noise: Set<String> = ["cd", "echo", "printf", "true", "false", "set", "export", "sleep", "exit", "return", "local", "read", "wait", "for", "while", "until", "if", "do", "done", "then", "fi", "else", "elif", "case", "esac", "{", "}", "(", ")", "[", "[[", "test", ":", "break", "continue", "shift", "trap", "source", "."]
	static let wrappers: Set<String> = ["env", "sudo", "time", "timeout", "gtimeout", "command", "exec", "nohup", "bash", "sh", "zsh", "do", "then", "else", "{", "(", "!"]
	static let builders: Set<String> = ["go", "pnpm", "swift", "docker", "vue-tsc", "npx", "cargo", "make", "air", "vite", "tsc", "eslint", "gofmt", "golangci-lint", "tygo"]
	static let browsing: Set<String> = ["grep", "rg", "sed", "cat", "ls", "find", "fd", "wc", "head", "tail", "awk", "jq", "stat", "file", "du", "tree", "pwd", "which", "nl", "diff", "git status", "git diff", "git log", "git show", "git branch", "git rev-parse", "git ls-files", "git blame"]
	static let readers: Set<String> = ["Read", "Grep", "Glob"]
	static let searching: Set<String> = ["grep", "rg", "find", "fd", "ls"]

	static func browse(_ shape: String) -> Bool {
		shape == "(shell)" || shape.components(separatedBy: " && ").allSatisfy { part in
			let words = part.split(separator: " ").map(String.init)
			return browsing.contains(words.prefix(2).joined(separator: " ")) || browsing.contains(words.first ?? "") && words.first != "git"
		}
	}
	static let editors: Set<String> = ["Edit", "Write", "MultiEdit", "NotebookEdit"]
	static let stop: Set<String> = ["this", "that", "with", "from", "have", "what", "when", "then", "there", "they", "will", "would", "should", "into", "only", "also", "just", "need", "make", "like", "them", "their", "does", "dont", "than", "which", "were", "been", "more", "some", "here", "your", "about", "each", "other", "these", "those", "where", "after", "before", "want", "sure", "okay", "please", "still", "could", "being", "over", "every", "because", "same"]
	static let day = 86400.0

	struct Call {
		var file = ""
		var line = 0
		var id = ""
		var tool = ""
		var shape = ""
		var command = ""
		var at = 0.0
		var seconds = 0.0
		var tokens = 0.0
		var refused = ""
		var failed = false
		var empty = false
		var error = ""
	}

	struct Said {
		var file = ""
		var line = 0
		var session = ""
		var text = ""
		var answer = ""
		var at = 0.0
	}

	struct Parsed {
		var calls: [Call] = []
		var prompts: [Said] = []
		var questions: [Said] = []
		var tokens = 0.0
	}

	struct Proposal {
		var kind = ""
		var name = ""
		var path = ""
		var code = ""
	}

	struct Finding {
		var kind = ""
		var key = ""
		var title = ""
		var count = 0
		var sessions = 0
		var seconds = 0.0
		var tokens = 0.0
		var examples: [String] = []
		var extra = ""
		var proposal = Proposal()
		var status = "new"

		var weight: Double { Double(count) * 60 + seconds + tokens / 2000 }
	}

	struct Analysis {
		var root = ""
		var since = 7.0
		var transcripts = 0
		var bytes = 0
		var calls = 0
		var findings: [Finding] = []
		var title = ""
	}

	static func run(_ args: [String]) -> Int32 {
		let root = Index.root(FileManager.default.currentDirectoryPath)
		if args.first == "history" { return history(root, Array(args.dropFirst())) }
		guard Consent.allows(root, "improve") else { return Base.fail("improve: the improve pass is off for \(root); slyed project on improve turns it on", 3) }
		var since = 7.0
		var plan = false
		var at = 0
		while at < args.count {
			switch args[at] {
			case "--since":
				guard at + 1 < args.count, let days = Double(args[at + 1]), days > 0 else { return Base.fail(usage, 2) }
				since = days
				at += 1
			case "--plan": plan = true
			default: return Base.fail(usage, 2)
			}
			at += 1
		}
		let started = Date()
		let dirs = projects(root)
		guard !dirs.isEmpty else { return Base.fail("improve: no transcripts for \(root) under \(Base.claude)/projects", 1) }
		var found = analyse(root, dirs, since: since)
		for repo in Scout.worth(root, found.findings.map { $0.title + " " + $0.examples.joined(separator: " ") }) {
			found.findings.append(Finding(kind: "repo", key: "repo " + repo.full, title: "Look at " + repo.full + ": " + repo.why, count: 1, extra: repo.url + ", read on your word with slyed scout analyse"))
		}
		guard let store = Index.open(), let project = Index.project(store, root, create: true) else { return Base.fail("improve: no store at \(Index.database)") }
		let previous = runs(root).last
		compare(&found, previous)
		let seconds = Date().timeIntervalSince(started)
		var text = render(found, seconds: seconds)
		var review: Int?
		if plan {
			let (opened, failed) = Review.open(store, proposals(found), nil)
			if let failed {
				text += "\nplan: \(failed)\n"
			} else {
				review = opened?["plan"] as? Int
				text += "\nplan: \(review.map(String.init) ?? "")\n"
			}
		}
		guard let id = record(store, project, found, seconds: seconds, text: text, review: review) else { return Base.fail("improve: the run was not stored, \(store.error)") }
		Base.say(text)
		Base.say("run: \(id)")
		return 0
	}

	static func record(_ store: Store, _ project: Int, _ found: Analysis, seconds: Double, text: String, review: Int?) -> Int? {
		var id = 0
		guard store.transaction({
			id = store.rows("INSERT INTO improve_runs (project_id, since, seconds, transcripts, calls, dropped, review_id, report, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id", [project, found.since, seconds, found.transcripts, found.calls, found.findings.first { $0.kind == "dropped" }?.count ?? 0, review, text, Tasks.stamp()]).first?.int(0) ?? 0
			store.many("INSERT INTO improve_findings (run_id, kind, key, title, count, sessions, seconds, tokens, examples, extra, status, proposal_kind, proposal_name, proposal_path, proposal_code) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", found.findings.filter { $0.kind != "dropped" }.map { [id, $0.kind, $0.key, $0.title, $0.count, $0.sessions, $0.seconds, $0.tokens, Base.text($0.examples), $0.extra, $0.status, $0.proposal.kind, $0.proposal.name, $0.proposal.path, $0.proposal.code] })
		}) else { return nil }
		return id
	}

	static func feed(_ root: String) -> String {
		"improve." + dashed(root)
	}

	static func dashed(_ path: String) -> String {
		String(path.map { $0.isLetter || $0.isNumber ? $0 : "-" })
	}

	static func projects(_ root: String) -> [String] {
		let base = Base.claude + "/projects"
		let name = dashed(root)
		let all = (try? FileManager.default.contentsOfDirectory(atPath: base)) ?? []
		return all.filter { $0 == name || $0.hasPrefix(name + "-") }.sorted().map { base + "/" + $0 }
	}

	static func due(_ root: String) -> Bool {
		guard Consent.allows(root, "improve"), Tasks.facts(of: root)["improve"] as? Bool == true else { return false }
		let last = max(runs(root).last?["at"] as? Double ?? 0, State.feed(feed(root) + ".started").at)
		return Base.now - last >= day
	}

	@discardableResult
	static func start(_ root: String, _ args: [String], _ name: String) -> Bool {
		State.put(name + ".started", "")
		State.put(name + ".log", "")
		let task = Process()
		let tool = Store.live(Index.database) || FileManager.default.isExecutableFile(atPath: Base.bin) ? Base.bin : (Bundle.main.executablePath ?? CommandLine.arguments[0])
		task.executableURL = URL(fileURLWithPath: tool)
		task.arguments = args
		task.currentDirectoryURL = URL(fileURLWithPath: root)
		task.environment = Base.tools().merging(["SLYCBAR_LOG": name + ".log"]) { $1 }
		task.standardOutput = FileHandle.nullDevice
		task.standardError = FileHandle.nullDevice
		task.standardInput = FileHandle.nullDevice
		return (try? task.run()) != nil
	}

	static func runs(_ root: String) -> [Json] {
		guard let store = Index.open(), let project = Index.project(store, root) else { return [] }
		let dates = ISO8601DateFormatter()
		return store.rows("SELECT id, at, since, seconds, dropped, review_id FROM improve_runs WHERE project_id = ? AND since > 0 ORDER BY id", [project]).map { run in
			let findings = store.rows("SELECT kind, key, count, status FROM improve_findings WHERE run_id = ? ORDER BY id", [run.int(0)]).map { ["kind": $0.text(0), "key": $0.text(1), "count": $0.int(2), "status": $0.text(3)] as Json }
			return ["id": run.int(0), "at": dates.date(from: run.text(1))?.timeIntervalSince1970 ?? 0, "since": run.real(2), "seconds": run.real(3), "dropped": run.int(4), "review": run.int(5), "findings": findings]
		}
	}

	static func accepted(_ review: Int) -> Set<String> {
		guard review > 0, let store = Index.open() else { return [] }
		let changes = Review.read(store, review)["changes"] as? [Json] ?? []
		var out = Set<String>()
		for change in changes {
			let comments = change["comments"] as? [Json] ?? []
			let taken = change["status"] as? String == "accepted" || (!comments.isEmpty && comments.contains { $0["status"] as? String == "accepted" })
			if taken { out.formUnion(change["keys"] as? [String] ?? []) }
		}
		return out
	}

	static func history(_ root: String, _ args: [String]) -> Int32 {
		let all = runs(root)
		guard !all.isEmpty else { return Base.fail("improve: no runs for \(root)", 1) }
		if !args.isEmpty {
			guard args.count == 1, let id = Int(args[0]), all.contains(where: { $0["id"] as? Int == id }), let report = Index.open()?.rows("SELECT report FROM improve_runs WHERE id = ?", [id]).first?.text(0) else { return Base.fail("improve: no run \(args.joined(separator: " ")) for \(root)", 1) }
			Base.say(report)
			return 0
		}
		let form = DateFormatter()
		form.dateFormat = "yyyy-MM-dd HH:mm"
		for run in all {
			let findings = run["findings"] as? [Json] ?? []
			let taken = accepted(run["review"] as? Int ?? 0)
			let still = findings.filter { $0["status"] as? String != "new" }.count
			let line = [form.string(from: Date(timeIntervalSince1970: run["at"] as? Double ?? 0)), "\(Int(run["since"] as? Double ?? 0))d", "\(findings.count) findings", "\(still) still repeating", "\(run["dropped"] as? Int ?? 0) dropped", "\(taken.count) accepted", String(format: "%.1fs", run["seconds"] as? Double ?? 0), "run \(run["id"] as? Int ?? 0)"]
			Base.say(line.joined(separator: "\t"))
		}
		return 0
	}

	static func compare(_ analysis: inout Analysis, _ previous: Json?) {
		guard let previous else { return }
		let before = Dictionary((previous["findings"] as? [Json] ?? []).compactMap { entry -> (String, Int)? in
			guard let key = entry["key"] as? String else { return nil }
			return (key, entry["count"] as? Int ?? 0)
		}, uniquingKeysWith: { a, _ in a })
		let taken = accepted(previous["review"] as? Int ?? 0)
		for at in analysis.findings.indices {
			let key = analysis.findings[at].key
			guard let count = before[key] else { continue }
			analysis.findings[at].status = (taken.contains(key) ? "accepted and still repeating" : "still repeating") + ", was \(count)"
		}
		let now = Set(analysis.findings.map(\.key))
		let dropped = before.keys.filter { !now.contains($0) }
		if !dropped.isEmpty {
			analysis.findings.append(Finding(kind: "dropped", key: "dropped", title: "\(dropped.count) findings of the previous run no longer repeat, \(dropped.filter { taken.contains($0) }.count) of them by an accepted proposal", count: dropped.count))
		}
	}

	static func lines(_ path: String, _ body: (Int, Data) -> Void) {
		guard let handle = FileHandle(forReadingAtPath: path) else { return }
		defer { try? handle.close() }
		var buffer = Data()
		var n = 0
		while true {
			let chunk = handle.readData(ofLength: 1 << 22)
			if chunk.isEmpty { break }
			buffer.append(chunk)
			var start = 0
			let count = buffer.count
			buffer.withUnsafeBytes { raw in
				guard let base = raw.baseAddress else { return }
				while start < count, let hit = memchr(base + start, 10, count - start) {
					let end = base.distance(to: UnsafeRawPointer(hit))
					n += 1
					body(n, Data(bytes: base + start, count: end - start))
					start = end + 1
				}
			}
			buffer = start >= count ? Data() : buffer.subdata(in: start..<count)
		}
		if !buffer.isEmpty {
			body(n + 1, buffer)
		}
	}

	static let meta = Data("{\"type\":\"".utf8)
	static let kept = [Data("{\"type\":\"user\"".utf8), Data("{\"type\":\"assistant\"".utf8)]

	static func text(_ value: Any?) -> String {
		if let text = value as? String { return text }
		if let list = value as? [Json] { return list.compactMap { $0["text"] as? String }.joined(separator: "\n") }
		return ""
	}

	static func parse(_ path: String, label: String, cutoff: Double, main: Bool) -> Parsed {
		var out = Parsed()
		let dates = ISO8601DateFormatter()
		dates.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		let plain = ISO8601DateFormatter()
		var usage: [String: Double] = [:]
		var owners: [String: [Int]] = [:]
		var byId: [String: Int] = [:]
		var waiting: [Int] = []
		let session = Improve.session(label)
		func take(_ n: Int, _ data: Data) {
			guard let row = (try? JSONSerialization.jsonObject(with: data)) as? Json, let type = row["type"] as? String, type == "user" || type == "assistant" else { return }
			let stamp = row["timestamp"] as? String ?? ""
			let at = dates.date(from: stamp)?.timeIntervalSince1970 ?? plain.date(from: stamp)?.timeIntervalSince1970 ?? 0
			guard at >= cutoff else { return }
			let message = row["message"] as? Json ?? [:]
			if type == "assistant" {
				let mid = message["id"] as? String ?? "\(n)"
				if usage[mid] == nil, let used = message["usage"] as? Json {
					let spent = ["input_tokens", "cache_creation_input_tokens", "output_tokens"].reduce(0.0) { $0 + (used[$1] as? Double ?? 0) }
					usage[mid] = spent
					out.tokens += spent
				}
				for item in message["content"] as? [Json] ?? [] {
					switch item["type"] as? String {
					case "tool_use":
						let name = item["name"] as? String ?? ""
						let input = item["input"] as? Json ?? [:]
						var call = Call(file: label, line: n, id: item["id"] as? String ?? "", tool: name, at: at)
						switch name {
						case "Bash":
							call.command = input["command"] as? String ?? ""
							call.shape = shape(call.command)
						case "Read", "Edit", "Write", "MultiEdit", "NotebookEdit":
							call.shape = name + " " + (input["file_path"] as? String ?? input["notebook_path"] as? String ?? "")
						case "Grep":
							call.shape = "Grep " + String((input["pattern"] as? String ?? "").prefix(40)) + " in " + (input["path"] as? String ?? ".")
						case "Glob":
							call.shape = "Glob " + (input["pattern"] as? String ?? "")
						case "AskUserQuestion":
							call.shape = name
							for question in input["questions"] as? [Json] ?? [] {
								out.questions.append(Said(file: label, line: n, session: session, text: question["question"] as? String ?? "", at: at))
								waiting.append(out.questions.count - 1)
							}
						default:
							call.shape = name
						}
						out.calls.append(call)
						byId[call.id] = out.calls.count - 1
						owners[mid, default: []].append(out.calls.count - 1)
					case "text":
						for line in (item["text"] as? String ?? "").split(separator: "\n") {
							if let asked = question(String(line)) {
								out.questions.append(Said(file: label, line: n, session: session, text: asked, at: at))
								waiting.append(out.questions.count - 1)
							}
						}
					default: break
					}
				}
				return
			}
			if let said = message["content"] as? String {
				let trimmed = said.trimmingCharacters(in: .whitespacesAndNewlines)
				guard main, row["isMeta"] as? Bool != true, row["isCompactSummary"] as? Bool != true, !trimmed.hasPrefix("<"), !trimmed.hasPrefix("This session is being continued"), !trimmed.hasPrefix("[Request interrupted"), trimmed.count >= 25 else { return }
				let words = String(trimmed.prefix(600))
				for at in waiting { out.questions[at].answer = words }
				waiting = []
				out.prompts.append(Said(file: label, line: n, session: session, text: words, at: at))
				return
			}
			for item in message["content"] as? [Json] ?? [] where item["type"] as? String == "tool_result" {
				guard let id = item["tool_use_id"] as? String, let index = byId[id] else { continue }
				out.calls[index].seconds = max(0, at - out.calls[index].at)
				let call = out.calls[index]
				if item["is_error"] as? Bool == true {
					let body = text(item["content"])
					out.calls[index].refused = refusal(body)
					out.calls[index].failed = true
					out.calls[index].error = String(body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
				} else if readers.contains(call.tool) || call.tool == "Bash" && searching.contains(String(call.shape.split(separator: " ").first ?? "")) {
					let body = text(item["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
					if body.isEmpty || body.hasPrefix("No files found") || body.hasPrefix("No matches found") || body == "(Bash completed with no output)" {
						out.calls[index].empty = true
						out.calls[index].error = body.isEmpty ? "no output" : body
					}
				}
			}
		}
		lines(path) { n, data in
			if data.starts(with: meta), !kept.contains(where: { data.starts(with: $0) }) { return }
			autoreleasepool {
				take(n, data)
			}
		}
		for (mid, owned) in owners where !owned.isEmpty {
			let share = (usage[mid] ?? 0) / Double(owned.count)
			for at in owned { out.calls[at].tokens = share }
		}
		return out
	}

	static let questionPattern = try! NSRegularExpression(pattern: "^\\s*\\**Q(\\d+)\\**[,:.]?\\s*(?:on [^:]{1,40}:)?\\s*(.{10,})$")

	static func question(_ line: String) -> String? {
		let range = NSRange(line.startIndex..., in: line)
		guard let hit = questionPattern.firstMatch(in: line, range: range), let body = Range(hit.range(at: 2), in: line) else { return nil }
		return String(line[body])
	}

	static let classifier = try! NSRegularExpression(pattern: "auto mode classifier\\. Reason: \\[([^\\]]+)\\]")
	static let hookName = try! NSRegularExpression(pattern: "hook error: (?:\\[[^\\]]*/([\\w.-]+)\\]: )?(?:DENIED by )?([\\w.-]+):?\\s*(.*)")

	static func refusal(_ raw: String) -> String {
		let text = String(raw.prefix(600))
		let range = NSRange(text.startIndex..., in: text)
		if let hit = classifier.firstMatch(in: text, range: range), let reason = Range(hit.range(at: 1), in: text) {
			return "classifier: " + text[reason]
		}
		if text.contains("hook error"), let hit = hookName.firstMatch(in: text, range: range) {
			let file = Range(hit.range(at: 1), in: text).map { String(text[$0]) } ?? ""
			let name = Range(hit.range(at: 2), in: text).map { String(text[$0]) } ?? "hook"
			let why = Range(hit.range(at: 3), in: text).map { String(text[$0]) } ?? ""
			return "hook " + (file.isEmpty ? name : file) + ": " + String(abstract(why).prefix(90))
		}
		if text.hasPrefix("Permission to use ") {
			let tool = text.dropFirst(18).split(separator: " ").first.map(String.init) ?? ""
			guard let with = text.range(of: " with command ") else { return "permission: " + tool }
			let rest = String(text[with.upperBound...].prefix { $0 != "\n" })
			let cut = rest.range(of: " has been denied")?.lowerBound ?? rest.endIndex
			return "permission: " + tool + " " + shape(String(rest[..<cut])).components(separatedBy: " && ").prefix(2).joined(separator: " && ")
		}
		if text.contains("doesn't want to proceed") || text.contains("doesn't want to take this action") {
			return "user rejected"
		}
		return ""
	}

	static let abstractions: [(NSRegularExpression, String)] = [
		(try! NSRegularExpression(pattern: "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"), "<id>"),
		(try! NSRegularExpression(pattern: "(?:~|\\$HOME)?/[^\\s'\"`,;:)]+"), "<path>"),
		(try! NSRegularExpression(pattern: "\\b[0-9a-f]{7,40}\\b"), "<id>"),
		(try! NSRegularExpression(pattern: "\\d+"), "<n>"),
		(try! NSRegularExpression(pattern: "\\s+"), " "),
	]

	static func abstract(_ text: String) -> String {
		var out = text
		for (pattern, with) in abstractions {
			out = pattern.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: with)
		}
		return out.trimmingCharacters(in: .whitespaces)
	}

	static func split(_ command: String) -> [(text: String, piped: Bool)] {
		var out: [(String, Bool)] = []
		var current = ""
		var quote: Character? = nil
		var piped = false
		var chars = Array(command)
		chars.append("\n")
		var at = 0
		while at < chars.count {
			let c = chars[at]
			if let open = quote {
				current.append(c)
				if c == open { quote = nil }
				at += 1
				continue
			}
			if c == "'" || c == "\"" {
				quote = c
				current.append(c)
				at += 1
				continue
			}
			let next: Character? = at + 1 < chars.count ? chars[at + 1] : nil
			if c == ";" || c == "\n" || c == "&" || c == "|" {
				let double = (c == "&" || c == "|") && next == c
				if c == "&" && !double {
					current.append(c)
					at += 1
					continue
				}
				out.append((current, piped))
				current = ""
				piped = c == "|" && !double
				at += double ? 2 : 1
				continue
			}
			current.append(c)
			at += 1
		}
		return out.filter { !$0.0.trimmingCharacters(in: .whitespaces).isEmpty }
	}

	static func words(_ text: String) -> [String] {
		var out: [String] = []
		var current = ""
		var quote: Character? = nil
		for c in text {
			if let open = quote {
				current.append(c)
				if c == open { quote = nil }
			} else if c == "'" || c == "\"" {
				quote = c
				current.append(c)
			} else if c == " " || c == "\t" {
				if !current.isEmpty { out.append(current) }
				current = ""
			} else {
				current.append(c)
			}
		}
		if !current.isEmpty { out.append(current) }
		return out
	}

	static func plainWord(_ word: String) -> Bool {
		guard let first = word.first, first.isLowercase, first.isLetter, word.count <= 24 else { return false }
		return word.allSatisfy { $0.isLowercase || $0.isNumber || "-_:.".contains($0) } && !word.contains("..")
	}

	static func segment(_ text: String) -> String {
		var list = words(text)
		while let first = list.first, first.contains("=") && !first.hasPrefix("-") || wrappers.contains(first) {
			list.removeFirst()
			while let next = list.first, next.hasPrefix("-") || Double(next.trimmingCharacters(in: CharacterSet(charactersIn: "smh"))) != nil { list.removeFirst() }
		}
		guard let head = list.first else { return "" }
		let program = (head.trimmingCharacters(in: CharacterSet(charactersIn: "'\"")) as NSString).lastPathComponent
		guard !noise.contains(program), !program.isEmpty else { return "" }
		var sub: [String] = []
		var at = 1
		while at < list.count, sub.count < 2 {
			let word = list[at]
			if word.hasPrefix("-") {
				at += word.count == 2 && at + 1 < list.count && list[at + 1].contains("/") ? 2 : 1
				continue
			}
			guard plainWord(word) else { break }
			sub.append(word)
			at += 1
		}
		return ([program] + sub).joined(separator: " ")
	}

	static func shape(_ command: String) -> String {
		var parts: [String] = []
		for (text, piped) in split(command) {
			let one = segment(text)
			guard !one.isEmpty else { continue }
			if piped, filters.contains(String(one.split(separator: " ").first ?? "")) { continue }
			if parts.last != one { parts.append(one) }
		}
		return parts.isEmpty ? "(shell)" : parts.prefix(5).joined(separator: " && ")
	}

	static func bag(_ text: String) -> Set<String> {
		Set(text.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count >= 4 && !stop.contains($0) })
	}

	static func similar(_ a: Set<String>, _ b: Set<String>) -> Double {
		let union = a.union(b).count
		return union == 0 ? 0 : Double(a.intersection(b).count) / Double(union)
	}

	static func cluster(_ items: [Said], threshold: Double) -> [[Said]] {
		var groups: [(bag: Set<String>, items: [Said])] = []
		for item in items {
			let words = bag(item.text)
			guard words.count >= 4 else { continue }
			if let at = groups.firstIndex(where: { similar($0.bag, words) >= threshold }) {
				groups[at].items.append(item)
			} else {
				groups.append((words, [item]))
			}
		}
		return groups.map(\.items).filter { Set($0.map(\.session)).count >= 2 }.sorted { $0.count > $1.count }
	}

	static func relative(_ root: String) -> (String) -> String {
		let base = NSRegularExpression.escapedPattern(for: (root as NSString).lastPathComponent)
		let pattern = try? NSRegularExpression(pattern: "^.*?/" + base + "(?:-[^/]*)?/")
		return { path in
			guard let pattern else { return path }
			let out = pattern.stringByReplacingMatches(in: path, range: NSRange(path.startIndex..., in: path), withTemplate: "")
			return out.hasPrefix(Base.home) ? "~" + out.dropFirst(Base.home.count) : out
		}
	}

	static func analyse(_ root: String, _ dirs: [String], since: Double) -> Analysis {
		var analysis = Analysis(root: root, since: since)
		let cutoff = Base.now - since * day
		var files: [(path: String, label: String, main: Bool)] = []
		let fm = FileManager.default
		for dir in dirs {
			let walker = fm.enumerator(atPath: dir)
			while let name = walker?.nextObject() as? String {
				guard name.hasSuffix(".jsonl") else { continue }
				let full = dir + "/" + name
				guard Base.modified(full) >= cutoff else { continue }
				let parts = name.split(separator: "/")
				guard parts.count == 1 || (parts.count == 3 && parts[1] == "subagents") else { continue }
				analysis.bytes += ((try? fm.attributesOfItem(atPath: full)[.size]) as? Int) ?? 0
				files.append((full, (dir as NSString).lastPathComponent + "/" + name, parts.count == 1))
			}
		}
		analysis.transcripts = files.count
		var parsed = [Parsed?](repeating: nil, count: files.count)
		let lock = NSLock()
		DispatchQueue.concurrentPerform(iterations: files.count) { at in
			let one = parse(files[at].path, label: files[at].label, cutoff: cutoff, main: files[at].main)
			lock.lock()
			parsed[at] = one
			lock.unlock()
		}
		let all = parsed.compactMap { $0 }
		analysis.calls = all.reduce(0) { $0 + $1.calls.count }
		let rel = relative(root)
		analysis.findings += bash(all, root: root)
		analysis.findings += chains(all, root: root, rel: rel)
		analysis.findings += refusals(all, root: root)
		analysis.findings += talk(all, root: root)
		analysis.findings += slow(all, root: root)
		analysis.findings += tasks(cutoff: cutoff, root: root)
		return analysis
	}

	static func session(_ file: String) -> String {
		file
	}

	static func seen(_ calls: [Call]) -> [String] {
		Array(calls.prefix(3).map { "\($0.file):\($0.line)" })
	}

	static func bash(_ all: [Parsed], root: String) -> [Finding] {
		var grams: [String: [[Call]]] = [:]
		var compound: [String: [Call]] = [:]
		var browsed: [Call] = []
		for one in all {
			browsed += one.calls.filter { $0.tool == "Bash" && browse($0.shape) }
			let list = one.calls.filter { $0.tool == "Bash" && !browse($0.shape) }
			for call in list where call.shape.contains(" && ") {
				compound[call.shape, default: []].append(call)
			}
			guard list.count >= 2 else { continue }
			for size in 2...5 where list.count >= size {
				for start in 0...(list.count - size) {
					let window = Array(list[start..<(start + size)])
					let shapes = window.map(\.shape)
					guard Set(shapes).count > 1 else { continue }
					grams[shapes.joined(separator: " ⟶ "), default: []].append(window)
				}
			}
		}
		var out: [Finding] = []
		var taken: [(String, Int)] = []
		for size in stride(from: 5, through: 2, by: -1) {
			let fitting = grams.filter { $0.value.first?.count == size && $0.value.count >= 3 && Set($0.value.map { session($0[0].file) }).count >= 2 }
			for (key, hits) in fitting.sorted(by: { $0.value.count > $1.value.count }) {
				if taken.contains(where: { $0.0.contains(key) && Double($0.1) >= Double(hits.count) * 0.8 }) { continue }
				taken.append((key, hits.count))
				let flat = hits.flatMap { $0 }
				var finding = Finding(kind: "sequence", key: "sequence " + key, title: key, count: hits.count, sessions: Set(hits.map { session($0[0].file) }).count, seconds: flat.reduce(0) { $0 + $1.seconds }, tokens: flat.reduce(0) { $0 + $1.tokens }, examples: seen(hits.map { $0[0] }))
				finding.proposal = script(hits[0].map(\.command), shapes: hits[0].map(\.shape), root: root)
				out.append(finding)
			}
		}
		for (key, hits) in compound where hits.count >= 3 && Set(hits.map { session($0.file) }).count >= 2 {
			if taken.contains(where: { $0.0.contains(key) }) { continue }
			var finding = Finding(kind: "command", key: "command " + key, title: key, count: hits.count, sessions: Set(hits.map { session($0.file) }).count, seconds: hits.reduce(0) { $0 + $1.seconds }, tokens: hits.reduce(0) { $0 + $1.tokens }, examples: seen(hits))
			finding.proposal = script([hits[0].command], shapes: key.components(separatedBy: " && "), root: root)
			out.append(finding)
		}
		out = Array(out.sorted { $0.weight > $1.weight }.prefix(12))
		if browsed.count >= 20 {
			let top = Dictionary(grouping: browsed, by: \.shape).sorted { $0.value.count > $1.value.count }.prefix(5).map { "\($0.key) x\($0.value.count)" }
			var finding = Finding(kind: "browse", key: "browse", title: "code read through Bash (grep, sed, cat, find, git log) instead of the Read and Grep tools or slyed index", count: browsed.count, sessions: Set(browsed.map(\.file)).count, seconds: browsed.reduce(0) { $0 + $1.seconds }, tokens: browsed.reduce(0) { $0 + $1.tokens }, examples: seen(browsed), extra: "top shapes: " + top.joined(separator: ", "))
			finding.proposal = Proposal(kind: "memory", name: "memory record", path: root, code: memory(root, question: "How is code in this repo found and read?", answer: "With the Read and Grep tools, and slyed index find <symbol>, deps <file> and uses <symbol|file> for where a symbol lives and who uses it. \(browsed.count) Bash calls of grep, sed and cat in \(finding.sessions) transcripts did this by hand.", keys: ["read", "grep", "index"]))
			out.append(finding)
		}
		return out
	}

	static func skill(_ shapes: [String], _ commands: [String], root: String) -> String {
		let joined = commands.joined(separator: "\n")
		let have = (try? FileManager.default.contentsOfDirectory(atPath: root + "/.claude/skills")) ?? []
		if let hit = joined.range(of: "\\.claude/skills/([\\w-]+)/scripts/", options: .regularExpression) {
			let name = joined[hit].components(separatedBy: "/")[2]
			if have.contains(name) { return name }
		}
		let words = shapes.joined(separator: " ").split { $0 == " " || $0 == "-" }.map(String.init)
		for (word, name) in [("test", "test"), ("lint", "lint"), ("check", "lint"), ("build", "build"), ("deploy", "deploy"), ("dev", "run"), ("smig", "database"), ("nimp", "nimp-env"), ("hurl", "hurl"), ("memory.sh", "memory"), ("gh", "sync-github")] where words.contains(word) && have.contains(name) {
			return name
		}
		return "improve"
	}

	static func slug(_ shapes: [String]) -> String {
		var parts: [String] = []
		for shape in shapes {
			for word in shape.split(separator: " ") where word != "&&" && !parts.contains(String(word)) {
				let clean = String(word).replacingOccurrences(of: ".sh", with: "").filter { $0.isLetter || $0.isNumber || $0 == "-" }
				if !clean.isEmpty { parts.append(clean) }
			}
		}
		return parts.prefix(4).joined(separator: "-").lowercased()
	}

	static func script(_ commands: [String], shapes: [String], root: String) -> Proposal {
		let programs = shapes.flatMap { $0.components(separatedBy: " && ") }.map { String($0.split(separator: " ").first ?? "") }
		let body = commands.map { $0.replacingOccurrences(of: root, with: "$ROOT").replacingOccurrences(of: Base.home, with: "$HOME") }
		if programs.allSatisfy({ builders.contains($0) }) {
			let name = slug(shapes)
			let code = name + ":\n" + body.flatMap { $0.split(separator: "\n") }.map { "    " + $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n") + "\n"
			return Proposal(kind: "recipe", name: "just " + name, path: root + "/justfile", code: code.replacingOccurrences(of: "$ROOT", with: "{{justfile_directory()}}"))
		}
		if ["slybar", "slyed", "slycbar"].contains(programs.first ?? "") {
			return Proposal(kind: "subcommand", name: (programs.first ?? "slyed") + " " + shapes[0].split(separator: " ").dropFirst().prefix(1).joined() + " " + slug(Array(shapes.dropFirst())), path: "", code: body.joined(separator: "\n") + "\n")
		}
		let name = slug(shapes)
		var code = "#!/usr/bin/env bash\nset -euo pipefail\nROOT=\"$(git rev-parse --show-toplevel)\"\ncd \"$ROOT\"\n"
		for (at, command) in body.enumerated() {
			code += "echo \"== \(at < shapes.count ? shapes[at].replacingOccurrences(of: "\"", with: "") : "step \(at + 1)")\"\n" + command + "\n"
		}
		return Proposal(kind: "script", name: name + ".sh", path: root + "/.claude/skills/" + skill(shapes, commands, root: root) + "/scripts/" + name + ".sh", code: code)
	}

	static func chains(_ all: [Parsed], root: String, rel: (String) -> String) -> [Finding] {
		var grams: [String: [(calls: [Call], edit: String)]] = [:]
		for one in all {
			let list = one.calls.filter { readers.contains($0.tool) || editors.contains($0.tool) }.map { call -> Call in
				var copy = call
				copy.shape = rel(call.shape.replacingOccurrences(of: call.tool + " ", with: ""))
				copy.shape = call.tool + " " + copy.shape
				return copy
			}
			guard list.count >= 3 else { continue }
			for start in 0...(list.count - 3) {
				let window = Array(list[start..<(start + 3)])
				guard window.allSatisfy({ readers.contains($0.tool) }), Set(window.map(\.shape)).count == 3 else { continue }
				let after = list[(start + 3)..<min(list.count, start + 6)].first { editors.contains($0.tool) }
				let edit = after.map { "\($0.tool) *." + (($0.shape as NSString).pathExtension) } ?? ""
				grams[window.map(\.shape).joined(separator: " ⟶ "), default: []].append((window, edit))
			}
		}
		var out: [Finding] = []
		for (key, hits) in grams where hits.count >= 3 && Set(hits.map { session($0.calls[0].file) }).count >= 2 {
			let flat = hits.flatMap(\.calls)
			let edits = hits.map(\.edit).filter { !$0.isEmpty }
			let kind = Dictionary(grouping: edits, by: { $0 }).max { $0.value.count < $1.value.count }?.key ?? ""
			var finding = Finding(kind: "chain", key: "chain " + key, title: key, count: hits.count, sessions: Set(hits.map { session($0.calls[0].file) }).count, seconds: flat.reduce(0) { $0 + $1.seconds }, tokens: flat.reduce(0) { $0 + $1.tokens }, examples: seen(hits.map { $0.calls[0] }), extra: edits.isEmpty ? "" : "followed by an edit \(edits.count) times, mostly \(kind)")
			var code = "#!/usr/bin/env bash\nset -euo pipefail\ncd \"$(git rev-parse --show-toplevel)\"\n"
			for call in hits[0].calls {
				let target = String(call.shape.dropFirst(call.tool.count + 1))
				switch call.tool {
				case "Read": code += "echo \"== \(target)\"\ncat \"\(target)\"\n"
				case "Grep":
					let parts = target.components(separatedBy: " in ")
					code += "echo \"== grep \(parts[0].replacingOccurrences(of: "\"", with: ""))\"\ngrep -rnE -- \"\(parts[0].replacingOccurrences(of: "\"", with: "\\\""))\" \"\(parts.count > 1 ? parts[1] : ".")\" | head -50\n"
				default: code += "echo \"== \(target)\"\nfind . -path \"./\(target)\" -not -path '*/node_modules/*' | head -50\n"
				}
			}
			let name = "context-" + slug(hits[0].calls.map { (($0.shape as NSString).lastPathComponent as NSString).deletingPathExtension })
			finding.proposal = Proposal(kind: "script", name: name + ".sh", path: root + "/.claude/skills/" + skill([key], [], root: root) + "/scripts/" + name + ".sh", code: code)
			out.append(finding)
		}
		return Array(out.sorted { $0.weight > $1.weight }.prefix(8))
	}

	static func memory(_ root: String, question: String, answer: String, keys: [String]) -> String {
		let short = String(abs(question.hashValue) % 0xffffffff, radix: 16)
		let entry: Json = ["n": short, "t": ISO8601DateFormatter().string(from: Date()), "p": root.replacingOccurrences(of: Base.home, with: "~"), "c": "improve", "k": keys, "q": question, "a": answer]
		return Base.text(entry)
	}

	static func refusals(_ all: [Parsed], root: String) -> [Finding] {
		var hits: [String: [Call]] = [:]
		var relaunch: [String: [Call]] = [:]
		for one in all {
			for (at, call) in one.calls.enumerated() where !call.refused.isEmpty {
				hits[call.refused, default: []].append(call)
				if let next = one.calls[(at + 1)..<min(one.calls.count, at + 4)].first(where: { $0.tool == call.tool }) {
					relaunch[call.refused, default: []].append(next)
				}
			}
		}
		var out: [Finding] = []
		for (key, list) in hits where list.count >= 3 {
			let again = relaunch[key] ?? []
			var finding = Finding(kind: "refusal", key: "refusal " + key, title: key, count: list.count, sessions: Set(list.map { session($0.file) }).count, seconds: again.reduce(0) { $0 + $1.seconds }, tokens: list.reduce(0) { $0 + $1.tokens } + again.reduce(0) { $0 + $1.tokens }, examples: seen(list), extra: "\(again.count) relaunched with the same tool, tools refused: " + Set(list.map(\.tool)).sorted().joined(separator: ", "))
			let tools = Set(list.map(\.tool)).sorted().joined(separator: ", ")
			finding.proposal = Proposal(kind: "memory", name: "memory record", path: root, code: memory(root, question: "Why is a \(tools) call refused with \(key), and what is done instead?", answer: "Refused \(list.count) times in \(finding.sessions) sessions, relaunched \(again.count) times. The call that passes is the one that meets the refusal before it is made: \(key). The first relaunch that passed is at \(again.first.map { "\($0.file):\($0.line)" } ?? "none").", keys: ["refusal", key.components(separatedBy: ":").first ?? key]))
			out.append(finding)
		}
		return Array(out.sorted { $0.weight > $1.weight }.prefix(8))
	}

	static func talk(_ all: [Parsed], root: String) -> [Finding] {
		var out: [Finding] = []
		for group in cluster(all.flatMap(\.questions), threshold: 0.5).prefix(6) {
			let answer = group.map(\.answer).first { !$0.isEmpty } ?? ""
			var finding = Finding(kind: "question", key: "question " + String(abstract(group[0].text).prefix(80)), title: String(group[0].text.prefix(160)), count: group.count, sessions: Set(group.map(\.session)).count, examples: group.prefix(3).map { "\($0.file):\($0.line)" })
			finding.proposal = Proposal(kind: "memory", name: "memory record", path: root, code: memory(root, question: group[0].text, answer: answer, keys: Array(bag(group[0].text).sorted().prefix(6))))
			out.append(finding)
		}
		for group in cluster(all.flatMap(\.prompts), threshold: 0.5).prefix(6) {
			var finding = Finding(kind: "ruling", key: "ruling " + String(abstract(group[0].text).prefix(80)), title: String(group[0].text.prefix(160)), count: group.count, sessions: Set(group.map(\.session)).count, examples: group.prefix(3).map { "\($0.file):\($0.line)" })
			finding.proposal = Proposal(kind: "memory", name: "memory record", path: root, code: memory(root, question: "What did the user rule on: " + String(group[0].text.prefix(120)), answer: group.max { $0.text.count < $1.text.count }?.text ?? group[0].text, keys: Array(bag(group[0].text).sorted().prefix(6))))
			out.append(finding)
		}
		return out
	}

	static func slow(_ all: [Parsed], root: String) -> [Finding] {
		var long: [String: [Call]] = [:]
		var polls: [String: [[Call]]] = [:]
		for one in all {
			let list = one.calls.filter { ($0.tool == "Bash" || $0.tool.hasSuffix("Output") || $0.tool == "Monitor") && $0.refused.isEmpty }
			let named = list.map { $0.shape == "(shell)" ? String(abstract($0.command).prefix(80)) : $0.shape }
			let same = list.map { $0.tool == "Bash" ? abstract($0.command) : $0.tool + abstract($0.shape) }
			for (at, call) in list.enumerated() where call.seconds >= 60 && !browse(call.shape) {
				long[named[at], default: []].append(call)
			}
			var at = 0
			while at < list.count {
				var end = at
				while end + 1 < list.count, same[end + 1] == same[at] { end += 1 }
				let run = Array(list[at...end])
				let command = list[at].command
				if run.count >= 3 || command.range(of: "(until|while) [^\\n]*sleep|sleep [0-9]+[^\\n]*(until|while)", options: .regularExpression) != nil {
					polls[named[at], default: []].append(run)
				}
				at = end + 1
			}
		}
		var out: [Finding] = []
		for (key, list) in long where list.count >= 2 {
			var finding = Finding(kind: "slow", key: "slow " + key, title: key, count: list.count, sessions: Set(list.map { session($0.file) }).count, seconds: list.reduce(0) { $0 + $1.seconds }, tokens: list.reduce(0) { $0 + $1.tokens }, examples: seen(list), extra: String(format: "longest %.0fs", list.map(\.seconds).max() ?? 0))
			finding.proposal = Proposal(kind: "memory", name: "memory record", path: root, code: memory(root, question: "How is `\(key)` run so it does not hold the session?", answer: "It took \(Int(finding.seconds / Double(list.count)))s on average over \(list.count) runs. Run it with run_in_background and wait for its exit notification; never poll it.", keys: ["slow", String(key.split(separator: " ").first ?? "")]))
			out.append(finding)
		}
		for (key, runs) in polls where runs.flatMap({ $0 }).count >= 3 {
			let flat = runs.flatMap { $0 }
			var finding = Finding(kind: "polling", key: "polling " + key, title: key, count: flat.count, sessions: Set(flat.map { session($0.file) }).count, seconds: flat.reduce(0) { $0 + $1.seconds }, tokens: flat.reduce(0) { $0 + $1.tokens }, examples: seen(runs.map { $0[0] }), extra: "\(runs.count) runs of repeated calls")
			let command = (flat.first { $0.tool == "Bash" }?.command ?? key).replacingOccurrences(of: root, with: "$ROOT")
			let name = "wait-" + slug([key])
			finding.proposal = Proposal(kind: "script", name: name + ".sh", path: root + "/.claude/skills/" + skill([key], [command], root: root) + "/scripts/" + name + ".sh", code: "#!/usr/bin/env bash\nset -euo pipefail\nROOT=\"$(git rev-parse --show-toplevel)\"\nlimit=\"${1:-600}\"\nstarted=$(date +%s)\nuntil { \(command.replacingOccurrences(of: "\n", with: "; ")); } >/dev/null 2>&1; do\n  if (( $(date +%s) - started > limit )); then echo \"timed out after ${limit}s\" >&2; exit 1; fi\n  sleep 5\ndone\necho \"ready after $(( $(date +%s) - started ))s\"\n")
			out.append(finding)
		}
		return Array(out.sorted { $0.weight > $1.weight }.prefix(8))
	}

	static func query(_ store: Store, _ sql: String, _ args: [Any?] = []) -> [[String]] {
		store.rows(sql, args).map { row in
			row.map { value in
				switch value {
				case let value as Int64: return String(value)
				case let value as Double: return String(value)
				case let value as String: return value
				default: return ""
				}
			}
		}
	}

	static func tasks(cutoff: Double, root: String) -> [Finding] {
		guard let store = Index.open(), let project = Index.project(store, root) else { return [] }
		let rows = query(store, "SELECT c.path, t.slug, min(c.at), max(c.at) FROM task_changes c JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id WHERE c.project_id = ? GROUP BY c.path, c.task_id", [project])
		let dates = ISO8601DateFormatter()
		var byPath: [String: [(slug: String, first: Double, last: Double)]] = [:]
		for row in rows {
			let first = dates.date(from: row[2])?.timeIntervalSince1970 ?? 0
			let last = dates.date(from: row[3])?.timeIntervalSince1970 ?? 0
			guard last >= cutoff else { continue }
			byPath[row[0], default: []].append((row[1], first, last))
		}
		var out: [Finding] = []
		for (path, list) in byPath {
			let ordered = list.sorted { $0.first < $1.first }
			var redone: [String] = []
			for at in 1..<max(1, ordered.count) where ordered[at].first - ordered[at - 1].last <= 3 * day {
				if redone.isEmpty { redone.append(ordered[at - 1].slug) }
				redone.append(ordered[at].slug)
			}
			guard redone.count >= 3 else { continue }
			let span = (ordered.last?.last ?? 0) - (ordered.first?.first ?? 0)
			var finding = Finding(kind: "redone", key: "redone " + path, title: path, count: redone.count, sessions: 0, seconds: 0, examples: Array(redone.prefix(4)), extra: String(format: "%d tasks over %.1f days", ordered.count, span / day))
			finding.proposal = Proposal(kind: "memory", name: "memory record", path: root, code: memory(root, question: "What do the tasks that keep changing \(path) have in common, and what is read before it is changed again?", answer: "\(redone.count) tasks changed \(path) within three days of each other: " + redone.joined(separator: ", ") + ". Read their notes with slyed tasks before the next change to it.", keys: ["redone", (path as NSString).lastPathComponent]))
			out.append(finding)
		}
		let reopened = query(store, "SELECT t.slug, count(*) FROM task_revisions r JOIN tasks t ON t.project_id = r.project_id AND t.id = r.task_id WHERE r.project_id = ? AND r.key IN ('status','state') AND r.from_value = 'done' AND coalesce(r.to_value,'') <> 'done' GROUP BY t.slug HAVING count(*) >= 1", [project])
		for row in reopened {
			out.append(Finding(kind: "reopened", key: "reopened " + row[0], title: row[0], count: Int(row[1]) ?? 1, sessions: 1, examples: [row[0]]))
		}
		for table in query(store, "SELECT table_name FROM information_schema.tables WHERE table_schema = current_schema() AND (table_name LIKE '%gate%' OR table_name LIKE '%outcome%') ORDER BY table_name").map({ $0[0] }) {
			let columns = query(store, "SELECT column_name FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = '\(table)' ORDER BY ordinal_position").map { $0[0] }
			let keys = columns.filter { ["gate", "name", "kind", "status", "result", "outcome"].contains($0) }
			guard !keys.isEmpty else { continue }
			let list = keys.joined(separator: ", ")
			for row in query(store, "SELECT \(list), count(*) FROM \(table) WHERE project_id = ? GROUP BY \(list) ORDER BY count(*) DESC LIMIT 5", [project]) {
				out.append(Finding(kind: "gate", key: "gate \(table) " + row.dropLast().joined(separator: " "), title: "\(table): " + row.dropLast().joined(separator: " "), count: Int(row.last ?? "") ?? 0, sessions: 0))
			}
		}
		return Array(out.sorted { $0.count > $1.count }.prefix(8))
	}

	static func amount(_ tokens: Double) -> String {
		tokens >= 1_000_000 ? String(format: "%.1fM", tokens / 1_000_000) : tokens >= 1000 ? String(format: "%.0fk", tokens / 1000) : String(Int(tokens))
	}

	static func duration(_ seconds: Double) -> String {
		seconds >= 3600 ? String(format: "%.1fh", seconds / 3600) : seconds >= 60 ? String(format: "%.0fm", seconds / 60) : String(format: "%.0fs", seconds)
	}

	static func render(_ analysis: Analysis, seconds: Double) -> String {
		var out = analysis.title.isEmpty ? "improve: \(analysis.root), last \(Int(analysis.since)) days, \(analysis.transcripts) transcripts (\(analysis.bytes / 1_048_576) MB), \(analysis.calls) tool calls, \(String(format: "%.1f", seconds))s\n" : analysis.title + "\n"
		var n = 0
		for kind in ["sequence", "command", "browse", "chain", "refusal", "question", "ruling", "slow", "polling", "redone", "reopened", "gate", "missing", "weak", "repo", "dropped"] {
			let list = analysis.findings.filter { $0.kind == kind }
			guard !list.isEmpty else { continue }
			out += "\n" + kind + "\n"
			for finding in list {
				n += 1
				let spent = finding.sessions == 0 ? "" : " in \(finding.sessions) transcripts, \(duration(finding.seconds)), \(amount(finding.tokens)) tokens"
				out += "\(n). x\(finding.count)\(spent): \(finding.title.replacingOccurrences(of: "\n", with: " "))\n"
				if !finding.extra.isEmpty { out += "   \(finding.extra)\n" }
				if !finding.examples.isEmpty { out += "   seen: \(finding.examples.joined(separator: ", "))\n" }
				if kind != "dropped" { out += "   status: \(finding.status)\n" }
				if !finding.proposal.kind.isEmpty {
					out += "   proposal: \(finding.proposal.kind) \(finding.proposal.name)\(finding.proposal.path.isEmpty ? "" : " at " + finding.proposal.path)\n"
					out += finding.proposal.code.split(separator: "\n", omittingEmptySubsequences: false).map { "      " + $0 }.joined(separator: "\n") + "\n"
				}
			}
		}
		return out
	}

	static func proposals(_ analysis: Analysis) -> Json {
		var files: [String: (contents: String, why: [String], keys: [String], append: Bool)] = [:]
		var order: [String] = []
		for finding in analysis.findings where !finding.proposal.path.isEmpty {
			var proposal = finding.proposal
			let append = proposal.kind == "memory" || proposal.kind == "recipe"
			if !append, files[proposal.path] != nil {
				let stem = (proposal.path as NSString).deletingPathExtension
				let ext = (proposal.path as NSString).pathExtension
				var n = 2
				while files[stem + "-\(n)." + ext] != nil { n += 1 }
				proposal.path = stem + "-\(n)." + ext
			}
			if files[proposal.path] == nil {
				order.append(proposal.path)
				let current = append ? Base.read(proposal.path) : ""
				files[proposal.path] = (current.isEmpty || current.hasSuffix("\n") ? current : current + "\n", [], [], append)
			}
			files[proposal.path]!.contents += (append && proposal.kind == "recipe" ? "\n" : "") + proposal.code + (proposal.code.hasSuffix("\n") ? "" : "\n")
			files[proposal.path]!.why.append("\(files[proposal.path]!.why.count + 1). \(finding.kind) x\(finding.count) in \(finding.sessions) sessions: \(String(finding.title.prefix(120)))")
			files[proposal.path]!.keys.append(finding.key)
		}
		let changes: [Json] = order.compactMap { path in
			guard let file = files[path] else { return nil }
			return ["title": (path as NSString).lastPathComponent, "why": file.why.joined(separator: "\n"), "path": path, "contents": file.contents, "keys": file.keys]
		}
		return ["title": "slyed improve: \((analysis.root as NSString).lastPathComponent), last \(Int(analysis.since)) days", "changes": changes]
	}
}

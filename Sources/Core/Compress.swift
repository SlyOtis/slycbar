import Foundation
import Kit

enum Compress {
	static let usage = "usage: slybar compress wrap -- <command>|get <id>|stats|check|discover [--since days] [dir]"
	static let floor = 20
	static let budgets = ["bash": 800, "read": 40000, "webfetch": 12000]
	static var dir: String { Base.cache + "/compress" }

	static func re(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
		try! NSRegularExpression(pattern: pattern, options: options)
	}

	static func hit(_ pattern: NSRegularExpression, _ text: String) -> Bool {
		pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
	}

	static func parts(_ pattern: NSRegularExpression, _ text: String) -> [String]? {
		guard let found = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
		return (0..<found.numberOfRanges).map { Range(found.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
	}

	static func swap(_ pattern: NSRegularExpression, _ text: String, _ with: String) -> String {
		pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: with)
	}

	static let file = Base.home + "/.slycbar/pipelines.json"
	static let builtin = #"""
[
	{"name": "go", "match": "^go\\s+(test|build|vet)\\b", "steps": ["go"]},
	{"name": "hurl", "match": "^(hurl|just\\s+test-hurl)\\b", "steps": ["tests"]},
	{"name": "smig", "match": "^(\\S*/)?smig\\b", "steps": ["tests"]},
	{"name": "lint", "match": "^((npx\\s+|pnpm\\s+(exec\\s+|dlx\\s+)?)?(eslint|vue-tsc|tsc|svelte-check)|(npm|pnpm|yarn|bun)(\\s+run)?\\s+(lint|type-check|typecheck)|just\\s+(lint|lint-sql|vet|type-check))\\b", "steps": ["lint"]},
	{"name": "tests", "match": "^((npx\\s+|pnpm\\s+(exec\\s+|dlx\\s+)?)?(jest|vitest)|(npm|pnpm|yarn|bun)(\\s+run)?\\s+test|just\\s+(test|check|gate))\\b", "steps": ["tests"]},
	{"name": "grep", "match": "^(git(\\s+-C\\s+\\S+)?\\s+grep|rg|grep|ag)\\b", "steps": ["grep_group"]},
	{"name": "status", "match": "^git(\\s+-C\\s+\\S+)?\\s+status\\b", "steps": ["status"]},
	{"name": "gitlog", "match": "^git(\\s+-C\\s+\\S+)?\\s+(log|reflog|shortlog)\\b", "steps": ["gitlog"]},
	{"name": "diff", "match": "^git(\\s+-C\\s+\\S+)?\\s+(diff|show)\\b", "steps": ["diff"]},
	{"name": "lock", "match": "^(cat|bat)\\s+(\\S*/)?(package-lock\\.json|npm-shrinkwrap\\.json|Cargo\\.lock|pnpm-lock\\.yaml|yarn\\.lock)\\b", "steps": ["lockfile"]},
	{"name": "log", "steps": ["dedup", {"step": "truncate", "lines": 200}]}
]
"""#

	struct Chain {
		let name: String
		let match: NSRegularExpression?
		let steps: [(name: String, option: Json)]
	}

	static func load(_ builtin: String, _ own: String) -> [Chain] {
		func read(_ text: String) -> [Chain] {
			let rows = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [Json] ?? []
			return rows.compactMap { row in
				guard let name = row["name"] as? String, !name.isEmpty, let steps = row["steps"] as? [Any] else { return nil }
				var match: NSRegularExpression?
				if let pattern = row["match"] as? String {
					guard let made = try? NSRegularExpression(pattern: pattern) else { return nil }
					match = made
				}
				return Chain(name: name, match: match, steps: steps.compactMap { step in
					if let word = step as? String { return (word, [:]) }
					guard let option = step as? Json, let word = option["step"] as? String else { return nil }
					return (word, option)
				})
			}
		}
		let mine = read(own)
		return mine + read(builtin).filter { base in !mine.contains { $0.name == base.name } }
	}

	static let chains = load(builtin, Base.read(file))
	static let envs = re(#"^(?:[A-Za-z_][A-Za-z0-9_]*=\S*\s+)+"#)
	static let quotes = re(#""(\\.|[^"\\])*"|'[^']*'"#)
	static let redirect = re(#"(?<![0-9>])>{1,2}(?!&)|\btee\b|(?<!&)&\s*$"#)
	static let interactive = re(#"(^|[;&|(]\s*)(vi|vim|nvim|nano|emacs|less|more|top|htop|ssh|tmux|screen|watch|man|fzf)\b|\bgit\s+(add|rebase|checkout|reset|stash|commit)\b[^;&|]*\s(-i|-p|--interactive|--patch)\b"#)
	static let ansi = re("\u{1b}\\[[0-9;?]*[A-Za-z]")

	static func segments(_ command: String) -> [String] {
		command.components(separatedBy: "&&").flatMap { $0.split(whereSeparator: { $0 == ";" || $0.isNewline }).map(String.init) }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
			.filter { !$0.isEmpty && !["cd ", "export ", "source ", "set "].contains(where: $0.hasPrefix) }
			.map { swap(envs, ($0.split(separator: "|").first.map(String.init) ?? "").trimmingCharacters(in: .whitespaces), "") }
	}

	static func family(_ command: String) -> String? {
		let names = Set(segments(command).map { seg in chains.first { $0.match.map { hit($0, seg) } ?? false }?.name })
		return names.count == 1 ? names.first ?? nil : nil
	}

	static func wanted(_ fields: Json) -> Bool {
		guard let command = fields["command"] as? String, !command.isEmpty, fields["run_in_background"] as? Bool != true, !command.contains("compress wrap") else { return false }
		let bare = swap(quotes, command, "''")
		return family(command) != nil && !hit(redirect, bare) && !hit(interactive, bare)
	}

	static func cut(_ fields: Json, _ value: Any?) -> Json? {
		guard wanted(fields), let command = fields["command"] as? String, var all = value as? Json, let out = all["stdout"] as? String else { return nil }
		let shrunk = shrink(command, out)
		guard shrunk != out else { return nil }
		all["stdout"] = shrunk
		return all
	}

	static func lines(_ text: String) -> [String] {
		var all = text.components(separatedBy: "\n")
		if all.last == "" { all.removeLast() }
		return all
	}

	static func clip(_ text: String, _ n: Int) -> String {
		text.count <= n ? text : String(text.prefix(n)) + "…"
	}

	static func dedupe(_ all: [String]) -> [String] {
		var out: [String] = []
		var prev: String?
		var n = 0
		for line in all {
			if line == prev {
				n += 1
				continue
			}
			if n > 1 { out.append("  ... and \(n - 1) more like the line above") }
			out.append(line)
			prev = line
			n = 1
		}
		if n > 1 { out.append("  ... and \(n - 1) more like the line above") }
		return out
	}

	static func capped(_ all: [String], _ n: Int, _ what: String) -> [String] {
		all.count > n ? Array(all.prefix(n)) + ["  +\(all.count - n) more \(what)"] : all
	}

	static let goDrop = re(#"^(=== (RUN|PAUSE|CONT|NAME)|\s*--- (PASS|SKIP)|PASS$|ok\s+\S+\s+\(cached\)$)"#)
	static let goOk = re(#"^(ok|\?)\s+\S+"#)

	static func go(_ all: [String]) -> [String] {
		var ok = 0
		var kept: [String] = []
		for line in all where !hit(goDrop, line) {
			if hit(goOk, line) {
				ok += 1
			} else {
				kept.append(line)
			}
		}
		return dedupe(kept) + ["\(ok) packages ok"]
	}

	static let failmark = re(#"(^\s*(FAIL\b|FAILED\b|ERROR\b|●|×|✕|✗|not ok\b|E\s{3})|AssertionError|Error: |panicked at|Traceback \(most recent|^\s*error\b)"#, [.caseInsensitive])
	static let summary = re(#"(^=+ .*\b(passed|failed|error|errors|skipped)\b.* =+$|^\s*(Tests?|Test Files|Test Suites|Suites|Snapshots|Duration|Time):?\s|test result:|^(ok|FAIL)\s+\S+\s+[0-9.]+s$|^\s*\d+ (passing|failing|pending)\b|^(Executed|Succeeded|Failed) (files|requests)|^(applied|pending|up to date)\b)"#, [.caseInsensitive])
	static let passed = re(#"^\s*(ok\b|pass\b|✓|✔)"#, [.caseInsensitive])

	static func tests(_ all: [String]) -> [String] {
		var keep = Array(repeating: false, count: all.count)
		for (at, line) in all.enumerated() {
			if hit(summary, line) { keep[at] = true }
			if hit(failmark, line) {
				for k in at..<min(at + 8, all.count) { keep[k] = true }
			}
		}
		let kept = zip(all, keep).filter { $0.1 && !hit(passed, $0.0) }.map(\.0)
		return kept.isEmpty ? Array(all.suffix(5)) : Array(dedupe(kept).prefix(200))
	}

	static let lintError = re(#"\berror\b"#, [.caseInsensitive])
	static let lintWarning = re(#"\bwarning\b"#, [.caseInsensitive])
	static let lintSummary = re(#"(✖|\b\d+ problems?\b|Found \d+ errors?|^\s*\d+ errors?\b)"#)
	static let tsc = re(#"\bTS\d+"#)

	static func lint(_ all: [String]) -> [String] {
		var out: [String] = []
		var header = ""
		var shown = true
		var warned: [String: Int] = [:]
		var order: [String] = []
		var at = 0
		while at < all.count {
			let line = all[at]
			let indented = line.hasPrefix(" ") || line.hasPrefix("\t")
			if hit(lintSummary, line) {
				out.append(line)
			} else if hit(lintError, line) {
				if indented, !shown {
					out.append(header)
					shown = true
				}
				out.append(clip(line, 300))
				if hit(tsc, line) {
					var next = at + 1
					while next < all.count, next <= at + 2, all[next].hasPrefix(" ") {
						out.append(clip(all[next], 300))
						next += 1
					}
					at = next - 1
				}
			} else if hit(lintWarning, line) {
				let rule = line.split(separator: " ").last.map(String.init) ?? "warning"
				if warned[rule] == nil { order.append(rule) }
				warned[rule, default: 0] += 1
			} else if !indented, !line.trimmingCharacters(in: .whitespaces).isEmpty {
				header = line
				shown = false
			}
			at += 1
		}
		if !order.isEmpty {
			let total = warned.values.reduce(0, +)
			out.append("warnings \(total): " + order.sorted { warned[$0]! > warned[$1]! }.prefix(15).map { "\($0) ×\(warned[$0]!)" }.joined(separator: ", "))
		}
		return out.isEmpty ? Array(all.suffix(5)) : dedupe(out)
	}

	static let porcelain = re(#"^([ MADRCUT?!]{2}) (.+)$"#)
	static let longStatus = re(#"^\t(modified|deleted|new file|renamed|copied|typechange|both modified|both added|both deleted|added by us|added by them|deleted by us|deleted by them):\s+(.*)$"#)

	static func grouped(_ groups: [(String, [String])], _ show: Int) -> [String] {
		groups.map { key, items in
			"\(key) (\(items.count)): " + items.prefix(show).joined(separator: ", ") + (items.count > show ? " +\(items.count - show) more" : "")
		}
	}

	static func add(_ groups: inout [(String, [String])], _ key: String, _ item: String) {
		if let at = groups.firstIndex(where: { $0.0 == key }) {
			groups[at].1.append(item)
		} else {
			groups.append((key, [item]))
		}
	}

	static func status(_ all: [String]) -> [String] {
		var head: [String] = []
		var groups: [(String, [String])] = []
		var section = ""
		for line in all where !line.isEmpty {
			if let found = parts(porcelain, line) {
				add(&groups, found[1].trimmingCharacters(in: .whitespaces), found[2])
			} else if line.hasPrefix("## ") || line.hasPrefix("On branch") || line.hasPrefix("HEAD detached") || line.hasPrefix("Your branch") {
				head.append(line)
			} else if line.hasPrefix("Changes to be committed") {
				section = "staged"
			} else if line.hasPrefix("Changes not staged") {
				section = "unstaged"
			} else if line.hasPrefix("Untracked files") {
				section = "untracked"
			} else if line.hasPrefix("Unmerged paths") {
				section = "unmerged"
			} else if let found = parts(longStatus, line) {
				add(&groups, section + " " + found[1], found[2])
			} else if line.hasPrefix("\t") {
				add(&groups, section, line.trimmingCharacters(in: .whitespaces))
			} else if !line.hasPrefix("  (") {
				head.append(line)
			}
		}
		return head + grouped(groups, 8)
	}

	static func gitlog(_ all: [String]) -> [String] {
		guard all.contains(where: { $0.hasPrefix("commit ") }) else { return capped(dedupe(all), 60, "lines") }
		var out: [String] = []
		var sha = "", author = "", date = "", subject = ""
		func flush() {
			if !sha.isEmpty { out.append("\(sha.prefix(8)) \(date) \(author) \(subject)") }
			sha = ""; author = ""; date = ""; subject = ""
		}
		for line in all {
			if line.hasPrefix("commit ") {
				flush()
				sha = String(line.dropFirst(7).split(separator: " ").first ?? "")
			} else if line.hasPrefix("Author:") {
				author = line.dropFirst(7).trimmingCharacters(in: .whitespaces).components(separatedBy: " <").first ?? ""
			} else if line.hasPrefix("Date:") {
				date = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
			} else if subject.isEmpty, line.hasPrefix("    "), !line.trimmingCharacters(in: .whitespaces).isEmpty {
				subject = clip(line.trimmingCharacters(in: .whitespaces), 100)
			}
		}
		flush()
		return capped(out, 60, "commits")
	}

	static let hunk = re(#"^(diff --git|@@|\+\+\+|---|[+-][^+-])"#)

	static func diff(_ all: [String]) -> [String] {
		var files: [(name: String, plus: Int, minus: Int, kept: [String])] = []
		var head: [String] = []
		for line in all {
			if line.hasPrefix("diff --git ") {
				files.append((line.components(separatedBy: " b/").last ?? line, 0, 0, []))
				continue
			}
			guard !files.isEmpty else {
				if line.hasPrefix("commit ") || line.hasPrefix("Author:") || (line.hasPrefix("    ") && head.count < 6) { head.append(line) }
				continue
			}
			if line.hasPrefix("+++") || line.hasPrefix("---") || line.hasPrefix("index ") { continue }
			let at = files.count - 1
			if line.hasPrefix("+") {
				files[at].plus += 1
			} else if line.hasPrefix("-") {
				files[at].minus += 1
			} else if !line.hasPrefix("@@") {
				continue
			}
			if files[at].kept.count < 40 { files[at].kept.append(clip(line, 200)) }
		}
		guard !files.isEmpty else { return Array(all.filter { hit(hunk, $0) }.prefix(200)) }
		var out = head + ["\(files.count) files, +\(files.reduce(0) { $0 + $1.plus }) -\(files.reduce(0) { $0 + $1.minus })"]
		var budget = 250
		for file in files {
			out.append("\(file.name) (+\(file.plus) -\(file.minus))")
			let take = min(file.kept.count, budget)
			out += file.kept.prefix(take)
			budget -= take
			let changed = file.plus + file.minus
			if changed > take { out.append("  ... \(changed - take) more changed lines") }
		}
		return out
	}

	static let grepLine = re(#"^([^:\s][^:]*?):(?:(\d+)[:-])?(.*)$"#)

	static func grep(_ all: [String]) -> [String] {
		var files: [(String, [String])] = []
		var loose: [String] = []
		for line in all {
			if let found = parts(grepLine, line), found[1].contains(".") || found[1].contains("/") {
				add(&files, found[1], "  " + (found[2].isEmpty ? "" : found[2] + ": ") + clip(found[3].trimmingCharacters(in: .whitespaces), 160))
			} else {
				loose.append(line)
			}
		}
		guard !files.isEmpty else { return capped(dedupe(all), 200, "lines") }
		let total = files.reduce(0) { $0 + $1.1.count }
		let sorted = files.sorted { $0.1.count != $1.1.count ? $0.1.count > $1.1.count : $0.0 < $1.0 }
		var out = ["\(total) matches in \(files.count) files"]
		for (file, hits) in sorted.prefix(40) {
			out.append("\(file) (\(hits.count))")
			out += hits.prefix(3)
		}
		if sorted.count > 40 { out.append("+\(sorted.count - 40) more files, \(sorted.dropFirst(40).reduce(0) { $0 + $1.1.count }) matches") }
		return out + dedupe(loose).prefix(20)
	}

	static let diffHead = re(#"^(commit [0-9a-f]{7,}|diff --git|@@ )"#, [.anchorsMatchLines])
	static let statusHead = re(#"^[ MADRCU?!]{1,2} [^ \n]"#, [.anchorsMatchLines])
	static let testsHead = re(#"(PASS|FAIL|✓|✗|ok [0-9]+|not ok)"#, [.caseInsensitive])

	static func detect(_ head: String) -> String {
		if hit(diffHead, head) { return "diff" }
		if hit(statusHead, head) { return "status" }
		if hit(testsHead, head) { return "tests" }
		return "log"
	}

	static func squeeze(_ kind: String, _ text: String) -> String {
		var out = lines(swap(ansi, text, ""))
		for (name, option) in chains.first(where: { $0.name == kind })?.steps ?? [] {
			out = steps[name]?(option, out) ?? out
		}
		return out.joined(separator: "\n")
	}

	static let steps: [String: (Json, [String]) -> [String]] = [
		"dedup": { _, all in dedupe(all) },
		"rle": { option, all in rle(all, option["min"] as? Int ?? 3) },
		"truncate": { option, all in
			let clipped = (option["chars"] as? Int).map { n in all.map { clip($0, n) } } ?? all
			guard let n = option["lines"] as? Int else { return clipped }
			return (option["more"] as? String).map { capped(clipped, n, $0) } ?? Array(clipped.prefix(n))
		},
		"lockfile": { _, all in lockfile(all) },
		"grep_group": { _, all in grep(all) },
		"minify_json": { _, all in minify(all) },
		"go": { _, all in go(all) },
		"tests": { _, all in tests(all) },
		"lint": { _, all in lint(all) },
		"status": { _, all in status(all) },
		"gitlog": { _, all in all.contains { $0.hasPrefix("diff --git ") } ? diff(all) : gitlog(all) },
		"diff": { _, all in diff(all) },
	]

	static func rle(_ all: [String], _ min: Int) -> [String] {
		var out: [String] = []
		var at = 0
		while at < all.count {
			let key = all[at].trimmingCharacters(in: .whitespaces)
			var next = at + 1
			while !key.isEmpty, next < all.count, all[next].trimmingCharacters(in: .whitespaces) == key { next += 1 }
			out += next - at >= min ? [all[at], "[… ×\(next - at) identical lines …]"] : Array(all[at..<next])
			at = next
		}
		return out
	}

	static func minify(_ all: [String]) -> [String] {
		guard let value = try? JSONSerialization.jsonObject(with: Data(all.joined(separator: "\n").utf8)), JSONSerialization.isValidJSONObject(value),
			let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]) else { return all }
		return [String(decoding: data, as: UTF8.self)]
	}

	static let pnpmLine = re(#"^\s{2}/?'?(@?[A-Za-z0-9._/-]+)@([^:('\s]+)'?[:(]"#)

	static func npm(_ text: String) -> [String] {
		guard let root = Base.parse(text) else { return [] }
		var found: [String] = []
		if let map = root["packages"] as? Json {
			for (key, entry) in map where !key.isEmpty {
				if let version = (entry as? Json)?["version"] as? String { found.append((key.components(separatedBy: "node_modules/").last ?? key) + "@" + version) }
			}
		} else if let map = root["dependencies"] as? Json {
			for (name, entry) in map {
				if let version = (entry as? Json)?["version"] as? String { found.append(name + "@" + version) }
			}
		}
		return found
	}

	static func cargo(_ all: [String]) -> [String] {
		var found: [String] = []
		var name: String?
		for line in all {
			if line.hasPrefix("[[package]]") {
				name = nil
			} else if line.hasPrefix("name = \""), line.hasSuffix("\"") {
				name = String(line.dropFirst(8).dropLast())
			} else if line.hasPrefix("version = \""), line.hasSuffix("\""), let held = name {
				found.append(held + "@" + String(line.dropFirst(11).dropLast()))
				name = nil
			}
		}
		return found
	}

	static func pnpm(_ all: [String]) -> [String] {
		guard let start = all.firstIndex(where: { $0.hasPrefix("packages:") }) else { return [] }
		var found: [String] = []
		for line in all[(start + 1)...] {
			if !line.hasPrefix(" "), !line.trimmingCharacters(in: .whitespaces).isEmpty { break }
			if let item = parts(pnpmLine, line) { found.append(item[1] + "@" + item[2]) }
		}
		return found
	}

	static func yarn(_ all: [String]) -> [String] {
		var found: [String] = []
		var name: String?
		for line in all {
			if !line.hasPrefix(" "), line.hasSuffix(":"), line.contains("@") {
				let first = (line.dropLast().components(separatedBy: ",").first ?? "").trimmingCharacters(in: CharacterSet(charactersIn: " \""))
				name = first.lastIndex(of: "@").flatMap { $0 > first.startIndex ? String(first[..<$0]) : nil }
			} else if line.trimmingCharacters(in: .whitespaces).hasPrefix("version \""), let held = name, line.hasSuffix("\"") {
				found.append(held + "@" + String(line.trimmingCharacters(in: .whitespaces).dropFirst(9).dropLast()))
				name = nil
			}
		}
		return found
	}

	static func lockfile(_ all: [String]) -> [String] {
		let text = all.joined(separator: "\n")
		let head = String(text.prefix(512))
		let kind: String
		let found: [String]
		if head.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{"), text.contains("\"lockfileVersion\"") {
			(kind, found) = ("package-lock.json", npm(text))
		} else if text.contains("[[package]]") {
			(kind, found) = ("Cargo.lock", cargo(all))
		} else if head.contains("lockfileVersion:") {
			(kind, found) = ("pnpm-lock.yaml", pnpm(all))
		} else if head.contains("yarn lockfile v1") {
			(kind, found) = ("yarn.lock", yarn(all))
		} else {
			return all
		}
		let sorted = Array(Set(found)).sorted()
		let summary = ["\(kind): \(sorted.count) packages"] + sorted
		return !sorted.isEmpty && summary.joined(separator: "\n").utf8.count < text.utf8.count ? summary : all
	}

	static func fit(_ text: String, _ budget: Int) -> String {
		let all = lines(text)
		var head: [String] = []
		var used = 0
		for line in all {
			if used + line.utf8.count + 1 > budget * 2 / 3 { break }
			used += line.utf8.count + 1
			head.append(line)
		}
		var tail: [String] = []
		var spent = 0
		for line in all[head.count...].reversed() {
			if spent + line.utf8.count + 1 > budget / 3 { break }
			spent += line.utf8.count + 1
			tail.append(line)
		}
		let gap = all.count - head.count - tail.count
		return head.joined(separator: "\n") + (gap > 0 ? "\n  ... \(gap) lines elided\n" : "\n") + tail.reversed().joined(separator: "\n")
	}

	static func fnv(_ text: String) -> String {
		var hash: UInt64 = 0xcbf29ce484222325
		for byte in text.utf8 {
			hash ^= UInt64(byte)
			hash = hash &* 0x100000001b3
		}
		return String(hash, radix: 16)
	}

	static func keep(_ text: String) -> String {
		let id = "c-" + fnv(text)
		try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		Base.write(dir + "/" + id, text)
		return id
	}

	static func ledger(_ kind: String, _ before: Int, _ after: Int, _ id: String) {
		let line = Base.text(["kind": kind, "before": before, "after": after, "id": id, "at": Int(Base.now)] as Json) + "\n"
		let path = dir + "/ledger.jsonl"
		try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		if let handle = FileHandle(forWritingAtPath: path) {
			handle.seekToEndOfFile()
			handle.write(Data(line.utf8))
			handle.closeFile()
		} else {
			Base.write(path, line)
		}
	}

	static func shrink(_ command: String, _ raw: String) -> String {
		let before = raw.utf8.count
		guard before >= budgets["bash"]! else { return raw }
		let kind = family(command) ?? detect(String(raw.prefix(400)))
		var out = squeeze(kind, raw)
		while out.hasSuffix("\n") { out.removeLast() }
		let after = out.utf8.count
		guard after > 0, after <= before * 3 / 4 else { return raw }
		let id = keep(raw)
		ledger(kind, before, after, id)
		return out + "\n[compressed \(kind): \(before) to \(after) bytes, \(100 - after * 100 / before)% off. The whole output is at slybar compress get \(id)]\n"
	}

	static func response(_ value: Any?) -> String {
		if let text = value as? String { return text }
		guard let all = value as? Json else { return "" }
		return (all["file"] as? Json)?["content"] as? String ?? all["result"] as? String ?? all["content"] as? String ?? all["output"] as? String ?? ""
	}

	static func offload(_ tool: String, _ value: Any?) -> String? {
		let kind = tool.lowercased()
		let text = response(value)
		guard let limit = budgets[kind], text.utf8.count > limit, !text.contains("slybar compress get") else { return nil }
		let summary = fit(text, limit)
		guard summary.utf8.count <= text.utf8.count * 3 / 4 else { return nil }
		let id = keep(text)
		ledger(kind, text.utf8.count, summary.utf8.count, id)
		return summary + "\n[offloaded \(kind): \(text.utf8.count) to \(summary.utf8.count) bytes. The whole output is at slybar compress get \(id)\(kind == "read" ? "; a Read with offset and limit reaches any part" : "")]\n"
	}

	static func wrap(_ command: String) -> Int32 {
		let task = Process()
		let out = Pipe()
		task.executableURL = URL(fileURLWithPath: "/bin/bash")
		task.arguments = ["-c", command]
		task.standardOutput = out
		task.standardError = out
		do {
			try task.run()
		} catch {
			return Base.fail("slybar compress: /bin/bash could not start", 127)
		}
		let data = out.fileHandleForReading.readDataToEndOfFile()
		task.waitUntilExit()
		FileHandle.standardOutput.write(Data(shrink(command, String(decoding: data, as: UTF8.self)).utf8))
		return task.terminationReason == .uncaughtSignal ? 128 + task.terminationStatus : task.terminationStatus
	}

	static func get(_ id: String) -> Int32 {
		guard !id.isEmpty, !id.hasPrefix("."), !id.contains("/"), FileManager.default.fileExists(atPath: dir + "/" + id) else { return Base.fail("no kept output \(id)") }
		FileHandle.standardOutput.write(Data(Base.read(dir + "/" + id).utf8))
		return 0
	}

	static func off(_ before: Int, _ after: Int) -> Int {
		before > 0 ? (before - after) * 100 / before : 0
	}

	static func stats() -> Int32 {
		let kept = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasPrefix("c-") }
		let bytes = kept.reduce(0) { $0 + (((try? FileManager.default.attributesOfItem(atPath: dir + "/" + $1))?[.size] as? Int) ?? 0) }
		Base.say("kept \(kept.count) outputs, \((bytes + 1023) / 1024)k bytes")
		var kinds: [String: (Int, Int, Int)] = [:]
		for line in Base.read(dir + "/ledger.jsonl").split(separator: "\n") {
			guard let row = Base.parse(String(line)) else { continue }
			let kind = row["kind"] as? String ?? "?"
			let was = kinds[kind] ?? (0, 0, 0)
			kinds[kind] = (was.0 + 1, was.1 + (row["before"] as? Int ?? 0), was.2 + (row["after"] as? Int ?? 0))
		}
		var rows = kinds.sorted(by: { $0.key < $1.key }).map { ($0.key, $0.value.0, $0.value.1, $0.value.2) }
		if !rows.isEmpty { rows.append(("total", rows.reduce(0) { $0 + $1.1 }, rows.reduce(0) { $0 + $1.2 }, rows.reduce(0) { $0 + $1.3 })) }
		for (kind, count, before, after) in rows {
			Base.say("  \(kind.padding(toLength: 10, withPad: " ", startingAt: 0)) \(count) outputs, \(before) to \(after) bytes, \(off(before, after))% off, ~\((before - after) / 4) tokens saved")
		}
		return 0
	}

	static func cutting(_ name: String, _ raws: [String]) -> (before: Int, after: Int) {
		raws.reduce((0, 0)) { held, raw in
			let size = raw.utf8.count
			var out = squeeze(name, raw)
			while out.hasSuffix("\n") { out.removeLast() }
			return (held.0 + size, held.1 + (out.isEmpty ? size : out.utf8.count))
		}
	}

	static func check() -> Int32 {
		var kept: [String: Set<String>] = [:]
		for line in Base.read(dir + "/ledger.jsonl").split(separator: "\n") {
			guard let row = Base.parse(String(line)), let kind = row["kind"] as? String, let id = row["id"] as? String, id.hasPrefix("c-"), !id.contains("/") else { continue }
			kept[kind, default: []].insert(id)
		}
		var weak = 0
		for chain in chains {
			let name = chain.name.padding(toLength: 10, withPad: " ", startingAt: 0)
			let unknown = chain.steps.map(\.name).filter { steps[$0] == nil }
			let raws = (kept[chain.name] ?? []).sorted().filter { FileManager.default.fileExists(atPath: dir + "/" + $0) }.map { Base.read(dir + "/" + $0) }
			if !unknown.isEmpty {
				weak += 1
				Base.say("  \(name) unknown step \(unknown.joined(separator: ", "))")
				continue
			}
			guard !raws.isEmpty else {
				Base.say("  \(name) no kept outputs")
				continue
			}
			let (before, after) = cutting(chain.name, raws)
			let cut = off(before, after)
			weak += cut < floor ? 1 : 0
			Base.say("  \(name) \(raws.count) outputs, \(before) to \(after) bytes, \(cut)% off" + (cut < floor ? ", under \(floor)%" : ""))
		}
		return weak > 0 ? 1 : 0
	}

	static func saving(_ tool: String, _ what: String, _ body: String) -> (key: String, after: Int, already: Bool)? {
		let size = body.utf8.count
		switch tool {
		case "Bash":
			guard size > budgets["bash"]! else { return nil }
			guard let kind = family(what) else { return ("bash, no family", size, false) }
			if body.contains("slybar compress get") { return ("bash " + kind, size, true) }
			let after = squeeze(kind, body).utf8.count
			return ("bash " + kind, after == 0 || after > size * 3 / 4 ? size : after, false)
		case "Read", "WebFetch":
			let limit = budgets[tool.lowercased()]!
			guard size > limit else { return nil }
			if body.contains("slybar compress get") { return (tool.lowercased(), size, true) }
			return (tool.lowercased(), fit(body, limit).utf8.count, false)
		default:
			return nil
		}
	}

	static func scan(_ path: String, _ into: inout [String: (calls: Int, bytes: Int, saved: Int, already: Int)]) {
		guard let data = FileManager.default.contents(atPath: path) else { return }
		var uses: [String: (String, String)] = [:]
		for slice in data.split(separator: UInt8(ascii: "\n")) {
			guard slice.count > 40 else { continue }
			let line = String(decoding: slice, as: UTF8.self)
			guard line.contains("\"tool_use\"") || line.contains("\"tool_result\""),
				let row = (try? JSONSerialization.jsonObject(with: Data(slice))) as? Json,
				let content = (row["message"] as? Json)?["content"] as? [Json] else { continue }
			for part in content {
				switch part["type"] as? String {
				case "tool_use":
					let name = part["name"] as? String ?? ""
					guard ["Bash", "Read", "WebFetch"].contains(name), let id = part["id"] as? String else { continue }
					let input = part["input"] as? Json ?? [:]
					uses[id] = (name, input["command"] as? String ?? input["file_path"] as? String ?? input["url"] as? String ?? "")
				case "tool_result":
					guard let id = part["tool_use_id"] as? String, let (tool, what) = uses[id] else { continue }
					let body = part["content"] as? String ?? (part["content"] as? [Json] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
					guard let found = saving(tool, what, body) else { continue }
					var held = into[found.key] ?? (0, 0, 0, 0)
					if found.already {
						held.already += 1
					} else {
						held.calls += 1
						held.bytes += body.utf8.count
						held.saved += body.utf8.count - found.after
					}
					into[found.key] = held
				default:
					continue
				}
			}
		}
	}

	static func human(_ n: Int) -> String {
		n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1e6) : n >= 1000 ? "\(n / 1000)k" : "\(n)"
	}

	static func discover(_ args: [String]) -> Int32 {
		var rest = args
		var days = 30.0
		if let at = rest.firstIndex(of: "--since"), at + 1 < rest.count {
			days = Double(rest[at + 1]) ?? days
			rest.removeSubrange(at...at + 1)
		}
		let here = Memory.root(FileManager.default.currentDirectoryPath) ?? FileManager.default.currentDirectoryPath
		let folder = rest.first ?? Base.claude + "/projects/" + String(here.map { $0.isLetter || $0.isNumber ? $0 : "-" })
		let from = Base.now - days * 86400
		let files = (FileManager.default.enumerator(atPath: folder)?.allObjects as? [String] ?? []).filter { $0.hasSuffix(".jsonl") }.map { folder + "/" + $0 }.filter { Base.modified($0) >= from }
		guard !files.isEmpty else { return Base.fail("no transcripts in the last \(Int(days)) days under \(folder)") }
		let lock = NSLock()
		var seen: [String: (calls: Int, bytes: Int, saved: Int, already: Int)] = [:]
		DispatchQueue.concurrentPerform(iterations: files.count) { at in
			var part: [String: (calls: Int, bytes: Int, saved: Int, already: Int)] = [:]
			scan(files[at], &part)
			lock.lock()
			for (key, m) in part {
				let held = seen[key] ?? (0, 0, 0, 0)
				seen[key] = (held.calls + m.calls, held.bytes + m.bytes, held.saved + m.saved, held.already + m.already)
			}
			lock.unlock()
		}
		let rows = seen.sorted { $0.value.saved != $1.value.saved ? $0.value.saved > $1.value.saved : $0.key < $1.key }
		let calls = rows.reduce(0) { $0 + $1.value.calls }
		let already = rows.reduce(0) { $0 + $1.value.already }
		let saved = rows.reduce(0) { $0 + $1.value.saved }
		let bytes = rows.reduce(0) { $0 + $1.value.bytes }
		Base.say("\(files.count) transcripts in \(Int(days)) days, \(calls) outputs over budget were not compressed, \(already) were\n")
		Base.say("family".padding(toLength: 34, withPad: " ", startingAt: 0) + "  calls     bytes  ~tokens saved")
		for (key, m) in rows.prefix(40) {
			let name = clip(key, 33).padding(toLength: 34, withPad: " ", startingAt: 0)
			Base.say(name + String(repeating: " ", count: max(0, 7 - "\(m.calls)".count)) + "\(m.calls)" + String(repeating: " ", count: max(0, 10 - human(m.bytes).count)) + human(m.bytes) + String(repeating: " ", count: max(0, 15 - human(m.saved / 4).count)) + human(m.saved / 4))
		}
		Base.say("\ntotal \(human(bytes)) bytes over budget, ~\(human(saved / 4)) tokens would have been saved")
		return 0
	}

	static func run(_ args: [String]) -> Int32 {
		switch args.first {
		case "wrap":
			let rest = Array(args.dropFirst())
			let words = rest.first == "--" ? Array(rest.dropFirst()) : rest
			guard !words.isEmpty else { return Base.fail(usage, 2) }
			return wrap(words.joined(separator: " "))
		case "get": return args.count > 1 ? get(args[1]) : Base.fail(usage, 2)
		case "stats": return stats()
		case "check": return check()
		case "discover": return discover(Array(args.dropFirst()))
		default: return Base.fail(usage, 2)
		}
	}
}

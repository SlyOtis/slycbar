import Foundation
import Kit
import Store

enum Docs {
	static let atx = try? NSRegularExpression(pattern: "^ {0,3}(#{1,6})(?:[ \\t]+(.*?))?(?:[ \\t]+#+)?[ \\t]*$")
	static let underline = try? NSRegularExpression(pattern: "^ {0,3}(=+|-+)[ \\t]*$")
	static let block = try? NSRegularExpression(pattern: "^( {4,}|\\t|>|\\||<|[-*+]\\s|\\d+[.)]\\s)")
	static let spans = try? NSRegularExpression(pattern: "`([^`\\n]+)`|\\]\\(([^)\\s]+)")
	static let located = try? NSRegularExpression(pattern: ":\\d+(-\\d+)?$")
	static let pathy = try? NSRegularExpression(pattern: "^[A-Za-z0-9_@+./-]+$")
	static let named = try? NSRegularExpression(pattern: "^[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)*(\\(\\))?$")
	static let coded = try? NSRegularExpression(pattern: "[a-z][A-Z]|_|\\.|\\(\\)$")
	static let suffixed = try? NSRegularExpression(pattern: "\\.[A-Za-z0-9]{1,6}$")

	static func matches(_ regex: NSRegularExpression?, _ text: String) -> Bool {
		regex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
	}

	static func group(_ match: NSTextCheckingResult, _ at: Int, _ text: String) -> String? {
		Range(match.range(at: at), in: text).map { String(text[$0]) }
	}

	static func scan(_ text: String) -> [(line: Int, text: String, code: Bool)] {
		var out: [(line: Int, text: String, code: Bool)] = []
		var open: (mark: Character, size: Int)?
		var front = false
		for (at, raw) in text.components(separatedBy: "\n").enumerated() {
			let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
			if at == 0, line == "---" {
				front = true
				out.append((1, line, true))
				continue
			}
			if front {
				if line == "---" || line == "..." { front = false }
				out.append((at + 1, line, true))
				continue
			}
			let lead = line.prefix { $0 == " " }.count
			let rest = line.dropFirst(lead)
			let mark = rest.first
			let size = mark == nil ? 0 : rest.prefix { $0 == mark }.count
			if let fence = open {
				if lead <= 3, mark == fence.mark, size >= fence.size, rest.dropFirst(size).allSatisfy({ $0 == " " || $0 == "\t" }) { open = nil }
				out.append((at + 1, line, true))
				continue
			}
			if lead <= 3, mark == "`" || mark == "~", size >= 3, let mark {
				open = (mark, size)
				out.append((at + 1, line, true))
				continue
			}
			out.append((at + 1, line, false))
		}
		return out
	}

	static func headings(_ text: String) -> [(level: Int, line: Int, text: String)] {
		var found: [(level: Int, line: Int, text: String)] = []
		var previous: (line: Int, text: String)?
		for entry in scan(text) {
			let line = entry.text
			if entry.code {
				previous = nil
			} else if let match = atx?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) {
				found.append((group(match, 1, line)?.count ?? 1, entry.line, group(match, 2, line) ?? ""))
				previous = nil
			} else if let match = underline?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)), let before = previous {
				found.append((group(match, 1, line)?.hasPrefix("=") == true ? 1 : 2, before.line, before.text))
				previous = nil
			} else if line.trimmingCharacters(in: .whitespaces).isEmpty || matches(block, line) {
				previous = nil
			} else {
				previous = (entry.line, line.trimmingCharacters(in: .whitespaces))
			}
		}
		return found
	}

	static func toc(_ args: [String], _ here: String) -> Int32 {
		let (named, rest) = Memory.options(args)
		guard let given = rest.first else { return Base.fail(Index.usage, 2) }
		guard let data = FileManager.default.contents(atPath: given.hasPrefix("/") ? given : here + "/" + given) else { return Base.fail("index: cannot read \(given)", 1) }
		let found = headings(String(decoding: data, as: UTF8.self))
		if named["json"] != nil {
			Base.say(Base.text(["file": given, "headings": found.map { ["level": $0.level, "line": $0.line, "text": $0.text] as Json }] as Json))
			return 0
		}
		for heading in found {
			Base.say("\(heading.level)\t\(heading.line)\t\(heading.text)")
		}
		return 0
	}

	static func generated(_ args: [String], _ root: String, _ here: String) -> Int32 {
		let (named, rest) = Memory.options(args)
		guard let (store, project) = Index.opened(root) else { return 1 }
		let given = rest.map { path -> String in
			let absolute = path.hasPrefix("/") ? path : here + "/" + path
			return Resolver.normal(absolute.hasPrefix(root + "/") ? String(absolute.dropFirst(root.count + 1)) : path) ?? path
		}
		var found = store.rows("SELECT path, generated FROM files WHERE project_id = ? AND generated != '' ORDER BY path", [project])
		if !given.isEmpty { found = found.filter { row in given.contains { row.text(0) == $0 || row.text(0).hasPrefix($0 + "/") } } }
		if named["json"] != nil {
			Base.say(Base.text(["generated": found.map { ["path": $0.text(0), "marker": $0.text(1)] as Json }] as Json))
			return 0
		}
		Base.say("generated \(found.count)")
		for row in found {
			Base.say("  \(row.text(0))\t\(row.text(1))")
		}
		return 0
	}

	static func references(_ text: String) -> [(line: Int, token: String, link: Bool)] {
		var found: [(line: Int, token: String, link: Bool)] = []
		for entry in scan(text) where !entry.code {
			let line = entry.text
			for match in spans?.matches(in: line, range: NSRange(line.startIndex..., in: line)) ?? [] {
				let link = match.range(at: 1).location == NSNotFound
				guard var token = group(match, link ? 2 : 1, line)?.trimmingCharacters(in: .whitespaces) else { continue }
				if link {
					token = String(token.prefix { $0 != "#" })
					guard !token.contains("://"), !token.hasPrefix("mailto:") else { continue }
				}
				if let at = located?.firstMatch(in: token, range: NSRange(token.startIndex..., in: token)), let range = Range(at.range, in: token) { token.removeSubrange(range) }
				if !token.isEmpty { found.append((entry.line, token, link)) }
			}
		}
		return found
	}

	static func state(_ store: Store, _ project: Int, _ root: String, _ kind: String, _ target: String) -> String? {
		if kind == "path" {
			var folder: ObjCBool = false
			guard FileManager.default.fileExists(atPath: root + "/" + target, isDirectory: &folder) else { return nil }
			if folder.boolValue { return "dir:" + Index.digest(Data(((try? FileManager.default.contentsOfDirectory(atPath: root + "/" + target)) ?? []).sorted().joined(separator: "\n").utf8)) }
			if Parse.document(target) { return "doc" }
			return FileManager.default.contents(atPath: root + "/" + target).map { Index.digest($0) }
		}
		let (name, container) = History.target(target)
		let defs = store.rows("SELECT f.path, s.signature FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.name = ? AND s.kind IN (\(Index.named)) AND (CAST(? AS text) IS NULL OR s.container = ?)", [project, name, container, container]).map { $0.text(0) + " " + $0.text(1) }.sorted()
		return defs.isEmpty ? nil : Index.digest(Data(defs.joined(separator: "\n").utf8))
	}

	static func baseline(_ root: String) -> Int32 {
		guard let (store, project) = Index.opened(root) else { return 1 }
		let docs = store.rows("SELECT path FROM files WHERE project_id = ? AND language = 'markdown' ORDER BY path", [project]).map { $0.text(0) }
		let stamp = Tasks.stamp()
		var rows: [[Any?]] = []
		for doc in docs {
			guard let data = FileManager.default.contents(atPath: root + "/" + doc) else { continue }
			var seen: Set<String> = []
			for ref in references(String(decoding: data, as: UTF8.self)) {
				var claim: (kind: String, target: String, state: String)?
				let base = Index.dir(doc)
				let local = ref.token.hasPrefix("/") ? [String(ref.token.dropFirst())] : [base == "." ? ref.token : base + "/" + ref.token, ref.token]
				if ref.link || (matches(pathy, ref.token) && (ref.token.contains("/") || matches(suffixed, ref.token))) {
					for candidate in local {
						if let target = Resolver.normal(candidate), !target.isEmpty, let state = state(store, project, root, "path", target) {
							claim = ("path", target, state)
							break
						}
					}
				}
				if claim == nil, !ref.link, matches(named, ref.token), matches(coded, ref.token), Parse.language(ref.token) == nil, !Parse.document(ref.token) {
					let target = ref.token.hasSuffix("()") ? String(ref.token.dropLast(2)) : ref.token
					if (target.components(separatedBy: ".").last ?? "").utf8.count >= 3, let state = state(store, project, root, "symbol", target) { claim = ("symbol", target, state) }
				}
				if let claim, seen.insert(claim.kind + " " + claim.target).inserted { rows.append([project, doc, ref.line, claim.kind, claim.target, claim.state, stamp]) }
			}
		}
		store.transaction {
			store.exec("DELETE FROM doc_baselines WHERE project_id = ?", [project])
			store.many("INSERT INTO doc_baselines (project_id, doc, line, kind, target, state, at) VALUES (?, ?, ?, ?, ?, ?, ?)", rows)
		}
		Base.say("baseline: \(rows.count) references in \(Set(rows.map { $0[1] as? String ?? "" }).count) docs of \(docs.count)")
		return 0
	}

	static func stale(_ store: Store, _ project: Int, _ root: String) -> (total: Int, since: String, found: [Row]) {
		let present = Set(store.rows("SELECT path FROM files WHERE project_id = ? AND language = 'markdown'", [project]).map { $0.text(0) })
		let all = store.rows("SELECT doc, line, kind, target, state, at FROM doc_baselines WHERE project_id = ? ORDER BY doc, line", [project]).filter { present.contains($0.text(0)) }
		var found: [Row] = []
		for row in all {
			let now = state(store, project, root, row.text(2), row.text(3))
			if now == nil { found.append(row + ["gone"]) } else if now != row.text(4) { found.append(row + ["changed"]) }
		}
		return (all.count, all.first?.text(5) ?? "", found)
	}

	static func drift(_ args: [String], _ root: String) -> Int32 {
		let (named, _) = Memory.options(args)
		guard let (store, project) = Index.opened(root) else { return 1 }
		let drifted = stale(store, project, root)
		guard drifted.total > 0 else { return Base.fail("index: no baseline of \(root), run slybar index baseline", 1) }
		if named["json"] != nil {
			Base.say(Base.text(["baseline": drifted.since, "references": drifted.total, "drift": drifted.found.map { ["doc": $0.text(0), "line": $0.int(1), "kind": $0.text(2), "target": $0.text(3), "change": $0.text(6)] as Json }] as Json))
			return 0
		}
		Base.say("drift \(drifted.found.count) of \(drifted.total) references since \(drifted.since)")
		for row in drifted.found {
			Base.say("  \(row.text(0)):\(row.int(1))\t\(row.text(2))\t\(row.text(3))\t\(row.text(6))")
		}
		return 0
	}
}

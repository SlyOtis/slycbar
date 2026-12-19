import Foundation
import Kit
import Store

enum Trail {
	static let sources = Set(Parse.extensions.values)

	struct Piece {
		var text: String
		var line: Int
		var end: Int
		var from: Int
		var to: Int
	}

	static func tokens(_ source: [UInt8], _ language: String) -> [Piece] {
		let slash = ["go", "ts", "js", "vue", "svelte", "swift", "rust"].contains(language)
		let dash = language == "sql"
		let hash = language == "shell"
		let html = language == "vue" || language == "svelte"
		let multi = language == "shell" || language == "sql"
		let count = source.count
		var out: [Piece] = []
		var line = 1
		var at = 0
		func peek(_ offset: Int) -> UInt8 {
			at + offset < count ? source[at + offset] : 0
		}
		func digit(_ byte: UInt8) -> Bool {
			byte >= 48 && byte <= 57
		}
		func word(_ byte: UInt8) -> Bool {
			byte == 95 || byte == 36 || byte >= 128 || digit(byte) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
		}
		while at < count {
			let byte = source[at]
			if byte == 10 {
				line += 1
				at += 1
				continue
			}
			if byte <= 32 {
				at += 1
				continue
			}
			let next = peek(1)
			if (slash && byte == 47 && next == 47) || (dash && byte == 45 && next == 45) || (hash && byte == 35 && (at == 0 || source[at - 1] <= 32)) {
				while at < count, source[at] != 10 { at += 1 }
				continue
			}
			if byte == 47, next == 42, !hash {
				at += 2
				while at < count, !(source[at] == 42 && peek(1) == 47) {
					if source[at] == 10 { line += 1 }
					at += 1
				}
				at = min(at + 2, count)
				continue
			}
			if html, byte == 60, next == 33, peek(2) == 45, peek(3) == 45 {
				at += 4
				while at < count, !(source[at] == 45 && peek(1) == 45 && peek(2) == 62) {
					if source[at] == 10 { line += 1 }
					at += 1
				}
				at = min(at + 3, count)
				continue
			}
			let begin = at
			let first = line
			if byte == 34 || byte == 96 || (byte == 39 && language != "swift" && language != "rust") {
				if byte == 34, next == 34, peek(2) == 34, language == "swift" {
					at += 3
					while at < count, !(source[at] == 34 && peek(1) == 34 && peek(2) == 34) {
						if source[at] == 92 { at += 1 }
						if at < count, source[at] == 10 { line += 1 }
						at += 1
					}
					at = min(at + 3, count)
				} else {
					let escapes = !(language == "sql" || (language == "shell" && byte == 39))
					let stops = !(multi || byte == 96)
					at += 1
					while at < count {
						let c = source[at]
						if escapes, c == 92 {
							if peek(1) == 10 { line += 1 }
							at += 2
							continue
						}
						if c == 10 {
							if stops { break }
							line += 1
						}
						at += 1
						if c == byte { break }
					}
					at = min(at, count)
				}
			} else if byte == 39, language == "rust" {
				var close = at + 1
				if next == 92 {
					close = at + 3
					while close < count, source[close] != 39, source[close] != 10 { close += 1 }
				} else {
					close += 1
					while close < count, source[close] & 0xC0 == 0x80 { close += 1 }
				}
				at = close < count && source[close] == 39 ? close + 1 : at + 1
			} else if byte == 39 {
				at += 1
			} else if digit(byte) {
				at += 1
				while at < count, word(source[at]) || (source[at] == 46 && digit(peek(1))) { at += 1 }
			} else if word(byte) {
				while at < count, word(source[at]) { at += 1 }
			} else {
				at += 1
			}
			out.append(Piece(text: String(decoding: source[begin..<at], as: UTF8.self), line: first, end: line, from: begin, to: at))
		}
		return out
	}

	@discardableResult
	static func recur(_ store: Store, _ project: Int, _ root: String, min: Int = 40) -> (files: Int, tokens: Int, found: Int) {
		var names: [String] = []
		var intern: [String: Int32] = [:]
		var ids: [Int32] = [-1]
		var lines: [Int32] = [0]
		var ends: [Int32] = [0]
		var froms: [Int32] = [0]
		var tos: [Int32] = [0]
		var owner: [Int32] = [-1]
		var paths: [String] = []
		for row in store.rows("SELECT path, language FROM files WHERE project_id = ? ORDER BY path", [project]) where sources.contains(row.text(1)) {
			guard let data = FileManager.default.contents(atPath: root + "/" + row.text(0)) else { continue }
			let pieces = tokens([UInt8](data), row.text(1))
			guard !pieces.isEmpty else { continue }
			for piece in pieces {
				let id: Int32
				if let known = intern[piece.text] {
					id = known
				} else {
					id = Int32(names.count)
					names.append(piece.text)
					intern[piece.text] = id
				}
				ids.append(id)
				lines.append(Int32(piece.line))
				ends.append(Int32(piece.end))
				froms.append(Int32(piece.from))
				tos.append(Int32(piece.to))
				owner.append(Int32(paths.count))
			}
			paths.append(row.text(0))
			ids.append(-Int32(paths.count) - 1)
			lines.append(0)
			ends.append(0)
			froms.append(0)
			tos.append(0)
			owner.append(-1)
		}
		let total = ids.count
		var runs: [(hash: String, tokens: Int, sample: String, places: [(path: String, line: Int, end: Int)])] = []
		if total >= min + 2 {
			var sentinels = [Int32](repeating: 0, count: total + 1)
			for at in 0..<total { sentinels[at + 1] = sentinels[at] + (ids[at] < 0 ? 1 : 0) }
			let base: UInt64 = 0x100000001B3
			var power: UInt64 = 1
			for _ in 1..<min { power = power &* base }
			func value(_ at: Int) -> UInt64 {
				UInt64(bitPattern: Int64(ids[at])) &+ 0x9E3779B97F4A7C15
			}
			var pairs: [(hash: UInt64, at: Int32)] = []
			var hash: UInt64 = 0
			for at in 0..<min { hash = hash &* base &+ value(at) }
			var at = 0
			while true {
				if sentinels[at + min] == sentinels[at] { pairs.append((hash, Int32(at))) }
				if at + min >= total { break }
				hash = (hash &- value(at) &* power) &* base &+ value(at + min)
				at += 1
			}
			pairs.sort { $0.hash != $1.hash ? $0.hash < $1.hash : $0.at < $1.at }
			var found: [(at: [Int32], length: Int)] = []
			func extend(_ set: [Int32], _ start: Int) {
				var length = start
				while true {
					var parts: [Int32: [Int32]] = [:]
					var order: [Int32] = []
					for at in set {
						let next = ids[Int(at) + length]
						if parts[next] == nil { order.append(next) }
						parts[next, default: []].append(at)
					}
					if parts.count == 1, let only = order.first, only >= 0 {
						length += 1
						continue
					}
					found.append((set, length))
					for next in order where next >= 0 {
						let part = parts[next] ?? []
						guard part.count >= 2, Set(part.map { ids[Int($0) - 1] }).count >= 2 else { continue }
						extend(part, length + 1)
					}
					return
				}
			}
			var lo = 0
			while lo < pairs.count {
				var hi = lo + 1
				while hi < pairs.count, pairs[hi].hash == pairs[lo].hash { hi += 1 }
				let group = lo..<hi
				lo = hi
				guard group.count >= 2 else { continue }
				let head = Int(pairs[group.lowerBound].at)
				let members = pairs[group].map(\.at).filter { at in (0..<min).allSatisfy { ids[Int(at) + $0] == ids[head + $0] } }
				guard members.count >= 2, Set(members.map { ids[Int($0) - 1] }).count >= 2 else { continue }
				extend(members, min)
			}
			var held: [Int32: [UInt8]] = [:]
			for (set, length) in found {
				var kept: [Int32] = []
				var edge = 0
				for at in set where Int(at) >= edge {
					kept.append(at)
					edge = Int(at) + length
				}
				guard kept.count >= 2, let first = kept.first else { continue }
				let text = (0..<length).map { names[Int(ids[Int(first) + $0])] }.joined(separator: "\u{1}")
				let file = owner[Int(first)]
				if held[file] == nil { held[file] = [UInt8](FileManager.default.contents(atPath: root + "/" + paths[Int(file)]) ?? Data()) }
				let source = held[file] ?? []
				let cut = String(decoding: source[Int(froms[Int(first)])..<Int(tos[Int(first) + length - 1])], as: UTF8.self)
				let sample = String(cut.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ").prefix(200))
				runs.append((Index.digest(Data(text.utf8)), length, sample, kept.map { (paths[Int(owner[Int($0)])], Int(lines[Int($0)]), Int(ends[Int($0) + length - 1])) }))
			}
		}
		store.transaction {
			store.exec("DELETE FROM recurrence_uses WHERE project_id = ?", [project])
			store.many("INSERT INTO recurrences (hash, tokens, count, sample) VALUES (?, ?, ?, ?) ON CONFLICT (hash) DO UPDATE SET tokens = excluded.tokens, count = excluded.count, sample = excluded.sample", runs.map { [$0.hash, $0.tokens, $0.places.count, $0.sample] })
			let held = Dictionary(uniqueKeysWithValues: store.rows("SELECT hash, id FROM recurrences").map { ($0.text(0), $0.int(1)) })
			var uses: [[Any?]] = []
			for run in runs {
				for place in run.places { uses.append([held[run.hash], project, place.path, place.line, place.end]) }
			}
			store.many("INSERT INTO recurrence_uses (recurrence_id, project_id, path, line, end_line) VALUES (?, ?, ?, ?, ?) ON CONFLICT DO NOTHING", uses)
			store.exec("DELETE FROM recurrences WHERE id NOT IN (SELECT recurrence_id FROM recurrence_uses)")
			store.exec("UPDATE recurrences SET count = (SELECT count(*) FROM recurrence_uses u WHERE u.recurrence_id = recurrences.id)")
		}
		return (paths.count, ids.count - paths.count - 1, runs.count)
	}

	static func repeats(_ args: [String], _ root: String) -> Int32 {
		let (named, rest) = Memory.options(args)
		let window = Int(named["min"] ?? "") ?? 40
		let limit = Int(named["limit"] ?? "") ?? 20
		guard rest.isEmpty, window >= 2, limit >= 1 else { return Base.fail(Index.usage, 2) }
		guard let (store, project) = Index.opened(root) else { return 1 }
		let started = Date()
		let done = recur(store, project, root, min: window)
		let seconds = Date().timeIntervalSince(started)
		let listed = store.rows("SELECT r.id, r.tokens, r.count, r.sample FROM recurrences r WHERE r.id IN (SELECT recurrence_id FROM recurrence_uses WHERE project_id = ?1) ORDER BY r.tokens * r.count DESC, r.tokens DESC, r.id LIMIT ?2", [project, limit])
		if named["json"] == nil {
			Base.say("repeats: \(done.found) recurrences of at least \(window) tokens in \(done.files) files, \(done.tokens) tokens, in \(String(format: "%.2f", seconds))s")
		}
		for row in listed {
			let places = store.rows("SELECT path, line, end_line FROM recurrence_uses WHERE recurrence_id = ? AND project_id = ? ORDER BY path, line", [row.int(0), project])
			if named["json"] != nil {
				Base.say(Base.text(["tokens": row.int(1), "count": row.int(2), "sample": row.text(3), "places": places.map { ["path": $0.text(0), "line": $0.int(1), "end": $0.int(2)] as Json }] as Json))
				continue
			}
			Base.say("\(row.int(1)) tokens x \(row.int(2))\t\(row.text(3).prefix(80))")
			places.prefix(10).forEach { Base.say("  \($0.text(0)):\($0.int(1))-\($0.int(2))") }
			if places.count > 10 { Base.say("  \(places.count - 10) places more, --json lists all") }
		}
		return 0
	}

	struct Use {
		var tool: String
		var kind: String
		var target: String
		var rel: String
		var count = 0
		var from = ""
		var to = ""
	}

	struct Seen {
		var slug = ""
		var model = ""
		var from = ""
		var to = ""
		var total = 0
		var uses: [String: Use] = [:]
	}

	static func aim(_ name: String, _ input: Json, _ root: String) -> (kind: String, target: String, rel: String)? {
		func inside(_ path: String?) -> String? {
			guard let path, path.hasPrefix(root + "/") else { return nil }
			return String(path.dropFirst(root.count + 1))
		}
		switch name {
		case "Read", "Edit", "Write", "MultiEdit", "NotebookEdit":
			guard let path = inside(input["file_path"] as? String ?? input["notebook_path"] as? String) else { return nil }
			return ("file", path, name == "Read" ? "reads" : "edits")
		case "Grep", "Glob":
			guard let path = inside(input["path"] as? String) else { return nil }
			var folder: ObjCBool = false
			FileManager.default.fileExists(atPath: root + "/" + path, isDirectory: &folder)
			return (folder.boolValue ? "dir" : "file", path, "searches")
		case "Bash":
			var command = (input["command"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
			while command.hasPrefix("cd "), let cut = command.range(of: "&&") ?? command.range(of: ";") {
				command = command[cut.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
			}
			guard let word = command.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).first(where: { !$0.contains("=") }) else { return nil }
			let program = (String(word) as NSString).lastPathComponent
			return program.isEmpty || program.count > 40 ? nil : ("command", program, "runs")
		case "WebFetch":
			guard let host = (input["url"] as? String).flatMap({ URL(string: $0)?.host }) else { return nil }
			return ("external", host, "fetches")
		case "Skill":
			guard let skill = input["skill"] as? String, !skill.isEmpty else { return nil }
			return ("skill", skill, "invokes")
		case "Agent", "Task":
			return ("agent", input["subagent_type"] as? String ?? "general-purpose", "spawns")
		default:
			return nil
		}
	}

	static func calls(_ path: String, _ root: String) -> Seen {
		var seen = Seen()
		guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else { return seen }
		let marker = Array("\"tool_use\"".utf8)
		data.withUnsafeBytes { raw in
			guard let base = raw.baseAddress else { return }
			var start = 0
			while start < raw.count {
				let rest = raw.count - start
				let length = memchr(base + start, 10, rest).map { base.distance(to: UnsafeRawPointer($0)) - start } ?? rest
				let line = start
				start += length + 1
				guard length > 0, memmem(base + line, length, marker, marker.count) != nil else { continue }
				guard let entry = (try? JSONSerialization.jsonObject(with: Data(bytes: base + line, count: length))) as? Json, entry["type"] as? String == "assistant", let message = entry["message"] as? Json, let content = message["content"] as? [Json] else { continue }
				let at = entry["timestamp"] as? String ?? ""
				if seen.slug.isEmpty { seen.slug = entry["slug"] as? String ?? "" }
				if let model = message["model"] as? String, !model.isEmpty { seen.model = model }
				for part in content where part["type"] as? String == "tool_use" {
					let name = part["name"] as? String ?? ""
					guard !name.isEmpty else { continue }
					let aimed = aim(name, part["input"] as? Json ?? [:], root)
					let key = name + "\t" + (aimed?.kind ?? "") + "\t" + (aimed?.target ?? "")
					var use = seen.uses[key] ?? Use(tool: name, kind: aimed?.kind ?? "", target: aimed?.target ?? "", rel: aimed?.rel ?? "", from: at)
					use.count += 1
					use.to = at
					seen.uses[key] = use
					seen.total += 1
					if seen.from.isEmpty { seen.from = at }
					seen.to = at
				}
			}
		}
		return seen
	}

	static func transcript(_ session: String) -> String? {
		guard !session.isEmpty else { return nil }
		if FileManager.default.fileExists(atPath: session) { return session }
		return UUID(uuidString: session) != nil ? Memory.transcripts()[session] : Tasks.logs.first { $0.id == session }?.log
	}

	static func lookup(_ name: String, _ input: Json) -> String? {
		switch name {
		case "Read": return input["file_path"] as? String
		case "Grep", "Glob": return input["pattern"] as? String
		case "WebFetch": return input["url"] as? String
		case "WebSearch": return input["query"] as? String
		case "Skill": return input["skill"] as? String
		case "Bash":
			let command = input["command"] as? String ?? ""
			return command.range(of: "(^|[\\s;&|(])(slybar|slyed)\\s+(index|memory|graph)\\b", options: .regularExpression) == nil ? nil : String(command.prefix(500))
		default: return nil
		}
	}

	@discardableResult
	static func contexts(_ store: Store, _ project: Int, _ task: Int, graph: GraphStore? = Index.graph()) -> (rows: Int, tools: [String: Int], sessions: [String])? {
		let ran = (graph.map { Roles.runs($0, project) } ?? []).filter { $0.task == String(task) }.map(\.id)
		let session = Tasks.edges(project, task, "session", graph: graph).first ?? ""
		let read = (ran + (session.isEmpty || ran.contains(session) ? [] : [session])).compactMap { id in transcript(id).flatMap { path in (try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)).map { (id, path, $0) } } }
		guard let held = store.rows("SELECT status FROM tasks WHERE project_id = ? AND id = ?", [project, task]).first, !read.isEmpty else { return nil }
		let iso = ISO8601DateFormatter()
		let fine = ISO8601DateFormatter()
		fine.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		let from = store.rows("SELECT min(at) FROM task_revisions WHERE project_id = ? AND task_id = ? AND key = 'status' AND to_value = 'doing'", [project, task]).first.flatMap { $0.has(0) ? iso.date(from: $0.text(0)) : nil }
		let to = held.text(0) == "done" ? store.rows("SELECT max(at) FROM task_revisions WHERE project_id = ? AND task_id = ? AND key = 'status' AND to_value = 'done'", [project, task]).first.flatMap { $0.has(0) ? iso.date(from: $0.text(0)) : nil } : nil
		let marker = Array("\"tool_use\"".utf8)
		var rows: [[Any?]] = []
		var tools: [String: Int] = [:]
		for (session, path, data) in read {
			let bound = !ran.contains(session)
			data.withUnsafeBytes { raw in
				guard let base = raw.baseAddress else { return }
				var start = 0
				while start < raw.count {
					let rest = raw.count - start
					let length = memchr(base + start, 10, rest).map { base.distance(to: UnsafeRawPointer($0)) - start } ?? rest
					let line = start
					start += length + 1
					guard length > 0, memmem(base + line, length, marker, marker.count) != nil else { continue }
					guard let entry = (try? JSONSerialization.jsonObject(with: Data(bytes: base + line, count: length))) as? Json, entry["type"] as? String == "assistant", let content = (entry["message"] as? Json)?["content"] as? [Json] else { continue }
					let at = entry["timestamp"] as? String ?? ""
					if bound, let when = fine.date(from: at) ?? iso.date(from: at) {
						if let from, when < from { continue }
						if let to, when > to { continue }
					}
					for part in content where part["type"] as? String == "tool_use" {
						let name = part["name"] as? String ?? ""
						tools[name, default: 0] += 1
						guard let target = lookup(name, part["input"] as? Json ?? [:]), !target.isEmpty else { continue }
						rows.append([project, task, session, name, target, path, line, length, at.isEmpty ? Tasks.stamp() : at])
					}
				}
			}
		}
		store.transaction {
			store.exec("DELETE FROM task_contexts WHERE project_id = ? AND task_id = ?", [project, task])
			store.many("INSERT INTO task_contexts (project_id, task_id, session, tool, target, transcript, start, length, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", rows)
		}
		return (rows.count, tools, read.map(\.0))
	}

	@discardableResult
	static func solution(_ store: Store, _ project: Int, _ task: Int, graph: GraphStore? = Index.graph()) -> Int {
		let shas = store.rows("SELECT c.commit_sha FROM task_changes c WHERE c.project_id = ?1 AND c.task_id = ?2 AND NOT EXISTS (SELECT 1 FROM solutions s WHERE s.project_id = c.project_id AND s.task_id = c.task_id AND s.commit_sha = c.commit_sha) GROUP BY c.commit_sha ORDER BY min(c.at), min(c.id)", [project, task]).map { $0.text(0) }
		guard !shas.isEmpty else { return 0 }
		let called = contexts(store, project, task, graph: graph)?.tools ?? [:]
		let tools = called.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ",")
		let plan = store.rows("SELECT id FROM plans WHERE project_id = ? AND task_id = ? ORDER BY id DESC LIMIT 1", [project, task]).first?.int(0)
		let looked = store.rows("SELECT count(*) FROM task_contexts WHERE project_id = ? AND task_id = ?", [project, task]).first?.int(0) ?? 0
		store.many("INSERT INTO solutions (project_id, task_id, plan_id, commit_sha, contexts, tools, at) VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING", shas.map { [project, task, plan, $0, looked, tools, Tasks.stamp()] })
		return shas.count
	}

	static func lookups(_ args: [String]) -> Int32 {
		let (named, rest) = Memory.options(args)
		let shown = named["show"].map { Int($0) ?? 0 }
		guard rest.count == 1, shown == nil || shown ?? 0 >= 1 else { return Base.fail("usage: slyed tasks context <id> [--json] [--show <n>]", 2) }
		guard let file = Tasks.find(rest[0]), let store = Tasks.store() else { return Tasks.missing(rest[0]) }
		let task = Tasks.row(file)
		let project = Tasks.project
		if let shown {
			guard let held = store.rows("SELECT transcript, start, length FROM task_contexts WHERE project_id = ? AND task_id = ? ORDER BY id LIMIT 1 OFFSET ?", [project, task, shown - 1]).first else { return Base.fail("context: task \(rest[0]) holds no lookup \(shown), slyed tasks context \(rest[0]) lists them", 1) }
			guard let handle = FileHandle(forReadingAtPath: held.text(0)) else { return Base.fail("context: \(held.text(0)) is gone", 1) }
			defer { try? handle.close() }
			handle.seek(toFileOffset: UInt64(held.int(1)))
			Base.say(String(decoding: handle.readData(ofLength: held.int(2)), as: UTF8.self))
			return 0
		}
		let read = contexts(store, project, task)
		let all = store.rows("SELECT tool, target, transcript, start, length, at, session FROM task_contexts WHERE project_id = ? AND task_id = ? ORDER BY id", [project, task])
		guard !all.isEmpty else {
			Base.say("task \(rest[0]): no lookups" + (read == nil ? ", no transcript for its session" : ""))
			return 3
		}
		if named["json"] != nil {
			Base.say(Base.text(["task": task, "sessions": read?.sessions ?? [], "lookups": all.enumerated().map { ["n": $0.offset + 1, "session": $0.element.text(6), "tool": $0.element.text(0), "target": $0.element.text(1), "transcript": $0.element.text(2), "start": $0.element.int(3), "length": $0.element.int(4), "at": $0.element.text(5)] as Json }] as Json))
			return 0
		}
		var grouped: [String: [(n: Int, row: Row)]] = [:]
		for (at, row) in all.enumerated() { grouped[row.text(0), default: []].append((at + 1, row)) }
		Base.say("task \(rest[0]): \(all.count) lookups from sessions \((read?.sessions ?? []).joined(separator: ", "))")
		for tool in grouped.keys.sorted(by: { (grouped[$0]?.count ?? 0) != (grouped[$1]?.count ?? 0) ? (grouped[$0]?.count ?? 0) > (grouped[$1]?.count ?? 0) : $0 < $1 }) {
			Base.say("\(tool)\t\(grouped[tool]?.count ?? 0)")
			grouped[tool]?.forEach { Base.say("  \($0.n)\t\($0.row.text(1))") }
		}
		return 0
	}

	static func chain(_ args: [String]) -> Int32 {
		let (named, rest) = Memory.options(args)
		guard rest.count == 1 else { return Base.fail("usage: slyed tasks solution <id> [--json]", 2) }
		guard let file = Tasks.find(rest[0]), let store = Tasks.store() else { return Tasks.missing(rest[0]) }
		let task = Tasks.row(file)
		let project = Tasks.project
		solution(store, project, task)
		let plan = store.rows("SELECT p.id, p.title, (SELECT count(*) FROM plan_nodes n WHERE n.plan_id = p.id) FROM plans p WHERE p.project_id = ? AND p.task_id = ? ORDER BY p.id DESC LIMIT 1", [project, task]).first
		let looked = store.rows("SELECT tool, count(*) FROM task_contexts WHERE project_id = ? AND task_id = ? GROUP BY tool ORDER BY 2 DESC, 1", [project, task])
		let commits = store.rows("SELECT s.commit_sha, s.plan_id, s.contexts, s.tools, coalesce((SELECT c.subject FROM task_changes c WHERE c.project_id = s.project_id AND c.task_id = s.task_id AND c.commit_sha = s.commit_sha LIMIT 1), '') FROM solutions s WHERE s.project_id = ? AND s.task_id = ? ORDER BY s.id", [project, task])
		func changed(_ sha: String) -> [Row] {
			store.rows("SELECT path, added, removed FROM task_changes WHERE project_id = ? AND task_id = ? AND commit_sha = ? ORDER BY path", [project, task, sha])
		}
		if named["json"] != nil {
			let tied: Any = plan.map { ["id": $0.int(0), "title": $0.text(1), "nodes": $0.int(2)] as Json } ?? NSNull()
			Base.say(Base.text(["task": task, "title": Tasks.get(file, "title"), "status": Tasks.get(file, "status"), "plan": tied, "lookups": Dictionary(uniqueKeysWithValues: looked.map { ($0.text(0), $0.int(1)) }), "commits": commits.map { commit in ["sha": commit.text(0), "plan": commit.has(1) ? commit.int(1) as Any : NSNull(), "contexts": commit.int(2), "tools": commit.text(3), "subject": commit.text(4), "files": changed(commit.text(0)).map { ["path": $0.text(0), "added": $0.int(1), "removed": $0.int(2)] as Json }] as Json }] as Json))
			return 0
		}
		Base.say("task \(rest[0])\t\(Tasks.get(file, "status"))\t\(Tasks.get(file, "title"))")
		Base.say(plan.map { "plan\t\($0.int(0)) \($0.text(1))\t\($0.int(2)) nodes" } ?? "plan\tnone")
		Base.say("lookups\t\(looked.reduce(0) { $0 + $1.int(1) })")
		looked.forEach { Base.say("  \($0.text(0))\t\($0.int(1))") }
		Base.say("commits\t\(commits.count)")
		for commit in commits {
			Base.say("  \(commit.text(0).prefix(9))\t\(commit.text(4))\tplan \(commit.has(1) ? String(commit.int(1)) : "-")\t\(commit.int(2)) lookups\t\(commit.text(3).isEmpty ? "-" : commit.text(3))")
			changed(commit.text(0)).forEach { Base.say("    \($0.text(0))\t+\($0.int(1)) -\($0.int(2))") }
		}
		return 0
	}
}

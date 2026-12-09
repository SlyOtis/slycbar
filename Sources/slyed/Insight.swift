import AppKit
import Core
import Store
import SwiftUI

final class Insight: ObservableObject {
	struct Spent: Equatable {
		var input = 0
		var output = 0
		var cacheWrite = 0
		var cacheRead = 0

		var tokens: Int { input + output + cacheWrite + cacheRead }
	}

	struct Tally {
		var read = 0
		var seen: Set<String> = []
		var spent = Spent()
		var first: Date?
		var model = ""
		var touched: [(String, String)] = []
		var tools: [String: Int] = [:]
		var failed: [String: Int] = [:]
		var named: [String: String] = [:]
	}

	struct Hand: Identifiable, Equatable {
		let id: String
		let role: String
		let model: String
		let task: String
		let started: Date?
		let spent: Spent
		let files: [String]
		let acts: [String: String]
		let busy: Bool
		let worker: Agent?
		let log: String
	}

	struct Line: Equatable {
		let label: String
		let value: String
	}

	struct Trend: Equatable {
		let title: String
		let values: [Int]
	}

	struct Bar: Equatable {
		let label: String
		let value: Int
		var failed = 0
	}

	struct Cluster: Identifiable, Equatable {
		let title: String
		let lines: [Line]
		var trends: [Trend] = []
		var bars: [Bar] = []

		var id: String { title }
	}

	struct Box: Identifiable, Equatable {
		let kind: String
		let number: String
		let revision: Int
		let at: String
		let who: String
		let title: String
		var text: String

		var id: String { kind + ":" + number }
		var name: String { Insight.whole.contains(kind) ? kind : kind + " " + number }
	}

	struct Phase: Identifiable, Equatable {
		let id: String
		let title: String
		var count = 0
		var items: [Line] = []
		var lit = false
	}

	struct Revision: Identifiable, Equatable {
		let id: Int
		let at: String
		let who: String
		let added: Int
		let removed: Int
	}

	struct Finding: Identifiable, Equatable {
		let id: Int
		let kind: String
		let title: String
		let count: Int
		let sessions: Int
		let seconds: Double
		let tokens: Double
		let status: String
		let proposal: String
		let name: String
		let path: String
		let code: String
	}

	struct Pass: Equatable {
		let id: Int
		let at: String
		let root: String
		let review: Int
		let transcripts: Int
		let calls: Int
		let findings: [Finding]
	}

	struct Reading {
		var hands: [String: [Hand]] = [:]
		var loose: [Hand] = []
		var held: [String: [String]] = [:]
		var tallies: [String: Tally] = [:]
		var located: [String: String] = [:]
		var projects: [String] = []
		var measures: [Cluster] = []
		var history: [Cluster] = []
		var boxes: [Box] = []
		var trouble = ""
		var stale: [String: String] = [:]
		var phases: [Phase] = []
		var pass: Pass?
	}

	static let whole: Set<String> = ["architecture", "design"]
	static let stages: [(id: String, title: String, charts: Set<String>)] = [("plan", "Plan", []), ("spec", "Spec", []), ("lead", "Project lead", ["Runs per day", "Rounds per task"]), ("worker", "Worker", ["Tokens by role", "Tokens by model", "Tool calls by tool"]),
		("tester", "Tester", ["Failures by cause", "First pass"]), ("reviewer", "Reviewer", ["First pass", "Rounds per task"]), ("landed", "Landed", ["Runs per day", "Time to land"]), ("review", "Process review", [])]
	static let acts = ["Read": "reads", "Write": "writes", "Edit": "edits", "MultiEdit": "edits", "NotebookEdit": "edits"]
	static let tables = ["projects", "tasks", "task_revisions", "task_notes", "task_gates", "task_outcomes", "task_outcome_models", "memory_records", "memory_candidates", "vectors", "files", "symbols", "reviews", "questions", "scout_items", "improve_runs"]
	static let outside = "(?1 = '' OR p.root = ?1)"
	static let landed = "WITH landed AS (SELECT t.project_id AS pid, t.id AS tid, t.created_at AS made, (SELECT max(r.at) FROM task_revisions r WHERE r.project_id = t.project_id AND r.task_id = t.id AND r.key = 'status' AND r.to_value = 'done') AS at FROM tasks t JOIN projects p ON p.id = t.project_id WHERE t.status = 'done' AND " + outside + ") "

	@Published var project = "" {
		didSet {
			opened = ""
			stage = ""
			load()
		}
	}
	@Published var projects: [String] = []
	@Published var hands: [String: [Hand]] = [:]
	@Published var loose: [Hand] = []
	@Published var held: [String: [String]] = [:]
	@Published var measures: [Cluster] = []
	@Published var history: [Cluster] = []
	@Published var boxes: [Box] = []
	@Published var trouble = ""
	@Published var stale: [String: String] = [:]
	@Published var phases: [Phase] = []
	@Published var pass: Pass?
	@Published var stage = ""
	@Published var opened = ""
	@Published var draft = ""
	@Published var revisions: [Revision] = []
	@Published var picked: [Int] = []
	@Published var diffed = ""
	@Published var asked: Set<Int> = []
	@Published var inspired: [Int: [Find]] = [:]
	@Published var taken: Set<Int> = []
	var tallies: [String: Tally] = [:]
	var located: [String: String] = [:]
	var reading = false
	var chosen = false
	var load: () -> Void = {}
	var open: (Box) -> Void = { _ in }
	var save: () -> Void = {}
	var compare: () -> Void = {}
	var plan: () -> Void = {}
	var review: () -> Void = {}
	var take: (Finding) -> Void = { _ in }
	var inspire: (Finding) -> Void = { _ in }

	static func args(_ kind: String, _ number: String) -> [String] {
		whole.contains(kind) ? [kind] : [kind, number]
	}

	static func phase(_ role: String) -> String {
		role == "task" ? "lead" : role.contains("test") ? "tester" : role.contains("review") ? "reviewer" : "worker"
	}

	static func words(_ finding: Finding) -> String {
		var seen: Set<String> = []
		let list = finding.title.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count >= 3 && seen.insert($0).inserted }
		return ([finding.kind] + list).prefix(7).joined(separator: " ")
	}

	static func listing(_ out: String) -> [Revision] {
		out.split(separator: "\n").compactMap { line in
			guard let one = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], let at = one["revision"] as? Int else { return nil }
			return Revision(id: at, at: one["at"] as? String ?? "", who: one["who"] as? String ?? "", added: one["added"] as? Int ?? 0, removed: one["removed"] as? Int ?? 0)
		}
	}

	static let opening = NSLock()
	static var graphed: GraphStore?

	static func graph() -> GraphStore? {
		opening.lock()
		defer { opening.unlock() }
		if graphed == nil, let home = GraphStore.home(database) {
			graphed = GraphStore(home, start: false)
		}
		return graphed
	}

	static func count(_ number: Int) -> String {
		number >= 1_000_000 ? String(format: "%.1fM", Double(number) / 1_000_000) : number >= 10_000 ? "\(number / 1000)k" : number >= 1000 ? String(format: "%.1fk", Double(number) / 1000) : "\(number)"
	}

	static func span(_ seconds: Double) -> String {
		let whole = Int(seconds)
		return whole >= 86400 ? "\(whole / 86400)d \(whole % 86400 / 3600)h" : whole >= 3600 ? "\(whole / 3600)h \(whole % 3600 / 60)m" : whole >= 60 ? "\(whole / 60)m \(whole % 60)s" : "\(whole)s"
	}

	static func tally(_ log: String, _ held: Tally?) -> Tally {
		var tally = held ?? Tally()
		guard let handle = FileHandle(forReadingAtPath: log) else { return tally }
		defer { handle.closeFile() }
		let size = Int(handle.seekToEndOfFile())
		if size < tally.read {
			tally = Tally()
		}
		let stamp = ISO8601DateFormatter()
		stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		while tally.read < size {
			handle.seek(toFileOffset: UInt64(tally.read))
			let data = handle.readData(ofLength: 8_000_000)
			let cut = data.lastIndex(of: 10).map { $0 - data.startIndex + 1 } ?? (data.count == 8_000_000 ? data.count : 0)
			guard cut > 0 else { break }
			tally.read += cut
			for line in String(decoding: data.prefix(cut), as: UTF8.self).split(separator: "\n") {
				let said = line.contains("\"type\":\"assistant\"")
				guard said || line.contains("\"is_error\":true") else { continue }
				guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let message = entry["message"] as? [String: Any] else { continue }
				guard said else {
					for block in message["content"] as? [[String: Any]] ?? [] where block["type"] as? String == "tool_result" && block["is_error"] as? Bool == true {
						if let name = (block["tool_use_id"] as? String).flatMap({ tally.named[$0] }) {
							tally.failed[name, default: 0] += 1
						}
					}
					continue
				}
				if tally.first == nil {
					tally.first = (entry["timestamp"] as? String).flatMap { stamp.date(from: $0) }
				}
				let named = message["model"] as? String ?? ""
				if !named.isEmpty, !named.hasPrefix("<") {
					tally.model = named
					if let used = message["usage"] as? [String: Any], tally.seen.insert(message["id"] as? String ?? UUID().uuidString).inserted {
						tally.spent.input += used["input_tokens"] as? Int ?? 0
						tally.spent.output += used["output_tokens"] as? Int ?? 0
						tally.spent.cacheWrite += used["cache_creation_input_tokens"] as? Int ?? 0
						tally.spent.cacheRead += used["cache_read_input_tokens"] as? Int ?? 0
					}
				}
				for block in message["content"] as? [[String: Any]] ?? [] where block["type"] as? String == "tool_use" {
					let input = block["input"] as? [String: Any] ?? [:]
					if let name = block["name"] as? String, let id = block["id"] as? String, tally.named.updateValue(name, forKey: id) == nil {
						tally.tools[name, default: 0] += 1
					}
					guard let act = (block["name"] as? String).flatMap({ Insight.acts[$0] }), let path = input["file_path"] as? String ?? input["notebook_path"] as? String else { continue }
					tally.touched.removeAll { $0.0 == path }
					tally.touched.insert((path, act), at: 0)
				}
			}
			tally.touched = Array(tally.touched.prefix(40))
		}
		return tally
	}

	static func read(_ agents: [Agent], _ project: String, _ wanted: String, _ known: [String: Tally], _ found: [String: String], _ boxed: [Box], _ cli: String, _ runs: String, _ home: String) -> Reading {
		var made = Reading()
		let fm = FileManager.default
		let store = library()
		for row in store?.rows("SELECT session, id, title FROM tasks WHERE status IN ('doing', 'review', 'testing', 'blocked') AND session != '' ORDER BY id") ?? [] {
			for agent in agents where agent.sid == row.text(0) || agent.name == row.text(0) {
				made.held[agent.sid, default: []].append("#\(row.int(1)) " + row.text(2))
			}
		}
		func hand(_ log: String, _ id: String, _ role: String, _ named: String, _ task: String, _ started: Date?, _ busy: Bool, _ worker: Agent?) -> Hand {
			let counted = tally(log, known[log])
			made.tallies[log] = counted
			let files = Array(counted.touched.prefix(6))
			return Hand(id: id, role: role, model: counted.model.isEmpty ? named : counted.model, task: task, started: started ?? counted.first, spent: counted.spent, files: files.map(\.0), acts: Dictionary(files) { first, _ in first }, busy: busy, worker: worker, log: log)
		}
		for agent in agents {
			for log in agent.logs.dropFirst() {
				let meta = fm.contents(atPath: String(log.dropLast(6)) + ".meta.json").flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:]
				let one = hand(log, log, meta["agentType"] as? String ?? "agent", meta["model"] as? String ?? "", (made.held[agent.sid] ?? []).joined(separator: ", "), nil, meta["finished"] as? Bool != true, nil)
				made.hands[agent.sid, default: []].append(one)
			}
		}
		var alive: [String: Int] = [:]
		var lit: Set<String> = []
		for line in String(decoding: call("/bin/ps", ["-axo", "pid=,command="]).out, as: UTF8.self).split(separator: "\n") {
			if let hit = line.firstMatch(of: #/^\s*(\d+)\s.*--session-id\s+([0-9a-fA-F-]{36})/#), let pid = Int(hit.1) {
				alive[String(hit.2).lowercased()] = pid
			}
			if line.contains(#/slybar improve(?: --|\s*$)/#) {
				lit.insert("review")
			}
			if line.contains(#/slybar tasks plan/#) {
				lit.insert("plan")
			}
		}
		for name in ((try? fm.contentsOfDirectory(atPath: runs)) ?? []).sorted() where name.hasSuffix(".session") {
			let session = ((try? String(contentsOfFile: runs + "/" + name, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
			guard let pid = alive[session] else { continue }
			let stem = String(name.dropLast(8))
			var log = found[session] ?? ""
			if log.isEmpty {
				let folders: [String] = (try? fm.contentsOfDirectory(atPath: home + "/projects")) ?? []
				log = folders.map { home + "/projects/" + $0 + "/" + session + ".jsonl" }.first { fm.fileExists(atPath: $0) } ?? ""
			}
			made.located[session] = log
			let titled = store?.rows("SELECT id, title FROM tasks WHERE session = ?", [session]).first.map { "#\($0.int(0)) " + $0.text(1) } ?? "#" + (stem.split(separator: "-").last.map(String.init) ?? "")
			let owner = store?.rows("SELECT from_value FROM task_revisions WHERE key = 'session' AND to_value = ? ORDER BY id DESC LIMIT 1", [session]).first?.text(0) ?? ""
			let parent = agents.first { !owner.isEmpty && ($0.sid == owner || $0.name == owner) }?.sid
			let started = (try? fm.attributesOfItem(atPath: runs + "/" + stem + ".prompt")[.modificationDate]) as? Date
			let worker = Agent(id: pid, name: stem, dir: "", status: "busy", files: [], acts: [:], socket: "", last: "", questions: [], sid: session, logs: [log], since: 0, check: nil)
			let one = hand(log, session, "worker", "", titled, started, true, worker)
			if let parent {
				made.hands[parent, default: []].append(one)
			} else {
				made.loose.append(one)
			}
		}
		for one in made.hands.values.flatMap({ $0 }) + made.loose where one.busy {
			lit.insert(phase(one.role))
		}
		var calls: [String: Bar] = [:]
		for counted in made.tallies.values {
			for (name, count) in counted.tools {
				let label = name.components(separatedBy: "__").last ?? name
				calls[label] = Bar(label: label, value: (calls[label]?.value ?? 0) + count, failed: (calls[label]?.failed ?? 0) + (counted.failed[name] ?? 0))
			}
		}
		guard let store else { return made }
		made.projects = store.rows("SELECT root FROM projects ORDER BY root").map { $0.text(0) }
		let listed = boxing(cli, project, boxed)
		made.boxes = listed.boxes
		made.trouble = listed.trouble
		made.stale = staling(store, project)
		made.measures = measuring(store, project, wanted, cli)
		made.history = tracing(store, project, calls.values.sorted { ($0.value, $1.label) > ($1.value, $0.label) })
		made.pass = reviewing(store, project)
		made.phases = staging(store, project, made.boxes, made.stale, made.pass, lit)
		return made
	}

	static func boxing(_ cli: String, _ root: String, _ held: [Box]) -> (boxes: [Box], trouble: String) {
		guard !root.isEmpty else { return ([], "") }
		let listed = call(cli, ["box", "list", "--json"], dir: root)
		guard listed.code == 0 else { return ([], "slybar box list did not answer, exit \(listed.code)") }
		var found: [Box] = []
		for line in String(decoding: listed.out, as: UTF8.self).split(separator: "\n") {
			guard let one = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], let kind = one["kind"] as? String, let number = one["id"] as? String else { continue }
			let revision = one["revision"] as? Int ?? 0
			let text = held.first { $0.kind == kind && $0.number == number && $0.revision == revision }?.text
				?? ((try? JSONSerialization.jsonObject(with: call(cli, ["box", "show"] + args(kind, number) + ["--json"], dir: root).out)) as? [String: Any])?["text"] as? String ?? ""
			found.append(Box(kind: kind, number: number, revision: revision, at: one["at"] as? String ?? "", who: one["who"] as? String ?? "", title: one["title"] as? String ?? "", text: text))
		}
		return (found, "")
	}

	static func staling(_ store: Store, _ root: String) -> [String: String] {
		guard !root.isEmpty, let project = store.rows("SELECT id FROM projects WHERE root = ?", [root]).first?.int(0), let graph = graph() else { return [:] }
		var found: [String: String] = [:]
		for row in graph.rows("SELECT source_kind, source, target_kind, target, path FROM edges WHERE project = $1::int AND rel = 'stale since' ORDER BY seq", [project]) {
			let key = row.text(0) + ":" + row.text(1)
			found[key] = (found[key].map { $0 + ", " } ?? "") + (whole.contains(row.text(2)) ? row.text(2) : row.text(2) + " " + row.text(3)) + " since revision " + row.text(4)
		}
		return found
	}

	static func staging(_ store: Store, _ project: String, _ boxes: [Box], _ stale: [String: String], _ pass: Pass?, _ lit: Set<String>) -> [Phase] {
		func tasks(_ statuses: String, _ order: String) -> (Int, [Line]) {
			let rows = store.rows("SELECT t.id, t.title FROM tasks t JOIN projects p ON p.id = t.project_id WHERE t.status IN (" + statuses + ") AND " + outside + " ORDER BY " + order, [project])
			return (rows.count, rows.prefix(4).map { Line(label: "#\($0.int(0)) " + $0.text(1), value: stale["task:\($0.int(0))"] ?? "") })
		}
		func held(_ kind: String) -> (Int, [Line]) {
			let list = boxes.filter { $0.kind == kind }
			return (list.count, list.prefix(4).map { Line(label: $0.title, value: stale[$0.id] ?? "") })
		}
		let counted = Dictionary(grouping: pass?.findings ?? [], by: \.kind).map { ($0.key, $0.value.count) }.sorted { ($0.1, $1.0) > ($1.1, $0.0) }
		let found: [String: (Int, [Line])] = [
			"plan": held("plan"), "spec": held("spec"),
			"lead": tasks("'draft', 'blocked'", "t.id DESC"), "worker": tasks("'doing'", "t.id DESC"), "tester": tasks("'testing'", "t.id DESC"), "reviewer": tasks("'review'", "t.id DESC"),
			"landed": tasks("'done'", "t.updated_at DESC"),
			"review": (pass?.findings.count ?? 0, counted.prefix(4).map { Line(label: "\($0.0) \($0.1)", value: "") })]
		return stages.map { Phase(id: $0.id, title: $0.title, count: found[$0.id]?.0 ?? 0, items: found[$0.id]?.1 ?? [], lit: lit.contains($0.id)) }
	}

	static func reviewing(_ store: Store, _ project: String) -> Pass? {
		guard let run = store.rows("SELECT r.id, r.at, coalesce(r.review_id, 0), p.root, r.transcripts, r.calls FROM improve_runs r JOIN projects p ON p.id = r.project_id WHERE " + outside + " ORDER BY r.id DESC LIMIT 1", [project]).first else { return nil }
		let findings = store.rows("SELECT id, kind, title, count, sessions, seconds, tokens, status, proposal_kind, proposal_name, proposal_path, proposal_code FROM improve_findings WHERE run_id = ? ORDER BY improve_findings.count * 60 + seconds + tokens / 2000 DESC, id", [run.int(0)])
			.map { Finding(id: $0.int(0), kind: $0.text(1), title: $0.text(2), count: $0.int(3), sessions: $0.int(4), seconds: $0.real(5), tokens: $0.real(6), status: $0.text(7), proposal: $0.text(8), name: $0.text(9), path: $0.text(10), code: $0.text(11)) }
		return Pass(id: run.int(0), at: run.text(1), root: run.text(3), review: run.int(2), transcripts: run.int(4), calls: run.int(5), findings: findings)
	}

	static func measuring(_ store: Store, _ project: String, _ wanted: String, _ cli: String) -> [Cluster] {
		let size = ((try? FileManager.default.attributesOfItem(atPath: database)[.size]) as? NSNumber)?.int64Value ?? 0
		func number(_ sql: String, _ args: [Any?] = []) -> Int { store.rows(sql, args).first?.int(0) ?? 0 }
		let ran = call(cli, ["store", "status"])
		let said = ran.code == 0 ? (try? JSONSerialization.jsonObject(with: ran.out)) as? [String: Any] : nil
		let graph: [Line] = said.map { said in
			said.keys.sorted().map { key in
				let value = said[key]
				let shown = (value as? NSNumber).map { number in CFGetTypeID(number) == CFBooleanGetTypeID() ? (number.boolValue ? "yes" : "no") : key.hasSuffix("bytes") ? ByteCountFormatter.string(fromByteCount: number.int64Value, countStyle: .file) : "\(number.intValue)" } ?? value as? String ?? ""
				return Line(label: key.replacingOccurrences(of: "_", with: " "), value: shown)
			}
		} ?? [Line(label: "graph store", value: ran.code == 2 ? "not installed" : ran.code == 0 ? "answered nothing" : "slybar store status did not answer, exit \(ran.code)")]
		let last = store.rows("SELECT r.started_at, r.seconds, r.files, p.root FROM index_runs r JOIN projects p ON p.id = r.project_id WHERE " + outside + " ORDER BY r.id DESC LIMIT 1", [project]).first
		let waiting = number("SELECT count(*) FROM memory_candidates c JOIN projects p ON p.id = c.project_id WHERE c.status = 'waiting' AND c.reason != '' AND " + outside, [project])
		let vectors = store.rows("SELECT model, count(*) FROM vectors GROUP BY model ORDER BY 2 DESC")
		let file: [Line] = [Line(label: "file " + (database as NSString).abbreviatingWithTildeInPath, value: ByteCountFormatter.string(fromByteCount: size, countStyle: .file)), Line(label: "schema step", value: "\(store.version)")]
		let counted: [Line] = tables.map { Line(label: "rows in " + $0, value: "\(number("SELECT count(*) FROM " + $0))") }
		let files = number("SELECT count(*) FROM files f JOIN projects p ON p.id = f.project_id WHERE " + outside, [project])
		let symbols = number("SELECT count(*) FROM symbols s JOIN files f ON f.id = s.file_id JOIN projects p ON p.id = f.project_id WHERE " + outside, [project])
		let ranOn: String = last.map { " of " + ($0.text(3) as NSString).lastPathComponent } ?? ""
		let ranAt: String = last.map { String($0.text(0).prefix(16)).replacingOccurrences(of: "T", with: " ") + " · " + String(format: "%.1f s", $0.real(1)) + " · \($0.int(2)) files" } ?? "never"
		let records = number("SELECT count(*) FROM memory_records m LEFT JOIN projects p ON p.id = m.project_id WHERE ?1 = '' OR p.root = ?1 OR m.project_id IS NULL", [project])
		let embedded: [Line] = vectors.map { Line(label: "vectors of " + $0.text(0), value: "\($0.int(1))") }
		let remembered: [Line] = [Line(label: "records", value: "\(records)"), Line(label: "drafts waiting", value: "\(waiting)"), Line(label: "embedding model", value: wanted.isEmpty ? "none set" : wanted), Line(label: "vectors", value: "\(vectors.reduce(0) { $0 + $1.int(1) })")]
		return [Cluster(title: "Store", lines: file + counted), Cluster(title: "Graph store", lines: graph),
			Cluster(title: "Index", lines: [Line(label: "files", value: "\(files)"), Line(label: "symbols", value: "\(symbols)"), Line(label: "last run" + ranOn, value: ranAt)]),
			Cluster(title: "Memory", lines: remembered + embedded)]
	}

	static func tracing(_ store: Store, _ project: String, _ calls: [Bar]) -> [Cluster] {
		let utc = ISO8601DateFormatter()
		utc.formatOptions = [.withFullDate]
		let days = (0..<14).map { utc.string(from: Date().addingTimeInterval(-Double(13 - $0) * 86400)) }
		func series(_ rows: [[Any?]]) -> [Int] {
			let by = Dictionary(rows.map { ($0.text(0), $0.int(1)) }) { first, _ in first }
			return days.map { by[$0] ?? 0 }
		}
		func per(_ value: Double) -> String { String(format: "%.1f", value) }
		let over = store.rows(landed + "SELECT (julianday(at) - julianday(made)) * 86400 FROM landed WHERE at IS NOT NULL AND made != ''", [project]).map { $0.real(0) }.filter { $0 > 0 }.sorted()
		let done = store.rows("SELECT count(*) FROM tasks t JOIN projects p ON p.id = t.project_id WHERE t.status = 'done' AND " + outside, [project]).first?.int(0) ?? 0
		let outcome = store.rows("SELECT count(*), coalesce(avg(o.turns), 0), coalesce(avg(o.gate_runs), 0), coalesce(avg(o.reopens), 0), coalesce(avg(o.rejections), 0), coalesce(avg(o.first_pass), 0), count(o.first_pass) FROM task_outcomes o JOIN projects p ON p.id = o.project_id WHERE " + outside, [project]).first
		let rounds = store.rows("SELECT coalesce(avg(c), 0) FROM (SELECT count(*) AS c FROM task_notes n JOIN projects p ON p.id = n.project_id WHERE " + outside + " GROUP BY n.project_id, n.task_id)", [project]).first?.real(0) ?? 0
		let causes = store.rows("SELECT g.cause, count(*) FROM task_gates g JOIN projects p ON p.id = g.project_id WHERE g.status NOT IN ('passed', 'accepted') AND " + outside + " GROUP BY g.cause ORDER BY 2 DESC", [project])
		let reports = series(store.rows("SELECT substr(n.at, 1, 10), count(*) FROM task_notes n JOIN projects p ON p.id = n.project_id WHERE n.at >= ?2 AND " + outside + " GROUP BY 1", [project, days[0]]))
		let spread = store.rows("SELECT min(c, 5), count(*) FROM (SELECT count(*) AS c FROM task_notes n JOIN projects p ON p.id = n.project_id WHERE " + outside + " GROUP BY n.project_id, n.task_id) GROUP BY 1 ORDER BY 1", [project])
		let passed = store.rows("SELECT coalesce(sum(o.first_pass = 1), 0), coalesce(sum(o.first_pass = 0), 0) FROM task_outcomes o JOIN projects p ON p.id = o.project_id WHERE o.first_pass IS NOT NULL AND " + outside, [project]).first
		let cuts = [0, 600, 3600, 14400, 86400, Double.infinity]
		let ages = ["under 10 min", "under 1 hour", "under 4 hours", "under 1 day", "a day or more"]
		var groups = [
			Cluster(title: "Runs per day", lines: [Line(label: "agent reports in 14 days", value: "\(reports.reduce(0, +))"), Line(label: "agent reports today", value: "\(reports.last ?? 0)")], trends: [Trend(title: "agent reports per day", values: reports)]),
			Cluster(title: "Rounds per task", lines: outcome.map { [Line(label: "tasks with a recorded outcome", value: "\($0.int(0))"), Line(label: "turns", value: per($0.real(1))), Line(label: "rounds, the reports written", value: per(rounds)), Line(label: "reopens", value: per($0.real(3))),
				Line(label: "rejections in review", value: per($0.real(4))), Line(label: "gate runs", value: per($0.real(2)))] } ?? [],
				bars: spread.map { Bar(label: $0.int(0) == 1 ? "1 round" : $0.int(0) == 5 ? "5 rounds or more" : "\($0.int(0)) rounds", value: $0.int(1)) }),
			Cluster(title: "First pass", lines: outcome.map { [Line(label: "first pass", value: $0.int(6) == 0 ? "-" : "\(Int(($0.real(5) * 100).rounded())) % of \($0.int(6))")] } ?? [],
				bars: passed.map { [Bar(label: "first pass", value: $0.int(0)), Bar(label: "sent back", value: $0.int(1))] } ?? []),
			Cluster(title: "Time to land", lines: [Line(label: "tasks landed", value: "\(done)"), Line(label: "take to land, median", value: over.isEmpty ? "-" : span(over[over.count / 2])),
				Line(label: "take to land, mean", value: over.isEmpty ? "-" : span(over.reduce(0, +) / Double(over.count))), Line(label: "take to land, longest", value: over.last.map(span) ?? "-")],
				trends: [Trend(title: "landed per day", values: series(store.rows(landed + "SELECT substr(at, 1, 10), count(*) FROM landed WHERE at >= ?2 GROUP BY 1", [project, days[0]])))],
				bars: ages.indices.map { at in Bar(label: ages[at], value: over.filter { $0 >= cuts[at] && $0 < cuts[at + 1] }.count) }),
			Cluster(title: "Failures by cause", lines: causes.map { Line(label: $0.text(0), value: "\($0.int(1))") },
				trends: [Trend(title: "gate failures per day", values: series(store.rows("SELECT substr(g.at, 1, 10), count(*) FROM task_gates g JOIN projects p ON p.id = g.project_id WHERE g.status NOT IN ('passed', 'accepted') AND g.at >= ?2 AND " + outside + " GROUP BY 1", [project, days[0]])))],
				bars: causes.map { Bar(label: $0.text(0), value: $0.int(1)) })]
		for (title, column) in [("Tokens by role", "m.agent"), ("Tokens by model", "m.model")] {
			let rows = store.rows("SELECT " + column + ", sum(m.input), sum(m.output), sum(m.cache_write + m.cache_read), sum(m.turns), count(DISTINCT m.task_id) FROM task_outcome_models m JOIN projects p ON p.id = m.project_id WHERE " + outside + " GROUP BY " + column + " ORDER BY sum(m.input + m.output + m.cache_write + m.cache_read) DESC", [project])
			groups.append(Cluster(title: title, lines: rows.map { Line(label: $0.text(0), value: count($0.int(1) + $0.int(2) + $0.int(3)) + " · in " + count($0.int(1)) + " · out " + count($0.int(2)) + " · cache " + count($0.int(3)) + " · \($0.int(4)) turns · \($0.int(5)) tasks") },
				trends: title == "Tokens by role" ? [Trend(title: "k tokens of the tasks landed per day", values: series(store.rows(landed + "SELECT substr(l.at, 1, 10), sum(m.input + m.output + m.cache_write + m.cache_read) / 1000 FROM landed l JOIN task_outcome_models m ON m.project_id = l.pid AND m.task_id = l.tid WHERE l.at >= ?2 GROUP BY 1", [project, days[0]])))] : [],
				bars: rows.map { Bar(label: $0.text(0), value: $0.int(1) + $0.int(2) + $0.int(3)) }))
		}
		groups.append(Cluster(title: "Tool calls by tool", lines: calls.map { Line(label: $0.label, value: "\($0.value) calls · \($0.failed) failed") }, bars: Array(calls.prefix(12))))
		if project.isEmpty {
			let rows = store.rows("SELECT p.root, count(*), coalesce(sum(o.first_pass), 0), count(o.first_pass), coalesce((SELECT sum(m.input + m.output + m.cache_write + m.cache_read) FROM task_outcome_models m WHERE m.project_id = o.project_id), 0) FROM task_outcomes o JOIN projects p ON p.id = o.project_id GROUP BY o.project_id ORDER BY 2 DESC LIMIT 12")
			groups.append(Cluster(title: "By project", lines: rows.map { Line(label: ($0.text(0) as NSString).lastPathComponent, value: "\($0.int(1)) tasks · first pass " + ($0.int(3) == 0 ? "-" : "\($0.int(2) * 100 / $0.int(3)) %") + " · " + count($0.int(4)) + " tokens") }))
		}
		return groups
	}
}

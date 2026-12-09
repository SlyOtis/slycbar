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

	struct Proposal: Identifiable, Equatable {
		let id: String
		let role: String
		let code: String
		let open: Bool
	}

	struct Appraisal: Identifiable, Equatable {
		let id: String
		let root: String
		let subject: String
		let title: String
		let at: String
		let model: String
		let runs: Int
		let sessions: Int
		let drafts: Int
		let wrong: [Line]
		let findings: [Finding]
		let proposals: [Proposal]
	}

	struct Run {
		let project: Int
		let id: String
		let role: String
		let task: String
		let plan: String
		let model: String
		let outcome: String
		let escalated: Bool
		let tokensIn: Int
		let tokensOut: Int
		let calls: Int
		let turns: Int
		let start: String
		let end: String

		var open: Bool { end.isEmpty }
		var passed: Bool { ["ok", "pass"].contains(outcome) }
		var label: String { role + " · " + model }
		var day: String { String(start.prefix(10)) }
		var tokens: Int { tokensIn + tokensOut }
	}

	struct Day: Equatable {
		var passed = 0
		var failed = 0
		var stale = 0
		var open = 0
		var plain = 0
		var tokens = 0
		var climbed = 0

		var total: Int { passed + failed + stale + open + plain }
	}

	struct Course: Equatable {
		var days: [Day]
		var runs = 0
		var first: Int?
		var median: Double?
		var tokens = 0
		var calls = 0
	}

	struct Reading {
		var days: [String] = []
		var courses: [String: Course] = [:]
		var spans: [String: [Int]] = [:]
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
		var appraisals: [Appraisal] = []
		var doubt = Doubt()
	}

	struct Doubt: Equatable {
		var challenges = 0
		var proposals = 0

		var count: Int { challenges + proposals }
	}

	static let whole: Set<String> = ["architecture", "design"]
	static let charted: Set<String> = ["Runs by role and model", "Passed first time", "Escalations", "Run tokens and tool calls"]
	static let stages: [(id: String, title: String, charts: Set<String>)] = [("plan", "Plan", []), ("spec", "Spec", []), ("lead", "Project lead", Set(["Runs per day", "Rounds per task"]).union(charted)), ("worker", "Worker", Set(["Tokens by role", "Tokens by model", "Tool calls by tool"]).union(charted)),
		("tester", "Tester", Set(["Failures by cause", "First pass"]).union(charted)), ("reviewer", "Reviewer", Set(["First pass", "Rounds per task"]).union(charted)), ("landed", "Landed", ["Runs per day", "Time to land"]), ("review", "Process review", [])]
	static let staged = ["planner": "spec", "lead": "lead", "tester": "tester", "worker": "worker", "reviewer": "reviewer"]
	static let acts = ["Read": "reads", "Write": "writes", "Edit": "edits", "MultiEdit": "edits", "NotebookEdit": "edits"]
	static let tables = ["projects", "tasks", "task_revisions", "task_notes", "task_gates", "task_outcomes", "task_outcome_models", "memory_records", "memory_candidates", "vectors", "files", "symbols", "reviews", "questions", "scout_items", "improve_runs"]
	static let outside = "(?1 = '' OR p.root = ?1)"
	static let landed = "WITH landed AS (SELECT t.project_id AS pid, t.id AS tid, t.created_at AS made, (SELECT max(r.at) FROM task_revisions r WHERE r.project_id = t.project_id AND r.task_id = t.id AND r.key = 'status' AND r.to_value = 'done') AS at FROM tasks t JOIN projects p ON p.id = t.project_id WHERE t.status = 'done' AND " + outside + ") "

	static let ranges = [7, 14, 30, 90]

	@Published var project = "" {
		didSet {
			opened = ""
			stage = ""
			load()
		}
	}
	@Published var range = 14 {
		didSet { load() }
	}
	@Published var days: [String] = []
	@Published var courses: [String: Course] = [:]
	@Published var spans: [String: [Int]] = [:]
	@Published var expanded: Set<String> = []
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
	@Published var appraisals: [Appraisal] = []
	@Published var doubt = Doubt()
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
	var settle: (Appraisal, Proposal, Bool) -> Void = { _, _, _ in }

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

	static func read(_ agents: [Agent], _ project: String, _ wanted: String, _ known: [String: Tally], _ found: [String: String], _ boxed: [Box], _ cli: String, _ runs: String, _ home: String, _ range: Int) -> Reading {
		var made = Reading()
		let utc = ISO8601DateFormatter()
		utc.formatOptions = [.withFullDate]
		made.days = (0..<range).map { utc.string(from: Date().addingTimeInterval(-Double(range - 1 - $0) * 86400)) }
		let fm = FileManager.default
		let store = library()
		let roots = store?.rows("SELECT root FROM projects ORDER BY root").map { $0.text(0) } ?? []
		for root in roots {
			for row in taskRows(root, ["title", "status", "session"]) where ["doing", "review", "testing", "blocked"].contains(row["status"] ?? "") && !(row["session"] ?? "").isEmpty {
				for agent in agents where agent.sid == row["session"] || agent.name == row["session"] {
					made.held[agent.sid, default: []].append("#" + (row["id"] ?? "") + " " + (row["title"] ?? ""))
				}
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
			let titled = roots.lazy.compactMap { root in taskRows(root, ["title", "session"]).first { $0["session"] == session } }.first.map { "#" + ($0["id"] ?? "") + " " + ($0["title"] ?? "") } ?? "#" + (stem.split(separator: "-").last.map(String.init) ?? "")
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
		let runs = running(store, project)
		made.history = tracing(store, project, made.days, calls.values.sorted { ($0.value, $1.label) > ($1.value, $0.label) }, runs)
		made.pass = reviewing(store, project)
		made.appraisals = appraising(store, project)
		let coursed = coursing(store, project, made.days, runs, made.appraisals)
		made.courses = coursed.courses
		made.spans = coursed.spans
		made.doubt = doubting(store, project)
		made.phases = staging(store, project, made.boxes, made.stale, made.pass, lit, runs)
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

	static func staging(_ store: Store, _ project: String, _ boxes: [Box], _ stale: [String: String], _ pass: Pass?, _ lit: Set<String>, _ runs: [Run]) -> [Phase] {
		func tasks(_ statuses: String, _ order: String) -> (Int, [Line]) {
			let rows = store.rows("SELECT t.id, t.title FROM tasks t JOIN projects p ON p.id = t.project_id WHERE t.status IN (" + statuses + ") AND " + outside + " ORDER BY " + order, [project])
			return (rows.count, rows.prefix(4).map { Line(label: "#\($0.int(0)) " + $0.text(1), value: stale["task:\($0.int(0))"] ?? "") })
		}
		func held(_ kind: String) -> (Int, [Line]) {
			let list = boxes.filter { $0.kind == kind }
			return (list.count, list.prefix(4).map { Line(label: $0.title, value: stale[$0.id] ?? "") })
		}
		let titles = Dictionary(store.rows("SELECT t.project_id, t.id, t.status, t.title FROM tasks t JOIN projects p ON p.id = t.project_id WHERE " + outside, [project]).map { ("\($0.int(0))/\($0.int(1))", ($0.text(2), $0.text(3), $0.int(1))) }, uniquingKeysWith: { first, _ in first })
		var standing: [String: [Line]] = [:]
		var counted: [String: Int] = [:]
		var burning = lit
		for tail in Dictionary(grouping: runs) { "\($0.project)/" + ($0.task.isEmpty ? "plan " + $0.plan : $0.task) }.values.compactMap({ $0.last }) {
			guard let stage = staged[tail.role] else { continue }
			if tail.open { burning.insert(stage) }
			guard stage != "spec" else { continue }
			if tail.task.isEmpty {
				guard tail.open else { continue }
				counted[stage, default: 0] += 1
				standing[stage, default: []].append(Line(label: "plan " + tail.plan, value: ""))
			} else if let one = titles["\(tail.project)/\(tail.task)"], !["done", "blocked"].contains(one.0) {
				counted[stage, default: 0] += 1
				standing[stage, default: []].append(Line(label: "#\(one.2) " + one.1, value: stale["task:\(one.2)"] ?? ""))
			}
		}
		let found: [String: (Int, [Line])] = [
			"plan": held("plan"), "spec": held("spec"),
			"lead": (counted["lead"] ?? 0, Array((standing["lead"] ?? []).prefix(4))), "worker": (counted["worker"] ?? 0, Array((standing["worker"] ?? []).prefix(4))),
			"tester": (counted["tester"] ?? 0, Array((standing["tester"] ?? []).prefix(4))), "reviewer": (counted["reviewer"] ?? 0, Array((standing["reviewer"] ?? []).prefix(4))),
			"landed": tasks("'done'", "t.updated_at DESC"),
			"review": (pass?.findings.count ?? 0, Dictionary(grouping: pass?.findings ?? [], by: \.kind).map { ($0.key, $0.value.count) }.sorted { ($0.1, $1.0) > ($1.1, $0.0) }.prefix(4).map { Line(label: "\($0.0) \($0.1)", value: "") })]
		return stages.map { Phase(id: $0.id, title: $0.title, count: found[$0.id]?.0 ?? 0, items: found[$0.id]?.1 ?? [], lit: burning.contains($0.id)) }
	}

	static func running(_ store: Store, _ root: String) -> [Run] {
		guard let graph = graph() else { return [] }
		let project = root.isEmpty ? nil : store.rows("SELECT id FROM projects WHERE root = ?", [root]).first?.int(0)
		guard root.isEmpty || project != nil else { return [] }
		return graph.rows("SELECT project, id, attrs::text FROM nodes WHERE kind = 'run' AND ($1::int IS NULL OR project = $1::int) ORDER BY attrs ->> 'start', id", [project]).compactMap { row in
			guard let attrs = (try? JSONSerialization.jsonObject(with: Data(row.text(2).utf8))) as? [String: Any] else { return nil }
			return Run(project: row.int(0), id: row.text(1), role: attrs["role"] as? String ?? "", task: attrs["task"] as? String ?? "", plan: attrs["plan"] as? String ?? "", model: attrs["model"] as? String ?? "", outcome: attrs["outcome"] as? String ?? "",
				escalated: attrs["escalated"] as? Bool == true, tokensIn: attrs["tokens_in"] as? Int ?? 0, tokensOut: attrs["tokens_out"] as? Int ?? 0, calls: attrs["tool_calls"] as? Int ?? 0, turns: attrs["turns"] as? Int ?? 0, start: attrs["start"] as? String ?? "", end: attrs["end"] as? String ?? "")
		}
	}

	static func reviewing(_ store: Store, _ project: String) -> Pass? {
		guard let run = store.rows("SELECT r.id, r.at, coalesce(r.review_id, 0), p.root, r.transcripts, r.calls FROM improve_runs r JOIN projects p ON p.id = r.project_id WHERE r.since > 0 AND " + outside + " ORDER BY r.id DESC LIMIT 1", [project]).first else { return nil }
		let findings = store.rows(improved + " WHERE run_id = ? ORDER BY improve_findings.count * 60 + seconds + tokens / 2000 DESC, id", [run.int(0)])
			.map { Finding(row: $0) }
		return Pass(id: run.int(0), at: run.text(1), root: run.text(3), review: run.int(2), transcripts: run.int(4), calls: run.int(5), findings: findings)
	}

	static let improved = "SELECT id, kind, title, count, sessions, seconds, tokens, status, proposal_kind, proposal_name, proposal_path, proposal_code FROM improve_findings"

	static func appraising(_ store: Store, _ root: String) -> [Appraisal] {
		guard let graph = graph() else { return [] }
		let project = root.isEmpty ? nil : store.rows("SELECT id FROM projects WHERE root = ?", [root]).first?.int(0)
		guard root.isEmpty || project != nil else { return [] }
		var made: [Appraisal] = []
		for row in graph.rows("SELECT project, id, attrs::text FROM nodes WHERE kind = 'process review' AND ($1::int IS NULL OR project = $1::int) ORDER BY attrs ->> 'at' DESC, id DESC", [project]) {
			guard let attrs = (try? JSONSerialization.jsonObject(with: Data(row.text(2).utf8))) as? [String: Any] else { continue }
			let ids = (attrs["findings"] as? [Int] ?? []).map(String.init).joined(separator: ", ")
			let found = ids.isEmpty ? [] : store.rows(improved + " WHERE id IN (" + ids + ") ORDER BY improve_findings.count * 60 + seconds + tokens / 2000 DESC, id").map { Finding(row: $0) }
			let proposals = (attrs["proposals"] as? [String] ?? []).map { id in
				let role = String(id.prefix { $0 != "~" })
				let open = !graph.rows("SELECT 1 FROM edges WHERE project = $1::int AND source_kind = 'agent' AND source = $2::text AND rel = 'proposed' AND target_kind = 'agent' AND target = $3::text", [row.int(0), role, id]).isEmpty
				return Proposal(id: id, role: role, code: found.first { $0.name == id }?.code ?? "", open: open)
			}
			let wrong = (attrs["wrong"] as? [[String: Any]] ?? []).map { Line(label: $0["what"] as? String ?? "", value: ($0["run"] as? String ?? "") + " line \($0["line"] as? Int ?? 0)") }
			made.append(Appraisal(id: row.text(1), root: store.rows("SELECT root FROM projects WHERE id = ?", [row.int(0)]).first?.text(0) ?? "", subject: attrs["subject"] as? String ?? "", title: attrs["title"] as? String ?? "", at: attrs["at"] as? String ?? "", model: attrs["model"] as? String ?? "",
				runs: attrs["runs"] as? Int ?? 0, sessions: attrs["sessions"] as? Int ?? 0, drafts: (attrs["drafts"] as? [Int])?.count ?? 0, wrong: wrong, findings: found, proposals: proposals))
		}
		return made
	}

	static func doubting(_ store: Store, _ root: String) -> Doubt {
		let challenges = store.rows("SELECT count(*) FROM memory_candidates c JOIN projects p ON p.id = c.project_id WHERE c.session = 'challenge' AND c.status = 'waiting' AND " + outside, [root]).first?.int(0) ?? 0
		let project = root.isEmpty ? nil : store.rows("SELECT id FROM projects WHERE root = ?", [root]).first?.int(0)
		let proposals = root.isEmpty || project != nil ? graph()?.rows("SELECT count(*) FROM edges e WHERE e.source_kind = 'agent' AND e.rel = 'proposed' AND e.target_kind = 'agent' AND ($1::int IS NULL OR e.project = $1::int)", [project]).first?.int(0) ?? 0 : 0
		return Doubt(challenges: challenges, proposals: proposals)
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

	static func coursing(_ store: Store, _ project: String, _ days: [String], _ runs: [Run], _ appraisals: [Appraisal]) -> (courses: [String: Course], spans: [String: [Int]]) {
		let index = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($0.element, $0.offset) })
		var courses = Dictionary(uniqueKeysWithValues: stages.map { ($0.id, Course(days: Array(repeating: Day(), count: days.count))) })
		var spans: [String: [Int]] = [:]
		let stamp = ISO8601DateFormatter()
		stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		for (stage, held) in Dictionary(grouping: runs.filter { index[$0.day] != nil }, by: { staged[$0.role] ?? "" }) where !stage.isEmpty {
			var course = courses[stage] ?? Course(days: [])
			for run in held {
				guard let at = index[run.day] else { continue }
				if run.open {
					course.days[at].open += 1
				} else if run.passed {
					course.days[at].passed += 1
				} else if run.outcome == "stale" {
					course.days[at].stale += 1
				} else {
					course.days[at].failed += 1
				}
				course.days[at].tokens += run.tokens
				course.days[at].climbed += run.escalated ? 1 : 0
				course.runs += 1
				course.tokens += run.tokens
				course.calls += run.calls
			}
			let first = Dictionary(grouping: held.filter { !$0.open }) { "\($0.project)/" + ($0.task.isEmpty ? "plan " + $0.plan : $0.task) }.values.compactMap(\.first)
			course.first = first.isEmpty ? nil : first.filter(\.passed).count * 100 / first.count
			let lasted = held.compactMap { run -> Double? in
				guard !run.open, let began = stamp.date(from: run.start), let ended = stamp.date(from: run.end) else { return nil }
				return ended.timeIntervalSince(began)
			}.sorted()
			course.median = lasted.isEmpty ? nil : lasted[lasted.count / 2]
			courses[stage] = course
		}
		let pid = project.isEmpty ? nil : store.rows("SELECT id FROM projects WHERE root = ?", [project]).first?.int(0)
		if let graph = graph(), project.isEmpty || pid != nil {
			var revised: [String: [Int]] = [:]
			for row in graph.rows("SELECT kind, id, to_char(at AT TIME ZONE 'UTC', 'YYYY-MM-DD') FROM revisions WHERE change ->> 'box' = 'put' AND kind IN ('plan', 'spec', 'architecture', 'design') AND at >= now() - make_interval(days => $2::int) AND ($1::int IS NULL OR project = $1::int)", [pid, days.count]) {
				guard let at = index[row.text(2)] else { continue }
				spans[row.text(0) + ":" + row.text(1), default: Array(repeating: 0, count: days.count)][at] += 1
				revised[row.text(0), default: Array(repeating: 0, count: days.count)][at] += 1
			}
			for stage in ["plan", "spec"] where courses[stage]?.runs == 0 {
				for (at, number) in (revised[stage] ?? []).enumerated() {
					courses[stage]?.days[at].plain = number
					courses[stage]?.runs += number
				}
			}
			for row in graph.rows("SELECT DISTINCT e.project, e.target, substr(coalesce(c.attrs ->> 'at', ''), 1, 10) FROM edges e LEFT JOIN nodes c ON c.project = e.project AND c.kind = 'commit' AND c.id = e.target WHERE e.rel = 'landed in' AND e.target_kind = 'commit' AND ($1::int IS NULL OR e.project = $1::int)", [pid]) {
				guard let at = index[row.text(2)] else { continue }
				courses["landed"]?.days[at].plain += 1
				courses["landed"]?.runs += 1
			}
		}
		let over = store.rows(landed + "SELECT (julianday(at) - julianday(made)) * 86400 FROM landed WHERE at IS NOT NULL AND made != '' AND at >= ?2", [project, days[0]]).map { $0.real(0) }.filter { $0 > 0 }.sorted()
		courses["landed"]?.median = over.isEmpty ? nil : over[over.count / 2]
		for row in store.rows(landed + "SELECT substr(l.at, 1, 10), sum(m.input + m.output + m.cache_write + m.cache_read) FROM landed l JOIN task_outcome_models m ON m.project_id = l.pid AND m.task_id = l.tid WHERE l.at >= ?2 GROUP BY 1", [project, days[0]]) {
			guard let at = index[row.text(0)] else { continue }
			courses["landed"]?.days[at].tokens += row.int(1)
			courses["landed"]?.tokens += row.int(1)
		}
		for one in appraisals {
			guard let at = index[String(one.at.prefix(10))] else { continue }
			courses["review"]?.days[at].plain += 1
			courses["review"]?.runs += 1
		}
		return (courses, spans)
	}

	static func tracing(_ store: Store, _ project: String, _ days: [String], _ calls: [Bar], _ runs: [Run]) -> [Cluster] {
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
			Cluster(title: "Runs per day", lines: [Line(label: "agent reports in \(days.count) days", value: "\(reports.reduce(0, +))"), Line(label: "agent reports today", value: "\(reports.last ?? 0)")], trends: [Trend(title: "agent reports per day", values: reports)]),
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
		if !runs.isEmpty {
			let kept = Dictionary(grouping: runs, by: \.label).sorted { $0.key < $1.key }
			let first = Dictionary(grouping: runs.filter { !$0.open }) { $0.project.description + "/" + $0.role + "/" + ($0.task.isEmpty ? "plan " + $0.plan : $0.task) }.values.compactMap { $0.first }
			let roles = Dictionary(grouping: first, by: \.role).sorted { $0.key < $1.key }
			let climbed = kept.filter { $0.value.contains { $0.escalated } }
			func share(_ held: [Run]) -> String { held.isEmpty ? "-" : "\(held.filter(\.passed).count * 100 / held.count) % of \(held.count)" }
			groups.append(Cluster(title: "Runs by role and model", lines: kept.map { entry in
				let outcomes = Dictionary(grouping: entry.value) { $0.open ? "running" : $0.outcome }.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
				return Line(label: entry.key, value: "\(entry.value.count) runs · " + outcomes.map { "\($0.key) \($0.value.count)" }.joined(separator: ", "))
			}, trends: [Trend(title: "runs per day", values: series(Dictionary(grouping: runs, by: \.day).map { [$0.key, Int64($0.value.count)] as [Any?] }))],
				bars: kept.map { Bar(label: $0.key, value: $0.value.count, failed: $0.value.filter { !$0.open && !$0.passed }.count) }))
			groups.append(Cluster(title: "Passed first time", lines: [Line(label: "every role", value: share(first))] + roles.map { Line(label: $0.key, value: share($0.value)) },
				bars: roles.map { Bar(label: $0.key, value: $0.value.count, failed: $0.value.filter { !$0.passed }.count) }))
			groups.append(Cluster(title: "Escalations", lines: [Line(label: "runs started a rung up", value: "\(runs.filter(\.escalated).count) of \(runs.count)")] + kept.map { Line(label: $0.key, value: "\($0.value.filter(\.escalated).count) of \($0.value.count)") },
				bars: climbed.map { Bar(label: $0.key, value: $0.value.filter(\.escalated).count) }))
			groups.append(Cluster(title: "Run tokens and tool calls", lines: kept.sorted { $0.value.reduce(0) { $0 + $1.tokens } > $1.value.reduce(0) { $0 + $1.tokens } }.map { entry in
				Line(label: entry.key, value: count(entry.value.reduce(0) { $0 + $1.tokens }) + " · in " + count(entry.value.reduce(0) { $0 + $1.tokensIn }) + " · out " + count(entry.value.reduce(0) { $0 + $1.tokensOut }) + " · \(entry.value.reduce(0) { $0 + $1.calls }) calls · \(entry.value.reduce(0) { $0 + $1.turns }) turns")
			}, trends: [Trend(title: "k tokens of the runs per day", values: series(Dictionary(grouping: runs, by: \.day).map { [$0.key, Int64($0.value.reduce(0) { $0 + $1.tokens } / 1000)] as [Any?] })), Trend(title: "tool calls of the runs per day", values: series(Dictionary(grouping: runs, by: \.day).map { [$0.key, Int64($0.value.reduce(0) { $0 + $1.calls })] as [Any?] }))],
				bars: kept.map { Bar(label: $0.key, value: $0.value.reduce(0) { $0 + $1.tokens }) }))
		}
		if project.isEmpty {
			let rows = store.rows("SELECT p.root, count(*), coalesce(sum(o.first_pass), 0), count(o.first_pass), coalesce((SELECT sum(m.input + m.output + m.cache_write + m.cache_read) FROM task_outcome_models m WHERE m.project_id = o.project_id), 0) FROM task_outcomes o JOIN projects p ON p.id = o.project_id GROUP BY o.project_id ORDER BY 2 DESC LIMIT 12")
			groups.append(Cluster(title: "By project", lines: rows.map { Line(label: ($0.text(0) as NSString).lastPathComponent, value: "\($0.int(1)) tasks · first pass " + ($0.int(3) == 0 ? "-" : "\($0.int(2) * 100 / $0.int(3)) %") + " · " + count($0.int(4)) + " tokens") }))
		}
		return groups
	}
}

extension Insight.Finding {
	init(row: [Any?]) {
		self.init(id: row.int(0), kind: row.text(1), title: row.text(2), count: row.int(3), sessions: row.int(4), seconds: row.real(5), tokens: row.real(6), status: row.text(7), proposal: row.text(8), name: row.text(9), path: row.text(10), code: row.text(11))
	}
}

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
		var files: [String: Int] = [:]
		var commands: [String: Int] = [:]
		var skills: [String: Int] = [:]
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
		let points: [Double]
		let most: Int
		let all: Int

		init(title: String, values: [Int]) {
			self.title = title
			self.values = values
			most = values.max() ?? 0
			all = values.reduce(0, +)
			points = values.map { Double($0) / Double(max(values.max() ?? 0, 1)) }
		}
	}

	struct Bar: Equatable {
		let label: String
		let value: Int
		var failed = 0
		var timeouts = 0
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
		let reason: String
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
		var timeouts = 0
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
		var top = 1
		var peak = 1
	}

	enum Target: Equatable {
		case none
		case task(String, String)
		case file(String)
		case commit(String, String)
		case box(String)

		var key: String {
			switch self {
			case .none: return ""
			case .task(let root, let id): return "t" + root + id
			case .file(let path): return "f" + path
			case .commit(let root, let sha): return "c" + root + sha
			case .box(let id): return "b" + id
			}
		}
	}

	struct Item: Identifiable, Equatable {
		let label: String
		let value: Int
		var failed = 0
		var timeouts = 0
		var note = ""
		var at: Date?
		var target = Target.none

		var id: String { label + target.key }
	}

	struct Rank: Identifiable, Equatable {
		let title: String
		let unit: String
		let tip: String
		var items: [Item]

		var id: String { title }
	}

	struct Figures: Equatable {
		var looped = false
		var first: Int?
		var landed = 0
		var taken = 0
		var tokens = 0
		var before = 0
		var questions = 0
		var stale = 0
		var drafts = 0
	}

	struct Alive: Equatable {
		var working = 0
		var sessions = 0
		var up = false
		var owner = false
	}

	struct Ask {
		let agents: [Agent]
		let project: String
		let wanted: String
		let known: [String: Tally]
		let found: [String: String]
		let boxed: [Box]
		let held: [String: [String]]
		let signs: [String: String]
		let shown: Set<String>
		let runs: String
		let home: String
		let range: Int
	}

	struct Reading {
		var parts: Set<String> = []
		var signs: [String: String] = [:]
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
		var waits: [String] = []
		var stale: [String: String] = [:]
		var phases: [Phase] = []
		var pass: Pass?
		var appraisals: [Appraisal] = []
		var doubt = Doubt()
		var figures = Figures()
		var alive = Alive()
		var used: [Rank] = []
		var latest: [Rank] = []
	}

	struct Doubt: Equatable {
		var challenges = 0
		var proposals = 0

		var count: Int { challenges + proposals }
	}

	static let whole: Set<String> = ["architecture", "design"]
	static let charted: Set<String> = ["Runs by role and model", "Passed first time", "Escalations", "Run tokens and tool calls"]
	static let stages: [(id: String, title: String, charts: Set<String>)] = [("plan", "Plan", []), ("spec", "Spec", []), ("lead", "Project lead", Set(["Runs per day", "Rounds per task"]).union(charted)), ("worker", "Worker", Set(["Tokens by role", "Tokens by model"]).union(charted)),
		("tester", "Tester", Set(["Failures by cause", "First pass"]).union(charted)), ("reviewer", "Reviewer", Set(["First pass", "Rounds per task"]).union(charted)), ("landed", "Landed", ["Runs per day", "Time to land"]), ("review", "Process review", [])]
	static let staged = ["planner": "spec", "lead": "lead", "tester": "tester", "worker": "worker", "reviewer": "reviewer"]
	static let acts = ["Read": "reads", "Write": "writes", "Edit": "edits", "MultiEdit": "edits", "NotebookEdit": "edits"]
	static let tables = ["projects", "tasks", "task_revisions", "task_notes", "task_gates", "task_outcomes", "task_outcome_models", "memory_records", "memory_candidates", "vectors", "files", "symbols", "reviews", "questions", "scout_items", "improve_runs"]
	static let outside = "(?1 = '' OR p.root = ?1)"
	static let landed = "WITH landed AS (SELECT t.project_id AS pid, t.id AS tid, t.created_at AS made, (SELECT max(r.at) FROM task_revisions r WHERE r.project_id = t.project_id AND r.task_id = t.id AND r.key = 'status' AND r.to_value = 'done') AS at FROM tasks t JOIN projects p ON p.id = t.project_id WHERE t.status = 'done' AND " + outside + ") "

	static let ranges = [7, 14, 30, 90]
	static let sections = ["used", "process", "boxes", "running", "history", "review", "measures"]
	static let initial: Set<String> = ["used", "running"]
	static let window = 6_000_000
	static let verbs: Set<String> = ["just", "slybar", "slyed", "slycbar", "git", "pnpm", "gh", "swift", "docker", "go"]
	static let stamp: ISO8601DateFormatter = {
		let made = ISO8601DateFormatter()
		made.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		return made
	}()
	static let plain = ISO8601DateFormatter()
	static let dated: ISO8601DateFormatter = {
		let made = ISO8601DateFormatter()
		made.formatOptions = [.withFullDate]
		return made
	}()

	static func elapsed(_ row: [Any?]) -> Double {
		guard let end = plain.date(from: row.text(0)), let start = plain.date(from: row.text(1)) else { return 0 }
		return end.timeIntervalSince(start)
	}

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
	@Published var waits: [String] = []
	@Published var stale: [String: String] = [:]
	@Published var phases: [Phase] = []
	@Published var pass: Pass?
	@Published var appraisals: [Appraisal] = []
	@Published var doubt = Doubt()
	@Published var stage = ""
	@Published var opened = "" {
		didSet {
			if !opened.isEmpty { shown.insert("boxes") }
		}
	}
	@Published var shown: Set<String> = Insight.initial {
		didSet { load() }
	}
	@Published var figures = Figures()
	@Published var alive = Alive()
	@Published var used: [Rank] = []
	@Published var latest: [Rank] = []
	@Published var draft = ""
	@Published var revisions: [Revision] = []
	@Published var picked: [Int] = []
	@Published var diffed = ""
	@Published var asked: Set<Int> = []
	@Published var inspired: [Int: [Find]] = [:]
	@Published var taken: Set<Int> = []
	var tallies: [String: Tally] = [:]
	var located: [String: String] = [:]
	var signs: [String: String] = [:]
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

	static func slot(_ project: String) -> String {
		"split.insight." + (project.isEmpty ? "all" : project)
	}

	func apply(_ read: Reading) {
		signs.merge(read.signs) { _, new in new }
		if read.parts.contains("live") {
			tallies = read.tallies
			located = read.located
			if projects != read.projects { projects = read.projects }
			if days != read.days { days = read.days }
			if alive != read.alive { alive = read.alive }
		}
		if read.parts.contains("hands") {
			if hands != read.hands { hands = read.hands }
			if loose != read.loose { loose = read.loose }
			if held != read.held { held = read.held }
		}
		if read.parts.contains("boxes") {
			if boxes != read.boxes { boxes = read.boxes }
			if trouble != read.trouble { trouble = read.trouble }
		}
		if read.parts.contains("flow") {
			if stale != read.stale { stale = read.stale }
			if waits != read.waits { waits = read.waits }
			if pass != read.pass { pass = read.pass }
			if doubt != read.doubt { doubt = read.doubt }
			if courses != read.courses { courses = read.courses }
			if spans != read.spans { spans = read.spans }
			if phases != read.phases { phases = read.phases }
			if figures != read.figures { figures = read.figures }
		}
		if read.parts.contains("used") {
			if used != read.used { used = read.used }
			if latest != read.latest { latest = read.latest }
		}
		if read.parts.contains("history"), history != read.history {
			history = read.history
		}
		if read.parts.contains("review") {
			if pass != read.pass { pass = read.pass }
			if appraisals != read.appraisals { appraisals = read.appraisals }
		}
		if read.parts.contains("measures"), measures != read.measures {
			measures = read.measures
		}
	}

	func restore(_ splits: [String: Double]) {
		let kept = splits[Insight.slot(project)].map { mask in Set(Insight.sections.enumerated().filter { Int(mask) >> $0.offset & 1 == 1 }.map(\.element)) } ?? Insight.initial
		if shown != kept {
			shown = kept
		}
	}

	func toggle(_ name: String) -> String {
		if shown.contains(name) {
			shown.remove(name)
		} else {
			shown.insert(name)
		}
		return String(format: "%.3f", Double(Insight.sections.enumerated().reduce(0) { $0 | (shown.contains($1.element) ? 1 << $1.offset : 0) }))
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
		var cropped = false
		if tally.read == 0, size > window {
			tally.read = size - window
			cropped = true
		}
		while tally.read < size {
			handle.seek(toFileOffset: UInt64(tally.read))
			let data = handle.readData(ofLength: 8_000_000)
			let cut = data.lastIndex(of: 10).map { $0 - data.startIndex + 1 } ?? (data.count == 8_000_000 ? data.count : 0)
			guard cut > 0 else { break }
			tally.read += cut
			var lines = String(decoding: data.prefix(cut), as: UTF8.self).split(separator: "\n")
			if cropped {
				lines = Array(lines.dropFirst())
				cropped = false
			}
			for line in lines {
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
					tally.first = (entry["timestamp"] as? String).flatMap { Insight.stamp.date(from: $0) }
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
					guard let name = block["name"] as? String, let id = block["id"] as? String, tally.named.updateValue(name, forKey: id) == nil else { continue }
					tally.tools[name, default: 0] += 1
					if name == "Bash", let command = input["command"] as? String {
						tally.commands[head(command), default: 0] += 1
					}
					if name == "Skill", let skill = input["skill"] as? String {
						tally.skills["skill " + skill, default: 0] += 1
					}
					if name == "Task" || name == "Agent", let kind = input["subagent_type"] as? String {
						tally.skills["agent " + kind, default: 0] += 1
					}
					guard let act = Insight.acts[name], let path = input["file_path"] as? String ?? input["notebook_path"] as? String else { continue }
					tally.files[path, default: 0] += 1
					tally.touched.removeAll { $0.0 == path }
					tally.touched.insert((path, act), at: 0)
				}
			}
			tally.touched = Array(tally.touched.prefix(40))
		}
		return tally
	}

	static let signing = "SELECT (SELECT count(*) || '/' || coalesce(max(updated_at), '') FROM tasks), (SELECT coalesce(max(id), 0) FROM task_revisions), (SELECT count(*) || '/' || coalesce(max(at), '') FROM task_notes), (SELECT count(*) || '/' || coalesce(max(at), '') FROM task_gates), (SELECT count(*) || '/' || coalesce(max(at), '') FROM task_outcomes), (SELECT count(*) FROM task_outcome_models), (SELECT count(*) || '/' || coalesce(sum(answer IS NULL), 0) || '/' || coalesce(max(answered_at), '') FROM questions), (SELECT count(*) || '/' || coalesce(sum(status = 'waiting'), 0) FROM memory_candidates), (SELECT coalesce(max(id), 0) FROM improve_runs), (SELECT count(*) || '/' || coalesce(sum(status != 'new'), 0) FROM improve_findings), (SELECT count(*) FROM projects)"
	static let graphing = "SELECT (SELECT count(*) || '/' || coalesce(max(at)::text, '') FROM nodes WHERE kind IN ('run', 'process review', 'commit') AND ($1::int IS NULL OR project = $1::int)), (SELECT count(*) || '/' || coalesce(max(rev), 0) FROM revisions WHERE kind IN ('plan', 'spec', 'architecture', 'design') AND change ->> 'box' = 'put' AND ($1::int IS NULL OR project = $1::int)), (SELECT count(*) || '/' || coalesce(max(seq), 0) FROM edges WHERE rel IN ('stale since', 'landed in', 'proposed') AND ($1::int IS NULL OR project = $1::int))"
	static let kinds = "('architecture', 'design', 'plan', 'spec')"

	static func head(_ command: String) -> String {
		let words = command.split(whereSeparator: { $0 == " " || $0 == "\n" }).prefix(2).map(String.init)
		guard let first = words.first else { return "" }
		let name = (first as NSString).lastPathComponent
		return verbs.contains(name) && words.count > 1 ? name + " " + words[1] : name
	}

	static func moment(_ text: String) -> Date? {
		stamp.date(from: text) ?? plain.date(from: text)
	}

	static func read(_ ask: Ask, _ publish: @escaping (Reading, Bool) -> Void) {
		let fm = FileManager.default
		let store = library()
		let graph = Insight.graph()
		let listed = store?.rows("SELECT id, root FROM projects ORDER BY root") ?? []
		let roots = listed.map { $0.text(1) }
		let names = Dictionary(listed.map { ($0.int(0), $0.text(1)) }) { first, _ in first }
		let pid = ask.project.isEmpty ? nil : listed.first { $0.text(1) == ask.project }?.int(0)
		let scoped = ask.project.isEmpty || pid != nil
		let days = (0..<ask.range).map { dated.string(from: Date().addingTimeInterval(-Double(ask.range - 1 - $0) * 86400)) }
		let sql = store?.rows(signing).first.map { $0.map { "\($0 ?? "")" }.joined(separator: "/") } ?? ""
		let seen = scoped ? graph?.rows(graphing, [pid]).first.map { $0.map { "\($0 ?? "")" } } : nil
		let base = [ask.project, "\(ask.range)", days.last ?? "", sql].joined(separator: "|")
		let nodes = seen?[0] ?? "", edits = seen?[1] ?? "", edges = seen?[2] ?? ""
		var held = ask.signs
		var made = Reading()
		func fresh(_ part: String, _ key: String) -> Bool {
			guard held[part] != key else { return false }
			held[part] = key
			made.signs[part] = key
			made.parts.insert(part)
			return true
		}
		made.days = days
		made.projects = roots
		made.parts.insert("live")
		var alive: [String: Int] = [:]
		var lit: Set<String> = []
		for line in String(decoding: call("/bin/ps", ["-axo", "pid=,command="]).out, as: UTF8.self).split(separator: "\n") {
			if line.contains("--session-id"), let hit = line.firstMatch(of: #/^\s*(\d+)\s.*--session-id\s+([0-9a-fA-F-]{36})/#), let pid = Int(hit.1) {
				alive[String(hit.2).lowercased()] = pid
			}
			if line.contains("slyed improve"), line.contains(#/slyed improve(?: --|\s*$)/#) {
				lit.insert("review")
			}
			if line.contains("slyed tasks plan") {
				lit.insert("plan")
			}
		}
		var workers: [(session: String, stem: String, pid: Int, log: String)] = []
		for name in ((try? fm.contentsOfDirectory(atPath: ask.runs)) ?? []).sorted() where name.hasSuffix(".session") {
			let session = ((try? String(contentsOfFile: ask.runs + "/" + name, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
			guard let pid = alive[session] else { continue }
			var log = ask.found[session] ?? ""
			if log.isEmpty, ask.shown.contains("running") || ask.shown.contains("used") {
				let folders: [String] = (try? fm.contentsOfDirectory(atPath: ask.home + "/projects")) ?? []
				log = folders.map { ask.home + "/projects/" + $0 + "/" + session + ".jsonl" }.first { fm.fileExists(atPath: $0) } ?? ""
			}
			made.located[session] = log
			workers.append((session, String(name.dropLast(8)), pid, log))
		}
		made.alive = Alive(working: workers.count, sessions: ask.agents.count, up: !(seen?.joined().isEmpty ?? true), owner: graph?.remote ?? false)
		let hands = ask.shown.contains("running")
		let wanting = hands || ask.shown.contains("used")
		if wanting {
			for agent in ask.agents {
				for log in agent.logs.enumerated() where log.offset > 0 || ask.shown.contains("used") {
					made.tallies[log.element] = tally(log.element, ask.known[log.element])
				}
			}
			for one in workers where !one.log.isEmpty {
				made.tallies[one.log] = tally(one.log, ask.known[one.log])
			}
		}
		if hands {
			made.parts.insert("hands")
			let key = [sql, edges, ask.agents.map(\.sid).joined(separator: ","), workers.map(\.session).joined(separator: ",")].joined(separator: "|")
			var holds = ask.held
			if held["held"] != key {
				held["held"] = key
				made.signs["held"] = key
				holds = [:]
				for root in roots {
					for row in taskRows(root, ["title", "status", "session"]) where ["doing", "review", "testing", "blocked"].contains(row["status"] ?? "") && !(row["session"] ?? "").isEmpty {
						for agent in ask.agents where agent.sid == row["session"] || agent.name == row["session"] {
							holds[agent.sid, default: []].append("#" + (row["id"] ?? "") + " " + (row["title"] ?? ""))
						}
					}
				}
			}
			made.held = holds
			func hand(_ log: String, _ id: String, _ role: String, _ named: String, _ task: String, _ started: Date?, _ busy: Bool, _ worker: Agent?) -> Hand {
				let counted = made.tallies[log] ?? Tally()
				let files = Array(counted.touched.prefix(6))
				return Hand(id: id, role: role, model: counted.model.isEmpty ? named : counted.model, task: task, started: started ?? counted.first, spent: counted.spent, files: files.map(\.0), acts: Dictionary(files) { first, _ in first }, busy: busy, worker: worker, log: log)
			}
			for agent in ask.agents {
				for log in agent.logs.dropFirst() {
					let meta = fm.contents(atPath: String(log.dropLast(6)) + ".meta.json").flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } ?? [:]
					let there = hand(log, log, meta["agentType"] as? String ?? "agent", meta["model"] as? String ?? "", (holds[agent.sid] ?? []).joined(separator: ", "), nil, meta["finished"] as? Bool != true, nil)
					made.hands[agent.sid, default: []].append(there)
				}
			}
			for one in workers {
				let repo = one.stem.split(separator: "-").dropLast().joined(separator: "-")
				let titled = roots.lazy.filter { ($0 as NSString).lastPathComponent == repo }.compactMap { root in taskRows(root, ["title", "session"]).first { $0["session"] == one.session } }.first.map { "#" + ($0["id"] ?? "") + " " + ($0["title"] ?? "") } ?? "#" + (one.stem.split(separator: "-").last.map(String.init) ?? "")
				let owner = store?.rows("SELECT from_value FROM task_revisions WHERE key = 'session' AND to_value = ? ORDER BY id DESC LIMIT 1", [one.session]).first?.text(0) ?? ""
				let parent = ask.agents.first { !owner.isEmpty && ($0.sid == owner || $0.name == owner) }?.sid
				let started = (try? fm.attributesOfItem(atPath: ask.runs + "/" + one.stem + ".prompt")[.modificationDate]) as? Date
				let worker = Agent(id: one.pid, name: one.stem, dir: "", status: "busy", files: [], acts: [:], socket: "", last: "", questions: [], sid: one.session, logs: [one.log], since: 0, check: nil)
				let there = hand(one.log, one.session, "worker", "", titled, started, true, worker)
				if let parent {
					made.hands[parent, default: []].append(there)
				} else {
					made.loose.append(there)
				}
			}
		}
		func send(_ last: Bool) {
			publish(made, last)
			made.parts = []
			made.signs = [:]
		}
		guard let store, scoped else {
			send(true)
			return
		}
		var shared: [Run]?
		func runs() -> [Run] {
			if shared == nil { shared = running(graph, pid) }
			return shared ?? []
		}
		made.parts.insert("boxes")
		if let graph, let pid {
			if fresh("boxes", ask.project + "|" + edits) {
				made.boxes = boxing(graph, pid)
			} else {
				made.parts.remove("boxes")
			}
		} else if !ask.project.isEmpty {
			made.trouble = "the graph store did not answer"
		}
		let shelved = made.parts.contains("boxes") ? made.boxes : ask.boxed
		if fresh("flow", [base, nodes, edits, edges, lit.sorted().joined(separator: ",")].joined(separator: "|")) {
			made.stale = staling(graph, pid)
			made.waits = ask.project.isEmpty ? [] : String(decoding: call(Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? "", ["loop", "status", "--here"], dir: ask.project).out, as: UTF8.self).components(separatedBy: "\n").drop { $0 != "waits" }.dropFirst().prefix { $0.hasPrefix("  ") }.map { $0.trimmingCharacters(in: .whitespaces) }
			made.pass = reviewing(store, ask.project)
			made.doubt = doubting(store, ask.project)
			let tail = runs()
			let coursed = coursing(store, graph, pid, ask.project, days, tail)
			made.courses = coursed.courses
			made.spans = coursed.spans
			made.phases = staging(store, ask.project, shelved, made.stale, made.pass, lit, tail)
			made.figures = figuring(store, ask.project, days, made.stale)
			made.figures.looped = !tail.isEmpty
		}
		send(false)
		if ask.shown.contains("used"), fresh("used", [base, nodes, edits, edges, "\(made.tallies.values.reduce(0) { $0 + $1.read })"].joined(separator: "|")) {
			let ranked = ranking(store, graph, ask.project, pid, days, runs(), made.tallies, names)
			made.used = ranked.used
			made.latest = ranked.latest
			send(false)
		}
		if ask.shown.contains("history"), fresh("history", [base, nodes].joined(separator: "|")) {
			made.history = tracing(store, ask.project, days, runs())
			send(false)
		}
		if ask.shown.contains("review"), fresh("review", [base, nodes, edges].joined(separator: "|")) {
			made.pass = reviewing(store, ask.project)
			made.appraisals = appraising(store, graph, pid)
			send(false)
		}
		if ask.shown.contains("measures") {
			let wide = graph?.rows("SELECT string_agg(relname || ':' || n_tup_ins || '.' || n_tup_upd || '.' || n_tup_del, ',' ORDER BY relname) FROM pg_stat_user_tables WHERE relname IN ('nodes', 'edges', 'revisions', 'blobs', 'file_revisions')").first?.text(0) ?? ""
			if fresh("measures", [base, ask.wanted, String(store.rows("SELECT coalesce(max(id), 0) FROM task_revisions").first?.int(0) ?? 0), wide].joined(separator: "|")) {
				made.measures = measuring(store, graph, ask.project, ask.wanted)
				send(false)
			}
		}
		send(true)
	}

	static func boxing(_ graph: GraphStore, _ project: Int) -> [Box] {
		graph.rows("SELECT n.kind, n.id, coalesce(r.rev, 0), coalesce(r.at, ''), coalesce(r.who, ''), n.attrs ->> 'text' FROM nodes n LEFT JOIN LATERAL (SELECT rev, to_char(at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') AS at, who FROM revisions v WHERE v.project = n.project AND v.kind = n.kind AND v.id = n.id AND v.change ->> 'box' = 'put' ORDER BY rev DESC LIMIT 1) r ON true WHERE n.project = $1::int AND n.kind IN " + kinds + " AND n.attrs ->> 'text' IS NOT NULL ORDER BY array_position(ARRAY['architecture', 'design', 'plan', 'spec'], n.kind), CASE WHEN n.id ~ '^[0-9]+$' THEN n.id::int ELSE 0 END", [project]).map { row in
			let title = String((row.text(5).components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "# ")).prefix(80))
			return Box(kind: row.text(0), number: row.text(1), revision: row.int(2), at: row.text(3), who: row.text(4), title: title, text: row.text(5))
		}
	}

	static func staling(_ graph: GraphStore?, _ project: Int?) -> [String: String] {
		guard let project, let graph else { return [:] }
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

	static func running(_ graph: GraphStore?, _ project: Int?) -> [Run] {
		guard let graph else { return [] }
		return graph.rows("SELECT project, id, attrs::text FROM nodes WHERE kind = 'run' AND ($1::int IS NULL OR project = $1::int) ORDER BY attrs ->> 'start', id", [project]).compactMap { row in
			guard let attrs = (try? JSONSerialization.jsonObject(with: Data(row.text(2).utf8))) as? [String: Any] else { return nil }
			return Run(project: row.int(0), id: row.text(1), role: attrs["role"] as? String ?? "", task: attrs["task"] as? String ?? "", plan: attrs["plan"] as? String ?? "", model: attrs["model"] as? String ?? "", outcome: attrs["outcome"] as? String ?? "", reason: attrs["reason"] as? String ?? "",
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

	static func appraising(_ store: Store, _ graph: GraphStore?, _ project: Int?) -> [Appraisal] {
		guard let graph else { return [] }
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

	static func figuring(_ store: Store, _ project: String, _ days: [String], _ stale: [String: String]) -> Figures {
		func number(_ sql: String, _ args: [Any?]) -> Int { store.rows(sql, args).first?.int(0) ?? 0 }
		let prior = dated.string(from: Date().addingTimeInterval(-Double(2 * days.count - 1) * 86400))
		let first = store.rows(landed + "SELECT coalesce(sum(CASE WHEN o.first_pass THEN 1 ELSE 0 END), 0), count(o.first_pass) FROM landed l JOIN task_outcomes o ON o.project_id = l.pid AND o.task_id = l.tid WHERE l.at >= ?2", [project, days[0]]).first
		let spent = "SELECT coalesce(sum(m.input + m.output + m.cache_write + m.cache_read), 0) FROM landed l JOIN task_outcome_models m ON m.project_id = l.pid AND m.task_id = l.tid WHERE l.at >= ?2 AND l.at < ?3"
		let judged = first?.int(1) ?? 0
		return Figures(first: judged == 0 ? nil : (first?.int(0) ?? 0) * 100 / judged, landed: number(landed + "SELECT count(*) FROM landed WHERE at >= ?2", [project, days[0]]),
			taken: number("SELECT count(DISTINCT r.project_id || '/' || r.task_id) FROM task_revisions r JOIN projects p ON p.id = r.project_id WHERE r.key = 'status' AND r.to_value = 'doing' AND r.at >= ?2 AND " + outside, [project, days[0]]),
			tokens: number(landed + spent, [project, days[0], "9"]), before: number(landed + spent, [project, prior, days[0]]),
			questions: number("SELECT count(*) FROM questions q JOIN projects p ON p.id = q.project_id WHERE q.answer IS NULL AND q.skipped_at IS NULL AND " + outside, [project]),
			stale: stale.keys.filter { $0.hasPrefix("task:") }.count,
			drafts: number("SELECT count(*) FROM memory_candidates c JOIN projects p ON p.id = c.project_id WHERE c.status = 'waiting' AND c.session != 'challenge' AND c.reason != '' AND " + outside, [project]))
	}

	static func ranking(_ store: Store, _ graph: GraphStore?, _ project: String, _ pid: Int?, _ days: [String], _ runs: [Run], _ tallies: [String: Tally], _ roots: [Int: String]) -> (used: [Rank], latest: [Rank]) {
		func top(_ counts: [String: Int], _ make: (String, Int) -> Item) -> [Item] {
			counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(6).map { make($0.key, $0.value) }
		}
		var tools: [String: Int] = [:]
		var failed: [String: Int] = [:]
		var files: [String: Int] = [:]
		var commands: [String: Int] = [:]
		var skills: [String: Int] = [:]
		for one in tallies.values {
			for (name, count) in one.tools {
				let label = name.components(separatedBy: "__").last ?? name
				tools[label, default: 0] += count
				failed[label, default: 0] += one.failed[name] ?? 0
			}
			files.merge(one.files, uniquingKeysWith: +)
			commands.merge(one.commands, uniquingKeysWith: +)
			skills.merge(one.skills, uniquingKeysWith: +)
		}
		let spent = store.rows(landed + "SELECT m.model, sum(m.input + m.output + m.cache_write + m.cache_read) FROM landed l JOIN task_outcome_models m ON m.project_id = l.pid AND m.task_id = l.tid WHERE l.at >= ?2 GROUP BY 1 ORDER BY 2 DESC LIMIT 6", [project, days[0]])
		let ranged = Dictionary(grouping: runs.filter { $0.day >= days[0] }, by: \.role)
		let used = [
			Rank(title: "Tools", unit: "calls", tip: "Tools by calls in the transcripts of the sessions running now, a failed call in red", items: top(tools) { Item(label: $0, value: $1, failed: failed[$0] ?? 0) }),
			Rank(title: "Models", unit: "tokens", tip: "Models by tokens, over the tasks landed in the range", items: spent.map { Item(label: $0.text(0).replacingOccurrences(of: "claude-", with: ""), value: $0.int(1)) }),
			Rank(title: "Roles", unit: "runs", tip: "Roles by runs started in the range, a run that did not pass in red", items: ranged.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.prefix(6).map { Item(label: $0.key, value: $0.value.count, failed: $0.value.filter { !$0.open && !$0.passed }.count, timeouts: $0.value.filter { $0.outcome == "timeout" }.count) }),
			Rank(title: "Files", unit: "touches", tip: "Files read, written or edited most in the transcripts of the sessions running now, click to open", items: top(files) { Item(label: ($0 as NSString).lastPathComponent, value: $1, note: ($0 as NSString).deletingLastPathComponent, target: .file($0)) }),
			Rank(title: "Commands", unit: "runs", tip: "Shell commands run most in the transcripts of the sessions running now", items: top(commands) { Item(label: $0, value: $1) }),
			Rank(title: "Skills and agents", unit: "uses", tip: "Skills and subagents invoked most in the transcripts of the sessions running now", items: top(skills) { Item(label: $0, value: $1) })]
		let tail = runs.filter { !$0.start.isEmpty }.suffix(6).reversed().map { run in
			Item(label: run.role + " · " + (run.task.isEmpty ? "plan " + run.plan : "#" + run.task), value: 0, failed: !run.open && !run.passed ? 1 : 0, note: run.open ? "running" : run.outcome == "timeout" ? "timeout, " + run.reason : run.outcome, at: moment(run.start), target: run.task.isEmpty ? .none : .task(roots[run.project] ?? "", run.task))
		}
		let commits = graph?.rows("SELECT e.project, e.target, c.attrs ->> 'subject', c.attrs ->> 'at' FROM (SELECT DISTINCT project, target FROM edges WHERE rel = 'landed in' AND target_kind = 'commit' AND ($1::int IS NULL OR project = $1::int)) e JOIN nodes c ON c.project = e.project AND c.kind = 'commit' AND c.id = e.target ORDER BY 4 DESC LIMIT 6", [pid]) ?? []
		let boxes = graph?.rows("SELECT project, kind, id, who, to_char(at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') FROM revisions WHERE kind IN " + kinds + " AND change ->> 'box' = 'put' AND ($1::int IS NULL OR project = $1::int) ORDER BY rev DESC LIMIT 6", [pid]) ?? []
		let asked = store.rows("SELECT q.task_id, q.label, q.text, q.answered_at, p.root FROM questions q JOIN projects p ON p.id = q.project_id WHERE q.answer IS NOT NULL AND q.answered_at IS NOT NULL AND " + outside + " ORDER BY q.answered_at DESC LIMIT 6", [project])
		let latest = [
			Rank(title: "Latest runs", unit: "", tip: "The last runs of the loop, click to read the task", items: tail),
			Rank(title: "Latest landed", unit: "", tip: "The last commits a task landed in, click to see its files", items: commits.map { Item(label: $0.text(2), value: 0, at: moment($0.text(3)), target: .commit(roots[$0.int(0)] ?? "", $0.text(1))) }),
			Rank(title: "Latest box revisions", unit: "", tip: "The last revisions put to a plan, spec, architecture or design", items: boxes.map { Item(label: whole.contains($0.text(1)) ? $0.text(1) : $0.text(1) + " " + $0.text(2), value: 0, note: $0.text(3), at: moment($0.text(4)), target: pid == nil ? .none : .box($0.text(1) + ":" + $0.text(2))) }),
			Rank(title: "Latest answered", unit: "", tip: "The last questions answered, click to read the task they belong to", items: asked.map { Item(label: String($0.text(2).replacingOccurrences(of: "\n", with: " ").prefix(90)), value: 0, note: $0.text(1), at: moment($0.text(3)), target: $0.has(0) ? .task($0.text(4), String($0.int(0))) : .none) })]
		return (used, latest)
	}

	static func measuring(_ store: Store, _ stored: GraphStore?, _ project: String, _ wanted: String) -> [Cluster] {
		let size = ((try? FileManager.default.attributesOfItem(atPath: database)[.size]) as? NSNumber)?.int64Value ?? 0
		func number(_ sql: String, _ args: [Any?] = []) -> Int { store.rows(sql, args).first?.int(0) ?? 0 }
		let graph: [Line] = stored.map { held in
			let counts = held.counts()
			return [Line(label: "cluster", value: "running"), Line(label: "owner", value: held.remote ? "yes" : "no"), Line(label: "version", value: held.version), Line(label: "nodes", value: "\(counts.nodes)"), Line(label: "edges", value: "\(counts.edges)"), Line(label: "revisions", value: "\(counts.revisions)"), Line(label: "blobs", value: "\(counts.blobs)"),
				Line(label: "file revisions", value: "\(counts.files)"), Line(label: "blob bytes", value: ByteCountFormatter.string(fromByteCount: Int64(counts.bytes), countStyle: .file)), Line(label: "vectors", value: held.vectors ? "yes" : "no"), Line(label: "socket", value: held.cluster.socket), Line(label: "home", value: held.cluster.home)]
		} ?? [Line(label: "graph store", value: "did not answer, slyed store status says why")]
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

	static func coursing(_ store: Store, _ graph: GraphStore?, _ pid: Int?, _ project: String, _ days: [String], _ runs: [Run]) -> (courses: [String: Course], spans: [String: [Int]]) {
		let index = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($0.element, $0.offset) })
		var courses = Dictionary(uniqueKeysWithValues: stages.map { ($0.id, Course(days: Array(repeating: Day(), count: days.count))) })
		var spans: [String: [Int]] = [:]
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
					course.days[at].timeouts += run.outcome == "timeout" ? 1 : 0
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
				guard !run.open, let began = Insight.stamp.date(from: run.start), let ended = Insight.stamp.date(from: run.end) else { return nil }
				return ended.timeIntervalSince(began)
			}.sorted()
			course.median = lasted.isEmpty ? nil : lasted[lasted.count / 2]
			courses[stage] = course
		}
		if let graph, project.isEmpty || pid != nil {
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
		let over = store.rows(landed + "SELECT at, made FROM landed WHERE at IS NOT NULL AND at >= ?2", [project, days[0]]).map { elapsed($0) }.filter { $0 > 0 }.sorted()
		courses["landed"]?.median = over.isEmpty ? nil : over[over.count / 2]
		for row in store.rows(landed + "SELECT substr(CAST(l.at AS text), 1, 10), sum(m.input + m.output + m.cache_write + m.cache_read) FROM landed l JOIN task_outcome_models m ON m.project_id = l.pid AND m.task_id = l.tid WHERE l.at >= ?2 GROUP BY 1", [project, days[0]]) {
			guard let at = index[row.text(0)] else { continue }
			courses["landed"]?.days[at].tokens += row.int(1)
			courses["landed"]?.tokens += row.int(1)
		}
		if let graph, project.isEmpty || pid != nil {
			for row in graph.rows("SELECT substr(attrs ->> 'at', 1, 10), count(*) FROM nodes WHERE kind = 'process review' AND ($1::int IS NULL OR project = $1::int) GROUP BY 1", [pid]) {
				guard let at = index[row.text(0)] else { continue }
				courses["review"]?.days[at].plain += row.int(1)
				courses["review"]?.runs += row.int(1)
			}
		}
		for (key, course) in courses {
			courses[key]?.top = max(course.days.map(\.total).max() ?? 0, 1)
			courses[key]?.peak = max(course.days.map(\.tokens).max() ?? 0, 1)
		}
		return (courses, spans)
	}

	static func tracing(_ store: Store, _ project: String, _ days: [String], _ runs: [Run]) -> [Cluster] {
		func series(_ rows: [[Any?]]) -> [Int] {
			let by = Dictionary(rows.map { ($0.text(0), $0.int(1)) }) { first, _ in first }
			return days.map { by[$0] ?? 0 }
		}
		func per(_ value: Double) -> String { String(format: "%.1f", value) }
		let over = store.rows(landed + "SELECT at, made FROM landed WHERE at IS NOT NULL", [project]).map { elapsed($0) }.filter { $0 > 0 }.sorted()
		let done = store.rows("SELECT count(*) FROM tasks t JOIN projects p ON p.id = t.project_id WHERE t.status = 'done' AND " + outside, [project]).first?.int(0) ?? 0
		let outcome = store.rows("SELECT count(*), coalesce(avg(o.turns), 0), coalesce(avg(o.gate_runs), 0), coalesce(avg(o.reopens), 0), coalesce(avg(o.rejections), 0), coalesce(avg(CASE WHEN o.first_pass THEN 1.0 WHEN NOT o.first_pass THEN 0.0 END), 0), count(o.first_pass) FROM task_outcomes o JOIN projects p ON p.id = o.project_id WHERE " + outside, [project]).first
		let rounds = store.rows("SELECT coalesce(avg(c), 0) FROM (SELECT count(*) AS c FROM task_notes n JOIN projects p ON p.id = n.project_id WHERE " + outside + " GROUP BY n.project_id, n.task_id)", [project]).first?.real(0) ?? 0
		let causes = store.rows("SELECT g.cause, count(*) FROM task_gates g JOIN projects p ON p.id = g.project_id WHERE g.status NOT IN ('passed', 'accepted') AND " + outside + " GROUP BY g.cause ORDER BY 2 DESC", [project])
		let reports = series(store.rows("SELECT substr(CAST(n.at AS text), 1, 10), count(*) FROM task_notes n JOIN projects p ON p.id = n.project_id WHERE n.at >= ?2 AND " + outside + " GROUP BY 1", [project, days[0]]))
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
				trends: [Trend(title: "landed per day", values: series(store.rows(landed + "SELECT substr(CAST(at AS text), 1, 10), count(*) FROM landed WHERE at >= ?2 GROUP BY 1", [project, days[0]])))],
				bars: ages.indices.map { at in Bar(label: ages[at], value: over.filter { $0 >= cuts[at] && $0 < cuts[at + 1] }.count) }),
			Cluster(title: "Failures by cause", lines: causes.map { Line(label: $0.text(0), value: "\($0.int(1))") },
				trends: [Trend(title: "gate failures per day", values: series(store.rows("SELECT substr(CAST(g.at AS text), 1, 10), count(*) FROM task_gates g JOIN projects p ON p.id = g.project_id WHERE g.status NOT IN ('passed', 'accepted') AND g.at >= ?2 AND " + outside + " GROUP BY 1", [project, days[0]])))],
				bars: causes.map { Bar(label: $0.text(0), value: $0.int(1)) })]
		for (title, column) in [("Tokens by role", "m.agent"), ("Tokens by model", "m.model")] {
			let rows = store.rows("SELECT " + column + ", sum(m.input), sum(m.output), sum(m.cache_write + m.cache_read), sum(m.turns), count(DISTINCT m.task_id) FROM task_outcome_models m JOIN projects p ON p.id = m.project_id WHERE " + outside + " GROUP BY " + column + " ORDER BY sum(m.input + m.output + m.cache_write + m.cache_read) DESC", [project])
			groups.append(Cluster(title: title, lines: rows.map { Line(label: $0.text(0), value: count($0.int(1) + $0.int(2) + $0.int(3)) + " · in " + count($0.int(1)) + " · out " + count($0.int(2)) + " · cache " + count($0.int(3)) + " · \($0.int(4)) turns · \($0.int(5)) tasks") },
				trends: title == "Tokens by role" ? [Trend(title: "k tokens of the tasks landed per day", values: series(store.rows(landed + "SELECT substr(CAST(l.at AS text), 1, 10), sum(m.input + m.output + m.cache_write + m.cache_read) / 1000 FROM landed l JOIN task_outcome_models m ON m.project_id = l.pid AND m.task_id = l.tid WHERE l.at >= ?2 GROUP BY 1", [project, days[0]])))] : [],
				bars: rows.map { Bar(label: $0.text(0), value: $0.int(1) + $0.int(2) + $0.int(3)) }))
		}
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
				bars: kept.map { Bar(label: $0.key, value: $0.value.count, failed: $0.value.filter { !$0.open && !$0.passed }.count, timeouts: $0.value.filter { $0.outcome == "timeout" }.count) }))
			groups.append(Cluster(title: "Passed first time", lines: [Line(label: "every role", value: share(first))] + roles.map { Line(label: $0.key, value: share($0.value)) },
				bars: roles.map { Bar(label: $0.key, value: $0.value.count, failed: $0.value.filter { !$0.passed }.count, timeouts: $0.value.filter { $0.outcome == "timeout" }.count) }))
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

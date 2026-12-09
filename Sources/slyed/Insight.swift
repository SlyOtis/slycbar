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

	struct Cluster: Identifiable, Equatable {
		let title: String
		let lines: [Line]
		var trends: [Trend] = []

		var id: String { title }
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
	}

	static let acts = ["Read": "reads", "Write": "writes", "Edit": "edits", "MultiEdit": "edits", "NotebookEdit": "edits"]
	static let tables = ["projects", "tasks", "task_revisions", "task_notes", "task_gates", "task_outcomes", "task_outcome_models", "memory_records", "memory_candidates", "vectors", "files", "symbols", "reviews", "questions", "scout_items", "improve_runs"]
	static let outside = "(?1 = '' OR p.root = ?1)"
	static let landed = "WITH landed AS (SELECT t.project_id AS pid, t.id AS tid, t.created_at AS made, (SELECT max(r.at) FROM task_revisions r WHERE r.project_id = t.project_id AND r.task_id = t.id AND r.key = 'status' AND r.to_value = 'done') AS at FROM tasks t JOIN projects p ON p.id = t.project_id WHERE t.status = 'done' AND " + outside + ") "

	@Published var project = "" { didSet { load() } }
	@Published var projects: [String] = []
	@Published var hands: [String: [Hand]] = [:]
	@Published var loose: [Hand] = []
	@Published var held: [String: [String]] = [:]
	@Published var measures: [Cluster] = []
	@Published var history: [Cluster] = []
	var tallies: [String: Tally] = [:]
	var located: [String: String] = [:]
	var reading = false
	var load: () -> Void = {}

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
			for line in String(decoding: data.prefix(cut), as: UTF8.self).split(separator: "\n") where line.contains("\"type\":\"assistant\"") {
				guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let message = entry["message"] as? [String: Any] else { continue }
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
					guard let act = (block["name"] as? String).flatMap({ Insight.acts[$0] }), let path = input["file_path"] as? String ?? input["notebook_path"] as? String else { continue }
					tally.touched.removeAll { $0.0 == path }
					tally.touched.insert((path, act), at: 0)
				}
			}
			tally.touched = Array(tally.touched.prefix(40))
		}
		return tally
	}

	static func read(_ agents: [Agent], _ project: String, _ wanted: String, _ known: [String: Tally], _ found: [String: String], _ cli: String, _ runs: String, _ home: String) -> Reading {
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
		for line in String(decoding: call("/bin/ps", ["-axo", "pid=,command="]).out, as: UTF8.self).split(separator: "\n") {
			if let hit = line.firstMatch(of: #/^\s*(\d+)\s.*--session-id\s+([0-9a-fA-F-]{36})/#), let pid = Int(hit.1) {
				alive[String(hit.2).lowercased()] = pid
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
		guard let store else { return made }
		made.projects = store.rows("SELECT root FROM projects ORDER BY root").map { $0.text(0) }
		made.measures = measuring(store, project, wanted, cli)
		made.history = tracing(store, project)
		return made
	}

	static func measuring(_ store: Store, _ project: String, _ wanted: String, _ cli: String) -> [Cluster] {
		let size = ((try? FileManager.default.attributesOfItem(atPath: database)[.size]) as? NSNumber)?.int64Value ?? 0
		func number(_ sql: String, _ args: [Any?] = []) -> Int { store.rows(sql, args).first?.int(0) ?? 0 }
		let ran = call(cli, ["store", "status"])
		let said = String(decoding: ran.out, as: UTF8.self).split(separator: "\n").map(String.init)
		let graph = ran.code == 0 && !said.isEmpty ? said.map { Line(label: $0, value: "") } : [Line(label: "graph store", value: ran.code == 2 ? "not installed" : ran.code == 0 ? "answered nothing" : "slybar store status did not answer, exit \(ran.code)")]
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

	static func tracing(_ store: Store, _ project: String) -> [Cluster] {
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
		let findings = store.rows("SELECT f.kind, count(*), sum(f.count) FROM improve_findings f JOIN improve_runs r ON r.id = f.run_id JOIN projects p ON p.id = r.project_id WHERE r.id IN (SELECT max(id) FROM improve_runs GROUP BY project_id) AND " + outside + " GROUP BY f.kind ORDER BY 2 DESC", [project])
		let lastRun = store.rows("SELECT max(r.at) FROM improve_runs r JOIN projects p ON p.id = r.project_id WHERE " + outside, [project]).first?.text(0) ?? ""
		var groups = [
			Cluster(title: "Landed", lines: [Line(label: "tasks landed", value: "\(done)"), Line(label: "take to land, median", value: over.isEmpty ? "-" : span(over[over.count / 2])),
				Line(label: "take to land, mean", value: over.isEmpty ? "-" : span(over.reduce(0, +) / Double(over.count))), Line(label: "take to land, longest", value: over.last.map(span) ?? "-")],
				trends: [Trend(title: "landed per day", values: series(store.rows(landed + "SELECT substr(at, 1, 10), count(*) FROM landed WHERE at >= ?2 GROUP BY 1", [project, days[0]]))),
					Trend(title: "gate failures per day", values: series(store.rows("SELECT substr(g.at, 1, 10), count(*) FROM task_gates g JOIN projects p ON p.id = g.project_id WHERE g.status NOT IN ('passed', 'accepted') AND g.at >= ?2 AND " + outside + " GROUP BY 1", [project, days[0]]))),
					Trend(title: "k tokens of the tasks landed per day", values: series(store.rows(landed + "SELECT substr(l.at, 1, 10), sum(m.input + m.output + m.cache_write + m.cache_read) / 1000 FROM landed l JOIN task_outcome_models m ON m.project_id = l.pid AND m.task_id = l.tid WHERE l.at >= ?2 GROUP BY 1", [project, days[0]])))]),
			Cluster(title: "Rounds and retries per task", lines: outcome.map { [Line(label: "tasks with a recorded outcome", value: "\($0.int(0))"), Line(label: "first pass", value: $0.int(6) == 0 ? "-" : "\(Int(($0.real(5) * 100).rounded())) % of \($0.int(6))"),
				Line(label: "turns", value: per($0.real(1))), Line(label: "rounds, the reports written", value: per(rounds)), Line(label: "reopens", value: per($0.real(3))), Line(label: "rejections in review", value: per($0.real(4))), Line(label: "gate runs", value: per($0.real(2)))] } ?? []),
			Cluster(title: "Gate failures by cause", lines: causes.map { Line(label: $0.text(0), value: "\($0.int(1))") })]
		for (title, column) in [("Tokens by role", "m.agent"), ("Tokens by model", "m.model")] {
			let rows = store.rows("SELECT " + column + ", sum(m.input), sum(m.output), sum(m.cache_write + m.cache_read), sum(m.turns), count(DISTINCT m.task_id) FROM task_outcome_models m JOIN projects p ON p.id = m.project_id WHERE " + outside + " GROUP BY " + column + " ORDER BY sum(m.input + m.output + m.cache_write + m.cache_read) DESC", [project])
			groups.append(Cluster(title: title, lines: rows.map { Line(label: $0.text(0), value: count($0.int(1) + $0.int(2) + $0.int(3)) + " · in " + count($0.int(1)) + " · out " + count($0.int(2)) + " · cache " + count($0.int(3)) + " · \($0.int(4)) turns · \($0.int(5)) tasks") }))
		}
		groups.append(Cluster(title: "Improve pass" + (lastRun.isEmpty ? "" : ", last run " + String(lastRun.prefix(16)).replacingOccurrences(of: "T", with: " ")), lines: findings.map { Line(label: $0.text(0), value: "\($0.int(1)) findings · \($0.int(2)) times") }))
		if project.isEmpty {
			let rows = store.rows("SELECT p.root, count(*), coalesce(sum(o.first_pass), 0), count(o.first_pass), coalesce((SELECT sum(m.input + m.output + m.cache_write + m.cache_read) FROM task_outcome_models m WHERE m.project_id = o.project_id), 0) FROM task_outcomes o JOIN projects p ON p.id = o.project_id GROUP BY o.project_id ORDER BY 2 DESC LIMIT 12")
			groups.append(Cluster(title: "By project", lines: rows.map { Line(label: ($0.text(0) as NSString).lastPathComponent, value: "\($0.int(1)) tasks · first pass " + ($0.int(3) == 0 ? "-" : "\($0.int(2) * 100 / $0.int(3)) %") + " · " + count($0.int(4)) + " tokens") }))
		}
		return groups
	}
}

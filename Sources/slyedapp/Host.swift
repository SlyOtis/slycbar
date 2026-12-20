import AppKit
import Core
import enum Kit.Agents
import Store
import SwiftUI
import Combine
import SQLite3
import UniformTypeIdentifiers
import AVKit
import WebKit
import WidgetKit
import UserNotifications
import tray

final class Host: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSMenuItemValidation, WKScriptMessageHandlerWithReply {
	let model = Model()
	let servers = Servers()
	let index = Index()
	let sheet = Sheet()
	let editor = Pad.make()
	var pad: Pad { editor.1 }
	var original: String?
	var sections: [Sheet.Section] = []
	var spread = ""
	var cuts: [Hunk] = []
	var kept: Set<String> = []
	var marking = 0
	var tally: [String] = []
	var zooms: [String: Double] = [:]
	var reloading: DispatchWorkItem?
	var counted: DispatchWorkItem?
	let differ = DispatchQueue(label: "no.slytech.slyed.diff", qos: .userInitiated)
	let mirror = Pad.make()
	var twin: Pad { mirror.1 }
	let alongside = Pad.make()
	var aside: Pad { alongside.1 }
	lazy var active: Pad = pad
	var mirrored = ""
	var fogged = false
	var chords: [String: (NSEvent.ModifierFlags, UInt16, String)] = [:]
	var answers: [NSMenuItem] = []
	var staged = false
	let scroller = NSScrollView()
	let feeds = Store(database, wait: 2000)
	lazy var graph = GraphStore.home(database).map { GraphStore.Owner($0, links: feeds) }
	var looping: Process?
	var pulling: Process?
	var ticks = 0
	var quiet = false
	var ending = false
	var seeking = false
	var tuned = ""
	var deciding = false
	var decided = Date.distantPast
	var win: NSWindow!
	var heed: NSKeyValueObservation?
	var web: WKWebView!
	var ready = false
	var first: [String] = []
	var drafts: [String: String] = [:]
	var top = ""
	var past: [String] = [] {
		didSet { model.earlier = !past.isEmpty }
	}
	var ahead: [String] = [] {
		didSet { model.later = !ahead.isEmpty }
	}
	var rolled = 0.0
	var picked: [String: Any] = [:]
	var parsed: [Int: (String, Agent)] = [:]
	var scans: [String: Scan] = [:]
	var located: [String: String] = [:]
	var planned: [String: (Int, String, Waiting?)] = [:]
	var heard: (String, Int, [String]) = ("", 0, [])
	var inquired: [String: Double] = [:]
	var patience = 30.0
	var resumed = false
	var streaming = false
	var streamed: [String: (Int, Feed)] = [:]
	var worktrees: [String: String] = [:]
	var listed = Date.distantPast
	let reader = DispatchQueue(label: "no.slytech.slyed.stream", qos: .utility)
	var boarded: [String: String] = [:]
	var lensed = ""
	var primaries: [String: String] = [:]
	var traced = Date.distantPast
	var toplevels: [String: String] = [:]
	var gitKept: (key: String, text: String, drift: [String: [Int]], stashes: [String], gitdir: String)?
	var listedTrees: [String: (key: String, trees: [String: String])] = [:]
	var tracedRepos: [String: (key: String, commits: [Commit])] = [:]
	var swiped = 0.0
	var fired = false
	var pending: Int?
	var pendingEnd: Int?
	var reading = ""
	let ide = Ide()
	let quit = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
	var proposals: [Proposal] = []
	var before = ""
	var held = false
	var displayed = false
	var diagnostics: [String: [[String: Any]]] = [:]
	var spotted = ""
	var folders: AnyCancellable?
	var closing: AnyCancellable?
	var easing: AnyCancellable?
	var heeding: NSObjectProtocol?
	var body: [String: Any] = [:]
	var stamped = -1
	var disked = Date.distantPast
	var firstPlan = ""
	struct Driven {
		let dir: String
		let plan: Int
		var pids: [Int32]
		var busy: Bool
	}
	var driven: [Driven] = []
	var planning = ""
	var hush = false
	var chime: DispatchWorkItem?
	var searched = 0
	var firstPair: (String, String)?
	var aimed: [Int] = []
	var drawn = false
	var cutRound = 0
	var repos: [String: String] = [:]
	var loading = 0
	var opening = 0
	var writing = 0
	let writer = DispatchQueue(label: "no.slytech.slyed.plan", qos: .utility)
	var bands: [(String, [Int])] = []
	var order: [Int] = []
	var deferred: (String, () -> Void)?
	let drafter = DispatchQueue(label: "no.slytech.slyed.changelog", qos: .utility)

	func stamp(_ path: String) -> Date {
		(try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
	}

	func revision(_ plan: String) -> Int {
		var found = -1
		each("SELECT rev FROM reviews WHERE id = ?", [plan]) { found = Int($0[0]) ?? -1 }
		return found
	}

	func load(plan path: String) {
		opening += 1
		let mine = opening
		DispatchQueue.global(qos: .userInitiated).async {
			let read = Int(path).flatMap { id in library().map { Review.read($0, id) } } ?? [:]
			DispatchQueue.main.async { [self] in
				guard mine == opening else { return }
				guard !read.isEmpty else {
					model.status = "no review " + path + " in the store"
					return
				}
				if let asked = read["questions"] as? [[String: Any]] {
					let again = model.plan == path
					let held = model.question
					if !again {
						leave()
					}
					if !again || asked.count > model.questions.count {
						if !hush, model.set["sounds"] as? Bool != false {
							chime?.cancel()
							let due = DispatchWorkItem { Pling.play("question") }
							chime = due
							DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: due)
						}
						model.questionsOpen = true
					}
					hush = false
					body = read
					stamped = read["rev"] as? Int ?? -1
					model.questions = asked.enumerated().map { at, row in
						Question(id: at, label: row["label"] as? String ?? "", task: row["task"] as? String ?? "", kind: row["kind"] as? String ?? "", domain: row["domain"] as? String ?? "", title: row["title"] as? String ?? "", text: row["text"] as? String ?? "", status: row["status"] as? String ?? "pending", answer: row["answer"] as? String ?? "", why: row["why"] as? String ?? "", shape: row["shape"] as? String ?? "text", choices: row["choices"] as? [String] ?? [], options: row["options"] as? [String] ?? [], summary: row["summary"] as? String ?? "", unchecked: row["unchecked"] as? [String] ?? [], project: row["project"] as? String ?? "", session: row["session"] as? String ?? "", agent: row["agent"] as? String ?? "", at: row["at"] as? String ?? "", command: row["command"] as? String ?? "", link: row["link"] as? String ?? "", delivered: row["delivered"] as? String ?? "", point: row["point"] as? String ?? "", context: row["context"] as? String ?? "", turn: row["turn"] as? String ?? "")
					}
					model.plan = path
					model.heading = read["title"] as? String ?? "review " + path
					model.phase = read["state"] as? String ?? "open"
					model.round = read["round"] as? Int ?? 1
					model.folder = read["dir"] as? String ?? ""
					model.inquiry = model.folder
					turn(again && held >= 0 && held < model.questions.count ? held : model.questions.firstIndex { $0.status == "pending" } ?? 0)
					return
				}
				model.questions = []
				model.question = -1
				let fresh = model.plan != path
				let kept = fresh ? [] : model.steps
				let held = fresh ? -1 : model.hunk
				body = read
				stamped = read["rev"] as? Int ?? -1
				let parse = { (c: [String: Any], n: Int) -> Note in
					let line = c["line"] as? Int ?? 0
					return Note(id: n, side: c["side"] as? String ?? (line > 0 ? "proposed" : "change"), line: line, end: c["end"] as? Int ?? line, text: c["text"] as? String ?? "",
						question: c["question"] as? Bool ?? false, answer: c["answer"] as? String ?? "", change: (c["change"] as? Int ?? 0) - 1, sent: c["sent"] as? Bool ?? false, status: c["status"] as? String ?? "")
				}
				let steps = (read["changes"] as? [[String: Any]] ?? []).enumerated().map { at, change -> Step in
					let notes = (change["comments"] as? [[String: Any]] ?? []).enumerated().map { parse($1, $0) }
					let target = change["path"] as? String ?? ""
					var step = Step(id: at, title: change["title"] as? String ?? (target as NSString).lastPathComponent, why: change["why"] as? String ?? "", path: target,
						proposed: change["proposed"] as? String ?? "", base: change["base"] as? String, status: change["status"] as? String ?? "pending", notes: notes)
					step.diff = change["diff"] as? [String] ?? []
					if at < kept.count, kept[at].path == step.path, kept[at].proposed == step.proposed {
						step.added = kept[at].added
						step.removed = kept[at].removed
					}
					return step
				}
				model.plan = path
				model.heading = read["title"] as? String ?? "review " + path
				model.steps = steps
				model.remarks = (read["comments"] as? [[String: Any]] ?? []).enumerated().map { n, c in
					let note = parse(c, n)
					return Note(id: n, side: "plan", line: 0, end: 0, text: note.text, question: note.question, answer: note.answer, change: note.change, sent: note.sent)
				}
				model.phase = read["state"] as? String ?? "open"
				model.round = read["round"] as? Int ?? 1
				model.folder = read["dir"] as? String ?? ""
				model.view = read["view"] as? String == "single" ? "single" : "sides"
				let focus = Set(read["focus"] as? [String] ?? [])
				let groups = (read["groups"] as? [[String: Any]] ?? []).map { (title: $0["title"] as? String ?? "", hunks: $0["hunks"] as? [String] ?? [], collapsed: $0["collapsed"] as? Bool ?? false) }
				let shown = Set(groups.filter { !$0.collapsed }.flatMap { $0.hunks })
				let same = kept.count == steps.count && zip(kept, steps).allSatisfy { $0.path == $1.path && $0.proposed == $1.proposed && $0.base == $1.base && $0.diff == $1.diff }
				let cut = fresh || !same || model.hunks.isEmpty || model.round != cutRound ? [] : model.hunks
				cutRound = model.round
				if fresh {
					model.step = -1
					model.hunk = -1
					model.hunks = []
				}
				DispatchQueue.global().async {
					var found = cut.isEmpty ? self.split(steps) : cut
					var steps = steps
					var verdicts: [Int: [String: Note]] = [:]
					for (at, step) in steps.enumerated() {
						for note in step.notes where !note.status.isEmpty {
							verdicts[at, default: [:]]["\(note.side) \(note.line) \(note.end)"] = note
						}
					}
					let whys = steps.map { step in step.why.split(separator: "\n").compactMap { $0.trimmingCharacters(in: .whitespaces).firstMatch(of: #/^\d+[.)]\s+(.*)$/#).map { String($0.1) } } }
					var used: [Int: Set<Int>] = [:]
					var added = Array(repeating: 0, count: steps.count)
					var removed = Array(repeating: 0, count: steps.count)
					for at in found.indices {
						var hunk = found[at]
						let note = verdicts[hunk.change]?["\(hunk.side) \(hunk.line) \(hunk.end)"]
						hunk.status = note?.status ?? "pending"
						hunk.text = note?.text ?? ""
						hunk.sent = note?.sent ?? false
						if let note {
							used[hunk.change, default: []].insert(note.id)
						}
						hunk.why = whys[hunk.change].isEmpty ? steps[hunk.change].why : hunk.part <= whys[hunk.change].count ? whys[hunk.change][hunk.part - 1] : ""
						hunk.on = (focus.isEmpty && groups.isEmpty) || focus.contains(hunk.label) || shown.contains(hunk.label)
						added[hunk.change] += hunk.added
						removed[hunk.change] += hunk.removed
						found[at] = hunk
					}
					let missed = !(focus.isEmpty && groups.isEmpty) && !found.contains { $0.on }
					if missed {
						for at in found.indices {
							found[at].on = true
						}
					}
					for at in steps.indices {
						steps[at].notes.removeAll { used[at]?.contains($0.id) == true }
						steps[at].added = added[at]
						steps[at].removed = removed[at]
					}
					var bands: [(String, [Int])] = []
					if !groups.isEmpty {
						let ids = Dictionary(found.map { ($0.label, $0.id) }) { first, _ in first }
						var taken: Set<Int> = []
						for group in groups {
							bands.append((group.title, group.hunks.compactMap { ids[$0] }.filter { taken.insert($0).inserted }))
						}
						let rest = found.indices.filter { !taken.contains($0) }
						if !rest.isEmpty {
							bands.append(("Everything else", rest))
						}
					}
					if cut.isEmpty {
						let rows = found.map { hunk -> [String: Any] in
							["hunk": hunk.label, "change": hunk.change + 1, "path": steps[hunk.change].path, "side": hunk.side, "line": hunk.line, "end": hunk.end, "added": hunk.added, "removed": hunk.removed]
						}
						if let data = try? JSONSerialization.data(withJSONObject: rows) {
							_ = call(Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? "", ["review", path, "cut"], input: data)
						}
					}
					DispatchQueue.main.async {
						guard self.model.plan == path, self.model.steps.count == steps.count else { return }
						self.model.steps = steps
						self.model.hunks = found
						self.bands = bands
						let parts = Dictionary(grouping: found, by: \.change)
						self.spread = ""
						self.sections = bands.isEmpty
							? steps.enumerated().map { n, step in Sheet.Section(title: (step.path as NSString).lastPathComponent, detail: self.model.short(step.path) + (step.title == (step.path as NSString).lastPathComponent ? "" : "  " + step.title), added: step.added, removed: step.removed, ids: (parts[n] ?? []).map(\.id)) }
							: bands.map { band in Sheet.Section(title: band.0, detail: "\(band.1.count) " + (band.1.count == 1 ? "change" : "changes"), added: band.1.reduce(0) { $0 + found[$1].added }, removed: band.1.reduce(0) { $0 + found[$1].removed }, ids: band.1) }
						self.order = bands.isEmpty ? Array(found.indices) : bands.flatMap { $0.1 }
						self.drawn = false
						let then = self.deferred?.0 == path ? self.deferred?.1 : nil
						self.deferred = nil
						guard !found.isEmpty else {
							self.model.status = "the plan changes nothing against the files on disk"
							return
						}
						if missed {
							self.model.status = "the focus names no hunk of this plan, every hunk is shown"
						}
						if let then {
							then()
							return
						}
						let start = self.order.first { found[$0].on && found[$0].status == "pending" } ?? self.order.first { found[$0].on } ?? 0
						if fresh {
							self.seek(start, record: false)
						} else if held >= 0 {
							self.seek(held < found.count && found[held].on ? held : start, record: false)
						}
					}
				}
			}
		}
	}

	func pairs(_ rows: [[String: Any]]) -> Int {
		var count = 0
		var minus = 0
		var plus = 0
		for row in rows {
			let mark = row["t"] as? String
			if mark == " " {
				count += max(minus, plus) + 1
				minus = 0
				plus = 0
			} else if mark == "-" {
				minus += 1
			} else {
				plus += 1
			}
		}
		return count + max(minus, plus)
	}

	func split(_ steps: [Step]) -> [Hunk] {
		let fm = FileManager.default
		var found: [Hunk] = []
		for (change, step) in steps.enumerated() {
			let scratch = NSTemporaryDirectory() + "slyed-diff-" + UUID().uuidString
			try? fm.createDirectory(atPath: scratch, withIntermediateDirectories: true)
			try? step.proposed.write(toFile: scratch + "/proposed", atomically: true, encoding: .utf8)
			let left: String
			if let base = step.base {
				try? base.write(toFile: scratch + "/base", atomically: true, encoding: .utf8)
				left = scratch + "/base"
			} else {
				left = fm.fileExists(atPath: step.path) ? step.path : "/dev/null"
			}
			let out = String(decoding: call("/usr/bin/git", ["diff", "--no-index", "--no-color", "-U3"] + self.flags(step.diff) + ["--", left, scratch + "/proposed"]).out, as: UTF8.self)
			try? fm.removeItem(atPath: scratch)
			var old = 0
			var new = 0
			var rows: [[String: Any]] = []
			var part = 0
			let close = {
				var runs: [(Int, Int)] = []
				for (at, row) in rows.enumerated() where row["t"] as? String != " " {
					if let last = runs.last, last.1 == at - 1 {
						runs[runs.count - 1].1 = at
					} else {
						runs.append((at, at))
					}
				}
				for (n, run) in runs.enumerated() {
					let before = n == 0 ? 0 : runs[n - 1].1 + 1 + min(3, run.0 - runs[n - 1].1 - 1)
					let after = n == runs.count - 1 ? rows.count - 1 : run.1 + min(3, runs[n + 1].0 - run.1 - 1)
					let own = Array(rows[run.0...run.1])
					let plus = own.filter { $0["t"] as? String == "+" }.compactMap { $0["b"] as? Int }
					let minus = own.filter { $0["t"] as? String == "-" }.compactMap { $0["a"] as? Int }
					let lines = plus.isEmpty ? minus : plus
					part += 1
					var hunk = Hunk(id: found.count, change: change, part: part, side: plus.isEmpty ? "base" : "proposed", line: lines.first ?? 1, end: lines.last ?? 1, rows: Array(rows[before...after]))
					hunk.added = plus.count
					hunk.removed = minus.count
					hunk.pairs = self.pairs(hunk.rows)
					found.append(hunk)
				}
				rows = []
			}
			for line in out.split(separator: "\n", omittingEmptySubsequences: false) {
				if line.hasPrefix("@@") {
					close()
					let parts = line.split(separator: " ")
					guard parts.count > 2 else { continue }
					old = Int(parts[1].dropFirst().split(separator: ",").first ?? "") ?? 0
					new = Int(parts[2].dropFirst().split(separator: ",").first ?? "") ?? 0
					continue
				}
				guard old + new > 0 || !rows.isEmpty, let mark = line.first, mark == " " || mark == "+" || mark == "-" else { continue }
				let text = String(line.dropFirst())
				if mark == " " {
					rows.append(["t": " ", "a": old, "b": new, "s": text])
					old += 1
					new += 1
				} else if mark == "+" {
					rows.append(["t": "+", "a": 0, "b": new, "s": text])
					new += 1
				} else {
					rows.append(["t": "-", "a": old, "b": 0, "s": text])
					old += 1
				}
			}
			close()
		}
		return found
	}

	func flags(_ asked: [String]) -> [String] {
		let ways = ["myers", "minimal", "patience", "histogram"]
		let loose = ["ignore-all-space", "ignore-space-change", "ignore-space-at-eol", "ignore-blank-lines", "ignore-cr-at-eol"]
		return ["--diff-algorithm=" + (asked.first { ways.contains($0) } ?? "histogram")] + asked.filter { loose.contains($0) }.map { "--" + $0 }
	}

	func repo(_ dir: String) -> String {
		if let known = repos[dir] {
			return known
		}
		let found = git(dir, ["rev-parse", "--show-toplevel"])
		let top = found.code == 0 ? String(decoding: found.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : ""
		repos[dir] = top
		return top
	}

	func anchor(_ path: String, top: Bool = false) {
		var dir = (path as NSString).deletingLastPathComponent
		while dir.count > 1, !FileManager.default.fileExists(atPath: dir) {
			dir = (dir as NSString).deletingLastPathComponent
		}
		model.stepping = true
		let repo = top ? self.repo(dir) : ""
		if !repo.isEmpty {
			model.adopt(repo)
		} else if let held = model.roots.filter({ path.hasPrefix($0 + "/") }).max(by: { $0.count < $1.count }) {
			model.root = held
		} else {
			let project = self.repo(dir)
			model.adopt(project.isEmpty ? dir : project)
		}
		model.stepping = false
		var at = dir
		while at.count > model.root.count {
			model.open.insert(at)
			at = (at as NSString).deletingLastPathComponent
		}
	}

	func here(_ root: String) -> String {
		root + "\t" + (model.reviewing ? "\t\(model.hunk)" : model.file + (pad.path == model.file && !model.file.isEmpty ? "\t\t\(pad.line(pad.selectedRange().location) + 1)" : ""))
	}

	func record(_ place: String) {
		guard place != "\t", place != past.last else { return }
		past.append(place)
		ahead = []
	}

	func go(_ place: String) {
		let parts = place.components(separatedBy: "\t")
		if !parts[0].isEmpty, parts[0] != model.root {
			model.stepping = true
			if model.roots.contains(parts[0]) {
				model.root = parts[0]
			} else {
				model.roots = model.roots.map { $0 == model.root ? parts[0] : $0 }
				model.adopt(parts[0])
			}
			model.stepping = false
		}
		if parts.count > 2, let at = Int(parts[2]), at < model.hunks.count {
			seek(at, record: false)
		} else if parts.count > 1, !parts[1].isEmpty, parts[1] != model.file || model.step >= 0 || !model.comparing.isEmpty {
			pending = parts.count > 3 ? Int(parts[3]) : nil
			show(parts[1], record: false)
		} else {
			refresh()
			if parts.count > 3, let line = Int(parts[3]) {
				pad.show(line, 0)
			}
		}
	}

	func seek(_ at: Int, record: Bool = true) {
		guard at >= 0, at < model.hunks.count else { return }
		guard model.proposal.isEmpty else {
			model.status = "answer the open Claude Code proposal first"
			return
		}
		let step = model.steps[model.hunks[at].change]
		model.boardOpen = false
		model.kitOpen = false
		model.memoryOpen = false
		let draw = {
			if record, at != self.model.hunk {
				self.record(self.here(self.model.root))
			}
			self.loading += 1
			self.displayed = false
			self.model.file = step.path
			self.model.tracked = false
			self.model.diff = false
			self.model.sides = false
			self.model.preview = false
			self.model.comparing = ""
			self.model.region = ""
			self.win.title = self.model.hunks[at].label + " " + step.title
			let turned = !self.drawn || self.model.step != self.model.hunks[at].change
			if turned {
				self.anchor(step.path, top: true)
			}
			self.model.hunk = at
			self.model.step = self.model.hunks[at].change
			self.model.pulse.draft = self.model.hunks[at].text
			self.drawn = true
			if self.spread != self.model.plan {
				self.fill(self.model.hunks, self.model.steps.map(\.path), self.sections, self.model.view)
				self.sheet.editable = true
				self.inline()
				self.spread = self.model.plan
			}
			self.model.sheeted = true
			self.sheet.focus(at)
			if turned {
				self.refresh()
			}
		}
		stash()
		draw()
	}

	func loadQuestions() {
		hush = true
		DispatchQueue.global().async {
			var found: [(root: String, open: Int, todos: Int)] = []
			each("SELECT p.root, count(DISTINCT CASE WHEN q.shape != 'todo' THEN q.label || '\u{1f}' || lower(trim(q.text)) END), count(DISTINCT CASE WHEN q.shape = 'todo' THEN q.label || '\u{1f}' || lower(trim(q.text)) END) FROM questions q JOIN projects p ON p.id = q.project_id WHERE q.answer IS NULL AND p.state = 'on' AND NOT EXISTS (SELECT 1 FROM project_systems s WHERE s.project_id = p.id AND s.system = 'tasks' AND s.state = 'off') GROUP BY p.root ORDER BY p.root") { row in
				found.append((row[0], Int(row[1]) ?? 0, Int(row[2]) ?? 0))
			}
			DispatchQueue.main.async {
				self.model.askers = found
				if self.model.inquiry.isEmpty || !found.contains(where: { $0.root == self.model.inquiry }) {
					self.model.inquiry = found.contains(where: { $0.root == self.model.repo }) ? self.model.repo : found.first?.root ?? self.model.repo
				}
				let repo = self.model.inquiry
				guard !repo.isEmpty else {
					self.model.status = "no repository is open, its board holds the questions"
					return
				}
				let cli = NSHomeDirectory() + "/.local/bin/slyed"
				DispatchQueue.global().async {
					let ran = call(cli, ["tasks", "questions"], dir: repo)
					let said = String(decoding: ran.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
					DispatchQueue.main.async {
						if ran.code != 0 {
							self.model.status = said.isEmpty ? "slyed tasks questions failed on " + (repo as NSString).lastPathComponent : said
						}
					}
				}
			}
		}
	}

	func turn(_ at: Int) {
		guard at >= 0, at < model.questions.count else { return }
		let moved = model.question != at
		model.question = at
		if moved {
			model.pulse.draft = model.drafts[model.folder + "\u{1f}" + model.questions[at].label + "\u{1f}" + model.questions[at].task] ?? model.questions[at].answer
		}
		model.sheeted = false
		win.title = model.questions[at].label + " " + model.questions[at].title
	}

	func rule(_ at: Int, _ status: String) {
		guard at >= 0, at < model.questions.count else { return }
		guard model.questions[at].status != "answered" else {
			model.status = model.questions[at].label + " is answered and written to task " + model.questions[at].task
			return
		}
		let text = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		let asked = model.questions[at]
		if status != "answered" || !text.isEmpty || asked.todo {
			model.flashed = status
			model.flash += 1
		}
		let next = {
			self.persist()
			guard let more = self.model.questions.indices.first(where: { $0 > at && self.model.questions[$0].status == "pending" && self.model.questions[$0].shape != "decision" }) ?? self.model.questions.indices.first(where: { self.model.questions[$0].status == "pending" && self.model.questions[$0].shape != "decision" }) else {
				let rest = self.model.askers.filter { $0.root != self.model.inquiry && $0.open > 0 }
				if let other = rest.first {
					self.finish()
					self.model.inquiry = other.root
					self.loadQuestions()
					return
				}
				self.model.questionsOpen = false
				self.finish()
				return
			}
			self.turn(more)
		}
		if status == "skipped" {
			model.questions[at].status = model.questions[at].status == "skipped" ? "pending" : "skipped"
			if model.questions[at].status == "pending" {
				persist()
				return
			}
			next()
			return
		}
		guard !text.isEmpty || asked.todo || asked.shape == "decision" || status == "deleted" else {
			model.status = "write the answer to " + asked.label + " first"
			return
		}
		let cli = NSHomeDirectory() + "/.local/bin/slyed"
		let folder = model.folder
		let given = status == "deleted" ? ["--deleted"] : asked.todo ? [status == "dismissed" ? "--dismissed" : "--done"] : text.isEmpty ? ["--done"] : [text]
		DispatchQueue.global().async {
			let ran = call(cli, ["tasks", "answer", asked.task, asked.label] + given, dir: folder)
			let said = String(decoding: ran.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			DispatchQueue.main.async {
				guard ran.code == 0, self.model.questions.indices.contains(at), self.model.questions[at].label == asked.label else {
					self.model.status = said.isEmpty ? "slyed tasks answer failed for " + asked.label : said
					return
				}
				self.model.questions[at].status = status == "deleted" ? "deleted" : "answered"
				self.model.questions[at].answer = status == "deleted" ? "deleted" : asked.todo ? (status == "dismissed" ? "dismissed" : "done") : text.isEmpty ? "stands" : text
				self.model.questions[at].delivered = said.components(separatedBy: ", ").dropFirst().joined(separator: ", ")
				self.model.status = said
				next()
			}
		}
	}

	func verify(_ at: Int) {
		guard model.questions.indices.contains(at) else { return }
		let asked = model.questions[at]
		let said = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard let agent = model.tick.agents.first(where: { $0.sid == asked.session || $0.name == asked.session }), !agent.socket.isEmpty else {
			model.status = "no running session holds " + asked.label + ", nothing sent"
			return
		}
		let unchecked = asked.unchecked.enumerated().map { "\($0.offset + 1). " + $0.element }.joined(separator: " ")
		let instruction = said.isEmpty ? "Check each against the code and the files now, then put what you found to me as a new question through the mcp tool ask." : said
		let message = "Verify before I answer your question \"" + String(asked.text.prefix(120)) + "\". Your suggested answers rest on what is not checked: " + unchecked + " " + instruction
		model.status = post(agent.socket, message) ? "verification of " + asked.label + " sent to " + agent.name : "not sent to " + agent.name
		model.pulse.draft = ""
		note("comments.log", agent.name + " verify " + asked.label)
	}

	func judge(_ at: Int, _ status: String) {
		if model.questioning {
			rule(at, status == "accepted" ? "answered" : status == "dismissed" ? "dismissed" : "skipped")
			return
		}
		guard at >= 0, at < model.hunks.count else { return }
		let text = at == model.hunk ? model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines) : model.hunks[at].text
		model.hunks[at].status = model.hunks[at].status == status && model.hunks[at].text == text ? "pending" : status
		model.hunks[at].text = text
		model.hunks[at].sent = false
		let change = model.hunks[at].change
		let marks = model.hunks.filter { $0.change == change }.map { $0.status }
		model.steps[change].status = marks.contains("rejected") ? "rejected" : marks.allSatisfy { $0 == "accepted" } ? "accepted" : "pending"
		persist()
		guard model.hunks.contains(where: { $0.on && $0.status == "pending" }) else {
			finish()
			return
		}
		if at < sheet.hunks.count {
			sheet.hunks[at].status = model.hunks[at].status
			sheet.hunks[at].text = model.hunks[at].text
		}
		sheet.needsDisplay = true
		if at == model.hunk, model.hunks[at].status != "pending", let next = order.drop(while: { $0 != at }).dropFirst().first(where: { model.hunks[$0].on && model.hunks[$0].status == "pending" }) ?? order.first(where: { model.hunks[$0].on && model.hunks[$0].status == "pending" }) {
			seek(next)
		}
	}

	func walk(_ forward: Bool) {
		if model.questioning {
			let list = model.listed
			let next = (list.firstIndex { $0.id == model.question } ?? -1) + (forward ? 1 : -1)
			if list.indices.contains(next) {
				turn(list[next].id)
			} else {
				model.status = forward ? "this is the last question" : "this is the first question"
			}
			return
		}
		if !model.comparing.isEmpty {
			let next = sheet.current + (forward ? 1 : -1)
			if next >= 0, next < sheet.hunks.count {
				sheet.focus(next)
				model.region = "region \(next + 1) of \(sheet.hunks.count)"
			} else {
				model.status = forward ? "no later difference" : "no earlier difference"
			}
			return
		}
		guard !model.hunks.isEmpty else { return }
		var next = (order.firstIndex(of: model.hunk) ?? (forward ? -1 : order.count)) + (forward ? 1 : -1)
		while next >= 0, next < order.count, !model.hunks[order[next]].on {
			next += forward ? 1 : -1
		}
		guard next >= 0, next < order.count else {
			model.status = forward ? "this is the last change" : "this is the first change"
			return
		}
		seek(order[next])
	}

	func look(_ view: String) {
		guard model.reviewing || model.pull != nil, model.view != view else { return }
		model.view = view
		persist { $0["view"] = view }
		sheet.view = view
		sheet.focus(max(model.hunk, 0))
	}

	func ask(_ text: String) {
		let asked = text.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !asked.isEmpty else {
			model.status = "write the question first"
			return
		}
		var chosen = (hunk: -1, line: 1, end: 1, text: "")
		var path = model.file
		var what = "the open file"
		var planned = ""
		var why = ""
		if model.sheeted {
			let all = sheet.selections().filter { $0.hunk < sheet.hunks.count }
			guard let found = all.first else {
				model.status = "nothing is selected in the diff"
				return
			}
			chosen = (found.hunk, found.line, found.end, all.map { one in (all.count > 1 ? "lines \(one.line)-\(one.end) of change " + sheet.hunks[one.hunk].label + ":\n" : "") + one.text }.joined(separator: "\n\n"))
			let hunk = sheet.hunks[found.hunk]
			if model.reviewing, hunk.change < model.steps.count {
				let next = (model.steps[hunk.change].notes.map(\.id).max() ?? -1) + 1
				model.steps[hunk.change].notes.append(Note(id: next, side: hunk.side, line: found.line, end: found.end, text: asked, question: true, sent: true))
				persist()
				inline()
				sheet.arrange()
				planned = "\nWrite the answer into the review so it shows under those lines: read the review with review_status and the review id " + model.plan + ", set answer on the comment with this text under change \(hunk.change + 1), and call review_open with that review id and that change as its path and its comments."
			}
			path = hunk.change < sheet.paths.count ? sheet.paths[hunk.change] : model.file
			what = model.reviewing ? "the review \"" + model.heading + "\", change " + hunk.label : !model.comparing.isEmpty ? "the comparison " + model.comparing : "the diff of " + model.short(path) + " against " + model.depot.base
			why = model.reviewing ? hunk.why : ""
		} else {
			guard pad.path == model.file, !model.file.isEmpty else { return }
			let spot = pad.spot()
			chosen = (-1, spot.line, spot.end, spot.text)
			let from = pad.span(spot.line)
			let to = pad.span(spot.end)
			pad.asked.append(NSRange(location: from.location, length: to.location + to.length - from.location))
			pad.needsDisplay = true
		}
		let sid = body["session"] as? String ?? ""
		let agent = (model.reviewing ? model.tick.agents.first { $0.sid == sid } : nil) ?? model.tick.agents.first { $0.files.contains(path) } ?? model.tick.agents.first { !$0.dir.isEmpty && path.hasPrefix($0.dir + "/") }
		model.status = "gathering the history of those lines…"
		DispatchQueue.global(qos: .userInitiated).async {
			let dir = (path as NSString).deletingLastPathComponent
			let name = (path as NSString).lastPathComponent
			var history = String(decoding: git(dir, ["log", "-n", "6", "--date=short", "--format=%x01%h %ad %an: %s", "-L\(chosen.line),\(chosen.end):" + name]).out, as: UTF8.self).split(separator: "\n").filter { $0.hasPrefix("\u{1}") }.map { String($0.dropFirst()) }
			if history.isEmpty {
				history = String(decoding: git(dir, ["log", "-n", "6", "--date=short", "--format=%h %ad %an: %s", "--", name]).out, as: UTF8.self).split(separator: "\n").map(String.init)
			}
			let pending = String(decoding: git(dir, ["diff", "--stat", "HEAD", "--", name]).out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			var message = "Question from Slyed on \(path):\(chosen.line)" + (chosen.end > chosen.line ? "-\(chosen.end)" : "") + ", in " + what + ". " + asked
			message += "\nSelected lines, + added, - removed:\n" + chosen.text
			if !why.isEmpty {
				message += "\nWhy given for this change: " + why
			}
			if !history.isEmpty {
				message += "\nCommits that touched these lines:\n" + history.joined(separator: "\n")
			}
			if !pending.isEmpty {
				message += "\nUncommitted in this file: " + pending
			}
			message += "\nAnswer about this selection only, from the code and its history, and change no file." + planned
			DispatchQueue.main.async {
				slyedapp.copy(message)
				guard let agent, !agent.socket.isEmpty else {
					self.model.status = "no Claude Code session on this file, the question is copied"
					return
				}
				self.model.status = self.post(agent.socket, message) ? "question sent to " + agent.name : "not sent to " + agent.name + ", the question is copied"
				note("comments.log", agent.name + " question " + path + ":\(chosen.line)")
				self.converse(agent, agent.name, agent.logs.first ?? "", "")
			}
		}
	}

	func retalk() {
		guard let talk = model.talk, let agent = talk.agent, talk.text.isEmpty, let log = model.tick.agents.first(where: { $0.id == agent.id })?.logs.first else {
			heard = ("", 0, [])
			return
		}
		let title = talk.title
		let had = heard.0 == log ? heard : (log, 0, [])
		DispatchQueue.global(qos: .utility).async {
			let (read, lines) = self.statements(log, had.1, had.2)
			DispatchQueue.main.async {
				self.heard = (log, read, lines)
				if self.model.talk?.title == title, !lines.isEmpty, self.model.talk?.lines.count != lines.count || self.model.talk?.lines.last != lines.last {
					self.model.talk?.lines = lines
				}
			}
		}
	}

	func inline() {
		var found: [Int: [(row: Int, text: String)]] = [:]
		for hunk in model.hunks where hunk.change < model.steps.count {
			for note in model.steps[hunk.change].notes where note.status.isEmpty && (note.side == "base" || note.side == "proposed") {
				let key = note.side == "base" ? "a" : "b"
				guard let row = hunk.rows.lastIndex(where: { ($0[key] as? Int ?? 0) == note.end }) else { continue }
				found[hunk.id, default: []].append((row, (note.question ? "? " : "") + note.text + (note.answer.isEmpty ? "" : "\n→ " + note.answer)))
			}
		}
		sheet.notes = found
	}

	func chord(_ text: String) -> (NSEvent.ModifierFlags, UInt16, String)? {
		let codes: [String: UInt16] = ["return": 36, "enter": 36, "space": 49, "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "/": 44, ".": 47, ",": 43]
		var flags: NSEvent.ModifierFlags = []
		var code: UInt16?
		var key = ""
		for part in text.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
			switch part {
			case "cmd", "command", "⌘": flags.insert(.command)
			case "opt", "option", "alt", "⌥": flags.insert(.option)
			case "ctrl", "control", "⌃": flags.insert(.control)
			case "shift", "⇧": flags.insert(.shift)
			default:
				code = codes[part]
				key = part == "return" || part == "enter" ? "\r" : part == "space" ? " " : part
			}
		}
		return code.map { (flags, $0, key) }
	}

	func struck(_ name: String, _ event: NSEvent) -> Bool {
		guard let chord = chords[name] else { return false }
		return event.modifierFlags.intersection([.command, .control, .option, .shift]) == chord.0 && (event.keyCode == chord.1 || (chord.1 == 36 && event.keyCode == 76))
	}

	func resume() {
		guard !model.plan.isEmpty else {
			model.status = "no review is open, an agent opens one with slyed review"
			return
		}
		seek(model.hunk >= 0 ? model.hunk : order.first { model.hunks[$0].on && model.hunks[$0].status == "pending" } ?? order.first { model.hunks[$0].on } ?? 0)
	}

	func finish() {
		let approved = model.hunks.allSatisfy { !$0.on || $0.status == "accepted" } && model.questions.allSatisfy { $0.status == "answered" || $0.status == "deleted" || $0.shape == "decision" }
		for at in model.hunks.indices {
			model.hunks[at].sent = true
		}
		for at in model.remarks.indices {
			model.remarks[at].sent = true
		}
		for at in model.steps.indices {
			for n in model.steps[at].notes.indices {
				model.steps[at].notes[n].sent = true
			}
		}
		let state = approved ? "approved" : "sent"
		let stamp = ISO8601DateFormatter().string(from: Date())
		persist {
			$0["state"] = state
			$0["sent"] = stamp
		}
		if approved, let plan = body["plan_id"] as? Int, let dir = body["dir"] as? String {
			writer.async { DispatchQueue.main.async { self.run(dir, plan) } }
		}
		annotate()
		let said = body["live"] as? Bool == true ? relay() : approved ? (model.questions.isEmpty ? "every change is accepted, the review is back with Claude Code" : "every question is answered, the review is back with Claude Code") : "the review is back with Claude Code"
		note("comments.log", "review " + state + " " + model.plan)
		leave()
		model.status = said
	}

	func within(_ plan: String, _ run: @escaping () -> Void) {
		if plan == model.plan, !model.hunks.isEmpty {
			run()
			return
		}
		deferred = (plan, run)
		load(plan: plan)
	}

	func judgeAll(_ plan: String, _ status: String) {
		within(plan) {
			for at in self.model.hunks.indices where self.model.hunks[at].status == "pending" {
				self.model.hunks[at].status = status
				self.model.hunks[at].sent = false
			}
			for change in self.model.steps.indices {
				let marks = self.model.hunks.filter { $0.change == change }.map { $0.status }
				self.model.steps[change].status = marks.contains("rejected") ? "rejected" : marks.allSatisfy { $0 == "accepted" } ? "accepted" : "pending"
			}
			self.persist()
			self.finish()
		}
	}

	func rereview(_ plan: String) {
		let alert = NSAlert()
		alert.messageText = "Re-review"
		alert.informativeText = "What the session is to look at again. It revises the plan and puts it up for review again."
		alert.addButton(withTitle: "Send")
		alert.addButton(withTitle: "Cancel")
		let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
		alert.accessoryView = field
		alert.window.initialFirstResponder = field
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		let asked = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !asked.isEmpty else {
			model.status = "write the prompt first"
			return
		}
		within(plan) {
			let sid = self.body["session"] as? String ?? ""
			let message = "Re-review requested from Slyed of the review \"" + self.model.heading + "\", review " + plan + ". " + asked + "\nRevise the plan as a whole on this, put every change up again with review_open and that review id, and wait with review_wait."
			self.model.remarks.append(Note(id: self.model.remarks.count, side: "plan", line: 0, end: 0, text: asked, sent: true))
			self.persist {
				$0["state"] = "sent"
				$0["sent"] = ISO8601DateFormatter().string(from: Date())
			}
			slyedapp.copy(message)
			note("comments.log", "review rereview " + plan)
			self.leave()
			guard let agent = self.model.tick.agents.first(where: { $0.sid == sid }), !agent.socket.isEmpty else {
				self.model.status = "the session is gone, the re-review is copied"
				return
			}
			self.model.status = self.post(agent.socket, message) ? "re-review sent to " + agent.name : "not sent to " + agent.name + ", the re-review is copied"
		}
	}

	func audit(_ agent: Agent) {
		let sid = agent.sid
		let ref = "refs/slyed/" + sid
		DispatchQueue.global().async {
			func text(_ args: [String], _ at: String) -> String { String(decoding: git(at, args).out, as: UTF8.self) }
			let top = text(["rev-parse", "--show-toplevel"], agent.dir).trimmingCharacters(in: .whitespacesAndNewlines)
			let ids = top.isEmpty ? [] : text(["rev-list", "--reverse", ref, "--not", "--branches", "--remotes"], top).split(separator: "\n").map(String.init)
			var held = ""
			each("SELECT id FROM reviews WHERE kind = 'live' AND session = ?", [sid]) { held = $0[0] }
			let old = (Int(held).flatMap { id in library().map { Review.read($0, id) } })?["changes"] as? [[String: Any]] ?? []
			var changes: [[String: Any]] = []
			for id in ids {
				let why = text(["log", "-1", "--format=%B", id], top).trimmingCharacters(in: .whitespacesAndNewlines)
				guard why != "base" else { continue }
				for name in text(["diff-tree", "--no-commit-id", "--name-only", "-r", "-z", id], top).split(separator: "\0").map(String.init) {
					if let kept = old.first(where: { $0["commit"] as? String == id && $0["path"] as? String == top + "/" + name }) {
						changes.append(kept)
						continue
					}
					let before = git(top, ["show", id + "^:" + name])
					let after = git(top, ["show", id + ":" + name])
					changes.append(["commit": id, "title": String((why.split(separator: "\n").first ?? Substring(name)).prefix(90)), "why": why, "path": top + "/" + name, "base": before.code == 0 ? String(decoding: before.out, as: UTF8.self) : "", "proposed": after.code == 0 ? String(decoding: after.out, as: UTF8.self) : "", "status": "pending", "comments": [] as [Any]])
				}
			}
			DispatchQueue.main.async {
				guard !changes.isEmpty else {
					self.model.status = agent.name + " has no snapshotted changes on " + ref
					return
				}
				let plan: [String: Any] = ["title": agent.name + ", changes as written", "session": sid, "dir": top, "state": "open", "round": 1, "changes": changes]
				let stored = (try? JSONSerialization.data(withJSONObject: plan)).map { call(Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? "", ["review", "live"], input: $0) }
				guard let stored, stored.code == 0, let id = Int(String(decoding: stored.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) else {
					self.model.status = "the review of " + agent.name + " was not stored"
					return
				}
				self.load(plan: String(id))
			}
		}
	}

	func annotate() {
		let raw = body["changes"] as? [[String: Any]] ?? []
		var marks: [String: (dir: String, said: [String])] = [:]
		for hunk in model.hunks where hunk.change < raw.count {
			guard let commit = raw[hunk.change]["commit"] as? String else { continue }
			marks[commit, default: ((model.steps[hunk.change].path as NSString).deletingLastPathComponent, [])].said.append("\(hunk.part) " + hunk.status + (hunk.text.isEmpty ? "" : " " + hunk.text))
		}
		DispatchQueue.global().async {
			for (commit, mark) in marks {
				_ = git(mark.dir, ["notes", "--ref=slyed", "add", "-f", "-m", mark.said.joined(separator: "\n"), commit])
			}
		}
	}

	func relay() -> String {
		let sid = body["session"] as? String ?? ""
		let top = body["dir"] as? String ?? ""
		let rejected = model.hunks.filter { $0.status == "rejected" }
		var lines = ["Review from Slyed of the changes you wrote: \(model.hunks.filter { $0.status == "accepted" }.count) accepted, \(rejected.count) rejected."]
		for hunk in model.hunks {
			let path = model.steps[hunk.change].path
			let spot = (path.hasPrefix(top + "/") ? String(path.dropFirst(top.count + 1)) : path) + ":\(hunk.line)" + (hunk.end > hunk.line ? "-\(hunk.end)" : "")
			if hunk.status == "rejected" || !hunk.text.isEmpty {
				lines.append(hunk.status + " " + spot + (hunk.text.isEmpty ? "" : ": " + hunk.text))
			}
		}
		if !rejected.isEmpty {
			lines.append("Redo only the rejected spots.")
		}
		let message = lines.joined(separator: "\n")
		slyedapp.copy(message)
		if let holder = model.tick.agents.first(where: { $0.sid == sid }), !rejected.isEmpty {
			let body = lines.filter { $0.hasPrefix("rejected ") }.map { "- " + $0 }.joined(separator: "\n")
			DispatchQueue.global().async { self.minute(self.held(holder), "Review", body) }
		}
		guard let agent = model.tick.agents.first(where: { $0.sid == sid }), !agent.socket.isEmpty else { return "the session is gone, the review is copied" }
		return post(agent.socket, message) ? "the review is sent to " + agent.name : "not sent to " + agent.name + ", the review is copied"
	}

	func statements(_ log: String, _ from: Int, _ had: [String]) -> (Int, [String]) {
		guard let handle = FileHandle(forReadingAtPath: log) else { return (0, []) }
		let size = Int(handle.seekToEndOfFile())
		let kept = from > 0 && from <= size
		let begin = kept ? from : max(0, size - 2500000)
		handle.seek(toFileOffset: UInt64(begin))
		let data = handle.readDataToEndOfFile()
		handle.closeFile()
		let cut = data.lastIndex(of: 10).map { $0 - data.startIndex + 1 } ?? 0
		let text = String(decoding: data.prefix(cut), as: UTF8.self)
		var found = kept ? had : []
		for line in text.split(separator: "\n") where line.contains("\"type\":\"assistant\"") {
			guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
			for block in ((entry["message"] as? [String: Any])?["content"] as? [[String: Any]]) ?? [] {
				if block["type"] as? String == "text", let said = block["text"] as? String, !said.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
					found.append(said)
				}
				if block["type"] as? String == "tool_use", let tool = block["name"] as? String {
					let input = block["input"] as? [String: Any] ?? [:]
					let subject = ["file_path", "notebook_path", "command", "pattern", "description", "url", "query", "prompt", "skill"].lazy.compactMap { input[$0] as? String }.first ?? ""
					found.append("· " + tool + " " + (subject.split(separator: "\n").first.map(String.init) ?? "").prefix(220))
				}
			}
		}
		return (begin + cut, Array(found.suffix(90)))
	}

	func converse(_ agent: Agent?, _ title: String, _ log: String, _ text: String) {
		model.reply = ""
		model.talk = Model.Talk(agent: agent, title: title, detail: text.isEmpty ? model.short(agent?.dir ?? "") : "", text: text, lines: [])
		DispatchQueue.global().async {
			var lines: [String] = []
			if !text.isEmpty {
				lines.append(text)
			}
			let (read, said) = log.isEmpty ? (0, []) : self.statements(log, 0, [])
			lines += said
			DispatchQueue.main.async {
				if text.isEmpty {
					self.heard = (log, read, said)
				}
				guard self.model.talk?.title == title else { return }
				self.model.talk?.lines = lines.isEmpty ? ["Nothing is read from this session yet."] : lines
			}
		}
	}

	func amend(_ at: Int, _ from: Int, _ to: Int, _ text: String) {
		guard model.reviewing, at >= 0, at < model.hunks.count else { return }
		let hunk = model.hunks[at]
		let step = model.steps[hunk.change]
		var lines = step.proposed.components(separatedBy: "\n")
		guard from >= 1, from <= lines.count else {
			model.status = "the proposed lines of " + hunk.label + " were not read"
			return
		}
		let span = (from - 1)..<min(to, lines.count)
		guard lines[span].joined(separator: "\n") != text else { return }
		lines.replaceSubrange(span, with: text.components(separatedBy: "\n"))
		var given = model.steps.map { _ in [String: Any]() }
		given[step.id]["proposed"] = lines.joined(separator: "\n")
		guard let data = try? JSONSerialization.data(withJSONObject: ["changes": given]), call(Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? "", ["review", model.plan, "judge"], input: data).code == 0 else {
			model.status = "not stored"
			return
		}
		model.hunks = []
		model.hunk = -1
		load(plan: model.plan)
		model.status = "change \(hunk.change + 1): the proposed lines are yours, cut again"
	}

	func alert(_ title: String, _ body: String) {
		let center = UNUserNotificationCenter.current()
		center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
			guard granted else { return }
			let content = UNMutableNotificationContent()
			content.title = title
			content.body = body
			center.add(UNNotificationRequest(identifier: title, content: content, trigger: nil))
		}
	}

	func aim(_ repo: String, _ domain: String) {
		let cli = NSHomeDirectory() + "/.local/bin/slyed"
		DispatchQueue.global().async {
			let ran = call("/bin/bash", ["-c", "cd \"$1\" && \"$2\" tasks focus \"$3\"", "focus", repo, cli, domain])
			DispatchQueue.main.async {
				self.model.status = String(decoding: ran.out, as: UTF8.self).split(separator: "\n").first.map(String.init) ?? "slyed tasks did not run"
				self.stream()
			}
		}
	}

	@discardableResult func plan(_ words: String, in repo: String = "", about extra: [String] = [], done: ((Int32, [String]) -> Void)? = nil) -> Bool {
		let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
		let pointed = repo.isEmpty ? model.pointed : ""
		let held = (model.roots + [model.root]).first { !$0.isEmpty && (pointed == $0 || pointed.hasPrefix($0 + "/")) }
		let dir = !pointed.isEmpty ? held ?? model.root : !repo.isEmpty ? repo : top.isEmpty ? model.root : top
		guard !text.isEmpty, !dir.isEmpty else { return false }
		guard planning.isEmpty else {
			model.status = "a plan is being made, its review opens when it returns"
			return false
		}
		model.pointed = ""
		var about: [String] = []
		if !pointed.isEmpty {
			var folder: ObjCBool = false
			let exists = FileManager.default.fileExists(atPath: pointed, isDirectory: &folder)
			let project = pointed == dir
			about = ["--about", (project ? "Project" : exists && folder.boolValue ? "Folder" : "File") + ": " + (project ? (dir as NSString).lastPathComponent : model.relative(pointed))]
		}
		about += extra.flatMap { ["--about", $0] }
		planning = text
		announce()
		let cli = NSHomeDirectory() + "/.local/bin/slyed"
		DispatchQueue.global().async {
			let ran = call("/bin/bash", ["-c", "cd \"$1\" && \"$2\" tasks plan \"$3\" \"${@:4}\" 2>&1", "plan", dir, cli, text] + about)
			let lines = String(decoding: ran.out, as: UTF8.self).split(separator: "\n").map(String.init)
			DispatchQueue.main.async {
				self.planning = ""
				self.announce()
				self.model.status = ran.code == 0 ? lines.first ?? "slyed tasks plan printed nothing" : lines.last ?? "slyed tasks plan did not run"
				done?(ran.code, lines)
			}
		}
		return true
	}

	func announce() {
		model.running = ((planning.isEmpty ? [] : ["planning: " + String(planning.prefix(60))]) + driven.map { "plan \($0.plan): " + ($0.pids.isEmpty ? "starting" : "\($0.pids.count) running") }).joined(separator: " · ")
	}

	func run(_ dir: String, _ plan: Int) {
		if let at = driven.firstIndex(where: { $0.dir == dir && $0.plan == plan }) {
			driven[at].busy = true
		} else {
			driven.append(Driven(dir: dir, plan: plan, pids: [], busy: true))
		}
		announce()
		let cli = NSHomeDirectory() + "/.local/bin/slyed"
		DispatchQueue.global().async {
			let ran = call("/bin/bash", ["-c", "cd \"$1\" && \"$2\" tasks run \"$3\" 2>&1", "run", dir, cli, String(plan)])
			let lines = String(decoding: ran.out, as: UTF8.self).split(separator: "\n").map(String.init)
			let started = lines.compactMap { $0.firstMatch(of: #/^task \d+: worker (\d+) /#).flatMap { Int32($0.1) } }
			DispatchQueue.main.async {
				guard let at = self.driven.firstIndex(where: { $0.dir == dir && $0.plan == plan }) else { return }
				let alive = self.driven[at].pids.filter { kill($0, 0) == 0 } + started
				if alive.isEmpty {
					self.driven.remove(at: at)
				} else {
					self.driven[at].pids = alive
					self.driven[at].busy = false
				}
				self.announce()
				self.model.status = ran.code != 0 ? lines.last ?? "slyed tasks run did not run" : alive.isEmpty ? "plan \(plan): " + (lines.last ?? "nothing left to start") : "plan \(plan): \(alive.count) running"
			}
		}
	}

	func drive() {
		for one in driven where !one.busy && one.pids.contains(where: { kill($0, 0) != 0 }) {
			run(one.dir, one.plan)
		}
	}

	func held(_ agent: Agent) -> (main: String, ids: [String]) {
		let first = String(decoding: git(agent.dir, ["worktree", "list", "--porcelain"]).out, as: UTF8.self).split(separator: "\n").first.map(String.init) ?? ""
		guard first.hasPrefix("worktree ") else { return ("", []) }
		let main = String(first.dropFirst(9))
		return (main, taskRows(main).filter { $0["session"] == agent.name }.compactMap { $0["id"] })
	}

	func minute(_ held: (main: String, ids: [String]), _ heading: String, _ body: String) {
		guard !body.isEmpty else { return }
		let cli = NSHomeDirectory() + "/.local/bin/slyed"
		for id in held.ids {
			_ = call("/bin/bash", ["-c", "cd \"$1\" && printf '%s\\n' \"$4\" | \"$2\" tasks section \"$3\" \"$5\"", "section", held.main, cli, id, body, heading])
		}
	}

	@objc func kitPanel(_ sender: Any?) {
		model.kitOpen.toggle()
		if model.kitOpen {
			model.boardOpen = false
			model.memoryOpen = false
			model.screen = ""
			model.inspected = ""
			model.graphed = ""
		}
	}

	@objc func memoryPanel(_ sender: Any?) {
		model.memoryOpen.toggle()
		if model.memoryOpen {
			model.boardOpen = false
			model.kitOpen = false
			model.screen = ""
			model.inspected = ""
			model.graphed = ""
			loadMemory()
			surface()
		}
	}

	func slybar(_ args: [String], in dir: String? = nil, input: Data? = nil, _ done: @escaping (Int32, String) -> Void) {
		let cli = NSHomeDirectory() + "/.local/bin/slyed"
		DispatchQueue.global().async {
			let ran = call(cli, args, dir: dir, input: input)
			let text = String(decoding: ran.out, as: UTF8.self)
			DispatchQueue.main.async { done(ran.code, text) }
		}
	}

	@objc func changelogPanel(_ sender: Any?) {
		openScreen("changelog")
	}

	@objc func questionsPanel(_ sender: Any?) {
		Tips.shared.hide()
		model.questionsOpen.toggle()
		if model.questionsOpen {
			if model.dialog {
				model.screen = ""
			}
			loadScreen("questions")
			surface()
		}
	}

	func loadChangelog() {
		let chronicle = model.chronicle
		let dir = top.isEmpty ? model.root : top
		let version = chronicle.version
		chronicle.busy = "reading the range"
		drafter.async {
			var found = library().flatMap { Changelog.read(dir, version, $0) }
			let held = Set(((found?["entry"] as? [String: Any])?["lines"] as? [[String: Any]] ?? []).compactMap { $0["task"] as? Int })
			let fresh: [[String: Any]] = (found?["items"] as? [[String: Any]] ?? []).compactMap { one in
				let task = one["task"] as? Int ?? 0
				let title = (one["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "."))
				guard task > 0, !title.isEmpty, one["included"] as? Bool ?? true, !held.contains(task) else { return nil }
				let first = (one["result"] as? String ?? "").split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
				let sentence = (first.range(of: ". ").map { String(first[..<$0.lowerBound]) } ?? first).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
				return ["text": String((title + (sentence.isEmpty ? "" : ": " + sentence)).prefix(240)), "route": "", "task": task]
			}
			if !fresh.isEmpty, let version = found?["version"] as? String, !version.isEmpty, let given = try? JSONSerialization.data(withJSONObject: fresh),
				call(NSHomeDirectory() + "/.local/bin/slyed", ["changelog", "propose", version], dir: dir, input: given).code == 0 {
				found = library().flatMap { Changelog.read(dir, version, $0) }
			}
			let commit = { (one: [String: Any]) -> LogCommit in
				LogCommit(id: one["sha"] as? String ?? "", subject: one["subject"] as? String ?? "", author: one["author"] as? String ?? "", at: one["at"] as? String ?? "",
					files: (one["files"] as? [[String: Any]] ?? []).map { ($0["path"] as? String ?? "") + "  +\($0["added"] as? Int ?? 0) -\($0["removed"] as? Int ?? 0)" })
			}
			let items = (found?["items"] as? [[String: Any]] ?? []).map { one in
				LogItem(id: one["task"] as? Int ?? 0, kind: one["kind"] as? String ?? "", domain: one["domain"] as? String ?? "", title: one["title"] as? String ?? "", result: one["result"] as? String ?? "",
					included: one["included"] as? Bool ?? true, commits: (one["commits"] as? [[String: Any]] ?? []).map(commit))
			}
			let loose = (found?["loose"] as? [[String: Any]] ?? []).map(commit)
			let entry = found?["entry"] as? [String: Any] ?? [:]
			let lines = (entry["lines"] as? [[String: Any]] ?? []).map { one in
				LogLine(id: one["id"] as? Int ?? 0, text: one["text"] as? String ?? "", route: one["route"] as? String ?? "", task: one["task"] as? Int ?? 0, origin: one["origin"] as? String ?? "",
					status: one["status"] as? String ?? "pending", comment: one["comment"] as? String ?? "")
			}
			let example = found?["example"] as? [String: Any] ?? [:]
			DispatchQueue.main.async {
				chronicle.busy = ""
				guard let found else {
					self.model.status = "slyed changelog could not read the range of " + self.model.short(dir)
					return
				}
				chronicle.version = found["version"] as? String ?? ""
				chronicle.range = found["range"] as? String ?? ""
				chronicle.folder = found["folder"] as? String ?? ""
				chronicle.routes = found["routes"] as? [String] ?? []
				chronicle.keys = example["keys"] as? [String] ?? []
				chronicle.values = example["values"] as? [String] ?? []
				chronicle.stem = example["stem"] as? String ?? ""
				chronicle.summary = entry["description"] as? String ?? ""
				chronicle.written = entry["written"] as? String ?? ""
				chronicle.items = items
				chronicle.loose = loose
				chronicle.lines = lines
				if chronicle.at >= lines.count || chronicle.at < 0 {
					chronicle.at = lines.firstIndex { $0.status == "pending" } ?? (lines.isEmpty ? -1 : 0)
				}
			}
		}
	}

	func changeLine(_ at: Int) {
		let chronicle = model.chronicle
		guard at >= 0, at < chronicle.lines.count else { return }
		let line = chronicle.lines[at]
		slybar(["changelog", "line", String(line.id), "--text", line.text, "--route", line.route, "--status", line.status, "--comment", line.comment], in: top.isEmpty ? model.root : top) { code, _ in
			if code != 0 {
				self.model.status = "slyed changelog refused the change to line \(at + 1)"
			}
		}
	}

	func judgeLine(_ status: String) {
		let chronicle = model.chronicle
		guard chronicle.line != nil else { return }
		let at = chronicle.at
		let comment = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		chronicle.lines[at].status = status
		if !comment.isEmpty {
			chronicle.lines[at].comment = comment
		}
		model.pulse.draft = ""
		changeLine(at)
		let after = chronicle.lines.indices.filter { $0 > at } + chronicle.lines.indices.filter { $0 < at }
		if let next = after.first(where: { chronicle.lines[$0].status == "pending" }) {
			chronicle.at = next
		}
	}

	func stepLine(_ down: Bool) {
		let chronicle = model.chronicle
		guard !chronicle.lines.isEmpty else { return }
		chronicle.at = max(0, min(chronicle.lines.count - 1, chronicle.at + (down ? 1 : -1)))
	}

	func addLine() {
		let chronicle = model.chronicle
		let text = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !text.isEmpty, !chronicle.version.isEmpty else {
			model.status = "write the line in the field first"
			return
		}
		model.pulse.draft = ""
		slybar(["changelog", "add", chronicle.version, "--text", text], in: top.isEmpty ? model.root : top) { code, _ in
			guard code == 0 else {
				self.model.status = "slyed changelog refused the line"
				return
			}
			chronicle.at = chronicle.lines.count
			self.loadChangelog()
		}
	}

	func describeChangelog() {
		let chronicle = model.chronicle
		slybar(["changelog", "entry", chronicle.version, "--description", chronicle.summary], in: top.isEmpty ? model.root : top) { code, _ in
			self.model.status = code == 0 ? "the description of " + chronicle.version + " is kept" : "slyed changelog refused the description"
		}
	}

	func includeTask(_ task: Int, _ on: Bool) {
		let chronicle = model.chronicle
		guard let at = chronicle.items.firstIndex(where: { $0.id == task }) else { return }
		chronicle.items[at].included = on
		slybar(["changelog", "include", chronicle.version, String(task), on ? "on" : "off"], in: top.isEmpty ? model.root : top) { code, _ in
			if code != 0 {
				self.model.status = "slyed changelog refused to change #\(task)"
			}
		}
	}

	func targetChangelog() {
		let dir = top.isEmpty ? model.root : top
		let panel = NSOpenPanel()
		panel.canChooseDirectories = true
		panel.canChooseFiles = false
		panel.canCreateDirectories = true
		panel.directoryURL = URL(fileURLWithPath: model.chronicle.folder.isEmpty ? dir : dir + "/" + model.chronicle.folder)
		panel.message = "The folder the changelog files of " + model.short(dir) + " live in"
		guard panel.runModal() == .OK, let picked = panel.url?.path else { return }
		slybar(["changelog", "folder", picked], in: dir) { code, out in
			self.model.status = code == 0 ? out.trimmingCharacters(in: .whitespacesAndNewlines) : "slyed changelog refused the folder"
			self.loadChangelog()
		}
	}

	func writeChangelog() {
		let chronicle = model.chronicle
		guard !chronicle.folder.isEmpty else {
			targetChangelog()
			return
		}
		let accepted = chronicle.lines.filter { $0.status == "accepted" }.count
		let alert = NSAlert()
		alert.messageText = "Write " + chronicle.folder + "/" + chronicle.version + ".md?"
		alert.informativeText = "\(accepted) accepted lines are written in the format of the newest file in " + chronicle.folder + "; rejected and pending lines are left out."
		alert.addButton(withTitle: "Write")
		alert.addButton(withTitle: "Cancel")
		guard accepted > 0, alert.runModal() == .alertFirstButtonReturn else {
			if accepted == 0 {
				model.status = "no accepted line, nothing is written"
			}
			return
		}
		slybar(["changelog", "write", chronicle.version], in: top.isEmpty ? model.root : top) { code, out in
			self.model.status = code == 0 ? out.trimmingCharacters(in: .whitespacesAndNewlines) : "slyed changelog did not write " + chronicle.version
			self.loadChangelog()
			self.refresh()
		}
	}

	func draftChangelog() {
		let chronicle = model.chronicle
		let repo = top.isEmpty ? model.root : top
		let picked = chronicle.items.filter(\.included)
		guard !picked.isEmpty else {
			model.status = "no task of the range is included, nothing to draft"
			return
		}
		let tasks = picked.map { item in "#\(item.id) \(item.kind) \(item.domain): \(item.title)" + (item.result.isEmpty ? "" : ". Result: " + String(item.result.replacingOccurrences(of: "\n", with: " ").prefix(400))) }
		var message = "Draft the changelog lines of \(chronicle.version) for \(repo), range \(chronicle.range), from the done tasks below. One capability per line, in the present tense, naming what a person using the app now does or sees; leave out what nobody can see and never invent a benefit. Give a line the router path of its page where it has one, read from the routes of slyed changelog --json, and the number of the task it comes from. Change no file. Hand the lines back by piping a JSON array of {\"text\", \"route\", \"task\"} into: slyed changelog propose \(chronicle.version), run in \(repo). They come back in Slyed to be accepted or rejected."
		message += "\nTasks:\n" + tasks.joined(separator: "\n")
		if !chronicle.loose.isEmpty {
			message += "\nCommits no task holds:\n" + chronicle.loose.prefix(20).map { String($0.id.prefix(9)) + " " + $0.subject }.joined(separator: "\n")
		}
		slyedapp.copy(message)
		let agent = model.tick.agents.first { !$0.socket.isEmpty && !$0.dir.isEmpty && (repo == $0.dir || repo.hasPrefix($0.dir + "/") || $0.dir.hasPrefix(repo + "/")) }
		guard let agent else {
			model.status = "no Claude Code session in " + model.short(repo) + ", the draft request is copied"
			return
		}
		let version = chronicle.version
		DispatchQueue.global().async {
			let sent = self.post(agent.socket, message)
			note("comments.log", agent.name + " changelog " + version)
			DispatchQueue.main.async { self.model.status = sent ? "draft asked of " + agent.name : "not sent to " + agent.name + ", the draft request is copied" }
		}
	}

	func draftChange(_ target: String) {
		let chronicle = model.chronicle
		let dir = top.isEmpty ? model.root : top
		if model.screen != "changelog" {
			openScreen("changelog")
		}
		chronicle.part = "lines"
		chronicle.busy = "drafting from " + target
		slybar(["changelog", "draft", target, "--json"] + (chronicle.version.isEmpty ? [] : ["--version", chronicle.version]), in: dir) { code, text in
			chronicle.busy = ""
			guard code == 0, let found = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else {
				self.model.status = "slyed changelog could not draft from " + target
				return
			}
			let lines = found["lines"] as? [[String: Any]] ?? []
			let skipped = found["skipped"] as? String ?? ""
			self.model.status = lines.isEmpty ? (skipped.isEmpty ? "no line for " + target : skipped) : "\(lines.count) lines drafted from " + target
			if !lines.isEmpty {
				chronicle.at = chronicle.lines.count
			}
			self.loadChangelog()
		}
	}

	@objc func projectPanel(_ sender: Any?) {
		openScreen("project")
	}

	@objc func worktreePanel(_ sender: Any?) {
		openScreen("git")
	}

	func loadStanding() {
		let dir = top.isEmpty ? model.root : top
		guard !dir.isEmpty else { return }
		slybar(["project", "--json"], in: dir) { code, out in
			guard code == 0, let found = try? JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any] else { return }
			let systems = found["systems"] as? [String: Bool] ?? [:]
			let state = found["state"] as? String ?? ""
			let standing = Standing(root: found["root"] as? String ?? dir, state: state == "unasked" ? "" : state, off: Set(systems.filter { !$0.value }.map(\.key)).subtracting(state == "on" ? [] : Standing.systems),
				rules: (found["rules"] as? [[String: Any]] ?? []).map { Ruling(id: $0["id"] as? Int ?? 0, kind: $0["kind"] as? String ?? "", target: $0["target"] as? String ?? "", systems: $0["systems"] as? [String] ?? []) })
			if self.model.standing != standing {
				self.model.standing = standing
			}
		}
	}

	func allowSystem(_ system: String, _ on: Bool) {
		let dir = model.standing.root.isEmpty ? (top.isEmpty ? model.root : top) : model.standing.root
		slybar(["project", on ? "on" : "off"] + (system.isEmpty ? [] : [system]), in: dir) { code, _ in
			self.model.status = code == 0 ? (system.isEmpty ? "slycbar " : system + " ") + (on ? "on" : "off") + " for " + (dir as NSString).lastPathComponent : "slyed project refused the change"
			self.loadStanding()
			self.loadLoops()
		}
	}

	func gateItem(_ kind: String, _ target: String, _ system: String, _ include: Bool) {
		let dir = model.standing.root
		guard !dir.isEmpty else { return }
		let reach = Standing.reach[kind] ?? []
		let held = model.standing.rules.first { $0.kind == kind && $0.target == target }
		var systems = Set(held.map { $0.systems.isEmpty ? reach : $0.systems } ?? [])
		if include { systems.remove(system) } else { systems.insert(system) }
		let args = systems.isEmpty ? (held.map { ["project", "rule", "drop", String($0.id)] } ?? []) : ["project", "rule", "add", kind, target, "--systems", systems.sorted().joined(separator: ",")]
		guard !args.isEmpty else {
			model.status = target + " is left out through " + (model.standing.rule(kind, target).map { $0.kind + " " + $0.target } ?? "a rule") + "; change that rule in Project Settings"
			return
		}
		slybar(args, in: dir) { code, out in
			self.model.status = code == 0 ? out.trimmingCharacters(in: .whitespacesAndNewlines) : "slyed project refused the rule"
			self.loadStanding()
		}
	}

	func unrule(_ id: Int) {
		slybar(["project", "rule", "drop", String(id)], in: model.standing.root) { code, out in
			self.model.status = code == 0 ? out.trimmingCharacters(in: .whitespacesAndNewlines) : "slyed project refused to drop the rule"
			self.loadStanding()
		}
	}

	func loadLoops() {
		let dir = model.standing.root.isEmpty ? (top.isEmpty ? model.root : top) : model.standing.root
		guard !dir.isEmpty else { return }
		slybar(["loop", "status", "--here", "--json"], in: dir) { code, out in
			guard code == 0, let found = try? JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any] else {
				if self.model.loops != Loops(root: dir) { self.model.loops = Loops(root: dir) }
				return
			}
			func entries(_ key: String) -> [Loops.Entry] {
				(found[key] as? [[String: Any]] ?? []).map { Loops.Entry(id: $0["id"] as? String ?? "", revision: $0["revision"] as? Int ?? 0, who: $0["who"] as? String ?? "", proposed: $0["proposed"] as? Int ?? 0, on: $0["on"] as? Bool ?? true) }
			}
			let loops = Loops(root: found["root"] as? String ?? dir, state: found["loop"] as? String ?? "", tasks: found["tasks"] as? Bool ?? false, agents: entries("agents"), rules: entries("rules"))
			if self.model.loops != loops {
				self.model.loops = loops
			}
		}
	}

	func changeLoop(_ args: [String], input: Data? = nil, refused: String) {
		slybar(["loop"] + args, in: model.loops.root, input: input) { code, out in
			self.model.status = code == 0 ? out.trimmingCharacters(in: .whitespacesAndNewlines) : refused
			self.loadLoops()
		}
	}

	func readLoop(_ kind: String, _ id: String, _ done: @escaping (String) -> Void) {
		slybar(["loop", kind, "show", id], in: model.loops.root) { code, out in
			guard code == 0 else {
				self.model.status = "slyed loop has no " + kind + " " + id
				return
			}
			done(out)
		}
	}

	func worktreeRows(_ listed: [[String: Any]]) -> [Worktree] {
		let ago = RelativeDateTimeFormatter()
		ago.unitsStyle = .abbreviated
		let stamp = ISO8601DateFormatter()
		return listed.map { one in
			let task = one["task"] as? [String: Any]
			let made = (one["date"] as? String).flatMap { stamp.date(from: $0) }
			return Worktree(repo: one["repo"] as? String ?? "", path: one["path"] as? String ?? "", branch: one["branch"] as? String ?? "", subject: one["subject"] as? String ?? "", primary: one["primary"] as? String ?? "",
				age: made.map { ago.localizedString(for: $0, relativeTo: Date()) } ?? "", at: made ?? .distantPast,
				ahead: one["ahead"] as? Int ?? 0, behind: one["behind"] as? Int ?? 0,
				merged: one["merged"] as? Bool ?? false, dirty: one["dirty"] as? Int ?? 0, prunable: one["prunable"] as? Bool ?? false, stale: one["stale"] as? Bool ?? false,
				task: task?["id"] as? Int ?? 0, status: task?["status"] as? String ?? "")
		}
	}

	func loadWorktrees() {
		model.grove.busy = true
		let open = top
		DispatchQueue.global().async {
			let store = library()
			let projects = store.map { Consent.projects($0) } ?? []
			var mine: [[String: Any]]?
			if let store, projects.contains(open) {
				let found = Consent.worktrees(open, store)
				mine = found
				DispatchQueue.main.async {
					var merged = self.model.worktrees
					let first = merged.firstIndex { $0.repo == open }
					merged.removeAll { $0.repo == open }
					merged.insert(contentsOf: self.worktreeRows(found), at: min(first ?? merged.count, merged.count))
					if self.model.worktrees != merged {
						self.model.worktrees = merged
					}
				}
			}
			let listed = store.map { store in projects.flatMap { $0 == open && mine != nil ? mine! : Consent.worktrees($0, store) } }
			DispatchQueue.main.async {
				self.model.grove.busy = false
				guard let listed else { return }
				let found = self.worktreeRows(listed)
				if self.model.worktrees != found {
					self.model.worktrees = found
				}
			}
		}
	}

	func dropWorktrees(_ paths: [String]) {
		slybar(["project", "worktrees", "drop"] + paths) { code, out in
			let said = out.split(separator: "\n").joined(separator: "; ")
			self.model.status = said.isEmpty ? (code == 0 ? "no worktree removed" : "slyed project refused to drop the worktree") : said
			self.loadWorktrees()
		}
	}

	@objc func scoutPanel(_ sender: Any?) {
		openScreen("scout")
	}

	func finds(_ out: [[String: Any]]) -> [Find] {
		out.map { one in
			var found = Find(id: one["key"] as? String ?? "", source: one["source"] as? String ?? "", kind: one["kind"] as? String ?? "", title: one["title"] as? String ?? "", url: one["url"] as? String ?? "", link: one["link"] as? String ?? "",
				image: one["image"] as? String ?? "", score: one["score"] as? Int ?? 0, description: one["description"] as? String ?? "", language: one["language"] as? String ?? "", topics: one["topics"] as? [String] ?? [],
				mark: one["mark"] as? String ?? "", note: one["note"] as? String ?? "", first: one["first_seen"] as? String ?? "", history: one["history"] as? [Int] ?? [], growth: (one["growth"] as? NSNumber)?.doubleValue ?? 0, week: one["week"] as? Int ?? 0)
			found.taking = found.points("worth taking").count
			return found
		}
	}

	func loadScout() {
		let lookout = model.lookout
		lookout.busy = "reading the sources"
		let count = max(lookout.loaded, Lookout.page)
		DispatchQueue.global().async {
			let items = self.finds(library().map { Scout.found($0, 0, count) } ?? [])
			DispatchQueue.main.async {
				lookout.busy = ""
				lookout.items = items
				lookout.loaded = items.count
				lookout.more = items.count == count
				if lookout.at >= lookout.shown.count {
					lookout.at = -1
				}
				if !lookout.query.trimmingCharacters(in: .whitespaces).isEmpty {
					lookout.seek()
				}
			}
		}
	}

	func moreScout() {
		let lookout = model.lookout
		guard lookout.more, lookout.busy.isEmpty, !lookout.paging else { return }
		lookout.paging = true
		let from = lookout.loaded
		DispatchQueue.global().async {
			let page = self.finds(library().map { Scout.found($0, from, Lookout.page) } ?? [])
			DispatchQueue.main.async {
				let held = Set(lookout.items.map(\.id))
				lookout.items += page.filter { !held.contains($0.id) }
				lookout.loaded = from + page.count
				lookout.more = page.count == Lookout.page
				lookout.paging = false
			}
		}
	}

	func seekScout() {
		let lookout = model.lookout
		let text = lookout.query.trimmingCharacters(in: .whitespaces)
		searched += 1
		let mine = searched
		guard !text.isEmpty else {
			lookout.ranks = [:]
			return
		}
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
			guard mine == self.searched else { return }
			self.slybar(["scout", "search", "--json", "--top", "300", text]) { _, out in
				guard mine == self.searched else { return }
				var ranks: [String: Double] = [:]
				var hits: [[String: Any]] = []
				for line in out.split(separator: "\n") {
					guard let hit = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let key = hit["key"] as? String else { continue }
					ranks[key] = (hit["rank"] as? NSNumber)?.doubleValue ?? 0
					hits.append(hit)
				}
				let held = Set(lookout.items.map(\.id))
				lookout.items += self.finds(hits.filter { !held.contains($0["key"] as? String ?? "") })
				lookout.ranks = ranks
				lookout.at = -1
			}
		}
	}

	func stepScout(_ row: Int, _ column: Int) {
		let lookout = model.lookout
		let count = lookout.shown.count
		guard count > 0 else { return }
		guard lookout.at >= 0 else {
			lookout.at = 0
			return
		}
		let columns = max(lookout.columns, 1)
		let target = lookout.at + column + row * columns
		if target < 0 {
			return
		}
		lookout.at = target < count ? target : row > 0 && lookout.at / columns < (count - 1) / columns ? count - 1 : lookout.at
	}

	func judgeScout(_ mark: String) {
		let lookout = model.lookout
		let shown = lookout.shown
		guard lookout.at >= 0, lookout.at < shown.count, let index = lookout.items.firstIndex(where: { $0.id == shown[lookout.at].id }) else { return }
		let item = lookout.items[index]
		let next = item.mark == mark ? "none" : mark
		lookout.items[index].mark = next == "none" ? "" : next
		slybar(["scout", "mark", String(item.id), next]) { code, _ in
			if code != 0 {
				self.model.status = "slyed scout refused the mark"
			}
		}
		stepScout(0, 1)
	}

	func openFind(_ item: Find) {
		let url = item.kind == "post" && !item.link.isEmpty && !item.url.contains("github.com/") ? item.link : item.url
		DispatchQueue.global().async {
			let ran = call(NSHomeDirectory() + "/go/bin/slyb", ["tab", "create", url])
			DispatchQueue.main.async {
				if ran.code != 0, let target = URL(string: url) {
					NSWorkspace.shared.open(target)
				}
				self.model.status = ran.code == 0 ? "opened in Slyb" : "Slyb did not take it, opened in the default browser"
			}
		}
	}

	func boardFind(_ item: Find) {
		guard !item.image.isEmpty else { return }
		slybar(["scout", "keep", item.id]) { _, _ in
			self.design(["add", item.image, "--board", self.model.studio.mood?.name ?? "inspiration", "--note", item.title]) { done in
				if done, self.model.screen == "design" {
					self.loadDesign()
				}
			}
		}
	}

	func analyseFind(_ item: Find) {
		let alert = NSAlert()
		alert.messageText = "Analyse " + item.title + "?"
		alert.informativeText = "The repo is shallow cloned into the cache and read against what slycbar already has; the findings note is kept with the item and is searchable."
		alert.addButton(withTitle: "Analyse")
		alert.addButton(withTitle: "Cancel")
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		model.lookout.busy = "analysing " + item.title
		slybar(["scout", "analyse", String(item.id)]) { code, out in
			self.model.lookout.busy = ""
			self.model.status = code == 0 ? "analysed " + item.title : "slyed scout analyse did not finish " + item.title
			self.loadScout()
		}
	}

	func takeFind(_ item: Find, _ point: String) {
		if plan("Take in from " + item.title + " (" + item.url + "): " + point + " Land it where this point says it would land.") {
			model.lookout.taken.insert(item.ticket(point))
			slybar(["scout", "keep", item.id]) { _, _ in }
		}
	}

	func pulls(_ out: [[String: Any]]) -> [Pull] {
		out.map { one in
			Pull(id: one["id"] as? Int ?? 0, repo: one["repo"] as? String ?? "", number: one["number"] as? Int ?? 0, title: one["title"] as? String ?? "", state: one["state"] as? String ?? "", draft: one["draft"] as? Bool ?? false, author: one["author"] as? String ?? "",
				url: one["url"] as? String ?? "", head: one["head"] as? String ?? "", base: one["base"] as? String ?? "", additions: one["additions"] as? Int ?? 0, deletions: one["deletions"] as? Int ?? 0, files: one["files"] as? Int ?? 0,
				reasons: one["reasons"] as? [String] ?? [], created: one["created_at"] as? String ?? "", updated: one["updated_at"] as? String ?? "", comments: one["comments"] as? Int ?? 0, unseen: one["unseen"] as? Int ?? 0)
		}
	}

	func pullNotes(_ read: [String: Any]?) -> [PullNote] {
		(read?["items"] as? [[String: Any]] ?? []).enumerated().map { at, item in
			PullNote(id: at, kind: item["kind"] as? String ?? "", author: item["author"] as? String ?? "", body: item["body"] as? String ?? "", state: item["state"] as? String ?? "", path: item["path"] as? String ?? "", line: item["line"] as? Int ?? 0,
				url: item["url"] as? String ?? "", created: item["created_at"] as? String ?? "", unseen: item["unseen"] as? Bool ?? false, side: item["side"] as? String ?? "", replyTo: item["reply_to"] as? String ?? "", remote: item["remote"] as? String ?? "")
		}
	}

	func pullFiles(_ out: [[String: Any]]) -> [PullFile] {
		out.map { file in
			var at = 0
			let hunks: [PullHunk] = (file["hunks"] as? [[String: Any]] ?? []).enumerated().map { n, hunk in
				let rows: [PullRow] = (hunk["rows"] as? [[String: Any]] ?? []).map { row in
					at += 1
					return PullRow(id: at, t: row["t"] as? String ?? " ", a: row["a"] as? Int ?? 0, b: row["b"] as? Int ?? 0, s: row["s"] as? String ?? "")
				}
				return PullHunk(id: n, head: hunk["head"] as? String ?? "", rows: rows)
			}
			return PullFile(id: file["id"] as? Int ?? 0, path: file["path"] as? String ?? "", previous: file["previous"] as? String ?? "", status: file["status"] as? String ?? "", additions: file["additions"] as? Int ?? 0, deletions: file["deletions"] as? Int ?? 0, hunks: hunks)
		}
	}

	func loadRemote() {
		let remote = model.remote
		remote.busy = "reading the pull requests"
		DispatchQueue.global().async {
			let items = self.pulls(library().map { Pulls.listed($0) } ?? [])
			DispatchQueue.main.async {
				remote.busy = ""
				remote.items = items
				let fresh = items.filter { $0.unseen > 0 }
				if self.model.pulled != fresh {
					self.model.pulled = fresh
				}
			}
		}
	}

	func loadDiff(_ one: Pull, then: @escaping () -> Void = {}) {
		let remote = model.remote
		guard !remote.reading.contains(one.id) else { return }
		remote.reading.insert(one.id)
		slybar(["pulls", "diff", String(one.id)]) { code, _ in
			DispatchQueue.global().async {
				let files = self.pullFiles(code == 0 ? library().map { Pulls.filed($0, one.id) } ?? [] : [])
				let read = library().flatMap { Pulls.read($0, one.id) }
				DispatchQueue.main.async {
					remote.reading.remove(one.id)
					if code == 0 {
						if remote.filed[one.id] == nil {
							remote.folded.formUnion(files.map(\.id))
						}
						remote.filed[one.id] = files
					} else {
						self.model.status = "slyed pulls could not read the files of " + one.label
					}
					remote.noted[one.id] = self.pullNotes(read)
					if code == 0 {
						then()
					}
				}
			}
		}
	}

	func expandPull(_ one: Pull) {
		let remote = model.remote
		if remote.expanded.contains(one.id) {
			remote.expanded.remove(one.id)
			return
		}
		remote.expanded.insert(one.id)
		if remote.filed[one.id] == nil {
			loadDiff(one)
		}
	}

	func applyPull(_ one: Pull, _ read: [String: Any]?) {
		let remote = model.remote
		remote.noted[one.id] = pullNotes(read)
		guard remote.opened == one.id else { return }
		remote.body = read?["body"] as? String ?? ""
		remote.info = PullInfo(mergeState: read?["merge_state"] as? String ?? "", labels: read?["labels"] as? [String] ?? [], assignees: read?["assignees"] as? [String] ?? [], requested: read?["requested"] as? [String] ?? [],
			checks: read?["checks"] as? [[String]] ?? [], mergedAt: read?["merged_at"] as? String ?? "", closedAt: read?["closed_at"] as? String ?? "", mergedBy: read?["merged_by"] as? String ?? "")
	}

	func refreshPull(_ one: Pull) {
		DispatchQueue.global().async {
			let read = library().flatMap { Pulls.read($0, one.id) }
			DispatchQueue.main.async {
				self.applyPull(one, read)
				self.loadRemote()
			}
		}
	}

	func sendPull(_ one: Pull, _ args: [String], _ text: String) {
		model.status = "sending to GitHub"
		slybar(args, input: Data(text.utf8)) { code, _ in
			self.model.status = code == 0 ? "sent to " + one.label : "slyed pulls: GitHub refused it, nothing was sent"
			if code == 0 {
				self.model.remote.cancel()
				self.refreshPull(one)
			}
		}
	}

	func actPull(_ one: Pull, _ verb: String) {
		func run(_ args: [String]) {
			model.status = "sending to GitHub"
			slybar(args) { code, _ in
				self.model.status = code == 0 ? verb + " done on " + one.label : "slyed pulls: GitHub refused the " + verb + ", nothing changed"
				if code == 0 {
					self.refreshPull(one)
				}
			}
		}
		let id = String(one.id)
		switch verb {
		case "merge":
			slybar(["pulls", "methods", id]) { _, out in
				let allowed = out.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
				guard !allowed.isEmpty else {
					self.model.status = "the repository of " + one.label + " allows no merge method"
					return
				}
				let alert = NSAlert()
				alert.messageText = "Merge " + one.label + " into " + one.base + "?"
				alert.informativeText = one.title + "\nThis merges it on GitHub as the gh login, with the method you press."
				allowed.forEach { alert.addButton(withTitle: $0.prefix(1).uppercased() + $0.dropFirst()) }
				alert.addButton(withTitle: "Cancel")
				let pressed = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
				guard pressed >= 0, pressed < allowed.count else { return }
				run(["pulls", "merge", id, "--method", allowed[pressed]])
			}
		case "close":
			let alert = NSAlert()
			alert.messageText = "Close " + one.label + "?"
			alert.informativeText = one.title + "\nThis closes it on GitHub as the gh login; reopen puts it back."
			alert.addButton(withTitle: "Close")
			alert.addButton(withTitle: "Cancel")
			guard alert.runModal() == .alertFirstButtonReturn else { return }
			run(["pulls", "close", id])
		default:
			run(["pulls", verb, id])
		}
	}

	func commentPull() {
		guard let one = model.pull, let pick = sheet.selections().first, pick.hunk < sheet.hunks.count, sheet.hunks[pick.hunk].change < sheet.paths.count else {
			model.status = "select the lines to comment on in the diff first"
			return
		}
		let hunk = sheet.hunks[pick.hunk]
		let right = hunk.rows.contains { ($0["b"] as? Int ?? 0) == pick.end && $0["t"] as? String != "-" }
		aimed = [one.id, pick.end, right ? 1 : 0, hunk.change]
		model.palette = "github"
		model.query = ""
	}

	func sendPullLine(_ text: String) {
		guard let one = model.pull, aimed.count == 4, aimed[3] < sheet.paths.count else { return }
		sendPull(one, ["pulls", "line", String(one.id), sheet.paths[aimed[3]], String(aimed[1]), aimed[2] == 1 ? "RIGHT" : "LEFT"], text)
	}

	func selected() -> [String] {
		guard let pick = sheet.selections().first, pick.hunk < sheet.hunks.count, sheet.hunks[pick.hunk].change < sheet.paths.count else { return [] }
		let hunk = sheet.hunks[pick.hunk]
		let right = hunk.rows.contains { ($0["b"] as? Int ?? 0) == pick.end && $0["t"] as? String != "-" }
		return [sheet.paths[hunk.change], String(pick.end), right ? "RIGHT" : "LEFT", String(pick.line)]
	}

	func judgePull(_ verb: String) {
		guard let one = model.pull else { return }
		let text = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		let id = String(one.id)
		var args: [String]
		switch verb {
		case "comment":
			let spot = selected()
			args = spot.isEmpty ? ["pulls", "comment", id] : ["pulls", "line", id] + spot.prefix(3)
		default:
			args = ["pulls", "review", id, verb]
		}
		guard !text.isEmpty || verb == "approve" else {
			model.status = "write the text in the field first"
			return
		}
		model.status = "sending to GitHub"
		slybar(args, input: Data(text.utf8)) { code, _ in
			self.model.status = code == 0 ? (verb == "comment" ? "comment" : verb.replacingOccurrences(of: "-", with: " ")) + " sent to " + one.label : "slyed pulls: GitHub refused it, nothing was sent"
			guard code == 0 else { return }
			self.model.pulse.draft = ""
			self.refreshPull(one)
		}
	}

	func askPull(_ one: Pull) {
		let inside = model.pull?.id == one.id && model.sheeted
		let spot = inside ? selected() : []
		let asked = inside ? model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines) : ""
		model.status = "Claude reads " + one.label + (spot.isEmpty ? "" : " at " + (spot[0] as NSString).lastPathComponent + ":" + spot[1])
		slybar(["pulls", "ask", String(one.id)] + (spot.isEmpty ? [] : [spot[0], spot[3], spot[2], spot[1]]), input: Data(asked.utf8)) { code, out in
			let answer = out.trimmingCharacters(in: .whitespacesAndNewlines)
			guard code == 0, !answer.isEmpty else {
				self.model.status = "Claude gave no review of " + one.label
				return
			}
			self.model.status = "Claude's review is in the field, edit it and send it or drop it; nothing went to GitHub"
			if inside {
				self.model.pulse.draft = answer
			} else {
				self.model.remote.draft = answer
				self.model.remote.start("top", ["pulls", "comment", String(one.id)], "comment")
			}
		}
	}

	func reviewPull(_ one: Pull, _ path: String) {
		guard let files = model.remote.filed[one.id] else {
			model.status = "reading the files of " + one.label
			loadDiff(one) { self.reviewPull(one, path) }
			return
		}
		var hunks: [Hunk] = []
		var paths: [String] = []
		var sections: [Sheet.Section] = []
		var placed: [Int: [(row: Int, text: String)]] = [:]
		let notes = (model.remote.noted[one.id] ?? []).filter { $0.kind == "review_comment" && $0.line > 0 }
		for file in files where !file.hunks.isEmpty {
			let start = hunks.count
			for (n, part) in file.hunks.enumerated() {
				let rows: [[String: Any]] = part.rows.map { ["t": $0.t, "a": $0.a, "b": $0.b, "s": $0.s] }
				let plus = part.rows.filter { $0.t == "+" }.map(\.b)
				let minus = part.rows.filter { $0.t == "-" }.map(\.a)
				let lines = plus.isEmpty ? minus : plus
				var hunk = Hunk(id: hunks.count, change: paths.count, part: n + 1, side: plus.isEmpty ? "base" : "proposed", line: lines.first ?? 1, end: lines.last ?? 1, rows: rows)
				hunk.added = plus.count
				hunk.removed = minus.count
				hunk.pairs = pairs(rows)
				for note in notes where note.path == file.path {
					let left = note.side == "LEFT"
					guard let row = part.rows.lastIndex(where: { left ? $0.t != "+" && $0.a == note.line : $0.t != "-" && $0.b == note.line }) else { continue }
					placed[hunk.id, default: []].append((row, note.author + ": " + note.body))
				}
				hunks.append(hunk)
			}
			paths.append(file.path)
			sections.append(Sheet.Section(title: (file.path as NSString).lastPathComponent, detail: file.path, added: file.additions, removed: file.deletions, ids: Array(start..<hunks.count)))
		}
		guard !hunks.isEmpty else {
			model.status = one.label + " has no textual diff to review"
			return
		}
		stash()
		model.screen = ""
		model.step = -1
		model.hunk = -1
		model.comparing = one.label
		model.pull = one
		displayed = false
		model.file = ""
		model.media = ""
		model.tracked = false
		model.diff = false
		model.sides = model.view == "sides"
		win.title = one.label + " " + one.title
		loading += 1
		fill(hunks, paths, sections, model.view)
		sheet.notes = placed
		let first = sections.first { $0.detail == path }?.ids.first ?? 0
		sheet.focus(first)
		model.sheeted = true
		model.region = "region \(first + 1) of \(hunks.count)"
	}

	func openPull(_ one: Pull) {
		if model.screen != "pulls" {
			openScreen("pulls")
		}
		let remote = model.remote
		remote.opened = one.id
		remote.body = ""
		remote.info = PullInfo()
		DispatchQueue.global().async {
			let read = library().flatMap { Pulls.read($0, one.id) }
			DispatchQueue.main.async {
				guard remote.opened == one.id else { return }
				self.applyPull(one, read)
				if remote.filed[one.id] == nil {
					self.loadDiff(one)
				}
				self.model.status = "updating " + one.label + " from GitHub"
				DispatchQueue.global().async {
					let fresh = library().map { Pulls.refetch($0, one.id) } ?? false
					let again = fresh ? library().flatMap { Pulls.read($0, one.id) } : nil
					DispatchQueue.main.async {
						self.model.status = fresh ? one.label + " is up to date" : "gh could not read " + one.label + ", showing the cached copy"
						guard fresh, remote.opened == one.id else { return }
						self.applyPull(one, again)
						if one.unseen > 0 {
							self.slybar(["pulls", "seen", String(one.id)]) { _, _ in self.loadRemote() }
						} else {
							self.loadRemote()
						}
					}
				}
			}
		}
	}

	func openRepo(_ repo: String) {
		let want = repo.lowercased()
		let roots = model.roots
		model.status = "looking for a checkout of " + repo
		func matches(_ dir: String) -> Bool {
			guard let text = try? String(contentsOfFile: dir + "/.git/config", encoding: .utf8) else { return false }
			return text.lowercased().split(separator: "\n").contains { line in
				let entry = line.trimmingCharacters(in: .whitespaces)
				guard entry.hasPrefix("url = ") else { return false }
				let url = entry.dropFirst(6).replacingOccurrences(of: ".git", with: "", options: [.anchored, .backwards])
				return url.hasSuffix("github.com/" + want) || url.hasSuffix("github.com:" + want)
			}
		}
		DispatchQueue.global().async {
			var found = roots.first(where: matches)
			var level = [NSHomeDirectory() + "/Projects"]
			for _ in 0..<3 where found == nil {
				var next: [String] = []
				for dir in level where found == nil {
					for name in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where !name.hasPrefix(".") && name != "node_modules" {
						let path = dir + "/" + name
						var folder: ObjCBool = false
						guard FileManager.default.fileExists(atPath: path, isDirectory: &folder), folder.boolValue else { continue }
						if matches(path) {
							found = path
							break
						}
						next.append(path)
					}
				}
				level = next
			}
			DispatchQueue.main.async {
				guard let found else {
					self.model.status = "no local checkout of " + repo + " in the sidebar or under ~/Projects"
					return
				}
				self.model.screen = ""
				self.model.adopt(found)
				self.model.status = repo + " opened from " + found
			}
		}
	}

	func comparePull(_ file: PullFile, _ one: Pull) {
		model.status = "reading " + file.path + " from GitHub"
		slybar(["pulls", "file", String(file.id)]) { code, out in
			guard code == 0, let sides = (try? JSONSerialization.jsonObject(with: Data(out.utf8))) as? [String: Any] else {
				self.model.status = "slyed pulls could not read " + file.path
				return
			}
			let notes = (self.model.remote.noted[one.id] ?? []).filter { $0.kind == "review_comment" && $0.path == file.path && $0.line > 0 }.map { (side: $0.side == "LEFT" ? "base" : "proposed", line: $0.line, text: $0.author + ": " + $0.body) }
			self.stash()
			self.model.screen = ""
			self.model.step = -1
			self.model.hunk = -1
			self.model.comparing = one.label + " " + file.path
			self.model.pull = one
			self.model.region = ""
			self.model.view = "sides"
			self.displayed = false
			self.model.file = ""
			self.model.media = ""
			self.model.tracked = false
			self.model.diff = false
			self.model.sides = true
			self.win.title = one.label + " " + (file.path as NSString).lastPathComponent
			self.lay(sides["left"] as? String ?? "", sides["right"] as? String ?? "", file.path, "sides", notes: notes)
			self.fogged = true
		}
	}

	func visitPull(_ url: String) {
		DispatchQueue.global().async {
			let ran = call(NSHomeDirectory() + "/go/bin/slyb", ["tab", "create", url])
			DispatchQueue.main.async {
				if ran.code != 0, let target = URL(string: url) {
					NSWorkspace.shared.open(target)
				}
				self.model.status = ran.code == 0 ? "opened in Slyb" : "Slyb did not take it, opened in the default browser"
			}
		}
	}

	func arrived() {
		DispatchQueue.global().async {
			let news: [[String: Any]] = library().map { Pulls.arrived($0) } ?? []
			DispatchQueue.main.async {
				guard !news.isEmpty else {
					self.loadRemote()
					return
				}
				let opened = news.filter { $0["kind"] as? String == "pull" }.count
				var lines: [String] = []
				for one in news.prefix(4) {
					let verb: String = Remote.verbs[one["kind"] as? String ?? ""] ?? "wrote on"
					let place: String = (one["repo"] as? String ?? "") + "#\(one["number"] as? Int ?? 0)"
					lines.append((one["author"] as? String ?? "") + " " + verb + " " + place + ": " + (one["title"] as? String ?? ""))
				}
				let more: String = news.count > 4 ? "\nand \(news.count - 4) more" : ""
				self.alert("Pull requests: \(opened) new, \(news.count - opened) comments", lines.joined(separator: "\n") + more)
				self.changed("pulls", "", news.count)
				if self.model.screen != "pulls" {
					self.loadRemote()
				}
			}
		}
	}

	@objc func insightPanel(_ sender: Any?) {
		openScreen("insight")
	}

	func loadInsight() {
		let insight = model.insight
		guard !insight.reading else { return }
		insight.reading = true
		let here = top.isEmpty ? model.root : top
		let ask = Insight.Ask(agents: model.tick.agents, project: insight.project, wanted: model.set["vectors.model"] as? String ?? "", known: insight.tallies, found: insight.located, boxed: insight.boxes, held: insight.held, signs: insight.signs, shown: insight.shown,
			runs: (cache as NSString).deletingLastPathComponent + "/runs", home: ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude", range: insight.range)
		DispatchQueue.global().async {
			Insight.read(ask) { read, last in
				DispatchQueue.main.async {
					if insight.project == ask.project, insight.range == ask.range {
						insight.apply(read)
					}
					if read.parts.contains("live"), !insight.chosen {
						insight.chosen = true
						if ask.project.isEmpty, let own = read.projects.first(where: { here == $0 || here.hasPrefix($0 + "/") }) {
							insight.project = own
						}
					}
					guard last else { return }
					insight.reading = false
					if insight.project != ask.project || insight.range != ask.range || insight.shown != ask.shown, self.model.screen == "insight" {
						self.loadInsight()
					}
				}
			}
		}
	}

	func loadRevisions(_ box: Insight.Box) {
		let insight = model.insight
		slybar(["box", "revisions"] + Insight.args(box.kind, box.number) + ["--json"], in: insight.project) { code, out in
			guard insight.opened == box.id else { return }
			insight.revisions = code == 0 ? Insight.listing(out) : []
		}
	}

	func openBox(_ box: Insight.Box) {
		let insight = model.insight
		insight.opened = box.id
		insight.draft = box.text
		insight.revisions = []
		insight.picked = []
		insight.diffed = ""
		loadRevisions(box)
	}

	func saveBox() {
		let insight = model.insight
		guard let box = insight.boxes.first(where: { $0.id == insight.opened }) else { return }
		let root = insight.project
		let text = Data(insight.draft.utf8)
		DispatchQueue.global().async {
			let ran = call(NSHomeDirectory() + "/.local/bin/slyed", ["box", "put"] + Insight.args(box.kind, box.number), dir: root, input: text)
			DispatchQueue.main.async {
				self.model.status = ran.code == 0 ? String(decoding: ran.out, as: UTF8.self).split(separator: "\n").first.map(String.init) ?? "slyed box put printed nothing" : "slyed box put did not take " + box.name
				self.loadInsight()
				self.loadRevisions(box)
			}
		}
	}

	func diffBox() {
		let insight = model.insight
		guard insight.picked.count == 2, let box = insight.boxes.first(where: { $0.id == insight.opened }) else {
			insight.diffed = ""
			return
		}
		slybar(["box", "diff"] + Insight.args(box.kind, box.number) + insight.picked.sorted().map(String.init), in: insight.project) { code, out in
			insight.diffed = code == 0 ? out : "slyed box diff did not answer"
		}
	}

	func planBox() {
		let insight = model.insight
		let title = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !insight.project.isEmpty else {
			model.status = "pick a project first, a plan belongs to one"
			return
		}
		guard !title.isEmpty else {
			model.status = "write the title of the plan in the field first"
			return
		}
		model.pulse.draft = ""
		slybar(["box", "new", "plan", title], in: insight.project) { code, _ in
			self.model.status = code == 0 ? "plan made: " + title : "slyed box new plan did not make the plan"
			self.loadInsight()
		}
	}

	func reviewPass() {
		guard let pass = model.insight.pass else { return }
		slybar(pass.review > 0 ? ["review", String(pass.review)] : ["improve", "--plan"], in: pass.root) { code, out in
			self.model.status = code == 0 ? (pass.review > 0 ? "review \(pass.review) opened" : out.split(separator: "\n").last.map(String.init) ?? "slyed improve printed nothing") : pass.review > 0 ? "slyed review did not open review \(pass.review)" : "slyed improve --plan did not run"
			self.loadInsight()
		}
	}

	func settleProposal(_ appraisal: Insight.Appraisal, _ proposal: Insight.Proposal, _ accept: Bool) {
		slybar(["review", "process", accept ? "--accept" : "--reject", proposal.id], in: appraisal.root) { code, out in
			self.model.status = code == 0 ? out.split(separator: "\n").last.map(String.init) ?? "slyed review process printed nothing" : "slyed review process did not " + (accept ? "accept " : "reject ") + proposal.id
			self.loadInsight()
		}
	}

	func takeFinding(_ finding: Insight.Finding) {
		guard let pass = model.insight.pass else { return }
		if plan("Take in the " + finding.proposal + " that slyed improve proposed for the " + finding.kind + " finding \"" + finding.title + "\": " + finding.name + " at " + finding.path + ". Proposed text:\n" + finding.code, in: pass.root) {
			model.insight.taken.insert(finding.id)
		}
	}

	func inspireFinding(_ finding: Insight.Finding) {
		let insight = model.insight
		if insight.asked.remove(finding.id) != nil { return }
		insight.asked.insert(finding.id)
		guard insight.inspired[finding.id] == nil else { return }
		slybar(["scout", "search", "--json", "--top", "5", Insight.words(finding)]) { _, out in
			let hits = out.split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
			insight.inspired[finding.id] = self.finds(hits)
		}
	}

	@objc func designPanel(_ sender: Any?) {
		openScreen("design")
	}

	func openScreen(_ name: String) {
		Tips.shared.hide()
		guard model.screen != name else {
			model.screen = ""
			return
		}
		if !Model.dialogs.contains(name) {
			if model.boardOpen || model.kitOpen || model.memoryOpen {
				model.beneath = model.boardOpen ? "board" : model.kitOpen ? "kit" : "memory"
			}
			model.boardOpen = false
			model.kitOpen = false
			model.memoryOpen = false
		} else {
			model.questionsOpen = false
		}
		model.inspected = ""
		model.graphed = ""
		model.screen = name
		model.unseen[name] = nil
		loadScreen(name)
		surface()
	}

	func loadScreen(_ name: String) {
		switch name {
		case "changelog": loadChangelog()
		case "project":
			loadStanding()
			loadLoops()
			loadWorktrees()
		case "git":
			loadWorktrees()
			reloadGit()
		case "scout": loadScout()
		case "pulls": loadRemote()
		case "insight": loadInsight()
		case "design": loadDesign()
		case "questions":
			loadQuestions()
			loadMemory()
		default: break
		}
	}

	func changed(_ view: String, _ root: String, _ count: Int = 1) {
		let here = top.isEmpty ? model.root : top
		guard root.isEmpty || here.isEmpty || root == here || here.hasPrefix(root + "/") else { return }
		if model.screen == view {
			loadScreen(view)
		} else {
			model.unseen[view, default: 0] += count
		}
	}

	func syncCanvas(_ screen: String, _ mode: String, _ file: String, _ canvas: String) {
		let lectern = model.lectern
		let wanted = screen.isEmpty && mode == "canvas" && !canvas.isEmpty ? file : ""
		guard wanted != lectern.path || (wanted.isEmpty && lectern.web != nil) else { return }
		if wanted.isEmpty {
			lectern.web?.configuration.userContentController.removeScriptMessageHandler(forName: "slides")
			lectern.web = nil
			lectern.ready = false
			lectern.path = ""
			return
		}
		lectern.path = wanted
		if lectern.web == nil {
			let stage = WKWebViewConfiguration()
			stage.setURLSchemeHandler(Files(), forURLScheme: "slyed")
			stage.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "slides")
			let made = WKWebView(frame: .zero, configuration: stage)
			made.setValue(false, forKey: "drawsBackground")
			let assets = "slyed://file" + (pages.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pages)
			made.loadHTMLString("<!doctype html><html><head><meta charset=\"utf-8\"><link rel=\"stylesheet\" href=\"" + assets + "/slides.css\"></head><body><div id=\"app\"></div><script type=\"module\" src=\"" + assets + "/slides.js\"></script></body></html>", baseURL: URL(string: "slyed://file/"))
			lectern.web = made
			return
		}
		loadSlides()
	}

	func loadSlides() {
		let lectern = model.lectern
		guard lectern.ready, !lectern.path.isEmpty else { return }
		let dir = (lectern.path as NSString).deletingLastPathComponent
		let path = lectern.path
		lectern.busy = "reading"
		DispatchQueue.global().async {
			let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
			let spec = library().flatMap { Design.read(dir, $0) }
			let colors = ((spec?["colors"] as? [String: String]) ?? [:]).sorted { $0.key < $1.key }.map(\.value)
			DispatchQueue.main.async {
				guard lectern.path == path else { return }
				lectern.busy = ""
				if !colors.isEmpty { lectern.colors = Array(NSOrderedSet(array: colors + ["#111111", "#ffffff"]).array as? [String] ?? colors) }
				self.drawSlides(text)
			}
		}
	}

	func drawSlides(_ text: String) {
		let lectern = model.lectern
		guard lectern.ready, let web = lectern.web else { return }
		let assets = "slyed://file" + (pages.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pages)
		web.callAsyncJavaScript("slides.art(path, text, assets)", arguments: ["path": lectern.path, "text": text, "assets": assets], in: nil, in: .page) { _ in }
	}

	func saveDrawing(_ svg: String) {
		let path = model.lectern.path
		guard path.hasSuffix(".svg"), svg.contains("<svg") else { return }
		do {
			try svg.write(toFile: path, atomically: true, encoding: .utf8)
		} catch {
			model.status = "not saved: " + error.localizedDescription
		}
	}

	func slidesMessage(_ body: [String: Any]) {
		let lectern = model.lectern
		switch body["type"] as? String ?? "" {
		case "ready":
			lectern.ready = true
			loadSlides()
		case "editing":
			lectern.editing = body["on"] as? Bool ?? false
		case "draw":
			saveDrawing(body["svg"] as? String ?? "")
		case "status":
			model.status = body["text"] as? String ?? ""
		default: break
		}
	}

	func design(_ args: [String], _ done: @escaping (Bool) -> Void = { _ in }) {
		slybar(["design"] + args, in: top.isEmpty ? model.root : top) { code, out in
			if code != 0 {
				self.model.status = "slyed design " + (args.first ?? "") + " refused"
			} else if let said = out.split(separator: "\n").last {
				self.model.status = String(said)
			}
			done(code == 0)
		}
	}

	func loadDesign() {
		let studio = model.studio
		let dir = top.isEmpty ? model.root : top
		studio.busy = "reading the boards"
		let cli = NSHomeDirectory() + "/.local/bin/slyed"
		DispatchQueue.global().async {
			let found = (try? JSONSerialization.jsonObject(with: call(cli, ["design", "--json"], dir: dir).out)) as? [String: Any]
			let boards = (found?["boards"] as? [[String: Any]] ?? []).map { Mood(id: $0["id"] as? Int ?? 0, name: $0["name"] as? String ?? "", kind: $0["kind"] as? String ?? "", round: $0["round"] as? Int ?? 1, images: $0["images"] as? Int ?? 0) }
			let shots = (found?["images"] as? [[String: Any]] ?? []).map { one -> Shot in
				let id = one["id"] as? Int ?? 0
				let pins = (one["pins"] as? [[String: Any]] ?? []).map { pin in
					Pin(id: pin["id"] as? Int ?? 0, image: id, n: pin["n"] as? Int ?? 0, frame: CGRect(x: (pin["x"] as? NSNumber)?.doubleValue ?? 0, y: (pin["y"] as? NSNumber)?.doubleValue ?? 0, width: (pin["w"] as? NSNumber)?.doubleValue ?? 0, height: (pin["h"] as? NSNumber)?.doubleValue ?? 0),
						text: pin["text"] as? String ?? "", status: pin["status"] as? String ?? "unverified", round: pin["round"] as? Int ?? 1)
				}
				return Shot(id: id, board: one["board"] as? Int ?? 0, name: one["name"] as? String ?? "", source: one["source"] as? String ?? "", width: one["width"] as? Int ?? 1, height: one["height"] as? Int ?? 1,
					palette: one["palette"] as? [String] ?? [], note: one["note"] as? String ?? "", round: one["round"] as? Int ?? 1, pins: pins)
			}
			let concepts = (found?["concepts"] as? [[String: Any]] ?? []).map { one -> Concept in
				var takes: [Int: [String]] = [:]
				for image in one["images"] as? [[String: Any]] ?? [] {
					takes[image["image"] as? Int ?? 0] = image["takes"] as? [String] ?? []
				}
				return Concept(id: one["id"] as? Int ?? 0, name: one["name"] as? String ?? "", chosen: one["chosen"] as? Bool ?? false, palette: one["palette"] as? [String] ?? [], look: Look(one["spec"] as? [String: Any] ?? [:]), takes: takes)
			}
			let drawn = Studio.read(dir, shots, boards)
			DispatchQueue.main.async {
				studio.busy = ""
				guard let found else {
					self.model.status = "slyed design could not read the boards of " + self.model.short(dir)
					return
				}
				studio.store = found["store"] as? String ?? ""
				studio.boards = boards
				studio.shots = shots
				studio.concepts = concepts
				if studio.root != drawn.root {
					studio.placed = [:]
					studio.root = drawn.root
				}
				studio.sketches = drawn.sketches
				studio.strands = drawn.strands
				studio.laid = drawn.laid
				studio.captured = drawn.captured
				studio.hint = drawn.hint
				if !boards.contains(where: { $0.id == studio.board }) {
					studio.board = boards.first?.id ?? 0
				}
				if studio.concept == -1 {
					studio.concept = concepts.last?.id ?? 0
				} else if !concepts.contains(where: { $0.id == studio.concept }) {
					studio.concept = concepts.first { $0.chosen }?.id ?? concepts.last?.id ?? 0
				}
				if let chosen = concepts.first(where: { $0.chosen }), studio.look != chosen.look {
					studio.look = chosen.look
				}
				if studio.at >= studio.count {
					studio.at = studio.count - 1
				}
				if studio.at < 0, studio.count > 0 {
					studio.at = 0
				}
			}
		}
	}

	func addDesign(_ sources: [String]) {
		guard !sources.isEmpty else { return }
		model.studio.busy = "adding \(sources.count) images"
		design(["add"] + sources + ["--board", model.studio.mood?.name ?? "inspiration"]) { _ in
			for path in sources where path.hasPrefix(cache + "/design/") {
				try? FileManager.default.removeItem(atPath: path)
			}
			self.loadDesign()
		}
	}

	func pasted(_ data: Data?) -> String? {
		guard let data, let rep = NSBitmapImageRep(data: data), let png = rep.representation(using: .png, properties: [:]) else { return nil }
		try? FileManager.default.createDirectory(atPath: cache + "/design", withIntermediateDirectories: true)
		let path = cache + "/design/" + UUID().uuidString + ".png"
		return FileManager.default.createFile(atPath: path, contents: png) ? path : nil
	}

	func dropDesign(_ providers: [NSItemProvider]) {
		let group = DispatchGroup()
		let lock = NSLock()
		var sources: [String] = []
		func keep(_ source: String?) {
			guard let source else { return }
			lock.lock()
			sources.append(source)
			lock.unlock()
		}
		for provider in providers {
			group.enter()
			if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
				_ = provider.loadObject(ofClass: URL.self) { url, _ in
					keep(url?.path)
					group.leave()
				}
			} else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
				provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
					keep(self.pasted(data))
					group.leave()
				}
			} else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
				_ = provider.loadObject(ofClass: URL.self) { url, _ in
					keep(url?.absoluteString)
					group.leave()
				}
			} else {
				group.leave()
			}
		}
		group.notify(queue: .main) { self.addDesign(sources) }
	}

	func pasteDesign() {
		let board = NSPasteboard.general
		let urls = (board.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? []).map { $0.isFileURL ? $0.path : $0.absoluteString }
		if !urls.isEmpty {
			addDesign(urls)
		} else if let path = pasted(board.data(forType: .png) ?? board.data(forType: .tiff)) {
			addDesign([path])
		} else if let text = board.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), text.hasPrefix("http") {
			addDesign([text])
		} else {
			model.status = "nothing to paste: no image, file or url on the clipboard"
		}
	}

	func filesDesign() {
		let panel = NSOpenPanel()
		panel.allowsMultipleSelection = true
		panel.canChooseDirectories = false
		panel.allowedContentTypes = [.image]
		panel.message = "Images for the board " + (model.studio.mood?.name ?? "inspiration")
		guard panel.runModal() == .OK else { return }
		addDesign(panel.urls.map(\.path))
	}

	func urlDesign() {
		let text = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard text.hasPrefix("http://") || text.hasPrefix("https://") else {
			model.status = "write the url of the image in the field first"
			return
		}
		model.pulse.draft = ""
		addDesign([text])
	}

	func captureDesign(_ sketch: Sketch) {
		let given = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard given.hasPrefix("http://") || given.hasPrefix("https://") || given.hasPrefix("file://") || given.hasSuffix(".html") else {
			model.status = "write the url or the .html file of " + sketch.label + " in the field first"
			return
		}
		model.pulse.draft = ""
		let studio = model.studio
		studio.busy = "capturing " + sketch.label
		design(["shot", given, "--note", sketch.label, "--screen", sketch.path + "#" + sketch.label]) { _ in self.loadDesign() }
	}

	func askDesign() {
		let asked = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !asked.isEmpty else {
			model.status = "write the message first"
			return
		}
		let studio = model.studio
		let shot = studio.part == "grid" && studio.at >= 0 && studio.at < studio.shown.count ? studio.shown[studio.at] : nil
		var message = "Message from Slyed on the design board \"" + (studio.mood?.name ?? "") + "\" of " + model.root + ", " + studio.part + ". " + asked
		if let shot {
			message += "\nImage in focus: \(shot.id) " + shot.name + ", read with slyed design show."
		}
		if let current = studio.current {
			message += "\nConcept in focus: " + current.name
		}
		slyedapp.copy(message)
		guard let agent = model.tick.agents.first(where: { !$0.dir.isEmpty && (model.root + "/").hasPrefix($0.dir + "/") }), !agent.socket.isEmpty else {
			model.status = "no Claude Code session on this project, the message is copied"
			return
		}
		model.pulse.draft = ""
		model.status = post(agent.socket, message) ? "sent to " + agent.name : "not sent to " + agent.name + ", the message is copied"
		converse(agent, agent.name, agent.logs.first ?? "", "")
	}

	func askProject() {
		let asked = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !asked.isEmpty else {
			model.status = "write the message first"
			return
		}
		let message = "Message from Slyed on the project graph of " + model.base + ". " + asked
		slyedapp.copy(message)
		guard let agent = model.tick.agents.first(where: { !$0.dir.isEmpty && (model.base + "/").hasPrefix($0.dir + "/") }), !agent.socket.isEmpty else {
			model.status = "no Claude Code session on this project, the message is copied"
			return
		}
		model.pulse.draft = ""
		model.status = post(agent.socket, message) ? "sent to " + agent.name : "not sent to " + agent.name + ", the message is copied"
		converse(agent, agent.name, agent.logs.first ?? "", "")
	}

	func makeConcept() {
		let name = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !name.isEmpty else {
			model.status = "write the name of the concept in the field first"
			return
		}
		model.pulse.draft = ""
		let studio = model.studio
		design(["concept", name] + (studio.picked.isEmpty ? [] : ["--add", studio.picked.map(String.init).joined(separator: ",")])) { done in
			guard done else { return }
			studio.concept = -1
			self.loadDesign()
		}
	}

	func takeDesign(_ concept: Int, _ image: Int, _ takes: [String]) {
		guard let name = model.studio.concepts.first(where: { $0.id == concept })?.name else { return }
		design(["concept", name, "--take", "\(image)=" + takes.joined(separator: ",")]) { _ in self.loadDesign() }
	}

	func findingDesign(_ id: Int, _ status: String) {
		let studio = model.studio
		let comment = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		model.pulse.draft = ""
		var args = ["finding", String(id), "--status", status]
		if !comment.isEmpty, let pin = studio.pins.first(where: { $0.id == id }) {
			args += ["--text", pin.text + "\nround \(studio.mood?.round ?? pin.round): " + comment]
		}
		design(args) { _ in self.loadDesign() }
	}

	func pinDesign() {
		let studio = model.studio
		let text = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard studio.opened > 0, let region = studio.region, region.width > 0.005, region.height > 0.005 else {
			model.status = "drag a rectangle over the spot on the image first"
			return
		}
		guard !text.isEmpty else {
			model.status = "write the finding in the field first"
			return
		}
		model.pulse.draft = ""
		studio.region = nil
		design(["pin", String(studio.opened), "--x", String(format: "%.4f", region.minX), "--y", String(format: "%.4f", region.minY), "--w", String(format: "%.4f", region.width), "--h", String(format: "%.4f", region.height), "--text", text]) { _ in self.loadDesign() }
	}

	func roundDesign() {
		guard let mood = model.studio.mood else { return }
		let alert = NSAlert()
		alert.messageText = "Start round \(mood.round + 1) of " + mood.name + "?"
		alert.informativeText = "Every finding not resolved becomes unverified and keeps its number; new findings take new numbers."
		alert.addButton(withTitle: "Start")
		alert.addButton(withTitle: "Cancel")
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		design(["round", "--board", mood.name]) { _ in self.loadDesign() }
	}

	func keepDesign() {
		let studio = model.studio
		guard let chosen = studio.concepts.first(where: { $0.chosen }) else {
			model.status = "choose a concept first"
			return
		}
		guard let data = try? JSONSerialization.data(withJSONObject: studio.look.spec(chosen.name)) else { return }
		design(["spec", chosen.name, "--set", String(decoding: data, as: UTF8.self)]) { _ in self.loadDesign() }
	}

	func removeDesign() {
		let studio = model.studio
		guard !studio.picked.isEmpty else { return }
		let alert = NSAlert()
		alert.messageText = "Take \(studio.picked.count) images off " + (studio.mood?.name ?? "the board") + "?"
		alert.informativeText = "They leave the board, every concept that holds them and their findings."
		alert.addButton(withTitle: "Take off")
		alert.addButton(withTitle: "Cancel")
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		let ids = studio.picked.map(String.init)
		studio.picked = []
		studio.opened = 0
		design(["drop"] + ids) { _ in self.loadDesign() }
	}

	func stepDesign(_ down: Bool) {
		let studio = model.studio
		guard studio.count > 0 else { return }
		studio.at = max(0, min(studio.count - 1, studio.at + (down ? 1 : -1)))
		if studio.part == "grid", studio.at < studio.shown.count {
			studio.picked = [studio.shown[studio.at].id]
			if studio.opened > 0 {
				studio.opened = studio.shown[studio.at].id
				studio.region = nil
			}
		}
		if studio.part == "concepts", studio.at < studio.concepts.count {
			studio.concept = studio.concepts[studio.at].id
		}
	}

	func judgeDesign(_ status: String) {
		let studio = model.studio
		let accepted = status == "accepted"
		switch studio.part {
		case "findings":
			guard studio.at >= 0, studio.at < studio.pins.count else { return }
			findingDesign(studio.pins[studio.at].id, accepted ? "resolved" : "present")
			stepDesign(true)
		case "concepts":
			guard studio.at >= 0, studio.at < studio.concepts.count else { return }
			let concept = studio.concepts[studio.at]
			if accepted {
				design(["concept", concept.name, "--choose"]) { _ in self.loadDesign() }
			} else {
				studio.compare.remove(concept.id)
				stepDesign(true)
			}
		default:
			guard studio.at >= 0, studio.at < studio.shown.count else { return }
			let shot = studio.shown[studio.at]
			let note = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
			model.pulse.draft = ""
			let name = studio.current?.name ?? "Concept \(studio.concepts.count + 1)"
			let ids = (studio.picked.count > 1 ? studio.picked : [shot.id]).map(String.init).joined(separator: ",")
			design(["concept", name, accepted ? "--add" : "--remove", ids]) { done in
				guard done else { return }
				if note.isEmpty {
					self.loadDesign()
				} else {
					self.design(["note", String(shot.id), note]) { _ in self.loadDesign() }
				}
			}
			stepDesign(true)
		}
	}

	static func challenges(_ roots: [String]) -> [String: Recall.Challenged] {
		var found: [String: Recall.Challenged] = [:]
		for root in Set(roots) {
			let out = String(decoding: call(NSHomeDirectory() + "/.local/bin/slyed", ["memory", "challenged", "--json"], dir: root).out, as: UTF8.self)
			for line in out.split(separator: "\n") {
				guard let one = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { continue }
				var by: [String] = []
				for change in one["by"] as? [[String: Any]] ?? [] {
					let id: String = String((change["id"] as? String ?? "").prefix(9))
					by.append("\(change["kind"] as? String ?? "") \(id) \(change["path"] as? String ?? "") · \(change["at"] as? String ?? "")")
				}
				let draft: String = String((one["draft"] as? String ?? "").dropFirst())
				found[root + "#" + draft] = Recall.Challenged(ref: one["ref"] as? String ?? "", q: one["q"] as? String ?? "", a: one["a"] as? String ?? "", by: by)
			}
		}
		return found
	}

	func loadMemory() {
		let recall = model.recall
		recall.busy = "reading every store"
		DispatchQueue.global().async {
			func lines(_ out: [String]) -> [[String: Any]] {
				out.compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
			}
			let fm = FileManager.default
			var stores = lines(library().map { Memory.stores($0) } ?? []).map { MemoStore(id: $0["store"] as? String ?? "", repo: $0["repo"] as? String ?? "", label: $0["label"] as? String ?? "", rows: $0["rows"] as? Int ?? 0, auto: $0["auto"] as? Bool ?? false, waiting: $0["waiting"] as? Int ?? 0) }.filter { $0.rows > 0 || $0.waiting > 0 }
			let lessons = lines(library().map { Memory.candidates($0) } ?? []).map { one in
				Lesson(id: (one["store"] as? String ?? "") + "#\(one["id"] as? Int ?? 0)", n: one["id"] as? Int ?? 0, store: one["store"] as? String ?? "", q: one["q"] as? String ?? "", a: one["a"] as? String ?? "", c: one["c"] as? String ?? "",
					k: one["k"] as? [String] ?? [], session: one["session"] as? String ?? "", transcript: one["transcript"] as? String ?? "", turn: one["turn"] as? String ?? "",
					near: (one["near"] as? String ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }.map { ($0["ref"] as? String ?? "") + "  " + ($0["q"] as? String ?? "") },
					status: one["status"] as? String ?? "", ref: one["ref"] as? String ?? "", reason: one["reason"] as? String ?? "", at: one["at"] as? String ?? "")
			}
			let challenged = Host.challenges(lessons.filter { $0.session == "challenge" && $0.status == "waiting" }.map(\.store))
			let ids = Set(stores.map(\.id))
			var boards: [String: [[String: String]]] = [:]
			for at in stores.indices {
				let link = String(decoding: fm.contents(atPath: stores[at].repo + "/.git") ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
				guard link.hasPrefix("gitdir: "), let cut = link.range(of: "/.git/worktrees/") else { continue }
				let main = String(link[link.index(link.startIndex, offsetBy: 8)..<cut.lowerBound])
				guard ids.contains(main) else { continue }
				let head = String(decoding: fm.contents(atPath: String(link.dropFirst(8)) + "/HEAD") ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
				let branch = head.hasPrefix("ref: refs/heads/") ? String(head.dropFirst(16)) : (stores[at].repo as NSString).lastPathComponent
				let number = String((branch as NSString).lastPathComponent.prefix { $0.isNumber })
				if boards[main] == nil {
					boards[main] = taskRows(main)
				}
				let title = boards[main]?.first { $0["id"] == number }?["title"] ?? ""
				stores[at].parent = main
				stores[at].task = title.isEmpty ? branch : "#" + number + " " + title
			}
			var memos: [Memo] = []
			var ties: [String: [String]] = [:]
			each("SELECT source_id, target_kind, target, path FROM links WHERE source_kind = 'record' ORDER BY id") { row in
				ties[row[0], default: []].append(row[1] + "\t" + row[2] + "\t" + row[3])
			}
			each("SELECT coalesce(p.root, 'global'), r.id, r.n, r.t, r.p, r.c, r.k, r.q, r.a, r.s FROM memory_records r LEFT JOIN projects p ON p.id = r.project_id WHERE r.replaced_by IS NULL ORDER BY r.id") { row in
				guard let at = stores.firstIndex(where: { $0.id == row[0] }) else { return }
				let p = row[4].isEmpty ? stores[at].label : row[4]
				stores[at].projects[p, default: 0] += 1
				memos.append(Memo(id: row[0] + "#" + row[2], store: row[0], n: row[2], t: row[3], p: p, c: row[5], k: row[6].split(separator: ",").map(String.init), q: row[7], a: row[8], s: row[9], ties: ties[row[1]] ?? []))
			}
			let sessions = lines(library().map { Memory.sessions($0) } ?? []).map { one in
				MemoSession(id: (one["store"] as? String ?? "") + "#" + (one["session"] as? String ?? ""), store: one["store"] as? String ?? "", session: one["session"] as? String ?? "", title: one["title"] as? String ?? "",
					rows: one["rows"] as? Int ?? 0, t: one["t"] as? String ?? "", transcript: one["transcript"] as? String ?? "")
			}
			DispatchQueue.main.async {
				recall.stores = stores
				recall.memos = memos
				recall.sessions = sessions
				recall.lessons = lessons
				recall.challenged = challenged
				recall.busy = ""
				if let one = recall.drafted {
					recall.choose(one)
				}
				self.recount()
				if let memo = recall.memo {
					recall.pick(memo)
				}
				recall.seek()
			}
		}
	}

	func seekMemory() {
		let recall = model.recall
		let text = recall.query.trimmingCharacters(in: .whitespaces)
		searched += 1
		let mine = searched
		guard !text.isEmpty else {
			recall.scores = [:]
			if recall.order == "relevance" {
				recall.order = "newest"
			}
			return
		}
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
			guard mine == self.searched else { return }
			self.slybar(["memory", "search", "--json", "--depth", "1", "--top", "500"] + (recall.store.isEmpty ? ["--all"] : ["--store", recall.store]) + [text]) { _, out in
				guard mine == self.searched else { return }
				var scores: [String: Double] = [:]
				for line in out.split(separator: "\n") {
					guard let hit = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let store = hit["store"] as? String, let n = hit["n"] as? String else { continue }
					scores[store + "#" + n] = (hit["s"] as? NSNumber)?.doubleValue ?? 0
				}
				recall.scores = scores
				if recall.order == "newest", !scores.isEmpty {
					recall.order = "relevance"
				}
			}
		}
	}

	func saveMemory() {
		let recall = model.recall
		let q = recall.q.trimmingCharacters(in: .whitespacesAndNewlines)
		let a = recall.a.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !q.isEmpty, !a.isEmpty else {
			model.status = "a record needs a question and an answer"
			return
		}
		if recall.adding {
			guard !recall.store.isEmpty else {
				model.status = "pick the repo on the left to store into"
				return
			}
			let store = recall.store
			slybar(["memory", "store", "--store", store, "--q", q, "--a", a, "--k", recall.k] + (recall.c.isEmpty ? [] : ["--c", recall.c])) { code, out in
				let said = out.split(separator: "\n").first.map(String.init) ?? ""
				self.model.status = code == 0 ? said : "slyed memory store refused the record"
				guard code == 0 else { return }
				if let ref = said.split(separator: " ").dropFirst().first, said.hasPrefix("Recorded: ") {
					recall.picked = store + "#" + ref.dropFirst()
				}
				recall.adding = false
				self.loadMemory()
			}
			return
		}
		guard let memo = recall.memo else { return }
		slybar(["memory", "update", memo.n, "--store", memo.store, "--q", q, "--a", a, "--c", recall.c, "--k", recall.k]) { code, out in
			let said = out.split(separator: "\n").first.map(String.init) ?? ""
			self.model.status = code == 0 ? said : "slyed memory update refused the change"
			guard code == 0 else { return }
			let words = said.split(separator: " ")
			if words.count > 3 {
				recall.picked = memo.store + "#" + words[3].dropFirst()
			}
			self.loadMemory()
		}
	}

	func dropMemory() {
		let recall = model.recall
		guard let memo = recall.memo else { return }
		slybar(["memory", "drop", memo.n, "--store", memo.store, "--why", "dropped in Slyed"]) { code, out in
			self.model.status = code == 0 ? (out.split(separator: "\n").first.map(String.init) ?? "") : "slyed memory drop refused"
			guard code == 0 else { return }
			recall.picked = ""
			self.loadMemory()
		}
	}

	func extractMemory() {
		let recall = model.recall
		let logs = NSHomeDirectory() + "/.claude/projects"
		let dirs = ((try? FileManager.default.contentsOfDirectory(atPath: logs)) ?? []).map { logs + "/" + $0 }
		let alert = NSAlert()
		alert.messageText = "Extract from every session log?"
		alert.informativeText = "The judge reads the exchanges of \(dirs.count) project folders it has not read before and writes what is worth keeping as drafts. It runs a model over each batch."
		alert.addButton(withTitle: "Extract")
		alert.addButton(withTitle: "Cancel")
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		recall.busy = "extracting from the session logs"
		slybar(["memory", "harvest"] + dirs) { code, out in
			recall.busy = ""
			self.model.status = code == 0 ? (out.split(separator: "\n").last.map(String.init) ?? "") : "slyed memory harvest did not finish"
			self.loadMemory()
		}
	}

	func alignMemory() {
		let recall = model.recall
		guard let store = recall.stores.first(where: { $0.id == recall.store }) else {
			model.status = "pick the repo on the left to align"
			return
		}
		let alert = NSAlert()
		alert.messageText = "Align " + recall.short(store.label) + "?"
		alert.informativeText = "The judge reads all \(store.rows) rows, rewrites each by its rules and drops what is uncertain, contradicted by a later row, restated or about another repo. What it drops is kept in the run folder it names."
		alert.addButton(withTitle: "Align")
		alert.addButton(withTitle: "Cancel")
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		recall.busy = "aligning " + recall.short(store.label)
		slybar(["memory", "review", store.id]) { code, out in
			recall.busy = ""
			self.model.status = code == 0 ? (out.split(separator: "\n").last.map(String.init) ?? "") : "slyed memory review did not finish"
			self.loadMemory()
		}
	}

	func decideLesson(_ given: String, _ ref: String) {
		let recall = model.recall
		guard let one = recall.drafted else { return }
		let again = given == "opinion"
		let verb = again ? "accept" : given
		var args = ["memory", verb, "d\(one.n)", "--store", one.store]
		if verb == "supersede" {
			args.insert(ref, at: 3)
		}
		if verb == "reject" {
			args += ["--why", recall.why.trimmingCharacters(in: .whitespacesAndNewlines)]
		} else {
			args += ["--q", recall.q.trimmingCharacters(in: .whitespacesAndNewlines), "--a", recall.a.trimmingCharacters(in: .whitespacesAndNewlines), "--c", recall.c, "--k", recall.k]
		}
		slybar(args) { code, out in
			self.model.status = code == 0 ? (out.split(separator: "\n").last.map(String.init) ?? "") : "slyed memory " + verb + " refused d\(one.n)"
			guard code == 0 else { return }
			guard again else {
				self.loadMemory()
				return
			}
			self.model.status = "d\(one.n) is accepted, the judge runs over every row of " + recall.short(one.store)
			self.slybar(["memory", "review", one.store]) { code, out in
				self.model.status = code == 0 ? (out.split(separator: "\n").last.map(String.init) ?? "") : "slyed memory review did not finish"
				self.loadMemory()
			}
		}
	}

	func decideDrafts() {
		guard ready, !deciding, Date().timeIntervalSince(decided) > 60 else { return }
		deciding = true
		DispatchQueue.global(qos: .utility).async {
			let untried = (library().map { Memory.candidates($0) } ?? []).contains { line in
				let one = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
				return one?["status"] as? String == "waiting" && one?["reason"] as? String == ""
			}
			guard untried else {
				DispatchQueue.main.async {
					self.deciding = false
					self.decided = Date()
				}
				return
			}
			self.slybar(["memory", "judge", "--drafts", "--all"]) { _, _ in
				self.deciding = false
				self.decided = Date()
				self.recount()
				if self.model.questionsOpen || self.model.memoryOpen {
					self.loadMemory()
				}
			}
		}
	}

	func autoMemory(_ on: Bool) {
		let recall = model.recall
		guard let store = recall.stores.first(where: { $0.id == recall.store }) else {
			model.status = "pick the repo on the left first"
			return
		}
		slybar(["memory", "auto", on ? "on" : "off", "--store", store.id]) { code, out in
			self.model.status = code == 0 ? out.trimmingCharacters(in: .whitespacesAndNewlines) : "slyed memory auto refused"
			self.loadMemory()
		}
	}

	func openTurn() {
		guard let one = model.recall.drafted, !one.transcript.isEmpty else { return }
		let wanted = "\"uuid\":\"" + one.turn + "\""
		DispatchQueue.global().async {
			let text = String(decoding: FileManager.default.contents(atPath: one.transcript) ?? Data(), as: UTF8.self)
			let line = one.turn.isEmpty ? nil : text.split(separator: "\n", omittingEmptySubsequences: false).firstIndex { $0.contains(wanted) }.map { $0 + 1 }
			DispatchQueue.main.async {
				self.model.memoryOpen = false
				self.model.screen = ""
				self.model.jump(one.transcript, line)
			}
		}
	}

	func recount() {
		let top = self.top
		guard !top.isEmpty else { return }
		DispatchQueue.global().async {
			var waiting = 0
			each("SELECT count(*) FROM memory_candidates WHERE project_id = (SELECT id FROM projects WHERE root = ?) AND status = 'waiting' AND reason != ''", [top]) { waiting = Int($0[0]) ?? 0 }
			let doubt = library().map { Insight.doubting($0, top) } ?? Insight.Doubt()
			DispatchQueue.main.async {
				if self.model.drafted != waiting {
					self.model.drafted = waiting
				}
				if self.model.doubted != doubt {
					self.model.doubted = doubt
				}
			}
		}
	}

	func recheck() {
		guard !model.plan.isEmpty, writing == 0 else { return }
		let plan = model.plan
		DispatchQueue.global(qos: .utility).async {
			let found = self.revision(plan)
			DispatchQueue.main.async {
				guard self.model.plan == plan, self.writing == 0, found > self.stamped else { return }
				self.load(plan: plan)
				self.model.status = "the review changed in the store and was read again"
			}
		}
	}

	func persist(_ also: (inout [String: Any]) -> Void = { _ in }) {
		guard !model.plan.isEmpty else { return }
		let entry = { (note: Note) -> [String: Any] in
			var item: [String: Any] = ["text": note.text]
			if note.side != "plan" {
				item["side"] = note.side
			}
			if note.side == "base" || note.side == "proposed" {
				item["line"] = note.line
				item["end"] = note.end
			}
			if note.question {
				item["question"] = true
			}
			if !note.answer.isEmpty {
				item["answer"] = note.answer
			}
			if note.change >= 0 {
				item["change"] = note.change + 1
			}
			if note.sent {
				item["sent"] = true
			}
			if !note.status.isEmpty {
				item["status"] = note.status
			}
			return item
		}
		var given: [String: Any] = ["changes": model.steps.map { step -> [String: Any] in
			["status": step.status, "comments": step.notes.map(entry) + model.hunks.filter { $0.change == step.id && $0.status != "pending" }.map { entry(Note(id: $0.id, side: $0.side, line: $0.line, end: $0.end, text: $0.text, sent: $0.sent, status: $0.status)) }]
		}, "comments": model.remarks.map(entry)]
		if !model.questions.isEmpty {
			given["questions"] = model.questions.map { ["label": $0.label, "task": $0.task, "status": $0.status] as [String: Any] }
		}
		also(&given)
		let plan = model.plan
		writing += 1
		writer.async {
			let ran = (try? JSONSerialization.data(withJSONObject: given)).map { call(Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? "", ["review", plan, "judge"], input: $0) }
			let written = self.revision(plan)
			DispatchQueue.main.async {
				self.writing -= 1
				if ran?.code != 0 {
					self.model.status = "the review was not saved"
				} else if self.model.plan == plan {
					self.stamped = written
				}
			}
		}
	}

	func stash() {
		if model.dirty.contains(model.file), pad.path == model.file {
			drafts[model.file] = pad.string
		}
	}

	func fill(_ hunks: [Hunk], _ paths: [String], _ sections: [Sheet.Section], _ view: String) {
		sheet.settle(false)
		sheet.editable = false
		sheet.hunks = hunks
		sheet.paths = paths
		sheet.sections = sections
		sheet.view = view
		sheet.digits = String(hunks.reduce(0) { max($0, $1.rows.last?["a"] as? Int ?? 0, $1.rows.last?["b"] as? Int ?? 0) }).count
		sheet.opened = []
		sheet.pairs = [:]
		sheet.cuts = [:]
		sheet.dents = [:]
		sheet.inked.removeAllObjects()
		sheet.current = -1
		sheet.shift = 0
		sheet.others = []
		sheet.notes = [:]
		sheet.chosen = nil
		sheet.fog = false
	}

	func lay(_ left: String, _ right: String, _ path: String, _ view: String, notes: [(side: String, line: Int, text: String)] = []) {
		loading += 1
		let mine = loading
		let name = (path as NSString).lastPathComponent
		spread = ""
		let step = Step(id: 0, title: name, why: "", path: path, proposed: right, base: left, status: "pending", notes: [])
		DispatchQueue.global(qos: .userInitiated).async {
			let found = self.trim(self.split([step]), path)
			DispatchQueue.main.async {
				guard mine == self.loading else { return }
				self.cuts = found
				self.fill(found, [path], [Sheet.Section(title: name, detail: self.model.short(path), added: found.reduce(0) { $0 + $1.added }, removed: found.reduce(0) { $0 + $1.removed }, ids: Array(found.indices))], view)
				var placed: [Int: [(row: Int, text: String)]] = [:]
				for hunk in found {
					for note in notes {
						let key = note.side == "base" ? "a" : "b"
						guard let row = hunk.rows.lastIndex(where: { ($0[key] as? Int ?? 0) == note.line && (note.side == "base" ? $0["t"] as? String != "+" : $0["t"] as? String != "-") }) else { continue }
						placed[hunk.id, default: []].append((row, note.text))
					}
				}
				self.sheet.notes = placed
				self.sheet.fog = self.fogged
				self.fogged = false
				self.sheet.focus(0)
				self.model.sheeted = true
				self.model.region = found.isEmpty ? "no differences" : "region 1 of \(found.count)"
			}
		}
	}

	func sign(_ hunk: Hunk) -> String {
		hunk.rows.filter { $0["t"] as? String != " " }.map { ($0["t"] as? String ?? "") + ($0["s"] as? String ?? "") }.joined(separator: "\n")
	}

	func trim(_ found: [Hunk], _ path: String) -> [Hunk] {
		found.filter { !kept.contains(path + sign($0)) }.enumerated().map { n, old in
			var hunk = Hunk(id: n, change: old.change, part: n + 1, side: old.side, line: old.line, end: old.end, rows: old.rows)
			hunk.added = old.added
			hunk.removed = old.removed
			hunk.pairs = old.pairs
			return hunk
		}
	}

	func contrast() {
		guard model.diff || model.sides, model.tracked || !model.proposal.isEmpty, let original, pad.path == model.file else {
			if model.step < 0, model.comparing.isEmpty {
				model.sheeted = false
			}
			model.twinned = false
			pad.changes = []
			pad.tint()
			pad.gutter?.needsDisplay = true
			return
		}
		let path = model.file
		let dir = cache + "/diff"
		let name = (path as NSString).lastPathComponent
		var right = path
		var drafted: String?
		if model.dirty.contains(path) || !model.proposal.isEmpty {
			right = dir + "/now." + name
			drafted = pad.string
		}
		model.sheeted = false
		model.twinned = model.sides
		if model.sides, mirrored != path {
			twin.load(dir + "/base." + name, original)
			twin.ext = pad.ext
			twin.wrap(false)
			twin.tint()
			mirrored = path
		}
		marking += 1
		let mine = marking
		let step = Step(id: 0, title: name, why: "", path: path, proposed: right, base: dir + "/base." + name, status: "pending", notes: [])
		let before = original
		let after = right
		differ.async {
			try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
			try? before.write(toFile: dir + "/base." + name, atomically: true, encoding: .utf8)
			if let drafted {
				try? drafted.write(toFile: after, atomically: true, encoding: .utf8)
			}
			let found = self.trim(self.split([step]), path)
			DispatchQueue.main.async {
				guard mine == self.marking, self.pad.path == path else { return }
				self.cuts = found
				self.pad.changes = found.map { hunk in
					let plus = hunk.rows.filter { $0["t"] as? String == "+" }.compactMap { $0["b"] as? Int }
					if let first = plus.first, let last = plus.last {
						return (first, last, hunk.id, false)
					}
					let at = hunk.rows.firstIndex { $0["t"] as? String == "-" } ?? 0
					let after = hunk.rows[at...].first { $0["t"] as? String == " " }?["b"] as? Int ?? self.pad.starts.count
					return (after, after, hunk.id, true)
				}
				self.pad.tint()
				self.pad.gutter?.needsDisplay = true
				self.twin.changes = found.compactMap { hunk in
					let minus = hunk.rows.filter { $0["t"] as? String == "-" }.compactMap { $0["a"] as? Int }
					return minus.first.map { ($0, minus.last ?? $0, hunk.id, false) }
				}
				self.twin.tint()
				self.twin.gutter?.needsDisplay = true
				self.model.region = found.isEmpty ? "no differences" : "\(found.count) " + (found.count == 1 ? "change" : "changes")
			}
		}
	}

	func resolve(_ id: Int, _ revert: Bool) {
		guard id >= 0, id < cuts.count, pad.path == model.file else { return }
		let hunk = cuts[id]
		guard revert else {
			kept.insert(model.file + sign(hunk))
			contrast()
			return
		}
		let plus = hunk.rows.filter { $0["t"] as? String == "+" }.compactMap { $0["b"] as? Int }
		let old = hunk.rows.filter { $0["t"] as? String == "-" }.compactMap { $0["s"] as? String }
		let size = (pad.string as NSString).length
		if let first = plus.first, let last = plus.last {
			let from = pad.span(first)
			let to = pad.span(last)
			var range = NSRange(location: from.location, length: to.location + to.length - from.location)
			if old.isEmpty {
				range.length = min(size - range.location, range.length + 1)
			}
			pad.put(range, old.joined(separator: "\n"))
		} else {
			let at = hunk.rows.firstIndex { $0["t"] as? String == "-" } ?? 0
			if let after = hunk.rows[at...].first(where: { $0["t"] as? String == " " })?["b"] as? Int {
				pad.put(NSRange(location: pad.span(after).location, length: 0), old.joined(separator: "\n") + "\n")
			} else {
				pad.put(NSRange(location: size, length: 0), (pad.string.hasSuffix("\n") || size == 0 ? "" : "\n") + old.joined(separator: "\n") + "\n")
			}
		}
		model.dirty.insert(model.file)
		win.isDocumentEdited = true
		contrast()
	}

	func pretty() {
		let path = model.file
		let text = pad.string
		DispatchQueue.global(qos: .userInitiated).async {
			let task = Process()
			let feed = Pipe()
			let out = Pipe()
			task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
			task.arguments = ["prettier", "--stdin-filepath", path]
			task.environment = tools()
			task.standardInput = feed
			task.standardOutput = out
			task.standardError = FileHandle.nullDevice
			var made = ""
			if (try? task.run()) != nil {
				DispatchQueue.global().async {
					feed.fileHandleForWriting.write(Data(text.utf8))
					feed.fileHandleForWriting.closeFile()
				}
				made = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
				task.waitUntilExit()
				if task.terminationStatus != 0 {
					made = ""
				}
			}
			DispatchQueue.main.async {
				guard !made.isEmpty, made != text, self.pad.string == text, self.pad.path == path else {
					self.model.status = "nothing to format"
					return
				}
				self.pad.put(NSRange(location: 0, length: (text as NSString).length), made, NSRange(location: 0, length: 0))
				self.model.status = "formatted"
			}
		}
	}

	func kind(_ path: String) -> String {
		let name = (path as NSString).lastPathComponent.lowercased()
		let last = name.contains(".") ? (name as NSString).pathExtension : name
		return "zoom.code." + (last.filter { $0.isLetter || $0.isNumber || "_+-".contains($0) }.isEmpty ? "plain" : last.filter { $0.isLetter || $0.isNumber || "_+-".contains($0) })
	}

	func scale(_ scale: Double) {
		model.pulse.zoom = scale
		guard abs(sheet.scale - scale) > 0.001 else { return }
		sheet.scale = scale
		sheet.measure()
		sheet.arrange()
		pad.size(scale)
		twin.size(scale)
		aside.size(scale)
	}

	func keep(_ key: String, _ value: Double) {
		let script = Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? ""
		let kept = String(format: "%.2f", min(3, max(0.5, value)))
		reader.async { _ = call(script, ["settings", key, kept]) }
	}

	func count() {
		counted?.cancel()
		let text = pad.string
		let ext = pad.ext
		let path = pad.path
		let work = DispatchWorkItem { [unowned self] in
			let out = self.tallies(text, ext)
			DispatchQueue.main.async {
				guard self.pad.path == path else { return }
				self.tally = out
				self.read()
			}
		}
		counted = work
		DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.3, execute: work)
	}

	func tallies(_ text: String, _ ext: String) -> [String] {
		let whole = text as NSString
		guard whole.length < 2000000 else { return [] }
		let all = NSRange(location: 0, length: whole.length)
		func n(_ pattern: String) -> Int {
			(try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]))?.numberOfMatches(in: text, range: all) ?? 0
		}
		var out: [String] = []
		func add(_ count: Int, _ label: String) {
			if count > 0 {
				out.append("\(count) " + label)
			}
		}
		let words = n("\\S+")
		out.append("\(words) words")
		if ["md", "markdown", "mdx", "txt", "text"].contains(ext) {
			add(n("^#{1,6}\\s"), "headings")
			add(n("\\]\\("), "links")
			add(n("^```") / 2, "code blocks")
			out.append("\(max(1, Int((Double(words) / 220).rounded(.up)))) min read")
		} else if ["json", "jsonl", "jsonc"].contains(ext) {
			add(n("\"(?:[^\"\\\\]|\\\\.)*\"\\s*:"), "keys")
			add(n("\\["), "arrays")
		} else if ["css", "scss", "less"].contains(ext) {
			add(n("\\{"), "rules")
			add(n("--[\\w-]+\\s*:"), "variables")
			add(n("@media"), "media queries")
		} else if ["html", "htm", "vue", "svelte", "xml", "svg"].contains(ext) {
			add(n("<[a-zA-Z][^>]*>"), "tags")
			add(n("(?i)<script\\b"), "scripts")
			add(n("(?i)<style\\b"), "styles")
		} else if ["yaml", "yml", "toml", "ini", "env", "conf", "cfg", "properties"].contains(ext) {
			add(n("^\\s*[\\w.\"'-]+\\s*[:=]"), "keys")
			add(n("^\\s*\\[[^\\]]+\\]"), "sections")
		} else {
			add(n("\\b(function|func|fn|def|sub|proc)\\b|=>"), "functions")
			add(n("\\b(const|let|var|val|local|my)\\s+[\\w$]+"), "variables")
			add(n("\\b(class|struct|interface|enum|trait|protocol)\\s+\\w+"), "types")
			add(n("^\\s*(import|from|use|require|#include|source|package)\\b"), "imports")
		}
		add(n("\\b(TODO|FIXME|XXX|HACK)\\b"), "todos")
		return out
	}

	func compare(_ left: String, _ right: String) {
		stash()
		model.step = -1
		model.hunk = -1
		model.comparing = model.short(left) + " ↔ " + model.short(right)
		model.region = ""
		displayed = false
		model.file = right
		model.media = ""
		model.tracked = false
		model.diff = false
		model.sides = true
		win.title = (left as NSString).lastPathComponent + " ↔ " + (right as NSString).lastPathComponent
		lay(left, right, right, "sides")
		fogged = true
	}

	func leave() {
		let returning = model.pull != nil
		model.pull = nil
		defer {
			if returning {
				DispatchQueue.main.async { self.openScreen("pulls") }
			}
		}
		model.sheeted = false
		let path = model.file
		let pairing = model.step >= 0 || !model.comparing.isEmpty
		if model.comparing.isEmpty {
			model.plan = ""
			model.heading = ""
			model.steps = []
			model.remarks = []
			model.phase = ""
			model.round = 1
			model.folder = ""
			model.pulse.draft = ""
			model.hunks = []
			model.questions = []
			model.question = -1
			body = [:]
		}
		model.step = -1
		model.hunk = -1
		model.comparing = ""
		model.region = ""
		guard pairing else { return }
		model.sides = false
		if FileManager.default.fileExists(atPath: path) {
			show(path, record: false)
		} else {
			model.file = ""
			model.tracked = false
			stage("", "", "", "")
		}
	}

	func trace(_ path: String) {
		let agents = model.tick.agents
		let home = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude"
		let draft = drafts[path]
		let who = reading
		reading = ""
		DispatchQueue.global(qos: .utility).async {
			let text = draft ?? self.decode(path)
			let fm = FileManager.default
			let clock = ISO8601DateFormatter()
			clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
			let shown = DateFormatter()
			shown.dateFormat = "d MMM HH:mm"
			let count = text.components(separatedBy: "\n").count
			var found: [[String: Any]] = []
			for agent in agents where !agent.sid.isEmpty {
				for project in (try? fm.contentsOfDirectory(atPath: home + "/projects")) ?? [] {
					guard let handle = FileHandle(forReadingAtPath: home + "/projects/" + project + "/" + agent.sid + ".jsonl") else { continue }
					let size = handle.seekToEndOfFile()
					handle.seek(toFileOffset: size > 2000000 ? size - 2000000 : 0)
					let body = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
					handle.closeFile()
					for line in body.split(separator: "\n") where line.contains(path) && line.contains("\"tool_use\"") {
						guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
						let when = (entry["timestamp"] as? String).flatMap { clock.date(from: $0) }.map { shown.string(from: $0) } ?? ""
						for block in (entry["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] {
							guard block["type"] as? String == "tool_use", let input = block["input"] as? [String: Any], input["file_path"] as? String == path, let tool = block["name"] as? String else { continue }
							if tool == "Read" {
								let from = max(1, input["offset"] as? Int ?? 1)
								found.append(["from": from, "to": min(count, from + (input["limit"] as? Int ?? 2000) - 1), "act": "read", "who": agent.name, "when": when])
							} else if tool == "Write" {
								found.append(["from": 1, "to": count, "act": "wrote", "who": agent.name, "when": when])
							} else if tool == "Edit", let new = input["new_string"] as? String, !new.isEmpty, let hit = text.range(of: new) {
								let from = text[..<hit.lowerBound].components(separatedBy: "\n").count
								found.append(["from": from, "to": from + new.components(separatedBy: "\n").count - 1, "act": "edited", "who": agent.name, "when": when])
							}
						}
					}
					break
				}
			}
			DispatchQueue.main.async {
				guard self.model.file == path else { return }
				self.pad.traced = Array(found.suffix(400))
				self.pad.gutter?.needsDisplay = true
				if !who.isEmpty, let read = found.last(where: { $0["act"] as? String == "read" && $0["who"] as? String == who }), let line = read["from"] as? Int {
					self.pad.show(line, 0)
				}
			}
		}
	}

	func tune() {
		guard ready else { return }
		let seen = tuned
		DispatchQueue.global(qos: .utility).async {
			guard let held = library()?.rows("SELECT count(*), max(at) FROM settings").first else { return }
			let changed = "\(held.int(0)) \(held.text(1))"
			guard changed != seen else { return }
			var given: [String: Any] = [:]
			for row in library()?.rows("SELECT key, value FROM settings") ?? [] {
				if row.text(1) == "true" || row.text(1) == "false" {
					given[row.text(0)] = row.text(1) == "true"
				} else if let number = Double(row.text(1)) {
					given[row.text(0)] = number
				} else {
					given[row.text(0)] = row.text(1)
				}
			}
			DispatchQueue.main.async {
				guard changed != self.tuned else { return }
				self.tuned = changed
				self.pad.tracing = given["traces"] as? Bool != false
				self.patience = given["idle.ask"] as? Double ?? 30
				for (at, (name, usual)) in [("accept", "cmd+return"), ("reject", "opt+return"), ("ask", "ctrl+return")].enumerated() {
					self.chords[name] = self.chord(given[name] as? String ?? usual) ?? self.chord(usual)
					if let chord = self.chords[name], at < self.answers.count {
						self.answers[at].keyEquivalent = chord.2
						self.answers[at].keyEquivalentModifierMask = chord.0
					}
				}
				self.zooms = given.filter { $0.key.hasPrefix("zoom.") }.compactMapValues { ($0 as? NSNumber)?.doubleValue }
				self.model.splits = given.filter { $0.key.hasPrefix("split.") }.compactMapValues { ($0 as? NSNumber)?.doubleValue }
				self.sheet.split = self.model.splits["split.review"] ?? 0.5
				self.sheet.needsDisplay = true
				self.pad.tints = ["read", "edited", "wrote"].enumerated().map { n, key in (given[key] as? String).flatMap { Int($0.dropFirst(), radix: 16) } ?? [0x56a8f5, 0xef8221, 0x6aab73][n] }
				self.pad.gutter?.needsDisplay = true
				self.model.hidden = Set(["agents", "meters", "stats", "warp", "chat"].filter { given[$0] as? Bool == false })
				self.model.bare = given["bare"] as? Bool == true
				self.model.graph = given["graph"] as? Bool == true
				self.model.drawing = given["drawing"] as? Bool == true
				if let hex = given["accent"] as? String, hex.count == 7, let rgb = Int(hex.dropFirst(), radix: 16) {
					Ink.accent = Color(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
				} else {
					Ink.accent = Color(red: 0.706, green: 0.388, blue: 0.184)
				}
				let kept = UserDefaults.standard
				if kept.double(forKey: "width") == 0, let wide = (given["width"] as? NSNumber)?.doubleValue {
					self.model.width = min(900, max(140, wide))
				}
				if kept.double(forKey: "scale") == 0, let scale = (given["scale"] as? NSNumber)?.doubleValue {
					self.model.scale = min(2, max(0.7, scale))
				}
				if kept.double(forKey: "zoom") == 0, let zoom = (given["zoom"] as? NSNumber)?.doubleValue {
					self.model.zoomed = min(3, max(0.5, zoom))
					self.scale(self.zooms[self.kind(self.model.file)] ?? self.model.zoomed * 0.8)
				}
				self.model.objectWillChange.send()
			}
		}
	}

	func decode(_ path: String) -> String {
		guard let data = FileManager.default.contents(atPath: path) else { return "" }
		return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
	}

	func propose() {
		guard let proposal = proposals.first else { return }
		let name = (proposal.path as NSString).lastPathComponent
		model.proposal = name
		stash()
		before = model.file
		held = model.dirty.contains(proposal.path)
		displayed = true
		loading += 1
		original = FileManager.default.fileExists(atPath: proposal.path) ? decode(proposal.path) : ""
		model.file = proposal.path
		model.media = ""
		model.preview = false
		model.tracked = false
		model.diff = true
		model.sides = false
		model.sheeted = false
		win.title = name
		pad.load(proposal.path, proposal.contents)
		count()
		contrast()
	}

	func restore(_ path: String, _ expected: String?, _ left: Int) {
		model.sheeted = false
		model.diff = false
		model.proposal = ""
		model.sides = false
		if !held {
			model.dirty.remove(path)
			drafts[path] = nil
		}
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
			guard self.model.proposal.isEmpty else { return }
			if !self.proposals.isEmpty {
				self.propose()
				return
			}
			if let expected, left > 0, self.decode(path) != expected {
				self.restore(path, expected, left - 1)
				return
			}
			let target = FileManager.default.fileExists(atPath: path) ? path : self.before
			if FileManager.default.fileExists(atPath: target) {
				self.show(target, record: false)
			} else {
				self.model.file = ""
				self.model.tracked = false
				self.stage("", "", "", "")
			}
		}
	}

	func decide(_ accepted: Bool) {
		guard !model.proposal.isEmpty, !proposals.isEmpty else { return }
		let proposal = proposals.removeFirst()
		guard accepted else {
			proposal.answer([["type": "text", "text": "DIFF_REJECTED"]])
			restore(proposal.path, nil, 0)
			return
		}
		let saved = displayed && pad.path == proposal.path ? pad.string : proposal.contents
		proposal.answer([["type": "text", "text": "FILE_SAVED"], ["type": "text", "text": saved]])
		restore(proposal.path, saved, 8)
	}

	func withdraw(_ match: (Proposal) -> Bool) {
		guard let first = proposals.first else { return }
		let shown = !model.proposal.isEmpty && match(first)
		proposals.removeAll(where: match)
		if shown {
			restore(first.path, nil, 0)
		}
	}

	func report(_ path: String, _ uri: String) -> [String: Any] {
		["uri": uri, "diagnostics": (diagnostics[path] ?? []).map { d -> [String: Any] in
			["message": d["message"] as? String ?? "", "severity": ["Error", "Warning", "Info", "Hint"][min(3, max(0, (d["severity"] as? Int ?? 1) - 1))],
				"range": d["range"] ?? [:] as [String: Any], "source": d["source"] ?? NSNull(), "code": d["code"] ?? NSNull()]
		}]
	}

	func tool(_ name: String, _ args: [String: Any], _ client: ObjectIdentifier, _ answer: @escaping ([[String: Any]]?) -> Void) {
		func text(_ value: String) -> [[String: Any]] { [["type": "text", "text": value]] }
		switch name {
		case "openDiff":
			guard let path = args["new_file_path"] as? String ?? args["old_file_path"] as? String, let contents = args["new_file_contents"] as? String else {
				answer(text("DIFF_REJECTED"))
				return
			}
			proposals.append(Proposal(tab: args["tab_name"] as? String ?? path, path: path, contents: contents, client: client, answer: answer))
			if model.proposal.isEmpty, proposals.count == 1 {
				propose()
			}
		case "close_tab":
			let tab = args["tab_name"] as? String ?? ""
			withdraw { $0.tab == tab && $0.client == client }
			answer(text("TAB_CLOSED"))
		case "closeAllDiffTabs":
			let count = proposals.filter { $0.client == client }.count
			withdraw { $0.client == client }
			answer(text("CLOSED_\(count)_DIFF_TABS"))
		case "getDiagnostics":
			var list: [[String: Any]] = []
			if let uri = args["uri"] as? String {
				let raw = uri.hasPrefix("file://") ? String(uri.dropFirst(7)) : uri
				let path = FileManager.default.fileExists(atPath: raw) ? raw : raw.removingPercentEncoding ?? raw
				if diagnostics[path] != nil {
					list = [report(path, uri)]
				}
			} else {
				list = diagnostics.keys.sorted().filter { !(diagnostics[$0] ?? []).isEmpty }.map { report($0, "file://" + $0) }
			}
			let data = (try? JSONSerialization.data(withJSONObject: list)) ?? Data("[]".utf8)
			answer(text(String(decoding: data, as: UTF8.self)))
		default:
			answer(nil)
		}
	}

	func select(_ path: String, _ cursor: String) {
		guard !ide.clients.isEmpty, model.proposal.isEmpty, !path.isEmpty, path + cursor != spotted else { return }
		spotted = path + cursor
		let fileUrl = URL(fileURLWithPath: path).absoluteString
		guard cursor.contains(" selected") else {
			let at = cursor.firstMatch(of: #/Ln (\d+), Col (\d+)/#)
			let position: [String: Any] = ["line": (at.flatMap { Int($0.1) } ?? 1) - 1, "character": (at.flatMap { Int($0.2) } ?? 1) - 1]
			ide.notify("selection_changed", ["selection": ["start": position, "end": position, "isEmpty": true] as [String: Any], "text": "", "filePath": path, "fileUrl": fileUrl])
			return
		}
		do {
			let spot = self.pad.spot()
			let from = spot.line
			let to = spot.end
			let text = spot.text
			let last = text.components(separatedBy: "\n").last?.utf16.count ?? 0
			self.ide.notify("selection_changed", ["selection": ["start": ["line": from - 1, "character": 0], "end": ["line": to - 1, "character": last], "isEmpty": false] as [String: Any], "text": text, "filePath": path, "fileUrl": fileUrl])
		}
	}

	@objc func mention(_ sender: Any?) {
		let path = model.file
		guard !path.isEmpty else { return }
		guard !ide.clients.isEmpty else {
			model.status = "Claude Code is not connected, run /ide in a session"
			return
		}
		do {
			let spot = self.pad.spot()
			let from = spot.line
			let to = spot.end
			self.ide.notify("at_mentioned", ["filePath": path, "lineStart": from - 1, "lineEnd": to - 1])
			self.model.status = "mentioned to Claude Code"
		}
	}

	func applicationWillTerminate(_ notification: Notification) {
		ide.stop()
	}

	func refresh() {
		let root = model.root
		guard !root.isEmpty else { return }
		let known = toplevels[root].flatMap { top -> String? in
			var at = root
			while at != top, at.count > 1 {
				if FileManager.default.fileExists(atPath: at + "/.git") { return nil }
				at = (at as NSString).deletingLastPathComponent
			}
			return at == top && FileManager.default.fileExists(atPath: top + "/.git") ? top : nil
		}
		DispatchQueue.global().async {
			let found = known == nil ? git(root, ["rev-parse", "--show-toplevel"]) : (code: 0, out: Data(known!.utf8), err: Data())
			let top = found.code == 0 ? String(decoding: found.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : ""
			var ignored: [String] = []
			var marks: [String: String] = [:]
			var counts: [String: (Int, Int)] = [:]
			if !top.isEmpty {
				let parts = String(decoding: git(top, ["status", "--porcelain=v1", "-z", "--ignored"]).out, as: UTF8.self).split(separator: "\0").map(String.init)
				var skip = false
				for part in parts {
					if skip {
						skip = false
						continue
					}
					guard part.count > 3 else { continue }
					let code = String(part.prefix(2))
					var path = top + "/" + part.dropFirst(3)
					if path.hasSuffix("/") {
						path.removeLast()
					}
					if code == "!!" {
						ignored.append(path)
					} else {
						marks[path] = code == "??" ? "?" : code.trimmingCharacters(in: .whitespaces).prefix(1).description
					}
					skip = code.hasPrefix("R") || code.hasPrefix("C")
				}
			}
			if !top.isEmpty {
				for line in String(decoding: git(top, ["diff", "--numstat", "HEAD"]).out, as: UTF8.self).split(separator: "\n") {
					let parts = line.split(separator: "\t", maxSplits: 2)
					if parts.count == 3, let added = Int(parts[0]), let removed = Int(parts[1]) {
						counts[top + "/" + parts[2]] = (added, removed)
					}
				}
			}
			DispatchQueue.main.async {
				self.top = top
				self.model.top = top
				self.toplevels[root] = top.isEmpty ? nil : top
				self.model.ignored = Set(ignored)
				self.model.marks = marks
				self.model.counts = counts
				self.model.kids = [:]
				self.recount()
				self.loadStanding()
				self.model.probe()
			}
		}
	}

	func base(_ path: String, _ ref: String) -> String? {
		let dir = (path as NSString).deletingLastPathComponent
		let shown = git(dir, ["show", ref + ":./" + (path as NSString).lastPathComponent])
		return shown.code == 0 ? String(data: shown.out, encoding: .utf8) : nil
	}

	func root(for path: String) -> String {
		top.isEmpty || !path.hasPrefix(top + "/") ? (path as NSString).deletingLastPathComponent : top
	}

	func settle(_ path: String, _ text: String) {
		servers.with(path, root(for: path)) { server, language in
			server?.when { server?.sync(path, language, text) }
		}
	}

	func medium(_ ext: String) -> String {
		["mp4", "mov", "m4v", "webm"].contains(ext) ? "video" : ["mp3", "m4a", "wav", "aac", "flac", "ogg", "aiff"].contains(ext) ? "audio" : ["png", "jpg", "jpeg", "gif", "webp", "heic", "bmp", "tiff", "ico", "icns"].contains(ext) ? "image" : ext == "pdf" ? "pdf" : ""
	}

	func beside(_ path: String) {
		guard path != model.file else {
			model.status = (path as NSString).lastPathComponent + " is the file in the first pane"
			return
		}
		guard medium((path as NSString).pathExtension.lowercased()).isEmpty else {
			model.status = "only a text file opens side by side"
			return
		}
		let draft = drafts[path]
		DispatchQueue.global(qos: .userInitiated).async {
			let text = draft ?? self.decode(path)
			DispatchQueue.main.async {
				self.unbeside()
				self.aside.load(path, text)
				self.aside.size(self.model.pulse.zoom)
				self.model.beside = path
			}
		}
	}

	func unbeside() {
		if model.dirty.contains(model.beside), aside.path == model.beside {
			drafts[model.beside] = aside.string
		}
		if win.firstResponder === aside {
			win.makeFirstResponder(pad)
		}
		active = pad
		model.beside = ""
	}

	func show(_ path: String, record: Bool = true, keep: Bool = false) {
		var isDir: ObjCBool = false
		guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return }
		if isDir.boolValue {
			model.adopt(path)
			refresh()
			return
		}
		if model.beside == path {
			unbeside()
		}
		if record || model.file != path {
			model.boardOpen = false
			model.kitOpen = false
			model.memoryOpen = false
			model.screen = ""
		}
		let was = here(model.root)
		let moved = model.file != path || model.step >= 0 || !model.comparing.isEmpty
		if model.step >= 0 || !model.comparing.isEmpty {
			model.step = -1
			model.hunk = -1
			model.comparing = ""
			model.region = ""
			model.sides = false
		}
		displayed = false
		if record, moved {
			self.record(was)
		}
		model.recent.removeAll { $0 == path }
		model.recent.insert(path, at: 0)
		model.recent = Array(model.recent.prefix(30))
		anchor(path)
		let load = {
			let ext = (path as NSString).pathExtension.lowercased()
			let media = self.medium(ext)
			let draft = self.drafts[path]
			let ref = self.model.depot.base
			let place = (selected: self.pad.selectedRange(), scrolled: self.pad.enclosingScrollView?.contentView.bounds.origin ?? .zero)
			let shown = keep && self.pad.path == path ? self.pad.string : nil
			let held = keep && self.pad.path == path ? self.pad.arrivals : []
			self.loading += 1
			let mine = self.loading
			DispatchQueue.global(qos: .userInitiated).async {
				let when = self.stamp(path)
				let text = media.isEmpty ? draft ?? self.decode(path) : ""
				let original = media.isEmpty ? self.base(path, ref) : nil
				let arrival = shown.flatMap { Arrival.compare($0, text) }
				DispatchQueue.main.async {
					guard mine == self.loading, !keep || !self.model.dirty.contains(path) else { return }
					if !keep {
						self.model.status = ""
					}
					self.disked = when
					self.original = original
					self.mirrored = ""
					self.model.file = path
					self.model.media = media
					self.model.tracked = original != nil
					self.model.sheeted = false
					self.win.title = (path as NSString).lastPathComponent
					self.win.representedURL = URL(fileURLWithPath: path)
					let kind = !media.isEmpty ? "" : ["md", "markdown", "mdx"].contains(ext) ? "markdown" : ["html", "htm"].contains(ext) ? "html" : ext == "svg" ? "svg" : ""
					self.model.preview = !kind.isEmpty
					let canvas = path.hasSuffix(".draw.svg") ? "drawing" : ""
					self.model.canvas = canvas
					if !canvas.isEmpty {
						self.model.mode = "canvas"
					} else if self.model.mode == "canvas" {
						self.model.mode = "both"
					}
					if media.isEmpty {
						self.pad.load(path, text)
						self.scale(self.zooms[self.kind(path)] ?? (self.model.zoomed * 0.8))
						if keep {
							let size = (text as NSString).length
							let from = min(place.selected.location, size)
							self.pad.setSelectedRange(NSRange(location: from, length: min(place.selected.length, size - from)))
							self.pad.enclosingScrollView?.contentView.scroll(to: place.scrolled)
							self.pad.enclosingScrollView.map { $0.reflectScrolledClipView($0.contentView) }
							if let away = self.pad.arrive(arrival, held) {
								self.model.status = (path as NSString).lastPathComponent + " changed on disk, " + away.text
								self.model.incoming = away.first
							}
						}
						self.count()
						if Sheet.lingo[self.pad.ext] == nil, !Sheet.keyed.contains(self.pad.ext), !Sheet.hashed.contains(self.pad.ext), !["md", "markdown", "mdx", "txt", "log", "html", "htm", "css", "scss", "less", "xml", "svg", "plist", "csv", "tsv"].contains(self.pad.ext) {
							note("unknown.log", self.pad.ext + " generic " + path)
						}
						self.win.isDocumentEdited = self.model.dirty.contains(path)
						self.settle(path, text)
						self.trace(path)
						self.contrast()
						if let line = self.pending {
							self.pad.show(line, self.pendingEnd ?? 0)
							self.pending = nil
							self.pendingEnd = nil
						} else if !keep, !self.model.treed {
							self.win.makeFirstResponder(self.pad)
						}
					}
					self.model.treed = false
					if keep {
						self.feed(kind.isEmpty ? "" : text)
					} else {
						self.stage(path, kind.isEmpty ? "" : text, kind, media)
					}
					self.refresh()
				}
			}
		}
		stash()
		load()
	}

	@objc func save(_ sender: Any?) {
		let side = active === aside && !model.beside.isEmpty
		let target = side ? aside : pad
		let path = side ? model.beside : model.file
		guard !path.isEmpty, target.path == path else { return }
		guard side || (model.step < 0 && model.comparing.isEmpty && model.proposal.isEmpty) else {
			model.status = "a review or comparison is read only"
			return
		}
		do {
			try target.string.write(toFile: path, atomically: true, encoding: .utf8)
		} catch {
			model.status = "not saved: " + error.localizedDescription
			return
		}
		model.dirty.remove(path)
		drafts[path] = nil
		win.isDocumentEdited = model.dirty.contains(model.file) || model.dirty.contains(model.beside)
		refresh()
		guard !side else { return }
		disked = stamp(path)
		servers.with(path, root(for: path)) { server, _ in
			server?.when { server?.notify("textDocument/didSave", ["textDocument": ["uri": URL(fileURLWithPath: path).absoluteString]]) }
		}
		contrast()
	}

	func reread(_ path: String, _ discard: Bool) {
		guard path == model.file, path == pad.path, model.media.isEmpty, model.step < 0, model.comparing.isEmpty, model.proposal.isEmpty else { return }
		if model.dirty.contains(path) {
			guard discard else {
				model.status = (path as NSString).lastPathComponent + " has unsaved edits, Reload File from Disk discards them"
				return
			}
			model.dirty.remove(path)
			drafts[path] = nil
			win.isDocumentEdited = false
		}
		show(path, record: false, keep: true)
	}

	@objc func reload(_ sender: Any?) {
		let path = model.file
		let name = (path as NSString).lastPathComponent
		guard !path.isEmpty else { return }
		if model.dirty.contains(path), !model.depot.ask("discard the unsaved edits of " + name) {
			model.status = "choose Reload File from Disk again to discard the unsaved edits of " + name
			return
		}
		reread(path, true)
	}

	@objc func resync(_ sender: Any?) {
		boarded = [:]
		listed = .distantPast
		refresh()
		reloadGit()
		loadPool()
		stream()
		if model.screen == "git" || model.screen == "project" {
			loadWorktrees()
		}
		model.status = "resynced " + model.label(model.base)
	}

	@objc func reindex(_ sender: Any?) {
		guard !model.base.isEmpty else { return }
		model.indexNow(model.base)
	}

	@objc func reindexFull(_ sender: Any?) {
		guard !model.base.isEmpty else { return }
		model.reindex(model.base, ["index", "--full"])
	}

	@objc func reindexAll(_ sender: Any?) {
		model.reindex("*", ["index", "all"])
	}

	func renew(_ path: String) {
		var folder: ObjCBool = false
		refresh()
		guard FileManager.default.fileExists(atPath: path, isDirectory: &folder) else { return }
		if folder.boolValue {
			model.indexNow(path)
			if model.file.hasPrefix(path + "/") {
				reread(model.file, false)
			}
		} else {
			reread(path, false)
		}
	}

	func reset(_ path: String) {
		var folder: ObjCBool = false
		let dir = FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue ? path : (path as NSString).deletingLastPathComponent
		let name = (path as NSString).lastPathComponent
		model.status = "resetting " + name
		DispatchQueue.global().async {
			let result = self.gitText(dir, ["restore", "--source=HEAD", "--staged", "--worktree", "--", path])
			DispatchQueue.main.async {
				guard result.code == 0 else {
					self.model.status = "not reset: " + (result.text.split(separator: "\n").last.map(String.init) ?? name)
					return
				}
				self.model.dirty = self.model.dirty.filter { $0 != path && !$0.hasPrefix(path + "/") }
				self.drafts = self.drafts.filter { $0.key != path && !$0.key.hasPrefix(path + "/") }
				self.model.status = name + " reset to the last commit"
				self.refresh()
				self.reloadGit()
				if self.model.file == path || self.model.file.hasPrefix(path + "/") {
					self.reread(self.model.file, true)
				}
			}
		}
	}

	@objc func pick(_ sender: Any?) {
		let panel = NSOpenPanel()
		panel.canChooseDirectories = true
		panel.canChooseFiles = true
		panel.showsHiddenFiles = true
		if panel.runModal() == .OK, let url = panel.url {
			show(url.path)
		}
	}

	func zoom(_ side: Bool, _ step: Double, _ shown: Bool? = nil) {
		if side {
			model.scale = step == 0 ? 1.1 : min(2, max(0.7, model.scale + step * 1.1))
			UserDefaults.standard.set(model.scale, forKey: "scale")
		} else if shown != true, model.sheeted || (model.media.isEmpty && !model.file.isEmpty && !(model.preview && (model.mode == "preview" || shown == nil && model.mode == "both" && model.pane == "preview"))) {
			let next = step == 0 ? model.zoomed * 0.8 : min(3, max(0.5, sheet.scale + step))
			zooms[kind(model.file)] = next
			keep(kind(model.file), next)
			scale(next)
		} else {
			let key = "zoom.preview." + (model.sight.kind.isEmpty ? model.sight.media : model.sight.kind)
			let next = step == 0 ? 1 : min(3, max(0.5, model.sight.zoom + step))
			zooms[key] = next
			keep(key, next)
			model.sight.zoom = next
			if model.sight.kind == "html" || model.sight.kind == "markdown" {
				web.pageZoom = next
			}
		}
	}

	@objc func zoomIn(_ sender: Any?) { zoom(model.over, 0.1) }
	@objc func zoomOut(_ sender: Any?) { zoom(model.over, -0.1) }
	@objc func zoomReset(_ sender: Any?) { zoom(model.over, 0) }


	@objc func tuning(_ sender: Any?) {
		store("", "")
		openScreen("settings")
	}

	func store(_ key: String, _ value: String) {
		let script = Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? ""
		reader.async {
			let out = call(script, key.isEmpty ? ["settings"] : ["settings", key, value]).out
			let found = (try? JSONSerialization.jsonObject(with: out)) as? [String: Any]
			DispatchQueue.main.async {
				guard let found else {
					self.model.status = key.isEmpty ? "slyed settings did not answer" : key + " was not stored, slyed settings refused " + value
					return
				}
				self.model.set = found
				self.model.splits = found.filter { $0.key.hasPrefix("split.") }.compactMapValues { ($0 as? NSNumber)?.doubleValue }
				self.sheet.split = self.model.splits["split.review"] ?? 0.5
				self.sheet.needsDisplay = true
				let number = (found[key] as? NSNumber)?.doubleValue ?? 0
				if key == "width" {
					self.model.width = number
					UserDefaults.standard.set(number, forKey: "width")
				} else if key == "scale" {
					self.model.scale = number
					UserDefaults.standard.set(number, forKey: "scale")
				} else if key == "zoom" {
					self.model.zoomed = number
					self.scale(self.zooms[self.kind(self.model.file)] ?? number * 0.8)
					UserDefaults.standard.set(number, forKey: "zoom")
				}
				self.tune()
				self.decideDrafts()
			}
		}
	}
	func embedAll() {
		guard model.vectoring.isEmpty else { return }
		let script = Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? ""
		model.vectoring = "starting"
		DispatchQueue.global(qos: .utility).async {
			let task = Process()
			let pipe = Pipe()
			task.executableURL = URL(fileURLWithPath: script)
			task.arguments = ["memory", "vectorize"]
			task.environment = tools()
			task.standardOutput = pipe
			task.standardError = pipe
			do {
				try task.run()
			} catch {
				DispatchQueue.main.async {
					self.model.vectoring = ""
					self.model.status = "slyed memory vectorize did not start"
				}
				return
			}
			var last = ""
			while true {
				let data = pipe.fileHandleForReading.availableData
				if data.isEmpty { break }
				if let line = String(decoding: data, as: UTF8.self).split(separator: "\n").last {
					let said = String(line)
					last = said
					DispatchQueue.main.async { self.model.vectoring = said }
				}
			}
			task.waitUntilExit()
			let ended = last
			DispatchQueue.main.async {
				self.model.vectoring = ""
				self.model.status = ended.isEmpty ? "slyed memory vectorize ended with nothing to say" : ended
			}
		}
	}

	@objc func gitPanel(_ sender: Any?) {
		openScreen("git")
	}

	func gitText(_ dir: String, _ args: [String]) -> (code: Int32, text: String) {
		let task = Process()
		let pipe = Pipe()
		task.executableURL = URL(fileURLWithPath: "/usr/bin/git")
		task.arguments = ["-C", dir] + args
		var env = tools()
		env["GIT_TERMINAL_PROMPT"] = "0"
		env["GIT_EDITOR"] = "true"
		task.environment = env
		task.standardOutput = pipe
		task.standardError = pipe
		do {
			try task.run()
		} catch {
			return (127, "git did not start")
		}
		let data = pipe.fileHandleForReading.readDataToEndOfFile()
		task.waitUntilExit()
		return (task.terminationStatus, String(decoding: data, as: UTF8.self))
	}

	func reloadGit() {
		guard !top.isEmpty else {
			model.depot.branch = ""
			return
		}
		let top = self.top
		let chosen = model.depot.dir
		let reach = model.depot.reach
		let kept = gitKept
		DispatchQueue.global().async {
			let listed = String(decoding: git(top, ["worktree", "list", "--porcelain"]).out, as: UTF8.self).components(separatedBy: "\n\n").map { $0.split(separator: "\n").map(String.init) }.filter { $0.first?.hasPrefix("worktree ") == true }
			let primary = listed.first.map { String($0[0].dropFirst(9)) } ?? top
			let primaryBranch = listed.first?.first { $0.hasPrefix("branch ") }.map { String($0.dropFirst(7)).replacingOccurrences(of: "refs/heads/", with: "") } ?? ""
			let dir = listed.contains { String($0[0].dropFirst(9)) == chosen } && FileManager.default.fileExists(atPath: chosen) ? chosen : primary
			let status = String(decoding: git(dir, ["status", "--porcelain=v1", "-b", "-z"]).out, as: UTF8.self).split(separator: "\0").map(String.init)
			var branch = ""
			var tracking = ""
			var changes: [Change] = []
			var skip = false
			for part in status {
				if skip {
					skip = false
					continue
				}
				if part.hasPrefix("## ") {
					let head = String(part.dropFirst(3))
					branch = head.components(separatedBy: "...")[0].replacingOccurrences(of: "No commits yet on ", with: "")
					if let from = head.range(of: "...") {
						tracking = String(head[from.upperBound...])
					}
					continue
				}
				guard part.count > 3 else { continue }
				let code = Array(part.prefix(2))
				changes.append(Change(path: String(part.dropFirst(3)), staged: String(code[0]), work: String(code[1])))
				skip = code[0] == "R" || code[0] == "C"
			}
			let entries = listed.compactMap { block -> (path: String, head: String, branch: String)? in
				guard let head = block.first(where: { $0.hasPrefix("HEAD ") }) else { return nil }
				let held = block.first { $0.hasPrefix("branch ") }.map { String($0.dropFirst(7)).replacingOccurrences(of: "refs/heads/", with: "") } ?? ""
				return (String(block[0].dropFirst(9)), String(head.dropFirst(5)), held)
			}
			var counted = [Int](repeating: 0, count: entries.count)
			let slots = NSLock()
			let here = changes.count
			DispatchQueue.concurrentPerform(iterations: entries.count) { at in
				let path = entries[at].path
				let dirty = path == dir ? here : FileManager.default.fileExists(atPath: path) ? git(path, ["status", "--porcelain"]).out.split(separator: UInt8(ascii: "\n")).count : 0
				slots.lock()
				counted[at] = dirty
				slots.unlock()
			}
			let checkouts = entries.enumerated().map { Checkout(path: $0.element.path, head: $0.element.head, branch: $0.element.branch, dirty: counted[$0.offset]) }
			let stamp = Consent.stamp(top)
			let key = ([stamp, dir, "\(reach)", primaryBranch] + checkouts.map { $0.path + " " + $0.head + " " + $0.branch }).joined(separator: "\n")
			let text: String
			var drift: [String: [Int]] = [:]
			let stashes: [String]
			let gitdir: String
			if let kept, !stamp.isEmpty, kept.key == key {
				(text, drift, stashes, gitdir) = (kept.text, kept.drift, kept.stashes, kept.gitdir)
			} else {
				text = String(decoding: git(dir, ["log", "--branches", "--remotes", "--date-order", "--decorate=full", "-n", "\(reach)", Lanes.format] + checkouts.map(\.head)).out, as: UTF8.self)
				if !primaryBranch.isEmpty {
					let ran = git(dir, ["for-each-ref", "--format=%(refname:short)%09%(ahead-behind:refs/heads/" + primaryBranch + ")", "refs/heads"])
					if ran.code == 0 {
						for line in String(decoding: ran.out, as: UTF8.self).split(separator: "\n") {
							let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
							let counts = parts.count == 2 ? parts[1].split(separator: " ").compactMap { Int($0) } : []
							if counts.count == 2, parts[0] != primaryBranch {
								drift[parts[0]] = counts
							}
						}
					} else {
						for held in String(decoding: git(dir, ["branch", "--format=%(refname:short)"]).out, as: UTF8.self).split(separator: "\n").map(String.init) where held != primaryBranch {
							let counts = String(decoding: git(dir, ["rev-list", "--left-right", "--count", primaryBranch + "..." + held]).out, as: UTF8.self).split(whereSeparator: { $0 == "\t" || $0 == "\n" || $0 == " " }).compactMap { Int($0) }
							if counts.count == 2 {
								drift[held] = [counts[1], counts[0]]
							}
						}
					}
				}
				stashes = String(decoding: git(dir, ["stash", "list", "--format=%gd%x09%s"]).out, as: UTF8.self).split(separator: "\n").map(String.init)
				gitdir = String(decoding: git(dir, ["rev-parse", "--absolute-git-dir"]).out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			}
			let rows = Lanes.rows(text, checkouts.filter { $0.dirty > 0 }.map { (path: $0.path, head: $0.head) })
			let fm = FileManager.default
			let state = fm.fileExists(atPath: gitdir + "/MERGE_HEAD") ? "merging" : fm.fileExists(atPath: gitdir + "/CHERRY_PICK_HEAD") ? "cherry-picking"
				: fm.fileExists(atPath: gitdir + "/rebase-merge") || fm.fileExists(atPath: gitdir + "/rebase-apply") ? "rebasing" : ""
			DispatchQueue.main.async {
				self.model.depot.dir = dir
				self.model.depot.primary = primary
				self.model.depot.primaryBranch = primaryBranch
				self.model.depot.branch = branch
				self.model.depot.tracking = tracking
				self.model.depot.changes = changes
				self.model.depot.rows = rows
				self.model.depot.checkouts = checkouts
				self.model.depot.drift = drift
				self.model.depot.stashes = stashes
				self.model.depot.state = state
				self.gitKept = stamp.isEmpty ? nil : (key, text, drift, stashes, gitdir)
			}
		}
	}

	func gitRun(_ args: [String]) {
		let dir = model.depot.dir
		guard !top.isEmpty, !dir.isEmpty else { return }
		model.depot.said = "git " + args.prefix(3).joined(separator: " ") + "…"
		model.depot.failed = false
		DispatchQueue.global().async {
			let result = self.gitText(dir, args)
			DispatchQueue.main.async {
				let lines = result.text.split(separator: "\n").map(String.init)
				self.model.depot.failed = result.code != 0
				self.model.depot.said = (result.code != 0 ? lines.last { $0.contains("error") || $0.contains("fatal") || $0.contains("CONFLICT") } ?? lines.last : lines.last) ?? "done"
				if result.code == 0, args.first == "commit" {
					self.model.depot.message = ""
				}
				self.refresh()
				self.reloadGit()
				if !self.model.file.isEmpty, !self.model.dirty.contains(self.model.file) {
					self.show(self.model.file, record: false)
				}
			}
		}
	}


	@objc func back(_ sender: Any?) {
		guard let place = past.popLast() else {
			model.status = "nothing earlier"
			return
		}
		ahead.append(here(model.root))
		go(place)
	}

	@objc func forward(_ sender: Any?) {
		guard let place = ahead.popLast() else {
			model.status = "nothing later"
			return
		}
		past.append(here(model.root))
		go(place)
	}

	@objc func declaration(_ sender: Any?) {
		pad.declare(pad.selectedRange().location)
	}

	@objc func find(_ sender: Any?) {
		if model.paged || model.memoryOpen {
			model.seek()
			return
		}
		active.seek.show(false)
	}

	@objc func findNext(_ sender: Any?) {
		guard !model.paged, !model.memoryOpen else { return }
		active.seek.step(true)
	}

	@objc func findPrevious(_ sender: Any?) {
		guard !model.paged, !model.memoryOpen else { return }
		active.seek.step(false)
	}

	@objc func replace(_ sender: Any?) {
		guard !model.paged, !model.memoryOpen else { return }
		active.seek.show(true)
	}

	@objc func format(_ sender: Any?) {
		pad.tidy { done in
			if done {
				self.model.status = "formatted by the language server"
			} else {
				self.pretty()
			}
		}
	}

	@objc func cutText(_ sender: Any?) { NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil) }
	@objc func copyText(_ sender: Any?) { NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil) }
	@objc func pasteText(_ sender: Any?) { NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) }
	@objc func copyPath(_ sender: Any?) { slyedapp.copy(model.file) }
	@objc func copyRelative(_ sender: Any?) { slyedapp.copy(model.relative(model.file)) }
	@objc func reveal(_ sender: Any?) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: model.file)]) }

	@objc func copySpot(_ sender: Any?) {
		let path = model.file
		do {
			let spot = self.pad.spot()
			let from = spot.line
			let to = spot.end
			slyedapp.copy(path + ":\(from)" + (to > from ? "-\(to)" : ""))
			self.model.status = "path and line copied"
		}
	}

	@objc func findServer(_ sender: Any?) {
		let path = model.file
		let script = (Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String) ?? ""
		model.status = "looking for a language server…"
		DispatchQueue.global().async {
			let out = call(script, ["server", path, "install"]).out
			let reply = (try? JSONSerialization.jsonObject(with: out)) as? [String: Any] ?? [:]
			DispatchQueue.main.async {
				if let name = reply["server"] as? String {
					self.servers.failed = []
					self.model.status = reply["installed"] as? Bool == true ? name + " is installed" : name + " did not install"
					self.show(path, record: false)
				} else {
					let found = reply["brew"] as? [String] ?? []
					self.model.status = found.isEmpty ? "brew has no language server for this file type" : "brew has " + found.joined(separator: ", ")
				}
			}
		}
	}

	func menu(_ menu: NSMenu) {
		menu.removeAllItems()
		func add(_ title: String, _ action: Selector, _ on: Bool = false) {
			let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
			item.target = self
			item.state = on ? .on : .off
		}
		add("Cut", #selector(cutText(_:)))
		add("Copy", #selector(copyText(_:)))
		add("Paste", #selector(pasteText(_:)))
		guard !model.file.isEmpty else { return }
		menu.addItem(.separator())
		add("Go to Declaration", #selector(declaration(_:)))
		add("Go to Line…", #selector(goLine(_:)))
		add("Search Everywhere…", #selector(goSearch(_:)))
		menu.addItem(.separator())
		add("Format File", #selector(format(_:)))
		add("Send to Agent…", #selector(goComment(_:)))
		add("Mention to Claude Code", #selector(mention(_:)))
		if model.tracked {
			add("Inline Diff", #selector(flip(_:)), model.diff)
			add("Side by Side Diff", #selector(flipSides(_:)), model.sides)
		}
		menu.addItem(.separator())
		add("Copy Path", #selector(copyPath(_:)))
		add("Copy Relative Path", #selector(copyRelative(_:)))
		add("Copy Path and Line", #selector(copySpot(_:)))
		add("Reveal in Finder", #selector(reveal(_:)))
		menu.addItem(.separator())
		if let (entry, _) = servers.entry(model.file) {
			let running = servers.live.contains { $0.key.hasPrefix(entry.name + " ") && $0.value.process.isRunning }
			add(running ? "Language Server: " + entry.name + " is running" : "Install and Start " + entry.name, #selector(findServer(_:)), running)
		} else {
			add("Find a Language Server with brew", #selector(findServer(_:)))
		}
	}

	@objc func goSearch(_ sender: Any?) {
		loadPool()
		if model.memoryOpen {
			model.seek()
			return
		}
		model.palette = "search"
		model.query = ""
	}

	@objc func goComment(_ sender: Any?) {
		guard !model.file.isEmpty else { return }
		if model.sheeted {
			model.pulse.focus += 1
			return
		}
		if model.media.isEmpty, model.sight.kind != "html" || model.mode != "preview" {
			model.noting = true
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.model.pulse.focus += 1 }
			return
		}
		picked = [:]
		model.palette = "comment"
		model.query = ""
	}

	func post(_ path: String, _ text: String) -> Bool {
		let fd = socket(AF_UNIX, SOCK_STREAM, 0)
		guard fd >= 0 else { return false }
		defer { close(fd) }
		var address = sockaddr_un()
		address.sun_family = sa_family_t(AF_UNIX)
		let bytes = Array(path.utf8)
		guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return false }
		withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
		let joined = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
		guard joined == 0 else { return false }
		let line = Array((text.replacingOccurrences(of: "\n", with: " ⏎ ") + "\n").utf8)
		return write(fd, line, line.count) == line.count
	}

	func comment(_ text: String) {
		if model.reviewing {
			model.pulse.draft = text
			return
		}
		let path = model.file
		if picked.isEmpty, pad.path == path {
			let spot = pad.spot()
			let from = pad.span(spot.line)
			let to = pad.span(spot.end)
			pad.asked.append(NSRange(location: from.location, length: to.location + to.length - from.location))
			pad.needsDisplay = true
		}
		if !picked.isEmpty {
			let line = picked["line"] as? Int ?? 0
			let files = picked["files"] as? [String] ?? []
			var message = "Comment from Slyed on the preview of \(path)" + (line > 0 ? ":\(line)" : "") + ", on the element " + (picked["trail"] as? String ?? "") + ". " + text + "\nElement:\n" + (picked["html"] as? String ?? "")
			if !files.isEmpty {
				message += "\nFiles the preview is built from:\n" + files.joined(separator: "\n")
			}
			message += "\nChange only that element, in this file or in the files it is built from."
			picked = [:]
			hand(path, message, "preview")
			return
		}
		do {
			let spot = self.pad.spot()
			let from = spot.line
			let to = spot.end
			let dir = (path as NSString).deletingLastPathComponent
			DispatchQueue.global(qos: .userInitiated).async {
				var hunk = ""
				var keep = false
				for line in String(decoding: git(dir, ["diff", "-U0", "HEAD", "--", path]).out, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false) {
					if line.hasPrefix("@@") {
						let plus = line.split(separator: " ").first { $0.hasPrefix("+") }?.dropFirst().split(separator: ",") ?? []
						let start = Int(plus.first ?? "") ?? 0
						let count = plus.count > 1 ? Int(plus[1]) ?? 1 : 1
						keep = start <= to && start + max(count, 1) > from
					}
					if keep {
						hunk += line + "\n"
					}
				}
				var message = "Comment from Slyed on \(path):\(from)" + (to > from ? "-\(to)" : "") + ". " + text + "\nCode at that spot:\n" + (spot.text)
				if !hunk.isEmpty {
					message += "\nUncommitted change there:\n" + hunk
				}
				message += "\nChange only this spot."
				let whole = message
				DispatchQueue.main.async { self.hand(path, whole, String(from)) }
			}
		}
	}

	func hand(_ path: String, _ message: String, _ spot: String) {
		slyedapp.copy(message)
		let agent = model.tick.agents.first { $0.files.contains(path) } ?? model.tick.agents.first { !$0.dir.isEmpty && path.hasPrefix($0.dir + "/") }
		guard let agent, !agent.socket.isEmpty else {
			model.status = "no agent on this file, comment copied"
			return
		}
		model.status = post(agent.socket, message) ? "comment sent to " + agent.name : "not sent to " + agent.name + ", comment copied"
		note("comments.log", agent.name + " " + path + ":" + spot)
	}

	@objc func goOrder(_ sender: Any?) {
		model.palette = "order"
		model.query = ""
		model.pointed = ""
	}

	@objc func goLine(_ sender: Any?) {
		model.palette = "line"
		model.query = ""
	}

	@objc func goRecent(_ sender: Any?) {
		model.palette = "recent"
		model.query = ""
	}

	@objc func goFile(_ sender: Any?) {
		model.palette = "files"
		model.query = ""
		loadPool()
	}

	func loadPool() {
		let root = model.root
		let top = self.top
		DispatchQueue.global().async {
			var pool: [String] = []
			if !top.isEmpty {
				pool = String(decoding: git(top, ["ls-files", "-co", "--exclude-standard", "-z"]).out, as: UTF8.self).split(separator: "\0").prefix(40000).map { top + "/" + $0 }
			} else if let walk = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
				for case let url as URL in walk {
					if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
						pool.append(url.path)
					}
					if pool.count >= 40000 { break }
				}
			}
			self.index.put(top.isEmpty ? root : top, pool)
			DispatchQueue.main.async {
				self.model.search()
			}
		}
	}

	func stream() {
		guard !streaming, model.boardOpen, win == nil || model.seen else { return }
		streaming = true
		let agents = model.tick.agents
		let lens = model.hidden.contains("chat") || model.drawing ? "" : model.graph ? "orbit" : "row"
		let known = lens == lensed ? streamed : [:]
		let start = primaries
		let wired = worktrees
		let listedTrees = self.listedTrees
		let tracedRepos = self.tracedRepos
		let due = Date().timeIntervalSince(listed) > 30
		let tracing = lens == "orbit" && Date().timeIntervalSince(traced) > 4
		let root = model.root
		let seen = boarded
		let shown = (cards: model.live.cards, focus: model.live.focus)
		reader.async {
			let fm = FileManager.default
			func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
			var tops = start
			var repos: [String] = []
			for dir in [root] + agents.map(\.dir) where !dir.isEmpty {
				if tops[dir] == nil {
					let common = trim(String(decoding: git(dir, ["rev-parse", "--path-format=absolute", "--git-common-dir"]).out, as: UTF8.self))
					tops[dir] = common.hasSuffix("/.git") ? String(common.dropLast(5)) : ""
				}
				if let top = tops[dir], !top.isEmpty, !repos.contains(top) {
					repos.append(top)
				}
			}
			var worktrees = due ? [:] : wired
			var listedNow = listedTrees
			for repo in due ? repos : [] {
				let key = Consent.stamp(repo)
				if let kept = listedTrees[repo], !key.isEmpty, kept.key == key {
					worktrees.merge(kept.trees) { _, new in new }
					continue
				}
				var path = ""
				var found: [String: String] = [:]
				for line in String(decoding: git(repo, ["worktree", "list", "--porcelain"]).out, as: UTF8.self).split(separator: "\n") {
					if line.hasPrefix("worktree ") {
						path = String(line.dropFirst(9))
					}
					if line.hasPrefix("branch refs/heads/"), path != repo {
						found[path] = String(line.dropFirst(18))
					}
				}
				listedNow[repo] = (key, found)
				worktrees.merge(found) { _, new in new }
			}
			var fresh: [String: (Int, Feed)] = [:]
			var feeds: [Feed] = []
			for agent in agents {
				for log in agent.logs {
					let size = ((try? fm.attributesOfItem(atPath: log)[.size]) as? NSNumber)?.intValue ?? 0
					let main = log == agent.logs.first
					var meta: [String: Any] = [:]
					if !main, let data = fm.contents(atPath: String(log.dropLast(6)) + ".meta.json") {
						meta = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
					}
					var lines: [String] = []
					var touches: [Touch?] = []
					var asked: [String] = []
					var trees: Set<String> = []
					var used = ""
					var files: [String] = []
					var tools: [String: Int] = [:]
					var read = 0
					if let hit = known[log], hit.0 <= size {
						read = hit.0
						used = hit.1.model
						lines = hit.1.lines
						touches = hit.1.touches
						asked = hit.1.questions
						trees = hit.1.trees
						files = hit.1.files
						tools = hit.1.tools
					}
					if size > read, let handle = FileHandle(forReadingAtPath: log) {
						let begin = read == 0 ? max(0, size - 300000) : max(read, size - 2000000)
						handle.seek(toFileOffset: UInt64(begin))
						let data = handle.readDataToEndOfFile()
						handle.closeFile()
						let cut = data.lastIndex(of: 10).map { $0 + 1 } ?? 0
						let text = String(decoding: data.prefix(cut), as: UTF8.self)
						read = begin + cut
						for (path, branch) in worktrees where text.contains(path + "/") || text.contains(path + " ") || text.contains(path + "\"") {
							trees.insert(branch)
						}
						for line in text.split(separator: "\n") where line.contains("\"type\":\"assistant\"") {
							guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
							if let branch = entry["gitBranch"] as? String, !branch.isEmpty {
								trees.insert(branch)
							}
							if let named = (entry["message"] as? [String: Any])?["model"] as? String, !named.hasPrefix("<") {
								used = named
							}
							for block in ((entry["message"] as? [String: Any])?["content"] as? [[String: Any]]) ?? [] {
								if block["type"] as? String == "text", let said = block["text"] as? String {
									let first = said.split(separator: "\n").map { trim(String($0)) }.first { !$0.isEmpty } ?? ""
									if lens != "", !first.isEmpty {
										lines.append("› " + first.prefix(300))
										touches.append(nil)
									}
									asked = said.matches(of: #/(?m)^(Q\d+)[,:.]?\s*(.*)$/#).map { String($0.1) + " " + String($0.2) }
								}
								if block["type"] as? String == "tool_use", let tool = block["name"] as? String {
									let input = block["input"] as? [String: Any] ?? [:]
									let subject = ["file_path", "notebook_path", "command", "pattern", "description", "url", "query", "prompt", "skill"].lazy.compactMap { input[$0] as? String }.first ?? ""
									let shown = subject.hasPrefix("/") && !subject.contains(" ") ? (subject as NSString).lastPathComponent : subject.split(separator: "\n").first.map(String.init) ?? ""
									if lens != "" {
										lines.append(tool + " " + shown.prefix(300))
										touches.append(lens == "row" ? Touch.make(tool, input) : nil)
									}
									if lens == "orbit" {
										tools[tool == "Skill" ? "Skill " + subject : tool, default: 0] += 1
									}
									if lens != "", ["Read", "Edit", "MultiEdit", "Write", "NotebookEdit"].contains(tool), subject.hasPrefix("/") {
										let act = tool == "Read" ? "reads" : tool == "Write" ? "writes" : "edits"
										let held = files.first { $0.hasSuffix("\t" + subject) }?.components(separatedBy: "\t")[0] ?? "reads"
										files.removeAll { $0.hasSuffix("\t" + subject) }
										files.append((act == "reads" ? held : act) + "\t" + subject)
									}
								}
							}
						}
						lines = Array(lines.suffix(40))
						touches = Array(touches.suffix(40))
						files = Array(files.suffix(60))
					}
					let feed = Feed(id: log, group: agent.sid, name: main ? agent.name : meta["agentType"] as? String ?? "agent", detail: main ? agent.status : meta["description"] as? String ?? "", model: used.isEmpty ? meta["model"] as? String ?? "" : used,
						busy: main ? agent.status == "busy" : meta["finished"] as? Bool != true, lines: lines, touches: touches, questions: main ? agent.questions.map { $0.replacingOccurrences(of: "\t", with: " ") } : asked, trees: trees, files: files, tools: tools)
					fresh[log] = (read, feed)
					feeds.append(feed)
				}
			}
			var cards: [Card] = []
			var focus: [String: String] = [:]
			var signs: [String: String] = [:]
			let stamp = ISO8601DateFormatter()
			for repo in repos {
				signs[repo] = taskSign(repo)
				if signs[repo] == seen[repo] {
					cards += shown.cards.filter { $0.repo == repo }
					focus[repo] = shown.focus[repo]
					continue
				}
				for task in taskRows(repo, ["title", "type", "domain", "status", "tree", "session", "updated_at"]) {
					let number = task["id"] ?? ""
					let updated = stamp.date(from: task["updated_at"] ?? "") ?? .distantPast
					cards.append(Card(id: repo + "#" + number, repo: repo, number: number, title: task["title"] ?? "", kind: task["type"] ?? "", domain: task["domain"] ?? "", status: task["status"].flatMap { $0.isEmpty ? nil : $0 } ?? "draft",
						tree: task["tree"] ?? "", session: task["session"] ?? "", updated: updated, questions: Int(task["asked"] ?? "") ?? 0))
				}
				focus[repo] = taskFocus(repo)
			}
			cards.sort { $0.updated > $1.updated }
			var commits: [Commit] = []
			let ago = RelativeDateTimeFormatter()
			ago.unitsStyle = .abbreviated
			var tracedNow = tracedRepos
			for repo in tracing ? repos : [] {
				let key = Consent.stamp(repo)
				if let kept = tracedRepos[repo], !key.isEmpty, kept.key == key {
					commits += kept.commits.map { Commit(id: $0.id, subject: $0.subject, who: $0.who, when: ago.localizedString(for: Date(timeIntervalSince1970: $0.at), relativeTo: Date()), repo: $0.repo, refs: $0.refs, files: $0.files, at: $0.at) }
					continue
				}
				var read: [Commit] = []
				let out = String(decoding: git(repo, ["log", "--all", "--source", "-n", "48", "--format=%x1e%h%x1f%s%x1f%an%x1f%ct%x1f%S%x1f%D", "--name-only"]).out, as: UTF8.self)
				for record in out.split(separator: "\u{1e}") {
					let lines = record.split(separator: "\n").map(String.init)
					guard let head = lines.first else { continue }
					let parts = head.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
					guard parts.count == 6 else { continue }
					let at = Double(parts[3]) ?? 0
					read.append(Commit(id: parts[0], subject: parts[1], who: parts[2], when: ago.localizedString(for: Date(timeIntervalSince1970: at), relativeTo: Date()),
						repo: repo, refs: parts[4] + ", " + parts[5], files: lines.dropFirst().filter { !$0.isEmpty }, at: at))
				}
				tracedNow[repo] = (key, read)
				commits += read
			}
			commits.sort { $0.at > $1.at }
			DispatchQueue.main.async {
				self.streaming = false
				guard self.model.boardOpen else { return }
				self.streamed = fresh
				self.lensed = lens
				self.boarded = signs
				self.primaries = tops
				if due {
					self.worktrees = worktrees
					self.listed = Date()
					self.listedTrees = listedNow
				}
				if tracing {
					self.traced = Date()
					self.tracedRepos = tracedNow
					if self.model.live.commits != commits {
						self.model.live.commits = commits
					}
				}
				let before = Dictionary(self.model.live.cards.map { ($0.id, $0.status) }) { first, _ in first }
				let watched = Set(self.model.live.repos)
				var moves = self.model.live.moves
				if before.isEmpty, moves.isEmpty {
					moves = cards.prefix(16).map { Move(id: $0.id + "\n" + $0.status, card: $0.id, number: $0.number, title: $0.title, domain: $0.domain, from: "", to: $0.status, at: $0.updated) }
				}
				for card in cards where before[card.id] != card.status && (before[card.id] != nil || (!before.isEmpty && watched.contains(card.repo))) {
					moves.insert(Move(id: card.id + "\n" + card.status + "\n\(Date().timeIntervalSince1970)", card: card.id, number: card.number, title: card.title, domain: card.domain, from: before[card.id] ?? "", to: card.status, at: Date()), at: 0)
					if before[card.id] != nil, self.model.set["sounds"] as? Bool != false {
						Pling.play(card.status)
					}
				}
				moves = Array(moves.sorted { $0.at > $1.at }.prefix(40))
				if self.model.live.moves != moves {
					self.model.live.moves = moves
				}
				if self.model.live.cards != cards {
					self.model.live.cards = cards
				}
				if self.model.live.feeds != feeds {
					self.model.live.feeds = feeds
				}
				if self.model.live.focus != focus {
					self.model.live.focus = focus
				}
				if self.model.live.repos != repos {
					self.model.live.repos = repos
				}
				let trees = Dictionary(self.worktrees.map { ($0.value, $0.key) }) { first, _ in first }
				if self.model.live.trees != trees {
					self.model.live.trees = trees
				}
			}
		}
	}

	func tidyAgents() {
		func quiet(_ agent: Agent) -> Bool {
			agent.status == "idle" && agent.questions.isEmpty && agent.logs.count <= 1
		}
		let idle = model.tick.agents.filter(quiet)
		guard !idle.isEmpty else {
			model.status = "no session is idle without a question or a subagent"
			return
		}
		let alert = NSAlert()
		alert.messageText = idle.count == 1 ? "End this idle session?" : "End these \(idle.count) idle sessions?"
		alert.informativeText = "Each is sent a terminate signal. A session that works, waits on a question or runs a subagent is kept.\n\n" + idle.map { $0.name + ", " + model.short($0.dir) }.joined(separator: "\n")
		alert.addButton(withTitle: "End")
		alert.addButton(withTitle: "Cancel")
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		let ending = model.tick.agents.filter { agent in quiet(agent) && idle.contains { $0.id == agent.id } }
		for agent in ending {
			kill(pid_t(agent.id), SIGTERM)
		}
		model.status = "ended \(ending.count) idle " + (ending.count == 1 ? "session" : "sessions")
		DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.watch() }
	}

	func watch() {
		guard win == nil || win.isVisible else { return }
		let open = model.file
		if !open.isEmpty, open == pad.path, model.media.isEmpty, model.step < 0, model.comparing.isEmpty, model.proposal.isEmpty {
			let seen = disked
			DispatchQueue.global(qos: .utility).async {
				let when = self.stamp(open)
				guard when != seen, when != .distantPast else { return }
				let text = self.decode(open)
				DispatchQueue.main.async {
					guard open == self.model.file, open == self.pad.path, self.disked == seen else { return }
					let name = (open as NSString).lastPathComponent
					if text == self.pad.string {
						self.disked = when
					} else if self.model.dirty.contains(open) {
						self.model.status = name + " changed on disk, your unsaved edits are kept"
					} else {
						self.disked = when
						self.model.status = name + " changed on disk and was read again"
						self.reread(open, false)
					}
				}
			}
		}
		let home = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude"
		let known = parsed
		let held = scans
		let found = located
		let read = planned
		DispatchQueue.global().async {
			let fm = FileManager.default
			var agents: [Agent] = []
			var fresh: [Int: (String, Agent)] = [:]
			var scans: [String: Scan] = [:]
			var located: [String: String] = [:]
			let pattern = try? NSRegularExpression(pattern: "\"name\":\"(Read|Edit|Write|MultiEdit|NotebookEdit)\",\"input\":\\{\"(?:file_path|notebook_path)\":\"([^\"\\\\]+)\"")
			func scan(_ log: String, _ main: Bool) -> Scan {
				var scan = held[log] ?? Scan()
				guard let handle = FileHandle(forReadingAtPath: log) else { return scan }
				let size = Int(handle.seekToEndOfFile())
				if size < scan.read {
					scan = Scan()
				}
				let begin = scan.read > 0 ? scan.read : max(0, size - (main ? 900000 : 500000))
				guard size > begin else {
					handle.closeFile()
					return scan
				}
				handle.seek(toFileOffset: UInt64(begin))
				let data = handle.readDataToEndOfFile()
				handle.closeFile()
				let cut = data.lastIndex(of: 10).map { $0 - data.startIndex + 1 } ?? 0
				scan.read = begin + cut
				let text = String(decoding: data.prefix(cut), as: UTF8.self)
				if main {
					for line in text.split(separator: "\n") where line.contains("\"type\":\"assistant\"") || line.contains("\"type\":\"user\"") {
						guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let role = entry["type"] as? String else { continue }
						let message = (entry["message"] as? [String: Any])?["content"]
						let content = message as? [[String: Any]] ?? []
						if role == "user" {
							let said = (message as? String ?? content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: " ")).lowercased()
							guard !said.isEmpty, !said.hasPrefix("<") else { continue }
							scan.open.removeAll { said.firstMatch(of: try! Regex("\\b" + $0.0.lowercased() + "\\b")) != nil }
							continue
						}
						guard role == "assistant" else { continue }
						var parts: [String] = []
						for block in content {
							if let text = block["text"] as? String, block["type"] as? String == "text" {
								parts.append(text)
							}
							for question in (block["input"] as? [String: Any])?["questions"] as? [[String: Any]] ?? [] {
								let options = (question["options"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String }
								parts.append((question["question"] as? String ?? "") + (options.isEmpty ? "" : "\n- " + options.joined(separator: "\n- ")))
							}
						}
						guard !parts.isEmpty else { continue }
						let said = parts.joined(separator: "\n\n")
						scan.last = String(said.suffix(4000))
						for asked in said.matches(of: #/(?m)^(Q\d+)[,:.]?\s*(.*)$/#) {
							scan.open.removeAll { $0.0 == String(asked.1) }
							scan.open.append((String(asked.1), String(asked.2)))
						}
					}
				}
				for match in pattern?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
					guard let range = Range(match.range(at: 2), in: text), let tool = Range(match.range(at: 1), in: text) else { continue }
					let path = String(text[range])
					scan.touched.removeAll { $0.0 == path }
					scan.touched.insert((path, text[tool] == "Read" ? "reads" : text[tool] == "Write" ? "writes" : "edits"), at: 0)
				}
				scan.touched = Array(scan.touched.prefix(40))
				return scan
			}
			for name in ((try? fm.contentsOfDirectory(atPath: home + "/sessions")) ?? []).sorted() where name.hasSuffix(".json") {
				guard let data = fm.contents(atPath: home + "/sessions/" + name),
					let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
					let pid = manifest["pid"] as? Int, kill(pid_t(pid), 0) == 0,
					let id = manifest["sessionId"] as? String else { continue }
				let dir = manifest["cwd"] as? String ?? ""
				let since = (manifest["statusUpdatedAt"] as? Double ?? manifest["updatedAt"] as? Double ?? 0) / 1000
				var logs: [String] = []
				var base = found[id].flatMap { fm.fileExists(atPath: $0 + ".jsonl") ? $0 : nil }
				if base == nil {
					base = ((try? fm.contentsOfDirectory(atPath: home + "/projects")) ?? []).lazy.map { home + "/projects/" + $0 + "/" + id }.first { fm.fileExists(atPath: $0 + ".jsonl") }
				}
				if let base {
					located[id] = base
					logs.append(base + ".jsonl")
					for sub in (try? fm.contentsOfDirectory(atPath: base + "/subagents")) ?? [] where sub.hasSuffix(".jsonl") {
						let path = base + "/subagents/" + sub
						let changed = (try? fm.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
						if Date().timeIntervalSince(changed) < 900 {
							logs.append(path)
						}
					}
				}
				let stamp = logs.map { $0 + ":" + String(((try? fm.attributesOfItem(atPath: $0)[.size]) as? NSNumber)?.intValue ?? 0) }.joined(separator: "|")
				if let hit = known[pid], hit.0 == stamp {
					let old = hit.1
					let agent = Agent(id: pid, name: manifest["name"] as? String ?? (dir as NSString).lastPathComponent, dir: dir, status: manifest["status"] as? String ?? "idle", files: old.files, acts: old.acts, socket: old.socket, last: old.last, questions: old.questions, sid: id, logs: logs, since: since, check: old.check)
					agents.append(agent)
					fresh[pid] = (stamp, agent)
					for log in logs {
						scans[log] = held[log]
					}
					continue
				}
				var files: [String] = []
				var acts: [String: String] = [:]
				for (at, log) in logs.enumerated() {
					let done = scan(log, at == 0)
					scans[log] = done
					for (path, act) in done.touched where files.count < 6 && !files.contains(path) && fm.fileExists(atPath: path) {
						files.append(path)
						acts[path] = act
					}
				}
				let main = logs.first.flatMap { scans[$0] } ?? Scan()
				agents.append(Agent(id: pid, name: manifest["name"] as? String ?? (dir as NSString).lastPathComponent, dir: dir, status: manifest["status"] as? String ?? "idle", files: files, acts: acts, socket: manifest["messagingSocketPath"] as? String ?? "", last: main.last, questions: main.open.map { $0.0 + "\t" + $0.1 }, sid: id, logs: logs, since: since, check: logs.first.flatMap { Agents.check($0) }))
				if let made = agents.last {
					fresh[pid] = (stamp, made)
				}
			}
			var waiting: [Waiting] = []
			var planned: [String: (Int, String, Waiting?)] = [:]
			var listed: [[String]] = []
			each("SELECT id, rev, title, session, (SELECT count(*) FROM review_changes c WHERE c.review_id = r.id AND c.status = 'pending'), coalesce((SELECT path FROM review_changes c WHERE c.review_id = r.id ORDER BY n LIMIT 1), '') FROM reviews r WHERE kind = 'plan' AND state IN ('open', 'revising') ORDER BY id DESC LIMIT 60") { listed.append($0) }
			for row in listed.reversed() {
				let path = row[0]
				let changed = Int(row[1]) ?? 0
				var entry = read[path].flatMap { $0.0 == changed ? $0 : nil }
				if entry == nil {
					let pending = Int(row[4]) ?? 0
					var repo = row[5] as NSString
					while pending > 0, repo.length > 1, !fm.fileExists(atPath: repo.appendingPathComponent(".git")) {
						repo = repo.deletingLastPathComponent as NSString
					}
					entry = (changed, row[3], pending > 0 ? Waiting(id: path, title: row[2].isEmpty ? "review " + path : row[2], pending: pending, agent: "", repo: repo.length > 1 ? repo.lastPathComponent : "") : nil)
				}
				guard let entry else { continue }
				planned[path] = entry
				if let ready = entry.2, let holder = agents.first(where: { $0.sid == entry.1 }) {
					waiting.append(Waiting(id: ready.id, title: ready.title, pending: ready.pending, agent: holder.name, repo: ready.repo))
				}
			}
			var meters: [Meter] = []
			var account = ""
			func tone(_ pct: Double) -> Color { pct >= 90 ? Ink.bad : pct >= 70 ? Ink.warn : Ink.good }
			var fed = ""
			each("SELECT body FROM feeds WHERE name = 'state'") { fed = $0[0] }
			if let state = try? JSONSerialization.jsonObject(with: Data(fed.utf8)) as? [String: Any] {
				let checks = (state["resources"] as? [String: Any])?["check"] as? [[String: Any]] ?? []
				for name in ["cpu", "mem"] {
					if let check = checks.first(where: { $0["name"] as? String == name }), let value = check["value"] as? Double {
						meters.append(Meter(id: name, value: "\(Int(value))", part: value / 100, color: tone(value * 90 / max(1, check["limit"] as? Double ?? 100))))
					}
				}
				if let active = (state["accounts"] as? [[String: Any]] ?? []).first(where: { $0["active"] as? Bool == true }) {
					account = (active["name"] as? String ?? "") + ((active["email"] as? String).map { " · " + $0 } ?? "")
					for (label, key) in [("5h", "five"), ("7d", "seven"), ("fable", "fable")] {
						if let pct = (active[key] as? [String: Any])?["pct"] as? Double {
							meters.append(Meter(id: label, value: "\(Int(pct.rounded()))", part: pct / 100, color: tone(pct)))
						}
					}
				}
			}
			DispatchQueue.main.async {
				let before = Dictionary(self.model.tick.agents.map { ($0.id, $0.state) }) { first, _ in first }
				for agent in agents where agent.state == "blocked" && before[agent.id] != nil && before[agent.id] != "blocked" {
					self.alert(agent.name + " is blocked", agent.why)
				}
				if self.model.tick.agents != agents {
					self.model.tick.agents = agents
				}
				let aside = self.model.tick.aside.filter { sid in agents.contains { $0.sid == sid && $0.status != "busy" } }
				if aside != self.model.tick.aside {
					self.model.tick.aside = aside
				}
				let now = Date().timeIntervalSince1970
				for agent in agents where agent.status == "idle" && agent.since > 0 && !agent.socket.isEmpty && !aside.contains(agent.sid) {
					let last = max(agent.since, agent.check?.asked ?? 0, self.inquired[agent.sid] ?? 0)
					if now - last > self.patience * 60, self.post(agent.socket, Agents.asking) {
						self.inquired[agent.sid] = now
					}
				}
				self.parsed = fresh
				self.scans = scans
				self.located = located
				self.planned = planned
				if self.seeking {
					self.seeking = false
					let edited = agents.flatMap { agent in agent.files.filter { agent.acts[$0] != "reads" } }
					if let latest = edited.max(by: { self.stamp($0) < self.stamp($1) }) {
						self.show(latest)
					}
				}
				if self.model.tick.meters != meters {
					self.model.tick.meters = meters
				}
				func share(_ id: String) -> Double { (Double(meters.first { $0.id == id }?.value ?? "") ?? 0) / 100 }
				let vitals = "cpu \(Int(share("cpu") * 100))% · memory \(Int(share("mem") * 100))% · \(agents.filter { $0.state == "working" }.count) working, \(agents.filter { $0.state == "blocked" }.count) blocked agents"
				if self.model.sight.vitals != vitals {
					self.model.sight.vitals = vitals
				}
				if self.model.tick.account != account {
					self.model.tick.account = account
				}
				if self.model.waiting != waiting {
					if self.model.set["sounds"] as? Bool != false, waiting.contains(where: { set in !self.model.waiting.contains { $0.id == set.id } }) {
						Pling.play("waiting")
					}
					self.model.waiting = waiting
				}
				if !self.resumed {
					self.resumed = true
					if self.model.plan.isEmpty, self.model.proposal.isEmpty, let first = waiting.first {
						self.load(plan: first.id)
						self.model.status = "\(waiting.count) reviews wait on you, opened the first"
					}
				}
			}
		}
	}

	@objc func openReview(_ sender: Any?) { resume() }
	@objc func nextStep(_ sender: Any?) { walk(true) }
	@objc func previousStep(_ sender: Any?) { walk(false) }
	@objc func acceptStep(_ sender: Any?) { judge(model.hunk, "accepted") }
	@objc func rejectStep(_ sender: Any?) { judge(model.hunk, "rejected") }
	@objc func closeReview(_ sender: Any?) { leave() }

	@objc func flipSides(_ sender: Any?) {
		guard model.step < 0, model.comparing.isEmpty, model.proposal.isEmpty else { return }
		model.sides.toggle()
		if model.sides {
			model.diff = false
		}
		contrast()
	}

	@objc func flip(_ sender: Any?) {
		guard model.step < 0, model.comparing.isEmpty, model.proposal.isEmpty else { return }
		model.diff.toggle()
		if model.diff {
			model.sides = false
		}
		contrast()
	}

	func lsp(_ method: String, _ path: String, _ text: String, _ line: Int, _ character: Int, _ options: Any?, _ reply: @escaping (Any?) -> Void) {
		var answered = false
		let answer: (Any?) -> Void = { result in
			guard !answered else { return }
			answered = true
			reply(result is NSNull ? nil : result)
		}
		servers.with(path, root(for: path)) { server, language in
			guard let server, server.ready else {
				answer(nil)
				return
			}
			server.sync(path, language, text)
			var params: [String: Any] = ["textDocument": ["uri": URL(fileURLWithPath: path).absoluteString], "position": ["line": line, "character": character]]
			if let options {
				params = ["textDocument": params["textDocument"] as Any, "options": options]
			}
			server.request(method, params, answer)
			DispatchQueue.main.asyncAfter(deadline: .now() + 4) { answer(nil) }
		}
	}

	func read() {
		let range = pad.selectedRange()
		let row = pad.line(range.location)
		let cursor = "Ln \(row + 1), Col \(range.location - pad.starts[row] + 1)" + (range.length > 0 ? " · \(range.length) selected" : "")
		let errors = pad.flagged.values.filter { $0 }.count
		var stats = ["\(pad.starts.count) lines", "\((pad.string as NSString).length) chars"] + tally
		if errors > 0 {
			stats.append("\(errors) errors")
		}
		if pad.flagged.count > errors {
			stats.append("\(pad.flagged.count - errors) warnings")
		}
		if model.pulse.stats != stats {
			model.pulse.stats = stats
		}
		if model.pulse.cursor != cursor {
			model.pulse.cursor = cursor
		}
		if !model.sheeted {
			let spot = pad.spot()
			let mark = range.length > 0 ? (pad.path as NSString).lastPathComponent + ":\(spot.line)" + (spot.end > spot.line ? "-\(spot.end)" : "") + " · \(spot.end - spot.line + 1) " + (spot.end == spot.line ? "line" : "lines") : ""
			if model.pulse.mark != mark {
				model.pulse.mark = mark
			}
		}
		select(pad.path, cursor)
	}

	func stage(_ path: String, _ text: String, _ kind: String, _ media: String) {
		let sight = model.sight
		sight.path = path
		sight.text = text
		sight.kind = kind
		sight.media = media
		sight.held = ("", .distantPast, nil)
		sight.zoom = zooms["zoom.preview." + (kind.isEmpty ? media : kind)] ?? 1
		reloading?.cancel()
		if kind == "html" {
			web.pageZoom = sight.zoom
			web.loadHTMLString(text, baseURL: URL(string: "slyed://file" + (((path as NSString).deletingLastPathComponent + "/").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "/")))
		} else if kind == "markdown" {
			web.pageZoom = sight.zoom
			let json = String(decoding: (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8), as: UTF8.self).replacingOccurrences(of: "</", with: "<\\/")
			let assets = "slyed://file" + (pages.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pages)
			let page = "<!doctype html><html><head><meta charset=\"utf-8\"><link rel=\"stylesheet\" href=\"" + assets + "/marblocks.css\"></head><body><div id=\"app\"></div><script src=\"" + assets + "/marblocks.js\"></script><script>marblocks(" + json + ")</script></body></html>"
			web.loadHTMLString(page, baseURL: URL(string: "slyed://file" + (((path as NSString).deletingLastPathComponent + "/").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "/")))
		} else if staged {
			web.loadHTMLString("", baseURL: nil)
		}
		staged = kind == "html" || kind == "markdown"
	}

	func feed(_ text: String) {
		model.sight.text = text
		guard model.sight.kind == "html" || model.sight.kind == "markdown" else { return }
		if model.sight.kind == "markdown" {
			let json = String(decoding: (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8), as: UTF8.self)
			web.evaluateJavaScript("marblocks(" + json + ")")
			return
		}
		reloading?.cancel()
		let path = model.sight.path
		let work = DispatchWorkItem { [unowned self] in
			guard self.model.sight.path == path else { return }
			self.web.loadHTMLString(text, baseURL: URL(string: "slyed://file" + (((path as NSString).deletingLastPathComponent + "/").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "/")))
		}
		reloading = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
	}

	func begin() {
		ready = true
		first.forEach { show($0) }
		first = []
		if !firstPlan.isEmpty {
			load(plan: firstPlan)
			firstPlan = ""
		}
		if let (left, right) = firstPair {
			compare(left, right)
			firstPair = nil
		}
		if model.root.isEmpty {
			model.root = model.roots.last ?? NSHomeDirectory()
			refresh()
		}
		tune()
		loadRemote()
		store("", "")
	}

	func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
		replyHandler(nil, nil)
		if message.name == "slides" {
			if let body = message.body as? [String: Any] { slidesMessage(body) }
			return
		}
		if message.frameInfo.isMainFrame, model.sight.kind == "markdown", !model.reviewing, let text = (message.body as? [String: Any])?["markdown"] as? String {
			let whole = NSRange(location: 0, length: (pad.string as NSString).length)
			if text != pad.string, pad.shouldChangeText(in: whole, replacementString: text) {
				pad.textStorage?.replaceCharacters(in: whole, with: text)
				pad.didChangeText()
			}
			return
		}
		guard message.frameInfo.isMainFrame, model.sight.kind == "html", !model.reviewing, let body = message.body as? [String: Any], let found = body["picked"] as? [String: Any] else { return }
		let source = pad.string
		let id = found["id"] as? String ?? ""
		let text = found["text"] as? String ?? ""
		var hit = id.isEmpty ? nil : source.range(of: "id=\"" + id + "\"")
		var size = min(40, text.count)
		while hit == nil, size >= 3 {
			hit = source.range(of: String(text.prefix(size)))
			size /= 2
		}
		let files = (found["files"] as? [String] ?? []).filter { $0.hasPrefix("slyed://file/") }.compactMap { URL(string: $0)?.path }
		picked = ["trail": found["trail"] as? String ?? "", "text": text, "html": found["html"] as? String ?? "", "files": files, "line": hit.map { source[..<$0.lowerBound].components(separatedBy: "\n").count } ?? 0]
		model.palette = "comment"
		model.query = ""
	}

	func surface() {
		guard win != nil else { return }
		NSApp.setActivationPolicy(.regular)
		win.makeKeyAndOrderFront(nil)
		NSApp.activate(ignoringOtherApps: true)
	}

	func windowWillClose(_ notification: Notification) {
		NSApp.setActivationPolicy(.accessory)
		model.seen = false
	}

	func windowDidChangeOcclusionState(_ notification: Notification) {
		let seen = win.occlusionState.contains(.visible) && win.isVisible
		if model.seen != seen {
			model.seen = seen
		}
		if seen {
			watch()
		}
	}

	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
		let why = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: kAEQuitReason)?.enumCodeValue ?? 0
		if ending || [kAELogOut, kAEReallyLogOut, kAEShowRestartDialog, kAEShowShutdownDialog].contains(why) {
			return .terminateNow
		}
		win?.close()
		return .terminateCancel
	}

	func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
		surface()
		return true
	}

	func application(_ application: NSApplication, open urls: [URL]) {
		for url in urls where url.scheme == "slycbar" {
			quiet = true
			if url.host == "reload" {
				WidgetCenter.shared.reloadAllTimelines()
			} else {
				tell("tray\tshow")
			}
		}
		guard urls.contains(where: { $0.scheme != "slycbar" }) else { return }
		for url in urls where url.scheme == "slyed" {
			let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
			if url.host == "review", let plan = items.first(where: { $0.name == "plan" })?.value {
				if ready {
					load(plan: plan)
				} else {
					firstPlan = plan
				}
				continue
			}
			if url.host == "board" {
				let project = items.first(where: { $0.name == "project" })?.value ?? ""
				model.projects = project.isEmpty ? [] : [project]
				if !model.boardOpen { model.board() }
				continue
			}
			if url.host == "memory" {
				model.recall.store = items.first(where: { $0.name == "store" })?.value ?? ""
				model.recall.session = nil
				model.recall.project = nil
				model.recall.open.insert(model.recall.store)
				model.memoryOpen = false
				memoryPanel(nil)
				continue
			}
			if url.host == "compare", let left = items.first(where: { $0.name == "a" })?.value, let right = items.first(where: { $0.name == "b" })?.value {
				if ready {
					compare(left, right)
				} else {
					firstPair = (left, right)
				}
				continue
			}
			guard let path = items.first(where: { $0.name == "path" })?.value else { continue }
			pending = items.first(where: { $0.name == "line" })?.value.flatMap { Int($0) }
			pendingEnd = items.first(where: { $0.name == "end" })?.value.flatMap { Int($0) }
			if ready {
				show(path)
			} else {
				first.append(path)
			}
		}
		let paths = urls.filter { $0.isFileURL }.map { $0.path }
		if ready {
			paths.forEach { show($0) }
		} else {
			first += paths
		}
		surface()
	}

	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

	func windowDidBecomeKey(_ notification: Notification) {
		repos = [:]
		refresh()
		if model.screen == "git" {
			reloadGit()
		}
	}

	var target: String {
		var folder: ObjCBool = false
		let chosen = model.selected.isEmpty ? model.root : model.selected
		return FileManager.default.fileExists(atPath: chosen, isDirectory: &folder) && folder.boolValue ? chosen : (chosen as NSString).deletingLastPathComponent
	}

	@objc func newFile(_ sender: Any?) { model.make(target, false) }
	@objc func newFolder(_ sender: Any?) { model.make(target, true) }

	@objc func openProject(_ sender: Any?) {
		let panel = NSOpenPanel()
		panel.canChooseDirectories = true
		panel.canChooseFiles = false
		panel.canCreateDirectories = true
		panel.prompt = "Open"
		if panel.runModal() == .OK, let url = panel.url {
			show(url.path)
		}
	}

	@objc func closeProject(_ sender: Any?) {
		model.drop(model.root)
		if let next = model.roots.last {
			show(next)
		}
	}

	@objc func openPath(_ sender: NSMenuItem) {
		if let path = sender.representedObject as? String {
			show(path)
		}
	}

	@objc func saveAll(_ sender: Any?) {
		for path in model.dirty where path != model.file && path != model.beside {
			guard let text = drafts[path] else { continue }
			do {
				try text.write(toFile: path, atomically: true, encoding: .utf8)
			} catch {
				model.status = "not saved: " + error.localizedDescription
				return
			}
			model.dirty.remove(path)
			drafts[path] = nil
		}
		let was = active
		if model.dirty.contains(model.beside) {
			active = aside
			save(nil)
		}
		if model.dirty.contains(model.file) {
			active = pad
			save(nil)
		}
		active = was
		win.isDocumentEdited = !model.dirty.isEmpty
	}

	@objc func sidebar(_ sender: Any?) {
		withAnimation(.easeOut(duration: 0.2)) { model.bare.toggle() }
		store("bare", model.bare ? "true" : "false")
	}

	@objc func fullScreen(_ sender: Any?) { model.fill() }
	@objc func boardPanel(_ sender: Any?) { model.board() }
	@objc func graphPanel(_ sender: Any?) { model.graph(model.home(model.file.isEmpty ? model.root : model.file)) }
	@objc func inspectPanel(_ sender: Any?) { model.inspect(model.file) }
	@objc func warpPage(_ sender: Any?) { model.warp() }
	@objc func impactPage(_ sender: Any?) { model.impact() }
	@objc func closeSide(_ sender: Any?) { unbeside() }

	@objc func sideBySide(_ sender: Any?) {
		var folder: ObjCBool = false
		let chosen = model.selected
		if !chosen.isEmpty, chosen != model.file, FileManager.default.fileExists(atPath: chosen, isDirectory: &folder), !folder.boolValue {
			beside(chosen)
			return
		}
		let panel = NSOpenPanel()
		panel.canChooseDirectories = false
		panel.canChooseFiles = true
		panel.showsHiddenFiles = true
		if panel.runModal() == .OK, let url = panel.url {
			beside(url.path)
		}
	}

	@objc func answer(_ sender: NSMenuItem) {
		if sender.tag == 2 {
			ask(model.pulse.draft)
			model.pulse.draft = ""
			return
		}
		let verdict = sender.tag == 1 ? "rejected" : "accepted"
		if model.reviewing {
			judge(model.hunk, verdict)
		} else if model.questioning {
			judge(model.question, verdict)
		} else if model.screen == "changelog" {
			judgeLine(verdict)
		} else if model.screen == "scout" {
			judgeScout(sender.tag == 1 ? "dropped" : "look")
		} else if model.screen == "design", model.studio.part != "spec", model.studio.opened == 0 {
			judgeDesign(verdict)
		}
	}

	func page(_ name: String, _ text: String) {
		DispatchQueue.global(qos: .userInitiated).async {
			try? FileManager.default.createDirectory(atPath: cache, withIntermediateDirectories: true)
			let path = cache + "/" + name
			try? text.write(toFile: path, atomically: true, encoding: .utf8)
			DispatchQueue.main.async { self.show(path, record: true, keep: false) }
		}
	}

	@objc func helpPage(_ sender: Any?) {
		let path = NSHomeDirectory() + "/.slycbar/plugin/skills/slycbar/SKILL.md"
		guard FileManager.default.fileExists(atPath: path) else {
			model.status = "the slycbar plugin is not installed, run slyed install"
			return
		}
		show(path)
	}

	@objc func shortcutsPage(_ sender: Any?) {
		var lines = ["# Keyboard Shortcuts", "", "Every key of the menu bar, read from the menu itself.", ""]
		func keys(_ item: NSMenuItem) -> String {
			let flags = item.keyEquivalentModifierMask
			let key = item.keyEquivalent == "\r" ? "↩" : item.keyEquivalent == " " ? "Space" : item.keyEquivalent.uppercased()
			return (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "") + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + key
		}
		func list(_ menu: NSMenu) -> [String] {
			if menu.delegate === self {
				menuNeedsUpdate(menu)
			}
			var rows: [String] = []
			for item in menu.items where !item.isSeparatorItem {
				if !item.keyEquivalent.isEmpty {
					rows.append("| " + item.title + " | " + keys(item) + " |")
				}
				if let inner = item.submenu {
					rows += list(inner)
				}
			}
			return rows
		}
		for top in NSApp.mainMenu?.items ?? [] {
			guard let menu = top.submenu else { continue }
			let rows = list(menu)
			if !rows.isEmpty {
				lines += ["## " + menu.title, "", "| Item | Key |", "| --- | --- |"] + rows + [""]
			}
		}
		page("keyboard-shortcuts.md", lines.joined(separator: "\n"))
	}

	@objc func reportPage(_ sender: Any?) {
		model.status = "reading slyed status"
		slybar(["status"]) { code, out in
			guard code == 0, !out.isEmpty else {
				self.model.status = "slyed status did not answer"
				return
			}
			self.page("slybar-status.md", "# slyed status\n\n```\n" + out.trimmingCharacters(in: .whitespacesAndNewlines) + "\n```\n")
		}
	}

	func menuNeedsUpdate(_ menu: NSMenu) {
		if menu.title == "Open Recent" {
			menu.removeAllItems()
			var items: [(String, String)] = model.roots.reversed().map { (model.label($0), $0) }
			if !items.isEmpty, !model.recent.isEmpty {
				items.append(("-", ""))
			}
			items += model.recent.prefix(12).map { (($0 as NSString).lastPathComponent, $0) }
			for (title, path) in items {
				if title == "-" {
					menu.addItem(.separator())
					continue
				}
				let item = menu.addItem(withTitle: title, action: #selector(openPath(_:)), keyEquivalent: "")
				item.representedObject = path
				item.toolTip = model.short(path)
			}
			if items.isEmpty {
				menu.addItem(withTitle: "No Recent Items", action: nil, keyEquivalent: "").isEnabled = false
			}
		} else if menu.title == "Window" {
			for item in menu.items where item.tag == 77 {
				menu.removeItem(item)
			}
			guard !model.roots.isEmpty else { return }
			let divider = NSMenuItem.separator()
			divider.tag = 77
			menu.addItem(divider)
			for (at, path) in model.roots.enumerated() {
				let item = menu.addItem(withTitle: model.label(path), action: #selector(openPath(_:)), keyEquivalent: at < 9 ? String(at + 1) : "")
				item.keyEquivalentModifierMask = [.command, .control]
				item.representedObject = path
				item.toolTip = model.short(path)
				item.state = path == model.root ? .on : .off
				item.tag = 77
			}
		}
	}

	func validateMenuItem(_ item: NSMenuItem) -> Bool {
		guard let action = item.action else { return true }
		let file = !model.file.isEmpty
		let text = file && model.media.isEmpty
		let finding = !model.paged && !model.memoryOpen && file
		let open: [Selector: Bool] = [#selector(boardPanel(_:)): model.boardOpen, #selector(kitPanel(_:)): model.kitOpen, #selector(memoryPanel(_:)): model.memoryOpen, #selector(questionsPanel(_:)): model.questionsOpen,
			#selector(worktreePanel(_:)): model.screen == "git", #selector(gitPanel(_:)): model.screen == "git", #selector(projectPanel(_:)): model.screen == "project", #selector(scoutPanel(_:)): model.screen == "scout", #selector(insightPanel(_:)): model.screen == "insight",
			#selector(changelogPanel(_:)): model.screen == "changelog", #selector(designPanel(_:)): model.screen == "design", #selector(tuning(_:)): model.screen == "settings",
			#selector(graphPanel(_:)): !model.graphed.isEmpty, #selector(inspectPanel(_:)): !model.inspected.isEmpty]
		if let on = open[action] {
			item.state = on ? .on : .off
		}
		switch action {
		case #selector(sidebar(_:)):
			item.title = model.bare ? "Show Sidebar" : "Hide Sidebar"
			return true
		case #selector(fullScreen(_:)):
			item.title = model.full ? "Exit Full Screen" : "Enter Full Screen"
			return true
		case #selector(save(_:)): return file || !model.beside.isEmpty
		case #selector(saveAll(_:)): return !model.dirty.isEmpty
		case #selector(reload(_:)), #selector(reveal(_:)), #selector(copyPath(_:)), #selector(copyRelative(_:)), #selector(sideBySide(_:)), #selector(inspectPanel(_:)), #selector(goLine(_:)), #selector(goComment(_:)), #selector(mention(_:)): return file
		case #selector(copySpot(_:)), #selector(format(_:)), #selector(declaration(_:)), #selector(findServer(_:)): return text
		case #selector(findNext(_:)), #selector(findPrevious(_:)), #selector(replace(_:)): return finding
		case #selector(find(_:)): return finding || model.paged || model.memoryOpen
		case #selector(newFile(_:)), #selector(newFolder(_:)), #selector(resync(_:)), #selector(reindex(_:)), #selector(reindexFull(_:)), #selector(graphPanel(_:)): return !model.root.isEmpty
		case #selector(closeProject(_:)): return model.roots.count > 1
		case #selector(closeSide(_:)): return !model.beside.isEmpty
		case #selector(back(_:)): return model.earlier
		case #selector(forward(_:)): return model.later
		case #selector(flip(_:)), #selector(flipSides(_:)): return file && model.tracked
		case #selector(openReview(_:)): return !model.plan.isEmpty
		case #selector(nextStep(_:)), #selector(previousStep(_:)): return model.reviewing || model.questioning || !model.comparing.isEmpty
		case #selector(acceptStep(_:)), #selector(rejectStep(_:)): return model.reviewing
		case #selector(closeReview(_:)): return !model.plan.isEmpty || !model.comparing.isEmpty
		case #selector(answer(_:)): return item.tag == 2 ? model.reviewing || model.sheeted || model.noting : model.reviewing || model.questioning || ["changelog", "scout", "design"].contains(model.screen)
		default: return true
		}
	}

	func menu() {
		let main = NSMenu()
		@discardableResult
		func add(_ title: String, _ items: [(String, Selector?, String, NSEvent.ModifierFlags)]) -> NSMenu {
			let top = NSMenuItem()
			let menu = NSMenu(title: title)
			for (name, action, key, flags) in items {
				if name == "-" {
					menu.addItem(.separator())
					continue
				}
				let item = menu.addItem(withTitle: name, action: action, keyEquivalent: key)
				item.keyEquivalentModifierMask = flags
			}
			top.submenu = menu
			main.addItem(top)
			return menu
		}
		add("Slyed", [("About Slyed", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", []), ("-", nil, "", []), ("Settings…", #selector(tuning(_:)), ",", .command), ("-", nil, "", []), ("Hide", #selector(NSApplication.hide(_:)), "h", .command), ("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), ("Show All", #selector(NSApplication.unhideAllApplications(_:)), "", []), ("-", nil, "", []), ("Quit", #selector(NSApplication.terminate(_:)), "q", .command)])
		let file = add("File", [("New File…", #selector(newFile(_:)), "n", .command), ("New Folder…", #selector(newFolder(_:)), "n", [.command, .shift]), ("-", nil, "", []),
			("Open…", #selector(pick(_:)), "o", .command), ("Open Recent", nil, "", []), ("Open as a Project…", #selector(openProject(_:)), "o", [.command, .option]), ("Close Project", #selector(closeProject(_:)), "w", [.command, .shift]), ("-", nil, "", []),
			("Save", #selector(save(_:)), "s", .command), ("Save All", #selector(saveAll(_:)), "s", [.command, .option]), ("-", nil, "", []),
			("Reload File from Disk", #selector(reload(_:)), "r", [.command, .option]), ("Resync Project", #selector(resync(_:)), "r", [.command, .control]), ("Reindex Project", #selector(reindex(_:)), "i", [.command, .control]), ("Full Reindex Project", #selector(reindexFull(_:)), "", []), ("Reindex All Projects", #selector(reindexAll(_:)), "", []), ("-", nil, "", []),
			("Reveal in Finder", #selector(reveal(_:)), "j", [.command, .shift]), ("-", nil, "", []),
			("Close", #selector(NSWindow.performClose(_:)), "w", .command)])
		let recent = NSMenu(title: "Open Recent")
		recent.delegate = self
		file.item(withTitle: "Open Recent")?.submenu = recent
		let edit = add("Edit", [("Undo", Selector(("undo:")), "z", .command), ("Redo", Selector(("redo:")), "z", [.command, .shift]), ("-", nil, "", []), ("Cut", #selector(NSText.cut(_:)), "x", .command), ("Copy", #selector(NSText.copy(_:)), "c", .command), ("Paste", #selector(NSText.paste(_:)), "v", .command), ("Select All", #selector(NSText.selectAll(_:)), "a", .command), ("-", nil, "", []),
			("Find…", #selector(find(_:)), "f", .command), ("Find Next", #selector(findNext(_:)), "g", .command), ("Find Previous", #selector(findPrevious(_:)), "g", [.command, .shift]), ("Replace…", #selector(replace(_:)), "f", [.command, .option]), ("-", nil, "", []),
			("Format File", #selector(format(_:)), "l", [.command, .option]), ("-", nil, "", []),
			("Accept", #selector(answer(_:)), "\r", .command), ("Reject", #selector(answer(_:)), "\r", .option), ("Ask", #selector(answer(_:)), "\r", .control), ("-", nil, "", []),
			("Copy Path", #selector(copyPath(_:)), "c", [.command, .option]), ("Copy Relative Path", #selector(copyRelative(_:)), "c", [.command, .option, .shift]), ("Copy Path and Line", #selector(copySpot(_:)), "c", [.command, .option, .control])])
		for (at, title) in ["Accept", "Reject", "Ask"].enumerated() {
			if let item = edit.item(withTitle: title) {
				item.tag = at
				answers.append(item)
			}
		}
		add("Navigate", [("Search Everywhere…", #selector(goSearch(_:)), "k", .command), ("Search Everywhere…", #selector(goSearch(_:)), "k", .control), ("Go to File…", #selector(goFile(_:)), "o", [.command, .shift]), ("Recent Files", #selector(goRecent(_:)), "e", .command), ("Go to Line…", #selector(goLine(_:)), "l", .command), ("-", nil, "", []), ("Back", #selector(back(_:)), "[", .command), ("Forward", #selector(forward(_:)), "]", .command), ("Declaration", #selector(declaration(_:)), "b", .command), ("-", nil, "", []), ("Comment to Agent…", #selector(goComment(_:)), "m", [.command, .shift]), ("Mention to Claude Code", #selector(mention(_:)), "k", [.command, .option]), ("-", nil, "", []), ("Plan an Order…", #selector(goOrder(_:)), "k", [.command, .shift]), ("Plan on Selection…", #selector(goPlan(_:)), "t", [.command, .shift]), ("Plan on Selection…", #selector(goPlan(_:)), "t", [.control, .shift]), ("Find a Language Server", #selector(findServer(_:)), "", [])])
		add("Review", [("Open Review", #selector(openReview(_:)), "r", [.command, .shift]), ("-", nil, "", []),
			("Next", #selector(nextStep(_:)), "]", [.command, .option]), ("Previous", #selector(previousStep(_:)), "[", [.command, .option]), ("-", nil, "", []),
			("Accept Change", #selector(acceptStep(_:)), "y", [.command, .option]), ("Reject Change", #selector(rejectStep(_:)), "n", [.command, .option]), ("-", nil, "", []),
			("Close Review", #selector(closeReview(_:)), "", [])])
		add("View", [("Hide Sidebar", #selector(sidebar(_:)), "s", [.command, .shift]), ("Enter Full Screen", #selector(fullScreen(_:)), "f", [.command, .control]), ("-", nil, "", []),
			("Board", #selector(boardPanel(_:)), "1", .command), ("Questions", #selector(questionsPanel(_:)), "2", .command), ("Worktrees", #selector(worktreePanel(_:)), "3", .command), ("Project Settings", #selector(projectPanel(_:)), "4", .command), ("Inspiration", #selector(scoutPanel(_:)), "5", .command), ("Changelog", #selector(changelogPanel(_:)), "6", .command), ("Designer", #selector(designPanel(_:)), "7", .command), ("Memory", #selector(memoryPanel(_:)), "8", .command), ("Git", #selector(gitPanel(_:)), "9", .command), ("Process", #selector(insightPanel(_:)), "i", .command), ("Desktop Inspector", #selector(inspectDesktop(_:)), "i", [.command, .option]),
			("Project", #selector(kitPanel(_:)), "p", [.command, .shift]), ("Code Graph", #selector(graphPanel(_:)), "g", [.command, .control]), ("Show Architecture", #selector(inspectPanel(_:)), "a", [.command, .control]), ("-", nil, "", []),
			("Inline Diff", #selector(flip(_:)), "d", [.command, .shift]), ("Side by Side Diff", #selector(flipSides(_:)), "d", [.command, .control, .shift]), ("Next Change", #selector(nextStep(_:)), "]", [.command, .control]), ("Previous Change", #selector(previousStep(_:)), "[", [.command, .control]), ("-", nil, "", []),
			("Open Side by Side…", #selector(sideBySide(_:)), "b", [.command, .option]), ("Close Side by Side", #selector(closeSide(_:)), "b", [.command, .option, .control]), ("-", nil, "", []),
			("Zoom In", #selector(zoomIn(_:)), "+", .command), ("Zoom In", #selector(zoomIn(_:)), "=", .command), ("Zoom Out", #selector(zoomOut(_:)), "-", .command), ("Actual Size", #selector(zoomReset(_:)), "0", .command), ("Increase Font Size", #selector(zoomIn(_:)), ".", [.control, .shift]), ("Decrease Font Size", #selector(zoomOut(_:)), ",", [.control, .shift]), ("Reset Font Size", #selector(zoomReset(_:)), "0", [.control, .shift]), ("-", nil, "", []),
			("Warp Through History", #selector(warpPage(_:)), "", []), ("Token Impact", #selector(impactPage(_:)), "", [])])
		let window = add("Window", [("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", .command), ("Zoom", #selector(NSWindow.performZoom(_:)), "", []), ("-", nil, "", []), ("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)), "", [])])
		window.delegate = self
		NSApp.windowsMenu = window
		let help = add("Help", [("Slyed Help", #selector(helpPage(_:)), "?", .command), ("Keyboard Shortcuts", #selector(shortcutsPage(_:)), "/", [.command, .control]), ("Report", #selector(reportPage(_:)), "e", [.command, .control])])
		NSApp.helpMenu = help
		NSApp.mainMenu = main
	}

	func applicationDidFinishLaunching(_ notification: Notification) {
		menu()
		let config = WKWebViewConfiguration()
		config.setURLSchemeHandler(Files(), forURLScheme: "slyed")
		config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "editor")
		config.userContentController.addUserScript(WKUserScript(source: probing, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
		web = WKWebView(frame: .zero, configuration: config)
		web.setValue(false, forKey: "drawsBackground")
		model.ask = { [unowned self] in self.show($0) }
		model.flip = { [unowned self] in self.flip(nil) }
		model.flipSides = { [unowned self] in self.flipSides(nil) }
		model.format = { [unowned self] in self.format(nil) }
		model.depot.act = { [unowned self] in self.gitRun($0) }
		model.depot.load = { [unowned self] in self.reloadGit() }
		model.openGit = { [unowned self] in self.gitPanel(nil) }
		model.choose = { [unowned self] in self.pick(nil) }
		model.changed = { [unowned self] in self.refresh() }
		model.renew = { [unowned self] in self.renew($0) }
		model.reset = { [unowned self] in self.reset($0) }
		model.warp = { [unowned self] in
			let pid = pid_t(library()?.rows("SELECT body FROM feeds WHERE name = 'pid'").first?.text(0) ?? "") ?? 0
			guard pid > 0, kill(pid, 0) == 0 else {
				self.model.status = "slycbar is not running, slycbar install starts it"
				return
			}
			let target = self.model.file.isEmpty ? self.model.root : self.model.file
			guard !self.model.file.isEmpty || !self.top.isEmpty else {
				self.model.status = "nothing to warp, " + self.model.short(target) + " is in no git repository"
				return
			}
			if !self.model.file.isEmpty {
				let dir = (target as NSString).deletingLastPathComponent
				guard !git(dir, ["log", "-n", "1", "--format=%h", "--follow", "--", target]).out.isEmpty || !git(dir, ["diff", "--numstat", "HEAD", "--", target]).out.isEmpty else {
					self.model.status = "nothing to warp, " + (target as NSString).lastPathComponent + " has no git history"
					return
				}
			}
			tell("tray\tchanges\t" + target)
		}
		model.impact = { [unowned self] in
			let pid = pid_t(library()?.rows("SELECT body FROM feeds WHERE name = 'pid'").first?.text(0) ?? "") ?? 0
			guard pid > 0, kill(pid, 0) == 0 else {
				self.model.status = "slycbar is not running, slycbar install starts it"
				return
			}
			tell("tray\timpact")
		}
		model.depot.compare = { [unowned self] ref in
			self.model.depot.base = ref
			self.model.diff = true
			self.model.sides = false
			self.model.screen = ""
			if !self.model.file.isEmpty {
				self.show(self.model.file, record: false)
			}
		}
		let commands: [(String, String, String, Selector)] = [("Go to File…", "⇧⌘O", "doc.text.magnifyingglass", #selector(goFile(_:))), ("Recent Files", "⌘E", "clock", #selector(goRecent(_:))),
			("Go to Line…", "⌘L", "number", #selector(goLine(_:))), ("Go to Declaration", "⌘B", "arrow.turn.down.right", #selector(declaration(_:))), ("Back", "⌘[", "chevron.left", #selector(back(_:))),
			("Forward", "⌘]", "chevron.right", #selector(forward(_:))), ("Format File", "", "wand.and.stars", #selector(format(_:))), ("Save", "⌘S", "square.and.arrow.down", #selector(save(_:))),
			("Open…", "⌘O", "folder", #selector(pick(_:))), ("Inline Diff", "⇧⌘D", "plusminus", #selector(flip(_:))),
			("Side by Side Diff", "", "square.split.2x1", #selector(flipSides(_:))), ("Comment to Agent…", "⇧⌘M", "text.bubble", #selector(goComment(_:))), ("Mention to Claude Code", "⌥⌘K", "at", #selector(mention(_:))), ("Copy Path", "", "doc.on.doc", #selector(copyPath(_:))),
			("Copy Path and Line", "", "doc.on.doc", #selector(copySpot(_:))), ("Reveal in Finder", "", "folder", #selector(reveal(_:))), ("Zoom In", "⌘=", "plus.magnifyingglass", #selector(zoomIn(_:))),
			("Zoom Out", "⌘−", "minus.magnifyingglass", #selector(zoomOut(_:))), ("Actual Size", "⌘0", "1.magnifyingglass", #selector(zoomReset(_:))), ("Find a Language Server", "", "shippingbox", #selector(findServer(_:))),
			("Plan an Order…", "", "list.bullet.clipboard", #selector(goOrder(_:))), ("Open Review", "⇧⌘R", "checklist", #selector(openReview(_:))), ("Next Change", "⌥⌘]", "chevron.down", #selector(nextStep(_:))),
			("Previous Change", "⌥⌘[", "chevron.up", #selector(previousStep(_:))), ("Accept Change", "⌥⌘Y", "checkmark.circle", #selector(acceptStep(_:))), ("Reject Change", "⌥⌘N", "xmark.circle", #selector(rejectStep(_:))), ("Close Review", "", "xmark", #selector(closeReview(_:)))]
		model.actions = commands.map { title, hint, icon, action in
			Hit(id: "action " + title, section: "Actions", icon: icon, title: title, detail: "", hint: hint) { [unowned self] in _ = self.perform(action, with: nil) }
		}
		model.show = { [unowned self] mode in
			self.model.mode = mode
		}
		model.review = { [unowned self] path, who in
			self.model.diff = true
			self.model.sides = false
			self.reading = who
			self.show(path)
		}
		model.comment = { [unowned self] in self.comment($0) }
		model.order = { [unowned self] in self.plan($0) }
		model.store = { [unowned self] in self.store($0, $1) }
		model.embed = { [unowned self] in self.embedAll() }
		model.answer = { [unowned self] agent, text in
			self.model.status = self.post(agent.socket, text) ? "answer sent to " + agent.name : "not sent to " + agent.name
			let ruled = agent.questions.map { $0.components(separatedBy: "\t") }.filter { $0.count > 1 && text.range(of: "\\b" + $0[0] + "\\b", options: [.regularExpression, .caseInsensitive]) != nil }
			if !ruled.isEmpty {
				let body = ruled.map { "- " + $0[0] + ": " + $0[1] + "\n  " + text.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n")
				DispatchQueue.global().async { self.minute(self.held(agent), "Answers", body) }
			}
			if self.model.talk?.agent?.id == agent.id {
				self.model.talk?.lines.append("**You** " + text)
			}
			note("comments.log", agent.name + " answer")
		}
		model.jump = { [unowned self] path, line in
			if let line, path == self.model.file, path == self.pad.path, self.model.media.isEmpty, self.model.step < 0, self.model.comparing.isEmpty, self.model.proposal.isEmpty, !self.model.sheeted {
				self.record(self.here(self.model.root))
				self.pad.show(line, 0)
				return
			}
			self.pending = line
			self.show(path)
		}
		model.line = { [unowned self] in self.pad.show($0, 0) }
		model.done = { [unowned self] in
			self.win.makeFirstResponder(self.model.media.isEmpty && !self.model.file.isEmpty ? self.pad : self.web)
		}
		NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [unowned self] event in
			if event.keyCode == 53, self.model.full {
				self.model.fill()
				return nil
			}
			if event.keyCode == 1, [[.command, .shift], [.control, .shift]].contains(event.modifierFlags.intersection([.command, .control, .option, .shift])) {
				self.sidebar(nil)
				return nil
			}
			if let slate = self.sheet.slate, self.win.firstResponder === slate {
				if self.struck("accept", event) {
					self.sheet.settle(true)
					return nil
				}
				return event
			}
			if self.model.boardOpen, self.model.graph, !self.model.hidden.contains("chat"), self.model.palette.isEmpty, self.model.talk == nil, event.keyCode == 36 || event.keyCode == 76, [.command, .control].contains(event.modifierFlags.intersection([.command, .control, .option, .shift])) {
				withAnimation(.easeOut(duration: 0.2)) { self.model.whole.toggle() }
				return nil
			}
			if self.model.reviewing || self.model.questioning, self.model.palette.isEmpty, self.model.screen != "git", !self.model.boardOpen || self.model.questioning {
				let held = event.modifierFlags.intersection([.command, .control, .option, .shift])
				if held == .option, event.keyCode == 126 || event.keyCode == 125 {
					self.walk(event.keyCode == 125)
					return nil
				}
				if self.model.reviewing, self.struck("ask", event) {
					self.ask(self.model.pulse.draft)
					self.model.pulse.draft = ""
					return nil
				}
				if self.model.reviewing, event.keyCode == 36 || event.keyCode == 76, held == [.shift, .command] || held == [.shift, .control] || held == [.shift, .option] {
					self.judgeAll(self.model.plan, held == [.shift, .option] ? "rejected" : "accepted")
					return nil
				}
				if self.struck("accept", event) || self.struck("reject", event) {
					self.judge(self.model.reviewing ? self.model.hunk : self.model.question, self.struck("reject", event) ? "rejected" : "accepted")
					return nil
				}
			}
			if self.model.screen == "pulls", self.model.palette.isEmpty, let one = self.model.remote.current, event.keyCode == 36 || event.keyCode == 76 {
				let held = event.modifierFlags.intersection([.command, .control, .option, .shift])
				if held == [.shift, .command] || held == [.shift, .control] {
					self.sendPull(one, ["pulls", "review", String(one.id), "approve"], "")
					return nil
				}
				if held == [.shift, .option] {
					self.model.remote.start("top", ["pulls", "review", String(one.id), "request-changes"], "request changes")
					return nil
				}
			}
			if !self.model.reviewing, self.model.pull != nil, self.model.sheeted, self.model.palette.isEmpty, event.keyCode == 36 || event.keyCode == 76 {
				let held = event.modifierFlags.intersection([.command, .control, .option, .shift])
				if held == [.shift, .command] || held == [.shift, .control] || held == [.shift, .option] {
					self.judgePull(held == [.shift, .option] ? "request-changes" : "approve")
					return nil
				}
			}
			if !self.model.reviewing, self.model.pull == nil, self.model.sheeted || self.model.noting, self.model.palette.isEmpty, !self.model.boardOpen, self.struck("ask", event) || self.struck("accept", event), !self.model.pulse.draft.isEmpty {
				self.ask(self.model.pulse.draft)
				self.model.pulse.draft = ""
				return nil
			}
			if self.model.screen == "changelog", !self.model.reviewing, !self.model.questioning, self.model.palette.isEmpty, !self.model.boardOpen, !self.model.kitOpen, !self.model.memoryOpen {
				if event.modifierFlags.intersection([.command, .control, .option, .shift]) == .option, event.keyCode == 126 || event.keyCode == 125 {
					self.stepLine(event.keyCode == 125)
					return nil
				}
				if self.struck("accept", event) || self.struck("reject", event) {
					self.judgeLine(self.struck("reject", event) ? "rejected" : "accepted")
					return nil
				}
			}
			if self.model.questionsOpen, self.model.palette.isEmpty, self.model.talk == nil, !self.model.filtering, event.keyCode == 53 || event.charactersIgnoringModifiers == "w" && event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command {
				self.model.questionsOpen = false
				return nil
			}
			if event.keyCode == 53, self.model.memoryOpen {
				self.model.memoryOpen = false
				return nil
			}
			if !self.model.screen.isEmpty, self.model.palette.isEmpty, !self.model.boardOpen, !self.model.kitOpen, event.charactersIgnoringModifiers == "w", event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command {
				self.model.screen = ""
				return nil
			}
			if self.model.screen == "scout", !self.model.reviewing, !self.model.questioning, self.model.palette.isEmpty, !self.model.boardOpen, !self.model.kitOpen, !self.model.memoryOpen {
				let typing = (self.win.firstResponder as? NSTextView)?.isFieldEditor ?? false
				let plain = event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty && !typing && NSApp.modalWindow == nil
				if plain, let step = [123: (0, -1), 124: (0, 1), 125: (1, 0), 126: (-1, 0)][event.keyCode] {
					self.stepScout(step.0, step.1)
					return nil
				}
				let lookout = self.model.lookout
				if plain, event.keyCode == 36 || event.keyCode == 76, lookout.at >= 0, lookout.at < lookout.shown.count {
					self.openFind(lookout.shown[lookout.at])
					return nil
				}
				if plain, event.keyCode == 53, lookout.at >= 0 {
					lookout.at = -1
					return nil
				}
				if self.struck("accept", event) || self.struck("reject", event) {
					self.judgeScout(self.struck("reject", event) ? "dropped" : "look")
					return nil
				}
			}
			if self.model.screen == "design", !self.model.reviewing, !self.model.questioning, self.model.palette.isEmpty, !self.model.boardOpen, !self.model.kitOpen, !self.model.memoryOpen {
				if event.modifierFlags.intersection([.command, .control, .option, .shift]) == .option, event.keyCode == 126 || event.keyCode == 125 {
					self.stepDesign(event.keyCode == 125)
					return nil
				}
				if self.model.studio.part != "spec", self.model.studio.opened == 0, self.struck("accept", event) || self.struck("reject", event) {
					self.judgeDesign(self.struck("reject", event) ? "rejected" : "accepted")
					return nil
				}
				if event.keyCode == 53, self.model.studio.opened > 0 {
					self.model.studio.opened = 0
					self.model.studio.region = nil
					return nil
				}
			}
			if event.keyCode == 53, !self.model.screen.isEmpty, self.model.palette.isEmpty, !self.model.boardOpen, !self.model.kitOpen, !self.model.memoryOpen, self.model.talk == nil, !self.model.filtering {
				self.model.screen = ""
				return nil
			}
			if event.keyCode == 53, !self.model.graphed.isEmpty, self.model.inspected.isEmpty, self.model.palette.isEmpty, !self.model.boardOpen, !self.model.kitOpen, !self.model.memoryOpen, self.model.talk == nil, !self.model.filtering, self.model.peeked.isEmpty {
				self.model.graphed = ""
				return nil
			}
			guard event.keyCode == 53, self.model.kitOpen || self.model.talk != nil || self.model.filtering || !self.model.palette.isEmpty || self.model.boardOpen else { return event }
			if self.model.filtering {
				self.model.filtering = false
				return nil
			}
			if self.model.talk != nil {
				self.model.talk = nil
				return nil
			}
			if self.model.boardOpen, !self.model.needle.isEmpty, !self.model.kitOpen, self.model.palette.isEmpty {
				self.model.needle = ""
				return nil
			}
			if !self.model.peeked.isEmpty {
				self.model.peeked = ""
				return nil
			}
			if !self.model.kitOpen && self.model.palette.isEmpty {
				self.model.boardOpen = false
			}
			self.model.kitOpen = false
			if !self.model.palette.isEmpty {
				self.model.close()
			}
			return nil
		}
		NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [unowned self] event in
			if event.modifierFlags.intersection([.command, .control, .option]).isEmpty, self.model.over, event.hasPreciseScrollingDeltas {
				if event.phase == .began {
					self.swiped = 0
					self.fired = false
				}
				if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) * 1.5 {
					self.swiped += event.scrollingDeltaX
					if !self.fired, abs(self.swiped) > 70, event.momentumPhase == [] {
						self.fired = true
						self.swiped > 0 ? self.back(nil) : self.forward(nil)
					}
					return nil
				}
				return event
			}
			guard event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) else { return event }
			self.rolled += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.1 : 1)
			if abs(self.rolled) >= 1 {
				self.zoom(self.model.over, self.rolled > 0 ? 0.05 : -0.05)
				self.rolled = 0
			}
			return nil
		}
		model.decide = { [unowned self] in self.decide($0) }
		model.visit = { [unowned self] change in
			if self.model.questions.isEmpty {
				self.seek(self.model.hunks.firstIndex { $0.change == change } ?? -1)
			} else {
				self.turn(change)
				self.model.questionsOpen = true
			}
		}
		model.judge = { [unowned self] in self.judge($0, $1) }
		model.audit = { [unowned self] in self.audit($0) }
		model.converse = { [unowned self] in self.converse($0, $1, $2, $3) }
		model.openKit = { [unowned self] in self.kitPanel(nil) }
		model.openMemory = { [unowned self] in self.memoryPanel(nil) }
		model.openQuestions = { [unowned self] in self.questionsPanel(nil) }
		model.loadQuestions = { [unowned self] in self.loadQuestions() }
		model.verify = { [unowned self] in self.verify($0) }
		model.erase = { [unowned self] in self.rule($0, "deleted") }
		model.respond = { [unowned self] at, pick in
			self.turn(at)
			self.model.pulse.draft = pick
			self.rule(at, "answered")
		}
		model.recall.load = { [unowned self] in self.loadMemory() }
		model.recall.seek = { [unowned self] in self.seekMemory() }
		model.recall.save = { [unowned self] in self.saveMemory() }
		model.recall.drop = { [unowned self] in self.dropMemory() }
		model.recall.align = { [unowned self] in self.alignMemory() }
		model.recall.extract = { [unowned self] in self.extractMemory() }
		model.fill = { [unowned self] in
			withAnimation(.easeOut(duration: 0.2)) { self.model.full.toggle() }
			if self.win.styleMask.contains(.fullScreen) != self.model.full {
				self.win.toggleFullScreen(nil)
			}
		}
		model.recall.decide = { [unowned self] in self.decideLesson($0, $1) }
		model.recall.auto = { [unowned self] in self.autoMemory($0) }
		model.recall.turn = { [unowned self] in self.openTurn() }
		model.openChangelog = { [unowned self] in self.changelogPanel(nil) }
		model.stepLine = { [unowned self] in self.stepLine($0) }
		model.addLine = { [unowned self] in self.addLine() }
		model.judgeLine = { [unowned self] in self.judgeLine($0) }
		model.chronicle.load = { [unowned self] in self.loadChangelog() }
		model.chronicle.include = { [unowned self] in self.includeTask($0, $1) }
		model.chronicle.change = { [unowned self] in self.changeLine($0) }
		model.chronicle.describe = { [unowned self] in self.describeChangelog() }
		model.chronicle.ask = { [unowned self] in self.draftChangelog() }
		model.chronicle.draft = { [unowned self] in self.draftChange($0) }
		model.chronicle.write = { [unowned self] in self.writeChangelog() }
		model.chronicle.target = { [unowned self] in self.targetChangelog() }
		model.openDesign = { [unowned self] in self.designPanel(nil) }
		model.lectern.run = { [unowned self] in self.model.lectern.web?.evaluateJavaScript($0) }
		model.stepDesign = { [unowned self] in self.stepDesign($0) }
		model.judgeDesign = { [unowned self] in self.judgeDesign($0) }
		model.urlDesign = { [unowned self] in self.urlDesign() }
		model.askDesign = { [unowned self] in self.askDesign() }
		model.askProject = { [unowned self] in self.askProject() }
		model.studio.load = { [unowned self] in self.loadDesign() }
		model.studio.add = { [unowned self] in self.addDesign($0) }
		model.studio.drop = { [unowned self] in self.dropDesign($0) }
		model.studio.paste = { [unowned self] in self.pasteDesign() }
		model.studio.files = { [unowned self] in self.filesDesign() }
		model.studio.make = { [unowned self] in self.makeConcept() }
		model.studio.take = { [unowned self] in self.takeDesign($0, $1, $2) }
		model.studio.finding = { [unowned self] in self.findingDesign($0, $1) }
		model.studio.pin = { [unowned self] in self.pinDesign() }
		model.studio.round = { [unowned self] in self.roundDesign() }
		model.studio.keep = { [unowned self] in self.keepDesign() }
		model.studio.remove = { [unowned self] in self.removeDesign() }
		model.studio.capture = { [unowned self] in self.captureDesign($0) }
		model.openScout = { [unowned self] in self.scoutPanel(nil) }
		model.openRemote = { [unowned self] in self.openScreen("pulls") }
		model.remote.load = { [unowned self] in self.loadRemote() }
		model.remote.open = { [unowned self] in self.openPull($0) }
		model.remote.visit = { [unowned self] in self.visitPull($0) }
		model.remote.home = { [unowned self] in self.openRepo($0) }
		model.remote.expand = { [unowned self] in self.expandPull($0) }
		model.remote.compare = { [unowned self] in self.comparePull($0, $1) }
		model.remote.send = { [unowned self] in self.sendPull($0, $1, $2) }
		model.remote.act = { [unowned self] in self.actPull($0, $1) }
		model.commentPull = { [unowned self] in self.commentPull() }
		model.judgePull = { [unowned self] in self.judgePull($0) }
		model.askPull = { [unowned self] in if let one = self.model.pull { self.askPull(one) } }
		model.remote.review = { [unowned self] in self.reviewPull($0, $1) }
		model.remote.ask = { [unowned self] in self.askPull($0) }
		model.pullLine = { [unowned self] in self.sendPullLine($0) }
		model.openInsight = { [unowned self] in self.insightPanel(nil) }
		model.insight.load = { [unowned self] in self.loadInsight() }
		model.insight.open = { [unowned self] in self.openBox($0) }
		model.insight.save = { [unowned self] in self.saveBox() }
		model.insight.compare = { [unowned self] in self.diffBox() }
		model.insight.plan = { [unowned self] in self.planBox() }
		model.insight.review = { [unowned self] in self.reviewPass() }
		model.insight.take = { [unowned self] in self.takeFinding($0) }
		model.insight.inspire = { [unowned self] in self.inspireFinding($0) }
		model.insight.settle = { [unowned self] in self.settleProposal($0, $1, $2) }
		model.openProject = { [unowned self] in self.projectPanel(nil) }
		model.grove.load = { [unowned self] in self.loadWorktrees() }
		model.gate = { [unowned self] in self.gateItem($0, $1, $2, $3) }
		model.allow = { [unowned self] in self.allowSystem($0, $1) }
		model.unrule = { [unowned self] in self.unrule($0) }
		model.turnLoop = { [unowned self] in self.changeLoop([$0 ? "on" : "off"], refused: "slyed loop refused the switch") }
		model.holdLoop = { [unowned self] in self.changeLoop([$0, $2 ? "on" : "off", $1], refused: "slyed loop refused the switch") }
		model.readLoop = { [unowned self] in self.readLoop($0, $1, $2) }
		model.putLoop = { [unowned self] in self.changeLoop([$0, "put", $1], input: Data($2.utf8), refused: "slyed loop did not take the text") }
		model.acceptLoop = { [unowned self] in self.changeLoop([$0, "accept", $1], refused: "slyed loop has no proposed revision to accept") }
		model.untree = { [unowned self] in self.dropWorktrees($0) }
		model.tidy = { [unowned self] in self.tidyAgents() }
		model.stepScout = { [unowned self] in self.stepScout($0, $1) }
		model.judgeScout = { [unowned self] in self.judgeScout($0) }
		model.lookout.load = { [unowned self] in self.loadScout() }
		model.lookout.next = { [unowned self] in self.moreScout() }
		model.lookout.seek = { [unowned self] in self.seekScout() }
		model.lookout.open = { [unowned self] in self.openFind($0) }
		model.lookout.board = { [unowned self] in self.boardFind($0) }
		model.lookout.analyse = { [unowned self] in self.analyseFind($0) }
		model.lookout.take = { [unowned self] in self.takeFind($0, $1) }
		model.aim = { [unowned self] in self.aim($0, $1) }
		model.reopen = { [unowned self] in self.load(plan: $0) }
		model.rereview = { [unowned self] in self.rereview($0) }
		model.judgeAll = { [unowned self] in self.judgeAll($0, $1) }
		sheet.amend = { [unowned self] in self.amend($0, $1, $2, $3) }
		sheet.resized = { [unowned self] part in
			self.model.splits["split.review"] = part
			self.store("split.review", String(format: "%.3f", part))
		}
		model.walk = { [unowned self] in self.walk($0) }
		model.get = { [unowned self] in self.index.get($0, $1, $2) }
		model.getSymbols = { [unowned self] in self.index.getSymbols($0, $1, $2) }
		model.look = { [unowned self] in self.look($0) }
		model.magnify = { [unowned self] in self.zoom(false, $0, false) }
		model.enlarge = { [unowned self] in self.zoom(false, $0, true) }
		model.remark = { [unowned self] in
			self.model.noting = true
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.model.pulse.focus += 1 }
		}
		sheet.build = { [unowned self] menu in
			let item = menu.addItem(withTitle: "Send to Agent…", action: #selector(self.goComment(_:)), keyEquivalent: "")
			item.target = self
		}
		model.inquire = { [unowned self] in self.ask($0) }
		model.unmark = { [unowned self] in
			if !self.model.sheeted {
				self.pad.setSelectedRange(NSRange(location: self.pad.selectedRange().location, length: 0))
			}
			self.sheet.others = []
			self.sheet.chosen = nil
			self.sheet.needsDisplay = true
			self.model.pulse.mark = ""
		}
		sheet.marked = { [unowned self] in
			guard self.sheet.chosen != nil || !self.sheet.others.isEmpty else {
				self.model.pulse.mark = ""
				return
			}
			self.model.pulse.mark = self.sheet.selections().filter { $0.hunk < self.sheet.hunks.count }.map { chosen in
				let change = self.sheet.hunks[chosen.hunk].change
				let name = change < self.sheet.paths.count ? (self.sheet.paths[change] as NSString).lastPathComponent : ""
				let count = chosen.text.split(separator: "\n", omittingEmptySubsequences: false).count
				return name + ":\(chosen.line)" + (chosen.end > chosen.line ? "-\(chosen.end)" : "") + " · \(count) " + (count == 1 ? "line" : "lines")
			}.joined(separator: "\n")
		}
		pad.build = { [unowned self] in self.menu($0) }
		let code = model.zoomed * 0.8
		sheet.scale = code
		sheet.measure()
		pad.size(code)
		pad.edited = { [unowned self] text in
			let path = self.pad.path
			self.model.dirty.insert(path)
			self.win.isDocumentEdited = true
			self.settle(path, text)
			self.count()
			self.read()
			if self.model.diff || self.model.sides {
				self.contrast()
			}
			if self.model.preview {
				self.feed(text)
			}
		}
		pad.moved = { [unowned self] in self.read() }
		pad.focused = { [unowned self] in self.active = self.pad }
		aside.model = model
		aside.size(code)
		aside.focused = { [unowned self] in self.active = self.aside }
		aside.edited = { [unowned self] _ in
			self.model.dirty.insert(self.aside.path)
			self.win.isDocumentEdited = true
		}
		model.side = { [unowned self] in self.beside($0) }
		model.unside = { [unowned self] in self.unbeside() }
		twin.isEditable = false
		twin.shade = 0xf75464
		twin.size(code)
		model.pulse.zoom = code
		pad.scrolled = { [unowned self] in
			guard self.model.twinned else { return }
			let top = self.pad.top()
			var shift = 0
			for change in self.pad.changes where change.from < top && change.id < self.cuts.count {
				shift += self.cuts[change.id].removed - self.cuts[change.id].added
			}
			self.twin.rise(max(1, top + shift))
		}
		pad.resolve = { [unowned self] in self.resolve($0, $1) }
		pad.tidied = { [unowned self] in self.format(nil) }
		pad.ask = { [unowned self] method, text, line, character, options, answer in self.lsp(method, self.pad.path, text, line, character, options, answer) }
		pad.model = model
		sheet.measure()
		sheet.pick = { [unowned self] id in
			if self.model.reviewing {
				self.seek(id)
			} else {
				self.sheet.focus(id)
				self.model.region = "region \(id + 1) of \(self.sheet.hunks.count)"
			}
		}
		sheet.autoresizingMask = [.width]
		scroller.documentView = sheet
		scroller.hasVerticalScroller = true
		scroller.scrollerStyle = .overlay
		scroller.verticalScroller = Scroller()
		scroller.backgroundColor = Sheet.tone(0x1e1f22)
		scroller.contentView.postsBoundsChangedNotifications = true
		scroller.contentView.postsFrameChangedNotifications = true
		NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroller.contentView, queue: .main) { [unowned self] _ in self.sheet.needsDisplay = true }
		NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: scroller.contentView, queue: .main) { [unowned self] _ in self.sheet.arrange() }
		model.resume = { [unowned self] in self.resume() }
		model.back = { [unowned self] in self.back(nil) }
		model.forward = { [unowned self] in self.forward(nil) }
		model.turned = { [unowned self] in self.record(self.here($0)) }
		NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { [unowned self] event in
			guard event.buttonNumber == 3 || event.buttonNumber == 4 else { return event }
			event.buttonNumber == 3 ? self.back(nil) : self.forward(nil)
			return nil
		}
		model.leave = { [unowned self] in self.leave() }
		ide.workspaceFolders = { [unowned self] in self.model.root.isEmpty || self.model.roots.contains(self.model.root) ? self.model.roots : self.model.roots + [self.model.root] }
		ide.call = { [unowned self] in self.tool($0, $1, $2, $3) }
		ide.connected = { [unowned self] in
			self.model.claude = true
			self.model.status = "Claude Code connected"
			self.spotted = ""
			self.select(self.model.file, self.model.pulse.cursor)
		}
		ide.closed = { [unowned self] client in
			self.model.claude = !self.ide.clients.isEmpty
			self.withdraw { $0.client == client }
		}
		folders = model.$roots.combineLatest(model.$root).receive(on: DispatchQueue.main).sink { [unowned self] _ in self.ide.write() }
		closing = model.$boardOpen.combineLatest(model.$memoryOpen, model.$kitOpen, model.$screen).combineLatest(model.$questionsOpen).receive(on: DispatchQueue.main).sink { [unowned self] shown, asked in
			let (board, memory, _, screen) = shown
			let (changelog, design, scout) = (screen == "changelog", screen == "design", screen == "scout")
			if !scout, !self.model.lookout.items.isEmpty {
				self.model.lookout.items = []
				self.model.lookout.ranks = [:]
				self.model.lookout.at = -1
			}
			if !design, !self.model.studio.shots.isEmpty || !self.model.studio.concepts.isEmpty {
				self.model.studio.shots = []
				self.model.studio.concepts = []
				self.model.studio.boards = []
				self.model.studio.picked = []
				self.model.studio.opened = 0
				Plates.shared.held.removeAllObjects()
			}
			if !changelog, !self.model.chronicle.items.isEmpty || !self.model.chronicle.lines.isEmpty {
				self.model.chronicle.items = []
				self.model.chronicle.loose = []
				self.model.chronicle.lines = []
				self.model.chronicle.routes = []
				self.model.chronicle.at = -1
			}
			if !board {
				self.streamed = [:]
				self.boarded = [:]
				self.lensed = ""
				self.model.live.feeds = []
				self.model.live.commits = []
				self.model.live.cards = []
			}
			if !memory, !asked {
				self.model.recall.memos = []
				self.model.recall.stores = []
				self.model.recall.sessions = []
				self.model.recall.scores = [:]
				self.model.recall.lessons = []
			}
		}
		easing = model.$screen.combineLatest(model.$mode, model.$file, model.$canvas).receive(on: DispatchQueue.main).sink { [unowned self] screen, mode, file, canvas in self.syncCanvas(Model.dialogs.contains(screen) ? "" : screen, mode, file, canvas) }
		heeding = DistributedNotificationCenter.default().addObserver(forName: Notification.Name("slycbar.changed"), object: nil, queue: .main) { [unowned self] note in
			let parts = (note.object as? String ?? "").components(separatedBy: "\t")
			if parts.count == 2, parts[0] == "pulls" {
				self.arrived()
			} else if parts.count == 2 {
				self.changed(parts[0], parts[1])
			}
		}
		signal(SIGTERM, SIG_IGN)
		quit.setEventHandler { [unowned self] in
			self.ending = true
			NSApp.terminate(nil)
		}
		quit.resume()
		ide.start()
		Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [unowned self] _ in
			self.watch()
			self.recheck()
			self.drive()
			self.retalk()
			self.tune()
			if self.model.screen == "insight" {
				self.loadInsight()
			}
		}
		Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [unowned self] _ in
			if self.model.boardOpen {
				self.stream()
			}
		}
		model.stream = { [unowned self] in self.stream() }
		watch()
		model.up = { [unowned self] in
			let parent = (self.model.root as NSString).deletingLastPathComponent
			guard !parent.isEmpty, parent != self.model.root else { return }
			self.model.open.insert(self.model.root)
			self.model.roots.removeAll { $0 == self.model.root }
			self.model.adopt(parent)
			self.refresh()
		}
		servers.status = { [unowned self] in self.model.server = $0 }
		servers.text = { [unowned self] path in path == self.pad.path ? self.pad.string : self.drafts[path] ?? self.decode(path) }
		servers.diagnosed = { [unowned self] path, list in
			self.diagnostics[path] = list
			let rows: [[String: Any]] = list.map { d in
				let range = d["range"] as? [String: Any] ?? [:]
				let start = range["start"] as? [String: Any] ?? [:]
				let end = range["end"] as? [String: Any] ?? [:]
				return ["line": (start["line"] as? Int ?? 0) + 1, "column": (start["character"] as? Int ?? 0) + 1,
					"endLine": (end["line"] as? Int ?? 0) + 1, "endColumn": (end["character"] as? Int ?? 0) + 1,
					"message": d["message"] as? String ?? "", "severity": (d["severity"] as? Int ?? 1) == 1 ? "error" : "warning"]
			}
			if path == self.pad.path {
				self.pad.mark(rows)
				self.read()
			}
		}

		let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
		let size = NSSize(width: min(1280, screen.width * 0.7), height: min(860, screen.height * 0.8))
		win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
		win.title = "Slyed"
		win.isReleasedWhenClosed = false
		win.appearance = NSAppearance(named: .darkAqua)
		win.titlebarAppearsTransparent = true
		win.titleVisibility = .hidden
		win.toolbar = NSToolbar()
		win.toolbarStyle = .unifiedCompact
		win.isOpaque = false
		win.backgroundColor = .clear
		win.delegate = self
		heed = win.observe(\.firstResponder, options: [.new]) { [unowned self] window, _ in
			let held = window.firstResponder as? NSView
			let pane = held.map { $0.isDescendant(of: self.web) ? "preview" : $0.isDescendant(of: self.editor.0) ? "code" : "" } ?? ""
			DispatchQueue.main.async {
				if self.model.pane != pane {
					self.model.pane = pane
				}
			}
		}
		let shell = NSHostingView(rootView: Shell(model: model, web: web, sheet: scroller, pad: editor.0, twin: mirror.0, aside: alongside.0))
		shell.sizingOptions = []
		let glass = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
		glass.material = .hudWindow
		glass.blendingMode = .behindWindow
		glass.state = .active
		shell.frame = glass.bounds
		shell.autoresizingMask = [.width, .height]
		glass.addSubview(shell)
		win.contentView = glass
		win.setFrameAutosaveName("editor")
		if win.frame.origin == .zero {
			win.center()
		}
		graph?.start()
		NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { [unowned self] _ in self.graph?.stop() }
		Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [unowned self] _ in self.beat() }
		if !CommandLine.arguments.contains("background"), !CommandLine.arguments.contains("tray") {
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
				if !self.quiet {
					self.surface()
				}
			}
		}
		first += CommandLine.arguments.dropFirst().filter { $0.hasPrefix("/") }
		DispatchQueue.main.async { self.begin() }
	}
}

extension Host {
	func beat() {
		ticks += 1
		graph?.tick()
		let cli = Bundle.main.object(forInfoDictionaryKey: "SlyedCli") as? String ?? Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? ""
		guard !cli.isEmpty else { return }
		func spawn(_ args: [String]) -> Process? {
			let task = Process()
			task.executableURL = URL(fileURLWithPath: cli)
			task.arguments = args
			task.standardOutput = FileHandle.nullDevice
			task.standardError = FileHandle.nullDevice
			return (try? task.run()) == nil ? nil : task
		}
		if ticks % 3 == 0, looping?.isRunning != true {
			looping = spawn(["loop", "tick"])
		}
		let held = feeds?.rows("SELECT body FROM feeds WHERE name = 'pulls'").first?.text(0) ?? ""
		let next = ((try? JSONSerialization.jsonObject(with: Data(held.utf8))) as? [String: Any])?["next"] as? Double ?? 0
		if pulling?.isRunning != true, Date().timeIntervalSince1970 >= next {
			pulling = spawn(["pulls", "fetch"])
		}
	}
}

func tell(_ message: String) {
	DistributedNotificationCenter.default().postNotificationName(Notification.Name("slycbar.changed"), object: message, userInfo: nil, deliverImmediately: true)
}

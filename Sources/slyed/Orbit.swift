import AppKit
import SwiftUI
import SQLite3
import SceneKit

struct Orbit: View {
	@ObservedObject var model: Model
	@ObservedObject var live: Live
	@ObservedObject var tick: Tick
	let cards: [Card]
	var within = ""
	@State private var over = ""
	@State private var code = Code()
	@State private var lens = ""
	@State private var home: (String, SCNVector3, CGFloat)?
	@State private var laid: ([Galaxy.Spot], [(String, String)], [String: String]) = ([], [], [:])
	@State private var studied: (String, [String], [(String, [Int])]) = ("", [], [])
	@State private var studying: DispatchWorkItem?
	@State private var arranged = 0
	static let kinds: [(String, String, Int)] = [("session", "sessions", 0xf2a66b), ("agent", "agents", 0xd5b778), ("task", "tasks", 0x56a8f5), ("commit", "commits", 0x57c1c8), ("file", "files", 0x6aab73), ("tool", "tools", 0x2aacb8), ("skill", "skills", 0xc9a26d), ("search", "searches", 0xff7eb6), ("module", "modules", 0xe06c75), ("package", "packages", 0xb48ead), ("symbol", "symbols", 0xe5c07b)]
	static let code: Set<String> = ["module", "package", "symbol"]
	static let reader = DispatchQueue(label: "no.slytech.slyed.orbit", qos: .userInitiated)

	static func tint(_ kind: String) -> NSColor {
		Sheet.tone(kinds.first { $0.0 == kind }?.2 ?? 0x9aa0a8)
	}

	static func lay(_ agents: [Agent], _ feeds: [Feed], _ cards: [Card], _ commits: [Commit], _ trees: [String: String], _ repos: [String], _ moves: [Move], code: ([Galaxy.Spot], [(String, String)]) = ([], [])) -> ([Galaxy.Spot], [(String, String)], [String: String]) {
		func hash(_ text: String) -> CGFloat {
			var mixed: UInt64 = 1469598103934665603
			for byte in text.utf8 {
				mixed = (mixed ^ UInt64(byte)) &* 1099511628211
			}
			return CGFloat(mixed % 10007) / 10007
		}
		var spots: [Galaxy.Spot] = []
		var links: [(String, String)] = []
		var at: [String: SCNVector3] = [:]
		for spot in code.0 where at[spot.id] == nil {
			spots.append(spot)
			at[spot.id] = spot.at
		}
		func put(_ spot: Galaxy.Spot) {
			guard at[spot.id] == nil, spots.count < 420 + code.0.count else { return }
			spots.append(spot)
			at[spot.id] = spot.at
		}
		let roots = (repos + Array(trees.values)).sorted { $0.count > $1.count }
		func local(_ path: String) -> String {
			roots.first { path.hasPrefix($0 + "/") }.map { String(path.dropFirst($0.count + 1)) } ?? path
		}
		for (n, agent) in agents.enumerated() {
			let around = CGFloat(n) / CGFloat(max(agents.count, 1)) * .pi * 2
			let far: CGFloat = agents.count > 1 ? 2.9 : 0
			put(Galaxy.Spot(id: "s:" + agent.sid, kind: "session", title: agent.name, detail: agent.state + " · " + agent.dir, color: Orbit.tint("session"), size: 0.46,
				at: SCNVector3(far * cos(around), 4.8, far * sin(around)), live: agent.state == "working", label: agent.name, target: agent.dir))
		}
		let helpers = Dictionary(grouping: feeds.filter { feed in agents.first { $0.sid == feed.group }?.logs.first != feed.id }, by: \.group)
		for (group, list) in helpers {
			guard let center = at["s:" + group] else { continue }
			for (k, feed) in list.enumerated() {
				let around = CGFloat(k) / CGFloat(list.count) * .pi * 2 + hash(group) * .pi
				put(Galaxy.Spot(id: "a:" + feed.id, kind: "agent", title: feed.name, detail: [feed.detail, feed.model].filter { !$0.isEmpty }.joined(separator: " · "), color: Orbit.tint("agent"), size: 0.2,
					at: SCNVector3(center.x + 1.3 * cos(around), center.y + (k % 2 == 0 ? 0.4 : -0.4), center.z + 1.3 * sin(around)), live: feed.busy, label: feed.name, target: ""))
				links.append(("a:" + feed.id, "s:" + group))
			}
		}
		let shown = Array(commits.prefix(40))
		var files = 0
		let now = Date().timeIntervalSince1970
		for (n, commit) in shown.enumerated() {
			let around = CGFloat(n) * 0.42 + .pi / 2
			let high = 2.6 - CGFloat(n) * 0.36
			let id = "c:" + commit.repo + ":" + commit.id
			let fresh = now - commit.at < 900
			put(Galaxy.Spot(id: id, kind: "commit", title: commit.subject, detail: [commit.id, commit.who, commit.when, (commit.repo as NSString).lastPathComponent].joined(separator: " · "), color: Orbit.tint("commit"), size: n == 0 ? 0.2 : 0.14,
				at: SCNVector3(5.6 * cos(around), high, 5.6 * sin(around)), live: fresh, label: n < 5 ? String(commit.subject.prefix(34)) : "", target: commit.repo))
			if n > 0, shown[n - 1].repo == commit.repo {
				links.append(("c:" + commit.repo + ":" + shown[n - 1].id, id))
			}
			for file in commit.files.prefix(14) {
				let key = "f:" + file
				if at[key] == nil, files < 170 {
					let side = around + (hash(file) - 0.5) * 0.55
					let far = 7.4 + hash(file + "r") * 1.9
					let folder = file.split(separator: "/").first.map(String.init) ?? file
					put(Galaxy.Spot(id: key, kind: "file", title: (file as NSString).lastPathComponent, detail: file, color: Orbit.tint("file"), size: 0.075,
						at: SCNVector3(far * cos(side), high + (hash(file + "y") - 0.5) * 0.9, far * sin(side)), live: false, label: "", target: commit.repo + "/" + file))
					files += 1
				}
				if at[key] != nil {
					links.append((key, id))
				}
			}
		}
		for agent in agents {
			guard let center = at["s:" + agent.sid] else { continue }
			for (k, path) in agent.files.enumerated() {
				let key = "f:" + local(path)
				let act = agent.acts[path] ?? "reads"
				let around = hash(path) * .pi * 2
				put(Galaxy.Spot(id: key, kind: "file", title: (path as NSString).lastPathComponent, detail: local(path) + " · " + act + " by " + agent.name, color: Orbit.tint("file"), size: 0.09,
					at: SCNVector3(center.x + 2.2 * cos(around), center.y - 1.4 - CGFloat(k) * 0.14, center.z + 2.2 * sin(around)), live: act != "reads", label: "", target: path))
				links.append(("s:" + agent.sid, key))
			}
		}
		let recent = Date().addingTimeInterval(-3 * 86400)
		let order = Board.domains.map(\.0)
		func carried(_ card: Card, _ commit: Commit) -> Bool {
			!card.tree.isEmpty && (commit.refs.contains(card.tree) || commit.subject.contains(card.tree))
		}
		let tasks = cards.filter { card in card.status != "done" || card.updated > recent || shown.contains { carried(card, $0) } }
			.sorted { ((order.firstIndex(of: $0.domain) ?? 9), Int($0.number) ?? 0) < ((order.firstIndex(of: $1.domain) ?? 9), Int($1.number) ?? 0) }.prefix(70)
		let slots = CGFloat(tasks.count) + CGFloat(Set(tasks.map(\.domain)).count) * 1.5
		var slot: CGFloat = 0
		var last: String?
		let lift: [String: CGFloat] = ["doing": 0.9, "staged": 0.5, "review": 0.5, "testing": 0.3, "blocked": -0.4, "done": -1]
		for card in tasks {
			if card.domain != last {
				slot += 1.5
				last = card.domain
			}
			let around = slot / max(slots, 1) * .pi * 2
			slot += 1
			let base = Sheet.tone(Board.domains.first { $0.0 == card.domain }?.1 ?? 0x9aa0a8)
			let id = "t:" + card.id
			let move = moves.first { $0.card == card.id }
			put(Galaxy.Spot(id: id, kind: "task", title: "#" + card.number + " " + card.title, detail: [move.map { ($0.from.isEmpty ? "" : $0.from + " to ") + $0.to + " " + Board.age($0.at) } ?? card.status, card.kind, card.domain, card.tree, card.session].filter { !$0.isEmpty }.joined(separator: " · "),
				color: card.status == "done" ? base.blended(withFraction: 0.55, of: NSColor(white: 0.3, alpha: 1)) ?? base : base, size: card.status == "doing" ? 0.3 : card.status == "done" ? 0.15 : 0.22,
				at: SCNVector3(9.2 * cos(around), 1.2 + (lift[card.status] ?? 0), 9.2 * sin(around)), live: card.status == "doing", label: "#" + card.number + (move.map { " " + $0.to + " " + Board.age($0.at) } ?? ""), target: ""))
			if let agent = agents.first(where: { $0.name == card.session }) {
				links.append(("s:" + agent.sid, id))
			}
			for feed in feeds where !card.tree.isEmpty && feed.trees.contains(card.tree) {
				links.append((agents.first { $0.sid == feed.group }?.logs.first == feed.id ? "s:" + feed.group : "a:" + feed.id, id))
			}
			for commit in shown where carried(card, commit) {
				links.append((id, "c:" + commit.repo + ":" + commit.id))
			}
		}
		let searching: Set<String> = ["Grep", "Glob", "WebSearch", "ToolSearch"]
		for feed in feeds {
			let main = agents.first { $0.sid == feed.group }?.logs.first == feed.id
			let task = tasks.first { !$0.tree.isEmpty && feed.trees.contains($0.tree) }.map { "t:" + $0.id }
			let owner = task ?? (main ? "s:" + feed.group : "a:" + feed.id)
			guard let center = at[owner] else { continue }
			let used = feed.tools.sorted { $0.value > $1.value }.prefix(8)
			for (k, entry) in used.enumerated() {
				let skill = entry.key.hasPrefix("Skill ")
				let name = skill ? String(entry.key.dropFirst(6)) : entry.key
				let id = (skill ? "k:" : "o:") + feed.id + "\t" + entry.key
				let around = CGFloat(k) / CGFloat(max(used.count, 1)) * .pi * 2 + hash(feed.id) * .pi
				put(Galaxy.Spot(id: id, kind: skill ? "skill" : "tool", title: name, detail: "\(entry.value) calls by " + feed.name, color: Orbit.tint(skill ? "skill" : "tool"), size: 0.07 + min(CGFloat(entry.value), 40) * 0.003,
					at: SCNVector3(center.x + 1.1 * cos(around), center.y - 0.9, center.z + 1.1 * sin(around)), live: false, label: name + " \(entry.value)", target: feed.id))
				links.append((owner, id))
			}
			var asked: [String] = []
			for line in feed.lines.reversed() {
				let tool = String(line.prefix { $0 != " " })
				let rest = String(line.dropFirst(tool.count)).trimmingCharacters(in: .whitespaces)
				if searching.contains(tool), !rest.isEmpty, !asked.contains(rest), asked.count < 4 {
					asked.append(rest)
				}
			}
			for (k, query) in asked.enumerated() {
				let id = "q:" + feed.id + "\t" + query
				let around = CGFloat(k) / 4 * .pi * 2 + hash(query) * 0.6
				put(Galaxy.Spot(id: id, kind: "search", title: query, detail: "searched by " + feed.name, color: Orbit.tint("search"), size: 0.07,
					at: SCNVector3(center.x + 1.4 * cos(around), center.y + 0.7, center.z + 1.4 * sin(around)), live: false, label: String(query.prefix(28)), target: feed.id))
				links.append((owner, id))
			}
			guard !main else { continue }
			let touched = feed.files.suffix(12)
			for (k, entry) in touched.enumerated() {
				let parts = entry.components(separatedBy: "\t")
				guard parts.count == 2 else { continue }
				let key = "f:" + local(parts[1])
				let around = hash(parts[1]) * .pi * 2
				put(Galaxy.Spot(id: key, kind: "file", title: (parts[1] as NSString).lastPathComponent, detail: local(parts[1]) + " · " + parts[0] + " by " + feed.name, color: Orbit.tint("file"), size: 0.09,
					at: SCNVector3(center.x + 1.8 * cos(around), center.y - 1.3 - CGFloat(k) * 0.1, center.z + 1.8 * sin(around)), live: parts[0] != "reads", label: "", target: parts[1]))
				links.append((owner, key))
			}
			if feed.files.count > touched.count {
				let id = "m:" + feed.id
				put(Galaxy.Spot(id: id, kind: "file", title: "\(feed.files.count - touched.count) more files", detail: "read or touched earlier by " + feed.name, color: Orbit.tint("file").blended(withFraction: 0.5, of: .gray) ?? Orbit.tint("file"), size: 0.12,
					at: SCNVector3(center.x, center.y - 2.1, center.z), live: false, label: "+\(feed.files.count - touched.count) files", target: feed.id))
				links.append((owner, id))
			}
		}
		for link in code.1 {
			if link.0.hasPrefix("c?") {
				let sha = link.0.dropFirst(2)
				if let commit = shown.first(where: { !$0.id.isEmpty && sha.hasPrefix($0.id) }) { links.append(("c:" + commit.repo + ":" + commit.id, link.1)) }
			} else {
				links.append(link)
			}
		}
		var once: Set<String> = []
		links = links.filter { at[$0.0] != nil && at[$0.1] != nil && once.insert($0.0 + ">" + $0.1).inserted }
		var flashes: [String: String] = [:]
		for move in moves where Date().timeIntervalSince(move.at) < 8 && !move.from.isEmpty {
			flashes["t:" + move.card] = move.id
		}
		return (spots, links, flashes)
	}

	func pick(_ id: String) {
		let key = String(id.dropFirst(2))
		switch id.prefix(2) {
		case "s:":
			if let agent = model.tick.agents.first(where: { $0.sid == key }) {
				model.converse(agent, agent.name, agent.logs.first ?? "", "")
			}
		case "a:":
			if let feed = live.feeds.first(where: { $0.id == key }) {
				model.converse(model.tick.agents.first { $0.sid == feed.group }, feed.name + (feed.detail.isEmpty ? "" : " · " + feed.detail), feed.id, "")
			}
		case "t:":
			if let card = cards.first(where: { $0.id == key }) {
				let agent = model.tick.agents.first { $0.name == card.session }
				DispatchQueue.global().async {
					let text = taskText(card.repo, card.number)
					DispatchQueue.main.async { model.converse(agent, "#" + card.number + " " + card.title, agent?.logs.first ?? "", text) }
				}
			}
		case "c:":
			if let commit = live.commits.first(where: { $0.repo + ":" + $0.id == key }) {
				guard let file = commit.files.first, FileManager.default.fileExists(atPath: commit.repo + "/" + file) else {
					copy(commit.id)
					model.status = commit.id + " copied · " + commit.subject
					return
				}
				model.boardOpen = false
				model.jump(commit.repo + "/" + file, nil)
				model.depot.compare(commit.id + "^")
				model.status = commit.id + " · " + commit.subject + " · \(commit.files.count) files"
			}
		case "y:":
			if let place = code.frame.placed[id] {
				model.boardOpen = false
				model.graphed = ""
				model.jump(place.path, place.line)
			}
		case "d:":
			if let place = code.frame.placed[id] {
				home = (id + "\t\(Date().timeIntervalSince1970)", place.at, place.kind == "module" ? 12 : 6)
			}
		case "o:", "k:", "q:", "m:":
			let owner = key.components(separatedBy: "\t")[0]
			if let feed = live.feeds.first(where: { $0.id == owner }) {
				model.converse(model.tick.agents.first { $0.sid == feed.group }, feed.name + (feed.detail.isEmpty ? "" : " · " + feed.detail), feed.id, "")
			}
		default:
			if let path = laid.0.first(where: { $0.id == id })?.target, FileManager.default.fileExists(atPath: path) {
				model.boardOpen = false
				model.graphed = ""
				model.jump(path, nil)
			}
		}
	}

	func read(_ spot: Galaxy.Spot) -> () -> String {
		let key = String(spot.id.dropFirst(2))
		func head(_ path: String, _ count: Int) -> String {
			guard let handle = FileHandle(forReadingAtPath: path) else { return "" }
			let text = String(decoding: handle.readData(ofLength: 6000), as: UTF8.self)
			handle.closeFile()
			return text.split(separator: "\n", omittingEmptySubsequences: false).prefix(count).joined(separator: "\n")
		}
		switch spot.id.prefix(2) {
		case "t:":
			let card = cards.first { $0.id == key }
			return {
				let text = card.map { taskText($0.repo, $0.number) } ?? ""
				return ([spot.title] + text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n", omittingEmptySubsequences: false).prefix(16).map(String.init)).joined(separator: "\n")
			}
		case "c:":
			guard let commit = live.commits.first(where: { $0.repo + ":" + $0.id == key }) else { return { spot.title } }
			return {
				let message = String(decoding: git(commit.repo, ["log", "-1", "--format=%B", commit.id]).out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
				return ((message.isEmpty ? commit.subject : message).split(separator: "\n").prefix(6).map(String.init) + commit.files.prefix(10).map { "· " + $0 }).joined(separator: "\n")
			}
		case "y:", "d:":
			return code.read(spot.id)
		case "f:":
			let counted = code.read(spot.id)
			return {
				let counts = counted()
				return counts.isEmpty ? head(spot.target, 14) : counts + "\n" + head(spot.target, 8)
			}
		case "s:":
			let text = String((model.tick.agents.first { $0.sid == key }?.last ?? "").prefix(900)).split(separator: "\n", omittingEmptySubsequences: false).prefix(16).joined(separator: "\n")
			return { text }
		case "a:":
			let text = (live.feeds.first { $0.id == key }?.lines.suffix(10) ?? []).joined(separator: "\n")
			return { text }
		case "o:", "k:", "q:":
			let parts = key.components(separatedBy: "\t")
			let name = parts.count > 1 ? parts[1] : ""
			let lines = live.feeds.first { $0.id == parts[0] }?.lines ?? []
			let hits = spot.id.hasPrefix("q:") ? lines.filter { $0.contains(name) } : spot.id.hasPrefix("k:") ? lines.filter { $0.hasPrefix("Skill ") } : lines.filter { $0.hasPrefix(name + " ") }
			let text = hits.suffix(8).joined(separator: "\n")
			return { text }
		default:
			return { spot.detail }
		}
	}

	func study() {
		studying?.cancel()
		let id = over
		guard id.hasPrefix("f:") || id.hasPrefix("y:") else { return }
		let held = code
		let known = held.sparks[id]
		let work = DispatchWorkItem {
			let tie = "l.project_id = (SELECT id FROM projects WHERE root = ?1) AND " + (id.hasPrefix("f:") ? "l.path = ?2" : "l.target_kind = 'symbol' AND EXISTS (SELECT 1 FROM symbols s JOIN files f ON f.id = s.file_id WHERE s.id = ?2 AND s.name = l.target AND f.path = l.path)")
			let ruled = held.texts("SELECT count(DISTINCT r.id), (SELECT CASE WHEN r.project_id IS NULL THEN 'g' ELSE 'p' END || r.n || '  ' || r.q FROM links l JOIN memory_records r ON r.id = l.source_id AND r.replaced_by IS NULL WHERE l.source_kind = 'record' AND \(tie) ORDER BY r.t DESC LIMIT 1) FROM links l JOIN memory_records r ON r.id = l.source_id AND r.replaced_by IS NULL WHERE l.source_kind = 'record' AND \(tie)", [String(id.dropFirst(2))]).first ?? []
			let series = known ?? held.series(id)
			DispatchQueue.main.async {
				held.sparks[id] = series
				guard id == over, held === code else { return }
				studied = (id, ruled, series)
			}
		}
		studying = work
		Orbit.reader.async(execute: work)
	}

	var atlas: String {
		within.isEmpty ? model.atlas : within
	}

	func arrange() {
		guard within.isEmpty else {
			let made = code.frame.laid
			arranged += 1
			let mine = arranged
			Orbit.reader.async {
				let found = Orbit.lay([], [], [], [], [:], [], [], code: made)
				DispatchQueue.main.async {
					if mine == arranged {
						laid = found
					}
				}
			}
			return
		}
		laid = Orbit.lay(model.tick.agents, live.feeds, cards, live.commits, live.trees, live.repos, live.moves, code: model.atlas.isEmpty ? ([], []) : code.frame.laid)
	}

	func chart() {
		let atlas = self.atlas
		Orbit.reader.async {
			let made = Code()
			made.open(atlas)
			let first = atlas.isEmpty ? nil : made.lay(made.far, made.center)
			DispatchQueue.main.async {
				guard atlas == self.atlas else { return }
				if let first {
					made.frame = first
				}
				code = made
				if !within.isEmpty, made.modules.isEmpty, made.frame.shown.hasPrefix("no ") {
					model.reindex(atlas, once: true)
				}
				lens = made.frame.shown
				if !atlas.isEmpty {
					home = ("atlas\t" + atlas + "\t\(Date().timeIntervalSince1970)", made.center, made.far)
					aim()
				}
				arrange()
			}
		}
	}

	func aim() {
		let parts = model.graphAim.components(separatedBy: "\t")
		guard parts.count >= 3, parts[0] == atlas, let file = code.files.values.first(where: { $0.path == parts[0] + "/" + parts[1] }) else { return }
		let held = code
		held.frame.key = held.key(2.5, file.at)
		Orbit.reader.async {
			let found = held.lay(2.5, file.at)
			DispatchQueue.main.async {
				guard held === code else { return }
				if let found, found.key == held.frame.key {
					held.frame = found
				}
				lens = held.frame.shown
				home = ("aim\t" + model.graphAim, file.at, 2.5)
				over = parts[2] == "0" ? file.id : "y:" + parts[2]
				arrange()
			}
		}
	}

	func zoomed(_ far: CGFloat, _ aim: SCNVector3) {
		guard !atlas.isEmpty, code.key(far, aim) != code.frame.key else { return }
		DispatchQueue.main.async {
			guard code.key(far, aim) != code.frame.key else { return }
			let held = code
			held.frame.key = held.key(far, aim)
			Orbit.reader.async {
				let found = held.lay(far, aim)
				DispatchQueue.main.async {
					guard held === code, let found, found.key == held.frame.key else { return }
					held.frame = found
					lens = held.frame.shown
					arrange()
				}
			}
		}
	}

	var body: some View {
		let counted = Dictionary(grouping: laid.0, by: \.kind).mapValues(\.count)
		let spot = laid.0.first { $0.id == over }
		ZStack(alignment: .topLeading) {
			Graph(spots: laid.0, links: laid.1, flashes: laid.2, hover: { over = $0 }, pick: pick, read: read, home: home, moved: zoomed)
			VStack(alignment: .leading, spacing: 0) {
				if let spot {
					HStack(spacing: 7) {
						Circle().fill(Color(nsColor: spot.color)).frame(width: 8, height: 8).shadow(color: Color(nsColor: spot.color), radius: 4)
						Text(spot.kind.uppercased()).font(.system(size: 9.5, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
						Text(spot.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
					}
					Text(spot.detail).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(2).padding(.leading, 15)
					let ruled = studied.0 == spot.id ? studied.1 : []
					if ruled.count == 2, let count = Int(ruled[0]), count > 0 {
						Text("\(count) ruling\(count == 1 ? "" : "s") · " + ruled[1]).font(.system(size: 11)).foregroundStyle(Ink.fg).lineLimit(2).padding(.leading, 15).padding(.top, 2)
					}
					if spot.id.hasPrefix("f:") || spot.id.hasPrefix("y:") {
						HStack(spacing: 14) {
							ForEach(studied.0 == spot.id ? studied.2 : [], id: \.0) { entry in
								Spark(title: entry.0, values: entry.1, tint: Color(nsColor: spot.color))
							}
						}
						.padding(.leading, 15).padding(.top, 4)
					}
				}
				Spacer(minLength: 0)
				HStack(spacing: 12) {
					ForEach(within.isEmpty ? Orbit.kinds : Orbit.kinds.filter { Orbit.code.contains($0.0) || $0.0 == "file" }, id: \.0) { kind in
						HStack(spacing: 5) {
							Circle().fill(Color(nsColor: Sheet.tone(kind.2))).frame(width: 6, height: 6).shadow(color: Color(nsColor: Sheet.tone(kind.2)), radius: 3)
							Text("\(counted[kind.0] ?? 0) " + kind.1).monospacedDigit()
						}
					}
					Spacer(minLength: 8)
					if !atlas.isEmpty {
						Text(lens).foregroundStyle(Ink.fg)
					}
					Text("drag orbits, shift or right drag pans, scroll or pinch zooms, come close to read, click opens" + (within.isEmpty ? ", ⌘↵ fills the window" : "")).foregroundStyle(Ink.dim.opacity(0.7))
				}
				.font(.system(size: 11)).foregroundStyle(Ink.dim)
			}
			.padding(10)
			.allowsHitTesting(false)
			.animation(.easeOut(duration: 0.15), value: over)
		}
		.clipShape(RoundedRectangle(cornerRadius: Ink.card))
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1))
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.onAppear { chart() }
		.onChange(of: atlas) { chart() }
		.onChange(of: over) { study() }
		.onChange(of: model.graphAim) {
			aim()
			arrange()
		}
		.onChange(of: live.feeds) { arrange() }
		.onChange(of: live.commits) { arrange() }
		.onChange(of: live.trees) { arrange() }
		.onChange(of: live.repos) { arrange() }
		.onChange(of: live.moves) { arrange() }
		.onChange(of: tick.agents) { arrange() }
		.onChange(of: cards) { arrange() }
	}
}

extension Orbit {
	final class Code {
		struct Place {
			var id: String
			var kind: String
			var title: String
			var label: String
			var detail: String
			var at: SCNVector3
			var size: CGFloat
			var weight: Int
			var path: String
			var line: Int?
		}

		static let names = ["modules", "packages", "files", "symbols"]
		static let named = "'function','method','type','const','variable','component','table','view','sql_function'"

		struct Frame {
			var key = ""
			var shown = ""
			var placed: [String: Place] = [:]
			var laid: ([Galaxy.Spot], [(String, String)]) = ([], [])
		}

		var root = ""
		var frame = Frame()
		var center = SCNVector3(0, -14, 0)
		var far: CGFloat = 40
		var modules: [Place] = []
		var packages: [Place] = []
		var files: [Int: Place] = [:]
		var counts: [Int: Int] = [:]
		var pairs: [(String, String, Int)] = []
		var work: [(String, String)] = []
		var sparks: [String: [(String, [Int])]] = [:]

		func rows(_ sql: String, _ args: [String] = []) -> [[Int]] {
			var out: [[Int]] = []
			each(sql, [root] + args) { out.append($0.map { Int($0) ?? 0 }) }
			return out
		}

		func texts(_ sql: String, _ args: [String] = []) -> [[String]] {
			var out: [[String]] = []
			each(sql, [root] + args) { out.append($0) }
			return out
		}

		static func level(_ far: CGFloat) -> Int {
			far >= 16 ? 0 : far >= 8 ? 1 : far >= 3.5 ? 2 : 3
		}

		static func module(_ dir: String) -> String {
			let parts = dir.split(separator: "/")
			return parts.count <= 2 ? dir : parts.prefix(2).joined(separator: "/")
		}

		static func grow(_ base: CGFloat, _ step: CGFloat, _ count: Int) -> CGFloat {
			base + step * log2(1 + CGFloat(count))
		}

		static func pack(_ radii: [CGFloat]) -> ([CGPoint], CGFloat) {
			let order = radii.indices.sorted { radii[$0] > radii[$1] }
			var out = [CGPoint](repeating: .zero, count: radii.count)
			var done: [(CGPoint, CGFloat)] = []
			var angle: CGFloat = 0
			var reach: CGFloat = 0
			var bound: CGFloat = 0
			for index in order {
				let radius = radii[index]
				var point = CGPoint.zero
				if let first = done.first {
					reach = max(reach, first.1 + radius + 0.02)
					var tries = 0
					while true {
						point = CGPoint(x: reach * cos(angle), y: reach * sin(angle))
						if !done.contains(where: { hypot($0.0.x - point.x, $0.0.y - point.y) < $0.1 + radius + 0.02 }) { break }
						let step = max(radius, 0.01) * 0.6 / max(reach, radius)
						angle += step
						reach += (2 * radius + 0.02) * step / (2 * .pi)
						tries += 1
						if tries % 300 == 0 { reach += radius }
					}
				}
				out[index] = point
				done.append((point, radius))
				bound = max(bound, hypot(point.x, point.y) + radius)
			}
			return (out, bound)
		}

		func open(_ root: String) {
			self.root = root
			frame = Frame()
			modules = []
			packages = []
			files = [:]
			counts = [:]
			pairs = []
			work = []
			sparks = [:]
			guard !root.isEmpty else { return }
			let started = Date()
			guard library() != nil else {
				frame.shown = "no index at " + database + ", run slybar index in " + root
				return
			}
			guard !texts("SELECT id FROM projects WHERE root = ?1").isEmpty else {
				frame.shown = "no index at " + database + ", run slybar index in " + root
				return
			}
			guard (rows("SELECT count(*) FROM symbol_uses WHERE project_id = (SELECT id FROM projects WHERE root = ?1)").first?.first ?? 0) > 0 else {
				frame.shown = "no usage counts in " + database + ", run slybar index in " + root
				return
			}
			struct File {
				var id: Int
				var path: String
				var dir: String
				var used: Int
				var line: String
				var count: Int
			}
			var byDir: [String: [File]] = [:]
			for row in texts("SELECT f.id, f.path, f.dir, coalesce(u.used_by, 0), coalesce(u.refs_in, 0), coalesce(u.importers, 0), coalesce(u.uses, 0), coalesce(u.unused, 0), coalesce(u.tasks, 0), (SELECT count(*) FROM symbols s WHERE s.file_id = f.id AND s.kind IN (\(Code.named))) FROM files f LEFT JOIN file_uses u ON u.file_id = f.id WHERE f.project_id = (SELECT id FROM projects WHERE root = ?1) AND f.language != 'directory'") {
				let n = row.map { Int($0) ?? 0 }
				let line = "used by \(n[3]) files (\(n[4]) refs) · imported by \(n[5]) · uses \(n[6]) files · \(n[7]) unused · \(n[8]) tasks"
				byDir[row[2], default: []].append(File(id: n[0], path: row[1], dir: row[2], used: n[3] + n[5], line: line, count: n[9]))
			}
			var stats: [String: String] = [:]
			var used: [String: Int] = [:]
			for row in texts("SELECT dir, files, symbols, used_by, refs_in, uses, importers, unused, tasks FROM dir_uses WHERE project_id = (SELECT id FROM projects WHERE root = ?1)") {
				let n = row.map { Int($0) ?? 0 }
				stats[row[0]] = "\(n[1]) files · \(n[2]) symbols · used by \(n[3]) files outside (\(n[4]) refs) · uses \(n[5]) · imported by \(n[6]) · \(n[7]) unused · \(n[8]) tasks"
				used[row[0]] = n[3] + n[6]
			}
			let grouped = Dictionary(grouping: byDir.keys, by: Code.module)
			var moduleRadii: [CGFloat] = []
			var inner: [(String, [(String, CGPoint, CGFloat, [(File, CGPoint, CGFloat)])])] = []
			for module in grouped.keys.sorted() {
				var made: [(String, CGPoint, CGFloat, [(File, CGPoint, CGFloat)])] = []
				var radii: [CGFloat] = []
				for dir in grouped[module]!.sorted() {
					let list = byDir[dir]!.sorted { $0.path < $1.path }
					let sizes = list.map { Code.grow(0.03, 0.022, $0.used) }
					let (points, bound) = Code.pack(zip(list, sizes).map { max($1 * 1.8, 0.06 + 0.05 * sqrt(CGFloat($0.count))) })
					made.append((dir, .zero, bound + 0.12, list.indices.map { (list[$0], points[$0], sizes[$0]) }))
					radii.append(bound + 0.12)
				}
				let (points, bound) = Code.pack(radii)
				for at in made.indices { made[at].1 = points[at] }
				inner.append((module, made))
				moduleRadii.append(bound + 0.35)
			}
			let (spots, bound) = Code.pack(moduleRadii)
			center = SCNVector3(0, -4 - bound, 0)
			far = min(88, max(20, bound * 2.4))
			for (at, entry) in inner.enumerated() {
				let module = entry.0
				let middle = SCNVector3(center.x + spots[at].x, center.y + spots[at].y, center.z)
				let name = module == "." ? (root as NSString).lastPathComponent : module
				modules.append(Place(id: "d:" + module, kind: "module", title: name, label: name, detail: stats[module] ?? "", at: middle, size: Code.grow(0.22, 0.07, used[module] ?? 0), weight: used[module] ?? 0, path: root + "/" + module))
				for (dir, point, _, list) in entry.1 {
					let spot = SCNVector3(middle.x + point.x, middle.y + point.y, middle.z)
					let short = dir == module ? (dir as NSString).lastPathComponent : String(dir.dropFirst(module.count + 1))
					packages.append(Place(id: "d:" + dir, kind: "package", title: dir, label: short, detail: stats[dir] ?? "", at: spot, size: Code.grow(0.1, 0.04, used[dir] ?? 0), weight: used[dir] ?? 0, path: root + "/" + dir))
					for (file, offset, size) in list {
						let name = (file.path as NSString).lastPathComponent
						files[file.id] = Place(id: "f:" + file.path, kind: "file", title: name, label: name, detail: file.line, at: SCNVector3(spot.x + offset.x, spot.y + offset.y, spot.z), size: size, weight: file.used, path: root + "/" + file.path)
						counts[file.id] = file.count
					}
				}
			}
			for row in texts("SELECT a.dir, b.dir, sum(l.refs + l.imports) FROM file_links l JOIN files a ON a.id = l.from_id JOIN files b ON b.id = l.to_id WHERE l.project_id = (SELECT id FROM projects WHERE root = ?1) AND a.dir != b.dir GROUP BY a.dir, b.dir ORDER BY 3 DESC") {
				pairs.append((row[0], row[1], Int(row[2]) ?? 0))
			}
			for row in texts("SELECT DISTINCT f.dir, t.id FROM task_changes c JOIN files f ON f.project_id = c.project_id AND f.path = c.path JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id WHERE c.project_id = (SELECT id FROM projects WHERE root = ?1)") {
				work.append((row[0], root + "#" + row[1]))
			}
			frame.shown = String(format: "opened in %.0f ms", Date().timeIntervalSince(started) * 1000)
		}

		func key(_ far: CGFloat, _ aim: SCNVector3) -> String {
			let level = Code.level(far)
			guard level >= 2 else { return "\(level)" }
			let grid = max(0.3, far * 0.3)
			return "\(level):\(Int(log2(far) * 2)):\(Int((aim.x / grid).rounded())):\(Int((aim.y / grid).rounded()))"
		}

		func lay(_ far: CGFloat, _ aim: SCNVector3) -> Frame? {
			guard !root.isEmpty, library() != nil else { return nil }
			let started = Date()
			let level = Code.level(far)
			var out = Frame()
			out.key = key(far, aim)
			var list: [Place] = []
			var links: [(String, String)] = []
			var labeled = 40
			func gap(_ at: SCNVector3) -> CGFloat {
				let x: CGFloat = at.x - aim.x
				let y: CGFloat = at.y - aim.y
				return (x * x + y * y).squareRoot()
			}
			func near(_ cap: Int) -> [Int] {
				let reach: CGFloat = far * 0.9
				let close: [(Int, CGFloat)] = files.map { ($0.key, gap($0.value.at)) }.filter { $0.1 < reach }
				return close.sorted { $0.1 < $1.1 }.prefix(cap).map(\.0)
			}
			switch level {
			case 0:
				list = modules
				var sum: [String: Int] = [:]
				for pair in pairs {
					let from = Code.module(pair.0), to = Code.module(pair.1)
					if from != to { sum[from + "\t" + to, default: 0] += pair.2 }
				}
				links = sum.sorted { $0.value > $1.value }.prefix(250).map { entry in
					let ends = entry.key.components(separatedBy: "\t")
					return ("d:" + ends[0], "d:" + ends[1])
				}
				links += work.map { ("t:" + $0.1, "d:" + Code.module($0.0)) }
				labeled = list.count
			case 1:
				list = packages
				links = pairs.prefix(400).map { ("d:" + $0.0, "d:" + $0.1) } + work.map { ("t:" + $0.1, "d:" + $0.0) }
				labeled = 60
			case 2:
				let ids = near(600)
				list = ids.compactMap { files[$0] }
				let joined = ids.map(String.init).joined(separator: ",")
				for row in rows("SELECT from_id, to_id FROM file_links WHERE from_id IN (\(joined)) AND to_id IN (\(joined)) ORDER BY refs + imports DESC LIMIT 900") {
					if let from = files[row[0]], let to = files[row[1]] { links.append((from.id, to.id)) }
				}
				for row in texts("SELECT f.path, t.id, c.commit_sha FROM task_changes c JOIN files f ON f.project_id = c.project_id AND f.path = c.path JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id WHERE c.project_id = (SELECT id FROM projects WHERE root = ?1) AND f.id IN (\(joined))") {
					links.append(("t:" + root + "#" + row[1], "f:" + row[0]))
					links.append(("c?" + row[2], "f:" + row[0]))
				}
				labeled = 60
			default:
				let ids = near(40)
				list = ids.compactMap { files[$0] }
				let joined = ids.map(String.init).joined(separator: ",")
				var index: [Int: Int] = [:]
				var symbols: [Int] = []
				for row in texts("SELECT s.id, s.file_id, s.kind, coalesce(s.container || '.', '') || s.name, s.line, u.refs, u.files, u.callers, u.calls, u.tasks, CAST(u.unused AS integer) FROM symbols s JOIN symbol_uses u ON u.symbol_id = s.id WHERE s.file_id IN (\(joined)) AND s.kind IN (\(Code.named)) ORDER BY s.file_id, s.line") {
					let n = row.map { Int($0) ?? 0 }
					guard let file = files[n[1]] else { continue }
					let k = index[n[1], default: 0]
					index[n[1]] = k + 1
					let turn = CGFloat(k) * 2.39996
					let reach = 0.05 * sqrt(CGFloat(k) + 1)
					list.append(Place(id: "y:\(n[0])", kind: "symbol", title: row[3], label: row[3], detail: "\(row[2]) · \(n[5]) refs from \(n[6]) files in \(n[7]) callers · calls \(n[8]) · \(n[9]) tasks" + (n[10] == 1 ? " · unused" : ""),
						at: SCNVector3(file.at.x + reach * cos(turn), file.at.y + reach * sin(turn), file.at.z + 0.02), size: Code.grow(0.012, 0.007, n[5]), weight: n[5], path: file.path, line: n[4]))
					symbols.append(n[0])
				}
				let all = symbols.map(String.init).joined(separator: ",")
				for row in rows("SELECT caller_id, symbol_id FROM refs WHERE caller_id IN (\(all)) AND symbol_id IN (\(all)) AND caller_id != symbol_id GROUP BY 1, 2 ORDER BY count(*) DESC LIMIT 900") {
					links.append(("y:\(row[0])", "y:\(row[1])"))
				}
				for row in texts("SELECT DISTINCT s.id, t.id FROM task_change_symbols x JOIN task_changes c ON c.id = x.change_id JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id JOIN files f ON f.project_id = c.project_id AND f.path = c.path JOIN symbols s ON s.file_id = f.id AND s.name = x.name WHERE c.project_id = (SELECT id FROM projects WHERE root = ?1) AND s.id IN (\(all))") {
					links.append(("t:" + root + "#" + row[1], "y:" + row[0]))
				}
				labeled = 80
			}
			let font: CGFloat = 0.013 * [self.far, 12, 5.5, 2.5][level]
			var boxes: [CGRect] = []
			var named: Set<String> = []
			for place in list.sorted(by: { $0.weight > $1.weight }) where named.count < labeled {
				let box = CGRect(x: place.at.x + place.size * 2 + 0.08, y: place.at.y - font * 0.6, width: font * (0.42 * CGFloat(place.label.count) + 0.25), height: font * 1.2)
				guard !boxes.contains(where: { $0.intersects(box) }) else { continue }
				boxes.append(box)
				named.insert(place.id)
			}
			out.placed = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
			out.laid = (list.map { place in
				let tint = Orbit.tint(place.kind)
				let color = place.detail.hasSuffix("unused") ? tint.blended(withFraction: 0.6, of: .gray) ?? tint : tint
				return Galaxy.Spot(id: place.id, kind: place.kind, title: place.title, detail: place.detail, color: color, size: place.size, at: place.at, live: false, label: named.contains(place.id) ? place.label : "", target: place.path, font: font)
			}, links)
			out.shown = "\(Code.names[level]) · \(list.count) shown · \(String(format: "%.0f", Date().timeIntervalSince(started) * 1000)) ms · scroll for " + (level < 3 ? Code.names[level + 1] : "files")
			return out
		}

		func series(_ id: String) -> [(String, [Int])] {
			var out: [(String, [Int])] = []
			let key = String(id.dropFirst(2))
			if id.hasPrefix("f:") {
				out.append(("commits per week", Inspection.weeks(Inspection.commits(root, key))))
				out.append(("task changes per week", Inspection.weeks(texts("SELECT at FROM task_changes WHERE project_id = (SELECT id FROM projects WHERE root = ?1) AND path = ?2", [key]).compactMap { Inspection.stamp($0[0]) })))
				out.append(("refs in by index run", texts(Inspection.runs, [key]).map { Int($0[0]) ?? 0 }.reversed()))
			} else if id.hasPrefix("y:") {
				out.append(("task changes per week", Inspection.weeks(texts(Inspection.symbolChanges, [key]).compactMap { Inspection.stamp($0[0]) })))
				out.append(("refs per file", texts("SELECT count(*) FROM refs r JOIN files f ON f.id = r.file_id WHERE f.project_id = (SELECT id FROM projects WHERE root = ?1) AND r.symbol_id = ?2 GROUP BY r.file_id ORDER BY 1 DESC LIMIT 24", [key]).map { Int($0[0]) ?? 0 }))
			}
			return out
		}

		func read(_ id: String) -> () -> String {
			guard let place = frame.placed[id] else { return { "" } }
			return { [self] in
				var lines = [place.title, place.detail]
				switch place.kind {
				case "symbol":
					let symbol = String(id.dropFirst(2))
					lines += texts("SELECT f.path, count(*) FROM refs r JOIN files f ON f.id = r.file_id WHERE f.project_id = (SELECT id FROM projects WHERE root = ?1) AND r.symbol_id = ?2 GROUP BY f.path ORDER BY 2 DESC LIMIT 6", [symbol]).map { "· " + $0[0] + "  " + $0[1] }
					lines += texts("SELECT coalesce(c.container || '.', '') || c.name, count(*) FROM refs r JOIN symbols c ON c.id = r.caller_id JOIN files f ON f.id = c.file_id WHERE f.project_id = (SELECT id FROM projects WHERE root = ?1) AND r.symbol_id = ?2 GROUP BY c.id ORDER BY 2 DESC LIMIT 4", [symbol]).map { "← " + $0[0] + "  " + $0[1] }
				case "file":
					let path = String(id.dropFirst(2))
					lines += texts("SELECT a.path, l.refs FROM file_links l JOIN files a ON a.id = l.from_id JOIN files b ON b.id = l.to_id WHERE l.project_id = (SELECT id FROM projects WHERE root = ?1) AND b.path = ?2 ORDER BY l.refs DESC LIMIT 6", [path]).map { "· " + $0[0] + "  " + $0[1] }
				default:
					let dir = String(id.dropFirst(2))
					lines += texts("SELECT a.dir, sum(l.refs) FROM file_links l JOIN files a ON a.id = l.from_id JOIN files b ON b.id = l.to_id WHERE l.project_id = (SELECT id FROM projects WHERE root = ?1) AND l.refs > 0 AND (b.dir = ?2 OR b.dir LIKE ?2 || '/%') AND NOT (a.dir = ?2 OR a.dir LIKE ?2 || '/%') GROUP BY a.dir ORDER BY 2 DESC LIMIT 6", [dir]).map { "· " + $0[0] + "  " + $0[1] }
				}
				return lines.filter { !$0.isEmpty }.joined(separator: "\n")
			}
		}
	}
}

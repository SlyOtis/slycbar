import AppKit
import SwiftUI
import tray
import SceneKit

struct Drawing: View {
	struct Node {
		let id: String
		let kind: String
		let label: String
		let parent: String
		let layer: Int
		let form: String
		let note: String
		let path: String
		let line: Int?
		let state: String
	}

	struct Tier {
		var slots: [String: CGFloat] = [:]
		static let stack = 10
		var rows: [String: Int] = [:]
		var drops: [String: Int] = [:]
		var deep: [Int] = []
		var bands: [String] = []
		var width: CGFloat = 0
	}

	final class Camera {
		var far: CGFloat = 0
		var aim = SCNVector3(0, 0, 0)
		var zoomed = 1.0
	}

	struct Tie {
		let from: String
		let to: String
		let rel: String
		let weight: Int
	}

	static let cli = NSHomeDirectory() + "/.local/bin/slybar"
	static let kinds: [(String, String, Int)] = [("project", "projects", 0xd5b778), ("plan", "plans", 0xf2a66b), ("package", "packages", 0xe8bf6a), ("dir", "dirs", 0xe06c75), ("file", "files", 0x6aab73), ("symbol", "symbols", 0xe5c07b), ("dependency", "dependencies", 0xb48ead), ("external", "externals", 0x2aacb8), ("task", "tasks", 0x56a8f5), ("record", "records", 0xff7eb6), ("question", "questions", 0xe5989b), ("worktree", "worktrees", 0x7aa2f7), ("session", "sessions", 0x57c1c8), ("agent", "agents", 0xbb9af7), ("tool", "tools", 0xa9b1bd), ("command", "commands", 0xc9a26d), ("skill", "skills", 0xf7768e)]
	static let others = [0x57c1c8, 0xc9a26d, 0x7aa2f7, 0xf7768e, 0x9ece6a, 0xbb9af7]
	static let lift: [String: CGFloat] = ["task": 1.4, "record": -1.4, "plan": 0.8]
	@ObservedObject var model: Model
	let scope: String
	var within = ""
	var page = false
	var zoomed = 1.0
	var lens = ""
	@State private var shape = ""
	@State private var tiered = Tier()
	@State private var degrees: [String: Int] = [:]
	@State private var chosen = ""
	@State private var term = ""
	@State private var nodes: [Node] = []
	@State private var loaded: [Node] = []
	@State private var muted: Set<String> = []
	@State private var camera = Camera()
	@State private var ties: [Tie] = []
	@State private var laid: ([Galaxy.Spot], [(String, String)]) = ([], [])
	@State private var title = ""
	@State private var base = ""
	@State private var zoom: CGFloat = 1
	@State private var pinch: CGFloat = 1
	@State private var inside = false
	@State private var wheel: Any?
	@State private var whole = false
	@State private var pointer = CGPoint.zero
	@State private var problem = ""
	@State private var loading = false
	@State private var plans: [(Int, String)] = []
	@State private var over = ""
	@State private var kept = ""
	@State private var home: (String, SCNVector3, CGFloat)?

	var shown: String {
		chosen.isEmpty ? scope : chosen
	}

	var folder: String {
		!within.isEmpty ? within : model.atlas.isEmpty ? (model.repo.isEmpty ? model.root : model.repo) : model.atlas
	}

	var stacked: Bool {
		lens.isEmpty ? model.layers : lens == "layers"
	}

	static func degree(_ ties: [Tie]) -> [String: Int] {
		ties.filter { $0.rel != "contains" }.reduce(into: [String: Int]()) { sum, tie in
			sum[tie.from, default: 0] += 1
			sum[tie.to, default: 0] += 1
		}
	}

	static func tint(_ kind: String) -> NSColor {
		Sheet.tone(kinds.first { $0.0 == kind }?.2 ?? others[kind.utf8.reduce(0) { $0 + Int($1) } % others.count])
	}

	static func args(_ scope: String) -> [String] {
		let words = scope.split(separator: " ", maxSplits: 1).map(String.init)
		guard words.count > 1 else { return ["graph"] + words }
		return ["graph", words[0]] + (words[0] == "find" ? words[1].split(separator: " ").map(String.init) : [words[1]])
	}

	static func aim(_ node: Node) -> String? {
		switch node.kind {
		case "dir", "package", "file": return node.path.isEmpty ? nil : "box " + node.path
		case "symbol": return "box " + node.label
		default: return nil
		}
	}

	static func lay(_ nodes: [Node], _ ties: [Tie]) -> ([Galaxy.Spot], [(String, String)]) {
		var degree: [String: Int] = [:]
		for tie in ties {
			degree[tie.from, default: 0] += 1
			degree[tie.to, default: 0] += 1
		}
		func reach(_ count: Int) -> CGFloat {
			0.7 + 0.3 * sqrt(CGFloat(count))
		}
		let gold: CGFloat = 2.39996
		let known = Dictionary(nodes.map { ($0.id, $0) }) { first, _ in first }
		func home(_ node: Node) -> String {
			var up = known[node.parent]
			while let held = up, !["dir", "package", "plan"].contains(held.kind) {
				up = known[held.parent]
			}
			return up?.id ?? ""
		}
		let outer = nodes.filter { $0.kind == "dependency" || $0.kind == "external" }
		let homes = Dictionary(grouping: nodes.filter { !["project", "dir", "package", "plan", "dependency", "external"].contains($0.kind) && !home($0).isEmpty }, by: home)
		let groups = homes.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
		let anchors = Dictionary(uniqueKeysWithValues: groups.compactMap { group in known[group.key].map { (group.key, $0) } })
		let taken = Set(anchors.values.map(\.id) + outer.map(\.id) + groups.flatMap { $0.value.map(\.id) })
		let middle = nodes.filter { !taken.contains($0.id) }
		let wide = groups.map { reach($0.value.count) }.max() ?? 0
		let heart = middle.isEmpty ? 0 : 0.7 + 0.6 * sqrt(CGFloat(middle.count))
		let girth = groups.reduce(CGFloat(0)) { $0 + 2 * reach($1.value.count) + 0.6 }
		var ring = groups.count > 1 ? max(girth / (2 * .pi), wide * 1.2) : 0
		if heart > 0, !groups.isEmpty {
			ring = max(ring, heart + wide + 0.8)
		}
		let rim = max(max(ring + wide, heart) + 3, CGFloat(outer.count) * 0.55 / (2 * .pi))
		var at: [String: SCNVector3] = [:]
		for (n, group) in groups.enumerated() {
			let around = CGFloat(n) / CGFloat(groups.count) * .pi * 2
			let center = SCNVector3(ring * cos(around), 0, ring * sin(around))
			if let anchor = anchors[group.key] {
				at[anchor.id] = center
			}
			for (m, node) in group.value.enumerated() {
				let turn = CGFloat(m) * gold
				let out = 0.5 + 0.3 * sqrt(CGFloat(m + 1))
				at[node.id] = SCNVector3(center.x + out * cos(turn), CGFloat(m % 5 - 2) * 0.2, center.z + out * sin(turn))
			}
		}
		for (m, node) in middle.enumerated() {
			let turn = CGFloat(m) * gold
			let out = heart * sqrt(CGFloat(m) / CGFloat(middle.count))
			at[node.id] = SCNVector3(out * cos(turn), (lift[node.kind] ?? 0) + CGFloat(m % 3 - 1) * 0.15, out * sin(turn))
		}
		for (n, node) in outer.enumerated() {
			let around = CGFloat(n) / CGFloat(outer.count) * .pi * 2
			at[node.id] = SCNVector3(rim * cos(around), CGFloat(n % 3 - 1) * 0.7, rim * sin(around))
		}
		let named = Set(nodes.sorted { (degree[$0.id] ?? 0, $1.id) > (degree[$1.id] ?? 0, $0.id) }.prefix(40).map(\.id))
		let spots = nodes.compactMap { node -> Galaxy.Spot? in
			guard let place = at[node.id] else { return nil }
			let base = tint(node.kind)
			let tone = node.state == "planned" ? base.blended(withFraction: 0.55, of: NSColor(white: 0.3, alpha: 1)) ?? base : base
			let site = node.path.isEmpty ? "" : node.path + (node.line.map { ":\($0)" } ?? "")
			return Galaxy.Spot(id: node.id, kind: node.kind, title: node.label, detail: [site, node.note].filter { !$0.isEmpty }.joined(separator: "\n"), color: tone, size: min(0.24, 0.03 + 0.032 * log2(1 + CGFloat(degree[node.id] ?? 0))),
				at: place, live: false, label: named.contains(node.id) ? String(node.label.prefix(28)) : "", target: node.path)
		}
		var once: Set<String> = []
		let links = ties.filter { at[$0.from] != nil && at[$0.to] != nil && once.insert($0.from + ">" + $0.to).inserted }.map { ($0.from, $0.to) }
		return (spots, links)
	}

	static func band(_ node: Node) -> String {
		node.kind == "dir" ? "folder" : node.kind == "symbol" ? (node.form.isEmpty ? "symbol" : node.form) : node.kind
	}

	static func tier(_ nodes: [Node]) -> Tier {
		let known = Set(nodes.map(\.id))
		var kids: [String: [Node]] = [:]
		var tops: [Node] = []
		for node in nodes.sorted(by: { ($0.kind, $0.label) < ($1.kind, $1.label) }) {
			if known.contains(node.parent) {
				kids[node.parent, default: []].append(node)
			} else {
				tops.append(node)
			}
		}
		let layers = Array(Set(nodes.map(\.layer))).sorted()
		var out = Tier()
		out.deep = Array(repeating: 1, count: layers.count)
		func walk(_ node: Node) {
			let held = kids[node.id] ?? []
			guard !held.isEmpty else {
				out.slots[node.id] = out.width + 0.5
				out.width += 1
				return
			}
			let start = out.width
			let leaves = held.filter { kids[$0.id] == nil }
			for (at, leaf) in leaves.enumerated() {
				out.slots[leaf.id] = start + CGFloat(at / Tier.stack) + 0.5
				out.drops[leaf.id] = at % Tier.stack
				let row = layers.firstIndex(of: leaf.layer) ?? 0
				out.deep[row] = max(out.deep[row], min(leaves.count, Tier.stack))
			}
			out.width += CGFloat((leaves.count + Tier.stack - 1) / Tier.stack)
			held.filter { kids[$0.id] != nil }.forEach(walk)
			out.slots[node.id] = (start + out.width) / 2
		}
		tops.forEach(walk)
		for node in nodes {
			out.rows[node.id] = layers.firstIndex(of: node.layer) ?? 0
		}
		out.bands = layers.map { layer in
			var seen: [String] = []
			for node in nodes where node.layer == layer && !seen.contains(band(node)) {
				seen.append(band(node))
			}
			return seen.joined(separator: " · ")
		}
		return out
	}

	func layerPick(_ node: Node) {
		if let aim = Drawing.aim(node) {
			chosen = aim
		} else {
			pick(node.id)
		}
	}

	func climb(_ node: Node) {
		if node.kind == "project" {
			chosen = "repo"
		} else if let aim = Drawing.aim(node) {
			chosen = aim
		}
	}

	var trail: some View {
		let known = Dictionary(nodes.map { ($0.id, $0) }) { first, _ in first }
		var chain: [Node] = []
		var up = known[base]
		while let node = up {
			chain.insert(node, at: 0)
			up = known[node.parent]
		}
		return HStack(spacing: 4) {
			ForEach(Array(chain.enumerated()), id: \.element.id) { at, node in
				if at > 0 {
					Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim)
				}
				Hover { over in
					Text(node.kind == "dir" ? (node.label as NSString).lastPathComponent : node.label).font(.system(size: 11, weight: node.id == base ? .semibold : .regular)).foregroundStyle(node.id == base ? Ink.fg : over ? Color.white : Ink.dim).lineLimit(1)
						.padding(.horizontal, 6).padding(.vertical, 2)
						.background(RoundedRectangle(cornerRadius: Ink.chip).fill(over ? Ink.hover : Color.clear))
						.contentShape(Rectangle())
						.cursor(.pointingHand).onTapGesture { climb(node) }
				}
				.tip(node.path.isEmpty ? node.label : node.path)
			}
			Spacer(minLength: 0)
		}
		.padding(.horizontal, 10).padding(.vertical, 3).background(Ink.pane)
	}

	static let glyphs = ["project": "shippingbox", "package": "cube", "dir": "folder", "file": "doc.text", "symbol": "curlybraces", "dependency": "link", "external": "globe", "task": "checkmark.square", "record": "bookmark", "question": "questionmark.bubble", "plan": "map", "solution": "lightbulb", "worktree": "arrow.triangle.branch", "session": "terminal", "agent": "cpu", "tool": "wrench.adjustable", "command": "chevron.left.forwardslash.chevron.right", "skill": "sparkles"]

	func box(_ node: Node, _ width: CGFloat, _ height: CGFloat, _ links: Int) -> some View {
		let tint = Color(nsColor: Drawing.tint(node.kind))
		let root = node.id == base
		let held = over == node.id
		return HStack(alignment: .top, spacing: 5) {
			Image(systemName: Drawing.glyphs[node.kind] ?? "circle").font(.system(size: 10, weight: .medium)).foregroundStyle(tint).frame(width: 12, height: 12)
			VStack(alignment: .leading, spacing: 1) {
				Text(node.kind == "dir" || node.kind == "file" ? (node.label as NSString).lastPathComponent : node.label).font(.system(size: 11, weight: .semibold)).lineLimit(1).truncationMode(.middle)
				Text(["worktree", "session", "agent", "tool", "command", "skill"].contains(node.kind) && !node.note.isEmpty ? node.note : Drawing.band(node)).font(.system(size: 8.5)).foregroundStyle(Ink.dim).lineLimit(1)
			}
			Spacer(minLength: 0)
			if links > 0 {
				Text("\(links)").font(.system(size: 8.5, weight: .semibold)).monospacedDigit().foregroundStyle(tint).padding(.horizontal, 4).padding(.vertical, 1).background(Capsule().fill(tint.opacity(0.18)))
			}
		}
		.padding(.horizontal, 6).padding(.vertical, 5)
		.frame(width: width, height: height)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.slab))
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(tint.opacity(held ? 0.3 : 0.1)))
		.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(root ? Ink.accent : tint.opacity(held ? 1 : 0.5), lineWidth: root ? 2 : 1))
		.opacity(node.state == "planned" ? 0.6 : 1)
		.contentShape(Rectangle())
		.onHover { inside in
			over = inside ? node.id : ""
			if inside { kept = node.id }
		}
		.onTapGesture(count: 2) { pick(node.id) }
		.onTapGesture { layerPick(node) }
	}

	var layered: some View {
		let tier = tiered
		let known = Dictionary(nodes.map { ($0.id, $0) }) { first, _ in first }
		let degree = degrees
		return GeometryReader { area in
			let across = min(max(area.size.width / 6, 120), 190)
			let down = min(max(area.size.height / 5, 56), 84)
			let pitch = down * 0.72
			let gutter = across * 0.7
			let wide = gutter + tier.width * across
			let tall = tier.deep.map { down + CGFloat($0 - 1) * pitch }
			let tops = tall.indices.map { tall[..<$0].reduce(0, +) }
			let high = max(tall.reduce(0, +), down)
			let fit = whole ? min(1, area.size.width / max(wide, 1), area.size.height / max(high, 1)) : min(1, max(0.75, area.size.width / max(wide, 1)))
			let level = min(8, max(0.05, fit * zoom * pinch))
			let spot = { (id: String) -> CGPoint in
				let row = tier.rows[id] ?? 0
				return CGPoint(x: gutter + (tier.slots[id] ?? 0) * across, y: (row < tops.count ? tops[row] : 0) + down / 2 + CGFloat(tier.drops[id] ?? 0) * pitch)
			}
			ScrollView([.horizontal, .vertical]) {
				ZStack(alignment: .topLeading) {
					ForEach(Array(tier.bands.enumerated()), id: \.offset) { at, name in
						Rectangle().fill(at % 2 == 0 ? Color.white.opacity(0.025) : Color.clear).frame(width: wide, height: tall[at]).position(x: wide / 2, y: tops[at] + tall[at] / 2)
						Text(name.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.6).foregroundStyle(Ink.dim).lineLimit(2)
							.frame(width: gutter - 10, height: 30, alignment: .topLeading).contentShape(Rectangle()).tip(name).position(x: 5 + (gutter - 10) / 2, y: tops[at] + 21)
					}
					Canvas { context, _ in
						let half = down * 0.32
						for node in nodes where tier.slots[node.parent] != nil && (tier.drops[node.id] ?? 0) == 0 {
							let from = spot(node.parent), to = spot(node.id)
							let mid = to.y - down / 2
							var line = Path()
							line.move(to: CGPoint(x: from.x, y: from.y + half))
							line.addLine(to: CGPoint(x: from.x, y: mid))
							line.addLine(to: CGPoint(x: to.x, y: mid))
							line.addLine(to: CGPoint(x: to.x, y: to.y - half))
							context.stroke(line, with: .color(Color.white.opacity(0.22)), lineWidth: 1)
						}
						for tie in ties where tie.rel != "contains" && known[tie.from]?.parent != tie.to && known[tie.to]?.parent != tie.from {
							guard tier.slots[tie.from] != nil, tier.slots[tie.to] != nil else { continue }
							let held = tie.from == over || tie.to == over
							var line = Path()
							let a = spot(tie.from), b = spot(tie.to)
							let bend = max(abs(b.y - a.y) * 0.5, down * 0.5)
							line.move(to: a)
							line.addCurve(to: b, control1: CGPoint(x: a.x, y: a.y + bend), control2: CGPoint(x: b.x, y: b.y - bend))
							context.stroke(line, with: .color(Color(nsColor: Drawing.tint(tie.rel == "imports" ? "dependency" : known[tie.to]?.kind ?? "symbol")).opacity(held ? 1 : over.isEmpty ? 0.45 : 0.12)), style: StrokeStyle(lineWidth: held ? 1.6 : 0.8, dash: [3, 3]))
						}
					}
					.frame(width: wide, height: high).allowsHitTesting(false)
					ForEach(nodes, id: \.id) { node in
						box(node, across * 0.88, down * 0.64, degree[node.id] ?? 0).position(spot(node.id))
					}
				}
				.frame(width: wide, height: high)
				.scaleEffect(level, anchor: .topLeading)
				.frame(width: wide * level, height: high * level, alignment: .topLeading)
				.padding(.bottom, area.size.height * 0.2).padding(.trailing, area.size.width * 0.04)
				.background(Thin())
			}
			.scrollIndicators(.visible)
			.overlay(alignment: .topTrailing) {
				if wide * level > area.size.width * 1.2 {
					Canvas { context, size in
						for node in nodes {
							let at = spot(node.id)
							context.fill(Path(CGRect(x: at.x / wide * size.width - 1.5, y: at.y / high * size.height - 1, width: 3, height: 2)), with: .color(Color(nsColor: Drawing.tint(node.kind))))
						}
					}
					.frame(width: 180, height: 180 * min(1, max(0.2, high / wide)))
					.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.slab.opacity(0.9)))
					.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.line, lineWidth: 1))
					.padding(10).allowsHitTesting(false)
				}
			}
			.gesture(MagnifyGesture().onChanged { pinch = $0.magnification }.onEnded { done in
				zoom = min(20, max(0.3, zoom * done.magnification))
				pinch = 1
			})
		}
	}

	func load() {
		let scope = shown
		let dir = folder
		let off = muted
		let zoomed = zoomed
		let builds = !lens.isEmpty
		loading = true
		DispatchQueue.global().async {
			let ran = call(Drawing.cli, Drawing.args(scope) + ["--json", "--limit", "160"], dir: dir.isEmpty ? nil : dir)
			let found = (try? JSONSerialization.jsonObject(with: ran.out)) as? [String: Any]
			let said = String(decoding: ran.err, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			let got = (found?["nodes"] as? [[String: Any]] ?? []).map { one in
				Node(id: one["id"] as? String ?? "", kind: one["kind"] as? String ?? "", label: one["label"] as? String ?? "", parent: one["parent"] as? String ?? "", layer: one["layer"] as? Int ?? 0, form: one["form"] as? String ?? "", note: one["note"] as? String ?? "", path: one["path"] as? String ?? "", line: one["line"] as? Int, state: one["state"] as? String ?? "")
			}
			let tied = (found?["edges"] as? [[String: Any]] ?? []).map { one in
				Tie(from: one["from"] as? String ?? "", to: one["to"] as? String ?? "", rel: one["rel"] as? String ?? "", weight: one["weight"] as? Int ?? 1)
			}
			let visible = got.filter { !off.contains($0.kind) }
			let spread = Drawing.lay(visible, tied)
			let tier = Drawing.tier(visible)
			let degree = Drawing.degree(tied)
			let far = spread.0.map { hypot($0.at.x, $0.at.z) }.max() ?? 0
			DispatchQueue.main.async {
				guard scope == shown, dir == folder else { return }
				if builds, found == nil, !dir.isEmpty, said.contains("no index") {
					model.reindex(dir, once: true)
				}
				loaded = got
				nodes = visible
				zoom = zoomed
				ties = tied
				laid = spread
				tiered = tier
				degrees = degree
				title = found?["title"] as? String ?? ""
				base = found?["root"] as? String ?? ""
				problem = dir.isEmpty ? "no repo is open" : found == nil ? (said.isEmpty ? "slybar graph " + scope + " answered nothing in " + (dir as NSString).lastPathComponent : said) : got.isEmpty ? "nothing to draw for " + scope : ""
				kept = ""
				camera.zoomed = zoomed
				home = (scope + "\t\(Date().timeIntervalSince1970)", SCNVector3(0, 0, 0), min(90, max(1.5, min(90, max(8, far * 2.4 + 4)) / zoomed)))
				loading = false
			}
		}
	}

	func listPlans() {
		let dir = folder
		DispatchQueue.global().async {
			let ran = call(Drawing.cli, ["graph", "plan", "list", "--json"], dir: dir.isEmpty ? nil : dir)
			let found = String(decoding: ran.out, as: UTF8.self).split(separator: "\n").compactMap { line in
				(try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any]
			}.compactMap { one in
				(one["id"] as? Int).map { ($0, one["title"] as? String ?? "") }
			}
			DispatchQueue.main.async {
				guard dir == folder else { return }
				plans = found
			}
		}
	}

	func source(_ flag: String, _ name: String) {
		let scope = shown
		let dir = folder
		DispatchQueue.global().async {
			let ran = call(Drawing.cli, Drawing.args(scope) + [flag, "--limit", "400"], dir: dir.isEmpty ? nil : dir)
			let text = String(decoding: ran.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			DispatchQueue.main.async {
				guard ran.code == 0, !text.isEmpty else {
					model.status = "slybar graph " + scope + " gave no " + name + " source"
					return
				}
				copy(text)
				model.status = name + " source of " + scope + " copied"
			}
		}
	}

	func mute(_ kind: String) {
		if muted.contains(kind) {
			muted.remove(kind)
		} else {
			muted.insert(kind)
		}
		let all = loaded, off = muted, tied = ties
		DispatchQueue.global().async {
			let visible = all.filter { !off.contains($0.kind) }
			let spread = Drawing.lay(visible, tied)
			let tier = Drawing.tier(visible)
			DispatchQueue.main.async {
				guard off == muted, all.map(\.id) == loaded.map(\.id) else { return }
				nodes = visible
				laid = spread
				tiered = tier
			}
		}
	}

	func pick(_ id: String) {
		guard let node = nodes.first(where: { $0.id == id }) else { return }
		let inside = folder
		if node.kind == "task" {
			model.kitOpen = false
			model.boardOpen = false
			model.memoryOpen = false
			DispatchQueue.global().async {
				let text = taskText(inside, String(node.id.dropFirst(5)))
				DispatchQueue.main.async { model.converse(nil, node.label, "", text) }
			}
			return
		}
		if node.kind == "project", !node.path.isEmpty, !(inside + "/").hasPrefix(node.path + "/") {
			model.adopt(node.path)
			return
		}
		let places = node.path.hasPrefix("/") ? [node.path] : [inside + "/" + node.path]
		let empty = node.path.isEmpty
		DispatchQueue.global(qos: .userInitiated).async {
			let file = empty ? nil : places.first { place in
				var folder: ObjCBool = false
				return FileManager.default.fileExists(atPath: place, isDirectory: &folder) && !folder.boolValue
			}
			DispatchQueue.main.async {
				if let file {
					model.kitOpen = false
					model.boardOpen = false
					model.memoryOpen = false
					model.inspected = ""
					model.graphed = ""
					model.jump(file, node.line)
				} else if let aim = Drawing.aim(node) {
					chosen = aim
				}
			}
		}
	}

	func choice(_ name: String, _ value: String, _ tip: String) -> some View {
		Hover { over in
			Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(shown == value ? Ink.fg : over ? Color.white : Ink.dim)
				.padding(.horizontal, 7).padding(.vertical, 3)
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(shown == value ? Ink.accent.opacity(0.22) : Color.clear))
				.contentShape(Rectangle())
				.cursor(.pointingHand).onTapGesture { chosen = value }
		}
		.tip(tip)
	}

	func find() {
		let text = term.trimmingCharacters(in: .whitespacesAndNewlines)
		if !text.isEmpty {
			chosen = "find " + text
		}
	}

	var strip: some View {
		HStack(spacing: 8) {
			if lens.isEmpty {
				Toggles {
					choice("Work", "work", "The worktrees, tasks and sessions of this repo: which tools each model called, what it ran and which files it read and edited, with when")
					choice("Code", "repo", "The folders, files and functions of this repo and what each calls, uses and imports")
					choice("Dependencies", "external", "What this repo imports from outside it")
					choice("Projects", "all", "Every indexed project and which depends on which")
					if !model.file.isEmpty {
						choice("File", "box " + model.file, "The open file with its symbols, callers, dependencies, tasks and records")
					}
				}
			}
			Menu {
				if plans.isEmpty {
					Button("No plans in this repo") {}.disabled(true)
				}
				ForEach(plans, id: \.0) { plan in
					Button("#\(plan.0) " + plan.1) { chosen = "plan \(plan.0)" }
				}
			} label: {
				Image(systemName: "square.stack.3d.up").font(.system(size: 12)).foregroundStyle(shown.hasPrefix("plan ") ? Ink.accent : Ink.dim)
				if shown.hasPrefix("plan ") {
					Text(shown).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.accent)
				}
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("The plans drawn in this repo")
			TextField("Find words or /regexp/", text: $term)
				.textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 12)).padding(.horizontal, 8).padding(.vertical, 3)
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well)).frame(maxWidth: 220)
				.onSubmit { find() }
			if lens.isEmpty {
				Toggles {
					Icon(name: "circle.hexagongrid", on: !model.layers, tip: "Web: the graph in 3D, clustered by the folder that holds each node") { model.layers = false }
					Icon(name: "list.bullet.indent", on: model.layers, tip: "Layers: the graph top down, one band per layer, parents joined to what they contain") { model.layers = true }
				}
			}
			Text(loading ? "reading the index" : problem.isEmpty ? title + " · \(nodes.count) nodes · \(ties.count) edges" : problem)
				.font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
			Spacer(minLength: 8)
			if stacked {
				Icon(name: "arrow.up.left.and.arrow.down.right", on: whole, tip: "Fit the whole graph in the pane") {
					whole.toggle()
					zoom = 1
				}
				Icon(name: "minus.magnifyingglass", tip: "Zoom out, or pinch") { zoom = max(0.3, zoom / 1.25) }
				Icon(name: "plus.magnifyingglass", tip: "Zoom in, or pinch") { zoom = min(20, zoom * 1.25) }
			}
			Menu {
				Button("Copy as D2") { source("--d2", "D2") }
				Button("Copy as Mermaid") { source("--mermaid", "Mermaid") }
			} label: {
				Image(systemName: "square.and.arrow.up").font(.system(size: 12)).foregroundStyle(Ink.dim)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).focusable(false).focusEffectDisabled().fixedSize().cursor(.pointingHand).tip("Export this graph")
		}
		.padding(.horizontal, 10).padding(.vertical, 5).background(Ink.pane)
	}

	func header(_ node: Node) -> some View {
		let tied = ties.filter { $0.from == node.id || $0.to == node.id }
		let rels = Dictionary(grouping: tied, by: \.rel).map { $0.key + " " + String($0.value.reduce(0) { $0 + $1.weight }) }.sorted().joined(separator: " · ")
		let color = Color(nsColor: Drawing.tint(node.kind))
		return VStack(alignment: .leading, spacing: 2) {
			HStack(spacing: 7) {
				Circle().fill(color).frame(width: 8, height: 8).shadow(color: color, radius: 4)
				Text(node.kind.uppercased()).font(.system(size: 9.5, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
				Text(node.label).font(.system(size: 12, weight: .semibold)).lineLimit(2)
				if !node.state.isEmpty {
					Text(node.state).font(.system(size: 9.5, weight: .medium)).foregroundStyle(Ink.dim).padding(.horizontal, 5).background(Capsule().fill(Ink.hover))
				}
				if let aim = Drawing.aim(node) {
					Icon(name: "scope", on: shown == aim, size: 10, tip: "Draw " + aim) { chosen = aim }
				}
			}
			if !node.note.isEmpty {
				Text(node.note).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(3).padding(.leading, 15)
			}
			if !node.path.isEmpty {
				Text(node.path + (node.line.map { ":\($0)" } ?? "")).font(.system(size: 11)).foregroundStyle(Ink.accent).lineLimit(1).truncationMode(.head).padding(.leading, 15)
			}
			Text(tied.isEmpty ? "no links" : "\(tied.count) links · " + rels).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(2).padding(.leading, 15)
		}
		.padding(8)
		.frame(maxWidth: 460, alignment: .leading)
		.background(RoundedRectangle(cornerRadius: Ink.group).fill(Ink.pane))
	}

	var body: some View {
		let counted = Dictionary(grouping: loaded, by: \.kind).mapValues(\.count)
		let known = Drawing.kinds.map(\.0)
		let present = known.filter { counted[$0] != nil } + counted.keys.filter { !known.contains($0) }.sorted()
		let node = nodes.first { $0.id == (stacked || !over.isEmpty ? over : kept) }
		VStack(spacing: 0) {
			if !page {
				strip
				Rectangle().fill(Ink.line).frame(height: 1)
			}
			if stacked {
				trail
			}
			ZStack(alignment: .topLeading) {
				if stacked {
					layered.background(Ink.slab.opacity(0.55))
				} else {
					Graph(spots: laid.0, links: laid.1, flashes: [:], hover: { id in
						over = id
						if !id.isEmpty { kept = id }
					}, pick: pick, read: { spot in { spot.detail } }, home: home, moved: { camera.far = $0; camera.aim = $1 })
				}
				if nodes.isEmpty {
					Text(loading ? "reading the index" : problem).font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, maxHeight: .infinity)
						.allowsHitTesting(false)
				}
				if let node {
					header(node).fixedSize(horizontal: false, vertical: true).offset(x: stacked ? pointer.x + 16 : page ? -10 : 10, y: stacked ? pointer.y + 18 : 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: page && !stacked ? .topTrailing : .topLeading).allowsHitTesting(!stacked)
				}
				VStack(alignment: .leading, spacing: 0) {
					if !page {
						Spacer(minLength: 0)
					}
					(page ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))) {
						ForEach(present, id: \.self) { kind in
							HStack(spacing: 5) {
								Circle().fill(Color(nsColor: Drawing.tint(kind))).frame(width: 6, height: 6).shadow(color: Color(nsColor: Drawing.tint(kind)), radius: 3)
								Text("\(counted[kind] ?? 0) " + (Drawing.kinds.first { $0.0 == kind }?.1 ?? kind)).monospacedDigit().lineLimit(1).fixedSize()
							}
							.opacity(muted.contains(kind) ? 0.4 : 1).contentShape(Rectangle())
							.onTapGesture { if page { mute(kind) } }
						}
						if !page {
							Spacer(minLength: 8)
							Text(stacked ? "scroll pans · pinch zooms · click zooms in · double click opens" : "drag orbits · pinch zooms · click opens").lineLimit(1).foregroundStyle(Ink.dim)
						}
					}
					.font(.system(size: 11)).foregroundStyle(Ink.fg)
					.padding(.horizontal, 8).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: Ink.chip).fill(Ink.slab)).overlay(RoundedRectangle(cornerRadius: Ink.chip).strokeBorder(Ink.line, lineWidth: 1))
				}
				.padding(10)
				.allowsHitTesting(page)
			}
			.onContinuousHover { phase in
				if case .active(let at) = phase {
					pointer = at
					inside = true
				} else {
					inside = false
				}
			}
		}
		.clipShape(RoundedRectangle(cornerRadius: Ink.card))
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1))
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.onAppear {
			shape = lens
			load()
			listPlans()
			wheel = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
				guard inside, lens.isEmpty ? model.layers : shape == "layers", !event.modifierFlags.intersection([.command, .control]).isEmpty else { return event }
				zoom = min(20, max(0.3, zoom * (1 + event.scrollingDeltaY * 0.01)))
				return nil
			}
		}
		.onDisappear {
			wheel.map(NSEvent.removeMonitor)
			wheel = nil
		}
		.onChange(of: scope) { chosen = "" }
		.onChange(of: lens) { shape = lens }
		.onChange(of: shown) { load() }
		.onChange(of: within) {
			load()
			listPlans()
		}
		.onChange(of: zoomed) {
			let ratio = zoomed / camera.zoomed
			camera.zoomed = zoomed
			zoom = zoomed
			home = ("zoom\(zoomed)", camera.aim, min(90, max(1.5, camera.far / ratio)))
		}
		.onChange(of: model.repo) {
			load()
			listPlans()
		}
		.onChange(of: model.atlas) {
			load()
			listPlans()
		}
		.onChange(of: model.indexed) {
			load()
			listPlans()
		}
	}
}

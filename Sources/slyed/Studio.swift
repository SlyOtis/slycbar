import AppKit
import SwiftUI

final class Studio: ObservableObject {
	static let takes = ["palette", "type", "layout", "motion", "components"]
	@Published var store = ""
	@Published var boards: [Mood] = []
	@Published var shots: [Shot] = []
	@Published var concepts: [Concept] = []
	@Published var board = 0
	@Published var part = "canvas"
	@Published var at = -1
	@Published var picked: Set<Int> = []
	@Published var zoom = 150.0
	@Published var opened = 0
	@Published var region: CGRect?
	@Published var concept = 0
	@Published var compare: Set<Int> = []
	@Published var look = Look()
	@Published var busy = ""
	@Published var sketches: [Sketch] = []
	@Published var strands: [(String, String)] = []
	@Published var laid: [String: CGPoint] = [:]
	@Published var placed: [String: CGPoint] = [:]
	@Published var hint = ""
	@Published var captured: [String: [Capture]] = [:]
	@Published var listed = ""
	var root = ""
	var load: () -> Void = {}
	var add: ([String]) -> Void = { _ in }
	var drop: ([NSItemProvider]) -> Void = { _ in }
	var paste: () -> Void = {}
	var files: () -> Void = {}
	var make: () -> Void = {}
	var take: (Int, Int, [String]) -> Void = { _, _, _ in }
	var finding: (Int, String) -> Void = { _, _ in }
	var pin: () -> Void = {}
	var round: () -> Void = {}
	var keep: () -> Void = {}
	var remove: () -> Void = {}
	var capture: (Sketch) -> Void = { _ in }

	var shown: [Shot] {
		shots.filter { $0.board == board }
	}

	var pins: [Pin] {
		shown.flatMap(\.pins).sorted { $0.n < $1.n }
	}

	var current: Concept? {
		concepts.first { $0.id == concept }
	}

	var mood: Mood? {
		boards.first { $0.id == board }
	}

	var count: Int {
		part == "grid" ? shown.count : part == "findings" ? pins.count : part == "concepts" ? concepts.count : 0
	}

	var compared: [Concept] {
		let set = concepts.filter { compare.contains($0.id) }
		return Array((set.count >= 2 ? set : concepts).prefix(4))
	}

	func slot(_ id: String) -> String {
		"split.design." + root + "#" + id
	}

	static func view(_ signature: String) -> Bool {
		guard let colon = signature.firstIndex(of: ":") else { return false }
		return signature[signature.index(after: colon)...].split(whereSeparator: { ", {".contains($0) }).contains("View")
	}

	static func lay(_ all: [Sketch], _ ties: [(String, String)]) -> [String: CGPoint] {
		var out: [String: CGPoint] = [:]
		let code = all.filter { $0.kind != "inspiration" }
		let below = Dictionary(grouping: ties, by: \.0).mapValues { $0.map(\.1) }
		let above = Dictionary(grouping: ties, by: \.1).mapValues { $0.map(\.0) }
		var depth: [String: Int] = [:]
		var queue = code.filter { $0.kind == "screen" }.map(\.id)
		queue.forEach { depth[$0] = 0 }
		var at = 0
		while at < queue.count {
			let id = queue[at]
			at += 1
			for next in below[id] ?? [] where depth[next] == nil {
				depth[next] = depth[id, default: 0] + 1
				queue.append(next)
			}
		}
		let columns = Dictionary(grouping: code) { depth[$0.id] ?? (queue.isEmpty ? 0 : 1) }
		var edge = 0.1
		for level in columns.keys.sorted() {
			func mean(_ one: Sketch) -> Double {
				let up = (above[one.id] ?? []).compactMap { out[$0]?.y }
				return up.isEmpty ? 2 : up.reduce(0, +) / Double(up.count)
			}
			let members = (columns[level] ?? []).sorted { (mean($0), $0.label) < (mean($1), $1.label) }
			let tall = members.contains { $0.kind == "screen" } ? 3 : 8
			for (n, one) in members.enumerated() {
				out[one.id] = CGPoint(x: edge + Double(n / tall) * 0.19, y: 0.1 + Double(n % tall) * 0.9 / Double(tall))
			}
			edge += Double((members.count + tall - 1) / tall) * 0.19 + 0.06
		}
		var row = -1
		var group = ""
		var column = 0
		let start = code.isEmpty ? 0.1 : edge + 0.08
		for one in all.filter({ $0.kind == "inspiration" }).sorted(by: { ($0.group, $0.image) < ($1.group, $1.image) }) {
			if one.group != group || column == 3 {
				row += 1
				column = 0
				group = one.group
			}
			out[one.id] = CGPoint(x: start + Double(column) * 0.19, y: 0.1 + Double(row) * 0.3)
			column += 1
		}
		return out
	}

	static func read(_ dir: String, _ shots: [Shot], _ boards: [Mood]) -> (root: String, sketches: [Sketch], strands: [(String, String)], laid: [String: CGPoint], captured: [String: [Capture]], hint: String) {
		let first = String(decoding: git(dir, ["worktree", "list", "--porcelain"]).out, as: UTF8.self).split(separator: "\n").first.map(String.init) ?? ""
		let root = first.hasPrefix("worktree ") ? String(first.dropFirst(9)) : dir
		let store = library()
		let project = store?.rows("SELECT id FROM projects WHERE root = ?", [root]).first?.int(0)
		var parts: [Sketch] = []
		var ties: [(String, String)] = []
		if let store, let project {
			for row in store.rows("SELECT s.id, s.name, f.path, s.line, s.signature FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.kind = 'type' AND f.path LIKE '%.swift' AND s.signature LIKE '%View%'", [project]) where view(row.text(4)) {
				parts.append(Sketch(id: "v:\(row.int(0))", kind: "component", label: row.text(1), path: row.text(2), line: row.int(3)))
			}
			let named = Dictionary(grouping: parts, by: \.label)
			let held = Set(parts.map(\.id))
			for row in store.rows("SELECT DISTINCT coalesce(c.container, c.name), cf.path, t.id FROM refs r JOIN symbols c ON c.id = r.caller_id JOIN files cf ON cf.id = c.file_id JOIN symbols t ON t.id = r.symbol_id WHERE cf.project_id = ? AND cf.path LIKE '%.swift' AND t.kind = 'type' AND t.signature LIKE '%View%'", [project]) {
				let to = "v:\(row.int(2))"
				let owners = named[row.text(0)] ?? []
				if let from = owners.count == 1 ? owners.first : owners.first(where: { $0.path == row.text(1) }), from.id != to, held.contains(to) {
					ties.append((from.id, to))
				}
			}
			for row in store.rows("SELECT id, path FROM files WHERE project_id = ? AND (path LIKE '%.svelte' OR path LIKE '%.vue' OR path LIKE '%.tsx' OR path LIKE '%.jsx')", [project]) {
				let file = (row.text(1) as NSString).lastPathComponent
				let stem = (file as NSString).deletingPathExtension
				let folder = ((row.text(1) as NSString).deletingLastPathComponent as NSString).lastPathComponent
				parts.append(Sketch(id: "f:\(row.int(0))", kind: "component", label: stem.hasPrefix("+") || ["index", "page", "layout"].contains(stem.lowercased()) ? folder + "/" + stem : stem, path: row.text(1)))
			}
			let files = Set(parts.filter { $0.id.hasPrefix("f:") }.map(\.id))
			for row in store.rows("SELECT from_id, to_id FROM file_links WHERE project_id = ? AND (refs > 0 OR imports > 0)", [project]) where row.int(0) != row.int(1) && files.contains("f:\(row.int(0))") && files.contains("f:\(row.int(1))") {
				ties.append(("f:\(row.int(0))", "f:\(row.int(1))"))
			}
		}
		var seen: Set<String> = []
		ties = ties.filter { seen.insert($0.0 + ">" + $0.1).inserted }
		if parts.count > 200 {
			var degree: [String: Int] = [:]
			for tie in ties {
				degree[tie.0, default: 0] += 1
				degree[tie.1, default: 0] += 1
			}
			let kept = Set(parts.sorted { (degree[$0.id] ?? 0, $1.id) > (degree[$1.id] ?? 0, $0.id) }.prefix(200).map(\.id))
			parts = parts.filter { kept.contains($0.id) }
			ties = ties.filter { kept.contains($0.0) && kept.contains($0.1) }
		}
		let into = Set(ties.map(\.1))
		let out = Set(ties.map(\.0))
		for (at, one) in parts.enumerated() where out.contains(one.id) && !into.contains(one.id) {
			parts[at] = Sketch(id: one.id, kind: "screen", label: one.label, path: one.path, line: one.line)
		}
		let screened = Set(boards.filter { $0.kind == "screens" }.map(\.id))
		let linked = Dictionary(((try? JSONSerialization.jsonObject(with: call(NSHomeDirectory() + "/.local/bin/slybar", ["design", "graph", "--json"], dir: root).out)) as? [[String: Any]] ?? []).map { ($0["screen"] as? String ?? "", $0) }, uniquingKeysWith: { first, _ in first })
		var shown: [String: [Capture]] = [:]
		if let project, let graph = Insight.graph() {
			for row in graph.rows("SELECT source, target, path, to_char(at AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') FROM edges WHERE project = $1::int AND source_kind = 'screen' AND rel = 'shows' AND target_kind = 'image' ORDER BY seq", [project]) {
				shown[row.text(0), default: []].append(Capture(id: Int(row.text(1)) ?? 0, round: Int(row.text(2)) ?? 0, at: row.text(3)))
			}
		}
		var captured: [String: [Capture]] = [:]
		for (at, one) in parts.enumerated() {
			let name = one.path + "#" + one.label
			guard let tree = linked[name], let image = tree["image"] as? Int else { continue }
			parts[at] = Sketch(id: one.id, kind: "screen", label: one.label, image: image, width: tree["width"] as? Int ?? 1, height: tree["height"] as? Int ?? 1, path: one.path, line: one.line, captures: tree["images"] as? Int ?? 0, revisions: tree["revisions"] as? Int ?? 0)
			captured[one.id] = (shown[name] ?? []).sorted { $0.id > $1.id }
		}
		let tied = Set(shown.values.flatMap { $0.map(\.id) })
		let unmatched = shots.filter { screened.contains($0.board) && !tied.contains($0.id) }.sorted { $0.id < $1.id }.map { shot in
			Sketch(id: "i:\(shot.id)", kind: "screen", label: (shot.name as NSString).deletingPathExtension, image: shot.id, width: shot.width, height: shot.height)
		}
		let ink = shots.filter { !screened.contains($0.board) }.map { shot in
			Sketch(id: "i:\(shot.id)", kind: "inspiration", label: (shot.name as NSString).deletingPathExtension, image: shot.id, width: shot.width, height: shot.height, group: boards.first { $0.id == shot.board }?.name ?? "")
		}
		let all = parts + unmatched + ink
		let hint = project == nil && shots.isEmpty ? "Nothing to draw: slybar index builds the code index, slybar design shot <url|file.html> adds the first screenshot" : project == nil ? "No code index of this project: slybar index builds it" : shots.isEmpty ? "No screenshot: slybar design shot <url|file.html> captures a screen" : ""
		return (root, all, ties, lay(all, ties), captured, hint)
	}
}

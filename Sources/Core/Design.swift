import CoreGraphics
import CryptoKit
import Foundation
import Store
import ImageIO
import UniformTypeIdentifiers

public enum Design {
	static let usage = "usage: slybar design [--json]|add <file|url>... [--board name] [--note text] [--source where] [--licence l] [--author a]|shot <url|file.html>... [--board name] [--note text] [--width px] [--height px] [--screen symbol|name]|tie <image> <screen>|capture <task>|graph [--json]|note <image> <text>|drop <image>...|pin <image> --x f --y f --w f --h f --text t|finding <pin>|--n <number> [--board name] [--status resolved|present|partial|unverified] [--text t]|finding import <report.json> [--image id]|fix [<number>...] [--board name]|round [--board name] [--findings n,n]|concept <name> [--add id,id] [--remove id,id] [--take <image>=palette,type,layout,motion,components] [--entry <json|file>] [--choose] [--drop]|spec <concept> --set <json|tokens file>|--build [--tokens file] [--rule id,id]|get [--concept name]|ledger [image|font|icon [<subject>] [--source s] [--licence l] [--author a]]|ledger drop <font|icon> <subject>|ledger check|rules|rules import <file.csv|file.json>|rules search <word>... [--limit n]|rules check; json in a pipe"
	static let takes = ["palette", "type", "layout", "motion", "components"]
	static let statuses = ["resolved", "present", "partial", "unverified"]
	static let screens = "screens"
	static let roles = ["background", "surface", "text", "muted", "accent", "accent2"]
	static let cues = ["family", "palette", "type", "texture", "shape", "motion", "spatial", "cultural", "nonnegotiables", "connotation"]
	static let forms = ["Personal homepage", "Print process", "Printed publication", "Software interface"]
	static let jobs = ["Compare values", "Find a service", "Invite sign-up", "Organize a collection"]
	static let kinds = ["image", "font", "icon"]
	static let faces = ["heading", "text", "mono"]
	static let generic = ["system-ui", "sans-serif", "serif", "monospace", "cursive", "fantasy", "ui-sans-serif", "ui-serif", "ui-monospace", "ui-rounded"]
	static let verdicts = ["pass": "resolved", "passed": "resolved", "resolved": "resolved", "fixed": "resolved", "fail": "present", "failed": "present", "violation": "present", "present": "present", "open": "present", "partial": "partial", "warn": "partial", "warning": "partial", "unverified": "unverified", "unknown": "unverified", "incomplete": "unverified", "skipped": "unverified"]
	static let sections = ["violations": "present", "passes": "resolved", "incomplete": "unverified"]
	static let fields = [("UI_Category", "category"), ("Recommended_Pattern", "pattern"), ("Style_Priority", "style"), ("Color_Mood", "colour"), ("Typography_Mood", "type"), ("Key_Effects", "effects"), ("Decision_Rules", "decision"), ("Anti_Patterns", "anti"), ("Severity", "severity"), ("Reasoning", "reason"), ("Confidence", "confidence")]
	static var browsers = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge", "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser", "/Applications/Chromium.app/Contents/MacOS/Chromium"]
	static let tabsize = 32

	static func board(_ store: Store, _ name: String, project: Int = Tasks.project) -> (id: Int, round: Int) {
		if let found = store.rows("SELECT id, round FROM design_boards WHERE project_id = ? AND name = ?", [project, name]).first { return (found.int(0), found.int(1)) }
		store.exec("INSERT INTO design_boards (project_id, name, kind, round, at) VALUES (?, ?, ?, 1, ?)", [project, name, name == screens ? "screens" : "inspiration", Tasks.stamp()])
		return (store.last, 1)
	}

	static func hex(_ r: Double, _ g: Double, _ b: Double) -> String {
		String(format: "#%02x%02x%02x", Int(r.rounded()), Int(g.rounded()), Int(b.rounded()))
	}

	static func rgb(_ hex: String) -> (r: Double, g: Double, b: Double) {
		let value = Int(hex.dropFirst(), radix: 16) ?? 0
		return (Double((value >> 16) & 255), Double((value >> 8) & 255), Double(value & 255))
	}

	static func light(_ hex: String) -> Double {
		let c = rgb(hex)
		return (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b) / 255
	}

	static func vivid(_ hex: String) -> Double {
		let c = rgb(hex)
		let high = max(c.r, c.g, c.b)
		return high == 0 ? 0 : (high - min(c.r, c.g, c.b)) / high
	}

	static func far(_ a: String, _ b: String) -> Double {
		let x = rgb(a), y = rgb(b)
		return ((x.r - y.r) * (x.r - y.r) + (x.g - y.g) * (x.g - y.g) + (x.b - y.b) * (x.b - y.b)).squareRoot()
	}

	static func colours(_ image: CGImage) -> [String] {
		let side = 24
		var pixels = [UInt8](repeating: 0, count: side * side * 4)
		guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
		context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
		var buckets: [Int: (count: Int, r: Double, g: Double, b: Double)] = [:]
		for at in stride(from: 0, to: pixels.count, by: 4) where pixels[at + 3] > 128 {
			let r = Int(pixels[at]), g = Int(pixels[at + 1]), b = Int(pixels[at + 2])
			let key = (r >> 5) << 6 | (g >> 5) << 3 | (b >> 5)
			let held = buckets[key] ?? (0, 0, 0, 0)
			buckets[key] = (held.count + 1, held.r + Double(r), held.g + Double(g), held.b + Double(b))
		}
		var picked: [String] = []
		for bucket in buckets.values.sorted(by: { $0.count > $1.count }) {
			let colour = hex(bucket.r / Double(bucket.count), bucket.g / Double(bucket.count), bucket.b / Double(bucket.count))
			if picked.allSatisfy({ far($0, colour) > 48 }) { picked.append(colour) }
			if picked.count == 6 { break }
		}
		return picked
	}

	static func render(_ source: CGImageSource, _ side: Int, _ type: UTType) -> (image: CGImage, data: Data)? {
		let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceCreateThumbnailWithTransform: true]
		guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
		let out = NSMutableData()
		guard let target = CGImageDestinationCreateWithData(out as CFMutableData, type.identifier as CFString, 1, nil) else { return nil }
		CGImageDestinationAddImage(target, small, (type == .jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.8] : [:]) as CFDictionary)
		guard CGImageDestinationFinalize(target) else { return nil }
		return (small, out as Data)
	}

	static func spread(_ image: CGImage) -> Double {
		let side = 16
		var pixels = [UInt8](repeating: 0, count: side * side * 4)
		guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
		context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
		var lights: [Double] = []
		for at in stride(from: 0, to: pixels.count, by: 4) where pixels[at + 3] > 128 {
			let red = Double(pixels[at]), green = Double(pixels[at + 1]), blue = Double(pixels[at + 2])
			lights.append((0.2126 * red + 0.7152 * green + 0.0722 * blue) / 255)
		}
		return (lights.max() ?? 0) - (lights.min() ?? 0)
	}

	static func small(_ data: Data) -> (tab: Data, check: String)? {
		guard let source = CGImageSourceCreateWithData(data as CFData, nil), let tab = render(source, tabsize, .png), let tiny = render(source, 16, .png) else { return nil }
		return (tab.data, spread(tiny.image) >= 0.2 ? "holds" : "lost")
	}

	static func picture(_ data: Data) -> (width: Int, height: Int, thumb: Data, palette: [String], tab: Data, check: String)? {
		guard let source = CGImageSourceCreateWithData(data as CFData, nil), let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], let thumb = render(source, 480, .jpeg), let tiny = small(data) else { return nil }
		return (props[kCGImagePropertyPixelWidth] as? Int ?? thumb.image.width, props[kCGImagePropertyPixelHeight] as? Int ?? thumb.image.height, thumb.data, colours(thumb.image), tiny.tab, tiny.check)
	}

	static func fetch(_ given: String) -> (data: Data, name: String, source: String)? {
		if given.hasPrefix("http://") || given.hasPrefix("https://") {
			let folder = Base.cache + "/design"
			try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
			let file = folder + "/" + Memory.sha(given, 16)
			guard Base.run("/usr/bin/curl", ["-sfL", "--max-time", "30", "-o", file, given]).code == 0, let data = FileManager.default.contents(atPath: file) else { return nil }
			try? FileManager.default.removeItem(atPath: file)
			return (data, (URL(string: given)?.lastPathComponent).flatMap { $0.isEmpty ? nil : $0 } ?? given, given)
		}
		let path = Memory.absolute(given)
		guard let data = FileManager.default.contents(atPath: path) else { return nil }
		return (data, (path as NSString).lastPathComponent, path.hasPrefix(Tasks.main + "/") ? String(path.dropFirst(Tasks.main.count + 1)) : path)
	}

	static func record(_ store: Store, _ kind: String, _ subject: String, _ image: Int?, _ source: String, _ given: [String: String], project: Int = Tasks.project) {
		store.exec("INSERT OR IGNORE INTO design_ledger (project_id, kind, subject, image_id, source, licence, author, at) VALUES (?, ?, ?, ?, ?, '', '', ?)", [project, kind, subject, image, source, Tasks.stamp()])
		for key in ["source", "licence", "author"] {
			if let value = given[key] { store.exec("UPDATE design_ledger SET \(key) = ?, at = ? WHERE project_id = ? AND kind = ? AND subject = ?", [value, Tasks.stamp(), project, kind, subject]) }
		}
	}

	static func hold(_ store: Store, _ held: (id: Int, round: Int), _ found: (data: Data, name: String, source: String), _ board: String, _ note: String, _ given: [String: String], project: Int = Tasks.project) -> (said: String, image: Int)? {
		guard let made = picture(found.data) else { return nil }
		let hash = Insecure.SHA1.hash(data: found.data).map { String(format: "%02x", $0) }.joined()
		store.exec("INSERT OR IGNORE INTO design_images (board_id, name, source, hash, width, height, image, thumb, tab, small, palette, note, round, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
			[held.id, found.name, found.source, hash, made.width, made.height, found.data, made.thumb, made.tab, made.check, made.palette.joined(separator: ","), note, held.round, Tasks.stamp()])
		let id = store.rows("SELECT id FROM design_images WHERE board_id = ? AND hash = ?", [held.id, hash]).first?.int(0) ?? 0
		record(store, "image", String(id), id, found.source, given, project: project)
		return ("design: image \(id) \(found.name) on \(board), \(made.width)x\(made.height), " + made.palette.joined(separator: " ") + (made.check == "lost" ? ", lost at tab size" : ""), id)
	}

	static func add(_ store: Store, _ sources: [String], _ name: String, _ note: String, _ given: [String: String] = [:], project: Int = Tasks.project) -> [String] {
		let held = board(store, name, project: project)
		var said: [String] = []
		for source in sources {
			guard let found = fetch(source) else {
				said.append("design: could not read \(source)")
				continue
			}
			said.append(hold(store, held, found, name, note, given, project: project)?.said ?? "design: \(source) is not an image")
		}
		return said
	}

	static func address(_ target: String) -> String? {
		if ["http://", "https://", "file://"].contains(where: target.hasPrefix) { return target }
		let path = Memory.absolute(target)
		return FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path).absoluteString : nil
	}

	static func shot(_ store: Store, _ graph: GraphStore?, _ targets: [String], _ name: String, _ note: String, _ named: [String: String]) -> [(said: String, image: Int?)] {
		guard let browser = browsers.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return [("design: no Chromium browser in /Applications, install Chrome, Edge, Brave or Chromium to capture pages", nil)] }
		let folder = Base.cache + "/design"
		try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		let held = board(store, name)
		let given = named["screen"].flatMap { $0.isEmpty ? nil : $0 }
		let code = graph == nil ? [] : drawing(store, Tasks.project).parts
		var said: [(said: String, image: Int?)] = []
		for target in targets {
			guard let link = address(target) else {
				said.append(("design: could not read \(target)", nil))
				continue
			}
			let file = folder + "/shot-" + Memory.sha(link, 16) + ".png"
			try? FileManager.default.removeItem(atPath: file)
			let size = (Int(named["width"] ?? "") ?? 1280, Int(named["height"] ?? "") ?? 800)
			Base.run(browser, ["--headless=new", "--disable-gpu", "--hide-scrollbars", "--allow-file-access-from-files", "--user-data-dir=" + folder + "/browser", "--window-size=\(size.0),\(size.1)", "--virtual-time-budget=8000", "--screenshot=" + file, link])
			defer { try? FileManager.default.removeItem(atPath: file) }
			guard let data = FileManager.default.contents(atPath: file) else {
				said.append(("design: \((browser as NSString).lastPathComponent) captured nothing of \(target)", nil))
				continue
			}
			let url = URL(string: link)
			let stem = url?.isFileURL == true ? url?.deletingPathExtension().lastPathComponent ?? "" : ((url?.host ?? "") + (url?.path ?? "")).replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: CharacterSet(charactersIn: "-"))
			guard let kept = hold(store, held, (data, stem + ".png", link), name, note, named.filter { ["licence", "author"].contains($0.key) }) else {
				said.append(("design: \(target) did not render as an image", nil))
				continue
			}
			var line = kept.said
			if given != nil || name == screens {
				if let graph {
					let id = given.map { screen(code, $0) } ?? match(code, stem + ".png", note)?.id ?? stem
					line += tie(graph, store, Tasks.project, kept.image, id, target: link, who: Boxes.who(named)) ? ", shows " + id : ", the link to \(id) was not stored: " + graph.error
				} else {
					line += ", the graph store is not kept, the link to a screen was not stored"
				}
			}
			said.append((line, kept.image))
		}
		return said
	}

	struct Part {
		let key: String
		let name: String
		let path: String
		let line: Int
		let symbol: Bool
		var id: String { path + "#" + name }
	}

	static func view(_ signature: String) -> Bool {
		guard let colon = signature.firstIndex(of: ":") else { return false }
		return signature[signature.index(after: colon)...].split(whereSeparator: { ", {".contains($0) }).contains("View")
	}

	static func key(_ text: String) -> String {
		text.lowercased().filter { $0.isLetter || $0.isNumber }
	}

	static func core(_ text: String) -> String {
		let whole = key(text)
		for tail in ["section", "screen", "panel", "view", "page"] where whole.hasSuffix(tail) && whole.count > tail.count + 3 {
			return String(whole.dropLast(tail.count))
		}
		return whole
	}

	static func drawing(_ store: Store, _ project: Int) -> (parts: [Part], ties: [(from: String, to: String)]) {
		var parts: [Part] = []
		for row in store.rows("SELECT s.id, s.name, f.path, s.line, s.signature FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.kind = 'type' AND f.path LIKE '%.swift' AND s.signature LIKE '%View%' ORDER BY f.path, s.line", [project]) where view(row.text(4)) {
			parts.append(Part(key: "v:\(row.int(0))", name: row.text(1), path: row.text(2), line: row.int(3), symbol: true))
		}
		let named = Dictionary(grouping: parts, by: \.name)
		let swift = Set(parts.map(\.key))
		var ties: [(from: String, to: String)] = []
		for row in store.rows("SELECT DISTINCT coalesce(c.container, c.name), cf.path, t.id FROM refs r JOIN symbols c ON c.id = r.caller_id JOIN files cf ON cf.id = c.file_id JOIN symbols t ON t.id = r.symbol_id WHERE cf.project_id = ? AND cf.path LIKE '%.swift' AND t.kind = 'type' AND t.signature LIKE '%View%'", [project]) {
			let to = "v:\(row.int(2))"
			let owners = named[row.text(0)] ?? []
			if let from = owners.count == 1 ? owners.first : owners.first(where: { $0.path == row.text(1) }), from.key != to, swift.contains(to) {
				ties.append((from.key, to))
			}
		}
		let marked = Dictionary(grouping: store.rows("SELECT f.id, s.name, s.line FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.kind = 'component' ORDER BY s.line", [project]), by: { $0.int(0) })
		for row in store.rows("SELECT id, path FROM files WHERE project_id = ? AND (path LIKE '%.svelte' OR path LIKE '%.vue' OR path LIKE '%.tsx' OR path LIKE '%.jsx') ORDER BY path", [project]) {
			let stem = ((row.text(1) as NSString).lastPathComponent as NSString).deletingPathExtension
			let folder = ((row.text(1) as NSString).deletingLastPathComponent as NSString).lastPathComponent
			let found = marked[row.int(0)]?.first
			parts.append(Part(key: "f:\(row.int(0))", name: found?.text(1) ?? (stem.hasPrefix("+") || ["index", "page", "layout"].contains(stem.lowercased()) ? folder + "/" + stem : stem), path: row.text(1), line: found?.int(2) ?? 1, symbol: found != nil))
		}
		let files = Set(parts.filter { $0.key.hasPrefix("f:") }.map(\.key))
		for row in store.rows("SELECT from_id, to_id FROM file_links WHERE project_id = ? AND (refs > 0 OR imports > 0)", [project]) where row.int(0) != row.int(1) && files.contains("f:\(row.int(0))") && files.contains("f:\(row.int(1))") {
			ties.append(("f:\(row.int(0))", "f:\(row.int(1))"))
		}
		var seen: Set<String> = []
		return (parts, ties.filter { seen.insert($0.from + ">" + $0.to).inserted })
	}

	static func match(_ parts: [Part], _ name: String, _ note: String) -> Part? {
		let words = [key(note), key((name as NSString).deletingPathExtension)].filter { !$0.isEmpty }
		var best: Part?
		var score = 0
		for one in parts {
			let whole = key(one.name)
			let stem = core(one.name)
			let found = words.contains(whole) ? 100 + whole.count : stem.count >= 4 && words.contains { $0.contains(stem) } ? stem.count : 0
			if found > score {
				best = one
				score = found
			}
		}
		return best
	}

	static func screen(_ parts: [Part], _ given: String) -> String {
		parts.first { $0.id == given }?.id ?? parts.first { key($0.name) == key(given) }?.id ?? given
	}

	static func drawn(_ graph: GraphStore, _ project: Int, _ kind: String) -> [String: Json] {
		Dictionary(graph.rows("SELECT id, attrs::text FROM nodes WHERE project = $1::int AND kind = $2::text", [project, kind]).map { ($0.text(0), Base.parse($0.text(1)) ?? [:]) }, uniquingKeysWith: { first, _ in first })
	}

	static func shows(_ graph: GraphStore, _ project: Int) -> [(screen: String, image: Int, round: Int, at: String)] {
		graph.rows("SELECT source, target, path, \(Boxes.stamp) FROM edges WHERE project = $1::int AND source_kind = 'screen' AND rel = 'shows' ORDER BY seq", [project]).map { ($0.text(0), Int($0.text(1)) ?? 0, Int($0.text(2)) ?? 0, $0.text(3)) }
	}

	@discardableResult
	static func mirror(_ graph: GraphStore, _ store: Store, _ project: Int, _ root: String, who: String) -> Int? {
		let (parts, ties) = drawing(store, project)
		let into = Set(ties.map(\.to))
		let out = Set(ties.map(\.from))
		let roots = Set(parts.filter { out.contains($0.key) && !into.contains($0.key) }.map(\.key))
		let byKey = Dictionary(uniqueKeysWithValues: parts.map { ($0.key, $0) })
		let byId = Dictionary(parts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
		let boards = store.rows("SELECT id, name, kind, round FROM design_boards WHERE project_id = ? ORDER BY id", [project]).filter { !Consent.ruled(root, "board", $0.text(1), "design") }
		let called = Dictionary(uniqueKeysWithValues: boards.map { ($0.int(0), $0) })
		let images = store.rows("SELECT i.id, i.board_id, i.name, i.source, i.hash, i.width, i.height, i.palette, i.note, i.round, i.at FROM design_images i JOIN design_boards b ON b.id = i.board_id WHERE b.project_id = ? ORDER BY i.id", [project]).filter { called[$0.int(1)] != nil && !Consent.ruled(root, "image", String($0.int(0)), "design") }
		let kept = Set(graph.rows("SELECT id FROM nodes WHERE project = $1::int AND kind = 'image' AND attrs ->> 'hash' IS NOT NULL", [project]).map { $0.text(0) })
		for image in images where !kept.contains(String(image.int(0))) {
			let data = store.rows("SELECT image FROM design_images WHERE id = ?", [image.int(0)]).first?.data(0) ?? Data()
			guard graph.exec("INSERT INTO blobs (hash, content) VALUES ($1::text, $2::bytea) ON CONFLICT DO NOTHING", [image.text(4), data]) else { return nil }
		}
		var shown = shows(graph, project)
		let tied = Set(shown.map(\.image))
		var edges: [GraphEdge] = []
		for image in images where called[image.int(1)]?.text(2) == screens && !tied.contains(image.int(0)) {
			let id = match(parts, image.text(2), image.text(8))?.id ?? (image.text(2) as NSString).deletingPathExtension
			shown.append((id, image.int(0), image.int(9), image.text(10)))
			edges.append(GraphEdge(project, "screen", id, "shows", "image", image.int(0), path: String(image.int(9)), at: image.text(10)))
		}
		var newest: [String: (image: Int, at: String)] = [:]
		for one in shown where !(newest[one.screen].map { ($0.at, $0.image) >= (one.at, one.image) } ?? false) {
			newest[one.screen] = (one.image, one.at)
		}
		let current = drawn(graph, project, "screen")
		let places = Set(current.keys).union(roots.compactMap { byKey[$0]?.id }).union(newest.keys)
		var nodes: [GraphNode] = []
		for id in places.sorted() {
			var attrs = current[id] ?? [:]
			if let part = byId[id] {
				attrs["name"] = part.name
				attrs["path"] = part.path
				attrs["line"] = part.line
			} else if attrs["name"] == nil {
				attrs["name"] = id
			}
			if let image = newest[id]?.image { attrs["image"] = image } else { attrs["image"] = nil }
			nodes.append(GraphNode(project, "screen", id, attrs: Base.text(attrs)))
		}
		for part in parts where !roots.contains(part.key) {
			nodes.append(GraphNode(project, "component", part.id, attrs: Base.text(["name": part.name, "path": part.path, "line": part.line] as Json)))
		}
		func kinds(_ part: Part) -> [String] {
			(places.contains(part.id) ? ["screen"] : []) + (roots.contains(part.key) ? [] : ["component"])
		}
		var built: [String: Set<String>] = [:]
		for part in parts {
			for kind in kinds(part) {
				edges.append(part.symbol ? GraphEdge(project, kind, part.id, "drawn by", "symbol", part.name, path: part.path) : GraphEdge(project, kind, part.id, "drawn by", "file", part.path, path: part.path))
			}
		}
		for link in ties {
			guard let from = byKey[link.from], let to = byKey[link.to] else { continue }
			for kind in kinds(from) {
				edges.append(GraphEdge(project, kind, from.id, "built from", "component", to.id))
				built[kind + ":" + from.id, default: []].insert(to.id)
			}
		}
		let stale = Dictionary(grouping: graph.rows("SELECT source_kind, source, target FROM edges WHERE project = $1::int AND rel = 'built from'", [project]).filter { !(built[$0.text(0) + ":" + $0.text(1)]?.contains($0.text(2)) ?? false) }, by: { $0.text(0) + "\u{1f}" + $0.text(1) })
		let drops = stale.values.compactMap { (rows: [Row]) -> Drop? in
			guard let first = rows.first else { return nil }
			return Drop(project, sourceKind: first.text(0), sources: [first.text(1)], rels: ["built from"], targetKind: "component", targets: rows.map { $0.text(2) })
		}
		for board in boards {
			nodes.append(GraphNode(project, "board", board.text(1), attrs: Base.text(["kind": board.text(2), "round": board.int(3)] as Json)))
		}
		for image in images {
			let id = String(image.int(0))
			nodes.append(GraphNode(project, "image", id, attrs: Base.text(["name": image.text(2), "board": called[image.int(1)]?.text(1) ?? "", "source": image.text(3), "hash": image.text(4), "width": image.int(5), "height": image.int(6), "palette": image.text(7).split(separator: ",").map(String.init), "note": image.text(8), "round": image.int(9), "at": image.text(10)] as Json)))
			edges.append(GraphEdge(project, "image", id, "on", "board", called[image.int(1)]?.text(1) ?? ""))
		}
		let inside = Set(images.map { $0.int(0) })
		for pin in store.rows("SELECT p.id, p.image_id, p.n, p.x, p.y, p.w, p.h, p.text, p.status, p.round FROM design_pins p JOIN design_images i ON i.id = p.image_id JOIN design_boards b ON b.id = i.board_id WHERE b.project_id = ? ORDER BY p.id", [project]) where inside.contains(pin.int(1)) {
			nodes.append(GraphNode(project, "finding", String(pin.int(0)), attrs: Base.text(["n": pin.int(2), "x": pin.real(3), "y": pin.real(4), "w": pin.real(5), "h": pin.real(6), "text": pin.text(7), "status": pin.text(8), "round": pin.int(9)] as Json)))
			edges.append(GraphEdge(project, "finding", pin.int(0), "on", "image", pin.int(1)))
		}
		guard graph.write(drop: drops, add: edges, put: nodes, who: who) else { return nil }
		return nodes.count
	}

	@discardableResult
	static func tie(_ graph: GraphStore, _ store: Store, _ project: Int, _ image: Int, _ screen: String, target: String = "", who: String) -> Bool {
		guard let row = store.rows("SELECT i.round, i.at FROM design_images i JOIN design_boards b ON b.id = i.board_id WHERE i.id = ? AND b.project_id = ?", [image, project]).first else { return false }
		let same = graph.rows("SELECT source FROM edges WHERE project = $1::int AND source_kind = 'screen' AND rel = 'shows' AND target_kind = 'image' AND target = $2::text", [project, String(image)]).map { $0.text(0) } == [screen]
		var attrs = drawn(graph, project, "screen")[screen] ?? [:]
		let noted = !target.isEmpty && attrs["target"] as? String != target
		if noted { attrs["target"] = target }
		return graph.write(drop: same ? [] : [Drop(project, sourceKind: "screen", rels: ["shows"], targetKind: "image", targets: [image])], add: same ? [] : [GraphEdge(project, "screen", screen, "shows", "image", image, path: String(row.int(0)), at: row.text(1))], put: noted ? [GraphNode(project, "screen", screen, attrs: Base.text(attrs))] : [], who: who)
	}

	static func box(_ graph: GraphStore, _ store: Store, _ project: Int, _ root: String) -> String {
		var out = spec(store, project, nil).map(lines) ?? []
		out += graph.rows("SELECT DISTINCT ON (source) source, target, path FROM edges WHERE project = $1::int AND source_kind = 'screen' AND rel = 'shows' ORDER BY source, at DESC, target::int DESC", [project]).filter { !Consent.ruled(root, "image", $0.text(1), "design") }.map { "screen \($0.text(0)) shows image \($0.text(1)), round \($0.text(2))" }
		for pin in store.rows("SELECT b.name, p.n, p.status, i.id, p.text FROM design_pins p JOIN design_images i ON i.id = p.image_id JOIN design_boards b ON b.id = i.board_id WHERE b.project_id = ? ORDER BY b.id, p.n", [project]) where !Consent.ruled(root, "image", String(pin.int(3)), "design") && !Consent.ruled(root, "board", pin.text(0), "design") {
			out.append("finding \(pin.text(0)) \(pin.int(1)) \(pin.text(2)), image \(pin.int(3)): " + pin.text(4).replacingOccurrences(of: "\n", with: " "))
		}
		return out.joined(separator: "\n")
	}

	@discardableResult
	static func follow(_ graph: GraphStore, _ store: Store, _ project: Int, _ root: String, who: String) -> [String] {
		let text = box(graph, store, project, root)
		guard !text.isEmpty else { return [] }
		let commit = Boxes.head(root)
		let frontend = Set(store.rows("SELECT id FROM tasks WHERE project_id = ? AND domain = 'frontend'", [project]).map { String($0.int(0)) })
		let governed = Set(graph.rows("SELECT target FROM edges WHERE project = $1::int AND source_kind = 'design' AND source = $2::text AND rel = 'governs' AND target_kind = 'task'", [project, Boxes.only]).map { $0.text(0) })
		let gone = governed.subtracting(frontend).sorted()
		guard graph.write(drop: gone.isEmpty ? [] : [Drop(project, sourceKind: "design", sources: [Boxes.only], rels: ["governs"], targetKind: "task", targets: gone)], add: frontend.subtracting(governed).sorted().map { GraphEdge(project, "design", Boxes.only, "governs", "task", $0) }, who: who) else { return ["design: the graph store did not take the design box: " + graph.error] }
		guard let made = Boxes.put(graph, project, "design", Boxes.only, text, who: who, commit: commit) else { return ["design: the graph store did not take the design box: " + graph.error] }
		guard made.changed else { return [] }
		return ["design: box revision \(made.rev) by \(who)"] + (made.created || who == "import" ? [] : Boxes.nudge(graph, store, project, "design", Boxes.only, made, who: who, commit: commit))
	}

	@discardableResult
	static func imports(_ graph: GraphStore, _ store: Store) -> Int? {
		guard graph.rows("SELECT 1 FROM imports WHERE name = 'design'").isEmpty else { return 0 }
		var count = 0
		for held in store.rows("SELECT id, root FROM projects WHERE id IN (SELECT project_id FROM design_boards UNION SELECT project_id FROM design_concepts) ORDER BY id") {
			guard let made = mirror(graph, store, held.int(0), held.text(1), who: "import") else { return nil }
			follow(graph, store, held.int(0), held.text(1), who: "import")
			count += made
		}
		guard graph.exec("INSERT INTO imports (name, rows) VALUES ('design', $1::int) ON CONFLICT (name) DO UPDATE SET rows = excluded.rows, at = now()", [count]) else { return nil }
		return count
	}

	static func capture(_ store: Store, _ graph: GraphStore, _ project: Int, _ root: String, _ task: Int, who: String) -> [String] {
		guard let row = store.rows("SELECT images, created_at FROM tasks WHERE project_id = ? AND id = ?", [project, task]).first else { return ["design: no task \(task)"] }
		let held = row.text(0).filter { !"[]\"' ".contains($0) }.split(separator: ",").compactMap { Int($0) }
		guard held.isEmpty else { return ["design: task \(task) holds an image, nothing is captured"] }
		guard mirror(graph, store, project, root, who: who) != nil else { return ["design: the graph store did not take the design: " + graph.error] }
		let began = store.rows("SELECT min(at) FROM task_revisions WHERE project_id = ? AND task_id = ? AND key = 'status' AND to_value = 'doing'", [project, task]).first.flatMap { $0.has(0) ? $0.text(0) : nil } ?? row.text(1)
		let changed = Set(store.rows("SELECT DISTINCT path FROM task_changes WHERE project_id = ? AND task_id = ?", [project, task]).map { $0.text(0) })
		let known = drawn(graph, project, "screen")
		var up: [String: [String]] = [:]
		for edge in graph.rows("SELECT source_kind, source, target FROM edges WHERE project = $1::int AND rel = 'built from'", [project]) {
			up["component:" + edge.text(2), default: []].append(edge.text(0) + ":" + edge.text(1))
		}
		var queue = (known.map { ("screen:" + $0.key, $0.value) } + drawn(graph, project, "component").map { ("component:" + $0.key, $0.value) }).filter { changed.contains($0.1["path"] as? String ?? "") }.map { $0.0 }.sorted()
		var seen = Set(queue)
		var at = 0
		while at < queue.count {
			for next in up[queue[at], default: []] where seen.insert(next).inserted { queue.append(next) }
			at += 1
		}
		let touched = queue.filter { $0.hasPrefix("screen:") }.map { String($0.dropFirst(7)) }.sorted()
		guard !touched.isEmpty else { return ["design: the files task \(task) changed draw no screen"] }
		guard shows(graph, project).allSatisfy({ !touched.contains($0.screen) || $0.at < began }) else { return ["design: task \(task) has an image on a screen it touched since it began, nothing is captured"] }
		var lines: [String] = []
		var made: [Int] = []
		var lacking: [String] = []
		for id in touched {
			guard let target = known[id]?["target"] as? String, !target.isEmpty else {
				lacking.append(id)
				continue
			}
			for one in shot(store, graph, [target], screens, "task \(task)", ["screen": id, "who": who]) {
				lines.append(one.said)
				if let image = one.image { made.append(image) }
			}
		}
		if !made.isEmpty {
			let value = "[" + Array(Set(made)).sorted().map(String.init).joined(separator: ", ") + "]"
			store.exec("UPDATE tasks SET images = ? WHERE project_id = ? AND id = ?", [value, project, task])
			graph.write(drop: [Drop(project, sourceKind: "task", sources: [task], rels: ["images"])], add: Set(made).sorted().flatMap { [GraphEdge(project, "task", task, "images", "image", $0), GraphEdge(project, "task", task, "produced", "image", $0)] }, who: who)
		}
		if !lacking.isEmpty {
			let body = lacking.map { "\($0), slybar design shot <url|file.html> --screen \($0) records the target of its capture" }.joined(separator: "\n")
			if store.rows("SELECT 1 FROM task_sections WHERE project_id = ? AND task_id = ? AND heading = 'Screens without a capture target' AND body = ?", [project, task, body]).isEmpty {
				store.exec("INSERT INTO task_sections (project_id, task_id, heading, body, agent, at) VALUES (?, ?, 'Screens without a capture target', ?, ?, ?)", [project, task, body, who, Tasks.stamp()])
			}
			lines.append("design: task \(task) touched \(lacking.count) screens with no capture target, " + lacking.joined(separator: ", "))
		}
		guard mirror(graph, store, project, root, who: who) != nil else { return lines + ["design: the graph store did not take the design: " + graph.error] }
		return lines + follow(graph, store, project, root, who: who)
	}

	static func tree(_ graph: GraphStore, _ project: Int) -> [Json] {
		let known = drawn(graph, project, "screen")
		let parts = drawn(graph, project, "component")
		let pictures = drawn(graph, project, "image")
		let shown = Dictionary(grouping: shows(graph, project), by: \.screen)
		let built = Dictionary(grouping: graph.rows("SELECT source_kind, source, target FROM edges WHERE project = $1::int AND rel = 'built from' ORDER BY seq", [project]), by: { $0.text(0) + ":" + $0.text(1) })
		let changes = Dictionary(uniqueKeysWithValues: graph.rows("SELECT id, count(*) FROM revisions WHERE project = $1::int AND kind = 'screen' AND change -> 'attrs' ->> 'image' IS DISTINCT FROM change -> 'was' ->> 'image' GROUP BY id", [project]).map { ($0.text(0), $0.int(1)) })
		return known.keys.sorted().compactMap { id in
			guard shown[id] != nil || built["screen:" + id] != nil else { return nil }
			var queue = (built["screen:" + id] ?? []).map { $0.text(2) }
			var seen: Set<String> = []
			var order: [String] = []
			var at = 0
			while at < queue.count {
				let one = queue[at]
				at += 1
				if seen.insert(one).inserted {
					order.append(one)
					queue += (built["component:" + one] ?? []).map { $0.text(2) }
				}
			}
			var found: Json = ["screen": id, "name": known[id]?["name"] as? String ?? id, "path": known[id]?["path"] as? String ?? "", "target": known[id]?["target"] as? String ?? "", "images": shown[id]?.count ?? 0, "revisions": changes[id] ?? 0, "components": order.map { parts[$0]?["name"] as? String ?? $0 }]
			if let image = known[id]?["image"] as? Int, let one = shown[id]?.first(where: { $0.image == image }) {
				found["image"] = image
				found["round"] = one.round
				found["at"] = one.at
				found["width"] = pictures[String(image)]?["width"] as? Int ?? 0
				found["height"] = pictures[String(image)]?["height"] as? Int ?? 0
			}
			return found
		}
	}

	static func number(_ value: Double) -> String {
		var text = String(format: "%.3f", value)
		while text.hasSuffix("0") { text.removeLast() }
		if text.hasSuffix(".") { text.removeLast() }
		return text
	}

	static func unit(_ value: Any?) -> (amount: Double, unit: String) {
		let text = value as? String ?? ""
		let digits = text.prefix { $0.isNumber || $0 == "." }
		return (Double(digits) ?? 1, String(text.dropFirst(digits.count)).isEmpty ? "rem" : String(text.dropFirst(digits.count)))
	}

	static func scale(_ spec: Json) -> Json {
		var out = spec
		let ladders: [(key: String, names: [String], from: Int)] = [("type", ["small", "body", "lead", "h3", "h2", "h1"], -1), ("radius", ["small", "base", "large"], -1), ("spacing", ["xs", "s", "m", "l", "xl"], -2)]
		for ladder in ladders {
			var part = spec[ladder.key] as? Json ?? [:]
			let base = unit(part["base"])
			let ratio = (part["ratio"] as? Double) ?? Double(part["ratio"] as? String ?? "") ?? (part["ratio"] as? Int).map(Double.init) ?? 1.25
			var steps: Json = [:]
			for (at, name) in ladder.names.enumerated() {
				steps[name] = number(base.amount * pow(ratio, Double(at + ladder.from))) + base.unit
			}
			part["steps"] = steps
			part["ratio"] = ratio
			part["base"] = number(base.amount) + base.unit
			out[ladder.key] = part
		}
		return out
	}

	static func build(_ name: String, _ palette: [String], _ shown: [Json]) -> Json {
		let sorted = palette.sorted { light($0) < light($1) }
		let bright = palette.isEmpty ? false : palette.map(light).reduce(0, +) / Double(palette.count) > 0.5
		let background = (bright ? sorted.last : sorted.first) ?? "#16171a"
		let text = (bright ? sorted.first : sorted.last) ?? "#f2f2f2"
		func blend(_ a: String, _ b: String, _ part: Double) -> String {
			let x = rgb(a), y = rgb(b)
			return hex(x.r + (y.r - x.r) * part, x.g + (y.g - x.g) * part, x.b + (y.b - x.b) * part)
		}
		let bold = palette.filter { $0 != background && $0 != text }.sorted { vivid($0) > vivid($1) }
		let colors: Json = ["background": background, "surface": blend(background, text, 0.06), "text": text, "muted": blend(background, text, 0.55), "accent": bold.first ?? blend(background, text, 0.8), "accent2": bold.dropFirst().first ?? bold.first ?? blend(background, text, 0.7)]
		return scale(["concept": name, "colors": colors, "type": ["family": "system-ui", "base": "1rem", "ratio": 1.25] as Json, "radius": ["base": "0.5em", "ratio": 2.0] as Json, "spacing": ["base": "1rem", "ratio": 1.5] as Json, "takes": shown])
	}

	static func shown(_ store: Store, _ project: Int, _ concept: Int) -> [Json] {
		store.rows("SELECT i.name, c.path, i.note FROM links c JOIN design_images i ON i.id = CAST(c.target AS INTEGER) WHERE c.project_id = ? AND c.source_kind = 'concept' AND c.source_id = ? AND c.rel = 'takes' AND c.target_kind = 'image' ORDER BY i.id", [project, concept]).map { ["image": $0.text(0), "takes": $0.text(1).split(separator: ",").map(String.init), "note": $0.text(2)] as Json }
	}

	static func palette(_ store: Store, _ concept: Int) {
		var merged: [String] = []
		for row in store.rows("SELECT i.palette, c.path FROM links c JOIN design_images i ON i.id = CAST(c.target AS INTEGER) WHERE c.project_id = ? AND c.source_kind = 'concept' AND c.source_id = ? AND c.rel = 'takes' AND c.target_kind = 'image' ORDER BY i.id", [Tasks.project, concept]) where row.text(1).isEmpty || row.text(1).contains("palette") {
			for colour in row.text(0).split(separator: ",").map(String.init) where merged.allSatisfy({ far($0, colour) > 40 }) {
				merged.append(colour)
			}
		}
		store.exec("UPDATE design_concepts SET palette = ?, at = ? WHERE project_id = ? AND id = ?", [merged.prefix(8).joined(separator: ","), Tasks.stamp(), Tasks.project, concept])
	}

	static func cited(_ store: Store, _ project: Int, _ concept: Int) -> [Json] {
		store.rows("SELECT r.id, r.category, r.pattern, r.style, r.colour, r.type, r.effects, r.anti, r.severity FROM links c JOIN design_rules r ON r.id = CAST(c.target AS INTEGER) WHERE c.project_id = ? AND c.source_kind = 'concept' AND c.source_id = ? AND c.rel = 'rules' AND c.target_kind = 'rule' ORDER BY r.id", [project, concept]).map {
			["id": $0.int(0), "category": $0.text(1), "pattern": $0.text(2), "style": $0.text(3), "colour": $0.text(4), "type": $0.text(5), "effects": $0.text(6), "anti": $0.text(7), "severity": $0.text(8)] as Json
		}
	}

	static func spec(_ store: Store, _ project: Int, _ name: String?) -> Json? {
		let row = name.map { store.rows("SELECT id, name, palette, spec, entry FROM design_concepts WHERE project_id = ? AND name = ?", [project, $0]).first } ?? store.rows("SELECT id, name, palette, spec, entry FROM design_concepts WHERE project_id = ? AND chosen = 1", [project]).first
		guard let row else { return nil }
		var out = Base.parse(row.text(3)).flatMap { $0.isEmpty ? nil : $0 } ?? build(row.text(1), row.text(2).split(separator: ",").map(String.init), shown(store, project, row.int(0)))
		if let entry = Base.parse(row.text(4)), !entry.isEmpty { out["entry"] = entry }
		let rules = cited(store, project, row.int(0))
		if !rules.isEmpty { out["rules"] = rules }
		return out
	}

	public static func read(_ dir: String, _ store: Store) -> [String: Any]? {
		let root = Tasks.primary(dir)
		guard !root.isEmpty, Consent.allows(root, "design") else { return nil }
		return spec(store, Index.project(store, root) ?? 0, nil)
	}

	static func lines(_ spec: Json) -> [String] {
		func steps(_ key: String) -> String {
			let part = spec[key] as? Json ?? [:]
			let order = ["small", "body", "lead", "h3", "h2", "h1", "base", "large", "xs", "s", "m", "l", "xl"]
			let ladder = (part["steps"] as? Json ?? [:]).sorted { (order.firstIndex(of: $0.key) ?? 99) < (order.firstIndex(of: $1.key) ?? 99) }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
			return "\(key) base \(part["base"] ?? "") ratio \(part["ratio"] ?? ""): " + ladder
		}
		let colors = spec["colors"] as? Json ?? [:]
		var out = ["design concept " + (spec["concept"] as? String ?? ""), "colors " + roles.compactMap { role in (colors[role] as? String).map { role + " " + $0 } }.joined(separator: ", ")]
		out += ["type", "radius", "spacing"].map(steps)
		if let family = (spec["type"] as? Json)?["family"] as? String { out.append("type family " + family) }
		if let fonts = spec["fonts"] as? Json { out.append("fonts " + faces.compactMap { face in ((fonts[face] as? Json)?["family"] as? String).map { face + " " + $0 } }.joined(separator: ", ")) }
		if let entry = spec["entry"] as? Json {
			let tags = [("source forms", "sourceForms"), ("interface tasks", "interfaceTasks")].compactMap { label, key in (entry[key] as? [String]).flatMap { $0.isEmpty ? nil : label + " " + $0.joined(separator: ", ") } }
			if !tags.isEmpty { out.append("entry " + tags.joined(separator: "; ")) }
			for cue in cues {
				out.append("cue \(cue): " + ((entry[cue] as? [String])?.joined(separator: "; ") ?? entry[cue] as? String ?? ""))
			}
		}
		for rule in spec["rules"] as? [Json] ?? [] {
			let traits = ["pattern", "style", "colour", "type", "effects"].compactMap { rule[$0] as? String }.joined(separator: ", ")
			out.append("rule \(rule["category"] as? String ?? ""): \(traits), avoid \(rule["anti"] as? String ?? "")")
		}
		for take in spec["takes"] as? [Json] ?? [] {
			out.append("from " + (take["image"] as? String ?? "") + ": " + (take["takes"] as? [String] ?? []).joined(separator: ", ") + ((take["note"] as? String ?? "").isEmpty ? "" : ", " + (take["note"] as? String ?? "")))
		}
		return out
	}

	static func dump(_ store: Store) -> Json {
		var pins: [Int: [Json]] = [:]
		for pin in store.rows("SELECT p.id, p.image_id, p.n, p.x, p.y, p.w, p.h, p.text, p.status, p.round FROM design_pins p JOIN design_images i ON i.id = p.image_id JOIN design_boards b ON b.id = i.board_id WHERE b.project_id = ? ORDER BY p.n", [Tasks.project]) {
			pins[pin.int(1), default: []].append(["id": pin.int(0), "n": pin.int(2), "x": pin.real(3), "y": pin.real(4), "w": pin.real(5), "h": pin.real(6), "text": pin.text(7), "status": pin.text(8), "round": pin.int(9)])
		}
		let boards = store.rows("SELECT b.id, b.name, b.kind, b.round, (SELECT count(*) FROM design_images WHERE board_id = b.id) FROM design_boards b WHERE b.project_id = ? ORDER BY b.kind = 'screens', b.id", [Tasks.project]).filter { !Consent.ruled(Tasks.main, "board", $0.text(1), "design") }.map { ["id": $0.int(0), "name": $0.text(1), "kind": $0.text(2), "round": $0.int(3), "images": $0.int(4)] as Json }
		let images = store.rows("SELECT i.id, i.board_id, i.name, i.source, i.width, i.height, i.palette, i.note, i.round, i.at, i.small, coalesce(l.source, ''), coalesce(l.licence, ''), coalesce(l.author, '') FROM design_images i JOIN design_boards b ON b.id = i.board_id LEFT JOIN design_ledger l ON l.image_id = i.id WHERE b.project_id = ? ORDER BY i.id", [Tasks.project]).filter { !Consent.ruled(Tasks.main, "image", String($0.int(0)), "design") }.map { row -> Json in
			["id": row.int(0), "board": row.int(1), "name": row.text(2), "source": row.text(3), "width": row.int(4), "height": row.int(5), "palette": row.text(6).split(separator: ",").map(String.init), "note": row.text(7), "round": row.int(8), "at": row.text(9), "tab": row.text(10), "origin": row.text(11), "licence": row.text(12), "author": row.text(13), "pins": pins[row.int(0)] ?? []]
		}
		let concepts = store.rows("SELECT id, name, chosen, palette, spec FROM design_concepts WHERE project_id = ? ORDER BY id", [Tasks.project]).map { row -> Json in
			["id": row.int(0), "name": row.text(1), "chosen": row.int(2) == 1, "palette": row.text(3).split(separator: ",").map(String.init), "spec": spec(store, Tasks.project, row.text(1)) ?? [:],
				"images": store.rows("SELECT CAST(target AS INTEGER), path FROM links WHERE project_id = ? AND source_kind = 'concept' AND source_id = ? AND rel = 'takes' AND target_kind = 'image' ORDER BY CAST(target AS INTEGER)", [Tasks.project, row.int(0)]).map { ["image": $0.int(0), "takes": $0.text(1).split(separator: ",").map(String.init)] as Json }]
		}
		return ["store": Index.database, "boards": boards, "images": images, "concepts": concepts, "ledger": entries(store, nil).filter { $0["kind"] as? String != "image" }]
	}

	static func entries(_ store: Store, _ kind: String?) -> [Json] {
		store.rows("SELECT l.kind, l.subject, coalesce(i.name, ''), l.source, l.licence, l.author, l.at FROM design_ledger l LEFT JOIN design_images i ON i.id = l.image_id WHERE l.project_id = ? AND (?2 IS NULL OR l.kind = ?2) ORDER BY l.kind, coalesce(l.image_id, 0), l.subject", [Tasks.project, kind]).map {
			["kind": $0.text(0), "subject": $0.text(1), "name": $0.text(2), "source": $0.text(3), "licence": $0.text(4), "author": $0.text(5), "at": $0.text(6)] as Json
		}
	}

	static func ids(_ text: String?) -> [Int] {
		(text ?? "").split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
	}

	static func object(_ value: String) -> Json? {
		Base.parse(value.hasPrefix("{") ? value : Base.read(Memory.absolute(value)))
	}

	static func entry(_ made: Json) -> [String] {
		var out: [String] = []
		for cue in cues {
			if cue == "nonnegotiables" {
				let items = made[cue] as? [String] ?? []
				if !(2...4).contains(items.count) || items.contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) { out.append("\(cue) lists two to four properties") }
			} else if (made[cue] as? String ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
				out.append("\(cue) is required")
			}
		}
		for (key, terms) in [("sourceForms", forms), ("interfaceTasks", jobs)] where made[key] != nil {
			let values = made[key] as? [String]
			if values == nil || !values!.allSatisfy(terms.contains) || Set(values!).count != values!.count { out.append("\(key) lists each of " + terms.joined(separator: ", ") + " at most once") }
		}
		for key in made.keys.sorted() where !cues.contains(key) && key != "sourceForms" && key != "interfaceTasks" { out.append("\(key) is not a field of an entry") }
		return out
	}

	static func concept(_ store: Store, _ name: String, _ named: [String: String]) -> Int32 {
		guard !name.isEmpty else { return Base.fail(usage, 2) }
		var entered: Json?
		if let value = named["entry"], named["drop"] == nil {
			guard let made = object(value) else { return Base.fail("design: --entry takes the entry as one JSON object or the path of a file holding it", 2) }
			let found = entry(made)
			guard found.isEmpty else { return Base.fail("design: entry of \(name) refused, " + found.joined(separator: "; ")) }
			entered = made
		}
		if named["drop"] != nil {
			let gone = store.rows("SELECT id FROM design_concepts WHERE project_id = ? AND name = ?", [Tasks.project, name]).map { $0.int(0) }
			store.transaction {
				store.exec("DELETE FROM links WHERE project_id = ? AND source_kind = 'concept' AND source_id IN (SELECT id FROM design_concepts WHERE project_id = ? AND name = ?)", [Tasks.project, Tasks.project, name])
				store.exec("DELETE FROM design_concepts WHERE project_id = ? AND name = ?", [Tasks.project, name])
			}
			Index.graph()?.write(drop: [Drop(Tasks.project, sourceKind: "concept", sources: gone)])
			Base.say("design: concept \(name) dropped")
			return 0
		}
		store.exec("INSERT OR IGNORE INTO design_concepts (project_id, name, chosen, palette, spec, at) VALUES (?, ?, 0, '', '', ?)", [Tasks.project, name, Tasks.stamp()])
		guard let id = store.rows("SELECT id FROM design_concepts WHERE project_id = ? AND name = ?", [Tasks.project, name]).first?.int(0) else { return Base.fail("design: concept \(name) could not be written") }
		ids(named["add"]).forEach { store.exec("INSERT OR IGNORE INTO links (project_id, source_kind, source_id, rel, target_kind, target, at) SELECT ?1, 'concept', ?2, 'takes', 'image', CAST(id AS TEXT), ?4 FROM design_images WHERE id = ?3", [Tasks.project, id, $0, Tasks.stamp()]) }
		Index.graph()?.write(add: ids(named["add"]).filter { !store.rows("SELECT 1 FROM design_images WHERE id = ?", [$0]).isEmpty }.map { GraphEdge(Tasks.project, "concept", id, "takes", "image", $0) })
		ids(named["remove"]).forEach { store.exec("DELETE FROM links WHERE project_id = ? AND source_kind = 'concept' AND source_id = ? AND rel = 'takes' AND target_kind = 'image' AND target = ?", [Tasks.project, id, String($0)]) }
		Index.graph()?.write(drop: [Drop(Tasks.project, sourceKind: "concept", sources: [id], rels: ["takes"], targetKind: "image", targets: ids(named["remove"]))])
		if let take = named["take"], let eq = take.firstIndex(of: "="), let image = Int(take[..<eq]) {
			let picked = take[take.index(after: eq)...].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { takes.contains($0) }
			store.transaction {
				store.exec("DELETE FROM links WHERE project_id = ? AND source_kind = 'concept' AND source_id = ? AND rel = 'takes' AND target_kind = 'image' AND target = ?", [Tasks.project, id, String(image)])
				store.exec("INSERT INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, at) SELECT ?1, 'concept', ?2, 'takes', 'image', CAST(id AS TEXT), ?4, ?5 FROM design_images WHERE id = ?3", [Tasks.project, id, image, picked.joined(separator: ","), Tasks.stamp()])
			}
			Index.graph()?.write(drop: [Drop(Tasks.project, sourceKind: "concept", sources: [id], rels: ["takes"], targetKind: "image", targets: [image])], add: store.rows("SELECT 1 FROM design_images WHERE id = ?", [image]).isEmpty ? [] : [GraphEdge(Tasks.project, "concept", id, "takes", "image", image, path: picked.joined(separator: ","))])
		}
		if let entered {
			store.exec("UPDATE design_concepts SET entry = ?, at = ? WHERE project_id = ? AND id = ?", [Base.text(entered), Tasks.stamp(), Tasks.project, id])
		}
		if named["choose"] != nil {
			store.exec("UPDATE design_concepts SET chosen = (id = ?) WHERE project_id = ?", [id, Tasks.project])
		}
		palette(store, id)
		Base.say("design: concept \(name)" + (entered != nil ? " entry kept" : "") + (named["choose"] != nil ? " chosen" : ""))
		return 0
	}

	static func findings(_ store: Store, _ board: String) -> [Json] {
		store.rows("SELECT p.id, p.n, i.id, i.name, p.x, p.y, p.w, p.h, p.text, p.status, p.round FROM design_pins p JOIN design_images i ON i.id = p.image_id JOIN design_boards b ON b.id = i.board_id WHERE b.project_id = ? AND b.name = ? ORDER BY p.n", [Tasks.project, board]).map {
			["id": $0.int(0), "n": $0.int(1), "image": $0.int(2), "name": $0.text(3), "x": $0.real(4), "y": $0.real(5), "w": $0.real(6), "h": $0.real(7), "text": $0.text(8), "status": $0.text(9), "round": $0.int(10)] as Json
		}
	}

	static func show(_ found: [Json], _ piped: Bool) {
		if piped {
			Base.say(Base.text(found))
			return
		}
		for one in found {
			Base.say("finding \(one["n"] ?? 0)  \(one["status"] ?? "")  round \(one["round"] ?? 0)  image \(one["image"] ?? 0) \(one["name"] ?? "")  x \(number(one["x"] as? Double ?? 0)) y \(number(one["y"] as? Double ?? 0)) w \(number(one["w"] as? Double ?? 0)) h \(number(one["h"] as? Double ?? 0))  \(one["text"] ?? "")")
		}
	}

	static func pinned(_ store: Store, _ image: Int, _ text: String, _ status: String, _ box: [Double]) -> Int {
		var n = 0
		store.transaction {
			store.exec("UPDATE design_boards SET findings = findings + 1 WHERE id = (SELECT board_id FROM design_images WHERE id = ?)", [image])
			let held = store.rows("SELECT b.findings, b.round FROM design_boards b JOIN design_images i ON i.board_id = b.id WHERE i.id = ?", [image]).first
			n = held?.int(0) ?? 0
			store.exec("INSERT INTO design_pins (image_id, n, x, y, w, h, text, status, round, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", [image, n, box[0], box[1], box[2], box[3], text, status, held?.int(1) ?? 1, Tasks.stamp()])
		}
		return n
	}

	static func report(_ store: Store, _ file: String, _ image: Int?) -> Int32 {
		guard let any = try? JSONSerialization.jsonObject(with: Data(Base.read(Memory.absolute(file)).utf8)) else { return Base.fail("design: \(file) is not a JSON audit report") }
		var items: [(item: Json, status: String?)] = []
		if let list = any as? [Json] {
			items = list.map { ($0, nil) }
		} else if let top = any as? Json {
			items = (top["findings"] as? [Json] ?? []).map { ($0, nil) }
			for (key, status) in sections.sorted(by: { $0.key < $1.key }) { items += (top[key] as? [Json] ?? []).map { ($0, status as String?) } }
		}
		guard !items.isEmpty else { return Base.fail("design: \(file) holds no findings, a report is an array of findings, {\"findings\": [...]} or axe style violations, passes and incomplete") }
		var plans: [(image: Int, text: String, status: String, box: [Double])] = []
		var refused: [String] = []
		for (at, one) in items.enumerated() {
			let label = "item \(at + 1)"
			let help = (one.item["text"] as? String) ?? (one.item["help"] as? String) ?? ""
			let text = ((one.item["id"] as? String).map { $0 + ": " } ?? "") + help
			let word = (one.item["status"] as? String)?.lowercased() ?? ""
			let status = one.status ?? verdicts[word]
			let target = (one.item["image"] as? Int) ?? image
			if help.isEmpty { refused.append("\(label) has no text") }
			guard let status else {
				refused.append("\(label) has status \"\(word)\", which maps to none of " + statuses.joined(separator: ", "))
				continue
			}
			guard let target, !store.rows("SELECT 1 FROM design_images WHERE id = ? AND board_id IN (SELECT id FROM design_boards WHERE project_id = ?)", [target, Tasks.project]).isEmpty else {
				refused.append("\(label) names no image of this project, give image in the item or --image")
				continue
			}
			plans.append((target, text, status, ["x", "y", "w", "h"].map { min(1, max(0, one.item[$0] as? Double ?? 0)) }))
		}
		guard refused.isEmpty else { return Base.fail("design: report refused, " + refused.joined(separator: "; ")) }
		for plan in plans {
			if let held = store.rows("SELECT id, n FROM design_pins WHERE image_id = ? AND text = ?", [plan.image, plan.text]).first {
				store.exec("UPDATE design_pins SET status = ?, round = (SELECT b.round FROM design_boards b JOIN design_images i ON i.board_id = b.id WHERE i.id = design_pins.image_id), at = ? WHERE id = ?", [plan.status, Tasks.stamp(), held.int(0)])
				Base.say("design: finding \(held.int(1)) on image \(plan.image) \(plan.status)")
			} else {
				Base.say("design: finding \(pinned(store, plan.image, plan.text, plan.status, plan.box)) on image \(plan.image) \(plan.status)")
			}
		}
		return 0
	}

	static func renders(_ store: Store, _ board: Int) -> [String] {
		var said: [String] = []
		for row in store.rows("SELECT id, name, image FROM design_images WHERE board_id = ? ORDER BY id", [board]) {
			guard let made = small(row.data(2)) else {
				said.append("design: image \(row.int(0)) could not be rendered at tab size")
				continue
			}
			store.exec("UPDATE design_images SET tab = ?, small = ? WHERE id = ?", [made.tab, made.check, row.int(0)])
			if made.check == "lost" { said.append("design: image \(row.int(0)) \(row.text(1)) is lost at tab size") }
		}
		return said
	}

	static func luminance(_ hex: String) -> Double {
		let c = rgb(hex)
		func linear(_ value: Double) -> Double { value / 255 <= 0.03928 ? value / 255 / 12.92 : pow((value / 255 + 0.055) / 1.055, 2.4) }
		return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
	}

	static func contrast(_ a: String, _ b: String) -> Double {
		let x = luminance(a), y = luminance(b)
		return (max(x, y) + 0.05) / (min(x, y) + 0.05)
	}

	static func tokens(_ made: Json, _ complete: Bool) -> [String] {
		var out: [String] = []
		let colors = made["colors"] as? Json ?? [:]
		let valid = { (key: String) in (colors[key] as? String).map { $0.count == 7 && $0.hasPrefix("#") && $0.dropFirst().allSatisfy(\.isHexDigit) } ?? false }
		for role in roles where complete && colors[role] == nil { out.append("colors.\(role) is required") }
		for role in colors.keys.sorted() {
			if !roles.contains(role) {
				out.append("colors.\(role) is not one of " + roles.joined(separator: ", "))
			} else if !valid(role) {
				out.append("colors.\(role) is not #rrggbb")
			}
		}
		for (role, least) in [("text", 4.5), ("accent", 3.0)] where valid("background") && valid(role) {
			let ratio = contrast(colors[role] as? String ?? "", colors["background"] as? String ?? "")
			if ratio < least { out.append("colors.\(role) on colors.background has contrast \(number(ratio)), below \(number(least))") }
		}
		for (face, value) in (made["fonts"] as? Json ?? [:]).sorted(by: { $0.key < $1.key }) {
			if !faces.contains(face) {
				out.append("fonts.\(face) is not one of " + faces.joined(separator: ", "))
			} else if ((value as? Json)?["family"] as? String ?? "").isEmpty {
				out.append("fonts.\(face).family is required")
			}
		}
		for key in ["type", "radius", "spacing"] {
			guard let part = made[key] as? Json else { continue }
			if let ratio = part["ratio"] {
				let value = (ratio as? Double) ?? Double(ratio as? String ?? "")
				if value == nil || !(1.0...3.0).contains(value!) { out.append("\(key).ratio is a number from 1 to 3") }
			}
			if let base = part["base"], Double((base as? String ?? "").prefix { $0.isNumber || $0 == "." }) == nil { out.append("\(key).base is a length such as 1rem") }
		}
		return out
	}

	static func overlay(_ base: Json, _ file: Json) -> Json {
		var out = base
		for key in ["colors", "type", "radius", "spacing"] {
			if let part = file[key] as? Json { out[key] = (out[key] as? Json ?? [:]).merging(part) { _, new in new } }
		}
		if let fonts = file["fonts"] as? Json {
			out["fonts"] = fonts
			if let family = (fonts["text"] as? Json)?["family"] as? String {
				var part = out["type"] as? Json ?? [:]
				part["family"] = family
				out["type"] = part
			}
		}
		return scale(out)
	}

	static func families(_ spec: Json) -> [String] {
		var names = ((spec["fonts"] as? Json ?? [:]).values.compactMap { ($0 as? Json)?["family"] as? String })
		if let family = (spec["type"] as? Json)?["family"] as? String { names.append(family) }
		return Array(Set(names.flatMap { $0.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " '\"")) } }.filter { !$0.isEmpty && !generic.contains($0.lowercased()) })).sorted()
	}

	static func unrecorded(_ store: Store, _ spec: Json) -> [String] {
		families(spec).filter { store.rows("SELECT 1 FROM design_ledger WHERE project_id = ? AND kind = 'font' AND subject = ?", [Tasks.project, $0]).isEmpty }
	}

	static func keep(_ store: Store, _ name: String, _ named: [String: String]) -> Int32 {
		guard let row = store.rows("SELECT id, palette, spec FROM design_concepts WHERE project_id = ? AND name = ?", [Tasks.project, name]).first else { return Base.fail(usage, 2) }
		let held = Base.parse(row.text(2)) ?? [:]
		let picked = ids(named["rule"])
		let found = Set(store.rows("SELECT id FROM design_rules WHERE project_id = ?", [Tasks.project]).map { $0.int(0) })
		guard picked.allSatisfy(found.contains) else { return Base.fail("design: no rule " + picked.filter { !found.contains($0) }.map(String.init).joined(separator: ", ") + ", slybar design rules search lists them") }
		var made: Json?
		if let value = named["set"] {
			guard var parsed = object(value) else { return Base.fail("design: --set takes the spec as one JSON object or the path of a tokens file", 2) }
			if value.hasPrefix("{") {
				parsed["fonts"] = parsed["fonts"] ?? held["fonts"]
				made = scale(parsed)
			} else {
				let problems = tokens(parsed, true)
				guard problems.isEmpty else { return Base.fail("design: tokens refused, " + problems.joined(separator: "; ")) }
				made = overlay(["concept": name], parsed)
			}
		} else if named["build"] != nil {
			var built = build(name, row.text(1).split(separator: ",").map(String.init), shown(store, Tasks.project, row.int(0)))
			if let path = named["tokens"] {
				guard let file = object(path) else { return Base.fail("design: --tokens takes a tokens file as JSON", 2) }
				var problems = tokens(file, false)
				if problems.isEmpty {
					built = overlay(built, file)
					problems = tokens(built, true)
				}
				guard problems.isEmpty else { return Base.fail("design: tokens refused, " + problems.joined(separator: "; ")) }
			}
			made = built
		}
		guard made != nil || named["rule"] != nil else { return Base.fail(usage, 2) }
		store.transaction {
			if let made { store.exec("UPDATE design_concepts SET spec = ?, at = ? WHERE project_id = ? AND id = ?", [Base.text(made), Tasks.stamp(), Tasks.project, row.int(0)]) }
			if named["rule"] != nil {
				store.exec("DELETE FROM links WHERE project_id = ? AND source_kind = 'concept' AND source_id = ? AND rel = 'rules'", [Tasks.project, row.int(0)])
				picked.forEach { store.exec("INSERT OR IGNORE INTO links (project_id, source_kind, source_id, rel, target_kind, target, at) VALUES (?, 'concept', ?, 'rules', 'rule', ?, ?)", [Tasks.project, row.int(0), String($0), Tasks.stamp()]) }
			}
		}
		if named["rule"] != nil {
			Index.graph()?.write(drop: [Drop(Tasks.project, sourceKind: "concept", sources: [row.int(0)], rels: ["rules"])], add: picked.map { GraphEdge(Tasks.project, "concept", row.int(0), "rules", "rule", $0) })
		}
		Base.say("design: spec of \(name) kept" + (named["rule"] != nil ? ", \(picked.count) rules" : ""))
		if let made { unrecorded(store, made).forEach { Base.say("design: font \($0) has no ledger record, slybar design ledger font \"\($0)\" --source <where> --licence <licence>") } }
		return 0
	}

	static func clean(_ store: Store) -> [String] {
		var out: [String] = []
		for row in entries(store, nil) {
			let label = "\(row["kind"] as? String ?? "") \(row["subject"] as? String ?? "")"
			if (row["source"] as? String ?? "").isEmpty { out.append("design: \(label) has no source") }
			if row["kind"] as? String != "image", (row["licence"] as? String ?? "").isEmpty { out.append("design: \(label) has no licence") }
		}
		for row in store.rows("SELECT spec FROM design_concepts WHERE project_id = ?", [Tasks.project]) {
			for family in unrecorded(store, Base.parse(row.text(0)) ?? [:]) where !out.contains("design: font \(family) is used by a spec and has no ledger record") {
				out.append("design: font \(family) is used by a spec and has no ledger record")
			}
		}
		return out
	}

	static func ledger(_ store: Store, _ words: [String], _ named: [String: String], _ piped: Bool) -> Int32 {
		if words.first == "check" {
			let found = clean(store)
			found.isEmpty ? Base.say("design: ledger clean") : found.forEach(Base.say)
			return found.isEmpty ? 0 : 1
		}
		if words.first == "drop" {
			guard words.count > 2, ["font", "icon"].contains(words[1]) else { return Base.fail(usage, 2) }
			store.exec("DELETE FROM design_ledger WHERE project_id = ? AND kind = ? AND subject = ?", [Tasks.project, words[1], words.dropFirst(2).joined(separator: " ")])
			Base.say("design: \(words[1]) \(words.dropFirst(2).joined(separator: " ")) left the ledger")
			return 0
		}
		let kind = words.first
		guard kind == nil || kinds.contains(kind!) else { return Base.fail(usage, 2) }
		var found = entries(store, kind)
		if let kind, words.count > 1 {
			let subject = words.dropFirst().joined(separator: " ")
			let given = named.filter { ["source", "licence", "author"].contains($0.key) }
			var image: Int?
			if kind == "image" {
				image = Int(subject)
				guard let image, !store.rows("SELECT 1 FROM design_images WHERE id = ? AND board_id IN (SELECT id FROM design_boards WHERE project_id = ?)", [image, Tasks.project]).isEmpty else { return Base.fail("design: no image \(subject)") }
			}
			if !given.isEmpty { record(store, kind, subject, image, "", given) }
			found = entries(store, kind).filter { $0["subject"] as? String == subject }
			guard !found.isEmpty else { return Base.fail("design: no ledger record for \(kind) \(subject), give --source and --licence to make one") }
		}
		if piped {
			Base.say(Base.text(found))
			return 0
		}
		for row in found {
			Base.say("\(row["kind"] as? String ?? "") \(row["subject"] as? String ?? "") \(row["name"] as? String ?? "")  source \(row["source"] as? String ?? "")  licence \((row["licence"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "unknown")  author \(row["author"] as? String ?? "")")
		}
		return 0
	}

	static func csv(_ text: String) -> [[String]] {
		let chars = Array(text.replacingOccurrences(of: "\u{FEFF}", with: ""))
		var rows: [[String]] = []
		var row: [String] = []
		var field = ""
		var quoted = false
		var at = 0
		while at < chars.count {
			let c = chars[at]
			if quoted {
				if c == "\"" {
					if at + 1 < chars.count, chars[at + 1] == "\"" {
						field.append("\"")
						at += 1
					} else {
						quoted = false
					}
				} else {
					field.append(c)
				}
			} else if c == "\"" {
				quoted = true
			} else if c == "," {
				row.append(field)
				field = ""
			} else if c == "\n" || c == "\r\n" || c == "\r" {
				row.append(field)
				rows.append(row)
				row = []
				field = ""
			} else {
				field.append(c)
			}
			at += 1
		}
		if !field.isEmpty || !row.isEmpty {
			row.append(field)
			rows.append(row)
		}
		return rows.filter { $0 != [""] }
	}

	static func rule(_ row: [String: String]) -> [String] {
		var out: [String] = []
		for column in ["category", "pattern", "style", "colour", "type", "effects", "decision", "anti"] where (row[column] ?? "").isEmpty { out.append("\(column) is required") }
		if !["HIGH", "MEDIUM", "LOW"].contains(row["severity"] ?? "") { out.append("severity is HIGH, MEDIUM or LOW") }
		if let text = row["decision"], !text.isEmpty {
			let parsed = Base.parse(text) ?? [:]
			let sound = !parsed.isEmpty && parsed.values.allSatisfy { value in (value as? [String]).map { !$0.isEmpty && $0.allSatisfy { $0.contains(":") && !$0.hasPrefix(":") && !$0.hasSuffix(":") } } ?? false }
			if !sound { out.append("decision is a JSON object of lists of kind:value") }
		}
		if let text = row["confidence"], !text.isEmpty, !(Double(text).map { (0.0...1.0).contains($0) } ?? false) { out.append("confidence is a number from 0 to 1") }
		return out
	}

	static func flat(_ value: Any?) -> String {
		switch value {
		case let text as String: return text.trimmingCharacters(in: .whitespacesAndNewlines)
		case let number as NSNumber: return number.stringValue
		case let other?: return Base.text(other)
		default: return ""
		}
	}

	static func catalog(_ store: Store, _ file: String) -> Int32 {
		let text = Base.read(Memory.absolute(file))
		guard !text.isEmpty else { return Base.fail("design: could not read \(file)") }
		var records: [[String: String]] = []
		if file.lowercased().hasSuffix(".json") {
			guard let any = try? JSONSerialization.jsonObject(with: Data(text.utf8)), let list = (any as? [Json]) ?? (any as? Json)?["rules"] as? [Json] else { return Base.fail("design: a rules file is a JSON array of rows or {\"rules\": [...]}") }
			records = list.map { row in Dictionary(uniqueKeysWithValues: fields.map { ($0.1, flat(row[$0.0])) }) }
		} else {
			let table = csv(text)
			guard let head = table.first else { return Base.fail("design: \(file) holds no rows") }
			let names = head.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
			let absent = fields.filter { !names.contains($0.0.lowercased()) }.map { $0.0 }
			guard absent.isEmpty else { return Base.fail("design: \(file) lacks the columns " + absent.joined(separator: ", ")) }
			records = table.dropFirst().map { line in Dictionary(uniqueKeysWithValues: fields.map { field in (field.1, names.firstIndex(of: field.0.lowercased()).flatMap { $0 < line.count ? line[$0].trimmingCharacters(in: .whitespacesAndNewlines) : nil } ?? "") }) }
		}
		guard !records.isEmpty else { return Base.fail("design: \(file) holds no rows") }
		var problems: [String] = []
		for (at, row) in records.enumerated() {
			problems += rule(row).map { "row \(at + 1) \(row["category"] ?? ""): \($0)" }
		}
		for (name, count) in Dictionary(grouping: records.map { $0["category"] ?? "" }, by: { $0 }).mapValues(\.count) where count > 1 && !name.isEmpty { problems.append("category \(name) is in \(count) rows") }
		guard problems.isEmpty else {
			problems.forEach { Base.say("design: " + $0) }
			return Base.fail("design: \(file) refused, \(problems.count) problems, nothing imported")
		}
		let ok = store.transaction {
			store.many("INSERT INTO design_rules (project_id, category, pattern, style, colour, type, effects, decision, anti, severity, reason, confidence, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (project_id, category) DO UPDATE SET pattern = excluded.pattern, style = excluded.style, colour = excluded.colour, type = excluded.type, effects = excluded.effects, decision = excluded.decision, anti = excluded.anti, severity = excluded.severity, reason = excluded.reason, confidence = excluded.confidence, at = excluded.at",
				records.map { row -> [Any?] in
					var args: [Any?] = [Tasks.project]
					args += ["category", "pattern", "style", "colour", "type", "effects", "decision", "anti", "severity", "reason"].map { (row[$0] ?? "") as Any? }
					return args + [Double(row["confidence"] ?? ""), Tasks.stamp()]
				})
		}
		guard ok else { return Base.fail("design: the rules could not be written") }
		Base.say("design: \(records.count) rules imported")
		return 0
	}

	static func search(_ store: Store, _ terms: [String], _ limit: Int) -> [Json] {
		let weights = [(1, 5), (2, 3), (3, 3), (4, 2), (5, 2), (6, 2), (7, 1), (8, 1), (10, 1)]
		let words = terms.map { $0.lowercased() }
		let scored = store.rows("SELECT id, category, pattern, style, colour, type, effects, decision, anti, severity, reason FROM design_rules WHERE project_id = ? ORDER BY id", [Tasks.project]).map { row -> (score: Int, row: Row) in
			(words.reduce(0) { total, word in total + weights.reduce(0) { $0 + (row.text($1.0).lowercased().contains(word) ? $1.1 : 0) } }, row)
		}.filter { $0.score > 0 }.sorted { $0.score > $1.score }
		return scored.prefix(limit).map { ["id": $0.row.int(0), "category": $0.row.text(1), "pattern": $0.row.text(2), "style": $0.row.text(3), "colour": $0.row.text(4), "type": $0.row.text(5), "effects": $0.row.text(6), "decision": $0.row.text(7), "anti": $0.row.text(8), "severity": $0.row.text(9), "reason": $0.row.text(10), "score": $0.score] as Json }
	}

	static func rules(_ store: Store, _ words: [String], _ named: [String: String], _ piped: Bool) -> Int32 {
		switch words.first ?? "" {
		case "import":
			guard words.count == 2 else { return Base.fail(usage, 2) }
			return catalog(store, words[1])
		case "search":
			guard words.count > 1 else { return Base.fail(usage, 2) }
			let found = search(store, Array(words.dropFirst()), Int(named["limit"] ?? "") ?? 8)
			if piped {
				Base.say(Base.text(found))
			} else {
				for one in found { Base.say("\(one["id"] ?? 0)  \(one["severity"] ?? "")  \(one["category"] ?? ""): \(one["pattern"] ?? ""); \(one["style"] ?? ""); \(one["colour"] ?? ""); \(one["type"] ?? ""); \(one["effects"] ?? ""); avoid \(one["anti"] ?? "")  [\(one["score"] ?? 0)]") }
			}
			return found.isEmpty ? 1 : 0
		case "check":
			var problems: [String] = []
			for row in store.rows("SELECT id, category, pattern, style, colour, type, effects, decision, anti, severity, reason, confidence FROM design_rules WHERE project_id = ? ORDER BY id", [Tasks.project]) {
				let held = Dictionary(uniqueKeysWithValues: zip(["category", "pattern", "style", "colour", "type", "effects", "decision", "anti", "severity", "reason"], (1...10).map { row.text($0) })).merging(["confidence": row.has(11) ? number(row.real(11)) : ""]) { $1 }
				problems += rule(held).map { "design: rule \(row.int(0)) \(row.text(1)): \($0)" }
			}
			problems.isEmpty ? Base.say("design: rules clean") : problems.forEach(Base.say)
			return problems.isEmpty ? 0 : 1
		case "":
			Base.say("design: \(store.rows("SELECT count(*) FROM design_rules WHERE project_id = ?", [Tasks.project]).first?.int(0) ?? 0) rules")
			return 0
		default: return Base.fail(usage, 2)
		}
	}

	static func rounds(_ store: Store, _ name: String, _ only: [Int]) -> Int32 {
		let held = board(store, name)
		let known = Set(findings(store, name).map { $0["n"] as? Int ?? 0 })
		guard only.allSatisfy(known.contains) else { return Base.fail("design: no finding " + only.filter { !known.contains($0) }.map(String.init).joined(separator: ", ") + " on \(name)") }
		store.transaction {
			store.exec("UPDATE design_boards SET round = round + 1 WHERE project_id = ? AND id = ?", [Tasks.project, held.id])
			if only.isEmpty {
				store.exec("UPDATE design_pins SET status = 'unverified', round = ? WHERE status != 'resolved' AND image_id IN (SELECT id FROM design_images WHERE board_id = ?)", [held.round + 1, held.id])
			} else {
				var args: [Any?] = [held.round + 1]
				args += only.map { $0 as Any? }
				args.append(held.id)
				store.exec("UPDATE design_pins SET status = 'unverified', round = ? WHERE n IN (" + only.map { _ in "?" }.joined(separator: ", ") + ") AND image_id IN (SELECT id FROM design_images WHERE board_id = ?)", args)
			}
		}
		Base.say("design: \(name) round \(held.round + 1), " + (only.isEmpty ? "every finding not resolved is unverified" : "finding " + only.map(String.init).joined(separator: ", ") + " unverified, the others keep their status and number"))
		renders(store, held.id).forEach(Base.say)
		return 0
	}

	static func run(_ args: [String]) -> Int32 {
		guard !Tasks.main.isEmpty else { return Base.fail("design: not inside a git repository", 2) }
		guard Consent.allows(Tasks.main, "design") else { return Base.fail("design: the designer is off for \(Tasks.main); slybar project on design turns it on", 3) }
		guard let store = Tasks.store(true) else { return Base.fail("design: no store at \(Index.database)") }
		let rest = Array(args.dropFirst())
		let (named, words) = Memory.options(rest)
		let changing = ["add", "shot", "note", "drop", "pin", "finding", "round", "concept", "spec", "ledger", "rules", "tie", "capture"].contains(args.first ?? "")
		let graph = changing || args.first == "graph" ? Index.graph() : nil
		if let graph { imports(graph, store) }
		defer {
			if changing {
				if let graph, args.first != "capture" {
					let by = Boxes.who(named)
					if mirror(graph, store, Tasks.project, Tasks.main, who: by) == nil {
						Base.say("design: the graph store did not take the design: " + graph.error)
					} else {
						follow(graph, store, Tasks.project, Tasks.main, who: by).forEach(Base.say)
					}
				}
				Base.notify("design", Tasks.main)
			}
		}
		let piped = named["json"] != nil || isatty(1) == 0
		switch args.first ?? "" {
		case "add":
			guard !words.isEmpty else { return Base.fail(usage, 2) }
			let said = add(store, words, named["board"].flatMap { $0.isEmpty ? nil : $0 } ?? "inspiration", named["note"] ?? "", named.filter { ["source", "licence", "author"].contains($0.key) })
			said.forEach(Base.say)
			return said.contains { $0.hasPrefix("design: image ") } ? 0 : 1
		case "shot":
			guard !words.isEmpty else { return Base.fail(usage, 2) }
			let said = shot(store, graph, words, named["board"].flatMap { $0.isEmpty ? nil : $0 } ?? screens, named["note"] ?? "", named)
			said.forEach { Base.say($0.said) }
			return said.contains { $0.image != nil } ? 0 : 1
		case "tie":
			guard words.count == 2, let image = Int(words[0]) else { return Base.fail(usage, 2) }
			guard let graph else { return Base.fail("design: the graph store of \(Index.database) is not kept, SLYCBAR_PG names its folder", 1) }
			let id = screen(drawing(store, Tasks.project).parts, words[1])
			guard tie(graph, store, Tasks.project, image, id, who: Boxes.who(named)) else { return Base.fail("design: no image \(image) in this project, or the graph store did not take the link: " + graph.error) }
			Base.say("design: image \(image) shows \(id)")
			return 0
		case "capture":
			guard words.count == 1, let task = Int(words[0]) else { return Base.fail(usage, 2) }
			guard let found = store.rows("SELECT domain FROM tasks WHERE project_id = ? AND id = ?", [Tasks.project, task]).first else { return Base.fail("design: no task \(task)") }
			guard found.text(0) == "frontend" else { return 0 }
			guard let graph else { return Base.fail("design: the graph store of \(Index.database) is not kept, SLYCBAR_PG names its folder", 1) }
			capture(store, graph, Tasks.project, Tasks.main, task, who: Boxes.who(named)).forEach(Base.say)
			return 0
		case "graph":
			guard let graph else { return Base.fail("design: the graph store of \(Index.database) is not kept, SLYCBAR_PG names its folder", 1) }
			guard mirror(graph, store, Tasks.project, Tasks.main, who: Boxes.who(named)) != nil else { return Base.fail("design: the graph store did not take the design: " + graph.error) }
			let found = tree(graph, Tasks.project)
			if piped {
				Base.say(Base.text(found))
			} else {
				for one in found {
					Base.say("\(one["screen"] as? String ?? "")\t" + (one["image"].map { "image \($0)  \(one["width"] ?? 0)x\(one["height"] ?? 0)" } ?? "no image") + "\t\(one["revisions"] ?? 0) revisions\t\(one["images"] ?? 0) images\t" + (one["components"] as? [String] ?? []).joined(separator: ", "))
				}
			}
			return 0
		case "note":
			guard let id = words.first.flatMap({ Int($0) }) else { return Base.fail(usage, 2) }
			store.exec("UPDATE design_images SET note = ? WHERE id = ? AND board_id IN (SELECT id FROM design_boards WHERE project_id = ?)", [words.dropFirst().joined(separator: " "), id, Tasks.project])
			Base.say("design: note on image \(id)")
			return 0
		case "drop":
			let ids = words.compactMap { Int($0) }
			guard !ids.isEmpty else { return Base.fail(usage, 2) }
			ids.forEach { id in
				store.transaction {
					store.exec("DELETE FROM links WHERE project_id = ? AND target_kind = 'image' AND target IN (SELECT CAST(id AS TEXT) FROM design_images WHERE id = ? AND board_id IN (SELECT id FROM design_boards WHERE project_id = ?))", [Tasks.project, id, Tasks.project])
					store.exec("DELETE FROM design_images WHERE id = ? AND board_id IN (SELECT id FROM design_boards WHERE project_id = ?)", [id, Tasks.project])
				}
				Index.graph()?.write(drop: [Drop(Tasks.project, targetKind: "image", targets: [id]), Drop(Tasks.project, sourceKind: "image", sources: [id])])
			}
			Base.say("design: \(ids.count) images dropped")
			return 0
		case "pin":
			guard let id = words.first.flatMap({ Int($0) }), store.rows("SELECT 1 FROM design_images WHERE id = ? AND board_id IN (SELECT id FROM design_boards WHERE project_id = ?)", [id, Tasks.project]).first != nil, let text = named["text"], !text.isEmpty else { return Base.fail(usage, 2) }
			let at = { (key: String) in min(1, max(0, Double(named[key] ?? "") ?? 0)) }
			Base.say("design: finding \(pinned(store, id, text, "present", [at("x"), at("y"), at("w"), at("h")])) on image \(id)")
			return 0
		case "finding":
			if words.first == "import" {
				guard words.count == 2 else { return Base.fail(usage, 2) }
				return report(store, words[1], named["image"].flatMap { Int($0) })
			}
			let name = named["board"] ?? screens
			var id = words.first.flatMap { Int($0) }
			if let n = named["n"].flatMap({ Int($0) }) {
				guard let found = findings(store, name).first(where: { $0["n"] as? Int == n }) else { return Base.fail("design: no finding \(n) on \(name)") }
				id = found["id"] as? Int
			}
			guard let id else { return Base.fail(usage, 2) }
			if let status = named["status"] {
				guard statuses.contains(status) else { return Base.fail("design: the status is one of " + statuses.joined(separator: ", "), 2) }
				store.exec("UPDATE design_pins SET status = ?, at = ? WHERE id = ? AND image_id IN (SELECT i.id FROM design_images i JOIN design_boards b ON b.id = i.board_id WHERE b.project_id = ?)", [status, Tasks.stamp(), id, Tasks.project])
			}
			if let text = named["text"], !text.isEmpty { store.exec("UPDATE design_pins SET text = ?, at = ? WHERE id = ? AND image_id IN (SELECT i.id FROM design_images i JOIN design_boards b ON b.id = i.board_id WHERE b.project_id = ?)", [text, Tasks.stamp(), id, Tasks.project]) }
			guard let pin = store.rows("SELECT b.name FROM design_pins p JOIN design_images i ON i.id = p.image_id JOIN design_boards b ON b.id = i.board_id WHERE p.id = ? AND b.project_id = ?", [id, Tasks.project]).first else { return Base.fail("design: no finding \(id)") }
			if named["status"] == nil && named["text"] == nil { show(findings(store, pin.text(0)).filter { $0["id"] as? Int == id }, piped) } else { Base.say("design: finding \(id) " + (named["status"] ?? "changed")) }
			return 0
		case "fix":
			let name = named["board"] ?? screens
			let numbers = words.compactMap { Int($0) }
			let all = findings(store, name)
			let known = Set(all.map { $0["n"] as? Int ?? 0 })
			guard numbers.allSatisfy(known.contains) else { return Base.fail("design: no finding " + numbers.filter { !known.contains($0) }.map(String.init).joined(separator: ", ") + " on \(name)") }
			let chosen = all.filter { numbers.isEmpty ? ["present", "partial"].contains($0["status"] as? String ?? "") : numbers.contains($0["n"] as? Int ?? 0) }
			show(chosen, piped)
			return chosen.isEmpty ? 1 : 0
		case "round":
			return rounds(store, named["board"] ?? screens, ids(named["findings"]))
		case "concept": return concept(store, words.first ?? "", named)
		case "spec":
			guard let name = words.first else { return Base.fail(usage, 2) }
			return keep(store, name, named)
		case "ledger": return ledger(store, words, named, piped)
		case "rules": return rules(store, words, named, piped)
		case "get":
			guard let found = spec(store, Tasks.project, named["concept"]) else { return Base.fail("design: no concept is chosen yet, choose one in the Slyed designer or slybar design concept <name> --choose") }
			Base.say(piped ? Base.text(found) : lines(found).joined(separator: "\n"))
			return 0
		case "", "--json", "show":
			let found = dump(store)
			if piped {
				Base.say(Base.text(found))
				return 0
			}
			for board in found["boards"] as? [Json] ?? [] {
				Base.say("\(board["name"] as? String ?? "")  \(board["kind"] as? String ?? "")  round \(board["round"] as? Int ?? 1)  \(board["images"] as? Int ?? 0) images")
			}
			for concept in found["concepts"] as? [Json] ?? [] {
				Base.say("concept \(concept["name"] as? String ?? "")" + ((concept["chosen"] as? Bool ?? false) ? " chosen" : "") + "  " + (concept["palette"] as? [String] ?? []).joined(separator: " "))
			}
			return 0
		default: return Base.fail(usage, 2)
		}
	}
}

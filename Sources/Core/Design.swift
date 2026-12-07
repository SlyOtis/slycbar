import CoreGraphics
import CryptoKit
import Foundation
import Store
import ImageIO
import UniformTypeIdentifiers

enum Design {
	static let usage = "usage: slybar design [--json]|add <file|url>... [--board name] [--note text]|note <image> <text>|drop <image>...|pin <image> --x f --y f --w f --h f --text t|finding <pin> [--status resolved|present|partial|unverified] [--text t]|round [--board name]|concept <name> [--add id,id] [--remove id,id] [--take <image>=palette,type,layout,motion,components] [--choose] [--drop]|spec <concept> --set <json>|--build|get [--concept name]; json in a pipe"
	static let takes = ["palette", "type", "layout", "motion", "components"]
	static let statuses = ["resolved", "present", "partial", "unverified"]
	static let screens = "screens"
	static let roles = ["background", "surface", "text", "muted", "accent", "accent2"]

	static func board(_ store: Store, _ name: String) -> (id: Int, round: Int) {
		if let found = store.rows("SELECT id, round FROM design_boards WHERE project_id = ? AND name = ?", [Tasks.project, name]).first { return (found.int(0), found.int(1)) }
		store.exec("INSERT INTO design_boards (project_id, name, kind, round, at) VALUES (?, ?, ?, 1, ?)", [Tasks.project, name, name == screens ? "screens" : "inspiration", Tasks.stamp()])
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

	static func picture(_ data: Data) -> (width: Int, height: Int, thumb: Data, palette: [String])? {
		guard let source = CGImageSourceCreateWithData(data as CFData, nil), let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
		let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 480, kCGImageSourceCreateThumbnailWithTransform: true]
		guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
		let out = NSMutableData()
		guard let target = CGImageDestinationCreateWithData(out as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
		CGImageDestinationAddImage(target, small, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
		guard CGImageDestinationFinalize(target) else { return nil }
		return (props[kCGImagePropertyPixelWidth] as? Int ?? small.width, props[kCGImagePropertyPixelHeight] as? Int ?? small.height, out as Data, colours(small))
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

	static func add(_ store: Store, _ sources: [String], _ name: String, _ note: String) -> [String] {
		let held = board(store, name)
		var said: [String] = []
		for given in sources {
			guard let found = fetch(given) else {
				said.append("design: could not read \(given)")
				continue
			}
			guard let made = picture(found.data) else {
				said.append("design: \(given) is not an image")
				continue
			}
			let hash = Insecure.SHA1.hash(data: found.data).map { String(format: "%02x", $0) }.joined()
			store.exec("INSERT OR IGNORE INTO design_images (board_id, name, source, hash, width, height, image, thumb, palette, note, round, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
				[held.id, found.name, found.source, hash, made.width, made.height, found.data, made.thumb, made.palette.joined(separator: ","), note, held.round, Tasks.stamp()])
			let id = store.rows("SELECT id FROM design_images WHERE board_id = ? AND hash = ?", [held.id, hash]).first?.int(0) ?? 0
			said.append("design: image \(id) \(found.name) on \(name), \(made.width)x\(made.height), " + made.palette.joined(separator: " "))
		}
		return said
	}

	static func sync(_ store: Store) {
		let fm = FileManager.default
		let held = board(store, screens)
		let known = Set(store.rows("SELECT source FROM design_images WHERE board_id = ?", [held.id]).map { $0.text(0) })
		var fresh: [String] = []
		for folder in ((try? fm.contentsOfDirectory(atPath: Tasks.board)) ?? []).filter({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) {
			for name in ((try? fm.contentsOfDirectory(atPath: Tasks.board + "/" + folder)) ?? []).sorted() where name.lowercased().hasSuffix(".png") {
				let path = Tasks.board + "/" + folder + "/" + name
				if !known.contains(String(path.dropFirst(Tasks.main.count + 1))) { fresh.append(path) }
			}
		}
		if !fresh.isEmpty { _ = add(store, fresh, screens, "") }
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

	static func shown(_ store: Store, _ concept: Int) -> [Json] {
		store.rows("SELECT i.name, c.path, i.note FROM links c JOIN design_images i ON i.id = CAST(c.target AS INTEGER) WHERE c.project_id = ? AND c.source_kind = 'concept' AND c.source_id = ? AND c.rel = 'takes' AND c.target_kind = 'image' ORDER BY i.id", [Tasks.project, concept]).map { ["image": $0.text(0), "takes": $0.text(1).split(separator: ",").map(String.init), "note": $0.text(2)] as Json }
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

	static func spec(_ store: Store, _ name: String?) -> Json? {
		let row = name.map { store.rows("SELECT id, name, palette, spec FROM design_concepts WHERE project_id = ? AND name = ?", [Tasks.project, $0]).first } ?? store.rows("SELECT id, name, palette, spec FROM design_concepts WHERE project_id = ? AND chosen = 1", [Tasks.project]).first
		guard let row else { return nil }
		if let held = Base.parse(row.text(3)), !held.isEmpty { return held }
		return build(row.text(1), row.text(2).split(separator: ",").map(String.init), shown(store, row.int(0)))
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
		let images = store.rows("SELECT i.id, i.board_id, i.name, i.source, i.width, i.height, i.palette, i.note, i.round, i.at FROM design_images i JOIN design_boards b ON b.id = i.board_id WHERE b.project_id = ? ORDER BY i.id", [Tasks.project]).filter { !Consent.ruled(Tasks.main, "image", String($0.int(0)), "design") }.map { row -> Json in
			["id": row.int(0), "board": row.int(1), "name": row.text(2), "source": row.text(3), "width": row.int(4), "height": row.int(5), "palette": row.text(6).split(separator: ",").map(String.init), "note": row.text(7), "round": row.int(8), "at": row.text(9), "pins": pins[row.int(0)] ?? []]
		}
		let concepts = store.rows("SELECT id, name, chosen, palette, spec FROM design_concepts WHERE project_id = ? ORDER BY id", [Tasks.project]).map { row -> Json in
			["id": row.int(0), "name": row.text(1), "chosen": row.int(2) == 1, "palette": row.text(3).split(separator: ",").map(String.init), "spec": spec(store, row.text(1)) ?? [:],
				"images": store.rows("SELECT CAST(target AS INTEGER), path FROM links WHERE project_id = ? AND source_kind = 'concept' AND source_id = ? AND rel = 'takes' AND target_kind = 'image' ORDER BY CAST(target AS INTEGER)", [Tasks.project, row.int(0)]).map { ["image": $0.int(0), "takes": $0.text(1).split(separator: ",").map(String.init)] as Json }]
		}
		return ["store": Index.database, "boards": boards, "images": images, "concepts": concepts]
	}

	static func concept(_ store: Store, _ name: String, _ named: [String: String]) -> Int32 {
		guard !name.isEmpty else { return Base.fail(usage, 2) }
		if named["drop"] != nil {
			store.transaction {
				store.exec("DELETE FROM links WHERE project_id = ? AND source_kind = 'concept' AND source_id IN (SELECT id FROM design_concepts WHERE project_id = ? AND name = ?)", [Tasks.project, Tasks.project, name])
				store.exec("DELETE FROM design_concepts WHERE project_id = ? AND name = ?", [Tasks.project, name])
			}
			Base.say("design: concept \(name) dropped")
			return 0
		}
		store.exec("INSERT OR IGNORE INTO design_concepts (project_id, name, chosen, palette, spec, at) VALUES (?, ?, 0, '', '', ?)", [Tasks.project, name, Tasks.stamp()])
		guard let id = store.rows("SELECT id FROM design_concepts WHERE project_id = ? AND name = ?", [Tasks.project, name]).first?.int(0) else { return Base.fail("design: concept \(name) could not be written") }
		let ids = { (key: String) in (named[key] ?? "").split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) } }
		ids("add").forEach { store.exec("INSERT OR IGNORE INTO links (project_id, source_kind, source_id, rel, target_kind, target, at) SELECT ?1, 'concept', ?2, 'takes', 'image', CAST(id AS TEXT), ?4 FROM design_images WHERE id = ?3", [Tasks.project, id, $0, Tasks.stamp()]) }
		ids("remove").forEach { store.exec("DELETE FROM links WHERE project_id = ? AND source_kind = 'concept' AND source_id = ? AND rel = 'takes' AND target_kind = 'image' AND target = ?", [Tasks.project, id, String($0)]) }
		if let take = named["take"], let eq = take.firstIndex(of: "="), let image = Int(take[..<eq]) {
			let picked = take[take.index(after: eq)...].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { takes.contains($0) }
			store.transaction {
				store.exec("DELETE FROM links WHERE project_id = ? AND source_kind = 'concept' AND source_id = ? AND rel = 'takes' AND target_kind = 'image' AND target = ?", [Tasks.project, id, String(image)])
				store.exec("INSERT INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, at) SELECT ?1, 'concept', ?2, 'takes', 'image', CAST(id AS TEXT), ?4, ?5 FROM design_images WHERE id = ?3", [Tasks.project, id, image, picked.joined(separator: ","), Tasks.stamp()])
			}
		}
		if named["choose"] != nil {
			store.exec("UPDATE design_concepts SET chosen = (id = ?) WHERE project_id = ?", [id, Tasks.project])
		}
		palette(store, id)
		Base.say("design: concept \(name)" + (named["choose"] != nil ? " chosen" : ""))
		return 0
	}

	static func run(_ args: [String]) -> Int32 {
		guard !Tasks.main.isEmpty else { return Base.fail("design: not inside a git repository", 2) }
		guard Consent.allows(Tasks.main, "design") else { return Base.fail("design: the designer is off for \(Tasks.main); slybar project on design turns it on", 3) }
		guard let store = Tasks.store(true) else { return Base.fail("design: no store at \(Index.database)") }
		let rest = Array(args.dropFirst())
		let (named, words) = Memory.options(rest)
		let changing = ["add", "note", "drop", "pin", "finding", "round", "concept", "spec"].contains(args.first ?? "")
		defer { if changing { Base.notify("design", Tasks.main) } }
		let piped = named["json"] != nil || isatty(1) == 0
		switch args.first ?? "" {
		case "add":
			guard !words.isEmpty else { return Base.fail(usage, 2) }
			let said = add(store, words, named["board"].flatMap { $0.isEmpty ? nil : $0 } ?? "inspiration", named["note"] ?? "")
			said.forEach(Base.say)
			return said.contains { $0.hasPrefix("design: image ") } ? 0 : 1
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
			}
			Base.say("design: \(ids.count) images dropped")
			return 0
		case "pin":
			guard let id = words.first.flatMap({ Int($0) }), let image = store.rows("SELECT board_id FROM design_images WHERE id = ? AND board_id IN (SELECT id FROM design_boards WHERE project_id = ?)", [id, Tasks.project]).first, let text = named["text"], !text.isEmpty else { return Base.fail(usage, 2) }
			let round = store.rows("SELECT round FROM design_boards WHERE project_id = ? AND id = ?", [Tasks.project, image.int(0)]).first?.int(0) ?? 1
			let n = (store.rows("SELECT coalesce(max(p.n), 0) FROM design_pins p JOIN design_images i ON i.id = p.image_id WHERE i.board_id = ?", [image.int(0)]).first?.int(0) ?? 0) + 1
			let at = { (key: String) in min(1, max(0, Double(named[key] ?? "") ?? 0)) }
			store.exec("INSERT INTO design_pins (image_id, n, x, y, w, h, text, status, round, at) VALUES (?, ?, ?, ?, ?, ?, ?, 'present', ?, ?)", [id, n, at("x"), at("y"), at("w"), at("h"), text, round, Tasks.stamp()])
			Base.say("design: finding \(n) on image \(id)")
			return 0
		case "finding":
			guard let id = words.first.flatMap({ Int($0) }) else { return Base.fail(usage, 2) }
			if let status = named["status"] {
				guard statuses.contains(status) else { return Base.fail("design: the status is one of " + statuses.joined(separator: ", "), 2) }
				store.exec("UPDATE design_pins SET status = ?, at = ? WHERE id = ? AND image_id IN (SELECT i.id FROM design_images i JOIN design_boards b ON b.id = i.board_id WHERE b.project_id = ?)", [status, Tasks.stamp(), id, Tasks.project])
			}
			if let text = named["text"], !text.isEmpty { store.exec("UPDATE design_pins SET text = ?, at = ? WHERE id = ? AND image_id IN (SELECT i.id FROM design_images i JOIN design_boards b ON b.id = i.board_id WHERE b.project_id = ?)", [text, Tasks.stamp(), id, Tasks.project]) }
			Base.say("design: finding \(id) " + (named["status"] ?? "changed"))
			return 0
		case "round":
			let held = board(store, named["board"] ?? screens)
			store.transaction {
				store.exec("UPDATE design_boards SET round = round + 1 WHERE project_id = ? AND id = ?", [Tasks.project, held.id])
				store.exec("UPDATE design_pins SET status = 'unverified', round = ? WHERE status != 'resolved' AND image_id IN (SELECT id FROM design_images WHERE board_id = ?)", [held.round + 1, held.id])
			}
			Base.say("design: \(named["board"] ?? screens) round \(held.round + 1), every finding not resolved is unverified")
			return 0
		case "concept": return concept(store, words.first ?? "", named)
		case "spec":
			guard let name = words.first, let id = store.rows("SELECT id, palette FROM design_concepts WHERE project_id = ? AND name = ?", [Tasks.project, name]).first else { return Base.fail(usage, 2) }
			var made: Json?
			if let given = named["set"] {
				guard let parsed = Base.parse(given) else { return Base.fail("design: --set takes the spec as one JSON object", 2) }
				made = scale(parsed)
			} else if named["build"] != nil {
				made = build(name, id.text(1).split(separator: ",").map(String.init), shown(store, id.int(0)))
			}
			guard let made else { return Base.fail(usage, 2) }
			store.exec("UPDATE design_concepts SET spec = ?, at = ? WHERE project_id = ? AND id = ?", [Base.text(made), Tasks.stamp(), Tasks.project, id.int(0)])
			Base.say("design: spec of \(name) kept")
			return 0
		case "get":
			guard let found = spec(store, named["concept"]) else { return Base.fail("design: no concept is chosen yet, choose one in the Slyed designer or slybar design concept <name> --choose") }
			Base.say(piped ? Base.text(found) : lines(found).joined(separator: "\n"))
			return 0
		case "", "--json", "show":
			sync(store)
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

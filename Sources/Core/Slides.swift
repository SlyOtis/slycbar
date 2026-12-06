import Foundation

enum Slides {
	static let usage = "usage: slybar slides [--json]|show <deck.md>|list <deck.md>|get <deck.md> [<id>]|search <terms> [--top 8]; json in a pipe; a deck is a markdown file whose slides are split by --- lines, each slide with its own frontmatter"
	static let layouts = ["default", "cover", "center", "section", "statement", "two-cols", "image-right", "image-left"]
	static let kinds = ["heading", "text", "list", "image", "code", "quote", "table", "shape", "scene"]
	static let shapes = ["rect", "ellipse", "line", "arrow"]
	static let steps = ["small", "body", "lead", "h3", "h2", "h1"]
	static let aligns = ["left", "center", "right"]
	static let weights = ["regular", "bold"]

	struct Entry {
		var key: String
		var value: String
		var items: [(key: String, value: String)]
	}

	struct Block {
		var kind: String
		var lines: [String]
		var name = ""
		var named = false
	}

	struct Slide {
		var front: [Entry]
		var frontRaw: [String]
		var body: [Block]
		var bodyRaw: [String]
		var id = ""
		var frontTouched = false
		var bodyTouched = false

		var elements: [Block] {
			body.filter { !["comment", "slot"].contains($0.kind) }
		}

		func value(_ key: String) -> String {
			front.first { $0.key == key }?.value ?? ""
		}

		func items(_ key: String) -> [(key: String, value: String)] {
			front.first { $0.key == key }?.items ?? []
		}
	}

	struct Deck {
		var path: String
		var root: String
		var rel: String
		var slides: [Slide]
	}

	static func unquote(_ text: String) -> String {
		let bare = text.trimmingCharacters(in: .whitespaces)
		guard bare.count >= 2, let first = bare.first, first == "\"" || first == "'", bare.last == first else { return bare }
		let inner = String(bare.dropFirst().dropLast())
		return first == "\"" ? inner.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\") : inner.replacingOccurrences(of: "''", with: "'")
	}

	static func quote(_ text: String) -> String {
		guard text.contains(": ") || text.contains(" #") || text.hasSuffix(":") || text.first.map({ "#&*!|>'\"%@`-{[?,".contains($0) }) == true else { return text }
		return "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
	}

	static func yamlish(_ line: String) -> Bool {
		line.trimmingCharacters(in: .whitespaces).isEmpty || line.range(of: "^([A-Za-z_][A-Za-z0-9_-]*:( .*)?|[ \t]+\\S.*)$", options: .regularExpression) != nil
	}

	static func entries(_ lines: [String]) -> [Entry] {
		var out: [Entry] = []
		for line in lines where !line.trimmingCharacters(in: .whitespaces).isEmpty {
			let pair = line.trimmingCharacters(in: .whitespaces)
			guard let colon = pair.firstIndex(of: ":") else { continue }
			let key = String(pair[..<colon]).trimmingCharacters(in: .whitespaces)
			let value = unquote(String(pair[pair.index(after: colon)...]))
			if line.first == " " || line.first == "\t", !out.isEmpty {
				out[out.count - 1].items.append((key, value))
			} else {
				out.append(Entry(key: key, value: value, items: []))
			}
		}
		return out
	}

	static func yaml(_ entries: [Entry]) -> [String] {
		var out: [String] = []
		for entry in entries {
			out.append(entry.value.isEmpty ? entry.key + ":" : entry.key + ": " + quote(entry.value))
			out += entry.items.map { "  " + $0.key + ": " + quote($0.value) }
		}
		return out
	}

	static func item(_ line: String) -> Bool {
		line.range(of: "^\\s*([-*+]|[0-9]+[.)])\\s", options: .regularExpression) != nil
	}

	static func starts(_ line: String) -> Bool {
		let bare = line.trimmingCharacters(in: .whitespaces)
		return bare.hasPrefix("```") || bare.hasPrefix("~~~") || bare.hasPrefix("<!--") || bare.range(of: "^#{1,6} ", options: .regularExpression) != nil
	}

	static let tag = "\\s*\\{#([A-Za-z][A-Za-z0-9_-]*)\\}\\s*$"

	static func blocks(_ lines: [String]) -> [Block] {
		var out: [Block] = []
		var at = 0
		while at < lines.count {
			let bare = lines[at].trimmingCharacters(in: .whitespaces)
			if bare.isEmpty {
				at += 1
				continue
			}
			var kind = "text"
			var end = at + 1
			if bare.hasPrefix("```") || bare.hasPrefix("~~~") {
				let fence = String(bare.prefix(3))
				while end < lines.count, !lines[end].trimmingCharacters(in: .whitespaces).hasPrefix(fence) { end += 1 }
				end = min(lines.count, end + 1)
				kind = bare.dropFirst(3).trimmingCharacters(in: .whitespaces).hasPrefix("three") ? "scene" : "code"
			} else if bare.hasPrefix("<!--") {
				end = at
				while end < lines.count, !lines[end].contains("-->") { end += 1 }
				end = min(lines.count, end + 1)
				kind = "comment"
			} else if bare.range(of: "^::[a-z]+::$", options: .regularExpression) != nil {
				kind = "slot"
			} else if bare.range(of: "^#{1,6} ", options: .regularExpression) != nil {
				kind = "heading"
			} else if bare.range(of: "^!\\[[^\\]]*\\]\\([^)]*\\)(" + tag + ")?$", options: .regularExpression) != nil {
				kind = "image"
			} else if bare.hasPrefix("<div class=\"shape") {
				kind = "shape"
			} else if item(lines[at]) {
				kind = "list"
				while end < lines.count {
					let next = lines[end]
					if next.trimmingCharacters(in: .whitespaces).isEmpty {
						guard end + 1 < lines.count, item(lines[end + 1]) else { break }
					} else if !item(next), !next.hasPrefix(" "), !next.hasPrefix("\t") {
						break
					}
					end += 1
				}
			} else if bare.hasPrefix(">") || bare.hasPrefix("|") {
				kind = bare.hasPrefix(">") ? "quote" : "table"
				while end < lines.count, lines[end].trimmingCharacters(in: .whitespaces).hasPrefix(String(bare.prefix(1))) { end += 1 }
			} else {
				while end < lines.count, !lines[end].trimmingCharacters(in: .whitespaces).isEmpty, !starts(lines[end]) { end += 1 }
			}
			var block = Block(kind: kind, lines: Array(lines[at..<end]))
			if kind == "shape", let found = block.lines[0].range(of: "id=\"[A-Za-z][A-Za-z0-9_-]*\"", options: .regularExpression) {
				block.name = String(block.lines[0][found].dropFirst(4).dropLast())
				block.named = true
			} else if !["comment", "slot"].contains(kind), let found = block.lines[0].range(of: tag, options: .regularExpression) {
				block.name = String(block.lines[0][found]).trimmingCharacters(in: .whitespaces).dropFirst(2).dropLast().description
				block.named = true
			}
			out.append(block)
			at = end
		}
		var taken = Set(out.filter(\.named).map(\.name))
		var n = 0
		for at in out.indices where !["comment", "slot"].contains(out[at].kind) {
			n += 1
			guard !out[at].named else { continue }
			var name = "e\(n)"
			while taken.contains(name) { name += "x" }
			taken.insert(name)
			out[at].name = name
		}
		return out
	}

	static func parse(_ path: String, _ root: String, _ text: String) -> Deck {
		var lines = text.components(separatedBy: "\n")
		if lines.last == "" { lines.removeLast() }
		func closing(_ from: Int) -> Int? {
			var end = from
			while end < lines.count, lines[end] != "---" {
				guard yamlish(lines[end]) else { return nil }
				end += 1
			}
			guard end < lines.count, lines[from..<end].contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
			return end
		}
		var made: [(front: [String], body: [String])] = []
		var front: [String] = []
		var body: [String] = []
		var at = 0
		var fence = ""
		if lines.first == "---", let end = closing(1) {
			front = Array(lines[1..<end])
			at = end + 1
		}
		while at < lines.count {
			let line = lines[at]
			let bare = line.trimmingCharacters(in: .whitespaces)
			if fence.isEmpty, line == "---" {
				made.append((front, body))
				front = []
				body = []
				if let end = closing(at + 1) {
					front = Array(lines[(at + 1)..<end])
					at = end + 1
				} else {
					at += 1
				}
				continue
			}
			if bare.hasPrefix("```") || bare.hasPrefix("~~~") {
				fence = fence.isEmpty ? String(bare.prefix(3)) : bare.hasPrefix(fence) ? "" : fence
			}
			body.append(line)
			at += 1
		}
		made.append((front, body))
		var slides: [Slide] = []
		for (n, part) in made.enumerated() {
			var slide = Slide(front: entries(part.front), frontRaw: part.front, body: blocks(part.body), bodyRaw: part.body)
			slide.id = slide.value("id").isEmpty ? "s\(n + 1)" : slide.value("id")
			slides.append(slide)
		}
		let rel = path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : path
		return Deck(path: path, root: root, rel: rel, slides: slides)
	}

	static func render(_ deck: Deck) -> String {
		var out: [String] = []
		for (n, slide) in deck.slides.enumerated() {
			let front = slide.frontTouched ? yaml(slide.front) : slide.frontRaw
			if n > 0 || !front.isEmpty { out.append("---") }
			if !front.isEmpty { out += front + ["---"] }
			if slide.bodyTouched {
				let parts = slide.body.map { $0.lines.joined(separator: "\n") }
				if n > 0 || !front.isEmpty { out.append("") }
				if !parts.isEmpty { out.append(parts.joined(separator: "\n\n")) }
				out.append("")
			} else {
				out += slide.bodyRaw
			}
		}
		var text = out.joined(separator: "\n")
		while text.hasSuffix("\n\n") { text.removeLast() }
		return text.hasSuffix("\n") ? text : text + "\n"
	}

	static func content(_ block: Block) -> String {
		var lines = block.lines
		if block.named, block.kind != "shape", let found = lines[0].range(of: tag, options: .regularExpression) {
			lines[0].removeSubrange(found)
		}
		return lines.joined(separator: "\n")
	}

	static func level(_ block: Block) -> Int {
		block.kind == "heading" ? block.lines[0].trimmingCharacters(in: .whitespaces).prefix { $0 == "#" }.count : 0
	}

	static func title(_ slide: Slide) -> String {
		guard let first = slide.body.first(where: { $0.kind == "heading" }) else { return slide.elements.first.map { String(content($0).prefix(60)) } ?? "" }
		return String(content(first).drop { $0 == "#" }).trimmingCharacters(in: .whitespaces)
	}

	static func notes(_ slide: Slide) -> String {
		guard let last = slide.body.last, last.kind == "comment" else { return "" }
		return last.lines.joined(separator: "\n").replacingOccurrences(of: "<!--", with: "").replacingOccurrences(of: "-->", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
	}

	static func numbers(_ text: String) -> [Double] {
		text.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }
	}

	static func number(_ value: Double) -> String {
		Design.number((value * 1000).rounded() / 1000)
	}

	static func tall(_ block: Block, _ width: Double) -> Double {
		let text = content(block)
		switch block.kind {
		case "heading": return [0.17, 0.14, 0.11][min(2, max(0, level(block) - 1))]
		case "image", "scene": return 0.5
		case "shape": return 0.3
		case "code": return 0.045 * Double(block.lines.count) + 0.03
		case "list", "quote", "table": return 0.068 * block.lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.reduce(0.0) { $0 + max(1, (Double($1.count) / (95 * width)).rounded(.up)) }
		default: return 0.068 * max(1, (Double(text.count) / (95 * width)).rounded(.up))
		}
	}

	static func frames(_ slide: Slide) -> [String: [Double]] {
		let layout = slide.value("layout").isEmpty ? "default" : slide.value("layout")
		var out: [String: [Double]] = [:]
		func stack(_ list: [Block], _ x: Double, _ top: Double, _ width: Double, _ bottom: Double, centered: Bool) {
			guard !list.isEmpty else { return }
			let gap = 0.03
			let heights = list.map { tall($0, width) }
			let total = heights.reduce(0, +) + gap * Double(list.count - 1)
			let room = bottom - top
			let shrink = total > room ? room / total : 1
			var y = centered && total < room ? top + (room - total) / 2 : top
			for (at, block) in list.enumerated() {
				let h = heights[at] * shrink
				out[block.name] = [x, y, width, h]
				y += h + gap * shrink
			}
		}
		var body = slide.body.filter { $0.kind != "comment" }
		switch layout {
		case "cover", "center", "section", "statement":
			stack(body.filter { $0.kind != "slot" }, 0.12, 0.08, 0.76, 0.92, centered: true)
		case "two-cols", "image-right", "image-left":
			var top = 0.08
			if let first = body.first, first.kind == "heading" {
				out[first.name] = [0.07, top, 0.86, tall(first, 0.86)]
				top += tall(first, 0.86) + 0.04
				body.removeFirst()
			}
			var left: [Block] = []
			var right: [Block] = []
			if layout == "two-cols" {
				let split = body.firstIndex { $0.kind == "slot" } ?? body.count
				left = Array(body[..<split])
				right = Array(body[min(body.count, split + 1)...])
			} else {
				let pictures = body.filter { ["image", "scene"].contains($0.kind) }
				let words = body.filter { !["image", "scene", "slot"].contains($0.kind) }
				left = layout == "image-right" ? words : pictures
				right = layout == "image-right" ? pictures : words
			}
			stack(left.filter { $0.kind != "slot" }, 0.07, top, 0.41, 0.92, centered: false)
			stack(right.filter { $0.kind != "slot" }, 0.52, top, 0.41, 0.92, centered: false)
		default:
			stack(body.filter { $0.kind != "slot" }, 0.07, 0.08, 0.86, 0.92, centered: false)
		}
		for (name, value) in slide.items("place") {
			let parts = numbers(value)
			if parts.count >= 4 { out[name] = Array(parts.prefix(5)) }
		}
		return out
	}

	static func style(_ slide: Slide, _ block: Block) -> Json {
		let layout = slide.value("layout")
		var out: Json = ["color": block.kind == "quote" ? "muted" : "text", "type": block.kind == "heading" ? ["h1", "h2", "h3"][min(2, max(0, level(block) - 1))] : block.kind == "code" ? "small" : "body",
			"align": ["cover", "center", "section", "statement"].contains(layout) ? "center" : "left", "weight": block.kind == "heading" ? "bold" : "regular"]
		if block.kind == "shape" { out["fill"] = "accent" }
		if layout == "statement", block.kind != "heading" { out["type"] = "lead" }
		for pair in (slide.items("style").first { $0.key == block.name }?.value ?? "").split(separator: " ") {
			let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
			if parts.count == 2 { out[parts[0]] = parts[1] }
		}
		return out
	}

	static func source(_ block: Block) -> String {
		let text = content(block)
		if block.kind == "image", let open = text.range(of: "]("), let close = text[open.upperBound...].firstIndex(of: ")") {
			return String(text[open.upperBound..<close])
		}
		return ""
	}

	static func order(_ slide: Slide) -> [String] {
		let names = slide.elements.map(\.name)
		let layered = slide.value("layers").split(separator: " ").map(String.init).filter(names.contains)
		return names.filter { !layered.contains($0) } + layered
	}

	static func json(_ deck: Deck, _ slide: Slide, _ n: Int) -> Json {
		let frames = frames(slide)
		let z = order(slide)
		let groups = slide.items("group").map { ["name": $0.key, "elements": $0.value.split(separator: " ").map { slide.id + "." + $0 }] as Json }
		let elements = slide.elements.map { block -> Json in
			var one: Json = ["id": slide.id + "." + block.name, "name": block.name, "kind": block.kind, "text": content(block), "frame": Array((frames[block.name] ?? [0, 0, 0.2, 0.1]).prefix(4)),
				"rotation": (frames[block.name] ?? []).count > 4 ? frames[block.name]![4] : 0, "placed": slide.items("place").contains { $0.key == block.name }, "style": style(slide, block), "z": z.firstIndex(of: block.name) ?? 0, "named": block.named]
			if block.kind == "heading" { one["level"] = level(block) }
			if block.kind == "image" { one["src"] = source(block) }
			if block.kind == "shape" { one["shape"] = shapes.first { block.lines[0].contains("shape " + $0) } ?? "rect" }
			if let group = slide.items("group").first(where: { $0.value.split(separator: " ").map(String.init).contains(block.name) }) { one["group"] = group.key }
			return one
		}
		return ["id": slide.id, "n": n + 1, "title": title(slide), "layout": slide.value("layout").isEmpty ? "default" : slide.value("layout"), "transition": slide.value("transition"), "notes": notes(slide),
			"plan": slide.value("plan").split(separator: " ").map(String.init), "groups": groups, "elements": elements]
	}

	static func json(_ deck: Deck, _ store: Store?) -> Json {
		let head = deck.slides.first
		let theme = head?.value("theme") ?? ""
		var out: Json = ["id": deck.rel, "path": deck.path, "root": deck.root, "title": head?.value("title").isEmpty == false ? head!.value("title") : deck.slides.first.map(title) ?? "",
			"theme": theme, "aspect": head?.value("aspect").isEmpty == false ? head!.value("aspect") : "16/9", "slides": deck.slides.enumerated().map { json(deck, $1, $0) }]
		if let store, let spec = Design.spec(store, theme.isEmpty ? nil : theme) { out["spec"] = spec }
		return out
	}

	static func located(_ given: String) -> (path: String, root: String, store: Store)? {
		let path = Memory.absolute(given)
		guard let root = Consent.root((path as NSString).deletingLastPathComponent) else { return nil }
		let existed = FileManager.default.fileExists(atPath: Index.database(root))
		guard let store = Index.open(root) else { return nil }
		if !existed, Base.env["SLYCBAR_INDEX"] == nil { Index.exclude(root) }
		return (path, root, store)
	}

	static func read(_ given: String) -> (deck: Deck, store: Store)? {
		guard let found = located(given), FileManager.default.fileExists(atPath: found.path) else { return nil }
		return (parse(found.path, found.root, Base.read(found.path)), found.store)
	}

	static func refuse(_ deck: Deck) -> String? {
		guard Consent.allows(deck.root, "slides") else { return "slides: slides is off for \(deck.root); slybar project on slides turns it on" }
		guard !Consent.ruled(deck.root, "path", deck.rel, "slides") else { return "slides: \(deck.rel) is left out of slides by a project rule" }
		return nil
	}

	static func sync(_ store: Store, _ deck: Deck) {
		let stamp = Tasks.stamp()
		let spec = Design.spec(store, deck.slides.first.map { $0.value("theme") }.flatMap { $0.isEmpty ? nil : $0 })?["concept"] as? String ?? ""
		store.transaction {
			store.exec("DELETE FROM slide_links WHERE deck = ? AND kind != 'plan'", [deck.rel])
			var keep = [deck.rel]
			let upsert = "INSERT INTO slide_nodes (id, deck, kind, parent, name, text, reason, uses, at) VALUES (?, ?, ?, ?, ?, ?, '', 0, ?) ON CONFLICT (id) DO UPDATE SET deck = excluded.deck, kind = excluded.kind, parent = excluded.parent, name = excluded.name, text = excluded.text, at = excluded.at"
			store.exec(upsert, [deck.rel, deck.rel, "deck", "", (deck.rel as NSString).lastPathComponent, deck.slides.map(title).joined(separator: "\n"), stamp])
			var before = ""
			for slide in deck.slides {
				let id = deck.rel + "#" + slide.id
				keep.append(id)
				store.exec(upsert, [id, deck.rel, "slide", deck.rel, title(slide), slide.elements.map(content).joined(separator: "\n") + "\n" + notes(slide), stamp])
				if !before.isEmpty { store.exec("INSERT OR IGNORE INTO slide_links (from_id, kind, to_id, deck, reason) VALUES (?, 'follows', ?, ?, '')", [id, before, deck.rel]) }
				before = id
				for plan in slide.value("plan").split(separator: " ") {
					store.exec("INSERT OR IGNORE INTO slide_links (from_id, kind, to_id, deck, reason) VALUES (?, 'covers', ?, ?, '')", [id, deck.rel + "#plan." + plan, deck.rel])
				}
				for block in slide.elements {
					let element = id + "." + block.name
					keep.append(element)
					store.exec(upsert, [element, deck.rel, "element", id, block.name, content(block), stamp])
					if !spec.isEmpty {
						store.exec("INSERT OR IGNORE INTO slide_links (from_id, kind, to_id, deck, reason) VALUES (?, 'styled', ?, ?, '')", [element, "spec:" + spec, deck.rel])
					}
					let src = source(block)
					guard !src.isEmpty else { continue }
					let asset = "asset:" + (src.contains("://") ? src : Memory.absolute((deck.path as NSString).deletingLastPathComponent + "/" + src).replacingOccurrences(of: deck.root + "/", with: ""))
					store.exec("INSERT INTO slide_nodes (id, deck, kind, parent, name, text, reason, uses, at) VALUES (?, '', 'asset', '', ?, '', '', 0, ?) ON CONFLICT (id) DO UPDATE SET at = excluded.at", [asset, String(asset.dropFirst(6)), stamp])
					store.exec("INSERT OR IGNORE INTO slide_links (from_id, kind, to_id, deck, reason) VALUES (?, 'uses', ?, ?, '')", [id, asset, deck.rel])
				}
			}
			if !spec.isEmpty {
				store.exec("INSERT INTO slide_nodes (id, deck, kind, parent, name, text, reason, uses, at) VALUES (?, '', 'spec', '', ?, '', '', 0, ?) ON CONFLICT (id) DO UPDATE SET at = excluded.at", ["spec:" + spec, spec, stamp])
			}
			let marks = keep.map { _ in "?" }.joined(separator: ",")
			store.exec("DELETE FROM slide_nodes WHERE deck = ? AND kind IN ('deck', 'slide', 'element') AND id NOT IN (\(marks))", [deck.rel] + keep)
			store.exec("UPDATE slide_nodes SET uses = (SELECT count(DISTINCT from_id) FROM slide_links WHERE to_id = slide_nodes.id) WHERE kind IN ('asset', 'spec')")
			store.exec("DELETE FROM slide_nodes WHERE kind IN ('asset', 'spec') AND uses = 0")
		}
	}

	static func decks(_ root: String, _ store: Store) -> [String] {
		var found = Set(store.rows("SELECT id FROM slide_nodes WHERE kind = 'deck'").map { $0.text(0) })
		let listed = Base.run("/usr/bin/git", ["-C", root, "ls-files", "-co", "--exclude-standard", "*.md"]).out.split(separator: "\n").map(String.init)
		for rel in listed where !rel.hasPrefix(".claude/") && !found.contains(rel) {
			let lines = Base.read(root + "/" + rel).components(separatedBy: "\n")
			let skip = lines.first == "---" ? (lines.dropFirst().firstIndex(of: "---") ?? 0) + 1 : 0
			if lines.dropFirst(skip).contains("---") { found.insert(rel) }
		}
		return found.filter { FileManager.default.fileExists(atPath: root + "/" + $0) && !Consent.ruled(root, "path", $0, "slides") }.sorted()
	}

	static func search(_ store: Store, _ words: String, _ top: Int) -> [Json] {
		let terms = Memory.terms(words, 12)
		guard !terms.isEmpty else { return [] }
		var hits: [Json] = []
		for row in store.rows("SELECT id, deck, kind, name, text, uses FROM slide_nodes") {
			let name = row.text(3).lowercased(), text = row.text(4).lowercased()
			let score = terms.reduce(0.0) { sum, term in sum + 2 * Double(name.components(separatedBy: term).count - 1) + Double(text.components(separatedBy: term).count - 1) }
			guard score > 0 else { continue }
			hits.append(["id": row.text(0), "deck": row.text(1), "kind": row.text(2), "name": row.text(3), "text": String(row.text(4).prefix(160)), "uses": row.int(5), "score": score * (1 + log(1 + Double(row.int(5))))])
		}
		return Array(hits.sorted { ($0["score"] as? Double ?? 0) > ($1["score"] as? Double ?? 0) }.prefix(top))
	}

	static func find(_ deck: Deck, _ id: String) -> Json? {
		let all = deck.slides.enumerated().map { json(deck, $1, $0) }
		if let slide = all.first(where: { $0["id"] as? String == id }) { return slide }
		return all.flatMap { $0["elements"] as? [Json] ?? [] }.first { $0["id"] as? String == id }
	}

	static func run(_ args: [String]) -> Int32 {
		let (named, words) = Memory.options(Array(args.dropFirst()))
		let piped = named["json"] != nil || isatty(1) == 0
		switch args.first ?? "" {
		case "", "--json":
			let here = FileManager.default.currentDirectoryPath
			guard let root = Consent.root(here), let store = Index.open(root) else { return Base.fail("slides: not inside a git repository", 2) }
			guard Consent.allows(root, "slides") else { return Base.fail("slides: slides is off for \(root); slybar project on slides turns it on", 3) }
			for rel in decks(root, store) {
				let deck = parse(root + "/" + rel, root, Base.read(root + "/" + rel))
				Base.say(piped ? Base.text(["deck": rel, "title": deck.slides.first.map(title) ?? "", "slides": deck.slides.count] as Json) : "\(rel)  \(deck.slides.count) slides  " + (deck.slides.first.map(title) ?? ""))
			}
			return 0
		case "search":
			guard let root = Consent.root(FileManager.default.currentDirectoryPath), let store = Index.open(root) else { return Base.fail("slides: not inside a git repository", 2) }
			let hits = search(store, words.joined(separator: " "), Int(named["top"] ?? "") ?? 8)
			for hit in hits {
				Base.say(piped ? Base.text(hit) : "[\(Design.number(hit["score"] as? Double ?? 0))] \(hit["kind"] as? String ?? "")  \(hit["id"] as? String ?? "")  \(hit["name"] as? String ?? "")")
			}
			return 0
		case "show":
			guard let given = words.first, let found = located(given) else { return Base.fail(usage, 2) }
			var allowed = CharacterSet.alphanumerics
			allowed.insert(charactersIn: "-_.~")
			return Base.run("/usr/bin/open", ["slyed://slides?deck=" + (found.path.addingPercentEncoding(withAllowedCharacters: allowed) ?? found.path)]).code
		case "list", "get":
			guard let given = words.first else { return Base.fail(usage, 2) }
			guard let (deck, store) = read(given) else { return Base.fail("slides: no deck at \(given) inside a git repository", 2) }
			if let refused = refuse(deck) { return Base.fail(refused, 3) }
			sync(store, deck)
			if args[0] == "list" {
				for (n, slide) in deck.slides.enumerated() {
					Base.say(piped ? Base.text(["id": slide.id, "n": n + 1, "title": title(slide), "layout": slide.value("layout").isEmpty ? "default" : slide.value("layout"), "elements": slide.elements.map { slide.id + "." + $0.name }] as Json)
						: "\(n + 1)  \(slide.id)  \(title(slide))  " + slide.elements.map(\.name).joined(separator: " "))
				}
				return 0
			}
			if words.count > 1 {
				guard let found = find(deck, words[1]) else {
					return Base.fail("slides: no slide or element \(words[1]) in \(deck.rel); the slides are " + deck.slides.map { $0.id + " (" + title($0) + ")" }.joined(separator: ", "), 2)
				}
				Base.say(Base.text(found, pretty: !piped))
				return 0
			}
			Base.say(Base.text(json(deck, store), pretty: !piped))
			return 0
		default: return Base.fail(usage, 2)
		}
	}
}

import Foundation

enum Slides {
	static let usage = "usage: slybar slides [--json]|show <deck.md> [--export pptx|pdf|png|svg|mp4]|list <deck.md>|get <deck.md> [<id>]|apply <deck.md> [--ops json] [--by name]|plan <deck.md> [--set json]|draw <art.svg> [--from file] [--by name]|undo <deck.md|art.svg>|redo <deck.md|art.svg>|history <deck.md|art.svg> [--limit 30]|search <terms> [--top 8]; ops and plans come as JSON in a pipe or by flag, json out in a pipe; ops: slide.create, slide.update, slide.move, slide.delete, element.create, element.update, element.move, element.delete, layout.set, style.set, group, ungroup, layer, align; a deck is a markdown file whose slides are split by --- lines, each slide with its own frontmatter"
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
			if let clip = slide.items("clip").first(where: { $0.key == block.name }), numbers(clip.value).count >= 2 { one["clip"] = Array(numbers(clip.value).prefix(2)) }
			if let keys = slide.items("keys").first(where: { $0.key == block.name }) {
				one["keys"] = keys.value.split(separator: ";").compactMap { part -> Json? in
					let n = numbers(String(part))
					guard n.count >= 7 else { return nil }
					return ["t": n[0], "frame": Array(n[1...4]), "opacity": n[5], "rotation": n[6]]
				}
			}
			if block.kind == "shape" { one["shape"] = shapes.first { block.lines[0].contains("shape " + $0) } ?? "rect" }
			if let group = slide.items("group").first(where: { $0.value.split(separator: " ").map(String.init).contains(block.name) }) { one["group"] = group.key }
			return one
		}
		return ["id": slide.id, "n": n + 1, "title": title(slide), "layout": slide.value("layout").isEmpty ? "default" : slide.value("layout"), "transition": slide.value("transition"), "notes": notes(slide),
			"duration": Double(slide.value("duration")) ?? 0, "plan": slide.value("plan").split(separator: " ").map(String.init), "groups": groups, "elements": elements]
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

	static func art(_ store: Store, _ deck: Deck) {
		let text = Base.read(deck.path)
		let stamp = Tasks.stamp()
		var keep = [deck.rel]
		let found = (try? NSRegularExpression(pattern: "<g id=\"([^\"]+)\"[^>]*data-artboard=\"([^\"]+)\""))?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
		let layers = (try? NSRegularExpression(pattern: " id=\"([^\"]+)\""))?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } } ?? []
		store.transaction {
			let upsert = "INSERT INTO slide_nodes (id, deck, kind, parent, name, text, reason, uses, at) VALUES (?, ?, ?, ?, ?, ?, '', 0, ?) ON CONFLICT (id) DO UPDATE SET kind = excluded.kind, parent = excluded.parent, name = excluded.name, text = excluded.text, at = excluded.at"
			store.exec(upsert, [deck.rel, deck.rel, "illustration", "", (deck.rel as NSString).lastPathComponent, layers.joined(separator: "\n"), stamp])
			for match in found {
				guard let name = Range(match.range(at: 1), in: text).map({ String(text[$0]) }) else { continue }
				let id = deck.rel + "#" + name
				keep.append(id)
				store.exec(upsert, [id, deck.rel, "artboard", deck.rel, name, Range(match.range(at: 2), in: text).map { String(text[$0]) } ?? "", stamp])
			}
			let marks = keep.map { _ in "?" }.joined(separator: ",")
			store.exec("DELETE FROM slide_nodes WHERE deck = ? AND kind IN ('illustration', 'artboard') AND id NOT IN (\(marks))", [deck.rel] + keep)
		}
	}

	static func sync(_ store: Store, _ deck: Deck) {
		guard !deck.path.hasSuffix(".svg") else { return art(store, deck) }
		let stamp = Tasks.stamp()
		let spec = Design.spec(store, deck.slides.first.map { $0.value("theme") }.flatMap { $0.isEmpty ? nil : $0 })?["concept"] as? String ?? ""
		store.transaction {
			store.exec("DELETE FROM slide_links WHERE deck = ? AND kind NOT LIKE 'plan.%'", [deck.rel])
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
		var found = Set(store.rows("SELECT id FROM slide_nodes WHERE kind IN ('deck', 'illustration')").map { $0.text(0) })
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

	struct Refusal: Error {
		let text: String
	}

	static let ops = ["slide.create", "slide.update", "slide.move", "slide.delete", "element.create", "element.update", "element.move", "element.delete", "layout.set", "style.set", "group", "ungroup", "layer", "align", "clip.set", "keys.set"]
	static let layers = ["front", "back", "forward", "backward"]
	static let alignments = ["left", "center", "right", "top", "middle", "bottom", "distribute-x", "distribute-y"]
	static let plans = ["entity", "data", "text"]
	static let edges = ["sequence", "contrast", "dependency"]
	static let pattern = "^[A-Za-z][A-Za-z0-9_-]*$"

	static func slideAt(_ deck: Deck, _ id: String) throws -> Int {
		guard let at = deck.slides.firstIndex(where: { $0.id == id }) else {
			throw Refusal(text: "no slide \(id.isEmpty ? "given" : id) in \(deck.rel); the slides are " + deck.slides.map { $0.id + " (" + title($0) + ")" }.joined(separator: ", "))
		}
		return at
	}

	static func elementAt(_ deck: Deck, _ id: String) throws -> (slide: Int, block: Int) {
		let parts = id.split(separator: ".", maxSplits: 1).map(String.init)
		let slide = try slideAt(deck, parts.first ?? "")
		let held = deck.slides[slide]
		guard parts.count == 2, let at = held.body.firstIndex(where: { !["comment", "slot"].contains($0.kind) && $0.name == parts[1] }) else {
			throw Refusal(text: "no element \(id) in \(deck.rel); the elements of \(held.id) are " + held.elements.map { held.id + "." + $0.name }.joined(separator: ", "))
		}
		return (slide, at)
	}

	static func set(_ slide: inout Slide, _ key: String, _ value: String) {
		if let at = slide.front.firstIndex(where: { $0.key == key }) {
			if value.isEmpty, slide.front[at].items.isEmpty { slide.front.remove(at: at) } else { slide.front[at].value = value }
		} else if !value.isEmpty {
			slide.front.append(Entry(key: key, value: value, items: []))
		}
		slide.frontTouched = true
	}

	static func put(_ slide: inout Slide, _ key: String, _ item: String, _ value: String?) {
		var at = slide.front.firstIndex { $0.key == key }
		if at == nil, value != nil {
			slide.front.append(Entry(key: key, value: "", items: []))
			at = slide.front.count - 1
		}
		guard let at else { return }
		if let value {
			if let found = slide.front[at].items.firstIndex(where: { $0.key == item }) { slide.front[at].items[found].value = value } else { slide.front[at].items.append((item, value)) }
		} else {
			slide.front[at].items.removeAll { $0.key == item }
		}
		if slide.front[at].items.isEmpty, slide.front[at].value.isEmpty { slide.front.remove(at: at) }
		slide.frontTouched = true
	}

	static func name(_ slide: inout Slide, _ at: Int) {
		guard !slide.body[at].named else { return }
		let given = slide.body[at].name
		if slide.body[at].kind == "shape" {
			slide.body[at].lines[0] = slide.body[at].lines[0].replacingOccurrences(of: "<div ", with: "<div id=\"" + given + "\" ")
		} else {
			slide.body[at].lines[0] += " {#" + given + "}"
		}
		slide.body[at].named = true
		slide.bodyTouched = true
	}

	static func fresh(_ taken: [String], _ seed: String, _ stem: String) -> String {
		var n = 0
		while true {
			let made = stem + Memory.sha(seed + "\(n)", 4)
			if !taken.contains(made) { return made }
			n += 1
		}
	}

	static func identify(_ deck: inout Deck) {
		let stamp = Tasks.stamp()
		for at in deck.slides.indices where deck.slides[at].value("id").isEmpty {
			let taken = deck.slides.enumerated().filter { $0.offset != at }.map(\.element.id)
			let made = taken.contains(deck.slides[at].id) ? fresh(taken, deck.rel + stamp + "\(at)", "s") : deck.slides[at].id
			deck.slides[at].id = made
			set(&deck.slides[at], "id", made)
		}
	}

	static func head(_ deck: inout Deck) {
		guard !deck.slides.isEmpty else { return }
		for key in ["title", "theme", "aspect"] {
			guard deck.slides[0].value(key).isEmpty, let from = deck.slides.indices.first(where: { $0 > 0 && !deck.slides[$0].value(key).isEmpty }) else { continue }
			let value = deck.slides[from].value(key)
			set(&deck.slides[from], key, "")
			set(&deck.slides[0], key, value)
		}
	}

	static func text(_ op: Json, _ key: String) -> String {
		(op[key] as? String) ?? (op[key] as? NSNumber)?.stringValue ?? ""
	}

	static func frame(_ op: Json) throws -> [Double]? {
		guard let given = op["frame"] else { return nil }
		let parts = (given as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
		guard parts.count == 4, parts[2] > 0, parts[3] > 0, parts.allSatisfy({ $0 > -1 && $0 < 2 }) else { throw Refusal(text: "frame is [x, y, w, h] as fractions of the slide, w and h above 0") }
		return parts
	}

	static func lines(_ kind: String, _ op: Json, _ name: String) throws -> [String] {
		let given = text(op, "text")
		let rows = given.isEmpty ? [] : given.components(separatedBy: "\n")
		let tagged = { (first: String) in first + " {#" + name + "}" }
		switch kind {
		case "heading":
			let first = rows.first ?? "Title"
			return [tagged(first.hasPrefix("#") ? first : "## " + first)]
		case "text":
			let all = rows.isEmpty ? ["Text"] : rows
			return [tagged(all[0])] + all.dropFirst()
		case "list":
			let items = (rows.isEmpty ? ["Item"] : rows).map { item($0) ? $0 : "- " + $0 }
			return [tagged(items[0])] + items.dropFirst()
		case "quote":
			let all = (rows.isEmpty ? ["Quote"] : rows).map { $0.hasPrefix(">") ? $0 : "> " + $0 }
			return [tagged(all[0])] + all.dropFirst()
		case "table":
			guard rows.first?.hasPrefix("|") == true else { throw Refusal(text: "a table is markdown rows starting with |") }
			return [tagged(rows[0])] + rows.dropFirst()
		case "image":
			let src = text(op, "src")
			guard !src.isEmpty else { throw Refusal(text: "an image needs src, a path relative to the deck or a url") }
			return [tagged("![" + given + "](" + src + ")")]
		case "code":
			return [tagged("```" + text(op, "lang"))] + rows + ["```"]
		case "scene":
			return [tagged("```three")] + (rows.isEmpty ? ["{\"objects\": [{\"kind\": \"box\", \"color\": \"accent\"}]}"] : rows) + ["```"]
		case "shape":
			let shape = text(op, "shape").isEmpty ? "rect" : text(op, "shape")
			guard shapes.contains(shape) else { throw Refusal(text: "shape is one of " + shapes.joined(separator: ", ")) }
			return ["<div class=\"shape " + shape + "\" id=\"" + name + "\"></div>"]
		default:
			throw Refusal(text: "kind is one of " + kinds.joined(separator: ", "))
		}
	}

	static func styled(_ slide: inout Slide, _ name: String, _ op: Json) throws {
		var held: [(String, String)] = (slide.items("style").first { $0.key == name }?.value ?? "").split(separator: " ").compactMap { pair in
			let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
			return parts.count == 2 ? (parts[0], parts[1]) : nil
		}
		let allowed: [String: [String]] = ["color": Design.roles, "fill": Design.roles, "type": steps, "align": aligns, "weight": weights]
		for key in ["color", "fill", "type", "align", "weight"] where op[key] != nil {
			let value = text(op, key)
			guard value.isEmpty || allowed[key]!.contains(value) else { throw Refusal(text: "\(key) is one of " + allowed[key]!.joined(separator: ", ") + ", from the design spec") }
			held.removeAll { $0.0 == key }
			if !value.isEmpty { held.append((key, value)) }
		}
		put(&slide, "style", name, held.isEmpty ? nil : held.map { $0.0 + "=" + $0.1 }.joined(separator: " "))
	}

	static func place(_ slide: inout Slide, _ name: String, _ frame: [Double], _ rotation: Double?) {
		var parts = frame.map(number)
		let turn = rotation ?? (numbers(slide.items("place").first { $0.key == name }?.value ?? "").dropFirst(4).first ?? 0)
		if turn != 0 { parts.append(number(turn)) }
		put(&slide, "place", name, parts.joined(separator: " "))
	}

	static func remove(_ slide: inout Slide, _ name: String) {
		put(&slide, "clip", name, nil)
		put(&slide, "keys", name, nil)
		put(&slide, "place", name, nil)
		put(&slide, "style", name, nil)
		for group in slide.items("group") {
			let left = group.value.split(separator: " ").map(String.init).filter { $0 != name }
			put(&slide, "group", group.key, left.count >= 2 ? left.joined(separator: " ") : nil)
		}
		let layered = slide.value("layers").split(separator: " ").map(String.init)
		if layered.contains(name) { set(&slide, "layers", layered.filter { $0 != name }.joined(separator: " ")) }
	}

	static func apply(_ deck: inout Deck, _ op: Json, _ plan: Set<String>) throws -> (created: [String], touched: [String]) {
		let kind = text(op, "op")
		switch kind {
		case "slide.create":
			let layout = text(op, "layout")
			guard layout.isEmpty || layouts.contains(layout) else { throw Refusal(text: "layout is one of " + layouts.joined(separator: ", ")) }
			let covers = (op["plan"] as? [String] ?? [])
			if let missing = covers.first(where: { !plan.contains($0) }) { throw Refusal(text: "no plan node \(missing); the plan holds " + (plan.isEmpty ? "nothing yet, write it with slides plan first" : plan.sorted().joined(separator: ", "))) }
			let body = text(op, "text").isEmpty ? [] : text(op, "text").components(separatedBy: "\n")
			var slide = Slide(front: [], frontRaw: [], body: blocks(body), bodyRaw: body)
			if !text(op, "notes").isEmpty { slide.body.append(Block(kind: "comment", lines: ["<!--", text(op, "notes"), "-->"])) }
			slide.id = fresh(deck.slides.map(\.id), deck.rel + Tasks.stamp() + "\(deck.slides.count)", "s")
			set(&slide, "id", slide.id)
			set(&slide, "layout", layout)
			set(&slide, "transition", text(op, "transition"))
			set(&slide, "plan", covers.joined(separator: " "))
			slide.bodyTouched = true
			var at = deck.slides.count
			if op["after"] != nil { at = text(op, "after").isEmpty ? 0 : try slideAt(deck, text(op, "after")) + 1 }
			deck.slides.insert(slide, at: at)
			head(&deck)
			return ([slide.id], [slide.id])
		case "slide.update":
			let at = try slideAt(deck, text(op, "slide"))
			if op["text"] != nil {
				let notes = deck.slides[at].body.last.flatMap { $0.kind == "comment" ? $0 : nil }
				deck.slides[at].body = blocks(text(op, "text").components(separatedBy: "\n")) + (notes.map { [$0] } ?? [])
			}
			if op["notes"] != nil {
				if deck.slides[at].body.last?.kind == "comment" { deck.slides[at].body.removeLast() }
				if !text(op, "notes").isEmpty { deck.slides[at].body.append(Block(kind: "comment", lines: ["<!--", text(op, "notes"), "-->"])) }
			}
			if op["text"] != nil || op["notes"] != nil { deck.slides[at].bodyTouched = true }
			if op["transition"] != nil { set(&deck.slides[at], "transition", text(op, "transition")) }
			if let seconds = (op["duration"] as? NSNumber)?.doubleValue { set(&deck.slides[at], "duration", seconds > 0 ? number(seconds) : "") }
			return ([], [deck.slides[at].id])
		case "slide.move":
			let at = try slideAt(deck, text(op, "slide"))
			let moved = deck.slides.remove(at: at)
			let to = text(op, "after").isEmpty ? 0 : try slideAt(deck, text(op, "after")) + 1
			deck.slides.insert(moved, at: to)
			head(&deck)
			return ([], [moved.id])
		case "slide.delete":
			let at = try slideAt(deck, text(op, "slide"))
			guard deck.slides.count > 1 else { throw Refusal(text: "a deck keeps at least one slide") }
			let gone = deck.slides.remove(at: at)
			if at == 0 {
				for key in ["title", "theme", "aspect"] where !gone.value(key).isEmpty && deck.slides[0].value(key).isEmpty { set(&deck.slides[0], key, gone.value(key)) }
			}
			return ([], [gone.id])
		case "element.create":
			let at = try slideAt(deck, text(op, "slide"))
			let what = text(op, "kind")
			guard kinds.contains(what) else { throw Refusal(text: "kind is one of " + kinds.joined(separator: ", ")) }
			let taken = deck.slides[at].elements.map(\.name)
			var given = text(op, "name")
			if given.isEmpty {
				var n = 1
				while taken.contains(what + "\(n)") { n += 1 }
				given = what + "\(n)"
			}
			guard given.range(of: pattern, options: .regularExpression) != nil, !taken.contains(given) else { throw Refusal(text: "name \(given) is taken or not a word; the names on \(deck.slides[at].id) are " + taken.joined(separator: ", ")) }
			var block = Block(kind: what, lines: try lines(what, op, given), name: given, named: true)
			block.kind = what
			let tail = deck.slides[at].body.last?.kind == "comment" ? deck.slides[at].body.count - 1 : deck.slides[at].body.count
			deck.slides[at].body.insert(block, at: tail)
			deck.slides[at].bodyTouched = true
			if let made = try frame(op) { place(&deck.slides[at], given, made, (op["rotation"] as? NSNumber)?.doubleValue) }
			if let style = op["style"] as? Json { try styled(&deck.slides[at], given, style) }
			return ([deck.slides[at].id + "." + given], [deck.slides[at].id + "." + given])
		case "element.update":
			let (at, block) = try elementAt(deck, text(op, "element"))
			let held = deck.slides[at].body[block]
			if op["text"] != nil || op["src"] != nil || op["shape"] != nil {
				var merged = op
				if merged["text"] == nil { merged["text"] = held.kind == "image" ? "" : content(held) }
				if merged["src"] == nil { merged["src"] = source(held) }
				if merged["shape"] == nil, held.kind == "shape" { merged["shape"] = shapes.first { held.lines[0].contains("shape " + $0) } ?? "rect" }
				if held.kind == "code" || held.kind == "scene", op["text"] != nil, let lang = held.lines.first?.trimmingCharacters(in: .whitespaces).dropFirst(3).split(separator: " ").first { merged["lang"] = String(lang) }
				deck.slides[at].body[block].lines = try lines(held.kind, merged, held.name)
				deck.slides[at].body[block].named = true
				deck.slides[at].bodyTouched = true
			}
			return ([], [text(op, "element")])
		case "element.move":
			let (at, block) = try elementAt(deck, text(op, "element"))
			guard let made = try frame(op) else { throw Refusal(text: "element.move needs frame [x, y, w, h]") }
			name(&deck.slides[at], block)
			place(&deck.slides[at], deck.slides[at].body[block].name, made, (op["rotation"] as? NSNumber)?.doubleValue)
			return ([], [text(op, "element")])
		case "element.delete":
			let (at, block) = try elementAt(deck, text(op, "element"))
			let gone = deck.slides[at].body.remove(at: block)
			deck.slides[at].bodyTouched = true
			remove(&deck.slides[at], gone.name)
			return ([], [text(op, "element")])
		case "clip.set":
			let (at, block) = try elementAt(deck, text(op, "element"))
			let start = (op["start"] as? NSNumber)?.doubleValue ?? 0
			let span = (op["duration"] as? NSNumber)?.doubleValue ?? 0
			guard start >= 0, span >= 0 else { throw Refusal(text: "start and duration are seconds from the start of the slide, 0 or more; duration 0 takes the clip off") }
			name(&deck.slides[at], block)
			put(&deck.slides[at], "clip", deck.slides[at].body[block].name, span > 0 ? number(start) + " " + number(span) : nil)
			return ([], [text(op, "element")])
		case "keys.set":
			let (at, block) = try elementAt(deck, text(op, "element"))
			name(&deck.slides[at], block)
			let held = deck.slides[at].body[block].name
			let base = frames(deck.slides[at])[held] ?? [0, 0, 0.2, 0.1]
			var parts: [String] = []
			for key in (op["keys"] as? [Json] ?? []).sorted(by: { ($0["t"] as? NSNumber)?.doubleValue ?? 0 < ($1["t"] as? NSNumber)?.doubleValue ?? 0 }) {
				let t = (key["t"] as? NSNumber)?.doubleValue ?? -1
				let box = (key["frame"] as? [Any])?.compactMap { ($0 as? NSNumber)?.doubleValue } ?? Array(base.prefix(4))
				let opacity = (key["opacity"] as? NSNumber)?.doubleValue ?? 1
				guard t >= 0, box.count == 4, box[2] > 0, box[3] > 0, opacity >= 0, opacity <= 1 else { throw Refusal(text: "a key is {t, frame [x, y, w, h], opacity 0 to 1, rotation}, t in seconds from the start of the clip") }
				parts.append(([t] + box + [opacity, (key["rotation"] as? NSNumber)?.doubleValue ?? (base.count > 4 ? base[4] : 0)]).map(number).joined(separator: " "))
			}
			put(&deck.slides[at], "keys", held, parts.isEmpty ? nil : parts.joined(separator: "; "))
			return ([], [text(op, "element")])
		case "layout.set":
			let at = try slideAt(deck, text(op, "slide"))
			guard layouts.contains(text(op, "layout")) else { throw Refusal(text: "layout is one of " + layouts.joined(separator: ", ")) }
			set(&deck.slides[at], "layout", text(op, "layout") == "default" ? "" : text(op, "layout"))
			return ([], [deck.slides[at].id])
		case "style.set":
			let (at, block) = try elementAt(deck, text(op, "element"))
			name(&deck.slides[at], block)
			try styled(&deck.slides[at], deck.slides[at].body[block].name, op)
			return ([], [text(op, "element")])
		case "group", "align":
			let ids = op["elements"] as? [String] ?? []
			let found = try ids.map { try elementAt(deck, $0) }
			guard let first = found.first, found.allSatisfy({ $0.slide == first.slide }), found.count >= (kind == "group" ? 2 : 1) else { throw Refusal(text: "\(kind) takes elements of one slide, at least \(kind == "group" ? 2 : 1)") }
			for one in found { name(&deck.slides[first.slide], one.block) }
			let names = found.map { deck.slides[first.slide].body[$0.block].name }
			if kind == "group" {
				let taken = deck.slides[first.slide].items("group").map(\.key)
				var given = text(op, "name")
				if given.isEmpty {
					var n = 1
					while taken.contains("g\(n)") { n += 1 }
					given = "g\(n)"
				}
				guard given.range(of: pattern, options: .regularExpression) != nil else { throw Refusal(text: "a group name is a word") }
				for group in deck.slides[first.slide].items("group") {
					let left = group.value.split(separator: " ").map(String.init).filter { !names.contains($0) }
					put(&deck.slides[first.slide], "group", group.key, left.count >= 2 ? left.joined(separator: " ") : nil)
				}
				put(&deck.slides[first.slide], "group", given, names.joined(separator: " "))
				return ([deck.slides[first.slide].id + "." + given], ids)
			}
			let to = text(op, "to")
			guard alignments.contains(to) else { throw Refusal(text: "to is one of " + alignments.joined(separator: ", ")) }
			let held = frames(deck.slides[first.slide])
			var boxes = names.map { held[$0] ?? [0, 0, 0.2, 0.1] }
			let bounds = boxes.count == 1 ? [0.0, 0, 1, 1] : [boxes.map { $0[0] }.min()!, boxes.map { $0[1] }.min()!, boxes.map { $0[0] + $0[2] }.max()! - boxes.map { $0[0] }.min()!, boxes.map { $0[1] + $0[3] }.max()! - boxes.map { $0[1] }.min()!]
			switch to {
			case "left": boxes = boxes.map { [bounds[0], $0[1], $0[2], $0[3]] }
			case "center": boxes = boxes.map { [bounds[0] + (bounds[2] - $0[2]) / 2, $0[1], $0[2], $0[3]] }
			case "right": boxes = boxes.map { [bounds[0] + bounds[2] - $0[2], $0[1], $0[2], $0[3]] }
			case "top": boxes = boxes.map { [$0[0], bounds[1], $0[2], $0[3]] }
			case "middle": boxes = boxes.map { [$0[0], bounds[1] + (bounds[3] - $0[3]) / 2, $0[2], $0[3]] }
			case "bottom": boxes = boxes.map { [$0[0], bounds[1] + bounds[3] - $0[3], $0[2], $0[3]] }
			default:
				let axis = to == "distribute-x" ? 0 : 1
				let order = boxes.indices.sorted { boxes[$0][axis] < boxes[$1][axis] }
				let room = bounds[axis + 2] - boxes.reduce(0) { $0 + $1[axis + 2] }
				var at = bounds[axis]
				for index in order {
					boxes[index][axis] = at
					at += boxes[index][axis + 2] + room / Double(max(1, boxes.count - 1))
				}
			}
			for (n, name) in names.enumerated() { place(&deck.slides[first.slide], name, Array(boxes[n].prefix(4)), nil) }
			return ([], ids)
		case "ungroup":
			let at = try slideAt(deck, text(op, "slide"))
			let groups = deck.slides[at].items("group").map(\.key)
			guard groups.contains(text(op, "group")) else { throw Refusal(text: "no group \(text(op, "group")) on \(deck.slides[at].id); the groups are " + (groups.isEmpty ? "none" : groups.joined(separator: ", "))) }
			put(&deck.slides[at], "group", text(op, "group"), nil)
			return ([], [deck.slides[at].id])
		case "layer":
			let (at, block) = try elementAt(deck, text(op, "element"))
			let to = text(op, "to")
			guard layers.contains(to) else { throw Refusal(text: "to is one of " + layers.joined(separator: ", ")) }
			for index in deck.slides[at].body.indices where !["comment", "slot"].contains(deck.slides[at].body[index].kind) { name(&deck.slides[at], index) }
			let moving = deck.slides[at].body[block].name
			var z = order(deck.slides[at])
			let from = z.firstIndex(of: moving) ?? 0
			z.remove(at: from)
			let target = to == "front" ? z.count : to == "back" ? 0 : to == "forward" ? min(z.count, from + 1) : max(0, from - 1)
			z.insert(moving, at: target)
			set(&deck.slides[at], "layers", z.joined(separator: " "))
			return ([], [text(op, "element")])
		default:
			throw Refusal(text: "op is one of " + ops.joined(separator: ", "))
		}
	}

	static func expected(_ store: Store, _ rel: String) -> String? {
		let done = store.rows("SELECT id, after FROM slide_journal WHERE deck = ? AND state = 'done' ORDER BY id DESC LIMIT 1", [rel]).first
		if let undone = store.rows("SELECT before FROM slide_journal WHERE deck = ? AND state = 'undone' AND id > ? ORDER BY id LIMIT 1", [rel, done?.int(0) ?? 0]).first { return undone.text(0) }
		return done?.text(1)
	}

	static func outside(_ store: Store, _ deck: Deck) {
		let current = Base.read(deck.path)
		guard let held = expected(store, deck.rel), held != current else { return }
		store.exec("UPDATE slide_journal SET state = 'dropped' WHERE deck = ? AND state = 'undone'", [deck.rel])
		store.exec("INSERT INTO slide_journal (deck, ops, before, after, by, state, at) VALUES (?, ?, ?, ?, 'outside', 'done', ?)", [deck.rel, "[{\"op\":\"outside\"}]", held, current, Tasks.stamp()])
	}

	static func plan(_ store: Store, _ rel: String) -> Json {
		let nodes = store.rows("SELECT id, kind, text, reason FROM slide_nodes WHERE deck = ? AND kind IN ('entity', 'data', 'text') ORDER BY rowid", [rel]).map { ["id": String($0.text(0).dropFirst(rel.count + 6)), "kind": $0.text(1), "text": $0.text(2), "reason": $0.text(3)] as Json }
		let links = store.rows("SELECT from_id, kind, to_id, reason FROM slide_links WHERE deck = ? AND kind LIKE 'plan.%' ORDER BY from_id, to_id", [rel]).map { ["from": String($0.text(0).dropFirst(rel.count + 6)), "kind": String($0.text(1).dropFirst(5)), "to": String($0.text(2).dropFirst(rel.count + 6)), "reason": $0.text(3)] as Json }
		let covered = store.rows("SELECT from_id, to_id FROM slide_links WHERE deck = ? AND kind = 'covers'", [rel]).map { ["slide": String($0.text(0).dropFirst(rel.count + 1)), "node": String($0.text(1).dropFirst(rel.count + 6))] as Json }
		return ["deck": rel, "nodes": nodes, "edges": links, "covered": covered]
	}

	static func planned(_ given: String, _ set: Json?) -> (Json?, String?) {
		guard let (deck, store) = read(given) else { return (nil, "slides: no deck at \(given) inside a git repository") }
		if let refused = refuse(deck) { return (nil, refused) }
		guard let set else { return (plan(store, deck.rel), nil) }
		let nodes = set["nodes"] as? [Json] ?? []
		let edges = set["edges"] as? [Json] ?? []
		let ids = nodes.map { text($0, "id") }
		for (n, node) in nodes.enumerated() {
			guard text(node, "id").range(of: pattern, options: .regularExpression) != nil, ids.filter({ $0 == text(node, "id") }).count == 1 else { return (nil, "slides: plan node \(n + 1) needs an id of its own, a word") }
			guard plans.contains(text(node, "kind")) else { return (nil, "slides: plan node \(text(node, "id")) has kind \(text(node, "kind")); the kinds are " + plans.joined(separator: ", ")) }
			guard !text(node, "text").isEmpty, !text(node, "reason").isEmpty else { return (nil, "slides: plan node \(text(node, "id")) needs text and a reason") }
		}
		for (n, edge) in edges.enumerated() {
			guard Slides.edges.contains(text(edge, "kind")) else { return (nil, "slides: plan edge \(n + 1) has kind \(text(edge, "kind")); the kinds are " + Slides.edges.joined(separator: ", ")) }
			guard ids.contains(text(edge, "from")), ids.contains(text(edge, "to")) else { return (nil, "slides: plan edge \(n + 1) joins \(text(edge, "from")) and \(text(edge, "to")); the nodes are " + ids.joined(separator: ", ")) }
			guard !text(edge, "reason").isEmpty else { return (nil, "slides: plan edge \(n + 1) needs a reason") }
		}
		let stamp = Tasks.stamp()
		let mark = deck.rel + "#plan."
		store.transaction {
			store.exec("DELETE FROM slide_nodes WHERE deck = ? AND kind IN ('entity', 'data', 'text')", [deck.rel])
			store.exec("DELETE FROM slide_links WHERE deck = ? AND kind LIKE 'plan.%'", [deck.rel])
			for node in nodes {
				store.exec("INSERT INTO slide_nodes (id, deck, kind, parent, name, text, reason, uses, at) VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?)", [mark + text(node, "id"), deck.rel, text(node, "kind"), deck.rel, text(node, "id"), text(node, "text"), text(node, "reason"), stamp])
			}
			for edge in edges {
				store.exec("INSERT OR REPLACE INTO slide_links (from_id, kind, to_id, deck, reason) VALUES (?, ?, ?, ?, ?)", [mark + text(edge, "from"), "plan." + text(edge, "kind"), mark + text(edge, "to"), deck.rel, text(edge, "reason")])
			}
		}
		return (plan(store, deck.rel), nil)
	}

	static func applied(_ given: String, _ list: [Json], _ by: String) -> (Json?, String?) {
		guard let (opened, store) = read(given) else { return (nil, "slides: no deck at \(given) inside a git repository") }
		if let refused = refuse(opened) { return (nil, refused) }
		guard !list.isEmpty else { return (nil, "slides: no op given; ops are JSON objects with op one of " + ops.joined(separator: ", ")) }
		let before = Base.read(opened.path)
		var deck = opened
		identify(&deck)
		let known = Set(plan(store, deck.rel)["nodes"].flatMap { $0 as? [Json] }?.map { text($0, "id") } ?? [])
		var created: [String] = []
		var touched: [String] = []
		for (n, op) in list.enumerated() {
			do {
				let done = try apply(&deck, op, known)
				created += done.created
				touched += done.touched
			} catch let refusal as Refusal {
				return (nil, "slides: op \(n + 1) \(text(op, "op")) refused, nothing written: " + refusal.text)
			} catch {
				return (nil, "slides: op \(n + 1) failed")
			}
		}
		let after = render(deck)
		outside(store, opened)
		Base.write(deck.path, after)
		store.exec("UPDATE slide_journal SET state = 'dropped' WHERE deck = ? AND state = 'undone'", [deck.rel])
		store.exec("INSERT INTO slide_journal (deck, ops, before, after, by, state, at) VALUES (?, ?, ?, ?, ?, 'done', ?)", [deck.rel, Base.text(list), before, after, by, Tasks.stamp()])
		let entry = store.last
		let fresh = parse(deck.path, deck.root, after)
		sync(store, fresh)
		for id in Set(touched) { store.exec("UPDATE slide_nodes SET uses = uses + 1 WHERE id = ?", [deck.rel + "#" + id]) }
		var out = json(fresh, store)
		out["created"] = created
		out["journal"] = entry
		return (out, nil)
	}

	static func undone(_ given: String, _ redo: Bool) -> (Json?, String?) {
		guard let (deck, store) = read(given) else { return (nil, "slides: no deck at \(given) inside a git repository") }
		if let refused = refuse(deck) { return (nil, refused) }
		outside(store, deck)
		let done = store.rows("SELECT id, before FROM slide_journal WHERE deck = ? AND state = 'done' ORDER BY id DESC LIMIT 1", [deck.rel]).first
		let row = redo ? store.rows("SELECT id, after FROM slide_journal WHERE deck = ? AND state = 'undone' AND id > ? ORDER BY id LIMIT 1", [deck.rel, done?.int(0) ?? 0]).first : done
		guard let row else { return (nil, "slides: nothing to " + (redo ? "redo" : "undo") + " in \(deck.rel)") }
		Base.write(deck.path, row.text(1))
		store.exec("UPDATE slide_journal SET state = ? WHERE id = ?", [redo ? "done" : "undone", row.int(0)])
		let fresh = parse(deck.path, deck.root, row.text(1))
		sync(store, fresh)
		if deck.path.hasSuffix(".svg") { return (["id": deck.rel, "path": deck.path, "svg": row.text(1), "journal": row.int(0)], nil) }
		var out = json(fresh, store)
		out["journal"] = row.int(0)
		return (out, nil)
	}

	static func drawn(_ given: String, _ svg: String, _ by: String) -> (Json?, String?) {
		guard svg.contains("<svg") else { return (nil, "slides: draw takes the whole svg, in a pipe or --from a file") }
		guard let found = located(given) else { return (nil, "slides: no git repository holds \(given)") }
		let rel = found.path.hasPrefix(found.root + "/") ? String(found.path.dropFirst(found.root.count + 1)) : found.path
		let deck = Deck(path: found.path, root: found.root, rel: rel, slides: [])
		if let refused = refuse(deck) { return (nil, refused) }
		let before = Base.read(found.path)
		outside(found.store, deck)
		Base.write(found.path, svg)
		found.store.exec("UPDATE slide_journal SET state = 'dropped' WHERE deck = ? AND state = 'undone'", [rel])
		found.store.exec("INSERT INTO slide_journal (deck, ops, before, after, by, state, at) VALUES (?, ?, ?, ?, ?, 'done', ?)", [rel, "[{\"op\":\"draw\"}]", before, svg, by, Tasks.stamp()])
		let entry = found.store.last
		art(found.store, deck)
		return (["id": rel, "path": found.path, "journal": entry], nil)
	}

	static func history(_ store: Store, _ rel: String, _ limit: Int) -> [Json] {
		store.rows("SELECT id, at, by, state, ops FROM slide_journal WHERE deck = ? ORDER BY id DESC LIMIT ?", [rel, limit]).map { row in
			let list = (try? JSONSerialization.jsonObject(with: Data(row.text(4).utf8))) as? [Json] ?? []
			return ["id": row.int(0), "at": row.text(1), "by": row.text(2), "state": row.text(3), "ops": list.map { text($0, "op") + " " + [text($0, "element"), text($0, "slide"), text($0, "kind")].filter { !$0.isEmpty }.joined(separator: " ") }] as Json
		}
	}

	static func given(_ named: [String: String], _ key: String) -> Any? {
		let raw = named[key] ?? (isatty(0) == 0 ? String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) : "")
		return raw.isEmpty ? nil : try? JSONSerialization.jsonObject(with: Data(raw.utf8))
	}

	static func answer(_ found: (Json?, String?), _ piped: Bool) -> Int32 {
		if let failed = found.1 {
			if piped { Base.say(Base.text(["error": failed] as Json)) }
			return Base.fail(failed)
		}
		Base.say(Base.text(found.0 ?? [:], pretty: !piped))
		return 0
	}

	static let tools: [Json] = [
		["name": "slides_get", "description": "Read a deck, a markdown file whose slides are split by --- lines: every slide with its id, layout, notes and elements, each element with its id (slide.name), kind, markdown text, frame [x, y, w, h] as fractions of the slide, style and z, plus the design spec the deck takes its look from. With id, one slide or element.",
			"inputSchema": ["type": "object", "properties": ["deck": ["type": "string", "description": "Absolute path of the deck."], "id": ["type": "string", "description": "A slide id or an element id."]] as Json, "required": ["deck"]] as Json, "annotations": ["readOnlyHint": true]],
		["name": "slides_plan", "description": "Read or write the content plan of a deck. Write it before laying slides out: nodes of kind entity, data or text, and edges of kind sequence, contrast or dependency between them, each node and edge with a reason. slides_apply slide.create takes plan, the node ids a slide covers.",
			"inputSchema": ["type": "object", "properties": ["deck": ["type": "string"], "plan": ["type": "object", "description": "Omit to read. {nodes: [{id, kind, text, reason}], edges: [{from, to, kind, reason}]} replaces the plan.", "properties": [
				"nodes": ["type": "array", "items": ["type": "object", "properties": ["id": ["type": "string"], "kind": ["type": "string", "enum": plans], "text": ["type": "string"], "reason": ["type": "string"]] as Json, "required": ["id", "kind", "text", "reason"]] as Json],
				"edges": ["type": "array", "items": ["type": "object", "properties": ["from": ["type": "string"], "to": ["type": "string"], "kind": ["type": "string", "enum": edges], "reason": ["type": "string"]] as Json, "required": ["from", "to", "kind", "reason"]] as Json]] as Json] as Json] as Json, "required": ["deck"]] as Json],
		["name": "slides_apply", "description": "Change a deck with typed operations on slide and element ids, all validated before any is written, written back into the markdown as one journal entry the user can undo in Slyed. A refused op names the valid ids. Frames are fractions of the slide; style values come from the design spec: color and fill one of " + Design.roles.joined(separator: ", ") + ", type one of " + steps.joined(separator: ", ") + ". Returns the deck after the change with created ids.",
			"inputSchema": ["type": "object", "properties": ["deck": ["type": "string"], "ops": ["type": "array", "items": ["type": "object", "properties": [
				"op": ["type": "string", "enum": ops], "slide": ["type": "string"], "element": ["type": "string"], "elements": ["type": "array", "items": ["type": "string"]], "after": ["type": "string", "description": "slide id to place after, empty for first"],
				"kind": ["type": "string", "enum": kinds], "text": ["type": "string", "description": "markdown"], "notes": ["type": "string"], "src": ["type": "string"], "shape": ["type": "string", "enum": shapes], "lang": ["type": "string"], "name": ["type": "string"],
				"frame": ["type": "array", "items": ["type": "number"], "minItems": 4, "maxItems": 4], "rotation": ["type": "number"], "layout": ["type": "string", "enum": layouts], "transition": ["type": "string"], "plan": ["type": "array", "items": ["type": "string"]],
				"color": ["type": "string"], "fill": ["type": "string"], "type": ["type": "string", "enum": steps], "align": ["type": "string", "enum": aligns], "weight": ["type": "string", "enum": weights], "style": ["type": "object"], "group": ["type": "string"], "to": ["type": "string"], "start": ["type": "number", "description": "clip start in seconds"], "duration": ["type": "number", "description": "clip or slide length in seconds"], "keys": ["type": "array", "items": ["type": "object", "properties": ["t": ["type": "number"], "frame": ["type": "array", "items": ["type": "number"]], "opacity": ["type": "number"], "rotation": ["type": "number"]] as Json] as Json]] as Json, "required": ["op"]] as Json]] as Json, "required": ["deck", "ops"]] as Json],
		["name": "slides_undo", "description": "Undo the newest journal entry of a deck, or redo the next one with redo true; an edit made to the file outside slycbar is journaled first, so undo walks back through it too.",
			"inputSchema": ["type": "object", "properties": ["deck": ["type": "string"], "redo": ["type": "boolean"]] as Json, "required": ["deck"]] as Json],
	]

	static func call(_ name: String, _ args: Json) -> (String, Bool) {
		let deck = args["deck"] as? String ?? ""
		var found: (Json?, String?)
		switch name {
		case "slides_get":
			guard let (opened, store) = read(deck) else { return ("no deck at \(deck) inside a git repository", true) }
			if let refused = refuse(opened) { return (refused, true) }
			sync(store, opened)
			let id = args["id"] as? String ?? ""
			found = id.isEmpty ? (json(opened, store), nil) : find(opened, id).map { ($0, nil) } ?? (nil, "no slide or element \(id); the slides are " + opened.slides.map(\.id).joined(separator: ", "))
		case "slides_plan": found = planned(deck, args["plan"] as? Json)
		case "slides_apply": found = applied(deck, args["ops"] as? [Json] ?? [], Base.env["SLYCBAR_AGENT"] ?? "agent")
		case "slides_undo": found = undone(deck, args["redo"] as? Bool ?? false)
		default: return ("no tool \(name)", true)
		}
		if let failed = found.1 { return (failed, true) }
		return (Base.text(found.0 ?? [:], pretty: true), false)
	}

	static func run(_ args: [String]) -> Int32 {
		let (named, words) = Memory.options(Array(args.dropFirst()))
		let piped = named["json"] != nil || isatty(1) == 0
		switch args.first ?? "" {
		case "apply":
			guard let deck = words.first else { return Base.fail(usage, 2) }
			let input = given(named, "ops")
			return answer(applied(deck, (input as? [Json]) ?? (input as? Json).map { [$0] } ?? [], named["by"] ?? Tasks.agent), piped)
		case "plan":
			guard let deck = words.first else { return Base.fail(usage, 2) }
			let input = named["set"] != nil || isatty(0) == 0 ? given(named, "set") : nil
			return answer(planned(deck, input as? Json), piped)
		case "draw":
			guard let given = words.first, given.hasSuffix(".svg") else { return Base.fail(usage, 2) }
			let svg = named["from"].map { Base.read(Memory.absolute($0)) } ?? (isatty(0) == 0 ? String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) : "")
			return answer(drawn(given, svg, named["by"] ?? Tasks.agent), piped)
		case "undo", "redo":
			guard let deck = words.first else { return Base.fail(usage, 2) }
			return answer(undone(deck, args[0] == "redo"), piped)
		case "history":
			guard let given = words.first, let (deck, store) = read(given) else { return Base.fail(usage, 2) }
			if let refused = refuse(deck) { return Base.fail(refused, 3) }
			outside(store, deck)
			for entry in history(store, deck.rel, Int(named["limit"] ?? "") ?? 30) {
				Base.say(piped ? Base.text(entry) : "\(entry["id"] ?? "")  \(entry["at"] ?? "")  \(entry["by"] ?? "")  \(entry["state"] ?? "")  " + (entry["ops"] as? [String] ?? []).joined(separator: ", "))
			}
			return 0
		case "", "--json":
			let here = FileManager.default.currentDirectoryPath
			guard let root = Consent.root(here), let store = Index.open(root) else { return Base.fail("slides: not inside a git repository", 2) }
			guard Consent.allows(root, "slides") else { return Base.fail("slides: slides is off for \(root); slybar project on slides turns it on", 3) }
			for rel in decks(root, store) {
				if rel.hasSuffix(".svg") {
					Base.say(piped ? Base.text(["deck": rel, "kind": "illustration"] as Json) : "\(rel)  illustration")
					continue
				}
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
			let format = named["export"] ?? ""
			guard format.isEmpty || ["pptx", "pdf", "png", "svg", "mp4"].contains(format) else { return Base.fail("slides: --export is one of pptx, pdf, png, svg, mp4", 2) }
			return Base.run("/usr/bin/open", ["slyed://slides?deck=" + (found.path.addingPercentEncoding(withAllowedCharacters: allowed) ?? found.path) + (format.isEmpty ? "" : "&export=" + format)]).code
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

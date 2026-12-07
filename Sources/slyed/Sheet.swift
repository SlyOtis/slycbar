import AppKit
import SwiftUI

final class Sheet: NSView, NSTextViewDelegate {
	struct Item {
		let section: Int
		let hunk: Int
		let top: CGFloat
		let tall: CGFloat
		let rows: Int
	}

	struct Section {
		let title: String
		let detail: String
		let added: Int
		let removed: Int
		let ids: [Int]
	}

	var hunks: [Hunk] = []
	var paths: [String] = []
	var current = -1
	var view = "sides"
	var split = 0.5
	var resized: (Double) -> Void = { _ in }
	var dents: [Int: Int] = [:]
	var sections: [Section] = []
	var items: [Item] = []
	var spots: [Int: Int] = [:]
	var opened: Set<Int> = []
	var pairs: [Int: [(Int, Int)]] = [:]
	var cuts: [Int: [Int: NSRange]] = [:]
	let inked = NSCache<NSNumber, NSAttributedString>()
	var shift: CGFloat = 0
	var scale = 0.95
	var digits = 5
	var pick: (Int) -> Void = { _ in }
	var fog = false
	var chosen: (hunk: Int, from: Int, to: Int)? {
		didSet { marked() }
	}
	var marked: () -> Void = {}
	var build: (NSMenu) -> Void = { _ in }
	var amend: (Int, Int, Int, String) -> Void = { _, _, _, _ in }
	var editable = false
	var slate: NSTextView?
	var editing: (hunk: Int, from: Int, to: Int)?
	var pressed = -1
	var others: [(hunk: Int, from: Int, to: Int)] = []
	var notes: [Int: [(row: Int, text: String)]] = [:]
	var shown: [Int: [(at: Int, lines: [String])]] = [:]
	var anchor: (Int, Int)?
	var fogging = false
	var font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
	var plain = NSFont.systemFont(ofSize: 11)
	var bold = NSFont.systemFont(ofSize: 11, weight: .semibold)
	var wide: CGFloat = 7
	var tall: CGFloat = 18
	var head: CGFloat = 22
	var band: CGFloat = 30
	var gap: CGFloat = 8
	static let words: Set<String> = ["func", "function", "fn", "def", "class", "struct", "enum", "protocol", "interface", "type", "trait", "extension", "impl", "module", "package", "import", "from", "export", "default", "const", "let", "var", "val", "static", "final", "public", "private", "internal", "return", "if", "else", "for", "while", "do", "switch", "case", "break", "continue", "guard", "defer", "try", "catch", "throw", "throws", "async", "await", "new", "in", "of", "as", "is", "where", "select", "insert", "update", "delete", "create", "table", "go", "chan", "range", "map", "self", "this", "super", "extends", "implements", "override", "use", "pub", "mut", "match", "end", "then", "elif", "lambda", "with", "yield", "and", "or", "not"]
	static let atoms: Set<String> = ["true", "false", "null", "nil", "None", "True", "False", "undefined"]
	static let keyed: Set<String> = ["json", "jsonc", "jsonl", "json5", "yaml", "yml", "toml", "lock", "map"]
	static let hashed: Set<String> = ["sh", "bash", "zsh", "py", "rb", "yaml", "yml", "toml", "conf", "cfg", "ini", "env", "tf", "just", "justfile", ".justfile", "mk"]
	static let recipes: Set<String> = ["just", "justfile", ".justfile"]

	override var isFlipped: Bool { true }
	override var isOpaque: Bool { true }

	static func tone(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
		NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
	}

	func measure() {
		let size = CGFloat(12 * scale)
		let family = "Liga Roboto Mono"
		if !NSFontManager.shared.availableFontFamilies.contains(family) {
			for name in (try? FileManager.default.contentsOfDirectory(atPath: pages + "/fonts")) ?? [] where name.hasPrefix("LigaRobotoMono") && name.hasSuffix(".ttf") {
				CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: pages + "/fonts/" + name) as CFURL, .process, nil)
			}
		}
		font = NSFontManager.shared.availableFontFamilies.contains(family) ? NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: family]), size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular) : .monospacedSystemFont(ofSize: size, weight: .regular)
		plain = .systemFont(ofSize: size * 0.9)
		bold = .systemFont(ofSize: size * 0.9, weight: .semibold)
		wide = ("0" as NSString).size(withAttributes: [.font: font]).width
		tall = (size * 1.5).rounded(.up)
		head = (size * 1.9).rounded(.up)
		band = (size * 2.6).rounded(.up)
		gap = (size * 0.6).rounded(.up)
		inked.removeAllObjects()
	}

	func arrange() {
		let sides = view == "sides"
		items = []
		spots = [:]
		shown = [:]
		let across = enclosingScrollView?.contentSize.width ?? bounds.width
		var top: CGFloat = 0
		for (n, section) in sections.enumerated() {
			items.append(Item(section: n, hunk: -1, top: top, tall: band, rows: 0))
			top += band
			for id in section.ids where id < hunks.count {
				let hunk = hunks[id]
				let rows = hunk.on || opened.contains(id) ? (sides ? hunk.pairs : hunk.rows.count) : 0
				var extra: CGFloat = 0
				if rows > 0, let own = notes[id], !own.isEmpty {
					let matched = sides ? match(id, hunk.rows) : []
					let cols = max(24, Int((across - wide * 10) / (wide * 0.9)))
					let placed = own.map { note in (at: sides ? (matched.firstIndex { $0.0 == note.row || $0.1 == note.row } ?? 0) : note.row, lines: Sheet.fold(note.text, cols)) }.sorted { $0.at < $1.at }
					shown[id] = placed
					extra = placed.reduce(0) { $0 + CGFloat($1.lines.count) * tall + 8 }
				}
				let high = head + CGFloat(rows) * tall + extra
				spots[id] = items.count
				items.append(Item(section: n, hunk: id, top: top, tall: high, rows: rows))
				top += high + gap
			}
			top += gap * 2
		}
		let room = enclosingScrollView?.contentSize ?? .zero
		setFrameSize(NSSize(width: room.width, height: max(room.height, top + room.height * 0.4)))
		place()
		needsDisplay = true
	}

	func proposed(_ id: Int) -> [Int] {
		let rows = hunks[id].rows
		guard view == "sides" else {
			return rows.indices.filter { (rows[$0]["b"] as? Int ?? 0) > 0 }
		}
		return match(id, rows).enumerated().filter { $0.element.1 >= 0 && (rows[$0.element.1]["b"] as? Int ?? 0) > 0 }.map(\.offset)
	}

	func edit(_ id: Int) {
		guard editable, id >= 0, id < hunks.count else { return }
		let rows = hunks[id].rows.filter { ($0["b"] as? Int ?? 0) > 0 }
		guard let from = rows.first?["b"] as? Int, let to = rows.last?["b"] as? Int else { return }
		settle(false)
		let slate = NSTextView()
		slate.delegate = self
		slate.isRichText = false
		slate.allowsUndo = true
		slate.isAutomaticQuoteSubstitutionEnabled = false
		slate.isAutomaticDashSubstitutionEnabled = false
		slate.isAutomaticTextReplacementEnabled = false
		slate.isAutomaticSpellingCorrectionEnabled = false
		slate.isContinuousSpellCheckingEnabled = false
		slate.isVerticallyResizable = false
		slate.textContainerInset = .zero
		slate.textContainer?.lineFragmentPadding = 0
		slate.textContainer?.widthTracksTextView = true
		slate.backgroundColor = Sheet.tone(0x2b2d33)
		slate.insertionPointColor = .white
		let style = NSMutableParagraphStyle()
		style.minimumLineHeight = tall
		style.maximumLineHeight = tall
		slate.defaultParagraphStyle = style
		slate.typingAttributes = [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.92), .paragraphStyle: style]
		slate.string = rows.map { $0["s"] as? String ?? "" }.joined(separator: "\n")
		slate.textStorage?.setAttributes(slate.typingAttributes, range: NSRange(location: 0, length: (slate.string as NSString).length))
		slate.toolTip = "The proposed lines \(from) to \(to) of change " + hunks[id].label + ": ⌘↩ or a click outside writes them into the plan, esc puts them back"
		editing = (id, from, to)
		self.slate = slate
		addSubview(slate)
		place()
		window?.makeFirstResponder(slate)
	}

	func place() {
		guard let editing, let slate else { return }
		let lines = editing.hunk < hunks.count ? proposed(editing.hunk) : []
		guard let at = spots[editing.hunk], items[at].rows > 0, let first = lines.first, let last = lines.last else {
			settle(false)
			return
		}
		let item = items[at]
		let sides = view == "sides"
		let x = (sides ? (bounds.width * split).rounded(.down) : 0) + CGFloat(digits + 1) * wide * (sides ? 1 : 2) + wide * 2
		let y = item.top + head + CGFloat(first) * tall + lift(editing.hunk, first)
		let end = item.top + head + CGFloat(last + 1) * tall + lift(editing.hunk, last)
		slate.frame = NSRect(x: x, y: y, width: max(wide * 10, bounds.width - x), height: end - y)
		if let layout = slate.layoutManager, let container = slate.textContainer {
			layout.ensureLayout(for: container)
			slate.frame.size.height = max(end - y, layout.usedRect(for: container).height + tall)
		}
	}

	func settle(_ keep: Bool) {
		guard let editing, let slate else { return }
		self.editing = nil
		self.slate = nil
		slate.delegate = nil
		if window?.firstResponder === slate {
			window?.makeFirstResponder(nil)
		}
		slate.removeFromSuperview()
		if keep {
			amend(editing.hunk, editing.from, editing.to, slate.string)
		}
	}

	func textDidChange(_ notification: Notification) {
		place()
	}

	func textDidEndEditing(_ notification: Notification) {
		guard let ended = notification.object as? NSTextView, ended === slate else { return }
		DispatchQueue.main.async { [weak self] in
			guard let self, self.slate === ended else { return }
			self.settle(true)
		}
	}

	func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
		guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
		settle(false)
		return true
	}

	func focus(_ id: Int) {
		opened.insert(id)
		current = id
		arrange()
		guard let at = spots[id], let scroll = enclosingScrollView else { return }
		let item = items[at]
		let room = scroll.contentSize.height
		scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, item.tall < room ? item.top - (room - item.tall) / 2 : item.top - band)))
		scroll.reflectScrolledClipView(scroll.contentView)
		needsDisplay = true
	}

	func first(_ edge: CGFloat) -> Int {
		var low = 0
		var high = items.count
		while low < high {
			let mid = (low + high) / 2
			if items[mid].top + items[mid].tall < edge {
				low = mid + 1
			} else {
				high = mid
			}
		}
		return low
	}

	func match(_ id: Int, _ rows: [[String: Any]]) -> [(Int, Int)] {
		if let known = pairs[id] {
			return known
		}
		if pairs.count > 600 {
			pairs = [:]
			cuts = [:]
			dents = [:]
		}
		var dent = Int.max
		var out: [(Int, Int)] = []
		var marks: [Int: NSRange] = [:]
		var minus: [Int] = []
		var plus: [Int] = []
		let flush = {
			for n in 0..<max(minus.count, plus.count) {
				let left = n < minus.count ? minus[n] : -1
				let right = n < plus.count ? plus[n] : -1
				if left >= 0, right >= 0 {
					let a = (rows[left]["s"] as? String ?? "") as NSString
					let b = (rows[right]["s"] as? String ?? "") as NSString
					let short = min(a.length, b.length)
					var lead = 0
					while lead < short, a.character(at: lead) == b.character(at: lead) { lead += 1 }
					var trail = 0
					while trail < short - lead, a.character(at: a.length - 1 - trail) == b.character(at: b.length - 1 - trail) { trail += 1 }
					if Double(lead + trail) >= Double(short) * 0.4 {
						marks[left] = NSRange(location: lead, length: a.length - trail - lead)
						marks[right] = NSRange(location: lead, length: b.length - trail - lead)
					}
				}
				out.append((left, right))
			}
			minus = []
			plus = []
		}
		for (n, row) in rows.enumerated() {
			let mark = row["t"] as? String
			let text = row["s"] as? String ?? ""
			if text.contains(where: { $0 != " " && $0 != "\t" }) {
				dent = min(dent, text.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) })
			}
			if mark == " " {
				flush()
				out.append((n, n))
			} else if mark == "-" {
				minus.append(n)
			} else {
				plus.append(n)
			}
		}
		flush()
		pairs[id] = out
		dents[id] = dent == Int.max ? 0 : dent
		cuts[id] = marks
		return out
	}

	func ink(_ id: Int, _ n: Int, _ row: [String: Any], _ ext: String) -> NSAttributedString {
		let key = NSNumber(value: id << 20 | n)
		if let known = inked.object(forKey: key) {
			return known
		}
		let mark = row["t"] as? String ?? " "
		let text = String((row["s"] as? String ?? "").prefix(4000)).replacingOccurrences(of: "\t", with: "    ")
		let whole = text as NSString
		let out = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: mark == "+" ? Sheet.tone(0xa9d9b1) : mark == "-" ? Sheet.tone(0xf2a3ab) : NSColor.white.withAlphaComponent(0.8)])
		if Prose.exts.contains(ext) {
			Prose.line(whole, NSRange(location: 0, length: whole.length)) { out.addAttribute(.foregroundColor, value: $1, range: $0) }
		} else {
			Sheet.tones(whole, NSRange(location: 0, length: whole.length), ext, false) { out.addAttribute(.foregroundColor, value: $1, range: $0) }
		}
		let size = whole.length
		if let cut = cuts[id]?[n], cut.length > 0, cut.location + cut.length <= size {
			out.addAttribute(.backgroundColor, value: mark == "+" ? Sheet.tone(0x6aab73, 0.38) : Sheet.tone(0xf75464, 0.36), range: cut)
		}
		inked.setObject(out, forKey: key)
		return out
	}

	static let lingo: [String: Set<String>] = {
		let sets: [(String, String)] = [
			("swift", "func class struct enum protocol extension import let var static final public private internal fileprivate open return if else for while repeat switch case default break continue guard defer do try catch throw throws rethrows async await in as is where self Self super init deinit typealias associatedtype some any inout mutating nonisolated override lazy weak unowned actor"),
			("go", "func type struct interface package import const var return if else for range switch case default break continue go defer chan map select fallthrough goto"),
			("js jsx mjs cjs ts tsx mts cts vue svelte", "function class extends implements interface type enum import from export default const let var static public private protected readonly return if else for while do switch case break continue try catch finally throw new async await yield in of as is typeof instanceof this super delete void namespace declare abstract"),
			("py pyi", "def class import from as return if elif else for while break continue try except finally raise with yield lambda pass global nonlocal in is not and or async await assert del self"),
			("rs", "fn struct enum trait impl mod use pub crate self Self super let mut const static return if else for while loop match break continue in as where async await move dyn ref unsafe type"),
			("c h cpp hpp cc m mm java kt kts cs dart scala zig", "class struct enum interface union typedef namespace using import package public private protected static final const void return if else for while do switch case default break continue try catch finally throw throws new delete this super extends implements override virtual inline extern sizeof fun val var when object companion null"),
			("sql", "select from where insert into values update set delete create table alter drop index view join left right inner outer on group by order having limit offset as and or not null is in exists union all distinct primary key foreign references default constraint begin commit function returns language declare end if then else case when"),
			("sh bash zsh fish mk", "if then else elif fi for while do done case esac in function return export local readonly set unset source alias exit break continue"),
			("just justfile .justfile", "set export unexport alias import mod if else assert shell positional-arguments dotenv-load allow-duplicate-recipes fallback"),
		]
		var found: [String: Set<String>] = [:]
		for (kinds, words) in sets {
			let set = Set(words.split(separator: " ").map(String.init))
			kinds.split(separator: " ").forEach { found[String($0)] = set }
		}
		return found
	}()

	@discardableResult
	static func tones(_ whole: NSString, _ range: NSRange, _ ext: String, _ inside: Bool, _ each: (NSRange, NSColor) -> Void) -> Bool {
		var at = range.location
		let size = range.location + range.length
		let known = lingo[ext] ?? words
		var open = inside
		if recipes.contains(ext), at < size {
			var end = at
			while end < size, whole.character(at: end) == 64 { end += 1 }
			let from = end
			while end < size, let scalar = UnicodeScalar(whole.character(at: end)), CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "-" { end += 1 }
			let rest = whole.substring(with: NSRange(location: end, length: size - end))
			if end > from, let colon = rest.firstIndex(of: ":"), !rest[rest.index(after: colon)...].hasPrefix("="), !rest[..<colon].contains("=") {
				each(NSRange(location: from, length: end - from), tone(0x56a8f5))
				at = end
			}
		}
		while at < size {
			if open {
				let close = whole.range(of: "*/", options: .literal, range: NSRange(location: at, length: size - at))
				let end = close.location == NSNotFound ? size : close.location + 2
				each(NSRange(location: at, length: end - at), tone(0x7a7e85))
				open = close.location == NSNotFound
				at = end
				continue
			}
			if recipes.contains(ext), whole.character(at: at) == 123, at + 1 < size, whole.character(at: at + 1) == 123 {
				let close = whole.range(of: "}}", options: .literal, range: NSRange(location: at, length: size - at))
				let end = close.location == NSNotFound ? size : close.location + 2
				each(NSRange(location: at, length: end - at), tone(0x42c3d4))
				at = end
				continue
			}
			let c = whole.character(at: at)
			if c == 47, at + 1 < size, whole.character(at: at + 1) == 42 {
				open = true
			} else if c == 34 || c == 39 || c == 96 {
				var end = at + 1
				while end < size, whole.character(at: end) != c, whole.character(at: end) != 10 {
					end += whole.character(at: end) == 92 ? 2 : 1
				}
				end = min(size, end + 1)
				var next = end
				while next < size, whole.character(at: next) == 32 { next += 1 }
				let key = next < size && whole.character(at: next) == 58 && keyed.contains(ext)
				each(NSRange(location: at, length: end - at), tone(key ? 0x56a8f5 : 0x6aab73))
				at = end
			} else if (c == 47 && at + 1 < size && whole.character(at: at + 1) == 47) || (c == 35 && hashed.contains(ext) && (at == range.location || whole.character(at: at - 1) == 32 || whole.character(at: at - 1) == 10)) || (c == 45 && ext == "sql" && at + 1 < size && whole.character(at: at + 1) == 45) {
				var end = at
				while end < size, whole.character(at: end) != 10 { end += 1 }
				each(NSRange(location: at, length: end - at), tone(0x7a7e85))
				at = end
			} else if c >= 48 && c <= 57 {
				var end = at + 1
				while end < size, let scalar = UnicodeScalar(whole.character(at: end)), CharacterSet.alphanumerics.contains(scalar) || scalar == "." || scalar == "_" { end += 1 }
				each(NSRange(location: at, length: end - at), tone(0x2aacb8))
				at = end
			} else if (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 36 || c == 64 {
				var end = at + 1
				while end < size, let scalar = UnicodeScalar(whole.character(at: end)), CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "$" { end += 1 }
				let word = whole.substring(with: NSRange(location: at, length: end - at))
				if atoms.contains(word) {
					each(NSRange(location: at, length: end - at), tone(0xc77dbb))
				} else if known.contains(word) || (ext == "sql" && known.contains(word.lowercased())) {
					each(NSRange(location: at, length: end - at), tone(0xcf8e6d))
				} else if c == 64 {
					each(NSRange(location: at, length: end - at), tone(0xb3ae60))
				} else if end < size, whole.character(at: end) == 40 {
					each(NSRange(location: at, length: end - at), tone(0x56a8f5))
				} else if c >= 65 && c <= 90 {
					each(NSRange(location: at, length: end - at), tone(0x57c1c8))
				}
				at = end
			} else {
				at += 1
			}
		}
		return open
	}

	func number(_ value: Int, _ x: CGFloat, _ y: CGFloat) {
		guard value > 0 else { return }
		let text = String(value) as NSString
		let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.3)]
		text.draw(at: NSPoint(x: x + CGFloat(digits) * wide - text.size(withAttributes: attributes).width, y: y), withAttributes: attributes)
	}

	func line(_ id: Int, _ n: Int, _ row: [String: Any], _ ext: String, _ left: Bool?, _ x: CGFloat, _ width: CGFloat, _ y: CGFloat) {
		let mark = row["t"] as? String ?? " "
		if mark != " " {
			(mark == "+" ? Sheet.tone(0x6aab73, 0.13) : Sheet.tone(0xf75464, 0.12)).setFill()
			NSRect(x: x, y: y, width: width, height: tall).fill()
		}
		let inset = (tall - font.ascender + font.descender) / 2
		var at = x
		if left != false {
			number(row["a"] as? Int ?? 0, at, y + inset)
			at += CGFloat(digits + 1) * wide
		}
		if left != true {
			number(row["b"] as? Int ?? 0, at, y + inset)
			at += CGFloat(digits + 1) * wide
		}
		(mark as NSString).draw(at: NSPoint(x: at + wide / 2, y: y + inset), withAttributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.4)])
		at += wide * 2
		NSGraphicsContext.saveGraphicsState()
		NSRect(x: at, y: y, width: x + width - at, height: tall).clip()
		if fogging {
			let haze = NSShadow()
			haze.shadowOffset = NSSize(width: -30000, height: 0)
			haze.shadowBlurRadius = 3
			haze.shadowColor = NSColor.white.withAlphaComponent(0.55)
			haze.set()
			ink(id, n, row, ext).draw(at: NSPoint(x: at - shift - CGFloat(dents[id] ?? 0) * wide + 30000, y: y + inset))
		} else {
			ink(id, n, row, ext).draw(at: NSPoint(x: at - shift - CGFloat(dents[id] ?? 0) * wide, y: y + inset))
		}
		NSGraphicsContext.restoreGraphicsState()
	}

	func title(_ section: Section, _ n: Int, _ y: CGFloat) {
		Sheet.tone(0x26282d).setFill()
		NSRect(x: 0, y: y, width: bounds.width, height: band).fill()
		NSColor.white.withAlphaComponent(0.1).setFill()
		NSRect(x: 0, y: y + band - 1, width: bounds.width, height: 1).fill()
		let name = "\(n + 1). " + section.title as NSString
		let inset = (band - bold.ascender + bold.descender) / 2
		name.draw(at: NSPoint(x: wide * 1.5, y: y + inset), withAttributes: [.font: bold, .foregroundColor: NSColor.white.withAlphaComponent(0.92)])
		let after = wide * 3 + name.size(withAttributes: [.font: bold]).width
		let counts = NSMutableAttributedString()
		if section.added > 0 {
			counts.append(NSAttributedString(string: "+\(section.added) ", attributes: [.font: font, .foregroundColor: Sheet.tone(0x6aab73)]))
		}
		if section.removed > 0 {
			counts.append(NSAttributedString(string: "−\(section.removed)", attributes: [.font: font, .foregroundColor: Sheet.tone(0xf75464)]))
		}
		let edge = bounds.width - counts.size().width - wide * 1.5
		counts.draw(at: NSPoint(x: edge, y: y + inset))
		NSGraphicsContext.saveGraphicsState()
		NSRect(x: after, y: y, width: max(0, edge - after - wide), height: band).clip()
		(section.detail as NSString).draw(at: NSPoint(x: after, y: y + inset), withAttributes: [.font: plain, .foregroundColor: NSColor.white.withAlphaComponent(0.5)])
		NSGraphicsContext.restoreGraphicsState()
	}

	func paint(_ item: Item, _ dirty: NSRect) {
		let hunk = hunks[item.hunk]
		let path = hunk.change < paths.count ? paths[hunk.change] : ""
		let ext = (path as NSString).pathExtension.lowercased()
		NSColor.white.withAlphaComponent(0.04).setFill()
		NSRect(x: 0, y: item.top, width: bounds.width, height: head).fill()
		let inset = (head - bold.ascender + bold.descender) / 2
		let label = hunk.label as NSString
		label.draw(at: NSPoint(x: wide * 1.5, y: item.top + inset), withAttributes: [.font: bold, .foregroundColor: NSColor.white.withAlphaComponent(0.9)])
		var said = hunk.status
		if sections[item.section].title != (path as NSString).lastPathComponent {
			said = (path as NSString).lastPathComponent + "  " + said
		}
		if item.rows == 0 {
			said += "  \(hunk.rows.count) lines, collapsed"
		}
		if !hunk.text.isEmpty {
			said += "  “" + hunk.text.replacingOccurrences(of: "\n", with: " ") + "”"
		}
		let tint = hunk.status == "accepted" ? Sheet.tone(0x6aab73) : hunk.status == "rejected" ? Sheet.tone(0xf75464) : NSColor.white.withAlphaComponent(0.5)
		(said as NSString).draw(at: NSPoint(x: wide * 3 + label.size(withAttributes: [.font: bold]).width, y: item.top + inset), withAttributes: [.font: plain, .foregroundColor: tint])
		fogging = fog && item.hunk != current
		if item.rows > 0 {
			let body = item.top + head
			let noted = shown[item.hunk]
			let from = noted != nil ? 0 : max(0, Int(((dirty.minY - body) / tall).rounded(.down)))
			let to = noted != nil ? item.rows : min(item.rows, Int(((dirty.maxY - body) / tall).rounded(.up)))
			let matched = match(item.hunk, hunk.rows)
			if from < to {
				if view == "sides" {
					let half = (bounds.width * split).rounded(.down)
					for n in from..<to where n < matched.count {
						let y = body + CGFloat(n) * tall + lift(item.hunk, n)
						let (left, right) = matched[n]
						if left >= 0 {
							line(item.hunk, left, hunk.rows[left], ext, true, 0, half, y)
						} else {
							NSColor.white.withAlphaComponent(0.025).setFill()
							NSRect(x: 0, y: y, width: half, height: tall).fill()
						}
						if right >= 0 {
							line(item.hunk, right, hunk.rows[right], ext, false, half, bounds.width - half, y)
						} else {
							NSColor.white.withAlphaComponent(0.025).setFill()
							NSRect(x: half, y: y, width: bounds.width - half, height: tall).fill()
						}
					}
					NSColor.white.withAlphaComponent(0.1).setFill()
					NSRect(x: half, y: body + CGFloat(from) * tall, width: 1, height: noted != nil ? item.tall - head : CGFloat(to - from) * tall).fill()
				} else {
					for n in from..<to where n < hunk.rows.count {
						line(item.hunk, n, hunk.rows[n], ext, nil, 0, bounds.width, body + CGFloat(n) * tall + lift(item.hunk, n))
					}
				}
			}
		}
		for extra in shown[item.hunk] ?? [] where item.rows > 0 {
			let y = item.top + head + CGFloat(extra.at + 1) * tall + lift(item.hunk, extra.at)
			let box = NSRect(x: wide * 3, y: y + 2, width: bounds.width - wide * 6, height: CGFloat(extra.lines.count) * tall + 4)
			Sheet.tone(0x2b2d33).setFill()
			NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
			Sheet.tone(0xef8221).setFill()
			NSBezierPath(roundedRect: NSRect(x: box.minX, y: box.minY, width: 3, height: box.height), xRadius: 1.5, yRadius: 1.5).fill()
			for (n, text) in extra.lines.enumerated() {
				(text as NSString).draw(at: NSPoint(x: box.minX + wide * 1.5, y: box.minY + 2 + CGFloat(n) * tall + (tall - plain.ascender + plain.descender) / 2), withAttributes: [.font: plain, .foregroundColor: NSColor.white.withAlphaComponent(text.hasPrefix("→") ? 0.92 : 0.7)])
			}
		}
		for pick in others + (chosen.map { [$0] } ?? []) where pick.hunk == item.hunk && item.rows > 0 {
			let top = item.top + head + CGFloat(pick.from) * tall + lift(item.hunk, pick.from)
			let end = item.top + head + CGFloat(pick.to + 1) * tall + lift(item.hunk, pick.to)
			NSColor(srgbRed: 0.47, green: 0.63, blue: 0.9, alpha: 0.22).setFill()
			NSRect(x: 0, y: top, width: bounds.width, height: end - top).fill(using: .sourceOver)
		}
		if hunk.status != "pending" {
			tint.setFill()
			NSRect(x: 0, y: item.top, width: 3, height: item.tall).fill()
		}
		if item.hunk != current {
			Sheet.tone(0x1e1f22, item.rows == 0 ? 0.5 : 0.35).setFill()
			NSRect(x: 0, y: item.top, width: bounds.width, height: item.tall).fill(using: .sourceOver)
		}
	}

	override func draw(_ dirty: NSRect) {
		Sheet.tone(0x1e1f22).setFill()
		dirty.fill()
		guard !items.isEmpty else { return }
		var at = first(dirty.minY)
		while at < items.count, items[at].top <= dirty.maxY {
			let item = items[at]
			if item.hunk < 0 {
				title(sections[item.section], item.section, item.top)
			} else if item.hunk < hunks.count {
				paint(item, dirty)
			}
			at += 1
		}
		let seen = visibleRect
		let over = items[min(items.count - 1, first(seen.minY + 1))]
		title(sections[over.section], over.section, seen.minY)
	}

	override func scrollWheel(with event: NSEvent) {
		guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else {
			super.scrollWheel(with: event)
			return
		}
		shift = max(0, min(40000, shift - event.scrollingDeltaX * (event.hasPreciseScrollingDeltas ? 1 : wide * 4)))
		needsDisplay = true
	}

	static func fold(_ text: String, _ cols: Int) -> [String] {
		var out: [String] = []
		for part in text.components(separatedBy: "\n") {
			var line = ""
			for word in part.split(separator: " ", omittingEmptySubsequences: false) {
				if !line.isEmpty, line.count + word.count + 1 > cols {
					out.append(line)
					line = String(word)
				} else {
					line += (line.isEmpty ? "" : " ") + word
				}
			}
			out.append(line)
		}
		return out
	}

	func lift(_ id: Int, _ n: Int) -> CGFloat {
		(shown[id] ?? []).reduce(0) { $0 + ($1.at < n ? CGFloat($1.lines.count) * tall + 8 : 0) }
	}

	func row(_ point: NSPoint) -> (Int, Int)? {
		let at = first(point.y)
		guard at < items.count, items[at].hunk >= 0, items[at].rows > 0, point.y >= items[at].top + head else { return nil }
		let item = items[at]
		guard shown[item.hunk] != nil else {
			return (item.hunk, min(item.rows - 1, Int((point.y - item.top - head) / tall)))
		}
		for n in 0..<item.rows {
			let y = item.top + head + CGFloat(n) * tall + lift(item.hunk, n)
			if point.y >= y, point.y < y + tall {
				return (item.hunk, n)
			}
		}
		return nil
	}

	func read(_ pick: (hunk: Int, from: Int, to: Int)) -> (hunk: Int, line: Int, end: Int, text: String)? {
		guard pick.hunk >= 0, pick.hunk < hunks.count else { return nil }
		let rows = hunks[pick.hunk].rows
		let matched = view == "sides" ? match(pick.hunk, rows) : []
		var picked: [Int] = []
		for n in pick.from...max(pick.from, pick.to) where n < (view == "sides" ? matched.count : rows.count) {
			let pair = view == "sides" ? matched[n] : (n, n)
			for at in [pair.0, pair.1] where at >= 0 && !picked.contains(at) {
				picked.append(at)
			}
		}
		picked.sort()
		let numbers = picked.compactMap { rows[$0]["b"] as? Int }.filter { $0 > 0 }
		let olds = picked.compactMap { rows[$0]["a"] as? Int }.filter { $0 > 0 }
		let text = picked.map { (rows[$0]["t"] as? String ?? " ") + (rows[$0]["s"] as? String ?? "") }.joined(separator: "\n")
		return (pick.hunk, numbers.first ?? olds.first ?? 1, numbers.last ?? olds.last ?? 1, text)
	}

	func selections() -> [(hunk: Int, line: Int, end: Int, text: String)] {
		let picks = others + (chosen.map { [$0] } ?? [])
		if picks.isEmpty, current >= 0, current < hunks.count {
			let last = max(0, (view == "sides" ? hunks[current].pairs : hunks[current].rows.count) - 1)
			return read((hunk: current, from: 0, to: last)).map { [$0] } ?? []
		}
		return picks.compactMap { read($0) }
	}

	override func mouseDown(with event: NSEvent) {
		let point = convert(event.locationInWindow, from: nil)
		if view == "sides", abs(point.x - (bounds.width * split).rounded(.down)) < 5 {
			while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
				split = min(0.8, max(0.2, Double(convert(next.locationInWindow, from: nil).x / max(bounds.width, 1))))
				place()
				needsDisplay = true
				if next.type == .leftMouseUp { break }
			}
			resized(split)
			return
		}
		if editing != nil {
			settle(true)
		}
		if event.clickCount == 2, pressed >= 0 {
			let id = pressed
			pressed = -1
			chosen = nil
			anchor = nil
			edit(id)
			return
		}
		pressed = -1
		if editable, let hit = row(point), view != "sides" || point.x > (bounds.width * split).rounded(.down) {
			pressed = hit.0
		}
		let more = event.modifierFlags.contains(.command)
		if more, let chosen {
			others.append(chosen)
		} else if !more {
			others = []
		}
		if let hit = row(point) {
			anchor = hit
			chosen = (hit.0, hit.1, hit.1)
			needsDisplay = true
			return
		}
		anchor = nil
		let at = first(point.y)
		guard at < items.count, items[at].hunk >= 0, point.y >= items[at].top else {
			chosen = nil
			needsDisplay = true
			return
		}
		if more, items[at].rows > 0 {
			chosen = (items[at].hunk, 0, items[at].rows - 1)
			needsDisplay = true
			return
		}
		chosen = nil
		needsDisplay = true
		pick(items[at].hunk)
	}

	override func menu(for event: NSEvent) -> NSMenu? {
		if chosen == nil, others.isEmpty, let hit = row(convert(event.locationInWindow, from: nil)) {
			chosen = (hit.0, hit.1, hit.1)
			needsDisplay = true
		}
		let menu = NSMenu()
		build(menu)
		return menu
	}

	override func mouseDragged(with event: NSEvent) {
		guard let anchor, let hit = row(convert(event.locationInWindow, from: nil)), hit.0 == anchor.0 else { return }
		chosen = (anchor.0, min(anchor.1, hit.1), max(anchor.1, hit.1))
		needsDisplay = true
	}

	override func mouseUp(with event: NSEvent) {
		guard let anchor else { return }
		self.anchor = nil
		if anchor.0 != current, others.isEmpty {
			let kept = chosen
			pick(anchor.0)
			chosen = kept
			needsDisplay = true
		}
	}
}

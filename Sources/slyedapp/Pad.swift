import AppKit
import SwiftUI
import SwiftTreeSitter
import TreeSitterBash
import TreeSitterCSS
import TreeSitterGo
import TreeSitterHTML
import TreeSitterJSON
import TreeSitterJavaScript
import TreeSitterPython
import TreeSitterRust
import TreeSitterSwift
import TreeSitterSvelte
import TreeSitterTSX
import TreeSitterTypeScript
import Chrome

final class Pad: NSTextView, NSLayoutManagerDelegate, NSTextStorageDelegate {
	var path = ""
	var ext = ""
	var starts: [Int] = [0]
	var traced: [[String: Any]] = []
	var tracing = true
	var tints = [0x56a8f5, 0xef8221, 0x6aab73]
	var flagged: [Int: Bool] = [:]
	var notes: [(NSRange, String)] = []
	var changes: [(from: Int, to: Int, id: Int, gone: Bool)] = []
	var folds: [NSRange] = []
	var grown: [NSRange] = []
	var carets: [Int] = []
	var asked: [NSRange] = []
	var tree: MutableTree?
	var layers: [(range: NSRange, tree: MutableTree, query: Query)] = []
	var blocks: [Prose.Region]?
	var parsing = 0
	var shade = 0x6aab73
	var scrolled: () -> Void = {}
	var offered: [String] = []
	var loading = false
	var settling: DispatchWorkItem?
	var hovering: DispatchWorkItem?
	var offering: DispatchWorkItem?
	weak var gutter: Gutter?
	weak var bar: NSView?
	let seek = Seek()
	var edited: (String) -> Void = { _ in }
	var focused: () -> Void = {}
	var moved: () -> Void = {}
	var ask: (String, String, Int, Int, Any?, @escaping (Any?) -> Void) -> Void = { _, _, _, _, _, answer in answer(nil) }
	weak var model: Model?
	var target: (range: NSRange, places: [Place])?
	var arrivals: [Arrival] = []
	var fading: Timer?
	var typed = Date.distantPast
	var glanced = 0
	var probed = -1
	var probing: DispatchWorkItem?
	var pointing = false
	var resolve: (Int, Bool) -> Void = { _, _ in }
	var tidied: () -> Void = {}
	var build: (NSMenu) -> Void = { _ in }

	static func make() -> (NSView, Pad) {
		let box = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
		let scroll = NSScrollView(frame: NSRect(x: 40, y: 0, width: 560, height: 400))
		let pad = Pad(frame: NSRect(x: 0, y: 0, width: 560, height: 400))
		pad.isRichText = false
		pad.allowsUndo = true
		pad.isAutomaticQuoteSubstitutionEnabled = false
		pad.isAutomaticDashSubstitutionEnabled = false
		pad.isAutomaticTextReplacementEnabled = false
		pad.isAutomaticSpellingCorrectionEnabled = false
		pad.isContinuousSpellCheckingEnabled = false
		pad.isGrammarCheckingEnabled = false
		pad.smartInsertDeleteEnabled = false
		pad.backgroundColor = Sheet.tone(0x1e1f22)
		pad.textColor = Sheet.tone(0xbcbec4)
		pad.insertionPointColor = .white
		pad.selectedTextAttributes = [.backgroundColor: NSColor(srgbRed: 0.47, green: 0.63, blue: 0.9, alpha: 0.28)]
		pad.textContainerInset = NSSize(width: 4, height: 6)
		pad.minSize = .zero
		pad.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
		pad.isVerticallyResizable = true
		pad.autoresizingMask = []
		pad.layoutManager?.allowsNonContiguousLayout = true
		pad.layoutManager?.delegate = pad
		pad.textStorage?.delegate = pad
		pad.wrap(false)
		scroll.documentView = pad
		scroll.hasVerticalScroller = true
		scroll.hasHorizontalScroller = false
		scroll.scrollerStyle = .overlay
		scroll.verticalScroller = Scroller()
		scroll.backgroundColor = Sheet.tone(0x1e1f22)
		scroll.autoresizingMask = [.width, .height]
		let gutter = Gutter(frame: NSRect(x: 0, y: 0, width: 40, height: 400))
		gutter.pad = pad
		gutter.autoresizingMask = [.height]
		pad.gutter = gutter
		box.addSubview(gutter)
		box.addSubview(scroll)
		let bar = NSHostingView(rootView: SeekBar(seek: pad.seek))
		bar.isHidden = true
		bar.autoresizingMask = [.width, .minYMargin]
		box.addSubview(bar)
		pad.bar = bar
		pad.seek.pad = pad
		box.postsFrameChangedNotifications = true
		NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: box, queue: .main) { [weak pad] _ in
			pad?.fit()
		}
		scroll.contentView.postsBoundsChangedNotifications = true
		NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak pad] _ in
			pad?.tint()
			pad?.gutter?.needsDisplay = true
			pad?.scrolled()
		}
		pad.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: pad))
		NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak pad] event in
			if let pad, let window = pad.window {
				pad.probe(window.mouseLocationOutsideOfEventStream, event.modifierFlags)
			}
			return event
		}
		return (box, pad)
	}

	func wrap(_ on: Bool) {
		isHorizontallyResizable = !on
		textContainer?.widthTracksTextView = on
		textContainer?.containerSize = NSSize(width: on ? (enclosingScrollView?.contentSize.width ?? 400) : CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
		if on, let scroll = enclosingScrollView {
			setFrameSize(NSSize(width: scroll.contentSize.width, height: frame.height))
			autoresizingMask = [.width]
		} else {
			autoresizingMask = []
		}
	}

	func fit() {
		guard let gutter, let scroll = enclosingScrollView, let box = gutter.superview, let font else { return }
		let wide = (CGFloat(max(2, String(starts.count).count)) + 2.5) * ("0" as NSString).size(withAttributes: [.font: font]).width
		let shown = seek.open ? Seek.height : 0
		bar?.isHidden = !seek.open
		bar?.frame = NSRect(x: 0, y: box.bounds.height - shown, width: box.bounds.width, height: shown)
		gutter.frame = NSRect(x: 0, y: 0, width: wide, height: box.bounds.height - shown)
		scroll.frame = NSRect(x: wide, y: 0, width: max(0, box.bounds.width - wide), height: box.bounds.height - shown)
		if textContainer?.widthTracksTextView == true {
			setFrameSize(NSSize(width: scroll.contentSize.width, height: frame.height))
		}
		gutter.needsDisplay = true
	}

	func size(_ scale: Double) {
		let size = CGFloat(12 * scale)
		let family = "Liga Roboto Mono"
		let face = NSFontManager.shared.availableFontFamilies.contains(family) ? NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: family]), size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular) : NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
		let style = NSMutableParagraphStyle()
		style.lineHeightMultiple = 1.25
		style.tabStops = []
		style.defaultTabInterval = (" " as NSString).size(withAttributes: [.font: face]).width * 4
		font = face
		defaultParagraphStyle = style
		typingAttributes = [.font: face, .foregroundColor: Sheet.tone(0xbcbec4), .paragraphStyle: style]
		if let storage = textStorage {
			loading = true
			storage.setAttributes(typingAttributes, range: NSRange(location: 0, length: storage.length))
			loading = false
		}
		fit()
		tint()
	}

	func load(_ path: String, _ text: String) {
		loading = true
		self.path = path
		ext = (path as NSString).pathExtension.lowercased()
		if ext.isEmpty {
			ext = (path as NSString).lastPathComponent.lowercased()
		}
		traced = []
		flagged = [:]
		notes = []
		changes = []
		folds = []
		grown = []
		asked = []
		arrivals = []
		string = text
		textStorage?.setAttributes(typingAttributes, range: NSRange(location: 0, length: (text as NSString).length))
		undoManager?.removeAllActions()
		loading = false
		tree = nil
		layers = []
		blocks = nil
		parse()
		wrap(["md", "markdown", "mdx", "txt"].contains(ext))
		index()
		setSelectedRange(NSRange(location: 0, length: 0))
		scroll(.zero)
		if seek.open {
			seek.scan()
		}
		tint()
		moved()
	}

	func arrive(_ found: (arrival: Arrival, map: [Int?])?, _ held: [Arrival]) -> (first: Int, text: String)? {
		arrivals = found.map { change in held.compactMap { $0.moved(change.map) } + [change.arrival] } ?? held
		fading?.invalidate()
		fading = arrivals.isEmpty ? nil : Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in self?.fade() }
		needsDisplay = true
		gutter?.needsDisplay = true
		guard let found, let layout = layoutManager, let container = textContainer else { return nil }
		let length = (string as NSString).length
		let seen = visibleRect
		guard length > 0, seen.height > 0 else { return nil }
		let low = top()
		let high = line(layout.characterIndex(for: NSPoint(x: 1, y: max(0, seen.maxY - textContainerInset.height)), in: container, fractionOfDistanceBetweenInsertionPoints: nil)) + 1
		let summary = found.arrival.summary(starts.count)
		let shown = found.arrival.lines.union(found.arrival.gaps.map { min($0, starts.count) }).contains { $0 >= low && $0 <= high }
		return shown ? nil : (summary.first, summary.text)
	}

	func fade() {
		let now = Date()
		arrivals.removeAll { now.timeIntervalSince($0.born) >= Arrival.span }
		if arrivals.isEmpty {
			fading?.invalidate()
			fading = nil
		}
		setNeedsDisplay(visibleRect)
		gutter?.needsDisplay = true
	}

	func arrived(_ line: Int) -> (line: Double, gap: Double) {
		let now = Date()
		return (arrivals.filter { $0.lines.contains(line) }.map { $0.alpha(now) }.max() ?? 0, arrivals.filter { $0.gaps.contains(line) }.map { $0.alpha(now) }.max() ?? 0)
	}

	func band(_ line: Int) -> NSRect? {
		guard let layout = layoutManager, let container = textContainer else { return nil }
		let length = (string as NSString).length
		let row = span(line)
		let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: row.location, length: min(row.length + 1, max(0, length - row.location))), actualCharacterRange: nil)
		guard glyphs.length > 0 else { return nil }
		let box = layout.boundingRect(forGlyphRange: glyphs, in: container)
		return NSRect(x: 0, y: box.minY + textContainerInset.height, width: bounds.width, height: box.height)
	}

	func index() {
		let whole = string as NSString
		var found = [0]
		found.reserveCapacity(whole.length / 30)
		var at = 0
		while at < whole.length {
			let hit = whole.range(of: "\n", options: .literal, range: NSRange(location: at, length: whole.length - at))
			guard hit.location != NSNotFound else { break }
			at = hit.location + 1
			found.append(at)
		}
		let digits = String(starts.count).count
		starts = found
		if String(found.count).count != digits || gutter?.frame.width ?? 0 < 10 {
			fit()
		}
		gutter?.needsDisplay = true
	}

	func line(_ at: Int) -> Int {
		var low = 0
		var high = starts.count
		while low < high {
			let mid = (low + high) / 2
			if starts[mid] <= at {
				low = mid + 1
			} else {
				high = mid
			}
		}
		return max(0, low - 1)
	}

	func span(_ line: Int) -> NSRange {
		let n = min(max(1, line), starts.count) - 1
		let end = n + 1 < starts.count ? starts[n + 1] - 1 : (string as NSString).length
		return NSRange(location: starts[n], length: max(0, end - starts[n]))
	}

	func rows(_ range: NSRange) -> NSRange {
		(string as NSString).lineRange(for: range)
	}

	func trace(_ line: Int) -> String? {
		guard tracing else { return nil }
		var found: String?
		for entry in traced where line >= entry["from"] as? Int ?? 0 && line <= entry["to"] as? Int ?? 0 {
			let act = entry["act"] as? String ?? "read"
			if act == "wrote" { return act }
			if act == "edited" || found == nil { found = act }
		}
		return found
	}

	func tint() {
		guard let layout = layoutManager, let container = textContainer else { return }
		let whole = string as NSString
		guard whole.length > 0 else { return }
		let seen = layout.characterRange(forGlyphRange: layout.glyphRange(forBoundingRect: visibleRect, in: container), actualGlyphRange: nil)
		let range = whole.lineRange(for: seen)
		layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
		layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: range)
		let back = NSRange(location: max(0, range.location - 20000), length: range.location - max(0, range.location - 20000))
		let opened = whole.range(of: "/*", options: [.literal, .backwards], range: back)
		let closed = whole.range(of: "*/", options: [.literal, .backwards], range: back)
		var inside = opened.location != NSNotFound && (closed.location == NSNotFound || closed.location < opened.location)
		var at = range.location
		var passes: [(MutableTree, Query, NSRange)] = []
		let injected = layers.map { ($0.tree, $0.query, NSIntersectionRange($0.range, range)) }
		if Prose.exts.contains(ext) {
			Prose.tones(whole, range, regions()) { layout.addTemporaryAttribute(.foregroundColor, value: $1, forCharacterRange: $0) }
			passes = injected
			at = range.location + range.length
		} else if let tree, let found = Grammar.pair(ext) {
			passes = [(tree, found.1, range)] + injected
			at = range.location + range.length
		}
		for (layer, query, part) in passes where part.length > 0 {
			let cursor = query.execute(in: layer)
			cursor.setRange(part)
			for named in cursor.resolve(with: .init(string: string)).highlights() {
				let lit = NSIntersectionRange(named.range, part)
				if lit.length > 0, let color = Grammar.tone(named.nameComponents) {
					layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: lit)
				}
			}
		}
		while at < range.location + range.length {
			let row = whole.lineRange(for: NSRange(location: at, length: 0))
			if row.length < 4000 {
				inside = Sheet.tones(whole, row, ext, inside) { layout.addTemporaryAttribute(.foregroundColor, value: $1, forCharacterRange: $0) }
			}
			at = row.location + max(1, row.length)
		}
		for change in changes where !change.gone {
			let from = span(change.from)
			let to = span(change.to)
			let lit = NSIntersectionRange(NSRange(location: from.location, length: to.location + to.length - from.location + 1), range)
			if lit.length > 0 {
				layout.addTemporaryAttribute(.backgroundColor, value: Sheet.tone(shade, 0.12), forCharacterRange: lit)
			}
		}
		for (n, hit) in seek.ranges.enumerated() {
			if hit.location >= range.location + range.length { break }
			let lit = NSIntersectionRange(hit, range)
			if lit.length > 0 {
				layout.addTemporaryAttribute(.backgroundColor, value: NSColor(n == seek.at ? Ink.accent : Ink.warn).withAlphaComponent(n == seek.at ? 0.6 : 0.35), forCharacterRange: lit)
			}
		}
		pair()
	}

	func regions() -> [Prose.Region] {
		if let blocks {
			return blocks
		}
		let whole = string as NSString
		let found = Prose.scan(whole, NSRange(location: 0, length: whole.length), true)
		blocks = found
		return found
	}

	func parse() {
		parsing += 1
		let mine = parsing
		let text = string
		if Prose.exts.contains(ext), (text as NSString).length < 2000000 {
			tree = nil
			let jobs = Prose.fences(regions()).filter { $0.body.length > 0 }.compactMap { region in Grammar.pair(region.lang).map { (region, $0) } }
			guard !jobs.isEmpty else {
				layers = []
				return
			}
			DispatchQueue.global(qos: .userInitiated).async {
				let built = jobs.compactMap { region, pair -> (range: NSRange, tree: MutableTree, query: Query)? in
					let parser = Parser()
					guard (try? parser.setLanguage(pair.0)) != nil else { return nil }
					parser.includedRanges = [NamedRange(name: region.lang, range: region.body).tsRange]
					return parser.parse(text).map { (region.body, $0, pair.1) }
				}
				DispatchQueue.main.async {
					guard mine == self.parsing else { return }
					self.layers = built
					self.tint()
				}
			}
			return
		}
		guard (text as NSString).length < 2000000, let found = Grammar.pair(ext) else {
			tree = nil
			layers = []
			return
		}
		DispatchQueue.global(qos: .userInitiated).async {
			let parser = Parser()
			guard (try? parser.setLanguage(found.0)) != nil, let made = parser.parse(text) else { return }
			DispatchQueue.main.async {
				guard mine == self.parsing else { return }
				self.tree = made
				self.tint()
				var picked: [NSRange: (NamedRange, Int)] = [:]
				if let rules = found.2 {
					let context = Predicate.Context(string: text)
					for match in rules.execute(in: made).resolve(with: context) {
						guard let hit = match.injection(with: context.textProvider) else { continue }
						if let had = picked[hit.range], had.1 >= match.captures.count { continue }
						picked[hit.range] = (hit, match.captures.count)
					}
				}
				let jobs = picked.values.compactMap { hit, _ in Grammar.pair(hit.name).map { (hit, $0) } }
				guard !jobs.isEmpty else {
					self.layers = []
					return
				}
				DispatchQueue.global(qos: .userInitiated).async {
					let built = jobs.compactMap { hit, pair -> (range: NSRange, tree: MutableTree, query: Query)? in
						let parser = Parser()
						guard (try? parser.setLanguage(pair.0)) != nil else { return nil }
						parser.includedRanges = [hit.tsRange]
						return parser.parse(text).map { (hit.range, $0, pair.1) }
					}
					DispatchQueue.main.async {
						guard mine == self.parsing else { return }
						self.layers = built
						self.tint()
					}
				}
			}
		}
	}

	func pair() {
		guard let layout = layoutManager else { return }
		let whole = string as NSString
		let at = selectedRange().location
		let opens: [unichar] = [40, 91, 123]
		let closes: [unichar] = [41, 93, 125]
		for spot in [at - 1, at] where spot >= 0 && spot < whole.length && selectedRange().length == 0 {
			let c = whole.character(at: spot)
			guard let kind = opens.firstIndex(of: c) ?? closes.firstIndex(of: c) else { continue }
			let forward = opens.contains(c)
			var depth = 0
			var seek = spot
			var steps = 0
			while seek >= 0, seek < whole.length, steps < 20000 {
				let d = whole.character(at: seek)
				if d == opens[kind] { depth += forward ? 1 : -1 }
				if d == closes[kind] { depth += forward ? -1 : 1 }
				if depth == 0 {
					for hit in [spot, seek] {
						layout.addTemporaryAttribute(.backgroundColor, value: NSColor.white.withAlphaComponent(0.18), forCharacterRange: NSRange(location: hit, length: 1))
					}
					return
				}
				seek += forward ? 1 : -1
				steps += 1
			}
			return
		}
	}

	func mark(_ list: [[String: Any]]) {
		guard let layout = layoutManager else { return }
		let whole = string as NSString
		let all = NSRange(location: 0, length: whole.length)
		layout.removeTemporaryAttribute(.underlineStyle, forCharacterRange: all)
		layout.removeTemporaryAttribute(.underlineColor, forCharacterRange: all)
		flagged = [:]
		notes = []
		for entry in list.prefix(2000) {
			let line = entry["line"] as? Int ?? 1
			let last = entry["endLine"] as? Int ?? line
			let grave = entry["severity"] as? String != "warning"
			let from = span(line)
			let to = span(last)
			let start = min(from.location + from.length, from.location + max(0, (entry["column"] as? Int ?? 1) - 1))
			let end = max(start + 1, min(to.location + to.length, to.location + max(0, (entry["endColumn"] as? Int ?? 1) - 1)))
			let range = NSRange(location: start, length: min(whole.length, end) - start)
			guard range.length > 0 else { continue }
			layout.addTemporaryAttributes([.underlineStyle: NSUnderlineStyle.thick.rawValue, .underlineColor: Sheet.tone(grave ? 0xf75464 : 0xe8bf6a)], forCharacterRange: range)
			flagged[line] = grave || flagged[line] == true
			notes.append((range, entry["message"] as? String ?? ""))
		}
		gutter?.needsDisplay = true
	}

	func show(_ line: Int, _ end: Int) {
		let first = span(line)
		let range = end > line ? NSRange(location: first.location, length: span(end).location + span(end).length - first.location) : NSRange(location: first.location, length: 0)
		setSelectedRange(range)
		if let scroll = enclosingScrollView, let layout = layoutManager, let container = textContainer {
			let box = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: NSRange(location: first.location, length: 0), actualCharacterRange: nil), in: container)
			scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, box.midY - scroll.contentSize.height / 2)))
			scroll.reflectScrolledClipView(scroll.contentView)
		}
		window?.makeFirstResponder(self)
	}

	func spot() -> (line: Int, end: Int, text: String, column: Int) {
		let range = selectedRange()
		let first = line(range.location)
		let last = line(max(range.location, range.location + range.length - (range.length > 0 ? 1 : 0)))
		let whole = (string as NSString).length
		let from = min(starts[first], whole)
		let to = span(last + 1)
		return (first + 1, last + 1, (string as NSString).substring(with: NSRange(location: from, length: max(0, min(to.location + to.length, whole) - from))), range.location - from + 1)
	}

	func put(_ range: NSRange, _ text: String, _ select: NSRange? = nil) {
		guard shouldChangeText(in: range, replacementString: text) else { return }
		textStorage?.replaceCharacters(in: range, with: text)
		didChangeText()
		if let select {
			setSelectedRange(select)
		}
	}

	func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int) {
		guard mask.contains(.editedCharacters), !loading else { return }
		let start = range.location
		asked = asked.compactMap { held in
			if held.location + held.length <= start { return held }
			if held.location >= start + range.length - delta { return NSRange(location: held.location + delta, length: held.length) }
			return held.length + delta > 0 ? NSRange(location: min(held.location, start), length: held.length + delta) : nil
		}
		folds = folds.compactMap { fold in
			if fold.location + fold.length <= start { return fold }
			if fold.location >= start + range.length - delta { return NSRange(location: fold.location + delta, length: fold.length) }
			return nil
		}
	}

	func layoutManager(_ layout: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>, properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>, font: NSFont, forGlyphRange range: NSRange) -> Int {
		guard !folds.isEmpty else { return 0 }
		var changed = false
		var own = Array(UnsafeBufferPointer(start: properties, count: range.length))
		for n in 0..<range.length where folds.contains(where: { NSLocationInRange(characterIndexes[n], $0) }) {
			own[n] = .null
			changed = true
		}
		guard changed else { return 0 }
		layout.setGlyphs(glyphs, properties: own, characterIndexes: characterIndexes, font: font, forGlyphRange: range)
		return range.length
	}

	func fold(_ line: Int, _ shut: Bool?) {
		guard let layout = layoutManager else { return }
		let whole = string as NSString
		let head = span(line)
		if let at = folds.firstIndex(where: { $0.location == head.location + head.length }) {
			guard shut != true else { return }
			let range = folds.remove(at: at)
			layout.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
			layout.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
		} else if shut != false {
			func dent(_ n: Int) -> Int? {
				let text = whole.substring(with: span(n))
				return text.contains { $0 != " " && $0 != "\t" } ? text.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } : nil
			}
			guard let own = dent(line) else { return }
			var last = line
			var n = line + 1
			while n <= starts.count {
				if let deep = dent(n) {
					if deep <= own { break }
					last = n
				}
				n += 1
			}
			guard last > line else { return }
			let end = span(last)
			let range = NSRange(location: head.location + head.length, length: end.location + end.length - head.location - head.length)
			folds.append(range)
			if NSIntersectionRange(selectedRange(), range).length > 0 || NSLocationInRange(selectedRange().location, range) {
				setSelectedRange(NSRange(location: range.location, length: 0))
			}
			layout.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
			layout.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
		}
		gutter?.needsDisplay = true
		tint()
	}

	func foldAll(_ shut: Bool) {
		if shut {
			var n = 1
			while n <= starts.count {
				fold(n, true)
				if let made = folds.last, line(made.location) + 1 == n {
					n = line(made.location + made.length) + 2
				} else {
					n += 1
				}
			}
		} else {
			let all = folds
			folds = []
			for range in all {
				layoutManager?.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
				layoutManager?.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
			}
			gutter?.needsDisplay = true
		}
	}

	override func didChangeText() {
		super.didChangeText()
		guard !loading else { return }
		grown = []
		blocks = nil
		index()
		if seek.open {
			seek.scan()
		}
		tint()
		settling?.cancel()
		let work = DispatchWorkItem { [weak self] in
			guard let self else { return }
			self.edited(self.string)
		}
		settling = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
		parse()
	}

	override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
		super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
		if !loading, !stillSelecting {
			tint()
			moved()
		}
	}

	override func insertNewline(_ sender: Any?) {
		let whole = string as NSString
		let row = whole.lineRange(for: NSRange(location: selectedRange().location, length: 0))
		let lead = whole.substring(with: row).prefix { $0 == " " || $0 == "\t" }
		super.insertNewline(sender)
		if !lead.isEmpty {
			insertText(String(lead), replacementRange: selectedRange())
		}
	}

	override func insertTab(_ sender: Any?) {
		insertText(["go", "swift", "mk", "makefile", "justfile"].contains(ext) ? "\t" : "    ", replacementRange: selectedRange())
	}

	override func insertText(_ string: Any, replacementRange: NSRange) {
		if let typed = string as? String, spread(typed, false) {
			return
		}
		super.insertText(string, replacementRange: replacementRange)
		guard let typed = string as? String, typed.count == 1, let c = typed.unicodeScalars.first else { return }
		offering?.cancel()
		if typed == "." {
			complete(nil)
		} else if CharacterSet.alphanumerics.contains(c) || typed == "_" {
			let at = selectedRange().location
			let whole = self.string as NSString
			var from = at
			while from > 0, let s = UnicodeScalar(whole.character(at: from - 1)), CharacterSet.alphanumerics.contains(s) || s == "_" { from -= 1 }
			guard at - from >= 2 else { return }
			let work = DispatchWorkItem { [weak self] in self?.complete(nil) }
			offering = work
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
		}
	}

	override func complete(_ sender: Any?) {
		let at = selectedRange().location
		let row = line(at)
		ask("textDocument/completion", string, row, at - starts[row], nil) { [weak self] reply in
			guard let self else { return }
			let items = (reply as? [String: Any])?["items"] as? [[String: Any]] ?? reply as? [[String: Any]] ?? []
			self.offered = items.prefix(400).compactMap { ($0["insertText"] as? String) ?? ($0["label"] as? String) }
			guard !self.offered.isEmpty, self.selectedRange().location == at else { return }
			self.offer(sender)
		}
	}

	func offer(_ sender: Any?) {
		super.complete(sender)
	}

	override func completions(forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String]? {
		let typed = (string as NSString).substring(with: charRange).lowercased()
		index.pointee = -1
		return offered.filter { typed.isEmpty || ($0.lowercased().hasPrefix(typed) && $0.lowercased() != typed) }
	}

	func subject(_ at: Int) -> (range: NSRange, name: String, specifier: String, qualifier: String)? {
		let whole = string as NSString
		let found = tokens(at)
		guard let first = found.first else { return nil }
		let before = first.range.location - 1
		let after = first.range.location + first.range.length
		if before >= 0, after < whole.length, [34, 39, 96].contains(whole.character(at: before)), whole.character(at: before) == whole.character(at: after) {
			let row = whole.lineRange(for: first.range).location
			let opens = (row..<before).filter { whole.character(at: $0) == whole.character(at: before) }.count
			if opens % 2 == 0 {
				return (first.range, "", first.name, "")
			}
		}
		guard let word = found.last, word.name.range(of: "^[A-Za-z_$][\\w$]*$", options: .regularExpression) != nil else { return nil }
		var qualifier = ""
		let dot = word.range.location - 1
		if dot > 0, whole.character(at: dot) == 46 {
			var start = dot
			while start > 0, let s = UnicodeScalar(whole.character(at: start - 1)), CharacterSet.alphanumerics.contains(s) || s == "_" || s == "$" { start -= 1 }
			qualifier = whole.substring(with: NSRange(location: start, length: dot - start))
		}
		return (word.range, word.name, "", qualifier)
	}

	func character(at point: NSPoint) -> Int? {
		guard let layout = layoutManager, let container = textContainer else { return nil }
		let spot = NSPoint(x: point.x - textContainerInset.width, y: point.y - textContainerInset.height)
		var part: CGFloat = 0
		let at = layout.characterIndex(for: spot, in: container, fractionOfDistanceBetweenInsertionPoints: &part)
		guard at < (string as NSString).length, layout.boundingRect(forGlyphRange: NSRange(location: layout.glyphIndexForCharacter(at: at), length: 1), in: container).insetBy(dx: -2, dy: 0).contains(spot) else { return nil }
		return at
	}

	func tokens(_ at: Int) -> [(name: String, range: NSRange)] {
		let whole = string as NSString
		guard at < whole.length else { return [] }
		let row = whole.lineRange(for: NSRange(location: at, length: 0))
		let end = row.location + row.length
		let wide = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_$./~@-:"))
		let narrow = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_$"))
		func run(_ allowed: CharacterSet) -> NSRange? {
			func has(_ at: Int) -> Bool { UnicodeScalar(whole.character(at: at)).map { allowed.contains($0) } ?? false }
			guard has(at) else { return nil }
			var from = at
			var to = at
			while from > row.location, has(from - 1) { from -= 1 }
			while to < end, has(to) { to += 1 }
			return NSRange(location: from, length: to - from)
		}
		var found: [(name: String, range: NSRange)] = []
		var left = at - 1
		while left >= row.location, ![34, 39, 96].contains(whole.character(at: left)) { left -= 1 }
		if left >= row.location {
			var right = at
			while right < end, whole.character(at: right) != whole.character(at: left) { right += 1 }
			if right < end, right - left > 1, right - left < 200 {
				let inner = NSRange(location: left + 1, length: right - left - 1)
				found.append((whole.substring(with: inner), inner))
			}
		}
		for allowed in [wide, narrow] {
			if let range = run(allowed) {
				let name = whole.substring(with: range).trimmingCharacters(in: CharacterSet(charactersIn: ".:"))
				if name.count > 1, !found.contains(where: { $0.name == name }) {
					found.append((name, range))
				}
			}
		}
		return found
	}

	func locate(_ at: Int, _ done: @escaping ([Place]) -> Void) {
		let row = line(at)
		let word = subject(at)
		let mentions = tokens(at).map { $0.name }
		let text = string
		ask("textDocument/definition", text, row, at - starts[row], nil) { [weak self] reply in
			guard let self, let model = self.model else {
				done([])
				return
			}
			let served = ((reply as? [[String: Any]]) ?? (reply as? [String: Any]).map { [$0] } ?? []).compactMap { entry -> Place? in
				guard let uri = entry["targetUri"] as? String ?? entry["uri"] as? String, let url = URL(string: uri) else { return nil }
				let range = entry["targetSelectionRange"] as? [String: Any] ?? entry["range"] as? [String: Any]
				return Place(path: url.path, line: (((range?["start"] as? [String: Any])?["line"] as? Int) ?? 0) + 1, kind: "file", signature: "")
			}
			model.define(served, word?.name ?? "", word?.qualifier ?? "", word?.specifier ?? "", self.path, row + 1, text) { found in
				if !found.isEmpty {
					done(found)
					return
				}
				model.place(mentions, model.base, (self.path as NSString).deletingLastPathComponent) { done($0.map { [$0] } ?? []) }
			}
		}
	}

	func follow(_ found: [Place], _ name: String, _ point: NSPoint) {
		guard let model else { return }
		switch found.count {
		case 0:
			model.status = "no definition found for " + name
		case 1:
			model.reach(found[0])
		default:
			let menu = NSMenu()
			for place in found.prefix(20) {
				let item = menu.addItem(withTitle: model.short(place.path) + (place.line.map { ":\($0)" } ?? "") + (place.kind == "file" ? "" : "  " + place.kind), action: #selector(picked(_:)), keyEquivalent: "")
				item.target = self
				item.representedObject = place
				item.toolTip = place.described(model.short)
			}
			menu.popUp(positioning: nil, at: point, in: self)
		}
	}

	@objc func picked(_ sender: NSMenuItem) {
		if let place = sender.representedObject as? Place {
			model?.reach(place)
		}
	}

	func declare(_ at: Int) {
		guard let layout = layoutManager, let container = textContainer else { return }
		let box = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: NSRange(location: min(at, max(0, (string as NSString).length - 1)), length: 0), actualCharacterRange: nil), in: container)
		let point = NSPoint(x: box.minX + textContainerInset.width, y: box.maxY + textContainerInset.height)
		let name = subject(at).map { $0.specifier.isEmpty ? $0.name : $0.specifier } ?? tokens(at).first?.name ?? ""
		locate(at) { [weak self] found in
			self?.follow(found, name, point)
		}
	}

	func unreach() {
		probing?.cancel()
		probed = -1
		if target != nil {
			target = nil
			needsDisplay = true
		}
		if pointing {
			pointing = false
			NSCursor.pop()
		}
	}

	func probe(_ location: NSPoint, _ flags: NSEvent.ModifierFlags) {
		guard !flags.intersection([.command, .control]).isEmpty, window?.contentView?.hitTest(location)?.isDescendant(of: self) == true, let at = character(at: convert(location, from: nil)) else {
			unreach()
			return
		}
		if let target, NSLocationInRange(at, target.range) {
			return
		}
		unreach()
		guard let range = subject(at)?.range ?? tokens(at).first?.range else { return }
		probed = at
		let work = DispatchWorkItem { [weak self] in
			self?.locate(at) { found in
				guard let self, self.probed == at, !found.isEmpty, !NSEvent.modifierFlags.intersection([.command, .control]).isEmpty else { return }
				self.target = (range, found)
				self.needsDisplay = true
				if !self.pointing {
					self.pointing = true
					NSCursor.pointingHand.push()
				}
			}
		}
		probing = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
	}

	override func mouseMoved(with event: NSEvent) {
		super.mouseMoved(with: event)
		probe(event.locationInWindow, event.modifierFlags)
		hovering?.cancel()
		Tips.shared.hide()
		glanced += 1
		let mine = glanced
		guard window?.contentView?.hitTest(event.locationInWindow)?.isDescendant(of: self) == true else { return }
		let point = convert(event.locationInWindow, from: nil)
		let work = DispatchWorkItem { [weak self] in
			guard let self, mine == self.glanced, Date().timeIntervalSince(self.typed) > 1, let at = self.character(at: point) else { return }
			if let note = self.notes.first(where: { NSLocationInRange(at, $0.0) }) {
				Tips.shared.show(note.1)
				return
			}
			guard self.selectedRange().length == 0, !self.tokens(at).isEmpty, let model = self.model else { return }
			let row = self.line(at)
			self.ask("textDocument/hover", self.string, row, at - self.starts[row], nil) { reply in
				guard mine == self.glanced else { return }
				let said = Pad.hovered(reply)
				self.locate(at) { found in
					guard mine == self.glanced else { return }
					let text = [found.first?.described(model.short, said.head, said.doc) ?? [said.head, said.doc].filter { !$0.isEmpty }.joined(separator: "\n"), found.count > 1 ? "+\(found.count - 1) more" : ""].filter { !$0.isEmpty }.joined(separator: "\n")
					if !text.isEmpty {
						Tips.shared.show(text, image: found.first?.image == true ? found.first?.path ?? "" : "")
					}
				}
			}
		}
		hovering = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
	}

	static func hovered(_ reply: Any?) -> (head: String, doc: String) {
		let contents = (reply as? [String: Any])?["contents"]
		let text = contents as? String ?? (contents as? [String: Any])?["value"] as? String ?? (contents as? [Any])?.compactMap { $0 as? String ?? ($0 as? [String: Any])?["value"] as? String }.joined(separator: "\n") ?? ""
		var code: [String] = []
		var prose: [String] = []
		var fenced = false
		for row in text.split(separator: "\n", omittingEmptySubsequences: false) {
			let line = row.trimmingCharacters(in: .whitespaces)
			if line.hasPrefix("```") {
				fenced.toggle()
			} else if !line.isEmpty, line != "---" {
				if fenced { code.append(line) } else { prose.append(line) }
			}
		}
		if code.isEmpty {
			code = Array(prose.prefix(1))
			prose = Array(prose.dropFirst())
		}
		return (String(code.first?.prefix(200) ?? ""), String(prose.first?.prefix(200) ?? ""))
	}

	func tidy(_ done: @escaping (Bool) -> Void) {
		let before = string
		let whole = before as NSString
		ask("textDocument/formatting", before, 0, 0, ["tabSize": 4, "insertSpaces": !before.prefix(4000).contains("\t")]) { [weak self] reply in
			guard let self, let edits = reply as? [[String: Any]], !edits.isEmpty, self.string == before, let storage = self.textStorage else {
				done(false)
				return
			}
			func offset(_ point: [String: Any]?) -> Int {
				let row = min(point?["line"] as? Int ?? 0, self.starts.count - 1)
				return min(whole.length, self.starts[row] + (point?["character"] as? Int ?? 0))
			}
			let sorted = edits.compactMap { edit -> (NSRange, String)? in
				guard let range = edit["range"] as? [String: Any], let text = edit["newText"] as? String else { return nil }
				let from = offset(range["start"] as? [String: Any])
				return (NSRange(location: from, length: max(0, offset(range["end"] as? [String: Any]) - from)), text)
			}.sorted { $0.0.location > $1.0.location }
			guard self.shouldChangeText(in: NSRange(location: 0, length: whole.length), replacementString: nil) else {
				done(false)
				return
			}
			storage.beginEditing()
			for (range, text) in sorted {
				storage.replaceCharacters(in: range, with: text)
			}
			storage.endEditing()
			self.didChangeText()
			done(true)
		}
	}

	@objc func settled(_ sender: NSMenuItem) {
		resolve(sender.tag / 2, sender.tag % 2 == 1)
	}

	func grow() {
		let whole = string as NSString
		let range = selectedRange()
		var next = selectionRange(forProposedRange: range, granularity: .selectByWord)
		if next.length <= range.length {
			var depth = 0
			var from = range.location - 1
			next = NSRange(location: 0, length: whole.length)
			while from >= 0, range.location - from < 100000 {
				let c = whole.character(at: from)
				if c == 41 || c == 93 || c == 125 { depth += 1 }
				if c == 40 || c == 91 || c == 123 {
					if depth == 0 {
						var to = range.location + range.length
						var deep = 0
						while to < whole.length {
							let d = whole.character(at: to)
							if d == 40 || d == 91 || d == 123 { deep += 1 }
							if d == 41 || d == 93 || d == 125 {
								if deep == 0 { break }
								deep -= 1
							}
							to += 1
						}
						let inner = NSRange(location: from + 1, length: max(0, to - from - 1))
						next = inner.length > range.length ? inner : NSRange(location: from, length: min(whole.length, to + 1) - from)
						break
					}
					depth -= 1
				}
				from -= 1
			}
		}
		guard next.length > range.length else { return }
		let kept = grown + [range]
		setSelectedRange(next)
		grown = kept
	}

	func shrink() {
		guard let last = grown.popLast() else { return }
		let kept = grown
		setSelectedRange(last)
		grown = kept
	}

	func toggle() {
		let whole = string as NSString
		let block = rows(selectedRange())
		let mark = Sheet.hashed.contains(ext) || ["py", "rb", "toml", "yaml", "yml"].contains(ext) ? "#" : ext == "sql" || ext == "lua" ? "--" : "//"
		let lines = whole.substring(with: block).components(separatedBy: "\n")
		let live = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
		let on = !live.isEmpty && live.allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix(mark) }
		let out = lines.map { text -> String in
			guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return text }
			let lead = String(text.prefix { $0 == " " || $0 == "\t" })
			let rest = String(text.dropFirst(lead.count))
			if on {
				let cut = rest.dropFirst(mark.count)
				return lead + (cut.hasPrefix(" ") ? String(cut.dropFirst()) : String(cut))
			}
			return lead + mark + " " + rest
		}.joined(separator: "\n")
		put(block, out, NSRange(location: block.location, length: (out as NSString).length - (out.hasSuffix("\n") ? 1 : 0)))
	}

	func shift(_ down: Bool) {
		let whole = string as NSString
		let block = rows(selectedRange())
		let chosen = selectedRange()
		if down {
			guard block.location + block.length < whole.length else { return }
			let next = whole.lineRange(for: NSRange(location: block.location + block.length, length: 0))
			var moving = whole.substring(with: block)
			var other = whole.substring(with: next)
			if !other.hasSuffix("\n") {
				other += "\n"
				moving = String(moving.dropLast())
			}
			put(NSRange(location: block.location, length: block.length + next.length), other + moving, NSRange(location: chosen.location + (other as NSString).length, length: chosen.length))
		} else {
			guard block.location > 0 else { return }
			let before = whole.lineRange(for: NSRange(location: block.location - 1, length: 0))
			var moving = whole.substring(with: block)
			var other = whole.substring(with: before)
			if !moving.hasSuffix("\n") {
				moving += "\n"
				other = String(other.dropLast())
			}
			put(NSRange(location: before.location, length: before.length + block.length), moving + other, NSRange(location: chosen.location - before.length, length: chosen.length))
		}
	}

	func more(_ all: Bool) {
		let whole = string as NSString
		var ranges = selectedRanges.map { $0.rangeValue }
		if ranges.count == 1, ranges[0].length == 0 {
			setSelectedRange(selectionRange(forProposedRange: ranges[0], granularity: .selectByWord))
			return
		}
		guard let first = ranges.first, first.length > 0 else { return }
		let word = whole.substring(with: first)
		var from = all ? 0 : (ranges.last.map { $0.location + $0.length } ?? 0)
		while from < whole.length {
			let hit = whole.range(of: word, options: .literal, range: NSRange(location: from, length: whole.length - from))
			guard hit.location != NSNotFound else { break }
			if !ranges.contains(where: { NSEqualRanges($0, hit) }) {
				ranges.append(hit)
				if !all { break }
			}
			from = hit.location + hit.length
		}
		setSelectedRanges(ranges.sorted { $0.location < $1.location }.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: false)
		if let last = ranges.last, !all {
			scrollRangeToVisible(last)
		}
	}

	override func mouseDown(with event: NSEvent) {
		let held = event.modifierFlags.intersection([.command, .shift, .option, .control])
		let point = convert(event.locationInWindow, from: nil)
		hovering?.cancel()
		Tips.shared.hide()
		if held == .command || held == .control, let at = character(at: point), let word = tokens(at).first {
			let name = subject(at).map { $0.specifier.isEmpty ? $0.name : $0.specifier } ?? word.name
			if let target, NSLocationInRange(at, target.range) {
				follow(target.places, name, point)
			} else {
				locate(at) { [weak self] found in
					self?.follow(found, name, point)
				}
			}
			return
		}
		if held == .command, isEditable {
			let at = characterIndexForInsertion(at: point)
			if selectedRange().length == 0, at != selectedRange().location, !carets.contains(at) {
				carets.append(at)
				needsDisplay = true
			}
			return
		}
		carets = []
		super.mouseDown(with: event)
	}

	func spread(_ text: String, _ back: Bool) -> Bool {
		guard !carets.isEmpty, selectedRange().length == 0, let storage = textStorage else { return false }
		let own = selectedRange().location
		let points = Array(Set(carets + [own])).sorted().filter { !back || $0 > 0 }
		let ranges = points.map { back ? NSRange(location: $0 - 1, length: 1) : NSRange(location: $0, length: 0) }
		guard !ranges.isEmpty, shouldChangeText(inRanges: ranges.map { NSValue(range: $0) }, replacementStrings: ranges.map { _ in text }) else { return true }
		storage.beginEditing()
		for range in ranges.reversed() {
			storage.replaceCharacters(in: range, with: text)
		}
		storage.endEditing()
		let step = back ? -1 : (text as NSString).length
		let moved = points.enumerated().map { $1 + step * ($0 + 1) }
		let kept = points.firstIndex(of: own).map { moved[$0] } ?? moved[0]
		didChangeText()
		setSelectedRange(NSRange(location: kept, length: 0))
		carets = moved.filter { $0 != kept }
		needsDisplay = true
		return true
	}

	override func deleteBackward(_ sender: Any?) {
		if !spread("", true) {
			super.deleteBackward(sender)
		}
	}

	override func draw(_ dirtyRect: NSRect) {
		super.draw(dirtyRect)
		guard let layout = layoutManager, let container = textContainer else { return }
		let whole = string as NSString
		if !arrivals.isEmpty, whole.length > 0 {
			let seen = visibleRect
			let low = line(layout.characterIndex(for: NSPoint(x: 1, y: max(0, seen.minY - textContainerInset.height)), in: container, fractionOfDistanceBetweenInsertionPoints: nil)) + 1
			let high = line(layout.characterIndex(for: NSPoint(x: 1, y: max(0, seen.maxY - textContainerInset.height)), in: container, fractionOfDistanceBetweenInsertionPoints: nil)) + 2
			for n in low...max(low, high) {
				let fresh = arrived(n)
				if fresh.line > 0, let strip = band(n) {
					NSColor(Ink.good).withAlphaComponent(0.2 * fresh.line).setFill()
					NSRect(x: seen.minX, y: strip.minY, width: seen.width, height: strip.height).fill()
				}
				if fresh.gap > 0 {
					let edge = n <= starts.count ? band(n)?.minY : band(starts.count)?.maxY
					if let edge {
						NSColor(Ink.bad).withAlphaComponent(0.9 * fresh.gap).setFill()
						NSRect(x: seen.minX, y: edge - 1, width: seen.width, height: 2).fill()
					}
				}
			}
		}
		if let target, NSMaxRange(target.range) <= whole.length {
			let box = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: target.range, actualCharacterRange: nil), in: container)
			NSColor(Ink.info).setFill()
			NSRect(x: box.minX + textContainerInset.width, y: box.maxY + textContainerInset.height - 2, width: box.width, height: 1).fill()
		}
		for held in asked where held.location + held.length <= whole.length {
			let box = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: whole.lineRange(for: held), actualCharacterRange: nil), in: container)
			let frame = NSRect(x: textContainerInset.width + 1, y: box.minY + textContainerInset.height, width: max(40, min(box.width, visibleRect.width - textContainerInset.width * 2 - 4)), height: box.height).offsetBy(dx: visibleRect.minX, dy: 0)
			let path = NSBezierPath(roundedRect: frame.insetBy(dx: 0, dy: 0.5), xRadius: 6, yRadius: 6)
			path.setLineDash([4, 3], count: 2, phase: 0)
			path.lineWidth = 1.2
			Sheet.tone(0xef8221, 0.9).setStroke()
			path.stroke()
		}
		guard !carets.isEmpty else { return }
		NSColor.white.setFill()
		let size = (string as NSString).length
		for at in carets where at <= size {
			let glyph = layout.glyphIndexForCharacter(at: min(at, max(0, size - 1)))
			var box = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: size == 0 ? 0 : 1), in: container)
			if at == size, size > 0 {
				box.origin.x = box.maxX
			}
			NSRect(x: box.minX + textContainerInset.width, y: box.minY + textContainerInset.height, width: 1.5, height: box.height).fill()
		}
	}

	func top() -> Int {
		guard let layout = layoutManager, let container = textContainer else { return 1 }
		return line(layout.characterIndex(for: NSPoint(x: 1, y: max(0, visibleRect.minY - textContainerInset.height + 2)), in: container, fractionOfDistanceBetweenInsertionPoints: nil)) + 1
	}

	func rise(_ line: Int) {
		guard let scroll = enclosingScrollView, let layout = layoutManager, let container = textContainer else { return }
		let box = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: NSRange(location: span(line).location, length: 0), actualCharacterRange: nil), in: container)
		scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX, y: max(0, box.minY)))
		scroll.reflectScrolledClipView(scroll.contentView)
	}

	override func becomeFirstResponder() -> Bool {
		let taken = super.becomeFirstResponder()
		if taken {
			focused()
		}
		return taken
	}

	override func menu(for event: NSEvent) -> NSMenu? {
		let menu = NSMenu()
		build(menu)
		return menu
	}

	override func keyDown(with event: NSEvent) {
		let held = event.modifierFlags.intersection([.command, .control, .option, .shift])
		let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
		let code = event.keyCode
		typed = Date()
		hovering?.cancel()
		Tips.shared.hide()
		let whole = string as NSString
		let range = selectedRange()
		let row = rows(range)
		switch (held, key, code) {
		case ([.command], "d", _):
			let text = whole.substring(with: row)
			put(NSRange(location: row.location + row.length, length: 0), text.hasSuffix("\n") ? text : "\n" + text, NSRange(location: range.location + (text as NSString).length + (text.hasSuffix("\n") ? 0 : 1), length: range.length))
		case ([.command], "y", _), ([.command], _, 51):
			put(row, "", NSRange(location: min(row.location, whole.length - row.length), length: 0))
		case ([.option, .shift], _, 126), ([.command, .shift], _, 126):
			shift(false)
		case ([.option, .shift], _, 125), ([.command, .shift], _, 125):
			shift(true)
		case ([.option], _, 126):
			grow()
		case ([.option], _, 125):
			shrink()
		case ([.command], "/", _):
			toggle()
		case ([.command, .option], "/", _):
			let text = whole.substring(with: range)
			let on = text.hasPrefix("/*") && text.hasSuffix("*/") && text.count >= 4
			let out = on ? String(text.dropFirst(2).dropLast(2)) : "/*" + text + "*/"
			put(range, out, NSRange(location: range.location, length: (out as NSString).length))
		case ([.shift], _, 36):
			let end = span(line(range.location + range.length) + 1)
			let lead = whole.substring(with: end).prefix { $0 == " " || $0 == "\t" }
			put(NSRange(location: end.location + end.length, length: 0), "\n" + lead, NSRange(location: end.location + end.length + 1 + lead.count, length: 0))
		case ([.command, .option], _, 36):
			let head = span(line(range.location) + 1)
			let lead = whole.substring(with: head).prefix { $0 == " " || $0 == "\t" }
			put(NSRange(location: head.location, length: 0), lead + "\n", NSRange(location: head.location + lead.count, length: 0))
		case ([.command], _, 36):
			put(range, "\n", NSRange(location: range.location, length: 0))
		case ([.control, .shift], "j", _):
			let first = span(line(range.location) + 1)
			let last = span(max(line(range.location) + 2, line(range.location + range.length) + 1))
			guard last.location > first.location else { return }
			let all = NSRange(location: first.location, length: last.location + last.length - first.location)
			let parts = whole.substring(with: all).components(separatedBy: "\n")
			let joined = parts.enumerated().map { $0 == 0 ? $1.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) : $1.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
			put(all, joined, NSRange(location: first.location + (parts[0].replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) as NSString).length, length: 0))
		case ([.command, .shift], "u", _):
			let word = range.length > 0 ? range : selectionRange(forProposedRange: range, granularity: .selectByWord)
			let text = whole.substring(with: word)
			put(word, text == text.uppercased() ? text.lowercased() : text.uppercased(), range)
		case ([.control, .option], "i", _):
			let lines = whole.substring(with: row).components(separatedBy: "\n")
			let above = row.location > 0 ? whole.substring(with: whole.lineRange(for: NSRange(location: row.location - 1, length: 0))) : ""
			var lead = String(above.prefix { $0 == " " || $0 == "\t" })
			if above.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("{") || above.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(":") {
				lead += lead.contains("\t") || ["go", "swift"].contains(ext) ? "\t" : "    "
			}
			let out = lines.map { $0.trimmingCharacters(in: .whitespaces).isEmpty ? $0 : lead + $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
			put(row, out, NSRange(location: row.location, length: 0))
		case ([.command, .option], "l", _):
			tidied()
		case ([], _, 53) where seek.open:
			seek.close()
		case ([.command], "r", _):
			seek.show(true)
		case ([], _, 99):
			seek.step(true)
		case ([.shift], _, 99):
			seek.step(false)
		case ([.control], "g", _):
			more(false)
		case ([.control, .command], "g", _):
			more(true)
		case ([.control], "-", _):
			fold(line(range.location) + 1, true)
		case ([.control], "=", _):
			fold(line(range.location) + 1, false)
		case ([.control, .shift], "-", _), ([.control, .shift], "_", _):
			foldAll(true)
		case ([.control, .shift], "=", _), ([.control, .shift], "+", _):
			foldAll(false)
		default:
			if !carets.isEmpty, (code >= 123 && code <= 126) || code == 53 {
				carets = []
				needsDisplay = true
			}
			super.keyDown(with: event)
		}
	}
}

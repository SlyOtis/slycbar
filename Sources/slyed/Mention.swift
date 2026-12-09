import AppKit
import SwiftUI

extension NSAttributedString.Key {
	static let mention = NSAttributedString.Key("slyed.mention")
}

struct Place {
	static let images: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "svg"]
	static let suffixes = ["swift", "ts", "tsx", "js", "jsx", "mjs", "vue", "svelte", "go", "rs", "py", "json"]
	let path: String
	let line: Int?
	let kind: String
	let signature: String

	var image: Bool { Place.images.contains((path as NSString).pathExtension.lowercased()) }

	static func resolve(_ mention: String, _ base: String, _ near: String, _ get: (String, String, Int) -> [String], _ getSymbols: (String, String, Int) -> [[String]]) -> Place? {
		let text = mention.trimmingCharacters(in: CharacterSet(charactersIn: " \t`\"'(),;"))
		guard !text.isEmpty, text.count < 240 else { return nil }
		var name = text
		var line: Int?
		if let found = text.firstMatch(of: #/^(.+?):(\d+)(?::\d+)?(?:-\d+)?$/#) {
			name = String(found.1)
			line = Int(found.2)
		}
		func file(_ path: String) -> Bool {
			var folder: ObjCBool = false
			return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && !folder.boolValue
		}
		func spot(_ path: String) -> Place {
			Place(path: path, line: line, kind: "file", signature: line.map { Place.sentence(path, $0) } ?? Place.facts(path))
		}
		let relative = name.hasPrefix("./") || name.hasPrefix("../")
		var direct: [String] = []
		if name.hasPrefix("/") {
			direct = [name]
		} else if name.hasPrefix("~/") {
			direct = [(name as NSString).expandingTildeInPath]
		} else {
			for root in [base, near] where !root.isEmpty {
				direct.append(((root + "/" + name) as NSString).standardizingPath)
			}
		}
		var attempts = direct
		if relative {
			for path in direct {
				attempts += Place.suffixes.map { path + "." + $0 }
				attempts += Place.suffixes.map { path + "/index." + $0 }
			}
		}
		if let path = attempts.first(where: file) {
			return spot(path)
		}
		guard !base.isEmpty else { return nil }
		if name.contains("."), let path = get(base, name, 8).first(where: { $0.hasSuffix("/" + name) }) {
			return spot(path)
		}
		let called = name.replacingOccurrences(of: #"\(.*\)$"#, with: "", options: .regularExpression)
		let last = String(called.split(whereSeparator: { ".:".contains($0) }).last ?? "")
		if called.wholeMatch(of: #/[A-Za-z_$][\w$]*(?:(?:\.|::)[A-Za-z_$][\w$]*)*/#) != nil, last.count > 2, let row = getSymbols(base, last, 6).first(where: { $0.count == 4 && $0[0] == last }), let at = Int(row[3]) {
			return Place(path: row[2], line: at, kind: row[1], signature: Place.sentence(row[2], at))
		}
		let parts = name.split(separator: "/").map(String.init)
		guard !parts.isEmpty, !parts.contains(where: { $0 == ".." || $0 == "." }) else { return nil }
		for count in stride(from: parts.count, through: parts.count > 1 ? 2 : 1, by: -1) {
			let tail = parts.suffix(count).joined(separator: "/")
			let inside = tail.count > 2 ? get(base, tail, 60).filter { $0.contains("/" + tail + "/") } : []
			let named = (tail as NSString).lastPathComponent
			if let path = inside.first(where: { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension == named }) ?? inside.min(by: { $0.count < $1.count }), let at = path.range(of: "/" + tail + "/") {
				return Place(path: path, line: nil, kind: "module", signature: String(path[..<at.upperBound].dropLast().dropFirst(base.count + 1)))
			}
		}
		return nil
	}

	static func sentence(_ path: String, _ line: Int) -> String {
		guard let facts = try? FileManager.default.attributesOfItem(atPath: path), (facts[.size] as? NSNumber)?.intValue ?? 0 < 2_000_000, let data = FileManager.default.contents(atPath: path) else { return "" }
		let lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
		guard line >= 1, line <= lines.count else { return "" }
		return String(lines[line - 1].trimmingCharacters(in: .whitespaces).prefix(200))
	}

	static func facts(_ path: String) -> String {
		guard let found = try? FileManager.default.attributesOfItem(atPath: path) else { return "" }
		let bytes = (found[.size] as? NSNumber)?.int64Value ?? 0
		let changed = (found[.modificationDate] as? Date).map { "changed " + RelativeDateTimeFormatter().localizedString(for: $0, relativeTo: Date()) } ?? ""
		return [ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file), changed].filter { !$0.isEmpty }.joined(separator: " · ")
	}

	func described(_ short: (String) -> String) -> String {
		let spot = short(path) + (line.map { ":\($0)" } ?? "")
		guard image else { return ([kind == "file" ? "" : kind, signature].filter { !$0.isEmpty }.joined(separator: "  ") + "\n" + spot).trimmingCharacters(in: .whitespacesAndNewlines) }
		return ""
	}
}

extension Model {
	func place(_ mentions: [String], _ base: String, _ near: String, _ done: @escaping (Place?) -> Void) {
		let get = self.get
		let getSymbols = self.getSymbols
		DispatchQueue.global().async {
			let found = mentions.lazy.compactMap { Place.resolve($0, base, near, get, getSymbols) }.first
			DispatchQueue.main.async { done(found) }
		}
	}

	func reach(_ place: Place) {
		if place.image {
			peeked = place.path
		} else {
			jump(place.path, place.line)
		}
	}
}

final class Rounded: NSLayoutManager {
	override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int, forCharacterRange charRange: NSRange, color: NSColor) {
		color.setFill()
		for at in 0..<rectCount {
			let box = NSBezierPath(roundedRect: rectArray[at].insetBy(dx: 0, dy: 2.5), xRadius: 5, yRadius: 5)
			box.fill()
			NSColor(Ink.line).setStroke()
			box.lineWidth = 0.75
			box.stroke()
			color.setFill()
		}
	}
}

final class Mention: NSTextView {
	weak var model: Model?
	var base = ""
	var key = ""
	var hovered = ""
	var reached: Place?
	var pointing = false
	var through = false
	var selecting: (Bool) -> Void = { _ in }
	var area: NSTrackingArea?
	static weak var over: Mention?
	static var face = ""
	static var symbols: [String: Bool] = [:]
	static var inked: [String: AttributedString] = [:]
	static let reader = DispatchQueue(label: "no.slytech.slyed.mention", qos: .userInitiated)
	static let watch = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
		Mention.over?.pointer()
		return event
	}

	static func styled(_ source: AttributedString, size: CGFloat, color: NSColor, semibold: Bool, mono: Bool, spacing: CGFloat) -> NSAttributedString {
		let out = NSMutableAttributedString()
		let paragraph = NSMutableParagraphStyle()
		paragraph.lineSpacing = spacing
		let weight: NSFont.Weight = semibold ? .semibold : .regular
		for run in source.runs {
			let piece = String(source[run.range].characters)
			let intent = run.inlinePresentationIntent ?? []
			var font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
			if intent.contains(.code) {
				font = NSFont(name: Mention.face, size: 11.5) ?? .monospacedSystemFont(ofSize: 11.5, weight: .regular)
			} else if intent.contains(.stronglyEmphasized) {
				font = mono ? .monospacedSystemFont(ofSize: size, weight: .bold) : .systemFont(ofSize: size, weight: .bold)
			}
			if intent.contains(.emphasized) {
				font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
			}
			var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: run.foregroundColor.map { NSColor($0) } ?? color, .paragraphStyle: paragraph]
			if intent.contains(.code) {
				attributes[.foregroundColor] = NSColor(Ink.warn)
				attributes[.backgroundColor] = NSColor(Ink.well)
			}
			if let url = run.link, url.scheme?.hasPrefix("http") == true {
				attributes[.toolTip] = url.absoluteString
			}
			if intent.contains(.code) || run.link != nil {
				let aimed = run.link.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }.flatMap { $0.scheme == "slyed" ? $0.queryItems : nil }
				let spot = aimed?.first { $0.name == "path" }?.value
				attributes[.mention] = spot.map { $0 + (aimed?.first { $0.name == "line" }?.value.map { ":" + $0 } ?? "") } ?? piece
			}
			if intent.contains(.code) {
				var edge = attributes
				edge[.font] = NSFont.systemFont(ofSize: 4)
				out.append(NSAttributedString(string: "\u{200A}", attributes: edge))
				out.append(NSAttributedString(string: piece, attributes: attributes))
				out.append(NSAttributedString(string: "\u{200A}", attributes: edge))
			} else {
				out.append(NSAttributedString(string: piece, attributes: attributes))
			}
		}
		let plain = out.string
		for found in plain.matches(of: #/(?:~|\.{1,2})?/?[\w.@\-]+(?:/[\w.@\-]+)+(?::\d+)?|[\w\-]+\.[A-Za-z]\w{0,5}(?::\d+)?/#) {
			let range = NSRange(found.range, in: plain)
			if out.attribute(.mention, at: range.location, effectiveRange: nil) == nil {
				out.addAttribute(.mention, value: String(found.output), range: range)
			}
		}
		return out
	}

	func mention(at point: NSPoint) -> String {
		guard let layout = layoutManager, let container = textContainer, let storage = textStorage else { return "" }
		let spot = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
		var part: CGFloat = 0
		let at = layout.characterIndex(for: spot, in: container, fractionOfDistanceBetweenInsertionPoints: &part)
		guard at < storage.length, layout.boundingRect(forGlyphRange: NSRange(location: layout.glyphIndexForCharacter(at: at), length: 1), in: container).insetBy(dx: -1, dy: 0).contains(spot) else { return "" }
		return storage.attribute(.mention, at: at, effectiveRange: nil) as? String ?? ""
	}

	func pointer() {
		let held = reached != nil && !NSEvent.modifierFlags.intersection([.command, .control]).isEmpty
		if held, !pointing {
			pointing = true
			NSCursor.pointingHand.push()
		} else if !held, pointing {
			pointing = false
			NSCursor.pop()
		}
	}

	override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
		super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
		selecting(selectedRange().length > 0)
	}

	override func resignFirstResponder() -> Bool {
		setSelectedRange(NSRange(location: 0, length: 0))
		return super.resignFirstResponder()
	}

	override func hitTest(_ point: NSPoint) -> NSView? {
		guard through else { return super.hitTest(point) }
		return !NSEvent.modifierFlags.intersection([.command, .control]).isEmpty && !mention(at: convert(point, from: superview)).isEmpty ? self : nil
	}

	override func updateTrackingAreas() {
		super.updateTrackingAreas()
		if let area {
			removeTrackingArea(area)
		}
		let fresh = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
		addTrackingArea(fresh)
		area = fresh
	}

	override func mouseMoved(with event: NSEvent) {
		super.mouseMoved(with: event)
		_ = Mention.watch
		Mention.over = self
		let text = mention(at: convert(event.locationInWindow, from: nil))
		guard text != hovered else { return }
		hovered = text
		reached = nil
		pointer()
		Tips.shared.hide()
		guard !text.isEmpty, let model else { return }
		model.place([text], base, "") { [weak self] found in
			guard let self, self.hovered == text, let found else { return }
			self.reached = found
			self.pointer()
			Tips.shared.show(found.described(model.short), image: found.image ? found.path : "")
		}
	}

	override func mouseExited(with event: NSEvent) {
		super.mouseExited(with: event)
		hovered = ""
		reached = nil
		pointer()
		Tips.shared.hide()
	}

	override func mouseDown(with event: NSEvent) {
		let text = event.modifierFlags.intersection([.command, .control]).isEmpty ? "" : mention(at: convert(event.locationInWindow, from: nil))
		guard !text.isEmpty, let model else {
			super.mouseDown(with: event)
			return
		}
		model.place([text], base, "") { found in
			if let found {
				model.reach(found)
			}
		}
	}
}

struct Mentioned: View {
	let model: Model
	let text: String
	let base: String
	var size = 12.0
	var color = Ink.fg
	var lead: Color?
	var semibold = false
	var mono = false
	var lines = 0
	var markdown = true
	var spacing = 3.0
	var lazy = false
	var select = false
	@State private var over = false
	@State private var kept = false
	@State private var inked = 0

	var key: String {
		text + "\u{0}" + base + "\u{0}\(size)\(semibold)\(mono)\(lines)\(markdown)\(spacing)\(lazy)\(select)\(String(describing: color))\(String(describing: lead))"
	}

	func source(_ read: Bool) -> AttributedString {
		var out = read ? Markdown(model: model, text: "", base: base).inline(text) : AttributedString(text)
		if let lead {
			let word = text.prefix { $0 != " " }.count
			out[out.startIndex..<out.index(out.startIndex, offsetByCharacters: min(word, out.characters.count))].foregroundColor = lead
		}
		return out
	}

	func ink() {
		guard markdown else { return }
		let wanted = key
		let made = self
		Mention.reader.async {
			let found = made.source(true)
			DispatchQueue.main.async {
				guard Mention.inked[wanted] != found else { return }
				if Mention.inked.count > 4000 {
					Mention.inked.removeAll()
				}
				Mention.inked[wanted] = found
				inked += 1
			}
		}
	}

	var body: some View {
		let shown = markdown ? Mention.inked[key] ?? source(false) : source(false)
		let surface = Surface(model: model, source: shown, base: base, key: key + "\u{0}\(inked)", size: size, color: color, semibold: semibold, mono: mono, lines: lines, spacing: spacing, through: lazy && !select, selecting: { kept = $0 })
		Group {
			if lazy {
				Text(shown).font(.system(size: size, weight: semibold ? .semibold : .regular, design: mono ? .monospaced : .default)).foregroundStyle(color)
					.lineSpacing(spacing).lineLimit(lines == 0 ? nil : lines).truncationMode(.tail)
					.opacity(over || kept ? 0 : 1)
					.overlay(alignment: .topLeading) {
						if over || kept {
							surface
						}
					}
					.onHover { over = $0 }
			} else {
				surface
			}
		}
		.onAppear { ink() }
		.onChange(of: key) { ink() }
	}

	struct Surface: NSViewRepresentable {
		let model: Model
		let source: AttributedString
		let base: String
		let key: String
		let size: Double
		let color: Color
		let semibold: Bool
		let mono: Bool
		let lines: Int
		let spacing: Double
		let through: Bool
		let selecting: (Bool) -> Void

		func makeNSView(context: Context) -> Mention {
			let view = Mention(usingTextLayoutManager: false)
			view.isEditable = false
			view.drawsBackground = false
			view.textContainerInset = .zero
			view.textContainer?.replaceLayoutManager(Rounded())
			view.textContainer?.lineFragmentPadding = 0
			view.textContainer?.widthTracksTextView = true
			view.textContainer?.lineBreakMode = .byTruncatingTail
			view.isVerticallyResizable = false
			view.isHorizontallyResizable = false
			view.focusRingType = .none
			return view
		}

		func updateNSView(_ view: Mention, context: Context) {
			view.model = model
			Mention.face = model.set["font"] as? String ?? ""
			view.base = base
			view.through = through
			view.isSelectable = !through
			view.selecting = selecting
			view.textContainer?.maximumNumberOfLines = lines
			guard view.key != key else { return }
			view.key = key
			view.textStorage?.setAttributedString(Mention.styled(source, size: size, color: NSColor(color), semibold: semibold, mono: mono, spacing: spacing))
		}

		static func dismantleNSView(_ view: Mention, coordinator: ()) {
			view.reached = nil
			view.pointer()
			if !view.hovered.isEmpty {
				Tips.shared.hide()
			}
		}

		func sizeThatFits(_ proposal: ProposedViewSize, nsView view: Mention, context: Context) -> CGSize? {
			guard let layout = view.layoutManager, let container = view.textContainer else { return nil }
			let width = min(proposal.width ?? 10000, 10000)
			let before = container.size
			defer { container.size = before }
			container.size = NSSize(width: width, height: .greatestFiniteMagnitude)
			layout.ensureLayout(for: container)
			let used = layout.usedRect(for: container)
			return CGSize(width: min(width, ceil(used.width)), height: ceil(used.height))
		}
	}
}

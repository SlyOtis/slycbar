import AppKit
import SwiftUI

extension NSAttributedString.Key {
	static let mention = NSAttributedString.Key("slyed.mention")
}

struct Place {
	static let images: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "svg"]
	let path: String
	let line: Int?
	let kind: String
	let signature: String

	var image: Bool { Place.images.contains((path as NSString).pathExtension.lowercased()) }

	static func resolve(_ mention: String, _ base: String, _ get: (String, String, Int) -> [String], _ getSymbols: (String, String, Int) -> [[String]]) -> Place? {
		let text = mention.trimmingCharacters(in: CharacterSet(charactersIn: " \t`\"'(),;"))
		guard !text.isEmpty, text.count < 240 else { return nil }
		var name = text
		var line: Int?
		if let found = text.firstMatch(of: #/^(.+?):(\d+)(?::\d+)?(?:-\d+)?$/#) {
			name = String(found.1)
			line = Int(found.2)
		}
		let full = name.hasPrefix("/") ? name : name.hasPrefix("~/") ? (name as NSString).expandingTildeInPath : base.isEmpty ? "" : base + "/" + name
		var folder: ObjCBool = false
		if !full.isEmpty, FileManager.default.fileExists(atPath: full, isDirectory: &folder), !folder.boolValue {
			return Place(path: full, line: line, kind: "file", signature: line.map { Place.sentence(full, $0) } ?? "")
		}
		guard !base.isEmpty else { return nil }
		if name.contains("."), let path = get(base, name, 8).first(where: { $0.hasSuffix("/" + name) }) {
			return Place(path: path, line: line, kind: "file", signature: line.map { Place.sentence(path, $0) } ?? "")
		}
		let called = name.replacingOccurrences(of: #"\(.*\)$"#, with: "", options: .regularExpression)
		guard called.wholeMatch(of: #/[A-Za-z_$][\w$]*(?:(?:\.|::)[A-Za-z_$][\w$]*)*/#) != nil else { return nil }
		let last = String(called.split(whereSeparator: { ".:".contains($0) }).last ?? "")
		guard last.count > 2, let row = getSymbols(base, last, 6).first(where: { $0.count == 4 && $0[0] == last }), let at = Int(row[3]) else { return nil }
		return Place(path: row[2], line: at, kind: row[1], signature: Place.sentence(row[2], at))
	}

	static func sentence(_ path: String, _ line: Int) -> String {
		guard let facts = try? FileManager.default.attributesOfItem(atPath: path), (facts[.size] as? NSNumber)?.intValue ?? 0 < 2_000_000, let data = FileManager.default.contents(atPath: path) else { return "" }
		let lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
		guard line >= 1, line <= lines.count else { return "" }
		return String(lines[line - 1].trimmingCharacters(in: .whitespaces).prefix(200))
	}

	func described(_ short: (String) -> String) -> String {
		let spot = short(path) + (line.map { ":\($0)" } ?? "")
		guard image else { return ([kind == "file" ? "" : kind, signature].filter { !$0.isEmpty }.joined(separator: "  ") + "\n" + spot).trimmingCharacters(in: .whitespacesAndNewlines) }
		let picture = NSImage(contentsOfFile: path)
		let rep = picture?.representations.first
		let wide = (rep?.pixelsWide ?? 0) > 0 ? rep?.pixelsWide ?? 0 : Int(picture?.size.width ?? 0)
		let tall = (rep?.pixelsHigh ?? 0) > 0 ? rep?.pixelsHigh ?? 0 : Int(picture?.size.height ?? 0)
		let bytes = ((try? FileManager.default.attributesOfItem(atPath: path)[.size]) as? NSNumber)?.int64Value ?? 0
		return "\(wide) × \(tall) px · " + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) + "\n" + spot
	}
}

extension Model {
	func place(_ mention: String, _ base: String, _ done: @escaping (Place?) -> Void) {
		let get = self.get
		let getSymbols = self.getSymbols
		DispatchQueue.global().async {
			let found = Place.resolve(mention, base, get, getSymbols)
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

final class Mention: NSTextView {
	weak var model: Model?
	var base = ""
	var key = ""
	var hovered = ""
	var area: NSTrackingArea?

	static func styled(_ source: AttributedString, size: CGFloat, color: NSColor) -> NSAttributedString {
		let out = NSMutableAttributedString()
		let paragraph = NSMutableParagraphStyle()
		paragraph.lineSpacing = 3
		for run in source.runs {
			let piece = String(source[run.range].characters)
			let intent = run.inlinePresentationIntent ?? []
			var font = NSFont.systemFont(ofSize: size)
			if intent.contains(.code) {
				font = .monospacedSystemFont(ofSize: size - 0.5, weight: .regular)
			} else if intent.contains(.stronglyEmphasized) {
				font = .systemFont(ofSize: size, weight: .bold)
			}
			if intent.contains(.emphasized) {
				font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
			}
			var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: run.foregroundColor.map { NSColor($0) } ?? color, .paragraphStyle: paragraph]
			if intent.contains(.code) || run.link != nil {
				attributes[.mention] = piece
			}
			out.append(NSAttributedString(string: piece, attributes: attributes))
		}
		return out
	}

	func mention(at event: NSEvent) -> String {
		guard let layout = layoutManager, let container = textContainer, let storage = textStorage else { return "" }
		let point = convert(event.locationInWindow, from: nil)
		let spot = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
		var part: CGFloat = 0
		let at = layout.characterIndex(for: spot, in: container, fractionOfDistanceBetweenInsertionPoints: &part)
		guard at < storage.length, layout.boundingRect(forGlyphRange: NSRange(location: layout.glyphIndexForCharacter(at: at), length: 1), in: container).insetBy(dx: -1, dy: 0).contains(spot) else { return "" }
		return storage.attribute(.mention, at: at, effectiveRange: nil) as? String ?? ""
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
		let text = mention(at: event)
		guard text != hovered else { return }
		hovered = text
		Tips.shared.hide()
		guard !text.isEmpty, let model else { return }
		model.place(text, base) { [weak self] found in
			guard let self, self.hovered == text, let found else { return }
			Tips.shared.show(found.described(model.short), image: found.image ? found.path : "")
		}
	}

	override func mouseExited(with event: NSEvent) {
		super.mouseExited(with: event)
		hovered = ""
		Tips.shared.hide()
	}

	override func mouseDown(with event: NSEvent) {
		let text = event.modifierFlags.intersection([.command, .control]).isEmpty ? "" : mention(at: event)
		guard !text.isEmpty, let model else {
			super.mouseDown(with: event)
			return
		}
		model.place(text, base) { found in
			if let found {
				model.reach(found)
			}
		}
	}
}

struct Mentioned: NSViewRepresentable {
	let model: Model
	let text: String
	let base: String
	var size = 12.0
	var dim = false

	func makeNSView(context: Context) -> Mention {
		let view = Mention(usingTextLayoutManager: false)
		view.isEditable = false
		view.isSelectable = true
		view.drawsBackground = false
		view.textContainerInset = .zero
		view.textContainer?.lineFragmentPadding = 0
		view.textContainer?.widthTracksTextView = true
		view.isVerticallyResizable = false
		view.isHorizontallyResizable = false
		view.focusRingType = .none
		return view
	}

	func updateNSView(_ view: Mention, context: Context) {
		view.model = model
		view.base = base
		let key = text + "\u{0}" + base + "\u{0}\(size)\(dim)"
		guard view.key != key else { return }
		view.key = key
		view.textStorage?.setAttributedString(Mention.styled(Markdown(text: "", base: base).inline(text), size: size, color: NSColor(dim ? Ink.dim : Ink.fg)))
	}

	func sizeThatFits(_ proposal: ProposedViewSize, nsView view: Mention, context: Context) -> CGSize? {
		guard let layout = view.layoutManager, let container = view.textContainer else { return nil }
		let width = min(proposal.width ?? 10000, 10000)
		let before = container.size
		defer { container.size = before }
		container.size = NSSize(width: width, height: .greatestFiniteMagnitude)
		layout.ensureLayout(for: container)
		let used = layout.usedRect(for: container)
		return CGSize(width: proposal.width == nil ? ceil(used.width) : width, height: ceil(used.height))
	}
}

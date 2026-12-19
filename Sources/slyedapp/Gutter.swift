import AppKit
import SwiftUI

final class Gutter: NSView, NSViewToolTipOwner {
	weak var pad: Pad?

	override var isFlipped: Bool { true }

	func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
		guard let pad, let layout = pad.layoutManager, let container = pad.textContainer else { return "" }
		let at = layout.characterIndex(for: NSPoint(x: 1, y: point.y + pad.visibleRect.minY - pad.textContainerInset.height), in: container, fractionOfDistanceBetweenInsertionPoints: nil)
		let line = pad.line(at) + 1
		var told: [String] = []
		for entry in pad.traced.reversed() where line >= entry["from"] as? Int ?? 0 && line <= entry["to"] as? Int ?? 0 {
			let text = "\(entry["who"] as? String ?? "") \(entry["act"] as? String ?? "read") lines \(entry["from"] as? Int ?? 0)–\(entry["to"] as? Int ?? 0), \(entry["when"] as? String ?? "")"
			if !told.contains(text) {
				told.append(text)
			}
		}
		return told.prefix(8).joined(separator: "\n")
	}

	override func draw(_ rect: NSRect) {
		Sheet.tone(0x1e1f22).setFill()
		bounds.fill()
		removeAllToolTips()
		guard let pad, let layout = pad.layoutManager, let container = pad.textContainer else { return }
		let seen = pad.visibleRect
		let glyphs = layout.glyphRange(forBoundingRect: seen, in: container)
		let attributes: [NSAttributedString.Key: Any] = [.font: pad.font ?? .monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: NSColor.white.withAlphaComponent(0.3)]
		let inset = pad.textContainerInset.height
		var drawn = -1
		layout.enumerateLineFragments(forGlyphRange: glyphs) { box, _, _, range, _ in
			let at = layout.characterIndexForGlyph(at: range.location)
			let line = pad.line(at)
			guard line != drawn, pad.starts[line] == at else { return }
			drawn = line
			let y = box.minY + inset - seen.minY
			let text = String(line + 1) as NSString
			let size = text.size(withAttributes: attributes)
			text.draw(at: NSPoint(x: self.bounds.width - size.width - 8, y: y + (box.height - size.height) / 2), withAttributes: attributes)
			if let act = pad.trace(line + 1) {
				Sheet.tone(act == "wrote" ? pad.tints[2] : act == "edited" ? pad.tints[1] : pad.tints[0], act == "read" ? 0.8 : 1).setFill()
				NSRect(x: self.bounds.width - 3, y: y + 1, width: 2, height: box.height - 2).fill()
				self.addToolTip(NSRect(x: 0, y: y, width: self.bounds.width, height: box.height), owner: self, userData: nil)
			}
			if let change = pad.changes.first(where: { line + 1 >= $0.from && line + 1 <= $0.to }) {
				Sheet.tone(change.gone ? 0xf75464 : pad.shade).setFill()
				NSRect(x: self.bounds.width - 6, y: change.gone ? y - 1.5 : y, width: 3, height: change.gone ? 3 : box.height).fill()
			}
			let fresh = pad.arrived(line + 1)
			if fresh.line > 0 {
				NSColor(Ink.good).withAlphaComponent(fresh.line).setFill()
				NSRect(x: self.bounds.width - 9, y: y, width: 3, height: box.height).fill()
			}
			if fresh.gap > 0 {
				NSColor(Ink.bad).withAlphaComponent(fresh.gap).setFill()
				NSRect(x: self.bounds.width - 9, y: y - 1.5, width: 3, height: 3).fill()
			}
			if pad.folds.contains(where: { pad.line($0.location) == line }) {
				("▸" as NSString).draw(at: NSPoint(x: 1, y: y + (box.height - size.height) / 2), withAttributes: attributes)
			} else if let grave = pad.flagged[line + 1] {
				Sheet.tone(grave ? 0xf75464 : 0xe8bf6a).setFill()
				NSBezierPath(ovalIn: NSRect(x: 2, y: y + box.height / 2 - 2, width: 4, height: 4)).fill()
			}
		}
	}

	override func mouseDown(with event: NSEvent) {
		guard let pad, let layout = pad.layoutManager, let container = pad.textContainer else { return }
		let point = convert(event.locationInWindow, from: nil)
		let at = layout.characterIndex(for: NSPoint(x: 1, y: point.y + pad.visibleRect.minY - pad.textContainerInset.height), in: container, fractionOfDistanceBetweenInsertionPoints: nil)
		let line = pad.line(at) + 1
		guard let change = pad.changes.first(where: { line >= $0.from && line <= $0.to }), pad.isEditable else {
			pad.fold(line, nil)
			return
		}
		let menu = NSMenu()
		let back = menu.addItem(withTitle: "Revert This Change", action: #selector(Pad.settled(_:)), keyEquivalent: "")
		back.tag = change.id * 2 + 1
		back.target = pad
		let keep = menu.addItem(withTitle: "Keep This Change", action: #selector(Pad.settled(_:)), keyEquivalent: "")
		keep.tag = change.id * 2
		keep.target = pad
		NSMenu.popUpContextMenu(menu, with: event, for: self)
	}
}

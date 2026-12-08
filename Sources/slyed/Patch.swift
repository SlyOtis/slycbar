import AppKit
import SwiftUI

final class Patch: NSView {
	var cursor = NSCursor.arrow {
		didSet {
			guard cursor !== oldValue, let window else { return }
			window.invalidateCursorRects(for: self)
			if bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) {
				cursor.set()
			}
		}
	}

	override func hitTest(_ point: NSPoint) -> NSView? { nil }

	override func resetCursorRects() {
		addCursorRect(bounds, cursor: cursor)
	}
}

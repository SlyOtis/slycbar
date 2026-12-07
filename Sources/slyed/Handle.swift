import AppKit
import SwiftUI

final class Handle: NSView {
	var across = true
	var moved: (CGPoint, Bool) -> Void = { _, _ in }

	override var mouseDownCanMoveWindow: Bool { false }

	override func resetCursorRects() {
		addCursorRect(bounds, cursor: across ? .resizeLeftRight : .resizeUpDown)
	}

	override func mouseDown(with event: NSEvent) {
		if event.clickCount == 2 {
			moved(.zero, true)
		}
	}

	override func mouseDragged(with event: NSEvent) {
		guard let window else { return }
		moved(CGPoint(x: event.locationInWindow.x, y: window.contentLayoutRect.height - event.locationInWindow.y + (window.frame.height - window.contentLayoutRect.height)), false)
	}
}

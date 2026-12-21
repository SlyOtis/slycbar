import AppKit
import SwiftUI

public final class Scroller: NSScroller {
	public override class var isCompatibleWithOverlayScrollers: Bool { true }

	public override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

	public override var scrollerStyle: NSScroller.Style {
		didSet {
			if scrollerStyle != .overlay {
				(superview as? NSScrollView)?.scrollerStyle = .overlay
			}
		}
	}

	var over = false {
		didSet {
			needsDisplay = true
			if !over { rest() }
		}
	}

	var live = false {
		didSet { needsDisplay = true }
	}

	public override var doubleValue: Double {
		didSet {
			if doubleValue != oldValue {
				live = true
				rest()
			}
		}
	}

	func rest() {
		NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(sleep), object: nil)
		perform(#selector(sleep), with: nil, afterDelay: 1.2, inModes: [.common])
	}

	@objc func sleep() {
		live = false
	}

	public override func updateTrackingAreas() {
		super.updateTrackingAreas()
		trackingAreas.forEach { removeTrackingArea($0) }
		addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self))
	}

	public override func mouseEntered(with event: NSEvent) { over = true }
	public override func mouseExited(with event: NSEvent) { over = false }

	public override func drawKnob() {
		guard over || live else { return }
		let knob = rect(for: .knob)
		let wide = over ? 4.0 : 1.5
		let across = bounds.width > bounds.height
		let bar = across
			? NSRect(x: knob.minX + 2, y: isFlipped ? bounds.maxY - wide - 1 : bounds.minY + 1, width: max(10, knob.width - 4), height: wide)
			: NSRect(x: bounds.maxX - wide - 1, y: knob.minY + 2, width: wide, height: max(10, knob.height - 4))
		let path = NSBezierPath(roundedRect: bar, xRadius: wide / 2, yRadius: wide / 2)
		if over {
			NSGradient(starting: NSColor(red: 0.94, green: 0.51, blue: 0.13, alpha: 0.95), ending: NSColor(red: 0.71, green: 0.39, blue: 0.18, alpha: 0.95))?.draw(in: path, angle: across ? 0 : 90)
		} else {
			NSColor.white.withAlphaComponent(0.3).setFill()
			path.fill()
		}
	}
}

final class Pin: NSView {
	let editor: Bool

	init(editor: Bool) {
		self.editor = editor
		super.init(frame: .zero)
	}

	required init?(coder: NSCoder) { nil }

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		DispatchQueue.main.async { [weak self] in self?.pin() }
	}

	override func setFrameSize(_ newSize: NSSize) {
		super.setFrameSize(newSize)
		pin()
	}

	func within(_ root: NSView) -> NSScrollView? {
		for sub in root.subviews {
			if let scroll = sub as? NSScrollView, bounds.insetBy(dx: -2, dy: -2).contains(convert(scroll.bounds, from: scroll)) { return scroll }
			if let found = within(sub) { return found }
		}
		return nil
	}

	func pin() {
		guard let scroll = editor ? window?.contentView.flatMap({ within($0) }) : enclosingScrollView else { return }
		scroll.scrollerStyle = .overlay
		if !(scroll.verticalScroller is Scroller) {
			let bar = Scroller(frame: NSRect(x: 0, y: 0, width: 15, height: 100))
			bar.scrollerStyle = .overlay
			scroll.verticalScroller = bar
		}
		if !(scroll.horizontalScroller is Scroller) {
			let bar = Scroller(frame: NSRect(x: 0, y: 0, width: 100, height: 15))
			bar.scrollerStyle = .overlay
			scroll.horizontalScroller = bar
		}
	}
}

public struct Thin: NSViewRepresentable {
	let editor: Bool

	public init(editor: Bool = false) { self.editor = editor }

	public func makeNSView(context: Context) -> NSView {
		Pin(editor: editor)
	}

	public func updateNSView(_ view: NSView, context: Context) {
		(view as? Pin)?.pin()
	}
}

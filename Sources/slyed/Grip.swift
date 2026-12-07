import AppKit
import SwiftUI

struct Grip: NSViewRepresentable {
	let across: Bool
	let moved: (CGPoint, Bool) -> Void

	func makeNSView(context: Context) -> Handle {
		let view = Handle()
		view.across = across
		view.moved = moved
		return view
	}

	func updateNSView(_ view: Handle, context: Context) {
		view.moved = moved
	}
}

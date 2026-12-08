import AppKit
import SwiftUI

struct Zone: NSViewRepresentable {
	let cursor: NSCursor

	func makeNSView(context: Context) -> Patch {
		let view = Patch()
		view.cursor = cursor
		return view
	}

	func updateNSView(_ view: Patch, context: Context) {
		view.cursor = cursor
	}
}

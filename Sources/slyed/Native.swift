import AppKit
import SwiftUI

struct Native: NSViewRepresentable {
	let view: NSView
	func makeNSView(context: Context) -> NSView { view }
	func updateNSView(_ view: NSView, context: Context) {}
}

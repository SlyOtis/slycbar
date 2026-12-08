import AppKit
import SwiftUI

struct Cursored: ViewModifier {
	let cursor: NSCursor
	@Environment(\.isEnabled) private var enabled

	func body(content: Content) -> some View {
		content.background(Zone(cursor: enabled ? cursor : .arrow))
	}
}

import AppKit
import SwiftUI

struct Icon: View {
	let name: String
	var on = false
	var tint = Ink.accent
	var size = 12.0
	let tip: String
	let action: () -> Void
	@State private var over = false

	var body: some View {
		Button(action: action) {
			Image(systemName: name).font(.system(size: size * 1.1))
				.foregroundStyle(on ? tint : over ? Color.white : Ink.dim)
				.frame(width: size * 1.1 + 9, height: size * 1.1 + 7)
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain).focusable(false).cursor(.pointingHand)
		.onHover { over = $0 }
		.tip(tip)
		.accessibilityLabel(tip)
	}
}

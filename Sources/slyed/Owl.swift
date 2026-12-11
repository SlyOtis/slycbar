import AppKit
import SwiftUI

struct Owl: View {
	var on = false
	let tip: String
	let action: () -> Void
	@State private var over = false

	var body: some View {
		Button(action: action) {
			Canvas { context, size in
				Idle.owl(context, size, 0, Aim(), CGPoint(x: size.width / 2, y: size.height / 2), 2.5)
			}
			.frame(width: 18, height: 16)
			.saturation(on ? 1 : 0)
			.opacity(on || over ? 1 : 0.6)
			.frame(width: 22.2, height: 20.2)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain).focusable(false).cursor(.pointingHand)
		.onHover { over = $0 }
		.tip(tip)
		.accessibilityLabel(tip)
	}
}

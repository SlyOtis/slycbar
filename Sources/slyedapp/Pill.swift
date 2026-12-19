import AppKit
import SwiftUI

struct Pill: View {
	let title: String
	let on: Bool
	let action: () -> Void
	@State private var over = false

	var body: some View {
		Button(action: action) {
			Text(title).font(.system(size: 11))
				.foregroundStyle(on ? Color.white : over ? Ink.fg : Ink.dim)
				.padding(.horizontal, 8).padding(.vertical, 1)
				.background(Capsule().fill(on ? Ink.accent : Color.clear))
				.overlay(Capsule().strokeBorder(on ? Ink.accent : Ink.line, lineWidth: 1))
				.contentShape(Capsule())
		}
		.buttonStyle(.plain).focusable(false).cursor(.pointingHand)
		.onHover { over = $0 }
	}
}

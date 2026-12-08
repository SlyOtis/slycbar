import AppKit
import SwiftUI

struct Verdict: View {
	let accept: Bool
	let on: Bool
	let tip: String
	var symbol = ""
	let action: () -> Void
	@State private var over = false

	var body: some View {
		let green = Ink.good
		let red = symbol.isEmpty ? Ink.bad : Ink.info
		let filled = accept || on
		Button(action: action) {
			Image(systemName: !symbol.isEmpty ? symbol : accept ? "checkmark" : "xmark")
				.font(.system(size: accept ? 15 : 11, weight: .bold))
				.foregroundStyle(filled ? Color.white : over ? red : Ink.fg)
				.frame(width: accept ? 34 : 26, height: accept ? 34 : 26)
				.background(Capsule().fill(accept ? green.opacity(on ? 1 : over ? 0.95 : 0.8) : on ? red : Color.clear))
				.overlay(Capsule().strokeBorder(filled ? Color.white.opacity(on ? 0.5 : 0) : over ? red : Ink.dim.opacity(0.6), lineWidth: 1))
				.contentShape(Capsule())
		}
		.buttonStyle(.plain).focusable(false).cursor(.pointingHand)
		.onHover { over = $0 }
		.tip(tip)
	}
}

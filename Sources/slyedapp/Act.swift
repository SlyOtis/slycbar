import AppKit
import SwiftUI

struct Act: View {
	let name: String
	let tip: String
	var danger = false
	let action: () -> Void
	@State private var over = false

	var body: some View {
		Button(action: action) {
			Image(systemName: name).font(.system(size: 13)).foregroundStyle(over ? (danger ? Ink.bad : Ink.fg) : Ink.dim)
				.frame(width: 22.2, height: 20.2).contentShape(Rectangle())
		}
		.buttonStyle(.plain).focusable(false).cursor(.pointingHand).onHover { over = $0 }.tip(tip)
	}
}

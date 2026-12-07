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
			Image(systemName: name).font(.system(size: 13.2)).foregroundStyle(over ? (danger ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.fg) : Ink.dim)
				.frame(width: 22.2, height: 20.2).contentShape(Rectangle())
		}
		.buttonStyle(.plain).focusable(false).onHover { over = $0 }.tip(tip)
	}
}

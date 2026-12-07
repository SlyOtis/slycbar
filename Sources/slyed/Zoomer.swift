import AppKit
import SwiftUI

struct Zoomer: View {
	@ObservedObject var pulse: Pulse
	let model: Model
	@State private var over = false

	func key(_ title: String, _ tip: String, _ action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Text(title).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.fg)
				.padding(.horizontal, 7).padding(.vertical, 3).contentShape(Rectangle())
		}
		.buttonStyle(.plain).focusable(false).tip(tip)
	}

	var body: some View {
		HStack(spacing: 6) {
			if pulse.cursor.contains(" selected") {
				Button(action: { model.remark() }) {
					Image(systemName: "text.bubble").font(.system(size: 13.2)).foregroundStyle(Ink.fg)
						.frame(width: 22.2, height: 20.2).contentShape(Capsule())
				}
				.buttonStyle(.plain).focusable(false).tip("Comment on the selected lines and send it to the agent with the file and line range, ⇧⌘M")
				.background(Capsule().fill(Color(red: 0.118, green: 0.122, blue: 0.133).opacity(0.9)))
				.overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
				.opacity(over ? 1 : 0.4)
			}
			HStack(spacing: 0) {
				key("−", "Zoom out, ⌘−") { model.magnify(-0.05) }
				key("\(Int((pulse.zoom * 100).rounded()))%", "Zoom of this file type, click to reset") { model.magnify(0) }
				key("+", "Zoom in, ⌘+") { model.magnify(0.05) }
			}
			.background(Capsule().fill(Color(red: 0.118, green: 0.122, blue: 0.133).opacity(0.9)))
			.overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
			.opacity(over ? 1 : 0.4)
		}
		.onHover { over = $0 }
		.padding(.trailing, 16).padding(.bottom, 12)
	}
}

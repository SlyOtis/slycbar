import AppKit
import SwiftUI

struct Enlarger: View {
	@ObservedObject var sight: Sight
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
		HStack(spacing: 0) {
			key("−", "Zoom the preview out") { model.enlarge(-0.05) }
			key("\(Int((sight.zoom * 100).rounded()))%", "Zoom of this kind of preview, click to reset") { model.enlarge(0) }
			key("+", "Zoom the preview in") { model.enlarge(0.05) }
		}
		.background(Capsule().fill(Color(red: 0.118, green: 0.122, blue: 0.133).opacity(0.9)))
		.overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
		.opacity(over ? 1 : 0.4)
		.onHover { over = $0 }
		.padding(.trailing, 16).padding(.bottom, 12)
	}
}

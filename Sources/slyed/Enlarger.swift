import AppKit
import SwiftUI

struct Enlarger: View {
	@ObservedObject var sight: Sight
	let model: Model
	var step: ((Double) -> Void)? = nil
	var noun = "preview"
	@State private var over = false

	func key(_ title: String, _ tip: String, _ action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Text(title).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.fg)
				.padding(.horizontal, 7).padding(.vertical, 3).contentShape(Rectangle())
		}
		.buttonStyle(.plain).focusable(false).cursor(.pointingHand).tip(tip)
	}

	var body: some View {
		HStack(spacing: 0) {
			key("−", "Zoom the " + noun + " out") { (step ?? model.enlarge)(-0.05) }
			key("\(Int((sight.zoom * 100).rounded()))%", "Zoom of the " + noun + ", click to reset") { (step ?? model.enlarge)(0) }
			key("+", "Zoom the " + noun + " in") { (step ?? model.enlarge)(0.05) }
			Button(action: { model.fill() }) {
				Image(systemName: model.full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.fg)
					.padding(.horizontal, 7).padding(.vertical, 3).contentShape(Rectangle())
			}
			.buttonStyle(.plain).focusable(false).cursor(.pointingHand).tip("Full screen, esc closes")
		}
		.background(Capsule().fill(Ink.slab.opacity(0.9)))
		.overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
		.opacity(over ? 1 : 0.4)
		.onHover { over = $0 }
		.padding(.trailing, 16).padding(.bottom, 12)
	}
}

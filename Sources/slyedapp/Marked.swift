import AppKit
import SwiftUI

struct Marked: View {
	@ObservedObject var pulse: Pulse
	let model: Model
	var aim = ""

	var body: some View {
		if pulse.mark.isEmpty, !aim.isEmpty {
			Label(aim, systemImage: "scope").labelStyle(.titleAndIcon).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.dim)
				.padding(.horizontal, 8).padding(.vertical, 2)
				.overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
				.tip("What a question or comment is about when no lines are selected")
		}
		if !pulse.mark.isEmpty {
			HStack(spacing: 5) {
				Image(systemName: "text.viewfinder").font(.system(size: 10, weight: .semibold))
				Text(pulse.mark.replacingOccurrences(of: "\n", with: "   +   ")).font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1).truncationMode(.middle)
				Button(action: { model.unmark() }) {
					Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).contentShape(Rectangle())
				}
				.buttonStyle(.plain).cursor(.pointingHand).focusable(false)
			}
			.foregroundStyle(Color.white)
			.padding(.horizontal, 8).padding(.vertical, 3)
			.background(Capsule().fill(Ink.accent.opacity(0.75)))
			.tip("The selected lines go with the question or the comment; × clears the selection")
		}
	}
}

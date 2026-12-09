import AppKit
import SwiftUI

struct InsightFlow: View {
	@ObservedObject var insight: Insight

	func tile(_ phase: Insight.Phase) -> some View {
		let on = insight.stage == phase.id
		return VStack(alignment: .leading, spacing: 2) {
			HStack(spacing: 4) {
				Circle().fill(phase.lit ? Ink.busy : Ink.dim.opacity(0.5)).frame(width: 6, height: 6)
				Text(phase.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
			}
			Text("\(phase.count)").font(.system(size: 17, weight: .semibold)).monospacedDigit().foregroundStyle(phase.lit ? Ink.busy : Ink.fg)
			ForEach(Array(phase.items.enumerated()), id: \.offset) { _, item in
				HStack(spacing: 3) {
					if !item.value.isEmpty {
						Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 9)).foregroundStyle(Ink.warn)
					}
					Text(item.label).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail)
				}
			}
		}
		.padding(6)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(on ? Ink.hover : Ink.tile))
		.modifier(Glow(radius: Ink.card, on: phase.lit))
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture { insight.stage = on ? "" : phase.id }
		.tip(phase.title + ": \(phase.count)" + (phase.lit ? ", something runs in it now" : "") + phase.items.map { "\n" + $0.label + ($0.value.isEmpty ? "" : ", waits on a newer revision: " + $0.value) }.joined() + (on ? "\nClick to show every part again" : "\nClick to show only the parts of this stage"))
	}

	var body: some View {
		HStack(alignment: .top, spacing: 4) {
			ForEach(Array(insight.phases.enumerated()), id: \.element.id) { at, phase in
				if at > 0 {
					Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.dim).frame(height: 18)
				}
				tile(phase)
			}
		}
		.fixedSize(horizontal: false, vertical: true)
		.padding(.horizontal, 4).padding(.vertical, 4)
	}
}

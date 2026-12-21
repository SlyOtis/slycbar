import AppKit
import SwiftUI
import Chrome

struct KitPanel: View {
	@ObservedObject var model: Model
	@StateObject private var sight = Sight()

	var body: some View {
		GeometryReader { box in
			ZStack(alignment: .bottomTrailing) {
				Drawing(model: model, scope: "project", within: model.base, page: true, zoomed: sight.zoom)
				VStack(alignment: .trailing, spacing: 6) {
					Enlarger(sight: sight, model: model, step: { sight.zoom = $0 == 0 ? 1 : min(4, max(0.25, sight.zoom * (1 + $0 * 4))) }, noun: "graph")
					VStack(spacing: 4) {
						Draft(pulse: model.pulse, hint: "Write to the Claude Code session of this project about the graph", deep: 0)
						HStack(spacing: 2) {
							Toggles {
								Icon(name: "circle.hexagongrid", on: !model.layers, tip: "Web: the project in 3D, clustered by the folder that holds each node") { model.layers = false }
								Icon(name: "list.bullet.indent", on: model.layers, tip: "Layers: the project top down, one band per layer") { model.layers = true }
							}
							Spacer(minLength: 6)
							Verdict(accept: false, on: false, tip: "Send the text to the Claude Code session of this project", symbol: "paperplane") { model.askProject() }
								.padding(.trailing, 6)
						}
					}
					.modifier(Composer(deep: 0))
					.frame(width: min(560, max(380, (box.size.width + (model.bare ? 0 : model.width + 16) + 20) * 0.36)) - 20)
				}
			}
		}
		.foregroundStyle(Ink.fg)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
		.background(Ink.pane, ignoresSafeAreaEdges: [])
		.clipShape(RoundedRectangle(cornerRadius: Ink.card))
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1))
	}
}

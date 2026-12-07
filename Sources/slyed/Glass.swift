import AppKit
import SwiftUI

struct Glass: ViewModifier {
	@ObservedObject var model: Model

	func body(content: Content) -> some View {
		content
			.foregroundStyle(Ink.fg)
			.padding(10)
			.frame(maxWidth: .infinity, maxHeight: model.deep > 0 ? .infinity : nil, alignment: .topLeading)
			.frame(height: model.deep > 0 ? model.deep : nil)
			.background(GeometryReader { box in
				Color.clear.onAppear { model.depth = box.size.height }.onChange(of: box.size.height) { _, tall in model.depth = tall }
			})
			.background(RoundedRectangle(cornerRadius: Ink.float).fill(LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0.02), Ink.accent.opacity(0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)))
			.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Ink.float))
			.overlay(RoundedRectangle(cornerRadius: Ink.float).strokeBorder(LinearGradient(colors: [Color.white.opacity(0.45), Ink.well, Color.white.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
			.shadow(color: .black.opacity(0.35), radius: 16, y: 6)
			.environment(\.openURL, OpenURLAction { model.follow($0) })
			.overlay(alignment: .top) {
				Color.clear.frame(height: 7)
					.contentShape(Rectangle())
					.onHover { $0 ? NSCursor.resizeUpDown.push() : NSCursor.pop() }
					.gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { drag in
						model.deep = min(900, max(110, (model.deep > 0 ? model.deep : model.depth) - drag.translation.height + model.dragged))
						model.dragged = drag.translation.height
						UserDefaults.standard.set(model.deep, forKey: "deep")
					}.onEnded { _ in model.dragged = 0 })
					.onTapGesture(count: 2) {
						model.deep = 0
						UserDefaults.standard.set(0, forKey: "deep")
					}
					.tip("Drag to resize the panel, double click to fit it")
			}
	}
}

import AppKit
import SwiftUI

struct Splitter: View {
	@ObservedObject var model: Model
	let key: String
	let total: CGFloat
	var down = false
	var next = ""
	var usual = 0.5
	@State private var from: (Double, Double)?
	@State private var held = false

	var body: some View {
		Color.clear.frame(width: down ? nil : 6, height: down ? 6 : nil).frame(maxWidth: down ? .infinity : nil, maxHeight: down ? nil : .infinity)
			.overlay(Color.clear.frame(width: down ? nil : 14, height: down ? 14 : nil).contentShape(Rectangle())
			.cursor(down ? .resizeUpDown : .resizeLeftRight)
			.onHover { over in
				held = over
				if over { (down ? NSCursor.resizeUpDown : NSCursor.resizeLeftRight).push() } else { NSCursor.pop() }
			}
			.gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { drag in
				let start = from ?? (model.splits[key] ?? usual, model.splits[next] ?? usual)
				from = start
				let moved = Double((down ? drag.translation.height : drag.translation.width) / max(total, 1))
				if next.isEmpty {
					model.splits[key] = min(0.8, max(0.2, start.0 + moved))
				} else {
					let shift = min(start.1 - 0.05, max(0.05 - start.0, moved))
					model.splits[key] = start.0 + shift
					model.splits[next] = start.1 - shift
				}
			}.onEnded { _ in
				from = nil
				model.store(key, String(format: "%.3f", model.splits[key] ?? usual))
				if !next.isEmpty {
					model.store(next, String(format: "%.3f", model.splits[next] ?? usual))
				}
			})
			.tip("Drag to resize; the split is remembered")
			)
			.zIndex(1)
	}
}

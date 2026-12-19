import AppKit
import SwiftUI

struct Trail: View {
	@ObservedObject var model: Model

	var body: some View {
		ScrollViewReader { proxy in
			ScrollView(.horizontal) {
				HStack(spacing: 1) {
					ForEach(Array(model.trail().dropLast().enumerated()), id: \.element) { at, path in
						if at > 0 {
							Image(systemName: "chevron.right").font(.system(size: 6, weight: .semibold)).foregroundStyle(Ink.dim.opacity(0.6))
						}
						Hover { over in
							Text(path == "/" ? "/" : path == NSHomeDirectory() ? "~" : (path as NSString).lastPathComponent)
								.font(.system(size: 9.5 * model.scale))
								.foregroundStyle(over ? Ink.fg : Ink.dim)
								.padding(.horizontal, 3).padding(.vertical, 1)
								.background(Capsule().fill(over ? Ink.hover : Color.clear))
								.contentShape(Rectangle())
								.cursor(.pointingHand).onTapGesture { model.climb(path) }
						}
						.tip("Go up to " + path)
						.id(path)
					}
				}
			}
			.scrollIndicators(.never)
			.onAppear { proxy.scrollTo(model.trail().dropLast().last, anchor: .trailing) }
			.onChange(of: model.root) { _, _ in proxy.scrollTo(model.trail().dropLast().last, anchor: .trailing) }
		}
	}
}

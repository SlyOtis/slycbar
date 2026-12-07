import AppKit
import SwiftUI

struct Movable: ViewModifier {
	@State private var at = CGSize.zero
	@State private var from = CGSize.zero

	func body(content: Content) -> some View {
		content.offset(at).gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global).onChanged { drag in
			at = CGSize(width: from.width + drag.translation.width, height: from.height + drag.translation.height)
		}.onEnded { _ in from = at })
	}
}

import AppKit
import SwiftUI

struct Movable: ViewModifier {
	@State private var at = CGSize.zero
	@State private var from = CGSize.zero
	@State private var held = false

	func body(content: Content) -> some View {
		content.cursor(held ? .closedHand : .openHand).offset(at).gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global).onChanged { drag in
			held = true
			at = CGSize(width: from.width + drag.translation.width, height: from.height + drag.translation.height)
		}.onEnded { _ in
			held = false
			from = at
		})
	}
}

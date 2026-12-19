import AppKit
import SwiftUI

struct Lift: ViewModifier {
	let over: Bool

	func body(content: Content) -> some View {
		content
			.offset(y: over ? -1 : 0)
			.shadow(color: Color.black.opacity(over ? 0.35 : 0), radius: 6, y: 2)
			.animation(.easeOut(duration: 0.12), value: over)
	}
}

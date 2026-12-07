import AppKit
import SwiftUI

struct Composer: ViewModifier {
	let deep: Double

	func body(content: Content) -> some View {
		content
			.frame(maxHeight: deep > 0 ? .infinity : nil)
			.padding(8)
			.background(RoundedRectangle(cornerRadius: Ink.float).fill(LinearGradient(colors: [Ink.hover, Ink.tile], startPoint: .top, endPoint: .bottom)))
			.overlay(RoundedRectangle(cornerRadius: Ink.float).strokeBorder(LinearGradient(colors: [Color.white.opacity(0.35), Ink.accent.opacity(0.3), Ink.line], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
	}
}

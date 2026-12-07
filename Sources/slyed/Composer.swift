import AppKit
import SwiftUI

struct Composer: ViewModifier {
	let deep: Double

	func body(content: Content) -> some View {
		content
			.frame(maxHeight: deep > 0 ? .infinity : nil)
			.padding(8)
			.background(RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: [Color.white.opacity(0.1), Color.white.opacity(0.03)], startPoint: .top, endPoint: .bottom)))
			.overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(LinearGradient(colors: [Color.white.opacity(0.35), Ink.accent.opacity(0.3), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
	}
}

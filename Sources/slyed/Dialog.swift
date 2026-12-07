import AppKit
import SwiftUI

struct Dialog: ViewModifier {
	@ObservedObject var model: Model
	let window: CGSize
	let share: CGFloat
	let least: CGFloat
	let most: CGFloat

	func body(content: Content) -> some View {
		content
			.foregroundStyle(Ink.fg)
			.tint(Ink.accent)
			.frame(width: min(most, max(least, window.width * share)))
			.fixedSize(horizontal: false, vertical: true)
			.background(.regularMaterial, in: RoundedRectangle(cornerRadius: Ink.float))
			.overlay(RoundedRectangle(cornerRadius: Ink.float).strokeBorder(Ink.line, lineWidth: 1))
			.shadow(color: .black.opacity(0.45), radius: 28, y: 10)
			.environment(\.openURL, OpenURLAction { model.follow($0) })
	}
}

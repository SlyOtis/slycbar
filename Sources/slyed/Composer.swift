import AppKit
import SwiftUI

struct Composer: ViewModifier {
	let deep: Double

	func body(content: Content) -> some View {
		content
			.frame(maxHeight: deep > 0 ? .infinity : nil)
			.padding(8)
			.background(RoundedRectangle(cornerRadius: Ink.float).fill(LinearGradient(colors: [Ink.hover, Ink.tile], startPoint: .top, endPoint: .bottom)))
			.background(.regularMaterial, in: RoundedRectangle(cornerRadius: Ink.float))
			.shadow(color: .black.opacity(0.35), radius: 10, y: 3)
			.modifier(Glow(radius: Ink.float, on: true))
	}
}

struct Glow: ViewModifier {
	let radius: CGFloat
	let on: Bool

	func body(content: Content) -> some View {
		content.overlay {
			if on {
				TimelineView(.animation(minimumInterval: 1.0 / 30, paused: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)) { clock in
					let turn = clock.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 9) / 9 * 360
					RoundedRectangle(cornerRadius: radius).strokeBorder(AngularGradient(colors: [Color.white.opacity(0.4), Ink.accent.opacity(0.75), Ink.line, Ink.accent.opacity(0.3), Color.white.opacity(0.4)], center: .center, angle: .degrees(turn)), lineWidth: 1)
				}
				.allowsHitTesting(false)
			} else {
				RoundedRectangle(cornerRadius: radius).strokeBorder(Ink.line, lineWidth: 1)
			}
		}
	}
}

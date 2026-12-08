import AppKit
import SwiftUI

struct Screen: ViewModifier {
	@ObservedObject var model: Model

	func body(content: Content) -> some View {
		content
			.foregroundStyle(Ink.fg)
			.tint(Ink.accent)
			.padding(10)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
			.cursor(.arrow)
			.background(Ink.pane, ignoresSafeAreaEdges: [])
			.clipShape(RoundedRectangle(cornerRadius: Ink.card))
			.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1))
			.environment(\.openURL, OpenURLAction { model.follow($0) })
	}
}

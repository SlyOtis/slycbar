import AppKit
import SwiftUI

struct Screen: ViewModifier {
	@ObservedObject var model: Model

	func body(content: Content) -> some View {
		content
			.foregroundStyle(Ink.fg)
			.padding(10)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
			.background(Ink.pane)
			.clipShape(RoundedRectangle(cornerRadius: 10))
			.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
			.environment(\.openURL, OpenURLAction { model.follow($0) })
	}
}

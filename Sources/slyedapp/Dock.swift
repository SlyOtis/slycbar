import AppKit
import SwiftUI

struct Dock: ViewModifier {
	func body(content: Content) -> some View {
		content
			.padding(.top, 6)
			.overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
	}
}

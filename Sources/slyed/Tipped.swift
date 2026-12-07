import AppKit
import SwiftUI

struct Tipped: ViewModifier {
	let text: String

	func body(content: Content) -> some View {
		content.onHover { over in
			if over && !text.isEmpty {
				Tips.shared.show(text)
			} else {
				Tips.shared.hide()
			}
		}
	}
}

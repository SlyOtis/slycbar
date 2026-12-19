import AppKit
import SwiftUI

struct Hover<Content: View>: View {
	@State private var over = false
	@ViewBuilder let content: (Bool) -> Content

	var body: some View {
		content(over).onHover { over = $0 }
	}
}

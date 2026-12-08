import AppKit
import SwiftUI

struct Choice<Content: View>: View {
	let name: String
	let tip: String
	@ViewBuilder let content: () -> Content

	var body: some View {
		Menu(content: content) {
			Image(systemName: name).font(.system(size: 13)).foregroundStyle(Ink.dim).frame(width: 22.2, height: 20.2).contentShape(Rectangle())
		}
		.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip(tip)
	}
}

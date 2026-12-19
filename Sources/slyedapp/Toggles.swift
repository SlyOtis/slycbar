import AppKit
import SwiftUI

struct Toggles<Content: View>: View {
	@ViewBuilder let content: () -> Content

	var body: some View {
		HStack(spacing: 0) { content() }
			.padding(.horizontal, 2).padding(.vertical, 1)
			.background(RoundedRectangle(cornerRadius: Ink.group).fill(Ink.tile))
			.overlay(RoundedRectangle(cornerRadius: Ink.group).strokeBorder(Ink.line, lineWidth: 1))
	}
}

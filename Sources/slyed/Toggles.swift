import AppKit
import SwiftUI

struct Toggles<Content: View>: View {
	@ViewBuilder let content: () -> Content

	var body: some View {
		HStack(spacing: 0) { content() }
			.padding(.horizontal, 2).padding(.vertical, 1)
			.background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
			.overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.line, lineWidth: 1))
	}
}

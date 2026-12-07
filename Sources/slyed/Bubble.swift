import AppKit
import SwiftUI

struct Bubble: View {
	@ObservedObject var tips = Tips.shared

	var body: some View {
		GeometryReader { box in
			if !tips.text.isEmpty {
				Text(tips.text).font(.system(size: 11)).foregroundStyle(Ink.fg).lineLimit(3)
					.padding(.horizontal, 8).padding(.vertical, 4)
					.background(.regularMaterial, in: RoundedRectangle(cornerRadius: Ink.row))
					.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.line, lineWidth: 1))
					.frame(maxWidth: 360, alignment: .leading)
					.fixedSize()
					.position(x: min(max(tips.at.x, 190), box.size.width - 190), y: tips.at.y + 26 > box.size.height - 20 ? tips.at.y - 22 : tips.at.y + 26)
					.transition(.opacity)
			}
		}
		.allowsHitTesting(false)
		.animation(.easeOut(duration: 0.12), value: tips.text)
	}
}

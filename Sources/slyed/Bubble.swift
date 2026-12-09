import AppKit
import SwiftUI

struct Bubble: View {
	@ObservedObject var tips = Tips.shared
	@State var picture: NSImage?

	var body: some View {
		GeometryReader { box in
			if !tips.text.isEmpty {
				let tall: CGFloat = tips.image.isEmpty ? 0 : 130
				VStack(alignment: .leading, spacing: 4) {
					if !tips.image.isEmpty, let picture {
						Image(nsImage: picture).resizable().scaledToFit().frame(maxWidth: 160, maxHeight: 120, alignment: .leading)
					}
					Text(tips.text).font(.system(size: 11)).foregroundStyle(Ink.fg).lineLimit(tips.image.isEmpty ? 5 : 4)
				}
				.padding(.horizontal, 8).padding(.vertical, 4)
				.background(.regularMaterial, in: RoundedRectangle(cornerRadius: Ink.row))
				.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.line, lineWidth: 1))
				.frame(maxWidth: 360, alignment: .leading)
				.fixedSize()
				.position(x: min(max(tips.at.x, 190), box.size.width - 190), y: tips.at.y + 26 + tall / 2 > box.size.height - 20 ? tips.at.y - 22 - tall / 2 : tips.at.y + 26 + tall / 2)
				.transition(.opacity)
			}
		}
		.allowsHitTesting(false)
		.animation(.easeOut(duration: 0.12), value: tips.text)
		.task(id: tips.image) {
			picture = nil
			let path = tips.image
			guard !path.isEmpty else { return }
			let found = await Task.detached { NSImage(contentsOfFile: path) }.value
			guard !Task.isCancelled else { return }
			picture = found
		}
	}
}

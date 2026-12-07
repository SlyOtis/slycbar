import AppKit
import SwiftUI

struct Badge: View {
	let text: String
	let color: Color
	var scale = 1.0

	var body: some View {
		Image(systemName: text == "reads" ? "eye" : text == "writes" ? "square.and.pencil" : text == "edits" ? "pencil" : "circle").font(.system(size: 9 * scale, weight: .semibold)).foregroundStyle(color)
			.frame(width: 16 * scale, height: 14 * scale).background(Capsule().fill(color.opacity(0.18))).tip(text)
	}
}

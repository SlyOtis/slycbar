import AppKit
import SwiftUI

struct Mark: View {
	@ObservedObject var model: Model
	let path: String
	let on: Bool

	var body: some View {
		if let image = model.icon(path) {
			Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
				.frame(width: 18 * model.scale, height: 18 * model.scale).clipShape(RoundedRectangle(cornerRadius: Ink.chip)).opacity(on ? 1 : 0.7)
		} else {
			Image(systemName: on ? "folder.fill" : "folder").font(.system(size: 11 * model.scale)).foregroundStyle(on ? Ink.accent : Ink.dim).frame(width: 18 * model.scale)
		}
	}
}

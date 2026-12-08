import AppKit
import SwiftUI

struct Project: View {
	@ObservedObject var model: Model
	let path: String
	@State private var over = false

	var body: some View {
		let on = path == model.root
		HStack(spacing: 7) {
			Mark(model: model, path: path, on: on)
			VStack(alignment: .leading, spacing: 0) {
				Text(model.label(path)).font(.system(size: 12 * model.scale, weight: .semibold)).lineLimit(1)
				if on {
					Trail(model: model)
				} else {
					Text(model.short((path as NSString).deletingLastPathComponent)).font(.system(size: 9.5 * model.scale)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
				}
			}
			Spacer(minLength: 2)
			if on {
				Icon(name: model.tucked ? "chevron.down" : "chevron.up", tip: model.tucked ? "Expand: show the files of this project" : "Collapse: hide the files of this project") { model.tucked.toggle() }
				More(model: model, path: path, dir: true, top: true)
			} else {
				Icon(name: "xmark", tip: "Close this project") { model.drop(path) }.opacity(over ? 1 : 0).allowsHitTesting(over)
			}
		}
		.padding(.horizontal, 6).padding(.vertical, 3)
		.background(RoundedRectangle(cornerRadius: Ink.group).fill(on ? Ink.hover : over ? Ink.tile : Color.clear))
		.contentShape(Rectangle())
		.onHover { over = $0 }
		.cursor(.pointingHand).onTapGesture {
			if !on {
				model.ask(path)
			}
		}
		.tip(path)
		.contextMenu {
			Ops(model: model, path: path, dir: true, top: on)
		}
	}
}

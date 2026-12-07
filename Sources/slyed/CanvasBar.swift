import AppKit
import SwiftUI

struct CanvasBar: View {
	@ObservedObject var lectern: Lectern

	var body: some View {
		HStack(spacing: 6) {
			if !lectern.busy.isEmpty {
				ProgressView().controlSize(.small)
			}
			Choice(name: "square.on.circle", tip: "Pathfinder, groups, layers and artboards of the selection") {
				ForEach([("union", "Unite"), ("subtract", "Subtract the Others from the First"), ("intersect", "Intersect"), ("exclude", "Exclude Overlap")], id: \.0) { pair in
					Button(pair.1) { lectern.run("slides.board.boolean('" + pair.0 + "')") }
				}
				Divider()
				Button("Group, ⌘G") { lectern.run("slides.board.group()") }
				Button("Ungroup, ⇧⌘G") { lectern.run("slides.board.ungroup()") }
				Divider()
				ForEach([("front", "Bring to Front"), ("forward", "Bring Forward"), ("backward", "Send Backward"), ("back", "Send to Back")], id: \.0) { pair in
					Button(pair.1) { lectern.run("slides.board.layer('" + pair.0 + "')") }
				}
				Divider()
				Button("New Artboard") { lectern.run("slides.board.artboard()") }
			}
			Choice(name: "paintbrush", tip: "Fill and stroke of the selection from the design spec's colours") {
				ForEach(lectern.colors, id: \.self) { colour in
					Menu(colour) {
						Button("Fill") { lectern.run("slides.board.style({ fill: '" + colour + "' })") }
						Button("Stroke") { lectern.run("slides.board.style({ stroke: '" + colour + "' })") }
					}
				}
				Divider()
				Button("No Fill") { lectern.run("slides.board.style({ fill: '' })") }
				Button("No Stroke") { lectern.run("slides.board.style({ stroke: '' })") }
				Menu("Stroke Width") {
					ForEach(["1", "2", "4", "8", "16"], id: \.self) { width in Button(width) { lectern.run("slides.board.style({ weight: " + width + " })") } }
				}
				Menu("Text Size") {
					ForEach(["16", "24", "40", "64", "96"], id: \.self) { size in Button(size) { lectern.run("slides.board.style({ size: " + size + " })") } }
				}
			}
			Icon(name: "trash", tip: "Delete the selection, ⌫") { lectern.run("slides.board.remove()") }
		}
	}
}

import AppKit
import SwiftUI

struct More: View {
	@ObservedObject var model: Model
	let path: String
	let dir: Bool
	var top = false

	var body: some View {
		Menu {
			Ops(model: model, path: path, dir: dir, top: top)
		} label: {
			Text("⋮").font(.system(size: 13 * model.scale, weight: .bold)).foregroundStyle(Ink.dim).frame(width: 14 * model.scale, height: 13 * model.scale)
		}
		.menuStyle(.borderlessButton).menuIndicator(.hidden).focusable(false).focusEffectDisabled().frame(width: 14 * model.scale, height: 13 * model.scale).fixedSize().cursor(.pointingHand)
		.tip("File and folder actions")
	}
}

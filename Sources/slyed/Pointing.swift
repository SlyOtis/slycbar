import AppKit
import SwiftUI

extension Model {
	func point(at path: String) {
		pointed = path
		palette = "order"
		query = ""
	}
}

struct PlanTarget: View {
	@ObservedObject var model: Model

	var body: some View {
		if model.palette == "order", !model.pointed.isEmpty {
			let project = model.roots.contains(model.pointed) || model.pointed == model.root
			var isFolder: ObjCBool = false
			let kind = project ? "project" : FileManager.default.fileExists(atPath: model.pointed, isDirectory: &isFolder) && isFolder.boolValue ? "folder" : "file"
			HStack(spacing: 4) {
				Image(systemName: project ? "shippingbox" : kind == "folder" ? "folder" : "doc").foregroundStyle(Ink.dim)
				Text((project ? (model.pointed as NSString).lastPathComponent : model.relative(model.pointed)) + " · " + kind).lineLimit(1).truncationMode(.head)
			}
			.font(.system(size: 11, design: .monospaced))
			.padding(.horizontal, 6).padding(.vertical, 3)
			.background(RoundedRectangle(cornerRadius: Ink.chip).fill(Ink.well))
			.overlay(RoundedRectangle(cornerRadius: Ink.chip).strokeBorder(Ink.line, lineWidth: 1))
			.tip("The order is planned on this " + kind)
		}
	}
}

extension Host {
	@objc func goPlan(_ sender: Any?) {
		let held = model.roots + [model.root]
		let target = !model.selected.isEmpty && held.contains(where: { !$0.isEmpty && (model.selected == $0 || model.selected.hasPrefix($0 + "/")) }) ? model.selected : model.root
		model.point(at: target)
	}
}

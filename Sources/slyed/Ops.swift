import AppKit
import SwiftUI

struct Ops: View {
	@ObservedObject var model: Model
	let path: String
	let dir: Bool
	var top = false

	var body: some View {
		let folder = dir ? path : (path as NSString).deletingLastPathComponent
		Button("New File…") { model.make(folder, false) }
		Button("New Folder…") { model.make(folder, true) }
		Divider()
		if top {
			Button("Go to Parent Folder") { model.up() }
			Menu("Go Up To") {
				ForEach(model.above(), id: \.self) { parent in
					Button(model.short(parent)) { model.climb(parent) }
				}
			}
			Button(model.atlas == path ? "Hide Code Graph" : "Code Graph") { model.chart(path) }
			Button(model.screen == "changelog" ? "Close Changelog" : "Changelog") { model.openChangelog() }
			Button(model.screen == "design" ? "Close Designer" : "Designer") { model.openDesign() }
			Button(model.screen == "scout" ? "Close Inspiration" : "Inspiration") { model.openScout() }
			Button(model.screen == "project" ? "Close Project Settings" : "Project Settings") { model.openProject() }
			Button(model.screen == "worktrees" ? "Close Worktrees" : "Worktrees") { model.openWorktrees() }
			Switches(model: model)
			Button("Open Folder…") { model.choose() }
			if model.roots.count > 1 {
				Button("Close This Project") { model.drop(path) }
			}
		} else {
			if dir {
				Button("Go Into This Folder") { model.enter(path) }
				Button("Open as a Project") { model.ask(path) }
			} else {
				Button("Index Now") { model.indexNow(path) }
				Button(model.inspected == path ? "Hide Function Graph" : "Inspect Function Graph") { model.inspect(path) }
				Divider()
			}
			Button("Rename…") { model.rename(path) }
			Button("Duplicate") { model.duplicate(path) }
			Button("Move to Trash") { model.trash(path) }
			Gate(model: model, kind: "path", target: model.relative(path), title: dir ? "this folder" : "this file")
		}
		Divider()
		Button("Copy Path") { copy(path) }
		Button("Copy Relative Path") { copy(model.relative(path)) }
		Button("Copy Name") { copy((path as NSString).lastPathComponent) }
		Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
	}
}

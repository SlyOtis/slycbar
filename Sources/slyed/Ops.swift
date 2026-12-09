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
			Button(model.screen == "changelog" ? "Close Changelog" : "Generate Changelog") { model.openChangelog() }
			Button(model.screen == "design" ? "Close Designer" : "Designer") { model.openDesign() }
			Button(model.screen == "scout" ? "Close Inspiration" : "Inspiration") { model.openScout() }
			Button(model.screen == "project" ? "Close Project Settings" : "Project Settings") { model.openProject() }
			Button(model.screen == "git" ? "Close Git" : "Git") { model.openGit() }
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
				Divider()
			}
			Button("Rename…") { model.rename(path) }
			Button("Duplicate") { model.duplicate(path) }
			Button("Move to Trash") { model.trash(path) }
			Button(dir ? "Folder Settings…" : "File Settings…") {
				model.scoped = ["path", model.relative(path), dir ? "folder" : "file"]
				model.openProject()
			}
		}
		Button(model.inspected == path ? "Hide Architecture" : "Show Architecture") { model.inspect(path) }
		Divider()
		Button("Copy Path") { copy(path) }
		Button("Copy Relative Path") { copy(model.relative(path)) }
		Button("Copy Name") { copy((path as NSString).lastPathComponent) }
		Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
	}
}

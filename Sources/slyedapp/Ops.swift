import AppKit
import SwiftUI

struct Ops: View {
	@ObservedObject var model: Model
	let path: String
	let dir: Bool
	var top = false

	var body: some View {
		let folder = dir ? path : (path as NSString).deletingLastPathComponent
		let name = (path as NSString).lastPathComponent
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
			Button(model.screen == "changelog" ? "Close Changelog" : "Generate Changelog") { model.openChangelog() }
			Button(model.screen == "design" ? "Close Designer" : "Designer") { model.openDesign() }
			Button(model.screen == "scout" ? "Close Inspiration" : "Inspiration") { model.openScout() }
			Button(model.screen == "project" ? "Close Project Settings" : "Project Settings") { model.openProject() }
			Button(model.screen == "git" ? "Close Git" : "Git") { model.openGit() }
			Button("Index Now") { model.indexNow(path) }
			Button("Open Folder…") { model.choose() }
			if model.roots.count > 1 {
				Button("Close This Project") { model.drop(path) }
			}
		} else {
			Button("Open") {
				if dir {
					model.open.insert(path)
				} else {
					model.ask(path)
				}
			}
			Button("Open in Default App") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
			if !dir, !model.file.isEmpty, path != model.file {
				Button("Open Side by Side") { model.side(path) }
			}
			if dir {
				Button("Go Into This Folder") { model.enter(path) }
				Button("Open as a Project") { model.ask(path) }
				Button("Index Now") { model.indexNow(path) }
			}
			Divider()
			Button("Cut") { model.clip(path, true) }
			Button("Copy") { model.clip(path, false) }
			Button(dir ? "Paste into This Folder" : "Paste") { model.paste(folder) }
				.disabled(!NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]))
			Divider()
			Button("Rename…") { model.rename(path) }
			Button("Duplicate") { model.duplicate(path) }
			Button("Move to…") { model.relocate(path) }
			Button("Move to Trash") { model.trash(path) }
			Button("Delete…") { model.remove(path) }
			Button(dir ? "Folder Settings…" : "File Settings…") {
				model.scoped = ["path", model.relative(path), dir ? "folder" : "file"]
				model.openProject()
			}
		}
		Divider()
		Button("Refresh") { model.renew(path) }
		if !top {
			Button(model.depot.armedGit == "reset " + name ? "Click Again to Reset" : "Reset…") { model.discard(path) }
		}
		Divider()
		Button(model.inspected == path ? "Hide Architecture" : "Show Architecture") { model.inspect(path) }
		Button(model.graphed == path ? "Hide Code Graph" : "Code Graph") { model.graph(path) }
		Button(top ? "Plan on This Project…" : dir ? "Plan on This Folder…" : "Plan on This File…") { model.point(at: path) }
		Divider()
		Button("Copy Path") { copy(path) }
		Button("Copy Relative Path") { copy(model.relative(path)) }
		Button("Copy Name") { copy((path as NSString).lastPathComponent) }
		Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
	}
}

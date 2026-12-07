import AppKit
import SwiftUI

struct ProjectBar: View {
	@ObservedObject var model: Model

	var body: some View {
		let standing = model.standing
		HStack(spacing: 7) {
			Text((standing.root as NSString).lastPathComponent).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).layoutPriority(-1)
			Text(standing.state.isEmpty ? "waits on the choice, nothing runs until it is made" : standing.state == "on" ? "on" : "off, nothing runs here").font(.system(size: 11)).foregroundStyle(standing.state == "on" ? Ink.dim : Ink.accent).lineLimit(1).layoutPriority(-1)
			Spacer(minLength: 6)
			Pill(title: "Worktrees \(model.worktrees.count)", on: false) { model.openWorktrees() }
				.tip("Every linked worktree of every project, with its branch, task and what is stale")
			Toggle("slycbar here", isOn: Binding(get: { standing.state == "on" }, set: { model.allow("", $0) })).toggleStyle(.switch).controlSize(.small).font(.system(size: 11))
				.tip("Off stops every part for every session in this repo at once; on picks up where it was, nothing is deleted")
		}
	}
}

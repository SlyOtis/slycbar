import AppKit
import SwiftUI

struct GitBar: View {
	@ObservedObject var model: Model
	@ObservedObject var depot: Depot
	@ObservedObject var grove: Grove

	var body: some View {
		let stale = model.worktrees.filter(\.stale).map(\.path)
		let verb = depot.state == "merging" ? "merge" : depot.state == "rebasing" ? "rebase" : "cherry-pick"
		HStack(spacing: 7) {
			if !model.top.isEmpty {
				Text(depot.branch.isEmpty ? "detached" : depot.branch).font(.system(size: 11, weight: .semibold, design: .monospaced)).lineLimit(1).truncationMode(.middle).layoutPriority(-1).tip(depot.dir)
				if !depot.tracking.isEmpty {
					Text(depot.tracking).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).layoutPriority(-1)
				}
				if !depot.state.isEmpty {
					Text(depot.state).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.bad).padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Ink.bad.opacity(0.16))).lineLimit(1).fixedSize()
					Pill(title: "continue", on: false) { depot.git([verb, "--continue"], "") }
					Pill(title: "abort", on: false) { depot.git([verb, "--abort"], "abort the " + depot.state) }
				}
				Icon(name: "arrow.triangle.2.circlepath", tip: "Fetch from every remote and prune") { depot.git(["fetch", "--all", "--prune"], "") }
				Icon(name: "arrow.down", tip: "Pull, fast forward only") { depot.git(["pull", "--ff-only"], "") }
				Icon(name: "arrow.up", tip: "Push the current branch") { depot.git(["push"], "") }
			}
			Icon(name: "magnifyingglass", on: !grove.query.isEmpty, tip: "Search the branch, repo and task") { model.seek() }
			Toggles {
				ForEach(Grove.views, id: \.0) { one in
					Icon(name: one.1, on: grove.view == one.0, tip: one.2) { grove.view = one.0 }
				}
			}
			if grove.view == "cards" {
				let open = grove.unfolded(grove.shown(model.worktrees))
				Icon(name: open ? "rectangle.compress.vertical" : "rectangle.expand.vertical", tip: open ? "Fold every repo and worktree" : "Open every repo and its worktrees") { grove.fold(grove.shown(model.worktrees)) }
			}
			Button { model.untree(stale) } label: {
				Label("Remove stale \(stale.count)", systemImage: "trash").font(.system(size: 11, weight: .medium)).foregroundStyle(stale.isEmpty ? Ink.dim : Ink.bad).lineLimit(1)
					.padding(.horizontal, 8).padding(.vertical, 2).overlay(Capsule().strokeBorder(stale.isEmpty ? Ink.line : Ink.bad.opacity(0.6), lineWidth: 1))
			}
			.buttonStyle(.plain).focusable(false).disabled(stale.isEmpty).fixedSize()
			.tip("Remove the \(stale.count) stale worktrees: merged, clean and their task done; git refuses a dirty or locked one")
			Icon(name: "arrow.clockwise", tip: "Read the worktrees and the repository again") {
				grove.load()
				depot.load()
			}
		}
	}
}

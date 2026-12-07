import AppKit
import SwiftUI

struct WorktreeBar: View {
	@ObservedObject var model: Model
	@ObservedObject var grove: Grove

	var body: some View {
		let stale = model.worktrees.filter(\.stale).map(\.path)
		let red = Ink.bad
		HStack(spacing: 7) {
			TextField("Search the branch, repo and task", text: $grove.query).textFieldStyle(.plain).font(.system(size: 12))
				.padding(.horizontal, 7).padding(.vertical, 3).background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well)).frame(minWidth: 90, maxWidth: .infinity)
				.layoutPriority(-1)
			Toggles {
				ForEach(Grove.views, id: \.0) { one in
					Icon(name: one.1, on: grove.view == one.0, tip: one.2) { grove.view = one.0 }
				}
			}
			Button { model.untree(stale) } label: {
				Label("Remove stale \(stale.count)", systemImage: "trash").font(.system(size: 11, weight: .medium)).foregroundStyle(stale.isEmpty ? Ink.dim : red).lineLimit(1)
					.padding(.horizontal, 8).padding(.vertical, 2).overlay(Capsule().strokeBorder(stale.isEmpty ? Ink.line : red.opacity(0.6), lineWidth: 1))
			}
			.buttonStyle(.plain).focusable(false).disabled(stale.isEmpty).fixedSize()
			.tip("Remove the \(stale.count) stale worktrees: merged, clean and their task done; git refuses a dirty or locked one")
			Icon(name: "arrow.clockwise", tip: "Read the worktrees again") { grove.load() }
		}
	}
}

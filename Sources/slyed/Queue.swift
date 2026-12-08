import AppKit
import SwiftUI

struct Queue: View {
	@ObservedObject var model: Model
	@ObservedObject var live: Live

	var body: some View {
		let repo = model.repo
		let focus = live.focus[repo] ?? ""
		let named = Board.domains.contains { $0.0 == focus }
		if !repo.isEmpty {
			Menu {
				ForEach(Board.domains.dropLast(), id: \.0) { domain in
					Toggle(domain.0, isOn: Binding(get: { focus == domain.0 }, set: { _ in model.aim(repo, focus == domain.0 ? "none" : domain.0) }))
				}
				Divider()
				Button("No Focus") { model.aim(repo, "none") }.disabled(!named)
			} label: {
				Label(named ? focus : "focus", systemImage: "scope").labelStyle(.titleAndIcon).font(.system(size: 11, weight: .semibold)).foregroundStyle(named ? Ink.accent : Ink.dim)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand)
			.tip("Focus: the domain first in the queue of " + (repo as NSString).lastPathComponent + ", then frontend, data, access, backend; bugs before features; documentation last")
			Icon(name: "plus.bubble", on: model.requesting, tip: "New request: a task with its kind and domain in " + (repo as NSString).lastPathComponent) { model.requesting = true }
		}
	}
}

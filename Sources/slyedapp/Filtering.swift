import AppKit
import SwiftUI

struct Filtering: View {
	@ObservedObject var model: Model
	@ObservedObject var live: Live

	func head(_ title: String) -> some View {
		Text(title).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
	}

	var body: some View {
		let repo = model.repo
		let focus = live.focus[repo] ?? ""
		let named = Board.domains.contains { $0.0 == focus }
		let kinds = Set(live.cards.map(\.kind).filter { !$0.isEmpty }).sorted()
		let shown = live.cards.filter(model.passes).count
		VStack(alignment: .leading, spacing: 10) {
			HStack(spacing: 8) {
				Image(systemName: "line.3.horizontal.decrease.circle").font(.system(size: 12)).foregroundStyle(Ink.accent)
				Text("Filter the board").font(.system(size: 13, weight: .semibold))
				Text("\(shown) of \(live.cards.count) tasks").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
				Spacer(minLength: 8)
				if !model.kinds.isEmpty || !model.projects.isEmpty {
					Icon(name: "xmark.circle", tip: "Show every type and project") {
						model.kinds = []
						model.projects = []
					}
				}
				Icon(name: "xmark", tip: "Close, esc") { model.filtering = false }
			}
			HStack(spacing: 6) {
				head("TYPE")
				ForEach(kinds, id: \.self) { kind in
					Pill(title: kind, on: model.kinds.contains(kind)) { model.kinds.formSymmetricDifference([kind]) }
						.tip(model.kinds.contains(kind) ? "Shown, click hides " + kind : "Show only " + kind + (model.kinds.isEmpty ? "" : " beside the types picked"))
				}
				Spacer(minLength: 0)
			}
			HStack(spacing: 6) {
				head("PROJECT")
				ScrollView(.horizontal) {
					HStack(spacing: 6) {
						ForEach(live.repos, id: \.self) { path in
							Pill(title: (path as NSString).lastPathComponent, on: model.projects.contains(path)) { model.projects.formSymmetricDifference([path]) }
								.tip(model.projects.contains(path) ? "Shown, click hides " + model.short(path) : "Show only " + model.short(path) + (model.projects.isEmpty ? "" : " beside the projects picked"))
						}
					}
				}
				.scrollIndicators(.never)
			}
			if !repo.isEmpty {
				HStack(spacing: 6) {
					head("FOCUS")
						.tip("Focus: the domain first in the queue of " + (repo as NSString).lastPathComponent + ", then frontend, data, access, backend; bugs before features; documentation last")
					ForEach(Board.domains.dropLast(), id: \.0) { domain in
						Pill(title: domain.0, on: focus == domain.0) { model.aim(repo, focus == domain.0 ? "none" : domain.0) }
					}
					Pill(title: "none", on: !named) { model.aim(repo, "none") }
					Spacer(minLength: 0)
				}
			}
		}
		.padding(14)
		.foregroundStyle(Ink.fg)
		.focusEffectDisabled()
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: Ink.float))
		.overlay(RoundedRectangle(cornerRadius: Ink.float).strokeBorder(Ink.line, lineWidth: 1))
		.shadow(color: .black.opacity(0.45), radius: 28, y: 10)
		.frame(maxWidth: 640)
	}
}

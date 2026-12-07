import AppKit
import SwiftUI

struct ProjectSection: View {
	@ObservedObject var model: Model

	static let about = ["memory": "the judge, drafts and recall of rulings", "index": "the code store, code graph and Grep context", "tasks": "the task board and its worktrees", "improve": "the daily improve pass",
		"scout": "the feed search the improve pass reads", "guard": "output compression and hints beyond the safety denies", "changelog": "the changelog section", "design": "the designer and the spec agents read"]

	func toggle(_ system: String) -> Binding<Bool> {
		Binding(get: { model.standing.on(system) }, set: { model.allow(system, $0) })
	}

	var body: some View {
		let standing = model.standing
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 7) {
				Image(systemName: "switch.2").font(.system(size: 12)).foregroundStyle(Ink.accent)
				Text("slycbar for " + (standing.root as NSString).lastPathComponent).font(.system(size: 13, weight: .semibold))
				Text(standing.state.isEmpty ? "waits on the choice, nothing runs until it is made" : standing.state == "on" ? "on" : "off, nothing runs here").font(.system(size: 11)).foregroundStyle(standing.state == "on" ? Ink.dim : Ink.accent)
				Spacer(minLength: 6)
				Pill(title: "Worktrees \(model.worktrees.count)", on: false) { model.openWorktrees() }
					.tip("Every linked worktree of every project, with its branch, task and what is stale")
				Toggle("slycbar here", isOn: Binding(get: { standing.state == "on" }, set: { model.allow("", $0) })).toggleStyle(.switch).controlSize(.small).font(.system(size: 11))
					.tip("Off stops every part for every session in this repo at once; on picks up where it was, nothing is deleted")
				Icon(name: "xmark", tip: "Close, esc") { model.screen = "" }
			}
			ScrollView {
				VStack(alignment: .leading, spacing: 4) {
					LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 8)], alignment: .leading, spacing: 6) {
						ForEach(Standing.systems, id: \.self) { system in
							HStack(spacing: 6) {
								Toggle(system, isOn: toggle(system)).toggleStyle(.switch).controlSize(.mini).font(.system(size: 12, weight: .medium)).disabled(standing.state != "on")
								Text(ProjectSection.about[system] ?? "").font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(2)
							}
							.padding(6).frame(maxWidth: .infinity, alignment: .leading)
							.background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.04)))
						}
					}
					Text("LEFT OUT · \(standing.rules.count)").font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).padding(.top, 6)
					if standing.rules.isEmpty {
						Text("Nothing is left out. Every item's right click menu leaves it out of the parts it reaches.").font(.system(size: 11)).foregroundStyle(Ink.dim)
					}
					ForEach(standing.rules) { rule in
						HStack(spacing: 6) {
							Text(rule.kind).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.accent).frame(width: 52, alignment: .leading)
							Text(rule.target).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
							Spacer(minLength: 4)
							Text(rule.systems.isEmpty ? "every part" : rule.systems.joined(separator: ", ")).font(.system(size: 10.5)).foregroundStyle(Ink.dim)
							Act(name: "trash", tip: "Include it again", danger: true) { model.unrule(rule.id) }
						}
						.padding(.horizontal, 6).padding(.vertical, 3)
						.background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.03)))
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
			}
			.scrollIndicators(.visible)
			.frame(maxHeight: .infinity)
		}
		.modifier(Screen(model: model))
	}
}

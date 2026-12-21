import AppKit
import SwiftUI
import Chrome

struct ProjectSection: View {
	@ObservedObject var model: Model
	let window: CGSize

	static let about = ["memory": "the judge, drafts and recall of rulings", "index": "the code store, code graph and Grep context", "tasks": "the task board and its worktrees", "improve": "the daily improve pass",
		"scout": "the feed search the improve pass reads", "guard": "output compression and hints beyond the safety denies", "changelog": "the changelog section", "design": "the designer and the spec agents read"]

	func toggle(_ system: String) -> Binding<Bool> {
		Binding(get: { model.standing.on(system) }, set: { model.allow(system, $0) })
	}

	var body: some View {
		let standing = model.standing
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "switch.2").font(.system(size: 12)).foregroundStyle(standing.state.isEmpty && !standing.root.isEmpty ? Ink.warn : Ink.accent)
				Text("Project Settings").font(.system(size: 13, weight: .semibold))
				Text((standing.root as NSString).lastPathComponent).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).layoutPriority(-1)
				Text(standing.state.isEmpty ? "waits on the choice, nothing runs until it is made" : standing.state == "on" ? "on" : "off, nothing runs here").font(.system(size: 11)).foregroundStyle(standing.state == "on" ? Ink.dim : Ink.accent).lineLimit(1).layoutPriority(-1)
				Spacer(minLength: 8)
				Pill(title: "Worktrees \(model.worktrees.count)", on: false) { model.openGit() }
					.tip("Every linked worktree of every project, with its branch, task and what is stale")
				Toggle("slycbar here", isOn: Binding(get: { standing.state == "on" }, set: { model.allow("", $0) })).toggleStyle(.switch).cursor(.pointingHand).controlSize(.small).font(.system(size: 11))
					.tip("Off stops every part for every session in this repo at once; on picks up where it was, nothing is deleted")
				Icon(name: "xmark", tip: "Close, esc or ⌘W") {
					model.scoped = []
					model.screen = ""
				}
			}
			.padding(.horizontal, 14).padding(.vertical, 10)
			Rectangle().fill(Ink.line).frame(height: 1)
			ScrollView {
				VStack(alignment: .leading, spacing: 0) {
					if model.scoped.count == 3 {
						HStack(spacing: 6) {
							Text("THIS " + model.scoped[2].uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
							Text(model.scoped[1]).font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.accent).lineLimit(1).truncationMode(.head)
						}
						.padding(.top, 2)
						ForEach(Standing.reach[model.scoped[0]] ?? [], id: \.self) { system in
							let out = standing.leaves(model.scoped[0], model.scoped[1], system)
							HStack(spacing: 6) {
								VStack(alignment: .leading, spacing: 1) {
									Text(system).font(.system(size: 12, weight: .medium)).lineLimit(1)
									Text(out ? "left out for this " + model.scoped[2] : "included").font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
								}
								Spacer(minLength: 6)
								Toggle("", isOn: Binding(get: { !out }, set: { _ in model.gate(model.scoped[0], model.scoped[1], system, out) })).labelsHidden().toggleStyle(.switch).cursor(.pointingHand).controlSize(.mini).disabled(standing.state != "on" || !standing.on(system))
							}
							.padding(.horizontal, 4).padding(.vertical, 3).frame(maxWidth: .infinity, alignment: .leading)
						}
						Rectangle().fill(Ink.line).frame(height: 1).padding(.vertical, 6)
					}
					Text("PARTS").font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).padding(.top, 2)
					ForEach(Standing.systems, id: \.self) { system in
						HStack(spacing: 6) {
							VStack(alignment: .leading, spacing: 1) {
								Text(system).font(.system(size: 12, weight: .medium)).lineLimit(1)
								Text(ProjectSection.about[system] ?? "").font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail)
							}
							Spacer(minLength: 6)
							Toggle("", isOn: toggle(system)).labelsHidden().toggleStyle(.switch).cursor(.pointingHand).controlSize(.mini).disabled(standing.state != "on")
						}
						.padding(.horizontal, 4).padding(.vertical, 3).frame(maxWidth: .infinity, alignment: .leading)
					}
					LoopSection(model: model)
					Text("LEFT OUT · \(standing.rules.count)").font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).padding(.top, 6)
					if standing.rules.isEmpty {
						Text("Nothing is left out. Every item's right click menu leaves it out of the parts it reaches.").font(.system(size: 11)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 3)
					}
					ForEach(standing.rules) { rule in
						HStack(spacing: 6) {
							Text(rule.kind).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.accent).frame(width: 52, alignment: .leading)
							Text(rule.target).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
							Spacer(minLength: 4)
							Text(rule.systems.isEmpty ? "every part" : rule.systems.joined(separator: ", ")).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
							Act(name: "trash", tip: "Include it again", danger: true) { model.unrule(rule.id) }
						}
						.padding(.horizontal, 4).padding(.vertical, 3)
					}
				}
				.padding(10).frame(maxWidth: .infinity, alignment: .leading)
				.background(Thin())
			}
			.scrollIndicators(.visible)
			.frame(maxHeight: window.height * 0.7)
			.fixedSize(horizontal: false, vertical: true)
		}
		.modifier(Dialog(model: model, window: window, share: 0.45, least: 520, most: 640))
	}
}

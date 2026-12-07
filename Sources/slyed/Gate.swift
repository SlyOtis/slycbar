import AppKit
import SwiftUI

struct Gate: View {
	@ObservedObject var model: Model
	let kind: String
	let target: String
	let title: String

	var body: some View {
		if !target.isEmpty, !model.standing.root.isEmpty {
			Menu("slycbar · " + title) {
				if model.standing.state != "on" {
					Text(model.standing.state.isEmpty ? "This project waits on the slycbar choice" : "slycbar is off for this project")
				}
				ForEach(Standing.reach[kind] ?? [], id: \.self) { system in
					let out = model.standing.leaves(kind, target, system)
					Button((out ? "Include in " : "Leave out of ") + system + (out ? " (left out now)" : " (included now)") + (model.standing.on(system) ? "" : ", " + system + " is off here")) { model.gate(kind, target, system, out) }
				}
				if let rule = model.standing.rule(kind, target), rule.target != target {
					Text("Left out through " + rule.kind + " " + rule.target)
				}
			}
		}
	}
}

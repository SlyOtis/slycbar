import AppKit
import SwiftUI

struct Switches: View {
	@ObservedObject var model: Model

	var body: some View {
		Menu("slycbar for This Project") {
			Text(model.standing.state.isEmpty ? "Not set up yet, every part waits on the choice" : model.standing.state == "on" ? "On" : "Off, nothing runs here")
			Button(model.standing.state == "on" ? "Turn slycbar Off Here" : "Turn slycbar On Here") { model.allow("", model.standing.state != "on") }
			Divider()
			ForEach(Standing.systems, id: \.self) { system in
				Button((model.standing.on(system) ? "Exclude " : "Include ") + system + (model.standing.on(system) ? " (on now)" : " (off now)")) { model.allow(system, !model.standing.on(system)) }
			}
			Divider()
			Button("Project Settings…") { model.openProject() }
		}
	}
}

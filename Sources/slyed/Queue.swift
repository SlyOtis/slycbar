import AppKit
import SwiftUI

struct Queue: View {
	@ObservedObject var model: Model
	@ObservedObject var live: Live

	var body: some View {
		let focus = live.focus[model.repo] ?? ""
		let named = Board.domains.contains { $0.0 == focus }
		Icon(name: "line.3.horizontal.decrease.circle", on: named || !model.filter.isEmpty || !model.kinds.isEmpty || !model.projects.isEmpty, tip: "Filter the board: the tasks by type and project, and the focus domain first in the queue") { model.filtering = true }
	}
}

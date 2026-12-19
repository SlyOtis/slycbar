import AppKit
import SwiftUI

struct Queue: View {
	@ObservedObject var model: Model
	@ObservedObject var live: Live

	var body: some View {
		Icon(name: "line.3.horizontal.decrease.circle", on: model.filtering, tip: "Filter the board: the tasks by type and project, and the focus domain first in the queue") { model.filtering = true }
	}
}

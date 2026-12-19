import AppKit
import SwiftUI

struct MemoryBar: View {
	var model: Model
	@ObservedObject var recall: Recall

	var body: some View {
		HStack(spacing: 2) {
			if let picked = recall.stores.first(where: { $0.id == recall.store }), !picked.repo.isEmpty {
				Icon(name: picked.auto ? "bolt.fill" : "bolt.slash", on: picked.auto, tip: picked.auto ? "Auto is on for " + recall.short(picked.label) + ": a lesson the judge is certain of is written at once; click to make lessons wait" : "Auto is off for " + recall.short(picked.label) + ": a lesson the cheapest model is not certain of waits for accept or reject; click to approve them at once") { recall.auto(!picked.auto) }
					.padding(.leading, 6)
			}
			if !recall.busy.isEmpty {
				ProgressView().controlSize(.small).padding(.leading, 6)
				Text(recall.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).layoutPriority(-1).padding(.leading, 4)
			}
			Spacer(minLength: 6)
			Icon(name: "plus", tip: "Store a new record in the repo picked on the left, the question is the text in the field") {
				let text = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
				recall.blank()
				recall.q = text
				model.pulse.draft = ""
			}
			Icon(name: "arrow.clockwise", tip: "Read every store again") { recall.load() }
		}
	}
}

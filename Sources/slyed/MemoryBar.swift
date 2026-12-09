import AppKit
import SwiftUI

struct MemoryBar: View {
	var model: Model
	@ObservedObject var recall: Recall

	var body: some View {
		HStack(spacing: 2) {
			if recall.drafts || !recall.told.isEmpty {
				Icon(name: "tray.and.arrow.down", on: recall.drafts, tip: recall.drafts ? "Back to the records" : "Drafts: the lessons the judge proposed, waiting and auto approved, to accept, reject, edit or supersede") { recall.drafts.toggle() }
					.overlay(alignment: .topTrailing) { Tally(count: recall.told.filter { $0.status == "waiting" }.count) }
					.padding(.leading, 6)
			}
			if let picked = recall.stores.first(where: { $0.id == recall.store }), !picked.repo.isEmpty {
				Icon(name: picked.auto ? "bolt.fill" : "bolt.slash", on: picked.auto, tip: picked.auto ? "Auto is on for " + recall.short(picked.label) + ": a lesson the judge is certain of is written at once and stays listed as auto approved; click to make lessons wait" : "Auto is off for " + recall.short(picked.label) + ": a lesson waits for accept or reject; click to approve them at once") { recall.auto(!picked.auto) }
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

import AppKit
import SwiftUI

struct MemoryBar: View {
	var model: Model
	@ObservedObject var recall: Recall

	var body: some View {
		HStack(spacing: 7) {
			Icon(name: "magnifyingglass", on: !recall.query.isEmpty, tip: "Search every record, words or /regexp/") { model.seek() }
			Menu {
				Button("every domain") { recall.domain = "" }
				ForEach(Recall.domains, id: \.self) { name in
					Button(name) { recall.domain = name }
				}
			} label: {
				Image(systemName: "scope").font(.system(size: 13)).foregroundStyle(recall.domain.isEmpty ? Ink.dim : Ink.accent)
				if !recall.domain.isEmpty {
					Text(recall.domain).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.accent)
				}
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip(recall.domain.isEmpty ? "Every domain; pick one to see only its records" : "Only the records of " + recall.domain)
			Toggles {
				ForEach(Recall.orders, id: \.0) { order in
					Icon(name: order.1, on: recall.order == order.0, tip: order.2) { recall.order = order.0 }
				}
			}
			Toggles {
				Icon(name: "list.bullet", on: !recall.drafts && !recall.graph, tip: "Records: what memory holds") {
						recall.drafts = false
						recall.graph = false
					}
				Icon(name: "tray.and.arrow.down", on: recall.drafts && !recall.graph, tip: "Drafts: the lessons the judge proposed, waiting and auto approved, to accept, reject, edit or supersede") {
						recall.drafts = true
						recall.graph = false
					}
				Icon(name: "circle.hexagongrid", on: recall.graph, tip: "Graph: the records shown, tied to their repo, session, domain and tags") { recall.graph = true }
			}
			let waiting = recall.told.filter { $0.status == "waiting" }.count
			if waiting > 0 {
				Text("\(waiting) waiting").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Color.white)
					.padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Ink.accent))
			}
			if let picked = recall.stores.first(where: { $0.id == recall.store }), !picked.repo.isEmpty {
				Icon(name: picked.auto ? "bolt.fill" : "bolt.slash", on: picked.auto, tip: picked.auto ? "Auto is on for " + recall.short(picked.label) + ": a lesson the judge is certain of is written at once and stays listed as auto approved; click to make lessons wait" : "Auto is off for " + recall.short(picked.label) + ": a lesson waits for accept or reject; click to approve them at once") { recall.auto(!picked.auto) }
			}
			if !recall.busy.isEmpty {
				ProgressView().controlSize(.small)
				Text(recall.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
			}
			Spacer(minLength: 8)
			Icon(name: "plus", tip: "Store a new record in the repo picked on the left") { recall.blank() }
			Icon(name: "wand.and.stars", tip: "Align and clean the repo picked on the left: the judge rewrites every row by its rules and drops what is uncertain, contradicted, restated or about another repo") { recall.align() }
			Icon(name: "arrow.clockwise", tip: "Read every store again") { recall.load() }
		}
	}
}

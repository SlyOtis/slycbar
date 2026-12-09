import AppKit
import SwiftUI

struct InsightBar: View {
	var model: Model
	@ObservedObject var insight: Insight

	var body: some View {
		let named = insight.project.isEmpty ? "every project" : (insight.project as NSString).lastPathComponent
		Menu {
			Button((insight.project.isEmpty ? "✓ " : "") + "every project") { insight.project = "" }
			ForEach(insight.projects, id: \.self) { root in
				Button((insight.project == root ? "✓ " : "") + (root as NSString).lastPathComponent) { insight.project = root }
			}
		} label: {
			Label(named, systemImage: "shippingbox").labelStyle(.titleAndIcon).font(.system(size: 11, weight: insight.project.isEmpty ? .regular : .medium)).foregroundStyle(insight.project.isEmpty ? Ink.dim : Ink.accent).lineLimit(1)
		}
		.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand)
		.tip(insight.project.isEmpty ? "Project: pick one to see the index, memory and the process of that project only" : "Only " + model.short(insight.project) + ", pick every project to see them all")
		Menu {
			ForEach(Insight.ranges, id: \.self) { days in
				Button((insight.range == days ? "✓ " : "") + "\(days) days") { insight.range = days }
			}
		} label: {
			Label("\(insight.range) days", systemImage: "calendar").labelStyle(.titleAndIcon).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
		}
		.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand)
		.tip("Range: every graph on the page shows the last \(insight.range) days, pick 7, 14, 30 or 90")
		Icon(name: "questionmark.bubble", tip: "Questions, Drafts: \(insight.doubt.challenges) memory records wait as a challenge and \(insight.doubt.proposals) agent definition changes are proposed") {
			model.items = "draft"
			model.openQuestions()
		}
		.overlay(alignment: .topTrailing) { Tally(count: insight.doubt.count) }
	}
}

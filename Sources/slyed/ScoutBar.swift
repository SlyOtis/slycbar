import AppKit
import SwiftUI

struct ScoutBar: View {
	var model: Model
	@ObservedObject var lookout: Lookout

	var body: some View {
		HStack(spacing: 7) {
			if lookout.at >= 0, lookout.at < lookout.shown.count {
				Text("\(lookout.at + 1) of \(lookout.shown.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
			}
			Icon(name: "magnifyingglass", on: !lookout.query.isEmpty, tip: "Search the posts and repos, words or /regexp/") { model.seek() }
			Menu {
				Button("every source") { lookout.source = "" }
				ForEach(lookout.sources, id: \.self) { name in
					Button(name) { lookout.source = name }
				}
			} label: {
				Label(lookout.source.isEmpty ? "every source" : lookout.source, systemImage: "antenna.radiowaves.left.and.right").font(.system(size: 11)).lineLimit(1)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand)
			Menu {
				ForEach(Lookout.marks, id: \.0) { one in
					Button(one.1) { lookout.mark = one.0 }
				}
			} label: {
				Label(Lookout.marks.first { $0.0 == lookout.mark }?.1 ?? "every mark", systemImage: "bookmark").font(.system(size: 11)).lineLimit(1)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand)
			Menu {
				Button("every language") { lookout.language = "" }
				ForEach(lookout.languages, id: \.self) { name in
					Button(name) { lookout.language = name }
				}
			} label: {
				Image(systemName: "chevron.left.forwardslash.chevron.right").font(.system(size: 13)).foregroundStyle(lookout.language.isEmpty ? Ink.dim : Ink.accent)
				if !lookout.language.isEmpty {
					Text(lookout.language).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.accent)
				}
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip(lookout.language.isEmpty ? "Every language; pick one to see only its repos" : "Only " + lookout.language)
			Menu {
				Button("every topic") { lookout.topic = "" }
				ForEach(lookout.topics, id: \.self) { name in
					Button(name) { lookout.topic = name }
				}
			} label: {
				Image(systemName: "number").font(.system(size: 13)).foregroundStyle(lookout.topic.isEmpty ? Ink.dim : Ink.accent)
				if !lookout.topic.isEmpty {
					Text(lookout.topic).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.accent)
				}
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip(lookout.topic.isEmpty ? "Every topic; the forty most used are listed" : "Only the topic " + lookout.topic)
			Menu {
				ForEach(Lookout.analyses, id: \.0) { one in
					Button(one.1) { lookout.analysis = one.0 }
				}
			} label: {
				Image(systemName: "doc.text.magnifyingglass").font(.system(size: 13)).foregroundStyle(lookout.analysis.isEmpty ? Ink.dim : Ink.accent)
				if !lookout.analysis.isEmpty {
					Text(Lookout.analyses.first { $0.0 == lookout.analysis }?.1 ?? "").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.accent)
				}
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("What the analysis found: analysed or not, a point worth taking, or only what is not for us")
			if !lookout.busy.isEmpty {
				ProgressView().controlSize(.small)
				Text(lookout.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).layoutPriority(-1)
			}
			Toggles {
				Icon(name: "scope", on: lookout.order == "relevance", tip: "Relevance: analysed with a point worth taking first, then the highest score and growth") { lookout.order = "relevance" }
				Icon(name: "sparkle", on: lookout.order == "new", tip: "New first") { lookout.order = "new" }
				Icon(name: "chart.line.uptrend.xyaxis", on: lookout.order == "rising", tip: "Rising: the most growth per day first") { lookout.order = "rising" }
				Icon(name: "star", on: lookout.order == "top", tip: "Stars: the most stars first") { lookout.order = "top" }
			}
		}
	}
}

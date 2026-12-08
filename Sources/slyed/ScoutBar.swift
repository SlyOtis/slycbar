import AppKit
import SwiftUI

struct ScoutBar: View {
	var model: Model
	@ObservedObject var lookout: Lookout

	var body: some View {
		HStack(spacing: 7) {
			if lookout.at >= 0, lookout.at < lookout.shown.count {
				Text("\(lookout.at + 1) of \(lookout.shown.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
					.tip("The selected item of the items shown; the arrow keys move it, esc clears it")
			} else if lookout.filtered {
				Text("\(lookout.shown.count) of \(lookout.items.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
					.tip("The items that pass the filters of all the items read")
			}
			Menu {
				Button("every source") { lookout.source = "" }
				ForEach(lookout.sources, id: \.self) { name in
					Button(name) { lookout.source = name }
				}
			} label: {
				Label(lookout.source.isEmpty ? "every source" : lookout.source, systemImage: "antenna.radiowaves.left.and.right").font(.system(size: 11)).lineLimit(1)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip(lookout.source.isEmpty ? "Every source; pick a subreddit, a search or a trending list to see only its items" : "Only the items of " + lookout.source)
			Menu {
				ForEach(Lookout.marks, id: \.0) { one in
					Button(one.1) { lookout.mark = one.0 }
				}
			} label: {
				Label(Lookout.marks.first { $0.0 == lookout.mark }?.1 ?? "every mark", systemImage: "bookmark").font(.system(size: 11)).lineLimit(1)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("The mark of an item: to look at, analysed, seen or unmarked")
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
				Button("every topic") { lookout.tags = [] }
				ForEach(lookout.topics, id: \.self) { name in
					Toggle(name, isOn: Binding(get: { lookout.tags.contains(name) }, set: { _ in lookout.tags.formSymmetricDifference([name]) }))
				}
			} label: {
				Image(systemName: "number").font(.system(size: 13)).foregroundStyle(lookout.tags.isEmpty ? Ink.dim : Ink.accent)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("Topics: pick several to keep only the items that carry all of them; the forty most used are listed, a topic chip on a tile or in the panel adds one")
			ForEach(lookout.tags.sorted(), id: \.self) { tag in
				Pill(title: tag + " ×", on: true) { lookout.tags.remove(tag) }.tip("Drop the topic " + tag + " from the filter")
			}
			Menu {
				ForEach(Lookout.reaches, id: \.0) { one in
					Button(one.1) { lookout.stars = one.0 }
				}
			} label: {
				Image(systemName: "chart.bar").font(.system(size: 13)).foregroundStyle(lookout.stars == 0 ? Ink.dim : Ink.accent)
				if lookout.stars > 0 {
					Text(Lookout.reaches.first { $0.0 == lookout.stars }?.1 ?? "").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.accent)
				}
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("Popularity: keep only the items with at least this many stars or points")
			Icon(name: "arrow.up.right", on: lookout.rising, tip: lookout.rising ? "Rising only is on: the items that gained stars since they were first seen; click to show all" : "Rising only: keep the items that gained stars since they were first seen") { lookout.rising.toggle() }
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
			if lookout.filtered {
				Icon(name: "xmark.circle", tip: "Clear every filter: source, mark, language, topics, popularity, rising and analysis") { lookout.clear() }
			}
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

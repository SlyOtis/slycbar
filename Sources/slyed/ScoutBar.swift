import AppKit
import SwiftUI

struct ScoutBar: View {
	var model: Model
	@ObservedObject var lookout: Lookout

	func label(_ icon: String, _ text: String, _ on: Bool) -> some View {
		Label(text, systemImage: icon).labelStyle(.titleAndIcon).font(.system(size: 11, weight: on ? .medium : .regular)).foregroundStyle(on ? Ink.accent : Ink.dim).lineLimit(1)
	}

	var divider: some View {
		Rectangle().fill(Ink.line).frame(width: 1, height: 14)
	}

	var body: some View {
		let tagged = lookout.tags.sorted()
		HStack(spacing: 9) {
			if lookout.at >= 0, lookout.at < lookout.shown.count {
				Text("\(lookout.at + 1) of \(lookout.shown.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
					.tip("The selected item of the items shown; the arrow keys move it, esc clears it")
			} else {
				Text(lookout.filtered ? "\(lookout.shown.count) of \(lookout.items.count)" : "\(lookout.items.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
					.tip(lookout.filtered ? "The items that pass the filters of all the items read" : "The items read")
			}
			divider
			Menu {
				Button("every source") { lookout.source = "" }
				ForEach(lookout.sources, id: \.self) { name in
					Button(name) { lookout.source = name }
				}
			} label: {
				label("antenna.radiowaves.left.and.right", lookout.source.isEmpty ? "source" : lookout.source, !lookout.source.isEmpty)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip(lookout.source.isEmpty ? "Source: pick a subreddit, a search or a trending list to see only its items" : "Only the items of " + lookout.source)
			Menu {
				ForEach(Lookout.marks, id: \.0) { one in
					Button(one.1) { lookout.mark = one.0 }
				}
			} label: {
				label("bookmark", lookout.mark.isEmpty ? "mark" : Lookout.marks.first { $0.0 == lookout.mark }?.1 ?? "mark", !lookout.mark.isEmpty)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("Mark: to look at, analysed, seen or unmarked")
			Menu {
				Button("every tag") { lookout.tags = [] }
				ForEach(lookout.topics, id: \.self) { name in
					Toggle(name, isOn: Binding(get: { lookout.tags.contains(name) }, set: { _ in lookout.tags.formSymmetricDifference([name]) }))
				}
			} label: {
				label("tag", tagged.isEmpty ? "tags" : tagged[0] + (tagged.count > 1 ? " +\(tagged.count - 1)" : ""), !tagged.isEmpty)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand)
			.tip(tagged.isEmpty ? "Tags: pick several to keep only the items that carry all of them; the forty most used are listed, and a tag chip on a tile or in the panel adds one" : "Only items tagged " + tagged.joined(separator: ", "))
			Menu {
				Button("every language") { lookout.language = "" }
				ForEach(lookout.languages, id: \.self) { name in
					Button(name) { lookout.language = name }
				}
			} label: {
				label("chevron.left.forwardslash.chevron.right", lookout.language.isEmpty ? "language" : lookout.language, !lookout.language.isEmpty)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip(lookout.language.isEmpty ? "Language: pick one to see only its repos" : "Only " + lookout.language)
			Menu {
				ForEach(Lookout.reaches, id: \.0) { one in
					Button(one.1) { lookout.stars = one.0 }
				}
				Divider()
				Toggle("rising only", isOn: Binding(get: { lookout.rising }, set: { lookout.rising = $0 }))
				Toggle("AI repositories only", isOn: Binding(get: { lookout.minded }, set: { lookout.minded = $0 }))
			} label: {
				label("star", (lookout.stars == 0 ? "stars" : Lookout.reaches.first { $0.0 == lookout.stars }?.1 ?? "stars") + (lookout.rising ? " · rising" : "") + (lookout.minded ? " · AI" : ""), lookout.stars > 0 || lookout.rising || lookout.minded)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("Popularity: keep only the items with at least this many stars or points, and with rising only, the ones that gained stars since they were first seen")
			Menu {
				ForEach(Lookout.analyses, id: \.0) { one in
					Button(one.1) { lookout.analysis = one.0 }
				}
			} label: {
				label("doc.text.magnifyingglass", lookout.analysis.isEmpty ? "analysis" : Lookout.analyses.first { $0.0 == lookout.analysis }?.1 ?? "analysis", !lookout.analysis.isEmpty)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("Analysis: analysed or not, a point worth taking, or only what is not for us")
			if lookout.filtered {
				Icon(name: "xmark.circle", tip: "Clear every filter: source, mark, tags, language, popularity and analysis") { lookout.clear() }
			}
			divider
			Toggles {
				Icon(name: "flame", on: lookout.order == "week", tip: "Sort by this week: the most stars or points gained in the last seven days first") { lookout.order = "week" }
				Icon(name: "scope", on: lookout.order == "relevance", tip: "Sort by relevance: analysed with a point worth taking first, then the highest score and growth") { lookout.order = "relevance" }
				Icon(name: "sparkle", on: lookout.order == "new", tip: "Sort by newest first") { lookout.order = "new" }
				Icon(name: "chart.line.uptrend.xyaxis", on: lookout.order == "rising", tip: "Sort by rising: the most growth per day first") { lookout.order = "rising" }
				Icon(name: "star", on: lookout.order == "top", tip: "Sort by stars: the most stars first") { lookout.order = "top" }
			}
			if !lookout.busy.isEmpty {
				ProgressView().controlSize(.small)
				Text(lookout.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).layoutPriority(-1)
			}
		}
	}
}

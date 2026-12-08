import AppKit
import SwiftUI

struct ScoutSection: View {
	@ObservedObject var model: Model
	@ObservedObject var lookout: Lookout

	func growth(_ history: [Int]) -> [Int] {
		zip(history.dropFirst(), history).map { $0 - $1 }
	}

	func tint(_ item: Find) -> Color {
		let tints = [Ink.accent, Ink.info, Ink.good, Ink.warn, Ink.bad, Ink.busy]
		return tints[item.title.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 9973 } % tints.count]
	}

	func picture(_ item: Find) -> some View {
		let parts = item.title.split(separator: "/", maxSplits: 1).map(String.init)
		let owner = parts.count == 2 ? parts[0] : item.source
		let name = parts.count == 2 ? parts[1] : item.title
		return Color.clear.aspectRatio(2, contentMode: .fit)
			.overlay {
				ZStack {
					Rectangle().fill(Ink.tile)
					VStack(alignment: .leading, spacing: 2) {
						Text(owner).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.dim).lineLimit(1)
						Text(name).font(.system(size: 20, weight: .bold)).foregroundStyle(Ink.fg).lineLimit(2).minimumScaleFactor(0.6)
						Spacer(minLength: 0)
						Text(item.language.isEmpty ? item.kind : item.language).font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.dim).lineLimit(1)
					}
					.padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(tint(item).opacity(0.22))
					if !item.image.isEmpty {
						Plate(url: item.image)
					}
				}
			}
			.clipped()
			.clipShape(RoundedRectangle(cornerRadius: Ink.row))
	}

	func card(_ at: Int, _ item: Find) -> some View {
		let current = at == lookout.at
		return VStack(alignment: .leading, spacing: 4) {
			picture(item)
				.overlay(alignment: .topLeading) {
					Text("\(at + 1)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(Color.white)
						.padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(Color.black.opacity(0.55))).padding(4)
				}
				.overlay(alignment: .topTrailing) {
					if !item.mark.isEmpty {
						Text(item.mark == "look" ? "to look at" : item.mark).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color.white)
							.padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(Ink.accent)).padding(4)
					}
				}
			Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
			HStack(spacing: 8) {
				Label("\(item.score)", systemImage: item.kind == "repo" ? "star" : "arrow.up").monospacedDigit()
				Label(String(format: "%+.1f/d", item.growth), systemImage: "chart.line.uptrend.xyaxis").monospacedDigit().foregroundStyle(Ink.dim)
				Spacer(minLength: 0)
				if item.points("worth taking") > 0 {
					Image(systemName: "sparkle").foregroundStyle(Ink.accent).tip("The analysis found \(item.points("worth taking")) to take")
				}
			}
			.font(.system(size: 10, weight: .medium)).lineLimit(1)
			Text(item.description.isEmpty ? " " : item.description).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(2, reservesSpace: true)
			HStack(spacing: 3) {
				ForEach(([item.language] + item.topics.prefix(3)).filter { !$0.isEmpty }, id: \.self) { tag in
					Text(tag).font(.system(size: 9)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 0.5).background(Capsule().fill(Ink.well)).lineLimit(1)
				}
				Spacer(minLength: 0)
			}
			Spacer(minLength: 0)
		}
		.padding(6)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.aspectRatio(0.9, contentMode: .fit)
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(current ? Ink.hover : Ink.tile))
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(current ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture { lookout.at = at }
		.tip(item.url)
		.contextMenu {
			Gate(model: model, kind: "item", target: String(item.id), title: "this item")
			Gate(model: model, kind: "source", target: item.source, title: item.source)
		}
	}

	func detail(_ item: Find) -> some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 8) {
				picture(item)
				Text(item.title).font(.system(size: 13, weight: .semibold)).textSelection(.enabled).cursor(.iBeam)
				Text(item.source + " · first seen " + String(item.first.prefix(10))).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
				HStack(alignment: .bottom, spacing: 10) {
					Label("\(item.score)", systemImage: item.kind == "repo" ? "star" : "arrow.up").font(.system(size: 11, weight: .medium)).monospacedDigit()
					if item.history.count > 1 {
						Spark(title: "growth", values: growth(item.history)).tip(item.history.map(String.init).joined(separator: " → "))
					}
					Spacer(minLength: 0)
				}
				if !item.description.isEmpty {
					Text(item.description).font(.system(size: 11)).foregroundStyle(Ink.dim).textSelection(.enabled).cursor(.iBeam)
				}
				if !([item.language] + item.topics).filter({ !$0.isEmpty }).isEmpty {
					Text(([item.language] + item.topics).filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 10)).foregroundStyle(Ink.dim)
				}
				HStack(spacing: 2) {
					Act(name: "safari", tip: "Open in Slyb") { lookout.open(item) }
					if !item.image.isEmpty {
						Act(name: "photo.badge.plus", tip: "Add the image to the designer board of this project") { lookout.board(item) }
					}
					if item.kind == "repo" || item.url.contains("github.com/") {
						Act(name: "doc.text.magnifyingglass", tip: "Analyse now: shallow clone and a findings note against slycbar") { lookout.analyse(item) }
					}
				}
				Rectangle().fill(Ink.line).frame(height: 1)
				if item.note.isEmpty {
					Text("Not analysed yet.").font(.system(size: 11)).foregroundStyle(Ink.dim)
				} else {
					Text((try? AttributedString(markdown: item.note, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(item.note)).font(.system(size: 11)).foregroundStyle(Ink.fg).textSelection(.enabled).cursor(.iBeam)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.scrollIndicators(.visible)
	}

	var body: some View {
		let shown = lookout.shown
		let item = lookout.at >= 0 && lookout.at < shown.count ? shown[lookout.at] : nil
		VStack(alignment: .leading, spacing: 6) {
			GeometryReader { area in
				HStack(alignment: .top, spacing: 0) {
					ScrollViewReader { proxy in
						ScrollView {
							if shown.isEmpty {
								Text(lookout.items.isEmpty ? "Nothing fetched yet. slybar scout fetch reads the sources once a day; slybar tasks next starts it when it is due." : "Nothing matches.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading)
							}
							LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 300), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) {
								ForEach(Array(shown.enumerated()), id: \.element.id) { at, one in
									card(at, one).id(at)
								}
							}
						}
						.scrollIndicators(.visible)
						.onChange(of: lookout.at) { _, at in
							withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(at, anchor: .center) }
						}
					}
					.frame(maxWidth: .infinity)
					if let item {
						Rectangle().fill(Ink.line).frame(width: 1).padding(.horizontal, 8)
						detail(item).frame(width: min(max(area.size.width * 0.34, 240), 460))
					}
				}
			}
			.frame(maxHeight: .infinity)
			HStack(spacing: 2) {
				Icon(name: "chevron.up", tip: "Previous, ⌥↑") { model.stepScout(false) }
				Icon(name: "chevron.down", tip: "Next, ⌥↓") { model.stepScout(true) }
				if let item {
					Text(item.title).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).padding(.leading, 6)
				}
				Spacer(minLength: 6)
				if let item {
					Verdict(accept: false, on: item.mark == "seen", tip: "Seen, nothing to take", symbol: "eye") { model.judgeScout("seen") }
						.padding(.trailing, 6)
					Verdict(accept: false, on: item.mark == "dropped", tip: "Drop it, ⌥↩") { model.judgeScout("dropped") }
						.padding(.trailing, 6)
					Verdict(accept: true, on: item.mark == "look", tip: "Look at it: marked for analysis, ⌘↩") { model.judgeScout("look") }
				}
			}
			.modifier(Dock())
		}
		.modifier(Screen(model: model))
	}
}

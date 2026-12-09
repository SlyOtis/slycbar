import AppKit
import SwiftUI
import tray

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

	func chip(_ tag: String, _ language: Bool) -> some View {
		let on = language ? lookout.language == tag : lookout.tags.contains(tag)
		return Text(tag).font(.system(size: 9)).foregroundStyle(on ? Ink.fg : Ink.dim).padding(.horizontal, 4).padding(.vertical, 0.5).background(Capsule().fill(on ? Ink.accent : Ink.well)).lineLimit(1)
			.contentShape(Capsule()).cursor(.pointingHand)
			.onTapGesture {
				if language {
					lookout.language = on ? "" : tag
				} else {
					lookout.tags.formSymmetricDifference([tag])
				}
			}
			.tip(on ? "Drop " + tag + " from the filter" : language ? "Show only the " + tag + " repos" : "Show only the items with the topic " + tag + "; topics combine")
	}

	func card(_ at: Int, _ item: Find) -> some View {
		let current = at == lookout.at
		return VStack(alignment: .leading, spacing: 4) {
			picture(item)
				.overlay(alignment: .topLeading) {
					Text("\(at + 1)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(Color.white)
						.padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(Color.black.opacity(0.55))).padding(4)
						.tip("Place in the list as sorted and filtered")
				}
				.overlay(alignment: .topTrailing) {
					if !item.mark.isEmpty {
						Text(item.mark == "look" ? "to look at" : item.mark).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color.white)
							.padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(Ink.accent)).padding(4)
							.tip(Lookout.meanings[item.mark] ?? "Marked " + item.mark)
					}
				}
			HStack(spacing: 6) {
				Label(item.score >= 1000 ? String(format: "%.1fk", Double(item.score) / 1000) : "\(item.score)", systemImage: item.kind == "repo" ? "star.fill" : "arrow.up")
					.labelStyle(.titleAndIcon).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.warn)
					.padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Ink.warn.opacity(0.16)))
					.tip("\(item.score) " + (item.kind == "repo" ? "stars" : "points"))
				if item.growth > 0 {
					Label(String(format: "+%.1f/d", item.growth), systemImage: "arrow.up.right")
						.labelStyle(.titleAndIcon).font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.good)
						.padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Ink.good.opacity(0.16)))
						.tip("Growth per day since it was first seen")
				}
				Spacer(minLength: 0)
				if item.taking > 0 {
					Label("\(item.taking)", systemImage: "sparkle")
						.labelStyle(.titleAndIcon).font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.accent)
						.padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Ink.accent.opacity(0.16)))
						.tip("The analysis found \(item.taking) to take")
				}
			}
			.lineLimit(1)
			Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
			Text(item.description.isEmpty ? " " : item.description).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(2, reservesSpace: true)
			HStack(spacing: 3) {
				if !item.language.isEmpty {
					chip(item.language, true)
				}
				ForEach(item.topics.prefix(3), id: \.self) { tag in
					chip(tag, false)
				}
				Spacer(minLength: 0)
			}
			Spacer(minLength: 0)
		}
		.padding(6)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.aspectRatio(0.9, contentMode: .fit)
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(current ? Ink.hover : Ink.tile))
		.modifier(Glow(radius: Ink.card, on: current))
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture { lookout.at = current ? -1 : at }
		.tip(item.url + (current ? ", click to clear the selection" : ", click to open its panel"))
		.contextMenu {
			Gate(model: model, kind: "item", target: String(item.id), title: "this item")
			Gate(model: model, kind: "source", target: item.source, title: item.source)
		}
	}

	func grid(_ shown: [Find], _ width: CGFloat) -> some View {
		let columns = max(1, Int((width + 2) / 172))
		return ScrollViewReader { proxy in
			ScrollView {
				VStack(alignment: .leading, spacing: 8) {
					if shown.isEmpty {
						Text(lookout.items.isEmpty ? "Nothing fetched yet. slybar scout fetch reads the sources once a day; slybar tasks next starts it when it is due." : "Nothing matches.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading)
							.onAppear { lookout.next() }
					}
					LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 164, maximum: 240), spacing: 8, alignment: .top), count: columns), alignment: .leading, spacing: 8) {
						ForEach(Array(shown.enumerated()), id: \.element.id) { at, one in
							card(at, one).id(at)
								.onAppear {
									if at + columns * 2 >= shown.count {
										lookout.next()
									}
								}
						}
					}
				}
				.padding(.trailing, 6)
				.background(Thin())
			}
			.scrollIndicators(.visible)
			.onChange(of: lookout.at) { _, at in
				guard at >= 0 else { return }
				withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(at, anchor: .center) }
			}
		}
		.frame(width: width)
		.onAppear { lookout.columns = columns }
		.onChange(of: columns) { _, count in lookout.columns = count }
	}

	func finding(_ item: Find, _ part: String) -> some View {
		let points = item.points(part)
		return VStack(alignment: .leading, spacing: 3) {
			Text(part.prefix(1).uppercased() + part.dropFirst()).font(.system(size: 11, weight: .semibold))
			if points.isEmpty {
				Text("Nothing named.").font(.system(size: 11)).foregroundStyle(Ink.dim)
			}
			ForEach(Array(points.enumerated()), id: \.offset) { _, point in
				Hover { over in
					HStack(alignment: .firstTextBaseline, spacing: 8) {
						Mentioned(model: model, text: point, base: model.base, size: 11, color: part == "not for us" ? Ink.dim : Ink.fg, lazy: true, select: true).textSelection(.enabled).cursor(.iBeam)
							.frame(maxWidth: .infinity, alignment: .leading)
						if part == "worth taking" {
							if lookout.taken.contains(item.ticket(point)) {
								Label("Taken", systemImage: "checkmark").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.good).fixedSize()
									.tip("Handed to slycbar as an order; its plan was made and its review opens in Slyed. Remembered until Slyed quits, it is not stored")
							} else {
								Pill(title: "Take in", on: false) { lookout.take(item, point) }.fixedSize()
									.tip("Hand this point to slycbar as an order: slybar tasks plan makes the plan from the point, the repo and its url, and the review opens here")
							}
						}
					}
					.padding(.horizontal, part == "worth taking" ? 4 : 0).padding(.vertical, part == "worth taking" ? 3 : 0)
					.background(RoundedRectangle(cornerRadius: Ink.row).fill(part == "worth taking" && over ? Ink.hover : Color.clear))
				}
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	func detail(_ item: Find) -> some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 8) {
				picture(item)
				Text(item.title).font(.system(size: 13, weight: .semibold)).textSelection(.enabled).cursor(.iBeam)
				Text(item.source + " · first seen " + String(item.first.prefix(10))).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
				HStack(alignment: .bottom, spacing: 10) {
					Label("\(item.score)", systemImage: item.kind == "repo" ? "star" : "arrow.up").font(.system(size: 11, weight: .medium)).monospacedDigit().tip(item.kind == "repo" ? "Stars of the repo" : "Points of the post")
					if item.history.count > 1 {
						Spark(title: "growth", values: growth(item.history)).tip(item.history.map(String.init).joined(separator: " → "))
					}
					Spacer(minLength: 0)
				}
				if !item.description.isEmpty {
					Text(item.description).font(.system(size: 11)).foregroundStyle(Ink.dim).textSelection(.enabled).cursor(.iBeam)
				}
				if !item.language.isEmpty || !item.topics.isEmpty {
					LazyVGrid(columns: [GridItem(.adaptive(minimum: 60), spacing: 4, alignment: .leading)], alignment: .leading, spacing: 4) {
						if !item.language.isEmpty {
							chip(item.language, true)
						}
						ForEach(item.topics, id: \.self) { tag in
							chip(tag, false)
						}
					}
				}
				HStack(spacing: 2) {
					Act(name: "safari", tip: "Open in Slyb, return") { lookout.open(item) }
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
					ForEach(Find.parts, id: \.self) { name in
						finding(item, name)
					}
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(.trailing, 6)
			.background(Thin())
		}
		.scrollIndicators(.visible)
	}

	var body: some View {
		let shown = lookout.shown
		let item = lookout.at >= 0 && lookout.at < shown.count ? shown[lookout.at] : nil
		GeometryReader { area in
			let share = CGFloat(model.splits["split.scout.side"] ?? 0.6)
			let room = max(area.size.width - 11, 1)
			HStack(alignment: .top, spacing: 0) {
				grid(shown, item == nil ? area.size.width : room * share).frame(maxHeight: .infinity, alignment: .top)
				if let item {
					Splitter(model: model, key: "split.scout.side", total: room, usual: 0.6)
					detail(item).frame(width: room * (1 - share)).frame(maxHeight: .infinity, alignment: .top)
				}
			}
			.frame(width: area.size.width, height: area.size.height, alignment: .topLeading)
		}
		.modifier(Screen(model: model))
	}
}

import AppKit
import SwiftUI

struct ScoutSection: View {
	@ObservedObject var model: Model
	@ObservedObject var lookout: Lookout

	func growth(_ history: [Int]) -> [Int] {
		zip(history.dropFirst(), history).map { $0 - $1 }
	}

	func picture(_ item: Find) -> some View {
		ZStack {
			if item.image.isEmpty {
				Rectangle().fill(Ink.tile)
				Image(systemName: item.kind == "repo" ? "chevron.left.forwardslash.chevron.right" : "text.bubble").font(.system(size: 22)).foregroundStyle(Ink.dim)
			} else {
				Plate(url: item.image)
			}
		}
		.frame(height: 110)
		.frame(maxWidth: .infinity)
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
			Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(2)
			HStack(spacing: 6) {
				Text(item.source).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
				Spacer(minLength: 2)
				Label("\(item.score)", systemImage: item.kind == "repo" ? "star" : "arrow.up").font(.system(size: 10, weight: .medium)).monospacedDigit()
			}
			if item.history.count > 1 {
				Spark(title: "growth", values: growth(item.history)).tip(item.history.map(String.init).joined(separator: " → "))
			}
			if !item.description.isEmpty {
				Text(item.description).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(3)
			}
			HStack(spacing: 3) {
				ForEach(([item.language] + item.topics).filter { !$0.isEmpty }.prefix(4), id: \.self) { tag in
					Text(tag).font(.system(size: 9)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 0.5).background(Capsule().fill(Ink.well)).lineLimit(1)
				}
				Spacer(minLength: 0)
				Act(name: "safari", tip: "Open in Slyb") { lookout.open(item) }
				if !item.image.isEmpty {
					Act(name: "photo.badge.plus", tip: "Add the image to the designer board of this project") { lookout.board(item) }
				}
				if item.kind == "repo" || item.url.contains("github.com/") {
					Act(name: "doc.text.magnifyingglass", tip: "Analyse now: shallow clone and a findings note against slycbar") { lookout.analyse(item) }
				}
			}
			if !item.note.isEmpty {
				Text((try? AttributedString(markdown: item.note, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(item.note)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(current ? 30 : 3).textSelection(.enabled)
			}
		}
		.padding(6)
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(current ? Ink.hover : Ink.tile))
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(current ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
		.contentShape(Rectangle())
		.onTapGesture { lookout.at = at }
		.tip(item.url)
		.contextMenu {
			Gate(model: model, kind: "item", target: String(item.id), title: "this item")
			Gate(model: model, kind: "source", target: item.source, title: item.source)
		}
	}

	var body: some View {
		let shown = lookout.shown
		let item = lookout.at >= 0 && lookout.at < shown.count ? shown[lookout.at] : nil
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 7) {
				Image(systemName: "binoculars").font(.system(size: 12)).foregroundStyle(Ink.accent)
				if item != nil {
					Text("\(lookout.at + 1)").font(.system(size: 13, weight: .bold)).monospacedDigit()
					Text("\(lookout.at + 1) of \(shown.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
				}
				Text("Inspiration").font(.system(size: 13, weight: .semibold))
				TextField("Search the posts and repos, words or /regexp/", text: $lookout.query).textFieldStyle(.plain).font(.system(size: 12))
					.padding(.horizontal, 7).padding(.vertical, 3).background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well)).frame(maxWidth: 300)
					.onChange(of: lookout.query) { _, _ in lookout.seek() }
				Menu {
					Button("every source") { lookout.source = "" }
					ForEach(lookout.sources, id: \.self) { name in
						Button(name) { lookout.source = name }
					}
				} label: {
					Label(lookout.source.isEmpty ? "every source" : lookout.source, systemImage: "antenna.radiowaves.left.and.right").font(.system(size: 11))
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
				Menu {
					ForEach(Lookout.marks, id: \.0) { one in
						Button(one.1) { lookout.mark = one.0 }
					}
				} label: {
					Label(Lookout.marks.first { $0.0 == lookout.mark }?.1 ?? "every mark", systemImage: "bookmark").font(.system(size: 11))
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
				Spacer(minLength: 6)
				if !lookout.busy.isEmpty {
					ProgressView().controlSize(.small)
					Text(lookout.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
				}
				Toggles {
					Icon(name: "sparkle", on: lookout.order == "new", tip: "New first") { lookout.order = "new" }
					Icon(name: "chart.line.uptrend.xyaxis", on: lookout.order == "rising", tip: "Rising: the most growth per day first") { lookout.order = "rising" }
					Icon(name: "star", on: lookout.order == "top", tip: "Top: the highest score first") { lookout.order = "top" }
				}
				Icon(name: "xmark", tip: "Close, esc") { model.screen = "" }
			}
			ScrollViewReader { proxy in
				ScrollView {
					if shown.isEmpty {
						Text(lookout.items.isEmpty ? "Nothing fetched yet. slybar scout fetch reads the sources once a day; slybar tasks next starts it when it is due." : "Nothing matches.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading)
					}
					LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 360), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) {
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

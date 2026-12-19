import AppKit
import SwiftUI

struct InsightUsed: View, Equatable {
	let used: [Insight.Rank]
	let latest: [Insight.Rank]
	let range: Int
	let follow: (Insight.Target, String) -> Void

	static func == (left: InsightUsed, right: InsightUsed) -> Bool {
		left.used == right.used && left.latest == right.latest && left.range == right.range
	}

	func hint(_ target: Insight.Target) -> String {
		switch target {
		case .none: return ""
		case .task: return "\nClick to read the task"
		case .file: return "\nClick to open the file in the editor"
		case .commit: return "\nClick to see the files of the commit"
		case .box: return "\nClick to open the box in an editor here"
		}
	}

	func linked<Content: View>(_ item: Insight.Item, _ tip: String, @ViewBuilder _ content: () -> Content) -> some View {
		content()
			.contentShape(Rectangle())
			.onTapGesture { follow(item.target, item.label) }
			.cursor(item.target == .none ? .arrow : .pointingHand)
			.tip(tip + hint(item.target))
	}

	func row(_ rank: Insight.Rank, _ item: Insight.Item, _ top: Int) -> some View {
		let whole = CGFloat(max(top, 1))
		return linked(item, rank.title + ": " + item.label + ", \(item.value) " + rank.unit + (item.failed > 0 ? ", \(item.failed) failed" : "") + (item.timeouts > 0 ? ", \(item.timeouts) of them timed out" : "") + (item.note.isEmpty ? "" : "\n" + item.note)) {
			ZStack(alignment: .leading) {
				GeometryReader { box in
					HStack(spacing: 0) {
						Rectangle().fill(Ink.accent.opacity(0.22)).frame(width: box.size.width * CGFloat(max(item.value - item.failed, 0)) / whole)
						Rectangle().fill(Ink.bad.opacity(0.5)).frame(width: box.size.width * CGFloat(item.failed) / whole)
						Spacer(minLength: 0)
					}
				}
				HStack(spacing: 6) {
					Text(item.label).font(.system(size: 11.5)).lineLimit(1).truncationMode(.middle)
					Spacer(minLength: 4)
					if item.failed > 0 {
						Text("\(item.failed) failed").font(.system(size: 10)).foregroundStyle(Ink.bad).lineLimit(1).fixedSize()
					}
					Text(Insight.count(item.value)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
				}
				.padding(.horizontal, 5)
			}
			.frame(height: 18)
			.background(Ink.tile)
			.clipShape(RoundedRectangle(cornerRadius: Ink.chip))
		}
	}

	func column(_ rank: Insight.Rank) -> some View {
		let top = rank.items.map(\.value).max() ?? 0
		return VStack(alignment: .leading, spacing: 2) {
			Text(rank.title + " · " + rank.unit).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim).lineLimit(1).tip(rank.tip)
			if rank.items.isEmpty {
				Text("Nothing counted yet.").font(.system(size: 11)).foregroundStyle(Ink.dim)
			}
			ForEach(Array(rank.items.enumerated()), id: \.offset) { row(rank, $0.element, top) }
		}
		.frame(maxWidth: .infinity, alignment: .topLeading)
	}

	func recent(_ rank: Insight.Rank) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(rank.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim).lineLimit(1).tip(rank.tip)
			if rank.items.isEmpty {
				Text("Nothing yet.").font(.system(size: 11)).foregroundStyle(Ink.dim)
			}
			ForEach(Array(rank.items.enumerated()), id: \.offset) { entry in
				let item = entry.element
				linked(item, rank.title + ": " + item.label + (item.note.isEmpty ? "" : ", " + item.note)) {
					HStack(spacing: 6) {
						Circle().fill(item.failed > 0 ? Ink.bad : item.note == "running" ? Ink.busy : Ink.dim.opacity(0.5)).frame(width: 5, height: 5)
						Text(item.label).font(.system(size: 11.5)).lineLimit(1).truncationMode(.tail)
						Text(item.note).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail)
						Spacer(minLength: 4)
						if let at = item.at {
							Text(at, style: .relative).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
						}
					}
					.padding(.horizontal, 5).frame(height: 18).background(Ink.tile).clipShape(RoundedRectangle(cornerRadius: Ink.chip))
				}
			}
		}
		.frame(maxWidth: .infinity, alignment: .topLeading)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 10) {
			LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 14, alignment: .top)], alignment: .leading, spacing: 10) {
				ForEach(used) { column($0) }
			}
			LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 14, alignment: .top)], alignment: .leading, spacing: 10) {
				ForEach(latest) { recent($0) }
			}
		}
		.padding(.horizontal, 4).padding(.vertical, 2)
	}
}

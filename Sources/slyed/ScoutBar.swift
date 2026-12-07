import AppKit
import SwiftUI

struct ScoutBar: View {
	@ObservedObject var lookout: Lookout

	var body: some View {
		HStack(spacing: 7) {
			if lookout.at >= 0, lookout.at < lookout.shown.count {
				Text("\(lookout.at + 1) of \(lookout.shown.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
			}
			TextField("Search the posts and repos, words or /regexp/", text: $lookout.query).textFieldStyle(.plain).font(.system(size: 12))
				.padding(.horizontal, 7).padding(.vertical, 3).background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well)).frame(minWidth: 90, maxWidth: .infinity)
				.layoutPriority(-1)
				.onChange(of: lookout.query) { _, _ in lookout.seek() }
			Menu {
				Button("every source") { lookout.source = "" }
				ForEach(lookout.sources, id: \.self) { name in
					Button(name) { lookout.source = name }
				}
			} label: {
				Label(lookout.source.isEmpty ? "every source" : lookout.source, systemImage: "antenna.radiowaves.left.and.right").font(.system(size: 11)).lineLimit(1)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
			Menu {
				ForEach(Lookout.marks, id: \.0) { one in
					Button(one.1) { lookout.mark = one.0 }
				}
			} label: {
				Label(Lookout.marks.first { $0.0 == lookout.mark }?.1 ?? "every mark", systemImage: "bookmark").font(.system(size: 11)).lineLimit(1)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
			if !lookout.busy.isEmpty {
				ProgressView().controlSize(.small)
				Text(lookout.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).layoutPriority(-1)
			}
			Toggles {
				Icon(name: "sparkle", on: lookout.order == "new", tip: "New first") { lookout.order = "new" }
				Icon(name: "chart.line.uptrend.xyaxis", on: lookout.order == "rising", tip: "Rising: the most growth per day first") { lookout.order = "rising" }
				Icon(name: "star", on: lookout.order == "top", tip: "Top: the highest score first") { lookout.order = "top" }
			}
		}
	}
}

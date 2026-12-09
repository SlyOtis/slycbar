import AppKit
import SwiftUI

struct DesignBar: View {
	@ObservedObject var model: Model
	@ObservedObject var studio: Studio

	var body: some View {
		HStack(spacing: 7) {
			if studio.count > 0, studio.at >= 0 {
				Text("\(studio.at + 1) of \(studio.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
			}
			Menu {
				ForEach(studio.boards) { one in
					Button(one.name + " · \(one.images)") {
						studio.board = one.id
						studio.at = studio.shown.isEmpty ? -1 : 0
						studio.picked = []
						studio.opened = 0
					}
				}
				Divider()
				Gate(model: model, kind: "board", target: studio.mood?.name ?? "", title: "this board")
			} label: {
				Label(studio.mood.map { $0.name + ($0.kind == "screens" ? " · round \($0.round)" : "") } ?? "no board", systemImage: "square.grid.2x2").font(.system(size: 11, weight: .medium)).lineLimit(1)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("The board: inspiration boards, and the screenshots of the app with their findings")
			if let current = studio.current {
				Label(current.name, systemImage: "rectangle.stack").font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).layoutPriority(-1).tip("The concept an accepted image goes into")
			}
			Spacer(minLength: 6)
			if !studio.busy.isEmpty {
				ProgressView().controlSize(.small)
				Text(studio.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).layoutPriority(-1)
			}
		}
	}
}

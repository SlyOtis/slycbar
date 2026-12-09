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

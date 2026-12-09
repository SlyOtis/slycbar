import AppKit
import SwiftUI
import Charts

struct Spark: View {
	let title: String
	let values: [Int]
	var tint = Ink.accent
	var wide = false

	var body: some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(title + " · \(values.reduce(0, +))").font(.system(size: 9.5)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
			Chart(Array(values.enumerated()), id: \.offset) { entry in
				AreaMark(x: .value("at", entry.offset), y: .value("count", entry.element)).foregroundStyle(tint.opacity(0.22))
				LineMark(x: .value("at", entry.offset), y: .value("count", entry.element)).foregroundStyle(tint).lineStyle(StrokeStyle(lineWidth: 1.3))
			}
			.chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
			.frame(width: wide ? nil : 132, height: wide ? 44 : 26)
		}
	}
}

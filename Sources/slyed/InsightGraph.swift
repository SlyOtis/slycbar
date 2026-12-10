import AppKit
import SwiftUI

struct InsightGraph: View {
	let days: [String]
	let course: Insight.Course
	let unit: String

	func words(_ at: Int) -> String {
		let day = course.days[at]
		var said = ["\(day.total) " + (day.plain > 0 ? unit : "runs")]
		for (count, name) in [(day.passed, "passed"), (day.failed, "failed"), (day.timeouts, "of them timed out"), (day.stale, "stale"), (day.open, "open")] where count > 0 {
			said.append("\(count) " + name)
		}
		if day.tokens > 0 {
			said.append(Insight.count(day.tokens) + " tokens")
		}
		if day.climbed > 0 {
			said.append("\(day.climbed) moved up a rung")
		}
		return days[at] + ": " + said.joined(separator: " · ")
	}

	func column(_ day: Insight.Day, _ top: Int, _ height: CGFloat) -> some View {
		let unit = (height - 7) / CGFloat(top)
		return ZStack(alignment: .bottom) {
			Color.clear
			VStack(spacing: 0) {
				Spacer(minLength: 0)
				if day.open > 0 {
					Rectangle().fill(Ink.busy).frame(height: unit * CGFloat(day.open))
				}
				if day.stale > 0 {
					Rectangle().fill(Ink.warn).frame(height: unit * CGFloat(day.stale))
				}
				if day.failed > 0 {
					Rectangle().fill(Ink.bad).frame(height: unit * CGFloat(day.failed))
				}
				if day.plain > 0 {
					Rectangle().fill(Ink.accent).frame(height: unit * CGFloat(day.plain))
				}
				if day.passed > 0 {
					Rectangle().fill(Ink.good).frame(height: unit * CGFloat(day.passed))
				}
			}
			.padding(.horizontal, 1)
		}
		.overlay(alignment: .top) {
			if day.climbed > 0 {
				Image(systemName: "arrowtriangle.up.fill").font(.system(size: 6)).foregroundStyle(Ink.fg)
			}
		}
		.contentShape(Rectangle())
	}

	var body: some View {
		let top = course.top
		let line = course.peak
		GeometryReader { box in
			let step = box.size.width / CGFloat(max(course.days.count, 1))
			ZStack(alignment: .bottomLeading) {
				Rectangle().fill(Ink.line).frame(height: 1)
				HStack(spacing: 0) {
					ForEach(Array(course.days.enumerated()), id: \.offset) { at, day in
						column(day, top, box.size.height).frame(width: step).tip(words(at))
					}
				}
				if course.tokens > 0 {
					Path { path in
						for (at, day) in course.days.enumerated() {
							let point = CGPoint(x: step * (CGFloat(at) + 0.5), y: box.size.height - (box.size.height - 7) * CGFloat(day.tokens) / CGFloat(line))
							if at == 0 {
								path.move(to: point)
							} else {
								path.addLine(to: point)
							}
						}
					}
					.stroke(Ink.info, lineWidth: 1.2).allowsHitTesting(false)
				}
				Text("\(top)").font(.system(size: 8)).monospacedDigit().foregroundStyle(Ink.dim).frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
			}
		}
	}
}

struct InsightMini: View {
	let values: [Int]

	var body: some View {
		let top = max(values.max() ?? 0, 1)
		GeometryReader { box in
			HStack(alignment: .bottom, spacing: 1) {
				ForEach(Array(values.enumerated()), id: \.offset) { _, value in
					Rectangle().fill(value > 0 ? Ink.accent : Ink.line).frame(height: value > 0 ? max(2, box.size.height * CGFloat(value) / CGFloat(top)) : 1)
				}
			}
			.frame(maxHeight: .infinity, alignment: .bottom)
		}
	}
}

struct InsightLine: View {
	let points: [Double]

	var body: some View {
		GeometryReader { box in
			let step = box.size.width / CGFloat(max(points.count - 1, 1))
			let spot = { (at: Int) in CGPoint(x: step * CGFloat(at), y: box.size.height - 2 - (box.size.height - 4) * CGFloat(points[at])) }
			ZStack {
				Path { path in
					path.move(to: CGPoint(x: 0, y: box.size.height))
					for at in points.indices {
						path.addLine(to: spot(at))
					}
					path.addLine(to: CGPoint(x: step * CGFloat(max(points.count - 1, 0)), y: box.size.height))
					path.closeSubpath()
				}
				.fill(Ink.accent.opacity(0.22))
				Path { path in
					for at in points.indices {
						if at == 0 {
							path.move(to: spot(at))
						} else {
							path.addLine(to: spot(at))
						}
					}
				}
				.stroke(Ink.accent, lineWidth: 1.3)
			}
		}
	}
}

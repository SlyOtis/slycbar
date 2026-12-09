import AppKit
import SwiftUI

struct InsightFlow: View {
	@ObservedObject var insight: Insight
	static let units = ["plan": "revisions of plans", "spec": "revisions of specs", "landed": "commits landed", "review": "process reviews"]
	static let captions = [("runs", "Runs of the stage in the range; for a stage without runs the revisions, commits or reviews of it"), ("first time", "The share of tasks and plans whose first run in the stage passed"), ("median", "The median time a run stayed in the stage; for landed, from the take to the landing"),
		("tokens", "Tokens the runs of the stage spent in the range"), ("calls", "Tool calls the runs of the stage made in the range")]

	func figures(_ course: Insight.Course) -> [String] {
		[course.runs == 0 ? "-" : "\(course.runs)", course.first.map { "\($0) %" } ?? "-", course.median.map(Insight.span) ?? "-", course.tokens == 0 ? "-" : Insight.count(course.tokens), course.calls == 0 ? "-" : Insight.count(course.calls)]
	}

	func head() -> some View {
		HStack(spacing: 8) {
			Text("stage").frame(maxWidth: .infinity, alignment: .leading).containerRelativeFrame(.horizontal) { width, _ in width * 0.17 }
			HStack {
				Text(insight.days.first ?? "")
				Spacer(minLength: 2)
				Text(insight.days.last ?? "")
			}
			.frame(maxWidth: .infinity)
			.tip("The time axis every row shares, the last \(insight.range) days, a bar a day; green passed, red failed, orange stale, amber open, accent revisions, commits or reviews, the blue line tokens, a triangle a task that moved up a rung")
			HStack(spacing: 0) {
				ForEach(InsightFlow.captions, id: \.0) { caption in
					Text(caption.0).frame(maxWidth: .infinity, alignment: .trailing).tip(caption.1)
				}
			}
			.containerRelativeFrame(.horizontal) { width, _ in width * 0.3 }
		}
		.font(.system(size: 9.5)).foregroundStyle(Ink.dim).lineLimit(1)
		.padding(.horizontal, 6)
	}

	func row(_ phase: Insight.Phase) -> some View {
		let on = insight.stage == phase.id
		let course = insight.courses[phase.id] ?? Insight.Course(days: [])
		let unit = InsightFlow.units[phase.id] ?? "runs"
		let said = figures(course)
		return HStack(spacing: 8) {
			HStack(spacing: 5) {
				Circle().fill(phase.lit ? Ink.busy : Ink.dim.opacity(0.5)).frame(width: 6, height: 6)
				Text(phase.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
				Spacer(minLength: 2)
				Text("\(phase.count)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(phase.lit ? Ink.busy : Ink.fg)
			}
			.containerRelativeFrame(.horizontal) { width, _ in width * 0.17 }
			.contentShape(Rectangle())
			.tip(phase.title + ": \(phase.count)" + (phase.lit ? ", something runs in it now" : "") + phase.items.map { "\n" + $0.label + ($0.value.isEmpty ? "" : ", waits on a newer revision: " + $0.value) }.joined() + (on ? "\nClick to show every part again" : "\nClick to show only the parts of this stage"))
			InsightGraph(days: insight.days, course: course, unit: unit).frame(maxWidth: .infinity)
			HStack(spacing: 0) {
				ForEach(Array(said.enumerated()), id: \.offset) { at, text in
					Text(text).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.fg).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .trailing)
						.tip(phase.title + ", " + InsightFlow.captions[at].0 + " " + text + ": " + InsightFlow.captions[at].1)
				}
			}
			.containerRelativeFrame(.horizontal) { width, _ in width * 0.3 }
		}
		.padding(.horizontal, 6).padding(.vertical, 3)
		.frame(height: 32)
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(on ? Ink.hover : Ink.tile))
		.modifier(Glow(radius: Ink.card, on: phase.lit))
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture { insight.stage = on ? "" : phase.id }
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 3) {
			head()
			ForEach(insight.phases) { phase in
				row(phase)
			}
		}
		.padding(.horizontal, 4).padding(.vertical, 4)
	}
}

import AppKit
import SwiftUI

struct InsightSummary: View, Equatable {
	let figures: Insight.Figures
	let alive: Insight.Alive
	let doubt: Insight.Doubt
	let limit: Int
	let range: Int
	let ask: () -> Void

	static func == (left: InsightSummary, right: InsightSummary) -> Bool {
		left.figures == right.figures && left.alive == right.alive && left.doubt == right.doubt && left.limit == right.limit && left.range == right.range
	}

	struct Ring: View {
		let part: Double
		let tone: Color
		let text: String

		var body: some View {
			ZStack {
				Circle().stroke(Ink.line, lineWidth: 3)
				Circle().trim(from: 0, to: CGFloat(min(max(part, 0), 1))).stroke(tone, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
				Text(text).font(.system(size: 9, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).padding(4)
			}
			.aspectRatio(1, contentMode: .fit)
		}
	}

	struct Fill: View {
		let part: Double
		let tone: Color
		let text: String

		var body: some View {
			VStack(spacing: 3) {
				Text(text).font(.system(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
				GeometryReader { box in
					ZStack(alignment: .leading) {
						Capsule().fill(Ink.line)
						Capsule().fill(tone).frame(width: box.size.width * CGFloat(min(max(part, 0), 1)))
					}
				}
				.frame(height: 4).padding(.horizontal, 4)
			}
		}
	}

	func count(_ number: Int, _ tone: Color) -> some View {
		Text("\(number)").font(.system(size: 17, weight: .semibold)).monospacedDigit().foregroundStyle(number > 0 ? tone : Ink.dim).lineLimit(1)
	}

	func cell<Gauge: View>(_ label: String, _ tip: String, press: (() -> Void)? = nil, @ViewBuilder _ gauge: () -> Gauge) -> some View {
		VStack(spacing: 3) {
			gauge().frame(height: 28)
			Text(label).font(.system(size: 9.5)).foregroundStyle(Ink.dim).lineLimit(1).minimumScaleFactor(0.7)
		}
		.frame(maxWidth: .infinity).contentShape(Rectangle())
		.onTapGesture { press?() }
		.cursor(press == nil ? .arrow : .pointingHand)
		.tip(tip)
	}

	var body: some View {
		let share = figures.first.map { Double($0) / 100 } ?? 0
		let tone = figures.first.map { $0 >= 70 ? Ink.good : $0 >= 40 ? Ink.warn : Ink.bad } ?? Ink.dim
		let taken = max(figures.taken, figures.landed, 1)
		let moved = figures.before == 0 ? 0 : (figures.tokens - figures.before) * 100 / figures.before
		let light = !alive.up ? Ink.bad : alive.owner ? Ink.good : Ink.warn
		HStack(alignment: .top, spacing: 4) {
			cell("running", "\(alive.working) of \(limit) task workers run now, \(alive.sessions) Claude Code sessions are open") {
				Ring(part: Double(alive.working) / Double(max(limit, 1)), tone: alive.working >= limit ? Ink.warn : Ink.busy, text: "\(alive.working)/\(limit)")
			}
			cell("first pass", figures.first.map { "\($0) % of the tasks landed in the last \(range) days passed review the first time" } ?? "No task with a recorded outcome landed in the last \(range) days") {
				Ring(part: share, tone: tone, text: figures.first.map { "\($0)%" } ?? "-")
			}
			cell("landed · taken", "\(figures.landed) tasks landed against \(figures.taken) taken in the last \(range) days") {
				Fill(part: Double(figures.landed) / Double(taken), tone: Ink.good, text: "\(figures.landed)/\(figures.taken)")
			}
			cell("tokens", "\(Insight.count(figures.tokens)) tokens spent on the tasks landed in the last \(range) days, against \(Insight.count(figures.before)) in the \(range) days before" + (figures.before == 0 ? "" : ", \(moved) %")) {
				HStack(spacing: 3) {
					Image(systemName: figures.tokens > figures.before ? "arrow.up.right" : figures.tokens < figures.before ? "arrow.down.right" : "arrow.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.info)
					Text(Insight.count(figures.tokens)).font(.system(size: 13, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
				}
			}
			cell("questions", "\(figures.questions) questions of agents wait for your answer", press: ask) { count(figures.questions, Ink.warn) }
			cell("stale", "\(figures.stale) tasks wait on a newer revision of a box") { count(figures.stale, Ink.warn) }
			cell("memory", "\(figures.drafts) memory drafts and \(doubt.challenges) challenges wait for your decision", press: ask) { count(figures.drafts + doubt.challenges, Ink.warn) }
			cell("proposed", "\(doubt.proposals) agent definition changes are proposed and wait for your decision", press: ask) { count(doubt.proposals, Ink.warn) }
			cell("store", !alive.up ? "The graph store does not answer" : alive.owner ? "The graph store runs and its owner answers" : "The graph store runs, its owner does not answer") {
				Circle().fill(light).frame(width: 10, height: 10)
			}
		}
		.padding(.horizontal, 6).padding(.vertical, 6)
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.tile))
		.padding(.horizontal, 4).padding(.top, 4)
	}
}

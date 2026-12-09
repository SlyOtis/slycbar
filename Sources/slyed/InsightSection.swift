import AppKit
import SwiftUI
import tray

struct InsightSection: View {
	@ObservedObject var model: Model
	@ObservedObject var insight: Insight
	@ObservedObject var tick: Tick
	@ObservedObject var depot: Depot

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10).padding(.bottom, 2)
	}

	func row(_ line: Insight.Line) -> some View {
		HStack(spacing: 6) {
			Text(line.label).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
			Spacer(minLength: 6)
			Text(line.value).font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
		}
		.padding(.horizontal, 4).padding(.vertical, 2).frame(maxWidth: .infinity, alignment: .leading)
		.tip(line.label + (line.value.isEmpty ? "" : ": " + line.value))
	}

	func chart(_ bars: [Insight.Bar]) -> some View {
		let top = max(bars.map(\.value).max() ?? 0, 1)
		return VStack(alignment: .leading, spacing: 3) {
			ForEach(bars, id: \.label) { bar in
				HStack(spacing: 6) {
					Text(bar.label).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .trailing)
						.containerRelativeFrame(.horizontal) { width, _ in width * 0.1 }
					GeometryReader { box in
						HStack(spacing: 0) {
							Rectangle().fill(Ink.accent).frame(width: box.size.width * CGFloat(bar.value - bar.failed) / CGFloat(top))
							Rectangle().fill(Ink.bad).frame(width: box.size.width * CGFloat(bar.failed) / CGFloat(top))
							Spacer(minLength: 0)
						}
					}
					.frame(height: 10)
					Text("\(bar.value)").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim).frame(minWidth: 24, alignment: .trailing)
				}
				.tip(bar.label + ": \(bar.value)" + (bar.failed > 0 ? ", \(bar.failed) failed" : ""))
			}
		}
	}

	func plot(_ trend: Insight.Trend) -> some View {
		let from = insight.days.first ?? ""
		let to = insight.days.last ?? ""
		let most = trend.values.max() ?? 0
		let all = trend.values.reduce(0, +)
		let said = trend.title + ", " + from + " to " + to + ": \(all) in all, at most \(most) a day"
		return VStack(spacing: 1) {
			Spark(title: trend.title, values: trend.values, wide: true)
			HStack {
				Text(from)
				Spacer(minLength: 2)
				Text("max \(most)")
				Spacer(minLength: 2)
				Text(to)
			}
			.font(.system(size: 9)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
		}
		.tip(said)
	}

	func cluster(_ cluster: Insight.Cluster) -> some View {
		VStack(alignment: .leading, spacing: 1) {
			Text(cluster.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.top, 8).padding(.bottom, 2)
			HStack(alignment: .top, spacing: 12) {
				if !cluster.trends.isEmpty || !cluster.bars.isEmpty {
					VStack(alignment: .leading, spacing: 6) {
						ForEach(cluster.trends, id: \.title) { plot($0) }
						if !cluster.bars.isEmpty {
							chart(cluster.bars)
						}
					}
					.frame(maxWidth: .infinity).padding(.horizontal, 4)
				}
				VStack(alignment: .leading, spacing: 1) {
					ForEach(Array(cluster.lines.enumerated()), id: \.offset) { row($0.element) }
				}
				.frame(maxWidth: .infinity)
			}
			if cluster.lines.isEmpty, cluster.trends.isEmpty, cluster.bars.isEmpty {
				Text("Nothing recorded yet.").font(.system(size: 12)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 2)
			}
		}
	}

	func hand(_ hand: Insight.Hand, _ largest: Int) -> some View {
		VStack(alignment: .leading, spacing: 1) {
			HStack(spacing: 6) {
				Circle().fill(hand.busy ? Ink.busy : Color.white.opacity(0.4)).frame(width: 6, height: 6)
				Text(hand.role).font(.system(size: 12, weight: .medium)).lineLimit(1).layoutPriority(1)
				if !hand.model.isEmpty {
					Text(hand.model.replacingOccurrences(of: "claude-", with: "")).font(.system(size: 10)).foregroundStyle(Ink.accent).lineLimit(1).fixedSize()
						.padding(.horizontal, 5).background(Capsule().fill(Ink.accent.opacity(0.16))).tip("Model " + hand.model)
				}
				Text(hand.task.isEmpty ? "no task" : hand.task).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail).tip(hand.task.isEmpty ? "The session holds no task" : "The task it holds")
				Spacer(minLength: 2)
				if let started = hand.started {
					Text(started, style: .timer).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).tip("Running since " + started.formatted(date: .abbreviated, time: .standard))
				}
				Text(Insight.count(hand.spent.tokens)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
					.tip("Tokens so far: in \(hand.spent.input), out \(hand.spent.output), cache written \(hand.spent.cacheWrite), cache read \(hand.spent.cacheRead)")
				if let worker = hand.worker {
					if depot.armedGit == "close " + worker.name {
						Text("click again to close").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.bad).lineLimit(1).fixedSize()
					}
					Act(name: "xmark.circle", tip: "Close " + worker.name + ": the worker process gets SIGTERM", danger: true) {
						if depot.ask("close " + worker.name) { model.end(worker) }
					}
					Act(name: "bubble.left.and.text.bubble.right", tip: "Open the conversation of " + worker.name + ", what it said and did in the order it did it") {
						model.converse(nil, worker.name + " · " + hand.task, hand.log, "")
					}
				}
			}
			GeometryReader { box in
				ZStack(alignment: .leading) {
					Rectangle().fill(Ink.line)
					Rectangle().fill(Ink.busy).frame(width: box.size.width * CGFloat(hand.spent.tokens) / CGFloat(max(largest, 1)))
				}
			}
			.frame(height: 3).padding(.leading, 12)
			.tip("Tokens so far, " + Insight.count(hand.spent.tokens) + " of " + Insight.count(largest) + ", the most any agent running now has spent")
			ForEach(hand.files, id: \.self) { path in
				HStack(spacing: 5) {
					Text((path as NSString).lastPathComponent).foregroundStyle(path == model.file ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.middle)
					Spacer(minLength: 2)
					Badge(text: hand.acts[path] ?? "open", color: Ink.busy, scale: 1)
				}
				.font(.system(size: 11))
				.padding(.leading, 12).padding(.vertical, 1)
				.tip(hand.role + " " + (hand.acts[path] ?? "") + " " + model.short(path))
			}
		}
		.padding(.vertical, 2)
	}

	func session(_ agent: Agent, _ largest: Int) -> some View {
		VStack(alignment: .leading, spacing: 1) {
			HStack(spacing: 6) {
				Circle().fill(agent.color).frame(width: 7, height: 7)
				Text(agent.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).layoutPriority(1)
				Text(agent.status).foregroundStyle(Ink.dim).tip(agent.why)
				Text(model.short(agent.dir)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
				Spacer(minLength: 0)
			}
			.font(.system(size: 12))
			.padding(.horizontal, 4).padding(.top, 6)
			if let check = agent.check {
				Text(check.text).font(.system(size: 11)).foregroundStyle(check.state == "waiting" ? Ink.warn : check.state == "done" ? Ink.good : Ink.dim)
					.lineLimit(2).padding(.leading, 17).frame(maxWidth: .infinity, alignment: .leading)
					.tip(agent.name + " answered Slyed's idle check")
			}
			ForEach(insight.held[agent.sid] ?? [], id: \.self) { task in
				Text(task).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail).padding(.leading, 17).frame(maxWidth: .infinity, alignment: .leading)
					.tip("A task this session holds")
			}
			ForEach(hands(agent)) { hand($0, largest).padding(.leading, 17) }
		}
	}

	func hands(_ agent: Agent) -> [Insight.Hand] {
		(insight.hands[agent.sid] ?? []).filter { insight.stage.isEmpty || Insight.phase($0.role) == insight.stage }
	}

	func shows(_ stages: [String]) -> Bool {
		insight.stage.isEmpty || stages.contains(insight.stage)
	}

	func composer(_ width: CGFloat) -> some View {
		let name = (insight.project as NSString).lastPathComponent
		return VStack(spacing: 4) {
			Draft(pulse: model.pulse, hint: insight.project.isEmpty ? "Pick a project, then write the title of a new plan here" : "The title of a new plan of " + name, deep: 0)
			HStack(spacing: 2) {
				if !insight.stage.isEmpty {
					Icon(name: "line.3.horizontal.decrease.circle", on: true, tip: "The page shows only the stage " + (Insight.stages.first { $0.id == insight.stage }?.title ?? "") + ", show every part") { insight.stage = "" }
				}
				Spacer(minLength: 6)
				Icon(name: "plus.rectangle.on.rectangle", tip: "New plan: slybar box new plan with the title in the field, in " + (insight.project.isEmpty ? "the project you pick" : name)) { insight.plan() }
					.padding(.trailing, insight.opened.isEmpty ? 0 : 6)
				if !insight.opened.isEmpty {
					Verdict(accept: true, on: false, tip: "Save the box open above as you: slybar box put, the sessions working under it are told it changed") { insight.save() }
				}
			}
		}
		.modifier(Composer(deep: 0))
		.frame(width: min(560, max(380, (width + (model.bare ? 0 : model.width + 16) + 20) * 0.36)) - 20)
	}

	var body: some View {
		let machine = Insight.Cluster(title: "Machine", lines: tick.meters.filter { $0.id == "cpu" || $0.id == "mem" }.map { Insight.Line(label: $0.id, value: $0.value + " %") })
		let named = insight.project.isEmpty ? "" : ", " + (insight.project as NSString).lastPathComponent
		let charts = Insight.stages.first { $0.id == insight.stage }?.charts
		let largest = (insight.hands.values.flatMap { $0 } + insight.loose).map(\.spent.tokens).max() ?? 0
		GeometryReader { box in
			ZStack(alignment: .bottomTrailing) {
				ScrollView {
					VStack(alignment: .leading, spacing: 0) {
						head("The process explained" + named)
						InsightFlow(insight: insight)
						if shows(["plan", "spec"]) {
							head("The top boxes" + named)
							InsightBoxes(model: model, insight: insight)
						}
						if shows(["lead", "worker", "tester", "reviewer"]) {
							head("Running now")
							if tick.agents.isEmpty {
								Text("No Claude Code session is running.").font(.system(size: 12)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 2)
							}
							ForEach(tick.agents.filter { insight.stage.isEmpty || !hands($0).isEmpty }) { session($0, largest) }
							let loose = insight.loose.filter { insight.stage.isEmpty || Insight.phase($0.role) == insight.stage }
							if !loose.isEmpty {
								Text("Workers without a live session").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.top, 8).padding(.bottom, 2)
								ForEach(loose) { hand($0, largest) }
							}
						}
						if shows(["lead", "worker", "tester", "reviewer", "landed"]) {
							head("Run history and performance" + named)
							LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: 16, alignment: .top)], alignment: .leading, spacing: 8) {
									ForEach(insight.history.filter { insight.stage.isEmpty || charts?.contains($0.title) == true }) { cluster($0) }
								}
						}
						if shows(["review"]) {
							head("Process review" + named)
							InsightReview(model: model, insight: insight)
						}
						if shows([]) {
							head("Measurements")
							ForEach(insight.measures) { cluster($0) }
							cluster(machine)
						}
					}
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.trailing, 6).padding(.bottom, 90)
					.background(Thin())
				}
				.scrollIndicators(.visible)
				composer(box.size.width)
			}
		}
		.modifier(Screen(model: model))
	}
}

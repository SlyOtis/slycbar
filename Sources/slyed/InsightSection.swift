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

	func cluster(_ cluster: Insight.Cluster) -> some View {
		VStack(alignment: .leading, spacing: 1) {
			Text(cluster.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.top, 8).padding(.bottom, 2)
			if !cluster.trends.isEmpty {
				LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12, alignment: .leading)], alignment: .leading, spacing: 8) {
					ForEach(cluster.trends, id: \.title) { trend in
						Spark(title: trend.title, values: trend.values).tip(trend.title + ", the last 14 days: " + trend.values.map(String.init).joined(separator: " "))
					}
				}
				.padding(.horizontal, 4).padding(.vertical, 4)
			}
			ForEach(Array(cluster.lines.enumerated()), id: \.offset) { row($0.element) }
			if cluster.lines.isEmpty, cluster.trends.isEmpty {
				Text("Nothing recorded yet.").font(.system(size: 12)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 2)
			}
		}
	}

	func hand(_ hand: Insight.Hand) -> some View {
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

	func session(_ agent: Agent) -> some View {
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
			ForEach(insight.hands[agent.sid] ?? []) { hand($0).padding(.leading, 17) }
		}
	}

	var body: some View {
		let machine = Insight.Cluster(title: "Machine", lines: tick.meters.filter { $0.id == "cpu" || $0.id == "mem" }.map { Insight.Line(label: $0.id, value: $0.value + " %") })
		ScrollView {
			VStack(alignment: .leading, spacing: 0) {
				head("Running now")
				if tick.agents.isEmpty {
					Text("No Claude Code session is running.").font(.system(size: 12)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 2)
				}
				ForEach(tick.agents) { session($0) }
				if !insight.loose.isEmpty {
					Text("Workers without a live session").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.top, 8).padding(.bottom, 2)
					ForEach(insight.loose) { hand($0) }
				}
				head("Measurements")
				ForEach(insight.measures) { cluster($0) }
				cluster(machine)
				head("The process over time" + (insight.project.isEmpty ? "" : ", " + (insight.project as NSString).lastPathComponent))
				ForEach(insight.history) { cluster($0) }
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(.trailing, 6)
			.background(Thin())
		}
		.scrollIndicators(.visible)
		.modifier(Screen(model: model))
	}
}

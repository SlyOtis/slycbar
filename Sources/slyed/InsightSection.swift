import AppKit
import SwiftUI
import tray

struct InsightClusters: View, Equatable {
	let clusters: [Insight.Cluster]
	let days: [String]
	let grid: Bool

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
				.tip(bar.label + ": \(bar.value)" + (bar.failed > 0 ? ", \(bar.failed) failed" : "") + (bar.timeouts > 0 ? ", \(bar.timeouts) of them timed out" : ""))
			}
		}
	}

	func plot(_ trend: Insight.Trend) -> some View {
		let from = days.first ?? ""
		let to = days.last ?? ""
		return VStack(spacing: 1) {
			Text(trend.title + " · \(trend.all)").font(.system(size: 9.5)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
			InsightLine(points: trend.points).frame(height: 44)
			HStack {
				Text(from)
				Spacer(minLength: 2)
				Text("max \(trend.most)")
				Spacer(minLength: 2)
				Text(to)
			}
			.font(.system(size: 9)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
		}
		.tip(trend.title + ", " + from + " to " + to + ": \(trend.all) in all, at most \(trend.most) a day")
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

	var body: some View {
		if grid {
			LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: 16, alignment: .top)], alignment: .leading, spacing: 8) {
				ForEach(clusters) { cluster($0) }
			}
		} else {
			LazyVStack(alignment: .leading, spacing: 0) {
				ForEach(clusters) { cluster($0) }
			}
		}
	}
}

struct InsightMachine: View {
	@ObservedObject var tick: Tick

	var body: some View {
		InsightClusters(clusters: [Insight.Cluster(title: "Machine", lines: tick.meters.filter { $0.id == "cpu" || $0.id == "mem" }.map { Insight.Line(label: $0.id, value: $0.value + " %") })], days: [], grid: false)
	}
}

struct InsightRunning: View {
	@ObservedObject var model: Model
	@ObservedObject var insight: Insight
	@ObservedObject var tick: Tick
	@ObservedObject var depot: Depot

	func fold(_ key: String) {
		if insight.expanded.contains(key) {
			insight.expanded.remove(key)
		} else {
			insight.expanded.insert(key)
		}
	}

	func hand(_ hand: Insight.Hand, _ largest: Int) -> some View {
		let open = insight.expanded.contains("h:" + hand.id)
		return VStack(alignment: .leading, spacing: 1) {
			HStack(spacing: 6) {
				Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(hand.files.isEmpty ? Color.clear : Ink.dim).frame(width: 9)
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
			.contentShape(Rectangle())
			.onTapGesture { if !hand.files.isEmpty { fold("h:" + hand.id) } }
			GeometryReader { box in
				ZStack(alignment: .leading) {
					Rectangle().fill(Ink.line)
					Rectangle().fill(Ink.busy).frame(width: box.size.width * CGFloat(hand.spent.tokens) / CGFloat(max(largest, 1)))
				}
			}
			.frame(height: 3).padding(.leading, 12)
			.tip("Tokens so far, " + Insight.count(hand.spent.tokens) + " of " + Insight.count(largest) + ", the most any agent running now has spent")
			if open {
				ForEach(hand.files, id: \.self) { path in
					HStack(spacing: 5) {
						Text((path as NSString).lastPathComponent).foregroundStyle(path == model.file ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.middle)
						Spacer(minLength: 2)
						Badge(text: hand.acts[path] ?? "open", color: Ink.busy, scale: 1)
					}
					.font(.system(size: 11))
					.padding(.leading, 12).padding(.vertical, 1)
					.contentShape(Rectangle())
					.cursor(.pointingHand).onTapGesture {
						model.screen = ""
						model.jump(path, nil)
					}
					.tip(hand.role + " " + (hand.acts[path] ?? "") + " " + model.short(path) + "\nClick to open the file in the editor")
				}
			}
		}
		.padding(.vertical, 2)
	}

	func session(_ agent: Agent, _ largest: Int) -> some View {
		let open = insight.expanded.contains("s:" + agent.sid)
		let under = hands(agent)
		return VStack(alignment: .leading, spacing: 1) {
			HStack(spacing: 6) {
				Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 10)
				Circle().fill(agent.color).frame(width: 7, height: 7)
				Text(agent.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).layoutPriority(1)
				Text(agent.status).foregroundStyle(Ink.dim).tip(agent.why)
				Text(model.short(agent.dir)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
				Spacer(minLength: 0)
				if !under.isEmpty {
					Text("\(under.count) agents").font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).fixedSize().tip("Agents this session started: workers and subagents")
					Text(Insight.count(under.reduce(0) { $0 + $1.spent.tokens })).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize().tip("Tokens the agents of this session spent so far")
				}
			}
			.font(.system(size: 12))
			.padding(.horizontal, 4).padding(.top, 6)
			.contentShape(Rectangle())
			.cursor(.pointingHand).onTapGesture { fold("s:" + agent.sid) }
			.tip((open ? "Collapse " : "Expand ") + agent.name + ": its agents and the files they touch")
			if open {
				if let check = agent.check {
					Text(check.text).font(.system(size: 11)).foregroundStyle(check.state == "waiting" ? Ink.warn : check.state == "done" ? Ink.good : Ink.dim)
						.lineLimit(2).padding(.leading, 17).frame(maxWidth: .infinity, alignment: .leading)
						.tip(agent.name + " answered Slyed's idle check")
				}
				ForEach(insight.held[agent.sid] ?? [], id: \.self) { task in
					Text(task).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail).padding(.leading, 17).frame(maxWidth: .infinity, alignment: .leading)
						.tip("A task this session holds")
				}
				ForEach(under) { hand($0, largest).padding(.leading, 17) }
			}
		}
	}

	func hands(_ agent: Agent) -> [Insight.Hand] {
		(insight.hands[agent.sid] ?? []).filter { insight.stage.isEmpty || Insight.phase($0.role) == insight.stage }
	}

	var body: some View {
		let largest = (insight.hands.values.flatMap { $0 } + insight.loose).map(\.spent.tokens).max() ?? 0
		LazyVStack(alignment: .leading, spacing: 0) {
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
	}
}

struct InsightSection: View {
	let model: Model
	@ObservedObject var insight: Insight
	let tick: Tick
	let depot: Depot

	func head(_ name: String, _ title: String, _ summary: String) -> some View {
		let open = insight.shown.contains(name)
		return HStack(spacing: 6) {
			Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 10)
			Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
			if !open {
				Text(summary).font(.system(size: 11)).foregroundStyle(Ink.fg).lineLimit(1).truncationMode(.tail)
			}
			Spacer(minLength: 0)
		}
		.padding(.horizontal, 4).padding(.top, 10).padding(.bottom, 2).frame(maxWidth: .infinity, alignment: .leading)
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture { model.store(Insight.slot(insight.project), insight.toggle(name)) }
		.tip((open ? "Collapse " : "Expand ") + title + (summary.isEmpty ? "" : ": " + summary) + ", kept for this project")
	}

	func part<Content: View>(_ name: String, _ title: String, _ summary: String, @ViewBuilder _ content: () -> Content) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			head(name, title, summary)
			if insight.shown.contains(name) {
				content()
			}
		}
	}

	func shows(_ stages: [String]) -> Bool {
		insight.stage.isEmpty || stages.contains(insight.stage)
	}

	func follow(_ target: Insight.Target, _ title: String) {
		switch target {
		case .none: break
		case .file(let path):
			model.screen = ""
			model.jump(path, nil)
		case .task(let root, let id):
			DispatchQueue.global().async {
				let text = taskText(root, id)
				DispatchQueue.main.async { model.converse(nil, "#" + id + " " + title, "", text) }
			}
		case .commit(let root, let sha):
			DispatchQueue.global().async {
				let text = String(decoding: git(root, ["show", "--stat", "--format=%h %s%n%an, %ad", sha]).out, as: UTF8.self)
				DispatchQueue.main.async { model.converse(nil, "commit " + String(sha.prefix(8)) + " · " + title, "", text) }
			}
		case .box(let id):
			if let box = insight.boxes.first(where: { $0.id == id }) {
				insight.open(box)
			}
		}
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

	func summary(_ part: String) -> String {
		switch part {
		case "used":
			let lead = { (title: String) in insight.used.first { $0.title == title }?.items.first }
			let said = [lead("Tools").map { $0.label + " \($0.value) calls" }, lead("Models").map { $0.label + " " + Insight.count($0.value) + " tokens" }, lead("Files").map { $0.label }].compactMap { $0 }
			return said.isEmpty ? "nothing counted yet" : said.joined(separator: " · ")
		case "process":
			let active = insight.phases.filter { $0.count > 0 || $0.lit || (insight.courses[$0.id]?.runs ?? 0) > 0 }
			return insight.phases.isEmpty ? "reading" : "\(active.count) of \(insight.phases.count) stages with activity · \(insight.courses.values.reduce(0) { $0 + $1.runs }) runs in \(insight.range) days"
		case "boxes":
			let kinds = InsightBoxes.kinds.map { kind in "\(insight.boxes.filter { $0.kind == kind.0 }.count) " + kind.1.lowercased() }
			return insight.project.isEmpty ? "pick a project" : kinds.joined(separator: " · ") + (insight.stale.isEmpty ? "" : " · \(insight.stale.count) stale")
		case "running":
			return "\(insight.alive.sessions) sessions · \(insight.alive.working) workers running"
		case "history":
			let runs = insight.courses.filter { $0.key != "landed" && $0.key != "review" && $0.key != "plan" && $0.key != "spec" }.values.reduce(0) { $0 + $1.runs }
			let tokens = insight.courses.values.reduce(0) { $0 + $1.tokens }
			return "\(runs) runs · \(Insight.count(tokens)) tokens in \(insight.range) days"
		case "review":
			return (insight.pass.map { "\($0.findings.count) findings in the last improve run" } ?? "no improve run recorded") + " · \(insight.doubt.proposals) changes proposed"
		default:
			return "graph store " + (insight.alive.up ? "up" : "down") + ", owner " + (insight.alive.owner ? "up" : "down")
		}
	}

	var body: some View {
		let charts = Insight.stages.first { $0.id == insight.stage }?.charts
		let limit = Int(model.set["workers"] as? Double ?? 3)
		GeometryReader { box in
			ZStack(alignment: .bottomTrailing) {
				ScrollView {
					LazyVStack(alignment: .leading, spacing: 0) {
						InsightSummary(figures: insight.figures, alive: insight.alive, doubt: insight.doubt, limit: limit, range: insight.range) {
							model.items = "draft"
							model.openQuestions()
						}
						.equatable()
						ForEach(insight.waits, id: \.self) { line in
							Text(line).font(.system(size: 11)).foregroundStyle(Ink.warn).lineLimit(1).truncationMode(.tail).padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading).tip("The loop waits: " + line)
						}
						part("used", "Most used and latest", summary("used")) {
							InsightUsed(used: insight.used, latest: insight.latest, range: insight.range, follow: follow).equatable()
						}
						part("process", "The process", summary("process")) {
							InsightFlow(phases: insight.phases, courses: insight.courses, days: insight.days, range: insight.range, stage: insight.stage, looped: insight.figures.looped, project: insight.project) { insight.stage = $0 }.equatable()
								.padding(.horizontal, 4).padding(.vertical, 4)
						}
						if shows(["plan", "spec"]) {
							part("boxes", "Top boxes", summary("boxes")) {
								InsightBoxes(model: model, insight: insight)
							}
						}
						if shows(["lead", "worker", "tester", "reviewer"]) {
							part("running", "Running now", summary("running")) {
								InsightRunning(model: model, insight: insight, tick: tick, depot: depot)
							}
						}
						if shows(["lead", "worker", "tester", "reviewer", "landed"]) {
							part("history", "History", summary("history")) {
								InsightClusters(clusters: insight.history.filter { insight.stage.isEmpty || charts?.contains($0.title) == true }, days: insight.days, grid: true).equatable()
							}
						}
						if shows(["review"]) {
							part("review", "Process review", summary("review")) {
								InsightReview(model: model, insight: insight)
							}
						}
						if shows([]) {
							part("measures", "Measurements", summary("measures")) {
								InsightClusters(clusters: insight.measures, days: insight.days, grid: false).equatable()
								InsightMachine(tick: tick)
							}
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
		.onReceive(model.$splits) { insight.restore($0) }
		.onChange(of: insight.project) { _, _ in insight.restore(model.splits) }
	}
}

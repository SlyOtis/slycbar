import AppKit
import SwiftUI
import WebKit
import tray

struct Shell: View {
	static let titles = ["design": "Designer", "scout": "Inspiration", "pulls": "Pull requests", "git": "Git", "changelog": "Changelog", "insight": "Process", "settings": "Settings"]
	@ObservedObject var model: Model
	let web: WKWebView
	let sheet: NSScrollView
	let pad: NSView
	let twin: NSView
	let aside: NSView
	@ObservedObject var depot: Depot
	@FocusState private var tree: Bool
	@State private var peek: (path: String, image: NSImage?)?

	init(model: Model, web: WKWebView, sheet: NSScrollView, pad: NSView, twin: NSView, aside: NSView) {
		self.model = model
		self.web = web
		self.sheet = sheet
		self.pad = pad
		self.twin = twin
		self.aside = aside
		_depot = ObservedObject(wrappedValue: model.depot)
	}

	var files: some View {
		VStack(alignment: .leading, spacing: 4) {
			HStack(alignment: .top, spacing: 6) {
				Mark(model: model, path: model.root, on: true)
				VStack(alignment: .leading, spacing: 0) {
					Text(model.label(model.root)).font(.system(size: 10.5 * model.scale, weight: .semibold)).lineLimit(1).truncationMode(.tail).tip(model.root)
						.contextMenu { Ops(model: model, path: model.root, dir: true, top: true) }
					if model.standing.state != "on", !model.standing.root.isEmpty {
						Text(model.standing.state.isEmpty ? "waits on the slycbar choice" : "slycbar off").font(.system(size: 9.5 * model.scale, weight: .semibold)).foregroundStyle(Ink.warn)
							.cursor(.pointingHand).onTapGesture { model.openProject() }.tip("Open the slycbar settings of this project")
					}
					Trail(model: model)
				}
				Spacer(minLength: 0)
				More(model: model, path: model.root, dir: true, top: true)
			}
			.padding(.trailing, 6)
			ScrollView {
				LazyVStack(spacing: 1) {
					ForEach(model.tree) { Row(model: model, node: $0).transition(.opacity.combined(with: .move(edge: .top))) }
				}
				.padding(.bottom, 6)
				.background(Thin())
			}
			.scrollIndicators(.visible)
			.focusable().focused($tree).focusEffectDisabled()
			.simultaneousGesture(TapGesture().onEnded { tree = true })
			.onKeyPress(keys: [.delete, .deleteForward]) { _ in
				guard !model.selected.isEmpty else { return .ignored }
				model.remove(model.selected)
				return .handled
			}
		}
		.padding(EdgeInsets(top: 6, leading: 6, bottom: 0, trailing: 0))
	}

	func projects(_ paths: ArraySlice<String>) -> some View {
		VStack(spacing: 0) {
			ForEach(paths, id: \.self) { path in
				Project(model: model, path: path)
					.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.pane))
					.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1))
					.padding(.bottom, 4)
			}
		}
	}

	var listed: [Pull] {
		let kept = ([model.pull].compactMap { $0 } + model.remote.items.filter { $0.id == model.remote.opened }).filter { one in !model.pulled.contains { $0.id == one.id } }
		return kept.prefix(1) + model.pulled
	}

	var review: some View {
		let shown: [Waiting] = model.waiting.contains { $0.id == model.plan } || model.plan.isEmpty ? model.waiting : [Waiting(id: model.plan, title: model.heading, pending: model.aimed - model.decided, agent: "", repo: (model.folder as NSString).lastPathComponent)] + model.waiting
		return LazyVStack(alignment: .leading, spacing: 4, pinnedViews: [.sectionHeaders]) {
			Section {
			ForEach(shown) { set in
				let current: Bool = set.id == model.plan
				let open: Bool = current && !model.folded
				VStack(alignment: .leading, spacing: 0) {
					HStack(alignment: .firstTextBaseline, spacing: 5) {
						Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 8 * model.scale, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 10)
						VStack(alignment: .leading, spacing: 1) {
							Text(set.title).font(.system(size: 10.5 * model.scale, weight: current ? .semibold : .regular)).foregroundStyle(current ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.tail)
							HStack(spacing: 6) {
								Text([set.repo, set.agent].filter { !$0.isEmpty }.joined(separator: " · ")).lineLimit(1).truncationMode(.middle)
							if current {
								let accepted = model.questions.isEmpty ? model.steps.filter { $0.status == "accepted" }.count : model.questions.filter { $0.status == "answered" }.count
								let rejected = model.questions.isEmpty ? model.steps.filter { $0.status == "rejected" }.count : model.questions.filter { $0.status == "skipped" }.count
								let total = model.questions.isEmpty ? model.steps.count : model.questions.count
								let notes = model.steps.reduce(0) { $0 + $1.notes.count } + model.remarks.count
									Text(model.phase + (model.round > 1 ? " \(model.round)" : ""))
									if model.questions.isEmpty {
										Counts(added: model.steps.reduce(0) { $0 + $1.added }, removed: model.steps.reduce(0) { $0 + $1.removed })
									}
									Text("\(accepted)").foregroundStyle(Ink.good)
									Text("\(rejected)").foregroundStyle(Ink.bad)
									if notes > 0 {
										Label("\(notes)", systemImage: "text.bubble").labelStyle(.titleAndIcon).foregroundStyle(Ink.accent)
									}
								}
							}
							.font(.system(size: 9 * model.scale)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
						}
						Spacer(minLength: 2)
						Text("\(set.pending)").font(.system(size: 9 * model.scale, weight: .semibold)).monospacedDigit().foregroundStyle(set.pending > 0 ? Board.asked : Ink.dim)
							.padding(.horizontal, 5).background(Capsule().fill(Board.asked.opacity(set.pending > 0 ? 0.16 : 0)))
					}
					.padding(.horizontal, 4).padding(.vertical, 3)
					.contentShape(Rectangle())
					.cursor(.pointingHand).onTapGesture {
						if current {
							model.folded.toggle()
						} else {
							model.folded = false
							model.reopen(set.id)
						}
					}
					.tip(set.title + ", \(set.pending) to decide" + (current ? "; click folds it" : "; click opens it"))
					.contextMenu {
						Button("Re-review…") { model.rereview(set.id) }
						Divider()
						Button("Decline All") { model.judgeAll(set.id, "rejected") }
						Button("Approve All") { model.judgeAll(set.id, "accepted") }
					}
					if open {
						detail
					}
				}
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(current ? Ink.hover : Color.clear))
				.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(open ? Ink.line : Color.clear, lineWidth: 1))
			}
			}
			Section {
				ForEach(listed) { one in
					let current = model.pull?.id == one.id && model.sheeted
					let opened = current || (model.screen == "pulls" && model.remote.opened == one.id)
					VStack(alignment: .leading, spacing: 0) {
						HStack(alignment: .firstTextBaseline, spacing: 5) {
							Image(systemName: "arrow.triangle.pull").font(.system(size: 9 * model.scale, weight: .semibold)).foregroundStyle(Ink.accent).frame(width: 10)
							VStack(alignment: .leading, spacing: 1) {
								Text(one.title).font(.system(size: 10.5 * model.scale, weight: .semibold)).lineLimit(1).truncationMode(.tail)
								Text(one.label + " · " + one.author).font(.system(size: 9 * model.scale)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
							}
							Spacer(minLength: 2)
							Text("\(one.unseen)").font(.system(size: 9 * model.scale, weight: .semibold)).monospacedDigit().foregroundStyle(one.unseen > 0 ? Board.asked : Ink.dim)
								.padding(.horizontal, 5).background(Capsule().fill(Board.asked.opacity(one.unseen > 0 ? 0.16 : 0)))
						}
						.padding(.horizontal, 4).padding(.vertical, 3)
						.contentShape(Rectangle())
						.cursor(.pointingHand).onTapGesture { model.remote.open(one) }
						.tip(one.title + ", \(one.unseen) remote changes; click reads it in Slyed")
						if current {
							VStack(alignment: .leading, spacing: 0) {
								ForEach(Array((model.remote.filed[one.id] ?? []).filter { !$0.hunks.isEmpty }.enumerated()), id: \.element.id) { at, file in
									let notes = (model.remote.noted[one.id] ?? []).filter { $0.kind == "review_comment" && $0.path == file.path }.count
									HStack(spacing: 5) {
										Image(systemName: file.status == "added" ? "plus.circle" : file.status == "removed" ? "minus.circle" : file.status == "renamed" ? "arrow.right.circle" : "circle.dashed").font(.system(size: 10 * model.scale)).foregroundStyle(PullDiff.tint(file.status))
										Text("\(at + 1)").monospacedDigit().foregroundStyle(Ink.dim)
										Text((file.path as NSString).lastPathComponent).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
										Spacer(minLength: 2)
										if notes > 0 {
											Label("\(notes)", systemImage: "text.bubble").labelStyle(.titleAndIcon).font(.system(size: 10 * model.scale)).foregroundStyle(Ink.accent)
										}
										Counts(added: file.additions, removed: file.deletions)
									}
									.font(.system(size: 10.5 * model.scale))
									.padding(.horizontal, 4).padding(.vertical, 2)
									.contentShape(Rectangle())
									.cursor(.pointingHand).onTapGesture { model.remote.review(one, file.path) }
									.tip(file.path + "; click goes to its changes")
									.contextMenu {
										Button("Compare the Whole File") { model.remote.compare(file, one) }
										Button("Copy Path") { copy(file.path) }
									}
								}
							}
							.padding(6)
						}
					}
					.background(RoundedRectangle(cornerRadius: Ink.row).fill(opened ? Ink.accent.opacity(0.18) : Color.clear))
					.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(opened ? Ink.accent.opacity(0.6) : Color.clear, lineWidth: 1))
				}
			}
		}
		.padding(.horizontal, 6).padding(.bottom, 6)
	}

	var detail: some View {
		VStack(alignment: .leading, spacing: 4) {
			if !model.remarks.isEmpty {
				Label("\(model.remarks.count) on the plan", systemImage: model.remarks.contains { $0.question } ? "questionmark.bubble" : "text.bubble").labelStyle(.titleAndIcon)
					.font(.system(size: 11 * model.scale)).foregroundStyle(Ink.accent).padding(.horizontal, 4)
					.tip(model.remarks.map { ($0.question ? "? " : "") + $0.text }.joined(separator: "\n"))
			}
			ForEach(model.unanswered) { asked in
				HStack(spacing: 5) {
					Image(systemName: asked.mark).font(.system(size: 10 * model.scale)).foregroundStyle(asked.tint)
					Text(asked.label).monospacedDigit().foregroundStyle(Ink.dim)
					Text(asked.title).foregroundStyle(asked.id == model.question ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.tail)
					Spacer(minLength: 2)
					Text(model.origin(asked)).font(.system(size: 10 * model.scale)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
				}
				.font(.system(size: 12 * model.scale))
				.padding(.horizontal, 4).padding(.vertical, 2)
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(asked.id == model.question ? Ink.hover : Color.clear))
				.contentShape(Rectangle())
				.cursor(.pointingHand).onTapGesture { model.visit(asked.id) }
				.tip(asked.text)
			}
			ForEach(Array(model.steps.enumerated()), id: \.element.id) { at, step in
				HStack(spacing: 5) {
					Image(systemName: step.mark).font(.system(size: 10 * model.scale)).foregroundStyle(step.tint)
					Text("\(at + 1)").monospacedDigit().foregroundStyle(Ink.dim)
					Mentioned(model: model, text: step.title, base: model.base, size: 10.5 * model.scale, color: at == model.step ? Ink.fg : Ink.dim, lines: 1, lazy: true)
					Spacer(minLength: 2)
					if !step.notes.isEmpty {
						Label("\(step.notes.count)", systemImage: step.notes.contains { $0.question } ? "questionmark.bubble" : "text.bubble").labelStyle(.titleAndIcon).font(.system(size: 10 * model.scale)).foregroundStyle(Ink.accent)
					}
					Counts(added: step.added, removed: step.removed)
				}
				.font(.system(size: 12 * model.scale))
				.padding(.horizontal, 4).padding(.vertical, 2)
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(at == model.step ? Ink.hover : Color.clear))
				.contentShape(Rectangle())
				.cursor(.pointingHand).onTapGesture { model.visit(at) }
				.tip(model.short(step.path) + (step.why.isEmpty ? "" : " · " + step.why))
				.contextMenu {
					Button("Copy Path") { copy(step.path) }
					Button("Copy Proposed Contents") { copy(step.proposed) }
				}
			}
		}
		.padding(6)
	}

	func fileRow(_ agent: Agent, _ path: String) -> some View {
		HStack(spacing: 5) {
			Text((path as NSString).lastPathComponent).foregroundStyle(path == model.file ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.middle)
			Spacer(minLength: 2)
			if let count = model.counts[path] {
				Counts(added: count.0, removed: count.1)
			}
			Badge(text: agent.acts[path] ?? "open", color: agent.color, scale: model.scale)
		}
			.font(.system(size: 12 * model.scale))
			.padding(.leading, 17).padding(.vertical, 2)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(RoundedRectangle(cornerRadius: Ink.row).fill(path == model.file ? Ink.hover : Color.clear))
			.background {
				if agent.status == "busy", path == agent.files.first {
					RowGlow(color: agent.color)
				}
			}
			.contentShape(Rectangle())
			.cursor(.pointingHand).onTapGesture { model.review(path, agent.acts[path] == "reads" ? agent.name : "") }
			.tip(model.hint(agent, path))
			.onHover { model.status = $0 ? model.hint(agent, path) : "" }
			.contextMenu { Button("Copy Path") { copy(path) } }
			.transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
	}

	func agentHead(_ agent: Agent) -> some View {
		HStack(spacing: 6) {
			Beat(color: agent.color, on: agent.status == "busy")
			Mentioned(model: model, text: agent.name, base: model.base, size: 10.5 * model.scale, semibold: true, lines: 1, lazy: true)
			Text(agent.status).foregroundStyle(Ink.dim)
			Spacer(minLength: 0)
			Act(name: "checklist", tip: "Review what " + agent.name + " wrote, in the order it wrote it") { model.audit(agent) }
			Hover { over in
				Text("×").font(.system(size: 13)).foregroundStyle(over ? Ink.bad : Ink.dim).padding(.horizontal, 2).contentShape(Rectangle())
					.onTapGesture(count: 2) { model.end(agent) }
			}
			.fixedSize()
			.tip("Double click to close " + agent.name + ", the process gets SIGTERM")
		}
		.font(.system(size: 12 * model.scale))
		.padding(.horizontal, 4).padding(.top, 4)
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture {
			model.asking = agent
			model.palette = "answer"
			model.query = ""
		}
		.tip(agent.status == "busy" || agent.status == "idle" ? agent.dir : agent.name + " is waiting, click to answer")
		.contextMenu {
			Button("Close Session") {
				model.end(agent)
			}
			Button("Hide") { model.hide(agent) }
			Gate(model: model, kind: "agent", target: agent.sid, title: "this session")
		}
	}

	var agents: some View {
		LazyVStack(alignment: .leading, spacing: 4) {
				VStack(alignment: .leading, spacing: 1) {
					ForEach(model.tick.shown) { agent in
						agentHead(agent)
						if let check = agent.answer {
							Text(check.text).font(.system(size: 11 * model.scale)).foregroundStyle(check.state == "waiting" ? Ink.warn : check.state == "done" ? Ink.good : Ink.dim)
								.lineLimit(2).padding(.leading, 17).frame(maxWidth: .infinity, alignment: .leading)
								.tip(agent.name + " answered Slyed's idle check")
						}
						ForEach(agent.files, id: \.self) { path in
							fileRow(agent, path)
						}
						.animation(.spring(response: 0.36, dampingFraction: 0.82), value: agent.files)
					}
				}
		}
		.padding(.horizontal, 6).padding(.bottom, 6)
	}

	var agentsHead: some View {
			HStack(spacing: 0) {
				Text("AGENTS").font(.system(size: 10 * model.scale)).tracking(0.6).foregroundStyle(Ink.dim).padding(.horizontal, 4)
				Spacer(minLength: 0)
				if model.doubted.count > 0 {
					Icon(name: "questionmark.bubble", size: 12 * model.scale, tip: "Questions, Drafts: \(model.doubted.challenges) memory records wait as a challenge and \(model.doubted.proposals) agent definition changes are proposed") {
						model.items = "draft"
						model.openQuestions()
					}
					.overlay(alignment: .topTrailing) { Tally(count: model.doubted.count) }
					.padding(.trailing, 4)
				}
				Icon(name: "moon.zzz", size: 12 * model.scale, tip: "End the idle sessions: every Claude Code session that is idle, has no open question and runs no subagent is sent a terminate signal after you confirm the list; working and waiting ones are kept") {
					model.tidy()
				}
				.padding(.trailing, 4)
				Icon(name: "square.grid.3x1.below.line.grid.1x2", on: model.boardOpen, size: 12 * model.scale, tip: "Board: the tasks and the live work of every agent, esc closes") {
					model.board()
				}
				.padding(.trailing, 4)
			}
		.padding(.horizontal, 6).padding(.top, 2).padding(.bottom, 2)
	}

	func panes(_ coding: Bool, _ wide: CGFloat) -> some View {
		let both: Bool = coding && model.preview && model.mode == "both"
		let twinned: Bool = coding && model.twinned
		let across: CGFloat = max(wide - 6, 1)
		let left: CGFloat? = twinned && !both ? across * CGFloat(model.splits["split.sides"] ?? 0.5) : nil
		let middle: CGFloat? = both && !twinned ? across * CGFloat(model.splits["split.preview"] ?? 0.5) : nil
		let apart: Bool = coding && !twinned && !both && !(model.preview && model.mode == "preview") && !model.beside.isEmpty
		let first: CGFloat? = apart ? across * CGFloat(model.splits["split.beside"] ?? 0.5) : nil
		return HStack(spacing: both && twinned ? 6 : 0) {
			Native(view: twin).frame(width: left).frame(maxWidth: left ?? (twinned ? .infinity : 0), maxHeight: .infinity)
				.clipShape(RoundedRectangle(cornerRadius: Ink.card))
				.opacity(coding && model.twinned ? 1 : 0)
			if twinned, !both {
				Splitter(model: model, key: "split.sides", total: across)
			}
			Native(view: pad).frame(width: middle ?? first).frame(maxWidth: middle ?? first ?? (coding && !(model.preview && model.mode == "preview") ? .infinity : 0), maxHeight: .infinity)
				.clipShape(RoundedRectangle(cornerRadius: Ink.card))
				.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(model.pane == "code" ? Ink.accent.opacity(0.25) : Ink.line, lineWidth: 1).opacity(both ? 1 : 0))
				.opacity(coding && !(model.preview && model.mode == "preview") ? 1 : 0)
				.overlay(alignment: .bottomTrailing) {
					if coding, !(model.preview && model.mode == "preview") {
						Zoomer(pulse: model.pulse, model: model)
					}
				}
			if apart {
				Splitter(model: model, key: "split.beside", total: across)
			}
			Native(view: aside).frame(maxWidth: apart ? .infinity : 0, maxHeight: .infinity)
				.clipShape(RoundedRectangle(cornerRadius: Ink.card))
				.opacity(apart ? 1 : 0)
				.overlay(alignment: .topTrailing) {
					if apart {
						HStack(spacing: 0) {
							Text((model.beside as NSString).lastPathComponent).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).padding(.leading, 8)
							Icon(name: "xmark", size: 10, tip: "Close this pane") { model.unside() }
						}
						.background(Capsule().fill(Ink.slab)).overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1)).padding(8)
					}
				}
			if both, !twinned {
				Splitter(model: model, key: "split.preview", total: across)
			}
			Stage(sight: model.sight, web: web, shown: model.seen && (!coding || (model.preview && model.mode != "code")) && !model.boardOpen && !model.kitOpen && !model.memoryOpen && !model.sheeted).frame(maxWidth: !coding || (model.preview && model.mode != "code") ? .infinity : 0, maxHeight: .infinity)
				.clipShape(RoundedRectangle(cornerRadius: Ink.card))
				.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(model.pane == "preview" ? Ink.accent.opacity(0.25) : Ink.line, lineWidth: 1).opacity(both ? 1 : 0))
				.opacity(!coding || (model.preview && model.mode != "code") ? 1 : 0)
				.overlay(alignment: .bottomTrailing) {
					if !model.file.isEmpty, model.media != "video", model.media != "audio", !coding || (model.preview && model.mode != "code") {
						Enlarger(sight: model.sight, model: model)
					}
				}
		}
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1).opacity(coding && model.preview && model.mode == "both" ? 0 : 1))
		.shadow(color: .black.opacity(0.4), radius: 9, y: 2)
	}

	@ViewBuilder var bar: some View {
		if model.boardOpen {
			let chat = !model.hidden.contains("chat")
			Toggles {
				Icon(name: "rectangle.split.3x1", on: chat && !model.graph && !model.drawing, size: 11, tip: "Agents: the live work of every session below the lanes") { model.lower(false) }
				Icon(name: "circle.hexagongrid", on: chat && model.graph, size: 11, tip: "Graph: sessions, agents, tasks, commits and the files they changed, in 3D and live") { model.lower(true) }
				Icon(name: "point.3.connected.trianglepath.dotted", on: chat && model.drawing, size: 11, tip: "Drawing: the folders, files, symbols, dependencies, plans and records of the repo, drawn from slybar graph") { model.lower(false, true) }
			}
		} else if !model.inspected.isEmpty {
			Text(model.short(model.inspected)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
			Toggles {
				Icon(name: "point.3.connected.trianglepath.dotted", on: !model.outline, tip: "Graph: this level drawn with what it holds, calls and uses") { model.outline = false }
				Icon(name: "list.bullet", on: model.outline, tip: "Functions: the functions, types, constants and dependencies of this file as a list") { model.outline = true }
			}
			Icon(name: "arrow.clockwise", tip: "Index Now") { model.indexNow(model.inspected) }
			Icon(name: "xmark", tip: "Close Architecture, esc") { model.inspected = "" }
		} else if !model.graphed.isEmpty, !model.kitOpen, !model.memoryOpen {
			GraphBar(model: model)
		} else if model.kitOpen {
			Text(model.short(model.base)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
		} else {
		switch model.screen {
		case "design": DesignBar(model: model, studio: model.studio)
		case "scout": ScoutBar(model: model, lookout: model.lookout)
		case "git": GitBar(model: model, depot: model.depot, grove: model.grove)
		case "insight": InsightBar(model: model, insight: model.insight)
		default: EmptyView()
		}
		}
	}

	var body: some View {
		let coding = !model.file.isEmpty && model.media.isEmpty
		let easel = coding && !model.paged && model.mode == "canvas" && !model.canvas.isEmpty && !model.boardOpen && !model.kitOpen && !model.memoryOpen
		let framed = model.paged || easel
		return 		VStack(spacing: 0) {
			HStack(spacing: 6) {
				Spacer().frame(width: 70)
				Icon(name: "chevron.left", tip: "Back, ⌘[") { model.back() }.disabled(!model.earlier).opacity(model.earlier ? 1 : 0.3)
				Icon(name: "chevron.right", tip: "Forward, ⌘]") { model.forward() }.disabled(!model.later).opacity(model.later ? 1 : 0.3)
				Text(model.memoryOpen ? "Memory" : model.kitOpen ? "Project" : model.paged ? Shell.titles[model.screen] ?? "" : !model.inspected.isEmpty ? (model.inspected as NSString).lastPathComponent + " - Architecture" : !model.graphed.isEmpty && !model.boardOpen ? model.label(model.graphed) + " - Graph" : model.file.isEmpty ? "Slyed" : (model.file as NSString).lastPathComponent).font(.system(size: 13, weight: .semibold))
				if !model.paged, !model.memoryOpen, !model.kitOpen, model.dirty.contains(model.file) {
					Circle().fill(Ink.dim).frame(width: 6, height: 6)
				}
				if !model.paged, !model.memoryOpen, !model.kitOpen, model.inspected.isEmpty, model.graphed.isEmpty, !model.file.isEmpty {
					Text(model.short(model.file)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
						.tip("Click to copy the path")
						.cursor(.pointingHand).onTapGesture {
							copy(model.file)
							model.status = "path copied"
						}
						.contextMenu {
							Button("Copy Path") { copy(model.file) }
							Button("Copy Relative Path") { copy(model.relative(model.file)) }
							Button("Copy File Name") { copy((model.file as NSString).lastPathComponent) }
							Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: model.file)]) }
						}
				}
				if model.reviewing, let from = model.waiting.first(where: { $0.id == model.plan })?.agent, !from.isEmpty {
					Text(from).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.accent).lineLimit(1).fixedSize().padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Ink.accent.opacity(0.16))).tip("The session that put this review up")
				}
				bar
				Spacer(minLength: 8)
				Crew(tick: model.tick) { crew in
					if let agent = crew.first(where: { $0.files.contains(model.file) }) {
						HStack(spacing: 4) {
							Circle().fill(agent.color).frame(width: 7, height: 7)
							Text(agent.name + " " + agent.status).font(.system(size: 11)).foregroundStyle(Ink.dim)
						}
						.tip("An agent touched this file recently")
					}
				}
				if model.preview || !model.canvas.isEmpty, !model.paged, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
					Toggles {
						Icon(name: "chevron.left.forwardslash.chevron.right", on: model.mode == "code", tip: "Code") { model.show("code") }
						Icon(name: "rectangle.split.2x1", on: model.mode == "both", tip: "Code and preview") { model.show("both") }
						Icon(name: "eye", on: model.mode == "preview", tip: "Preview") { model.show("preview") }
						if !model.canvas.isEmpty {
							Icon(name: "scribble.variable", on: model.mode == "canvas", tip: "Drawing: the artboards, pen, shapes and layers") { model.show("canvas") }
						}
					}
				}
				if easel {
					CanvasBar(lectern: model.lectern)
				}
				if model.memoryOpen {
					Menu {
						Button("every domain") { model.recall.domain = "" }
						ForEach(Recall.domains, id: \.self) { name in
							Button(name) { model.recall.domain = name }
						}
					} label: {
						Image(systemName: "scope").font(.system(size: 13)).foregroundStyle(model.recall.domain.isEmpty ? Ink.dim : Ink.accent)
						if !model.recall.domain.isEmpty {
							Text(model.recall.domain).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.accent)
						}
					}
					.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip(model.recall.domain.isEmpty ? "Every domain; pick one to see only its records" : "Only the records of " + model.recall.domain)
					Menu {
						ForEach(Recall.orders, id: \.0) { order in
							Button((model.recall.order == order.0 ? "✓ " : "") + order.2) { model.recall.order = order.0 }
						}
					} label: {
						Image(systemName: "arrow.up.arrow.down").font(.system(size: 12)).foregroundStyle(Ink.dim)
					}
					.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("Sort the records")
					Icon(name: "tray.and.arrow.down", tip: "Extract: the judge reads every session log not read before and drafts what is worth keeping") { model.recall.extract() }
					Icon(name: "wand.and.stars", tip: "Clean up the repo picked on the left: the judge rewrites every row by its rules and drops what is uncertain, contradicted, restated or about another repo") { model.recall.align() }
				}
				if model.paged || model.memoryOpen {
					Icon(name: "magnifyingglass", tip: "Search this page, words or /regexp/") { model.seek() }
				}
				if !model.comparing.isEmpty {
					Text(model.comparing + (model.region.isEmpty ? "" : " · " + model.region)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
					Icon(name: "chevron.up", tip: "Previous changed region") { model.walk(false) }
					Icon(name: "chevron.down", tip: "Next changed region") { model.walk(true) }
					Icon(name: "xmark", tip: "Close the comparison") { model.leave() }
				}
				if !model.proposal.isEmpty {
					Text("Claude Code proposes a change to " + model.proposal).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
					Pill(title: "accept", on: true) { model.decide(true) }
					Pill(title: "reject", on: false) { model.decide(false) }
				}
					if model.reviewing, !model.paged, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
						Toggles {
							Icon(name: "rectangle", on: model.view == "single", tip: "Single view, each change in one column") { model.look("single") }
							Icon(name: "rectangle.split.2x1", on: model.view == "sides", tip: "Side by side, the current lines left and the proposed right") { model.look("sides") }
						}
					}
					if model.boardOpen {
						let chat = !model.hidden.contains("chat")
						Icon(name: "magnifyingglass", tip: "Search the board: the tasks by number, title, kind, status, branch and session, filtered by domain") { model.seek() }
						Queue(model: model, live: model.live)
						Icon(name: chat ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right", tip: chat ? "Hide the agents below the lanes" : "Show the agents below the lanes") { model.chat() }
					}
					if model.screen == "pulls" {
						RemoteBar(model: model, remote: model.remote)
					}
					if model.pull != nil, !model.paged {
						Toggles {
							Icon(name: "rectangle", on: model.view == "single", tip: "Single view, the base and the head in one column") { model.look("single") }
							Icon(name: "rectangle.split.2x1", on: model.view == "sides", tip: "Side by side, the base left and the head right") { model.look("sides") }
						}
						Icon(name: "plus.bubble", tip: "Comment on the selected lines: sent to GitHub as a review comment on this pull request") { model.commentPull() }
					}
					if model.tracked, !model.boardOpen, !model.kitOpen, !model.memoryOpen, model.diff || model.sides || model.counts[model.file] != nil || model.dirty.contains(model.file) {
						Toggles {
							Icon(name: "plus.forwardslash.minus", on: model.diff, tip: "Inline diff against " + model.depot.base + ", ⇧⌘D", action: model.flip)
							Icon(name: "arrow.left.arrow.right", on: model.sides, tip: "Side by side with " + model.depot.base, action: model.flipSides)
						}
					}
					Rectangle().fill(Ink.line).frame(width: 1, height: 14).padding(.horizontal, 3)
					HStack(spacing: 4) {
						Owl(on: model.screen == "insight", tip: "Process: the flow explained for the project, its plan, spec, architecture and design, what runs now, the run history and performance, the process review and the measurements, ⌘I") { model.openInsight() }
						Crew(tick: model.tick) { crew in
							if !crew.isEmpty || model.boardOpen {
								Icon(name: "square.grid.3x1.below.line.grid.1x2", on: model.boardOpen, tip: "Board: the tasks and the live work of every agent, esc closes") { model.board() }
							}
						}
						if !model.plan.isEmpty, model.questions.isEmpty {
							Icon(name: "checklist", tip: "Review, ⇧⌘R") { model.resume() }
						}
						Icon(name: "arrow.triangle.branch", on: model.screen == "git", tip: "Git: the branches with their worktrees, the changes, stage, commit, merge, cherry-pick, stash and the history, ⌘9, ⌘3") { model.openGit() }
						Icon(name: "shippingbox", on: model.kitOpen, tip: "Project: its tasks, agents, skills and memory") { model.openKit() }
						Icon(name: "brain", on: model.memoryOpen, tip: "Memory: browse, search, sort, align and clean every record by repo and session, ⌘8" + (model.drafted > 0 ? "; \(model.drafted) drafts of this repo wait for accept or reject" : "")) { model.openMemory() }
							.overlay(alignment: .topTrailing) { Tally(count: model.drafted) }
						Icon(name: "paintpalette", on: model.screen == "design", tip: "Designer: inspiration boards, the app's screenshots and their findings, concepts compared and the spec agents read, ⌘7") { model.openDesign() }
							.overlay(alignment: .topTrailing) { Tally(count: model.unseen["design"] ?? 0) }
						Icon(name: "binoculars", on: model.screen == "scout", tip: "Inspiration: the top posts of the AI subreddits and the rising GitHub repos, searchable, with their growth, ⌘5") { model.openScout() }
							.overlay(alignment: .topTrailing) { Tally(count: model.unseen["scout"] ?? 0) }
						Icon(name: "arrow.triangle.pull", on: model.screen == "pulls", tip: "Pull requests: the ones that concern you through gh, with their reviews, comments and review comments, and what is new since you looked" + (model.pulled.isEmpty ? "" : "; \(model.pulled.count) with remote changes")) { model.openRemote() }
							.overlay(alignment: .topTrailing) { Tally(count: model.unseen["pulls"] ?? 0) }
						Icon(name: "switch.2", on: model.screen == "project", tint: model.standing.state.isEmpty && !model.standing.root.isEmpty ? Ink.warn : Ink.accent, tip: model.standing.state.isEmpty ? "slycbar waits on the choice for this project: pick the parts to turn on, ⌘4" : "slycbar for this project: every part with its switch and what is left out, ⌘4") { model.openProject() }
							.overlay(alignment: .topTrailing) { Tally(count: model.unseen["project"] ?? 0) }
						Icon(name: "questionmark.bubble", on: model.questionsOpen, tip: "Questions: every open question, answered in the panel on the right, ⌘2") { model.openQuestions() }
							.overlay(alignment: .topTrailing) { Tally(count: model.questions.filter { $0.status == "pending" && $0.item != "decision" }.count) }
					}
			}
			.padding(.trailing, 8)
			.frame(height: model.full ? 0 : 38).opacity(model.full ? 0 : 1).clipped()
			HStack(spacing: 0) {
				if !model.bare, !model.full {
					Color.clear.frame(width: model.width + 6).overlay(alignment: .top) {
					Rows {
						let open = (model.roots.contains(model.root) ? model.roots : model.roots + [model.root]).split(separator: model.root, omittingEmptySubsequences: false)
						ForEach(Array(open.enumerated()), id: \.offset) { index, group in
							if index > 0, !model.tucked {
								files.frame(minHeight: 120, maxHeight: .infinity)
									.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.pane))
									.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(LinearGradient(colors: [Color.white.opacity(0.3), Ink.tile, Color.white.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
									.padding(.bottom, 4)
							}
							if !group.isEmpty {
								ViewThatFits(in: .vertical) {
									projects(group)
									ScrollView { projects(group).background(Thin()) }.scrollIndicators(.visible)
								}
								.layoutPriority(2)
							}
						}
						if !model.plan.isEmpty || !model.waiting.isEmpty || !listed.isEmpty {
							Color.clear.frame(height: 12)
								.contentShape(Rectangle())
								.cursor(.resizeUpDown)
								.onHover { over in
									if over { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
								}
								.gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { drag in
									model.span = max(60, (model.span > 0 ? model.span : 300) - drag.translation.height + model.dragged)
									model.dragged = drag.translation.height
									UserDefaults.standard.set(model.span, forKey: "span")
								}.onEnded { _ in model.dragged = 0 })
								.tip("Drag to resize the reviews")
							HStack(spacing: 4) {
								Text("REVIEWS").font(.system(size: 10 * model.scale)).tracking(0.6).foregroundStyle(Ink.dim)
								Text("\(max(model.waiting.count + listed.count, 1))").font(.system(size: 10 * model.scale)).monospacedDigit().foregroundStyle(Ink.dim)
								Spacer(minLength: 0)
							}
							.padding(.horizontal, 10).padding(.top, 2).padding(.bottom, 2)
							ScrollView {
								review.fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4).padding(.vertical, 5)
									.background(GeometryReader { box in
										Color.clear.onAppear { model.lofty = box.size.height }.onChange(of: box.size.height) { _, tall in model.lofty = tall }
									})
									.background(Thin())
							}
							.scrollIndicators(.visible)
							.frame(minHeight: min(max(model.lofty, 24), 60), maxHeight: model.span > 0 ? min(model.span, max(model.lofty, 24)) : max(model.lofty, 24))
							.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.accent.opacity(0.1)))
							.clipShape(RoundedRectangle(cornerRadius: Ink.card))
							.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.accent.opacity(0.45), lineWidth: 1))
							.padding(.bottom, 4)
							.layoutPriority(1)
						}
						if !model.hidden.contains("agents") {
							Crew(tick: model.tick) { crew in
								if !model.tick.shown.isEmpty {
									Color.clear.frame(height: 12)
										.overlay {
											Color.clear.frame(height: 26)
												.contentShape(Rectangle())
												.cursor(.resizeUpDown)
												.onHover { over in
													if over { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
												}
												.gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { drag in
													model.high = max(40, (model.high > 0 ? model.high : model.grown) - drag.translation.height + model.dragged)
													model.dragged = drag.translation.height
													UserDefaults.standard.set(model.high, forKey: "high")
												}.onEnded { _ in model.dragged = 0 })
												.onTapGesture(count: 2) {
													model.high = 0
													UserDefaults.standard.set(0, forKey: "high")
												}
												.tip("Drag to resize, double click to fit the agents")
										}
										.zIndex(1)
									agentsHead
									ScrollView {
										agents.fixedSize(horizontal: false, vertical: true)
											.background(GeometryReader { box in
												Color.clear.onAppear { model.fit(box.size.height) }.onChange(of: box.size.height) { _, tall in model.fit(tall) }
											})
											.background(Thin())
									}
									.scrollIndicators(.visible)
									.frame(minHeight: min(model.fitted, 60), maxHeight: model.high > 0 ? min(model.high, model.fitted) : model.fitted)
									.layoutPriority(1)
									.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.info.opacity(0.1)))
									.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.info.opacity(0.3), lineWidth: 1))
									.onHover {
										model.resting = !$0
										if !$0 {
											model.fitted = model.grown
										}
									}
								}
							}
						}
						if !model.hidden.contains("meters") {
							Meters(tick: model.tick, scale: model.scale)
						}
					}
					.frame(width: model.width)
					.padding(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 0))
					.onHover { model.over = $0 }
					}
					.transition(.move(edge: .leading).combined(with: .opacity))
					Grip(across: true) { at, _ in
						model.width = min(900, max(140, at.x - 9))
						UserDefaults.standard.set(model.width, forKey: "width")
					}
					.frame(width: 7)
				}
				VStack(spacing: 0) {
					VStack(spacing: 6) {
						ZStack {
							GeometryReader { area in panes(coding, area.size.width) }
							.opacity(model.boardOpen || model.kitOpen || model.memoryOpen || model.sheeted || framed || !model.inspected.isEmpty || !model.graphed.isEmpty ? 0 : 1).allowsHitTesting(!model.boardOpen && !model.kitOpen && !model.memoryOpen && !model.sheeted && !framed && model.inspected.isEmpty && model.graphed.isEmpty)
							if !model.boardOpen, !model.kitOpen, !model.memoryOpen, model.sheeted, !model.paged {
								Zoomer(pulse: model.pulse, model: model).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
							}
							if model.sheeted, !model.paged, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
								Native(view: sheet).frame(maxWidth: .infinity, maxHeight: .infinity)
									.clipShape(RoundedRectangle(cornerRadius: Ink.card))
									.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1))
							}
							if model.paged, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
								switch model.screen {
								case "design": DesignSection(model: model, studio: model.studio)
								case "changelog": ChangelogSection(model: model, chronicle: model.chronicle)
								case "scout": ScoutSection(model: model, lookout: model.lookout)
								case "pulls": RemoteSection(model: model, remote: model.remote)
								case "git": GitSection(model: model, depot: model.depot, grove: model.grove)
								case "insight": InsightSection(model: model, insight: model.insight, tick: model.tick, depot: model.depot)
								case "settings": Tuning(model: model)
								default: EmptyView()
								}
							}
							if easel, !model.sheeted {
								Easel(lectern: model.lectern)
							}
							if model.boardOpen {
								Board(model: model, live: model.live, tick: model.tick).transition(.opacity)
							}
							if model.kitOpen {
								KitPanel(model: model).transition(.opacity)
							}
							if model.memoryOpen {
								MemoryPanel(model: model, recall: model.recall).transition(.opacity)
							}
							if !model.inspected.isEmpty, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
								FunctionGraph(model: model, path: model.inspected).transition(.opacity)
							}
							if !model.graphed.isEmpty, model.inspected.isEmpty, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
								GraphPage(model: model, path: model.graphed).transition(.opacity)
							}
						}
						if model.reviewing || model.sheeted || model.noting, !model.paged, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
							Feedback(model: model)
						}
					}
					.padding(model.full ? EdgeInsets() : EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 6))
					HStack(spacing: 10) {
						if !model.status.isEmpty || !model.running.isEmpty {
							Label {
								Mentioned(model: model, text: model.status.isEmpty ? model.running : model.status, base: model.base, size: 11, lines: 1, markdown: false, spacing: 0, lazy: true)
							} icon: {
								Image(systemName: "info.circle")
							}
							.labelStyle(.titleAndIcon).font(.system(size: 11, weight: .medium))
								.foregroundStyle(Ink.fg).padding(.horizontal, 8).padding(.vertical, 2)
								.background(Capsule().fill(Ink.accent.opacity(0.35)))
								.overlay(Capsule().strokeBorder(Ink.accent.opacity(0.6), lineWidth: 1))
								.transition(.opacity)
								.onTapGesture {
									if let line = model.incoming {
										model.line(line)
									}
								}
								.cursor(model.incoming == nil ? .arrow : .pointingHand)
								.tip(model.incoming == nil ? "" : "Go to the changed lines")
						}
						if let count = model.counts[model.file] {
							Counts(added: count.0, removed: count.1).tip("Lines added and removed against HEAD")
						}
						Indexed(base: model.base, building: model.indexing)
						Spacer(minLength: 8)
						if !model.hidden.contains("stats") {
							Readout(pulse: model.pulse, cursor: false)
						}
						if model.claude {
							Text("Claude Code").tip("A Claude Code session is connected to this editor through /ide")
						}
						Text(model.server)
						Readout(pulse: model.pulse, cursor: true)
						Icon(name: "wand.and.stars", tip: "Format the file", action: model.format)
						Hover { over in
							Button(action: model.impact) {
								Text("☢").font(.system(size: 17)).foregroundStyle(over ? Ink.fg : Ink.dim).contentShape(Rectangle())
							}
							.buttonStyle(.plain).cursor(.pointingHand).focusable(false)
						}
						.tip("What your total token usage costs the planet in energy and water")
						Hover { over in
							Button(action: model.warp) {
								Text("WARP").font(.custom("Impact", size: 11)).tracking(1.5).foregroundStyle(over ? Ink.fg : Ink.dim).contentShape(Rectangle())
							}
							.buttonStyle(.plain).cursor(.pointingHand).focusable(false)
						}
						.tip("Warp through the git history of what is open, by who did what")
						.opacity(model.hidden.contains("warp") ? 0 : 1).allowsHitTesting(!model.hidden.contains("warp")).frame(maxWidth: model.hidden.contains("warp") ? 0 : nil)
					}
					.font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
					.padding(.leading, 12).padding(.trailing, 6).frame(height: model.full ? 0 : 22).padding(.bottom, model.full ? 0 : 5).opacity(model.full ? 0 : 1).clipped()
				}
			}
		}
		.foregroundStyle(Ink.fg)
		.background(alignment: .leading) {
			Group {
				if !model.bare, !model.full {
					Ink.accent.opacity(0.14).frame(width: model.width + 9)
				}
			}
		}
		.background(Ink.backdrop)
		.overlay(alignment: .top) {
			ZStack(alignment: .top) {
			if model.talk != nil {
				ZStack {
					Color.black.opacity(0.4).contentShape(Rectangle()).cursor(.arrow).onTapGesture { model.talk = nil }
					Talking(model: model).movable().padding(24).transition(.scale(scale: 0.95).combined(with: .opacity))
				}
				.zIndex(2)
			}
			if model.filtering {
				ZStack {
					Color.black.opacity(0.4).contentShape(Rectangle()).cursor(.arrow).onTapGesture { model.filtering = false }
					Filtering(model: model, live: model.live).movable().padding(24).transition(.scale(scale: 0.95).combined(with: .opacity))
				}
			}
			GeometryReader { window in
				ZStack(alignment: .topTrailing) {
					if model.questionsOpen {
						Color.black.opacity(0.25).contentShape(Rectangle()).cursor(.arrow).onTapGesture { model.questionsOpen = false }.transition(.opacity)
						QuestionsPanel(model: model, pulse: model.pulse, window: window.size)
							.padding(.top, 50).padding(.trailing, 10)
							.transition(.move(edge: .trailing).combined(with: .opacity))
					}
					if model.screen == "project" {
						Color.black.opacity(0.25).contentShape(Rectangle()).cursor(.arrow).onTapGesture { model.screen = "" }.transition(.opacity)
						ProjectSection(model: model, window: window.size)
							.padding(.top, 50).padding(.trailing, 10)
							.transition(.move(edge: .trailing).combined(with: .opacity))
					}
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
				.animation(.spring(response: 0.34, dampingFraction: 0.84), value: model.screen)
				.animation(.spring(response: 0.34, dampingFraction: 0.84), value: model.questionsOpen)
			}
			.allowsHitTesting(model.questionsOpen || model.screen == "project")
			if !model.peeked.isEmpty {
				ZStack {
					Color.black.opacity(0.45).contentShape(Rectangle()).cursor(.arrow).onTapGesture { model.peeked = "" }
					VStack(spacing: 0) {
						HStack(spacing: 8) {
							Image(systemName: "photo").font(.system(size: 12)).foregroundStyle(Ink.accent)
							Text((model.peeked as NSString).lastPathComponent).font(.system(size: 13, weight: .semibold)).lineLimit(1)
							Text(model.short(model.peeked)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
							Spacer(minLength: 8)
							Icon(name: "arrow.up.forward.square", tip: "Open the image in the editor") {
								let path = model.peeked
								model.peeked = ""
								model.boardOpen = false
								model.jump(path, nil)
							}
							Icon(name: "xmark", tip: "Close, esc") { model.peeked = "" }
						}
						.padding(.horizontal, 14).padding(.vertical, 10)
						Rectangle().fill(Ink.line).frame(height: 1)
						if let image = (peek?.path == model.peeked ? peek?.image : nil) {
							Image(nsImage: image).resizable().scaledToFit().padding(12)
						} else if peek?.path == model.peeked {
							Text("the image is gone from " + model.short(model.peeked)).font(.system(size: 12)).foregroundStyle(Ink.dim).padding(40)
						} else {
							Spacer(minLength: 0)
						}
					}
					.foregroundStyle(Ink.fg)
					.background(.regularMaterial, in: RoundedRectangle(cornerRadius: Ink.float))
					.overlay(RoundedRectangle(cornerRadius: Ink.float).strokeBorder(Ink.line, lineWidth: 1))
					.shadow(color: .black.opacity(0.45), radius: 28, y: 10)
					.padding(60)
				}
			}
			if model.palette == "answer", let agent = model.asking {
				GeometryReader { window in
					ZStack {
						Color.black.opacity(0.4).contentShape(Rectangle()).cursor(.arrow).onTapGesture { model.close() }
						Answering(model: model, agent: agent, window: window.size).transition(.scale(scale: 0.95).combined(with: .opacity))
					}
				}
			} else if !model.palette.isEmpty {
				ZStack(alignment: .top) {
					Color.black.opacity(0.2).contentShape(Rectangle()).cursor(.arrow).onTapGesture { model.close() }
					if model.palette == "order" {
						PlanBox(model: model).movable().padding(.top, 70).transition(.scale(scale: 0.92, anchor: .top).combined(with: .opacity).combined(with: .offset(y: -14)))
					} else {
						Palette(model: model).movable().padding(.top, 70).transition(.scale(scale: 0.92, anchor: .top).combined(with: .opacity).combined(with: .offset(y: -14)))
					}
				}
			}
			}
			.animation(.spring(response: 0.32, dampingFraction: 0.78), value: model.palette.isEmpty)
		}
		.overlay { Bubble() }
		.ignoresSafeArea()
		.preferredColorScheme(.dark)
		.transaction { if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { $0.animation = nil } }
		.focusEffectDisabled()
		.onChange(of: model.peeked) { _, path in
			guard !path.isEmpty else {
				peek = nil
				return
			}
			DispatchQueue.global(qos: .userInitiated).async {
				let image = NSImage(contentsOfFile: path)
				DispatchQueue.main.async {
					if path == model.peeked {
						peek = (path, image)
					}
				}
			}
		}
	}
}

struct Beat: View {
	let color: Color
	let on: Bool

	var body: some View {
		if on {
			TimelineView(.animation(minimumInterval: 1 / 30)) { time in
				let lit = (sin(time.date.timeIntervalSinceReferenceDate * .pi / 0.9) + 1) / 2
				Circle().fill(color).frame(width: 7, height: 7)
					.scaleEffect(1 + 0.35 * lit)
					.shadow(color: color.opacity(0.9 * lit), radius: 4)
			}
			.frame(width: 7, height: 7)
		} else {
			Circle().fill(color).frame(width: 7, height: 7)
		}
	}
}

struct RowGlow: View {
	let color: Color

	var body: some View {
		TimelineView(.animation(minimumInterval: 1 / 30)) { time in
			let lit = (sin(time.date.timeIntervalSinceReferenceDate * .pi / 1.1) + 1) / 2
			RoundedRectangle(cornerRadius: Ink.row).fill(color.opacity(0.06 + 0.14 * lit))
		}
	}
}

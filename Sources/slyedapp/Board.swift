import AppKit
import SwiftUI
import Chrome

struct Board: View {
	@ObservedObject var model: Model
	@ObservedObject var live: Live
	@ObservedObject var tick: Tick
	@ObservedObject var lanes = BoardLanes.shared
	@Namespace private var places
	@State private var grown: Set<String> = []
	@State private var listing: [String: [Touch.Piece]] = [:]
	static let order = ["draft", "open", "doing", "staged", "review", "blocked", "done"]
	static let asked = Ink.warn
	static let domains: [(String, Int)] = [("frontend", 0x56a8f5), ("data", 0x6aab73), ("access", 0xe8bf6a), ("backend", 0xc77dbb), ("documentation", 0x9aa0a8)]

	static func place(_ card: Card, _ focus: String) -> Int {
		if !card.domain.isEmpty, card.domain == focus { return 0 }
		if card.domain == "documentation" { return 7 }
		return (domains.firstIndex { $0.0 == card.domain } ?? 5) + 1
	}

	static let signs: [String: String] = ["bug": "ladybug.fill", "feature": "sparkles", "frontend": "macwindow", "data": "cylinder.split.1x2", "access": "key.fill", "backend": "server.rack", "documentation": "doc.text"]

	func label(_ text: String, _ tint: Color) -> some View {
		let sign = Image(systemName: Board.signs[text] ?? "tag").font(.system(size: 9, weight: .medium))
		return ViewThatFits(in: .horizontal) {
			HStack(spacing: 3) {
				sign
				Text(text).font(.system(size: 9.5, weight: .medium)).lineLimit(1).fixedSize()
			}
			sign
		}
		.foregroundStyle(tint).padding(.horizontal, 5).padding(.vertical, 1.5).background(Capsule().fill(tint.opacity(0.16))).tip(text)
	}

	static let tones: [String: Int] = ["draft": 0x9aa0a8, "open": 0x9aa0a8, "doing": 0xf2a66b, "staged": 0x57c1c8, "review": 0x56a8f5, "testing": 0xc77dbb, "blocked": 0xe8bf6a, "done": 0x6aab73]

	static func tone(_ status: String) -> Color {
		Color(nsColor: Sheet.tone(tones[status] ?? 0x9aa0a8))
	}

	static func age(_ date: Date) -> String {
		let seconds = max(0, Date().timeIntervalSince(date))
		return seconds < 60 ? "now" : seconds < 3600 ? "\(Int(seconds / 60))m" : seconds < 86400 ? "\(Int(seconds / 3600))h" : "\(Int(seconds / 86400))d"
	}

	func queued(_ cards: [Card]) -> [Card] {
		cards.sorted { a, b in
			let left = (Board.place(a, live.focus[a.repo] ?? ""), a.kind == "bug" ? 0 : 1, Int(a.number) ?? 0)
			let right = (Board.place(b, live.focus[b.repo] ?? ""), b.kind == "bug" ? 0 : 1, Int(b.number) ?? 0)
			return left < right
		}
	}
	static let tools: [String: (String, Int)] = ["Bash": ("terminal", 0x2aacb8), "Read": ("eye", 0x56a8f5), "Edit": ("pencil", 0xef8221), "MultiEdit": ("pencil", 0xef8221), "Write": ("square.and.pencil", 0x6aab73), "NotebookEdit": ("pencil", 0xef8221),
		"Grep": ("magnifyingglass", 0xc77dbb), "Glob": ("magnifyingglass", 0xc77dbb), "Agent": ("person.2", 0xd5b778), "Task": ("person.2", 0xd5b778), "SendMessage": ("paperplane", 0xd5b778), "ListAgents": ("person.3", 0xd5b778),
		"SubagentHandback": ("arrowshape.turn.up.left", 0xd5b778), "WebFetch": ("globe", 0x57c1c8), "WebSearch": ("globe", 0x57c1c8), "Skill": ("sparkles", 0xc9a26d), "ToolSearch": ("shippingbox", 0x9aa0a8),
		"TodoWrite": ("checklist", 0x9aa0a8), "AskUserQuestion": ("questionmark.bubble", 0xe8bf6a), "ExitPlanMode": ("checkmark.seal", 0x6aab73), "EnterPlanMode": ("map", 0x9aa0a8), "Monitor": ("waveform.path.ecg", 0x2aacb8)]

	func log(_ id: String, _ lines: [String], _ touches: [Touch?], _ wide: Bool, _ files: [String]) -> some View {
		var runs: [(at: Int, tool: String, lines: [(text: String, touch: Touch?)])] = []
		for (at, line) in lines.enumerated() {
			let tool = line.hasPrefix("›") ? "" : String(line.prefix { $0 != " " })
			if !tool.isEmpty, runs.last?.tool == tool {
				runs[runs.count - 1].lines.append((line, touches[at]))
			} else {
				runs.append((at, tool, [(line, touches[at])]))
			}
		}
		return VStack(alignment: .leading, spacing: 0) {
			ForEach(runs, id: \.at) { run in
				let fold = id + "\nrun \(run.at) " + run.tool
				let known = Board.tools[run.tool] ?? ("wrench.and.screwdriver", 0x9aa0a8)
				let tint = Color(nsColor: Sheet.tone(known.1))
				if run.lines.count > 1 {
					Hover { over in
						HStack(alignment: .firstTextBaseline, spacing: 5) {
							Image(systemName: known.0).font(.system(size: 9)).foregroundStyle(tint).frame(width: 12)
							Text(run.tool).font(.system(size: 11, design: .monospaced)).foregroundStyle(tint)
							Text("\(run.lines.count)").font(.system(size: 9.5, weight: .semibold)).monospacedDigit().foregroundStyle(tint).padding(.horizontal, 5).background(Capsule().fill(tint.opacity(0.18)))
							Spacer(minLength: 0)
							Image(systemName: grown.contains(fold) ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim)
						}
						.padding(.horizontal, 4).padding(.vertical, 1)
						.frame(maxWidth: .infinity, alignment: .leading)
						.background(RoundedRectangle(cornerRadius: Ink.chip).fill(over ? Ink.hover : Color.clear))
						.contentShape(Rectangle())
						.cursor(.pointingHand).onTapGesture {
							if grown.contains(fold) { grown.remove(fold) } else { grown.insert(fold) }
						}
					}
					.tip("\(run.lines.count) " + run.tool + " calls in a row, click to list them")
				}
				if run.lines.count == 1 || grown.contains(fold) {
					ForEach(Array(run.lines.enumerated()), id: \.offset) { _, line in
						entry(id, line.text, line.touch, wide, files).padding(.leading, run.lines.count > 1 ? 12 : 0)
					}
				}
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	func entry(_ id: String, _ line: String, _ touch: Touch?, _ wide: Bool, _ files: [String]) -> some View {
		let key = id + "\n" + line + (touch.map { "\n" + $0.range + " \($0.added) \($0.removed)" } ?? "")
		let open = touch == nil ? wide || grown.contains(key) : grown.contains(key)
		let lifted = open && (touch != nil || !wide)
		let said = line.hasPrefix("›")
		let tool = said ? "" : String(line.prefix { $0 != " " })
		let rest = said ? String(line.dropFirst(2)) : String(line.dropFirst(tool.count).drop { $0 == " " })
		let known = Board.tools[tool] ?? ("wrench.and.screwdriver", 0x9aa0a8)
		let tint = said ? Ink.accent : Color(nsColor: Sheet.tone(known.1))
		let lead = said ? "" : String(rest.prefix { $0 != " " })
		return VStack(alignment: .leading, spacing: 0) {
			Hover { over in
				HStack(alignment: .firstTextBaseline, spacing: 5) {
					Image(systemName: said ? "text.bubble" : known.0).font(.system(size: 9)).foregroundStyle(tint).frame(width: 12).tip(said ? "Said" : tool)
					if let touch {
						Text((touch.path as NSString).lastPathComponent).font(.system(size: 11, design: .monospaced)).foregroundStyle(tint).lineLimit(1).truncationMode(.middle)
							.cursor(.pointingHand).onTapGesture {
								model.boardOpen = false
								model.jump(touch.path, touch.line)
							}
							.tip("Open in the editor" + (over ? touch.line.map { " at line \($0)" } ?? "" : ""))
						if touch.read {
							Text(touch.range).font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1).fixedSize().tip("Lines read")
						} else {
							Counts(added: touch.added, removed: touch.removed)
							if touch.cut > 0 {
								Text("\(touch.cut) cut").font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).fixedSize().tip("Only the first \(Touch.cap) old and new lines of the call are kept, \(touch.cut) were cut")
							}
						}
						Spacer(minLength: 0)
					} else {
						Mentioned(model: model, text: rest, base: model.base, size: 11, color: said ? Ink.fg : Ink.dim, lead: said ? nil : tint, mono: true, lines: open ? 0 : 1, markdown: said, spacing: 0, lazy: true)
							.fixedSize(horizontal: false, vertical: open)
					}
					if touch != nil || !wide {
						Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim).opacity(over ? 1 : 0)
					}
				}
				.padding(.horizontal, 4).padding(.vertical, 1)
				.frame(maxWidth: .infinity, alignment: .leading)
				.background(RoundedRectangle(cornerRadius: Ink.chip).fill(over ? Ink.hover : lifted ? Ink.tile : Color.clear))
				.contentShape(Rectangle())
				.cursor(.pointingHand).onTapGesture {
					if Place.images.contains((lead as NSString).pathExtension.lowercased()), let image = files.last(where: { ($0 as NSString).lastPathComponent == lead }) {
						model.peeked = image
						return
					}
					guard touch != nil || !wide else { return }
					if open {
						grown.remove(key)
					} else {
						grown.insert(key)
						if let touch, touch.read { listing[key] = touch.listed() }
					}
				}
			}
			if open, let touch {
				VStack(alignment: .leading, spacing: 0) {
					ForEach(Array((touch.read ? listing[key] ?? [] : touch.pieces).enumerated()), id: \.offset) { _, piece in
						HStack(alignment: .firstTextBaseline, spacing: 6) {
							Text(piece.mark).font(.system(size: 10, design: .monospaced)).foregroundStyle(piece.mark == "+" ? Ink.good : piece.mark == "-" ? Ink.bad : Ink.dim).frame(minWidth: touch.read ? 22 : 8, alignment: .trailing)
							Text(piece.text.isEmpty ? " " : piece.text).font(.system(size: 11, design: .monospaced)).foregroundStyle(piece.mark == "+" ? Ink.good : piece.mark == "-" ? Ink.bad : piece.mark.isEmpty ? Ink.dim : Ink.fg)
								.fixedSize(horizontal: false, vertical: true)
							Spacer(minLength: 0)
						}
						.padding(.horizontal, 4)
						.frame(maxWidth: .infinity, alignment: .leading)
						.background(piece.mark == "+" ? Ink.good.opacity(0.13) : piece.mark == "-" ? Ink.bad.opacity(0.12) : Color.clear)
					}
				}
				.padding(.leading, 17).padding(.vertical, 2)
			}
		}
	}

	func head(_ title: String, _ count: Int) -> some View {
		HStack(spacing: 6) {
			Circle().fill(Board.tone(title)).frame(width: 6, height: 6)
			Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
			Text("\(count)").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
			Spacer(minLength: 0)
			if title == "done" {
				spun("clean") {
					Icon(name: "checkmark.seal", size: 10, tip: "Clean verified done: hide the done tasks that landed in a commit from the board, after you confirm the count" + (lanes.cleaned.isEmpty ? "" : "; \(lanes.cleaned.count) are hidden now, the right click menu shows them again")) { lanes.clean(live, model) }
						.contextMenu {
							if !lanes.cleaned.isEmpty {
								Button("Show the \(lanes.cleaned.count) Hidden Done Tasks") { lanes.unclean(model) }
							}
						}
				}
			}
			spun(title) {
				Icon(name: "arrow.clockwise", size: 10, tip: "Read the " + title + " tasks again from the store") { lanes.reload(title, live, model) }
			}
		}
	}

	func spun<Shown: View>(_ key: String, @ViewBuilder _ icon: () -> Shown) -> some View {
		ZStack {
			if lanes.busy.contains(key) {
				ProgressView().controlSize(.mini)
			} else {
				icon()
			}
		}
		.frame(width: 20, height: 18)
	}

	func card(_ card: Card, _ workers: [Feed], _ repos: Int) -> some View {
		let asking = card.questions > 0 || workers.contains { !$0.questions.isEmpty }
		let moved = live.moves.first { $0.card == card.id && !$0.from.isEmpty && Date().timeIntervalSince($0.at) < 90 }
		let glow: Color = moved.map { Board.tone($0.to) } ?? .clear
		let fill: Color = moved == nil ? Ink.tile : glow.opacity(0.12)
		let edge: Color = asking ? Board.asked.opacity(0.6) : moved == nil ? Ink.line : glow.opacity(0.7)
		return VStack(alignment: .leading, spacing: 3) {
			HStack(spacing: 5) {
				Text("#" + card.number).font(.system(size: 10, design: .monospaced)).foregroundStyle(Ink.accent)
				if !card.kind.isEmpty {
					label(card.kind, card.kind == "bug" ? Ink.bad : Ink.dim)
				}
				if let tone = Board.domains.first(where: { $0.0 == card.domain }) {
					label(card.domain, Color(nsColor: Sheet.tone(tone.1)))
				}
				if repos > 1 {
					Text((card.repo as NSString).lastPathComponent).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
				}
				Spacer(minLength: 2)
				ForEach(workers) { feed in
					Circle().fill(feed.busy ? Ink.busy : Color.white.opacity(0.4)).frame(width: 6, height: 6).tip(feed.name + " · " + feed.detail)
				}
				if asking {
					Image(systemName: "questionmark.bubble.fill").font(.system(size: 10)).foregroundStyle(Board.asked)
						.contentShape(Rectangle())
						.cursor(.pointingHand).onTapGesture {
							if let feed = workers.first(where: { !$0.questions.isEmpty }) {
								ask(feed)
							} else {
								model.inquiry = card.repo
								if model.questionsOpen { model.loadQuestions() } else { model.openQuestions() }
							}
						}
						.tip("Open questions, click opens them in the questions panel")
				}
				Text(Board.age(card.updated)).font(.system(size: 9.5)).monospacedDigit().foregroundStyle(Ink.dim).tip("Last changed " + card.updated.formatted(date: .abbreviated, time: .shortened))
			}
			Mentioned(model: model, text: card.title, base: model.base, lines: 3, lazy: true).fixedSize(horizontal: false, vertical: true)
			if let moved {
				HStack(spacing: 4) {
					Text(moved.from).foregroundStyle(Board.tone(moved.from))
					Image(systemName: "arrow.right").font(.system(size: 7, weight: .bold))
					Text(moved.to).foregroundStyle(Board.tone(moved.to))
				}
				.font(.system(size: 9.5, weight: .medium)).foregroundStyle(Ink.dim)
			}
			if !card.tree.isEmpty {
				Label(card.tree, systemImage: "arrow.triangle.branch").font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
			}
		}
		.padding(8)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(fill))
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(edge, lineWidth: 1))
		.shadow(color: glow.opacity(0.45), radius: 8)
		.matchedGeometryEffect(id: card.id, in: places)
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture {
			let agent = model.tick.agents.first { $0.name == card.session } ?? workers.first.flatMap { feed in model.tick.agents.first { $0.sid == feed.group } }
			DispatchQueue.global().async {
				let text = taskText(card.repo, card.number)
				DispatchQueue.main.async { model.converse(agent, "#" + card.number + " " + card.title, agent?.logs.first ?? "", text) }
			}
		}
		.tip(card.id + (card.session.isEmpty ? "" : " · " + card.session))
		.contextMenu {
			Button("Draft Changelog Item") { model.chronicle.draft("#" + card.number) }
			Gate(model: model, kind: "task", target: card.number, title: "task #" + card.number)
			Gate(model: model, kind: "session", target: model.tick.agents.first { $0.name == card.session }?.sid ?? "", title: "its session")
			if let tree = live.trees[card.tree] {
				Button("Open Worktree") {
					model.boardOpen = false
					model.adopt(tree)
				}
			}
		}
	}

	func ask(_ feed: Feed) {
		Asking.shared.open(model, sid: feed.group, feed: feed.id, name: feed.name, questions: feed.questions, label: "")
	}

	func cell(_ feed: Feed) -> some View {
		let wide = grown.contains(feed.id)
		return VStack(alignment: .leading, spacing: 4) {
			HStack(spacing: 6) {
				Circle().fill(feed.busy ? Ink.busy : Color.white.opacity(0.4)).frame(width: 6, height: 6)
				Text(feed.name).font(.system(size: 11, weight: .semibold)).lineLimit(1).layoutPriority(1)
				Mentioned(model: model, text: feed.detail, base: model.base, size: 11, color: Ink.dim, lines: 1, lazy: true)
				Spacer(minLength: 2)
				if !feed.model.isEmpty {
					Text(feed.model.replacingOccurrences(of: "claude-", with: "")).font(.system(size: 10)).foregroundStyle(Ink.accent).lineLimit(1).fixedSize()
						.padding(.horizontal, 5).background(Capsule().fill(Ink.accent.opacity(0.16))).tip("Model " + feed.model)
				}
				if !feed.questions.isEmpty {
					HStack(spacing: 2) {
						Image(systemName: "questionmark.bubble")
						Text("\(feed.questions.count)").monospacedDigit()
					}
					.font(.system(size: 10)).foregroundStyle(Board.asked).fixedSize()
					.padding(.horizontal, 5).background(Capsule().fill(Board.asked.opacity(0.16)))
					.contentShape(Capsule())
					.cursor(.pointingHand).onTapGesture { ask(feed) }
					.tip(feed.questions.joined(separator: "\n") + "\nClick opens them in the questions panel")
				}
				Act(name: wide ? "chevron.up" : "chevron.down", tip: wide ? "Collapse" : "Expand the work log") {
					if wide { grown.remove(feed.id) } else { grown.insert(feed.id) }
				}
			}
			ScrollView {
				log(feed.id, feed.lines, feed.touches, wide, feed.files)
			}
			.defaultScrollAnchor(.bottom)
			.scrollIndicators(.never)
			.frame(maxHeight: wide ? 520 : 150, alignment: .bottom)
			.clipped()
			if wide {
				ForEach(feed.questions, id: \.self) { asked in
					Mentioned(model: model, text: asked, base: model.base, size: 11, color: Board.asked, lazy: true).fixedSize(horizontal: false, vertical: true)
				}
			}
		}
		.padding(8)
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.tile))
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(feed.questions.isEmpty ? Ink.line : Board.asked.opacity(0.6), lineWidth: 1))
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture { model.converse(model.tick.agents.first { $0.sid == feed.group }, feed.name + (feed.detail.isEmpty ? "" : " · " + feed.detail), feed.id, "") }
	}

	var body: some View {
		GeometryReader { area in
			board(area.size)
		}
	}

	@ViewBuilder func board(_ size: CGSize) -> some View {
		let picked = live.cards.filter(model.passes)
		let lanes = Dictionary(grouping: picked.filter { !self.lanes.cleaned.contains($0.id) }, by: \.status)
		let present = Set(live.cards.map(\.status))
		let repos = Set(live.cards.map(\.repo)).count
		let shown = Board.order.filter { ["draft", "doing", "review", "blocked", "done"].contains($0) || present.contains($0) } + present.subtracting(Board.order).sorted()
		let chat = !model.hidden.contains("chat")
		let whole = chat && model.graph && model.whole
		let usual = 1 / Double(max(shown.count, 1))
		let shares = shown.map { model.splits["split.lane." + $0] ?? usual }
		let sum = CGFloat(max(shares.reduce(0, +), 0.01))
		let room = max(size.width - 6 * CGFloat(max(shown.count - 1, 0)), 1)
		VStack(spacing: 0) {
			if !whole {
				HStack(alignment: .top, spacing: 0) {
					ForEach(Array(shown.enumerated()), id: \.element) { at, status in
						if at > 0 {
							Splitter(model: model, key: "split.lane." + shown[at - 1], total: room / sum, next: "split.lane." + status, usual: usual)
						}
						let cards = status == "done" ? lanes[status] ?? [] : queued(lanes[status] ?? [])
						VStack(alignment: .leading, spacing: 6) {
							head(status, cards.count)
							ScrollView {
								LazyVStack(spacing: 6) { ForEach(cards) { item in card(item, live.feeds.filter { $0.trees.contains(item.tree) }, repos) } }
							}
							.scrollIndicators(.never)
						}
						.padding(8)
						.frame(width: room * CGFloat(shares[at]) / sum)
						.frame(maxHeight: .infinity, alignment: .top)
						.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.pane))
					}
				}
				.frame(height: chat ? max(80, (size.height - 8) * (model.splits["split.board"] ?? 0.5)) : nil)
				.frame(maxHeight: chat ? nil : .infinity)
			}
			if chat, !whole {
				Splitter(model: model, key: "split.board", total: size.height, down: true)
			}
			if chat, model.drawing {
				Drawing(model: model, scope: model.atlas.isEmpty ? "work" : "repo").transition(.opacity)
			} else if chat, model.graph {
				Orbit(model: model, live: live, tick: tick, cards: picked).transition(.opacity)
			} else if chat {
				let cells = Dictionary(grouping: live.feeds, by: \.group)
				let found = live.feeds.map(\.group).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
				let groups = found.filter { id in model.tick.agents.first { $0.sid == id }?.state == "blocked" } + found.filter { id in model.tick.agents.first { $0.sid == id }?.state != "blocked" }
				ScrollView(.horizontal) {
					LazyHStack(alignment: .top, spacing: 8) {
						ForEach(groups, id: \.self) { group in
							let agent = model.tick.agents.first { $0.sid == group }
							VStack(alignment: .leading, spacing: 6) {
								HStack(spacing: 6) {
									Circle().fill(agent?.color ?? Ink.dim).frame(width: 7, height: 7)
									Text(agent?.name ?? group).font(.system(size: 12, weight: .semibold)).lineLimit(1).layoutPriority(1)
									if let agent {
										label(agent.state, agent.color)
									}
									Text(model.short(agent?.dir ?? "")).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
									Spacer(minLength: 0)
								}
								.contentShape(Rectangle())
								.cursor(.pointingHand).onTapGesture {
									if let agent {
										model.converse(agent, agent.name, agent.logs.first ?? "", "")
									}
								}
								ScrollView {
									LazyVStack(spacing: 8) {
										ForEach(cells[group] ?? []) { cell($0) }
									}
									.background(Thin())
								}
								.scrollIndicators(.visible)
							}
							.padding(8)
							.frame(maxHeight: .infinity, alignment: .top)
							.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.pane))
							.containerRelativeFrame(.horizontal, count: min(max(groups.count, 1), 4), spacing: 8)
						}
					}
				}
				.scrollIndicators(.never)
				.frame(maxHeight: .infinity)
			}
		}
		.frame(width: size.width, height: size.height, alignment: .top)
		.foregroundStyle(Ink.fg)
		.environment(\.openURL, OpenURLAction { model.follow($0) })
		.animation(.spring(response: 0.45, dampingFraction: 0.82), value: live.cards.map { $0.id + $0.status })
	}
}

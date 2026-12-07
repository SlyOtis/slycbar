import AppKit
import SwiftUI
import SceneKit

struct WorktreeSection: View {
	@ObservedObject var model: Model
	@ObservedObject var grove: Grove
	@Namespace private var places
	@State private var spotted = ""

	func enter(_ path: String) {
		model.screen = ""
		model.adopt(path)
	}

	func openTask(_ tree: Worktree) {
		guard let row = taskRows(tree.repo).first(where: { $0["id"] == String(tree.task) }) else {
			model.status = "task #\(tree.task) is not in the store of " + (tree.repo as NSString).lastPathComponent
			return
		}
		let agent = model.tick.agents.first { $0.name == (row["session"] ?? "") }
		model.converse(agent, "#\(tree.task) " + (row["title"] ?? ""), agent?.logs.first ?? "", row["path"] ?? "")
	}

	func tag(_ text: String, _ tint: Color) -> some View {
		Text(text).font(.system(size: 9.5, weight: .medium)).foregroundStyle(tint).padding(.horizontal, 5).padding(.vertical, 0.5).background(Capsule().fill(tint.opacity(0.16))).lineLimit(1).fixedSize()
	}

	func work(_ tree: Worktree) -> String {
		"#\(tree.task)" + (tree.status.isEmpty ? "" : " " + tree.status)
	}

	func drift(_ tree: Worktree) -> some View {
		(Text("+\(tree.ahead)").foregroundColor(Grove.tone("merged")) + Text(" ") + Text("−\(tree.behind)").foregroundColor(Color(red: 1, green: 0.49, blue: 0.43)))
			.font(.system(size: 10, weight: .medium, design: .monospaced)).monospacedDigit().fixedSize()
			.tip("\(tree.ahead) commits ahead of and \(tree.behind) behind the primary checkout" + (tree.primary.isEmpty ? "" : ", " + tree.primary))
	}

	func actions(_ tree: Worktree) -> some View {
		HStack(spacing: 0) {
			Act(name: "folder", tip: "Open the worktree folder in Slyed") { enter(tree.path) }.disabled(tree.prunable)
			Act(name: "arrow.up.forward.app", tip: "Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: tree.path)]) }.disabled(tree.prunable)
			Act(name: "doc.on.doc", tip: "Copy the path") {
				copy(tree.path)
				model.status = "path copied"
			}
			if tree.task > 0 {
				Act(name: "checklist", tip: "Open task #\(tree.task)") { openTask(tree) }
			}
			Act(name: "trash", tip: tree.dirty > 0 ? "git refuses to remove a worktree with \(tree.dirty) changed files" : tree.prunable ? "Prune the record of the missing worktree" : "Remove the worktree", danger: true) { model.untree([tree.path]) }
				.disabled(tree.dirty > 0).opacity(tree.dirty > 0 ? 0.35 : 1)
		}
		.padding(.horizontal, 2)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
		.overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Ink.line, lineWidth: 1))
		.padding(2)
	}

	func head(_ all: [Worktree]) -> some View {
		let stale = all.filter(\.stale).map(\.path)
		let red = Color(red: 1, green: 0.49, blue: 0.43)
		return HStack(spacing: 7) {
			Image(systemName: "arrow.triangle.branch").font(.system(size: 12)).foregroundStyle(Ink.accent)
			Text("Worktrees").font(.system(size: 13, weight: .semibold))
			TextField("Search the branch, repo and task", text: $grove.query).textFieldStyle(.plain).font(.system(size: 12))
				.padding(.horizontal, 7).padding(.vertical, 3).background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06))).frame(maxWidth: 300)
			Spacer(minLength: 6)
			Toggles {
				ForEach(Grove.views, id: \.0) { one in
					Icon(name: one.1, on: grove.view == one.0, tip: one.2) { grove.view = one.0 }
				}
			}
			Button { model.untree(stale) } label: {
				Label("Remove stale \(stale.count)", systemImage: "trash").font(.system(size: 11, weight: .medium)).foregroundStyle(stale.isEmpty ? Ink.dim : red)
					.padding(.horizontal, 8).padding(.vertical, 2).overlay(Capsule().strokeBorder(stale.isEmpty ? Ink.line : red.opacity(0.6), lineWidth: 1))
			}
			.buttonStyle(.plain).focusable(false).disabled(stale.isEmpty)
			.tip("Remove the \(stale.count) stale worktrees: merged, clean and their task done; git refuses a dirty or locked one")
			Icon(name: "arrow.clockwise", tip: "Read the worktrees again") { grove.load() }
			Icon(name: "xmark", tip: "Close, esc") { model.screen = "" }
		}
	}

	func strip(_ all: [Worktree]) -> some View {
		let chips: [(String, String, Int, Color)] = [("", "worktrees", all.count, Ink.fg), ("stale", "stale", all.filter(\.stale).count, Grove.tone("stale")), ("dirty", "dirty", all.filter { $0.dirty > 0 }.count, Grove.tone("dirty")),
			("merged", "merged", all.filter(\.merged).count, Grove.tone("merged")), ("task", "with an open task", all.filter { $0.task > 0 && $0.status != "done" }.count, Grove.tone("work"))]
		return HStack(spacing: 8) {
			ForEach(chips, id: \.1) { chip in
				let on = grove.filter == chip.0
				Hover { over in
					VStack(alignment: .leading, spacing: 0) {
						Text("\(chip.2)").font(.system(size: 20, weight: .bold)).monospacedDigit().foregroundStyle(chip.3)
						Text(chip.1).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1)
					}
					.padding(.horizontal, 10).padding(.vertical, 6)
					.frame(maxWidth: .infinity, alignment: .leading)
					.background(RoundedRectangle(cornerRadius: 9).fill(on ? chip.3.opacity(0.16) : over ? Ink.hover : Color.white.opacity(0.04)))
					.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? chip.3.opacity(0.7) : Ink.line, lineWidth: 1))
					.contentShape(Rectangle())
					.onTapGesture { grove.filter = on ? "" : chip.0 }
				}
			}
		}
	}

	func chips(_ tree: Worktree) -> some View {
		HStack(spacing: 4) {
			if tree.task > 0 {
				tag(work(tree), Board.tone(tree.status))
			}
			if tree.ahead > 0 || tree.behind > 0 {
				drift(tree)
			}
			if tree.dirty > 0 {
				tag("\(tree.dirty) dirty", Grove.tone("dirty"))
			}
			if ["stale", "prunable", "merged"].contains(tree.state) {
				tag(tree.state, Grove.tone(tree.state))
			}
		}
	}

	func trunk(_ tint: Color, _ last: Bool) -> some View {
		Canvas { context, size in
			let x: CGFloat = 5.5, mid = size.height / 2
			var line = Path()
			line.move(to: CGPoint(x: x, y: 0))
			line.addLine(to: CGPoint(x: x, y: last ? mid - 7 : size.height))
			context.stroke(line, with: .color(Color.white.opacity(0.2)), lineWidth: 1.5)
			var branch = Path()
			branch.move(to: CGPoint(x: x, y: mid - 7))
			branch.addQuadCurve(to: CGPoint(x: x + 10, y: mid), control: CGPoint(x: x, y: mid))
			branch.addLine(to: CGPoint(x: x + 14, y: mid))
			context.stroke(branch, with: .color(tint.opacity(0.8)), lineWidth: 1.5)
			let node = CGRect(x: x + 14, y: mid - 4.5, width: 9, height: 9)
			context.fill(Path(ellipseIn: node.insetBy(dx: -3, dy: -3)), with: .color(tint.opacity(0.2)))
			context.fill(Path(ellipseIn: node), with: .color(tint))
		}
		.frame(width: 30)
	}

	func branch(_ tree: Worktree) -> some View {
		Text(tree.branch.isEmpty ? "detached" : tree.branch).font(.system(size: 12, weight: .semibold, design: .monospaced)).lineLimit(1).truncationMode(.middle)
	}

	func row(_ tree: Worktree, _ last: Bool) -> some View {
		Hover { over in
			HStack(spacing: 4) {
				trunk(Grove.tone(tree.state), last)
				VStack(alignment: .leading, spacing: 3) {
					HStack(spacing: 6) {
						branch(tree)
						Spacer(minLength: 4)
						Text(tree.age).font(.system(size: 10.5)).foregroundStyle(Ink.dim)
					}
					if !tree.subject.isEmpty {
						Text(tree.subject).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail)
					}
					chips(tree)
				}
				.padding(.vertical, 5).padding(.trailing, 6)
				.frame(maxWidth: .infinity, alignment: .leading)
			}
			.background(RoundedRectangle(cornerRadius: 7).fill(over ? Ink.hover : Color.clear))
			.contentShape(Rectangle())
			.overlay(alignment: .topTrailing) {
				if over {
					actions(tree)
				}
			}
			.modifier(Lift(over: over))
		}
		.tip(tree.path)
		.transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
	}

	func card(_ repo: String, _ trees: [Worktree]) -> some View {
		let primary = trees.first?.primary ?? ""
		return VStack(alignment: .leading, spacing: 2) {
			HStack(spacing: 6) {
				Circle().strokeBorder(Ink.dim, lineWidth: 1.5).frame(width: 9, height: 9).padding(.leading, 1)
				Text((repo as NSString).lastPathComponent).font(.system(size: 13, weight: .semibold)).lineLimit(1).tip(repo)
				Text("\(trees.count)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim).padding(.horizontal, 5).background(Capsule().fill(Color.white.opacity(0.08)))
				Spacer(minLength: 4)
				Label(primary.isEmpty ? "detached" : primary, systemImage: "arrow.triangle.branch").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).tip("The branch of the primary checkout")
			}
			.padding(.bottom, 2)
			ForEach(Array(trees.enumerated()), id: \.element.id) { at, tree in
				row(tree, at == trees.count - 1)
			}
		}
		.padding(10)
		.background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.03)))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
	}

	func cards(_ shown: [Worktree]) -> some View {
		ScrollView {
			LazyVGrid(columns: [GridItem(.adaptive(minimum: 340, maximum: 560), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) {
				ForEach(Array(Set(shown.map(\.repo))).sorted(), id: \.self) { repo in
					card(repo, shown.filter { $0.repo == repo })
				}
			}
			.animation(.spring(response: 0.45, dampingFraction: 0.82), value: shown.map(\.id))
		}
		.scrollIndicators(.visible)
		.frame(maxHeight: .infinity)
	}

	func line(_ tree: Worktree) -> some View {
		Hover { over in
			Columns(weights: Grove.columns.map(\.2)) {
				Text((tree.repo as NSString).lastPathComponent).font(.system(size: 11.5)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
				HStack(spacing: 6) {
					Circle().fill(Grove.tone(tree.state)).frame(width: 7, height: 7)
					branch(tree)
				}
				Group {
					if tree.task > 0 { tag(work(tree), Board.tone(tree.status)) } else { Text("–").foregroundStyle(Ink.dim) }
				}
				tag(tree.state == "work" ? "in work" : tree.state, Grove.tone(tree.state))
				Group {
					if tree.ahead > 0 || tree.behind > 0 { drift(tree) } else { Text("–").foregroundStyle(Ink.dim) }
				}
				Text(tree.dirty > 0 ? "\(tree.dirty)" : "–").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(tree.dirty > 0 ? Grove.tone("dirty") : Ink.dim)
				Text(tree.age).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
			}
			.padding(.horizontal, 10).padding(.vertical, 6)
			.background(RoundedRectangle(cornerRadius: 7).fill(over ? Ink.hover : Color.clear))
			.contentShape(Rectangle())
			.overlay(alignment: .trailing) {
				if over {
					actions(tree)
				}
			}
			.modifier(Lift(over: over))
		}
		.tip(tree.subject.isEmpty ? tree.path : tree.subject)
		.transition(.opacity)
	}

	func list(_ shown: [Worktree]) -> some View {
		let sorted = grove.ordered(shown)
		return VStack(spacing: 0) {
			Columns(weights: Grove.columns.map(\.2)) {
				ForEach(Grove.columns, id: \.0) { column in
					Button {
						if grove.column == column.0 {
							grove.rising.toggle()
						} else {
							grove.column = column.0
							grove.rising = true
						}
					} label: {
						HStack(spacing: 3) {
							Text(column.1.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).lineLimit(1)
							if grove.column == column.0 {
								Image(systemName: grove.rising ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .bold))
							}
						}
						.foregroundStyle(grove.column == column.0 ? Ink.fg : Ink.dim)
						.contentShape(Rectangle())
					}
					.buttonStyle(.plain).focusable(false).tip("Sort by " + column.1.lowercased())
				}
			}
			.padding(.horizontal, 10).padding(.vertical, 6)
			Rectangle().fill(Ink.line).frame(height: 1)
			ScrollView {
				LazyVStack(spacing: 1) {
					ForEach(sorted) { line($0) }
				}
				.animation(.spring(response: 0.45, dampingFraction: 0.82), value: sorted.map(\.id))
			}
			.scrollIndicators(.visible)
			.frame(maxHeight: .infinity)
		}
		.background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.03)))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
	}

	func tile(_ tree: Worktree) -> some View {
		let tint = Grove.tone(tree.state)
		return Hover { over in
			VStack(alignment: .leading, spacing: 3) {
				HStack(spacing: 6) {
					branch(tree)
					Spacer(minLength: 4)
					Text(tree.age).font(.system(size: 10)).foregroundStyle(Ink.dim)
				}
				if !tree.subject.isEmpty {
					Text(tree.subject).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(2)
				}
				HStack(spacing: 4) {
					Label((tree.repo as NSString).lastPathComponent, systemImage: "folder").font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
					Spacer(minLength: 2)
					chips(tree)
				}
			}
			.padding(8)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(RoundedRectangle(cornerRadius: 9).fill(over ? Ink.hover : Color.white.opacity(0.05)))
			.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(tint.opacity(over ? 0.8 : 0.35), lineWidth: 1))
			.contentShape(Rectangle())
			.overlay(alignment: .topTrailing) {
				if over {
					actions(tree)
				}
			}
			.modifier(Lift(over: over))
		}
		.matchedGeometryEffect(id: tree.id, in: places)
		.tip(tree.path)
		.transition(.opacity)
	}

	func lanes(_ shown: [Worktree]) -> some View {
		HStack(alignment: .top, spacing: 8) {
			ForEach(Grove.states, id: \.self) { state in
				let held = shown.filter { $0.state == state }
				VStack(alignment: .leading, spacing: 6) {
					HStack(spacing: 6) {
						Circle().fill(Grove.tone(state)).frame(width: 7, height: 7)
						Text(Grove.names[state] ?? state).font(.system(size: 11, weight: .semibold)).lineLimit(1)
						Text("\(held.count)").font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Ink.dim)
						Spacer(minLength: 2)
					}
					ScrollView {
						LazyVStack(spacing: 6) {
							ForEach(held) { tile($0) }
						}
					}
					.scrollIndicators(.never)
				}
				.padding(8)
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
				.background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.03)))
				.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
			}
		}
		.frame(maxHeight: .infinity)
		.animation(.spring(response: 0.45, dampingFraction: 0.82), value: shown.map { $0.id + $0.state })
	}

	func web(_ shown: [Worktree]) -> ([Galaxy.Spot], [(String, String)]) {
		var spots: [Galaxy.Spot] = []
		var links: [(String, String)] = []
		let repos = Dictionary(grouping: shown, by: \.repo).sorted { $0.key < $1.key }
		for (n, repo) in repos.enumerated() {
			let around = CGFloat(n) / CGFloat(repos.count) * .pi * 2
			let far: CGFloat = repos.count > 1 ? 3 + CGFloat(repos.count) * 0.55 : 0
			let home = SCNVector3(far * cos(around), 0, far * sin(around))
			let name = (repo.key as NSString).lastPathComponent
			spots.append(Galaxy.Spot(id: "r:" + repo.key, kind: "repo", title: name, detail: "\(repo.value.count) worktrees · primary " + (repo.value.first?.primary ?? ""), color: Sheet.tone(0xe06c75), size: 0.4, at: home, live: false, label: name, target: ""))
			for (m, tree) in repo.value.enumerated() {
				let turn = CGFloat(m) / CGFloat(repo.value.count) * .pi * 2
				let title = tree.branch.isEmpty ? "detached" : tree.branch
				spots.append(Galaxy.Spot(id: "w:" + tree.path, kind: "worktree", title: title, detail: [tree.state == "work" ? "in work" : tree.state, tree.subject, "+\(tree.ahead) −\(tree.behind)", tree.dirty > 0 ? "\(tree.dirty) dirty" : "", tree.age].filter { !$0.isEmpty }.joined(separator: " · "),
					color: Grove.hue(tree.state), size: 0.2, at: SCNVector3(home.x + 1.4 * cos(turn), 0.4, home.z + 1.4 * sin(turn)), live: false, label: title, target: tree.path))
				links.append(("w:" + tree.path, "r:" + repo.key))
				if tree.task > 0 {
					let key = "t:" + repo.key + "\t\(tree.task)"
					spots.append(Galaxy.Spot(id: key, kind: "task", title: work(tree), detail: "the task of " + title, color: Sheet.tone(Board.tones[tree.status] ?? 0x9aa0a8), size: 0.12, at: SCNVector3(home.x + 2.3 * cos(turn), -0.5, home.z + 2.3 * sin(turn)), live: false, label: "", target: ""))
					links.append((key, "w:" + tree.path))
				}
			}
		}
		return (spots, links)
	}

	func chart(_ shown: [Worktree]) -> some View {
		let laid = web(shown)
		let spot = laid.0.first { $0.id == spotted }
		let counted = Dictionary(grouping: shown, by: \.state).mapValues(\.count)
		let repos = Set(shown.map(\.repo)).count
		return ZStack(alignment: .topLeading) {
			Graph(spots: laid.0, links: laid.1, flashes: [:], hover: { spotted = $0 }, pick: { id in
				if id.hasPrefix("w:") {
					enter(String(id.dropFirst(2)))
				}
			}, read: { $0.detail }, home: ("worktrees\t\(repos)", SCNVector3(0, 0, 0), min(90, 8 + CGFloat(repos) * 1.5)))
			VStack(alignment: .leading, spacing: 0) {
				if let spot {
					HStack(spacing: 7) {
						Circle().fill(Color(nsColor: spot.color)).frame(width: 8, height: 8).shadow(color: Color(nsColor: spot.color), radius: 4)
						Text(spot.kind.uppercased()).font(.system(size: 9.5, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
						Text(spot.title).font(.system(size: 12, weight: .semibold)).lineLimit(2)
					}
					Text(spot.detail).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(3).padding(.leading, 15)
				}
				Spacer(minLength: 0)
				HStack(spacing: 12) {
					ForEach(Grove.states, id: \.self) { state in
						HStack(spacing: 5) {
							Circle().fill(Grove.tone(state)).frame(width: 6, height: 6).shadow(color: Grove.tone(state), radius: 3)
							Text("\(counted[state] ?? 0) " + (Grove.names[state] ?? state).lowercased()).monospacedDigit()
						}
					}
					Spacer(minLength: 8)
					Text("drag orbits, shift or right drag pans, scroll or pinch zooms, click a worktree opens its folder").foregroundStyle(Ink.dim.opacity(0.7))
				}
				.font(.system(size: 10.5)).foregroundStyle(Ink.dim)
			}
			.padding(10)
			.allowsHitTesting(false)
		}
		.clipShape(RoundedRectangle(cornerRadius: 10))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}

	var body: some View {
		let all = model.worktrees
		let shown = grove.shown(all)
		VStack(alignment: .leading, spacing: 8) {
			head(all)
			strip(all)
			if all.isEmpty {
				VStack(spacing: 6) {
					Image(systemName: "arrow.triangle.branch").font(.system(size: 26)).foregroundStyle(Ink.dim)
					Text(grove.busy ? "Reading the worktrees of every project." : "No linked worktrees in any project.").font(.system(size: 12)).foregroundStyle(Ink.dim)
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity)
			} else if shown.isEmpty {
				Text("Nothing matches.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, maxHeight: .infinity)
			} else {
				switch grove.view {
				case "list": list(shown)
				case "lanes": lanes(shown)
				case "graph": chart(shown)
				default: cards(shown)
				}
			}
		}
		.modifier(Screen(model: model))
	}
}

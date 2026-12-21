import AppKit
import SwiftUI
import Chrome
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
		DispatchQueue.global().async {
			let row = taskRows(tree.repo).first(where: { $0["id"] == String(tree.task) })
			let text = row == nil ? "" : taskText(tree.repo, String(tree.task))
			DispatchQueue.main.async {
				guard let row else {
					model.status = "task #\(tree.task) is not in the store of " + (tree.repo as NSString).lastPathComponent
					return
				}
				let agent = model.tick.agents.first { $0.name == (row["session"] ?? "") }
				model.converse(agent, "#\(tree.task) " + (row["title"] ?? ""), agent?.logs.first ?? "", text)
			}
		}
	}

	func tag(_ text: String, _ tint: Color) -> some View {
		Text(text).font(.system(size: 9.5, weight: .medium)).foregroundStyle(tint).padding(.horizontal, 5).padding(.vertical, 0.5).background(Capsule().fill(tint.opacity(0.16))).lineLimit(1).fixedSize()
	}

	func work(_ tree: Worktree) -> String {
		"#\(tree.task)" + (tree.status.isEmpty ? "" : " " + tree.status)
	}

	func drift(_ tree: Worktree) -> some View {
		(Text("+\(tree.ahead)").foregroundColor(Grove.tone("merged")) + Text(" ") + Text("−\(tree.behind)").foregroundColor(Ink.bad))
			.font(.system(size: 10, weight: .medium, design: .monospaced)).monospacedDigit().fixedSize()
			.tip("\(tree.ahead) commits ahead of and \(tree.behind) behind the primary checkout" + (tree.primary.isEmpty ? "" : ", " + tree.primary))
	}

	func sure(_ tree: Worktree) -> String {
		(tree.prunable ? "prune " : "remove ") + (tree.branch.isEmpty ? (tree.path as NSString).lastPathComponent : tree.branch)
	}

	@ViewBuilder func again(_ sure: String) -> some View {
		if model.depot.armedGit == sure {
			Text("click again to " + sure).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.bad).lineLimit(1).fixedSize().padding(.horizontal, 4)
		}
	}

	func why(_ tree: Worktree) -> String {
		tree.prunable ? "its folder is missing" : "merged and clean, " + (tree.task > 0 ? "task #\(tree.task) done" : "no task")
	}

	func live(_ tree: Worktree) -> Bool {
		model.tick.agents.contains { $0.dir == tree.path || $0.dir.hasPrefix(tree.path + "/") }
	}

	func idle(_ tree: Worktree) -> Int? {
		let days = Int(Date().timeIntervalSince(tree.at) / 86400)
		return tree.stale || tree.dirty > 0 || days < Grove.unused || live(tree) ? nil : days
	}

	func actions(_ tree: Worktree) -> some View {
		HStack(spacing: 0) {
			again(sure(tree))
			Act(name: "folder", tip: "Open the worktree folder in Slyed") { enter(tree.path) }.disabled(tree.prunable)
			Act(name: "arrow.up.forward.app", tip: "Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: tree.path)]) }.disabled(tree.prunable)
			Act(name: "doc.on.doc", tip: "Copy the path") {
				copy(tree.path)
				model.status = "path copied"
			}
			if tree.task > 0 {
				Act(name: "checklist", tip: "Open task #\(tree.task)") { openTask(tree) }
			}
			Act(name: "trash", tip: tree.prunable ? "Prune the record of the missing worktree, asks first" : "Remove the worktree, asks first; git refuses one with changes or a lock and says so in the status line", danger: true) {
				if model.depot.ask(sure(tree)) {
					model.untree([tree.path])
				}
			}
		}
		.padding(.horizontal, 2)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: Ink.row))
		.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.line, lineWidth: 1))
		.padding(2)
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
						Text(chip.1).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
					}
					.padding(.horizontal, 10).padding(.vertical, 6)
					.frame(maxWidth: .infinity, alignment: .leading)
					.background(RoundedRectangle(cornerRadius: Ink.card).fill(on ? chip.3.opacity(0.16) : over ? Ink.hover : Ink.tile))
					.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(on ? chip.3.opacity(0.7) : Ink.line, lineWidth: 1))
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

	func branch(_ tree: Worktree) -> some View {
		Text(tree.branch.isEmpty ? "detached" : tree.branch).font(.system(size: 12, weight: .semibold, design: .monospaced)).lineLimit(1).truncationMode(.middle)
	}

	func sign(_ text: String, _ tint: Color) -> some View {
		Label(text, systemImage: "flag.fill").font(.system(size: 9.5, weight: .medium)).foregroundStyle(tint).padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(tint.opacity(0.16))).lineLimit(1).truncationMode(.tail)
	}

	@ViewBuilder func flag(_ tree: Worktree) -> some View {
		if tree.stale {
			sign((tree.prunable ? "prunable: " : "stale: ") + why(tree), Grove.tone(tree.state)).tip(tree.prunable ? "git no longer finds the folder, pruning the record frees the branch" : "Merged into \(tree.primary), nothing uncommitted and no open task: nothing is left to lose by removing it")
		} else if let days = idle(tree) {
			sign("not in use: no commit for \(days) days, no changes, no live session", Ink.warn).tip("The last commit is \(tree.age), nothing is uncommitted and no session of Slyed runs in this folder")
		}
	}

	func note(_ text: String) -> some View {
		Text(text).font(.system(size: 11)).foregroundStyle(Ink.dim).padding(.vertical, 3)
	}

	func touch(_ one: Divergence.Delta, _ tree: Worktree, _ working: Bool) -> some View {
		let tint = working ? Grove.tone("dirty") : one.code == "A" ? Ink.good : one.code == "D" ? Ink.bad : Ink.info
		let openable = one.code != "D" && !one.path.hasSuffix("/")
		return Hover { over in
			HStack(spacing: 6) {
				Text(one.code).font(.system(size: 10, weight: .bold)).foregroundStyle(tint).frame(width: 12)
				Text((one.path as NSString).lastPathComponent).font(.system(size: 12)).lineLimit(1)
				Text((one.path as NSString).deletingLastPathComponent).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
				Spacer(minLength: 2)
				if one.added + one.removed > 0 {
					Counts(added: one.added, removed: one.removed)
				}
			}
			.padding(.horizontal, 4).padding(.vertical, 2)
			.background(RoundedRectangle(cornerRadius: Ink.row).fill(over && openable ? Ink.hover : Color.clear))
			.contentShape(Rectangle())
			.onTapGesture {
				guard openable else { return }
				model.depot.compare(working ? "HEAD" : tree.primary)
				model.review(tree.path + "/" + one.path, "")
			}
		}
		.tip(openable ? "Open " + one.path + " compared against " + (working ? "HEAD" : tree.primary) : one.path + (one.code == "D" ? " is deleted, there is no file to open" : " is a folder"))
	}

	func deltas(_ title: String, _ list: [Divergence.Delta], _ tint: Color, _ tree: Worktree, _ working: Bool) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			HStack(spacing: 6) {
				Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(tint).lineLimit(1)
				Text("\(list.count)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim)
				Spacer(minLength: 2)
				Counts(added: list.map(\.added).reduce(0, +), removed: list.map(\.removed).reduce(0, +))
			}
			.padding(.horizontal, 4).padding(.vertical, 3)
			ForEach(list.prefix(Grove.listed)) { touch($0, tree, working) }
			if list.count > Grove.listed {
				note("and \(list.count - Grove.listed) more files")
			}
		}
	}

	func trail(_ tree: Worktree) -> some View {
		let found = grove.divergences[tree.path]
		return VStack(alignment: .leading, spacing: 4) {
			if tree.prunable {
				note("The folder of this worktree is missing, there is nothing to read.")
			} else if let found {
				if tree.primary.isEmpty {
					note("The primary checkout is detached, there is no branch to compare against.")
				} else if found.committed.isEmpty {
					note("No commit beyond " + tree.primary + ".")
				} else {
					deltas("Changes against " + tree.primary, found.committed, Ink.dim, tree, false)
				}
				if found.working.isEmpty {
					note("No uncommitted files.")
				} else {
					deltas("Uncommitted", found.working, Grove.tone("dirty"), tree, true)
				}
			} else {
				note("Reading the changes.")
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.padding(.leading, 28).padding(.trailing, 10).padding(.bottom, 6)
		.overlay(alignment: .leading) { Rectangle().fill(Ink.line).frame(width: 1).padding(.leading, 15).padding(.bottom, 6) }
		.task(id: tree) { grove.read(tree) }
	}

	func row(_ tree: Worktree) -> some View {
		let open = grove.opened.contains(tree.path)
		return VStack(alignment: .leading, spacing: 0) {
			Hover { over in
				HStack(alignment: .top, spacing: 6) {
					Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Ink.dim).rotationEffect(.degrees(open ? 90 : 0)).frame(width: 12, height: 16)
					VStack(alignment: .leading, spacing: 3) {
						Columns(weights: [3.4, 1.5, 1, 1]) {
							HStack(spacing: 6) {
								Circle().fill(Grove.tone(tree.state)).frame(width: 7, height: 7)
								branch(tree)
							}
							Group {
								if tree.task > 0 { tag(work(tree), Board.tone(tree.status)) } else { Color.clear.frame(height: 1) }
							}
							Group {
								if tree.ahead > 0 || tree.behind > 0 { drift(tree) } else { Color.clear.frame(height: 1) }
							}
							Text(tree.age).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
						}
						HStack(spacing: 6) {
							Text(tree.subject.isEmpty ? " " : tree.subject).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail).layoutPriority(-1)
							Spacer(minLength: 2)
							if tree.dirty > 0 {
								tag("\(tree.dirty) dirty", Grove.tone("dirty"))
							}
							if tree.merged && !tree.stale {
								tag("merged", Grove.tone("merged"))
							}
						}
						flag(tree)
					}
				}
				.padding(.horizontal, 10).padding(.vertical, 6)
				.background(over ? Ink.hover : Color.clear)
				.contentShape(Rectangle())
				.overlay(alignment: .topTrailing) {
					if over {
						actions(tree)
					}
				}
				.onTapGesture { withAnimation(.easeOut(duration: 0.15)) { grove.opened.formSymmetricDifference([tree.path]) } }
			}
			.tip(tree.path)
			if open {
				trail(tree)
			}
		}
	}

	func summary(_ trees: [Worktree]) -> some View {
		let counts: [(Int, String, Color)] = [(trees.filter { $0.dirty > 0 }.count, "dirty", Grove.tone("dirty")), (trees.filter(\.stale).count, "stale", Grove.tone("stale")), (trees.filter(\.merged).count, "merged", Grove.tone("merged")), (trees.filter { idle($0) != nil }.count, "not in use", Ink.warn)]
		return HStack(spacing: 8) {
			ForEach(counts.filter { $0.0 > 0 }, id: \.1) { count in
				Text("\(count.0) \(count.1)").font(.system(size: 11)).foregroundStyle(count.2).lineLimit(1).fixedSize()
			}
		}
	}

	func head(_ repo: String, _ trees: [Worktree]) -> some View {
		let folded = grove.folded.contains(repo)
		let stale = trees.filter(\.stale)
		let name = (repo as NSString).lastPathComponent
		let sure = "remove the \(stale.count) stale worktrees of " + name
		let primary = trees.first?.primary ?? ""
		return Hover { over in
			HStack(spacing: 7) {
				Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Ink.dim).rotationEffect(.degrees(folded ? 0 : 90)).frame(width: 12)
				Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(1).tip(repo)
				Text("\(trees.count)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim).padding(.horizontal, 5).background(Capsule().fill(Ink.line))
				summary(trees).layoutPriority(-1)
				Spacer(minLength: 4)
				again(sure)
				if !stale.isEmpty {
					Act(name: "trash", tip: "Remove the \(stale.count) stale worktrees of \(name), asks first; git refuses one with changes or a lock and says so in the status line", danger: true) {
						if model.depot.ask(sure) {
							model.untree(stale.map(\.path))
						}
					}
				}
				Label(primary.isEmpty ? "detached" : primary, systemImage: "arrow.triangle.branch").font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).layoutPriority(-2).tip("The branch of the primary checkout")
			}
			.padding(.horizontal, 10).padding(.vertical, 6)
			.background(over ? Ink.hover : Color.clear)
			.contentShape(Rectangle())
			.onTapGesture { withAnimation(.easeOut(duration: 0.15)) { grove.folded.formSymmetricDifference([repo]) } }
		}
	}

	func card(_ repo: String, _ trees: [Worktree]) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			head(repo, trees)
			if !grove.folded.contains(repo) {
				ForEach(trees) { tree in
					Rectangle().fill(Ink.line).frame(height: 1)
					row(tree)
				}
			}
		}
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.tile))
		.clipShape(RoundedRectangle(cornerRadius: Ink.card))
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1))
	}

	func cards(_ shown: [Worktree]) -> some View {
		GeometryReader { area in
			let count = max(1, Int(area.size.width / 420))
			let repos = Array(Set(shown.map(\.repo))).sorted()
			let stacks: [[String]] = repos.reduce(into: (Array(repeating: [String](), count: count), Array(repeating: 0, count: count))) { held, repo in
				let at = held.1.indices.min { held.1[$0] < held.1[$1] } ?? 0
				held.0[at].append(repo)
				held.1[at] += 2 + shown.filter { $0.repo == repo }.count * 2
			}.0
			ScrollView {
				HStack(alignment: .top, spacing: 8) {
					ForEach(Array(stacks.enumerated()), id: \.offset) { _, stack in
						VStack(spacing: 8) {
							ForEach(stack, id: \.self) { repo in
								card(repo, shown.filter { $0.repo == repo })
							}
						}
						.frame(maxWidth: .infinity, alignment: .top)
					}
				}
				.animation(.spring(response: 0.45, dampingFraction: 0.82), value: shown.map(\.id))
				.background(Thin())
			}
			.scrollIndicators(.visible)
		}
	}

	func line(_ tree: Worktree) -> some View {
		Hover { over in
			Columns(weights: Grove.columns.map(\.2)) {
				Text((tree.repo as NSString).lastPathComponent).font(.system(size: 12)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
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
			.background(RoundedRectangle(cornerRadius: Ink.row).fill(over ? Ink.hover : Color.clear))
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
				.background(Thin())
			}
			.scrollIndicators(.visible)
		}
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.tile))
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1))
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
					Text(tree.subject).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(2)
				}
				HStack(spacing: 4) {
					Label((tree.repo as NSString).lastPathComponent, systemImage: "folder").font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
					Spacer(minLength: 2)
					chips(tree)
				}
			}
			.padding(8)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(RoundedRectangle(cornerRadius: Ink.card).fill(over ? Ink.hover : Ink.tile))
			.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(tint.opacity(over ? 0.8 : 0.35), lineWidth: 1))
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

	var body: some View {
		let all = model.worktrees
		let shown = grove.shown(all)
		VStack(alignment: .leading, spacing: 8) {
			strip(all)
			if all.isEmpty {
				VStack(spacing: 6) {
					Image(systemName: "arrow.triangle.branch").font(.system(size: 26)).foregroundStyle(Ink.dim)
					Text(grove.busy ? "Reading the worktrees of every project." : "No linked worktrees in any project.").font(.system(size: 12)).foregroundStyle(Ink.dim)
				}
				.frame(maxWidth: .infinity).padding(.vertical, 20)
			} else if shown.isEmpty {
				Text("Nothing matches.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity).padding(.vertical, 20)
			} else {
				switch grove.view {
				case "list": list(shown)
				case "graph": Drawing(model: model, scope: "work")
				default: cards(shown)
				}
			}
		}
	}
}

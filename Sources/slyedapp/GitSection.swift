import AppKit
import Core
import SwiftUI

struct GitSection: View {
	@ObservedObject var model: Model
	@ObservedObject var depot: Depot
	@ObservedObject var grove: Grove
	@State private var name = ""
	@State private var opened = ""
	@State private var held: [String] = []
	@State private var over = ""
	@State private var naming = false

	static let line: CGFloat = 26
	static let palette = Drawing.others + Drawing.kinds.map(\.2)
	static let ago: RelativeDateTimeFormatter = {
		let ago = RelativeDateTimeFormatter()
		ago.unitsStyle = .abbreviated
		return ago
	}()

	var trees: WorktreeSection { WorktreeSection(model: model, grove: grove) }

	static func hue(_ lane: Int) -> Color {
		Color(nsColor: Sheet.tone(palette[lane % palette.count]))
	}

	func file(_ change: Change, _ staged: Bool) -> some View {
		let code = change.conflict ? "!" : staged ? change.staged : change.work == "?" ? "U" : change.work
		let tint = change.conflict ? Ink.bad : code == "U" || code == "A" ? Ink.good : code == "D" ? Ink.bad : Ink.warn
		let hovered = over == (staged ? "s:" : "w:") + change.path
		return HStack(spacing: 6) {
			Text(code).font(.system(size: 9, weight: .heavy, design: .monospaced)).foregroundStyle(tint)
				.frame(width: 16, height: 16).background(RoundedRectangle(cornerRadius: 4).fill(tint.opacity(0.16)))
			VStack(alignment: .leading, spacing: 0) {
				Text((change.path as NSString).lastPathComponent).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
				let folder = (change.path as NSString).deletingLastPathComponent
				if !folder.isEmpty {
					Text(folder).font(.system(size: 9.5)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
				}
			}
			Spacer(minLength: 2)
			ZStack(alignment: .trailing) {
				if let count = model.counts[depot.dir + "/" + change.path], !staged {
					Counts(added: count.0, removed: count.1).opacity(hovered ? 0 : 1)
				}
				HStack(spacing: 6) {
					if staged {
						Act(name: "minus.circle", tip: "Unstage") { depot.git(["restore", "--staged", "--", change.path], "") }
					} else {
						Act(name: "arrow.uturn.backward.circle", tip: "Discard the changes in this file, asks first", danger: true) {
							depot.git(change.work == "?" ? ["clean", "-f", "--", change.path] : ["restore", "--", change.path], "discard " + change.path)
						}
						Act(name: change.conflict ? "checkmark.circle" : "plus.circle", tip: change.conflict ? "Mark as resolved" : "Stage") { depot.git(["add", "--", change.path], "") }
					}
				}
				.opacity(hovered ? 1 : 0).allowsHitTesting(hovered)
			}
		}
		.frame(minHeight: 22)
		.padding(.horizontal, 5).padding(.vertical, 2)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(hovered ? Ink.hover : Color.clear))
		.contentShape(Rectangle())
		.onHover { over = $0 ? (staged ? "s:" : "w:") + change.path : "" }
		.cursor(.pointingHand).onTapGesture { model.review(depot.dir + "/" + change.path, "") }
	}

	func actions(_ one: Lanes.Row) -> some View {
		HStack(spacing: 0) {
			Act(name: "sparkles", tip: "Draft a changelog item from \(one.short)") { model.chronicle.draft(one.short) }
			Act(name: "plus.forwardslash.minus", tip: "Compare open files against \(one.short)") { depot.compare(one.short) }
			Act(name: "arrow.down.left.circle", tip: "Cherry-pick \(one.short) onto \(depot.branch)") { depot.git(["cherry-pick", one.short], "") }
			Act(name: "arrow.uturn.backward.circle", tip: "Revert \(one.short) with a new commit") { depot.git(["revert", "--no-edit", one.short], "") }
		}
		.padding(.horizontal, 2)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.slab))
		.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.line, lineWidth: 1))
	}

	func pick(_ one: Lanes.Row) {
		if one.pending {
			depot.dir = one.id
			depot.load()
			return
		}
		opened = opened == one.id ? "" : one.id
		held = []
		guard !opened.isEmpty else { return }
		let dir = depot.dir, id = one.id
		DispatchQueue.global().async {
			let shown = String(decoding: git(dir, ["show", "--name-status", "--format=", one.short]).out, as: UTF8.self).split(separator: "\n").map(String.init)
			DispatchQueue.main.async {
				if opened == id { held = shown }
			}
		}
	}

	func badge(_ branch: String, _ tint: Color, _ one: Lanes.Row) -> some View {
		let current = branch == depot.branch
		let drift = depot.drift[branch]
		let note = drift.map { ", \($0[0]) ahead of and \($0[1]) behind " + depot.primaryBranch } ?? (branch == depot.primaryBranch ? ", the branch of the primary checkout" : "")
		return HStack(spacing: 3) {
			Image(systemName: current ? "checkmark" : "arrow.triangle.branch").font(.system(size: 8, weight: .bold))
			Text(branch).font(.system(size: 10.5, weight: current ? .semibold : .medium)).lineLimit(1).truncationMode(.middle)
		}
		.foregroundStyle(tint).padding(.horizontal, 6).padding(.vertical, 1)
		.background(Capsule().fill(tint.opacity(current ? 0.3 : 0.14)))
		.overlay(Capsule().strokeBorder(tint.opacity(current ? 0.9 : 0.35), lineWidth: 1))
		.contentShape(Capsule())
		.onTapGesture(count: 2) { if !current { depot.git(["switch", branch], "") } }
		.cursor(.pointingHand).onTapGesture { pick(one) }
		.contextMenu {
			Button("Compare open files against " + branch) { depot.compare(branch) }
			if !current {
				Button("Switch to " + branch) { depot.git(["switch", branch], "") }
				Button("Merge " + branch + " into " + depot.branch) { depot.git(["merge", "--no-edit", branch], "") }
				Button("Delete " + branch + ", asks first") { depot.git(["branch", "-d", branch], "delete branch " + branch) }
			}
			Button("New branch from " + branch + ", named in the field") {
				depot.git(["switch", "-c", name, branch], "")
				name = ""
			}
			.disabled(name.isEmpty)
		}
		.tip(branch + (current ? " is checked out here" : ", double click switches to it") + note)
	}

	func remote(_ branch: String, _ one: Lanes.Row) -> some View {
		HStack(spacing: 3) {
			Image(systemName: "cloud").font(.system(size: 8, weight: .bold))
			Text(branch).font(.system(size: 10.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
		}
		.foregroundStyle(Ink.dim).padding(.horizontal, 6).padding(.vertical, 1)
		.overlay(Capsule().strokeBorder(Ink.dim.opacity(0.5), lineWidth: 1))
		.contentShape(Capsule())
		.cursor(.pointingHand).onTapGesture { pick(one) }
		.contextMenu { Button("Compare open files against " + branch) { depot.compare(branch) } }
		.tip(branch + ", the remote branch")
	}

	func checkout(_ one: Checkout) -> some View {
		let tree = model.worktrees.first { $0.path == one.path }
		let on = depot.dir == one.path
		let gone = tree?.prunable ?? false
		let tint = tree.map { Grove.tone($0.state) } ?? Grove.tone(one.dirty > 0 ? "dirty" : "work")
		let label = tree == nil ? "primary" : (tree?.task ?? 0) > 0 ? trees.work(tree!) : (one.path as NSString).lastPathComponent
		return HStack(spacing: 3) {
			Image(systemName: tree == nil ? "folder.fill" : "folder").font(.system(size: 8, weight: .bold))
			Text(label).font(.system(size: 10.5, weight: .medium)).lineLimit(1).truncationMode(.middle)
			if one.dirty > 0 {
				Text("\(one.dirty)").font(.system(size: 10, weight: .bold)).monospacedDigit()
			}
		}
		.foregroundStyle(tint).padding(.horizontal, 6).padding(.vertical, 1)
		.background(Capsule().fill(tint.opacity(on ? 0.3 : 0.14)))
		.overlay(Capsule().strokeBorder(on ? Ink.accent : tint.opacity(0.35), lineWidth: on ? 1.5 : 1))
		.contentShape(Capsule())
		.cursor(.pointingHand).onTapGesture {
			guard !gone else { return }
			depot.dir = one.path
			depot.load()
		}
		.contextMenu {
			Button("Open the folder in Slyed") { trees.enter(one.path) }.disabled(gone)
			if let tree {
				Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: tree.path)]) }.disabled(gone)
			}
			Button("Copy the path") {
				copy(one.path)
				model.status = "path copied"
			}
			if let tree, tree.task > 0 {
				Button("Open task #\(tree.task)") { trees.openTask(tree) }
			}
			if let tree {
				Button(tree.dirty > 0 ? "git refuses to remove a worktree with \(tree.dirty) changed files" : gone ? "Prune the record of the missing worktree" : "Remove the worktree") { model.untree([tree.path]) }.disabled(tree.dirty > 0)
			}
		}
		.tip(gone ? one.path + " is missing, prune it from the list of worktrees" : one.path + (tree.map { ", \($0.ahead) ahead of and \($0.behind) behind the primary checkout" } ?? ", the primary checkout"))
	}

	func lanes(_ one: Lanes.Row, _ step: CGFloat, _ on: Bool) -> some View {
		Canvas { context, size in
			func x(_ lane: Int) -> CGFloat {
				4 + step * (CGFloat(lane) + 0.5)
			}
			let mid = Self.line / 2
			let tall = size.height > Self.line + 0.5
			for lane in one.through {
				var path = Path()
				path.move(to: CGPoint(x: x(lane.at), y: 0))
				path.addLine(to: CGPoint(x: x(lane.at), y: tall ? size.height : Self.line))
				context.stroke(path, with: .color(Self.hue(lane.color)), lineWidth: 1.5)
			}
			for lane in one.joins {
				var path = Path()
				path.move(to: CGPoint(x: x(lane.at), y: 0))
				path.addQuadCurve(to: CGPoint(x: x(one.lane), y: mid), control: CGPoint(x: x(lane.at), y: mid))
				context.stroke(path, with: .color(Self.hue(lane.color)), lineWidth: 1.5)
			}
			for lane in one.leaves {
				var path = Path()
				path.move(to: CGPoint(x: x(one.lane), y: mid))
				path.addQuadCurve(to: CGPoint(x: x(lane.at), y: Self.line), control: CGPoint(x: x(lane.at), y: mid))
				if tall {
					path.addLine(to: CGPoint(x: x(lane.at), y: size.height))
				}
				context.stroke(path, with: .color(Self.hue(lane.color)), style: StrokeStyle(lineWidth: 1.5, dash: one.pending ? [3, 3] : []))
			}
			let dot = CGRect(x: x(one.lane) - 4, y: mid - 4, width: 8, height: 8)
			let tint = one.pending ? (on ? Ink.accent : Ink.dim) : Self.hue(one.color)
			if one.pending {
				context.fill(Path(ellipseIn: dot), with: .color(Ink.slab))
				context.stroke(Path(ellipseIn: dot), with: .color(tint), style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
			} else if one.parents.count > 1 {
				context.fill(Path(ellipseIn: dot), with: .color(Ink.slab))
				context.stroke(Path(ellipseIn: dot), with: .color(tint), lineWidth: 1.5)
			} else {
				context.fill(Path(ellipseIn: dot), with: .color(tint))
			}
			if one.head {
				context.stroke(Path(ellipseIn: dot.insetBy(dx: -3, dy: -3)), with: .color(Ink.fg), lineWidth: 1)
			}
		}
	}

	func entry(_ one: Lanes.Row, _ step: CGFloat, _ gutter: CGFloat, _ width: CGFloat, _ needle: String) -> some View {
		let place = one.pending ? depot.checkouts.first { $0.path == one.id } : nil
		let on = one.pending && depot.dir == one.id
		let open = opened == one.id
		let key = "c:" + one.id
		let hit = needle.isEmpty || ([one.short, one.subject, one.who] + one.branches + one.remotes).contains { $0.lowercased().contains(needle) }
		return VStack(alignment: .leading, spacing: 0) {
			HStack(spacing: 6) {
				if let place {
					Text("\(place.dirty) changed " + (place.dirty == 1 ? "file" : "files")).font(.system(size: 12, weight: .medium)).foregroundStyle(Grove.tone("dirty")).lineLimit(1).fixedSize()
					Text((one.id == depot.primary ? "primary checkout" : (one.id as NSString).lastPathComponent) + " · " + (place.branch.isEmpty ? "detached" : place.branch)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
					Spacer(minLength: 2)
				} else {
					HStack(spacing: 4) {
						if one.head {
							trees.tag("HEAD", Ink.accent)
						}
						ForEach(one.branches, id: \.self) { badge($0, Self.hue(one.color), one) }
						ForEach(one.remotes, id: \.self) { remote($0, one) }
						ForEach(depot.checkouts.filter { $0.head == one.id }, id: \.path) { checkout($0) }
					}
					Text(one.short).font(.system(size: 10, design: .monospaced)).foregroundStyle(Ink.accent).lineLimit(1).fixedSize()
					Text(one.subject).font(.system(size: 12)).lineLimit(1).layoutPriority(-1)
					Spacer(minLength: 2)
					Text(one.who).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail).frame(maxWidth: width * 0.12, alignment: .trailing)
					Text(Self.ago.localizedString(for: Date(timeIntervalSince1970: one.at), relativeTo: Date())).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).frame(minWidth: width * 0.07, alignment: .trailing)
				}
			}
			.frame(height: Self.line)
			.contentShape(Rectangle())
			.overlay(alignment: .trailing) {
				if over == key, !one.pending {
					actions(one)
				}
			}
			.onHover { over = $0 ? key : "" }
			.cursor(.pointingHand).onTapGesture { pick(one) }
			.tip(one.pending ? "Select this checkout, its changes are on the left" : one.subject + " · " + one.who)
			if open {
				ForEach(held, id: \.self) { line in
					let parts = line.split(separator: "\t").map(String.init)
					HStack(spacing: 6) {
						Text(parts.first ?? "").font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.warn).frame(width: 22)
						Text(parts.last ?? "").font(.system(size: 11)).lineLimit(1).truncationMode(.head)
						Spacer(minLength: 0)
					}
					.padding(.leading, 6).padding(.vertical, 2)
					.background(RoundedRectangle(cornerRadius: Ink.row).fill(over == "f:" + line ? Ink.hover : Color.clear))
					.contentShape(Rectangle())
					.onHover { over = $0 ? "f:" + line : "" }
					.cursor(.pointingHand).onTapGesture {
						depot.compare(one.short + "~1")
						model.review(depot.dir + "/" + (parts.last ?? ""), "")
					}
					.tip("Open " + (parts.last ?? "") + " compared against the commit before " + one.short)
				}
			}
		}
		.padding(.leading, gutter).padding(.trailing, 4)
		.background { lanes(one, step, on) }
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(open || on ? Ink.accent.opacity(0.18) : over == key ? Ink.hover : Color.clear))
		.opacity(hit ? 1 : 0.3)
	}

	func graph(_ width: CGFloat) -> some View {
		let needle = grove.query.trimmingCharacters(in: .whitespaces).lowercased()
		let most = max(depot.rows.map(\.width).max() ?? 1, 1)
		let step = min(14, max((width * 0.3 - 8) / CGFloat(most), 3))
		let gutter = 8 + step * CGFloat(most)
		return ScrollView {
			LazyVStack(spacing: 0) {
				if depot.rows.isEmpty {
					Text("No commits yet.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity).padding(.vertical, 20)
				}
				ForEach(depot.rows, id: \.id) { entry($0, step, gutter, width, needle) }
				if depot.rows.filter({ !$0.pending }).count >= depot.reach {
					Pill(title: "load 300 more", on: false) {
						depot.reach += 300
						depot.load()
					}
					.frame(maxWidth: .infinity).padding(.vertical, 8)
				}
			}
		}
		.scrollIndicators(.never)
		.frame(width: width)
	}

	static let panes = [("split.git.trees", 0.2), ("split.git.staged", 0.25), ("split.git.work", 0.55)]

	func panel<Tools: View, Content: View>(_ icon: String, _ title: String, _ count: Int, @ViewBuilder tools: () -> Tools, @ViewBuilder content: () -> Content) -> some View {
		VStack(alignment: .leading, spacing: 4) {
			HStack(spacing: 6) {
				Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.accent).frame(width: 14)
				Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(Ink.dim)
				Text("\(count)").font(.system(size: 9.5, weight: .semibold)).monospacedDigit().foregroundStyle(count > 0 ? Ink.fg : Ink.dim)
					.padding(.horizontal, 5).background(Capsule().fill(Ink.well))
				Spacer(minLength: 0)
				HStack(spacing: 0) { tools() }
			}
			.padding(.leading, 4)
			content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
		}
		.padding(6)
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.pane))
		.clipShape(RoundedRectangle(cornerRadius: Ink.card))
	}

	func empty(_ icon: String, _ text: String) -> some View {
		VStack(spacing: 6) {
			Image(systemName: icon).font(.system(size: 18, weight: .light))
			Text(text).font(.system(size: 11))
		}
		.foregroundStyle(Ink.dim.opacity(0.7)).frame(maxWidth: .infinity, maxHeight: .infinity)
	}

	var side: some View {
		let staged = depot.changes.filter { $0.staged != " " && $0.staged != "?" && !$0.conflict }
		let work = depot.changes.filter { $0.work != " " || $0.conflict }
		let ready = !staged.isEmpty && !depot.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
		return VStack(spacing: 6) {
			GeometryReader { area in
				let shares = Self.panes.map { model.splits[$0.0] ?? $0.1 }
				let sum = max(shares.reduce(0, +), 0.01)
				let room = max(area.size.height - 12, 1)
				VStack(spacing: 0) {
					panel("square.stack.3d.up", "Worktrees", depot.checkouts.count) {
						Act(name: naming ? "xmark.circle" : "plus.circle", tip: naming ? "Close the branch field" : "New branch from here") {
							naming.toggle()
							name = ""
						}
					} content: {
						VStack(spacing: 2) {
							if naming {
								HStack(spacing: 5) {
									Image(systemName: "arrow.triangle.branch").font(.system(size: 10)).foregroundStyle(Ink.accent)
									TextField("new branch name, return creates it", text: $name).textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 12))
										.onSubmit {
											if !name.isEmpty {
												depot.git(["switch", "-c", name], "")
												name = ""
												naming = false
											}
										}
										.onExitCommand {
											name = ""
											naming = false
										}
								}
								.padding(6).background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
								.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.accent.opacity(0.5), lineWidth: 1))
							}
							ScrollView {
								VStack(spacing: 2) {
									ForEach(depot.checkouts, id: \.path) { one in
										Hover { over in
											let on = one.path == depot.dir
											HStack(spacing: 7) {
												Image(systemName: one.path == depot.primary ? "folder.fill" : "arrow.triangle.branch").font(.system(size: 11)).foregroundStyle(on ? Ink.accent : Ink.dim).frame(width: 14)
												VStack(alignment: .leading, spacing: 0) {
													Text(one.branch.isEmpty ? "detached" : one.branch).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1).truncationMode(.middle)
													Text(model.short(one.path)).font(.system(size: 9.5)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
												}
												Spacer(minLength: 2)
												if one.dirty > 0 {
													Label("\(one.dirty)", systemImage: "pencil").labelStyle(.titleAndIcon).font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.warn)
														.padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Ink.warn.opacity(0.14)))
												}
											}
											.padding(.horizontal, 5).padding(.vertical, 4)
											.background(RoundedRectangle(cornerRadius: Ink.row).fill(on ? Ink.accent.opacity(0.18) : over ? Ink.hover : Color.clear))
											.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(on ? Ink.accent.opacity(0.5) : Color.clear, lineWidth: 1))
											.contentShape(Rectangle())
											.cursor(.pointingHand).onTapGesture {
												depot.dir = one.path
												depot.load()
											}
										}
										.tip("Show the changes of " + one.path + (one.dirty > 0 ? ", \(one.dirty) changed" : ""))
									}
								}
							}
							.scrollIndicators(.never)
						}
					}
					.frame(height: room * shares[0] / sum)
					Splitter(model: model, key: Self.panes[0].0, total: room / sum, down: true, next: Self.panes[1].0)
					panel("tray.full", "Staged", staged.count) {
						Act(name: "minus.circle", tip: "Unstage everything") { depot.git(["reset", "-q"], "") }
					} content: {
						if staged.isEmpty {
							empty("tray", "Nothing staged")
						} else {
							ScrollView { LazyVStack(spacing: 0) { ForEach(staged) { file($0, true) } } }.scrollIndicators(.never)
						}
					}
					.frame(height: room * shares[1] / sum)
					Splitter(model: model, key: Self.panes[1].0, total: room / sum, down: true, next: Self.panes[2].0)
					panel("pencil.line", "Changes", work.count) {
						Act(name: "archivebox", tip: "Stash every change, untracked files included") { depot.git(["stash", "push", "-u"], "") }
						Act(name: "plus.circle", tip: "Stage everything") { depot.git(["add", "-A"], "") }
					} content: {
						if work.isEmpty {
							empty("checkmark.seal", "Working tree clean")
						} else {
							ScrollView { LazyVStack(spacing: 0) { ForEach(work) { file($0, false) } } }.scrollIndicators(.never)
						}
					}
					.frame(height: room * shares[2] / sum)
				}
			}
			.onAppear {
				for (key, usual) in Self.panes where model.splits[key] == nil {
					model.splits[key] = usual
				}
			}
			if !depot.stashes.isEmpty {
				panel("archivebox", "Stashes", depot.stashes.count) {
					EmptyView()
				} content: {
					ScrollView {
						VStack(spacing: 0) {
							ForEach(depot.stashes, id: \.self) { entry in
								let parts = entry.components(separatedBy: "\t")
								HStack(spacing: 5) {
									Text(parts.count > 1 ? parts[1] : parts[0]).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
									Spacer(minLength: 2)
									Act(name: "arrow.down.to.line", tip: "Pop this stash") { depot.git(["stash", "pop", parts[0]], "") }
									Act(name: "trash", tip: "Drop this stash, asks first", danger: true) { depot.git(["stash", "drop", parts[0]], "drop " + parts[0]) }
								}
								.padding(.horizontal, 4).padding(.vertical, 2)
							}
						}
					}
					.scrollIndicators(.never)
				}
				.frame(maxHeight: 110)
			}
			VStack(alignment: .leading, spacing: 4) {
				TextField("Commit message", text: $depot.message, axis: .vertical).textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 12)).lineLimit(1...5)
					.padding(.horizontal, 4).padding(.top, 4)
					.onSubmit { depot.commit(false) }
				HStack(spacing: 2) {
					Text(staged.isEmpty ? "stage files to commit" : "\(staged.count) staged on " + (depot.branch.isEmpty ? "detached" : depot.branch)).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
					Spacer(minLength: 2)
					Icon(name: "pencil.and.outline", tip: "Amend the last commit, with this message when one is written") { depot.commit(true) }
					Icon(name: "checkmark.circle.fill", on: ready, size: 14, tip: ready ? "Commit the staged files, return in the field does the same" : "Stage files and write a message to commit") { depot.commit(false) }
						.disabled(!ready)
				}
			}
			.padding(6)
			.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.well))
			.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(ready ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
		}
		.padding(.horizontal, 6).padding(.vertical, 6)
	}

	var tree: some View {
		VStack(spacing: 0) {
			if model.top.isEmpty {
				Text("No repository is open.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, maxHeight: .infinity)
			} else {
				GeometryReader { area in
					let share = CGFloat(model.splits["split.git.side"] ?? 0.3)
					let room = max(area.size.width - 6, 1)
					HStack(alignment: .top, spacing: 0) {
						side.frame(width: room * share).frame(maxHeight: .infinity, alignment: .top)
						Splitter(model: model, key: "split.git.side", total: room, usual: 0.3)
						graph(room * (1 - share)).frame(maxHeight: .infinity, alignment: .top)
					}
					.frame(width: area.size.width, height: area.size.height, alignment: .topLeading)
				}
				HStack(spacing: 8) {
					if !depot.armedGit.isEmpty {
						Text("click again to " + depot.armedGit).foregroundStyle(Ink.bad)
					} else {
						Text(depot.said).foregroundStyle(depot.failed ? Ink.bad : Ink.dim).lineLimit(2)
					}
					Spacer(minLength: 0)
					Text("comparing against " + depot.base).foregroundStyle(Ink.dim)
					if depot.base != "HEAD" {
						Pill(title: "HEAD", on: false) { depot.compare("HEAD") }
					}
				}
				.font(.system(size: 11)).padding(.horizontal, 6).modifier(Dock())
			}
		}
	}

	var body: some View {
		Group {
			if grove.view == "tree" {
				tree
			} else {
				trees
			}
		}
		.modifier(Screen(model: model))
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.slab))
		.contentShape(Rectangle())
		.clipped()
	}
}

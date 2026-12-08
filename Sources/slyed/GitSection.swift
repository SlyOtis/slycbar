import AppKit
import SwiftUI

struct GitSection: View {
	@ObservedObject var model: Model
	@ObservedObject var depot: Depot
	@ObservedObject var grove: Grove
	@State private var name = ""
	@State private var opened = ""
	@State private var held: [String] = []
	@State private var over = ""

	var trees: WorktreeSection { WorktreeSection(model: model, grove: grove) }

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
	}

	func file(_ change: Change, _ staged: Bool) -> some View {
		let code = change.conflict ? "!" : staged ? change.staged : change.work == "?" ? "U" : change.work
		let tint = change.conflict ? Ink.bad : code == "U" || code == "A" ? Ink.good : code == "D" ? Ink.bad : Ink.warn
		return HStack(spacing: 6) {
			Text(code).font(.system(size: 10, weight: .bold)).foregroundStyle(tint).frame(width: 12)
			Text((change.path as NSString).lastPathComponent).font(.system(size: 12)).lineLimit(1)
			Text((change.path as NSString).deletingLastPathComponent).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
			Spacer(minLength: 2)
			if let count = model.counts[depot.dir + "/" + change.path], !staged {
				Counts(added: count.0, removed: count.1)
			}
			if staged {
				Act(name: "minus", tip: "Unstage") { depot.git(["restore", "--staged", "--", change.path], "") }
			} else {
				Act(name: "arrow.uturn.backward", tip: "Discard the changes in this file, asks first", danger: true) {
					depot.git(change.work == "?" ? ["clean", "-f", "--", change.path] : ["restore", "--", change.path], "discard " + change.path)
				}
				Act(name: "plus", tip: change.conflict ? "Mark as resolved" : "Stage") { depot.git(["add", "--", change.path], "") }
			}
		}
		.padding(.horizontal, 4).padding(.vertical, 2)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(over == (staged ? "s:" : "w:") + change.path ? Ink.hover : Color.clear))
		.contentShape(Rectangle())
		.onHover { over = $0 ? (staged ? "s:" : "w:") + change.path : "" }
		.onTapGesture { model.review(depot.dir + "/" + change.path, "") }
	}

	func checkout(_ path: String, _ tree: Worktree?) -> some View {
		let on = depot.dir == path
		let gone = tree?.prunable ?? false
		return HStack(alignment: .top, spacing: 5) {
			Image(systemName: tree == nil ? "folder.fill" : "folder").font(.system(size: 9)).foregroundStyle(on ? Ink.accent : Ink.dim).frame(width: 12).padding(.top, 2)
			VStack(alignment: .leading, spacing: 2) {
				Text(tree == nil ? "primary checkout" : (path as NSString).lastPathComponent).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.middle)
				Text(model.short(path)).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
				if let tree {
					trees.chips(tree)
				} else if depot.primaryDirty > 0 {
					trees.tag("\(depot.primaryDirty) dirty", Grove.tone("dirty"))
				}
			}
			Spacer(minLength: 2)
		}
		.padding(.leading, 20).padding(.trailing, 4).padding(.vertical, 2)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(on ? Ink.accent.opacity(0.18) : over == "p:" + path ? Ink.hover : Color.clear))
		.contentShape(Rectangle())
		.overlay(alignment: .topTrailing) {
			if over == "p:" + path, let tree {
				trees.actions(tree)
			}
		}
		.onHover { over = $0 ? "p:" + path : "" }
		.onTapGesture {
			guard !gone else { return }
			depot.dir = path
			depot.focus = ""
			depot.load()
		}
		.tip(gone ? path + " is missing, prune it from the list of worktrees" : path)
	}

	func row(_ branch: String) -> some View {
		let current = branch == depot.branch
		let focused = (depot.focus.isEmpty ? depot.branch : depot.focus) == branch
		return HStack(spacing: 5) {
			Image(systemName: current ? "checkmark" : "arrow.triangle.branch").font(.system(size: 9)).foregroundStyle(current ? Ink.accent : Ink.dim).frame(width: 12)
			Text(branch).font(.system(size: 12, weight: current ? .semibold : .regular)).lineLimit(1).truncationMode(.middle)
			Spacer(minLength: 2)
			if over == "b:" + branch {
				Act(name: "plus.forwardslash.minus", tip: "Compare open files against \(branch)") { depot.compare(branch) }
				if !current {
					Act(name: "arrow.triangle.merge", tip: "Merge \(branch) into \(depot.branch)") { depot.git(["merge", "--no-edit", branch], "") }
					Act(name: "arrow.right.circle", tip: "Switch to \(branch)") { depot.git(["switch", branch], "") }
					Act(name: "trash", tip: "Delete \(branch), asks first", danger: true) { depot.git(["branch", "-d", branch], "delete branch " + branch) }
				}
			}
		}
		.padding(.horizontal, 4).padding(.vertical, 2)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(focused ? Ink.accent.opacity(0.18) : over == "b:" + branch ? Ink.hover : Color.clear))
		.contentShape(Rectangle())
		.onHover { over = $0 ? "b:" + branch : "" }
		.onTapGesture(count: 2) { if !current { depot.git(["switch", branch], "") } }
		.onTapGesture {
			depot.focus = current ? "" : branch
			depot.load()
		}
		.tip(current ? branch + " is checked out here, click shows its history" : "Click shows the history of " + branch + ", double click switches to it")
	}

	var branches: some View {
		let linked = model.worktrees.filter { $0.repo == depot.primary }
		let needle = grove.query.trimmingCharacters(in: .whitespaces).lowercased()
		let shown = depot.branches.filter { needle.isEmpty || $0.lowercased().contains(needle) }
		let loose = linked.filter { $0.branch.isEmpty }
		return VStack(alignment: .leading, spacing: 3) {
			head("Branches · \(shown.count)")
			TextField("new branch", text: $name).textFieldStyle(.plain).font(.system(size: 12)).padding(5).background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
				.onSubmit {
					if !name.isEmpty {
						depot.git(["switch", "-c", name], "")
						name = ""
					}
				}
			ScrollView {
				VStack(spacing: 0) {
					ForEach(shown, id: \.self) { branch in
						row(branch)
						if depot.primaryBranch == branch {
							checkout(depot.primary, nil)
						}
						ForEach(linked.filter { $0.branch == branch }) { checkout($0.path, $0) }
					}
					if depot.primaryBranch.isEmpty && !depot.primary.isEmpty || !loose.isEmpty {
						head("Detached")
						if depot.primaryBranch.isEmpty && !depot.primary.isEmpty {
							checkout(depot.primary, nil)
						}
						ForEach(loose) { checkout($0.path, $0) }
					}
				}
			}
			.scrollIndicators(.never)
			head("Stashes · \(depot.stashes.count)")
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
			.scrollIndicators(.never).frame(maxHeight: 90)
		}
		.padding(.horizontal, 6)
	}

	var changes: some View {
		let staged = depot.changes.filter { $0.staged != " " && $0.staged != "?" && !$0.conflict }
		let work = depot.changes.filter { $0.work != " " || $0.conflict }
		return VStack(alignment: .leading, spacing: 3) {
			Text((depot.branch.isEmpty ? "detached" : depot.branch) + " · " + model.short(depot.dir)).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head).padding(.top, 4)
			HStack {
				head("Staged · \(staged.count)")
				Act(name: "minus.circle", tip: "Unstage everything") { depot.git(["reset", "-q"], "") }
			}
			ScrollView { VStack(spacing: 0) { ForEach(staged) { file($0, true) } } }.scrollIndicators(.never).frame(maxHeight: 130)
			HStack {
				head("Changes · \(work.count)")
				Act(name: "plus.circle", tip: "Stage everything") { depot.git(["add", "-A"], "") }
			}
			ScrollView { VStack(spacing: 0) { ForEach(work) { file($0, false) } } }.scrollIndicators(.never)
			TextField("Commit message", text: $depot.message, axis: .vertical).textFieldStyle(.plain).font(.system(size: 12)).lineLimit(1...4)
				.padding(7).background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
				.onSubmit { depot.commit(false) }
			HStack(spacing: 6) {
				Pill(title: "commit", on: !staged.isEmpty && !depot.message.isEmpty) { depot.commit(false) }
				Pill(title: "amend", on: false) { depot.commit(true) }
				Spacer(minLength: 0)
				Pill(title: "stash", on: false) { depot.git(["stash", "push", "-u"], "") }
			}
		}
		.padding(.horizontal, 6)
	}

	var history: some View {
		VStack(alignment: .leading, spacing: 3) {
			head("History · " + (depot.focus.isEmpty ? depot.branch : depot.focus))
			ScrollView {
				VStack(spacing: 0) {
					ForEach(depot.commits) { commit in
						HStack(spacing: 6) {
							Text(commit.id).font(.system(size: 10, design: .monospaced)).foregroundStyle(Ink.accent)
							Text(commit.subject).font(.system(size: 12)).lineLimit(1)
							Spacer(minLength: 2)
							Text(commit.when).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
							Act(name: "sparkles", tip: "Draft a changelog item from \(commit.id)") { model.chronicle.draft(commit.id) }
							Act(name: "plus.forwardslash.minus", tip: "Compare open files against \(commit.id)") { depot.compare(commit.id) }
							Act(name: "arrow.down.left.circle", tip: "Cherry-pick \(commit.id) onto \(depot.branch)") { depot.git(["cherry-pick", commit.id], "") }
							Act(name: "arrow.uturn.backward.circle", tip: "Revert \(commit.id) with a new commit") { depot.git(["revert", "--no-edit", commit.id], "") }
						}
						.padding(.horizontal, 4).padding(.vertical, 2)
						.background(RoundedRectangle(cornerRadius: Ink.row).fill(opened == commit.id ? Ink.accent.opacity(0.18) : over == "c:" + commit.id ? Ink.hover : Color.clear))
						.contentShape(Rectangle())
						.onHover { over = $0 ? "c:" + commit.id : "" }
						.onTapGesture {
							opened = opened == commit.id ? "" : commit.id
							held = opened.isEmpty ? [] : String(decoding: git(depot.dir, ["show", "--name-status", "--format=", commit.id]).out, as: UTF8.self).split(separator: "\n").map(String.init)
						}
						.tip(commit.subject + " · " + commit.who)
						if opened == commit.id {
							ForEach(held, id: \.self) { line in
								let parts = line.split(separator: "\t").map(String.init)
								HStack(spacing: 6) {
									Text(parts.first ?? "").font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.warn).frame(width: 22)
									Text(parts.last ?? "").font(.system(size: 11)).lineLimit(1).truncationMode(.head)
									Spacer(minLength: 0)
								}
								.padding(.leading, 22).padding(.vertical, 2)
								.background(RoundedRectangle(cornerRadius: Ink.row).fill(over == "f:" + line ? Ink.hover : Color.clear))
								.contentShape(Rectangle())
								.onHover { over = $0 ? "f:" + line : "" }
								.onTapGesture {
									depot.compare(commit.id + "~1")
									model.review(depot.dir + "/" + (parts.last ?? ""), "")
								}
								.tip("Open " + (parts.last ?? "") + " compared against the commit before " + commit.id)
							}
						}
					}
				}
			}
			.scrollIndicators(.never)
		}
		.padding(.horizontal, 6)
	}

	var tree: some View {
		VStack(spacing: 0) {
			if model.top.isEmpty {
				Text("No repository is open.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, maxHeight: .infinity)
			} else {
				GeometryReader { area in
					let shares = (0..<3).map { model.splits["split.git.\($0)"] ?? 1.0 / 3 }
					let sum = CGFloat(max(shares.reduce(0, +), 0.01))
					let room = max(area.size.width - 22, 1)
					HStack(alignment: .top, spacing: 0) {
						branches.frame(width: room * CGFloat(shares[0]) / sum).frame(maxHeight: .infinity, alignment: .top)
						Splitter(model: model, key: "split.git.0", total: room / sum, next: "split.git.1", usual: 1.0 / 3)
						changes.frame(width: room * CGFloat(shares[1]) / sum).frame(maxHeight: .infinity, alignment: .top)
						Splitter(model: model, key: "split.git.1", total: room / sum, next: "split.git.2", usual: 1.0 / 3)
						history.frame(width: room * CGFloat(shares[2]) / sum).frame(maxHeight: .infinity, alignment: .top)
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
	}
}

import AppKit
import SwiftUI

struct GitPanel: View {
	@ObservedObject var model: Model
	@ObservedObject var depot: Depot
	@State private var name = ""
	@State private var opened = ""
	@State private var held: [String] = []
	@State private var over = ""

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
			if let count = model.counts[model.top + "/" + change.path], !staged {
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
		.onTapGesture {
			model.review(model.top + "/" + change.path, "")
			model.gitOpen = false
		}
	}

	var body: some View {
		let staged = depot.changes.filter { $0.staged != " " && $0.staged != "?" && !$0.conflict }
		let work = depot.changes.filter { $0.work != " " || $0.conflict }
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "arrow.triangle.branch").font(.system(size: 12)).foregroundStyle(Ink.accent)
				Text(depot.branch.isEmpty ? "no repository" : depot.branch).font(.system(size: 13, weight: .semibold))
				if !depot.tracking.isEmpty {
					Text(depot.tracking).font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
				if !depot.state.isEmpty {
					Text(depot.state).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.fg).padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Color(red: 0.79, green: 0.29, blue: 0.23)))
					Pill(title: "continue", on: false) { depot.git([depot.state == "merging" ? "merge" : depot.state == "rebasing" ? "rebase" : "cherry-pick", "--continue"], "") }
					Pill(title: "abort", on: false) { depot.git([depot.state == "merging" ? "merge" : depot.state == "rebasing" ? "rebase" : "cherry-pick", "--abort"], "abort the " + depot.state) }
				}
				Spacer(minLength: 8)
				Icon(name: "arrow.triangle.2.circlepath", tip: "Fetch from every remote and prune") { depot.git(["fetch", "--all", "--prune"], "") }
				Icon(name: "arrow.down", tip: "Pull, fast forward only") { depot.git(["pull", "--ff-only"], "") }
				Icon(name: "arrow.up", tip: "Push the current branch") { depot.git(["push"], "") }
				Icon(name: "xmark", tip: "Close, esc") { model.gitOpen = false }
			}
			.padding(.horizontal, 14).padding(.vertical, 10)
			Rectangle().fill(Ink.line).frame(height: 1)
			HStack(alignment: .top, spacing: 0) {
				VStack(alignment: .leading, spacing: 3) {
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
				.padding(10).frame(width: 330)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 3) {
					head("Branches")
					HStack(spacing: 6) {
						TextField("new branch", text: $name).textFieldStyle(.plain).font(.system(size: 12)).padding(5).background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
							.onSubmit {
								if !name.isEmpty {
									depot.git(["switch", "-c", name], "")
									name = ""
								}
							}
					}
					ScrollView {
						VStack(spacing: 0) {
							ForEach(depot.branches, id: \.self) { branch in
								HStack(spacing: 5) {
									Image(systemName: branch == depot.branch ? "checkmark" : "arrow.triangle.branch").font(.system(size: 9)).foregroundStyle(branch == depot.branch ? Ink.accent : Ink.dim).frame(width: 12)
									Text(branch).font(.system(size: 12, weight: branch == depot.branch ? .semibold : .regular)).lineLimit(1).truncationMode(.middle)
									Spacer(minLength: 2)
									Act(name: "plus.forwardslash.minus", tip: "Compare open files against \(branch)") { depot.compare(branch) }
									if branch != depot.branch {
										Act(name: "arrow.triangle.merge", tip: "Merge \(branch) into \(depot.branch)") { depot.git(["merge", "--no-edit", branch], "") }
										Act(name: "arrow.right.circle", tip: "Switch to \(branch)") { depot.git(["switch", branch], "") }
										Act(name: "trash", tip: "Delete \(branch), asks first", danger: true) { depot.git(["branch", "-d", branch], "delete branch " + branch) }
									}
								}
								.padding(.horizontal, 4).padding(.vertical, 2)
								.background(RoundedRectangle(cornerRadius: Ink.row).fill(over == "b:" + branch ? Ink.hover : Color.clear))
								.contentShape(Rectangle())
								.onHover { over = $0 ? "b:" + branch : "" }
								.onTapGesture(count: 2) { if branch != depot.branch { depot.git(["switch", branch], "") } }
								.tip(branch == depot.branch ? branch + " is checked out" : "Double click switches to " + branch)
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
				.padding(10).frame(width: 290)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 3) {
					head("History")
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
									held = opened.isEmpty ? [] : String(decoding: git(model.top, ["show", "--name-status", "--format=", commit.id]).out, as: UTF8.self).split(separator: "\n").map(String.init)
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
											model.review(model.top + "/" + (parts.last ?? ""), "")
											model.gitOpen = false
										}
										.tip("Open " + (parts.last ?? "") + " compared against the commit before " + commit.id)
									}
								}
							}
						}
					}
					.scrollIndicators(.never)
				}
				.padding(10).frame(maxWidth: .infinity)
			}
			Rectangle().fill(Ink.line).frame(height: 1)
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
			.font(.system(size: 11)).padding(.horizontal, 14).padding(.vertical, 6)
		}
		.foregroundStyle(Ink.fg)
		.frame(width: 1000, height: 580)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: Ink.float))
		.overlay(RoundedRectangle(cornerRadius: Ink.float).strokeBorder(Ink.line, lineWidth: 1))
		.shadow(color: .black.opacity(0.45), radius: 28, y: 10)
	}
}

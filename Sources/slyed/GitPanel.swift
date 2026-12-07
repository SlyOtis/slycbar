import AppKit
import SwiftUI

struct GitPanel: View {
	@ObservedObject var model: Model
	@State private var name = ""

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
	}

	func file(_ change: Change, _ staged: Bool) -> some View {
		let code = change.conflict ? "!" : staged ? change.staged : change.work == "?" ? "U" : change.work
		let tint = change.conflict ? Color(red: 1, green: 0.49, blue: 0.43) : code == "U" || code == "A" ? Color(red: 0.42, green: 0.78, blue: 0.56) : code == "D" ? Color(red: 1, green: 0.49, blue: 0.43) : Color(red: 0.92, green: 0.74, blue: 0.33)
		return HStack(spacing: 6) {
			Text(code).font(.system(size: 10, weight: .bold)).foregroundStyle(tint).frame(width: 12)
			Text((change.path as NSString).lastPathComponent).font(.system(size: 12)).lineLimit(1)
			Text((change.path as NSString).deletingLastPathComponent).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
			Spacer(minLength: 2)
			if let count = model.counts[model.top + "/" + change.path], !staged {
				Counts(added: count.0, removed: count.1)
			}
			if staged {
				Act(name: "minus", tip: "Unstage") { model.git(["restore", "--staged", "--", change.path], "") }
			} else {
				Act(name: "arrow.uturn.backward", tip: "Discard the changes in this file, asks first", danger: true) {
					model.git(change.work == "?" ? ["clean", "-f", "--", change.path] : ["restore", "--", change.path], "discard " + change.path)
				}
				Act(name: "plus", tip: change.conflict ? "Mark as resolved" : "Stage") { model.git(["add", "--", change.path], "") }
			}
		}
		.padding(.horizontal, 4).padding(.vertical, 2)
		.contentShape(Rectangle())
		.onTapGesture { model.review(model.top + "/" + change.path, "") }
	}

	var body: some View {
		let staged = model.changes.filter { $0.staged != " " && $0.staged != "?" && !$0.conflict }
		let work = model.changes.filter { $0.work != " " || $0.conflict }
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "arrow.triangle.branch").font(.system(size: 13)).foregroundStyle(Ink.accent)
				Text(model.branch.isEmpty ? "no repository" : model.branch).font(.system(size: 14, weight: .semibold))
				if !model.tracking.isEmpty {
					Text(model.tracking).font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
				if !model.state.isEmpty {
					Text(model.state).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.white).padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Color(red: 0.79, green: 0.29, blue: 0.23)))
					Pill(title: "continue", on: false) { model.git([model.state == "merging" ? "merge" : model.state == "rebasing" ? "rebase" : "cherry-pick", "--continue"], "") }
					Pill(title: "abort", on: false) { model.git([model.state == "merging" ? "merge" : model.state == "rebasing" ? "rebase" : "cherry-pick", "--abort"], "abort the " + model.state) }
				}
				Spacer(minLength: 8)
				Icon(name: "arrow.triangle.2.circlepath", tip: "Fetch from every remote and prune") { model.git(["fetch", "--all", "--prune"], "") }
				Icon(name: "arrow.down", tip: "Pull, fast forward only") { model.git(["pull", "--ff-only"], "") }
				Icon(name: "arrow.up", tip: "Push the current branch") { model.git(["push"], "") }
				Icon(name: "xmark", tip: "Close, esc") { model.gitOpen = false }
			}
			.padding(.horizontal, 14).padding(.vertical, 10)
			Rectangle().fill(Ink.line).frame(height: 1)
			HStack(alignment: .top, spacing: 0) {
				VStack(alignment: .leading, spacing: 3) {
					HStack {
						head("Staged · \(staged.count)")
						Act(name: "minus.circle", tip: "Unstage everything") { model.git(["reset", "-q"], "") }
					}
					ScrollView { VStack(spacing: 0) { ForEach(staged) { file($0, true) } } }.scrollIndicators(.never).frame(maxHeight: 130)
					HStack {
						head("Changes · \(work.count)")
						Act(name: "plus.circle", tip: "Stage everything") { model.git(["add", "-A"], "") }
					}
					ScrollView { VStack(spacing: 0) { ForEach(work) { file($0, false) } } }.scrollIndicators(.never)
					TextField("Commit message", text: $model.message, axis: .vertical).textFieldStyle(.plain).font(.system(size: 12)).lineLimit(1...4)
						.padding(7).background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
						.onSubmit { model.commit(false) }
					HStack(spacing: 6) {
						Pill(title: "commit", on: !staged.isEmpty && !model.message.isEmpty) { model.commit(false) }
						Pill(title: "amend", on: false) { model.commit(true) }
						Spacer(minLength: 0)
						Pill(title: "stash", on: false) { model.git(["stash", "push", "-u"], "") }
					}
				}
				.padding(10).frame(width: 330)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 3) {
					head("Branches")
					HStack(spacing: 6) {
						TextField("new branch", text: $name).textFieldStyle(.plain).font(.system(size: 12)).padding(5).background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
							.onSubmit {
								if !name.isEmpty {
									model.git(["switch", "-c", name], "")
									name = ""
								}
							}
					}
					ScrollView {
						VStack(spacing: 0) {
							ForEach(model.branches, id: \.self) { branch in
								HStack(spacing: 5) {
									Image(systemName: branch == model.branch ? "checkmark" : "arrow.triangle.branch").font(.system(size: 9)).foregroundStyle(branch == model.branch ? Ink.accent : Ink.dim).frame(width: 12)
									Text(branch).font(.system(size: 12, weight: branch == model.branch ? .semibold : .regular)).lineLimit(1).truncationMode(.middle)
									Spacer(minLength: 2)
									Act(name: "plus.forwardslash.minus", tip: "Compare open files against \(branch)") { model.compare(branch) }
									if branch != model.branch {
										Act(name: "arrow.triangle.merge", tip: "Merge \(branch) into \(model.branch)") { model.git(["merge", "--no-edit", branch], "") }
										Act(name: "arrow.right.circle", tip: "Switch to \(branch)") { model.git(["switch", branch], "") }
										Act(name: "trash", tip: "Delete \(branch), asks first", danger: true) { model.git(["branch", "-d", branch], "delete branch " + branch) }
									}
								}
								.padding(.horizontal, 4).padding(.vertical, 2)
							}
						}
					}
					.scrollIndicators(.never)
					head("Stashes · \(model.stashes.count)")
					ScrollView {
						VStack(spacing: 0) {
							ForEach(model.stashes, id: \.self) { entry in
								let parts = entry.components(separatedBy: "\t")
								HStack(spacing: 5) {
									Text(parts.count > 1 ? parts[1] : parts[0]).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
									Spacer(minLength: 2)
									Act(name: "arrow.down.to.line", tip: "Pop this stash") { model.git(["stash", "pop", parts[0]], "") }
									Act(name: "trash", tip: "Drop this stash, asks first", danger: true) { model.git(["stash", "drop", parts[0]], "drop " + parts[0]) }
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
							ForEach(model.commits) { commit in
								HStack(spacing: 6) {
									Text(commit.id).font(.system(size: 10, design: .monospaced)).foregroundStyle(Ink.accent)
									Text(commit.subject).font(.system(size: 12)).lineLimit(1)
									Spacer(minLength: 2)
									Text(commit.when).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
									Act(name: "sparkles", tip: "Draft a changelog item from \(commit.id)") { model.chronicle.draft(commit.id) }
									Act(name: "plus.forwardslash.minus", tip: "Compare open files against \(commit.id)") { model.compare(commit.id) }
									Act(name: "arrow.down.left.circle", tip: "Cherry-pick \(commit.id) onto \(model.branch)") { model.git(["cherry-pick", commit.id], "") }
									Act(name: "arrow.uturn.backward.circle", tip: "Revert \(commit.id) with a new commit") { model.git(["revert", "--no-edit", commit.id], "") }
								}
								.padding(.horizontal, 4).padding(.vertical, 2)
								.tip(commit.subject + " · " + commit.who)
							}
						}
					}
					.scrollIndicators(.never)
				}
				.padding(10).frame(maxWidth: .infinity)
			}
			Rectangle().fill(Ink.line).frame(height: 1)
			HStack(spacing: 8) {
				if !model.armedGit.isEmpty {
					Text("click again to " + model.armedGit).foregroundStyle(Color(red: 1, green: 0.49, blue: 0.43))
				} else {
					Text(model.said).foregroundStyle(model.failed ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.dim).lineLimit(2)
				}
				Spacer(minLength: 0)
				Text("comparing against " + model.base).foregroundStyle(Ink.dim)
				if model.base != "HEAD" {
					Pill(title: "HEAD", on: false) { model.compare("HEAD") }
				}
			}
			.font(.system(size: 11)).padding(.horizontal, 14).padding(.vertical, 6)
		}
		.foregroundStyle(Ink.fg)
		.frame(width: 1000, height: 580)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
		.overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Ink.line, lineWidth: 1))
		.shadow(color: .black.opacity(0.45), radius: 28, y: 10)
	}
}

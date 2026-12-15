import AppKit
import SwiftUI
import tray

struct RemoteSection: View {
	@ObservedObject var model: Model
	@ObservedObject var remote: Remote

	func tint(_ one: Pull) -> Color {
		one.state == "merged" ? Ink.busy : one.state == "closed" ? Ink.bad : one.draft ? Ink.dim : Ink.good
	}

	func chip(_ text: String, _ color: Color) -> some View {
		PullChip(text: text, color: color)
	}

	func stamp(_ label: String, _ at: String) -> some View {
		Text(label + " " + Remote.age(at)).font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize().tip(label + " " + Remote.full(at))
	}

	static let ago: RelativeDateTimeFormatter = {
		let ago = RelativeDateTimeFormatter()
		ago.unitsStyle = .full
		return ago
	}()

	func when(_ icon: String, _ label: String, _ at: String) -> some View {
		HStack(alignment: .top, spacing: 7) {
			Image(systemName: icon).font(.system(size: 12)).foregroundStyle(Ink.accent).padding(.top, 1)
			VStack(alignment: .leading, spacing: 1) {
				Text(label.uppercased()).font(.system(size: 9, weight: .semibold)).tracking(0.5).foregroundStyle(Ink.dim).lineLimit(1)
				Text(Remote.full(at)).font(.system(size: 11.5, weight: .medium)).monospacedDigit().lineLimit(1)
				Text(Remote.parse(at).map { Self.ago.localizedString(for: $0, relativeTo: Date()) } ?? "").font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
			}
		}
		.padding(.horizontal, 9).padding(.vertical, 6)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.tile))
		.textSelection(.enabled)
	}

	func diffs(_ one: Pull) -> some View {
		VStack(alignment: .leading, spacing: 4) {
			if remote.reading.contains(one.id), remote.filed[one.id] == nil {
				HStack(spacing: 6) {
					ProgressView().controlSize(.small)
					Text("reading the files").font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
			}
			if let files = remote.filed[one.id] {
				if files.isEmpty {
					Text("GitHub lists no changed file.").font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
				ForEach(files) { file in
					PullDiff(model: model, remote: remote, pull: one, file: file, notes: (remote.noted[one.id] ?? []).filter { $0.kind == "review_comment" && $0.path == file.path }, folded: remote.folded.contains(file.id),
						fold: { remote.folded.formSymmetricDifference([file.id]) }, open: { remote.compare(file, one) }, visit: remote.visit)
				}
			}
		}
	}

	func row(_ one: Pull) -> some View {
		let current = one.id == remote.opened
		let open = remote.expanded.contains(one.id)
		return VStack(alignment: .leading, spacing: 4) {
			HStack(alignment: .top, spacing: 8) {
				Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 10).padding(.top, 5)
				Circle().fill(one.unseen > 0 ? Ink.accent : Color.clear).frame(width: 7, height: 7).padding(.top, 5)
				VStack(alignment: .leading, spacing: 2) {
					Text(one.title).font(.system(size: 12, weight: one.unseen > 0 ? .semibold : .regular)).lineLimit(2)
						.cursor(.pointingHand).onTapGesture { remote.open(one) }
						.tip("Open the pull request here with its description, reviews, comments and diff")
					HStack(spacing: 6) {
						(Text(one.label).foregroundColor(Ink.busy).fontWeight(.medium) + Text(" · " + one.author)).lineLimit(1).truncationMode(.middle)
						stamp("opened", one.created)
						stamp("updated", one.updated)
					}
					.font(.system(size: 10.5)).foregroundStyle(Ink.dim)
				}
				Spacer(minLength: 4)
				VStack(alignment: .trailing, spacing: 3) {
					HStack(spacing: 4) {
						chip(one.draft && one.state == "open" ? "draft" : one.state, tint(one))
						if one.comments > 0 {
							Label("\(one.comments)", systemImage: "text.bubble").labelStyle(.titleAndIcon).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
						}
					}
					HStack(spacing: 4) {
						if one.unseen > 0 {
							chip("\(one.unseen) new", Ink.accent)
						}
						Counts(added: one.additions, removed: one.deletions)
					}
				}
			}
			if open {
				diffs(one).padding(.leading, 18)
			}
		}
		.padding(.horizontal, 8).padding(.vertical, 5)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(ZStack { RoundedRectangle(cornerRadius: Ink.row).fill(Ink.slab.opacity(0.82)); RoundedRectangle(cornerRadius: Ink.row).fill(current ? Ink.accent.opacity(0.2) : Color.clear) })
		.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(current ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture { remote.expand(one) }
		.tip(one.url + (open ? ", click to fold the diff" : ", click to read the diff"))
	}

	func list(_ shown: [Pull], _ width: CGFloat) -> some View {
		ScrollView {
			LazyVStack(alignment: .leading, spacing: 4) {
				if shown.isEmpty {
					Text(remote.items.isEmpty ? "No pull request read yet. slybar pulls fetch reads the pull requests of the gh login, Slyed runs it on the interval GitHub asks for." : "Nothing matches.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading)
				}
				ForEach(shown) { row($0) }
			}
			.padding(.trailing, 6)
			.background(Thin())
		}
		.scrollIndicators(.visible)
		.frame(width: width)
	}

	func reviewers() -> [(String, String)] {
		var latest: [String: String] = [:]
		for note in remote.notes where note.kind == "review" && !note.state.isEmpty && note.state != "PENDING" && (note.state != "COMMENTED" || latest[note.author] == nil) {
			latest[note.author] = note.state
		}
		return latest.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
	}

	func people(_ icon: String, _ names: [String], _ tip: String) -> some View {
		HStack(spacing: 4) {
			Image(systemName: icon).font(.system(size: 10)).foregroundStyle(Ink.dim)
			Text(names.joined(separator: ", ")).font(.system(size: 10.5)).foregroundStyle(Ink.fg).lineLimit(2)
		}
		.tip(tip)
	}

	func checks(_ one: Pull) -> some View {
		let all = remote.info.checks
		let failed = all.filter { ["failure", "timed_out", "cancelled", "action_required"].contains($0.count > 1 ? $0[1] : "") }
		let waiting = all.filter { ["queued", "in_progress", "pending", "waiting", "requested"].contains($0.count > 1 ? $0[1] : "") }
		return VStack(alignment: .leading, spacing: 3) {
			HStack(spacing: 6) {
				Image(systemName: failed.isEmpty ? waiting.isEmpty ? "checkmark.circle" : "clock" : "xmark.circle").font(.system(size: 10)).foregroundStyle(failed.isEmpty ? waiting.isEmpty ? Ink.good : Ink.warn : Ink.bad)
				Text("\(all.count) checks, \(failed.count) failed, \(waiting.count) running").font(.system(size: 10.5)).foregroundStyle(Ink.dim)
			}
			LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 4, alignment: .leading)], alignment: .leading, spacing: 4) {
				ForEach(Array(all.enumerated()), id: \.offset) { _, check in
					let state = check.count > 1 ? check[1] : ""
					PullChip(text: check[0], color: state == "success" ? Ink.good : failed.contains(check) ? Ink.bad : waiting.contains(check) ? Ink.warn : Ink.dim)
						.cursor(.pointingHand).onTapGesture { if check.count > 2, !check[2].isEmpty { remote.visit(check[2]) } }
						.tip(check[0] + ": " + (state.isEmpty ? "no result" : state.replacingOccurrences(of: "_", with: " ")))
				}
			}
		}
	}

	func actions(_ one: Pull) -> some View {
		let id = String(one.id)
		let open = one.state == "open"
		return HStack(spacing: 2) {
			Icon(name: "checklist", tip: "Review it like a change: every file's hunks inline or side by side, comments under their lines, approve or request changes from the dialog") { remote.review(one, "") }
			Icon(name: "sparkles", tip: "Claude reads the pull request, its conversation and its patches and writes a review into a comment you edit before it is sent; nothing goes to GitHub until you press comment") { remote.ask(one) }
			Rectangle().fill(Ink.line).frame(width: 1, height: 14).padding(.horizontal, 3)
			Icon(name: "text.bubble", tip: "Comment on the pull request, sent to GitHub as the gh login") { remote.start("top", ["pulls", "comment", id], "comment") }
			if open {
				Icon(name: "bubble.left.and.text.bubble.right", tip: "Comment as a review, neither approving nor requesting changes") { remote.start("top", ["pulls", "review", id, "comment"], "review") }
				if one.draft {
					Icon(name: "checkmark.seal", tip: "Mark the draft ready for review on GitHub") { remote.act(one, "ready") }
				}
				Icon(name: "arrow.triangle.merge", tip: "Merge it on GitHub with a method the repository allows, after a confirm") { remote.act(one, "merge") }
				Icon(name: "xmark.circle", tip: "Close it on GitHub without merging, after a confirm") { remote.act(one, "close") }
				Spacer(minLength: 6)
				Verdict(accept: false, on: false, tip: "Request changes with the text, sent to GitHub as a review") { remote.start("top", ["pulls", "review", id, "request-changes"], "request changes") }
					.padding(.trailing, 6)
				Verdict(accept: true, on: false, tip: "Approve the pull request with an optional text, sent to GitHub as a review") { remote.start("top", ["pulls", "review", id, "approve"], "approve", blank: true) }
			} else if one.state == "closed" {
				Icon(name: "arrow.uturn.backward.circle", tip: "Reopen it on GitHub") { remote.act(one, "reopen") }
			}
		}
	}

	func files(_ one: Pull) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			if remote.reading.contains(one.id), remote.filed[one.id] == nil {
				HStack(spacing: 6) {
					ProgressView().controlSize(.small)
					Text("reading the files").font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
			}
			if let files = remote.filed[one.id] {
				if files.isEmpty {
					Text("GitHub lists no changed file.").font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
				ForEach(Array(files.enumerated()), id: \.element.id) { at, file in
					let notes = (remote.noted[one.id] ?? []).filter { $0.kind == "review_comment" && $0.path == file.path }
					HStack(spacing: 5) {
						Image(systemName: file.status == "added" ? "plus.circle" : file.status == "removed" ? "minus.circle" : file.status == "renamed" ? "arrow.right.circle" : "circle.dashed").font(.system(size: 10)).foregroundStyle(PullDiff.tint(file.status))
						Text("\(at + 1)").monospacedDigit().foregroundStyle(Ink.dim)
						Text((file.path as NSString).lastPathComponent).foregroundStyle(Ink.fg).lineLimit(1).truncationMode(.middle)
						Text((file.path as NSString).deletingLastPathComponent).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
						Spacer(minLength: 2)
						if !notes.isEmpty {
							Label("\(notes.count)", systemImage: "text.bubble").labelStyle(.titleAndIcon).font(.system(size: 10)).foregroundStyle(Ink.accent)
						}
						Counts(added: file.additions, removed: file.deletions)
					}
					.font(.system(size: 11))
					.padding(.horizontal, 4).padding(.vertical, 2)
					.contentShape(Rectangle())
					.cursor(.pointingHand).onTapGesture { remote.review(one, file.path) }
					.tip(file.path + (file.previous.isEmpty ? "" : ", renamed from " + file.previous) + "; click reviews the pull request from this file")
					.contextMenu {
						Button("Review From This File") { remote.review(one, file.path) }
						Button("Compare the Whole File") { remote.compare(file, one) }
						Button("Copy Path") { copy(file.path) }
					}
				}
			}
		}
	}

	func detail(_ one: Pull) -> some View {
		let reviews = reviewers()
		return ScrollView {
			VStack(alignment: .leading, spacing: 8) {
				Text(one.title).font(.system(size: 13, weight: .semibold)).textSelection(.enabled).cursor(.iBeam)
				HStack(spacing: 6) {
					chip(one.draft && one.state == "open" ? "draft" : one.state, tint(one))
					if one.state == "open", !remote.info.mergeState.isEmpty {
						chip(remote.info.mergeState.replacingOccurrences(of: "_", with: " "), remote.info.mergeState == "clean" ? Ink.good : remote.info.mergeState == "dirty" || remote.info.mergeState == "blocked" ? Ink.bad : Ink.warn)
							.tip("Mergeable state: clean can merge, blocked waits on a review or a check, behind and unstable need the branch or the checks, dirty has conflicts")
					}
					Text([one.label, one.author].joined(separator: " · ")).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
					Counts(added: one.additions, removed: one.deletions)
					Text("\(one.files) files").font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
					Spacer(minLength: 0)
					Act(name: "safari", tip: "Open the pull request on GitHub in Slyb, return") { remote.visit(one.url) }
				}
				LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
					when("calendar.badge.plus", "opened by " + one.author, one.created)
					when("clock.arrow.circlepath", "updated", one.updated)
					if !remote.info.mergedAt.isEmpty {
						when("arrow.triangle.merge", "merged" + (remote.info.mergedBy.isEmpty ? "" : " by " + remote.info.mergedBy), remote.info.mergedAt)
					} else if !remote.info.closedAt.isEmpty {
						when("xmark.circle", "closed", remote.info.closedAt)
					}
				}
				HStack(spacing: 5) {
					Image(systemName: "arrow.triangle.branch").font(.system(size: 10)).foregroundStyle(Ink.dim)
					Text(one.head).font(.system(size: 10.5, design: .monospaced)).lineLimit(1).truncationMode(.middle)
					Image(systemName: "arrow.right").font(.system(size: 9)).foregroundStyle(Ink.dim)
					Text(one.base).font(.system(size: 10.5, design: .monospaced)).lineLimit(1)
				}
				.foregroundStyle(Ink.fg).textSelection(.enabled)
				if !remote.info.labels.isEmpty {
					LazyVGrid(columns: [GridItem(.adaptive(minimum: 60), spacing: 4, alignment: .leading)], alignment: .leading, spacing: 4) {
						ForEach(remote.info.labels, id: \.self) { chip($0, Ink.info) }
					}
				}
				if !remote.info.assignees.isEmpty {
					people("person", remote.info.assignees, "Assigned to")
				}
				if !remote.info.requested.isEmpty {
					people("person.badge.clock", remote.info.requested, "Review requested from")
				}
				if !reviews.isEmpty {
					LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 4, alignment: .leading)], alignment: .leading, spacing: 4) {
						ForEach(reviews, id: \.0) { who, state in
							chip(who + " " + state.lowercased().replacingOccurrences(of: "_", with: " "), state == "APPROVED" ? Ink.good : state == "CHANGES_REQUESTED" ? Ink.bad : Ink.dim)
								.tip("The latest review of " + who)
						}
					}
				}
				if !remote.info.checks.isEmpty {
					checks(one)
				}
				actions(one)
				if remote.spot == "top" {
					PullComposer(remote: remote, one: one)
				}
				Rectangle().fill(Ink.line).frame(height: 1)
				if remote.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
					Text("No description.").font(.system(size: 11)).foregroundStyle(Ink.dim)
				} else {
					PullMarkdown(text: remote.body, visit: remote.visit)
				}
				Text("Files").font(.system(size: 11, weight: .semibold))
				files(one)
				Text("Conversation").font(.system(size: 11, weight: .semibold))
				if remote.notes.isEmpty {
					Text("No review, comment or review comment.").font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
				ForEach(remote.notes) { note in
					PullComment(model: model, note: note, visit: remote.visit, reply: note.kind == "review_comment" ? { remote.start("reply:" + note.remote, ["pulls", "reply", String(one.id), note.replyTo.isEmpty ? note.remote : note.replyTo], "reply") } : nil)
					if remote.spot == "reply:" + note.remote {
						PullComposer(remote: remote, one: one)
					}
				}
				if remote.spot.isEmpty || remote.spot == "bottom" {
					PullComposer(remote: remote, one: one, standing: true).padding(.top, 4)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(.trailing, 6)
			.background(Thin())
		}
		.scrollIndicators(.visible)
	}

	var body: some View {
		let shown = remote.shown
		let one = remote.current
		GeometryReader { area in
			let share = CGFloat(model.splits["split.remote.side"] ?? 0.45)
			let room = max(area.size.width - 6, 1)
			HStack(alignment: .top, spacing: 0) {
				list(shown, one == nil ? area.size.width : room * share).frame(maxHeight: .infinity, alignment: .top)
				if let one {
					Splitter(model: model, key: "split.remote.side", total: room, usual: 0.45)
					detail(one).frame(width: room * (1 - share)).frame(maxHeight: .infinity, alignment: .top)
				}
			}
			.frame(width: area.size.width, height: area.size.height, alignment: .topLeading)
		}
		.modifier(Screen(model: model))
	}
}

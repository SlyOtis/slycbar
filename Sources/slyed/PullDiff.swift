import AppKit
import SwiftUI

struct PullDiff: View {
	let model: Model
	let remote: Remote
	let pull: Pull
	let file: PullFile
	let notes: [PullNote]
	let folded: Bool
	let fold: () -> Void
	let open: () -> Void
	let visit: (String) -> Void
	static let cap = 400

	static func tint(_ status: String) -> Color {
		status == "added" ? Ink.good : status == "removed" ? Ink.bad : status == "renamed" ? Ink.info : Ink.dim
	}

	func anchored(_ row: PullRow) -> [PullNote] {
		notes.filter { note in
			note.line > 0 && (note.side == "LEFT" ? row.t != "+" && row.a == note.line : row.t != "-" && row.b == note.line)
		}
	}

	func spot(_ row: PullRow) -> String {
		"line:\(file.id):\(row.id)"
	}

	func line(_ row: PullRow) -> some View {
		Hover { over in
			self.cells(row)
				.overlay(alignment: .leading) {
					if over, row.t != "-" ? row.b > 0 : row.a > 0 {
						Act(name: "plus.bubble", tip: "Comment on this line: sent to GitHub as a review comment on this pull request") {
							remote.start(spot(row), ["pulls", "line", String(pull.id), file.path, String(row.t == "-" ? row.a : row.b), row.t == "-" ? "LEFT" : "RIGHT"], "comment")
						}
					}
				}
		}
	}

	func cells(_ row: PullRow) -> some View {
		HStack(alignment: .firstTextBaseline, spacing: 6) {
			Text(row.a > 0 ? "\(row.a)" : "").frame(width: 34, alignment: .trailing)
			Text(row.b > 0 ? "\(row.b)" : "").frame(width: 34, alignment: .trailing)
			Text(row.t).frame(width: 8)
			Text(row.s.isEmpty ? " " : row.s).frame(maxWidth: .infinity, alignment: .leading)
		}
		.font(.system(size: 11, design: .monospaced)).monospacedDigit()
		.foregroundStyle(row.t == " " ? Ink.dim : Ink.fg)
		.padding(.horizontal, 6)
		.background(row.t == "+" ? Ink.good.opacity(0.14) : row.t == "-" ? Ink.bad.opacity(0.14) : Color.clear)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			HStack(spacing: 6) {
				Image(systemName: folded ? "chevron.right" : "chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 10)
					.contentShape(Rectangle()).cursor(.pointingHand).onTapGesture { fold() }
					.tip(folded ? "Show the hunks of this file" : "Fold the hunks of this file")
				PullChip(text: file.status, color: PullDiff.tint(file.status))
				Text(file.path).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.head)
					.cursor(.pointingHand).onTapGesture { open() }
					.tip("Open this file's diff on its own, base against head" + (file.previous.isEmpty ? "" : ", renamed from " + file.previous))
				Spacer(minLength: 4)
				if !notes.isEmpty {
					Label("\(notes.count)", systemImage: "text.bubble").labelStyle(.titleAndIcon).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.accent)
				}
				Counts(added: file.additions, removed: file.deletions)
				Act(name: "checklist", tip: "Review the pull request from this file, inline or side by side") { remote.review(pull, file.path) }
				Act(name: "arrow.up.forward.square", tip: "Open this file's diff on its own, base against head") { open() }
			}
			.padding(.horizontal, 6).padding(.vertical, 3)
			if !folded {
				if file.hunks.isEmpty {
					Text("No textual diff: the file is binary, too large or only moved.").font(.system(size: 10.5)).foregroundStyle(Ink.dim).padding(.horizontal, 22).padding(.bottom, 4)
				}
				ForEach(file.hunks) { hunk in
					Text(hunk.head).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Ink.info).lineLimit(1).padding(.horizontal, 6).padding(.vertical, 1)
						.frame(maxWidth: .infinity, alignment: .leading).background(Ink.well)
					ForEach(hunk.rows.prefix(PullDiff.cap)) { row in
						line(row)
						ForEach(anchored(row)) { note in
							PullComment(model: model, note: note, visit: visit, lead: false, reply: { remote.start("reply:" + note.remote, ["pulls", "reply", String(pull.id), note.replyTo.isEmpty ? note.remote : note.replyTo], "reply") }).padding(.leading, 82).padding(.trailing, 6).padding(.vertical, 2)
							if remote.spot == "reply:" + note.remote {
								PullComposer(remote: remote, one: pull).padding(.leading, 82).padding(.trailing, 6).padding(.vertical, 2)
							}
						}
						if remote.spot == spot(row) {
							PullComposer(remote: remote, one: pull).padding(.leading, 82).padding(.trailing, 6).padding(.vertical, 2)
						}
					}
					if hunk.rows.count > PullDiff.cap {
						Text("\(hunk.rows.count - PullDiff.cap) more lines, open the file to read them").font(.system(size: 10.5)).foregroundStyle(Ink.dim).padding(.horizontal, 6)
					}
				}
			}
		}
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.tile))
		.clipShape(RoundedRectangle(cornerRadius: Ink.row))
		.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.line, lineWidth: 1))
	}
}

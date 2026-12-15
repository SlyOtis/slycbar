import AppKit
import SwiftUI

struct PullChip: View {
	let text: String
	let color: Color

	var body: some View {
		Text(text).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(color).padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(color.opacity(0.16))).lineLimit(1).fixedSize()
	}
}

struct PullComment: View {
	let model: Model
	let note: PullNote
	let visit: (String) -> Void
	var lead = true
	var reply: (() -> Void)?

	var body: some View {
		VStack(alignment: .leading, spacing: 2) {
			HStack(alignment: .firstTextBaseline, spacing: 6) {
				Image(systemName: note.kind == "review" ? "checkmark.bubble" : "text.bubble").font(.system(size: 10)).foregroundStyle(Ink.accent)
				Text(note.author).font(.system(size: 11, weight: .semibold)).lineLimit(1)
				if lead {
					Text(Remote.kinds[note.kind] ?? note.kind).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1)
				}
				if !note.state.isEmpty {
					PullChip(text: note.state.lowercased().replacingOccurrences(of: "_", with: " "), color: note.state == "APPROVED" ? Ink.good : note.state == "CHANGES_REQUESTED" ? Ink.bad : Ink.dim)
				}
				Spacer(minLength: 4)
				if note.unseen {
					PullChip(text: "new", color: Ink.accent)
				}
				Text(Remote.full(note.created) + " · " + Remote.age(note.created)).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize().tip(Remote.full(note.created))
				if let reply {
					Act(name: "arrowshape.turn.up.left", tip: "Reply in this thread, sent to GitHub as the gh login") { reply() }
				}
				if !note.url.isEmpty {
					Act(name: "safari", tip: "Open this on GitHub in Slyb, return") { visit(note.url) }
				}
			}
			if !note.path.isEmpty, lead {
				Text(note.path + (note.line > 0 ? ":\(note.line)" : "")).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head).textSelection(.enabled).cursor(.iBeam)
			}
			if !note.body.isEmpty {
				PullMarkdown(text: note.body, visit: visit)
			}
		}
		.padding(6)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(note.unseen ? Ink.accent.opacity(0.12) : Ink.tile))
	}
}

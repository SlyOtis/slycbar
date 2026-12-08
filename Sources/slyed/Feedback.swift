import AppKit
import SwiftUI

struct Feedback: View {
	@ObservedObject var model: Model

	var body: some View {
		if model.reviewing || model.sheeted || model.noting || model.questioning {
			card
		}
	}

	var card: some View {
		let hunk = model.reviewing ? model.hunks[model.hunk] : nil
		let step = hunk.map { model.steps[$0.change] }
		let asked = model.questioning ? model.questions[model.question] : nil
		return VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 7) {
				if let hunk, let step {
					Image(systemName: hunk.mark).font(.system(size: 12)).foregroundStyle(hunk.tint)
					Text(hunk.label).font(.system(size: 13, weight: .bold)).monospacedDigit()
					Text("\(model.hunk + 1) of \(model.hunks.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
					Text(step.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
					Text(model.short(step.path) + ":\(hunk.line)" + (hunk.end > hunk.line ? "-\(hunk.end)" : "")).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
						.textSelection(.enabled).cursor(.iBeam)
					Spacer(minLength: 6)
					Counts(added: step.added, removed: step.removed)
					Text(model.phase + (model.round > 1 ? " · round \(model.round)" : "") + " · \(model.decided)/\(model.aimed)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim)
						.padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Ink.hover))
						.contentShape(Capsule())
						.contextMenu {
							Button("Decline All") { model.judgeAll(model.plan, "rejected") }
							Button("Approve All") { model.judgeAll(model.plan, "accepted") }
						}
						.tip("Right click to decline or approve every open hunk; ⇧⌘↩ or ⇧⌃↩ approves all, ⇧⌥↩ declines all")
				} else if let asked {
					Image(systemName: asked.mark).font(.system(size: 12)).foregroundStyle(asked.tint)
					Text(asked.label).font(.system(size: 13, weight: .bold)).monospacedDigit()
					Text("\(model.question + 1) of \(model.questions.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
					Text(asked.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
					Text([asked.kind == "session" ? "" : "#" + asked.task, asked.kind, asked.domain].filter { $0 != "#" && !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
					Spacer(minLength: 6)
					Text("\(model.decided)/\(model.aimed)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim)
						.padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Ink.hover))
				} else {
					Image(systemName: "sparkles").font(.system(size: 12)).foregroundStyle(Ink.accent)
					Text(model.comparing.isEmpty ? (model.file as NSString).lastPathComponent : model.comparing).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
					Text(model.short(model.file)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
					Spacer(minLength: 6)
					if model.sheeted, !model.region.isEmpty {
						Text(model.region).font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim)
							.padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Ink.hover))
					}
					if !model.sheeted {
						Icon(name: "xmark", tip: "Close") { model.noting = false }
					}
				}
			}
			if let asked {
				ScrollView {
					Markdown(text: asked.text, base: model.folder).frame(maxWidth: .infinity, alignment: .leading)
				}
				.scrollIndicators(.never)
				.frame(maxHeight: 120)
				.fixedSize(horizontal: false, vertical: true)
			}
			if let hunk, !hunk.why.isEmpty {
				HStack(alignment: .firstTextBaseline, spacing: 6) {
					Image(systemName: "sparkles").font(.system(size: 10)).foregroundStyle(Ink.accent)
					Markdown(text: hunk.why, base: model.folder)
				}
			}
			if let step, !step.notes.isEmpty || !model.remarks.isEmpty {
				ScrollView {
					VStack(alignment: .leading, spacing: 4) {
						ForEach(step.notes) { Remark(note: $0, base: model.folder) }
						ForEach(model.remarks) { Remark(note: $0, base: model.folder) }
					}
					.frame(maxWidth: .infinity, alignment: .leading)
				}
				.scrollIndicators(.never)
				.frame(maxHeight: 120)
				.fixedSize(horizontal: false, vertical: true)
			}
			VStack(spacing: 4) {
				Draft(pulse: model.pulse, hint: asked != nil ? "Answer \(asked?.label ?? ""), it is written with slybar tasks answer" : hunk != nil ? "Comment on \(hunk?.label ?? ""), it goes with accept or reject" : model.sheeted ? "Ask Claude Code about the selected lines, or this change when nothing is selected" : "Ask Claude Code about the selected lines, or tell it what to change there", deep: model.deep)
				HStack(spacing: 2) {
					if model.sheeted || asked != nil {
						Icon(name: "chevron.up", tip: "Previous change, ⌥↑") { model.walk(false) }
						Icon(name: "chevron.down", tip: "Next change, ⌥↓") { model.walk(true) }
					}
					if asked == nil {
						Marked(pulse: model.pulse, model: model, aim: hunk != nil ? "" : model.sheeted ? "the change in focus" : "the line under the cursor").padding(.leading, 8)
					}
					Spacer(minLength: 6)
					if let asked {
						Verdict(accept: false, on: asked.status == "skipped", tip: "Skip \(asked.label), it stays open on the task, ⌥↩") { model.judge(model.question, "rejected") }
							.padding(.trailing, 6)
						Verdict(accept: true, on: asked.status == "answered", tip: "Answer \(asked.label) with the text in the field, ⌘↩") { model.judge(model.question, "accepted") }
					} else if let hunk {
						Verdict(accept: false, on: false, tip: "Ask Claude Code about the selected lines, or this change, with the text in the field", symbol: "questionmark") {
							model.inquire(model.pulse.draft)
							model.pulse.draft = ""
						}
						.padding(.trailing, 6)
						Verdict(accept: false, on: hunk.status == "rejected", tip: "Reject \(hunk.label) with the comment, ⌥↩") { model.judge(model.hunk, "rejected") }
							.padding(.trailing, 6)
						Verdict(accept: true, on: hunk.status == "accepted", tip: "Accept \(hunk.label) with or without the comment, ⌘↩") { model.judge(model.hunk, "accepted") }
					} else {
						if !model.sheeted {
							Icon(name: "pencil.line", tip: "Send as an instruction to change the selected lines") {
								model.comment(model.pulse.draft)
								model.pulse.draft = ""
							}
						}
						Verdict(accept: false, on: false, tip: "Send the question with the selected lines and their git history, ⌘↩", symbol: "questionmark") {
							model.inquire(model.pulse.draft)
							model.pulse.draft = ""
						}
					}
				}
			}
			.modifier(Composer(deep: model.deep))
		}
		.modifier(Glass(model: model))
	}
}

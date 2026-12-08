import AppKit
import SwiftUI
import tray

struct QuestionsPanel: View {
	@ObservedObject var model: Model
	@ObservedObject var pulse: Pulse
	let window: CGSize

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
	}

	func chip(_ text: String, _ icon: String) -> some View {
		Label(text, systemImage: icon).labelStyle(.titleAndIcon).font(.system(size: 11)).foregroundStyle(Ink.accent).lineLimit(1).truncationMode(.tail)
			.padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Ink.accent.opacity(0.16)))
	}

	func line(_ asked: Question) -> some View {
		HStack(spacing: 6) {
			if asked.status != "pending" {
				Image(systemName: asked.mark).foregroundStyle(asked.tint)
			}
			Text(asked.label).fontWeight(.semibold).monospacedDigit().layoutPriority(1)
			if !asked.project.isEmpty {
				chip(asked.project, "folder")
			}
			if !asked.session.isEmpty {
				chip(model.named(asked.session), "bubble.left")
			}
			if !asked.agent.isEmpty {
				chip(asked.agent, "person")
			}
			if asked.kind != "session" {
				chip(asked.task, "number")
			}
			Spacer(minLength: 4)
			Text(asked.when).foregroundStyle(Ink.dim).layoutPriority(1)
		}
		.font(.system(size: 11)).lineLimit(1)
		.tip([asked.project.isEmpty ? "" : "project " + asked.project, asked.session.isEmpty ? "" : "session " + model.named(asked.session), asked.agent.isEmpty ? "" : "agent " + asked.agent, asked.kind == "session" ? "" : "task #" + asked.task, "asked " + asked.when].filter { !$0.isEmpty }.joined(separator: " · "))
	}

	func choose(_ done: Bool) {
		model.settled = done
		if let first = model.listed.first {
			model.visit(first.id)
		}
	}

	var list: some View {
		let open = model.questions.filter { $0.status == "pending" }.count
		return VStack(alignment: .leading, spacing: 8) {
			HStack(spacing: 6) {
				Pill(title: "Open \(open)", on: !model.settled) { choose(false) }.tip("The questions that wait for an answer")
				Pill(title: "Answered \(model.questions.count - open)", on: model.settled) { choose(true) }.tip("The answered and the skipped questions")
				Spacer(minLength: 0)
			}
			ScrollViewReader { proxy in
				ScrollView {
					VStack(alignment: .leading, spacing: 4) {
						if model.listed.isEmpty {
							Text(model.settled ? "Nothing is answered or skipped yet." : "No open questions.").font(.system(size: 12)).foregroundStyle(Ink.dim)
						}
						ForEach(model.listed) { asked in
							let current = asked.id == model.question
							VStack(alignment: .leading, spacing: 3) {
								line(asked)
								Text(Markdown(text: "", base: "").inline(asked.text)).font(.system(size: 12)).foregroundStyle(current ? Ink.fg : Ink.dim).lineLimit(2)
							}
							.padding(.horizontal, 8).padding(.vertical, 6)
							.frame(maxWidth: .infinity, alignment: .leading)
							.background(RoundedRectangle(cornerRadius: Ink.row).fill(current ? Ink.hover : Color.clear))
							.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(current ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
							.contentShape(Rectangle())
							.cursor(.pointingHand).onTapGesture { model.visit(asked.id) }
							.id(asked.id)
						}
					}
					.background(Thin())
				}
				.scrollIndicators(.visible)
				.onChange(of: model.question) { _, at in
					withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(at, anchor: .center) }
				}
			}
		}
		.padding(10)
	}

	func option(_ at: Int, _ text: String) -> some View {
		HStack(alignment: .top, spacing: 8) {
			Text("\(at + 1)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).frame(minWidth: 10, alignment: .trailing)
			Mentioned(model: model, text: text, base: model.folder)
			Icon(name: "text.insert", tip: "Put this in the answer field to edit it before sending; nothing is sent") {
				pulse.draft = text
				pulse.focus += 1
			}
		}
		.padding(.horizontal, 8).padding(.vertical, 5)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(pulse.draft == text ? Ink.hover : Ink.tile))
		.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(pulse.draft == text ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
	}

	func reading(_ asked: Question) -> some View {
		let reachable = model.tick.agents.contains { $0.sid == asked.session || $0.name == asked.session }
		return VStack(alignment: .leading, spacing: 10) {
			line(asked)
			if asked.kind != "session" {
				Text(asked.title).font(.system(size: 12)).foregroundStyle(Ink.dim).lineLimit(2)
			}
			Mentioned(model: model, text: asked.text, base: model.folder, size: 13)
			if !asked.why.isEmpty {
				head("Why it was asked")
				Mentioned(model: model, text: asked.why, base: model.folder, dim: true)
			}
			if asked.status != "answered", !asked.picks.isEmpty {
				HStack(spacing: 6) {
					ForEach(asked.picks, id: \.self) { pick in
						Button(pick) { model.respond(asked.id, pick) }.buttonStyle(.bordered).controlSize(.small).cursor(.pointingHand)
					}
				}
			}
			if asked.status == "answered" {
				head("Answer")
				Mentioned(model: model, text: asked.answer, base: model.folder)
			} else {
				if !asked.options.isEmpty {
					head("Suggested")
					if !asked.summary.isEmpty {
						Mentioned(model: model, text: asked.summary, base: model.folder, dim: true)
					}
					ForEach(Array(asked.options.enumerated()), id: \.offset) { at, text in option(at, text) }
				}
				if !asked.unchecked.isEmpty {
					head("Not checked")
					ForEach(asked.unchecked, id: \.self) { text in
						HStack(alignment: .top, spacing: 8) {
							Text("•").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(minWidth: 10, alignment: .trailing)
							Mentioned(model: model, text: text, base: model.folder)
						}
					}
					Pill(title: "Go verify", on: false) { model.verify(asked.id) }
						.disabled(!reachable).opacity(reachable ? 1 : 0.4)
						.tip(reachable ? "Hand this list back to " + model.named(asked.session) + " to check, as a new question; what you typed in the answer field goes with it as the instruction" : "No running session holds this question, so there is nobody to check it")
				}
			}
		}
		.padding(10).frame(maxWidth: .infinity, alignment: .leading)
	}

	func answering(_ asked: Question) -> some View {
		VStack(spacing: 8) {
			Draft(pulse: pulse, hint: "Your answer to " + asked.label + ", it is written with slybar tasks answer", deep: 0)
				.frame(minHeight: 56, alignment: .topLeading)
				.padding(.horizontal, 4).padding(.bottom, 4)
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
			HStack(spacing: 6) {
				Spacer(minLength: 6)
				Verdict(accept: false, on: asked.status == "skipped", tip: (asked.status == "skipped" ? "Reopen " : "Skip ") + asked.label + ", it stays open on the task, ⌥↩") { model.judge(asked.id, "rejected") }
				Verdict(accept: true, on: false, tip: "Answer " + asked.label + " with the text in the field, ⌘↩") { model.judge(asked.id, "accepted") }
			}
		}
		.padding(10)
	}

	var detail: some View {
		let asked = model.listed.first { $0.id == model.question }
		return VStack(spacing: 0) {
			ScrollView {
				if let asked {
					reading(asked)
				} else {
					Text("Pick a question.").font(.system(size: 12)).foregroundStyle(Ink.dim).padding(10).frame(maxWidth: .infinity, alignment: .leading)
				}
			}
			.scrollIndicators(.visible)
			.frame(maxHeight: .infinity)
			if let asked, asked.status != "answered" {
				Rectangle().fill(Ink.line).frame(height: 1)
				answering(asked)
			}
		}
	}

	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "questionmark.bubble").font(.system(size: 12)).foregroundStyle(Ink.accent)
				Text("Questions").font(.system(size: 13, weight: .semibold))
				Text((model.folder as NSString).lastPathComponent).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
				Spacer(minLength: 8)
				Icon(name: "xmark", tip: "Close, esc") { model.screen = "" }
			}
			.padding(.horizontal, 14).padding(.vertical, 10)
			Rectangle().fill(Ink.line).frame(height: 1)
			GeometryReader { box in
				HStack(spacing: 0) {
					detail.frame(width: box.size.width * 0.62)
					Rectangle().fill(Ink.line).frame(width: 1)
					list.frame(width: box.size.width * 0.38 - 1)
				}
			}
			.frame(height: min(max(window.height * 0.72, 380), 760))
		}
		.modifier(Dialog(model: model, window: window, share: 0.72, least: 640, most: 1060))
		.onAppear { pulse.focus += 1 }
		.onChange(of: model.question) { _, _ in pulse.focus += 1 }
	}
}

import AppKit
import SwiftUI
import tray

struct QuestionsPanel: View {
	@ObservedObject var model: Model
	@ObservedObject var pulse: Pulse
	let window: CGSize
	@State private var unfolded: Set<String> = []

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
	}

	func crumb(_ text: String) -> some View {
		HStack(spacing: 4) {
			Image(systemName: "chevron.right").font(.system(size: 7, weight: .semibold)).foregroundStyle(Ink.dim)
			Text(text).foregroundStyle(Ink.accent).lineLimit(1).truncationMode(.middle)
		}
	}

	func line(_ asked: Question) -> some View {
		HStack(spacing: 4) {
			if asked.status != "pending" {
				Image(systemName: asked.mark).foregroundStyle(asked.tint)
			}
			Text(asked.label).fontWeight(.semibold).monospacedDigit().layoutPriority(1)
			if !asked.project.isEmpty {
				crumb(asked.project)
			}
			if !asked.session.isEmpty {
				crumb(model.named(asked.session))
			}
			if !asked.agent.isEmpty {
				crumb(asked.agent)
			}
			if asked.kind != "session" {
				crumb("#" + asked.task)
			}
			Spacer(minLength: 4)
			Text(asked.when).foregroundStyle(Ink.dim).layoutPriority(1)
		}
		.font(.system(size: 11)).lineLimit(1)
		.tip([asked.project.isEmpty ? "" : "project " + asked.project, asked.session.isEmpty ? "" : "session " + model.named(asked.session), asked.agent.isEmpty ? "" : "agent " + asked.agent, asked.kind == "session" ? "" : "task #" + asked.task, "asked " + asked.when].filter { !$0.isEmpty }.joined(separator: " · "))
	}

	var list: some View {
		return VStack(alignment: .leading, spacing: 8) {
			ScrollView(.horizontal) {
				HStack(spacing: 6) {
					ForEach(model.askers, id: \.root) { one in
						Pill(title: (one.root as NSString).lastPathComponent + " \(one.open)", on: one.root == model.inquiry) {
							model.inquiry = one.root
							model.loadQuestions()
						}
						.tip("The open questions of " + model.short(one.root))
					}
				}
			}
			.scrollIndicators(.never)
			.padding(.horizontal, 10).padding(.top, 10)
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
								Mentioned(model: model, text: asked.text, base: model.folder, color: current ? Ink.fg : Ink.dim, lines: 2, lazy: true)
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
					.padding(.horizontal, 10).padding(.bottom, 10)
					.background(Thin())
				}
				.scrollIndicators(.visible)
				.onChange(of: model.question) { _, at in
					withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(at, anchor: .center) }
				}
			}
		}
	}

	func option(_ asked: Question, _ at: Int, _ text: String) -> some View {
		Hover { over in
			HStack(alignment: .firstTextBaseline, spacing: 10) {
				Text("\(at + 1)").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.accent)
					.frame(width: 18, height: 18).background(Circle().fill(Ink.accent.opacity(0.16)))
				Mentioned(model: model, text: text, base: model.folder, size: 12.5)
				Icon(name: "text.insert", tip: "Put this in the answer field to edit it before sending; nothing is sent") {
					pulse.draft = text
					pulse.focus += 1
				}
			}
			.padding(.horizontal, 10).padding(.vertical, 8)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(RoundedRectangle(cornerRadius: Ink.row).fill(over || pulse.draft == text ? Ink.hover : Ink.tile))
			.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(over || pulse.draft == text ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
			.contentShape(Rectangle())
			.cursor(.pointingHand).onTapGesture { model.respond(asked.id, text) }
		}
		.tip("Click answers " + asked.label + " with this; the button on the right puts it in the answer field instead")
	}

	func fold(_ title: String, _ count: String) -> some View {
		let open = unfolded.contains(title)
		return HStack(spacing: 6) {
			Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 10)
			head(title)
			Text(count).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
			Spacer(minLength: 0)
		}
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture {
			if open { unfolded.remove(title) } else { unfolded.insert(title) }
		}
		.tip(open ? "Fold " + title.lowercased() : "Show " + title.lowercased())
	}

	func rule() -> some View {
		Rectangle().fill(Ink.line).frame(height: 1).padding(.vertical, 2)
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
				rule()
				head("Why it was asked")
				Mentioned(model: model, text: asked.why, base: model.folder, color: Ink.dim)
			}
			if asked.status != "answered", !asked.picks.isEmpty {
				HStack(spacing: 6) {
					ForEach(asked.picks, id: \.self) { pick in
						Button(pick) { model.respond(asked.id, pick) }.buttonStyle(.bordered).controlSize(.small).cursor(.pointingHand)
					}
				}
			}
			if asked.status == "answered" {
				rule()
				head("Answer")
				Mentioned(model: model, text: asked.answer, base: model.folder)
			} else {
				if !asked.options.isEmpty {
					rule()
					fold("Suggested", "\(asked.options.count) options")
					if unfolded.contains("Suggested") {
						if !asked.summary.isEmpty {
							Mentioned(model: model, text: asked.summary, base: model.folder, color: Ink.dim)
						}
						ForEach(Array(asked.options.enumerated()), id: \.offset) { at, text in option(asked, at, text) }
					}
				}
				if !asked.unchecked.isEmpty {
					rule()
					fold("Not checked", "\(asked.unchecked.count)")
					if unfolded.contains("Not checked") {
						ForEach(asked.unchecked, id: \.self) { text in
							HStack(alignment: .top, spacing: 8) {
								Text("•").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(minWidth: 10, alignment: .trailing)
								Mentioned(model: model, text: text, base: model.folder)
							}
						}
						Icon(name: "checkmark.shield", tip: reachable ? "Go verify: hand this list back to " + model.named(asked.session) + " to check, as a new question; what you typed in the answer field goes with it as the instruction" : "No running session holds this question, so there is nobody to check it") { model.verify(asked.id) }
							.disabled(!reachable).opacity(reachable ? 1 : 0.4)
					}
				}
			}
		}
		.padding(10).frame(maxWidth: .infinity, alignment: .leading)
	}

	func answering(_ asked: Question) -> some View {
		VStack(spacing: 4) {
			Draft(pulse: pulse, hint: "Answer \(asked.label), it is written with slybar tasks answer", deep: 0)
			HStack(spacing: 2) {
				Icon(name: "chevron.up", tip: "Previous question, ⌥↑") { model.walk(false) }
				Icon(name: "chevron.down", tip: "Next question, ⌥↓") { model.walk(true) }
				Spacer(minLength: 6)
				Verdict(accept: false, on: asked.status == "skipped", tip: "Skip \(asked.label), it stays open on the task, ⌥↩") { model.judge(asked.id, "rejected") }
					.padding(.trailing, 6)
				Verdict(accept: true, on: asked.status == "answered", tip: "Answer \(asked.label) with the text in the field, ⌘↩") { model.judge(asked.id, "accepted") }
			}
		}
		.modifier(Composer(deep: 0))
		.padding(10)
	}

	var detail: some View {
		let asked = model.listed.first { $0.id == model.question }
		return VStack(spacing: 0) {
			GeometryReader { box in
				ScrollView {
					Group {
						if let asked {
							reading(asked)
						} else {
							Text("Pick a question.").font(.system(size: 12)).foregroundStyle(Ink.dim).padding(10).frame(maxWidth: .infinity, alignment: .leading)
						}
					}
					.frame(minHeight: box.size.height, alignment: .bottom)
					.background(Thin())
				}
				.defaultScrollAnchor(.bottom)
				.scrollIndicators(.visible)
			}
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
				VStack(spacing: 0) {
					list.frame(height: min(max(box.size.height * 0.32, 120), 280))
					Rectangle().fill(Ink.line).frame(height: 1)
					detail
				}
			}
			.frame(height: max(window.height - 130, 380))
		}
		.modifier(Dialog(model: model, window: window, share: 0.36, least: 380, most: 560))
		.onAppear { pulse.focus += 1 }
		.onChange(of: model.question) { _, _ in pulse.focus += 1 }
	}
}

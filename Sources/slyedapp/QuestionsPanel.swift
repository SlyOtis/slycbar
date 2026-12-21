import AppKit
import Core
import SwiftUI
import Chrome

struct QuestionsPanel: View {
	@ObservedObject var model: Model
	@ObservedObject var pulse: Pulse
	let window: CGSize
	@ObservedObject var depot: Depot
	@ObservedObject var recall: Recall
	@ObservedObject var asking = Asking.shared
	@State private var unfolded: Set<String> = ["Why it was asked", "What refused it", "Choices", "Answer", "Why it is waiting", "Challenged record"]
	@State private var lit = ""
	@State private var risen = false
	@State private var shown = ""

	init(model: Model, pulse: Pulse, window: CGSize) {
		self.model = model
		self.pulse = pulse
		self.window = window
		_depot = ObservedObject(wrappedValue: model.depot)
		_recall = ObservedObject(wrappedValue: model.recall)
	}

	var boxes: [(root: String, count: Int)] {
		Dictionary(grouping: recall.waiting, by: \.store).map { (root: $0.key, count: $0.value.count) }.sorted { $0.root < $1.root }
	}

	var tabs: [(root: String, count: Int)] {
		if model.items == "draft" {
			return boxes
		}
		return model.askers.filter { model.items == "todo" ? $0.todos > 0 : model.items == "question" ? $0.open > 0 : model.items.isEmpty }.map { (root: $0.root, count: model.items == "todo" ? $0.todos : model.items == "question" ? $0.open : $0.open + $0.todos) }
	}

	var inbox: String {
		boxes.contains { $0.root == recall.inbox } ? recall.inbox : boxes.first?.root ?? ""
	}

	var inboxed: [Lesson] {
		recall.waiting.filter { $0.store == inbox }
	}

	var chosen: Lesson? {
		inboxed.first { $0.id == recall.lesson }
	}

	var rows: [Question] {
		model.items == "draft" ? inboxed.map(\.asked) : model.listed
	}

	var held: Int {
		model.items == "draft" ? chosen?.n ?? -1 : model.question
	}

	func pick(_ one: Lesson) {
		recall.choose(one)
		pulse.draft = ""
	}

	func settle() {
		guard model.items == "draft", chosen == nil, let first = inboxed.first else { return }
		pick(first)
	}

	func head(_ title: String) -> some View {
		PanelHead<EmptyView>.caps(title)
	}

	var transcript: some View {
		let agent = model.tick.agents.first { $0.sid == asking.sid }
		let rows = asking.shown(model).map(Asking.parts)
		return VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 6) {
				head("Asked in the reply")
				crumb(asking.name).font(.system(size: 11))
				Text("\(rows.count)").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
				Spacer(minLength: 4)
				Icon(name: "xmark", size: 10, tip: "Close this section") { asking.sid = "" }
			}
			.padding(.horizontal, 10).padding(.top, 8)
			ScrollViewReader { proxy in
				ScrollView {
					LazyVStack(alignment: .leading, spacing: 4) {
						if rows.isEmpty {
							Text("No open question is left in the last reply of " + asking.name + ".").font(.system(size: 12)).foregroundStyle(Ink.dim)
						}
						ForEach(Array(rows.enumerated()), id: \.offset) { _, part in
							let current = part.label == asking.label
							VStack(alignment: .leading, spacing: 3) {
								HStack(spacing: 4) {
									Image(systemName: "questionmark.circle").foregroundStyle(Ink.dim)
									Text(part.label).fontWeight(.semibold).monospacedDigit()
									Spacer(minLength: 0)
								}
								.font(.system(size: 11))
								Mentioned(model: model, text: part.text, base: agent?.dir ?? model.folder, color: current ? Ink.fg : Ink.dim, lines: current ? 0 : 2, lazy: true)
							}
							.padding(.horizontal, 8).padding(.vertical, 6)
							.frame(maxWidth: .infinity, alignment: .leading)
							.background(RoundedRectangle(cornerRadius: Ink.row).fill(current ? Ink.hover : Color.clear))
							.modifier(Glow(radius: Ink.row, on: current))
							.contentShape(Rectangle())
							.cursor(.pointingHand).onTapGesture {
								asking.label = part.label
								asking.focus += 1
							}
							.id(part.label)
						}
					}
					.padding(.horizontal, 10).padding(.bottom, 6)
					.background(Thin())
				}
				.scrollIndicators(.visible)
				.onAppear { DispatchQueue.main.async { proxy.scrollTo(asking.label, anchor: .center) } }
				.onChange(of: asking.label) { _, at in
					withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(at, anchor: .center) }
				}
			}
			Reply(text: $asking.draft, hint: agent == nil ? asking.name + " is not running" : "Answer " + asking.label + " of " + asking.name, tip: "Send to " + asking.name + " as the answer to " + asking.label + ", ↩", focus: asking.focus, send: { asking.send(model) }, close: { asking.sid = "" }) {
				EmptyView()
			}
			.disabled(agent == nil)
		}
	}

	func crumb(_ text: String) -> some View {
		HStack(spacing: 4) {
			Image(systemName: "chevron.right").font(.system(size: 7, weight: .semibold)).foregroundStyle(Ink.dim)
			Text(text).foregroundStyle(Ink.accent).lineLimit(1).truncationMode(.middle)
		}
	}

	func step(_ asked: Question) -> some View {
		VStack(alignment: .leading, spacing: 6) {
			if !asked.command.isEmpty {
				HStack(alignment: .top, spacing: 6) {
					Text(asked.command).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Ink.fg)
						.padding(.horizontal, 6).padding(.vertical, 3)
						.background(RoundedRectangle(cornerRadius: Ink.chip).fill(Ink.well))
						.frame(maxWidth: .infinity, alignment: .leading)
					Icon(name: "doc.on.doc", tip: "Copy the command") {
						NSPasteboard.general.clearContents()
						NSPasteboard.general.setString(asked.command, forType: .string)
					}
				}
			}
			if !asked.link.isEmpty {
				Text(URL(string: asked.link).flatMap { $0.path.split(separator: "/").last.map(String.init) ?? $0.host } ?? asked.link).font(.system(size: 11.5)).foregroundStyle(Ink.accent).underline().lineLimit(1)
				.contentShape(Rectangle())
				.cursor(.pointingHand).onTapGesture {
					if let url = URL(string: asked.link) { NSWorkspace.shared.open(url) }
				}
				.tip("Open " + asked.link)
			}
		}
	}

	func erase(_ asked: Question) -> some View {
		let sure = "delete " + asked.label + " of " + (asked.kind == "session" ? asked.session : "#" + asked.task)
		return HStack(spacing: 4) {
			if depot.armedGit == sure {
				Text("click again to delete").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Ink.bad).lineLimit(1).fixedSize()
			}
			Icon(name: "trash", on: depot.armedGit == sure, tint: Ink.bad, size: 10, tip: "Delete " + asked.label + ": it leaves the list, the session that asked is told and decides whether the work on it stops") {
				if depot.ask(sure) { model.erase(asked.id) }
			}
		}
	}

	func line(_ asked: Question) -> some View {
		HStack(spacing: 4) {
			Group {
				Image(systemName: asked.badge).foregroundStyle(Ink.dim).tip(asked.todo ? "Todo, a step you do by hand; tick it off in the field below when done" : asked.item == "decision" ? "Decision, made by a session or slycbar; answer it with other words to correct it" : asked.item == "draft" ? "Draft, a lesson the judge proposed for memory; accept it to write it, or reject it with the reason in the field below" : "Question, it needs an answer")
				if asked.status != "pending" {
					Image(systemName: asked.mark).foregroundStyle(asked.tint)
				}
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
			if asked.kind != "session", !asked.task.isEmpty {
				crumb("#" + asked.task)
			}
			Spacer(minLength: 4)
			Text(asked.when).foregroundStyle(Ink.dim).layoutPriority(1)
			if asked.status != "answered", asked.item != "draft" {
				erase(asked)
			}
		}
		.font(.system(size: 11)).lineLimit(1)
		.tip([asked.project.isEmpty ? "" : "project " + asked.project, asked.session.isEmpty ? "" : "session " + model.named(asked.session), asked.agent.isEmpty ? "" : "agent " + asked.agent, asked.kind == "session" || asked.task.isEmpty ? "" : "task #" + asked.task, "asked " + asked.when].filter { !$0.isEmpty }.joined(separator: " · "))
	}

	var list: some View {
		return VStack(alignment: .leading, spacing: 8) {
			ScrollView(.horizontal) {
				HStack(spacing: 0) {
					ForEach(tabs, id: \.root) { one in
						let current = one.root == (model.items == "draft" ? inbox : model.inquiry)
						Hover { over in
							HStack(spacing: 5) {
								Text((one.root as NSString).lastPathComponent).font(.system(size: 11.5, weight: current ? .semibold : .regular)).foregroundStyle(current ? Ink.fg : over ? Ink.fg : Ink.dim)
								Text("\(one.count)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(current ? Ink.accent : Ink.dim)
							}
							.lineLimit(1)
							.padding(.horizontal, 10).padding(.top, 9).padding(.bottom, 7)
							.overlay(alignment: .bottom) { Rectangle().fill(current ? Ink.accent : Color.clear).frame(height: 2) }
							.contentShape(Rectangle())
							.cursor(.pointingHand).onTapGesture {
								guard !current else { return }
								if model.items == "draft" {
									recall.inbox = one.root
									return
								}
								model.inquiry = one.root
								model.loadQuestions()
							}
						}
						.tip((model.items == "draft" ? "The waiting drafts of " : "The open questions of ") + model.short(one.root))
					}
				}
			}
			.scrollIndicators(.never)
			.overlay(alignment: .bottom) { Rectangle().fill(Ink.line).frame(height: 1) }
			ScrollViewReader { proxy in
				ScrollView {
					LazyVStack(alignment: .leading, spacing: 4) {
						if rows.isEmpty {
							Text(model.items == "draft" ? "No drafts are waiting." : model.settled ? "Nothing is answered or skipped yet." : "No open questions.").font(.system(size: 12)).foregroundStyle(Ink.dim)
						}
						ForEach(rows) { asked in
							let current = asked.id == held
							VStack(alignment: .leading, spacing: 3) {
								line(asked)
								Mentioned(model: model, text: asked.said, base: model.folder, color: current ? Ink.fg : Ink.dim, lines: 2, lazy: true)
								if asked.status == "answered", !asked.delivered.isEmpty {
									Text(asked.delivered).font(.system(size: 10)).foregroundStyle(Ink.dim)
								}
							}
							.padding(.horizontal, 8).padding(.vertical, 6)
							.frame(maxWidth: .infinity, alignment: .leading)
							.background(RoundedRectangle(cornerRadius: Ink.row).fill(current ? Ink.hover : Color.clear))
							.modifier(Glow(radius: Ink.row, on: current))
							.contentShape(Rectangle())
							.cursor(.pointingHand).onTapGesture {
								if model.items == "draft" {
									if let one = inboxed.first(where: { $0.n == asked.id }) { pick(one) }
								} else {
									model.visit(asked.id)
								}
							}
							.id(asked.id)
						}
					}
					.padding(.horizontal, 10).padding(.bottom, 10)
					.background(Thin())
				}
				.scrollIndicators(.visible)
				.onChange(of: held) { _, at in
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
				Mentioned(model: model, text: text, base: model.folder, size: 12.5, lazy: true)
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
		.padding(.vertical, 7)
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture {
			if open { unfolded.remove(title) } else { unfolded.insert(title) }
		}
		.tip(open ? "Fold " + title.lowercased() : "Show " + title.lowercased())
		.padding(.vertical, -7)
	}

	func rule() -> some View {
		Rectangle().fill(Ink.line).frame(height: 1).padding(.vertical, 2)
	}

	func origin(_ asked: Question) -> some View {
		let lines = asked.context.replacingOccurrences(of: #"(?<=[.:;]) - "#, with: "\n• ", options: .regularExpression).split(separator: "\n").map(String.init)
		return VStack(alignment: .leading, spacing: 4) {
			HStack(spacing: 6) {
				fold("Came from", "").fixedSize()
				Text(model.named(asked.session)).font(.system(size: 11)).foregroundStyle(Ink.accent).lineLimit(1)
					.contentShape(Rectangle())
					.cursor(.pointingHand).onTapGesture {
						guard let agent = model.tick.agents.first(where: { $0.sid == asked.session || $0.name == asked.session }) else {
							model.status = "session " + model.named(asked.session) + " is not running, there is nothing to open"
							return
						}
						model.converse(agent, agent.name, agent.logs.first ?? "", "")
					}
					.tip("Open the session " + model.named(asked.session) + " that asked this")
				if !asked.point.isEmpty {
					Text("on " + asked.point).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
				}
			}
			if unfolded.contains("Came from") {
			ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
				Mentioned(model: model, text: line, base: model.folder, color: Ink.dim)
			}
			}
		}
	}

	func field(_ title: String, _ text: Binding<String>) -> some View {
		VStack(alignment: .leading, spacing: 3) {
			head(title)
			TextField(title, text: text, axis: .vertical)
				.textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 12)).lineLimit(1...6)
				.padding(.horizontal, 8).padding(.vertical, 6)
				.frame(maxWidth: .infinity, alignment: .leading)
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
		}
	}

	func nearby(_ one: Lesson, _ line: String) -> some View {
		let ref = String(line.prefix { $0 != " " })
		let text = String(line.dropFirst(ref.count)).trimmingCharacters(in: .whitespaces)
		return Hover { over in
			HStack(alignment: .firstTextBaseline, spacing: 10) {
				Text(ref).font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(Ink.accent)
				Mentioned(model: model, text: text, base: model.folder, size: 12.5)
				if ref.hasPrefix("p") {
					Icon(name: "arrow.triangle.swap", tip: "Supersede \(ref): d\(one.n) replaces it as edited in the fields above, the later word stands and \(ref) is kept as replaced") { recall.decide("supersede", ref) }
				}
			}
			.padding(.horizontal, 10).padding(.vertical, 8)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(RoundedRectangle(cornerRadius: Ink.row).fill(over ? Ink.hover : Ink.tile))
			.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(over ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
		}
		.tip(ref.hasPrefix("p") ? "A record near d\(one.n); the button on the right supersedes it" : "A global record near d\(one.n); only a record of this repo can be superseded")
	}

	func settled(_ one: Lesson) -> some View {
		let state: String = one.status == "auto" ? "auto approved" : one.status
		let written: String = one.ref.isEmpty ? "" : " as " + one.ref
		let reason: String = one.reason.isEmpty ? "" : " · " + one.reason
		let label: String = "d\(one.n) · " + state + written + reason
		return HStack(alignment: .firstTextBaseline, spacing: 10) {
			Image(systemName: one.mark).font(.system(size: 12)).foregroundStyle(one.tint).frame(width: 18)
			VStack(alignment: .leading, spacing: 2) {
				Mentioned(model: model, text: one.q, base: model.folder, size: 12.5)
				Text(label).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(2)
			}
		}
		.padding(.horizontal, 10).padding(.vertical, 8)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.tile))
		.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.line, lineWidth: 1))
		.tip("d\(one.n), " + state + " " + one.asked.when)
	}

	func lesson(_ one: Lesson) -> some View {
		let done = recall.decided.filter { $0.store == one.store }
		return VStack(alignment: .leading, spacing: 10) {
			if let held = recall.challenged[one.id] {
				rule()
				fold("Challenged record", held.ref + " · challenged by \(held.by.count)")
				if unfolded.contains("Challenged record") {
					Mentioned(model: model, text: held.q, base: model.folder, size: 12.5)
					Mentioned(model: model, text: held.a, base: model.folder, color: Ink.dim)
					ForEach(held.by, id: \.self) { line in
						Mentioned(model: model, text: line, base: model.folder, size: 11, color: Ink.dim)
					}
				}
			}
			rule()
			fold("Edit before accepting", "")
			if unfolded.contains("Edit before accepting") {
				field("Question", $recall.q)
				field("Answer", $recall.a)
				Menu {
					Button("no domain") { recall.c = "" }
					ForEach(Recall.domains, id: \.self) { name in
						Button(name) { recall.c = name }
					}
				} label: {
					Image(systemName: "scope").font(.system(size: 12)).foregroundStyle(recall.c.isEmpty ? Ink.dim : Ink.accent)
					Text(recall.c.isEmpty ? "no domain" : recall.c).font(.system(size: 11)).foregroundStyle(recall.c.isEmpty ? Ink.dim : Ink.fg)
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("The one domain of the lesson")
				field("Tags, comma separated", $recall.k)
			}
			rule()
			fold("Nearest records", "\(one.near.count)")
			if unfolded.contains("Nearest records") {
				if one.near.isEmpty {
					Text("No record was near.").font(.system(size: 12)).foregroundStyle(Ink.dim)
				}
				ForEach(Array(one.near.enumerated()), id: \.offset) { _, line in nearby(one, line) }
			}
			rule()
			fold("Auto approved and decided drafts", "\(done.count)")
			if unfolded.contains("Auto approved and decided drafts") {
				if done.isEmpty {
					Text("No draft of this repo is decided yet.").font(.system(size: 12)).foregroundStyle(Ink.dim)
				}
				LazyVStack(alignment: .leading, spacing: 4) {
					ForEach(done) { settled($0) }
				}
			}
		}
	}

	func reading(_ asked: Question) -> some View {
		let reachable = model.tick.agents.contains { $0.sid == asked.session || $0.name == asked.session }
		let why = asked.todo ? "What refused it" : asked.item == "draft" ? "Why it is waiting" : "Why it was asked"
		return VStack(alignment: .leading, spacing: 10) {
			line(asked)
			Mentioned(model: model, text: asked.said, base: model.folder, size: 13)
			if asked.todo {
				step(asked)
			}
			if asked.item == "draft" {
				rule()
				fold("Answer", "")
				if unfolded.contains("Answer") {
					Mentioned(model: model, text: asked.answer, base: model.folder, color: Ink.dim)
				}
			}
			if !asked.why.isEmpty {
				rule()
				fold(why, "")
				if unfolded.contains(why) {
					Mentioned(model: model, text: asked.why, base: model.folder, color: Ink.dim)
				}
			}
			if asked.item == "draft", let one = chosen {
				lesson(one)
			}
			if asked.status != "answered", !asked.picks.isEmpty {
				rule()
				fold("Choices", "\(asked.picks.count)")
				if unfolded.contains("Choices") {
					ForEach(Array(asked.picks.enumerated()), id: \.offset) { at, text in option(asked, at, text) }
				}
			}
			if asked.status == "answered" {
				rule()
				head("Answer")
				Mentioned(model: model, text: asked.answer, base: model.folder)
				if !asked.delivered.isEmpty {
					Text(asked.delivered).font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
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
					HStack(spacing: 6) {
						fold("Not checked", "\(asked.unchecked.count)")
						Icon(name: "checkmark.shield", tip: reachable ? "Go verify: hand this list back to " + model.named(asked.session) + " to check, as a new question; what you typed in the answer field goes with it as the instruction" : "No running session holds this question, so there is nobody to check it") { model.verify(asked.id) }
							.disabled(!reachable).opacity(reachable ? 1 : 0.4)
					}
					if unfolded.contains("Not checked") {
						ForEach(asked.unchecked, id: \.self) { text in
							HStack(alignment: .top, spacing: 8) {
								Text("•").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(minWidth: 10, alignment: .trailing)
								Mentioned(model: model, text: text, base: model.folder)
							}
						}
					}
				}
			}
			if !asked.session.isEmpty, !asked.context.isEmpty {
				rule()
				origin(asked)
			}
		}
		.padding(10).frame(maxWidth: .infinity, alignment: .leading)
	}

	func walk(_ forward: Bool) {
		if model.items == "draft" {
			let next = (inboxed.firstIndex { $0.id == recall.lesson } ?? -1) + (forward ? 1 : -1)
			if inboxed.indices.contains(next) {
				pick(inboxed[next])
			} else {
				model.status = forward ? "this is the last draft" : "this is the first draft"
			}
			return
		}
		model.walk(forward)
	}

	func answering(_ asked: Question) -> some View {
		VStack(spacing: 4) {
			if !asked.todo {
				Draft(pulse: pulse, hint: asked.item == "draft" ? "Why \(asked.label) is rejected, kept with the rejection" : "Answer \(asked.label), it is written with slyed tasks answer", deep: 0)
			}
			HStack(spacing: 2) {
				Icon(name: "chevron.up", tip: asked.item == "draft" ? "Previous draft" : "Previous question, ⌥↑") { walk(false) }
				Icon(name: "chevron.down", tip: asked.item == "draft" ? "Next draft" : "Next question, ⌥↓") { walk(true) }
				if asked.item == "draft", let one = chosen, !one.transcript.isEmpty {
					Icon(name: "text.bubble", tip: "Open the turn it came from") { recall.turn() }
				}
				if asked.item == "draft" {
					Icon(name: "arrow.triangle.2.circlepath", tip: "Accept \(asked.label) as edited, then rerun the judge over the whole store of \(model.short(inbox)) with it as an opinion: it runs a model over every row, rewrites each and drops what is uncertain, contradicted or restated") { recall.decide("opinion", "") }
				}
				Spacer(minLength: 6)
				if asked.item == "draft" {
					Verdict(accept: false, on: false, tip: "Reject \(asked.label) with the reason in the field; nothing is written to memory") {
						let why = pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
						if !why.isEmpty { recall.why = why }
						pulse.draft = ""
						recall.decide("reject", "")
					}
						.padding(.trailing, 6)
					Verdict(accept: true, on: false, tip: "Accept \(asked.label): write the lesson into memory") { recall.decide("accept", "") }
				} else if asked.todo {
					Verdict(accept: false, on: false, tip: "Dismiss \(asked.label), the step is not to be done and the session that asked is told") { model.judge(asked.id, "dismissed") }
						.padding(.trailing, 6)
					Verdict(accept: true, on: false, tip: "Tick off \(asked.label), the step is done and the session that asked is told, ⌘↩") { model.judge(asked.id, "accepted") }
				} else {
					Verdict(accept: false, on: asked.status == "skipped" || lit == "skipped" || lit == "dismissed", tip: "Skip \(asked.label), it stays open on the task, ⌥↩") { model.judge(asked.id, "rejected") }
						.padding(.trailing, 6)
					Verdict(accept: true, on: asked.status == "answered" || lit == "answered", tip: asked.item == "decision" ? "Let \(asked.label) stand, or answer with other words in the field to correct it; the session that made it is told, ⌘↩" : "Answer \(asked.label) with the text in the field, ⌘↩") { model.judge(asked.id, "accepted") }
				}
			}
		}
		.modifier(Composer(deep: 0))
		.padding(10)
	}

	var detail: some View {
		let asked = model.items == "draft" ? chosen?.asked : model.listed.first { $0.id == model.question }
		return VStack(spacing: 0) {
			if let asked {
				ViewThatFits(in: .vertical) {
					reading(asked)
					ScrollView {
						reading(asked).background(Thin())
					}
					.defaultScrollAnchor(.bottom)
					.scrollIndicators(.visible)
				}
			}
			if let asked, asked.status != "answered" {
				Rectangle().fill(Ink.line).frame(height: 1)
				answering(asked)
			}
		}
	}

	var body: some View {
		VStack(spacing: 0) {
			PanelHead(icon: "questionmark.bubble", title: "Questions", detail: (model.folder as NSString).lastPathComponent) {
				ForEach([("question", "Questions"), ("todo", "Todos"), ("draft", "Drafts")], id: \.0) { kind in
					Pill(title: kind.1 + " \(kind.0 == "draft" ? recall.waiting.count : model.questions.filter { $0.status == "pending" && (kind.0 == "todo") == $0.todo }.count)", on: model.items == kind.0) { model.items = model.items == kind.0 ? "" : kind.0 }
						.fixedSize()
						.tip(model.items == kind.0 ? "Show every kind again" : "Show only the " + kind.1.lowercased())
				}
			}
			GeometryReader { box in
				VStack(spacing: 0) {
					if !asking.sid.isEmpty {
						transcript.frame(maxHeight: box.size.height * 0.5)
						Rectangle().fill(Ink.line).frame(height: 1)
					}
					list.frame(minHeight: 120, maxHeight: .infinity)
					Rectangle().fill(Ink.line).frame(height: 1)
					detail.frame(maxHeight: box.size.height * 0.62, alignment: .bottom).fixedSize(horizontal: false, vertical: true)
				}
			}
			.frame(height: max(window.height - 130, 380))
		}
		.modifier(Dialog(model: model, window: window, share: 0.36, least: 380, most: 560))
		.onAppear {
			if asking.sid.isEmpty {
				pulse.focus += 1
			}
			settle()
		}
		.onDisappear { asking.sid = "" }
		.onChange(of: held) { _, _ in pulse.focus += 1 }
		.onChange(of: model.items) { _, _ in settle() }
		.onChange(of: recall.lessons) { _, _ in settle() }
		.onChange(of: recall.inbox) { _, _ in settle() }
		.overlay(alignment: .bottomTrailing) {
			if !shown.isEmpty {
				Image(systemName: shown == "answered" ? "checkmark.circle.fill" : shown == "deleted" ? "trash.circle.fill" : "xmark.circle.fill")
					.font(.system(size: 30, weight: .semibold))
					.foregroundStyle(shown == "answered" ? Ink.good : shown == "deleted" ? Ink.bad : Ink.dim)
					.shadow(color: .black.opacity(0.4), radius: 6, y: 2)
					.offset(x: -26, y: risen ? -120 : -58)
					.opacity(risen ? 0 : 1)
					.allowsHitTesting(false)
			}
		}
		.onChange(of: model.flash) { _, _ in
			let mark = model.flashed
			lit = mark
			shown = mark
			risen = false
			withAnimation(.easeOut(duration: 1.1).delay(0.15)) { risen = true }
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { if lit == mark { lit = "" } }
			DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { if shown == mark, risen { shown = "" } }
		}
		.onChange(of: pulse.draft) { _, text in
			if model.items != "draft", let asked = model.listed.first(where: { $0.id == model.question }) {
				model.drafts[model.folder + "\u{1f}" + asked.label + "\u{1f}" + asked.task] = text
			}
		}
	}
}

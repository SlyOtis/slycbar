import AppKit
import SwiftUI
import Chrome

struct ChangelogSection: View {
	@ObservedObject var model: Model
	@ObservedObject var chronicle: Chronicle

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).lineLimit(1)
	}

	func chip(_ text: String, _ icon: String) -> some View {
		Label(text.isEmpty ? "none" : text, systemImage: icon).font(.system(size: 9.5, weight: .medium)).foregroundStyle(text.isEmpty ? Ink.dim : Ink.accent)
			.padding(.horizontal, 5).padding(.vertical, 0.5).background(Capsule().fill((text.isEmpty ? Ink.dim : Ink.accent).opacity(0.16))).fixedSize()
	}

	func route(_ at: Int) -> some View {
		Menu {
			Button("no route") {
				chronicle.lines[at].route = ""
				chronicle.change(at)
			}
			ForEach(chronicle.routes, id: \.self) { path in
				Button(path) {
					chronicle.lines[at].route = path
					chronicle.change(at)
				}
			}
		} label: {
			Label(chronicle.lines[at].route.isEmpty ? "no route" : chronicle.lines[at].route, systemImage: "link").font(.system(size: 11)).foregroundStyle(chronicle.lines[at].route.isEmpty ? Ink.dim : Ink.fg)
		}
		.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("The router path the line links to, where the page has one")
	}

	var lines: some View {
		ScrollViewReader { proxy in
			ScrollView {
				LazyVStack(alignment: .leading, spacing: 4) {
					if chronicle.lines.isEmpty {
						Text(chronicle.busy.isEmpty ? "No line yet. The included done tasks of the range are drafted here by code; write a line below and press +, or send the tasks to the Claude Code session of this repo." : "Drafting the lines of the range.").font(.system(size: 12)).foregroundStyle(Ink.dim)
					}
					ForEach(Array(chronicle.lines.indices), id: \.self) { at in
						let one = chronicle.lines[at]
						let current = at == chronicle.at
						VStack(alignment: .leading, spacing: 2) {
							HStack(spacing: 7) {
								Image(systemName: one.mark).font(.system(size: 11)).foregroundStyle(one.tint)
								Text("\(at + 1)").font(.system(size: 12, weight: .bold)).monospacedDigit()
								TextField("the line", text: $chronicle.lines[at].text, axis: .vertical).textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 12)).strikethrough(one.status == "rejected")
									.foregroundStyle(one.status == "rejected" ? Ink.dim : Ink.fg)
									.onSubmit { chronicle.change(at) }
								Spacer(minLength: 4)
								if one.task > 0, let item = chronicle.items.first(where: { $0.id == one.task }) {
									chip(item.kind, "tag")
									chip(item.domain, "scope")
								}
								if one.task > 0 {
									Text("#\(one.task)").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
								}
								route(at)
								Text(one.origin == "draft" ? "drafted" : "yours").font(.system(size: 9.5)).foregroundStyle(Ink.dim)
							}
							if !one.comment.isEmpty {
								Label(one.comment, systemImage: "text.bubble").font(.system(size: 11)).foregroundStyle(Ink.dim).padding(.leading, 30)
							}
						}
						.padding(.horizontal, 8).padding(.vertical, 5)
						.frame(maxWidth: .infinity, alignment: .leading)
						.background(RoundedRectangle(cornerRadius: Ink.row).fill(current ? Ink.hover : Color.clear))
						.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(current ? Ink.accent.opacity(0.6) : Color.clear, lineWidth: 1))
						.contentShape(Rectangle())
						.cursor(.pointingHand).onTapGesture { chronicle.at = at }
						.contextMenu { Gate(model: model, kind: "task", target: one.task > 0 ? String(one.task) : "", title: "task #\(one.task)") }
						.id(at)
					}
				}
				.padding(.horizontal, 10).padding(.bottom, 10)
				.background(Thin())
			}
			.scrollIndicators(.visible)
			.onChange(of: chronicle.at) { _, at in
				withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(at, anchor: .center) }
			}
		}
	}

	func range(_ tall: CGFloat) -> some View {
		VStack(alignment: .leading, spacing: 3) {
			ScrollView {
				LazyVStack(alignment: .leading, spacing: 3) {
					if chronicle.items.isEmpty {
						Text("No done task holds a commit of " + chronicle.range + ".").font(.system(size: 12)).foregroundStyle(Ink.dim)
					}
					ForEach(chronicle.items) { item in
						let open = chronicle.open.contains(String(item.id))
						VStack(alignment: .leading, spacing: 3) {
							HStack(spacing: 6) {
								Image(systemName: item.included ? "checkmark.square.fill" : "square").font(.system(size: 12)).foregroundStyle(item.included ? Ink.accent : Ink.dim)
									.contentShape(Rectangle()).cursor(.pointingHand).onTapGesture { chronicle.include(item.id, !item.included) }
									.tip(item.included ? "Included in the draft; click to leave it out" : "Left out of the draft; click to include it")
								Text("#\(item.id)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
								chip(item.kind, "tag")
								chip(item.domain, "scope")
								Text(item.title).font(.system(size: 12)).foregroundStyle(item.included ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.tail)
								Spacer(minLength: 4)
								Text("\(item.commits.count) commits").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
								Act(name: "sparkles", tip: "Draft a changelog item from task #\(item.id)") { chronicle.draft("#\(item.id)") }
								Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 12)
							}
							.contentShape(Rectangle())
							.cursor(.pointingHand).onTapGesture {
								if open { chronicle.open.remove(String(item.id)) } else { chronicle.open.insert(String(item.id)) }
							}
							if open {
								if !item.result.isEmpty {
									Text(item.result).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(6).padding(.leading, 18).textSelection(.enabled).cursor(.iBeam)
								}
								ForEach(item.commits) { commit in
									VStack(alignment: .leading, spacing: 1) {
										Text(String(commit.id.prefix(9)) + "  " + commit.subject).font(.system(size: 11, design: .monospaced)).lineLimit(1)
										ForEach(commit.files, id: \.self) { Text($0).font(.system(size: 10, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head) }
									}
									.padding(.leading, 18)
									.contentShape(Rectangle())
									.contextMenu { Button("Draft Changelog Item") { chronicle.draft(commit.id) } }
								}
							}
						}
						.padding(.vertical, 2)
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.horizontal, 10).padding(.bottom, 10)
				.background(Thin())
			}
			.scrollIndicators(.visible)
			if !chronicle.loose.isEmpty {
				head("Commits no task holds · \(chronicle.loose.count)").padding(.horizontal, 10).padding(.top, 6)
				ScrollView {
					LazyVStack(alignment: .leading, spacing: 3) {
						ForEach(chronicle.loose) { commit in
							Text(String(commit.id.prefix(9)) + "  " + commit.subject + "  " + commit.author).font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1)
								.contentShape(Rectangle())
								.contextMenu { Button("Draft Changelog Item") { chronicle.draft(commit.id) } }
						}
					}
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.horizontal, 10).padding(.bottom, 10)
					.background(Thin())
				}
				.scrollIndicators(.visible)
				.frame(height: tall * 0.3)
			}
		}
	}

	var preview: some View {
		let shown = chronicle.preview
		return ScrollView {
			VStack(alignment: .leading, spacing: 6) {
				Text(shown.head).font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.dim).textSelection(.enabled).cursor(.iBeam)
				if shown.body.isEmpty {
					Text("No accepted line, nothing would be written.").font(.system(size: 12)).foregroundStyle(Ink.dim)
				} else {
					Markdown(model: model, text: shown.body)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(.horizontal, 10).padding(.bottom, 10)
			.background(Thin())
		}
		.scrollIndicators(.visible)
	}

	var body: some View {
		let line = chronicle.line
		GeometryReader { box in
			ZStack(alignment: .bottomTrailing) {
				VStack(alignment: .leading, spacing: 3) {
					HStack(spacing: 8) {
						head(chronicle.part == "range" ? "Done tasks · \(chronicle.items.count)" : chronicle.part == "preview" ? "Entry as written" : "Lines · \(chronicle.lines.count)")
						TextField("version", text: $chronicle.version).textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 84)
							.onSubmit { chronicle.load() }.tip("The version this entry releases; return reads it again")
						Text(chronicle.range).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).layoutPriority(-1)
						Spacer(minLength: 8)
						if !chronicle.busy.isEmpty {
							ProgressView().controlSize(.small)
							Text(chronicle.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).layoutPriority(-1)
						}
						Text("\(chronicle.decided)/\(chronicle.lines.count)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim)
							.padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Ink.hover)).fixedSize()
							.tip("Lines accepted or rejected of the lines of this entry")
					}
					.padding(.horizontal, 10).padding(.top, 6)
					if chronicle.part == "lines" {
						TextField("One sentence saying what the release is", text: $chronicle.summary).textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 12))
							.padding(.horizontal, 7).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
							.padding(.horizontal, 10)
							.onSubmit { chronicle.describe() }
					}
					Group {
						switch chronicle.part {
						case "range": range(box.size.height)
						case "preview": preview
						default: lines
						}
					}
					.frame(maxHeight: .infinity)
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
				VStack(spacing: 4) {
					Draft(pulse: model.pulse, hint: line == nil ? "Write a line, + adds it to the entry" : "Comment on line \(chronicle.at + 1), it goes with accept or reject; + adds the text as a new line", deep: 0)
					HStack(spacing: 2) {
						Icon(name: "chevron.up", tip: "Previous line, ⌥↑") { model.stepLine(false) }
						Icon(name: "chevron.down", tip: "Next line, ⌥↓") { model.stepLine(true) }
						Toggles {
							Icon(name: "list.number", on: chronicle.part == "lines", tip: "The lines of the entry") { chronicle.part = "lines" }
							Icon(name: "checklist", on: chronicle.part == "range", tip: "The done tasks of the range and the commits no task holds, each included or left out") { chronicle.part = "range" }
							Icon(name: "eye", on: chronicle.part == "preview", tip: "The file as it is written: the accepted lines in the repo's own format") { chronicle.part = "preview" }
						}
						.padding(.leading, 6)
						Spacer(minLength: 6)
						Icon(name: "folder", on: !chronicle.folder.isEmpty, tip: chronicle.folder.isEmpty ? "Pick the folder the changelog files live in, kept for this project" : "Written into " + chronicle.folder + "; click to pick another") { chronicle.target() }
						Icon(name: "square.and.arrow.down", tip: chronicle.written.isEmpty ? "Write the accepted lines as " + chronicle.version + ".md" : "Written to " + chronicle.written + "; write it again with the accepted lines") { chronicle.write() }
						Icon(name: "plus", tip: "Add the text in the field as a line of this entry") { model.addLine() }
						Verdict(accept: false, on: false, tip: "Send the included tasks to the Claude Code session of this repo; its lines come back here to accept or reject", symbol: "paperplane") { chronicle.ask() }
							.padding(.horizontal, 6)
						if let line {
							Verdict(accept: false, on: line.status == "rejected", tip: "Reject line \(chronicle.at + 1) with the comment, ⌥↩") { model.judgeLine("rejected") }
								.padding(.trailing, 6)
							Verdict(accept: true, on: line.status == "accepted", tip: "Accept line \(chronicle.at + 1) with or without the comment, ⌘↩") { model.judgeLine("accepted") }
						}
					}
				}
				.modifier(Composer(deep: 0))
				.frame(width: min(560, max(380, (box.size.width + (model.bare ? 0 : model.width + 16) + 20) * 0.36)) - 20)
			}
		}
		.modifier(Screen(model: model))
	}
}

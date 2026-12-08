import AppKit
import SwiftUI
import tray

struct Talking: View {
	@ObservedObject var model: Model
	@FocusState private var focus: Bool
	@State private var picked: [String] = []

	func send() {
		let text = model.reply.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !picked.isEmpty || !text.isEmpty else { return }
		model.reply = (picked.map { $0.lowercased() } + [text]).filter { !$0.isEmpty }.joined(separator: " ")
		picked = []
		model.tell()
	}

	func composer(_ agent: Agent) -> some View {
		var asked: [String: String] = [:]
		for entry in agent.questions {
			let parts = entry.components(separatedBy: "\t")
			asked[parts[0]] = asked[parts[0]] ?? (parts.count > 1 ? parts[1] : "")
		}
		let names: [String] = agent.questions.map { $0.components(separatedBy: "\t")[0] }
		let empty: Bool = picked.isEmpty && model.reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
		let edge: Color = focus ? Ink.accent : Ink.line
		let ring: Color = Ink.accent.opacity(focus ? 0.25 : 0)
		return VStack(spacing: 0) {
			Rectangle().fill(Ink.line).frame(height: 1)
			if !names.isEmpty {
				ScrollView(.horizontal) {
					HStack(spacing: 5) {
						Text("open").font(.system(size: 10)).foregroundStyle(Ink.dim)
						ForEach(names, id: \.self) { name in
							let on: Bool = picked.contains(name)
							let face: Color = on ? Ink.accent : Color.white
							let fill: Color = on ? Ink.accent.opacity(0.16) : Ink.accent
							let hint: String = (asked[name] ?? "") + (on ? ", click detaches" : ", click attaches")
							Button(action: { if on { picked.removeAll { $0 == name } } else { picked.append(name) } }) {
								Text(name).font(.system(size: 11, weight: .bold)).foregroundStyle(face).padding(.horizontal, 7).padding(.vertical, 2)
									.background(Capsule().fill(fill))
									.overlay(Capsule().strokeBorder(Ink.accent, lineWidth: 1))
							}
							.buttonStyle(.plain).cursor(.pointingHand).focusable(false).tip(hint)
						}
					}
					.padding(.horizontal, 12).padding(.top, 8)
				}
				.scrollIndicators(.never)
			}
			VStack(alignment: .leading, spacing: 6) {
				if !picked.isEmpty {
					HStack(spacing: 4) {
						ForEach(picked, id: \.self) { name in
							let hint: String = (asked[name] ?? name) + ", click detaches"
							HStack(spacing: 4) {
								Text(name).font(.system(size: 11, weight: .semibold, design: .monospaced))
								Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
							}
							.foregroundStyle(Ink.accent).padding(.horizontal, 7).padding(.vertical, 2)
							.background(Capsule().fill(Ink.accent.opacity(0.16)))
							.overlay(Capsule().strokeBorder(Ink.accent.opacity(0.5), lineWidth: 1))
							.contentShape(Capsule())
							.cursor(.pointingHand).onTapGesture { picked.removeAll { $0 == name } }
							.tip(hint)
						}
					}
				}
				TextField("Answer " + agent.name, text: $model.reply, axis: .vertical)
					.textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 13)).lineLimit(2...8).focused($focus)
					.onSubmit { send() }
				HStack(spacing: 5) {
					Text("↵").font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(Ink.dim)
						.padding(.horizontal, 5).padding(.vertical, 1).background(RoundedRectangle(cornerRadius: Ink.chip).fill(Ink.line))
					Text("sends").font(.system(size: 10)).foregroundStyle(Ink.dim)
					Spacer(minLength: 8)
					Button(action: { send() }) {
						HStack(spacing: 6) {
							Image(systemName: "paperplane.fill").font(.system(size: 11))
							Text("Send").font(.system(size: 12, weight: .medium))
							Text("↵").font(.system(size: 10, weight: .medium, design: .monospaced))
								.padding(.horizontal, 5).padding(.vertical, 1).background(RoundedRectangle(cornerRadius: Ink.chip).fill(Color.white.opacity(0.18)))
						}
						.foregroundStyle(Color.white).padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 5)
						.background(Capsule().fill(Ink.accent))
					}
					.buttonStyle(.plain).cursor(.pointingHand).focusable(false).disabled(empty).opacity(empty ? 0.5 : 1).tip("Send to " + agent.name)
					.padding(3)
					.background(Capsule().fill(Ink.well))
					.overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
				}
			}
			.padding(10)
			.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.tile))
			.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(edge, lineWidth: 1))
			.background(RoundedRectangle(cornerRadius: Ink.card).stroke(ring, lineWidth: 6))
			.contentShape(Rectangle())
			.cursor(.iBeam).onTapGesture { focus = true }
			.padding(12)
		}
	}

	func transcript(_ talk: Model.Talk) -> some View {
		VStack(alignment: .leading, spacing: 10) {
			ForEach(Array(talk.lines.enumerated()), id: \.offset) { _, line in
				if line.hasPrefix("· ") {
					Text(line).font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.dim).textSelection(.enabled).cursor(.iBeam)
				} else {
					Markdown(model: model, text: line, base: talk.agent?.dir ?? "")
				}
			}
		}
		.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Thin())
	}

	var body: some View {
		if let talk = model.talk {
			VStack(spacing: 0) {
				HStack(spacing: 8) {
					Circle().fill(talk.agent?.color ?? Ink.dim).frame(width: 9, height: 9)
					Mentioned(model: model, text: talk.title, base: model.base, size: 13, semibold: true, lines: 1, lazy: true)
					Mentioned(model: model, text: talk.detail, base: model.base, size: 11, color: Ink.dim, lines: 1, lazy: true)
					Spacer(minLength: 8)
					if !talk.file.isEmpty {
						Icon(name: "square.and.pencil", tip: "Open the task file in the editor") {
							model.talk = nil
							model.boardOpen = false
							model.jump(talk.file, nil)
						}
					}
					Icon(name: "xmark", tip: "Close, esc") { model.talk = nil }
				}
				.padding(.horizontal, 14).padding(.vertical, 10)
				Rectangle().fill(Ink.line).frame(height: 1)
				ViewThatFits(in: .vertical) {
					transcript(talk)
					ScrollView {
						transcript(talk)
					}
					.defaultScrollAnchor(.bottom)
					.scrollIndicators(.visible)
				}
				if let agent = talk.agent {
					composer(agent)
				}
			}
			.foregroundStyle(Ink.fg)
			.focusEffectDisabled()
			.background(.regularMaterial, in: RoundedRectangle(cornerRadius: Ink.float))
			.overlay(RoundedRectangle(cornerRadius: Ink.float).strokeBorder(Ink.line, lineWidth: 1))
			.shadow(color: .black.opacity(0.45), radius: 28, y: 10)
			.frame(maxWidth: 900, maxHeight: 720)
			.environment(\.openURL, OpenURLAction { model.follow($0) })
			.onAppear { focus = true }
		}
	}
}

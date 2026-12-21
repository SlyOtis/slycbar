import AppKit
import SwiftUI
import Chrome

// The answer dialog of a session, opened from its row in the sidebar: its last reply as markdown, its open Q chips and
// the answer field. The header and the field draw at once; the reply is cut into blocks off the main thread and drawn
// lazily into a frame sized before it arrives.
struct Answering: View {
	@ObservedObject var model: Model
	let agent: Agent
	let window: CGSize
	@State private var chunks: [Chunk]?

	struct Chunk: Identifiable, Sendable {
		let id: Int
		let text: String
	}

	nonisolated static func split(_ text: String) -> [Chunk] {
		var out: [Chunk] = []
		var lines: [Substring] = []
		var fenced = false
		func flush() {
			guard !lines.isEmpty else { return }
			out.append(Chunk(id: out.count, text: lines.joined(separator: "\n")))
			lines = []
		}
		for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
			if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
				fenced.toggle()
			}
			if !fenced, line.trimmingCharacters(in: .whitespaces).isEmpty || lines.count >= 40 {
				flush()
				if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
			}
			lines.append(line)
		}
		flush()
		return out
	}

	var wide: CGFloat {
		min(760, max(420, window.width - 80))
	}

	static var sized: (key: String, rows: Int) = ("", 0)

	var tall: CGFloat {
		let room = max(120, window.height * 0.8 - 40 - (agent.questions.isEmpty ? 0 : 34) - 92)
		let across = max(40, Int((wide - 28) / 6.6))
		let key = agent.sid + "\u{1f}\(across)\u{1f}\(agent.last.utf8.count)"
		if Answering.sized.key != key {
			var rows = 0
			var run = 0
			for byte in agent.last.utf8.prefix(65536) {
				if byte == 10 {
					rows += max(1, (run + across - 1) / across)
					run = 0
				} else {
					run += 1
				}
			}
			rows += max(1, (run + across - 1) / across)
			Answering.sized = (key, rows)
		}
		return min(room, max(48, CGFloat(Answering.sized.rows) * 18 + 20))
	}

	var body: some View {
		let text = agent.last
		VStack(spacing: 0) {
			PanelHead(icon: "arrowshape.turn.up.left", title: agent.name, detail: model.short(agent.dir)) {
				Text(agent.status).font(.system(size: 10, weight: .semibold)).foregroundStyle(agent.color)
					.padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(agent.color.opacity(0.18)))
				Icon(name: "xmark", size: 10, tip: "Close, esc") { model.close() }
			}
			ScrollView {
				if text.isEmpty {
					Text("No message read from this session.").font(.system(size: 12)).foregroundStyle(Ink.dim)
						.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10)
				} else if let chunks {
					LazyVStack(alignment: .leading, spacing: 6) {
						ForEach(chunks) { Markdown(model: model, text: $0.text, base: agent.dir) }
					}
					.padding(.horizontal, 14).padding(.vertical, 10)
				}
			}
			.scrollIndicators(.visible)
			.frame(height: tall)
			.background(Thin())
			if !agent.questions.isEmpty {
				Rectangle().fill(Ink.line).frame(height: 1)
				ScrollView(.horizontal) {
					HStack(spacing: 5) {
						PanelHead<EmptyView>.caps("Open")
						ForEach(agent.questions, id: \.self) { entry in
							let part = Asking.parts(entry)
							Pill(title: part.label, on: false) {
								let draft = model.query
								model.close()
								Asking.shared.open(model, sid: agent.sid, feed: "", name: agent.name, questions: agent.questions, label: part.label, draft: draft)
							}
							.tip(part.label + " " + part.text + "\nClick opens it in the questions panel")
						}
					}
					.padding(.horizontal, 14)
				}
				.scrollIndicators(.never)
				.frame(height: 33)
			}
			Rectangle().fill(Ink.line).frame(height: 1)
			Reply(text: $model.query, hint: "Answer " + agent.name, tip: "Send to " + agent.name + ", ↩; ⌥↩ starts a new line", send: model.pick, close: model.close) {
				EmptyView()
			}
		}
		.modifier(Dialog(model: model, window: CGSize(width: wide, height: window.height), share: 1, least: 420, most: 760))
		.task(id: agent.sid + "\u{1f}\(text.utf8.count)") {
			chunks = nil
			guard !text.isEmpty else { return }
			let made = await Task.detached(priority: .userInitiated) { Answering.split(text) }.value
			chunks = made
		}
	}
}

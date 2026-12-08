import AppKit
import SwiftUI

struct Remark: View {
	let model: Model
	let note: Note
	var base = ""

	var body: some View {
		VStack(alignment: .leading, spacing: 1) {
			HStack(alignment: .firstTextBaseline, spacing: 6) {
				Image(systemName: note.question ? "questionmark.bubble" : "text.bubble").font(.system(size: 10)).foregroundStyle(note.question ? Ink.info : Ink.accent)
				Text(note.spot).font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(Ink.accent)
				Markdown(model: model, text: note.text, base: base)
				if !note.sent {
					Text("unsent").font(.system(size: 9)).foregroundStyle(Ink.dim)
				}
			}
			if !note.answer.isEmpty {
				Markdown(model: model, text: note.answer, base: base, color: Ink.dim).padding(.leading, 16)
			}
		}
	}
}

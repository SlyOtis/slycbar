import AppKit
import SwiftUI

struct Remark: View {
	let note: Note
	var base = ""

	var body: some View {
		VStack(alignment: .leading, spacing: 1) {
			HStack(alignment: .firstTextBaseline, spacing: 6) {
				Image(systemName: note.question ? "questionmark.bubble" : "text.bubble").font(.system(size: 10)).foregroundStyle(note.question ? Color(red: 0.34, green: 0.66, blue: 0.96) : Ink.accent)
				Text(note.spot).font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(Ink.accent)
				Markdown(text: note.text, base: base)
				if !note.sent {
					Text("unsent").font(.system(size: 9)).foregroundStyle(Ink.dim)
				}
			}
			if !note.answer.isEmpty {
				Markdown(text: note.answer, base: base).foregroundStyle(Ink.dim).padding(.leading, 16)
			}
		}
	}
}

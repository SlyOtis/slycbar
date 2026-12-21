import AppKit
import SwiftUI
import Chrome

struct PullComposer: View {
	@ObservedObject var remote: Remote
	let one: Pull
	var standing = false
	@State private var text = ""

	var verb: String {
		standing ? "comment" : remote.verb
	}

	var ready: Bool {
		(!standing && remote.blank) || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
	}

	func take() {
		guard !standing, !remote.draft.isEmpty else { return }
		text = remote.draft
		remote.draft = ""
	}

	func send() {
		guard ready else { return }
		if standing {
			remote.start("bottom", ["pulls", "comment", String(one.id)], "comment")
		}
		remote.send(one, remote.plan, text)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			ZStack(alignment: .topLeading) {
				if text.isEmpty {
					Text(standing ? "Write a comment on the pull request" : "Write the text of the " + verb).font(.system(size: 12)).foregroundStyle(Ink.dim.opacity(0.7)).padding(.leading, 5).padding(.top, 1).allowsHitTesting(false)
				}
				TextEditor(text: $text).font(.system(size: 12)).scrollContentBackground(.hidden).cursor(.iBeam).background(Thin(editor: true)).frame(minHeight: standing ? 44 : 56, maxHeight: 160)
			}
			HStack(spacing: 2) {
				Image(systemName: "text.bubble").font(.system(size: 10)).foregroundStyle(Ink.dim)
				Text("Sent to GitHub as the gh login when you press " + verb + (!standing && remote.blank ? "; the text is optional" : "")).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
				Spacer(minLength: 4)
				if standing {
					if !text.isEmpty {
						Icon(name: "xmark.circle", tip: "Clear the text") { text = "" }
					}
				} else {
					Icon(name: "xmark.circle", tip: "Cancel the " + verb) { remote.cancel() }
				}
				Icon(name: "paperplane.fill", on: ready, size: 13, tip: ready ? "Send the " + verb + " to GitHub" : "Write the text to send") { send() }
					.disabled(!ready)
			}
		}
		.padding(6)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
		.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(ready ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
		.onAppear(perform: take)
		.onChange(of: remote.draft) { take() }
		.onChange(of: remote.spot) { was, now in
			if standing, was == "bottom", now.isEmpty {
				text = ""
			}
		}
	}
}

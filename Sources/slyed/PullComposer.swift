import AppKit
import SwiftUI
import tray

struct PullComposer: View {
	@ObservedObject var remote: Remote
	let one: Pull
	@State private var text = ""

	var ready: Bool {
		remote.blank || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
	}

	func take() {
		guard !remote.draft.isEmpty else { return }
		text = remote.draft
		remote.draft = ""
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			TextEditor(text: $text).font(.system(size: 12)).scrollContentBackground(.hidden).cursor(.iBeam).background(Thin(editor: true)).frame(minHeight: 56, maxHeight: 160)
			HStack(spacing: 6) {
				Text("Sent to GitHub as the gh login when you press " + remote.verb + (remote.blank ? "; the text is optional" : "")).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
				Spacer(minLength: 4)
				Pill(title: "cancel", on: false) { remote.cancel() }
				Pill(title: remote.verb, on: ready) {
					if ready {
						remote.send(one, remote.plan, text)
					}
				}
			}
		}
		.padding(6)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
		.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.accent.opacity(0.45), lineWidth: 1))
		.onAppear(perform: take)
		.onChange(of: remote.draft) { take() }
	}
}

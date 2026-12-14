import AppKit
import SwiftUI

struct RemoteBar: View {
	var model: Model
	@ObservedObject var remote: Remote

	func label(_ icon: String, _ text: String, _ on: Bool) -> some View {
		Label(text, systemImage: icon).labelStyle(.titleAndIcon).font(.system(size: 11, weight: on ? .medium : .regular)).foregroundStyle(on ? Ink.accent : Ink.dim).lineLimit(1)
	}

	var body: some View {
		let shown = remote.shown
		HStack(spacing: 9) {
			Text(remote.filtered ? "\(shown.count) of \(remote.items.count)" : "\(remote.items.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
				.tip("The pull requests shown of all the pull requests read")
			Menu {
				ForEach(Remote.reasons, id: \.0) { one in
					Button(one.1) { remote.reason = one.0 }
				}
			} label: {
				label("person.crop.circle", remote.reason.isEmpty ? "reason" : Remote.reasons.first { $0.0 == remote.reason }?.1 ?? "reason", !remote.reason.isEmpty)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("Reason: why the pull request concerns you, authored, review requested, assigned or mentioned")
			Menu {
				ForEach([("", "every state"), ("open", "open"), ("merged", "merged"), ("closed", "closed")], id: \.0) { one in
					Button(one.1) { remote.state = one.0 }
				}
			} label: {
				label("circle.dashed", remote.state.isEmpty ? "state" : remote.state, !remote.state.isEmpty)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("State: open, merged or closed")
			Icon(name: "sparkle", on: remote.news, tip: "Only the pull requests with remote changes you have not looked at") { remote.news.toggle() }
			if remote.filtered {
				Icon(name: "xmark.circle", tip: "Clear every filter") { remote.clear() }
			}
			Icon(name: "arrow.clockwise", tip: "Read the pull requests from the store again") { remote.load() }
			if !remote.busy.isEmpty {
				ProgressView().controlSize(.small)
			}
		}
	}
}

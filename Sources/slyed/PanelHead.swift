import AppKit
import SwiftUI

// The title row of a floating panel, as the questions panel draws it: a tinted symbol, the title, a dim detail and the
// controls on the right, over a hairline.
struct PanelHead<Trailing: View>: View {
	let icon: String
	let title: String
	let detail: String
	var tint = Ink.accent
	@ViewBuilder let trailing: () -> Trailing

	static func caps(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
	}

	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: icon).font(.system(size: 12)).foregroundStyle(tint)
				Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
				Text(detail).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
				Spacer(minLength: 8)
				trailing()
			}
			.padding(.horizontal, 14).padding(.vertical, 10)
			Rectangle().fill(Ink.line).frame(height: 1)
		}
	}
}

// The answer field of a panel, as the questions panel's composer: the typed text over a row of controls with the send
// button on the right.
struct Reply<Controls: View>: View {
	@Binding var text: String
	let hint: String
	let tip: String
	var focus = 0
	let send: () -> Void
	let close: () -> Void
	@ViewBuilder let controls: () -> Controls
	@FocusState private var typing: Bool

	var body: some View {
		VStack(spacing: 4) {
			TextField(hint, text: $text, axis: .vertical)
				.textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 13)).lineLimit(1...6)
				.padding(.horizontal, 4).padding(.top, 4)
				.focused($typing)
				.onSubmit(send)
				.onKeyPress(.escape) {
					close()
					return .handled
				}
			HStack(spacing: 2) {
				controls()
				Spacer(minLength: 6)
				Verdict(accept: true, on: false, tip: tip, symbol: "paperplane.fill", action: send)
			}
		}
		.modifier(Composer(deep: 0))
		.padding(10)
		.onAppear { DispatchQueue.main.async { typing = true } }
		.onChange(of: focus) { _, _ in typing = true }
	}
}

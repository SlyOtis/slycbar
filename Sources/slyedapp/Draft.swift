import AppKit
import SwiftUI

struct Draft: View {
	@ObservedObject var pulse: Pulse
	@FocusState private var typing: Bool
	let hint: String
	let deep: Double

	var body: some View {
		TextField(hint, text: $pulse.draft, axis: .vertical)
			.textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 13)).lineLimit(1...(deep > 0 ? max(6, Int((deep - 160) / 17)) : 6))
			.padding(.horizontal, 4).padding(.top, 4)
			.frame(maxHeight: deep > 0 ? .infinity : nil, alignment: .topLeading)
			.focused($typing)
			.onKeyPress(keys: [.return]) { press in
				guard press.modifiers.isEmpty else { return .ignored }
				NSApp.sendAction(#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), to: nil, from: nil)
				return .handled
			}
			.onChange(of: pulse.focus) { _, _ in typing = true }
	}
}

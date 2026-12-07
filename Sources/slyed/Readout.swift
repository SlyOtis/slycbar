import AppKit
import SwiftUI

struct Readout: View {
	@ObservedObject var pulse: Pulse
	let cursor: Bool

	var body: some View {
		if cursor {
			Text(pulse.cursor)
		} else {
			ForEach(pulse.stats, id: \.self) { Text($0) }
		}
	}
}

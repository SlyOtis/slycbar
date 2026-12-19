import AppKit
import SwiftUI

struct Crew<Content: View>: View {
	@ObservedObject var tick: Tick
	@ViewBuilder let content: ([Agent]) -> Content

	var body: some View {
		content(tick.agents)
	}
}

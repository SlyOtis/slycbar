import AppKit
import SwiftUI

final class Tick: ObservableObject {
	@Published var agents: [Agent] = []
	@Published var aside: Set<String> = []
	@Published var meters: [Meter] = []
	@Published var account = ""

	var shown: [Agent] {
		agents.filter { !aside.contains($0.sid) }
	}
}

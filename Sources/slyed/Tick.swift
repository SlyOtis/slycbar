import AppKit
import SwiftUI

final class Tick: ObservableObject {
	@Published var agents: [Agent] = []
	@Published var meters: [Meter] = []
	@Published var account = ""
}

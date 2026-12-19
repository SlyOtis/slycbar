import AppKit
import SwiftUI

final class Pulse: ObservableObject {
	@Published var draft = ""
	@Published var stats: [String] = []
	@Published var cursor = ""
	@Published var zoom = 0.95
	@Published var mark = ""
	@Published var focus = 0
}

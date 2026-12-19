import AppKit
import SwiftUI

struct Standing: Equatable {
	static let systems = ["memory", "index", "tasks", "improve", "scout", "guard", "changelog", "design"]
	static let reach: [String: [String]] = ["path": ["index", "memory"], "node": ["index", "memory"], "session": ["memory"], "agent": ["memory"], "task": ["memory", "changelog"], "record": ["memory"], "draft": ["memory"], "image": ["design"], "board": ["design"], "item": ["scout"], "source": ["scout"]]
	var root = ""
	var state = ""
	var off: Set<String> = []
	var rules: [Ruling] = []

	func on(_ system: String) -> Bool {
		state == "on" && !off.contains(system)
	}

	func rule(_ kind: String, _ target: String) -> Ruling? {
		rules.first { $0.kind == kind && ($0.target == target || ["path", "node"].contains(kind) && target.hasPrefix($0.target + "/")) }
	}

	func leaves(_ kind: String, _ target: String, _ system: String) -> Bool {
		rule(kind, target).map { $0.systems.isEmpty || $0.systems.contains(system) } ?? false
	}
}

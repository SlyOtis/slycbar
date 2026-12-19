import AppKit
import SwiftUI

struct Feed: Identifiable, Equatable {
	let id: String
	let group: String
	let name: String
	let detail: String
	let model: String
	let busy: Bool
	let lines: [String]
	let touches: [Touch?]
	let questions: [String]
	let trees: Set<String>
	let files: [String]
	let tools: [String: Int]
}

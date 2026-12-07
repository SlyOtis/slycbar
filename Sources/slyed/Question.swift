import AppKit
import SwiftUI

struct Question: Identifiable {
	let id: Int
	let label: String
	let task: String
	let kind: String
	let domain: String
	let title: String
	let text: String
	var status = "pending"
	var answer = ""
	var why = ""
	var shape = "text"
	var choices: [String] = []

	var picks: [String] {
		shape == "yes-no" ? ["yes", "no"] : choices
	}

	var tint: Color {
		status == "answered" ? Color(red: 0.42, green: 0.78, blue: 0.56) : status == "skipped" ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.dim
	}

	var mark: String {
		status == "answered" ? "checkmark.circle.fill" : status == "skipped" ? "forward.circle.fill" : "circle.dashed"
	}
}

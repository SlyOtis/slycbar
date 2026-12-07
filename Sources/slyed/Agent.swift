import AppKit
import SwiftUI

struct Agent: Identifiable, Equatable {
	let id: Int
	let name: String
	let dir: String
	let status: String
	let files: [String]
	let acts: [String: String]
	let socket: String
	let last: String
	let questions: [String]
	let sid: String
	let logs: [String]

	var state: String {
		status == "busy" ? "working" : questions.isEmpty && status == "idle" ? "idle" : "blocked"
	}

	var why: String {
		if status == "busy" { return "the session reports busy" }
		if !questions.isEmpty { return questions.map { $0.components(separatedBy: "\t")[0] }.joined(separator: ", ") + " has no answer" }
		return "the session reports " + status
	}

	var color: Color {
		state == "working" ? Color(red: 0.95, green: 0.65, blue: 0.42) : state == "idle" ? Color.white.opacity(0.4) : Color(red: 0.92, green: 0.74, blue: 0.33)
	}
}

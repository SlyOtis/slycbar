import AppKit
import Core
import enum Kit.Agents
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
	let since: Double
	let check: Agents.Check?

	var state: String {
		!questions.isEmpty ? "blocked" : status == "busy" ? "working" : status == "idle" ? "idle" : "blocked"
	}

	var why: String {
		if !questions.isEmpty { return questions.map { $0.components(separatedBy: "\t")[0] }.joined(separator: ", ") + " has no answer" + (status == "busy" ? ", and work still runs in the background" : "") }
		if status == "busy" { return "the session reports busy" }
		return "the session reports " + status
	}

	var answer: Agents.Check? {
		status == "idle" ? check : nil
	}

	var color: Color {
		state == "working" ? Ink.busy : state == "idle" ? Color.white.opacity(0.4) : Ink.warn
	}
}

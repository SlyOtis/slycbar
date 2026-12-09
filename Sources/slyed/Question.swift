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
	var options: [String] = []
	var summary = ""
	var unchecked: [String] = []
	var project = ""
	var session = ""
	var agent = ""
	var at = ""
	var command = ""
	var link = ""
	var delivered = ""
	var point = ""
	var context = ""
	var turn = ""

	var said: String {
		guard !task.isEmpty, let lead = text.range(of: #"^(\[#"# + task + #"\]\([^)]*\)|#"# + task + #")[,:]?\s+"#, options: .regularExpression) else { return text }
		let rest = text[lead.upperBound...]
		return rest.prefix(1).uppercased() + rest.dropFirst()
	}

	var todo: Bool {
		shape == "todo"
	}

	var item: String {
		todo ? "todo" : shape == "decision" ? "decision" : shape == "draft" ? "draft" : "question"
	}

	var badge: String {
		todo ? "circle" : shape == "decision" ? "signpost.right" : shape == "draft" ? "tray.and.arrow.down" : "questionmark.circle"
	}

	var picks: [String] {
		shape == "yes-no" ? ["yes", "no"] : choices
	}

	var tint: Color {
		status == "answered" ? Ink.good : status == "skipped" ? Ink.bad : Ink.dim
	}

	var mark: String {
		status == "answered" ? (todo ? "checkmark.square.fill" : "checkmark.circle.fill") : status == "skipped" ? "forward.circle.fill" : todo ? "square" : "circle.dashed"
	}

	var when: String {
		guard let date = ISO8601DateFormatter().date(from: at) else { return String(at.prefix(10)) }
		let formatter = DateFormatter()
		formatter.dateFormat = Calendar.current.isDateInToday(date) ? "'today' HH:mm" : "d MMM HH:mm"
		return formatter.string(from: date)
	}
}

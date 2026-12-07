import AppKit
import SwiftUI

struct Hunk: Identifiable {
	let id: Int
	let change: Int
	let part: Int
	let side: String
	let line: Int
	let end: Int
	let rows: [[String: Any]]
	var status = "pending"
	var text = ""
	var sent = false
	var why = ""
	var on = true
	var added = 0
	var removed = 0
	var pairs = 0

	var label: String { "\(change + 1).\(part)" }

	var tint: Color {
		status == "accepted" ? Color(red: 0.42, green: 0.78, blue: 0.56) : status == "rejected" ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.dim
	}

	var mark: String {
		status == "accepted" ? "checkmark.circle.fill" : status == "rejected" ? "xmark.circle.fill" : "circle.dashed"
	}
}

import AppKit
import SwiftUI

struct LogLine: Identifiable, Equatable {
	let id: Int
	var text: String
	var route: String
	let task: Int
	let origin: String
	var status: String
	var comment: String

	var tint: Color {
		status == "accepted" ? Color(red: 0.42, green: 0.78, blue: 0.56) : status == "rejected" ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.dim
	}

	var mark: String {
		status == "accepted" ? "checkmark.circle.fill" : status == "rejected" ? "xmark.circle.fill" : "circle.dashed"
	}
}

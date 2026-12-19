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
		status == "accepted" ? Ink.good : status == "rejected" ? Ink.bad : Ink.dim
	}

	var mark: String {
		status == "accepted" ? "checkmark.circle.fill" : status == "rejected" ? "xmark.circle.fill" : "circle.dashed"
	}
}

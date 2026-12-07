import AppKit
import SwiftUI

struct Pin: Identifiable, Equatable {
	let id: Int
	let image: Int
	let n: Int
	let frame: CGRect
	let text: String
	var status: String
	let round: Int

	var tint: Color {
		status == "resolved" ? Color(red: 0.42, green: 0.78, blue: 0.56) : status == "present" ? Color(red: 1, green: 0.49, blue: 0.43) : status == "partial" ? Color(red: 0.92, green: 0.74, blue: 0.33) : Ink.dim
	}

	var mark: String {
		status == "resolved" ? "checkmark.circle.fill" : status == "present" ? "xmark.circle.fill" : status == "partial" ? "circle.lefthalf.filled" : "questionmark.circle"
	}
}

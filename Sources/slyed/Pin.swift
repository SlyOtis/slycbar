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
		status == "resolved" ? Ink.good : status == "present" ? Ink.bad : status == "partial" ? Ink.warn : Ink.dim
	}

	var mark: String {
		status == "resolved" ? "checkmark.circle.fill" : status == "present" ? "xmark.circle.fill" : status == "partial" ? "circle.lefthalf.filled" : "questionmark.circle"
	}
}

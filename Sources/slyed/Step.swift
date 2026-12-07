import AppKit
import SwiftUI

struct Step: Identifiable {
	let id: Int
	let title: String
	let why: String
	let path: String
	let proposed: String
	let base: String
	var status: String
	var notes: [Note]
	var added = 0
	var removed = 0
	var diff: [String] = []

	var tint: Color {
		status == "accepted" ? Color(red: 0.42, green: 0.78, blue: 0.56) : status == "rejected" ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.dim
	}

	var mark: String {
		status == "accepted" ? "checkmark.circle.fill" : status == "rejected" ? "xmark.circle.fill" : "circle.dashed"
	}
}

import AppKit
import SwiftUI

struct Step: Identifiable {
	let id: Int
	let title: String
	let why: String
	let path: String
	let proposed: String
	let base: String?
	var status: String
	var notes: [Note]
	var added = 0
	var removed = 0
	var diff: [String] = []

	var tint: Color {
		status == "accepted" ? Ink.good : status == "rejected" ? Ink.bad : Ink.dim
	}

	var mark: String {
		status == "accepted" ? "checkmark.circle.fill" : status == "rejected" ? "xmark.circle.fill" : "circle.dashed"
	}
}

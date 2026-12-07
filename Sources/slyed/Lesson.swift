import AppKit
import SwiftUI

struct Lesson: Identifiable, Equatable {
	let id: String
	let n: Int
	let store: String
	let q: String
	let a: String
	let c: String
	let k: [String]
	let session: String
	let transcript: String
	let turn: String
	let near: [String]
	let status: String
	let ref: String
	let reason: String
	let at: String

	var tint: Color {
		status == "accepted" || status == "superseded" ? Color(red: 0.42, green: 0.78, blue: 0.56) : status == "rejected" ? Color(red: 1, green: 0.49, blue: 0.43) : status == "auto" ? Color(red: 0.34, green: 0.66, blue: 0.96) : Ink.dim
	}

	var mark: String {
		status == "accepted" ? "checkmark.circle.fill" : status == "superseded" ? "arrow.triangle.2.circlepath.circle.fill" : status == "rejected" ? "xmark.circle.fill" : status == "auto" ? "bolt.circle.fill" : "circle.dashed"
	}
}

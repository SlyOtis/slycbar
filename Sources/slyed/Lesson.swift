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
		status == "accepted" || status == "superseded" ? Ink.good : status == "rejected" ? Ink.bad : status == "auto" ? Ink.info : Ink.dim
	}

	var mark: String {
		status == "accepted" ? "checkmark.circle.fill" : status == "superseded" ? "arrow.triangle.2.circlepath.circle.fill" : status == "rejected" ? "xmark.circle.fill" : status == "auto" ? "bolt.circle.fill" : "circle.dashed"
	}
}

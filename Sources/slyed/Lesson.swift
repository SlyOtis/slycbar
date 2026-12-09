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

	var asked: Question {
		Question(id: n, label: "d\(n)", task: "", kind: "draft", domain: c, title: q, text: q, answer: a, why: reason, shape: "draft", project: (store as NSString).lastPathComponent, session: session, at: at)
	}
}

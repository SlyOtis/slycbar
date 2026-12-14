import AppKit
import SwiftUI

struct Pull: Identifiable, Equatable {
	let id: Int
	let repo: String
	let number: Int
	let title: String
	let state: String
	let draft: Bool
	let author: String
	let url: String
	let head: String
	let base: String
	let additions: Int
	let deletions: Int
	let files: Int
	let reasons: [String]
	let updated: String
	let comments: Int
	let unseen: Int

	var label: String { repo + "#\(number)" }
}

struct PullNote: Identifiable, Equatable {
	let id: Int
	let kind: String
	let author: String
	let body: String
	let state: String
	let path: String
	let line: Int
	let url: String
	let created: String
	let unseen: Bool
}

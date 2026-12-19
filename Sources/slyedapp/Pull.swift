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
	let created: String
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
	let side: String
	let replyTo: String
	let remote: String
}

struct PullRow: Identifiable, Equatable {
	let id: Int
	let t: String
	let a: Int
	let b: Int
	let s: String
}

struct PullHunk: Identifiable, Equatable {
	let id: Int
	let head: String
	let rows: [PullRow]
}

struct PullFile: Identifiable, Equatable {
	let id: Int
	let path: String
	let previous: String
	let status: String
	let additions: Int
	let deletions: Int
	let hunks: [PullHunk]
}

struct PullInfo: Equatable {
	var mergeState = ""
	var labels: [String] = []
	var assignees: [String] = []
	var requested: [String] = []
	var checks: [[String]] = []
	var mergedAt = ""
	var closedAt = ""
	var mergedBy = ""
}

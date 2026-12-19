import AppKit
import SwiftUI

struct Worktree: Identifiable, Equatable {
	var id: String { path }
	let repo: String
	let path: String
	let branch: String
	let subject: String
	let primary: String
	let age: String
	let at: Date
	let ahead: Int
	let behind: Int
	let merged: Bool
	let dirty: Int
	let prunable: Bool
	let stale: Bool
	let task: Int
	let status: String

	var state: String {
		prunable ? "prunable" : stale ? "stale" : dirty > 0 ? "dirty" : merged ? "merged" : "work"
	}
}

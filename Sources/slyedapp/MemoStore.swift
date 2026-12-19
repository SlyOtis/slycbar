import AppKit
import SwiftUI

struct MemoStore: Identifiable, Equatable {
	let id: String
	let repo: String
	let label: String
	let rows: Int
	var parent = ""
	var task = ""
	var projects: [String: Int] = [:]
	var auto = false
	var waiting = 0
}

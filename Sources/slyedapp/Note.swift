import AppKit
import SwiftUI

struct Note: Identifiable {
	let id: Int
	let side: String
	let line: Int
	let end: Int
	let text: String
	var question = false
	var answer = ""
	var change = -1
	var sent = false
	var status = ""

	var spot: String {
		(status.isEmpty ? "" : status + " ") + (side == "change" ? "the whole change" : side == "plan" ? (change >= 0 ? "the plan, at change \(change + 1)" : "the plan") : (side == "base" ? "current " : "proposed ") + "\(line)" + (end > line ? "-\(end)" : ""))
	}
}

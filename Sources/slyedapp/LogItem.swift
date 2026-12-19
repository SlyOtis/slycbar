import AppKit
import SwiftUI

struct LogItem: Identifiable, Equatable {
	let id: Int
	let kind: String
	let domain: String
	let title: String
	let result: String
	var included: Bool
	let commits: [LogCommit]
}

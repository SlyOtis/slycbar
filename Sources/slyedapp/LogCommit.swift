import AppKit
import SwiftUI

struct LogCommit: Identifiable, Equatable {
	let id: String
	let subject: String
	let author: String
	let at: String
	let files: [String]
}

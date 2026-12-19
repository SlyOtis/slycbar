import AppKit
import SwiftUI

struct Commit: Identifiable, Equatable {
	let id: String
	let subject: String
	let who: String
	let when: String
	var repo = ""
	var refs = ""
	var files: [String] = []
	var at = 0.0
}

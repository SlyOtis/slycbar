import AppKit
import SwiftUI

struct Card: Identifiable, Equatable {
	let id: String
	let repo: String
	let number: String
	let title: String
	let kind: String
	let domain: String
	let status: String
	let tree: String
	let session: String
	let updated: Date
	let questions: Int
}

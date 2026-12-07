import AppKit
import SwiftUI

struct Waiting: Identifiable, Equatable {
	let id: String
	let title: String
	let pending: Int
	let agent: String
	let repo: String
}

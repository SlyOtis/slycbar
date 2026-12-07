import AppKit
import SwiftUI

struct Move: Identifiable, Equatable {
	let id: String
	let card: String
	let number: String
	let title: String
	let domain: String
	let from: String
	let to: String
	let at: Date
}

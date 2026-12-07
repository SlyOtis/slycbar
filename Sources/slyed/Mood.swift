import AppKit
import SwiftUI

struct Mood: Identifiable, Equatable {
	let id: Int
	let name: String
	let kind: String
	let round: Int
	let images: Int
}

import AppKit
import SwiftUI

struct Concept: Identifiable, Equatable {
	let id: Int
	let name: String
	let chosen: Bool
	let palette: [String]
	var look: Look
	let takes: [Int: [String]]
}

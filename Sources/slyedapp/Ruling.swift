import AppKit
import SwiftUI

struct Ruling: Identifiable, Equatable {
	let id: Int
	let kind: String
	let target: String
	let systems: [String]
}

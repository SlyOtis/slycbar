import AppKit
import SwiftUI

struct Node: Identifiable {
	let path: String
	let depth: Int
	let dir: Bool
	var id: String { path }
}

import AppKit
import SwiftUI

struct Change: Identifiable {
	let path: String
	let staged: String
	let work: String
	var id: String { path }
	var conflict: Bool { staged == "U" || work == "U" || (staged == "A" && work == "A") || (staged == "D" && work == "D") }
}

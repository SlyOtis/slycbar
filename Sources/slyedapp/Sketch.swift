import AppKit
import SwiftUI

struct Sketch: Identifiable, Equatable {
	let id: String
	let kind: String
	let label: String
	var image = 0
	var width = 1
	var height = 1
	var path = ""
	var line = 0
	var group = ""
	var captures = 0
	var revisions = 0
}

struct Capture: Identifiable, Equatable {
	let id: Int
	let round: Int
	let at: String
}

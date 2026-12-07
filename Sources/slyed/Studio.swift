import AppKit
import SwiftUI

final class Studio: ObservableObject {
	static let takes = ["palette", "type", "layout", "motion", "components"]
	@Published var store = ""
	@Published var boards: [Mood] = []
	@Published var shots: [Shot] = []
	@Published var concepts: [Concept] = []
	@Published var board = 0
	@Published var part = "grid"
	@Published var at = -1
	@Published var picked: Set<Int> = []
	@Published var zoom = 150.0
	@Published var opened = 0
	@Published var region: CGRect?
	@Published var concept = 0
	@Published var compare: Set<Int> = []
	@Published var look = Look()
	@Published var busy = ""
	var load: () -> Void = {}
	var add: ([String]) -> Void = { _ in }
	var drop: ([NSItemProvider]) -> Void = { _ in }
	var paste: () -> Void = {}
	var files: () -> Void = {}
	var make: () -> Void = {}
	var take: (Int, Int, [String]) -> Void = { _, _, _ in }
	var finding: (Int, String) -> Void = { _, _ in }
	var pin: () -> Void = {}
	var round: () -> Void = {}
	var keep: () -> Void = {}
	var remove: () -> Void = {}

	var shown: [Shot] {
		shots.filter { $0.board == board }
	}

	var pins: [Pin] {
		shown.flatMap(\.pins).sorted { $0.n < $1.n }
	}

	var current: Concept? {
		concepts.first { $0.id == concept }
	}

	var mood: Mood? {
		boards.first { $0.id == board }
	}

	var count: Int {
		part == "grid" ? shown.count : part == "findings" ? pins.count : part == "concepts" ? concepts.count : 0
	}

	var compared: [Concept] {
		let set = concepts.filter { compare.contains($0.id) }
		return Array((set.count >= 2 ? set : concepts).prefix(4))
	}
}

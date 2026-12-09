import AppKit
import SwiftUI

struct Find: Identifiable, Equatable {
	let id: Int
	let source: String
	let kind: String
	let title: String
	let url: String
	let link: String
	let image: String
	let score: Int
	let description: String
	let language: String
	let topics: [String]
	var mark: String
	let note: String
	let first: String
	let history: [Int]
	let growth: Double
	let week: Int
	var taking = 0
}

extension Find {
	static let parts = ["what it is", "already in slycbar", "worth taking", "not for us"]

	func ticket(_ point: String) -> String {
		String(id) + "\t" + point
	}

	func points(_ part: String) -> [String] {
		var inside = false
		var found: [String] = []
		for line in note.split(separator: "\n") {
			let plain = line.trimmingCharacters(in: CharacterSet(charactersIn: "#*_- \t"))
			if let heading = Find.parts.first(where: { plain.lowercased().hasPrefix($0) }) {
				inside = heading == part
				if inside {
					found.append(String(plain.dropFirst(heading.count)).trimmingCharacters(in: CharacterSet(charactersIn: ":*_.- \t")))
				}
				continue
			}
			if inside {
				found.append(String(line).replacing(#/^\s*([-*•]|\d+[.)])\s+/#, with: "").trimmingCharacters(in: CharacterSet(charactersIn: "#_- \t")))
			}
		}
		return found.filter { point in !point.isEmpty && !["none", "nothing", "n/a"].contains(where: { point.lowercased().hasPrefix($0) }) }
	}
}

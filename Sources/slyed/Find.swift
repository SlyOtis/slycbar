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
}

extension Find {
	static let parts = ["what it is", "already in slycbar", "worth taking", "not for us"]

	func points(_ part: String) -> Int {
		var inside = false
		var count = 0
		for line in note.split(separator: "\n") {
			let text = line.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "#*_- \t"))
			if let heading = Find.parts.first(where: { text.hasPrefix($0) }) {
				inside = heading == part
				let rest = text.dropFirst(heading.count).trimmingCharacters(in: CharacterSet(charactersIn: ":*_.- \t"))
				count += inside && !rest.isEmpty && !["none", "nothing", "n/a"].contains(where: { rest.hasPrefix($0) }) ? 1 : 0
				continue
			}
			let raw = line.trimmingCharacters(in: .whitespaces)
			guard inside, let first = raw.first, first.isNumber || "-*•".contains(first) else { continue }
			let body = raw.lowercased().drop { $0.isNumber || ".)-*• ".contains($0) }
			count += body.isEmpty || ["none", "nothing", "n/a"].contains(where: { body.hasPrefix($0) }) ? 0 : 1
		}
		return count
	}
}

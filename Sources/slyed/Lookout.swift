import AppKit
import SwiftUI

final class Lookout: ObservableObject {
	static let marks = [("", "every mark"), ("look", "to look at"), ("analysed", "analysed"), ("seen", "seen"), ("none", "unmarked")]
	@Published var items: [Find] = []
	@Published var query = ""
	@Published var ranks: [Int: Double] = [:]
	@Published var source = ""
	@Published var mark = ""
	@Published var order = "new"
	@Published var at = -1
	@Published var busy = ""
	var load: () -> Void = {}
	var seek: () -> Void = {}
	var open: (Find) -> Void = { _ in }
	var board: (Find) -> Void = { _ in }
	var analyse: (Find) -> Void = { _ in }

	var sources: [String] {
		Array(Set(items.map { $0.source.components(separatedBy: " ").prefix(2).joined(separator: " ") })).sorted()
	}

	var shown: [Find] {
		let list = items.filter { item in
			(source.isEmpty || item.source.hasPrefix(source)) && (mark.isEmpty || (mark == "none" ? item.mark.isEmpty : item.mark == mark)) && (query.trimmingCharacters(in: .whitespaces).isEmpty || ranks[item.id] != nil)
		}
		if !ranks.isEmpty, !query.trimmingCharacters(in: .whitespaces).isEmpty {
			return list.sorted { (ranks[$0.id] ?? 0) > (ranks[$1.id] ?? 0) }
		}
		switch order {
		case "rising": return list.sorted { ($0.growth, $0.score) > ($1.growth, $1.score) }
		case "top": return list.sorted { $0.score > $1.score }
		default: return list.sorted { ($0.first, $0.score) > ($1.first, $1.score) }
		}
	}
}

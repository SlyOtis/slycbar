import AppKit
import SwiftUI

final class Lookout: ObservableObject {
	static let marks = [("", "every mark"), ("look", "to look at"), ("analysed", "analysed"), ("seen", "seen"), ("none", "unmarked")]
	static let meanings = ["look": "Marked to look at: kept for a closer look", "analysed": "Analysed: the findings note is written", "seen": "Seen: read and left", "dropped": "Dropped: left out of the list from the next load"]
	static let analyses = [("", "any analysis"), ("analysed", "analysed"), ("open", "not analysed"), ("taking", "worth taking"), ("nothing", "only not for us")]
	static let reaches = [(0, "any stars"), (100, "100+ stars"), (1000, "1 000+ stars"), (10000, "10 000+ stars"), (100000, "100 000+ stars")]
	@Published var items: [Find] = []
	@Published var query = ""
	@Published var ranks: [Int: Double] = [:]
	@Published var source = "" { didSet { at = -1 } }
	@Published var mark = "" { didSet { at = -1 } }
	@Published var language = "" { didSet { at = -1 } }
	@Published var tags: Set<String> = [] { didSet { at = -1 } }
	@Published var analysis = "" { didSet { at = -1 } }
	@Published var stars = 0 { didSet { at = -1 } }
	@Published var rising = false { didSet { at = -1 } }
	@Published var order = "relevance" { didSet { at = -1 } }
	@Published var at = -1
	@Published var busy = ""
	@Published var taken: Set<String> = []
	var columns = 1
	var load: () -> Void = {}
	var seek: () -> Void = {}
	var open: (Find) -> Void = { _ in }
	var board: (Find) -> Void = { _ in }
	var analyse: (Find) -> Void = { _ in }
	var take: (Find, String) -> Void = { _, _ in }

	var sources: [String] {
		Array(Set(items.map { $0.source.components(separatedBy: " ").prefix(2).joined(separator: " ") })).sorted()
	}

	var languages: [String] {
		Dictionary(grouping: items.map(\.language).filter { !$0.isEmpty }, by: { $0 }).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.map(\.key)
	}

	var topics: [String] {
		Array(Dictionary(grouping: items.flatMap(\.topics).filter { !$0.isEmpty }, by: { $0 }).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.prefix(40).map(\.key))
	}

	var filtered: Bool {
		!source.isEmpty || !mark.isEmpty || !language.isEmpty || !tags.isEmpty || !analysis.isEmpty || stars > 0 || rising
	}

	func clear() {
		source = ""
		mark = ""
		language = ""
		tags = []
		analysis = ""
		stars = 0
		rising = false
	}

	var shown: [Find] {
		let list = items.filter { item in
			(source.isEmpty || item.source.hasPrefix(source)) && (mark.isEmpty || (mark == "none" ? item.mark.isEmpty : item.mark == mark)) && (language.isEmpty || item.language == language) && tags.isSubset(of: item.topics)
				&& (query.trimmingCharacters(in: .whitespaces).isEmpty || ranks[item.id] != nil)
		}.filter { item in
			item.score >= stars && (!rising || item.growth > 0)
		}.filter { item in
			switch analysis {
			case "analysed": return !item.note.isEmpty
			case "open": return item.note.isEmpty
			case "taking": return !item.points("worth taking").isEmpty
			case "nothing": return !item.note.isEmpty && item.points("worth taking").isEmpty
			default: return true
			}
		}
		if !ranks.isEmpty, !query.trimmingCharacters(in: .whitespaces).isEmpty {
			return list.sorted { (ranks[$0.id] ?? 0) > (ranks[$1.id] ?? 0) }
		}
		switch order {
		case "relevance":
			let taking = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0.points("worth taking").count) })
			return list.sorted { (taking[$0.id] ?? 0 > 0 ? 1 : 0, $0.score, $0.growth) > (taking[$1.id] ?? 0 > 0 ? 1 : 0, $1.score, $1.growth) }
		case "rising": return list.sorted { ($0.growth, $0.score) > ($1.growth, $1.score) }
		case "top": return list.sorted { $0.score > $1.score }
		default: return list.sorted { ($0.first, $0.score) > ($1.first, $1.score) }
		}
	}
}

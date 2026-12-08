import AppKit
import SwiftUI

final class Lookout: ObservableObject {
	static let marks = [("", "every mark"), ("look", "to look at"), ("analysed", "analysed"), ("seen", "seen"), ("none", "unmarked")]
	static let analyses = [("", "any analysis"), ("analysed", "analysed"), ("open", "not analysed"), ("taking", "worth taking"), ("nothing", "only not for us")]
	@Published var items: [Find] = []
	@Published var query = ""
	@Published var ranks: [Int: Double] = [:]
	@Published var source = ""
	@Published var mark = ""
	@Published var language = ""
	@Published var topic = ""
	@Published var analysis = ""
	@Published var order = "relevance"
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

	var languages: [String] {
		Dictionary(grouping: items.map(\.language).filter { !$0.isEmpty }, by: { $0 }).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.map(\.key)
	}

	var topics: [String] {
		Array(Dictionary(grouping: items.flatMap(\.topics).filter { !$0.isEmpty }, by: { $0 }).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.prefix(40).map(\.key))
	}

	var shown: [Find] {
		let list = items.filter { item in
			(source.isEmpty || item.source.hasPrefix(source)) && (mark.isEmpty || (mark == "none" ? item.mark.isEmpty : item.mark == mark)) && (language.isEmpty || item.language == language) && (topic.isEmpty || item.topics.contains(topic))
				&& (query.trimmingCharacters(in: .whitespaces).isEmpty || ranks[item.id] != nil)
		}.filter { item in
			switch analysis {
			case "analysed": return !item.note.isEmpty
			case "open": return item.note.isEmpty
			case "taking": return item.points("worth taking") > 0
			case "nothing": return !item.note.isEmpty && item.points("worth taking") == 0
			default: return true
			}
		}
		if !ranks.isEmpty, !query.trimmingCharacters(in: .whitespaces).isEmpty {
			return list.sorted { (ranks[$0.id] ?? 0) > (ranks[$1.id] ?? 0) }
		}
		switch order {
		case "relevance":
			let taking = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0.points("worth taking")) })
			return list.sorted { (taking[$0.id] ?? 0 > 0 ? 1 : 0, $0.score, $0.growth) > (taking[$1.id] ?? 0 > 0 ? 1 : 0, $1.score, $1.growth) }
		case "rising": return list.sorted { ($0.growth, $0.score) > ($1.growth, $1.score) }
		case "top": return list.sorted { $0.score > $1.score }
		default: return list.sorted { ($0.first, $0.score) > ($1.first, $1.score) }
		}
	}
}

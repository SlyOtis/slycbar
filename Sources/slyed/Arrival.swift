import Foundation

struct Arrival {
	static let hold = 0.6
	static let span = 4.0
	static let cap = 4000

	var lines: Set<Int>
	var gaps: Set<Int>
	var born = Date()

	func alpha(_ now: Date) -> Double {
		let age = now.timeIntervalSince(born)
		return age <= Arrival.hold ? 1 : max(0, 1 - (age - Arrival.hold) / (Arrival.span - Arrival.hold))
	}

	func moved(_ map: [Int?]) -> Arrival? {
		func place(_ line: Int) -> Int? { line >= 1 && line <= map.count ? map[line - 1].map { $0 + 1 } : nil }
		let kept = Arrival(lines: Set(lines.compactMap(place)), gaps: Set(gaps.compactMap(place)), born: born)
		return kept.lines.isEmpty && kept.gaps.isEmpty ? nil : kept
	}

	func summary(_ total: Int) -> (first: Int, text: String) {
		let all = lines.union(gaps.map { min($0, total) }).sorted()
		var parts: [String] = []
		var start = all[0]
		var last = all[0]
		for line in all.dropFirst() {
			if line == last + 1 {
				last = line
				continue
			}
			parts.append(start == last ? "\(start)" : "\(start)–\(last)")
			start = line
			last = line
		}
		parts.append(start == last ? "\(start)" : "\(start)–\(last)")
		return (all[0], (all.count == 1 ? "line " : "lines ") + parts.prefix(6).joined(separator: ", ") + (parts.count > 6 ? "…" : ""))
	}

	static func compare(_ before: String, _ after: String) -> (arrival: Arrival, map: [Int?])? {
		guard before != after else { return nil }
		let old = before.split(separator: "\n", omittingEmptySubsequences: false)
		let new = after.split(separator: "\n", omittingEmptySubsequences: false)
		var head = 0
		while head < old.count, head < new.count, old[head] == new[head] { head += 1 }
		var tail = 0
		while tail < old.count - head, tail < new.count - head, old[old.count - 1 - tail] == new[new.count - 1 - tail] { tail += 1 }
		let gone = Array(old[head..<old.count - tail])
		let came = Array(new[head..<new.count - tail])
		var map = [Int?](repeating: nil, count: old.count)
		for at in 0..<head { map[at] = at }
		for at in 0..<tail { map[old.count - 1 - at] = new.count - 1 - at }
		var lines = Set<Int>()
		var gaps = Set<Int>()
		if gone.count > cap || came.count > cap {
			lines = Set((0..<came.count).map { head + $0 + 1 })
			if came.isEmpty { gaps.insert(head + 1) }
			return (Arrival(lines: lines, gaps: gaps), map)
		}
		let change = came.difference(from: gone)
		var removed = Set<Int>()
		var inserted = Set<Int>()
		for step in change {
			switch step {
			case .remove(let at, _, _): removed.insert(at)
			case .insert(let at, _, _): inserted.insert(at)
			}
		}
		var was = 0
		var now = 0
		while was < gone.count || now < came.count {
			if was < gone.count, removed.contains(was) {
				gaps.insert(head + now + 1)
				was += 1
			} else if now < came.count, inserted.contains(now) {
				lines.insert(head + now + 1)
				now += 1
			} else {
				guard was < gone.count, now < came.count else { break }
				map[head + was] = head + now
				was += 1
				now += 1
			}
		}
		return (Arrival(lines: lines, gaps: gaps.filter { !lines.contains($0) }), map)
	}
}

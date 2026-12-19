import Foundation
import Kit
import Store

// The source behind a selector on a running page, as lcp's `code selector get` found it: the words of the selector
// counted in each file, here the files the index holds for the project in a language that renders markup.
enum Code {
	static let usage = "usage: slybar code selector <selector>"
	static let rendering: Set<String> = ["ts", "js", "vue", "svelte", "swift", "go", "rust"]

	static func run(_ args: [String]) -> Int32 {
		switch args.first ?? "" {
		case "selector": return selector(Array(args.dropFirst()))
		default: return Base.fail(usage, 2)
		}
	}

	// The steps a selector keeps to the picked element, counted from it: 0 for its own step, 1 for its parent and so
	// on; a selector need not start at the root, slyb's starts at the nearest id or unique ancestor.
	static let near = 2

	// Classes, ids, element and attribute names of a selector, each once at its step nearest the element, with `#` or
	// `.` when it was marked so; pseudo classes and their arguments are dropped, and each group of a list ends at step 0.
	static func tokens(_ selector: String) -> [(name: String, mark: String, step: Int)] {
		let plain = selector.replacing(#/::?[A-Za-z-]+(\([^)]*\))?/#, with: " ")
		var held: [String: (mark: String, step: Int, at: Int)] = [:]
		for group in plain.split(separator: ",") {
			let steps = group.split { " \t\n>+~".contains($0) }
			for (at, compound) in steps.enumerated() {
				for found in compound.matches(of: #/([#.]?)([A-Za-z_][A-Za-z0-9_-]+)/#) {
					let name = String(found.2)
					let step = steps.count - 1 - at
					if held[name].map({ step < $0.step }) ?? true { held[name] = (String(found.1), step, held[name]?.at ?? held.count) }
				}
			}
		}
		return held.sorted { $0.value.at < $1.value.at }.map { ($0.key, $0.value.mark, $0.value.step) }
	}

	static func inside(_ byte: UInt8) -> Bool {
		(48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte) || byte == 95 || byte == 45
	}

	// The offset of the first place the name stands as a whole word, a class name with its dashes.
	static func word(_ data: Data, _ name: String) -> Int? {
		let needle = Data(name.utf8)
		var from = data.startIndex
		while from < data.endIndex, let found = data.range(of: needle, in: from..<data.endIndex) {
			let before = found.lowerBound > data.startIndex ? data[found.lowerBound - 1] : 32
			let after = found.upperBound < data.endIndex ? data[found.upperBound] : 32
			if !inside(before), !inside(after) { return found.lowerBound }
			from = found.lowerBound + 1
		}
		return nil
	}

	// Files ranked by how many words of the selector they hold, ids and classes before element names, at most eight;
	// the line is the first place of the word the fewest files hold, an id before a class before an element.
	static func located(_ store: Store, _ project: Int, _ root: String, _ selector: String) -> [(path: String, line: Int, found: [String])] {
		let wanted = tokens(selector)
		guard !wanted.isEmpty else { return [] }
		var hits: [(path: String, data: Data, at: [String: Int])] = []
		for file in store.rows("SELECT path, language FROM files WHERE project_id = ? ORDER BY path", [project]) where rendering.contains(file.text(1)) {
			guard let data = FileManager.default.contents(atPath: root + "/" + file.text(0)) else { continue }
			var at: [String: Int] = [:]
			for token in wanted {
				if let place = word(data, token.name) { at[token.name] = place }
			}
			if !at.isEmpty { hits.append((file.text(0), data, at)) }
		}
		var spread: [String: Int] = [:]
		hits.forEach { $0.at.keys.forEach { spread[$0, default: 0] += 1 } }
		let marks = Dictionary(wanted.map { ($0.name, $0.mark) }, uniquingKeysWith: { first, _ in first })
		let steps = Dictionary(wanted.map { ($0.name, $0.step) }, uniquingKeysWith: { first, _ in first })
		func weight(_ name: String) -> Int { marks[name] == "#" ? 2 : marks[name] == "." ? 1 : 0 }
		func before(_ a: String, _ b: String) -> Bool {
			let (x, y) = (steps[a] ?? 0, steps[b] ?? 0)
			return x != y ? x < y : weight(a) != weight(b) ? weight(a) > weight(b) : spread[a] != spread[b] ? spread[a] ?? 0 < spread[b] ?? 0 : a < b
		}
		let ranked = hits.map { hit -> (path: String, line: Int, found: [String], key: [Int]) in
			let found = hit.at.keys.sorted(by: before)
			let place = hit.at[found[0]] ?? 0
			let line = hit.data[hit.data.startIndex..<place].reduce(1) { $0 + ($1 == 10 ? 1 : 0) }
			let last = found.filter { (steps[$0] ?? 0) < near }
			return (hit.path, line, found, [last.filter { weight($0) > 0 }.count, last.count, found.count, found.filter { weight($0) > 0 }.count])
		}.sorted { $0.key != $1.key ? $0.key.lexicographicallyPrecedes($1.key, by: >) : $0.path < $1.path }
		return ranked.prefix(8).map { ($0.path, $0.line, $0.found) }
	}

	static func selector(_ args: [String]) -> Int32 {
		let given = args.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
		guard !given.isEmpty else { return Base.fail(usage, 2) }
		guard !tokens(given).isEmpty else { return Base.fail("code: nothing to look for in: \(given)", 2) }
		let top = Index.root(FileManager.default.currentDirectoryPath)
		guard let (store, project) = Index.opened(top) else { return 1 }
		let found = located(store, project, top, given)
		guard !found.isEmpty else {
			Base.say("code: no indexed file holds a word of \(given); slybar index takes in files added since")
			return 1
		}
		let count = tokens(given).count
		found.forEach { Base.say("\($0.path):\($0.line)  \($0.found.count) of \(count) of the selector: " + $0.found.joined(separator: " ")) }
		return 0
	}
}

import AppKit
import SwiftUI

struct Touch: Equatable {
	struct Piece: Equatable {
		let mark: String
		let text: String
	}

	static let cap = 40
	let path: String
	let base: Int?
	let anchor: String
	let head: Int
	let read: Bool
	let range: String
	let first: Int
	let count: Int
	let pieces: [Piece]
	let added: Int
	let removed: Int
	let cut: Int

	static func make(_ tool: String, _ input: [String: Any]) -> Touch? {
		guard let path = input["file_path"] as? String, path.hasPrefix("/") else { return nil }
		if tool == "Read" {
			let offset = input["offset"] as? Int ?? 0
			let limit = input["limit"] as? Int ?? 0
			let first = max(offset, 1)
			let range = offset == 0 && limit == 0 ? "all" : limit > 0 ? "\(first)–\(first + limit - 1)" : "\(first)–end"
			return Touch(path: path, base: first, anchor: "", head: 0, read: true, range: range, first: first, count: limit, pieces: [], added: 0, removed: 0, cut: 0)
		}
		let edits: [(String, String)]
		switch tool {
		case "Edit": edits = [(input["old_string"] as? String ?? "", input["new_string"] as? String ?? "")]
		case "MultiEdit": edits = (input["edits"] as? [[String: Any]] ?? []).map { ($0["old_string"] as? String ?? "", $0["new_string"] as? String ?? "") }
		case "Write": edits = [("", input["content"] as? String ?? "")]
		default: return nil
		}
		func rows(_ text: String) -> [String] {
			guard !text.isEmpty else { return [] }
			let all = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
			return text.hasSuffix("\n") ? Array(all.dropLast()) : all
		}
		var pieces: [Piece] = []
		var added = 0
		var removed = 0
		var kept = (old: 0, new: 0)
		var anchor = ""
		var lead = 0
		for (at, edit) in edits.enumerated() {
			var old = rows(edit.0)
			var new = rows(edit.1)
			var head = 0
			while head < min(old.count, new.count), old[head] == new[head] { head += 1 }
			var tail = 0
			while tail < min(old.count, new.count) - head, old[old.count - 1 - tail] == new[new.count - 1 - tail] { tail += 1 }
			old = Array(old[head..<old.count - tail])
			new = Array(new[head..<new.count - tail])
			if at == 0, tool != "Write" {
				anchor = edit.1
				lead = head
			}
			removed += old.count
			added += new.count
			for text in old.prefix(max(cap - kept.old, 0)) {
				pieces.append(Piece(mark: "-", text: text))
				kept.old += 1
			}
			for text in new.prefix(max(cap - kept.new, 0)) {
				pieces.append(Piece(mark: "+", text: text))
				kept.new += 1
			}
		}
		return Touch(path: path, base: tool == "Write" ? 1 : nil, anchor: anchor, head: lead, read: false, range: "", first: 0, count: 0, pieces: pieces, added: added, removed: removed, cut: removed - kept.old + added - kept.new)
	}

	var line: Int? {
		guard !anchor.isEmpty, let text = try? String(contentsOfFile: path, encoding: .utf8), let found = text.range(of: anchor) else { return base }
		return text[..<found.lowerBound].filter { $0 == "\n" }.count + 1 + head
	}

	func listed() -> [Piece] {
		guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [Piece(mark: "", text: "the file is gone")] }
		let all = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
		let rows = text.hasSuffix("\n") ? Array(all.dropLast()) : all
		let start = first - 1
		guard start < rows.count else { return [Piece(mark: "", text: "the file has no line \(first) now")] }
		let end = count > 0 ? min(start + count, rows.count) : rows.count
		let shown = min(end - start, Touch.cap)
		var found = (start..<start + shown).map { Piece(mark: "\($0 + 1)", text: rows[$0]) }
		if end - start > shown {
			found.append(Piece(mark: "", text: "\(end - start - shown) more lines not shown"))
		}
		return found
	}
}

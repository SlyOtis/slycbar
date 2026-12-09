import AppKit
import SwiftUI

struct Markdown: View {
	let model: Model
	let text: String
	var base = ""
	var scale = 1.0
	var color = Ink.fg

	struct Block: Identifiable {
		let id: Int
		let kind: String
		let mark: String
		let text: String
	}

	var blocks: [Block] {
		var out: [Block] = []
		var code: [String]?
		for raw in text.components(separatedBy: "\n") {
			let line = raw.trimmingCharacters(in: .whitespaces)
			if line.hasPrefix("```") {
				if let lines = code {
					out.append(Block(id: out.count, kind: "code", mark: "", text: lines.joined(separator: "\n")))
					code = nil
				} else {
					code = []
				}
				continue
			}
			if code != nil {
				code?.append(raw)
				continue
			}
			if line.isEmpty { continue }
			if line.hasPrefix("|"), line.hasSuffix("|") {
				if line.contains(where: { $0.isLetter || $0.isNumber }) {
					out.append(Block(id: out.count, kind: "row", mark: "", text: String(line.dropFirst().dropLast())))
				}
				continue
			}
			if let found = line.firstMatch(of: #/^#{1,6}\s+(.*)$/#) {
				out.append(Block(id: out.count, kind: "head", mark: "", text: String(found.1)))
			} else if line.hasPrefix("**"), line.hasSuffix("**"), line.count > 4, !line.dropFirst(2).dropLast(2).contains("**") {
				out.append(Block(id: out.count, kind: "head", mark: "", text: String(line.dropFirst(2).dropLast(2))))
			} else if let found = line.firstMatch(of: #/^(Q\d+)[,:.]?\s*(.*)$/#) {
				out.append(Block(id: out.count, kind: "ask", mark: String(found.1), text: String(found.2)))
			} else if let found = line.firstMatch(of: #/^(\d+)[.)]\s+(.*)$/#) {
				out.append(Block(id: out.count, kind: "item", mark: String(found.1) + ".", text: String(found.2)))
			} else if let found = line.firstMatch(of: #/^[-*·•]\s+(.*)$/#) {
				out.append(Block(id: out.count, kind: "item", mark: "•", text: String(found.1)))
			} else {
				out.append(Block(id: out.count, kind: "text", mark: "", text: line))
			}
		}
		if let lines = code {
			out.append(Block(id: out.count, kind: "code", mark: "", text: lines.joined(separator: "\n")))
		}
		return out
	}

	func inline(_ text: String) -> AttributedString {
		var out = (try? AttributedString(markdown: text, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
		let code = out.runs.filter { $0.inlinePresentationIntent?.contains(.code) == true }.map { $0.range }
		for range in code {
			out[range].foregroundColor = Ink.warn
			out[range].font = Mention.face.isEmpty ? .system(size: 11.5 * scale, design: .monospaced) : .custom(Mention.face, size: 11.5 * scale)
			out[range].backgroundColor = Ink.well
		}
		let shown = String(out.characters)
		for found in shown.matches(of: #/https?:\/\/[^\s<>)\]]+/#).reversed() {
			let lower = out.index(out.startIndex, offsetByCharacters: shown.distance(from: shown.startIndex, to: found.range.lowerBound))
			let upper = out.index(lower, offsetByCharacters: found.output.count)
			guard let url = URL(string: String(found.output)) else { continue }
			let name = url.path.split(separator: "/").last.map(String.init) ?? url.host ?? String(found.output)
			var short = AttributedString(name)
			short.mergeAttributes(out[lower..<upper].runs.first?.attributes ?? AttributeContainer())
			short.link = url
			short.foregroundColor = Ink.accent
			short.underlineStyle = .single
			out.replaceSubrange(lower..<upper, with: short)
		}
		let named = String(out.characters)
		for found in named.matches(of: #/(?:~|\.{1,2})?\/?[\w.@\-]+(?:\/[\w.@\-]+)+(?::\d+)?/#).reversed() {
			let lower = out.index(out.startIndex, offsetByCharacters: named.distance(from: named.startIndex, to: found.range.lowerBound))
			let upper = out.index(lower, offsetByCharacters: found.output.count)
			guard out[lower..<upper].runs.allSatisfy({ $0.link == nil && $0.inlinePresentationIntent?.contains(.code) != true }) else { continue }
			let parts = String(found.output).split(separator: ":", maxSplits: 1).map(String.init)
			let written = parts[0].hasPrefix("~") ? NSHomeDirectory() + parts[0].dropFirst() : parts[0]
			let whole = written.hasPrefix("/") || base.isEmpty ? written : base + "/" + written
			var link = URLComponents()
			link.scheme = "slyed"
			link.host = "open"
			link.queryItems = [URLQueryItem(name: "path", value: whole)] + (parts.count > 1 ? [URLQueryItem(name: "line", value: parts[1])] : [])
			var short = AttributedString((parts[0] as NSString).lastPathComponent + (parts.count > 1 ? ":" + parts[1] : ""))
			short.mergeAttributes(out[lower..<upper].runs.first?.attributes ?? AttributeContainer())
			short.foregroundColor = Ink.info
			short.link = link.url
			out.replaceSubrange(lower..<upper, with: short)
		}
		let worded = String(out.characters)
		for found in worded.matches(of: #/\b(?:[A-Z][a-z0-9]+){2,}\b|\b[a-z][a-z0-9]*(?:[A-Z][a-z0-9]+)+\b|\b[a-z][a-z0-9]*(?:_[a-z0-9]+)+\b/#) {
			let name = String(found.output)
			if Mention.symbols[name] == nil {
				var known = false
				each("SELECT 1 FROM symbols WHERE name = ? LIMIT 1", [name]) { _ in known = true }
				Mention.symbols[name] = known
			}
			guard Mention.symbols[name] == true else { continue }
			let lower = out.index(out.startIndex, offsetByCharacters: worded.distance(from: worded.startIndex, to: found.range.lowerBound))
			let upper = out.index(lower, offsetByCharacters: name.count)
			guard out[lower..<upper].runs.allSatisfy({ $0.link == nil && $0.inlinePresentationIntent?.contains(.code) != true }) else { continue }
			out[lower..<upper].foregroundColor = Ink.warn
			out[lower..<upper].font = Mention.face.isEmpty ? .system(size: 11.5 * scale, design: .monospaced) : .custom(Mention.face, size: 11.5 * scale)
			out[lower..<upper].backgroundColor = Ink.well
		}
		let plain = String(out.characters)
		for found in plain.matches(of: #/\b[Qq]\d+\b/#) {
			let lower = out.index(out.startIndex, offsetByCharacters: plain.distance(from: plain.startIndex, to: found.range.lowerBound))
			let upper = out.index(lower, offsetByCharacters: found.output.count)
			out[lower..<upper].foregroundColor = Ink.busy
			out[lower..<upper].inlinePresentationIntent = .stronglyEmphasized
		}
		guard !base.isEmpty else { return out }
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-_.~/")
		var from = out.startIndex
		for found in String(out.characters).matches(of: #/(/?[\w.\-]+(?:/[\w.\-]+)*\.\w+):(\d+)/#) {
			let path = String(found.1)
			let full = path.hasPrefix("/") ? path : base + "/" + path
			guard let range = out[from...].range(of: String(found.0)) else { continue }
			from = range.upperBound
			guard FileManager.default.fileExists(atPath: full), let url = URL(string: "slyed://open?path=" + (full.addingPercentEncoding(withAllowedCharacters: allowed) ?? full) + "&line=" + found.2) else { continue }
			out[range].link = url
		}
		return out
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			ForEach(blocks) { block in
				switch block.kind {
				case "head":
					Mentioned(model: model, text: block.text, base: base, size: 13 * scale, color: color, semibold: true, lazy: true, select: true).padding(.top, 4)
				case "code":
					Text(block.text).font(Mention.face.isEmpty ? .system(size: 11 * scale, design: .monospaced) : .custom(Mention.face, size: 11 * scale)).foregroundStyle(Ink.warn)
						.padding(8).frame(maxWidth: .infinity, alignment: .leading)
						.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
					.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.line, lineWidth: 1))
				case "ask":
					HStack(alignment: .firstTextBaseline, spacing: 8) {
						Text(block.mark).font(.system(size: 11 * scale, weight: .bold)).foregroundStyle(Color.white).padding(.horizontal, 6).padding(.vertical, 1)
							.background(Capsule().fill(Ink.accent))
						Mentioned(model: model, text: block.text, base: base, size: 12 * scale, color: color, lazy: true, select: true)
					}
					.padding(7).frame(maxWidth: .infinity, alignment: .leading)
					.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.accent.opacity(0.14)))
				case "row":
					HStack(alignment: .firstTextBaseline, spacing: 8) {
						ForEach(Array(block.text.components(separatedBy: "|").enumerated()), id: \.offset) { _, cell in
							Mentioned(model: model, text: cell.trimmingCharacters(in: .whitespaces), base: base, size: 12 * scale, color: color, lazy: true, select: true).frame(maxWidth: .infinity, alignment: .leading)
						}
					}
					.padding(.vertical, 2)
				case "item":
					HStack(alignment: .firstTextBaseline, spacing: 6) {
						Text(block.mark).font(.system(size: 12 * scale)).monospacedDigit().foregroundStyle(Ink.dim).frame(minWidth: 20, alignment: .trailing)
						Mentioned(model: model, text: block.text, base: base, size: 12 * scale, color: color, lazy: true, select: true)
					}
				default:
					Mentioned(model: model, text: block.text, base: base, size: 12 * scale, color: color, lazy: true, select: true)
				}
			}
		}
		.lineSpacing(3)
		.textSelection(.enabled).cursor(.iBeam)
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

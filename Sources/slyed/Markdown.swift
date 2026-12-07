import AppKit
import SwiftUI

struct Markdown: View {
	let text: String
	var base = ""
	var scale = 1.0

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
			out[range].foregroundColor = Color(red: 0.34, green: 0.66, blue: 0.96)
			out[range].font = .system(size: 11.5 * scale, design: .monospaced)
		}
		let plain = String(out.characters)
		for found in plain.matches(of: #/\b[Qq]\d+\b/#) {
			let lower = out.index(out.startIndex, offsetByCharacters: plain.distance(from: plain.startIndex, to: found.range.lowerBound))
			let upper = out.index(lower, offsetByCharacters: found.output.count)
			out[lower..<upper].foregroundColor = Color(red: 0.94, green: 0.51, blue: 0.13)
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
					Text(inline(block.text)).font(.system(size: 13 * scale, weight: .semibold)).padding(.top, 4)
				case "code":
					Text(block.text).font(.system(size: 11 * scale, design: .monospaced)).foregroundStyle(Color(red: 0.34, green: 0.66, blue: 0.96))
						.padding(8).frame(maxWidth: .infinity, alignment: .leading)
						.background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
				case "ask":
					HStack(alignment: .firstTextBaseline, spacing: 8) {
						Text(block.mark).font(.system(size: 11 * scale, weight: .bold)).foregroundStyle(Color.white).padding(.horizontal, 6).padding(.vertical, 1)
							.background(Capsule().fill(Ink.accent))
						Text(inline(block.text)).font(.system(size: 12 * scale))
					}
					.padding(7).frame(maxWidth: .infinity, alignment: .leading)
					.background(RoundedRectangle(cornerRadius: 7).fill(Ink.accent.opacity(0.14)))
				case "row":
					HStack(alignment: .firstTextBaseline, spacing: 8) {
						ForEach(Array(block.text.components(separatedBy: "|").enumerated()), id: \.offset) { _, cell in
							Text(inline(cell.trimmingCharacters(in: .whitespaces))).font(.system(size: 12 * scale)).frame(maxWidth: .infinity, alignment: .leading)
						}
					}
					.padding(.vertical, 2)
				case "item":
					HStack(alignment: .firstTextBaseline, spacing: 6) {
						Text(block.mark).font(.system(size: 12 * scale)).monospacedDigit().foregroundStyle(Ink.dim).frame(minWidth: 20, alignment: .trailing)
						Text(inline(block.text)).font(.system(size: 12 * scale))
					}
				default:
					Text(inline(block.text)).font(.system(size: 12 * scale))
				}
			}
		}
		.lineSpacing(3)
		.textSelection(.enabled)
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

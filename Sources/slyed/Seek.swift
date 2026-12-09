import AppKit
import SwiftUI

final class Seek: ObservableObject {
	static let height: CGFloat = 30
	weak var pad: Pad?
	@Published var open = false
	@Published var replacing = false
	@Published var query = "" { didSet { if open { refind() } } }
	@Published var with = ""
	@Published var ranges: [NSRange] = []
	@Published var at = -1
	@Published var focusing = 0

	func show(_ replace: Bool) {
		guard let pad else { return }
		let chosen = pad.selectedRange()
		open = true
		if replace && pad.isEditable {
			replacing = true
		}
		let text = chosen.length > 0 && chosen.length < 200 ? (pad.string as NSString).substring(with: chosen) : ""
		if !text.isEmpty, !text.contains("\n") {
			query = text
		} else {
			scan()
		}
		pad.fit()
		DispatchQueue.main.async { self.focusing += 1 }
	}

	func close() {
		open = false
		ranges = []
		at = -1
		pad?.fit()
		pad?.tint()
		pad?.window?.makeFirstResponder(pad)
	}

	func scan() {
		guard let pad else { return }
		let text = pad.string as NSString
		var found: [NSRange] = []
		var from = NSRange(location: 0, length: text.length)
		while !query.isEmpty, found.count < 10000 {
			let hit = text.range(of: query, options: [.caseInsensitive, .literal], range: from)
			guard hit.location != NSNotFound else { break }
			found.append(hit)
			from = NSRange(location: hit.location + hit.length, length: text.length - hit.location - hit.length)
		}
		ranges = found
		at = found.firstIndex(of: pad.selectedRange()) ?? -1
		pad.tint()
	}

	func refind() {
		scan()
		guard let pad, !ranges.isEmpty else { return }
		land(ranges.firstIndex { $0.location >= pad.selectedRange().location } ?? 0)
	}

	func step(_ forward: Bool) {
		guard let pad else { return }
		if query.isEmpty {
			show(false)
			return
		}
		scan()
		guard !ranges.isEmpty else {
			pad.model?.status = "no match for " + query
			return
		}
		let chosen = pad.selectedRange()
		land(forward ? ranges.firstIndex { $0.location >= chosen.location + chosen.length } ?? 0 : ranges.lastIndex { $0.location + $0.length <= chosen.location } ?? ranges.count - 1)
	}

	func land(_ index: Int) {
		guard let pad, index >= 0, index < ranges.count else { return }
		at = index
		pad.setSelectedRange(ranges[index])
		pad.scrollRangeToVisible(ranges[index])
		pad.showFindIndicator(for: ranges[index])
		pad.tint()
	}

	func replace() {
		guard let pad, pad.isEditable else { return }
		scan()
		guard at >= 0 else {
			step(true)
			return
		}
		let hit = ranges[at]
		pad.put(hit, with, NSRange(location: hit.location + (with as NSString).length, length: 0))
		step(true)
	}

	func replaceAll() {
		guard let pad, pad.isEditable else { return }
		scan()
		guard let first = ranges.first, let last = ranges.last else { return }
		let text = pad.string as NSString
		let span = NSRange(location: first.location, length: last.location + last.length - first.location)
		var out = ""
		var from = span.location
		for hit in ranges {
			out += text.substring(with: NSRange(location: from, length: hit.location - from)) + with
			from = hit.location + hit.length
		}
		let count = ranges.count
		pad.put(span, out, NSRange(location: span.location + (out as NSString).length, length: 0))
		pad.model?.status = "replaced \(count) " + (count == 1 ? "match" : "matches")
	}
}

struct SeekBar: View {
	@ObservedObject var seek: Seek
	@FocusState private var typing: Bool
	@FocusState private var swapping: Bool

	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 6) {
				HStack(spacing: 6) {
					Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Ink.dim)
					TextField("Find", text: $seek.query).textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 12)).focused($typing)
						.onKeyPress(.escape) { seek.close(); return .handled }
						.onKeyPress(keys: [.return]) { press in
							seek.step(!press.modifiers.contains(.shift))
							return .handled
						}
				}
				.padding(.horizontal, 8).padding(.vertical, 3).background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well)).frame(maxWidth: 260)
				Text(seek.query.isEmpty ? "" : seek.ranges.isEmpty ? "no match" : seek.at >= 0 ? "\(seek.at + 1) of \(seek.ranges.count)" : "\(seek.ranges.count)")
					.font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
				Icon(name: "chevron.up", tip: "Previous match, ⇧⌘G or ⇧return") { seek.step(false) }
				Icon(name: "chevron.down", tip: "Next match, ⌘G or return") { seek.step(true) }
				if seek.pad?.isEditable == true {
					Icon(name: "arrow.left.arrow.right", on: seek.replacing, tip: "Replace: show the field for the text that takes the place of each match, ⌥⌘F") {
						seek.replacing.toggle()
						if seek.replacing {
							swapping = true
						}
					}
				}
				if seek.replacing {
					TextField("Replace with", text: $seek.with).textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 12)).focused($swapping)
						.padding(.horizontal, 8).padding(.vertical, 3).background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well)).frame(maxWidth: 260)
						.onKeyPress(.escape) { seek.close(); return .handled }
						.onSubmit { seek.replace() }
					Pill(title: "Replace", on: false) { seek.replace() }.tip("Replace the selected match and go to the next, return in the field")
					Pill(title: "All", on: false) { seek.replaceAll() }.tip("Replace every match in the file")
				}
				Spacer(minLength: 6)
				Icon(name: "xmark", tip: "Close, esc") { seek.close() }
			}
			.padding(.horizontal, 8).frame(height: Seek.height - 1)
			Rectangle().fill(Ink.line).frame(height: 1)
		}
		.background(Ink.slab)
		.onChange(of: seek.focusing) { _, _ in typing = true }
	}
}

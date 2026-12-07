import AppKit
import SwiftUI

struct Tuning: View {
	@ObservedObject var model: Model
	@State private var typed: [String: String] = [:]

	static let about = ["font": ("Font", "the editor's typeface"), "ligatures": ("Ligatures", "joined glyphs such as => and !="), "smoothing": ("Smoothing", "font smoothing in the editor"),
		"traces": ("Traces", "gutter marks on the lines an agent read, edited or wrote"), "zoom": ("Zoom", "the editor's text size"),
		"accent": ("Accent", "the one colour of what is on, chosen or yours"), "read": ("Read", "the trace of lines an agent read"), "edited": ("Edited", "the trace of lines an agent edited"),
		"wrote": ("Wrote", "the trace of lines an agent wrote"),
		"accept": ("Accept", "accepts a hunk or a line"), "reject": ("Reject", "rejects it"), "ask": ("Ask", "asks about the selection"),
		"agents": ("Agents", "the running sessions in the sidebar"), "meters": ("Meters", "cpu, memory and the Claude limits"), "stats": ("Stats", "the counts under the editor"), "warp": ("Warp", "the warp mark in the status row"),
		"hide.answered": ("Hide answered", "answered questions leave the list"), "sounds": ("Sounds", "a soft pling per task move and question"),
		"width": ("Sidebar width", "in points"), "scale": ("Sidebar scale", "the size of the sidebar's text"),
		"split.preview": ("Preview split", "the editor's share beside a preview"), "split.sides": ("Side by side split", "the left share of a side by side diff"),
		"split.review": ("Review split", "the diff's share above the review panel"), "split.board": ("Board split", "the lanes' share above the agents")]

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).padding(.top, 6)
	}

	func tile<Control: View>(_ key: String, @ViewBuilder _ control: () -> Control) -> some View {
		HStack(spacing: 6) {
			VStack(alignment: .leading, spacing: 1) {
				Text(Tuning.about[key]?.0 ?? key).font(.system(size: 12, weight: .medium)).lineLimit(1)
				Text(Tuning.about[key]?.1 ?? "").font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(2)
			}
			Spacer(minLength: 6)
			control()
		}
		.padding(6).frame(maxWidth: .infinity, alignment: .leading)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.tile))
		.tip(key + " in ~/.slycbar/settings.json")
	}

	func flag(_ key: String) -> some View {
		tile(key) {
			Toggle("", isOn: Binding(get: { model.set[key] as? Bool ?? true }, set: { model.store(key, $0 ? "true" : "false") })).labelsHidden().toggleStyle(.switch).controlSize(.mini)
		}
	}

	func field(_ key: String) -> some View {
		let stored = model.set[key] as? String ?? ""
		let rgb = stored.hasPrefix("#") ? Int(stored.dropFirst(), radix: 16) : nil
		return tile(key) {
			if let rgb {
				RoundedRectangle(cornerRadius: Ink.chip).fill(Color(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)).frame(width: 16, height: 16)
			}
			TextField(stored, text: Binding(get: { typed[key] ?? stored }, set: { typed[key] = $0 }))
				.textFieldStyle(.plain).font(.system(size: 12, design: .monospaced)).multilineTextAlignment(.trailing)
				.padding(.horizontal, 6).padding(.vertical, 3).frame(maxWidth: rgb == nil ? 150 : 80)
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
				.onSubmit {
					if let text = typed.removeValue(forKey: key), !text.isEmpty {
						model.store(key, text)
					}
				}
		}
	}

	func dial(_ key: String, _ range: ClosedRange<Double>, _ step: Double) -> some View {
		let value = (model.set[key] as? NSNumber)?.doubleValue ?? range.lowerBound
		return tile(key) {
			Text(String(format: step < 1 ? "%.2f" : "%.0f", value)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
			Stepper("", value: Binding(get: { value }, set: { model.store(key, String(format: "%.2f", min(range.upperBound, max(range.lowerBound, $0)))) }), step: step).labelsHidden().controlSize(.small)
		}
	}

	func grid<Tiles: View>(@ViewBuilder _ tiles: () -> Tiles) -> some View {
		LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 8)], alignment: .leading, spacing: 6) { tiles() }
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 7) {
				Image(systemName: "gearshape").font(.system(size: 12)).foregroundStyle(Ink.accent)
				Text("Settings").font(.system(size: 13, weight: .semibold))
				Text("~/.slycbar/settings.json").font(.system(size: 11)).foregroundStyle(Ink.dim)
				Spacer(minLength: 6)
				Icon(name: "xmark", tip: "Close, esc") { model.screen = "" }
			}
			ScrollView {
				VStack(alignment: .leading, spacing: 4) {
					head("Editor")
					grid {
						field("font")
						dial("zoom", 0.5...3, 0.05)
						flag("ligatures")
						flag("smoothing")
						flag("traces")
					}
					head("Colours")
					grid {
						field("accent")
						field("read")
						field("edited")
						field("wrote")
					}
					head("Review keys")
					grid {
						field("accept")
						field("reject")
						field("ask")
					}
					head("Sidebar")
					grid {
						flag("agents")
						flag("meters")
						flag("stats")
						flag("warp")
						flag("hide.answered")
						flag("sounds")
						dial("width", 140...900, 10)
						dial("scale", 0.7...2, 0.05)
					}
					head("Splits")
					grid {
						dial("split.preview", 0.2...0.8, 0.05)
						dial("split.sides", 0.2...0.8, 0.05)
						dial("split.review", 0.2...0.8, 0.05)
						dial("split.board", 0.2...0.8, 0.05)
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
			}
			.scrollIndicators(.visible)
			.frame(maxHeight: .infinity)
		}
		.modifier(Screen(model: model))
	}
}

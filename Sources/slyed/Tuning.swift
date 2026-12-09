import AppKit
import SwiftUI
import tray

struct Tuning: View {
	enum Row {
		case flag(String)
		case field(String)
		case dial(String, ClosedRange<Double>, Double)
		case path(String, String)
		case models
		case again

		var key: String {
			switch self {
			case .flag(let key), .field(let key), .dial(let key, _, _), .path(let key, _): return key
			case .models: return "vectors.model"
			case .again: return "vectors.again"
			}
		}
	}

	@ObservedObject var model: Model
	@State private var typed: [String: String] = [:]
	@State private var offered: [String] = []
	@State private var reach = ""

	static let about = ["font": ("Font", "the editor's typeface"), "ligatures": ("Ligatures", "joined glyphs such as => and !="), "smoothing": ("Smoothing", "font smoothing in the editor"),
		"traces": ("Traces", "gutter marks on the lines an agent read, edited or wrote"), "zoom": ("Zoom", "the editor's text size"),
		"accent": ("Accent", "the one colour of what is on, chosen or yours"), "read": ("Read", "the trace of lines an agent read"), "edited": ("Edited", "the trace of lines an agent edited"),
		"wrote": ("Wrote", "the trace of lines an agent wrote"),
		"accept": ("Accept", "accepts a hunk or a line"), "reject": ("Reject", "rejects it"), "ask": ("Ask", "asks about the selection"),
		"bare": ("Hide sidebar", "the sidebar leaves the window, ⇧⌘S"),
		"agents": ("Agents", "the running sessions in the sidebar"), "meters": ("Meters", "cpu, memory and the Claude limits"), "stats": ("Stats", "the counts under the editor"), "warp": ("Warp", "the warp mark in the status row"),
		"hide.answered": ("Hide answered", "answered questions leave the list"), "sounds": ("Sounds", "a soft pling per task move and question"),
		"width": ("Sidebar width", "in points"), "scale": ("Sidebar scale", "the size of the sidebar's text"),
		"split.preview": ("Preview split", "the editor's share beside a preview"), "split.sides": ("Side by side split", "the left share of a side by side diff"),
		"split.review": ("Review split", "the diff's share above the review panel"), "split.board": ("Board split", "the lanes' share above the agents"),
		"workers": ("Worker limit", "how many task workers slybar tasks run keeps going at once"),
		"idle.ask": ("Idle check", "minutes an idle session waits before Slyed asks if it still waits, is in use or is done"),
		"context.compact": ("Compact at", "tokens at which a session is told to compact"), "context.clear": ("Clear at", "tokens at which an idle session on a task board is told to clear"),
		"claude.program": ("Claude command", "the program slybar runs for plans, workers and the judge, SLYCBAR_CLAUDE wins when it is set"),
		"model.judge": ("Judge model", "the model that judges what memory keeps, MEMORY_JUDGE_MODEL wins when it is set"),
		"model.planner": ("Planner model", "the model slybar tasks plan runs on, empty is the claude default"),
		"model.worker": ("Worker model", "the model a task worker runs on, empty is the claude default"),
		"model.reviewer": ("Reviewer model", "the model a reviewer runs on, empty is the claude default; no reviewer run takes it yet"),
		"memory.owner": ("Owner", "the git user whose sessions the judge reads, MEMORY_OWNER wins when it is set"),
		"memory.roots": ("Roots", "folders searched for repos, joined by colons, MEMORY_ROOTS wins when it is set"),
		"memory.state": ("State folder", "where the judge keeps what it has read, MEMORY_STATE wins when it is set"),
		"memory.jobs": ("Judge jobs", "judge calls at once, MEMORY_JOBS wins when it is set"),
		"memory.batch": ("Judge batch", "records per judge call, MEMORY_BATCH wins when it is set"),
		"memory.table": ("Records as a table", "the Memory page lists one line per record"),
		"vectors": ("Vectorize", "embed text with Ollama so a search also finds what is meant"),
		"vectors.address": ("Ollama address", "where Ollama listens, MEMORY_EMBED_URL wins when it is set"),
		"vectors.model": ("Embedding model", "the model Ollama embeds with, MEMORY_EMBED_MODEL wins when it is set"),
		"vectors.memory": ("Memory records", "each record's question and answer"),
		"vectors.tasks": ("Task and plan text", "stored now, it takes effect with the graph store"),
		"vectors.symbols": ("Code symbols", "stored now, it takes effect with the graph store"),
		"vectors.design": ("Design notes", "stored now, it takes effect with the graph store"),
		"vectors.again": ("Embed again", "drops the vectors of the embedding model and embeds every memory record anew"),
		"database": ("Database", "the store of the settings, memory, tasks and reviews, SLYCBAR_DB moves it"),
		"cache": ("Cache", "the folder of the runs, the logs and the pages Slyed writes, SLYCBAR_CACHE moves it")]

	static let layout: [(String, [Row])] = [
		("Editor", [.field("font"), .dial("zoom", 0.5...3, 0.05), .flag("ligatures"), .flag("smoothing"), .flag("traces"), .field("accent"), .field("read"), .field("edited"), .field("wrote")]),
		("Sidebar", [.flag("bare"), .dial("width", 140...900, 10), .dial("scale", 0.7...2, 0.05), .flag("agents"), .flag("meters"), .flag("stats"), .flag("warp"), .flag("hide.answered"), .flag("sounds"),
			.dial("split.preview", 0.2...0.8, 0.05), .dial("split.sides", 0.2...0.8, 0.05), .dial("split.review", 0.2...0.8, 0.05), .dial("split.board", 0.2...0.8, 0.05)]),
		("Agents", [.dial("workers", 1...12, 1), .dial("idle.ask", 5...240, 5), .dial("context.compact", 50000...1000000, 10000), .dial("context.clear", 50000...1000000, 10000), .field("claude.program"),
			.field("model.judge"), .field("model.planner"), .field("model.worker"), .field("model.reviewer")]),
		("Memory", [.field("memory.owner"), .field("memory.roots"), .field("memory.state"), .dial("memory.jobs", 1...16, 1), .dial("memory.batch", 1...64, 1), .flag("memory.table")]),
		("Vectors", [.flag("vectors"), .field("vectors.address"), .models, .flag("vectors.memory"), .flag("vectors.tasks"), .flag("vectors.symbols"), .flag("vectors.design"), .again]),
		("Store", [.path("database", database), .path("cache", (cache as NSString).deletingLastPathComponent)]),
		("Keys", [.field("accept"), .field("reject"), .field("ask")])]

	var address: String {
		model.set["vectors.address"] as? String ?? ""
	}

	var vectors: Bool {
		model.set["vectors"] as? Bool != false
	}

	func hint(_ key: String) -> String {
		(Tuning.about[key]?.1 ?? key) + ", " + key
	}

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10).padding(.bottom, 2)
	}

	func tile<Control: View>(_ key: String, _ detail: String? = nil, @ViewBuilder _ control: () -> Control) -> some View {
		HStack(spacing: 6) {
			VStack(alignment: .leading, spacing: 1) {
				Text(Tuning.about[key]?.0 ?? key).font(.system(size: 12, weight: .medium)).lineLimit(1)
				Text(detail ?? Tuning.about[key]?.1 ?? "").font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail)
			}
			.tip(hint(key))
			Spacer(minLength: 6)
			control()
		}
		.padding(.horizontal, 4).padding(.vertical, 3).frame(maxWidth: .infinity, alignment: .leading)
	}

	func flag(_ key: String) -> some View {
		tile(key) {
			Toggle("", isOn: Binding(get: { model.set[key] as? Bool ?? true }, set: { model.store(key, $0 ? "true" : "false") })).labelsHidden().toggleStyle(.switch).cursor(.pointingHand).controlSize(.mini).tip(hint(key))
		}
	}

	func field(_ key: String, _ wide: CGFloat) -> some View {
		let stored = model.set[key] as? String ?? ""
		let rgb = stored.hasPrefix("#") ? Int(stored.dropFirst(), radix: 16) : nil
		return tile(key) {
			if let rgb {
				RoundedRectangle(cornerRadius: Ink.chip).fill(Color(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)).frame(width: 16, height: 16)
			}
			TextField(stored, text: Binding(get: { typed[key] ?? stored }, set: { typed[key] = $0 }))
				.textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 12, design: .monospaced)).multilineTextAlignment(.trailing)
				.padding(.horizontal, 6).padding(.vertical, 3).frame(width: wide * (rgb == nil ? 0.3 : 0.12))
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
				.onSubmit {
					if let text = typed.removeValue(forKey: key), !text.isEmpty {
						model.store(key, text)
					}
				}
				.tip(hint(key))
		}
	}

	func dial(_ key: String, _ range: ClosedRange<Double>, _ step: Double) -> some View {
		let value = (model.set[key] as? NSNumber)?.doubleValue ?? range.lowerBound
		return tile(key) {
			Text(String(format: step < 1 ? "%.2f" : "%.0f", value)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
			Stepper("", value: Binding(get: { value }, set: { model.store(key, String(format: "%.2f", min(range.upperBound, max(range.lowerBound, $0)))) }), step: step).labelsHidden().controlSize(.small).cursor(.pointingHand).tip(hint(key))
		}
	}

	func place(_ key: String, _ path: String, _ wide: CGFloat) -> some View {
		tile(key) {
			Text(model.short(path)).font(.system(size: 12, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head).frame(maxWidth: wide * 0.4, alignment: .trailing).tip(path)
			Icon(name: "folder", tip: "Reveal " + path + " in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
		}
	}

	func models() -> some View {
		let current = model.set["vectors.model"] as? String ?? ""
		return tile("vectors.model", reach) {
			Menu {
				ForEach(offered, id: \.self) { name in
					Button((name == current || name == current + ":latest" ? "✓ " : "") + name) { model.store("vectors.model", name) }
				}
			} label: {
				HStack(spacing: 4) {
					Text(current).font(.system(size: 12, design: .monospaced)).foregroundStyle(Ink.fg)
					Image(systemName: "chevron.up.chevron.down").font(.system(size: 9)).foregroundStyle(Ink.dim)
				}
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).disabled(offered.isEmpty).tip(hint("vectors.model"))
		}
	}

	var again: some View {
		tile("vectors.again", model.vectoring.isEmpty ? nil : model.vectoring) {
			Pill(title: model.vectoring.isEmpty ? "Embed all again" : "Embedding…", on: !model.vectoring.isEmpty) { model.embed() }
				.tip(hint("vectors.again"))
		}
	}

	func rows(_ row: Row, _ wide: CGFloat) -> some View {
		Group {
			switch row {
			case .flag(let key): flag(key)
			case .field(let key): field(key, wide)
			case .dial(let key, let range, let step): dial(key, range, step)
			case .path(let key, let path): place(key, path, wide)
			case .models: models()
			case .again: again
			}
		}
		.disabled(row.key.hasPrefix("vectors.") && !vectors)
		.opacity(row.key.hasPrefix("vectors.") && !vectors ? 0.5 : 1)
	}

	func matches(_ section: String, _ row: Row) -> Bool {
		let words = model.looking.lowercased().split(separator: " ")
		guard !words.isEmpty else { return true }
		let hay = [section, row.key, Tuning.about[row.key]?.0 ?? "", Tuning.about[row.key]?.1 ?? ""].joined(separator: " ").lowercased()
		return words.allSatisfy { hay.contains($0) }
	}

	var body: some View {
		let shown = Tuning.layout.map { section in (section.0, section.1.filter { matches(section.0, $0) }) }.filter { !$0.1.isEmpty }
		GeometryReader { area in
			ScrollView {
				VStack(alignment: .leading, spacing: 0) {
					ForEach(shown, id: \.0) { section in
						head(section.0)
						ForEach(section.1, id: \.key) { rows($0, area.size.width) }
					}
					if shown.isEmpty {
						Text("No setting matches " + model.looking).font(.system(size: 12)).foregroundStyle(Ink.dim).padding(.top, 10)
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.trailing, 6)
				.background(Thin())
			}
			.scrollIndicators(.visible)
		}
		.task(id: address + (vectors ? "on" : "off")) {
			guard vectors else {
				offered = []
				reach = "vectors are switched off"
				return
			}
			let asked = address
			reach = "asking Ollama"
			let found = await Task.detached { () -> [String]? in
				guard let url = URL(string: asked + "/api/tags"), let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 3)),
					let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
				return (body["models"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.sorted()
			}.value
			offered = found ?? []
			reach = found == nil ? "Ollama does not answer at " + asked : found?.isEmpty == true ? "Ollama answers and holds no model, ollama pull nomic-embed-text" : "Ollama answers, \(found?.count ?? 0) models"
		}
		.modifier(Screen(model: model))
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.slab))
		.contentShape(Rectangle())
		.clipped()
	}
}

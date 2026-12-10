import AppKit
import SwiftUI
import tray

struct Tuning: View {
	enum Row {
		case flag(String)
		case field(String)
		case dial(String, ClosedRange<Double>, Double)
		case path(String, String)
		case rungs(String)
		case models
		case again
		case loops

		var key: String {
			switch self {
			case .flag(let key), .field(let key), .dial(let key, _, _), .path(let key, _), .rungs(let key): return key
			case .models: return "vectors.model"
			case .again: return "vectors.again"
			case .loops: return "loop"
			}
		}
	}

	@ObservedObject var model: Model
	@State private var typed: [String: String] = [:]
	@State private var offered: [String] = []
	@State private var reach = ""
	@State private var installed: [String] = []
	@State private var local = ""
	@State private var looped: [String: String] = [:]

	static let ladder = "a comma list of rungs such as haiku,sonnet,opus: a role starts each task on the first rung and moves up when the reviewer marks the model as the cause, a local rung is written ollama:<model name>"

	static let about: [String: (String, String)] = ["font": ("Font", "the editor's typeface"), "ligatures": ("Ligatures", "joined glyphs such as => and !="), "smoothing": ("Smoothing", "font smoothing in the editor"),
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
		"model.planner": ("Planner model", "the rungs of the planner, " + ladder),
		"model.lead": ("Lead model", "the rungs of the project lead, " + ladder),
		"model.tester": ("Tester model", "the rungs of the tester, " + ladder),
		"model.worker": ("Worker model", "the rungs of a task worker, " + ladder),
		"model.reviewer": ("Reviewer model", "the rungs of the reviewer, " + ladder),
		"timeout.planner": ("Planner cap", "minutes a planner run may take before it is stopped, 0 means no cap"),
		"timeout.lead": ("Lead cap", "minutes a project lead run may take before it is stopped, 0 means no cap"),
		"timeout.tester": ("Tester cap", "minutes a tester run may take before it is stopped, 0 means no cap"),
		"timeout.worker": ("Worker cap", "minutes a task worker run may take before it is stopped, 0 means no cap"),
		"timeout.reviewer": ("Reviewer cap", "minutes a reviewer run may take before it is stopped, 0 means no cap"),
		"timeout.grace": ("Stop grace", "seconds between the stop of a run past its cap and the kill"),
		"loop.sendbacks": ("Send backs", "how many times a task may go back to the project lead before it is blocked with a question to you"),
		"loop.runs": ("Daily runs", "runs the loop starts per project per day, 0 means no ceiling"),
		"ollama.address": ("Ollama address", "where Ollama listens for the local rungs, ollama:<model name>"),
		"ollama.context": ("Ollama context", "tokens of context a local rung runs with, Claude Code needs 32768 at least"),
		"loop": ("Loop", "on, the loop starts agents on its own within the worker limit, slybar loop on|off in this project"),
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
		"vectors.tasks": ("Task and plan text", "task, plan, spec and architecture text is embedded for slybar ask"),
		"vectors.symbols": ("Code symbols", "symbols with their signature and first lines are embedded for slybar ask"),
		"vectors.design": ("Design notes", "design text, concepts and image notes are embedded for slybar ask"),
		"vectors.again": ("Embed again", "drops the vectors of the embedding model and embeds every memory record anew"),
		"database": ("Database", "the store of the settings, memory, tasks and reviews, SLYCBAR_DB moves it"),
		"cache": ("Cache", "the folder of the runs, the logs and the pages Slyed writes, SLYCBAR_CACHE moves it")]

	static let layout: [(String, [Row])] = [
		("Editor", [.field("font"), .dial("zoom", 0.5...3, 0.05), .flag("ligatures"), .flag("smoothing"), .flag("traces"), .field("accent"), .field("read"), .field("edited"), .field("wrote")]),
		("Sidebar", [.flag("bare"), .dial("width", 140...900, 10), .dial("scale", 0.7...2, 0.05), .flag("agents"), .flag("meters"), .flag("stats"), .flag("warp"), .flag("hide.answered"), .flag("sounds"),
			.dial("split.preview", 0.2...0.8, 0.05), .dial("split.sides", 0.2...0.8, 0.05), .dial("split.review", 0.2...0.8, 0.05), .dial("split.board", 0.2...0.8, 0.05)]),
		("Agents", [.dial("workers", 1...12, 1), .dial("idle.ask", 5...240, 5), .dial("context.compact", 50000...1000000, 10000), .dial("context.clear", 50000...1000000, 10000), .field("claude.program"),
			.loops, .field("model.judge"), .rungs("model.planner"), .dial("timeout.planner", 0...480, 5), .rungs("model.lead"), .dial("timeout.lead", 0...480, 5), .rungs("model.tester"), .dial("timeout.tester", 0...480, 5),
			.rungs("model.worker"), .dial("timeout.worker", 0...480, 5), .rungs("model.reviewer"), .dial("timeout.reviewer", 0...480, 5), .dial("timeout.grace", 0...300, 5), .dial("loop.sendbacks", 0...20, 1), .dial("loop.runs", 0...500, 5)]),
		("Memory", [.field("memory.owner"), .field("memory.roots"), .field("memory.state"), .dial("memory.jobs", 1...16, 1), .dial("memory.batch", 1...64, 1), .flag("memory.table")]),
		("Vectors", [.flag("vectors"), .field("vectors.address"), .models, .flag("vectors.memory"), .flag("vectors.tasks"), .flag("vectors.symbols"), .flag("vectors.design"), .again]),
		("Local models", [.field("ollama.address"), .dial("ollama.context", 4096...131072, 4096)]),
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

	func tile<Control: View>(_ key: String, _ detail: String? = nil, title: String? = nil, @ViewBuilder _ control: () -> Control) -> some View {
		HStack(spacing: 6) {
			VStack(alignment: .leading, spacing: 1) {
				Text(title ?? Tuning.about[key]?.0 ?? key).font(.system(size: 12, weight: .medium)).lineLimit(1)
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

	func field(_ key: String, _ wide: CGFloat, climb: Bool = false) -> some View {
		let stored = model.set[key] as? String ?? ""
		let rgb = stored.hasPrefix("#") ? Int(stored.dropFirst(), radix: 16) : nil
		return tile(key) {
			if climb {
				Menu {
					ForEach(installed, id: \.self) { name in
						Button("ollama:" + name) {
							let held = stored.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != "ollama:" + name }
							typed[key] = nil
							model.store(key, (["ollama:" + name] + held).joined(separator: ","))
						}
					}
				} label: {
					Image(systemName: "cpu").font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).disabled(installed.isEmpty)
				.tip("Insert a local rung at the front, ollama:<model name>, from the models Ollama reports: " + local)
			}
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

	func loops() -> some View {
		VStack(spacing: 0) {
			ForEach(model.roots, id: \.self) { root in
				let line = looped[root] ?? ""
				let fields = line.components(separatedBy: "\t")
				tile("loop", fields.joined(separator: " · "), title: (root as NSString).lastPathComponent) {
					Toggle("", isOn: Binding(get: { fields.count > 2 && fields[2] == "on" }, set: { switchLoop(root, $0) })).labelsHidden().toggleStyle(.switch).cursor(.pointingHand).controlSize(.mini)
						.tip("Loop of " + model.short(root) + ": " + hint("loop"))
				}
			}
		}
	}

	func switchLoop(_ root: String, _ on: Bool) {
		let script = Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? ""
		Task.detached {
			let ran = call(script, ["loop", on ? "on" : "off"], dir: root)
			let said = Tuning.said(script, root)
			await MainActor.run {
				looped[root] = said
				if ran.code != 0 {
					model.status = "slybar loop " + (on ? "on" : "off") + " refused in " + model.short(root) + ", exit \(ran.code)"
				}
			}
		}
	}

	static func said(_ script: String, _ root: String) -> String {
		String(decoding: call(script, ["loop", "status", "--here"], dir: root).out, as: UTF8.self).split(separator: "\n").first.map(String.init) ?? ""
	}

	static func tags(_ asked: String) async -> [String]? {
		await Task.detached { () -> [String]? in
			guard let url = URL(string: asked + "/api/tags"), let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 3)),
				let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
			return (body["models"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.sorted()
		}.value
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
			case .rungs(let key): field(key, wide, climb: true)
			case .dial(let key, let range, let step): dial(key, range, step)
			case .path(let key, let path): place(key, path, wide)
			case .models: models()
			case .again: again
			case .loops: loops()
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
			let found = await Tuning.tags(asked)
			offered = found ?? []
			reach = found == nil ? "Ollama does not answer at " + asked : found?.isEmpty == true ? "Ollama answers and holds no model, ollama pull nomic-embed-text" : "Ollama answers, \(found?.count ?? 0) models"
		}
		.task(id: model.set["ollama.address"] as? String ?? "") {
			let asked = model.set["ollama.address"] as? String ?? ""
			local = "asking Ollama"
			let found = await Tuning.tags(asked)
			installed = found ?? []
			local = found == nil ? "Ollama does not answer at " + asked : found?.isEmpty == true ? "Ollama answers and holds no model" : "Ollama answers, \(found?.count ?? 0) models"
		}
		.task(id: model.roots) {
			let script = Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? ""
			for root in model.roots {
				let said = await Task.detached { Tuning.said(script, root) }.value
				looped[root] = said
			}
		}
		.modifier(Screen(model: model))
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.slab))
		.contentShape(Rectangle())
		.clipped()
	}
}

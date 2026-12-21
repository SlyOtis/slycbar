import AppKit
import SwiftUI
import Chrome

struct Loops: Equatable {
	struct Entry: Identifiable, Equatable {
		let id: String
		let revision: Int
		let who: String
		let proposed: Int
		let on: Bool
	}

	var root = ""
	var state = ""
	var tasks = false
	var agents: [Entry] = []
	var rules: [Entry] = []
}

struct LoopSection: View {
	@ObservedObject var model: Model
	@State private var editing = ""
	@State private var text = ""
	@State private var typed: [String: String] = [:]

	static let roles = ["planner", "lead", "tester", "worker", "reviewer"]

	func number(_ key: String) -> Double {
		(model.set[key] as? NSNumber)?.doubleValue ?? 0
	}

	func dial(_ key: String, _ title: String, _ range: ClosedRange<Double>, _ step: Double, _ unit: String) -> some View {
		HStack(spacing: 6) {
			Text(title).font(.system(size: 11)).foregroundStyle(Ink.dim)
			Spacer(minLength: 6)
			Text(String(format: "%g", number(key)) + unit).font(.system(size: 11, design: .monospaced))
			Stepper("", value: Binding(get: { number(key) }, set: { model.store(key, String(format: "%g", $0)) }), in: range, step: step).labelsHidden().controlSize(.mini)
		}
		.tip(key + " in Settings")
	}

	func role(_ name: String) -> some View {
		let key = "model." + name
		return HStack(spacing: 6) {
			Text(name).font(.system(size: 12, weight: .medium)).lineLimit(1)
			TextField("haiku,sonnet,opus", text: Binding(get: { typed[key] ?? model.set[key] as? String ?? "" }, set: { typed[key] = $0 }))
				.textFieldStyle(.plain).font(.system(size: 11, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).onSubmit {
					model.store(key, typed[key] ?? "")
					typed[key] = nil
				}
				.tip(key + ": the rungs of the role, a comma list, return stores it in Settings")
			Text(String(format: "%g", number("timeout." + name)) + " min").font(.system(size: 11, design: .monospaced))
			Stepper("", value: Binding(get: { number("timeout." + name) }, set: { model.store("timeout." + name, String(format: "%g", $0)) }), in: 0...480, step: 5).labelsHidden().controlSize(.mini)
				.tip("timeout." + name + " in Settings, 0 means no cap")
		}
		.padding(.horizontal, 4).padding(.vertical, 2)
	}

	func entries(_ kind: String, _ held: [Loops.Entry]) -> some View {
		ForEach(held) { entry in
			let key = kind + ":" + entry.id
			VStack(alignment: .leading, spacing: 3) {
				HStack(spacing: 6) {
					VStack(alignment: .leading, spacing: 1) {
						Text(entry.id).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
						Text("revision \(entry.revision) by \(entry.who)").font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
					}
					Spacer(minLength: 6)
					if entry.proposed > 0 {
						Pill(title: "\(entry.proposed) proposed, accept", on: false) { model.acceptLoop(kind, entry.id) }
							.tip("Take the newest proposed revision as the text")
					}
					Act(name: editing == key ? "xmark" : "pencil", tip: editing == key ? "Close the text" : "Edit the text, it is revised as a new revision") {
						if editing == key {
							editing = ""
						} else {
							model.readLoop(kind, entry.id) {
								text = $0
								editing = key
							}
						}
					}
					Toggle("", isOn: Binding(get: { entry.on }, set: { model.holdLoop(kind, entry.id, $0) })).labelsHidden().toggleStyle(.switch).cursor(.pointingHand).controlSize(.mini).disabled(!model.loops.tasks)
						.tip(entry.on ? "On: the runs of the loop use it" : "Off: the runs of the loop leave it out")
				}
				if editing == key {
					TextEditor(text: $text).font(.system(size: 12, design: .monospaced)).scrollContentBackground(.hidden).cursor(.iBeam).background(Thin(editor: true)).padding(4)
						.frame(maxWidth: .infinity, minHeight: 120, maxHeight: 280)
					HStack(spacing: 6) {
						Spacer(minLength: 6)
						Pill(title: "Cancel", on: false) { editing = "" }
						Pill(title: "Save as a revision", on: true) {
							model.putLoop(kind, entry.id, text)
							editing = ""
						}
					}
				}
			}
			.padding(.horizontal, 4).padding(.vertical, 3).frame(maxWidth: .infinity, alignment: .leading)
		}
	}

	var body: some View {
		let loops = model.loops
		VStack(alignment: .leading, spacing: 0) {
			HStack(spacing: 6) {
				Text("LOOP · " + (loops.state.isEmpty ? "not read" : loops.state)).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
				Spacer(minLength: 6)
				Toggle("", isOn: Binding(get: { loops.state == "on" }, set: { model.turnLoop($0) })).labelsHidden().toggleStyle(.switch).cursor(.pointingHand).controlSize(.mini).disabled(!loops.tasks)
					.tip("slyed loop on|off: the loop starts planner, lead, tester, worker and reviewer runs on its own within the worker limit")
			}
			.padding(.top, 8)
			if !loops.tasks {
				Text("The tasks part is off for this project, so the loop maps nothing in. Switch tasks on above.").font(.system(size: 11)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 3)
			}
			dial("workers", "Workers at once", 1...12, 1, "")
				.padding(.horizontal, 4).padding(.vertical, 2)
			ForEach(LoopSection.roles, id: \.self) { role($0) }
			dial("timeout.grace", "Stop grace", 0...300, 5, " s")
				.padding(.horizontal, 4).padding(.vertical, 2)
			dial("loop.sendbacks", "Send backs before a question", 0...20, 1, "")
				.padding(.horizontal, 4).padding(.vertical, 2)
			dial("loop.runs", "Runs per day, 0 is no ceiling", 0...500, 5, "")
				.padding(.horizontal, 4).padding(.vertical, 2)
			Text("AGENTS · \(loops.agents.count)").font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).padding(.top, 8)
			if loops.agents.isEmpty && loops.tasks {
				Text("None mapped in yet.").font(.system(size: 11)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 3)
			}
			entries("agent", loops.agents)
			Text("RULES · \(loops.rules.count)").font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).padding(.top, 8)
			if loops.rules.isEmpty && loops.tasks {
				Text("No CLAUDE.md or .claude/rules file was found in this project.").font(.system(size: 11)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 3)
			}
			entries("rule", loops.rules)
			Rectangle().fill(Ink.line).frame(height: 1).padding(.vertical, 6)
		}
	}
}

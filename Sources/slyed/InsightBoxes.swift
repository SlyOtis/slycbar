import AppKit
import SwiftUI
import tray

struct InsightBoxes: View {
	@ObservedObject var model: Model
	@ObservedObject var insight: Insight
	static let kinds = [("plan", "Plans"), ("spec", "Specs"), ("architecture", "Architecture"), ("design", "Design")]

	func meta(_ box: Insight.Box) -> String {
		"revision \(box.revision) · " + box.who + " · " + String(box.at.prefix(16)).replacingOccurrences(of: "T", with: " ")
	}

	func summary(_ box: Insight.Box) -> String {
		let line = box.text.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
		return String(line.drop { $0 == "#" || $0 == " " })
	}

	func entry(_ box: Insight.Box) -> some View {
		let open = insight.expanded.contains(box.id)
		let lines = box.text.components(separatedBy: "\n")
		let spans = insight.spans[box.id] ?? []
		return VStack(alignment: .leading, spacing: 3) {
			HStack(spacing: 8) {
				Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 10)
				HStack(spacing: 4) {
					Text(box.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
					if let held = insight.stale[box.id] {
						Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 10)).foregroundStyle(Ink.warn).tip("This box waits on a newer revision: " + held)
					}
					Spacer(minLength: 0)
				}
				.containerRelativeFrame(.horizontal) { width, _ in width * 0.14 }
				Text(meta(box)).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).containerRelativeFrame(.horizontal) { width, _ in width * 0.2 }.tip(box.name + ", " + meta(box))
				Text(summary(box)).font(.system(size: 11)).foregroundStyle(Ink.fg).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading).tip(summary(box))
				InsightMini(values: spans).frame(height: 16).containerRelativeFrame(.horizontal) { width, _ in width * 0.14 }
					.tip("Revisions of " + box.name + " a day, the last \(insight.range) days: \(spans.reduce(0, +)) in all")
				Act(name: "square.and.pencil", tip: "Open " + box.name + " in an editor here, with its revisions and the diff between two of them") { insight.open(box) }
			}
			.padding(.horizontal, 6).padding(.vertical, 2)
			.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.tile))
			.contentShape(Rectangle())
			.cursor(.pointingHand).onTapGesture {
				if open {
					insight.expanded.remove(box.id)
				} else {
					insight.expanded.insert(box.id)
				}
			}
			if open {
				VStack(alignment: .leading, spacing: 3) {
					Markdown(model: model, text: lines.prefix(30).joined(separator: "\n"), base: insight.project, scale: 0.9)
					if lines.count > 30 {
						Text("\(lines.count - 30) more lines").font(.system(size: 10)).foregroundStyle(Ink.dim).tip("Open the box in the editor to read the rest")
					}
				}
				.padding(.leading, 24).padding(.vertical, 2)
			}
		}
	}

	func section(_ kind: String, _ title: String) -> some View {
		let held = insight.boxes.filter { $0.kind == kind }
		return VStack(alignment: .leading, spacing: 3) {
			Text(title + " \(held.count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim)
			if held.isEmpty {
				Text("No " + kind + " yet.").font(.system(size: 12)).foregroundStyle(Ink.dim)
			}
			ForEach(held) { entry($0) }
		}
		.frame(maxWidth: .infinity, alignment: .topLeading)
	}

	func change(_ line: String) -> Color {
		line.hasPrefix("+") && !line.hasPrefix("+++") ? Ink.good : line.hasPrefix("-") && !line.hasPrefix("---") ? Ink.bad : line.hasPrefix("@@") ? Ink.info : Ink.dim
	}

	func pick(_ revision: Int) {
		if insight.picked.contains(revision) {
			insight.picked.removeAll { $0 == revision }
		} else {
			insight.picked.append(revision)
			if insight.picked.count > 2 {
				insight.picked.removeFirst()
			}
		}
		insight.compare()
	}

	func pane(_ box: Insight.Box) -> some View {
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 6) {
				Text(box.name).font(.system(size: 13, weight: .semibold))
				Text(meta(box)).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
				if insight.draft != box.text {
					Text("unsaved").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.warn)
				}
				Spacer(minLength: 2)
				Act(name: "xmark", tip: "Close the editor, the unsaved text is dropped") { insight.opened = "" }
			}
			TextEditor(text: $insight.draft).font(.system(size: 12)).scrollContentBackground(.hidden).cursor(.iBeam).background(Thin(editor: true)).padding(4)
				.frame(minHeight: 220, maxHeight: 420)
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
			Text("Revisions, pick two to see what changed between them").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim)
			if insight.revisions.isEmpty {
				Text("Nothing read yet.").font(.system(size: 12)).foregroundStyle(Ink.dim)
			}
			ForEach(insight.revisions.reversed()) { revision in
				HStack(spacing: 8) {
					Text("\(revision.id)").font(.system(size: 11, weight: .medium)).monospacedDigit()
					Text(revision.who).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
					Text(String(revision.at.prefix(16)).replacingOccurrences(of: "T", with: " ")).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
					Spacer(minLength: 4)
					Text("+\(revision.added)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.good)
					Text("-\(revision.removed)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.bad)
				}
				.padding(.horizontal, 4).padding(.vertical, 2)
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(insight.picked.contains(revision.id) ? Ink.hover : Color.clear))
				.contentShape(Rectangle())
				.cursor(.pointingHand).onTapGesture { pick(revision.id) }
				.tip("Revision \(revision.id) by " + revision.who + ", +\(revision.added) -\(revision.removed); click to pick it, two picked show the diff")
			}
			if !insight.diffed.isEmpty {
				VStack(alignment: .leading, spacing: 0) {
					ForEach(Array(insight.diffed.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
						Text(line.isEmpty ? " " : line).font(Mention.face.isEmpty ? .system(size: 11, design: .monospaced) : .custom(Mention.face, size: 11)).foregroundStyle(change(line)).textSelection(.enabled)
					}
				}
				.padding(6).frame(maxWidth: .infinity, alignment: .leading)
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
			}
		}
	}

	var body: some View {
		if let box = insight.boxes.first(where: { $0.id == insight.opened }) {
			pane(box)
		} else if insight.project.isEmpty {
			Text("Pick a project to see its plan, spec, architecture and design.").font(.system(size: 12)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 2)
		} else if !insight.trouble.isEmpty {
			Text(insight.trouble).font(.system(size: 12)).foregroundStyle(Ink.warn).padding(.horizontal, 4).padding(.vertical, 2)
		} else {
			VStack(alignment: .leading, spacing: 8) {
				ForEach(InsightBoxes.kinds.filter { insight.stage.isEmpty || $0.0 == insight.stage }, id: \.0) { section($0.0, $0.1) }
			}
			.padding(.horizontal, 4)
		}
	}
}

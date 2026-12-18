import AppKit
import SwiftUI

struct InspectorView: View {
	@ObservedObject var inspector: Inspector
	@ObservedObject var model: Model
	@FocusState private var writingFocus: Bool

	func chip<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
		HStack(spacing: 4) { content() }
			.font(.system(size: 9.5))
			.lineLimit(1)
			.padding(.horizontal, 6).padding(.vertical, 3)
			.background(RoundedRectangle(cornerRadius: Ink.chip).fill(Ink.well))
			.overlay(RoundedRectangle(cornerRadius: Ink.chip).strokeBorder(Ink.line, lineWidth: 1))
	}

	func remove(_ tip: String, _ action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Image(systemName: "xmark").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim)
		}
		.buttonStyle(.plain).focusable(false).cursor(.pointingHand).tip(tip)
	}

	func frame(_ box: CGRect) -> String {
		let x = Int(box.minX.rounded()), y = Int(box.minY.rounded())
		let w = Int(box.width.rounded()), h = Int(box.height.rounded())
		return "\(x),\(y) \(w)×\(h)"
	}

	var header: some View {
		HStack(spacing: 6) {
			chip {
				if let found = inspector.found, let icon = NSRunningApplication(processIdentifier: found.pid)?.icon {
					Image(nsImage: icon).resizable().frame(width: 12, height: 12)
				} else {
					Image(systemName: "macwindow").foregroundStyle(Ink.dim)
				}
				Text(inspector.found?.app ?? "No application")
			}
			.tip(inspector.found.map { $0.bundle + (!$0.window.isEmpty ? " · " + $0.window : "") } ?? "Point at an application on the desktop")
			Menu {
				ForEach(inspector.projects, id: \.self) { path in
					Button(model.label(path)) { inspector.choose(path) }
				}
			} label: {
				chip {
					Image(systemName: "folder").foregroundStyle(Ink.dim)
					Text(inspector.project.isEmpty ? "No project" : model.label(inspector.project))
				}
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip(inspector.project.isEmpty ? "The project the note goes to" : inspector.project)
			Spacer(minLength: 0)
			Act(name: "scope", tip: "Point at an element on the desktop, drag for a region, Esc cancels") { inspector.point() }
		}
	}

	var chips: some View {
		HStack(spacing: 6) {
			if let found = inspector.found, !found.role.isEmpty {
				chip {
					Text(found.role + (found.title.isEmpty ? "" : " · " + found.title))
					remove("Forget the element") { inspector.found = nil }
				}
				.tip(frame(found.frame))
			}
			if let region = inspector.region {
				chip {
					Image(systemName: "rectangle.dashed").foregroundStyle(Ink.accent)
					Text(frame(region)).monospacedDigit()
					remove("Forget the region") { inspector.region = nil }
				}
			}
			if !inspector.shot.isEmpty {
				chip {
					if let picture = NSImage(contentsOfFile: inspector.shot) {
						Image(nsImage: picture).resizable().scaledToFill().frame(width: 36, height: 24).clipShape(RoundedRectangle(cornerRadius: Ink.chip))
					}
					remove("Drop the picture") { inspector.shot = "" }
				}
				.tip(inspector.shot)
			}
			Spacer(minLength: 0)
		}
	}

	var dictation: some View {
		let on = inspector.voice.recording
		return Button(action: { inspector.dictate() }) {
			Image(systemName: on ? "mic.fill" : "mic").font(.system(size: 13)).foregroundStyle(on ? Ink.accent : Ink.dim)
				.frame(width: 22.2, height: 20.2).contentShape(Rectangle())
		}
		.buttonStyle(.plain).focusable(false).cursor(.pointingHand).tip(on ? "Stop listening, the words are written into the note" : "Dictate the note: speech is turned into text by Ollama on this machine")
	}

	var writing: some View {
		let empty = inspector.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
		let pointed = inspector.found?.role.isEmpty == false || inspector.region != nil || !inspector.shot.isEmpty
		return VStack(alignment: .leading, spacing: 8) {
			if pointed {
				chips
			}
			NoteField(placeholder: "Write a note about what you pointed at", text: $inspector.note, focus: $writingFocus, send: { if !empty { inspector.send() } }, close: { writingFocus = false })
			HStack(spacing: 6) {
				let said = inspector.status.isEmpty ? inspector.voice.status : inspector.status
				if !said.isEmpty {
					Text(said).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(2)
				}
				Spacer(minLength: 0)
				dictation
				SendDisc(tip: "Send the note, it is planned as tasks of the project", enabled: !empty) { inspector.send() }
			}
		}
		.modifier(NoteCard(focused: writingFocus))
	}

	var history: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 6) {
				ForEach(Array(inspector.sent.enumerated()), id: \.element.id) { at, one in
					VStack(alignment: .leading, spacing: 2) {
						HStack(spacing: 5) {
							Text("\(inspector.sent.count - at)").font(.system(size: 9.5, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.accent)
							Circle().fill(one.state == "defined" ? Ink.good : Ink.bad).frame(width: 6, height: 6)
							Text(one.state).font(.system(size: 10, weight: .semibold)).foregroundStyle(one.state == "defined" ? Ink.good : Ink.bad)
							Text((one.app.isEmpty ? "" : one.app + " · ") + one.at.formatted(date: .omitted, time: .shortened)).font(.system(size: 9.5)).foregroundStyle(Ink.dim).lineLimit(1)
						}
						Text(one.note).font(.system(size: 12)).lineLimit(3)
						Text(one.summary).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(2)
					}
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.horizontal, 8).padding(.vertical, 5)
					.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.tile))
					.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.line, lineWidth: 1))
				}
			}
		}
	}

	func label(_ text: String, _ tint: Color) -> some View {
		HStack(spacing: 3) {
			Image(systemName: Board.signs[text] ?? "tag").font(.system(size: 9, weight: .medium))
			Text(text).font(.system(size: 9.5, weight: .medium)).lineLimit(1)
		}
		.foregroundStyle(tint).padding(.horizontal, 5).padding(.vertical, 1.5).background(Capsule().fill(tint.opacity(0.16)))
	}

	var open: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 6) {
				if inspector.tasks.isEmpty {
					Text("No open tasks").font(.system(size: 10)).foregroundStyle(Ink.dim)
				}
				ForEach(Array(inspector.tasks.enumerated()), id: \.offset) { _, task in
					VStack(alignment: .leading, spacing: 3) {
						Text(task["title"] ?? "").font(.system(size: 12)).lineLimit(2)
						HStack(spacing: 5) {
							if let kind = task["type"], !kind.isEmpty {
								label(kind, kind == "bug" ? Ink.bad : Ink.dim)
							}
							if let domain = task["domain"], let tone = Board.domains.first(where: { $0.0 == domain }) {
								label(domain, Color(nsColor: Sheet.tone(tone.1)))
							}
						}
					}
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(.horizontal, 8).padding(.vertical, 5)
					.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.tile))
					.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.line, lineWidth: 1))
				}
			}
		}
	}

	var tabs: some View {
		HStack(spacing: 6) {
			Pill(title: "Tasks \(inspector.tasks.count)", on: inspector.tab == "tasks") { inspector.tab = "tasks" }
			Pill(title: "Sent \(inspector.sent.count)", on: inspector.tab == "sent") { inspector.tab = "sent" }
			Spacer(minLength: 0)
		}
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			header
			if !inspector.granted {
				Text("Accessibility is not granted to Slyed: System Settings, Privacy and Security, Accessibility")
					.font(.system(size: 11)).foregroundStyle(Ink.warn).frame(maxWidth: .infinity, alignment: .leading)
			}
			writing
			tabs
			if inspector.tab == "tasks" {
				open
			} else {
				history
			}
		}
		.padding(.horizontal, 10).padding(.bottom, 10).padding(.top, 28)
		.foregroundStyle(Ink.fg)
		.tint(Ink.accent)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
	}
}

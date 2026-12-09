import AppKit
import SwiftUI
import tray

struct KitPanel: View {
	@ObservedObject var model: Model

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
	}

	func open(_ path: String, _ line: Int?) {
		model.kitOpen = false
		model.boardOpen = false
		model.jump(path, line)
	}

	func row(_ title: String, _ detail: String, _ tip: String, _ action: @escaping () -> Void) -> some View {
		Hover { over in
			HStack(spacing: 6) {
				Text(title).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
				Spacer(minLength: 2)
				Text(detail).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
			}
			.padding(.horizontal, 4).padding(.vertical, 3)
			.background(RoundedRectangle(cornerRadius: Ink.row).fill(over ? Ink.hover : Color.clear))
			.contentShape(Rectangle())
			.cursor(.pointingHand).onTapGesture { action() }
		}
		.tip(tip)
	}

	var body: some View {
		let kit = model.kit
		VStack(spacing: 0) {
			HStack(alignment: .top, spacing: 0) {
				VStack(alignment: .leading, spacing: 3) {
					head("Tasks · \(kit.tasks.count)")
					ScrollView {
						VStack(spacing: 0) {
							ForEach(Array(kit.tasks.enumerated()), id: \.offset) { _, task in
								row("#" + task.id + " " + task.title, task.status, "#" + task.id) {
									model.kitOpen = false
									model.boardOpen = false
									model.converse(nil, "#" + task.id + " " + task.title, "", taskText(kit.top, task.id))
								}
							}
						}
					}
					.scrollIndicators(.never)
				}
				.padding(10).frame(width: 340)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 3) {
					head("Agents · \(kit.agents.count)")
					ForEach(kit.agents, id: \.self) { path in
						row(((path as NSString).lastPathComponent as NSString).deletingPathExtension, "", path) { open(path, nil) }
					}
					head("Skills · \(kit.skills.count)")
					ScrollView {
						VStack(spacing: 0) {
							ForEach(kit.skills, id: \.self) { path in
								row(((path as NSString).deletingLastPathComponent as NSString).lastPathComponent, "", path) { open(path, nil) }
							}
						}
					}
					.scrollIndicators(.never)
					head("Facts")
					HStack(spacing: 6) {
						Text("slyed facts").font(.system(size: 12)).lineLimit(1)
						Spacer(minLength: 2)
						Text(kit.facts == 0 ? "not written, run slyed-init" : "\(kit.facts)").font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
					}
					.padding(.horizontal, 4).padding(.vertical, 3)
				}
				.padding(10).frame(width: 250)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 3) {
					head("Memory · \(kit.memory.count)")
					ScrollView {
						LazyVStack(alignment: .leading, spacing: 2) {
							ForEach(Array(kit.memory.enumerated()), id: \.offset) { _, entry in
								Hover { over in
									VStack(alignment: .leading, spacing: 1) {
										HStack(spacing: 6) {
											Text(entry.kind).font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.accent)
											Text(entry.asked).font(.system(size: 12, weight: .semibold)).lineLimit(2)
										}
										Text(entry.answer).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(3)
									}
									.padding(.horizontal, 4).padding(.vertical, 4)
									.frame(maxWidth: .infinity, alignment: .leading)
									.background(RoundedRectangle(cornerRadius: Ink.row).fill(over ? Ink.hover : Color.clear))
									.contentShape(Rectangle())
								}
							}
						}
						.background(Thin())
					}
					.scrollIndicators(.visible)
				}
				.padding(10).frame(maxWidth: .infinity)
			}
		}
		.foregroundStyle(Ink.fg)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
		.background(Ink.pane, ignoresSafeAreaEdges: [])
		.clipShape(RoundedRectangle(cornerRadius: Ink.card))
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1))
	}
}

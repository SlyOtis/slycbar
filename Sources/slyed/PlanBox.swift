import AppKit
import SwiftUI

struct NoteCard: ViewModifier {
	let focused: Bool

	func body(content: Content) -> some View {
		let shape = RoundedRectangle(cornerRadius: Ink.float)
		content
			.padding(8)
			.background(shape.fill(Ink.slab.opacity(0.88)))
			.background(.regularMaterial, in: shape)
			.overlay(shape.fill(LinearGradient(colors: [Ink.hover, Color.clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.14))).allowsHitTesting(false))
			.overlay(shape.strokeBorder(Ink.hover, lineWidth: 1).allowsHitTesting(false))
			.overlay(shape.strokeBorder(Ink.accent.opacity(0.55), lineWidth: 1).opacity(focused ? 1 : 0).allowsHitTesting(false))
			.overlay(shape.stroke(Ink.accent.opacity(0.16), lineWidth: 3).opacity(focused ? 1 : 0).allowsHitTesting(false))
			.shadow(color: .black.opacity(0.4), radius: 24, y: 8)
			.animation(.easeOut(duration: 0.18), value: focused)
	}
}

struct NoteField: View {
	let placeholder: String
	@Binding var text: String
	var focus: FocusState<Bool>.Binding
	let send: () -> Void
	let close: () -> Void

	var body: some View {
		TextField(placeholder, text: $text, axis: .vertical)
			.textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 13)).foregroundStyle(Ink.fg).lineLimit(2...10)
			.frame(maxWidth: .infinity, alignment: .leading)
			.focused(focus)
			.onKeyPress(keys: [.return]) { press in
				if press.modifiers.contains(.shift) {
					return .ignored
				}
				send()
				return .handled
			}
			.onKeyPress(.escape) {
				close()
				return .handled
			}
	}
}

struct SendDisc: View {
	let tip: String
	let enabled: Bool
	let action: () -> Void
	@State private var over = false

	var body: some View {
		Button(action: { if enabled { action() } }) {
			Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.white)
				.frame(width: 30, height: 30)
				.background(Circle().fill(Ink.accent))
				.overlay(Circle().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.3), Color.clear], startPoint: .top, endPoint: .center), lineWidth: 1))
				.brightness(over && enabled ? 0.12 : 0)
				.shadow(color: .black.opacity(0.3), radius: 1, y: 1)
				.contentShape(Circle())
		}
		.buttonStyle(.plain).focusable(false).opacity(enabled ? 1 : 0.4).cursor(.pointingHand).onHover { over = $0 }.tip(tip)
	}
}

struct PlanBox: View {
	@ObservedObject var model: Model
	@FocusState private var focus: Bool

	var body: some View {
		let empty = model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
		VStack(alignment: .leading, spacing: 8) {
			if !model.pointed.isEmpty {
				HStack(spacing: 6) {
					PlanTarget(model: model)
					Spacer(minLength: 0)
				}
			}
			NoteField(placeholder: "The order to plan, Claude Code reads the repo and drafts the tasks", text: $model.query, focus: $focus, send: { if !empty { model.pick() } }, close: { model.close() })
			HStack(spacing: 8) {
				Text("↵ send · ⇧↵ new line · esc close").font(.system(size: 10, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1)
				Spacer(minLength: 0)
				SendDisc(tip: "Plan the order as tasks, Claude Code reads the repo first", enabled: !empty) { model.pick() }
			}
		}
		.frame(width: 544, alignment: .leading)
		.modifier(NoteCard(focused: focus))
		.foregroundStyle(Ink.fg)
		.onAppear { focus = true }
	}
}

import AppKit
import SwiftUI

struct Request: View {
	@ObservedObject var model: Model
	@ObservedObject var live: Live
	@FocusState private var focus: Bool

	var body: some View {
		let repo = live.repos.first { model.root == $0 || model.root.hasPrefix($0 + "/") } ?? live.repos.first ?? ""
		let empty = model.request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
		VStack(alignment: .leading, spacing: 8) {
			HStack(spacing: 8) {
				Image(systemName: "plus.bubble").font(.system(size: 12)).foregroundStyle(Ink.accent)
				Text("New request").font(.system(size: 13, weight: .semibold))
				Text(model.short(repo)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
				Spacer(minLength: 8)
				Icon(name: "xmark", tip: "Close, esc") { model.requesting = false }
			}
			TextField("What is wanted, in your own words; the first line is the title", text: $model.request, axis: .vertical)
				.textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 13)).lineLimit(3...12).focused($focus)
				.onSubmit { model.take(repo, model.wanted, model.layer, model.request) }
				.padding(8)
				.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.tile))
				.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(focus ? Ink.accent : Ink.line, lineWidth: 1))
			HStack(spacing: 5) {
				ForEach(["feature", "bug"], id: \.self) { kind in
					Pill(title: kind, on: model.wanted == kind) { model.wanted = kind }
				}
				Rectangle().fill(Ink.line).frame(width: 1, height: 14).padding(.horizontal, 3)
				ForEach(Board.domains, id: \.0) { domain in
					Pill(title: domain.0, on: model.layer == domain.0) { model.layer = domain.0 }
				}
				Spacer(minLength: 8)
				Button(action: { model.take(repo, model.wanted, model.layer, model.request) }) {
					HStack(spacing: 6) {
						Image(systemName: "paperplane.fill").font(.system(size: 11))
						Text("Take").font(.system(size: 12, weight: .medium))
						Text("↵").font(.system(size: 10, weight: .medium, design: .monospaced))
							.padding(.horizontal, 5).padding(.vertical, 1).background(RoundedRectangle(cornerRadius: Ink.chip).fill(Color.white.opacity(0.18)))
					}
					.foregroundStyle(Color.white).padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 5)
					.background(Capsule().fill(Ink.accent))
				}
				.buttonStyle(.plain).cursor(.pointingHand).focusable(false).disabled(empty || repo.isEmpty).opacity(empty || repo.isEmpty ? 0.5 : 1).tip("Write the task file and tell the session of this project")
			}
		}
		.padding(14)
		.foregroundStyle(Ink.fg)
		.focusEffectDisabled()
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: Ink.float))
		.overlay(RoundedRectangle(cornerRadius: Ink.float).strokeBorder(Ink.line, lineWidth: 1))
		.shadow(color: .black.opacity(0.45), radius: 28, y: 10)
		.frame(maxWidth: 760)
		.onAppear { focus = true }
	}
}

import AppKit
import SwiftUI
import tray

struct QuestionsPanel: View {
	@ObservedObject var model: Model

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			ScrollViewReader { proxy in
				ScrollView {
					VStack(alignment: .leading, spacing: 6) {
						ForEach(model.unanswered) { asked in
							let current = asked.id == model.question
							VStack(alignment: .leading, spacing: 4) {
								HStack(spacing: 7) {
									Image(systemName: asked.mark).font(.system(size: 12)).foregroundStyle(asked.tint)
									Text(asked.label).font(.system(size: 12, weight: .bold)).monospacedDigit()
									Text(model.origin(asked)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
									Text(asked.kind).font(.system(size: 11)).foregroundStyle(Ink.dim)
									Text(asked.domain.isEmpty ? "no domain" : asked.domain).font(.system(size: 11)).foregroundStyle(Ink.dim)
									Text(asked.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(current ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.tail)
									Spacer(minLength: 2)
								}
								Markdown(text: asked.text, base: model.folder).frame(maxWidth: .infinity, alignment: .leading)
								if !asked.why.isEmpty {
									Text(asked.why).font(.system(size: 11)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading)
								}
								if asked.status == "pending", !asked.picks.isEmpty {
									HStack(spacing: 6) {
										ForEach(asked.picks, id: \.self) { pick in
											Button(pick) { model.respond(asked.id, pick) }.buttonStyle(.bordered).controlSize(.small).cursor(.pointingHand)
										}
									}
								}
								if asked.status == "pending", !asked.suggestion.isEmpty {
									HStack(alignment: .firstTextBaseline, spacing: 6) {
										Text(asked.suggestion).font(.system(size: 12)).foregroundStyle(Ink.dim).textSelection(.enabled).cursor(.iBeam)
										Button("Take") { model.respond(asked.id, asked.suggestion) }.buttonStyle(.bordered).controlSize(.small).cursor(.pointingHand)
									}
								}
								if !asked.answer.isEmpty {
									HStack(alignment: .firstTextBaseline, spacing: 6) {
										Image(systemName: "arrowshape.turn.up.left").font(.system(size: 10)).foregroundStyle(asked.tint)
										Text(asked.answer).font(.system(size: 12)).foregroundStyle(Ink.dim).textSelection(.enabled).cursor(.iBeam)
									}
								}
							}
							.padding(10)
							.frame(maxWidth: .infinity, alignment: .leading)
							.background(RoundedRectangle(cornerRadius: Ink.group).fill(Color(nsColor: Sheet.tone(0x2b2d33))))
							.background(RoundedRectangle(cornerRadius: Ink.group).fill(current ? Ink.hover : Color.clear))
							.overlay(RoundedRectangle(cornerRadius: Ink.group).strokeBorder(current ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
							.contentShape(Rectangle())
							.cursor(.pointingHand).onTapGesture { model.visit(asked.id) }
							.id(asked.id)
						}
					}
					.background(Thin())
				}
				.scrollIndicators(.visible)
				.onChange(of: model.question) { _, at in
					withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(at, anchor: .center) }
				}
			}
		}
		.foregroundStyle(Ink.fg)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}
}

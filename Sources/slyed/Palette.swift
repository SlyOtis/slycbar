import AppKit
import SwiftUI
import tray

struct Palette: View {
	@ObservedObject var model: Model
	@FocusState private var focus: Bool

	var body: some View {
		VStack(spacing: 0) {
			if model.palette == "answer", let agent = model.asking {
				VStack(alignment: .leading, spacing: 6) {
					HStack(spacing: 8) {
						Circle().fill(agent.color).frame(width: 9, height: 9).shadow(color: agent.color, radius: 5)
						Text(agent.name).font(.system(size: 13, weight: .semibold))
						Text(agent.status).font(.system(size: 10, weight: .semibold)).foregroundStyle(agent.color).padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(agent.color.opacity(0.18)))
						Spacer(minLength: 0)
						Text(model.short(agent.dir)).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
					}
					ScrollView {
						Markdown(model: model, text: agent.last.isEmpty ? "No message read from this session." : agent.last, base: agent.dir).background(Thin())
					}
					.environment(\.openURL, OpenURLAction { model.follow($0) })
					.frame(maxHeight: 360)
					if !agent.questions.isEmpty {
						ScrollView(.horizontal) {
							HStack(spacing: 5) {
								Text("open").font(.system(size: 10)).foregroundStyle(Ink.dim)
								ForEach(agent.questions, id: \.self) { entry in
									let parts = entry.components(separatedBy: "\t")
									Button(action: { model.query += (model.query.isEmpty || model.query.hasSuffix(" ") ? "" : " ") + parts[0].lowercased() + " " }) {
										Text(parts[0]).font(.system(size: 11, weight: .bold)).foregroundStyle(Color.white).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(Ink.accent))
									}
									.buttonStyle(.plain).cursor(.pointingHand).focusable(false).tip(parts.count > 1 ? parts[1] : "")
								}
							}
						}
						.scrollIndicators(.never)
					}
				}
				.padding(10)
				Rectangle().fill(Ink.line).frame(height: 1)
			}
			HStack(spacing: 8) {
				Image(systemName: model.palette == "answer" ? "arrowshape.turn.up.left" : model.palette == "comment" ? "text.bubble" : model.palette == "order" ? "list.bullet.clipboard" : model.palette == "line" ? "number" : model.palette == "github" ? "text.bubble" : "magnifyingglass").font(.system(size: 13)).foregroundStyle(Ink.dim)
				if model.palette == "search", !model.scope.isEmpty {
					HStack(spacing: 3) {
						Text("@" + (["scout": "inspiration", "design": "designer"][model.scope] ?? model.scope)).font(.system(size: 11, weight: .semibold))
						Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
					}
					.foregroundStyle(Color.white).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(Ink.accent))
					.contentShape(Capsule())
					.cursor(.pointingHand).onTapGesture {
						model.scope = ""
						model.search()
					}
					.tip("Searching this page only; click searches everywhere")
				}
			TextField(model.palette == "line" ? "Go to line" : model.palette == "github" ? "Comment on the selected line, it is sent to GitHub on this pull request" : model.palette == "answer" ? "Answer the agent" : model.palette == "order" ? "The order to plan, Claude Code reads the repo and drafts the tasks" : model.palette == "comment" ? (model.step >= 0 ? "Comment on this change, it goes with accept or reject" : "Comment to the agent on this spot") : model.palette == "recent" ? "Recent files" : model.scope == "board" ? "Search the tasks: number, title, kind, status, branch, session" : model.scope == "scout" ? "Search the repos and posts: name, description, tag, words or /regexp/" : model.scope == "memory" ? "Search the records, words or /regexp/" : model.scope == "git" ? "Search the branches, repos and tasks" : model.scope == "settings" ? "Search the settings: name, section or what it does" : model.palette == "search" ? "Search actions, files and text" : "Go to file, or type / or ~ to browse", text: $model.query)
				.textFieldStyle(.plain).cursor(.iBeam).font(.system(size: 14)).padding(.vertical, 10)
				.focused($focus)
				.onSubmit { model.pick() }
				.onKeyPress(.downArrow) { model.at = min(model.at + 1, max(0, model.count - 1)); return .handled }
				.onKeyPress(.upArrow) { model.at = max(model.at - 1, 0); return .handled }
				.onKeyPress(.escape) { model.close(); return .handled }
				if model.busy && model.palette == "search" {
					ProgressView().controlSize(.small)
				}
				Text("esc").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.dim).padding(.horizontal, 6).padding(.vertical, 2).overlay(RoundedRectangle(cornerRadius: Ink.chip).strokeBorder(Ink.line, lineWidth: 1))
					.cursor(.pointingHand).onTapGesture { model.close() }
			}
			.padding(.horizontal, 12)
			if model.palette == "search", model.scope == "board" {
				Rectangle().fill(Ink.line).frame(height: 1)
				let shown = model.live.cards.filter(model.passes).count
				HStack(spacing: 6) {
					Text("DOMAIN").font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
					ForEach(Board.domains, id: \.0) { domain in
						let on = model.filter.contains(domain.0)
						Pill(title: domain.0, on: on) {
							if on { model.filter.remove(domain.0) } else { model.filter.insert(domain.0) }
						}
						.tip(on ? "Shown, click hides " + domain.0 : "Show only " + domain.0 + (model.filter.isEmpty ? "" : " beside the domains picked"))
					}
					if !model.filter.isEmpty {
						Act(name: "xmark.circle", tip: "Show every domain") { model.filter = [] }
					}
					Spacer(minLength: 6)
					Text("\(shown) of \(model.live.cards.count) tasks").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
				}
				.padding(.horizontal, 12).padding(.vertical, 7)
			}
			if model.palette == "search" && !model.hits.isEmpty {
				Rectangle().fill(Ink.line).frame(height: 1)
				ScrollView {
					VStack(alignment: .leading, spacing: 0) {
						ForEach(Array(model.hits.enumerated()), id: \.element.id) { at, hit in
							if at == 0 || model.hits[at - 1].section != hit.section {
								Text(hit.section.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 3)
							}
							HStack(spacing: 9) {
								Image(systemName: hit.icon).font(.system(size: 12)).foregroundStyle(at == model.at ? Color.white : Ink.dim).frame(width: 18)
								Text(hit.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
								Text(hit.detail).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
								Spacer(minLength: 6)
								if !hit.hint.isEmpty {
									Text(hit.hint).font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.dim).padding(.horizontal, 5).padding(.vertical, 1)
										.overlay(RoundedRectangle(cornerRadius: Ink.chip).strokeBorder(Ink.line, lineWidth: 1))
								}
							}
							.padding(.horizontal, 10).padding(.vertical, 5)
							.background(RoundedRectangle(cornerRadius: Ink.row).fill(at == model.at ? Ink.accent.opacity(0.55) : Color.clear).padding(.horizontal, 4))
							.contentShape(Rectangle())
							.cursor(.pointingHand).onTapGesture {
								model.at = at
								model.pick()
							}
						}
					}
					.padding(.bottom, 6)
				}
				.scrollIndicators(.never)
				.frame(maxHeight: 420)
				Rectangle().fill(Ink.line).frame(height: 1)
				HStack(spacing: 12) {
					Text("↑↓ move")
					Text("↵ open")
					Text("esc close")
					Spacer(minLength: 0)
				}
				.font(.system(size: 10)).foregroundStyle(Ink.dim).padding(.horizontal, 12).padding(.vertical, 5)
			}
			if model.palette != "line" && model.palette != "search" && !model.results.isEmpty {
				Rectangle().fill(Ink.line).frame(height: 1)
				VStack(spacing: 0) {
					ForEach(Array(model.results.enumerated()), id: \.element) { at, entry in
						let parts = entry.components(separatedBy: "\t")
						let path = parts[0].hasSuffix("/") ? String(parts[0].dropLast()) : parts[0]
						HStack(spacing: 8) {
							Text((path as NSString).lastPathComponent + (parts[0].hasSuffix("/") ? "/" : parts.count > 1 ? ":" + parts[1] : "")).fontWeight(.semibold).fixedSize()
							Text(parts.count > 2 ? parts[2] : model.short((path as NSString).deletingLastPathComponent)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(parts.count > 2 ? .tail : .head)
							Spacer(minLength: 0)
						}
						.font(.system(size: 12))
						.padding(.horizontal, 10).padding(.vertical, 4)
						.background(at == model.at ? Ink.accent.opacity(0.5) : Color.clear)
						.contentShape(Rectangle())
						.cursor(.pointingHand).onTapGesture {
							model.at = at
							model.pick()
						}
					}
				}
				.padding(.vertical, 4)
			}
		}
		.foregroundStyle(Ink.fg)
		.frame(width: 560)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: Ink.float))
		.overlay(RoundedRectangle(cornerRadius: Ink.float).strokeBorder(model.palette == "answer" ? AnyShapeStyle(LinearGradient(colors: [Ink.accent, Ink.accent.opacity(0.15), Ink.info.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(Ink.line), lineWidth: 1))
		.shadow(color: .black.opacity(0.4), radius: 24, y: 8)
		.onAppear { focus = true }
	}
}

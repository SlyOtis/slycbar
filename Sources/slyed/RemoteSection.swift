import AppKit
import SwiftUI
import tray

struct RemoteSection: View {
	@ObservedObject var model: Model
	@ObservedObject var remote: Remote

	func stamp(_ text: String) -> String {
		String(text.prefix(16)).replacingOccurrences(of: "T", with: " ")
	}

	func tint(_ one: Pull) -> Color {
		one.state == "merged" ? Ink.busy : one.state == "closed" ? Ink.bad : one.draft ? Ink.dim : Ink.good
	}

	func chip(_ text: String, _ color: Color) -> some View {
		Text(text).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(color).padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(color.opacity(0.16))).lineLimit(1).fixedSize()
	}

	func label(_ icon: String, _ text: String, _ on: Bool) -> some View {
		Label(text, systemImage: icon).labelStyle(.titleAndIcon).font(.system(size: 11, weight: on ? .medium : .regular)).foregroundStyle(on ? Ink.accent : Ink.dim).lineLimit(1)
	}

	func row(_ one: Pull) -> some View {
		let current = one.id == remote.opened
		return HStack(alignment: .top, spacing: 8) {
			Circle().fill(one.unseen > 0 ? Ink.accent : Color.clear).frame(width: 7, height: 7).padding(.top, 5)
			VStack(alignment: .leading, spacing: 2) {
				Text(one.title).font(.system(size: 12, weight: one.unseen > 0 ? .semibold : .regular)).lineLimit(2)
				Text([one.label, one.author, stamp(one.updated)].joined(separator: " · ")).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
			}
			Spacer(minLength: 4)
			VStack(alignment: .trailing, spacing: 3) {
				HStack(spacing: 4) {
					chip(one.draft && one.state == "open" ? "draft" : one.state, tint(one))
					if one.comments > 0 {
						Label("\(one.comments)", systemImage: "text.bubble").labelStyle(.titleAndIcon).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
					}
				}
				if one.unseen > 0 {
					chip("\(one.unseen) new", Ink.accent)
				}
			}
		}
		.padding(.horizontal, 8).padding(.vertical, 5)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(current ? Ink.hover : Ink.tile))
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture {
			if current {
				remote.opened = 0
			} else {
				remote.open(one)
			}
		}
		.tip(one.url + (current ? ", click to close it" : ", click to read it here"))
	}

	func list(_ shown: [Pull], _ width: CGFloat) -> some View {
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 9) {
				Text(remote.filtered ? "\(shown.count) of \(remote.items.count)" : "\(remote.items.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
					.tip("The pull requests shown of all the pull requests read")
				Menu {
					ForEach(Remote.reasons, id: \.0) { one in
						Button(one.1) { remote.reason = one.0 }
					}
				} label: {
					label("person.crop.circle", remote.reason.isEmpty ? "reason" : Remote.reasons.first { $0.0 == remote.reason }?.1 ?? "reason", !remote.reason.isEmpty)
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("Reason: why the pull request concerns you, authored, review requested, assigned or mentioned")
				Menu {
					ForEach([("", "every state"), ("open", "open"), ("merged", "merged"), ("closed", "closed")], id: \.0) { one in
						Button(one.1) { remote.state = one.0 }
					}
				} label: {
					label("circle.dashed", remote.state.isEmpty ? "state" : remote.state, !remote.state.isEmpty)
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().cursor(.pointingHand).tip("State: open, merged or closed")
				Icon(name: "sparkle", on: remote.news, tip: "Only the pull requests with remote changes you have not looked at") { remote.news.toggle() }
				if remote.filtered {
					Icon(name: "xmark.circle", tip: "Clear every filter") { remote.clear() }
				}
				Icon(name: "arrow.clockwise", tip: "Read the pull requests from the store again") { remote.load() }
				if !remote.busy.isEmpty {
					ProgressView().controlSize(.small)
				}
				Spacer(minLength: 0)
			}
			ScrollView {
				LazyVStack(alignment: .leading, spacing: 4) {
					if shown.isEmpty {
						Text(remote.items.isEmpty ? "No pull request read yet. slybar pulls fetch reads the pull requests of the gh login, Slyed runs it on the interval GitHub asks for." : "Nothing matches.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading)
					}
					ForEach(shown) { row($0) }
				}
				.padding(.trailing, 6)
				.background(Thin())
			}
			.scrollIndicators(.visible)
		}
		.frame(width: width)
	}

	func note(_ item: PullNote) -> some View {
		VStack(alignment: .leading, spacing: 3) {
			HStack(spacing: 6) {
				Text(item.author).font(.system(size: 11, weight: .semibold)).lineLimit(1)
				Text(Remote.kinds[item.kind] ?? item.kind).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1)
				if !item.state.isEmpty {
					chip(item.state.lowercased().replacingOccurrences(of: "_", with: " "), item.state == "APPROVED" ? Ink.good : item.state == "CHANGES_REQUESTED" ? Ink.bad : Ink.dim)
				}
				Spacer(minLength: 4)
				if item.unseen {
					chip("new", Ink.accent)
				}
				Text(stamp(item.created)).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
				if !item.url.isEmpty {
					Act(name: "safari", tip: "Open this comment on GitHub in Slyb, return") { remote.visit(item.url) }
				}
			}
			if !item.path.isEmpty {
				Text(item.path + (item.line > 0 ? ":\(item.line)" : "")).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head).textSelection(.enabled).cursor(.iBeam)
			}
			if !item.body.isEmpty {
				Markdown(model: model, text: item.body)
			}
		}
		.padding(8)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(RoundedRectangle(cornerRadius: Ink.row).fill(item.unseen ? Ink.accent.opacity(0.12) : Ink.tile))
	}

	func detail(_ one: Pull) -> some View {
		ScrollView {
			VStack(alignment: .leading, spacing: 8) {
				Text(one.title).font(.system(size: 13, weight: .semibold)).textSelection(.enabled).cursor(.iBeam)
				HStack(spacing: 6) {
					chip(one.draft && one.state == "open" ? "draft" : one.state, tint(one))
					Text([one.label, one.author].joined(separator: " · ")).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
					Counts(added: one.additions, removed: one.deletions)
					Text("\(one.files) files").font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
					Spacer(minLength: 0)
					Act(name: "safari", tip: "Open the pull request on GitHub in Slyb, return") { remote.visit(one.url) }
				}
				Text(one.head + " into " + one.base).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
				Rectangle().fill(Ink.line).frame(height: 1)
				if remote.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
					Text("No description.").font(.system(size: 11)).foregroundStyle(Ink.dim)
				} else {
					Markdown(model: model, text: remote.body)
				}
				if remote.notes.isEmpty {
					Text("No review, comment or review comment.").font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
				ForEach(remote.notes) { note($0) }
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(.trailing, 6)
			.background(Thin())
		}
		.scrollIndicators(.visible)
	}

	var body: some View {
		let shown = remote.shown
		let one = remote.current
		GeometryReader { area in
			let share = CGFloat(model.splits["split.remote.side"] ?? 0.45)
			let room = max(area.size.width - 6, 1)
			HStack(alignment: .top, spacing: 0) {
				list(shown, one == nil ? area.size.width : room * share).frame(maxHeight: .infinity, alignment: .top)
				if let one {
					Splitter(model: model, key: "split.remote.side", total: room, usual: 0.45)
					detail(one).frame(width: room * (1 - share)).frame(maxHeight: .infinity, alignment: .top)
				}
			}
			.frame(width: area.size.width, height: area.size.height, alignment: .topLeading)
		}
		.modifier(Screen(model: model))
	}
}

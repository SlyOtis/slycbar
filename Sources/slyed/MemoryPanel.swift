import AppKit
import SwiftUI
import SceneKit
import tray

struct MemoryPanel: View {
	@ObservedObject var model: Model
	@ObservedObject var recall: Recall
	@State private var over = ""
	@State private var drawn = false

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
	}

	func entry(_ icon: String, _ title: String, _ detail: String, _ on: Bool, _ tip: String, depth: Int = 0, fold: Bool? = nil, toggle: @escaping () -> Void = {}, _ action: @escaping () -> Void) -> some View {
		Hover { over in
			HStack(spacing: 6) {
				if let fold {
					Image(systemName: fold ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 10, height: 16)
						.contentShape(Rectangle()).onTapGesture(perform: toggle)
				} else {
					Color.clear.frame(width: 10, height: 1)
				}
				Image(systemName: icon).font(.system(size: 11)).foregroundStyle(on ? Ink.accent : Ink.dim).frame(width: 16)
				Text(title).font(.system(size: 12, weight: depth == 0 ? .medium : .regular)).foregroundStyle(depth == 0 || on ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.middle)
				Spacer(minLength: 2)
				Text(detail).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
			}
			.padding(.leading, 4 + Double(depth) * 14).padding(.trailing, 6).padding(.vertical, 4)
			.background(RoundedRectangle(cornerRadius: 6).fill(on ? Ink.accent.opacity(0.22) : over ? Ink.hover : Color.clear))
			.contentShape(Rectangle())
			.onTapGesture(perform: action)
		}
		.tip(tip)
	}

	func pick(_ store: String, _ session: String? = nil, _ project: String? = nil) {
		let same = recall.store == store && recall.session == session && recall.project == project
		recall.store = store
		recall.session = same && (session != nil || project != nil) ? nil : session
		recall.project = same && (session != nil || project != nil) ? nil : project
		if !store.isEmpty {
			recall.open.insert(store)
		}
		recall.seek()
	}

	func fold(_ store: String) {
		if recall.open.contains(store) {
			recall.open.remove(store)
		} else {
			recall.open.insert(store)
		}
	}

	func sessions(_ store: MemoStore, _ list: [MemoSession], _ depth: Int, _ blank: Bool) -> some View {
		ForEach(list.filter { !$0.session.isEmpty || blank }) { one in
			entry("text.bubble", one.session.isEmpty ? "no session" : one.title.isEmpty ? String(one.session.prefix(8)) : one.title, "\(one.rows)", recall.store == store.id && recall.session == one.session,
				one.session.isEmpty ? "Records written before the session was kept on the record" : one.session + "  " + String(one.t.prefix(10)), depth: depth) {
				pick(store.id, one.session)
			}
			.opacity(one.session.isEmpty ? 0.75 : 1)
		}
	}

	func tree(_ store: MemoStore, _ tasks: [MemoStore], _ talks: [String: [MemoSession]]) -> some View {
		let open = recall.open.contains(store.id)
		let projects = store.projects.count > 1 || store.projects.keys.first.map { $0 != store.label } == true ? store.projects.sorted { ($0.value, $1.key) > ($1.value, $0.key) } : []
		let own = talks[store.id] ?? []
		return VStack(spacing: 2) {
			entry("folder", recall.short(store.label), "\(store.rows)", recall.store == store.id && recall.session == nil && recall.project == nil, store.repo,
				fold: projects.isEmpty && tasks.isEmpty && own.isEmpty ? nil : open, toggle: { fold(store.id) }) {
				pick(store.id)
			}
			if open {
				ForEach(projects, id: \.key) { one in
					entry("shippingbox", recall.short(one.key), "\(one.value)", recall.store == store.id && recall.project == one.key, "Records written in " + one.key, depth: 1) {
						pick(store.id, nil, one.key)
					}
				}
				ForEach(tasks) { task in
					entry("arrow.triangle.branch", task.task, "\(task.rows)", recall.store == task.id && recall.session == nil, task.repo, depth: 1) {
						pick(task.id)
					}
					sessions(task, talks[task.id] ?? [], 2, false)
				}
				sessions(store, own.filter { !$0.session.isEmpty } + own.filter { $0.session.isEmpty }, 1, true)
			}
		}
	}

	func field(_ title: String, _ text: Binding<String>, _ tall: Double) -> some View {
		VStack(alignment: .leading, spacing: 3) {
			head(title)
			TextEditor(text: text).font(.system(size: 12)).scrollContentBackground(.hidden).padding(4)
				.frame(minHeight: tall, maxHeight: tall > 60 ? .infinity : tall)
				.background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
		}
	}

	func card(_ memo: Memo) -> some View {
		Hover { over in
			let on = recall.picked == memo.id
			VStack(alignment: .leading, spacing: 4) {
				HStack(alignment: .firstTextBaseline, spacing: 6) {
					Label(memo.c.isEmpty ? "no domain" : memo.c, systemImage: "scope").font(.system(size: 9.5, weight: .medium)).foregroundStyle(memo.c.isEmpty ? Ink.dim : Ink.accent)
						.padding(.horizontal, 5).padding(.vertical, 0.5).background(Capsule().fill((memo.c.isEmpty ? Ink.dim : Ink.accent).opacity(0.16))).fixedSize()
					Text(memo.q).font(.system(size: 12, weight: .semibold)).lineLimit(2)
					Spacer(minLength: 4)
					if let score = recall.scores[memo.id] {
						Text(String(format: "%.1f", score)).font(.system(size: 9)).monospacedDigit().foregroundStyle(Ink.dim)
					}
				}
				Text(memo.a).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(2)
				HStack(spacing: 10) {
					Text(String(memo.t.prefix(10))).monospacedDigit()
					if recall.store.isEmpty || recall.project == nil {
						Label(recall.short(memo.p), systemImage: "folder")
					}
					if !memo.k.isEmpty {
						Text(memo.k.joined(separator: " · "))
					}
				}
				.font(.system(size: 9.5)).foregroundStyle(Ink.dim).lineLimit(1)
			}
			.padding(8)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(RoundedRectangle(cornerRadius: 9).fill(on ? Ink.accent.opacity(0.22) : over ? Ink.hover : Color.white.opacity(0.08)))
			.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
			.contentShape(Rectangle())
			.onTapGesture { recall.pick(memo) }
			.contextMenu { Gate(model: model, kind: "record", target: (memo.store == "global" ? "g" : "p") + memo.n, title: "this record") }
		}
	}

	func web(_ shown: [Memo]) -> ([Galaxy.Spot], [(String, String)]) {
		let list = Array(shown.prefix(400))
		var spots: [Galaxy.Spot] = []
		var links: [(String, String)] = []
		var at: [String: SCNVector3] = [:]
		func put(_ id: String, _ kind: String, _ title: String, _ detail: String, _ tone: Int, _ size: CGFloat, _ place: SCNVector3, _ label: String) {
			spots.append(Galaxy.Spot(id: id, kind: kind, title: title, detail: detail, color: Sheet.tone(tone), size: size, at: place, live: false, label: label, target: ""))
			at[id] = place
		}
		let repos = Dictionary(grouping: list, by: \.p).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
		for (n, repo) in repos.enumerated() {
			let around = CGFloat(n) / CGFloat(repos.count) * .pi * 2
			let far: CGFloat = repos.count > 1 ? 3 + CGFloat(repos.count) * 0.55 : 0
			let home = SCNVector3(far * cos(around), 0, far * sin(around))
			put("p:" + repo.key, "repo", recall.short(repo.key), "\(repo.value.count) records", 0xe06c75, 0.4, home, recall.short(repo.key))
			let talks = Dictionary(grouping: repo.value.filter { !$0.s.isEmpty }, by: \.s).sorted { $0.key < $1.key }
			for (m, talk) in talks.enumerated() {
				let turn = CGFloat(m) / CGFloat(talks.count) * .pi * 2
				let title = recall.sessions.first { $0.session == talk.key && !$0.title.isEmpty }?.title ?? String(talk.key.prefix(8))
				put("s:" + repo.key + "\t" + talk.key, "session", title, "\(talk.value.count) records · " + recall.short(repo.key), 0xf2a66b, 0.18, SCNVector3(home.x + 1.1 * cos(turn), 1.1, home.z + 1.1 * sin(turn)), "")
				links.append(("s:" + repo.key + "\t" + talk.key, "p:" + repo.key))
			}
			for (m, memo) in repo.value.enumerated() {
				let turn = CGFloat(m) * 2.39996
				let out = 0.5 + 1.9 * sqrt(CGFloat(m + 1) / CGFloat(repo.value.count))
				put("r:" + memo.id, "record", memo.q, memo.a, 0xe5c07b, 0.09, SCNVector3(home.x + out * cos(turn), -0.6 - CGFloat(m % 5) * 0.22, home.z + out * sin(turn)), "")
				links.append(("r:" + memo.id, memo.s.isEmpty ? "p:" + repo.key : "s:" + repo.key + "\t" + memo.s))
			}
		}
		let domains = Dictionary(grouping: list.filter { !$0.c.isEmpty }, by: \.c).sorted { $0.key < $1.key }
		for (n, domain) in domains.enumerated() {
			let around = CGFloat(n) / CGFloat(domains.count) * .pi * 2
			put("c:" + domain.key, "domain", domain.key, "\(domain.value.count) records", 0x56a8f5, 0.3, SCNVector3(2.4 * cos(around), 5, 2.4 * sin(around)), domain.key)
			for memo in domain.value {
				links.append(("r:" + memo.id, "c:" + domain.key))
			}
		}
		var tagged: [String: [Memo]] = [:]
		for memo in list {
			for tag in memo.k {
				tagged[tag, default: []].append(memo)
			}
		}
		for (n, tag) in tagged.filter({ $0.value.count > 1 }).sorted(by: { ($0.value.count, $1.key) > ($1.value.count, $0.key) }).prefix(60).enumerated() {
			let places = tag.value.compactMap { at["r:" + $0.id] }
			let count = CGFloat(places.count)
			let turn = CGFloat(n) * 2.39996
			put("k:" + tag.key, "tag", tag.key, "\(tag.value.count) records", 0x6aab73, 0.12, SCNVector3(places.reduce(0) { $0 + $1.x } / count + 0.8 * cos(turn), -3, places.reduce(0) { $0 + $1.z } / count + 0.8 * sin(turn)), tag.key)
			for memo in tag.value {
				links.append(("r:" + memo.id, "k:" + tag.key))
			}
		}
		var tied: [String: [Memo]] = [:]
		for memo in list {
			for tie in memo.ties {
				tied[tie, default: []].append(memo)
			}
		}
		for (n, tie) in tied.sorted(by: { ($0.value.count, $1.key) > ($1.value.count, $0.key) }).prefix(200).enumerated() {
			let parts = tie.key.components(separatedBy: "\t")
			let places = tie.value.compactMap { at["r:" + $0.id] }
			let count = CGFloat(places.count)
			let turn = CGFloat(n) * 2.39996
			let name = parts.count > 2 && !parts[2].isEmpty && parts[0] != "file" ? parts[1] + " in " + parts[2] : parts.count > 1 ? parts[1] : tie.key
			put("x:" + tie.key, parts[0], name, "\(tie.value.count) records", parts[0] == "file" ? 0x57c1c8 : parts[0] == "symbol" ? 0xb48ead : 0xff7eb6, 0.1, SCNVector3(places.reduce(0) { $0 + $1.x } / count + 0.9 * cos(turn), -5, places.reduce(0) { $0 + $1.z } / count + 0.9 * sin(turn)), tie.value.count > 1 ? (name as NSString).lastPathComponent : "")
			for memo in tie.value {
				links.append(("r:" + memo.id, "x:" + tie.key))
			}
		}
		return (spots, links)
	}

	func chart(_ shown: [Memo]) -> some View {
		let laid = web(shown)
		let spot = laid.0.first { $0.id == over }
		let counted = Dictionary(grouping: laid.0, by: \.kind).mapValues(\.count)
		return ZStack(alignment: .topLeading) {
			Graph(spots: laid.0, links: laid.1, flashes: [:], hover: { over = $0 }, pick: { id in
				let key = String(id.dropFirst(2))
				if id.hasPrefix("r:"), let memo = recall.memos.first(where: { $0.id == key }) {
					recall.pick(memo)
				}
				if id.hasPrefix("c:") {
					recall.domain = key
				}
			}, read: { $0.kind == "record" ? $0.title + "\n" + $0.detail : $0.detail }, home: ("memory\t\(counted["repo"] ?? 0)", SCNVector3(0, 0, 0), min(90, 10 + CGFloat(counted["repo"] ?? 0) * 1.5)))
			VStack(alignment: .leading, spacing: 0) {
				if let spot {
					HStack(spacing: 7) {
						Circle().fill(Color(nsColor: spot.color)).frame(width: 8, height: 8).shadow(color: Color(nsColor: spot.color), radius: 4)
						Text(spot.kind.uppercased()).font(.system(size: 9.5, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
						Text(spot.title).font(.system(size: 12, weight: .semibold)).lineLimit(2)
					}
					Text(spot.detail).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(3).padding(.leading, 15)
				}
				Spacer(minLength: 0)
				HStack(spacing: 12) {
					ForEach([("repo", "repos", 0xe06c75), ("session", "sessions", 0xf2a66b), ("record", "records", 0xe5c07b), ("domain", "domains", 0x56a8f5), ("tag", "tags", 0x6aab73), ("file", "files", 0x57c1c8), ("symbol", "symbols", 0xb48ead)], id: \.0) { kind in
						HStack(spacing: 5) {
							Circle().fill(Color(nsColor: Sheet.tone(kind.2))).frame(width: 6, height: 6).shadow(color: Color(nsColor: Sheet.tone(kind.2)), radius: 3)
							Text("\(counted[kind.0] ?? 0) " + kind.1).monospacedDigit()
						}
					}
					Spacer(minLength: 8)
					Text("drag orbits, shift or right drag pans, scroll or pinch zooms, click a record opens it, click a domain filters").foregroundStyle(Ink.dim.opacity(0.7))
				}
				.font(.system(size: 10.5)).foregroundStyle(Ink.dim)
			}
			.padding(10)
			.allowsHitTesting(false)
		}
		.clipShape(RoundedRectangle(cornerRadius: 10))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}

	func draft(_ one: Lesson) -> some View {
		Hover { over in
			let on = recall.lesson == one.id
			VStack(alignment: .leading, spacing: 4) {
				HStack(alignment: .firstTextBaseline, spacing: 6) {
					Image(systemName: one.mark).font(.system(size: 11)).foregroundStyle(one.tint)
					Text("d\(one.n)").font(.system(size: 10.5, weight: .bold)).monospacedDigit()
					Text(one.status == "auto" ? "auto approved" : one.status).font(.system(size: 9.5, weight: .medium)).foregroundStyle(one.tint)
					Text(one.q).font(.system(size: 12, weight: .semibold)).lineLimit(2)
					Spacer(minLength: 4)
				}
				Text(one.a).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(2)
				HStack(spacing: 10) {
					Text(String(one.at.prefix(10))).monospacedDigit()
					Label(one.c.isEmpty ? "no domain" : one.c, systemImage: "scope")
					if !one.ref.isEmpty {
						Text(one.ref).monospacedDigit()
					}
					if !one.reason.isEmpty {
						Text(one.reason)
					}
				}
				.font(.system(size: 9.5)).foregroundStyle(Ink.dim).lineLimit(1)
			}
			.padding(8)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(RoundedRectangle(cornerRadius: 9).fill(on ? Ink.accent.opacity(0.22) : over ? Ink.hover : Color.white.opacity(0.08)))
			.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
			.contentShape(Rectangle())
			.onTapGesture { recall.choose(one) }
			.contextMenu { Gate(model: model, kind: "draft", target: "d\(one.n)", title: "this draft") }
		}
	}

	func lesson(_ one: Lesson) -> some View {
		let written = !one.ref.isEmpty && ["auto", "accepted", "superseded"].contains(one.status)
		return VStack(alignment: .leading, spacing: 10) {
			head("d\(one.n) · " + (one.status == "auto" ? "auto approved as " + one.ref : written ? one.status + " as " + one.ref : one.status))
			field("Question", $recall.q, 54)
			field("Answer", $recall.a, 140)
			HStack(spacing: 8) {
				Menu {
					Button("no domain") { recall.c = "" }
					ForEach(Recall.domains, id: \.self) { name in
						Button(name) { recall.c = name }
					}
				} label: {
					Image(systemName: "scope").font(.system(size: 12)).foregroundStyle(recall.c.isEmpty ? Ink.dim : Ink.accent)
					Text(recall.c.isEmpty ? "no domain" : recall.c).font(.system(size: 11)).foregroundStyle(recall.c.isEmpty ? Ink.dim : Ink.fg)
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip("The one domain of the lesson")
				Spacer(minLength: 4)
			}
			field("Tags, comma separated", $recall.k, 30)
			if !one.near.isEmpty {
				VStack(alignment: .leading, spacing: 3) {
					head("Nearest records the judge was shown")
					ForEach(one.near, id: \.self) { line in
						Text(line).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(2)
					}
				}
			}
			field("Reason, kept with a rejection", $recall.why, 30)
			Rectangle().fill(Ink.line).frame(height: 1)
			HStack(spacing: 6) {
				Act(name: "checkmark", tip: written ? "Save the edit into the record " + one.ref : "Accept: write the lesson into memory as edited here") { recall.decide(written ? "edit" : "accept", "") }
				Act(name: "xmark", tip: written ? "Reject: drop the record " + one.ref + " with the reason" : "Reject with the reason", danger: true) { recall.decide("reject", "") }
				Menu {
					ForEach(one.near, id: \.self) { line in
						let ref = String(line.prefix { $0 != " " })
						Button(line) { recall.decide("supersede", ref) }
					}
					if one.near.isEmpty {
						Text("no record was near")
					}
				} label: {
					Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 13)).foregroundStyle(Ink.dim)
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip("Supersede: this lesson replaces a record it was shown, the later word stands")
				Spacer(minLength: 4)
				if !one.transcript.isEmpty {
					Act(name: "text.bubble", tip: "Open the turn it came from") { recall.turn() }
				}
			}
		}
	}

	var body: some View {
		let shown = recall.shown
		let memo = recall.memo
		let talks = Dictionary(grouping: recall.sessions, by: \.store)
		let tasks = Dictionary(grouping: recall.stores.filter { !$0.parent.isEmpty }, by: \.parent)
		let repos = recall.stores.filter { $0.parent.isEmpty }
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "brain").font(.system(size: 13)).foregroundStyle(Ink.accent)
				Text("Memory").font(.system(size: 14, weight: .semibold))
				TextField("Search every record, words or /regexp/", text: $recall.query)
					.textFieldStyle(.plain).font(.system(size: 12)).padding(.horizontal, 8).padding(.vertical, 4)
					.background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06))).frame(maxWidth: 340)
					.onChange(of: recall.query) { _ in recall.seek() }
				Menu {
					Button("every domain") { recall.domain = "" }
					ForEach(Recall.domains, id: \.self) { name in
						Button(name) { recall.domain = name }
					}
				} label: {
					Image(systemName: "scope").font(.system(size: 13)).foregroundStyle(recall.domain.isEmpty ? Ink.dim : Ink.accent)
					if !recall.domain.isEmpty {
						Text(recall.domain).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.accent)
					}
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip(recall.domain.isEmpty ? "Every domain; pick one to see only its records" : "Only the records of " + recall.domain)
				Toggles {
					ForEach(Recall.orders, id: \.0) { order in
						Icon(name: order.1, on: recall.order == order.0, tip: order.2) { recall.order = order.0 }
					}
				}
				Toggles {
					Icon(name: "list.bullet", on: !recall.drafts && !recall.graph, tip: "Records: what memory holds") {
							recall.drafts = false
							recall.graph = false
						}
					Icon(name: "tray.and.arrow.down", on: recall.drafts && !recall.graph, tip: "Drafts: the lessons the judge proposed, waiting and auto approved, to accept, reject, edit or supersede") {
							recall.drafts = true
							recall.graph = false
						}
					Icon(name: "circle.hexagongrid", on: recall.graph, tip: "Graph: the records shown, tied to their repo, session, domain and tags") { recall.graph = true }
				}
				let waiting = recall.told.filter { $0.status == "waiting" }.count
				if waiting > 0 {
					Text("\(waiting) waiting").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Color.white)
						.padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Ink.accent))
				}
				if let picked = recall.stores.first(where: { $0.id == recall.store }), !picked.repo.isEmpty {
					Icon(name: picked.auto ? "bolt.fill" : "bolt.slash", on: picked.auto, tip: picked.auto ? "Auto is on for " + recall.short(picked.label) + ": a lesson the judge is certain of is written at once and stays listed as auto approved; click to make lessons wait" : "Auto is off for " + recall.short(picked.label) + ": a lesson waits for accept or reject; click to approve them at once") { recall.auto(!picked.auto) }
				}
				if !recall.busy.isEmpty {
					ProgressView().controlSize(.small)
					Text(recall.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
				}
				Spacer(minLength: 8)
				Icon(name: "plus", tip: "Store a new record in the repo picked on the left") { recall.blank() }
				Icon(name: "wand.and.stars", tip: "Align and clean the repo picked on the left: the judge rewrites every row by its rules and drops what is uncertain, contradicted, restated or about another repo") { recall.align() }
				Icon(name: "arrow.clockwise", tip: "Read every store again") { recall.load() }
			}
			.padding(.horizontal, 14).padding(.vertical, 10).background(Ink.pane)
			Rectangle().fill(Ink.line).frame(height: 1)
			HStack(alignment: .top, spacing: 0) {
				VStack(alignment: .leading, spacing: 3) {
					head("Repos · \(repos.count)")
					ScrollView {
						VStack(spacing: 0) {
							entry("brain", "Every repo", "\(recall.memos.count)", recall.store.isEmpty, "Every store") {
								pick("")
							}
							.padding(.bottom, 4)
							ForEach(repos) { store in
								Rectangle().fill(Ink.line).frame(height: 1)
								tree(store, tasks[store.id] ?? [], talks).padding(.vertical, 4)
							}
						}
					}
					.scrollIndicators(.never).frame(maxHeight: .infinity)
				}
				.padding(10).frame(width: 250).frame(maxHeight: .infinity, alignment: .top).background(Ink.pane)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 3) {
					HStack(spacing: 8) {
						head(recall.graph ? "Graph · \(min(shown.count, 400)) of \(shown.count) records" : recall.drafts ? "Drafts · \(recall.told.count)" : "Records · \(shown.count)")
						if recall.graph, !recall.query.trimmingCharacters(in: .whitespaces).isEmpty {
							Toggles {
								Icon(name: "circle.hexagongrid", on: !drawn, tip: "Records graph: the records shown, tied to their repo, session, domain and tags") { drawn = false }
								Icon(name: "point.3.connected.trianglepath.dotted", on: drawn, tip: "Drawing: what slybar graph find draws for the search text, with the files, symbols, plans and records it matches") { drawn = true }
							}
						}
					}
					if recall.graph {
						if drawn, !recall.query.trimmingCharacters(in: .whitespaces).isEmpty {
							Drawing(model: model, scope: "find " + recall.query.trimmingCharacters(in: .whitespaces))
						} else {
							chart(shown)
						}
					} else {
						ScrollView {
							LazyVStack(alignment: .leading, spacing: 8) {
								if recall.drafts {
									ForEach(recall.told) { one in
										draft(one)
									}
								} else {
									ForEach(shown) { one in
										card(one)
									}
								}
							}
							.padding(.trailing, 6)
						}
						.scrollIndicators(.visible)
					}
				}
				.padding(10).frame(maxWidth: .infinity)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 10) {
					if recall.drafts, let one = recall.drafted {
						lesson(one)
					} else if recall.drafts {
						head("Draft")
						Text("Pick a draft to accept, reject with a reason, edit before accepting, or let it supersede a record. Auto, the bolt above, approves at once and keeps the draft here to adjust.").font(.system(size: 12)).foregroundStyle(Ink.dim)
						Spacer()
					} else if recall.adding || memo != nil {
						head(recall.adding ? "New record in " + recall.short(recall.stores.first { $0.id == recall.store }?.label ?? "the repo picked on the left") : (memo.map { ($0.store == "global" ? "g" : "p") + $0.n } ?? ""))
						field("Question", $recall.q, 54)
						field("Answer", $recall.a, 160)
						HStack(spacing: 8) {
							Menu {
								Button("no domain") { recall.c = "" }
								ForEach(Recall.domains, id: \.self) { name in
									Button(name) { recall.c = name }
								}
							} label: {
								Image(systemName: "scope").font(.system(size: 12)).foregroundStyle(recall.c.isEmpty ? Ink.dim : Ink.accent)
								Text(recall.c.isEmpty ? "no domain" : recall.c).font(.system(size: 11)).foregroundStyle(recall.c.isEmpty ? Ink.dim : Ink.fg)
							}
							.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip("The one domain of the record")
							Spacer(minLength: 4)
						}
						field("Tags, comma separated", $recall.k, 30)
						if let memo, !recall.adding {
							VStack(alignment: .leading, spacing: 3) {
								Label(String(memo.t.prefix(19)).replacingOccurrences(of: "T", with: " "), systemImage: "clock")
								Label(recall.short(memo.p), systemImage: "folder")
								if !memo.s.isEmpty {
									Label(recall.sessions.first { $0.store == memo.store && $0.session == memo.s }.map { $0.title.isEmpty ? memo.s : $0.title } ?? memo.s, systemImage: "text.bubble")
								}
							}
							.font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
						}
						Rectangle().fill(Ink.line).frame(height: 1)
						HStack(spacing: 6) {
							Act(name: "checkmark", tip: recall.adding ? "Store the record in the repo picked on the left" : "Save the record") { recall.save() }
							if memo != nil, !recall.adding {
								Act(name: "trash", tip: "Drop the record from its store", danger: true) { recall.drop() }
							}
							Spacer(minLength: 4)
							if let memo, !recall.adding {
								if let log = recall.sessions.first(where: { $0.store == memo.store && $0.session == memo.s && !$0.transcript.isEmpty })?.transcript {
									Act(name: "text.bubble", tip: "Open the transcript of the session that wrote it") {
										model.memoryOpen = false
										model.jump(log, nil)
									}
								}
								if let repo = recall.stores.first(where: { $0.id == memo.store })?.repo, !repo.isEmpty {
									Act(name: "folder", tip: "Open the repo in Slyed") {
										model.memoryOpen = false
										model.adopt(repo)
									}
								}
							}
						}
					} else {
						head("Record")
						Text("Pick a record to read, align or drop it, or + to store a new one in the repo picked on the left.").font(.system(size: 12)).foregroundStyle(Ink.dim)
						Spacer()
					}
				}
				.padding(10).frame(width: 380).frame(maxHeight: .infinity, alignment: .top).background(Ink.pane)
			}
		}
		.foregroundStyle(Ink.fg)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
		.background(Color.black.opacity(0.42))
	}
}

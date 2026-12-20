import AppKit
import Store
import SwiftUI
import WebKit

struct Reading: Decodable {
	struct Slot: Decodable {
		let pct: Double?
		let reset: Double?
	}
	struct Credits: Decodable {
		let pct: Double?
		let used: Double?
		let limit: Double?
		let currency: String?
		let places: Double?
	}
	struct Account: Decodable, Identifiable {
		let email: String
		let name: String?
		let plan: String?
		let subscription: String?
		let subscribed: String?
		let active: Bool
		let five: Slot?
		let seven: Slot?
		let fable: Slot?
		let credits: Credits?
		let at: Double?
		let error: String?
		let retry: Double?
		let due: Double?
		var id: String { email }
	}
	struct Last: Decodable {
		let dir: String?
		let model: String?
		let cost: Double?
		let ctx: Double?
	}
	struct Session: Decodable {
		let pid: Int
		let status: String?
	}
	struct Check: Decodable {
		let name: String
		let value: Double
		let limit: Double
		let over: Bool
	}
	struct Row: Decodable {
		let kb: Double?
		let action: String?
		let target: String?
		let why: String?
		let group: String?
		let cpu: Double?
	}
	struct Resources: Decodable {
		let check: [Check]
		let agents: Double?
		let rows: [Row]
	}
	struct Group: Decodable, Identifiable {
		let name: String
		let cost: String
		let kb: Double
		let count: Int
		let command: String
		let targets: [String]
		var id: String { name }
	}
	struct Space: Decodable {
		let at: Double?
		let scanning: Bool?
		let asking: Bool?
		let groups: [Group]?
		let rows: [Row]
	}
	struct Subscription: Decodable, Identifiable {
		struct Limit: Decodable {
			let label: String
			let pct: Double?
			let reset: Double?
		}
		let agent: String
		let account: String
		let plan: String
		let limits: [Limit]
		let path: String
		let note: String
		var id: String { agent + account + path }
	}
	let accounts: [Account]?
	let subscriptions: [Subscription]?
	let bar: Last?
	let sessions: [Session]?
	let resources: Resources?
	let space: Space?
}

enum Ask {
	case free([String]), space, doctor, diagnose, sweep, use(String), forget(String), warp(String), impact, celery, login, refresh, fit
}

struct Tip: Equatable {
	let id: String
	let why: String
	let cmd: String
	let box: CGRect
}

final class Model: ObservableObject {
	@Published var reading = try! JSONDecoder().decode(Reading.self, from: Data("{}".utf8))
	@Published var activating = ""
	@Published var refreshing: Set<String> = []
	@Published var going: Set<String> = []
	@Published var closed: [String: Bool] = ["accounts": UserDefaults.standard.bool(forKey: "closed.accounts"), "resources": UserDefaults.standard.bool(forKey: "closed.resources")]
	@Published var sort = UserDefaults.standard.string(forKey: "sort.resources") ?? ""
	@Published var tip: Tip?
	@Published var now = Date()
	@Published var height = 0.0
	var send: (Ask) -> Void = { _ in }

	func toggle(_ group: String) {
		closed[group] = !(closed[group] ?? false)
		UserDefaults.standard.set(closed[group], forKey: "closed." + group)
		send(.fit)
	}

	func free(_ targets: [String]) {
		going.formUnion(targets)
		send(.free(targets))
	}

	func order(_ name: String) {
		sort = sort == name ? "" : name
		UserDefaults.standard.set(sort, forKey: "sort.resources")
	}
}

enum Ink {
	static let fg = Color.white.opacity(0.92)
	static let dim = Color.white.opacity(0.66)
	static let line = Color.white.opacity(0.08)
	static let hover = Color.white.opacity(0.1)
	static let accent = Color(red: 0.706, green: 0.388, blue: 0.184)
	static let ok = Color(red: 0.247, green: 0.604, blue: 0.353)
	static let warn = Color(red: 0.788, green: 0.541, blue: 0.106)
	static let bad = Color(red: 0.788, green: 0.29, blue: 0.227)
}

func left(_ reset: Double, _ now: Date) -> String {
	let s = Int(max(0, reset - now.timeIntervalSince1970))
	let d = s / 86400, h = s % 86400 / 3600, m = s % 3600 / 60
	return d > 0 ? "\(d)d \(h)h" : "\(h)h \(m)m"
}

func ago(_ seconds: Double) -> String {
	let s = Int(max(0, seconds))
	return s >= 86400 ? "\(s / 86400)d \(s % 86400 / 3600)h" : s >= 3600 ? "\(s / 3600)h \(s % 3600 / 60)m" : "\(s / 60)m"
}

func when(_ reset: Double) -> String {
	let format = DateFormatter()
	format.setLocalizedDateFormatFromTemplate("EEE HH:mm")
	return format.string(from: Date(timeIntervalSince1970: reset))
}

func size(_ kb: Double) -> String {
	kb >= 1048576 ? String(format: "%.1fG", kb / 1048576) : kb >= 1024 ? "\(Int((kb / 1024).rounded()))M" : kb > 0 ? "\(Int(kb))k" : ""
}

func num(_ v: Double) -> String {
	v == v.rounded() ? String(Int(v)) : String(v)
}

func money(_ v: Double, _ c: Reading.Credits) -> String {
	let format = NumberFormatter()
	format.numberStyle = .currency
	format.currencyCode = c.currency ?? "USD"
	return format.string(from: NSNumber(value: v / pow(10, c.places ?? 2))) ?? ""
}

func tone(_ pct: Double?) -> Color? {
	guard let pct else { return nil }
	return pct >= 90 ? Ink.bad : pct >= 70 ? Ink.warn : nil
}

struct Hover<Content: View>: View {
	@State private var over = false
	@ViewBuilder let content: (Bool) -> Content

	var body: some View {
		content(over).onHover { over = $0 }
	}
}

struct Track: View {
	let part: Double
	let color: Color
	var faded = false

	var body: some View {
		GeometryReader { box in
			ZStack(alignment: .leading) {
				Capsule().fill(Ink.hover)
				Capsule().fill(color).opacity(faded ? 0.45 : 1).frame(width: box.size.width * min(1, max(0, part)))
			}
		}
		.frame(height: 5)
	}
}

struct Pill: View {
	let title: String
	let action: () -> Void

	var body: some View {
		Hover { over in
			Button(action: action) {
				Text(title)
					.foregroundStyle(over ? Ink.bad : Ink.dim)
					.padding(.horizontal, 8)
					.overlay(Capsule().strokeBorder(over ? Ink.bad : Ink.line, lineWidth: 1))
					.contentShape(Capsule())
			}
			.buttonStyle(.plain).focusable(false)
		}
		.fixedSize()
	}
}

struct Cross: View {
	let ask: String?
	let action: () -> Void

	var mark: some View {
		Hover { over in
			Text("×").font(.system(size: 13)).foregroundStyle(over ? Ink.bad : Ink.dim).padding(.horizontal, 2).contentShape(Rectangle())
				.onTapGesture(count: ask == nil ? 1 : 2, perform: action)
		}
		.fixedSize()
	}

	var body: some View {
		if let ask {
			mark.help(ask)
		} else {
			mark
		}
	}
}

struct Round<Mark: View>: View {
	let tint: Color
	let tip: String
	let action: () -> Void
	@ViewBuilder let mark: () -> Mark

	var body: some View {
		Hover { over in
			Button(action: action) {
				mark()
					.foregroundStyle(over ? tint : Ink.dim)
					.frame(width: 24, height: 24)
					.background(Circle().fill(over ? Ink.hover : Color.clear))
					.overlay(Circle().strokeBorder(Ink.line, lineWidth: 1))
					.contentShape(Circle())
			}
			.buttonStyle(.plain).focusable(false)
		}
		.help(tip)
	}
}

struct Dot: View {
	let on: Bool

	var body: some View {
		Circle().fill(on ? Ink.accent : Color.clear).overlay(Circle().strokeBorder(on ? Ink.accent : Ink.dim, lineWidth: 1.5)).frame(width: 8, height: 8)
	}
}

struct Shimmer: View {
	@State private var at = 0.0

	var body: some View {
		GeometryReader { box in
			LinearGradient(colors: [.clear, Ink.hover, .clear], startPoint: .leading, endPoint: .trailing)
				.offset(x: box.size.width * (2 * at - 1))
		}
		.onAppear {
			withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { at = 1 }
		}
	}
}

struct Limit: Identifiable {
	let id: String
	let pct: Double?
	let note: String
}

struct Limits: View {
	let rows: [Limit]
	let stale: Bool

	var body: some View {
		Grid(alignment: .leading, horizontalSpacing: 7, verticalSpacing: 4) {
			ForEach(rows) { row in
				GridRow {
					Text(row.id).foregroundStyle(Ink.dim)
					Track(part: (row.pct ?? 0) / 100, color: tone(row.pct) ?? Ink.ok, faded: stale).frame(width: 224)
					Text(row.pct.map { "\(Int($0.rounded()))%" } ?? "–").fontWeight(.semibold).gridColumnAlignment(.trailing)
					Text(row.note).foregroundStyle(Ink.dim).lineLimit(1)
				}
			}
		}
		.monospacedDigit()
	}
}

struct Card: View {
	@ObservedObject var model: Model
	let account: Reading.Account
	@State private var over = false

	var age: Double { account.at.map { model.now.timeIntervalSince1970 - $0 } ?? 0 }

	var rows: [Limit] {
		func slot(_ label: String, _ s: Reading.Slot?) -> Limit {
			Limit(id: label, pct: s?.pct.map { $0.rounded() }, note: s?.reset.map { left($0, model.now) + " · " + when($0) } ?? "")
		}
		var rows = [slot("5h", account.five), slot("7d", account.seven)]
		if let fable = account.fable {
			rows.append(slot("fable", fable))
		}
		if let c = account.credits {
			rows.append(Limit(id: "cr", pct: c.pct.map { $0.rounded() }, note: money(c.used ?? 0, c) + (c.limit.map { " / " + money($0, c) } ?? "")))
		}
		return rows
	}

	var paid: String {
		let since = account.subscribed ?? ""
		return "subscription " + (account.subscription ?? "").replacingOccurrences(of: "_", with: " ") + (since.isEmpty ? "" : " · since " + String(since.prefix(10)))
	}

	var status: Text {
		guard account.error != nil || age > 600 else { return Text("all good") }
		let late = age > 600 ? "as of \(ago(age)) ago" : ""
		guard let error = account.error else { return Text(late) }
		return Text(error).foregroundColor(Ink.bad) + Text(late.isEmpty ? "" : " · " + late)
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			HStack(spacing: 7) {
				Dot(on: account.active)
				Text(account.name ?? account.email).fontWeight(.semibold).fixedSize()
				Text(account.email).foregroundStyle(Ink.dim).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
				Text(account.plan ?? "").font(.system(size: 10)).foregroundStyle(Ink.dim).fixedSize().opacity(over && !account.active ? 0.2 : 1)
					.overlay(alignment: .trailing) {
						if !account.active {
							Cross(ask: nil) { model.send(.forget(account.email)) }.opacity(over ? 1 : 0).help("Forget")
						}
					}
			}
			Limits(rows: rows, stale: age > 600)
			HStack(spacing: 7) {
				status.lineLimit(1)
				Spacer(minLength: 7)
				if let subscription = account.subscription, !subscription.isEmpty {
					Text(paid).foregroundColor(subscription == "active" ? Ink.dim : Ink.bad).lineLimit(1)
					Text("cancel").underline().foregroundStyle(Ink.dim).contentShape(Rectangle())
						.onTapGesture { NSWorkspace.shared.open(URL(string: "https://claude.ai/settings/billing")!) }
						.help("Open the billing page of claude.ai, where the subscription of the account signed in there is cancelled")
				}
			}
			.font(.system(size: 10)).foregroundStyle(Ink.dim)
		}
		.padding(EdgeInsets(top: 7, leading: 9, bottom: 7, trailing: 9))
		.background(RoundedRectangle(cornerRadius: 9).fill(account.active || over ? Ink.hover : Color.clear))
		.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(account.active ? Ink.accent : Color.clear, lineWidth: 1))
		.overlay {
			if model.activating == account.email || model.refreshing.contains(account.email) {
				Shimmer().clipShape(RoundedRectangle(cornerRadius: 9))
			}
		}
		.contentShape(Rectangle())
		.onTapGesture {
			guard !account.active else { return }
			model.activating = account.email
			model.send(.use(account.email))
		}
		.onHover { over = $0 }
		.help(account.active ? "" : "Switch to \(account.email)")
	}
}

struct Slim: View {
	@ObservedObject var model: Model
	let account: Reading.Account
	@State private var over = false

	func val(_ label: String, _ pct: Double?) -> Text {
		let pct = pct.map { $0.rounded() }
		return Text(label + " ").foregroundColor(Ink.dim) + Text(pct.map { "\(Int($0))%" } ?? "–").fontWeight(.semibold).foregroundColor(tone(pct) ?? Ink.fg)
	}

	var body: some View {
		HStack(spacing: 8) {
			Dot(on: account.active)
			Text(account.email).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
			val("5h", account.five?.pct).fixedSize()
			val("7d", account.seven?.pct).fixedSize()
			if let credits = account.credits {
				val("cr", credits.pct).fixedSize()
			}
		}
		.monospacedDigit()
		.padding(EdgeInsets(top: 3.5, leading: 9, bottom: 3.5, trailing: 9))
		.background(RoundedRectangle(cornerRadius: 9).fill(account.active || over ? Ink.hover : Color.clear))
		.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(account.active ? Ink.accent : Color.clear, lineWidth: 1))
		.overlay {
			if model.activating == account.email || model.refreshing.contains(account.email) {
				Shimmer().clipShape(RoundedRectangle(cornerRadius: 9))
			}
		}
		.contentShape(Rectangle())
		.onTapGesture {
			guard !account.active else { return }
			model.activating = account.email
			model.send(.use(account.email))
		}
		.onHover { over = $0 }
		.help(account.active ? "" : "Switch to \(account.email)")
	}
}

struct Panel<Icons: View, Content: View>: View {
	@ObservedObject var model: Model
	let id: String
	let title: String
	let panel: Color
	@ViewBuilder let icons: () -> Icons
	@ViewBuilder let content: () -> Content

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 5) {
				Text(model.closed[id] == true ? "▸" : "▾").foregroundStyle(Ink.dim).frame(width: 14, alignment: .leading)
				Text(title).font(.system(size: 15, weight: .semibold)).fixedSize()
				Spacer(minLength: 8)
				icons()
			}
			.padding(.horizontal, 2)
			.contentShape(Rectangle())
			.onTapGesture { model.toggle(id) }
			content()
		}
		.padding(7)
		.background(RoundedRectangle(cornerRadius: 13).fill(panel))
	}
}

struct Accounts: View {
	@ObservedObject var model: Model

	var body: some View {
		Panel(model: model, id: "accounts", title: "Claude accounts", panel: Ink.accent.opacity(0.13)) {
			Round(tint: Ink.fg, tip: "Refresh accounts", action: { model.send(.refresh) }) { Image(systemName: "arrow.clockwise").font(.system(size: 11)) }
			Round(tint: Ink.fg, tip: "Add account", action: { model.send(.login) }) { Text("+").font(.system(size: 16, weight: .medium)) }
		} content: {
			let accounts = model.reading.accounts ?? []
			if accounts.isEmpty {
				Text("No accounts yet").foregroundStyle(Ink.dim).frame(maxWidth: .infinity).padding(10)
			} else {
				VStack(spacing: 6) {
					ForEach(accounts) { account in
						if model.closed["accounts"] == true {
							Slim(model: model, account: account)
						} else {
							Card(model: model, account: account)
						}
					}
				}
			}
		}
	}
}

struct Tile: View {
	let check: Reading.Check
	let active: Bool
	let action: () -> Void

	var body: some View {
		let disk = check.name == "disk"
		let all = ((try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()))?[.systemSize] as? NSNumber)?.doubleValue ?? 0
		VStack(spacing: 4) {
			HStack(alignment: .firstTextBaseline) {
				Text(check.name).foregroundStyle(active ? Ink.fg : Ink.dim)
				Spacer(minLength: 4)
				Text(disk ? "\(Int((check.value / 1024).rounded()))G" : num(check.value) + "%")
					.font(.system(size: 14, weight: .bold)).foregroundStyle(disk && check.over ? Ink.bad : Ink.fg)
			}
			if disk {
				Track(part: all > 0 ? max(0, 1 - check.value * 1048576 / all) : 0, color: check.over ? Ink.bad : Ink.ok)
			} else {
				Track(part: check.value / 100, color: check.over ? Ink.bad : tone(check.value * 90 / max(1, check.limit)) ?? Ink.ok)
			}
		}
		.lineLimit(1)
		.monospacedDigit()
		.padding(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
		.background(RoundedRectangle(cornerRadius: 8).fill(Ink.hover))
		.overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(active ? Ink.dim : Color.clear, lineWidth: 1))
		.contentShape(RoundedRectangle(cornerRadius: 8))
		.onTapGesture(perform: action)
		.help(active ? "Sorted by \(check.name), click to clear" : "Sort the list by \(check.name)")
		.frame(maxWidth: .infinity)
	}
}

struct Box: PreferenceKey {
	static var defaultValue = CGRect.zero
	static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

struct High: PreferenceKey {
	static var defaultValue = 0.0
	static func reduce(value: inout Double, nextValue: () -> Double) { value = nextValue() }
}

func kind(_ group: String, _ space: Bool) -> String {
	space ? "space" : group == "cpu" ? "cpu" : group.contains("sessions") ? "session" : group == "open applications" ? "app" : "proc"
}

func named(_ row: Reading.Row, _ type: String) -> (String, String) {
	let why = row.why ?? ""
	let target = row.target ?? ""
	func tail(_ path: String, _ count: Int) -> String {
		path.split(separator: "/", omittingEmptySubsequences: false).suffix(count).joined(separator: "/")
	}
	if type == "session", let at = try? #/ in (\S+?), (.*)$/#.firstMatch(in: why) {
		let dir = String(at.1)
		return (tail(dir, 1), String(at.2) + " · " + dir.replacing(#/^/Users/[^/]+/#, with: "~"))
	}
	if type == "proc", let at = why.range(of: ": ", options: .backwards) {
		return (why[at.upperBound...].split(separator: " ", omittingEmptySubsequences: false).map { tail(String($0), 2) }.joined(separator: " "), String(why[..<at.lowerBound]))
	}
	if type == "space" && row.action == "rm" {
		return (tail(target, 2), why)
	}
	guard let at = why.range(of: ", ") else { return (why, "") }
	return (String(why[..<at.lowerBound]), String(why[at.upperBound...]))
}

struct Item: View {
	@ObservedObject var model: Model
	let row: Reading.Row
	let type: String
	let space: Bool
	let share: Double
	@State private var box = CGRect.zero

	var target: String { row.target ?? "" }

	var tint: Color {
		switch type {
		case "session": return Color(red: 0.604, green: 0.435, blue: 0.847)
		case "app": return Color(red: 0.31, green: 0.561, blue: 0.902)
		case "proc": return Color(red: 0.851, green: 0.541, blue: 0.227)
		case "cpu": return Ink.bad
		default: return Ink.ok
		}
	}

	var cmd: String {
		row.action == "kill" ? "kill -9 " + target : row.action == "rm" ? "rm -rf " + target : target
	}

	var pid: String {
		if row.action == "kill" { return target }
		guard type == "app" else { return "" }
		let name = named(row, type).0
		return NSWorkspace.shared.runningApplications.first { $0.localizedName == name }.map { String($0.processIdentifier) } ?? ""
	}

	var ask: String {
		"Double click to " + (row.action == "kill" ? "kill" : row.action == "rm" ? "remove" : type == "app" ? "quit" : "run")
	}

	func use(_ label: String, _ value: String, _ none: Bool) -> some View {
		(Text(label + " ").font(.system(size: 10)).foregroundColor(Ink.dim)
			+ Text(value).fontWeight(none ? .regular : .semibold).foregroundColor(none ? Ink.dim : Ink.fg))
			.frame(width: 64, alignment: .trailing)
	}

	var body: some View {
		let name = named(row, type)
		let mono = type == "proc" || type == "space"
		HStack(spacing: 10) {
			HStack(alignment: .firstTextBaseline, spacing: 7) {
				Text(name.0).font(mono ? .system(size: 11.5, weight: .semibold, design: .monospaced) : .system(size: 12, weight: .semibold)).layoutPriority(1)
				if !name.1.isEmpty {
					Text(name.1).font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			if !pid.isEmpty {
				Hover { over in
					Button {
						NSPasteboard.general.clearContents()
						NSPasteboard.general.setString(pid, forType: .string)
						model.tip = Tip(id: target, why: "Copied pid \(pid)", cmd: pid, box: box)
					} label: {
						Text(pid).font(.system(size: 10, design: .monospaced))
							.foregroundStyle(over ? Ink.fg : Ink.dim)
							.padding(.horizontal, 6)
							.overlay(Capsule().strokeBorder(over ? Ink.fg : Ink.line, lineWidth: 1))
							.contentShape(Capsule())
					}
					.buttonStyle(.plain).focusable(false)
				}
				.fixedSize()
				.help("Copy pid \(pid)")
			}
			HStack(spacing: 0) {
				if space {
					use("size", size(row.kb ?? 0).isEmpty ? "–" : size(row.kb ?? 0), size(row.kb ?? 0).isEmpty)
				} else {
					use("cpu", row.cpu.map { num($0) + "%" } ?? "–", (row.cpu ?? 0) == 0)
					use("mem", size(row.kb ?? 0).isEmpty ? "–" : size(row.kb ?? 0), false)
				}
			}
			Cross(ask: ask) {
				model.free([target])
			}
		}
		.lineLimit(1)
		.monospacedDigit()
		.padding(EdgeInsets(top: 4.5, leading: 9, bottom: 4.5, trailing: 6))
		.background(GeometryReader { g in
			ZStack(alignment: .leading) {
				Ink.hover
				tint.opacity(0.26).frame(width: g.size.width * share)
			}
			.preference(key: Box.self, value: g.frame(in: .named("tray")))
		})
		.clipShape(RoundedRectangle(cornerRadius: 8))
		.onPreferenceChange(Box.self) { box = $0 }
		.opacity(model.going.contains(target) ? 0.35 : 1)
		.allowsHitTesting(!model.going.contains(target))
		.onHover { on in
			if on {
				model.tip = Tip(id: target, why: row.why ?? "", cmd: cmd, box: box)
			} else if model.tip?.id == target {
				model.tip = nil
			}
		}
	}
}

struct Listed: View {
	@ObservedObject var model: Model
	let rows: [Reading.Row]
	let space: Bool
	var by = ""

	struct Part: Identifiable {
		let id: String
		var rows: [Reading.Row]
	}

	var parts: [Part] {
		var parts: [Part] = []
		for row in rows {
			let name = row.group ?? ""
			if let at = parts.firstIndex(where: { $0.id == name }) {
				parts[at].rows.append(row)
			} else {
				parts.append(Part(id: name, rows: [row]))
			}
		}
		return parts
	}

	func key(_ type: String) -> (Reading.Row) -> Double {
		let cpu = !space && (by == "cpu" || (by != "mem" && type == "cpu"))
		return { cpu ? $0.cpu ?? 0 : $0.kb ?? 0 }
	}

	func section(_ part: Part) -> some View {
		let type = kind(part.id, space)
		let key = self.key(type)
		let rows = part.rows.sorted { key($0) > key($1) }
		let most = max(1, rows.first.map(key) ?? 0)
		let kb = size(rows.reduce(0) { $0 + ($1.kb ?? 0) })
		let cpu = rows.reduce(0) { $0 + ($1.cpu ?? 0) }
		let total = type == "cpu" ? "" : [space ? kb : kb.isEmpty ? "" : kb + " mem", !space && cpu != 0 ? num(cpu) + "% cpu" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
		return VStack(spacing: 4) {
			HStack(spacing: 12) {
				Text((part.id + (total.isEmpty ? "" : " · " + total)).uppercased()).tracking(0.6).lineLimit(1)
				Spacer(minLength: 0)
				Hover { over in
					Image(systemName: "trash")
						.foregroundStyle(over ? Ink.bad : Ink.dim)
						.padding(.horizontal, 4)
						.contentShape(Rectangle())
						.onTapGesture(count: 2) {
							let all = (model.reading.resources?.rows ?? []) + (model.reading.space?.rows ?? [])
							model.free(all.filter { $0.group == part.id }.compactMap { $0.target })
						}
				}
				.fixedSize()
				.help("Double click to free all \(rows.count)")
			}
			.font(.system(size: 10))
			.foregroundStyle(Ink.dim)
			.padding(.horizontal, 2)
			.padding(.top, 5)
			ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
				Item(model: model, row: row, type: type, space: space, share: (key(row) * 100 / most).rounded() / 100)
			}
		}
	}

	var sorted: Bool {
		space ? by == "disk" : by == "cpu" || by == "mem"
	}

	var flat: some View {
		let key = self.key("")
		let rows = rows.sorted { key($0) > key($1) }
		let most = max(1, rows.first.map(key) ?? 0)
		return VStack(spacing: 4) {
			Text(("sorted by " + by).uppercased()).tracking(0.6).lineLimit(1)
				.font(.system(size: 10))
				.foregroundStyle(Ink.dim)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.horizontal, 2)
				.padding(.top, 5)
			ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
				Item(model: model, row: row, type: kind(row.group ?? "", space), space: space, share: (key(row) * 100 / most).rounded() / 100)
			}
		}
	}

	var body: some View {
		if sorted {
			flat
		} else {
			ForEach(parts) { part in
				section(part)
			}
		}
	}
}

struct Resources: View {
	@ObservedObject var model: Model

	var body: some View {
		let space = model.reading.space
		Panel(model: model, id: "resources", title: "Resource management", panel: Color(red: 0.282, green: 0.463, blue: 0.839).opacity(0.13)) {
			if space?.scanning == true || space?.asking == true {
				Text(space?.asking == true ? "claude is looking…" : "scanning…").foregroundStyle(Ink.dim)
			}
			Round(tint: Ink.fg, tip: "Read the processes again, scan the disk by the known patterns and have Claude look deeper, then rebuild the list", action: { model.send(.sweep) }) { Image(systemName: "arrow.clockwise").font(.system(size: 11)) }
		} content: {
			if model.closed["resources"] != true {
				VStack(alignment: .leading, spacing: 4) {
					if let r = model.reading.resources, !r.check.isEmpty {
						HStack(spacing: 5) {
							ForEach(["cpu", "mem", "disk"], id: \.self) { name in
								if let check = r.check.first(where: { $0.name == name }) {
									Tile(check: check, active: model.sort == name) { model.order(name) }
								}
							}
						}
						let agents = Int(r.agents ?? 0)
						Text("\(agents) claude \(agents == 1 ? "session" : "sessions") running").font(.system(size: 10)).foregroundStyle(Ink.dim)
						Disk(model: model, groups: space?.groups ?? [], check: r.check.first { $0.name == "disk" })
						if model.sort != "disk" {
							Listed(model: model, rows: r.rows, space: false, by: model.sort)
						}
						if let space, !space.rows.isEmpty {
							Listed(model: model, rows: space.rows, space: true, by: model.sort)
							Text("space scanned \(ago(model.now.timeIntervalSince1970 - (space.at ?? 0))) ago").font(.system(size: 10)).foregroundStyle(Ink.dim)
						}
						if model.sort == "disk" {
							Listed(model: model, rows: r.rows, space: false, by: model.sort)
						}
					} else {
						Text("No reading yet").foregroundStyle(Ink.dim).frame(maxWidth: .infinity).padding(10)
					}
				}
			}
		}
	}
}

struct Disk: View {
	@ObservedObject var model: Model
	let groups: [Reading.Group]
	let check: Reading.Check?
	@State private var copied = ""

	var low: Bool { check?.over == true }

	func confirm(_ group: Reading.Group) -> Bool {
		let alert = NSAlert()
		alert.messageText = "Run \(group.name), \(size(group.kb))?"
		alert.informativeText = (group.cost.isEmpty ? "" : group.cost.prefix(1).uppercased() + group.cost.dropFirst() + ".\n\n") + String(group.command.prefix(1200))
		alert.addButton(withTitle: "Run")
		alert.addButton(withTitle: "Cancel")
		return alert.runModal() == .alertFirstButtonReturn
	}

	func copy(_ group: Reading.Group) {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.setString(group.command, forType: .string)
	}

	func line(_ group: Reading.Group) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			HStack(spacing: 8) {
				Text(group.name.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.6)
				Text(size(group.kb)).font(.system(size: 11, weight: .semibold))
				if group.count > 1 {
					Text("\(group.count) commands").font(.system(size: 10)).foregroundStyle(Ink.dim)
				}
				Spacer(minLength: 0)
				Pill(title: copied == group.name ? "copied" : "copy") {
					copy(group)
					copied = group.name
				}
				.help("Copy the command, paste it in a terminal")
				Pill(title: "run") {
					if confirm(group) { model.free(group.targets) }
				}
				.help("Asks first, then runs \(group.count) \(group.count == 1 ? "command" : "commands")")
			}
			Text(group.command).font(.system(size: 10, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(2).truncationMode(.middle)
				.textSelection(.enabled)
		}
		.padding(EdgeInsets(top: 4.5, leading: 9, bottom: 4.5, trailing: 6))
		.background(Ink.hover)
		.clipShape(RoundedRectangle(cornerRadius: 8))
		.opacity(group.targets.allSatisfy { model.going.contains($0) } ? 0.35 : 1)
	}

	var body: some View {
		if !groups.isEmpty {
			let can = groups.reduce(0) { $0 + $1.kb }
			VStack(alignment: .leading, spacing: 4) {
				HStack {
					Text((low ? "disk is low" : "disk").uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.6)
						.foregroundStyle(low ? Ink.bad : Ink.dim)
					Spacer(minLength: 0)
					Text((check.map { "\(size($0.value * 1024)) free, limit \(size($0.limit * 1024)) · " } ?? "") + "\(size(can)) can go")
						.font(.system(size: 10)).foregroundStyle(Ink.dim)
				}
				ForEach(low ? groups : Array(groups.prefix(4))) { group in
					line(group)
				}
			}
			.padding(low ? 6 : 0)
			.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(low ? Ink.bad : Color.clear, lineWidth: 1))
		}
	}
}

struct Doctor: View {
	@ObservedObject var model: Model

	var body: some View {
		let space = model.reading.space
		let rows = space?.rows ?? []
		let all = (try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())) ?? [:]
		let total = (all[.systemSize] as? NSNumber)?.doubleValue ?? 0
		let free = (all[.systemFreeSize] as? NSNumber)?.doubleValue ?? 0
		let can = rows.reduce(0) { $0 + ($1.kb ?? 0) }
		VStack(alignment: .leading, spacing: 10) {
			HStack(spacing: 8) {
				Text("Storage doctor").font(.system(size: 15, weight: .semibold))
				Spacer(minLength: 0)
				Round(tint: Ink.fg, tip: "Walk the disk for what can go, by the known patterns", action: { model.send(.space) }) {
					if space?.scanning == true { ProgressView().controlSize(.small).scaleEffect(0.6) } else { Image(systemName: "magnifyingglass").font(.system(size: 11)) }
				}
				Round(tint: Ink.fg, tip: "Claude looks deeper than the patterns and lists what it finds, as json", action: { model.send(.diagnose) }) {
					if space?.asking == true { ProgressView().controlSize(.small).scaleEffect(0.6) } else { Image(systemName: "sparkles").font(.system(size: 11)) }
				}
			}
			VStack(alignment: .leading, spacing: 4) {
				HStack {
					Text("disk").foregroundStyle(Ink.dim)
					Spacer(minLength: 0)
					Text("\(size((total - free) / 1024)) used · \(size(free / 1024)) free · \(size(can)) can go").foregroundStyle(Ink.dim)
				}
				.font(.system(size: 11))
				Track(part: total > 0 ? (total - free) / total : 0, color: total > 0 && free / total < 0.05 ? Ink.bad : Ink.ok)
				Track(part: total > 0 ? can * 1024 / total : 0, color: Ink.warn)
			}
			if rows.isEmpty {
				Text(space?.scanning == true ? "Scanning the disk…" : "No scan yet").foregroundStyle(Ink.dim).frame(maxWidth: .infinity, maxHeight: .infinity).padding(20)
			} else {
				ScrollView {
					VStack(alignment: .leading, spacing: 4) {
						Listed(model: model, rows: rows, space: true)
					}
					.background(Thin())
				}
				.scrollIndicators(.automatic)
				Text(model.tip.map { $0.why + "\n" + $0.cmd } ?? "Double click × to remove one, the trash to remove a group").font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(3)
			}
		}
		.padding(14)
		.font(.system(size: 12))
		.foregroundStyle(Ink.fg)
		.monospacedDigit()
		.coordinateSpace(name: "tray")
		.frame(minWidth: 520, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity, alignment: .top)
	}
}

struct Ring: View {
	let label: String
	let value: String
	let part: Double
	let color: Color
	var faded = false

	var body: some View {
		VStack(spacing: 4) {
			ZStack {
				Circle().stroke(Ink.hover, lineWidth: 5)
				Circle().trim(from: 0, to: max(0.001, min(1, part))).stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
				Text(value).font(.system(size: 12, weight: .semibold))
			}
			.frame(width: 44, height: 44)
			Text(label).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(2).multilineTextAlignment(.center).fixedSize()
		}
		.frame(maxWidth: .infinity)
		.opacity(faded ? 0.45 : 1)
	}
}

struct Top: View {
	@ObservedObject var model: Model

	struct Count: Identifiable {
		let id: String
		let count: Int
		let color: Color
	}

	var counts: [Count] {
		let rogue = Set((model.reading.resources?.rows ?? []).filter { $0.group == "rogue sessions" }.compactMap { $0.target })
		var by: [String: Int] = [:]
		for s in model.reading.sessions ?? [] {
			by[rogue.contains(String(s.pid)) ? "rogue" : s.status == "busy" ? "busy" : s.status == "idle" || s.status == nil ? "idle" : "waiting", default: 0] += 1
		}
		return [("rogue", Color(red: 1, green: 0.49, blue: 0.43)), ("waiting", Color(red: 0.92, green: 0.74, blue: 0.33)), ("busy", Color(red: 0.95, green: 0.65, blue: 0.42)), ("idle", Ink.dim)]
			.compactMap { name, color in by[name].map { Count(id: name, count: $0, color: color) } }
	}

	var busy: [Ring] {
		let sessions = model.reading.sessions ?? []
		guard !sessions.isEmpty else { return [] }
		let count = sessions.filter { $0.status == "busy" }.count
		return [Ring(label: "busy", value: "\(count)/\(sessions.count)", part: Double(count) / Double(sessions.count), color: Color(red: 0.95, green: 0.65, blue: 0.42))]
	}

	var gauges: [Ring] {
		let all = ((try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()))?[.systemSize] as? NSNumber)?.doubleValue ?? 0
		return ["cpu", "mem", "disk"].compactMap { name in
			guard let c = model.reading.resources?.check.first(where: { $0.name == name }) else { return nil }
			if name == "disk" {
				let part = all > 0 ? max(0, 1 - c.value * 1048576 / all) : 0
				return Ring(label: "disk", value: "\(Int((part * 100).rounded()))%", part: part, color: c.over ? Ink.bad : Ink.ok)
			}
			return Ring(label: name, value: num(c.value) + "%", part: c.value / 100, color: c.over ? Ink.bad : tone(c.value * 90 / max(1, c.limit)) ?? Ink.ok)
		}
	}

	var limits: [Ring] {
		guard let active = (model.reading.accounts ?? []).first(where: { $0.active }) else { return [] }
		return [("5h", active.five), ("7d", active.seven), ("fable", active.fable)].compactMap { label, slot in
			guard let pct = slot?.pct else { return label == "fable" ? Ring(label: label, value: "–", part: 0, color: Ink.dim, faded: true) : nil }
			return Ring(label: label, value: "\(Int(pct.rounded()))%", part: pct / 100, color: tone(pct) ?? Ink.ok)
		}
	}

	var body: some View {
		let sessions = model.reading.sessions?.count ?? 0
		VStack(spacing: 12) {
			HStack(alignment: .firstTextBaseline, spacing: 10) {
				Text("\(sessions) Claude \(sessions == 1 ? "session" : "sessions")").font(.system(size: 15, weight: .semibold))
				ForEach(counts) { count in
					HStack(alignment: .firstTextBaseline, spacing: 4) {
						Circle().fill(count.id == "idle" ? Color.clear : count.color).overlay(Circle().strokeBorder(count.color, lineWidth: 1.5)).frame(width: 7, height: 7)
							.alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }
						Text("\(count.count)").fontWeight(.semibold) + Text(" " + count.id).foregroundColor(Ink.dim)
					}
				}
				Spacer(minLength: 0)
				Round(tint: Ink.ok, tip: "Storage doctor: what takes up space and what can go", action: { model.send(.doctor) }) { Image(systemName: "internaldrive").font(.system(size: 11)) }
				if let video = ProcessInfo.processInfo.environment["SLYCBAR_CELERY"], FileManager.default.fileExists(atPath: video), ["celery.html", "celery.m4a"].allSatisfy({ FileManager.default.fileExists(atPath: (Bundle.main.resourcePath ?? "") + "/" + $0) }) {
					Round(tint: Ink.ok, tip: "Celery Man", action: { model.send(.celery) }) { Image(systemName: "leaf").font(.system(size: 11)) }
				}
			}
			.lineLimit(1)
			.minimumScaleFactor(0.8)
			HStack(alignment: .top, spacing: 6) {
				ForEach(busy, id: \.label) { $0 }
				ForEach(gauges, id: \.label) { $0 }
				if !gauges.isEmpty && !limits.isEmpty {
					Rectangle().fill(Ink.line).frame(width: 1, height: 44).padding(.horizontal, 6)
				}
				ForEach(limits, id: \.label) { $0 }
			}
		}
		.monospacedDigit()
		.padding(EdgeInsets(top: 4, leading: 6, bottom: 6, trailing: 6))
	}
}

public final class Scroller: NSScroller {
	public override class var isCompatibleWithOverlayScrollers: Bool { true }

	public override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

	public override var scrollerStyle: NSScroller.Style {
		didSet {
			if scrollerStyle != .overlay {
				(superview as? NSScrollView)?.scrollerStyle = .overlay
			}
		}
	}

	var over = false {
		didSet {
			needsDisplay = true
			if !over { rest() }
		}
	}

	var live = false {
		didSet { needsDisplay = true }
	}

	public override var doubleValue: Double {
		didSet {
			if doubleValue != oldValue {
				live = true
				rest()
			}
		}
	}

	func rest() {
		NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(sleep), object: nil)
		perform(#selector(sleep), with: nil, afterDelay: 1.2, inModes: [.common])
	}

	@objc func sleep() {
		live = false
	}

	public override func updateTrackingAreas() {
		super.updateTrackingAreas()
		trackingAreas.forEach { removeTrackingArea($0) }
		addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self))
	}

	public override func mouseEntered(with event: NSEvent) { over = true }
	public override func mouseExited(with event: NSEvent) { over = false }

	public override func drawKnob() {
		guard over || live else { return }
		let knob = rect(for: .knob)
		let wide = over ? 4.0 : 1.5
		let across = bounds.width > bounds.height
		let bar = across
			? NSRect(x: knob.minX + 2, y: isFlipped ? bounds.maxY - wide - 1 : bounds.minY + 1, width: max(10, knob.width - 4), height: wide)
			: NSRect(x: bounds.maxX - wide - 1, y: knob.minY + 2, width: wide, height: max(10, knob.height - 4))
		let path = NSBezierPath(roundedRect: bar, xRadius: wide / 2, yRadius: wide / 2)
		if over {
			NSGradient(starting: NSColor(red: 0.94, green: 0.51, blue: 0.13, alpha: 0.95), ending: NSColor(red: 0.71, green: 0.39, blue: 0.18, alpha: 0.95))?.draw(in: path, angle: across ? 0 : 90)
		} else {
			NSColor.white.withAlphaComponent(0.3).setFill()
			path.fill()
		}
	}
}

final class Pin: NSView {
	let editor: Bool

	init(editor: Bool) {
		self.editor = editor
		super.init(frame: .zero)
	}

	required init?(coder: NSCoder) { nil }

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		DispatchQueue.main.async { [weak self] in self?.pin() }
	}

	override func setFrameSize(_ newSize: NSSize) {
		super.setFrameSize(newSize)
		pin()
	}

	func within(_ root: NSView) -> NSScrollView? {
		for sub in root.subviews {
			if let scroll = sub as? NSScrollView, bounds.insetBy(dx: -2, dy: -2).contains(convert(scroll.bounds, from: scroll)) { return scroll }
			if let found = within(sub) { return found }
		}
		return nil
	}

	func pin() {
		guard let scroll = editor ? window?.contentView.flatMap({ within($0) }) : enclosingScrollView else { return }
		scroll.scrollerStyle = .overlay
		if !(scroll.verticalScroller is Scroller) {
			let bar = Scroller(frame: NSRect(x: 0, y: 0, width: 15, height: 100))
			bar.scrollerStyle = .overlay
			scroll.verticalScroller = bar
		}
		if !(scroll.horizontalScroller is Scroller) {
			let bar = Scroller(frame: NSRect(x: 0, y: 0, width: 100, height: 15))
			bar.scrollerStyle = .overlay
			scroll.horizontalScroller = bar
		}
	}
}

public struct Thin: NSViewRepresentable {
	let editor: Bool

	public init(editor: Bool = false) { self.editor = editor }

	public func makeNSView(context: Context) -> NSView {
		Pin(editor: editor)
	}

	public func updateNSView(_ view: NSView, context: Context) {
		(view as? Pin)?.pin()
	}
}

struct Face: View {
	@ObservedObject var model: Model
	let scroll: Bool
	@State private var high = 0.0

	var groups: some View {
		VStack(spacing: 8) {
			Accounts(model: model)
			Subscriptions(model: model)
			Resources(model: model)
		}
	}

	var session: String {
		guard let bar = model.reading.bar else { return "" }
		var parts: [String] = []
		if let dir = bar.dir, !dir.isEmpty { parts.append(String(dir.split(separator: "/").last ?? "")) }
		if let name = bar.model, !name.isEmpty { parts.append(name) }
		if let ctx = bar.ctx { parts.append("ctx \(Int(ctx.rounded()))%") }
		if let cost = bar.cost { parts.append(String(format: "$%.2f", cost)) }
		return parts.joined(separator: " · ")
	}

	var body: some View {
		VStack(spacing: 6) {
			Top(model: model)
			if scroll {
				ScrollView { groups.background(Thin()) }.scrollIndicators(.automatic)
			} else {
				groups
			}
			HStack(spacing: 12) {
				Text(session).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
				Hover { over in
					Button(action: { model.send(.impact) }) {
						Text("☢").font(.system(size: 13)).foregroundStyle(over ? Ink.fg : Ink.dim).contentShape(Rectangle())
					}
					.buttonStyle(.plain).focusable(false)
				}
				.help("What your total token usage costs the planet in energy and water")
				Hover { over in
					Button(action: { model.send(.warp((model.reading.accounts ?? []).first { $0.active }?.email ?? "")) }) {
						Text("WARP").font(.custom("Impact", size: 11)).tracking(1.5).foregroundStyle(over ? Ink.fg : Ink.dim).contentShape(Rectangle())
					}
					.buttonStyle(.plain).focusable(false)
				}
				.help("Warp")
			}
			.padding(.horizontal, 2)
		}
		.padding(EdgeInsets(top: 10, leading: 10, bottom: 6, trailing: 10))
		.font(.system(size: 12))
		.foregroundStyle(Ink.fg)
		.background(Color(red: 0.031, green: 0.039, blue: 0.071).opacity(0.34))
		.coordinateSpace(name: "tray")
		.overlay(alignment: .topLeading) {
			if let tip = model.tip {
				VStack(alignment: .leading, spacing: 3) {
					Text(tip.why)
					Text(tip.cmd).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.white.opacity(0.6))
				}
				.font(.system(size: 12))
				.foregroundStyle(Ink.fg)
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(EdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9))
				.background(RoundedRectangle(cornerRadius: 8).fill(Color(red: 0.078, green: 0.086, blue: 0.118).opacity(0.96)))
				.overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.line, lineWidth: 1))
				.background(GeometryReader { g in Color.clear.preference(key: High.self, value: g.size.height) })
				.padding(.horizontal, 10)
				.offset(y: tip.box.maxY + 3 + high <= model.height ? tip.box.maxY + 3 : tip.box.minY - 3 - high)
				.allowsHitTesting(false)
			}
		}
		.onPreferenceChange(High.self) { high = $0 }
		.allowsHitTesting(model.activating.isEmpty)
	}
}

final class Keyed: NSPanel {
	override var canBecomeKey: Bool { true }
}

public final class Host: NSObject, NSWindowDelegate, WKScriptMessageHandler {
	let script: String
	let dir: String
	let show: Bool
	let model = Model()
	var item: NSStatusItem!
	var win: Keyed!
	var living: Timer?
	var reading = false
	var last = ""
	var listed = ""
	var hiddenAt = Date.distantPast
	var shownAt = Date.distantPast
	var warpWin: Keyed?
	var warpWeb: WKWebView?
	var fading: Timer?
	var probing: Process?
	var scanning: Process?
	var diagnosing: Process?
	var doctorWin: NSPanel?
	var polling: Process?
	var heeding: NSObjectProtocol?
	var ticks = 0
	var accounts: [Reading.Account] = []
	var tried: [String: Double] = [:]
	var loading = false
	var again = false
	var waiting: [() -> Void] = []

	let feeds: Store?

	public init(script: String, dir: String, show: Bool, database: String) {
		self.script = script
		let feeds = Store(database, wait: 2000)
		self.feeds = feeds
		self.dir = dir
		self.show = show
	}

	func feed(_ name: String, _ body: String) {
		feeds?.exec("INSERT INTO feeds (name, body, at) VALUES (?, ?, ?) ON CONFLICT (name) DO UPDATE SET body = excluded.body, at = excluded.at", [name, body, ISO8601DateFormatter().string(from: Date())])
		if name == "state" {
			let folder = NSHomeDirectory() + "/.cache/slycbar"
			try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
			try? body.write(toFile: folder + "/state.json", atomically: true, encoding: .utf8)
		}
	}

	@discardableResult
	func shell(_ args: [String], done: ((String) -> Void)? = nil) -> Process {
		let task = Process()
		let pipe = Pipe()
		task.executableURL = URL(fileURLWithPath: script)
		task.arguments = args
		task.standardOutput = done == nil ? FileHandle.nullDevice : pipe
		task.standardError = FileHandle.nullDevice
		do {
			try task.run()
		} catch {
			done?("")
			return task
		}
		if let done {
			DispatchQueue.global().async {
				let data = pipe.fileHandleForReading.readDataToEndOfFile()
				task.waitUntilExit()
				DispatchQueue.main.async { done(String(data: data, encoding: .utf8) ?? "") }
			}
		}
		return task
	}

	func read(_ path: String) -> String {
		(try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
	}

	func bounds(_ on: NSScreen) -> (screen: NSRect, width: CGFloat, least: CGFloat, most: CGFloat) {
		let screen = on.visibleFrame
		return (screen, min(max(screen.width * 0.22, 380), 480), screen.height * 0.1, screen.height * 0.9)
	}

	func fit() {
		guard let on = win.screen ?? NSScreen.main else { return }
		let b = bounds(on)
		let far = CGSize(width: 100000, height: 100000)
		let wide = NSHostingController(rootView: Accounts(model: model).font(.system(size: 12)).fixedSize()).sizeThatFits(in: far).width + 20
		let width = min(max(wide.rounded(.up), b.width), b.screen.width * 0.5)
		let tall = NSHostingController(rootView: Face(model: model, scroll: false).frame(width: width).fixedSize(horizontal: false, vertical: true)).sizeThatFits(in: CGSize(width: width, height: far.height)).height
		let height = min(max(tall.rounded(.up), b.least), b.most)
		let frame = win.frame
		win.setFrame(NSRect(x: frame.maxX - width, y: frame.maxY - height, width: width, height: height), display: true, animate: false)
		model.height = height
	}

	func probe() {
		if probing?.isRunning == true {
			return
		}
		probing = shell(["resources"])
	}

	func take(_ text: String) {
		guard let reading = try? JSONDecoder().decode(Reading.self, from: Data(text.utf8)) else { return }
		accounts = reading.accounts ?? []
		let now = (reading.sessions ?? []).map { "\($0.pid) \($0.status ?? "")" }.joined(separator: ", ")
		if now != listed || ticks % 60 == 0 {
			listed = now
			shell(["widget"])
		}
		item.button?.title = accounts.first { $0.active }?.five?.pct.map { " \(Int($0.rounded()))%" } ?? ""
		let first = last.isEmpty
		if text != last {
			last = text
			feed("state", text)
			model.reading = reading
			model.going.formIntersection(((reading.resources?.rows ?? []) + (reading.space?.rows ?? [])).compactMap { $0.target })
			if first || win.isVisible {
				fit()
			}
		}
	}

	func load(_ then: (() -> Void)? = nil) {
		if let then {
			waiting.append(then)
		}
		if loading {
			again = true
			return
		}
		loading = true
		shell(["state"]) { text in
			self.loading = false
			self.take(text)
			if self.again {
				self.again = false
				self.load()
				return
			}
			let run = self.waiting
			self.waiting = []
			run.forEach { $0() }
		}
	}

	func check() {
		if polling?.isRunning == true {
			return
		}
		let now = Date().timeIntervalSince1970
		var pick = ""
		var late = 0.0
		for a in accounts {
			let due = max(a.active ? (a.at ?? 0) + 180 : max(a.due ?? 0, a.retry ?? 0), (tried[a.email] ?? 0) + 180)
			if now >= due && now - due >= late {
				late = now - due
				pick = a.email
			}
		}
		if !pick.isEmpty {
			tried[pick] = now
			polling = shell(["refresh", pick])
		}
	}

	func screenAt() -> (screen: NSScreen, display: Int) {
		let mouse = NSEvent.mouseLocation
		var at = (NSScreen.main ?? NSScreen.screens[0], 1)
		for (i, screen) in NSScreen.screens.enumerated() where NSMouseInRect(mouse, screen.frame, false) {
			at = (screen, i + 1)
		}
		return at
	}

	public func reveal() {
		last = ""
		polling = shell(["refresh"])
		probe()
		load()
		let b = bounds(screenAt().screen)
		let frame = win.frame
		win.setFrame(NSRect(x: b.screen.maxX - frame.width - 16, y: b.screen.maxY - frame.height - 8, width: frame.width, height: frame.height), display: true)
		shownAt = Date()
		model.now = Date()
		win.alphaValue = 0
		win.makeKeyAndOrderFront(nil)
		win.orderFrontRegardless()
		NSAnimationContext.runAnimationGroup { context in
			context.duration = 0.25
			win.animator().alphaValue = 1
		}
	}

	func log(_ line: String) {
		guard let file = FileHandle(forWritingAtPath: dir + "/tray.log") else { return }
		file.seekToEndOfFile()
		file.write(Data((ISO8601DateFormatter().string(from: Date()) + " " + line + "\n").utf8))
		file.closeFile()
	}

	func overlay(_ screen: NSRect, _ page: String, _ query: String, _ clear: Bool, feed: String = "") {
		living?.invalidate()
		fading?.invalidate()
		fading = nil
		if warpWin == nil {
			let config = WKWebViewConfiguration()
			config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
			config.mediaTypesRequiringUserActionForPlayback = []
			config.userContentController.add(self, name: "tray")
			let window = Keyed(contentRect: screen, styleMask: .borderless, backing: .buffered, defer: false)
			window.hidesOnDeactivate = false
			window.isReleasedWhenClosed = false
			window.hasShadow = false
			window.level = .screenSaver
			window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
			let web = WKWebView(frame: NSRect(origin: .zero, size: screen.size), configuration: config)
			web.setValue(false, forKey: "drawsBackground")
			web.autoresizingMask = [.width, .height]
			window.contentView = web
			warpWin = window
			warpWeb = web
		}
		guard let warpWin, let warpWeb else { return }
		warpWin.isOpaque = !clear
		warpWin.backgroundColor = clear ? .clear : .black
		warpWin.setFrame(screen, display: true)
		warpWeb.configuration.userContentController.removeAllUserScripts()
		if !feed.isEmpty {
			warpWeb.configuration.userContentController.addUserScript(WKUserScript(source: "window.feed = " + feed + ";", injectionTime: .atDocumentStart, forMainFrameOnly: true))
		}
		let file = URL(fileURLWithPath: Bundle.main.resourcePath ?? "").appendingPathComponent(page)
		if let url = URL(string: file.absoluteString + "?t=\(Int(Date().timeIntervalSince1970 * 1000))" + (query.isEmpty ? "" : "&" + query)) {
			warpWeb.loadFileURL(url, allowingReadAccessTo: URL(fileURLWithPath: "/"))
		}
		NSApp.activate(ignoringOtherApps: true)
		warpWin.alphaValue = 0
		warpWin.makeKeyAndOrderFront(nil)
	}

	public func warp(_ email: String, changes: String = "") {
		guard CGPreflightScreenCaptureAccess() else {
			CGRequestScreenCaptureAccess()
			NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
			log("warp not started, screen recording is not allowed")
			return
		}
		let at = screenAt()
		shell(changes.isEmpty ? ["warp", email, String(at.display)] : ["changes", changes, String(at.display)]) { text in
			guard !text.isEmpty else {
				self.log("warp not started, nothing to show" + (changes.isEmpty ? "" : " for " + changes))
				return
			}
			self.feed("warp", text)
			self.overlay(at.screen.frame, "warp.html", "", false, feed: text)
		}
	}

	public func impact() {
		guard CGPreflightScreenCaptureAccess() else {
			CGRequestScreenCaptureAccess()
			NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
			log("impact not started, screen recording is not allowed")
			return
		}
		let at = screenAt()
		shell(["impact", String(at.display)]) { text in
			guard !text.isEmpty else {
				self.log("impact not started, slycbar impact gave nothing")
				return
			}
			self.feed("impact", text)
			self.overlay(at.screen.frame, "impact.html", "", false, feed: text)
			self.living = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { timer in
				guard self.warpWin?.isVisible == true else {
					timer.invalidate()
					return
				}
				guard !self.reading else { return }
				self.reading = true
				self.shell(["impact", "live"]) { found in
					self.reading = false
					if !found.isEmpty {
						self.feed("impact", found)
						self.warpWeb?.evaluateJavaScript("window.feed = " + found)
					}
				}
			}
		}
	}

	func unwarp() {
		guard let warpWin, warpWin.isVisible, fading == nil else { return }
		fading = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { timer in
			warpWin.alphaValue = max(0, warpWin.alphaValue - 1.0 / 90)
			if warpWin.alphaValue > 0 {
				return
			}
			timer.invalidate()
			self.fading = nil
			self.warpWeb?.loadHTMLString("", baseURL: nil)
			warpWin.orderOut(nil)
			if self.win.isVisible {
				self.win.makeKeyAndOrderFront(nil)
			}
			self.log("warp closed")
		}
	}

	func dismiss() {
		if !win.isVisible || warpWin?.isVisible == true || Date().timeIntervalSince(shownAt) < 1 {
			return
		}
		hiddenAt = Date()
		win.orderOut(nil)
	}

	func ask(_ ask: Ask) {
		switch ask {
		case .fit:
			DispatchQueue.main.async { self.fit() }
		case .free(let targets):
			shell(["free"] + targets) { _ in
				self.load()
				self.probe()
			}
		case .space:
			if scanning?.isRunning != true {
				scanning = shell(["scan"]) { _ in self.load() }
			}
		case .diagnose:
			if diagnosing?.isRunning != true {
				diagnosing = shell(["diagnose"]) { _ in self.load() }
				load()
			}
		case .sweep:
			if probing?.isRunning != true {
				probing = shell(["resources"]) { _ in self.load() }
			}
			self.ask(.space)
			self.ask(.diagnose)
		case .doctor:
			dismiss()
			doctor()
		case .use(let email):
			shell(["use", email]) { _ in
				self.load { self.model.activating = "" }
			}
		case .forget(let email):
			shell(["forget", email]) { _ in self.load() }
		case .impact:
			impact()
		case .warp(let email):
			warp(email)
		case .celery:
			var plain = CharacterSet.alphanumerics
			plain.insert(charactersIn: "-_.!~*'()")
			overlay(screenAt().screen.frame, "celery.html", "video=" + ((ProcessInfo.processInfo.environment["SLYCBAR_CELERY"] ?? "").addingPercentEncoding(withAllowedCharacters: plain) ?? ""), true)
		case .login:
			shell(["login"])
		case .refresh:
			guard model.refreshing.isEmpty else { return }
			let emails = (model.reading.accounts ?? []).map(\.email)
			model.refreshing = Set(emails)
			refresh(emails)
		}
	}

	func doctor() {
		if doctorWin == nil {
			let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 720), styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
			panel.title = "Storage doctor"
			panel.titlebarAppearsTransparent = true
			panel.appearance = NSAppearance(named: .darkAqua)
			panel.isReleasedWhenClosed = false
			panel.hidesOnDeactivate = false
			panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
			let glass = NSVisualEffectView()
			glass.material = .hudWindow
			glass.blendingMode = .behindWindow
			glass.state = .active
			let face = NSHostingView(rootView: Doctor(model: model))
			face.autoresizingMask = [.width, .height]
			glass.addSubview(face)
			panel.contentView = glass
			face.frame = glass.bounds
			let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
			let far = CGSize(width: 100000, height: 100000)
			let width = min(NSHostingController(rootView: Doctor(model: model).fixedSize()).sizeThatFits(in: far).width.rounded(.up), screen.width * 0.5)
			let tall = NSHostingController(rootView: Doctor(model: model).frame(width: width).fixedSize(horizontal: false, vertical: true)).sizeThatFits(in: CGSize(width: width, height: far.height)).height
			panel.setContentSize(NSSize(width: width, height: min(tall.rounded(.up) + panel.frame.height - panel.contentLayoutRect.height, screen.height * 0.9)))
			panel.center()
			doctorWin = panel
		}
		doctorWin?.makeKeyAndOrderFront(nil)
		NSApp.activate(ignoringOtherApps: true)
		load()
		if (model.reading.space?.rows ?? []).isEmpty && model.reading.space?.scanning != true {
			ask(.space)
		}
	}

	func refresh(_ emails: [String]) {
		guard let email = emails.first else { return }
		shell(["refresh", email]) { _ in
			self.load { self.model.refreshing.remove(email) }
			self.refresh(Array(emails.dropFirst()))
		}
	}

	public func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
		guard let body = message.body as? [String: Any] else { return }
		if body["ready"] != nil {
			warpWin?.alphaValue = 1
			log("warp shown")
		} else if body["close"] != nil {
			unwarp()
		} else if let line = body["log"] as? String {
			log(line)
		}
	}

	@objc func toggle(_ sender: Any?) {
		if win.isVisible {
			win.orderOut(nil)
		} else if Date().timeIntervalSince(hiddenAt) > 0.3 {
			reveal()
		}
	}

	public func windowDidResignKey(_ notification: Notification) {
		dismiss()
	}

	func tick() {
		ticks += 1
		let space = model.reading.space
		let low = model.reading.resources?.check.contains { $0.name == "disk" && $0.over } == true
		if !last.isEmpty, scanning?.isRunning != true, space?.scanning != true, Date().timeIntervalSince1970 - (space?.at ?? 0) > (low ? 600 : 3600) {
			ask(.space)
		}
		if win.isVisible || ticks % 3 == 0 {
			load()
		}
		check()
		if win.isVisible || ticks % 12 == 0 {
			probe()
		}
	}

	public func start() {
		try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		feed("pid", String(ProcessInfo.processInfo.processIdentifier))
		model.send = { [unowned self] in self.ask($0) }

		item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
		let icon = NSImage(contentsOfFile: (Bundle.main.resourcePath ?? "") + "/tray.svg")
		icon?.size = NSSize(width: 25, height: 18)
		icon?.isTemplate = true
		item.button?.image = icon
		item.button?.target = self
		item.button?.action = #selector(toggle(_:))

		let b = bounds(NSScreen.main ?? NSScreen.screens[0])
		let frame = NSRect(x: 0, y: 0, width: b.width, height: b.least)
		win = Keyed(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
		win.hidesOnDeactivate = false
		win.title = "slycbar"
		win.isOpaque = false
		win.backgroundColor = .clear
		win.hasShadow = true
		win.isReleasedWhenClosed = false
		win.level = .floating
		win.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
		win.delegate = self
		NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [unowned self] _ in self.dismiss() }

		let glass = NSVisualEffectView(frame: frame)
		glass.material = .hudWindow
		glass.blendingMode = .behindWindow
		glass.state = .active
		glass.autoresizingMask = [.width, .height]
		let round = NSImage(size: NSSize(width: 25, height: 25), flipped: false) { rect in
			NSColor.black.setFill()
			NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12).fill()
			return true
		}
		round.capInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
		round.resizingMode = .stretch
		glass.maskImage = round

		let face = NSHostingView(rootView: Face(model: model, scroll: true))
		face.sizingOptions = []
		face.frame = frame
		face.autoresizingMask = [.width, .height]
		glass.addSubview(face)
		win.contentView = glass

		polling = shell(["refresh"])
		probe()
		load()
		Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [unowned self] _ in self.tick() }
		heeding = DistributedNotificationCenter.default().addObserver(forName: Notification.Name("slycbar.changed"), object: nil, queue: .main) { [unowned self] note in
			let parts = (note.object as? String ?? "").components(separatedBy: "\t")
			guard parts.first == "tray" else { return }
			switch parts.count > 1 ? parts[1] : "" {
			case "show": self.reveal()
			case "impact": self.impact()
			case "changes" where parts.count > 2: self.warp("", changes: parts[2])
			default: break
			}
		}
		Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [unowned self] _ in
			if self.win.isVisible {
				self.model.now = Date()
			}
		}
		if show {
			Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [unowned self] _ in self.toggle(nil) }
		}
	}
}

struct Subscriptions: View {
	@ObservedObject var model: Model

	var body: some View {
		let found = model.reading.subscriptions ?? []
		if !found.isEmpty {
			Panel(model: model, id: "subscriptions", title: "Agent subscriptions", panel: Color(red: 0.31, green: 0.76, blue: 0.88).opacity(0.12)) {
				EmptyView()
			} content: {
				if model.closed["subscriptions"] != true {
					VStack(spacing: 4) {
						ForEach(found) { one in
							Line(one: one)
						}
					}
				}
			}
		}
	}

	struct Line: View {
		let one: Reading.Subscription

		var body: some View {
			VStack(alignment: .leading, spacing: 3) {
				HStack(alignment: .firstTextBaseline, spacing: 7) {
					Text(one.agent).font(.system(size: 12, weight: .semibold))
					Text([one.account, one.plan].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
					Spacer(minLength: 0)
				}
				if one.limits.isEmpty {
					Text(one.note).font(.system(size: 10)).foregroundStyle(Ink.dim)
				} else {
					HStack(spacing: 8) {
						ForEach(Array(one.limits.enumerated()), id: \.offset) { _, limit in
							HStack(spacing: 4) {
								Text(limit.label).font(.system(size: 10)).foregroundStyle(Ink.dim)
								GeometryReader { g in
									ZStack(alignment: .leading) {
										Capsule().fill(Ink.line)
										Capsule().fill(tone(limit.pct) ?? Ink.accent).frame(width: g.size.width * min(1, (limit.pct ?? 0) / 100))
									}
								}
								.frame(height: 5)
								Text(limit.pct.map { "\(Int($0.rounded()))%" } ?? "–").font(.system(size: 10)).monospacedDigit()
								if let reset = limit.reset {
									Text(when(reset)).font(.system(size: 10)).foregroundStyle(Ink.dim)
								}
							}
						}
					}
				}
			}
			.padding(EdgeInsets(top: 4.5, leading: 9, bottom: 4.5, trailing: 9))
			.background(RoundedRectangle(cornerRadius: 8).fill(Ink.hover))
			.help(one.path)
		}
	}
}

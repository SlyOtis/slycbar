import AppKit
import Chrome
import Combine
import Store
import SwiftUI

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
		var id: String { email }
		var noFive: String { error == nil && at != nil ? "no 5h window" : "unknown" }
		/// When its usage is asked for next: 180 s after the last reading, later only while a failed login renewal waits.
		var next: Double { max((at ?? 0) + 180, active ? 0 : retry ?? 0) }

		func age(_ now: Date) -> Double { at.map { now.timeIntervalSince1970 - $0 } ?? 0 }

		/// True when the window of the slot has ended since it was read, so its percentage is of a window that is over.
		func ended(_ slot: Slot?, _ now: Date) -> Bool { slot?.reset.map { $0 < now.timeIntervalSince1970 } ?? false }

		/// True when the row does not show what the account has used now: an error, a reading over 10 minutes old or a window that has ended.
		func old(_ now: Date) -> Bool { error != nil || age(now) > 600 || ended(five, now) || ended(seven, now) }

		/// What is wrong with the reading, one line each: its error, its age, every window that has ended since, and why 5h is empty.
		func trouble(_ now: Date) -> String {
			let over = [("5h", five), ("7d", seven), ("fable", fable)].compactMap { label, slot in
				ended(slot, now) ? "\(label) window ended \(when(slot?.reset ?? 0)), not read since" : nil
			}
			return ([error ?? "", age(now) > 600 ? "Read \(ago(age(now))) ago" : ""] + over + [five == nil ? "5h: " + noFive : ""]).filter { !$0.isEmpty }.joined(separator: "\n")
		}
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
		let dir: String?
		let name: String?
		let cpu: Double?
		let kb: Double?
		let since: Double?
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
		let live: Bool?
		var id: String { agent + account + path }
	}
	struct Local: Decodable, Identifiable {
		struct Loaded: Decodable {
			let name: String
			let kb: Double
			let gpu: Double
			let ctx: Double?
			let until: Double?
			let params: String
			let quant: String
		}
		struct Client: Decodable {
			let pid: Int
			let name: String
			let command: String
		}
		let name: String
		let version: String
		let host: String
		let installed: Int
		let kb: Double
		let models: [Loaded]
		let clients: [Client]
		var id: String { name + host }
	}
	let accounts: [Account]?
	let subscriptions: [Subscription]?
	let local: [Local]?
	let bar: Last?
	let sessions: [Session]?
	let resources: Resources?
	let space: Space?
}

enum Ask {
	case free([String]), space, doctor, diagnose, sweep, use(String), forget(String), login, refresh, fit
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
	@Published var pulling = false
	@Published var going: Set<String> = []
	@Published var closed: [String: Bool] = ["accounts": UserDefaults.standard.bool(forKey: "closed.accounts"), "resources": UserDefaults.standard.bool(forKey: "closed.resources")]
	@Published var sort = UserDefaults.standard.string(forKey: "sort.resources") ?? ""
	@Published var tip: Tip?
	@Published var jump = ""
	@Published var now = Date()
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

	func state(_ session: Reading.Session) -> String {
		let rogue = (reading.resources?.rows ?? []).contains { $0.group == "rogue sessions" && $0.target == String(session.pid) }
		return rogue ? "rogue" : session.status == "busy" ? "busy" : session.status == "idle" || session.status == nil ? "idle" : "waiting"
	}

	func go(_ state: String) {
		if closed["sessions"] == true {
			toggle("sessions")
		}
		jump = "sessions " + state
	}

	func order(_ name: String) {
		sort = sort == name ? "" : name
		UserDefaults.standard.set(sort, forKey: "sort.resources")
	}
}

let states: [(name: String, color: Color)] = [("rogue", Color(red: 1, green: 0.49, blue: 0.43)), ("waiting", Color(red: 0.92, green: 0.74, blue: 0.33)), ("busy", Color(red: 0.95, green: 0.65, blue: 0.42)), ("idle", Ink.dim)]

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

func icon(_ name: String, _ tint: Color, _ help: String, taps: Int, _ action: @escaping () -> Void) -> some View {
	Hover { over in
		Image(systemName: name)
			.foregroundStyle(over ? tint : Ink.dim)
			.padding(.horizontal, 4)
			.contentShape(Rectangle())
			.onTapGesture(count: taps, perform: action)
	}
	.fixedSize()
	.tip(help)
}

struct Cross: View {
	let ask: String
	let action: () -> Void

	var body: some View {
		icon("xmark", Ink.bad, ask, taps: 2, action).font(.system(size: 10, weight: .semibold))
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
		.tip(tip)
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
					Text(row.id).foregroundStyle(Ink.dim).frame(width: 32, alignment: .leading)
					Track(part: (row.pct ?? 0) / 100, color: tone(row.pct) ?? Ink.ok, faded: stale).frame(minWidth: 60, maxWidth: .infinity)
					Text(row.pct.map { "\(Int($0.rounded()))%" } ?? "–").fontWeight(.semibold).frame(width: 36, alignment: .trailing)
					Text(row.note).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail).frame(width: 128, alignment: .leading)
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

	var age: Double { account.age(model.now) }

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
		let state = (account.subscription ?? "").replacingOccurrences(of: "_", with: " ")
		return state.isEmpty ? "" : "Subscription " + state + (since.isEmpty ? "" : " since " + String(since.prefix(10)))
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			HStack(spacing: 7) {
				Dot(on: account.active)
				Text(account.name ?? account.email).fontWeight(.semibold).fixedSize()
				Text(account.email).foregroundStyle(Ink.dim).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
				if account.old(model.now) {
					Image(systemName: account.error != nil ? "exclamationmark.triangle" : "clock")
						.font(.system(size: 10)).foregroundStyle(account.error != nil ? Ink.bad : Ink.dim).tip(account.trouble(model.now))
				}
				ZStack(alignment: .trailing) {
					Text(account.plan ?? "").font(.system(size: 10)).foregroundStyle(account.subscription.map { $0.isEmpty || $0 == "active" } ?? true ? Ink.dim : Ink.bad)
						.fixedSize().opacity(over ? 0 : 1)
					HStack(spacing: 0) {
						if !(account.subscription ?? "").isEmpty {
							icon("creditcard", Ink.fg, (paid.isEmpty ? "" : paid + ". ") + "Opens the billing page of claude.ai, where the subscription of the account signed in there is cancelled", taps: 1) {
								NSWorkspace.shared.open(URL(string: "https://claude.ai/settings/billing")!)
							}
						}
						if !account.active {
							icon("trash", Ink.bad, "Forget this account", taps: 1) { model.send(.forget(account.email)) }
						}
					}
					.font(.system(size: 10)).opacity(over ? 1 : 0)
				}
			}
			Limits(rows: rows, stale: account.old(model.now))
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

	var old: Bool { account.old(model.now) }

	func val(_ label: String, _ pct: Double?) -> Text {
		let pct = pct.map { $0.rounded() }
		return Text(label + " ").foregroundColor(Ink.dim) + Text(pct.map { "\(Int($0))%" } ?? "–").fontWeight(.semibold).foregroundColor(old ? Ink.dim : tone(pct) ?? Ink.fg)
	}

	var body: some View {
		HStack(spacing: 8) {
			Dot(on: account.active)
			Text(account.email).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
			if old {
				Image(systemName: account.error != nil ? "exclamationmark.triangle" : "clock")
					.font(.system(size: 10)).foregroundStyle(account.error != nil ? Ink.bad : Ink.dim).tip(account.trouble(model.now))
			}
			val("5h", account.five?.pct).fixedSize().help(account.five == nil ? account.noFive : "")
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
				Image(systemName: model.closed[id] == true ? "chevron.right" : "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 14, alignment: .leading)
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
		Panel(model: model, id: "accounts", title: "AI accounts", panel: Ink.accent.opacity(0.13)) {
			Round(tint: Ink.fg, tip: "Refresh accounts", action: { model.send(.refresh) }) { Image(systemName: "arrow.clockwise").font(.system(size: 11)) }
			Round(tint: Ink.fg, tip: "Add account", action: { model.send(.login) }) { Image(systemName: "plus").font(.system(size: 11)) }
		} content: {
			let accounts = model.reading.accounts ?? []
			let others = model.reading.subscriptions ?? []
			if accounts.isEmpty && others.isEmpty {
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
					ForEach(others) { one in
						Subscriptions.Line(model: model, one: one, slim: model.closed["accounts"] == true)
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

final class Seat {
	weak var view: NSView?

	var box: CGRect {
		guard let view, let window = view.window else { return .zero }
		return window.convertToScreen(view.convert(view.bounds, to: nil))
	}
}

struct Probe: NSViewRepresentable {
	let seat: Seat

	func makeNSView(context: Context) -> NSView {
		let view = NSView()
		seat.view = view
		return view
	}

	func updateNSView(_ view: NSView, context: Context) {
		seat.view = view
	}
}

struct Tips: EnvironmentKey {
	static let defaultValue: Model? = nil
}

extension EnvironmentValues {
	var tips: Model? {
		get { self[Tips.self] }
		set { self[Tips.self] = newValue }
	}
}

struct Tipped: ViewModifier {
	@Environment(\.tips) var tips
	let text: String
	@State private var seat = Seat()

	func body(content: Content) -> some View {
		if let tips, !text.isEmpty {
			content
				.background(Probe(seat: seat).allowsHitTesting(false))
				.onHover { on in
					if on {
						tips.tip = Tip(id: "tip " + text, why: text, cmd: "", box: seat.box)
					} else if tips.tip?.id == "tip " + text {
						tips.tip = nil
					}
				}
		} else {
			content.help(text)
		}
	}
}

extension View {
	func tip(_ text: String) -> some View { modifier(Tipped(text: text)) }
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
	@State private var seat = Seat()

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
						model.tip = Tip(id: target, why: "Copied pid \(pid)", cmd: pid, box: seat.box)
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
		})
		.background(Probe(seat: seat).allowsHitTesting(false))
		.clipShape(RoundedRectangle(cornerRadius: 8))
		.opacity(model.going.contains(target) ? 0.35 : 1)
		.allowsHitTesting(!model.going.contains(target))
		.onHover { on in
			if on {
				model.tip = Tip(id: target, why: row.why ?? "", cmd: cmd, box: seat.box)
			} else if model.tip?.id == target {
				model.tip = nil
			}
		}
	}
}

struct Head: View {
	@ObservedObject var model: Model
	let id: String
	let total: String
	let count: Int
	let group: Reading.Group?
	@State private var seat = Seat()

	var tip: String { "group " + id }

	func confirm(_ group: Reading.Group) -> Bool {
		let alert = NSAlert()
		alert.messageText = "Run \(group.name), \(size(group.kb))?"
		alert.informativeText = (group.cost.isEmpty ? "" : group.cost.prefix(1).uppercased() + group.cost.dropFirst() + ".\n\n") + String(group.command.prefix(1200))
		alert.addButton(withTitle: "Run")
		alert.addButton(withTitle: "Cancel")
		return alert.runModal() == .alertFirstButtonReturn
	}

	func shown(_ group: Reading.Group) -> String {
		let lines = group.command.split(separator: "\n")
		return lines.prefix(6).joined(separator: "\n") + (lines.count > 6 ? "\n… \(lines.count - 6) more" : "")
	}

	var body: some View {
		let commands = (group?.count ?? 0) > 1 ? " · \(group?.count ?? 0) commands" : ""
		HStack(spacing: 12) {
			Text((id + (total.isEmpty ? "" : " · " + total) + commands).uppercased()).tracking(0.6).lineLimit(1)
			Spacer(minLength: 0)
			if let group {
				icon("doc.on.doc", Ink.fg, "Copy the \(group.count == 1 ? "command" : "commands"), paste in a terminal", taps: 1) {
					NSPasteboard.general.clearContents()
					NSPasteboard.general.setString(group.command, forType: .string)
					model.tip = Tip(id: tip, why: "Copied, paste in a terminal", cmd: shown(group), box: seat.box)
				}
				icon("trash", Ink.bad, "Asks first, then runs \(group.count) \(group.count == 1 ? "command" : "commands")", taps: 1) {
					if confirm(group) { model.free(group.targets) }
				}
			} else {
				icon("trash", Ink.bad, "Double click to free all \(count)", taps: 2) {
					let all = (model.reading.resources?.rows ?? []) + (model.reading.space?.rows ?? [])
					model.free(all.filter { $0.group == id }.compactMap { $0.target })
				}
			}
		}
		.font(.system(size: 10))
		.foregroundStyle(Ink.dim)
		.padding(.horizontal, 2)
		.padding(.top, 5)
		.background(Probe(seat: seat).allowsHitTesting(false))
		.onHover { on in
			guard let group else { return }
			if on {
				model.tip = Tip(id: tip, why: group.cost.isEmpty ? size(group.kb) + " can go" : group.cost.prefix(1).uppercased() + group.cost.dropFirst(), cmd: shown(group), box: seat.box)
			} else if model.tip?.id == tip {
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
			Head(model: model, id: part.id, total: total, count: rows.count, group: space ? model.reading.space?.groups?.first { $0.name == part.id } : nil)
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
		var by: [String: Int] = [:]
		for s in model.reading.sessions ?? [] {
			by[model.state(s), default: 0] += 1
		}
		return states.compactMap { name, color in by[name].map { Count(id: name, count: $0, color: color) } }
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
				Text("\(sessions) AI \(sessions == 1 ? "session" : "sessions")").font(.system(size: 15, weight: .semibold))
				ForEach(counts) { count in
					HStack(alignment: .firstTextBaseline, spacing: 4) {
						Circle().fill(count.id == "idle" ? Color.clear : count.color).overlay(Circle().strokeBorder(count.color, lineWidth: 1.5)).frame(width: 7, height: 7)
							.alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }
						Text("\(count.count)").fontWeight(.semibold)
					}
					.contentShape(Rectangle())
					.onTapGesture { model.go(count.id) }
					.tip("\(count.count) \(count.id), click to show")
				}
				Spacer(minLength: 0)
				Round(tint: Ink.ok, tip: "Storage doctor: what takes up space and what can go", action: { model.send(.doctor) }) { Image(systemName: "internaldrive").font(.system(size: 11)) }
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

struct Face: View {
	@ObservedObject var model: Model
	let scroll: Bool

	var groups: some View {
		VStack(spacing: 8) {
			Accounts(model: model)
			Sessions(model: model)
			Resources(model: model)
		}
	}

	var body: some View {
		let side = EdgeInsets(top: 0, leading: 6, bottom: 6, trailing: 6)
		VStack(spacing: 6) {
			Top(model: model).padding(EdgeInsets(top: 10, leading: 6, bottom: 0, trailing: 6))
			if scroll {
				ScrollViewReader { proxy in
					ScrollView { groups.padding(side).background(Thin()) }.scrollIndicators(.automatic)
						.onReceive(model.$jump) { to in
							guard !to.isEmpty else { return }
							DispatchQueue.main.async {
								withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(to, anchor: .top) }
								model.jump = ""
							}
						}
				}
			} else {
				groups.padding(side)
			}
		}
		.font(.system(size: 12))
		.foregroundStyle(Ink.fg)
		.background(Color(red: 0.031, green: 0.039, blue: 0.071).opacity(0.34))
		.allowsHitTesting(model.activating.isEmpty)
	}
}

struct Bubble: View {
	let tip: Tip
	var size: CGSize?

	var body: some View {
		let text = VStack(alignment: .leading, spacing: 3) {
			Text(tip.why).lineLimit(6)
			if !tip.cmd.isEmpty { Text(tip.cmd).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.white.opacity(0.6)).lineLimit(8) }
		}
		.font(.system(size: 12))
		.foregroundStyle(Ink.fg)
		.multilineTextAlignment(.leading)
		.fixedSize(horizontal: false, vertical: true)
		.padding(EdgeInsets(top: 7, leading: 10, bottom: 7, trailing: 10))
		if let size {
			text.frame(width: size.width, height: size.height, alignment: .topLeading)
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
				.background(Color(red: 0.031, green: 0.039, blue: 0.071).opacity(0.34))
		} else {
			text
		}
	}
}

final class Keyed: NSPanel {
	override var canBecomeKey: Bool { true }
}

public final class Host: NSObject, NSWindowDelegate {
	let script: String
	let dir: String
	let show: Bool
	let model = Model()
	var item: NSStatusItem!
	var win: Keyed!
	var last = ""
	var listed = ""
	var hiddenAt = Date.distantPast
	var shownAt = Date.distantPast
	var probing: Process?
	var scanning: Process?
	var diagnosing: Process?
	var doctorWin: NSPanel?
	var tipWin: NSPanel!
	var tipFace: NSHostingView<Bubble>!
	var tipping: DispatchWorkItem?
	var watching: AnyCancellable?
	var polling: Process?
	var heeding: NSObjectProtocol?
	var ticks = 0
	var accounts: [Reading.Account] = []
	var tried: [String: Double] = [:]
	var loading = false
	var again = false
	var waiting: [() -> Void] = []

	let store: Store

	public init(script: String, dir: String, show: Bool, store: Store) {
		self.script = script
		self.store = store
		self.dir = dir
		self.show = show
	}

	func feed(_ name: String, _ body: String) {
		store.put(Store.state(name), body)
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
		let width = min(b.width, b.screen.width * 0.5)
		let tall = NSHostingController(rootView: Face(model: model, scroll: false).environment(\.tips, model).frame(width: width).fixedSize(horizontal: false, vertical: true)).sizeThatFits(in: CGSize(width: width, height: far.height)).height
		let height = min(max(tall.rounded(.up), b.least), b.most)
		let frame = win.frame
		win.setFrame(NSRect(x: frame.maxX - width, y: frame.maxY - height, width: width, height: height), display: true, animate: false)
	}

	func place(_ tip: Tip) -> NSRect {
		let fits = NSHostingController(rootView: Bubble(tip: tip)).sizeThatFits(in: CGSize(width: 340, height: 100000))
		let w = fits.width.rounded(.up), h = fits.height.rounded(.up)
		let frame = win.frame
		let screen = (win.screen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
		let gap = 8.0
		var x = frame.minX - gap - w
		if x < screen.minX + gap {
			x = frame.maxX + gap
		}
		if x + w > screen.maxX - gap {
			x = max(screen.minX + gap, frame.minX - gap - w)
		}
		let mid = min(max(tip.box.isEmpty ? NSEvent.mouseLocation.y : tip.box.midY, frame.minY), frame.maxY)
		return NSRect(x: x, y: max(min((mid - h / 2).rounded(), screen.maxY - gap - h), screen.minY + gap), width: w, height: h)
	}

	func point(_ tip: Tip?) {
		tipping?.cancel()
		let shown = tip != nil && win.isVisible
		let work = DispatchWorkItem { [unowned self] in
			if let tip, shown {
				self.tipped(tip)
			} else {
				self.untip()
			}
		}
		tipping = work
		DispatchQueue.main.asyncAfter(deadline: .now() + (!shown ? 0.12 : tipWin.isVisible ? 0.05 : 0.35), execute: work)
	}

	func tipped(_ tip: Tip) {
		guard win.isVisible, model.tip == tip else { return }
		let to = place(tip)
		tipFace.rootView = Bubble(tip: tip, size: to.size)
		if tipWin.isVisible {
			NSAnimationContext.runAnimationGroup { context in
				context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
				context.timingFunction = CAMediaTimingFunction(name: .easeOut)
				tipWin.animator().setFrame(to, display: true)
				tipWin.animator().alphaValue = 1
			}
		} else {
			tipWin.setFrame(to, display: true)
			tipWin.alphaValue = 0
			win.addChildWindow(tipWin, ordered: .above)
			NSAnimationContext.runAnimationGroup { context in
				context.duration = 0.14
				tipWin.animator().alphaValue = 1
			}
		}
	}

	func untip() {
		guard tipWin.isVisible else { return }
		NSAnimationContext.runAnimationGroup({ context in
			context.duration = 0.12
			tipWin.animator().alphaValue = 0
		}, completionHandler: { [unowned self] in
			guard self.tipWin.alphaValue == 0 else { return }
			self.win.removeChildWindow(self.tipWin)
			self.tipWin.orderOut(nil)
		})
	}

	func close() {
		model.tip = nil
		win.removeChildWindow(tipWin)
		tipWin.orderOut(nil)
		win.orderOut(nil)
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
			model.going.formIntersection(((reading.resources?.rows ?? []) + (reading.space?.rows ?? [])).compactMap { $0.target } + (reading.sessions ?? []).map { String($0.pid) }
				+ (reading.local ?? []).flatMap { $0.models.map { "model " + $0.name } + $0.clients.map { String($0.pid) } })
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

	func due() -> [String] {
		let now = Date().timeIntervalSince1970
		return accounts.compactMap { a -> (String, Double)? in
			let due = max(a.next, (tried[a.email] ?? 0) + 180)
			return now >= due ? (a.email, now - due) : nil
		}
		.sorted { $0.1 > $1.1 }
		.map { $0.0 }
	}

	func check() {
		if polling?.isRunning == true {
			return
		}
		if let pick = due().first {
			tried[pick] = Date().timeIntervalSince1970
			polling = shell(["refresh", pick])
		}
	}

	func catchUp() {
		guard model.refreshing.isEmpty, polling?.isRunning != true else { return }
		let emails = due()
		guard !emails.isEmpty else { return }
		let now = Date().timeIntervalSince1970
		emails.forEach { tried[$0] = now }
		model.refreshing = Set(emails)
		refresh(emails)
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
		catchUp()
		pull()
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

	func dismiss() {
		if !win.isVisible || Date().timeIntervalSince(shownAt) < 1 {
			return
		}
		hiddenAt = Date()
		close()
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
		case .login:
			shell(["login"])
		case .refresh:
			guard model.refreshing.isEmpty else { return }
			let emails = (model.reading.accounts ?? []).map(\.email)
			model.refreshing = Set(emails)
			refresh(emails)
			pull()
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

	func pull() {
		guard !model.pulling else { return }
		model.pulling = true
		shell(["subscriptions", "refresh"]) { _ in self.load { self.model.pulling = false } }
	}

	func refresh(_ emails: [String]) {
		guard let email = emails.first else { return }
		shell(["refresh", email]) { _ in
			self.load { self.model.refreshing.remove(email) }
			self.refresh(Array(emails.dropFirst()))
		}
	}

	@objc func toggle(_ sender: Any?) {
		if win.isVisible {
			close()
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
		func round(_ r: CGFloat) -> NSImage {
			let round = NSImage(size: NSSize(width: r * 2 + 1, height: r * 2 + 1), flipped: false) { rect in
				NSColor.black.setFill()
				NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
				return true
			}
			round.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
			round.resizingMode = .stretch
			return round
		}
		glass.maskImage = round(12)

		let face = NSHostingView(rootView: Face(model: model, scroll: true).environment(\.tips, model))
		face.sizingOptions = []
		face.frame = frame
		face.autoresizingMask = [.width, .height]
		glass.addSubview(face)
		win.contentView = glass

		let small = NSRect(x: 0, y: 0, width: 40, height: 28)
		tipWin = NSPanel(contentRect: small, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
		tipWin.hidesOnDeactivate = false
		tipWin.isOpaque = false
		tipWin.backgroundColor = .clear
		tipWin.hasShadow = true
		tipWin.isReleasedWhenClosed = false
		tipWin.ignoresMouseEvents = true
		tipWin.level = .floating
		tipWin.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
		let pane = NSVisualEffectView(frame: small)
		pane.material = .hudWindow
		pane.blendingMode = .behindWindow
		pane.state = .active
		pane.autoresizingMask = [.width, .height]
		pane.maskImage = round(8)
		tipFace = NSHostingView(rootView: Bubble(tip: Tip(id: "", why: "", cmd: "", box: .zero), size: small.size))
		tipFace.sizingOptions = []
		tipFace.frame = small
		tipFace.autoresizingMask = [.width, .height]
		pane.addSubview(tipFace)
		tipWin.contentView = pane
		watching = model.$tip.removeDuplicates().sink { [unowned self] in self.point($0) }

		probe()
		load { self.catchUp() }
		Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [unowned self] _ in self.tick() }
		heeding = DistributedNotificationCenter.default().addObserver(forName: Notification.Name("slycbar.changed"), object: nil, queue: .main) { [unowned self] note in
			let parts = (note.object as? String ?? "").components(separatedBy: "\t")
			guard parts.first == "tray" else { return }
			switch parts.count > 1 ? parts[1] : "" {
			case "show": self.reveal()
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

struct Sessions: View {
	@ObservedObject var model: Model

	func line(_ session: Reading.Session, _ state: String, _ color: Color) -> some View {
		let dir = session.dir ?? ""
		let since = session.since.map { ", " + ago(model.now.timeIntervalSince1970 - $0) } ?? ""
		return HStack(spacing: 8) {
			Circle().fill(state == "idle" ? Color.clear : color).overlay(Circle().strokeBorder(color, lineWidth: 1.5)).frame(width: 7, height: 7)
			HStack(alignment: .firstTextBaseline, spacing: 7) {
				Text(String(dir.split(separator: "/").last ?? "")).font(.system(size: 12, weight: .semibold)).layoutPriority(1)
				Text(session.name ?? "").font(.system(size: 11)).foregroundStyle(Ink.dim)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			Text(session.cpu.map { num($0.rounded()) + "%" } ?? "–").foregroundStyle((session.cpu ?? 0) == 0 ? Ink.dim : Ink.fg).frame(width: 34, alignment: .trailing)
			Text(size(session.kb ?? 0).isEmpty ? "–" : size(session.kb ?? 0)).frame(width: 40, alignment: .trailing)
			Cross(ask: "Double click to end the session, its transcript stays") {
				model.free([String(session.pid)])
			}
		}
		.lineLimit(1)
		.monospacedDigit()
		.padding(EdgeInsets(top: 4.5, leading: 9, bottom: 4.5, trailing: 6))
		.background(RoundedRectangle(cornerRadius: 8).fill(Ink.hover))
		.opacity(model.going.contains(String(session.pid)) ? 0.35 : 1)
		.allowsHitTesting(!model.going.contains(String(session.pid)))
		.tip(state + since + " · pid \(session.pid) · " + dir.replacing(#/^/Users/[^/]+/#, with: "~"))
	}

	var body: some View {
		let all = model.reading.sessions ?? []
		if !all.isEmpty || !(model.reading.local ?? []).isEmpty {
			Panel(model: model, id: "sessions", title: "AI sessions", panel: Color(red: 0.604, green: 0.435, blue: 0.847).opacity(0.12)) {
				EmptyView()
			} content: {
				if model.closed["sessions"] != true {
					VStack(spacing: 4) {
						ForEach(states, id: \.name) { state in
							let rows = all.filter { model.state($0) == state.name }.sorted { ($0.kb ?? 0) > ($1.kb ?? 0) }
							if !rows.isEmpty {
								Text("\(state.name) · \(rows.count)".uppercased()).tracking(0.6).lineLimit(1)
									.font(.system(size: 10))
									.foregroundStyle(Ink.dim)
									.frame(maxWidth: .infinity, alignment: .leading)
									.padding(.horizontal, 2)
									.padding(.top, 5)
									.id("sessions " + state.name)
								ForEach(rows, id: \.pid) { line($0, state.name, state.color) }
							}
						}
						Models(model: model)
					}
				}
			}
		}
	}
}

struct Models: View {
	@ObservedObject var model: Model

	func head(_ text: String) -> some View {
		Text(text.uppercased()).tracking(0.6).lineLimit(1)
			.font(.system(size: 10))
			.foregroundStyle(Ink.dim)
			.frame(maxWidth: .infinity, alignment: .leading)
			.padding(.horizontal, 2)
			.padding(.top, 5)
	}

	func line(_ name: String, _ note: String, _ right: [String], _ tip: String, _ target: String, _ ask: String) -> some View {
		HStack(spacing: 8) {
			HStack(alignment: .firstTextBaseline, spacing: 7) {
				Text(name).font(.system(size: 12, weight: .semibold)).layoutPriority(1)
				Text(note).font(.system(size: 11)).foregroundStyle(Ink.dim).truncationMode(.middle)
			}
			.frame(maxWidth: .infinity, alignment: .leading)
			ForEach(right, id: \.self) { Text($0).fixedSize() }
			Cross(ask: ask) {
				model.free([target])
			}
		}
		.lineLimit(1)
		.monospacedDigit()
		.padding(EdgeInsets(top: 4.5, leading: 9, bottom: 4.5, trailing: 6))
		.background(RoundedRectangle(cornerRadius: 8).fill(Ink.hover))
		.opacity(model.going.contains(target) ? 0.35 : 1)
		.allowsHitTesting(!model.going.contains(target))
		.tip(tip)
	}

	var body: some View {
		ForEach(model.reading.local ?? []) { one in
			head("\(one.name) \(one.version) · \(one.installed) on disk · \(size(one.kb))" + (one.models.isEmpty ? " · none loaded" : ""))
			ForEach(one.models, id: \.name) { loaded in
				let stays = loaded.until.map { $0 - model.now.timeIntervalSince1970 }
				line(loaded.name, [loaded.params, loaded.quant].filter { !$0.isEmpty }.joined(separator: " · "), ["gpu \(Int(loaded.gpu))%", size(loaded.kb)],
					"Loaded in \(one.name) on \(one.host), \(size(loaded.kb)) in memory, \(Int(loaded.gpu))% on the gpu" + (loaded.ctx.map { ", context \(Int($0))" } ?? "") + (stays.map { $0 > 0 ? ", unloads in " + ago($0) : ", unloads now" } ?? ""),
					"model " + loaded.name, "Double click to unload the model, on disk it stays")
			}
			if !one.clients.isEmpty {
				head("connected · \(one.clients.count)")
				ForEach(one.clients, id: \.pid) { client in
					line(client.name, client.command, ["pid \(client.pid)"], "Holds a connection to \(one.name) on \(one.host)\n" + client.command, String(client.pid), "Double click to kill the process")
				}
			}
		}
	}
}

enum Subscriptions {
	struct Line: View {
		@ObservedObject var model: Model
		let one: Reading.Subscription
		var slim = false

		var body: some View {
			VStack(alignment: .leading, spacing: 3) {
				HStack(alignment: .firstTextBaseline, spacing: 7) {
					Text(one.agent).font(.system(size: 12, weight: .semibold))
					Text([one.account, one.plan].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
					Spacer(minLength: 0)
					if slim {
						ForEach(Array(one.limits.enumerated()), id: \.offset) { _, limit in
							(Text(limit.label + " ").foregroundColor(Ink.dim) + Text(limit.pct.map { "\(Int($0.rounded()))%" } ?? "–").fontWeight(.semibold).foregroundColor(tone(limit.pct) ?? Ink.fg)).fixedSize()
						}
					}
				}
				if slim {
					EmptyView()
				} else if one.limits.isEmpty {
					Text(one.note).font(.system(size: 10)).foregroundStyle(Ink.dim)
						.overlay {
							if model.pulling && one.live == true {
								Shimmer().clipShape(RoundedRectangle(cornerRadius: 4))
							}
						}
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
					.overlay {
						if model.pulling && one.live == true {
							Shimmer().clipShape(RoundedRectangle(cornerRadius: 4))
						}
					}
				}
			}
			.monospacedDigit()
			.padding(EdgeInsets(top: 3.5, leading: 9, bottom: 3.5, trailing: 9))
			.tip(one.path)
		}
	}
}

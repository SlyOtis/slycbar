import AppKit
import SwiftUI

final class Model: ObservableObject {
	@Published var root = "" {
		didSet {
			lay(false)
			if !stepping, oldValue != root, !oldValue.isEmpty {
				turned(oldValue)
			}
		}
	}
	var stepping = false
	var turned: (String) -> Void = { _ in }
	var back: () -> Void = {}
	var forward: () -> Void = {}
	@Published var hidden: Set<String> = []
	@Published var earlier = false
	@Published var later = false

	func label(_ path: String) -> String {
		path == NSHomeDirectory() ? "~" : path == "/" ? "/" : (path as NSString).lastPathComponent
	}
	@Published var roots: [String] = UserDefaults.standard.stringArray(forKey: "roots") ?? []

	@Published var icons: [String: NSImage] = [:]
	var sought: Set<String> = []

	func icon(_ folder: String) -> NSImage? {
		if let known = icons[folder] {
			return known
		}
		guard !sought.contains(folder) else { return nil }
		sought.insert(folder)
		DispatchQueue.global().async {
			let fm = FileManager.default
			let skip: Set<String> = ["node_modules", "target", "Pods", "vendor", "DerivedData"]
			var level = [folder]
			var found: String?
			var seen = 0
			for _ in 0..<5 where found == nil && !level.isEmpty {
				var next: [String] = []
				for dir in level where found == nil {
					for name in ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted() {
						seen += 1
						let path = dir + "/" + name
						if name == ".favicon" || name == "favicon.svg" {
							found = path
							break
						}
						var isDir: ObjCBool = false
						if !name.hasPrefix("."), !skip.contains(name), fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
							next.append(path)
						}
					}
					if seen > 20000 { break }
				}
				level = seen > 20000 ? [] : next
			}
			guard let found, let image = NSImage(contentsOfFile: found) else { return }
			DispatchQueue.main.async { self.icons[folder] = image }
		}
		return nil
	}

	func adopt(_ path: String) {
		if !roots.contains(path) {
			roots.append(path)
		}
		root = path
		UserDefaults.standard.set(roots, forKey: "roots")
	}

	func drop(_ path: String) {
		roots.removeAll { $0 == path }
		UserDefaults.standard.set(roots, forKey: "roots")
	}
	@Published var file = "" {
		didSet {
			if file != oldValue, !file.isEmpty {
				selected = file
			}
		}
	}
	@Published var selected = ""
	var treed = false
	var lifted = ""
	@Published var beside = ""
	var side: (String) -> Void = { _ in }
	var unside: () -> Void = {}
	var renew: (String) -> Void = { _ in }
	var reset: (String) -> Void = { _ in }
	@Published var open: Set<String> = [] {
		didSet { lay(true) }
	}
	var kids: [String: [(String, Bool)]] = [:] {
		didSet {
			if !merging {
				lay(false)
			}
		}
	}
	@Published var tree: [Node] = []
	var laying = 0
	var merging = false
	@Published var dirty: Set<String> = []
	@Published var ignored: Set<String> = []
	@Published var marks: [String: String] = [:] {
		didSet {
			shaded = Set(marks.keys.flatMap { key in
				var at = key
				var above: [String] = []
				while let cut = at.lastIndex(of: "/") {
					at = String(at[..<cut])
					above.append(at)
				}
				return above
			})
		}
	}
	var shaded: Set<String> = []
	@Published var diff = false
	@Published var sides = false
	@Published var boardOpen = false
	@Published var seen = false
	@Published var filter: Set<String> = []
	@Published var kinds: Set<String> = []
	@Published var projects: Set<String> = []
	@Published var filtering = false
	@Published var needle = ""
	@Published var scope = ""
	@Published var graph = false
	@Published var drawing = false
	@Published var whole = false
	@Published var bare = false
	@Published var full = false
	var fill: () -> Void = {}
	@Published var atlas = ""
	@Published var inspected = ""
	@Published var graphed = ""
	@Published var graphScope = ""
	@Published var graphLens = "layers"
	@Published var graphAim = ""
	@Published var indexed = 0 {
		didSet { probe() }
	}
	@Published var indexing: Set<String> = []
	var tried: Set<String> = []
	struct Dot: Equatable {
		var state: String
		var at: Date?
	}
	@Published var dots: [String: Dot] = [:]
	var probing = false
	var reprobe = false
	@Published var set: [String: Any] = [:]
	@Published var looking = ""
	@Published var vectoring = ""
	var store: (String, String) -> Void = { _, _ in }
	var embed: () -> Void = {}
	let live = Live()
	let inspector = Inspector()
	var stream: () -> Void = {}
	let depot = Depot()
	var openGit: () -> Void = {}
	var choose: () -> Void = {}
	var changed: () -> Void = {}

	func prompt(_ title: String, _ value: String) -> String? {
		let alert = NSAlert()
		alert.messageText = title
		alert.addButton(withTitle: "OK")
		alert.addButton(withTitle: "Cancel")
		let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
		field.stringValue = value
		alert.accessoryView = field
		alert.window.initialFirstResponder = field
		guard alert.runModal() == .alertFirstButtonReturn else { return nil }
		let name = field.stringValue.trimmingCharacters(in: .whitespaces)
		return name.isEmpty || name.contains("/") ? nil : name
	}

	func enter(_ path: String) {
		roots.removeAll { $0 == root }
		ask(path)
	}

	func make(_ folder: String, _ dir: Bool) {
		guard let name = prompt(dir ? "New folder in " + (folder as NSString).lastPathComponent : "New file in " + (folder as NSString).lastPathComponent, "") else { return }
		let path = folder + "/" + name
		guard !FileManager.default.fileExists(atPath: path) else {
			status = name + " already exists"
			return
		}
		if dir {
			try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
		} else {
			FileManager.default.createFile(atPath: path, contents: nil)
		}
		open.insert(folder)
		changed()
		if !dir {
			ask(path)
		}
	}

	func rename(_ path: String) {
		guard let name = prompt("Rename " + (path as NSString).lastPathComponent, (path as NSString).lastPathComponent) else { return }
		let next = (path as NSString).deletingLastPathComponent + "/" + name
		guard !FileManager.default.fileExists(atPath: next) else {
			status = name + " already exists"
			return
		}
		do {
			try FileManager.default.moveItem(atPath: path, toPath: next)
		} catch {
			status = "not renamed: " + error.localizedDescription
			return
		}
		changed()
		if file == path {
			ask(next)
		}
	}

	func duplicate(_ path: String, _ folder: String? = nil, moving: Bool = false) {
		let name = (path as NSString).lastPathComponent
		let ext = (name as NSString).pathExtension
		let stem = (name as NSString).deletingPathExtension
		let into = folder ?? (path as NSString).deletingLastPathComponent
		var next = into + "/" + name
		if moving {
			guard into != (path as NSString).deletingLastPathComponent else { return }
			guard !FileManager.default.fileExists(atPath: next) else {
				status = name + " already exists in " + (into as NSString).lastPathComponent
				return
			}
		}
		var n = 1
		while FileManager.default.fileExists(atPath: next) {
			next = into + "/" + stem + (n == 1 ? " copy" : " copy \(n)") + (ext.isEmpty ? "" : "." + ext)
			n += 1
		}
		do {
			if moving {
				try FileManager.default.moveItem(atPath: path, toPath: next)
			} else {
				try FileManager.default.copyItem(atPath: path, toPath: next)
			}
		} catch {
			status = (moving ? "not moved: " : "not copied: ") + error.localizedDescription
			return
		}
		open.insert(into)
		changed()
		if moving, file == path {
			ask(next)
		}
	}

	func clip(_ path: String, _ cutting: Bool) {
		NSPasteboard.general.clearContents()
		NSPasteboard.general.writeObjects([URL(fileURLWithPath: path) as NSURL])
		lifted = cutting ? path : ""
		status = (cutting ? "cut " : "copied ") + (path as NSString).lastPathComponent
	}

	func paste(_ folder: String) {
		let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
		guard !urls.isEmpty else {
			status = "nothing to paste"
			return
		}
		for url in urls {
			duplicate(url.path, folder, moving: url.path == lifted)
		}
		lifted = ""
	}

	func relocate(_ path: String) {
		let panel = NSOpenPanel()
		panel.canChooseFiles = false
		panel.canChooseDirectories = true
		panel.canCreateDirectories = true
		panel.prompt = "Move"
		panel.message = "Move " + (path as NSString).lastPathComponent + " to"
		panel.directoryURL = URL(fileURLWithPath: (path as NSString).deletingLastPathComponent)
		guard panel.runModal() == .OK, let chosen = panel.url else { return }
		duplicate(path, chosen.path, moving: true)
	}

	func discard(_ path: String) {
		let name = (path as NSString).lastPathComponent
		if depot.ask("reset " + name) {
			reset(path)
		} else {
			status = "click Reset again to discard the uncommitted changes of " + name
		}
	}

	func remove(_ path: String) {
		let name = (path as NSString).lastPathComponent
		var folder: ObjCBool = false
		let dir = FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue
		let alert = NSAlert()
		alert.messageText = "Delete " + name + "?"
		alert.informativeText = dir ? name + " is a folder, it goes with everything in it." : name + " is deleted from the disk."
		alert.addButton(withTitle: "Move to Trash")
		alert.addButton(withTitle: "Delete")
		alert.addButton(withTitle: "Cancel")
		alert.buttons[1].hasDestructiveAction = true
		switch alert.runModal() {
		case .alertFirstButtonReturn:
			trash(path)
		case .alertSecondButtonReturn:
			DispatchQueue.global().async {
				let failed = (try? FileManager.default.removeItem(atPath: path)) == nil
				DispatchQueue.main.async {
					self.status = failed ? "not deleted: " + name : name + " deleted"
					self.changed()
				}
			}
		default:
			break
		}
	}

	func trash(_ path: String) {
		do {
			try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
			status = (path as NSString).lastPathComponent + " moved to the Trash"
		} catch {
			status = "not moved: " + error.localizedDescription
		}
		changed()
	}
	var warp: () -> Void = {}
	let replaying = Replay()

	func replay() {
		replaying.changes(file.isEmpty ? root : file) { self.status = $0 }
	}
	@Published var tracked = false
	@Published var incoming: Int?
	@Published var status = "" {
		didSet {
			incoming = nil
			shown += 1
			let mine = shown
			guard !status.isEmpty else { return }
			DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
				if mine == self.shown {
					self.status = ""
				}
			}
		}
	}
	var shown = 0
	@Published var running = ""
	@Published var server = ""
	@Published var preview = false
	@Published var media = ""
	@Published var sheeted = false
	@Published var twinned = false
	@Published var noting = false
	@Published var mode = "both"
	@Published var pane = ""
	var ask: (String) -> Void = { _ in }
	var up: () -> Void = {}
	var flip: () -> Void = {}
	var flipSides: () -> Void = {}
	var show: (String) -> Void = { _ in }
	@Published var width = UserDefaults.standard.double(forKey: "width") == 0 ? 214 : UserDefaults.standard.double(forKey: "width")
	@Published var over = false
	@Published var scale = UserDefaults.standard.double(forKey: "scale") == 0 ? 1.1 : UserDefaults.standard.double(forKey: "scale")
	@Published var zoomed = UserDefaults.standard.double(forKey: "zoom") == 0 ? 1.2 : UserDefaults.standard.double(forKey: "zoom")
	@Published var palette = ""
	@Published var pointed = ""
	@Published var query = "" { didSet { search() } }
	@Published var results: [String] = []
	@Published var hits: [Hit] = []
	@Published var busy = false
	var actions: [Hit] = []
	var count: Int { palette == "search" ? hits.count : results.count }
	@Published var at = 0
	let tick = Tick()
	let pulse = Pulse()
	let sight = Sight()
	var format: () -> Void = {}
	@Published var high = UserDefaults.standard.double(forKey: "high")
	@Published var span = UserDefaults.standard.double(forKey: "span")
	@Published var scoped: [String] = []
	@Published var lofty = 300.0
	var grown = 160.0
	@Published var fitted = 160.0
	var resting = true

	func fit(_ tall: Double) {
		grown = tall
		if resting {
			fitted = tall
		}
	}
	var dragged = 0.0
	var comment: (String) -> Void = { _ in }
	var order: (String) -> Void = { _ in }
	var audit: (Agent) -> Void = { _ in }
	struct Talk {
		let agent: Agent?
		let title: String
		let detail: String
		let text: String
		var lines: [String]
	}

	@Published var talk: Talk?
	@Published var reply = ""
	@Published var kitOpen = false
	@Published var peeked = ""
	@Published var tucked = false
	@Published var outline = false
	var converse: (Agent?, String, String, String) -> Void = { _, _, _, _ in }
	var aim: (String, String) -> Void = { _, _ in }
	@Published var waiting: [Waiting] = []
	@Published var folded = false
	var reopen: (String) -> Void = { _ in }
	var rereview: (String) -> Void = { _ in }
	var judgeAll: (String, String) -> Void = { _, _ in }
	@Published var splits: [String: Double] = [:]
	var openKit: () -> Void = {}
	@Published var memoryOpen = false
	let recall = Recall()
	var openMemory: () -> Void = {}
	@Published var drafted = 0
	@Published var doubted = Insight.Doubt()
	let chronicle = Chronicle()
	var openChangelog: () -> Void = {}
	var stepLine: (Bool) -> Void = { _ in }
	var addLine: () -> Void = {}
	var judgeLine: (String) -> Void = { _ in }
	let studio = Studio()
	var openDesign: () -> Void = {}
	var stepDesign: (Bool) -> Void = { _ in }
	var judgeDesign: (String) -> Void = { _ in }
	var urlDesign: () -> Void = {}
	var askDesign: () -> Void = {}
	var askProject: () -> Void = {}
	@Published var standing = Standing()
	@Published var worktrees: [Worktree] = []
	var untree: ([String]) -> Void = { _ in }
	var tidy: () -> Void = {}
	var gate: (String, String, String, Bool) -> Void = { _, _, _, _ in }
	var allow: (String, Bool) -> Void = { _, _ in }
	var unrule: (Int) -> Void = { _ in }
	@Published var loops = Loops()
	var turnLoop: (Bool) -> Void = { _ in }
	var holdLoop: (String, String, Bool) -> Void = { _, _, _ in }
	var readLoop: (String, String, @escaping (String) -> Void) -> Void = { _, _, _ in }
	var putLoop: (String, String, String) -> Void = { _, _, _ in }
	var acceptLoop: (String, String) -> Void = { _, _ in }
	var openProject: () -> Void = {}
	let grove = Grove()
	@Published var layers = true
	let lookout = Lookout()
	let remote = Remote()
	@Published var pulled: [Pull] = []
	@Published var pull: Pull?
	var commentPull: () -> Void = {}
	var judgePull: (String) -> Void = { _ in }
	var askPull: () -> Void = {}
	var pullLine: (String) -> Void = { _ in }
	var openRemote: () -> Void = {}
	var beneath = ""
	@Published var screen = "" {
		didSet {
			guard screen.isEmpty, !beneath.isEmpty else { return }
			if !boardOpen, !kitOpen, !memoryOpen {
				boardOpen = beneath == "board"
				kitOpen = beneath == "kit"
				memoryOpen = beneath == "memory"
			}
			beneath = ""
		}
	}
	@Published var unseen: [String: Int] = [:]
	@Published var canvas = ""
	let lectern = Lectern()
	var openScout: () -> Void = {}
	let insight = Insight()
	var openInsight: () -> Void = {}
	var stepScout: (Int, Int) -> Void = { _, _ in }
	var judgeScout: (String) -> Void = { _ in }

	func tell() {
		let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
		guard let agent = talk?.agent, !text.isEmpty else { return }
		reply = ""
		answer(agent, text)
	}

	func board() {
		boardOpen.toggle()
		if boardOpen {
			kitOpen = false
			memoryOpen = false
			screen = ""
			inspected = ""
			graphed = ""
			stream()
		}
	}

	func seek() {
		scope = boardOpen ? "board" : memoryOpen ? "memory" : screen
		palette = "search"
		query = scope == "board" ? needle : scope == "memory" ? recall.query : scope == "scout" ? lookout.query : scope == "settings" ? looking : grove.query
	}

	func passes(_ card: Card) -> Bool {
		guard filter.isEmpty || filter.contains(card.domain) else { return false }
		guard kinds.isEmpty || kinds.contains(card.kind) else { return false }
		guard projects.isEmpty || projects.contains(card.repo) else { return false }
		let words = needle.lowercased().split(separator: " ")
		guard !words.isEmpty else { return true }
		let hay = ["#" + card.number, card.title, card.kind, card.domain, card.status, card.tree, card.session, (card.repo as NSString).lastPathComponent].joined(separator: " ").lowercased()
		return words.allSatisfy { hay.contains($0) }
	}

	var repo: String {
		live.repos.first { root == $0 || root.hasPrefix($0 + "/") } ?? live.repos.first ?? ""
	}

	func chat() {
		let on = hidden.contains("chat")
		if on { hidden.remove("chat") } else { hidden.insert("chat") }
		store("chat", on ? "true" : "false")
		stream()
	}

	func lower(_ on: Bool, _ drawn: Bool = false) {
		if hidden.contains("chat") {
			hidden.remove("chat")
			store("chat", "true")
		}
		graph = on
		drawing = drawn
		whole = false
		store("graph", on ? "true" : "false")
		store("drawing", drawn ? "true" : "false")
		stream()
	}

	func chart(_ path: String) {
		graph(path)
	}

	func home(_ path: String) -> String {
		if let held = (roots + [root]).filter({ !$0.isEmpty && (path == $0 || path.hasPrefix($0 + "/")) }).max(by: { $0.count < $1.count }) {
			return held
		}
		var folder: ObjCBool = false
		return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue ? path : (path as NSString).deletingLastPathComponent
	}

	func graph(_ path: String) {
		boardOpen = false
		kitOpen = false
		memoryOpen = false
		screen = ""
		inspected = ""
		guard graphed != path else {
			graphed = ""
			return
		}
		graphScope = home(path) == path ? "repo" : "box " + path
		if graphLens == "orbit" {
			graphLens = "layers"
		}
		graphed = path
	}

	func building(_ path: String) -> String? {
		indexing.contains("*") ? "*" : indexing.first { path == $0 || path.hasPrefix($0 + "/") }
	}

	func indexNow(_ path: String) {
		reindex(path)
	}

	func reindex(_ path: String, _ args: [String] = ["index"], once: Bool = false) {
		var folder: ObjCBool = false
		let every = path == "*"
		let dir = every ? "" : FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue ? path : (path as NSString).deletingLastPathComponent
		let cli = NSHomeDirectory() + "/.local/bin/slyed"
		DispatchQueue.global().async {
			let top = every ? "*" : projectRoot(dir)
			DispatchQueue.main.async {
				let name = every ? "every project" : self.label(top)
				if once {
					guard !self.tried.contains(top) else { return }
					self.tried.insert(top)
				}
				guard every ? self.indexing.isEmpty : self.building(top) == nil else {
					if !once {
						self.status = name + " is being indexed already"
					}
					return
				}
				self.indexing.insert(top)
				Indexing.shared.wake()
				DispatchQueue.global().async {
					let ran = slyedapp.call(cli, args, dir: every ? nil : dir)
					let out = String(decoding: ran.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
					let err = String(decoding: ran.err, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
					let said = String((ran.code == 0 || err.isEmpty ? out : err).split(separator: "\n").last ?? "")
					DispatchQueue.main.async {
						self.indexing.remove(top)
						self.status = said.isEmpty ? "slybar " + args.joined(separator: " ") + " failed in " + (every ? "every project" : dir) : said
						self.indexed += 1
					}
				}
			}
		}
	}

	func probe() {
		let root = self.root
		guard !root.isEmpty else {
			dots = [:]
			return
		}
		guard !probing else {
			reprobe = true
			return
		}
		probing = true
		let cli = NSHomeDirectory() + "/.local/bin/slyed"
		DispatchQueue.global(qos: .utility).async {
			let top = projectRoot(root)
			let ran = slyedapp.call(cli, ["index", "files", root, "--json"], dir: root)
			let rows = (try? JSONSerialization.jsonObject(with: ran.out)) as? [[String: Any]] ?? String(decoding: ran.out, as: UTF8.self).split(separator: "\n").compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] }
			let plain = ISO8601DateFormatter()
			let fine = ISO8601DateFormatter()
			fine.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
			let rank = ["missing": 3, "stale": 2, "indexed": 1]
			var found: [String: Dot] = [:]
			for row in ran.code == 0 ? rows : [] {
				guard let given = row["path"] as? String, let state = row["state"] as? String, let weight = rank[state] else { continue }
				let path = given.hasPrefix("/") ? given : top + "/" + given
				guard path.hasPrefix(root + "/") else { continue }
				let stamp = row["at"] as? String ?? ""
				let at = plain.date(from: stamp) ?? fine.date(from: stamp) ?? (row["at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
				found[path] = Dot(state: state, at: at)
				var up = (path as NSString).deletingLastPathComponent
				while up.hasPrefix(root + "/") {
					let have = rank[found[up]?.state ?? ""] ?? 0
					if weight > have {
						found[up] = Dot(state: state, at: at)
					} else if weight == have, let at, at < found[up]?.at ?? .distantFuture {
						found[up]?.at = at
					}
					up = (up as NSString).deletingLastPathComponent
				}
			}
			DispatchQueue.main.async {
				self.probing = false
				if root == self.root {
					self.dots = found
				}
				if self.reprobe || root != self.root {
					self.reprobe = false
					self.probe()
				}
			}
		}
	}

	func inspect(_ path: String) {
		boardOpen = false
		kitOpen = false
		memoryOpen = false
		screen = ""
		graphed = ""
		inspected = inspected == path ? "" : path
	}

	func aim(_ root: String, _ relative: String, _ symbol: Int) {
		boardOpen = false
		kitOpen = false
		memoryOpen = false
		screen = ""
		inspected = ""
		graphAim = root + "\t" + relative + "\t\(symbol)\t\(Date().timeIntervalSince1970)"
		graphScope = "repo"
		graphLens = "orbit"
		graphed = root
	}
	@Published var asking: Agent?
	var answer: (Agent, String) -> Void = { _, _ in }
	@Published var counts: [String: (Int, Int)] = [:]
	var review: (String, String) -> Void = { _, _ in }
	var get: (String, String, Int) -> [String] = { _, _, _ in [] }
	var getSymbols: (String, String, Int) -> [[String]] = { _, _, _ in [] }
	var recent: [String] = []
	var top = ""
	var base: String { top.isEmpty ? root : top }
	var line: (Int) -> Void = { _ in }
	var done: () -> Void = {}
	var jump: (String, Int?) -> Void = { _, _ in }
	@Published var proposal = ""
	@Published var claude = false
	var decide: (Bool) -> Void = { _ in }
	var asked = 0
	@Published var plan = ""
	@Published var heading = ""
	@Published var steps: [Step] = []
	@Published var step = -1
	@Published var hunks: [Hunk] = []
	@Published var hunk = -1
	@Published var questions: [Question] = []

	var unanswered: [Question] {
		questions.filter { $0.status != "answered" || set["hide.answered"] as? Bool == false }
	}

	func origin(_ asked: Question) -> String {
		guard asked.kind == "session" else { return "#" + asked.task }
		return tick.agents.first { $0.sid == asked.task }?.name ?? "session " + asked.task.prefix(8)
	}
	@Published var question = -1
	@Published var questionsOpen = false
	var openQuestions: () -> Void = {}
	var loadQuestions: () -> Void = {}
	var respond: (Int, String) -> Void = { _, _ in }
	@Published var settled = false
	@Published var askers: [(root: String, open: Int, todos: Int)] = []
	@Published var items = ""
	var drafts: [String: String] = [:]
	@Published var flash = 0
	var flashed = ""
	var erase: (Int) -> Void = { _ in }
	@Published var inquiry = ""
	var verify: (Int) -> Void = { _ in }

	var listed: [Question] {
		questions.filter { $0.status != "deleted" && ($0.status == "pending") != settled && (items.isEmpty || (items == "todo") == $0.todo) }
	}

	func named(_ session: String) -> String {
		tick.agents.first { $0.sid == session || $0.name == session }?.name ?? String(session.prefix(8))
	}

	@Published var region = ""
	@Published var comparing = ""
	@Published var remarks: [Note] = []
	@Published var phase = ""
	@Published var round = 1
	@Published var folder = ""
	@Published var deep = UserDefaults.standard.double(forKey: "deep")
	var depth = 0.0
	var visit: (Int) -> Void = { _ in }
	var judge: (Int, String) -> Void = { _, _ in }
	var walk: (Bool) -> Void = { _ in }
	var resume: () -> Void = {}
	var leave: () -> Void = {}

	@Published var view = "sides"
	var look: (String) -> Void = { _ in }
	var magnify: (Double) -> Void = { _ in }
	var enlarge: (Double) -> Void = { _ in }
	var remark: () -> Void = {}
	var inquire: (String) -> Void = { _ in }
	var unmark: () -> Void = {}

	var decided: Int { hunks.filter { $0.on && $0.status != "pending" }.count + questions.filter { $0.status != "pending" }.count }
	var aimed: Int { hunks.filter { $0.on }.count + questions.count }
	var reviewing: Bool { !plan.isEmpty && hunk >= 0 && hunk < hunks.count }
	var questioning: Bool { questionsOpen && items != "draft" && !plan.isEmpty && question >= 0 && question < questions.count }
	static let dialogs = ["project"]
	var dialog: Bool { Model.dialogs.contains(screen) }
	var paged: Bool { !screen.isEmpty && !dialog }

	func follow(_ url: URL) -> OpenURLAction.Result {
		let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
		guard url.scheme == "slyed", let path = items.first(where: { $0.name == "path" })?.value else { return .systemAction }
		jump(path, items.first(where: { $0.name == "line" })?.value.flatMap { Int($0) })
		return .handled
	}

	func trail() -> [String] {
		var list = [root]
		let home = NSHomeDirectory()
		var at = root
		while at.count > 1, at != home {
			at = (at as NSString).deletingLastPathComponent
			list.insert(at, at: 0)
		}
		return list
	}

	func climb(_ path: String) {
		roots.removeAll { $0 == root }
		open.insert(root)
		ask(path)
	}

	func above() -> [String] {
		var list: [String] = []
		var at = root
		while at.count > 1 {
			at = (at as NSString).deletingLastPathComponent
			list.append(at)
		}
		return list
	}

	func hint(_ agent: Agent, _ path: String) -> String {
		agent.name + " " + (agent.acts[path] ?? "") + " " + short(path)
	}

	func end(_ agent: Agent) {
		kill(pid_t(agent.id), SIGTERM)
		status = "closed " + agent.name
	}

	func hide(_ agent: Agent) {
		tick.aside.insert(agent.sid)
	}

	func short(_ path: String) -> String {
		(path as NSString).abbreviatingWithTildeInPath
	}

	func relative(_ path: String) -> String {
		let base = self.base
		return path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : path
	}

	func search() {
		let q = query.lowercased()
		at = 0
		if palette == "line" || palette == "comment" || palette == "answer" || palette == "order" || palette == "github" {
			results = []
			return
		}
		if palette == "search", scope == "board" {
			needle = query
			hits = []
			busy = false
			return
		}
		if palette == "search", ["memory", "scout", "git", "settings"].contains(scope) {
			if scope == "memory" {
				recall.query = query
				recall.seek()
			} else if scope == "scout" {
				lookout.query = query
				lookout.seek()
			} else if scope == "settings" {
				looking = query
			} else {
				grove.query = query
			}
			hits = []
			busy = false
			return
		}
		if palette == "search" {
			asked += 1
			let mine = asked
			let base = self.base
			let text = query
			let q = text.lowercased()
			let commands = actions.filter { q.isEmpty || $0.title.lowercased().contains(q) }
			hits = Array(commands.prefix(q.isEmpty ? 12 : 5))
			guard text.count > 1 else {
				busy = false
				return
			}
			busy = true
			let get = self.get
			let getSymbols = self.getSymbols
			let jump = self.jump
			let short = self.short
			DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
				guard mine == self.asked else { return }
				var found: [Hit] = []
				for path in get(base, q, 5) {
					found.append(Hit(id: "file " + path, section: "Files", icon: "doc", title: (path as NSString).lastPathComponent, detail: short((path as NSString).deletingLastPathComponent), hint: "") { jump(path, nil) })
				}
				for row in getSymbols(base, q, 6) where row.count == 4 {
					found.append(Hit(id: "symbol " + row[2] + ":" + row[3] + " " + row[0], section: "Symbols", icon: "curlybraces", title: row[0], detail: (row[2] as NSString).lastPathComponent + ":" + row[3], hint: row[1]) { jump(row[2], Int(row[3])) })
				}
				let out = call("/usr/bin/env", ["rg", "--line-number", "--no-heading", "--color", "never", "--smart-case", "--max-count", "3", "--max-columns", "160", "--max-filesize", "1M", "--fixed-strings", "--", text, base]).out
				for line in String(decoding: out, as: UTF8.self).split(separator: "\n").prefix(8) {
					let parts = line.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
					guard parts.count == 3, let number = Int(parts[1]) else { continue }
					let path = String(parts[0])
					found.append(Hit(id: "text " + line, section: "In files", icon: "text.magnifyingglass", title: parts[2].trimmingCharacters(in: .whitespaces), detail: (path as NSString).lastPathComponent + ":" + parts[1], hint: "") { jump(path, number) })
				}
				if text.count > 2 {
					let mac = String(decoding: call("/usr/bin/mdfind", ["-name", text, "-onlyin", NSHomeDirectory()]).out, as: UTF8.self).split(separator: "\n")
					for line in mac.filter({ !$0.contains("/Library/") && !$0.contains("/node_modules/") && !$0.contains("/.") }).prefix(6) {
						let path = String(line)
						guard !found.contains(where: { $0.id == "file " + path }) else { continue }
						found.append(Hit(id: "mac " + path, section: "On this Mac", icon: "externaldrive", title: (path as NSString).lastPathComponent, detail: short((path as NSString).deletingLastPathComponent), hint: "") { jump(path, nil) })
					}
				}
				DispatchQueue.main.async {
					if mine == self.asked {
						self.hits = Array(commands.prefix(5)) + found
						self.busy = false
					}
				}
			}
			return
		}
		if palette == "files" && (query.hasPrefix("/") || query.hasPrefix("~")) {
			let full = (query as NSString).expandingTildeInPath
			let dir = query.hasSuffix("/") ? full : (full as NSString).deletingLastPathComponent
			let start = query.hasSuffix("/") ? "" : (full as NSString).lastPathComponent.lowercased()
			let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { start.isEmpty || $0.lowercased().hasPrefix(start) }.sorted().prefix(14)
			results = names.map { name in
				let path = (dir as NSString).appendingPathComponent(name)
				var isDir: ObjCBool = false
				FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
				return isDir.boolValue ? path + "/" : path
			}
			return
		}
		if palette != "recent" {
			asked += 1
			let mine = asked
			let get = self.get
			let base = self.base
			DispatchQueue.global(qos: .userInitiated).async {
				let found = get(base, q, 14)
				DispatchQueue.main.async {
					if mine == self.asked, self.palette == "files" {
						self.results = found
					}
				}
			}
			return
		}
		let from = recent
		if q.isEmpty {
			results = Array(from.prefix(14))
			return
		}
		var hits: [(Int, String)] = []
		for path in from {
			let name = (path as NSString).lastPathComponent.lowercased()
			if let found = name.range(of: q) {
				hits.append((name.distance(from: name.startIndex, to: found.lowerBound) * 10 + name.count, path))
				continue
			}
			var rest = Substring(q)
			for ch in path.lowercased() where ch == rest.first {
				rest = rest.dropFirst()
				if rest.isEmpty { break }
			}
			if rest.isEmpty {
				hits.append((10000 + path.count, path))
			}
		}
		hits.sort { $0.0 < $1.0 }
		results = hits.prefix(14).map { $0.1 }
	}

	func close() {
		palette = ""
		scope = ""
		query = ""
		done()
	}

	func pick() {
		if palette == "search" {
			guard scope != "board" else {
				close()
				return
			}
			guard at < hits.count else { return }
			let hit = hits[at]
			close()
			hit.run()
			return
		}
		if palette == "answer" {
			let text = query
			let agent = asking
			close()
			if let agent, !text.trimmingCharacters(in: .whitespaces).isEmpty {
				answer(agent, text)
			}
			return
		}
		if palette == "github" {
			let text = query
			close()
			if !text.trimmingCharacters(in: .whitespaces).isEmpty {
				pullLine(text)
			}
			return
		}
		if palette == "comment" {
			let text = query
			close()
			if !text.trimmingCharacters(in: .whitespaces).isEmpty {
				comment(text)
			}
			return
		}
		if palette == "order" {
			let text = query
			close()
			if !text.trimmingCharacters(in: .whitespaces).isEmpty {
				order(text)
			}
			return
		}
		if palette == "line" {
			let number = Int(query.trimmingCharacters(in: .whitespaces))
			close()
			if let number {
				line(number)
			}
			return
		}
		guard at < results.count else { return }
		let parts = results[at].components(separatedBy: "\t")
		if parts[0].hasSuffix("/") {
			ask(String(parts[0].dropLast()))
			query = (parts[0] as NSString).abbreviatingWithTildeInPath + "/"
			return
		}
		close()
		jump(parts[0], parts.count > 1 ? Int(parts[1]) : nil)
	}

	static func list(_ dir: String) -> [(String, Bool)] {
		let urls = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: [.isDirectoryKey])) ?? []
		var found: [(String, Bool)] = []
		for url in urls where url.lastPathComponent != ".git" && url.lastPathComponent != ".DS_Store" {
			let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
			found.append((url.path, values?.isDirectory ?? false))
		}
		found.sort { (a: (String, Bool), b: (String, Bool)) -> Bool in
			a.1 != b.1 ? a.1 : a.0.localizedStandardCompare(b.0) == .orderedAscending
		}
		return found
	}

	static func rows(_ dir: String, _ depth: Int, _ open: Set<String>, _ known: inout [String: [(String, Bool)]], _ reading: Bool) -> [Node]? {
		let items: [(String, Bool)]
		if let held = known[dir] {
			items = held
		} else if reading {
			items = list(dir)
			known[dir] = items
		} else {
			return nil
		}
		var out: [Node] = []
		for (path, isDir) in items {
			out.append(Node(path: path, depth: depth, dir: isDir))
			if isDir, open.contains(path) {
				guard let inner = rows(path, depth + 1, open, &known, reading) else { return nil }
				out += inner
			}
		}
		return out
	}

	func lay(_ slide: Bool) {
		laying += 1
		let mine = laying
		let root = self.root
		let open = self.open
		var known = kids
		guard !root.isEmpty else {
			tree = []
			return
		}
		if let found = Model.rows(root, 0, open, &known, false) {
			tree = found
			return
		}
		DispatchQueue.global(qos: .userInitiated).async {
			var held = known
			let found = Model.rows(root, 0, open, &held, true) ?? []
			DispatchQueue.main.async {
				guard mine == self.laying else { return }
				self.merging = true
				self.kids = held
				self.merging = false
				if slide {
					withAnimation(.easeOut(duration: 0.18)) { self.tree = found }
				} else {
					self.tree = found
				}
			}
		}
	}

	func under(_ path: String, _ list: Set<String>) -> Bool {
		var at = path
		while !at.isEmpty {
			if list.contains(at) {
				return true
			}
			guard let cut = at.lastIndex(of: "/") else { return false }
			at = String(at[..<cut])
		}
		return false
	}

	func mark(_ path: String, _ dir: Bool) -> String {
		if let own = marks[path] {
			return own
		}
		var at = path
		while let cut = at.lastIndex(of: "/") {
			at = String(at[..<cut])
			if marks[at] == "?" {
				return "?"
			}
		}
		return dir && shaded.contains(path) ? "·" : ""
	}
}

import AppKit
import Combine
import SwiftUI

final class InspectorPanel: NSPanel {
	override var canBecomeKey: Bool { true }
}

final class Veil: NSPanel {
	override var canBecomeKey: Bool { true }
}

final class Inspector: ObservableObject {
	struct Sent: Identifiable {
		let id = UUID()
		var at: Date
		var note: String
		var app: String
		var bundle: String
		var rect: CGRect?
		var state: String
		var summary: String
	}

	static let key = "inspectorProjects"

	@Published var found: Reader.Found? { didSet { outline() } }
	@Published var region: CGRect?
	@Published var shot = ""
	@Published var note = ""
	@Published var project = "" { didSet { if project != oldValue { refresh() } } }
	@Published var pointing = false
	@Published var sent: [Sent] = [] { didSet { outline() } }
	@Published var tab = "tasks"
	@Published var tasks: [[String: String]] = []
	@Published var granted = true
	@Published var status = ""
	weak var model: Model?
	var carry: (String, String, [String], @escaping (Int32, [String]) -> Void) -> Bool = { _, _, _, _ in false }
	var load: (String, @escaping ([[String: String]]?) -> Void) -> Void = { _, _ in }
	var target: (String, [String], @escaping (Int32, String) -> Void) -> Void = { _, _, done in done(1, "the target was not recorded") }
	let voice = Voice()
	var heard: AnyCancellable?
	var closing: NSObjectProtocol?
	var marks: NSPanel?
	var panel: InspectorPanel?
	var veils: [Veil] = []
	var hover: Reader.Found?
	var drag: CGRect?
	var moved = Date.distantPast

	var projects: [String] {
		guard let model else { return [] }
		return model.roots + (model.root.isEmpty || model.roots.contains(model.root) ? [] : [model.root])
	}

	func toggle() {
		if pointing {
			cancel()
		} else if panel?.isVisible == true {
			close()
		} else {
			open()
		}
	}

	func open() {
		guard let model else { return }
		granted = Reader.trusted(prompt: true)
		if project.isEmpty {
			project = model.root
		}
		voice.address = { [weak self] in self?.model?.set["ollama.address"] as? String ?? "" }
		heard = heard ?? voice.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.objectWillChange.send() } }
		refresh()
		if panel == nil {
			panel = make(model)
		}
		show()
	}

	func close() {
		panel?.orderOut(nil)
		dismissed()
	}

	func dismissed() {
		unoutline()
		if voice.recording {
			dictate()
		}
	}

	func show() {
		guard let panel else { return }
		panel.makeKeyAndOrderFront(nil)
		panel.orderFrontRegardless()
		outline()
	}

	func make(_ model: Model) -> InspectorPanel {
		let size = NSSize(width: 360, height: 560)
		let place = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
		let panel = InspectorPanel(contentRect: NSRect(x: place.maxX - size.width - 16, y: place.maxY - size.height - 16, width: size.width, height: size.height), styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
		panel.title = "Desktop Inspector"
		panel.isReleasedWhenClosed = false
		panel.appearance = NSAppearance(named: .darkAqua)
		panel.titlebarAppearsTransparent = true
		panel.titleVisibility = .hidden
		panel.isOpaque = false
		panel.backgroundColor = .clear
		panel.level = .floating
		panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
		panel.hidesOnDeactivate = false
		panel.isMovableByWindowBackground = true
		panel.minSize = NSSize(width: 320, height: 360)
		let shell = NSHostingView(rootView: InspectorView(inspector: self, model: model))
		shell.sizingOptions = []
		let glass = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
		glass.material = .hudWindow
		glass.blendingMode = .behindWindow
		glass.state = .active
		shell.frame = glass.bounds
		shell.autoresizingMask = [.width, .height]
		glass.addSubview(shell)
		panel.contentView = glass
		closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel, queue: .main) { [weak self] _ in self?.dismissed() }
		return panel
	}

	func point() {
		granted = Reader.trusted(prompt: false)
		guard granted else {
			status = "Accessibility is not granted to Slyed"
			return
		}
		guard !pointing else { return }
		status = ""
		pointing = true
		unoutline()
		hover = nil
		drag = nil
		panel?.orderOut(nil)
		veils = NSScreen.screens.map { screen in
			let veil = Veil(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
			veil.isReleasedWhenClosed = false
			veil.isOpaque = false
			veil.backgroundColor = NSColor.black.withAlphaComponent(0.01)
			veil.hasShadow = false
			veil.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 1)
			veil.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
			veil.ignoresMouseEvents = false
			veil.acceptsMouseMovedEvents = true
			veil.hidesOnDeactivate = false
			let view = Crosshair(inspector: self, frame: NSRect(origin: .zero, size: screen.frame.size))
			veil.contentView = view
			veil.setFrame(screen.frame, display: true)
			veil.orderFrontRegardless()
			veil.makeKey()
			veil.makeFirstResponder(view)
			return veil
		}
		NSCursor.crosshair.set()
	}

	func end() {
		pointing = false
		hover = nil
		drag = nil
		let held = veils
		veils = []
		held.forEach {
			$0.orderOut(nil)
			$0.close()
		}
	}

	func cancel() {
		end()
		show()
	}

	func redraw() {
		veils.forEach { $0.contentView?.needsDisplay = true }
	}

	func hovered(_ at: CGPoint) {
		let now = Date()
		guard now.timeIntervalSince(moved) > 0.03 else { return }
		moved = now
		hover = Reader.found(at: at)
		redraw()
	}

	func dragged(from start: CGPoint, to end: CGPoint) {
		drag = Inspector.box(start, end)
		redraw()
	}

	func released(from start: CGPoint, to end: CGPoint) {
		let box = Inspector.box(start, end)
		guard box.width >= 4 || box.height >= 4 else {
			guard let hit = Reader.found(at: end) ?? hover else { return }
			found = hit
			region = nil
			settle()
			finish(hit.frame)
			return
		}
		var window = Reader.found(at: CGPoint(x: box.midX, y: box.midY))
		window?.role = ""
		window?.title = ""
		window?.value = ""
		window?.frame = box
		found = window
		region = box
		settle()
		finish(box)
	}

	func finish(_ rect: CGRect) {
		end()
		DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
			let path = Reader.shot(rect)
			DispatchQueue.main.async {
				self.shot = path ?? ""
				if path == nil {
					self.status = "the picture was not taken"
				}
				self.show()
			}
		}
	}

	static func local(_ rect: CGRect, in window: NSWindow?) -> CGRect {
		let origin = window?.frame.origin ?? .zero
		return CGRect(x: rect.minX - origin.x, y: NSScreen.screens[0].frame.height - rect.maxY - origin.y, width: rect.width, height: rect.height)
	}

	static func tag(_ words: NSString, near box: NSRect, in bounds: NSRect, ink: NSColor) {
		let look: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .semibold), .foregroundColor: NSColor.white]
		let size = words.size(withAttributes: look)
		let tag = NSRect(x: min(max(box.minX, bounds.minX), bounds.maxX - size.width - 10), y: box.maxY + 2 + size.height + 4 <= bounds.maxY ? box.maxY + 2 : box.maxY - size.height - 6, width: size.width + 10, height: size.height + 4)
		ink.setFill()
		NSBezierPath(roundedRect: tag, xRadius: Ink.chip, yRadius: Ink.chip).fill()
		words.draw(at: NSPoint(x: tag.minX + 5, y: tag.minY + 2), withAttributes: look)
	}

	static func box(_ one: CGPoint, _ two: CGPoint) -> CGRect {
		CGRect(x: min(one.x, two.x), y: min(one.y, two.y), width: abs(one.x - two.x), height: abs(one.y - two.y))
	}

	func refresh() {
		let dir = project
		guard !dir.isEmpty else {
			tasks = []
			return
		}
		load(dir) { [weak self] rows in
			guard let self, dir == self.project else { return }
			guard let rows else {
				self.tasks = []
				self.status = "the tasks were not read"
				return
			}
			self.tasks = rows.filter { $0["status"] != "done" }
		}
	}

	func dictate() {
		if voice.recording {
			voice.stop { [weak self] text in
				guard let self, let text, !text.isEmpty else { return }
				self.note += (self.note.isEmpty || self.note.last?.isWhitespace == true ? "" : " ") + text
			}
		} else {
			voice.start()
		}
	}

	func outline() {
		guard panel?.isVisible == true, !pointing, let bundle = found?.bundle, !bundle.isEmpty, sent.contains(where: { $0.bundle == bundle && $0.rect != nil }) else {
			unoutline()
			return
		}
		let all = NSScreen.screens.map(\.frame).reduce(NSRect.null) { $0.union($1) }
		let marks = self.marks ?? NSPanel(contentRect: all, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
		if self.marks == nil {
			marks.isReleasedWhenClosed = false
			marks.isOpaque = false
			marks.backgroundColor = .clear
			marks.hasShadow = false
			marks.ignoresMouseEvents = true
			marks.hidesOnDeactivate = false
			marks.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
			marks.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
			marks.contentView = Outlines(inspector: self, frame: NSRect(origin: .zero, size: all.size))
			self.marks = marks
		}
		marks.setFrame(all, display: false)
		marks.contentView?.frame = NSRect(origin: .zero, size: all.size)
		marks.contentView?.needsDisplay = true
		marks.orderFrontRegardless()
	}

	func unoutline() {
		guard let held = marks else { return }
		marks = nil
		held.orderOut(nil)
		held.close()
	}

	func settle() {
		guard let found, let model else { return }
		let held = (UserDefaults.standard.dictionary(forKey: Inspector.key) as? [String: String]) ?? [:]
		let all = projects
		if !found.bundle.isEmpty, let known = held[found.bundle], all.contains(known) {
			project = known
			return
		}
		let names = [found.app, found.bundle.split(separator: ".").last.map(String.init) ?? "", found.bundle].filter { !$0.isEmpty }.map { $0.lowercased() }
		project = all.first { names.contains(($0 as NSString).lastPathComponent.lowercased()) } ?? model.root
	}

	func choose(_ path: String) {
		project = path
		guard let bundle = found?.bundle, !bundle.isEmpty else { return }
		var held = (UserDefaults.standard.dictionary(forKey: Inspector.key) as? [String: String]) ?? [:]
		held[bundle] = path
		UserDefaults.standard.set(held, forKey: Inspector.key)
	}

	func send() {
		let words = note.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !words.isEmpty else {
			status = "write a note first"
			return
		}
		guard !project.isEmpty else {
			status = "choose a project first"
			return
		}
		func line(_ text: String) -> String {
			text.split(whereSeparator: { $0.isNewline }).joined(separator: " ")
		}
		var about: [String] = []
		if let found {
			if !found.app.isEmpty {
				about.append("Application: " + line(found.app) + (found.bundle.isEmpty ? "" : " (" + found.bundle + ")"))
			}
			if !found.window.isEmpty {
				about.append("Window: " + line(found.window))
			}
			if !found.role.isEmpty {
				about.append("Element: " + found.role + (found.title.isEmpty ? "" : " \"" + line(found.title) + "\""))
			}
		}
		let box = region ?? found?.frame
		if let box {
			about.append("Region: " + [box.minX, box.minY, box.width, box.height].map { String(Int($0.rounded())) }.joined(separator: ","))
		}
		if !shot.isEmpty {
			about.append("Screenshot: " + shot)
		}
		let at = Date()
		let app = found?.app ?? ""
		let bundle = found?.bundle ?? ""
		let dir = project
		let pictured = shot
		var aim: [String] = []
		if let found {
			let selector = !found.role.isEmpty ? found.role + (found.title.isEmpty ? "" : " \"" + line(found.title) + "\"") : !found.window.isEmpty ? "window \"" + line(found.window) + "\"" : "application \"" + line(found.app) + "\""
			let host = bundle.isEmpty ? app.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? "" : bundle
			if !host.isEmpty {
				aim = ["--url", "app://" + host, "--selector", selector]
				if let box {
					aim += ["--rect", [box.minX, box.minY, box.width, box.height].map { String(Int($0.rounded())) }.joined(separator: ",")]
				}
				if !pictured.isEmpty {
					aim += ["--shot", pictured]
				}
			}
		}
		let started = carry(words, project, about) { [weak self] code, lines in
			guard let self else { return }
			self.sent.insert(Sent(at: at, note: words, app: app, bundle: bundle, rect: box, state: code == 0 ? "defined" : "failed", summary: self.model?.status ?? ""), at: 0)
			self.note = ""
			self.region = nil
			self.shot = ""
			self.status = ""
			self.refresh()
			if code == 0, !aim.isEmpty {
				self.record(lines.compactMap { $0.firstMatch(of: #/^task (\d+)\t/#).map { String($0.1) } }, with: aim, in: dir)
			}
		}
		if !started {
			status = model?.status ?? "the note was not sent"
		}
	}

	func record(_ ids: [String], with aim: [String], in dir: String) {
		guard let id = ids.first else { return }
		target(dir, ["tasks", "target", id] + aim) { [weak self] code, text in
			if code != 0 {
				self?.status = text
			}
			self?.record(Array(ids.dropFirst()), with: aim, in: dir)
		}
	}
}

final class Crosshair: NSView {
	unowned let inspector: Inspector
	var start: CGPoint?

	init(inspector: Inspector, frame: NSRect) {
		self.inspector = inspector
		super.init(frame: frame)
		addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
	}

	required init?(coder: NSCoder) { nil }

	override var acceptsFirstResponder: Bool { true }

	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	override func resetCursorRects() {
		addCursorRect(bounds, cursor: .crosshair)
	}

	override func cursorUpdate(with event: NSEvent) {
		NSCursor.crosshair.set()
	}

	func point(_ event: NSEvent) -> CGPoint {
		let screen = (window?.convertPoint(toScreen: event.locationInWindow)) ?? .zero
		return CGPoint(x: screen.x, y: NSScreen.screens[0].frame.height - screen.y)
	}

	func local(_ rect: CGRect) -> CGRect {
		Inspector.local(rect, in: window)
	}

	override func mouseMoved(with event: NSEvent) {
		NSCursor.crosshair.set()
		inspector.hovered(point(event))
	}

	override func mouseDown(with event: NSEvent) {
		start = point(event)
	}

	override func mouseDragged(with event: NSEvent) {
		guard let start else { return }
		inspector.dragged(from: start, to: point(event))
	}

	override func mouseUp(with event: NSEvent) {
		guard let begun = start else { return }
		start = nil
		inspector.released(from: begun, to: point(event))
	}

	override func keyDown(with event: NSEvent) {
		if event.keyCode == 53 {
			inspector.cancel()
		} else {
			super.keyDown(with: event)
		}
	}

	override func draw(_ dirty: NSRect) {
		let ink = NSColor(Ink.accent)
		if let drag = inspector.drag {
			let box = local(drag)
			ink.withAlphaComponent(0.12).setFill()
			NSBezierPath(rect: box).fill()
			let path = NSBezierPath(rect: box)
			path.lineWidth = 2
			path.setLineDash([6, 4], count: 2, phase: 0)
			ink.setStroke()
			path.stroke()
		} else if let hover = inspector.hover {
			let box = local(hover.frame)
			guard box.intersects(bounds) else { return }
			ink.withAlphaComponent(0.1).setFill()
			NSBezierPath(rect: box).fill()
			let path = NSBezierPath(rect: box)
			path.lineWidth = 2
			ink.setStroke()
			path.stroke()
			Inspector.tag(([hover.role, hover.title].filter { !$0.isEmpty }.joined(separator: " · ") as NSString), near: box, in: bounds, ink: ink)
		}
	}
}

final class Outlines: NSView {
	unowned let inspector: Inspector

	init(inspector: Inspector, frame: NSRect) {
		self.inspector = inspector
		super.init(frame: frame)
	}

	required init?(coder: NSCoder) { nil }

	override func draw(_ dirty: NSRect) {
		let ink = NSColor(Ink.accent)
		guard let bundle = inspector.found?.bundle, !bundle.isEmpty else { return }
		let count = inspector.sent.count
		for (at, one) in inspector.sent.enumerated() where one.bundle == bundle {
			guard let rect = one.rect else { continue }
			let box = Inspector.local(rect, in: window)
			guard box.intersects(bounds) else { continue }
			let path = NSBezierPath(rect: box)
			path.lineWidth = 1.5
			ink.setStroke()
			path.stroke()
			Inspector.tag(String(count - at) as NSString, near: box, in: bounds, ink: ink)
		}
	}
}

extension Host {
	@objc func inspectDesktop(_ sender: Any?) {
		let inspector = model.inspector
		inspector.model = model
		inspector.carry = { [unowned self] words, dir, about, done in self.plan(words, in: dir, about: about, done: done) }
		inspector.load = { [unowned self] dir, done in
			self.slybar(["tasks", "rows", "--keys", "title,status,type,domain", "--json"], in: dir) { code, text in
				done(code == 0 ? ((try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [[String: Any]])?.map { $0.compactMapValues { $0 as? String } } : nil)
			}
		}
		inspector.target = { dir, args, done in
			let cli = NSHomeDirectory() + "/.local/bin/slybar"
			DispatchQueue.global().async {
				let ran = call(cli, args, dir: dir)
				let said = String(decoding: ran.err.isEmpty ? ran.out : ran.err, as: UTF8.self).split(separator: "\n").last.map(String.init) ?? "slybar tasks target did not run"
				DispatchQueue.main.async { done(ran.code, said) }
			}
		}
		inspector.toggle()
	}
}

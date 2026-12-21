import AppKit
import SwiftUI
import Chrome

struct Outline: View {
	@ObservedObject var model: Model
	@ObservedObject var studio: Studio
	@ObservedObject var sight: Sight
	@State private var pan = CGSize.zero
	@State private var from: CGSize?
	@State private var area = CGSize.zero
	@State private var grabbed = ""
	@State private var carried = CGSize.zero
	@State private var over = ""
	@State private var inside = false
	@State private var wheel: Any?

	static func extent(_ one: Sketch, _ wide: CGFloat) -> CGSize {
		if one.kind == "component" {
			let across = min(max(wide * 0.12, 96), 190)
			return CGSize(width: across, height: across * 0.28)
		}
		let across = min(max(wide * 0.16, 120), 260)
		return CGSize(width: across, height: across * (one.image > 0 ? min(1.4, max(0.5, CGFloat(one.height) / CGFloat(max(one.width, 1)))) : 0.62))
	}

	static func fixed(_ value: CGFloat) -> String {
		let rounded = (value * 10000).rounded() / 10000
		return String(format: "%.4f", rounded == 0.5 ? 0.5001 : rounded)
	}

	func ratio(_ id: String) -> CGPoint {
		if let held = studio.placed[id] { return held }
		let slot = studio.slot(id)
		if let x = model.splits[slot + ".x"], let y = model.splits[slot + ".y"] { return CGPoint(x: x, y: y) }
		return studio.laid[id] ?? CGPoint(x: 0.5, y: 0.5)
	}

	func seen(_ id: String, _ size: CGSize, _ level: CGFloat) -> CGPoint {
		let at = ratio(id)
		let drag = id == grabbed ? carried : .zero
		return CGPoint(x: (at.x * size.width + drag.width) * level + pan.width, y: (at.y * size.height + drag.height) * level + pan.height)
	}

	func open(_ one: Sketch) {
		if one.image > 0 {
			studio.part = "grid"
			studio.opened = one.image
			studio.region = nil
		} else if !one.path.isEmpty {
			model.inspected = ""
			model.jump(studio.root + "/" + one.path, one.line > 0 ? one.line : nil)
		}
	}

	func drop(_ one: Sketch, _ drag: DragGesture.Value, _ size: CGSize, _ level: CGFloat) {
		let at = ratio(one.id)
		let next = CGPoint(x: max(0, at.x + drag.translation.width / level / max(size.width, 1)), y: max(0, at.y + drag.translation.height / level / max(size.height, 1)))
		grabbed = ""
		carried = .zero
		studio.placed[one.id] = next
		model.store(studio.slot(one.id) + ".x", Outline.fixed(next.x))
		model.store(studio.slot(one.id) + ".y", Outline.fixed(next.y))
	}

	func tag(_ text: String) -> some View {
		Text(text).font(.system(size: 10, weight: .medium)).foregroundStyle(Color.white).lineLimit(1)
			.padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(Color.black.opacity(0.55))).padding(4)
	}

	@ViewBuilder func face(_ one: Sketch, _ box: CGSize, _ lit: Bool) -> some View {
		if one.kind == "component" {
			HStack(spacing: 5) {
				Image(systemName: "square.on.square").font(.system(size: 10)).foregroundStyle(Ink.dim)
				Text(one.label).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.middle)
				Spacer(minLength: 0)
			}
			.padding(.horizontal, 7)
			.frame(width: box.width, height: box.height)
			.background(RoundedRectangle(cornerRadius: Ink.row).fill(Ink.well))
			.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(lit ? Ink.accent : Ink.line, lineWidth: lit ? 2 : 1))
		} else {
			ZStack {
				if one.image > 0 {
					Plate(db: studio.store, id: one.image).frame(width: box.width, height: box.height).clipped()
				} else {
					Rectangle().fill(Ink.well)
					VStack(spacing: 2) {
						Text(one.label).font(.system(size: 11, weight: .semibold)).lineLimit(1).truncationMode(.middle)
						Icon(name: "camera", tip: "Capture \(one.label): slyed design shot with the url or .html file in the field") { studio.capture(one) }
					}
					.padding(.horizontal, 6)
				}
			}
			.frame(width: box.width, height: box.height)
			.clipShape(RoundedRectangle(cornerRadius: Ink.row))
			.overlay(alignment: .bottomLeading) {
				if one.image > 0 { tag(one.label) }
			}
			.overlay(alignment: .topTrailing) {
				if one.captures > 0 { tag("\(one.revisions) rev").tip("\(one.revisions) revisions of \(one.label): the image it shows changed \(one.revisions) times, \(one.captures) captures are kept") }
			}
			.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(lit ? Ink.accent : one.kind == "screen" ? Ink.dim : Ink.line, lineWidth: lit ? 2 : 1))
		}
	}

	func node(_ one: Sketch, _ size: CGSize, _ level: CGFloat, _ at: CGPoint) -> some View {
		let box = Outline.extent(one, size.width)
		return face(one, box, over == one.id || grabbed == one.id)
			.scaleEffect(level)
			.onHover { over = $0 ? one.id : over == one.id ? "" : over }
			.gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("stage")).onChanged { drag in
				grabbed = one.id
				carried = CGSize(width: drag.translation.width / level, height: drag.translation.height / level)
			}.onEnded { drag in
				drop(one, drag, size, level)
			})
			.onTapGesture(count: 2) { open(one) }
			.onTapGesture {
				if one.captures > 0 { studio.listed = studio.listed == one.id ? "" : one.id }
			}
			.cursor(.pointingHand)
			.tip(one.kind == "component" ? one.label + "\n" + one.path + (one.line > 0 ? ":\(one.line)" : "") : one.image > 0 ? one.label + "  \(one.width)×\(one.height)" + (one.captures > 0 ? "\nClick lists its \(one.captures) captures over time, double click opens the newest" : "") : one.label)
			.position(at)
	}

	func wires(_ spots: [String: CGPoint], _ boxes: [String: CGSize], _ size: CGSize, _ level: CGFloat) -> some View {
		let window = CGRect(origin: .zero, size: size).insetBy(dx: -80, dy: -80)
		let active = grabbed.isEmpty ? over : grabbed
		return Canvas { context, _ in
			for tie in studio.strands {
				guard let a = spots[tie.0], let b = spots[tie.1], let wa = boxes[tie.0], let wb = boxes[tie.1] else { continue }
				let right = b.x >= a.x
				let start = CGPoint(x: a.x + (right ? wa.width : -wa.width) * level / 2, y: a.y)
				let end = CGPoint(x: b.x + (right ? -wb.width : wb.width) * level / 2, y: b.y)
				let span = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x) + 1, height: abs(end.y - start.y) + 1)
				guard window.intersects(span) else { continue }
				let bend = max(abs(end.x - start.x) * 0.5, 30) * (right ? 1 : -1)
				var line = Path()
				line.move(to: start)
				line.addCurve(to: end, control1: CGPoint(x: start.x + bend, y: start.y), control2: CGPoint(x: end.x - bend, y: end.y))
				let lit = tie.0 == active || tie.1 == active
				context.stroke(line, with: .color(lit ? Ink.accent : Ink.dim.opacity(0.35)), lineWidth: lit ? 1.6 : 1)
			}
		}
		.allowsHitTesting(false)
	}

	func labels(_ spots: [String: CGPoint], _ boxes: [String: CGSize], _ level: CGFloat) -> some View {
		let groups = Dictionary(grouping: studio.sketches.filter { $0.kind == "inspiration" }, by: \.group)
		return ForEach(groups.keys.sorted(), id: \.self) { name in
			let held = groups[name] ?? []
			let left = held.compactMap { one in spots[one.id].map { $0.x - (boxes[one.id]?.width ?? 0) * level / 2 } }.min() ?? 0
			let top = held.compactMap { one in spots[one.id].map { $0.y - (boxes[one.id]?.height ?? 0) * level / 2 } }.min() ?? 0
			Text(name.isEmpty ? "Inspiration" : name).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim).lineLimit(1)
				.offset(x: left, y: top - 20).allowsHitTesting(false)
		}
	}

	func visible(_ one: Sketch, _ spots: [String: CGPoint], _ boxes: [String: CGSize], _ size: CGSize, _ level: CGFloat) -> Bool {
		guard let at = spots[one.id], let wide = boxes[one.id] else { return false }
		let frame = CGRect(x: at.x - wide.width * level / 2, y: at.y - wide.height * level / 2, width: wide.width * level, height: wide.height * level)
		return CGRect(origin: .zero, size: size).insetBy(dx: -80, dy: -80).intersects(frame)
	}

	func stage(_ size: CGSize) -> some View {
		let level = min(4, max(0.25, sight.zoom))
		let spots: [String: CGPoint] = Dictionary(studio.sketches.map { ($0.id, seen($0.id, size, level)) }, uniquingKeysWith: { first, _ in first })
		let boxes: [String: CGSize] = Dictionary(studio.sketches.map { ($0.id, Outline.extent($0, size.width)) }, uniquingKeysWith: { first, _ in first })
		let shown = studio.sketches.filter { visible($0, spots, boxes, size, level) }
		return ZStack(alignment: .topLeading) {
			Rectangle().fill(Color.clear).contentShape(Rectangle()).cursor(.openHand)
				.gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named("stage")).onChanged { drag in
					let start = from ?? pan
					from = start
					pan = CGSize(width: start.width + drag.translation.width, height: start.height + drag.translation.height)
				}.onEnded { _ in from = nil })
			wires(spots, boxes, size, level)
			labels(spots, boxes, level)
			ForEach(shown) { one in
				node(one, size, level, spots[one.id] ?? .zero)
			}
			if studio.sketches.isEmpty {
				Text(studio.hint.isEmpty ? "Nothing to draw yet" : studio.hint).font(.system(size: 12)).foregroundStyle(Ink.dim)
					.frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false)
			}
		}
		.coordinateSpace(name: "stage")
		.frame(width: size.width, height: size.height)
		.clipped()
	}

	func wheeled(_ event: NSEvent) -> NSEvent? {
		guard inside else { return event }
		if event.modifierFlags.intersection([.command, .control]).isEmpty {
			pan = CGSize(width: pan.width + event.scrollingDeltaX, height: pan.height + event.scrollingDeltaY)
		} else {
			sight.zoom = min(4, max(0.25, sight.zoom * (1 + event.scrollingDeltaY * 0.01)))
		}
		return nil
	}

	func refit(_ old: Double, _ now: Double) {
		let was = CGFloat(min(4, max(0.25, old)))
		let next = CGFloat(min(4, max(0.25, now)))
		let x: CGFloat = area.width / 2
		let y: CGFloat = area.height / 2
		pan = CGSize(width: x - (x - pan.width) * next / was, height: y - (y - pan.height) * next / was)
	}

	func capture(_ one: Capture, _ label: String, _ size: CGSize) -> some View {
		let when: String = String(one.at.prefix(16)).replacingOccurrences(of: "T", with: " ")
		let line: String = when + " · image \(one.id) · round \(one.round)"
		return VStack(alignment: .leading, spacing: 2) {
			Plate(db: studio.store, id: one.id).frame(height: size.width * 0.62).frame(maxWidth: .infinity).clipped()
				.clipShape(RoundedRectangle(cornerRadius: Ink.row))
				.overlay(RoundedRectangle(cornerRadius: Ink.row).strokeBorder(Ink.line, lineWidth: 1))
			Text(line).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
		}
		.contentShape(Rectangle())
		.cursor(.pointingHand).onTapGesture {
			studio.part = "grid"
			studio.opened = one.id
			studio.region = nil
		}
		.tip("Open this capture of " + label + " taken " + one.at + ", image \(one.id)")
	}

	func captures(_ held: [Capture], _ size: CGSize) -> some View {
		let label: String = studio.sketches.first { $0.id == studio.listed }?.label ?? ""
		let head: String = label + " · \(held.count) captures, newest first"
		return VStack(alignment: .leading, spacing: 4) {
			HStack(spacing: 4) {
				Text(head).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
				Spacer(minLength: 2)
				Icon(name: "xmark", size: 10, tip: "Close the list of captures") { studio.listed = "" }
			}
			.padding(.horizontal, 8).padding(.top, 8)
			ScrollView {
				LazyVStack(alignment: .leading, spacing: 8) {
					ForEach(held) { capture($0, label, size) }
				}
				.padding(.horizontal, 8).padding(.bottom, 8)
				.background(Thin())
			}
			.scrollIndicators(.visible)
		}
		.frame(width: size.width, height: size.height, alignment: .topLeading)
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.slab))
	}

	var body: some View {
		GeometryReader { box in
			let held = studio.captured[studio.listed] ?? []
			let share: CGFloat = held.isEmpty ? 0 : 0.28
			let cut = CGSize(width: box.size.width * (1 - share), height: box.size.height)
			HStack(spacing: 0) {
				stage(cut)
					.onContinuousHover { phase in
						if case .active = phase { inside = true } else { inside = false }
					}
					.onAppear {
						area = cut
						wheel = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { wheeled($0) }
					}
					.onDisappear {
						wheel.map(NSEvent.removeMonitor)
						wheel = nil
					}
					.onChange(of: cut) { _, now in area = now }
					.onChange(of: sight.zoom) { old, now in refit(old, now) }
				if !held.isEmpty {
					captures(held, CGSize(width: box.size.width * share, height: box.size.height))
				}
			}
		}
	}
}

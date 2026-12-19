import AppKit
import SwiftUI
import SceneKit

final class Galaxy: SCNView, SCNSceneRendererDelegate {
	struct Spot {
		let id: String
		let kind: String
		let title: String
		let detail: String
		let color: NSColor
		let size: CGFloat
		let at: SCNVector3
		let live: Bool
		let label: String
		let target: String
		var font: CGFloat = 0
	}

	let world = SCNNode()
	let wires = SCNNode()
	let sparks = SCNNode()
	let eye = SCNNode()
	let lock = NSLock()
	var nodes: [String: SCNNode] = [:]
	var spots: [String: Spot] = [:]
	var pairs: [(SCNNode, SCNNode, SIMD4<Float>, Bool)] = []
	var played: Set<String> = []
	var sign = ""
	var lit = ""
	var aim = SCNVector3(0, 0.5, 0)
	var yaw: CGFloat = 0
	var pitch: CGFloat = 0.215
	var far: CGFloat = 25.6
	var pressed = NSPoint.zero
	var dragged = false
	var near: Set<String> = []
	var hover: (String) -> Void = { _ in }
	var pick: (String) -> Void = { _ in }
	var read: (Spot) -> () -> String = { _ in { "" } }
	var reading: [String: (Int, DispatchWorkItem)] = [:]
	var asked = 0
	static let reader = DispatchQueue(label: "no.slytech.slyed.galaxy", qos: .userInitiated)
	var moved: (CGFloat, SCNVector3) -> Void = { _, _ in }
	var homed = ""
	let strand: SCNMaterial = {
		let material = SCNMaterial()
		material.lightingModel = .constant
		material.diffuse.contents = NSColor.white
		material.blendMode = .add
		material.writesToDepthBuffer = false
		return material
	}()

	override var mouseDownCanMoveWindow: Bool { false }

	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	func start() {
		let deep = NSColor(red: 0.012, green: 0.016, blue: 0.04, alpha: 1)
		let scene = SCNScene()
		scene.background.contents = deep
		scene.fogStartDistance = 30
		scene.fogEndDistance = 110
		scene.fogColor = deep
		self.scene = scene
		antialiasingMode = .multisampling4X
		allowsCameraControl = false
		preferredFramesPerSecond = 30
		isPlaying = true
		delegate = self
		let camera = SCNCamera()
		camera.fieldOfView = 46
		camera.zFar = 300
		camera.wantsHDR = true
		camera.wantsExposureAdaptation = false
		camera.bloomIntensity = 1.5
		camera.bloomThreshold = 0.72
		camera.bloomBlurRadius = 14
		camera.vignettingIntensity = 0.7
		camera.vignettingPower = 1.1
		camera.colorFringeStrength = 0.7
		camera.colorFringeIntensity = 0.5
		eye.camera = camera
		scene.rootNode.addChildNode(eye)
		pointOfView = eye
		place()
		let key = SCNNode()
		key.light = SCNLight()
		key.light?.type = .omni
		key.light?.intensity = 900
		key.position = SCNVector3(0, 16, 12)
		let fill = SCNNode()
		fill.light = SCNLight()
		fill.light?.type = .ambient
		fill.light?.intensity = 280
		fill.light?.color = NSColor(red: 0.55, green: 0.62, blue: 1, alpha: 1)
		for node in [key, fill, world, wires, sparks] {
			scene.rootNode.addChildNode(node)
		}
		wires.categoryBitMask = 2
		sparks.categoryBitMask = 2
		world.addChildNode(stars())
	}

	func place() {
		let level: CGFloat = far * cos(pitch)
		let high: CGFloat = far * sin(pitch)
		eye.position = SCNVector3(aim.x + level * sin(yaw), aim.y + high, aim.z + level * cos(yaw))
		eye.look(at: aim)
		reveal()
		moved(far, aim)
	}

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
		if let window {
			NotificationCenter.default.addObserver(self, selector: #selector(wake), name: NSWindow.didChangeOcclusionStateNotification, object: window)
		}
		wake()
	}

	@objc func wake() {
		isPlaying = window?.occlusionState.contains(.visible) == true
		lock.lock()
		let running = pairs.contains { $0.3 }
		lock.unlock()
		rendersContinuously = isPlaying && running
	}

	func stars() -> SCNNode {
		var seed: UInt64 = 7
		func next() -> CGFloat {
			seed = seed &* 6364136223846793005 &+ 1442695040888963407
			return CGFloat(seed >> 33) / CGFloat(UInt64(1) << 31)
		}
		var points: [SCNVector3] = []
		for _ in 0..<1100 {
			let around = next() * .pi * 2
			let up = acos(next() * 2 - 1)
			let far = 48 + next() * 46
			points.append(SCNVector3(far * sin(up) * cos(around), far * cos(up), far * sin(up) * sin(around)))
		}
		let element = SCNGeometryElement(indices: (0..<UInt32(points.count)).map { $0 }, primitiveType: .point)
		element.pointSize = 2
		element.minimumPointScreenSpaceRadius = 0.5
		element.maximumPointScreenSpaceRadius = 1.4
		let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points)], elements: [element])
		let material = SCNMaterial()
		material.lightingModel = .constant
		material.diffuse.contents = NSColor(red: 0.62, green: 0.68, blue: 0.86, alpha: 1)
		geometry.firstMaterial = material
		let node = SCNNode(geometry: geometry)
		node.categoryBitMask = 2
		return node
	}

	func disc(_ radius: CGFloat, _ material: SCNMaterial) -> SCNNode {
		let plane = SCNPlane(width: radius * 2, height: radius * 2)
		plane.cornerRadius = radius
		plane.cornerSegmentCount = 24
		plane.firstMaterial = material
		return SCNNode(geometry: plane)
	}

	func body(_ spot: Spot) -> SCNNode {
		let material = SCNMaterial()
		material.lightingModel = .constant
		material.diffuse.contents = spot.color
		material.isDoubleSided = true
		let node = disc(spot.size, material)
		node.name = "~body"
		return node
	}

	func halo(_ spot: Spot) -> SCNNode {
		let material = SCNMaterial()
		material.lightingModel = .constant
		material.diffuse.contents = spot.color.withAlphaComponent(1).blended(withFraction: 0.78, of: .black)
		material.blendMode = .add
		material.writesToDepthBuffer = false
		material.isDoubleSided = true
		let node = disc(spot.size * 2, material)
		node.name = "~halo"
		node.position = SCNVector3(0, 0, -0.01)
		return node
	}

	func plate(_ text: String, _ height: CGFloat, _ size: CGFloat, _ tint: NSColor, _ name: String) -> SCNNode {
		let shown = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: name == "~label" ? .semibold : .regular), .foregroundColor: tint])
		let box = shown.boundingRect(with: NSSize(width: size * 26, height: 10000), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
		let image = NSImage(size: NSSize(width: ceil(box.width) + 12, height: ceil(box.height) + 6), flipped: false) { _ in
			shown.draw(with: NSRect(x: 6, y: 3, width: ceil(box.width), height: ceil(box.height)), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
			return true
		}
		let wide = image.size.width / image.size.height * height
		let plane = SCNPlane(width: wide, height: height)
		let material = SCNMaterial()
		material.lightingModel = .constant
		material.diffuse.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil) ?? image
		material.isDoubleSided = true
		material.writesToDepthBuffer = false
		plane.firstMaterial = material
		let node = SCNNode(geometry: plane)
		node.name = name
		node.categoryBitMask = 2
		node.renderingOrder = 20
		node.pivot = SCNMatrix4MakeTranslation(-wide / 2, name == "~label" ? 0 : height / 2, 0)
		return node
	}

	func dress(_ node: SCNNode, _ spot: Spot) {
		node.childNodes.forEach { $0.removeFromParentNode() }
		let face = SCNNode()
		face.name = "~face"
		face.constraints = [SCNBillboardConstraint()]
		face.addChildNode(halo(spot))
		face.addChildNode(body(spot))
		if !spot.label.isEmpty {
			let tag = plate(spot.label, spot.font > 0 ? spot.font : spot.kind == "session" ? 0.36 : Orbit.code.contains(spot.kind) || spot.id.hasPrefix("f:") ? min(0.24, max(0.03, spot.size * 1.4)) : 0.24, 40, NSColor(white: 0.72, alpha: 1), "~label")
			tag.position = SCNVector3(spot.size * 2 + 0.08, 0, 0)
			face.addChildNode(tag)
		}
		node.addChildNode(face)
		for part in face.childNodes where part.name == "~body" || part.name == "~halo" {
			part.removeAction(forKey: "pulse")
			if spot.live {
				let wide = SCNAction.scale(to: spot.kind == "file" ? 1.5 : 1.22, duration: 0.75)
				wide.timingMode = .easeInEaseOut
				let back = SCNAction.scale(to: 1, duration: 0.75)
				back.timingMode = .easeInEaseOut
				part.runAction(.repeatForever(.sequence([wide, back])), forKey: "pulse")
			}
		}
		reading.removeValue(forKey: spot.id)?.1.cancel()
		near.remove(spot.id)
	}

	func flash(_ node: SCNNode) {
		guard let halo = node.childNode(withName: "~halo", recursively: true) else { return }
		let burst = SCNAction.scale(to: 3.2, duration: 0.3)
		burst.timingMode = .easeOut
		let settle = SCNAction.scale(to: 1, duration: 1.4)
		settle.timingMode = .easeInEaseOut
		halo.runAction(.sequence([burst, settle]), forKey: "flash")
	}

	func reveal() {
		let at = eye.position
		var close: [(String, CGFloat)] = []
		for (id, node) in nodes {
			let p = node.position
			let x: CGFloat = p.x - at.x
			let y: CGFloat = p.y - at.y
			let z: CGFloat = p.z - at.z
			let gap = (x * x + y * y + z * z).squareRoot()
			if gap < min(6, far * 0.6) {
				close.append((id, gap))
			}
		}
		let next = Set(close.sorted { $0.1 < $1.1 }.prefix(10).map { $0.0 })
		for id in near.subtracting(next) {
			nodes[id]?.childNode(withName: "~text", recursively: true)?.isHidden = true
			reading.removeValue(forKey: id)?.1.cancel()
		}
		for id in next {
			guard let node = nodes[id], let spot = spots[id], let face = node.childNode(withName: "~face", recursively: false) else { continue }
			if let shown = face.childNode(withName: "~text", recursively: false) {
				shown.isHidden = false
				continue
			}
			guard reading[id] == nil else { continue }
			asked += 1
			let mine = asked
			let back = far
			let job = read(spot)
			let work = DispatchWorkItem {
				let text = job()
				DispatchQueue.main.async { [weak self] in
					guard let self, self.reading[id]?.0 == mine else { return }
					self.reading[id] = nil
					guard !text.isEmpty, let face = self.nodes[id]?.childNode(withName: "~face", recursively: false) else { return }
					let lines = CGFloat(min(text.split(separator: "\n", omittingEmptySubsequences: false).count, 18))
					let block = self.plate(text, 0.11 * max(lines, 1) * min(1, back / 10), 22, NSColor(white: 0.86, alpha: 1), "~text")
					block.position = SCNVector3(spot.size * 2 + 0.08, -0.2, 0)
					face.addChildNode(block)
				}
			}
			reading[id] = (mine, work)
			Galaxy.reader.async(execute: work)
		}
		near = next
	}

	func show(_ list: [Spot], _ links: [(String, String)], _ flashes: [String: String]) {
		let sign = list.map { spot in
			[spot.id, spot.label, spot.live ? "1" : "0", String(format: "%.2f,%.2f,%.2f,%.2f,%.3f", spot.at.x, spot.at.y, spot.at.z, spot.size, spot.font), spot.color.description].joined(separator: "\u{1f}")
		}.joined(separator: "\n") + links.map { $0.0 + ">" + $0.1 }.joined(separator: "\n") + flashes.values.sorted().joined()
		guard sign != self.sign else { return }
		self.sign = sign
		var seen: Set<String> = []
		for spot in list where !seen.contains(spot.id) {
			seen.insert(spot.id)
			if let node = nodes[spot.id], let old = spots[spot.id] {
				if old.at.x != spot.at.x || old.at.y != spot.at.y || old.at.z != spot.at.z {
					let move = SCNAction.move(to: spot.at, duration: 0.9)
					move.timingMode = .easeInEaseOut
					node.runAction(move, forKey: "move")
				}
				if old.color != spot.color || old.size != spot.size || old.label != spot.label || old.font != spot.font || old.live != spot.live {
					dress(node, spot)
				}
			} else {
				let node = SCNNode()
				node.name = spot.id
				node.position = spot.at
				dress(node, spot)
				node.scale = SCNVector3(0.01, 0.01, 0.01)
				let grow = SCNAction.scale(to: 1, duration: 0.7)
				grow.timingMode = .easeOut
				node.runAction(grow)
				world.addChildNode(node)
				nodes[spot.id] = node
				if !spots.isEmpty {
					flash(node)
				}
			}
			spots[spot.id] = spot
			if let move = flashes[spot.id], !played.contains(move), let node = nodes[spot.id] {
				played.insert(move)
				flash(node)
			}
		}
		for (id, node) in nodes where !seen.contains(id) {
			let shrink = SCNAction.group([.fadeOut(duration: 0.5), .scale(to: 0.01, duration: 0.5)])
			node.name = nil
			reading.removeValue(forKey: id)?.1.cancel()
			node.runAction(.sequence([shrink, .removeFromParentNode()]))
			nodes[id] = nil
			spots[id] = nil
			near.remove(id)
		}
		let wired = links.compactMap { link -> (SCNNode, SCNNode, SIMD4<Float>, Bool)? in
			guard let a = nodes[link.0], let b = nodes[link.1], let from = spots[link.0], let to = spots[link.1] else { return nil }
			let mixed = (from.color.usingColorSpace(.sRGB) ?? from.color).blended(withFraction: 0.5, of: to.color.usingColorSpace(.sRGB) ?? to.color) ?? from.color
			let tint = mixed.usingColorSpace(.sRGB) ?? mixed
			return (a, b, SIMD4<Float>(Float(tint.redComponent), Float(tint.greenComponent), Float(tint.blueComponent), 1), from.live || to.live)
		}
		lock.lock()
		pairs = wired
		lock.unlock()
		wake()
		reveal()
	}

	func line(_ points: [SCNVector3], _ tints: [SIMD4<Float>], _ kind: SCNGeometryPrimitiveType) -> SCNGeometry {
		let colors = tints.withUnsafeBufferPointer { Data(buffer: $0) }
		let element = SCNGeometryElement(indices: (0..<UInt32(points.count)).map { $0 }, primitiveType: kind)
		if kind == .point {
			element.pointSize = 7
			element.minimumPointScreenSpaceRadius = 2
			element.maximumPointScreenSpaceRadius = 5
		}
		let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(data: colors, semantic: .color, vectorCount: tints.count, usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)], elements: [element])
		geometry.firstMaterial = strand
		return geometry
	}

	func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
		lock.lock()
		let list = pairs
		lock.unlock()
		var points: [SCNVector3] = []
		var tints: [SIMD4<Float>] = []
		var dots: [SCNVector3] = []
		var glows: [SIMD4<Float>] = []
		for (n, pair) in list.enumerated() {
			let a = pair.0.presentation.worldPosition
			let b = pair.1.presentation.worldPosition
			points.append(a)
			points.append(b)
			let dim: Float = pair.3 ? 0.42 : 0.2
			tints.append(SIMD4<Float>(pair.2.x * dim, pair.2.y * dim, pair.2.z * dim, 1))
			tints.append(SIMD4<Float>(pair.2.x * dim * 0.5, pair.2.y * dim * 0.5, pair.2.z * dim * 0.5, 1))
			if pair.3 {
				let along = CGFloat((time * 0.4 + Double(n) * 0.137).truncatingRemainder(dividingBy: 1))
				dots.append(SCNVector3(a.x + (b.x - a.x) * along, a.y + (b.y - a.y) * along, a.z + (b.z - a.z) * along))
				glows.append(SIMD4<Float>(pair.2.x * 2.4, pair.2.y * 2.4, pair.2.z * 2.4, 1))
			}
		}
		wires.geometry = points.isEmpty ? nil : line(points, tints, .line)
		sparks.geometry = dots.isEmpty ? nil : line(dots, glows, .point)
	}

	func spot(at point: NSPoint) -> String {
		let side = eye.worldRight
		var best = ""
		var depth: CGFloat = 2
		for (id, node) in nodes {
			guard let spot = spots[id] else { continue }
			let center = node.presentation.worldPosition
			let seen = projectPoint(center)
			guard seen.z > 0, seen.z < 1 else { continue }
			let span: CGFloat = spot.size * 2
			let rim = projectPoint(SCNVector3(center.x + CGFloat(side.x) * span, center.y + CGFloat(side.y) * span, center.z + CGFloat(side.z) * span))
			let reach = max(6, hypot(rim.x - seen.x, rim.y - seen.y))
			if hypot(point.x - seen.x, point.y - seen.y) <= reach, seen.z < depth {
				best = id
				depth = seen.z
			}
		}
		return best
	}

	func light(_ id: String) {
		guard id != lit else { return }
		if let node = nodes[lit], let halo = node.childNode(withName: "~halo", recursively: true) {
			halo.runAction(.scale(to: 1, duration: 0.2), forKey: "lit")
		}
		lit = id
		if let node = nodes[id], let halo = node.childNode(withName: "~halo", recursively: true) {
			halo.runAction(.scale(to: 1.7, duration: 0.2), forKey: "lit")
		}
		hover(id)
	}

	override func updateTrackingAreas() {
		super.updateTrackingAreas()
		trackingAreas.forEach(removeTrackingArea)
		addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
	}

	override func resetCursorRects() {
		addCursorRect(bounds, cursor: .openHand)
	}

	override func viewWillMove(toWindow newWindow: NSWindow?) {
		super.viewWillMove(toWindow: newWindow)
		if newWindow == nil, let window, bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) {
			NSCursor.arrow.set()
		}
	}

	override func mouseMoved(with event: NSEvent) {
		let id = spot(at: convert(event.locationInWindow, from: nil))
		light(id)
		(id.isEmpty ? NSCursor.openHand : NSCursor.pointingHand).set()
	}

	override func mouseExited(with event: NSEvent) {
		light("")
	}

	override func mouseDown(with event: NSEvent) {
		pressed = convert(event.locationInWindow, from: nil)
		dragged = false
	}

	override func mouseDragged(with event: NSEvent) {
		dragged = dragged || hypot(convert(event.locationInWindow, from: nil).x - pressed.x, convert(event.locationInWindow, from: nil).y - pressed.y) > 3
		guard dragged else { return }
		NSCursor.closedHand.set()
		if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.option) {
			pan(event.deltaX, event.deltaY)
		} else {
			yaw -= event.deltaX * 0.008
			pitch = min(1.45, max(-1.45, pitch + event.deltaY * 0.008))
			place()
		}
	}

	override func mouseUp(with event: NSEvent) {
		let id = spot(at: convert(event.locationInWindow, from: nil))
		(id.isEmpty ? NSCursor.openHand : NSCursor.pointingHand).set()
		guard !dragged else { return }
		if !id.isEmpty {
			pick(id)
		}
	}

	override func rightMouseDragged(with event: NSEvent) {
		pan(event.deltaX, event.deltaY)
	}

	override func otherMouseDragged(with event: NSEvent) {
		pan(event.deltaX, event.deltaY)
	}

	func pan(_ dx: CGFloat, _ dy: CGFloat) {
		let right = eye.worldRight
		let up = eye.worldUp
		let step: CGFloat = far * 0.0016
		let x: CGFloat = (CGFloat(right.x) * dx - CGFloat(up.x) * dy) * step
		let y: CGFloat = (CGFloat(right.y) * dx - CGFloat(up.y) * dy) * step
		let z: CGFloat = (CGFloat(right.z) * dx - CGFloat(up.z) * dy) * step
		aim = SCNVector3(aim.x - x, aim.y - y, aim.z - z)
		place()
	}

	func zoom(_ by: CGFloat) {
		far = min(90, max(1.5, far * exp(-by)))
		place()
	}

	override func scrollWheel(with event: NSEvent) {
		zoom(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1))
	}

	override func magnify(with event: NSEvent) {
		zoom(event.magnification * 1.4)
	}
}

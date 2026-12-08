import AppKit
import SwiftUI

struct Idle: View {
	@ObservedObject var sight: Sight
	@State private var aim = Aim()
	@State private var rest = Aim()
	@State private var start = Date()
	@State private var hidden = false

	static let art: (body: Path, brain: Path) = {
		let text = (try? String(contentsOfFile: (Bundle.main.resourcePath ?? "") + "/tray.svg", encoding: .utf8)) ?? ""
		let data = text.components(separatedBy: "<path d=\"").dropFirst().prefix(2).map { String($0.prefix { $0 != "\"" }) }
		return (trace(data.first ?? "", [2, 3]), trace(data.last ?? "", []))
	}()

	static func shade(_ hex: Int, _ alpha: Double) -> GraphicsContext.Shading {
		.color(Color(nsColor: Sheet.tone(hex, CGFloat(alpha))))
	}

	static func trace(_ data: String, _ skip: Set<Int>) -> Path {
		var tokens: [String] = []
		var word = ""
		for ch in data {
			if ch.isLetter || ch == " " || ch == "," || ch == "-" {
				if !word.isEmpty { tokens.append(word); word = "" }
				if ch.isLetter { tokens.append(String(ch)) } else if ch == "-" { word = "-" }
			} else {
				word.append(ch)
			}
		}
		if !word.isEmpty { tokens.append(word) }
		var path = Path()
		var current = Path()
		var sub = -1
		var i = 0
		var cmd = ""
		var x = 0.0
		var y = 0.0
		var sx = 0.0
		var sy = 0.0
		func num() -> Double {
			i += 1
			return Double(tokens[i - 1]) ?? 0
		}
		while i < tokens.count {
			if tokens[i].first?.isLetter == true {
				cmd = tokens[i]
				i += 1
			}
			switch cmd {
			case "M", "m":
				if sub >= 0 && !skip.contains(sub) { path.addPath(current) }
				sub += 1
				current = Path()
				let dx = num()
				let dy = num()
				x = cmd == "M" ? dx : x + dx
				y = cmd == "M" ? dy : y + dy
				sx = x
				sy = y
				current.move(to: CGPoint(x: x, y: y))
			case "c":
				let a = CGPoint(x: x + num(), y: y + num())
				let b = CGPoint(x: x + num(), y: y + num())
				let c = CGPoint(x: x + num(), y: y + num())
				current.addCurve(to: c, control1: a, control2: b)
				x = c.x
				y = c.y
			case "l":
				x += num()
				y += num()
				current.addLine(to: CGPoint(x: x, y: y))
			case "z":
				current.closeSubpath()
				x = sx
				y = sy
				cmd = ""
			default:
				i += 1
			}
		}
		if sub >= 0 && !skip.contains(sub) { path.addPath(current) }
		let fit = 0.1 * 540 / 1024
		return path.applying(CGAffineTransform(a: fit, b: 0, c: 0, d: -fit, tx: 242, ty: 858))
	}

	static func sky(_ context: GraphicsContext, _ size: CGSize, _ t: Double) {
		let layers: [(period: Double, reverse: Bool, opacity: Double, dots: [(w: CGFloat, h: CGFloat, fx: CGFloat, fy: CGFloat, d: CGFloat, hex: Int, alpha: Double)])] = [
			(120, false, 1, [(190, 170, 0.2, 0.3, 1.5, 0xffffff, 0.7), (130, 210, 0.7, 0.6, 1, 0xfbb168, 0.8)]),
			(80, true, 0.7, [(310, 260, 0.4, 0.8, 2, 0x78beff, 0.6), (90, 120, 0.85, 0.15, 1, 0xffffff, 0.5)]),
			(50, false, 0.6, [(520, 440, 0.55, 0.45, 3, 0xef8221, 0.5)]),
		]
		for layer in layers {
			let run = t.truncatingRemainder(dividingBy: layer.period) / layer.period
			let p = CGFloat(layer.reverse ? 1 - run : run)
			var g = context
			g.opacity = layer.opacity
			g.translateBy(x: size.width / 2, y: size.height / 2)
			g.rotate(by: .degrees(8 * Double(p)))
			g.translateBy(x: -size.width / 2 - 0.24 * size.width * p, y: -size.height / 2 + 0.18 * size.height * p)
			for dot in layer.dots {
				var path = Path()
				var y = -size.height / 2 + dot.fy * dot.h
				while y < size.height * 1.5 {
					var x = -size.width / 2 + dot.fx * dot.w
					while x < size.width * 1.5 {
						path.addEllipse(in: CGRect(x: x - dot.d / 2, y: y - dot.d / 2, width: dot.d, height: dot.d))
						x += dot.w
					}
					y += dot.h
				}
				g.fill(path, with: shade(dot.hex, dot.alpha))
			}
		}
	}

	static func waves(_ context: GraphicsContext, _ size: CGSize, _ t: Double) {
		let steps = 40
		for n in 0..<3 {
			let shift = Double(n)
			let top = Double(size.height) * (0.26 + 0.2 * shift)
			let thick = Double(size.height) * (0.14 + 0.03 * shift)
			var band = Path()
			for i in 0...steps {
				let f = Double(i) / Double(steps)
				let point = CGPoint(x: f * Double(size.width), y: top + Double(size.height) * 0.06 * sin(f * (2 + shift) * Double.pi - t * (0.12 + 0.04 * shift) + shift * 1.7))
				if i == 0 { band.move(to: point) } else { band.addLine(to: point) }
			}
			for i in stride(from: steps, through: 0, by: -1) {
				let f = Double(i) / Double(steps)
				let drop = thick * (1 + 0.35 * sin(f * 5 + t * 0.1 + shift))
				band.addLine(to: CGPoint(x: f * Double(size.width), y: top + Double(size.height) * 0.06 * sin(f * (2 + shift) * Double.pi - t * (0.12 + 0.04 * shift) + shift * 1.7) + drop))
			}
			band.closeSubpath()
			context.fill(band, with: .color(Ink.info.opacity(0.03)))
		}
	}

	static func tunnel(_ context: GraphicsContext, _ size: CGSize, _ t: Double, _ aim: Aim) {
		let reach = Double(hypot(size.width, size.height)) * 0.5
		let centre = CGPoint(x: size.width / 2 + CGFloat(aim.x * 60), y: size.height * 0.44 + CGFloat(aim.y * 60))
		let bands = 14
		let sectors = 28
		let cycle = 10.0
		let run = t.truncatingRemainder(dividingBy: cycle) / cycle
		let turn = Int(t / cycle)
		func at(_ u: Double, _ i: Int) -> CGPoint {
			let r = reach * u * u
			let a = Double(i) * 2 * Double.pi / Double(sectors) + 1.1 * u + t * 0.03
			return CGPoint(x: centre.x + CGFloat(r * cos(a)), y: centre.y + CGFloat(r * sin(a)))
		}
		for n in 0..<bands {
			let near = (Double(n) + run) / Double(bands)
			let far = (Double(n) + 1 + run) / Double(bands)
			var yellow = Path()
			var dark = Path()
			for i in 0..<sectors {
				var quad = Path()
				quad.move(to: at(near, i))
				quad.addLine(to: at(near, i + 1))
				quad.addLine(to: at(far, i + 1))
				quad.addLine(to: at(far, i))
				quad.closeSubpath()
				if (i + n + turn) & 1 == 0 { yellow.addPath(quad) } else { dark.addPath(quad) }
			}
			let fade = min(1, near * 4) * (1 - 0.7 * near)
			context.fill(yellow, with: .color(Ink.warn.opacity(0.08 * fade)))
			context.fill(dark, with: .color(Ink.slab.opacity(0.4 * fade)))
		}
		context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [Color(hue: 0.33, saturation: 0.8, brightness: 1, opacity: 0.28), Color(hue: 0.33, saturation: 0.8, brightness: 1, opacity: 0)]), center: centre, startRadius: 0, endRadius: CGFloat(reach * 0.45)))
	}

	static func mesh(_ context: GraphicsContext, _ size: CGSize, _ t: Double, _ aim: Aim) {
		let rows = 14
		let cols = 26
		let hues = 24
		let strength = [0.16, 0.32, 0.6, 0.95]
		let s = Double(min(size.width, size.height)) * 0.36
		let turn = 0.6
		let still = Aim()
		let pull = hypot(aim.x, aim.y)
		let wide = 1 + 0.35 * abs(aim.x) * aim.look
		let tall = 1 + 0.35 * abs(aim.y) * aim.look
		let lean = 0.35
		var grid: [(point: CGPoint, k: Double, run: Double)] = []
		grid.reserveCapacity((rows + 1) * cols)
		for i in 0...rows {
			let theta = Double(i) / Double(rows) * Double.pi
			let ridge = sin(theta)
			for j in 0..<cols {
				let phi = Double(j) / Double(cols) * 2 * Double.pi
				let r = s * (1 + 0.15 * ridge * sin(2 * phi + 3 * theta - 0.7 * t) + 0.11 * ridge * sin(3 * phi - 2 * theta + 0.5 * t) + 0.09 * sin(5 * theta - 0.9 * t) + 0.07 * ridge * sin(5 * phi + theta + 1.1 * t))
				let flat = r * ridge * cos(phi + turn)
				let rise = r * cos(theta)
				let toward = pull > 0.001 ? max(0, (flat * aim.x + rise * aim.y) / (max(hypot(flat, rise), 0.001) * pull)) : 0
				let reach = 1 + 0.4 * toward * min(1, pull * 2) * aim.look
				let x = flat * wide * reach
				let y = rise * tall * reach
				let z = r * ridge * sin(phi + turn)
				let (point, k) = place(size, still, x, y * cos(lean) - z * sin(lean), y * sin(lean) + z * cos(lean))
				grid.append((point, k, x / s * 0.5 + 0.5 + t * 0.03))
			}
		}
		var lines = [Path](repeating: Path(), count: hues * 4)
		func link(_ a: Int, _ b: Int) {
			let from = grid[a]
			let to = grid[b]
			let run = (from.run + to.run) / 2
			let sweep = 1 - abs(2 * (run - run.rounded(.down)) - 1)
			let hue = min(hues - 1, Int(sweep * Double(hues)))
			let depth = min(3, max(0, Int(((from.k + to.k) / 2 - 0.75) / 0.75 * 4)))
			lines[hue * 4 + depth].move(to: from.point)
			lines[hue * 4 + depth].addLine(to: to.point)
		}
		for i in 1..<rows {
			for j in 0..<cols {
				link(i * cols + j, i * cols + (j + 1) % cols)
			}
		}
		for j in 0..<cols {
			for i in 0..<rows {
				link(i * cols + j, (i + 1) * cols + j)
			}
		}
		var g = context
		g.blendMode = .plusLighter
		for (n, line) in lines.enumerated() where !line.isEmpty {
			let depth = n % 4
			let hue = 0.68 * (1 - (Double(n / 4) + 0.5) / Double(hues))
			g.stroke(line, with: .color(Color(hue: hue, saturation: 0.85, brightness: 1, opacity: strength[depth])), lineWidth: 0.6 + 0.3 * CGFloat(depth))
		}
	}

	static func ribbons(_ context: GraphicsContext, _ size: CGSize, _ t: Double, _ aim: Aim) {
		let s = Double(min(size.width, size.height)) * 0.38
		let along = 22
		let across = 4
		let strength = [0.9, 0.55, 0.25]
		let sheets: [(x: Double, y: Double, width: Double, phase: Double, speed: Double)] = [(-0.9, 0.62, 0.8, 0, 0.7), (0.15, 0.95, 1, 2.1, 0.55), (1.1, 0.74, 0.7, 4.2, 0.8)]
		var g = context
		g.blendMode = .plusLighter
		for sheet in sheets {
			var grid: [CGPoint] = []
			grid.reserveCapacity((along + 1) * (across + 1))
			var spine = Path()
			for a in 0...along {
				let u = Double(a) / Double(along)
				for b in 0...across {
					let v = Double(b) / Double(across) - 0.5
					let x = sheet.x * s + v * sheet.width * s * 1.8 + s * 0.3 * sin(u * 5 - t * sheet.speed + sheet.phase * 1.3)
					let y = sheet.y * s + s * (0.6 + 0.9 * u) * (0.22 * sin(u * 7 - t * sheet.speed * 1.5 + sheet.phase + v * 2) + 0.1 * sin(u * 12 + t * sheet.speed * 2.3 + sheet.phase + v * 3))
					let point = place(size, aim, x, y, 250 - 3800 * u).0
					grid.append(point)
					if b == across / 2 {
						if a == 0 { spine.move(to: point) } else { spine.addLine(to: point) }
					}
				}
			}
			var nets = [Path](repeating: Path(), count: 3)
			for a in 0...along {
				let net = min(2, Int(Double(a) / Double(along) * 3))
				for b in 0...across {
					let at = a * (across + 1) + b
					if a < along {
						nets[net].move(to: grid[at])
						nets[net].addLine(to: grid[at + across + 1])
					}
					if b < across {
						nets[net].move(to: grid[at])
						nets[net].addLine(to: grid[at + 1])
					}
				}
			}
			for (width, alpha) in [(30.0, 0.04), (16.0, 0.06), (7.0, 0.1)] {
				g.stroke(spine, with: .color(Color(hue: 0.24, saturation: 0.9, brightness: 1, opacity: alpha)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
			}
			for (n, net) in nets.enumerated() {
				g.stroke(net, with: .color(Color(hue: 0.24, saturation: 0.9, brightness: 1, opacity: strength[n])), lineWidth: 1)
			}
		}
	}

	static func owl(_ context: GraphicsContext, _ size: CGSize, _ t: Double, _ aim: Aim, _ middle: CGPoint, _ k: Double) {
		let span = Double(min(size.width, size.height))
		let unit = span * 0.42 / 351 * k
		let pointer = CGPoint(x: (aim.x + 0.5) * Double(size.width), y: (aim.y + 0.5) * Double(size.height))
		var g = context
		g.translateBy(x: middle.x, y: middle.y)
		g.scaleBy(x: unit, y: unit)
		g.translateBy(x: -512, y: -588.5)
		for socket in [443.0, 581.0] {
			g.fill(Path(ellipseIn: CGRect(x: socket - 43, y: 614 - 43, width: 86, height: 86)), with: .color(Ink.slab))
		}
		g.fill(art.body, with: shade(0xef8221, 1))
		g.fill(art.brain, with: shade(0xfbb168, 1))
		for iris in [448.0, 576.0] {
			let eye = CGPoint(x: middle.x + (iris - 512) * unit, y: middle.y + (614 - 588.5) * unit)
			let dx = pointer.x - eye.x
			let dy = pointer.y - eye.y
			let far = max(hypot(dx, dy), 0.001)
			let travel = 12.5 * aim.look * min(1, far / (span * 0.25)) / far
			let pupil = CGPoint(x: iris + dx * travel, y: 614 + dy * travel)
			g.fill(Path(ellipseIn: CGRect(x: iris - 27.2, y: 614 - 27.2, width: 54.4, height: 54.4)), with: shade(0xef8221, 1))
			g.fill(Path(ellipseIn: CGRect(x: pupil.x - 13, y: pupil.y - 13, width: 26, height: 26)), with: .color(Ink.slab))
			g.fill(Path(ellipseIn: CGRect(x: pupil.x - 9, y: pupil.y - 9, width: 9, height: 9)), with: shade(0xfbb168, 1))
		}
	}


	static func place(_ size: CGSize, _ aim: Aim, _ x: Double, _ y: Double, _ z: Double) -> (CGPoint, Double) {
		let degree = Double.pi / 180
		let yaw = aim.x * 34 * degree
		let pitch = -aim.y * 34 * degree
		let x1 = x * cos(yaw) + z * sin(yaw)
		let z1 = -x * sin(yaw) + z * cos(yaw)
		let y2 = y * cos(pitch) - z1 * sin(pitch)
		let z2 = y * sin(pitch) + z1 * cos(pitch)
		let k = 900 / max(900 - z2, 120)
		return (CGPoint(x: Double(size.width) / 2 + x1 * k, y: Double(size.height) * 0.44 + y2 * k), k)
	}

	var body: some View {
		let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
		GeometryReader { box in
			ZStack(alignment: .bottom) {
				TimelineView(.animation(minimumInterval: calm ? 1.0 / 30 : nil, paused: hidden)) { timeline in
					Canvas { context, size in
						let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
						let step = timeline.date.timeIntervalSince(aim.last)
						let ease = 1 - exp(-max(0, step) / 0.18)
						aim.x += (aim.toX - aim.x) * ease
						aim.y += (aim.toY - aim.y) * ease
						aim.look += ((aim.over ? 1 : 0) - aim.look) * ease
						aim.last = timeline.date
						let t = calm ? 0 : timeline.date.timeIntervalSince(start)
						let scene = calm ? rest : aim
						let reach = Double(hypot(max(size.width / 2, size.width / 2), max(size.height * 0.44, size.height * 0.56)))
						context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [Color(nsColor: Sheet.tone(0x262a33)), Color(nsColor: Sheet.tone(0x15161a))]), center: CGPoint(x: size.width / 2, y: size.height * 0.44), startRadius: 0, endRadius: CGFloat(reach * 0.6)))
						Idle.sky(context, size, t)
						Idle.waves(context, size, t)
						Idle.tunnel(context, size, t, scene)
						Idle.ribbons(context, size, t, scene)
						Idle.mesh(context, size, t, scene)
						let (middle, depth) = Idle.place(size, scene, 0, 0, 40)
						Idle.owl(context, size, t, aim, middle, depth)
					}
				}
				VStack(spacing: 4) {
					Text("Slyed").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.white.opacity(0.9))
					Text("See every change before it lands").font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.5))
					Text("Open a file from the sidebar · ⌘K to search").font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.5))
					Text(sight.vitals).font(.system(size: 10)).monospacedDigit().foregroundStyle(Color.white.opacity(0.35))
				}
				.padding(.bottom, box.size.height * 0.09)
				.allowsHitTesting(false)
			}
			.onContinuousHover { phase in
				switch phase {
				case .active(let point):
					aim.over = true
					aim.toX = Double(point.x / max(box.size.width, 1)) - 0.5
					aim.toY = Double(point.y / max(box.size.height, 1)) - 0.5
				case .ended:
					aim.over = false
					aim.toX = 0
					aim.toY = 0
				}
			}
			.onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { _ in
				hidden = !NSApp.windows.contains { $0.isVisible && $0.occlusionState.contains(.visible) }
			}
		}
	}
}

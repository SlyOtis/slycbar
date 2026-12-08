import AppKit
import SwiftUI

struct Idle: View {
	typealias Face = (face: [(Double, Double, Double)], hex: Int)

	@ObservedObject var sight: Sight
	@State private var aim = Aim()
	@State private var rest = Aim()
	@State private var start = Date()

	static let art: (body: Path, brain: Path) = {
		let text = (try? String(contentsOfFile: (Bundle.main.resourcePath ?? "") + "/tray.svg", encoding: .utf8)) ?? ""
		let data = text.components(separatedBy: "<path d=\"").dropFirst().prefix(2).map { String($0.prefix { $0 != "\"" }) }
		return (trace(data.first ?? "", [2, 3]), trace(data.last ?? "", []))
	}()

	static let saucer: [Face] = {
		var faces: [Face] = []
		func rim(_ r: Double, _ y: Double, _ i: Int) -> (Double, Double, Double) {
			let a = Double(i) * Double.pi / 4
			return (r * cos(a), y, r * sin(a))
		}
		for i in 0..<8 {
			let even = i % 2 == 0
			faces.append(([rim(1, 0, i), rim(1, 0, i + 1), rim(0.5, -0.2, i + 1), rim(0.5, -0.2, i)], even ? 0x8caaff : 0x6f8de0))
			faces.append(([rim(1, 0, i), rim(1, 0, i + 1), (0, 0.24, 0)], even ? 0x57c1c8 : 0x3f9aa0))
			faces.append(([rim(0.5, -0.2, i), rim(0.5, -0.2, i + 1), (0, -0.64, 0)], even ? 0x6aab73 : 0x57a068))
		}
		return faces
	}()

	static let head: [Face] = {
		var faces: [Face] = []
		func rim(_ r: Double, _ y: Double, _ i: Int) -> (Double, Double, Double) {
			let a = (Double(i) * 60 + 30) * Double.pi / 180
			return (r * cos(a), y, r * sin(a))
		}
		for i in 0..<6 {
			let even = i % 2 == 0
			faces.append(([rim(0.62, -0.25, i), rim(0.62, -0.25, i + 1), (0, -0.72, 0)], even ? 0x6aab73 : 0x57a068))
			faces.append(([rim(0.62, -0.25, i), rim(0.62, -0.25, i + 1), rim(0.34, 0.2, i + 1), rim(0.34, 0.2, i)], even ? 0x7cbf86 : 0x6aab73))
			faces.append(([rim(0.34, 0.2, i), rim(0.34, 0.2, i + 1), (0, 0.85, 0.05)], even ? 0x57a068 : 0x4a8d58))
		}
		func hull(_ x: Double, _ y: Double) -> (Double, Double, Double) {
			(x, y, 0.62 - 0.28 * (y + 0.25) / 0.45 - 0.577 * abs(x) + 0.04)
		}
		for side in [-1.0, 1.0] {
			faces.append(([hull(0.05 * side, -0.16), hull(0.32 * side, -0.04), hull(0.3 * side, 0.07), hull(0.08 * side, 0.04)], 0))
		}
		return faces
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

	static func floor(_ context: GraphicsContext, _ size: CGSize, _ t: Double) {
		let tilt = 74.0 * Double.pi / 180
		let deep = Double(size.height) * 0.52
		let base = Double(size.height) * 1.08
		let cx = Double(size.width) / 2
		let cy = Double(size.height) / 2
		let cell = 60.0
		func at(_ x: Double, _ d: Double) -> CGPoint {
			let k = 900 / (900 + d * sin(tilt))
			return CGPoint(x: ((cx + (x - cx) * k) / 2).rounded() * 2, y: ((cy + (base - d * cos(tilt) - cy) * k) / 2).rounded() * 2)
		}
		func fade(_ d: Double) -> Double {
			max(0, min(1, (0.85 - d / deep) / 0.75)) * 0.5 * 0.35
		}
		let columns = Int(Double(size.width) / cell)
		let phase = t.truncatingRemainder(dividingBy: 4) / 4
		let turn = Int(t / 4)
		var m = -1
		while true {
			let near = cell * (1 - phase) + cell * Double(m)
			let from = max(0, near)
			let to = near + cell
			if from >= deep { break }
			var warm = Path()
			var cold = Path()
			for k in -columns..<columns {
				var quad = Path()
				let left = cx + Double(k) * cell
				quad.move(to: at(left, from))
				quad.addLine(to: at(left + cell, from))
				quad.addLine(to: at(left + cell, to))
				quad.addLine(to: at(left, to))
				quad.closeSubpath()
				if (k + m + turn) & 1 == 0 { warm.addPath(quad) } else { cold.addPath(quad) }
			}
			let alpha = fade((from + to) / 2) * 0.8
			context.fill(warm, with: shade(0xef8221, alpha))
			context.fill(cold, with: shade(0x78a0ff, alpha))
			m += 1
		}
	}

	static func tunnel(_ context: GraphicsContext, _ size: CGSize, _ t: Double, _ aim: Aim) {
		let side = min(size.width, size.height) * 0.18
		for n in 0..<8 {
			let p = (t + Double(n) * 1.5).truncatingRemainder(dividingBy: 12) / 12
			let alpha = p < 0.15 ? p / 0.15 * 0.55 : 0.55 * (1 - (p - 0.15) / 0.85)
			let scale = CGFloat(0.2 + 8.8 * p)
			var g = context
			g.translateBy(x: size.width / 2 + CGFloat(aim.x * 60), y: size.height * 0.44 + CGFloat(aim.y * 60))
			g.rotate(by: .degrees(120 * p))
			g.scaleBy(x: scale, y: scale)
			let eight = n % 2 == 0
			let sides = eight ? 8 : 4
			var shape = Path()
			for i in 0..<sides {
				let a = (Double(i) + 0.5) * 2 * Double.pi / Double(sides)
				let corner = CGPoint(x: side / 2 * 1.15 * CGFloat(cos(a)), y: side / 2 * 1.15 * CGFloat(sin(a)))
				if i == 0 { shape.move(to: corner) } else { shape.addLine(to: corner) }
			}
			shape.closeSubpath()
			g.stroke(shape, with: shade(eight ? 0xef8221 : 0x8caaff, alpha * 0.9), lineWidth: 1 / scale)
		}
	}

	static func owl(_ context: GraphicsContext, _ size: CGSize, _ t: Double, _ aim: Aim, _ middle: CGPoint, _ k: Double) {
		let span = Double(min(size.width, size.height))
		let unit = span * 0.42 / 351 * k * (1 + 0.05 * (0.5 - 0.5 * cos(t / 6 * 2 * Double.pi)))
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

	static func core(_ context: GraphicsContext, _ size: CGSize, _ t: Double, _ aim: Aim, _ eyes: Aim) {
		let s = Double(min(size.width, size.height)) * 0.38
		let cx = Double(size.width) / 2
		let cy = Double(size.height) * 0.44
		let degree = Double.pi / 180
		let yaw = aim.x * 34 * degree
		let pitch = -aim.y * 34 * degree
		func place(_ x: Double, _ y: Double, _ z: Double, _ grid: Double = 2) -> (CGPoint, Double) {
			let x1 = x * cos(yaw) + z * sin(yaw)
			let z1 = -x * sin(yaw) + z * cos(yaw)
			let y2 = y * cos(pitch) - z1 * sin(pitch)
			let z2 = y * sin(pitch) + z1 * cos(pitch)
			let k = 900 / (900 - z2)
			let px = cx + x1 * k
			let py = cy + y2 * k
			return (grid > 0 ? CGPoint(x: (px / grid).rounded() * grid, y: (py / grid).rounded() * grid) : CGPoint(x: px, y: py), k)
		}
		func plane(_ x: Double, _ y: Double, _ z: Double, _ spin: Double, _ tilt: Double) -> (Double, Double, Double) {
			let xs = x * cos(spin) - y * sin(spin)
			let ys = x * sin(spin) + y * cos(spin)
			return (xs, ys * cos(tilt) - z * sin(tilt), ys * sin(tilt) + z * cos(tilt))
		}
		func ring(_ r: Double, _ spin: Double, _ tilt: Double, _ hex: Int, _ alpha: Double, _ dash: [CGFloat]) {
			var path = Path()
			for i in 0...18 {
				let a = Double(i) / 18 * 2 * Double.pi
				let q = plane(r * cos(a), r * sin(a), 0, spin, tilt)
				let point = place(q.0, q.1, q.2).0
				if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
			}
			context.stroke(path, with: shade(hex, alpha), style: StrokeStyle(lineWidth: 1, dash: dash))
		}
		var parts: [(depth: Double, path: Path, shading: GraphicsContext.Shading)] = []
		func solid(_ model: [Face], _ x: Double, _ y: Double, _ z: Double, _ scale: Double, _ turn: Double, _ roll: Double) {
			let light = (-0.35, -0.6, 0.72)
			let lean = -0.4
			let reach = sqrt(light.0 * light.0 + light.1 * light.1 + light.2 * light.2)
			for item in model {
				let world: [(Double, Double, Double)] = item.face.map { p in
					let xr = p.0 * cos(turn) + p.2 * sin(turn)
					let zr = -p.0 * sin(turn) + p.2 * cos(turn)
					let xs = xr * cos(roll) - p.1 * sin(roll)
					let ys = xr * sin(roll) + p.1 * cos(roll)
					return (x + xs * scale, y + (ys * cos(lean) - zr * sin(lean)) * scale, z + (ys * sin(lean) + zr * cos(lean)) * scale)
				}
				let ux = world[1].0 - world[0].0
				let uy = world[1].1 - world[0].1
				let uz = world[1].2 - world[0].2
				let vx = world[2].0 - world[0].0
				let vy = world[2].1 - world[0].1
				let vz = world[2].2 - world[0].2
				let nx = uy * vz - uz * vy
				let ny = uz * vx - ux * vz
				let nz = ux * vy - uy * vx
				let length = max(sqrt(nx * nx + ny * ny + nz * nz), 0.001)
				let facing = abs(nx * light.0 + ny * light.1 + nz * light.2) / length / reach
				var path = Path()
				var depth = 0.0
				for (n, point) in world.enumerated() {
					let (at, k) = place(point.0, point.1, point.2)
					depth += k / Double(world.count)
					if n == 0 { path.move(to: at) } else { path.addLine(to: at) }
				}
				path.closeSubpath()
				if item.hex == 0 {
					parts.append((depth, path, .color(Ink.slab)))
					continue
				}
				let fog = ((0.55 + 0.45 * min(1, max(0, (depth - 0.7) / 0.7))) * 4).rounded() / 4
				let strength = (0.35 + 0.75 * facing) * fog
				let red = min(255, Int(Double((item.hex >> 16) & 255) * strength))
				let green = min(255, Int(Double((item.hex >> 8) & 255) * strength))
				let blue = min(255, Int(Double(item.hex & 255) * strength))
				parts.append((depth, path, shade(red << 16 | green << 8 | blue, 1)))
			}
		}
		ring(0.8 * s, t / 40 * 2 * Double.pi, 0, 0xef8221, 0.45, [4, 4])
		ring(1.0 * s, t / 26 * 2 * Double.pi, 64 * degree, 0xfbb168, 0.3, [1, 3])
		ring(1.25 * s, -t / 38 * 2 * Double.pi, 64 * degree, 0x8caaff, 0.28, [])
		let rides: [(r: Double, spin: Double, tilt: Double, phase: Double)] = [(0.8, t / 40 * 2 * Double.pi, 0, 0), (1.0, t / 26 * 2 * Double.pi, 64 * degree, 2), (1.25, -t / 38 * 2 * Double.pi, 64 * degree, 4)]
		for (n, ride) in rides.enumerated() {
			let a = ride.phase + 4 * ride.spin
			let q = plane(ride.r * s * cos(a), ride.r * s * sin(a), 0, ride.spin, ride.tilt)
			solid(saucer, q.0, q.1, q.2, 0.28 * s, t * 0.9 + Double(n), 0.25 * sin(t * 0.7 + Double(n)))
		}
		for n in 0..<2 {
			let a = t / 21 * 2 * Double.pi + Double(n) * Double.pi
			solid(head, 1.55 * s * cos(a), -0.35 * s * sin(a * 2 + Double(n)), 1.1 * s * sin(a), 0.3 * s, sin(t * 0.7 + Double(n) * 2), 0.2 * sin(t + Double(n)))
		}
		parts.sort { $0.depth < $1.depth }
		let (middle, depth) = place(0, 0, 40, 0)
		for part in parts where part.depth < depth {
			context.fill(part.path, with: part.shading)
			context.stroke(part.path, with: part.shading, lineWidth: 1)
		}
		owl(context, size, t, eyes, middle, depth)
		for part in parts where part.depth >= depth {
			context.fill(part.path, with: part.shading)
			context.stroke(part.path, with: part.shading, lineWidth: 1)
		}
	}

	var body: some View {
		GeometryReader { box in
			ZStack(alignment: .bottom) {
				TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
					Canvas { context, size in
						let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
						let step = timeline.date.timeIntervalSince(aim.last)
						let ease = 1 - exp(-max(0, step) / 0.18)
						aim.x += (aim.toX - aim.x) * ease
						aim.y += (aim.toY - aim.y) * ease
						aim.look += ((aim.over ? 1 : 0) - aim.look) * ease
						aim.last = timeline.date
						let t = calm ? 0 : (timeline.date.timeIntervalSince(start) * 15).rounded(.down) / 15
						let scene = calm ? rest : aim
						let reach = Double(hypot(max(size.width / 2, size.width / 2), max(size.height * 0.44, size.height * 0.56)))
						context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [Color(nsColor: Sheet.tone(0x262a33)), Color(nsColor: Sheet.tone(0x15161a))]), center: CGPoint(x: size.width / 2, y: size.height * 0.44), startRadius: 0, endRadius: CGFloat(reach * 0.6)))
						Idle.sky(context, size, t)
						Idle.floor(context, size, t)
						Idle.tunnel(context, size, t, scene)
						Idle.core(context, size, t, scene, aim)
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
		}
	}
}

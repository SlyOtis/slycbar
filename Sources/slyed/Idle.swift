import AppKit
import SwiftUI

struct Idle: View {
	@ObservedObject var sight: Sight
	@State private var aim = Aim()
	@State private var start = Date()
	static let owl: Image = {
		let side = 160
		guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
			return Image(nsImage: NSApp.applicationIconImage)
		}
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
		NSApp.applicationIconImage.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
		NSGraphicsContext.restoreGraphicsState()
		return rep.cgImage.map { Image(decorative: $0, scale: 1) } ?? Image(nsImage: NSApp.applicationIconImage)
	}()

	static func shade(_ hex: Int, _ alpha: Double) -> GraphicsContext.Shading {
		.color(Color(nsColor: Sheet.tone(hex, CGFloat(alpha))))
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
		func at(_ x: Double, _ d: Double) -> CGPoint {
			let k = 900 / (900 + d * sin(tilt))
			return CGPoint(x: cx + (x - cx) * k, y: cy + (base - d * cos(tilt) - cy) * k)
		}
		func fade(_ d: Double) -> Double {
			max(0, min(1, (0.85 - d / deep) / 0.75)) * 0.5 * 0.35
		}
		let wide = Double(size.width)
		var k = -Double(Int(wide / 60))
		while k * 60 <= wide {
			let x = cx + k * 60
			for part in 0..<10 {
				let from = deep * Double(part) / 10
				let to = deep * Double(part + 1) / 10
				var line = Path()
				line.move(to: at(x, from))
				line.addLine(to: at(x, to))
				context.stroke(line, with: shade(0xef8221, fade((from + to) / 2)), lineWidth: 1)
			}
			k += 1
		}
		var d = 60 - t.truncatingRemainder(dividingBy: 4) / 4 * 60
		while d < deep {
			var line = Path()
			line.move(to: at(cx - wide, d))
			line.addLine(to: at(cx + wide, d))
			context.stroke(line, with: shade(0x78a0ff, fade(d)), lineWidth: 1)
			d += 60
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
			let box = CGRect(x: -side / 2, y: -side / 2, width: side, height: side)
			let round = n % 2 == 0
			g.stroke(round ? Path(ellipseIn: box) : Path(roundedRect: box, cornerRadius: side * 0.28), with: shade(round ? 0xef8221 : 0x8caaff, alpha * 0.9), lineWidth: 1 / scale)
		}
	}

	static func core(_ context: GraphicsContext, _ size: CGSize, _ t: Double, _ aim: Aim, _ owl: GraphicsContext.ResolvedImage) {
		let s = Double(min(size.width, size.height)) * 0.38
		let cx = Double(size.width) / 2
		let cy = Double(size.height) * 0.44
		let degree = Double.pi / 180
		let yaw = aim.x * 34 * degree
		let pitch = -aim.y * 34 * degree
		func place(_ x: Double, _ y: Double, _ z: Double) -> (CGPoint, Double) {
			let x1 = x * cos(yaw) + z * sin(yaw)
			let z1 = -x * sin(yaw) + z * cos(yaw)
			let y2 = y * cos(pitch) - z1 * sin(pitch)
			let z2 = y * sin(pitch) + z1 * cos(pitch)
			let k = 900 / (900 - z2)
			return (CGPoint(x: cx + x1 * k, y: cy + y2 * k), k)
		}
		func plane(_ x: Double, _ y: Double, _ z: Double, _ spin: Double, _ tilt: Double) -> (Double, Double, Double) {
			let xs = x * cos(spin) - y * sin(spin)
			let ys = x * sin(spin) + y * cos(spin)
			return (xs, ys * cos(tilt) - z * sin(tilt), ys * sin(tilt) + z * cos(tilt))
		}
		func ring(_ r: Double, _ spin: Double, _ tilt: Double, _ hex: Int, _ alpha: Double, _ dash: [CGFloat]) {
			var path = Path()
			for i in 0...120 {
				let a = Double(i) / 120 * 2 * Double.pi
				let q = plane(r * cos(a), r * sin(a), 0, spin, tilt)
				let point = place(q.0, q.1, q.2).0
				if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
			}
			context.stroke(path, with: shade(hex, alpha), style: StrokeStyle(lineWidth: 1, dash: dash))
		}
		ring(s / 2, t / 40 * 2 * Double.pi, 0, 0xef8221, 0.45, [4, 4])
		ring(s / 2 * 1.28, t / 26 * 2 * Double.pi, 64 * degree, 0xfbb168, 0.3, [1, 3])
		ring(s / 2 * 1.6, -t / 38 * 2 * Double.pi, 64 * degree, 0x8caaff, 0.28, [])
		let spin = t / 30 * 2 * Double.pi
		for n in 0..<6 {
			let a = Double(n) * Double.pi / 3
			let q = plane(0.87 * s * cos(a), 0.87 * s * sin(a), 0, spin, 64 * degree)
			let (point, k) = place(q.0, q.1, q.2)
			let side = CGFloat(0.2 * s * k)
			var g = context
			g.opacity = 0.8
			g.draw(owl, in: CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side))
		}
		let far = -t / 55 * 2 * Double.pi
		let spots: [(Double, Double, Double)] = [(-0.46, -0.04, 12), (0.38, -0.06, 17), (-0.04, -0.47, 9), (-0.04, 0.40, 21)]
		let corners: [(Double, Double, Double)] = [(-1, -1, -1), (1, -1, -1), (1, 1, -1), (-1, 1, -1), (-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1)]
		let edges: [(Int, Int, Bool)] = [(0, 1, true), (1, 5, true), (5, 4, true), (4, 0, true), (3, 2, true), (2, 6, true), (6, 7, true), (7, 3, true), (0, 3, false), (1, 2, false), (5, 6, false), (4, 7, false)]
		let half = 0.06 * s
		for spot in spots {
			let ax = t / spot.2 * 2 * Double.pi
			let ay = t / spot.2 * 4 * Double.pi
			let points: [CGPoint] = corners.map { corner in
				let y1 = corner.1 * cos(ax) - corner.2 * sin(ax)
				let z1 = corner.1 * sin(ax) + corner.2 * cos(ax)
				let x2 = corner.0 * cos(ay) + z1 * sin(ay)
				let z2 = -corner.0 * sin(ay) + z1 * cos(ay)
				let q = plane(spot.0 * 2.56 * s + x2 * half, spot.1 * 2.56 * s + y1 * half, z2 * half, far, 64 * degree)
				return place(q.0, q.1, q.2).0
			}
			for edge in edges {
				var line = Path()
				line.move(to: points[edge.0])
				line.addLine(to: points[edge.1])
				context.stroke(line, with: edge.2 ? shade(0xef8221, 0.7) : shade(0x8cc8ff, 0.6), lineWidth: 1)
			}
		}
		let (middle, k) = place(0, 0, 40)
		let body = 0.56 * s * k
		for delay in [2.0, 4.0, 0.0] {
			let p = (t + delay).truncatingRemainder(dividingBy: 6) / 6
			let side = CGFloat(body * (1 + 2.4 * p))
			var g = context
			g.opacity = 0.45 * (1 - p)
			g.draw(owl, in: CGRect(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side))
		}
		let side = CGFloat(body * (1 + 0.05 * (0.5 - 0.5 * cos(t / 6 * 2 * Double.pi))))
		context.draw(owl, in: CGRect(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side))
	}

	var body: some View {
		GeometryReader { box in
			ZStack(alignment: .bottom) {
				TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
					Canvas { context, size in
						let step = timeline.date.timeIntervalSince(aim.last)
						let ease = 1 - exp(-max(0, step) / 0.18)
						aim.x += (aim.toX - aim.x) * ease
						aim.y += (aim.toY - aim.y) * ease
						aim.last = timeline.date
						let t = timeline.date.timeIntervalSince(start)
						let reach = Double(hypot(max(size.width / 2, size.width / 2), max(size.height * 0.44, size.height * 0.56)))
						context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [Color(nsColor: Sheet.tone(0x262a33)), Color(nsColor: Sheet.tone(0x15161a))]), center: CGPoint(x: size.width / 2, y: size.height * 0.44), startRadius: 0, endRadius: CGFloat(reach * 0.6)))
						Idle.sky(context, size, t)
						Idle.floor(context, size, t)
						Idle.tunnel(context, size, t, aim)
						Idle.core(context, size, t, aim, context.resolve(Idle.owl))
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
				if case .active(let point) = phase {
					aim.toX = Double(point.x / max(box.size.width, 1)) - 0.5
					aim.toY = Double(point.y / max(box.size.height, 1)) - 0.5
				}
			}
		}
	}
}

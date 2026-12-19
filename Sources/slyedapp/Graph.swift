import AppKit
import SwiftUI
import SceneKit

struct Graph: NSViewRepresentable {
	let spots: [Galaxy.Spot]
	let links: [(String, String)]
	let flashes: [String: String]
	let hover: (String) -> Void
	let pick: (String) -> Void
	let read: (Galaxy.Spot) -> () -> String
	var home: (String, SCNVector3, CGFloat)? = nil
	var moved: (CGFloat, SCNVector3) -> Void = { _, _ in }

	func makeNSView(context: Context) -> Galaxy {
		let view = Galaxy(frame: .zero, options: nil)
		view.start()
		return view
	}

	func updateNSView(_ view: Galaxy, context: Context) {
		view.hover = hover
		view.pick = pick
		view.read = read
		view.moved = moved
		view.show(spots, links, flashes)
		if let home, home.0 != view.homed {
			view.homed = home.0
			view.aim = home.1
			view.far = home.2
			view.place()
		}
	}

	static func dismantleNSView(_ view: Galaxy, coordinator: ()) {
		view.isPlaying = false
		view.rendersContinuously = false
		NotificationCenter.default.removeObserver(view)
		view.delegate = nil
		view.lock.lock()
		view.pairs = []
		view.lock.unlock()
		view.reading.values.forEach { $0.1.cancel() }
		view.reading = [:]
		view.nodes = [:]
		view.spots = [:]
		view.scene = nil
	}
}

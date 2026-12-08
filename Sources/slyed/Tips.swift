import AppKit
import SwiftUI

final class Tips: ObservableObject {
	static let shared = Tips()
	@Published var text = ""
	@Published var image = ""
	@Published var at = CGPoint.zero
	var wait: Timer?

	func show(_ text: String, image: String = "") {
		wait?.invalidate()
		wait = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
			guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
			let point = window.mouseLocationOutsideOfEventStream
			self.at = CGPoint(x: point.x, y: window.frame.height - point.y)
			self.image = image
			self.text = text
		}
	}

	func hide() {
		wait?.invalidate()
		text = ""
		image = ""
	}
}

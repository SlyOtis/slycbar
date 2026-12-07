import AppKit
import SwiftUI

final class Plates {
	static let shared = Plates()
	let held = NSCache<NSString, NSImage>()
	let queue = DispatchQueue(label: "no.slytech.slyed.plates", qos: .userInitiated, attributes: .concurrent)

	func get(_ key: String, _ load: @escaping () -> NSImage?, _ done: @escaping (NSImage?) -> Void) {
		if let image = held.object(forKey: key as NSString) {
			done(image)
			return
		}
		queue.async {
			let image = load()
			if let image { self.held.setObject(image, forKey: key as NSString) }
			DispatchQueue.main.async { done(image) }
		}
	}
}

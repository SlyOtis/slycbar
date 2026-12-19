import AppKit
import SwiftUI

final class Plates {
	static let shared = Plates()
	let held = NSCache<NSString, NSImage>()
	let queue = DispatchQueue(label: "no.slytech.slyed.plates", qos: .userInitiated, attributes: .concurrent)
	let remote: OperationQueue = {
		let line = OperationQueue()
		line.maxConcurrentOperationCount = 4
		line.qualityOfService = .userInitiated
		return line
	}()

	func get(_ key: String, _ far: Bool = false, _ load: @escaping () -> NSImage?, _ done: @escaping (NSImage?) -> Void) {
		if let image = held.object(forKey: key as NSString) {
			done(image)
			return
		}
		let work = {
			let image = load()
			if let image { self.held.setObject(image, forKey: key as NSString) }
			DispatchQueue.main.async { done(image) }
		}
		if far {
			remote.addOperation(work)
		} else {
			queue.async(execute: work)
		}
	}

	func read(_ url: URL) -> NSImage? {
		let path = cache + "/scout/" + String(url.absoluteString.filter { $0.isLetter || $0.isNumber }.suffix(180))
		let small = { (source: CGImageSource?) -> NSImage? in
			source.flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 640] as CFDictionary) }.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
		}
		if let kept = small(CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)) { return kept }
		var request = URLRequest(url: url, timeoutInterval: 20)
		request.setValue("slyed", forHTTPHeaderField: "User-Agent")
		for attempt in 0..<4 {
			let done = DispatchSemaphore(value: 0)
			var data: Data?
			var status = 0
			URLSession.shared.dataTask(with: request) { body, response, _ in
				data = body
				status = (response as? HTTPURLResponse)?.statusCode ?? 0
				done.signal()
			}.resume()
			done.wait()
			if status == 200, let data, let image = small(CGImageSourceCreateWithData(data as CFData, nil)) {
				try? FileManager.default.createDirectory(atPath: cache + "/scout", withIntermediateDirectories: true)
				try? data.write(to: URL(fileURLWithPath: path))
				return image
			}
			guard status == 429 || status == 0, attempt < 3 else { return nil }
			Thread.sleep(forTimeInterval: 2 * Double(attempt + 1))
		}
		return nil
	}
}

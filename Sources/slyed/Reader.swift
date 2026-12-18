import AppKit
import ApplicationServices

enum Reader {
	struct Found {
		var app: String
		var bundle: String
		var pid: pid_t
		var window: String
		var role: String
		var title: String
		var value: String
		var frame: CGRect
	}

	static func trusted(prompt: Bool) -> Bool {
		let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
		return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
	}

	static func found(at point: CGPoint) -> Found? {
		guard trusted(prompt: false) else { return nil }
		guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
		let own = getpid()
		for info in list {
			guard (info[kCGWindowLayer as String] as? Int) == 0, let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, pid != own,
				let box = info[kCGWindowBounds as String] as? NSDictionary, let bounds = CGRect(dictionaryRepresentation: box), bounds.contains(point) else { continue }
			let app = AXUIElementCreateApplication(pid)
			AXUIElementSetMessagingTimeout(app, 0.3)
			var hit: AXUIElement?
			guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success, let element = hit else { return nil }
			let running = NSRunningApplication(processIdentifier: pid)
			let named = info[kCGWindowName as String] as? String ?? ""
			let window = named.isEmpty ? attribute(element, kAXWindowAttribute).flatMap { text($0 as! AXUIElement, kAXTitleAttribute) } ?? "" : named
			let frame = frame(of: element) ?? bounds
			let title = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute].lazy.compactMap { text(element, $0) }.first ?? ""
			let value = text(element, kAXValueAttribute) ?? ""
			return Found(app: running?.localizedName ?? info[kCGWindowOwnerName as String] as? String ?? "", bundle: running?.bundleIdentifier ?? "", pid: pid, window: window, role: text(element, kAXRoleAttribute) ?? "", title: title, value: value, frame: frame)
		}
		return nil
	}

	static func shot(_ rect: CGRect) -> String? {
		let folder = cache + "/inspector"
		try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		let format = DateFormatter()
		format.dateFormat = "yyyyMMdd-HHmmss"
		let path = folder + "/" + format.string(from: Date()) + ".png"
		let region = [rect.minX, rect.minY, rect.width, rect.height].map { String(Int($0.rounded())) }.joined(separator: ",")
		_ = call("/usr/sbin/screencapture", ["-x", "-R", region, path])
		return FileManager.default.fileExists(atPath: path) ? path : nil
	}

	static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
		var value: CFTypeRef?
		return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
	}

	static func text(_ element: AXUIElement, _ name: String) -> String? {
		guard let value = attribute(element, name) as? String else { return nil }
		let line = value.trimmingCharacters(in: .whitespacesAndNewlines)
		return line.isEmpty ? nil : line
	}

	static func frame(of element: AXUIElement) -> CGRect? {
		var origin = CGPoint.zero
		var size = CGSize.zero
		guard let at = attribute(element, kAXPositionAttribute), CFGetTypeID(at) == AXValueGetTypeID(), AXValueGetValue(at as! AXValue, .cgPoint, &origin),
			let span = attribute(element, kAXSizeAttribute), CFGetTypeID(span) == AXValueGetTypeID(), AXValueGetValue(span as! AXValue, .cgSize, &size) else { return nil }
		return CGRect(origin: origin, size: size)
	}
}

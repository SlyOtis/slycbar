import AppKit
import SwiftUI

struct Look: Equatable {
	var colors: [String: String] = [:]
	var family = "system-ui"
	var type = "1rem"
	var typeRatio = 1.25
	var radius = "0.5em"
	var radiusRatio = 2.0
	var spacing = "1rem"
	var spacingRatio = 1.5
	var takes = "[]"

	static let roles = ["background", "surface", "text", "muted", "accent", "accent2"]

	init() {}

	init(_ spec: [String: Any]) {
		colors = spec["colors"] as? [String: String] ?? [:]
		let type = spec["type"] as? [String: Any] ?? [:]
		let radius = spec["radius"] as? [String: Any] ?? [:]
		let spacing = spec["spacing"] as? [String: Any] ?? [:]
		family = type["family"] as? String ?? family
		self.type = type["base"] as? String ?? self.type
		typeRatio = (type["ratio"] as? NSNumber)?.doubleValue ?? typeRatio
		self.radius = radius["base"] as? String ?? self.radius
		radiusRatio = (radius["ratio"] as? NSNumber)?.doubleValue ?? radiusRatio
		self.spacing = spacing["base"] as? String ?? self.spacing
		spacingRatio = (spacing["ratio"] as? NSNumber)?.doubleValue ?? spacingRatio
		takes = (try? JSONSerialization.data(withJSONObject: spec["takes"] ?? [])).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
	}

	func spec(_ concept: String) -> [String: Any] {
		["concept": concept, "colors": colors, "type": ["family": family, "base": type, "ratio": typeRatio], "radius": ["base": radius, "ratio": radiusRatio], "spacing": ["base": spacing, "ratio": spacingRatio],
			"takes": (try? JSONSerialization.jsonObject(with: Data(takes.utf8))) ?? []]
	}

	static func amount(_ value: String) -> Double {
		Double(value.prefix { $0.isNumber || $0 == "." }) ?? 1
	}

	static func tone(_ hex: String) -> Color {
		Color(nsColor: Sheet.tone(Int(hex.dropFirst(), radix: 16) ?? 0x808080))
	}

	static func hex(_ color: Color) -> String {
		let rgb = NSColor(color).usingColorSpace(.sRGB) ?? .gray
		return String(format: "#%02x%02x%02x", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255), Int(rgb.blueComponent * 255))
	}
}

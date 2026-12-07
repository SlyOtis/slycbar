import AppKit
import SwiftUI

final class Sight: ObservableObject {
	@Published var path = ""
	@Published var text = ""
	@Published var kind = ""
	@Published var media = ""
	@Published var zoom = 1.0
	@Published var vitals = ""
	var held: (String, Date, NSImage?) = ("", .distantPast, nil)

	func picture() -> NSImage? {
		let changed = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
		if held.0 != path || held.1 != changed {
			held = (path, changed, NSImage(contentsOfFile: path))
		}
		return held.2
	}
}

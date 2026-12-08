import AppKit
import SwiftUI

struct Plate: View {
	var db = ""
	var id = 0
	var full = false
	var url = ""
	@State private var image: NSImage?
	@State private var shown = ""

	var key: String {
		url.isEmpty ? "\(db)#\(id)#\(full)" : url
	}

	var body: some View {
		ZStack {
			if let image {
				Image(nsImage: image).resizable().interpolation(.high).antialiased(true).aspectRatio(contentMode: full ? .fit : .fill)
			} else {
				Rectangle().fill(Ink.tile)
			}
		}
		.onAppear { fetch() }
		.onChange(of: key) { _, _ in fetch() }
	}

	func fetch() {
		guard shown != key || image == nil else { return }
		shown = key
		let wanted = key
		let (db, id, full, url) = (db, id, full, url)
		guard !url.isEmpty || id > 0 else { return }
		Plates.shared.get(wanted, !url.isEmpty, { url.isEmpty ? plate(id, full) : URL(string: url).flatMap { Plates.shared.read($0) } }) { found in
			if wanted == key { image = found }
		}
	}
}

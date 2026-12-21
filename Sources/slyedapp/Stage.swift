import AppKit
import SwiftUI
import Chrome
import WebKit

struct Stage: View {
	@ObservedObject var sight: Sight
	let web: WKWebView
	let shown: Bool

	func picture(_ image: NSImage?) -> some View {
		GeometryReader { box in
			ScrollView([.horizontal, .vertical]) {
				if let image {
					Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
						.frame(width: min(box.size.width * 0.94, max(image.size.width, box.size.width * 0.3)) * sight.zoom)
						.frame(minWidth: box.size.width, minHeight: box.size.height)
						.background(Thin())
				}
			}
		}
	}

	var body: some View {
		ZStack {
			Ink.slab
			Web(view: web).opacity(sight.kind == "html" || sight.kind == "markdown" ? 1 : 0).allowsHitTesting(sight.kind == "html" || sight.kind == "markdown")
			if shown {
				if sight.media == "image" {
					picture(sight.picture())
				} else if sight.kind == "svg" {
					picture(NSImage(data: Data(sight.text.utf8)))
				} else if sight.media == "pdf" {
					Paper(path: sight.path)
				} else if sight.media == "video" || sight.media == "audio" {
					Reel(path: sight.path)
				} else if sight.kind != "html" && sight.kind != "markdown" {
					Idle(sight: sight)
				}
			}
		}
	}
}

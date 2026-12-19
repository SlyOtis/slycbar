import AppKit
import SwiftUI
import PDFKit

struct Paper: NSViewRepresentable {
	let path: String

	func makeNSView(context: Context) -> PDFView {
		let view = PDFView()
		view.autoScales = true
		view.backgroundColor = Sheet.tone(0x1e1f22)
		return view
	}

	func updateNSView(_ view: PDFView, context: Context) {
		if view.document?.documentURL?.path != path {
			view.document = PDFDocument(url: URL(fileURLWithPath: path))
		}
	}
}

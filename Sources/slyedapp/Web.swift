import AppKit
import SwiftUI
import WebKit

struct Web: NSViewRepresentable {
	let view: WKWebView
	func makeNSView(context: Context) -> WKWebView { view }
	func updateNSView(_ view: WKWebView, context: Context) {}
}

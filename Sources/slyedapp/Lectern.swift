import AppKit
import SwiftUI
import WebKit

final class Lectern: ObservableObject {
	@Published var path = ""
	@Published var busy = ""
	@Published var web: WKWebView?
	@Published var colors = ["#111111", "#ffffff", "#7c9cff", "#ff9f6b", "#f2f2f2", "#9a9ca3"]
	var ready = false
	var editing = false
	var run: (String) -> Void = { _ in }
}

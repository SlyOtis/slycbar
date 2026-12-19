import AppKit
import SwiftUI
import WebKit

final class PullWeb: WKWebView {
	override func scrollWheel(with event: NSEvent) {
		nextResponder?.scrollWheel(with: event)
	}
}

struct PullMarkdown: View {
	let text: String
	let visit: (String) -> Void
	@State private var height: CGFloat = 18

	var body: some View {
		PullPage(text: text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"), height: $height, visit: visit).frame(height: height)
	}
}

struct PullPage: NSViewRepresentable {
	let text: String
	@Binding var height: CGFloat
	let visit: (String) -> Void

	final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
		var height: Binding<CGFloat>
		var visit: (String) -> Void
		var text = ""
		var shown: String?
		var loaded = false

		init(height: Binding<CGFloat>, visit: @escaping (String) -> Void) {
			self.height = height
			self.visit = visit
		}

		func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
			guard let value = (message.body as? NSNumber)?.doubleValue else { return }
			let tall = CGFloat(max(value, 1))
			DispatchQueue.main.async {
				if abs(self.height.wrappedValue - tall) > 0.5 {
					self.height.wrappedValue = tall
				}
			}
		}

		func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
			loaded = true
			push(webView)
		}

		func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
			if action.navigationType == .linkActivated, let url = action.request.url {
				visit(url.absoluteString)
				decisionHandler(.cancel)
				return
			}
			decisionHandler(.allow)
		}

		func push(_ web: WKWebView) {
			guard loaded, shown != text else { return }
			shown = text
			let json = String(decoding: (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8), as: UTF8.self)
			web.evaluateJavaScript("marblocks(" + json + ")")
		}
	}

	func makeCoordinator() -> Coordinator {
		Coordinator(height: $height, visit: visit)
	}

	func makeNSView(context: Context) -> WKWebView {
		let config = WKWebViewConfiguration()
		config.setURLSchemeHandler(Files(), forURLScheme: "slyed")
		config.userContentController.add(context.coordinator, name: "height")
		let web = PullWeb(frame: .zero, configuration: config)
		web.setValue(false, forKey: "drawsBackground")
		web.navigationDelegate = context.coordinator
		context.coordinator.text = text
		let assets = "slyed://file" + (pages.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pages)
		web.loadHTMLString("<!doctype html><html><head><meta charset=\"utf-8\"><link rel=\"stylesheet\" href=\"" + assets + "/marblocks.css\"></head><body><div id=\"app\"></div><script>window.marblocksRead = true</script><script src=\"" + assets + "/marblocks.js\"></script></body></html>", baseURL: URL(string: "slyed://file/"))
		return web
	}

	func updateNSView(_ web: WKWebView, context: Context) {
		context.coordinator.height = $height
		context.coordinator.visit = visit
		context.coordinator.text = text
		context.coordinator.push(web)
	}

	static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) {
		web.configuration.userContentController.removeScriptMessageHandler(forName: "height")
	}
}

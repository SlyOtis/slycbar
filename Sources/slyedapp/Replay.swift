import AppKit
import Kit
import WebKit

private final class Pane: NSPanel {
	override var canBecomeKey: Bool { true }
}

final class Replay: NSObject, WKScriptMessageHandler {
	private var window: Pane?
	private var web: WKWebView?
	private var fading: Timer?

	func screenAt() -> (screen: NSScreen, display: Int) {
		let mouse = NSEvent.mouseLocation
		var at = (NSScreen.main ?? NSScreen.screens[0], 1)
		for (i, screen) in NSScreen.screens.enumerated() where NSMouseInRect(mouse, screen.frame, false) {
			at = (screen, i + 1)
		}
		return at
	}

	func overlay(_ screen: NSRect, _ page: String, feed: String = "") {
		fading?.invalidate()
		fading = nil
		if window == nil {
			let config = WKWebViewConfiguration()
			config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
			config.mediaTypesRequiringUserActionForPlayback = []
			config.userContentController.add(self, name: "warp")
			let pane = Pane(contentRect: screen, styleMask: .borderless, backing: .buffered, defer: false)
			pane.hidesOnDeactivate = false
			pane.isReleasedWhenClosed = false
			pane.hasShadow = false
			pane.level = .screenSaver
			pane.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
			let view = WKWebView(frame: NSRect(origin: .zero, size: screen.size), configuration: config)
			view.setValue(false, forKey: "drawsBackground")
			view.autoresizingMask = [.width, .height]
			pane.contentView = view
			window = pane
			web = view
		}
		guard let window, let web else { return }
		window.isOpaque = true
		window.backgroundColor = .black
		window.setFrame(screen, display: true)
		web.configuration.userContentController.removeAllUserScripts()
		if !feed.isEmpty {
			web.configuration.userContentController.addUserScript(WKUserScript(source: "window.feed = " + feed + ";", injectionTime: .atDocumentStart, forMainFrameOnly: true))
		}
		let file = URL(fileURLWithPath: Bundle.main.resourcePath ?? "").appendingPathComponent(page)
		if let url = URL(string: file.absoluteString + "?t=\(Int(Date().timeIntervalSince1970 * 1000))") {
			web.loadFileURL(url, allowingReadAccessTo: URL(fileURLWithPath: "/"))
		}
		NSApp.activate(ignoringOtherApps: true)
		window.alphaValue = 0
		window.makeKeyAndOrderFront(nil)
	}

	func changes(_ path: String, say: @escaping (String) -> Void) {
		guard CGPreflightScreenCaptureAccess() else {
			CGRequestScreenCaptureAccess()
			NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
			say("warp is not started, allow screen recording for Slyed")
			return
		}
		let at = screenAt()
		let task = Process()
		let pipe = Pipe()
		task.executableURL = URL(fileURLWithPath: Base.bin)
		task.arguments = ["changes", path, String(at.display)]
		task.standardOutput = pipe
		task.standardError = FileHandle.nullDevice
		guard (try? task.run()) != nil else {
			say("warp is not started, slyed did not start")
			return
		}
		DispatchQueue.global().async {
			let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			task.waitUntilExit()
			DispatchQueue.main.async {
				guard !text.isEmpty else {
					say("nothing to warp, " + (path as NSString).abbreviatingWithTildeInPath + " is in no git repository or has no history")
					return
				}
				self.overlay(at.screen.frame, "warp.html", feed: text)
			}
		}
	}

	func unwarp() {
		guard let window, window.isVisible, fading == nil else { return }
		fading = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { timer in
			window.alphaValue = max(0, window.alphaValue - 1.0 / 90)
			if window.alphaValue > 0 {
				return
			}
			timer.invalidate()
			self.fading = nil
			self.web?.loadHTMLString("", baseURL: nil)
			window.orderOut(nil)
		}
	}

	func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
		guard let body = message.body as? [String: Any] else { return }
		if body["ready"] != nil {
			window?.alphaValue = 1
		} else if body["close"] != nil {
			unwarp()
		}
	}
}

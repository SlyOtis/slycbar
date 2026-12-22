import AppKit
import Store
import tray
import WidgetKit

let env = ProcessInfo.processInfo.environment
let store = Store(env["SLYCBAR_DIR"] ?? NSHomeDirectory() + Store.home)
let dir = (env["SLYCBAR_CACHE"] ?? NSHomeDirectory() + "/.cache/slycbar") + "/tray"

final class Bar: NSObject, NSApplicationDelegate {
	let host = Host(script: Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? Bundle.main.bundlePath + "/Contents/Helpers/slycbar", dir: dir, show: CommandLine.arguments.contains("show"), store: store)

	func applicationDidFinishLaunching(_ notification: Notification) {
		let me = ProcessInfo.processInfo.processIdentifier
		if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "slycbar.bar").contains(where: { $0.processIdentifier != me && !$0.isTerminated }) {
			if CommandLine.arguments.contains("show") {
				DistributedNotificationCenter.default().postNotificationName(Notification.Name("slycbar.changed"), object: "tray\tshow", userInfo: nil, deliverImmediately: true)
			}
			exit(0)
		}
		host.start()
	}

	func application(_ application: NSApplication, open urls: [URL]) {
		for url in urls where url.scheme == "slycbar" {
			if url.host == "reload" {
				WidgetCenter.shared.reloadAllTimelines()
			} else {
				host.reveal()
			}
		}
	}
}

let bar = Bar()
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.delegate = bar
NSApplication.shared.run()

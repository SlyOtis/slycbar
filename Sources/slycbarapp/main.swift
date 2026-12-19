import AppKit
import tray
import WidgetKit

let env = ProcessInfo.processInfo.environment
let database = env["SLYCBAR_DB"] ?? NSHomeDirectory() + "/.slycbar/slycbar.db"
let dir = (env["SLYCBAR_CACHE"] ?? NSHomeDirectory() + "/.cache/slycbar") + "/tray"
let editor = NSHomeDirectory() + "/Applications/Slyed.app"

final class Bar: NSObject, NSApplicationDelegate {
	let host = Host(script: Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? NSHomeDirectory() + "/.local/bin/slycbar", dir: dir, show: CommandLine.arguments.contains("show"), database: database)

	func applicationDidFinishLaunching(_ notification: Notification) {
		host.edit = {
			guard FileManager.default.fileExists(atPath: editor) else { return }
			NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: editor), configuration: NSWorkspace.OpenConfiguration())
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

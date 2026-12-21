import Foundation
import Kit

extension Tools {
	static func open() -> Int32 {
		if running() {
			Base.notify("tray", "show")
			return 0
		}
		let task = Process()
		task.executableURL = URL(fileURLWithPath: Base.barApp + "/Contents/MacOS/slycbar")
		task.arguments = ["show"]
		task.environment = Base.env.filter { !$0.key.hasPrefix("CLAUDE") || $0.key == "CLAUDE_CONFIG_DIR" }
		task.standardInput = FileHandle.nullDevice
		task.standardOutput = FileHandle.nullDevice
		task.standardError = FileHandle.nullDevice
		do {
			try task.run()
		} catch {
			return Base.fail("slycbar.app is not installed, run slycbar install")
		}
		return 0
	}

	static func widget() -> Int32 {
		if FileManager.default.fileExists(atPath: Base.editApp) {
			Base.run("/usr/bin/open", ["-g", "slycbar://reload"])
		}
		return 0
	}
}

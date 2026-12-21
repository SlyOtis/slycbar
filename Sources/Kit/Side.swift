import Foundation

/// The slycbar plugin and where it is switched off: per session under the cache, per folder in its settings.local.json.
public enum Side {
	public static let name = "slycbar"
	public static let plugin = "slycbar@slycbar"
	public static var bin: String { Base.home + "/.local/bin/" + name }

	static func off(_ sid: String) -> String {
		Base.cache + "/off/" + name + "/" + sid
	}

	public static func silent(_ sid: String) -> Bool {
		!sid.isEmpty && FileManager.default.fileExists(atPath: off(sid))
	}

	public static func session(_ sid: String, on: Bool) -> Int32 {
		guard !sid.isEmpty else { return Base.fail("--session takes a session id", 2) }
		let file = off(sid)
		if on {
			try? FileManager.default.removeItem(atPath: file)
		} else {
			try? FileManager.default.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
			Base.write(file, "")
		}
		Base.say("\(name) is \(on ? "on" : "off") for session \(sid); its hooks \(on ? "run again" : "return at once") from the next event")
		return 0
	}

	public static func folder(_ root: String, on: Bool) -> Int32 {
		let path = root + "/.claude/settings.local.json"
		let merged = Tools.merge(path) { all in
			var plugins = all["enabledPlugins"] as? Json ?? [:]
			plugins[plugin] = on
			all["enabledPlugins"] = plugins
		}
		guard merged else { return Base.fail("\(path) is not json and is left as it is") }
		Base.say("\(plugin) is \(on ? "on" : "off") in \(root); /reload-plugins applies it to a running session")
		return 0
	}
}

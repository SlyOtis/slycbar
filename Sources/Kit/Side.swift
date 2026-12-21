import Foundation

public enum Side: String {
	case slycbar, slyed

	var other: Side { self == .slycbar ? .slyed : .slycbar }
	public var plugin: String { self == .slycbar ? "slycbar@slycbar" : "slyed@slycbar" }
	public var bin: String { Base.home + "/.local/bin/" + rawValue }

	static let machine: Set = ["open", "state", "refresh", "use", "login", "forget", "resources", "scan", "diagnose", "free", "widget", "agents", "statusline", "space", "subscriptions", "pack", "uninstall"]

	public static func of(_ command: String, _ rest: [String] = []) -> Side? {
		if command == "agents", rest.first == "prompt" { return .slyed }
		return machine.contains(command) ? .slycbar : ["", "guard", "install", "plugin", "settings", "help", "--help", "-h"].contains(command) ? nil : .slyed
	}

	static func off(_ side: Side, _ sid: String) -> String {
		Base.cache + "/off/" + side.rawValue + "/" + sid
	}

	public static func silent(_ side: Side, _ sid: String) -> Bool {
		!sid.isEmpty && FileManager.default.fileExists(atPath: off(side, sid))
	}

	public static func session(_ side: Side, _ sid: String, on: Bool) -> Int32 {
		guard !sid.isEmpty else { return Base.fail("--session takes a session id", 2) }
		let file = off(side, sid)
		if on {
			try? FileManager.default.removeItem(atPath: file)
		} else {
			try? FileManager.default.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
			Base.write(file, "")
		}
		Base.say("\(side.rawValue) is \(on ? "on" : "off") for session \(sid); its hooks \(on ? "run again" : "return at once") from the next event")
		return 0
	}

	public static func folder(_ side: Side, _ root: String, on: Bool) -> Int32 {
		let path = root + "/.claude/settings.local.json"
		let merged = Tools.merge(path) { all in
			var plugins = all["enabledPlugins"] as? Json ?? [:]
			plugins[side.plugin] = on
			all["enabledPlugins"] = plugins
		}
		guard merged else { return Base.fail("\(path) is not json and is left as it is") }
		Base.say("\(side.plugin) is \(on ? "on" : "off") in \(root); /reload-plugins applies it to a running session")
		return 0
	}

	public static func forward(_ side: Side, _ args: [String]) -> Int32 {
		let own = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().path
		let fm = FileManager.default
		guard let target = [own + "/" + side.rawValue, side.bin].first(where: fm.isExecutableFile) else {
			return Base.fail("\(args.first ?? "") is a \(side.rawValue) command and \(side.rawValue) is not installed, run \(side.rawValue) install from the checkout")
		}
		if URL(fileURLWithPath: CommandLine.arguments[0]).lastPathComponent == "slybar" {
			FileHandle.standardError.write(Data("slybar is now two clis, run \(side.rawValue) \(args.first ?? "")\n".utf8))
		}
		let argv = ([target] + args).map { strdup($0) } + [nil]
		execv(target, argv)
		return Base.fail("\(target) did not start")
	}
}

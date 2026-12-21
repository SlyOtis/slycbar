import Foundation
import Kit

enum Install {
	static let products = ["slycbar", "slycbarapp", "widget"]

	static func build() -> Bool {
		products.allSatisfy { Base.run("/usr/bin/swift", ["build", "-c", "release", "--product", $0], dir: Base.here, quiet: false).code == 0 }
	}

	/// Writes slycbar.app at `app` from the products under .build/release. `cli` is the path the tray runs the cli at; nil leaves it to the copy in Contents/Helpers.
	static func assemble(_ app: String, cli: String?, given: String, sign: String) -> Bool {
		let fm = FileManager.default
		let ext = app + "/Contents/PlugIns/widget.appex"
		try? fm.removeItem(atPath: app)
		guard Bundler.place("widget", ext + "/Contents/MacOS/widget"), Bundler.place("slycbarapp", app + "/Contents/MacOS/slycbar") else { return false }
		Base.write(ext + "/Contents/Info.plist", Bundler.info(Bundler.common("slycbar.bar.widget", "slycbar", "widget", "XPC!") + [("CFBundleDisplayName", "slycbar"),
			("NSExtension", "<dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>")]))
		Base.write(app + "/Contents/Info.plist", Bundler.info(Bundler.common("slycbar.bar", "slycbar", "slycbar", "APPL") + (cli.map { [("SlycbarCli", $0)] } ?? []) + [("LSUIElement", "<true/>"), ("LSEnvironment", "<dict>" + given + "</dict>"),
			("CFBundleURLTypes", "<array><dict><key>CFBundleURLName</key><string>slycbar</string><key>CFBundleURLSchemes</key><array><string>slycbar</string></array></dict></array>"),
			("NSHighResolutionCapable", "<true/>"), ("CFBundleIconFile", "icon")]))
		try? fm.createDirectory(atPath: app + "/Contents/Resources", withIntermediateDirectories: true)
		for name in ["assets/slycbar/icon.png", "assets/slycbar/tray.svg"] {
			try? fm.copyItem(atPath: Base.here + "/" + name, toPath: app + "/Contents/Resources/" + (name as NSString).lastPathComponent)
		}
		Bundler.icon(Base.here + "/assets/slycbar/icon.png", app + "/Contents/Resources/icon.icns")
		if cli == nil {
			guard Bundler.place("slycbar", app + "/Contents/Helpers/slycbar") else { return false }
			for name in ["skills", "version.json"] {
				try? fm.copyItem(atPath: Base.here + "/" + name, toPath: app + "/Contents/Resources/" + name)
			}
			Base.run("/usr/bin/codesign", ["-f", "-s", sign, app + "/Contents/Helpers/slycbar"])
		}
		let rights = Base.cache + "/widget.entitlements"
		Base.write(rights, Bundler.info([("com.apple.security.app-sandbox", "<true/>"), ("com.apple.security.temporary-exception.files.home-relative-path.read-only", "<array><string>/.cache/slycbar/</string></array>")]))
		Base.run("/usr/bin/codesign", ["-f", "-s", sign, "--entitlements", rights, ext])
		return Base.run("/usr/bin/codesign", ["-f", "-s", sign, app]).code == 0
	}

	/// `slycbar pack <dir>`: builds slycbar.app into <dir> with the cli, the skills and the version inside, signed ad hoc, for a release.
	static func pack(_ dir: String) -> Int32 {
		guard build() else { return Base.fail("the build failed") }
		try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		let app = (dir as NSString).standardizingPath + "/slycbar.app"
		guard assemble(app, cli: nil, given: "", sign: "-") else { return Base.fail("a built product is missing under .build/release") }
		Base.say("packed \(app)")
		return 0
	}

	static func slycbar() -> Int32 {
		let fm = FileManager.default
		if let refused = Bundler.refused() { return refused }
		let app = Base.barApp
		if Base.packed {
			try? fm.createDirectory(atPath: (Side.slycbar.bin as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
			try? fm.removeItem(atPath: Side.slycbar.bin)
			try? fm.createSymbolicLink(atPath: Side.slycbar.bin, withDestinationPath: app + "/Contents/Helpers/slycbar")
		} else {
			guard Base.run("/usr/bin/security", ["find-identity", "-p", "codesigning"]).out.contains("\"" + Bundler.sign + "\"") else { return Base.fail("no code signing identity named " + Bundler.sign + " in the keychain") }
			guard build() else { return Base.fail("the build failed") }
			guard assemble(app, cli: Side.slycbar.bin, given: Bundler.given(), sign: Bundler.sign) else { return Base.fail("a built product is missing under .build/release") }
			try? fm.createDirectory(atPath: (Side.slycbar.bin as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
			try? fm.removeItem(atPath: Side.slycbar.bin)
			try? fm.copyItem(atPath: Base.here + "/.build/release/slycbar", toPath: Side.slycbar.bin)
			try? fm.createDirectory(atPath: Base.home + "/.slycbar", withIntermediateDirectories: true)
			Base.write(Base.home + "/.slycbar/home", Base.here + "\n")
		}
		Base.run(Bundler.register, ["-f", app])
		Base.run("/usr/bin/pluginkit", ["-a", app + "/Contents/PlugIns/widget.appex"])
		Bundler.shim()
		let settings = Base.claude + "/settings.json"
		let old = ["sly", "bar"].joined()
		for key in ["statusLine", "subagentStatusLine"] {
			let command = (Base.json(settings)[key] as? Json)?["command"] as? String ?? ""
			let words = command.split(separator: " ", maxSplits: 1).map(String.init)
			guard let first = words.first, first == old || first.hasSuffix("/" + old), words.count > 1, words[1].hasPrefix("statusline") else { continue }
			_ = Tools.merge(settings) { all in
				var line = all[key] as? Json ?? [:]
				line["command"] = Side.slycbar.bin + " " + words[1]
				all[key] = line
			}
			Base.say("install: the Claude Code \(key) runs \(Side.slycbar.bin) \(words[1])")
		}

		try? fm.createDirectory(atPath: (Base.plist as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		Base.write(Base.plist, Bundler.info([("Label", Base.agent),
			("ProgramArguments", "<array><string>\(app)/Contents/MacOS/slycbar</string></array>"),
			("EnvironmentVariables", "<dict><key>PATH</key><string>\(Base.tools()["PATH"] ?? "")</string>" + (Base.packed ? "" : Bundler.given()) + "</dict>"), ("RunAtLoad", "<true/>"),
			("KeepAlive", "<dict><key>SuccessfulExit</key><false/></dict>"), ("LimitLoadToSessionType", "Aqua"), ("ProcessType", "Interactive"),
			("StandardOutPath", Base.tray + "/tray.log"), ("StandardErrorPath", Base.tray + "/tray.log")]))
		let domain = "gui/\(getuid())"
		Base.run("/bin/launchctl", ["bootout", domain + "/" + Base.agent])
		Base.run("/usr/bin/pkill", ["-f", app + "/Contents/MacOS/slycbar"])
		for _ in 0..<50 where Base.run("/bin/launchctl", ["print", domain + "/" + Base.agent]).code == 0 {
			Thread.sleep(forTimeInterval: 0.2)
		}
		Base.run("/bin/launchctl", ["bootstrap", domain, Base.plist])
		Base.say("installed \(app), \(Side.slycbar.bin) and \(Base.plist); the widget is added again from the widget gallery under slycbar")
		return 0
	}

	/// `slycbar uninstall`: stops the tray and removes its launch agent and the cli link a packed install made.
	static func uninstall() -> Int32 {
		Base.run("/bin/launchctl", ["bootout", "gui/\(getuid())/" + Base.agent])
		try? FileManager.default.removeItem(atPath: Base.plist)
		if (try? FileManager.default.destinationOfSymbolicLink(atPath: Side.slycbar.bin))?.hasSuffix("/Contents/Helpers/slycbar") == true {
			try? FileManager.default.removeItem(atPath: Side.slycbar.bin)
		}
		Base.say("removed \(Base.plist)")
		return 0
	}
}

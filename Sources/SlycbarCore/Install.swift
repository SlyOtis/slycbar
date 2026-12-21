import Foundation
import Kit

enum Install {
	static func slycbar() -> Int32 {
		let fm = FileManager.default
		if let refused = Bundler.refused() { return refused }
		guard Base.run("/usr/bin/security", ["find-identity", "-p", "codesigning"]).out.contains("\"" + Bundler.sign + "\"") else { return Base.fail("no code signing identity named " + Bundler.sign + " in the keychain") }
		guard Base.run("/usr/bin/swift", ["build", "-c", "release", "--product", "slycbar"], dir: Base.here, quiet: false).code == 0,
			Base.run("/usr/bin/swift", ["build", "-c", "release", "--product", "slycbarapp"], dir: Base.here, quiet: false).code == 0,
			Base.run("/usr/bin/swift", ["build", "-c", "release", "--product", "widget"], dir: Base.here, quiet: false).code == 0 else { return Base.fail("the build failed") }
		let app = Base.barApp
		let ext = app + "/Contents/PlugIns/widget.appex"
		try? fm.removeItem(atPath: app)
		guard Bundler.place("widget", ext + "/Contents/MacOS/widget"), Bundler.place("slycbarapp", app + "/Contents/MacOS/slycbar") else { return Base.fail("a built product is missing under .build/release") }
		Base.write(ext + "/Contents/Info.plist", Bundler.info(Bundler.common("slycbar.bar.widget", "slycbar", "widget", "XPC!") + [("CFBundleDisplayName", "slycbar"),
			("NSExtension", "<dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>")]))
		Base.write(app + "/Contents/Info.plist", Bundler.info(Bundler.common("slycbar.bar", "slycbar", "slycbar", "APPL") + [("SlycbarCli", Side.slycbar.bin), ("LSUIElement", "<true/>"), ("LSEnvironment", "<dict>" + Bundler.given() + "</dict>"),
			("CFBundleURLTypes", "<array><dict><key>CFBundleURLName</key><string>slycbar</string><key>CFBundleURLSchemes</key><array><string>slycbar</string></array></dict></array>"),
			("NSHighResolutionCapable", "<true/>"), ("CFBundleIconFile", "icon")]))
		try? fm.createDirectory(atPath: app + "/Contents/Resources", withIntermediateDirectories: true)
		for name in ["assets/slycbar/icon.png", "assets/slycbar/tray.svg"] {
			try? fm.copyItem(atPath: Base.here + "/" + name, toPath: app + "/Contents/Resources/" + (name as NSString).lastPathComponent)
		}
		Bundler.icon(Base.here + "/assets/slycbar/icon.png", app + "/Contents/Resources/icon.icns")
		let rights = Base.cache + "/widget.entitlements"
		Base.write(rights, Bundler.info([("com.apple.security.app-sandbox", "<true/>"), ("com.apple.security.temporary-exception.files.home-relative-path.read-only", "<array><string>/.cache/slycbar/</string></array>")]))
		Base.run("/usr/bin/codesign", ["-f", "-s", Bundler.sign, "--entitlements", rights, ext])
		Base.run("/usr/bin/codesign", ["-f", "-s", Bundler.sign, app])
		Base.run(Bundler.register, ["-f", app])
		Base.run("/usr/bin/pluginkit", ["-a", ext])

		try? fm.createDirectory(atPath: (Side.slycbar.bin as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		try? fm.removeItem(atPath: Side.slycbar.bin)
		try? fm.copyItem(atPath: Base.here + "/.build/release/slycbar", toPath: Side.slycbar.bin)
		Bundler.shim()
		try? fm.createDirectory(atPath: Base.home + "/.slycbar", withIntermediateDirectories: true)
		Base.write(Base.home + "/.slycbar/home", Base.here + "\n")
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
			("EnvironmentVariables", "<dict><key>PATH</key><string>\(Base.tools()["PATH"] ?? "")</string>" + Bundler.given() + "</dict>"), ("RunAtLoad", "<true/>"),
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
}

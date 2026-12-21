import Foundation
import Kit
import Store

enum Install {
	static func packages() -> String? {
		let build = Base.cache + "/editor/build"
		try? FileManager.default.createDirectory(atPath: build, withIntermediateDirectories: true)
		for name in ["package.json", "pnpm-lock.yaml", "pnpm-workspace.yaml", "marblocks.js", "marblocks.css", "slides.js", "slides.css", "node.js", "art.js"] {
			Base.write(build + "/" + name, Base.read(Base.here + "/editor/" + name))
		}
		return Base.run("pnpm", ["install", "--frozen-lockfile"], dir: build).code == 0 ? build : nil
	}

	static func install(cutover: Bool) -> Int32 {
		let fm = FileManager.default
		if let refused = Bundler.refused() { return refused }
		guard Base.run("/usr/bin/security", ["find-identity", "-p", "codesigning"]).out.contains("\"" + Bundler.sign + "\"") else { return Base.fail("no code signing identity named " + Bundler.sign + " in the keychain") }
		let carried = Bundler.given()
		let schemes = { (names: [String]) in "<array>" + names.map { "<dict><key>CFBundleURLName</key><string>\($0)</string><key>CFBundleURLSchemes</key><array><string>\($0)</string></array></dict>" }.joined() + "</array>" }
		guard Base.run("/usr/bin/swift", ["build", "-c", "release", "--product", "slyed"], dir: Base.here, quiet: false).code == 0, Base.run("/usr/bin/swift", ["build", "-c", "release", "--product", "slyedapp"], dir: Base.here, quiet: false).code == 0 else { return Base.fail("the build failed") }
		guard Base.run("pnpm", ["--version"]).code == 0 else { return Base.fail("pnpm is missing, warp needs three from it") }

		try? fm.removeItem(atPath: Base.editApp)
		guard Bundler.place("slyedapp", Base.editApp + "/Contents/MacOS/slyed") else { return Base.fail("a built product is missing under .build/release") }
		let types = "<array>\n    <dict><key>CFBundleTypeName</key><string>Text</string><key>CFBundleTypeRole</key><string>Editor</string><key>LSHandlerRank</key><string>Default</string>\n      <key>LSItemContentTypes</key><array><string>public.text</string><string>public.source-code</string><string>public.script</string><string>public.json</string><string>public.xml</string><string>public.yaml</string></array></dict>\n    <dict><key>CFBundleTypeName</key><string>File</string><key>CFBundleTypeRole</key><string>Editor</string><key>LSHandlerRank</key><string>Alternate</string>\n      <key>LSItemContentTypes</key><array><string>public.data</string><string>public.folder</string></array></dict>\n  </array>"
		Base.write(Base.editApp + "/Contents/Info.plist", Bundler.info(Bundler.common("slycbar.slyed", "Slyed", "slyed", "APPL") + [("SlycbarCli", Base.bin), ("SlyedCli", Base.bin), ("LSUIElement", "<true/>"), ("LSEnvironment", "<dict>" + carried + "</dict>"), ("CFBundleURLTypes", schemes(["slyed"])),
			("NSHighResolutionCapable", "<true/>"), ("CFBundleIconFile", "icon"), ("CFBundleDocumentTypes", types),
			("NSMicrophoneUsageDescription", "<string>Slyed records your voice for the desktop inspector, and the note is written out as text on this machine.</string>")]))

		try? fm.createDirectory(atPath: Base.editApp + "/Contents/Resources", withIntermediateDirectories: true)
		for name in ["warp.html", "editor/icon.png", "editor/tray.svg"] {
			try? fm.copyItem(atPath: Base.here + "/" + name, toPath: Base.editApp + "/Contents/Resources/" + (name as NSString).lastPathComponent)
		}

		guard let build = packages() else { return Base.fail("the editor packages did not install") }
		try? fm.createDirectory(atPath: Base.editApp + "/Contents/Resources/editor", withIntermediateDirectories: true)
		guard Base.run(build + "/node_modules/.bin/esbuild", ["marblocks.js", "--bundle", "--minify", "--format=iife", "--define:process.env.NODE_ENV=\"production\"", "--define:__VUE_OPTIONS_API__=true", "--define:__VUE_PROD_DEVTOOLS__=false",
			"--define:__VUE_PROD_HYDRATION_MISMATCH_DETAILS__=false", "--outfile=" + Base.editApp + "/Contents/Resources/editor/marblocks.js"], dir: build).code == 0 else { return Base.fail("the marblocks reader did not bundle") }
		guard Base.run(build + "/node_modules/.bin/esbuild", ["slides.js", "--bundle", "--minify", "--format=esm", "--alias:node:path=./node.js", "--alias:node:process=./node.js", "--alias:node:url=./node.js", "--external:node:*", "--external:module", "--define:process.env.NODE_ENV=\"production\"", "--define:__VUE_OPTIONS_API__=true", "--define:__VUE_PROD_DEVTOOLS__=false",
			"--define:__VUE_PROD_HYDRATION_MISMATCH_DETAILS__=false", "--outfile=" + Base.editApp + "/Contents/Resources/editor/slides.js"], dir: build).code == 0 else { return Base.fail("the slides editor did not bundle") }
		try? fm.copyItem(atPath: Base.here + "/editor/fonts", toPath: Base.editApp + "/Contents/Resources/editor/fonts")
		try? fm.createDirectory(atPath: Base.editApp + "/Contents/Resources/editor/queries", withIntermediateDirectories: true)
		for name in ["bash", "css", "go", "html", "javascript", "json", "python", "rust", "svelte", "swift", "typescript"] {
			try? fm.copyItem(atPath: Base.here + "/.build/checkouts/tree-sitter-" + name + "/queries/highlights.scm", toPath: Base.editApp + "/Contents/Resources/editor/queries/" + name + ".scm")
			try? fm.copyItem(atPath: Base.here + "/.build/checkouts/tree-sitter-" + name + "/queries/injections.scm", toPath: Base.editApp + "/Contents/Resources/editor/queries/" + name + ".injections.scm")
		}
		try? fm.copyItem(atPath: build + "/node_modules/three/build/three.min.js", toPath: Base.editApp + "/Contents/Resources/three.min.js")
		try? fm.copyItem(atPath: build + "/node_modules/@open-pencil/canvaskit/dist/canvaskit.wasm", toPath: Base.editApp + "/Contents/Resources/editor/canvaskit.wasm")
		try? fm.copyItem(atPath: Base.here + "/editor/servers.json", toPath: Base.editApp + "/Contents/Resources/editor/servers.json")
		Bundler.icon(Base.here + "/editor/icon.png", Base.editApp + "/Contents/Resources/icon.icns")

		Base.run("/usr/bin/codesign", ["-f", "-s", Bundler.sign, Base.editApp])
		Base.run(Bundler.register, ["-f", Base.editApp])
		Base.run(Base.editApp + "/Contents/MacOS/slyed", ["default"], quiet: false)

		try? fm.createDirectory(atPath: (Base.bin as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		try? fm.removeItem(atPath: Base.bin)
		try? fm.copyItem(atPath: Base.here + "/.build/release/slyed", toPath: Base.bin)
		Bundler.shim()
		try? fm.createDirectory(atPath: Base.home + "/.slycbar", withIntermediateDirectories: true)
		Base.write(Base.home + "/.slycbar/slyed-home", Base.here + "\n")

		try? fm.createDirectory(atPath: (Base.edPlist as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		Base.write(Base.edPlist, Bundler.info([("Label", Base.edAgent),
			("ProgramArguments", "<array><string>\(Base.editApp)/Contents/MacOS/slyed</string><string>background</string></array>"),
			("EnvironmentVariables", "<dict><key>PATH</key><string>\(Base.tools()["PATH"] ?? "")</string>" + carried + "</dict>"), ("RunAtLoad", "<true/>"),
			("KeepAlive", "<dict><key>SuccessfulExit</key><false/></dict>"), ("LimitLoadToSessionType", "Aqua"), ("ProcessType", "Interactive"),
			("StandardOutPath", Base.tray + "/tray.log"), ("StandardErrorPath", Base.tray + "/tray.log")]))
		let domain = "gui/\(getuid())"
		if Base.read(Base.plist).contains(Base.editApp) {
			Base.run("/bin/launchctl", ["bootout", domain + "/" + Base.agent])
			try? fm.removeItem(atPath: Base.plist)
			Base.say("install: the tray moved to slycbar.app, run slycbar install for it")
		}
		Base.run("/bin/launchctl", ["bootout", domain + "/" + Base.edAgent])
		Base.run("/usr/bin/pkill", ["-f", Base.editApp + "/Contents/MacOS/slyed"])
		for _ in 0..<50 where Base.run("/bin/launchctl", ["print", domain + "/" + Base.edAgent]).code == 0 {
			Thread.sleep(forTimeInterval: 0.2)
		}
		let moved = Base.run(Base.bin, ["store", "migrate"], quiet: false)
		guard moved.code == 0 else { return Base.fail("install: \(Base.bin) did not migrate \(Index.database)") }
		Base.say(moved.out.trimmingCharacters(in: .whitespacesAndNewlines))
		if cutover {
			let cut = Base.run(Base.bin, ["store", "cutover"], quiet: false)
			guard cut.code == 0 else { return Base.fail("install: \(Base.bin) did not move \(Index.database) to PostgreSQL, the store stays as it was") }
			Base.say(cut.out.trimmingCharacters(in: .whitespacesAndNewlines))
		} else if Store.cluster(Index.database) == nil {
			Base.say("store: \(Index.database) stays SQLite, slyed install --cutover or slyed store cutover moves it to PostgreSQL")
		}
		Base.run("/bin/launchctl", ["bootstrap", domain, Base.edPlist])
		Base.say("installed \(Base.editApp), \(Base.bin) and \(Base.edPlist); screen recording is allowed once more for Slyed when warp asks")
		return 0
	}
}

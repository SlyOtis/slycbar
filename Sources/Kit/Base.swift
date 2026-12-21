import Foundation
import Store

public typealias Json = [String: Any]

public enum Base {
	public static let env = ProcessInfo.processInfo.environment
	public static let home = env["HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory()
	public static let cache = env["SLYCBAR_CACHE"] ?? (env["XDG_CACHE_HOME"] ?? home + "/.cache") + "/slycbar"
	public static let tray = cache + "/tray"
	public static let claude = env["CLAUDE_CONFIG_DIR"] ?? home + "/.claude"
	public static let config = (env["CLAUDE_CONFIG_DIR"] ?? home) + "/.claude.json"
	public static let sessions = env["SLYCBAR_SESSIONS"] ?? claude + "/sessions"
	public static let main = "Claude Code-credentials"
	public static let store = "slycbar"
	public static let api = "https://api.anthropic.com/api/oauth"
	public static let token = "https://platform.claude.com/v1/oauth/token"
	public static let client = "9d1c250a-e61b-44d9-88ed-5944d1962f5e"
	public static let editApp = home + "/Applications/Slyed.app"
	public static let plugin = home + "/.slycbar/plugin"
	public static let agent = "no.slytech.slycbar"
	public static let plist = home + "/Library/LaunchAgents/no.slytech.slycbar.plist"
	public static let bin = home + "/.local/bin/slyed"
	/// The installed slycbar.app: the bundle a packed build runs from, else the one `slycbar install` writes.
	public static var packed: Bool { here.hasSuffix(".app/Contents/Resources") }
	public static var barApp: String { packed ? String(here.dropLast("/Contents/Resources".count)) : home + "/Applications/slycbar.app" }
	public static let edAgent = "no.slytech.slyed"
	public static let edPlist = home + "/Library/LaunchAgents/no.slytech.slyed.plist"

	public static let here: String = {
		if let set = env["SLYBAR_HOME"] {
			return set
		}
		let real = URL(fileURLWithPath: Bundle.main.executablePath ?? CommandLine.arguments[0]).resolvingSymlinksInPath().path
		if let app = real.range(of: ".app/Contents/") {
			let resources = String(real[..<app.lowerBound]) + ".app/Contents/Resources"
			if FileManager.default.fileExists(atPath: resources + "/skills") {
				return resources
			}
		}
		var at = (real as NSString).deletingLastPathComponent
		while at.count > 1 {
			if FileManager.default.fileExists(atPath: at + "/Package.swift") {
				return at
			}
			at = (at as NSString).deletingLastPathComponent
		}
		let file = (real as NSString).lastPathComponent.hasPrefix("slyed") ? "/.slycbar/slyed-home" : "/.slycbar/home"
		return (try? String(contentsOfFile: home + file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? FileManager.default.currentDirectoryPath
	}()

	public static var now: Double { Date().timeIntervalSince1970 }

	public static func stamp() -> String {
		ISO8601DateFormatter().string(from: Date())
	}

	public static let log = env["SLYCBAR_LOG"]

	public static func keep(_ text: String) {
		guard let log, let store = Index.open() else { return }
		store.exec("INSERT INTO feeds (name, body, at) VALUES (?, ?, ?) ON CONFLICT (name) DO UPDATE SET body = feeds.body || excluded.body, at = excluded.at", [log, text + "\n", ISO8601DateFormatter().string(from: Date())])
	}

	public static func fail(_ message: String, _ code: Int32 = 1) -> Int32 {
		FileHandle.standardError.write(Data((message + "\n").utf8))
		keep(message)
		return code
	}

	public static func notify(_ view: String, _ root: String) {
		guard env["SLYCBAR_FROM"] != "slyed" else { return }
		DistributedNotificationCenter.default().postNotificationName(Notification.Name("slycbar.changed"), object: view + "\t" + root, userInfo: nil, deliverImmediately: true)
	}

	public static func say(_ text: String) {
		do {
			try FileHandle.standardOutput.write(contentsOf: Data((text + "\n").utf8))
		} catch let error as NSError where (error.userInfo[NSUnderlyingErrorKey] as? NSError)?.code == Int(EPIPE) {
			exit(0)
		} catch {}
		keep(text)
	}

	public static func tools() -> [String: String] {
		var all = env
		all["PATH"] = ["/opt/homebrew/bin", home + "/Library/pnpm", home + "/.cargo/bin", home + "/go/bin", home + "/.local/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"].joined(separator: ":")
		all["S"] = cache + "/editor/servers"
		return all
	}

	@discardableResult
	public static func run(_ tool: String, _ args: [String], input: String? = nil, dir: String? = nil, quiet: Bool = true, env: [String: String]? = nil) -> (code: Int32, out: String) {
		let task = Process()
		let out = Pipe()
		let feed = Pipe()
		task.executableURL = URL(fileURLWithPath: tool.hasPrefix("/") ? tool : "/usr/bin/env")
		task.arguments = tool.hasPrefix("/") ? args : [tool] + args
		task.environment = env ?? tools()
		task.standardOutput = out
		task.standardError = quiet ? FileHandle.nullDevice : FileHandle.standardError
		if input != nil {
			task.standardInput = feed
		}
		if let dir {
			task.currentDirectoryURL = URL(fileURLWithPath: dir)
		}
		do {
			try task.run()
		} catch {
			return (127, "")
		}
		if let input {
			feed.fileHandleForWriting.write(Data(input.utf8))
			feed.fileHandleForWriting.closeFile()
		}
		let data = out.fileHandleForReading.readDataToEndOfFile()
		task.waitUntilExit()
		return (task.terminationStatus, String(decoding: data, as: UTF8.self))
	}

	public static func shell(_ command: String, quiet: Bool = true) -> Int32 {
		run("/bin/sh", ["-c", command], quiet: quiet).code
	}

	public static func read(_ path: String) -> String {
		(try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
	}

	public static func write(_ path: String, _ text: String) {
		let mode = (try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]) as? NSNumber
		try? text.write(toFile: path, atomically: true, encoding: .utf8)
		if let mode {
			try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: path)
		}
	}

	public static func json(_ path: String) -> Json {
		parse(read(path)) ?? [:]
	}

	public static func parse(_ text: String) -> Json? {
		(try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? Json
	}

	public static func text(_ value: Any, pretty: Bool = false) -> String {
		guard JSONSerialization.isValidJSONObject(value), let data = try? JSONSerialization.data(withJSONObject: value, options: pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.withoutEscapingSlashes]) else { return "null" }
		return String(decoding: data, as: UTF8.self)
	}

	public static func edit(_ path: String, _ change: (inout Json) -> Void) {
		var all = json(path)
		change(&all)
		write(path, text(all))
	}

	public static func modified(_ path: String) -> Double {
		((try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date)?.timeIntervalSince1970 ?? 0
	}

	public static func alive(_ pid: Int) -> Bool {
		pid > 0 && kill(pid_t(pid), 0) == 0
	}

	public static func prepare() {
		signal(SIGPIPE, SIG_IGN)
		try? FileManager.default.createDirectory(atPath: tray, withIntermediateDirectories: true)
	}

	public static func lock(_ name: String, wait: Bool, stale: Double) -> Bool {
		while true {
			guard let store = Index.open() else { return false }
			store.exec("DELETE FROM feeds WHERE name = ? AND at < ?", [name, ISO8601DateFormatter().string(from: Date(timeIntervalSinceNow: -stale))])
			if store.exec("INSERT INTO feeds (name, body, at) VALUES (?, ?, ?)", [name, String(getpid()), ISO8601DateFormatter().string(from: Date())]) {
				return true
			}
			if !wait {
				return false
			}
			Thread.sleep(forTimeInterval: 0.2)
		}
	}

	public static func unlock(_ name: String) {
		Index.open()?.exec("DELETE FROM feeds WHERE name = ?", [name])
	}

	public static func get(_ url: String, headers: [String: String] = [:], body: Data? = nil) -> (code: Int, text: String) {
		guard let target = URL(string: url) else { return (0, "") }
		var request = URLRequest(url: target, timeoutInterval: 15)
		for (name, value) in headers {
			request.setValue(value, forHTTPHeaderField: name)
		}
		if let body {
			request.httpMethod = "POST"
			request.httpBody = body
		}
		let done = DispatchSemaphore(value: 0)
		var result = (0, "")
		URLSession.shared.dataTask(with: request) { data, response, _ in
			result = ((response as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: data ?? Data(), as: UTF8.self))
			done.signal()
		}.resume()
		done.wait()
		return result
	}
}

extension Base {
	public static let patience = 3.0

	public final class Held<T>: @unchecked Sendable {
		var value: T
		var late = false
		let lock = NSLock()
		init(_ value: T) { self.value = value }
	}

	public static func deadline<T>(_ seconds: Double, _ late: T, _ work: @escaping () -> T) -> T {
		let held = Held(late)
		let done = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			let value = work()
			held.lock.lock()
			if !held.late { held.value = value }
			held.lock.unlock()
			done.signal()
		}
		if done.wait(timeout: .now() + max(0.05, seconds)) == .timedOut {
			held.lock.lock()
			held.late = true
			held.lock.unlock()
		}
		held.lock.lock()
		defer { held.lock.unlock() }
		return held.value
	}

	public static func absolute(_ path: String) -> String {
		path.hasPrefix("/") ? path : path.hasPrefix("~/") ? Base.home + path.dropFirst(1) : FileManager.default.currentDirectoryPath + "/" + path
	}

	public static func options(_ args: [String]) -> (named: [String: String], rest: [String]) {
		var named: [String: String] = [:]
		var rest: [String] = []
		var at = 0
		while at < args.count {
			let word = args[at]
			if word.hasPrefix("--"), word.count > 2 {
				let key = String(word.dropFirst(2))
				if ["json", "all", "strong", "choose", "drop", "build", "sync", "dry", "drafts"].contains(key) {
					named[key] = "true"
					at += 1
					continue
				}
				named[key] = at + 1 < args.count ? args[at + 1] : ""
				at += 2
				continue
			}
			rest.append(word)
			at += 1
		}
		return (named, rest)
	}

	public static func root(_ dir: String) -> String? {
		let fm = FileManager.default
		var at = dir
		while at.count > 1 {
			var folder: ObjCBool = false
			if fm.fileExists(atPath: at + "/.git", isDirectory: &folder) {
				guard !folder.boolValue else { return at }
				let link = Base.read(at + "/.git").trimmingCharacters(in: .whitespacesAndNewlines)
				if link.hasPrefix("gitdir: "), let cut = link.range(of: "/.git/worktrees/") {
					return String(link[link.index(link.startIndex, offsetBy: 8)..<cut.lowerBound])
				}
				return at
			}
			at = (at as NSString).deletingLastPathComponent
		}
		return nil
	}
}

import Foundation
import Store

/// The plugins slycbar installs: written under ~/.slycbar/plugin, listed alone in its marketplace and switched on at user scope.
public struct Suite {
	/// The plugin ids in order; the first carries the skills to every host but claude.
	public let plugins: [String]
	public let abouts: [String: String]
	/// For each plugin that carries skills, which folders of Base.here/skills go into it.
	public let skills: [String: (String) -> Bool]
	/// The hooks of a plugin for a host.
	public let hooks: (_ host: String, _ plugin: String) -> Json
	/// The plugins switched on at user scope after install.
	public let on: [String]
	/// What the claude install says once it is done, given the carried version.
	public let done: (String) -> String

	public init(plugins: [String], abouts: [String: String], skills: [String: (String) -> Bool], hooks: @escaping (String, String) -> Json, on: [String] = [], done: @escaping (String) -> String) {
		self.plugins = plugins
		self.abouts = abouts
		self.skills = skills
		self.hooks = hooks
		self.on = on
		self.done = done
	}

	/// The skills of the first plugin, which every host but claude is given.
	var carried: (String) -> Bool { skills[plugins[0]] ?? { _ in false } }
}

extension Tools {
	public static let hosts = ["claude", "codex", "gemini", "opencode", "desktop", "chatgpt", "antigravity", "cursor"]

	public static func folder(_ plugin: String) -> String {
		String(plugin.split(separator: "@").first ?? "")
	}

	public static func version(_ suite: Suite) -> String {
		var text = ""
		for skill in ((try? FileManager.default.contentsOfDirectory(atPath: Base.here + "/skills")) ?? []).sorted() where suite.skills.values.contains(where: { $0(skill) }) {
			for file in ((try? FileManager.default.subpathsOfDirectory(atPath: Base.here + "/skills/" + skill)) ?? []).sorted() {
				text += Base.read(Base.here + "/skills/" + skill + "/" + file)
			}
		}
		let hooks = suite.plugins.map { (try? JSONSerialization.data(withJSONObject: suite.hooks("claude", $0), options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? "" }.joined(separator: "\n")
		let sum = Base.run("/usr/bin/shasum", ["-a", "256"], input: text + hooks).out
		return "v2.0-" + sum.prefix(12)
	}

	static func skills(_ dir: String, _ carries: (String) -> Bool) {
		let fm = FileManager.default
		try? fm.removeItem(atPath: dir + "/skills")
		try? fm.createDirectory(atPath: dir + "/skills", withIntermediateDirectories: true)
		for skill in (try? fm.contentsOfDirectory(atPath: Base.here + "/skills")) ?? [] where carries(skill) {
			try? fm.copyItem(atPath: Base.here + "/skills/" + skill, toPath: dir + "/skills/" + skill)
		}
	}

	public static func found(_ host: String) -> Bool {
		let fm = FileManager.default
		switch host {
		case "desktop": return fm.fileExists(atPath: Base.home + "/Library/Application Support/Claude")
		case "chatgpt": return fm.fileExists(atPath: "/Applications/ChatGPT.app") || fm.fileExists(atPath: Base.home + "/Applications/ChatGPT.app")
		case "antigravity": return Base.shell("command -v agy") == 0 || fm.fileExists(atPath: Base.home + "/.gemini/config")
		case "cursor": return Base.shell("command -v cursor") == 0 || fm.fileExists(atPath: Base.home + "/.cursor")
		default: return Base.shell("command -v " + host) == 0
		}
	}

	public static func merge(_ path: String, _ change: (inout Json) -> Void) -> Bool {
		let text = Base.read(path)
		var all: Json = [:]
		if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
			guard let read = Base.parse(text) else { return false }
			all = read
		}
		change(&all)
		try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		Base.write(path, Base.text(all, pretty: true) + "\n")
		return true
	}

	/// Writes the plugins of the suite under dir and lists them alone in the marketplace: an entry of any other plugin, as Slyed's, is dropped from the list and its folder is left on disk.
	public static func plugins(_ dir: String, _ carried: String, _ suite: Suite) {
		let fm = FileManager.default
		for old in [".claude-plugin/plugin.json", "hooks", ".mcp.json", "skills", "init"] {
			try? fm.removeItem(atPath: dir + "/" + old)
		}
		for plugin in suite.plugins {
			let at = dir + "/" + folder(plugin)
			try? fm.removeItem(atPath: at)
			try? fm.createDirectory(atPath: at + "/.claude-plugin", withIntermediateDirectories: true)
			try? fm.createDirectory(atPath: at + "/hooks", withIntermediateDirectories: true)
			var manifest: Json = ["name": folder(plugin), "version": carried, "description": suite.abouts[plugin] ?? "", "author": ["name": "Slytech"]]
			if let carries = suite.skills[plugin] {
				skills(at, carries)
				manifest["skills"] = "./skills/"
			}
			Base.write(at + "/hooks/hooks.json", Base.text(["hooks": suite.hooks("claude", plugin)] as Json, pretty: true))
			Base.write(at + "/.claude-plugin/plugin.json", Base.text(manifest, pretty: true))
		}
		let listed: [Json] = suite.plugins.map { ["name": folder($0), "description": suite.abouts[$0] ?? "", "source": "./" + folder($0), "version": carried] }
		try? fm.createDirectory(atPath: dir + "/.claude-plugin", withIntermediateDirectories: true)
		Base.write(dir + "/.claude-plugin/marketplace.json", Base.text(["name": "slycbar", "description": "The slycbar plugin this checkout carries.", "owner": ["name": "Slytech"], "plugins": listed] as Json, pretty: true))
	}

	static func claude(_ step: [String]) -> String? {
		let ran = Base.run("/bin/sh", ["-c", "claude plugin \"$@\" 2>&1", "claude"] + step)
		guard ran.code != 0 else { return nil }
		let said = ran.out.split(separator: "\n").last.map(String.init) ?? ""
		return "plugin: claude plugin \(step.joined(separator: " ")) exited \(ran.code)" + (said.isEmpty ? "" : ", " + said)
	}

	public static func switched(_ plugin: String, _ file: String) -> Bool? {
		(Base.json(file)["enabledPlugins"] as? Json)?[plugin] as? Bool
	}

	public static func installed(_ plugin: String, _ root: String) -> String? {
		let entries = (Base.json(Base.claude + "/plugins/installed_plugins.json")["plugins"] as? Json)?[plugin] as? [Json] ?? []
		return (entries.first { $0["projectPath"] as? String == root } ?? entries.first { $0["scope"] as? String == "user" })?["version"] as? String
	}

	public static func generated(_ plugin: String) -> String? {
		Base.json(Base.plugin + "/" + folder(plugin) + "/.claude-plugin/plugin.json")["version"] as? String
	}

	public static func drift(_ plugin: String, _ root: String, _ carried: String) -> String? {
		let held = installed(plugin, root), made = generated(plugin)
		guard held != carried || made != carried else { return nil }
		return "\(plugin) is installed as \(held ?? "nothing") and generated as \(made ?? "nothing") while this checkout carries \(carried)"
	}

	public static func install(_ host: String, _ carried: String, _ suite: Suite) -> Int32 {
		let fm = FileManager.default
		let main = suite.plugins[0]
		switch host {
		case "claude":
			guard Base.run("claude", ["--version"]).code == 0 else { return Base.fail("claude is missing") }
			plugins(Base.plugin, carried, suite)
			var steps = [["marketplace", "add", Base.plugin], ["marketplace", "update", "slycbar"]]
			for plugin in suite.plugins {
				steps += [["install", plugin, "--scope", "user"], ["update", plugin, "--scope", "user"]]
			}
			for step in steps {
				if let failed = claude(step) { return Base.fail(failed) }
			}
			let user = Base.claude + "/settings.json"
			for on in suite.on where switched(on, user) != true {
				if let failed = claude(["enable", on, "--scope", "user"]) { return Base.fail(failed) }
			}
			if let stale = suite.plugins.compactMap({ drift($0, "", carried) }).first { return Base.fail("plugin: claude ran every step and \(stale)") }
			Base.say(suite.done(carried))
			return 0
		case "codex", "chatgpt":
			skills(Base.home + "/.agents/" + Side.name, suite.carried)
			let path = Base.home + "/.codex/hooks.json"
			let merged = merge(path) { all in
				var events = all["hooks"] as? Json ?? [:]
				for (event, groups) in suite.hooks(host, main) {
					let kept = (events[event] as? [Json] ?? []).filter { group in
						!(group["hooks"] as? [Json] ?? []).contains { ($0["command"] as? String ?? "").hasPrefix(Side.bin + " ") || ($0["command"] as? String ?? "").hasPrefix(Base.home + "/.local/bin/slybar ") }
					}
					events[event] = kept + (groups as? [Json] ?? [])
				}
				all["hooks"] = events
			}
			guard merged else { return Base.fail("\(path) is not json and is left as it is") }
		case "gemini":
			guard Base.shell("command -v gemini") == 0 else { return Base.fail("gemini is missing") }
			let dir = Base.home + "/.slycbar/gemini-" + Side.name
			try? fm.createDirectory(atPath: dir + "/hooks", withIntermediateDirectories: true)
			skills(dir, suite.carried)
			Base.write(dir + "/hooks/hooks.json", Base.text(["hooks": suite.hooks(host, main)] as Json, pretty: true))
			Base.write(dir + "/gemini-extension.json", Base.text(["name": Side.name, "version": String(carried.dropFirst()), "description": suite.abouts[main] ?? ""] as Json, pretty: true))
			Base.run("gemini", ["extensions", "uninstall", Side.name])
			guard Base.run("gemini", ["extensions", "install", dir, "--consent"]).code == 0 else { return Base.fail("gemini extensions install \(dir) failed") }
		case "opencode":
			skills(Base.home + "/.config/opencode/" + Side.name, suite.carried)
		case "desktop":
			break
		case "antigravity":
			skills(Base.home + "/.gemini/config/" + Side.name, suite.carried)
		case "cursor":
			let dir = Base.home + "/.cursor/plugins/local/" + Side.name
			try? fm.createDirectory(atPath: dir + "/.cursor-plugin", withIntermediateDirectories: true)
			skills(dir, suite.carried)
			Base.write(dir + "/.cursor-plugin/plugin.json", Base.text(["name": Side.name, "displayName": Side.name, "version": String(carried.dropFirst()), "description": suite.abouts[main] ?? "", "author": ["name": "Slytech"]] as Json, pretty: true))
		default:
			return Base.fail("no host is \(host)", 2)
		}
		guard Index.open()?.exec("INSERT INTO hosts (host, version, at) VALUES (?, ?, ?) ON CONFLICT (host) DO UPDATE SET version = excluded.version, at = excluded.at", [Side.name + ":" + host, carried, Tasks.stamp()]) == true else { return Base.fail("plugin: no store at \(Index.database)") }
		Base.say("installed \(Side.name) \(carried) for \(host)")
		return 0
	}
}

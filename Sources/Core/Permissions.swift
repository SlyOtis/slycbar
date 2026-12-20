import Foundation
import Kit

/// The per project permissions and plugins `slyed project on` writes into `<root>/.claude/settings.local.json`,
/// and the record of what it wrote, so `slyed project off` removes only that.
enum Permissions {
	struct Managed: Equatable {
		var allow: [String] = []
		var plugins: [String] = []
	}

	static let removals = ["rm", "rm -f", "rm -r", "rm -rf", "rm -fr", "rmdir"]

	static func grants(_ root: String) -> [String] {
		["Bash(git rm:*)"] + removals.map { "Bash(\($0) \(root)/*)" }
	}

	static func managed(_ root: String) -> Managed {
		let held = Tasks.facts(of: root)["managed"] as? Json ?? [:]
		return Managed(allow: held["allow"] as? [String] ?? [], plugins: held["plugins"] as? [String] ?? [])
	}

	static func choice(_ root: String, _ named: [String: String]) -> (plugins: [String], reply: String?)? {
		let held = Tasks.facts(of: root)
		var plugins = held["plugins"] as? [String] ?? []
		if let given = named["plugins"] {
			plugins = given.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
			guard plugins.allSatisfy({ $0.contains("@") }) else { return nil }
		}
		return (plugins.filter { $0 != Tools.full }, named["reply"] ?? held["reply"] as? String)
	}

	static func store(_ root: String, _ plugins: [String], _ reply: String?, _ managed: Managed) -> Bool {
		var facts: Json = ["plugins": plugins, "managed": ["allow": managed.allow, "plugins": managed.plugins] as Json]
		if let reply { facts["reply"] = reply }
		return Tasks.facts(put: facts, of: root)
	}

	/// True when switching on would change the file: an allow entry or a chosen plugin it does not hold yet.
	static func pending(_ settings: String, _ root: String, _ plugins: [String]) -> Bool {
		let file = Base.json(settings)
		let allow = (file["permissions"] as? Json)?["allow"] as? [Any] ?? []
		let enabled = file["enabledPlugins"] as? Json ?? [:]
		return grants(root).contains { entry in !allow.contains { $0 as? String == entry } } || plugins.contains { enabled[$0] == nil }
	}

	/// Merges the grants and the chosen plugins into the settings, or takes out what `managed` says slyed wrote.
	static func write(_ all: inout Json, _ root: String, _ plugins: [String], _ managed: inout Managed, on: Bool) {
		var permissions = all["permissions"] as? Json ?? [:]
		var allow = permissions["allow"] as? [Any] ?? []
		var enabled = all["enabledPlugins"] as? Json ?? [:]
		if on {
			for entry in grants(root) where !allow.contains(where: { $0 as? String == entry }) {
				allow.append(entry)
				if !managed.allow.contains(entry) { managed.allow.append(entry) }
			}
			for plugin in plugins where enabled[plugin] == nil {
				enabled[plugin] = true
				if !managed.plugins.contains(plugin) { managed.plugins.append(plugin) }
			}
		} else {
			allow.removeAll { entry in managed.allow.contains { entry as? String == $0 } }
			for plugin in managed.plugins where enabled[plugin] as? Bool == true {
				enabled[plugin] = nil
			}
			managed = Managed()
		}
		permissions["allow"] = allow.isEmpty ? nil : allow
		all["permissions"] = permissions.isEmpty ? nil : permissions
		all["enabledPlugins"] = enabled.isEmpty ? nil : enabled
	}
}

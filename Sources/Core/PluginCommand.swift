import Foundation
import Kit
import Store

extension Tools {
	static func plugin(_ args: [String], _ side: Side) -> Int32 {
		let carried = version()
		let cli = side.rawValue
		let usage = "usage: \(cli) plugin install [" + hosts.map { "--" + $0 }.joined(separator: "] [") + "]|status" + (side == .slycbar ? "|on|off [--root path] [--session id]" : "")
		switch args.first ?? "status" {
		case "on" where side == .slycbar, "off" where side == .slycbar:
			let (named, _) = Memory.options(Array(args.dropFirst()))
			if let sid = named["session"] { return Side.session(.slycbar, sid, on: args[0] == "on") }
			let folder = named["root"].map(Memory.absolute) ?? FileManager.default.currentDirectoryPath
			return Side.folder(.slycbar, Consent.root(folder) ?? folder, on: args[0] == "on")
		case "install":
			var picked = args.dropFirst().map { String($0.dropFirst(2)) }
			guard args.dropFirst().allSatisfy({ $0.hasPrefix("--") }), picked.allSatisfy(hosts.contains) else { return Base.fail(usage, 2) }
			if picked.isEmpty {
				let found = hosts.filter(Tools.found)
				let flags = "pass " + hosts.map { "--" + $0 }.joined(separator: ", ") + " to pick"
				guard !found.isEmpty else { return Base.fail("none of \(hosts.joined(separator: ", ")) is found on this machine, \(flags)") }
				picked = found
				if found.count > 1 {
					guard isatty(0) != 0, isatty(2) != 0 else { return Base.fail("\(found.joined(separator: ", ")) are installed, \(flags)", 2) }
					for (at, host) in found.enumerated() {
						FileHandle.standardError.write(Data("\(at + 1)  \(host)\n".utf8))
					}
					FileHandle.standardError.write(Data("install for which, numbers separated by spaces, or all: ".utf8))
					let words = (readLine() ?? "").replacingOccurrences(of: ",", with: " ").split(separator: " ").map(String.init)
					if !words.contains("all") {
						picked = words.compactMap { Int($0) }.filter { $0 >= 1 && $0 <= found.count }.map { found[$0 - 1] }
						guard !picked.isEmpty, picked.count == words.count else { return Base.fail("no host was picked, \(flags)", 2) }
					}
				}
			}
			for host in picked {
				let code = install(host, carried, side)
				if code != 0 { return code }
			}
			return 0
		case "status":
			guard let store = Index.open() else { return Base.fail("plugin: no store at \(Index.database)") }
			let installed = Dictionary(store.rows("SELECT host, version FROM hosts").map { ($0.text(0), $0.text(1)) }) { $1 }
			let root = Consent.root(FileManager.default.currentDirectoryPath) ?? FileManager.default.currentDirectoryPath
			let known = owned(side).contains { generated($0) != nil || Tools.installed($0, root) != nil }
			guard installed.keys.contains(where: { $0.hasPrefix(cli + ":") }) || known else { return Base.fail("the \(cli) plugin is not installed, run \(cli) plugin install") }
			if known {
				func word(_ held: Bool?) -> String { held.map { $0 ? "on" : "off" } ?? "unset" }
				for plugin in owned(side) {
					let here = switched(plugin, root + "/.claude/settings.local.json") ?? switched(plugin, root + "/.claude/settings.json")
					Base.say("\(plugin)  installed \(Tools.installed(plugin, root) ?? "nothing")  generated \(generated(plugin) ?? "nothing")  user \(word(switched(plugin, Base.claude + "/settings.json")))  project \(word(here)) in \(root)")
				}
				let stale = owned(side).compactMap { drift($0, root, carried) }
				guard stale.isEmpty else { return Base.fail(stale.joined(separator: "\n") + "\nrun \(cli) plugin install --claude") }
				Base.say("the \(cli) plugin \(carried) is current for claude")
			}
			for host in hosts where host != "claude" {
				guard let version = installed[cli + ":" + host] else { continue }
				guard version == carried else { return Base.fail("the \(cli) plugin installed for \(host) is \(version), this checkout carries \(carried), run \(cli) plugin install --\(host)") }
				Base.say("the \(cli) plugin \(carried) is current for \(host)")
			}
			return 0
		default:
			return Base.fail(usage, 2)
		}
	}
}

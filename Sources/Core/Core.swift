import Foundation
import Store

public enum Core {
	static let usage = "usage: slybar open|state|refresh [email]|use <email>|login|forget <email>|resources|scan|diagnose|free <target>...|warp [email] [display]|changes <path> [display]|impact [display|live|fill]|widget|edit <path> [line] [end]|review <id|-> [status|wait [seconds]|verify|put]|mcp|compare <path> <path>|server <path> [install]|settings [key [value]]|tasks <command>|agents <command>|memory <command>|ask <question> [--kind k,k] [--top n] [--json]|changelog [<range>|<command>]|design [<command>]|scout [<command>]|project [<command>]|index <command>|graph <command>|box <command>|loop <command>|store start|stop|status [--json]|evaluate [<command>]|plugin install [--claude] [--codex] [--gemini] [--opencode] [--desktop] [--chatgpt] [--antigravity] [--cursor]|status|install|guard [sizes|registry|pr <body-file> [--title text]]|improve [--since <days>] [--plan]|improve history [<run>]|compress wrap -- <command>|compress get <id>|compress stats|compress discover [--since days] [dir]|statusline|space <command>"

	public static func reading(_ store: Store) {
		Index.opened = store
	}

	public static func run(_ args: [String]) -> Int32 {
		Base.prepare()
		let rest = Array(args.dropFirst())
		switch args.first ?? "" {
		case "open": return Tools.open()
		case "state": return State.state()
		case "refresh": return Accounts.refresh(rest.first ?? "")
		case "use": return rest.isEmpty ? Base.fail(usage, 2) : Accounts.use(rest[0])
		case "login": return Accounts.login()
		case "forget": return rest.isEmpty ? Base.fail(usage, 2) : Accounts.forget(rest[0])
		case "resources": return State.resources()
		case "scan": return State.space()
		case "diagnose": return State.diagnose()
		case "free": return State.free(rest)
		case "warp": return Warp.warp(rest.first ?? "", rest.count > 1 ? rest[1] : "1")
		case "impact": return Warp.impact(rest.first ?? "1")
		case "changes": return rest.isEmpty ? Base.fail(usage, 2) : Warp.changes(rest[0], rest.count > 1 ? rest[1] : "1")
		case "widget": return Tools.widget()
		case "edit": return Tools.edit(rest)
		case "review": return Review.review(rest)
		case "compare": return Review.compare(rest)
		case "mcp": return Review.mcp()
		case "server": return Tools.server(rest)
		case "settings": return Tools.settings(rest)
		case "plugin": return Tools.plugin(rest)
		case "tasks": return Tasks.run(rest)
		case "agents": return Agents.run(rest)
		case "memory": return Memory.run(rest)
		case "ask": return Retrieve.run(rest)
		case "changelog": return Changelog.run(rest)
		case "design": return Design.run(rest)
		case "scout": return Scout.run(rest)
		case "project": return Consent.run(rest)
		case "index": return Index.run(rest)
		case "graph": return Graph.run(rest)
		case "box": return Boxes.run(rest)
		case "loop": return Loop.run(rest)
		case "store": return Database.run(rest)
		case "evaluate": return Scout.evaluate(rest)
		case "improve": return Improve.run(rest)
		case "guard": return Guard.run(rest)
		case "compress": return Compress.run(rest)
		case "install": return Install.install()
		default: return Base.fail(usage, 2)
		}
	}
}

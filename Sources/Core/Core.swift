import Foundation
import Kit
import SlycbarCore
import Store

public enum Core {
	static let usages: [Side: String] = [
		.slycbar: "usage: slycbar open|state|refresh [email]|use <email>|login|forget <email>|subscriptions [--json]|resources|scan|diagnose|free <target>...|warp [email] [display]|impact [display|live|fill]|widget|agents <command>|settings [key [value]]|plugin install [--claude] [--codex] [--gemini] [--opencode] [--desktop] [--chatgpt] [--antigravity] [--cursor]|plugin status|plugin on|off [--root path] [--session id]|install|guard|statusline|space <command>",
		.slyed: "usage: slyed edit <path> [line] [end]|changes <path> [display]|review <id|-> [status|wait [seconds]|verify|put]|mcp|compare <path> <path>|server <path> [install]|settings [key [value]]|tasks <command>|continue|memory <command>|ask <question> [--kind k,k] [--top n] [--json]|changelog [<range>|<command>]|design [<command>]|scout [<command>]|pulls [<command>]|project [<command>]|index <command>|graphs [<terms>]|code selector <selector>|graph <command>|box <command>|loop <command>|store start|stop|status [--json]|migrate|evaluate [<command>]|plugin install [--claude] [--codex] [--gemini] [--opencode] [--desktop] [--chatgpt] [--antigravity] [--cursor]|plugin status|install [--cutover]|guard [sizes|registry|pr <body-file> [--title text]]|improve [--since <days>] [--plan]|improve history [<run>]|compress wrap -- <command>|compress get <id>|compress stats|compress discover [--since days] [dir]",
	]

	public static func reading(_ store: Store) {
		Index.opening = { Tools.take($0, []) }
		Index.opened = store
	}

	public static func run(_ args: [String], as side: Side) -> Int32 {
		let command = args.first ?? ""
		let rest = Array(args.dropFirst())
		if let owner = Side.of(command), owner != side { return Side.forward(owner, args) }
		if side == .slycbar, command == "guard", !rest.isEmpty { return Side.forward(.slyed, args) }
		Index.opening = { Tools.take($0, []) }
		Base.prepare()
		let usage = usages[side] ?? ""
		let code = switch command {
		case "open": Tools.open()
		case "state": State.state()
		case "refresh": Accounts.refresh(rest.first ?? "")
		case "use": rest.isEmpty ? Base.fail(usage, 2) : Accounts.use(rest[0])
		case "login": Accounts.login()
		case "forget": rest.isEmpty ? Base.fail(usage, 2) : Accounts.forget(rest[0])
		case "subscriptions": Subscriptions.run(rest)
		case "resources": State.resources()
		case "scan": State.space()
		case "diagnose": State.diagnose()
		case "free": State.free(rest)
		case "warp": Warp.warp(rest.first ?? "", rest.count > 1 ? rest[1] : "1")
		case "impact": Warp.impact(rest.first ?? "1")
		case "changes": rest.isEmpty ? Base.fail(usage, 2) : Warp.changes(rest[0], rest.count > 1 ? rest[1] : "1")
		case "widget": Tools.widget()
		case "agents": Agents.run(rest)
		case "edit": Tools.edit(rest)
		case "review": Review.review(rest)
		case "compare": Review.compare(rest)
		case "mcp": Review.mcp()
		case "server": Tools.server(rest)
		case "settings": Tools.settings(rest)
		case "plugin": Tools.plugin(rest, side)
		case "tasks": Tasks.run(rest)
		case "continue": Tasks.resume(rest)
		case "memory": Memory.run(rest)
		case "ask": Retrieve.run(rest)
		case "changelog": Changelog.run(rest)
		case "design": Design.run(rest)
		case "scout": Scout.run(rest)
		case "pulls": Pulls.run(rest)
		case "project": Consent.run(rest)
		case "index": Index.run(rest)
		case "code": Code.run(rest)
		case "graph": Graph.run(rest)
		case "graphs": Graphs.run(rest)
		case "box": Boxes.run(rest)
		case "loop": Loop.run(rest)
		case "store": Database.run(rest)
		case "evaluate": Scout.evaluate(rest)
		case "improve": Improve.run(rest)
		case "guard": side == .slycbar ? Guard.machine() : Guard.run(rest)
		case "compress": Compress.run(rest)
		case "install": side == .slycbar ? (rest.isEmpty ? Install.slycbar() : Base.fail(usage, 2)) : rest.allSatisfy({ $0 == "--cutover" }) ? Install.install(cutover: rest.contains("--cutover")) : Base.fail(usage, 2)
		case "help", "--help", "-h": { () -> Int32 in Base.say(usage); return 0 }()
		default: Base.fail(usage, 2)
		}
		return code == 0 && (Index.opened?.refused == true || Index.graphed?.refused == true) ? 1 : code
	}
}

import Foundation
import Kit
import Store

public enum Core {
	static let usage = "usage: slyed edit <path> [line] [end]|changes <path> [display]|warp [email] [display]|review <id|-> [status|wait [seconds]|verify|put]|mcp|compare <path> <path>|server <path> [install]|settings [key [value]]|tasks <command>|agents prompt <agent> <text>|continue|memory <command>|ask <question> [--kind k,k] [--top n] [--json]|changelog [<range>|<command>]|design [<command>]|scout [<command>]|pulls [<command>]|project [<command>]|index <command>|graphs [<terms>]|code selector <selector>|graph <command>|box <command>|loop <command>|store start|stop|status [--json]|migrate|evaluate [<command>]|plugin install [--claude] [--codex] [--gemini] [--opencode] [--desktop] [--chatgpt] [--antigravity] [--cursor]|plugin status|install [--cutover]|guard [sizes|registry|pr <body-file> [--title text]]|improve [--since <days>] [--plan]|improve history [<run>]|compress wrap -- <command>|compress get <id>|compress stats|compress discover [--since days] [dir]"

	public static func reading(_ store: Store) {
		Index.opening = { Tools.take($0, []) }
		Index.opened = store
	}

	public static func run(_ args: [String]) -> Int32 {
		let command = args.first ?? ""
		let rest = Array(args.dropFirst())
		if Side.of(command, rest) == .slycbar { return Side.forward(.slycbar, args) }
		Index.opening = { Tools.take($0, []) }
		Base.prepare()
		let code = switch command {
		case "warp": Warp.warp(rest.first ?? "", rest.count > 1 ? rest[1] : "1")
		case "changes": rest.isEmpty ? Base.fail(usage, 2) : Warp.changes(rest[0], rest.count > 1 ? rest[1] : "1")
		case "agents": Agents.run(rest)
		case "edit": Tools.edit(rest)
		case "review": Review.review(rest)
		case "compare": Review.compare(rest)
		case "mcp": Review.mcp()
		case "server": Tools.server(rest)
		case "settings": Tools.settings(rest)
		case "plugin": Tools.plugin(rest, suite)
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
		case "guard": Guard.run(rest)
		case "compress": Compress.run(rest)
		case "install": rest.allSatisfy({ $0 == "--cutover" }) ? Install.install(cutover: rest.contains("--cutover")) : Base.fail(usage, 2)
		case "help", "--help", "-h": { () -> Int32 in Base.say(usage); return 0 }()
		default: Base.fail(usage, 2)
		}
		return code == 0 && (Index.opened?.refused == true || Index.graphed?.refused == true) ? 1 : code
	}
}

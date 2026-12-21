import Foundation
import Kit

public enum SlycbarCore {
	static let usage = "usage: slycbar open|state|refresh [email]|use <email>|login|forget <email>|subscriptions [--json|refresh]|resources|scan|diagnose|free <target>...|widget|agents <command>|settings [key [value]]|plugin install [--claude] [--codex] [--gemini] [--opencode] [--desktop] [--chatgpt] [--antigravity] [--cursor]|plugin status|plugin on|off [--root path] [--session id]|install|uninstall|pack <dir>|guard|statusline|space <command>"

	public static func run(_ args: [String]) -> Int32 {
		let command = args.first ?? ""
		let rest = Array(args.dropFirst())
		if Side.of(command, rest) == .slyed { return Side.forward(.slyed, args) }
		if command == "guard", !rest.isEmpty { return Side.forward(.slyed, args) }
		Index.opening = { Tools.take($0) }
		Base.prepare()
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
		case "widget": Tools.widget()
		case "agents": Agents.run(rest)
		case "settings": Tools.settings(rest)
		case "plugin": plugin(rest)
		case "guard": Guard.machine()
		case "install": rest.isEmpty ? Install.slycbar() : Base.fail(usage, 2)
		case "uninstall": Install.uninstall()
		case "pack": rest.count == 1 ? Install.pack(rest[0]) : Base.fail(usage, 2)
		case "help", "--help", "-h": { () -> Int32 in Base.say(usage); return 0 }()
		default: Base.fail(usage, 2)
		}
		return code == 0 && (Index.opened?.refused == true || Index.graphed?.refused == true) ? 1 : code
	}
}

import Foundation
import Kit
import Store

// Where on a running page a task points: a `target` node per picked element, the task `targets` it, a `runs in`
// edge to the `tab` and a `served by` edge to the `process` the picker reported, and on read the tab and the
// process found live for its url.
enum Targets {
	static let browsers = ["slyb", "zen", "brave", "chrome", "arc", "safari", "firefox"]
	static let scripted: [(browser: String, app: String)] = [("brave", "Brave Browser"), ("chrome", "Google Chrome"), ("arc", "Arc"), ("safari", "Safari")]
	static let reported: Set<String> = ["zen", "firefox"]
	static let local: Set<String> = ["localhost", "127.0.0.1", "::1", "0.0.0.0"]

	struct Tab {
		var browser: String
		var window: String
		var tab: String
		var title: String
		var url: String
	}

	struct Listener {
		var pid: Int
		var command: String
	}

	struct Live {
		var ports: [Int: Listener] = [:]
		var folders: [Int: String] = [:]
		var tabs: [Tab] = []
	}

	struct Held {
		var task: Int
		var id: String
		var attrs: Json
		var tab: Json
		var process: Json
	}

	static func said(_ held: Json, _ key: String) -> String {
		(held[key] as? String) ?? (held[key] as? Int).map(String.init) ?? ""
	}

	static func port(_ url: String) -> Int? {
		guard let parts = URLComponents(string: url), let scheme = parts.scheme, parts.host != nil else { return nil }
		return parts.port ?? (scheme == "https" ? 443 : 80)
	}

	static func route(_ url: String) -> String {
		let path = URLComponents(string: url)?.path ?? ""
		return path.isEmpty ? "/" : path
	}

	static func local(_ url: String) -> Bool {
		guard let host = URLComponents(string: url)?.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]")) else { return false }
		return local.contains(host) || host.hasSuffix(".localhost")
	}

	// The page a url is, scheme, host, port and path, the query and the fragment aside.
	static func page(_ url: String) -> String {
		guard let parts = URLComponents(string: url), let scheme = parts.scheme?.lowercased(), let host = parts.host?.lowercased() else { return url }
		let path = parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path
		return scheme + "://" + (local.contains(host) ? "localhost" : host) + ":" + String(port(url) ?? 0) + path
	}

	// Every TCP port a process of this user listens on, from one lsof read.
	static func listening() -> [Int: Listener] {
		var found: [Int: Listener] = [:]
		var pid = 0
		var command = ""
		for line in Base.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"]).out.split(separator: "\n") {
			switch line.first {
			case "p": pid = Int(line.dropFirst()) ?? 0
			case "c": command = String(line.dropFirst())
			case "n":
				if let colon = line.lastIndex(of: ":"), let at = Int(line[line.index(after: colon)...]), found[at] == nil { found[at] = Listener(pid: pid, command: command) }
			default: break
			}
		}
		return found
	}

	// The working folder of each process, from one lsof read, as the project folder it sits in.
	static func folders(_ pids: [Int]) -> [Int: String] {
		guard !pids.isEmpty else { return [:] }
		var found: [Int: String] = [:]
		var pid = 0
		for line in Base.run("/usr/sbin/lsof", ["-a", "-d", "cwd", "-Fpn", "-p", pids.map(String.init).joined(separator: ",")]).out.split(separator: "\n") {
			if line.hasPrefix("p") { pid = Int(line.dropFirst()) ?? 0 }
			if line.hasPrefix("n"), pid > 0 { found[pid] = Index.root(String(line.dropFirst())) }
		}
		return found
	}

	static func command(_ pid: Int) -> String {
		Base.run("/usr/sbin/lsof", ["-a", "-d", "cwd", "-Fc", "-p", String(pid)]).out.split(separator: "\n").first { $0.hasPrefix("c") }.map { String($0.dropFirst()) } ?? ""
	}

	static func script(_ app: String) -> String {
		let indexed = app == "Safari"
		return """
		set sep to ASCII character 9
		set nl to ASCII character 10
		set out to ""
		tell application "\(app)"
			set w to 0
			repeat with win in windows
				set w to w + 1
				set t to 0
				repeat with one in tabs of win
					set t to t + 1
					set out to out & w & sep & \(indexed ? "t" : "(id of one as text)") & sep & (URL of one as text) & sep & (\(indexed ? "name" : "title") of one as text) & nl
				end repeat
			end repeat
		end tell
		return out
		"""
	}

	// The open tabs of slyb through its cli, and of Brave, Chrome, Arc and Safari through AppleScript, read only for the
	// apps that run; nothing is focused or changed.
	static func tabs() -> [Tab] {
		var found: [Tab] = []
		let slyb = Base.run("slyb", ["tab", "get", "--json"])
		if slyb.code == 0, let listed = (try? JSONSerialization.jsonObject(with: Data(slyb.out.utf8))) as? [Json] {
			found += listed.map { Tab(browser: "slyb", window: said($0, "space"), tab: said($0, "id"), title: said($0, "title"), url: said($0, "url")) }
		}
		let running = Set(Base.run("/bin/ps", ["-axo", "comm="]).out.split(separator: "\n").map { ($0.trimmingCharacters(in: .whitespaces) as NSString).lastPathComponent })
		for one in scripted where running.contains(one.app) {
			for line in Base.run("/usr/bin/osascript", ["-e", script(one.app)]).out.split(separator: "\n") {
				let cells = line.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
				if cells.count == 4 { found.append(Tab(browser: one.browser, window: cells[0], tab: cells[1], title: cells[3], url: cells[2])) }
			}
		}
		return found
	}

	// The targets of one task, or of every task, with the tab and the process last reported for each, in one query.
	static func held(_ graph: GraphStore, _ project: Int, task: Int? = nil) -> [Held] {
		let bound = "SELECT b.attrs::text FROM edges r JOIN nodes b ON b.project = r.project AND b.kind = r.target_kind AND b.id = r.target WHERE r.project = e.project AND r.source_kind = 'target' AND r.source = t.id AND r.rel = $3::text ORDER BY r.seq DESC LIMIT 1"
		return graph.rows("SELECT e.source, t.id, t.attrs::text, coalesce((\(bound)), '{}'), coalesce((\(bound.replacingOccurrences(of: "$3", with: "$4"))), '{}') FROM edges e JOIN nodes t ON t.project = e.project AND t.kind = 'target' AND t.id = e.target WHERE e.project = $1::int AND e.source_kind = 'task' AND ($2::text IS NULL OR e.source = $2::text) AND e.rel = 'targets' AND e.target_kind = 'target' ORDER BY e.source::int, e.seq", [project, task.map(String.init), "runs in", "served by"]).map {
			Held(task: Int($0.text(0)) ?? 0, id: $0.text(1), attrs: Base.parse($0.text(2)) ?? [:], tab: Base.parse($0.text(3)) ?? [:], process: Base.parse($0.text(4)) ?? [:])
		}
	}

	// What `rows --keys targets` prints for a task: url, route, selector, source, rect, browser, tab and pid of each target.
	static func row(_ one: Held) -> Json {
		["url": said(one.attrs, "url"), "route": said(one.attrs, "route"), "selector": said(one.attrs, "selector"), "source": said(one.attrs, "source"), "rect": said(one.attrs, "rect"), "browser": said(one.tab, "browser"), "tab": said(one.tab, "tab"), "pid": said(one.process, "pid")]
	}

	// One target as it stands now: the tabs open on its page, the process listening on its port, or gone.
	static func resolve(_ one: Held, _ live: Live) -> Json {
		let url = said(one.attrs, "url")
		var tabs: [Json] = live.tabs.filter { page($0.url) == page(url) }.map { ["browser": $0.browser, "window": $0.window, "tab": $0.tab, "title": $0.title, "url": $0.url, "live": true] }
		if reported.contains(said(one.tab, "browser")) {
			tabs.append(["browser": said(one.tab, "browser"), "window": said(one.tab, "window"), "tab": said(one.tab, "tab"), "title": said(one.tab, "title"), "url": said(one.tab, "url"), "live": false])
		}
		var process: Any = NSNull()
		if local(url), let at = port(url), let held = live.ports[at] {
			process = ["pid": held.pid, "command": held.command, "port": at, "folder": live.folders[held.pid] ?? ""] as Json
		}
		let gone = process is NSNull && !tabs.contains { $0["live"] as? Bool == true }
		return ["id": one.id, "url": url, "route": said(one.attrs, "route"), "selector": said(one.attrs, "selector"), "source": said(one.attrs, "source"), "rect": said(one.attrs, "rect"), "styles": said(one.attrs, "styles"), "shot": said(one.attrs, "shot"), "tabs": tabs, "process": process, "reported": ["tab": one.tab, "process": one.process] as Json, "gone": gone]
	}

	static func target(_ args: [String]) -> Int32 {
		let (named, rest) = Memory.options(args)
		let usage = "usage: slybar tasks target <id> --url <u> --selector <s> [--source <file:line>] [--browser <b> --tab <t> --pid <p>] [--rect <x,y,width,height>] [--styles <digest>] [--shot <png>]"
		guard rest.count == 1, let url = named["url"], let selector = named["selector"]?.trimmingCharacters(in: .whitespacesAndNewlines), !selector.isEmpty else { return Base.fail(usage, 2) }
		guard port(url) != nil else { return Base.fail("target: --url \(url) is not a url with a scheme and a host", 2) }
		let browser = named["browser"] ?? ""
		guard browser.isEmpty || browsers.contains(browser) else { return Base.fail("target: --browser \(browser) is none of " + browsers.joined(separator: " "), 2) }
		guard (named["tab"] ?? "").isEmpty || !browser.isEmpty else { return Base.fail("target: --tab names a tab of the --browser it is in", 2) }
		guard named["pid"].map({ Int($0) != nil }) ?? true else { return Base.fail("target: --pid is a process id", 2) }
		guard named["rect"].map({ rect in rect.split(separator: ",").count == 4 && rect.split(separator: ",").allSatisfy { Double($0.trimmingCharacters(in: .whitespaces)) != nil } }) ?? true else { return Base.fail("target: --rect is x,y,width,height, four numbers", 2) }
		guard let file = Tasks.find(rest[0]), let store = Tasks.store(), let graph = Index.graph() else { return Tasks.missing(rest[0]) }
		let project = Tasks.project
		let task = Tasks.row(file)
		var source = named["source"] ?? ""
		if source.isEmpty, let found = Code.located(store, project, Tasks.main, selector).first {
			source = "\(found.path):\(found.line)"
			Base.say("source: \(source) from the index, \(found.found.joined(separator: " "))")
		}
		let id = String(Index.digest(Data((page(url) + "\n" + selector).utf8)).prefix(12))
		var attrs: Json = ["url": url, "route": route(url), "selector": selector, "source": source]
		for key in ["rect", "styles", "shot"] { if let value = named[key], !value.isEmpty { attrs[key] = value } }
		var nodes = [GraphNode(project, "target", id, attrs: Base.text(attrs))]
		var edges = [GraphEdge(project, "task", task, "targets", "target", id, origin: Tasks.origin, by: Tasks.agent)]
		var drops: [Drop] = []
		if !browser.isEmpty {
			let tab = named["tab"] ?? ""
			let node = browser + ":" + tab
			nodes.append(GraphNode(project, "tab", node, attrs: Base.text(["browser": browser, "window": "", "tab": tab, "title": "", "url": url] as Json)))
			edges.append(GraphEdge(project, "target", id, "runs in", "tab", node, origin: Tasks.origin, by: Tasks.agent))
			drops.append(Drop(project, sourceKind: "target", sources: [id], rels: ["runs in"]))
		}
		if let pid = named["pid"].flatMap({ Int($0) }) {
			nodes.append(GraphNode(project, "process", String(pid), attrs: Base.text(["pid": pid, "command": command(pid), "port": port(url) ?? 0, "folder": folders([pid])[pid] ?? ""] as Json)))
			edges.append(GraphEdge(project, "target", id, "served by", "process", pid, origin: Tasks.origin, by: Tasks.agent))
			drops.append(Drop(project, sourceKind: "target", sources: [id], rels: ["served by"]))
		}
		guard graph.write(drop: drops, add: edges, put: nodes) else { return Base.fail("target: the graph store did not take the target: " + graph.error, 4) }
		Tasks.event(store, project, task, "edge", "targets", nil, id)
		Tasks.revise(task, "target", nil, url + " " + selector)
		Base.say("task \(rest[0]): target \(id) \(url) \(selector)" + (source.isEmpty ? ", no source found in the index" : " at \(source)"))
		return 0
	}

	static func located(_ args: [String]) -> Int32 {
		let (named, rest) = Memory.options(args)
		guard rest.count == 1 else { return Base.fail("usage: slybar tasks where <id> [--json]", 2) }
		guard let file = Tasks.find(rest[0]), Tasks.store() != nil, let graph = Index.graph() else { return Tasks.missing(rest[0]) }
		let held = held(graph, Tasks.project, task: Tasks.row(file))
		var live = Live()
		if !held.isEmpty {
			live.ports = listening()
			live.folders = folders(Array(Set(held.compactMap { port(said($0.attrs, "url")) }.compactMap { live.ports[$0]?.pid })))
			live.tabs = tabs()
		}
		let found = held.map { resolve($0, live) }
		if named["json"] != nil {
			Base.say(Base.text(found))
			return 0
		}
		if found.isEmpty { Base.say("task \(rest[0]): no target; slybar tasks target \(rest[0]) --url <u> --selector <s> adds one") }
		for one in found {
			let source = one["source"] as? String ?? ""
			Base.say("target \(one["id"] as? String ?? "")\t\(one["url"] as? String ?? "")\t\(one["selector"] as? String ?? "")\t\(source.isEmpty ? "-" : source)")
			for tab in one["tabs"] as? [Json] ?? [] {
				Base.say("  tab\t\(said(tab, "browser"))\twindow \(said(tab, "window"))\ttab \(said(tab, "tab"))\t\(said(tab, "title"))\t" + (tab["live"] as? Bool == true ? "live" : "reported"))
			}
			if let process = one["process"] as? Json {
				Base.say("  process\t\(said(process, "pid"))\t\(said(process, "command"))\tport \(said(process, "port"))\t\(said(process, "folder"))")
			}
			if one["gone"] as? Bool == true { Base.say("  gone") }
		}
		return 0
	}
}

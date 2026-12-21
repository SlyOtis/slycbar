import Foundation
import Store

public enum Agents {
	static let usage = "usage: slycbar agents list|get <agent>|read <agent> [lines]|wait <agent> <working|blocked|idle>... [seconds]|explain <agent>"
	static let promptUsage = "usage: slyed agents prompt <agent> <text>"
	static let states = ["working", "blocked", "idle"]
	static let marker = "Idle check from Slyed"
	public static let asking = marker + ", not from the user. This session has been idle a while. Answer in one line and nothing else, starting with waiting: and what it waits on from the user, or in use:, or done:."

	public struct Check: Equatable {
		public let asked: Double
		public let state: String
		public let what: String
		public let at: Double

		public var text: String {
			let clock = DateFormatter()
			clock.dateFormat = "HH:mm"
			let when = " · " + clock.string(from: Date(timeIntervalSince1970: state.isEmpty ? asked : at))
			switch state {
			case "waiting": return "waiting on the user" + (what.isEmpty ? "" : ": " + what) + when
			case "in use", "done": return state + (what.isEmpty ? "" : ": " + what) + when
			default: return "asked, no answer yet" + when
			}
		}
	}

	public struct One {
		let pid: Int
		public let id: String
		public let name: String
		let dir: String
		let status: String
		public let socket: String
		let log: String
		var said: [String] = []
		var open: [(String, String)] = []
		var act = ""
		var dialog = ""
		var check: Check?

		var state: String {
			if !dialog.isEmpty { return "blocked" }
			if !open.isEmpty { return "blocked" }
			if status == "busy" { return "working" }
			return status == "idle" ? "idle" : "blocked"
		}

		var why: String {
			if !dialog.isEmpty { return "its last turn ends in \(dialog), which waits on the user" }
			if !open.isEmpty { return open.map(\.0).joined(separator: ", ") + " has no answer after it" + (status == "busy" ? ", and work still runs in the background" : ", the session reports \(status)") }
			if status == "busy" { return "the session reports busy" + (act.isEmpty ? "" : ", last " + act) }
			return status == "idle" ? "the session reports idle and no question is open" : "the session reports \(status)"
		}
	}

	public static func all() -> [One] {
		let fm = FileManager.default
		var found: [One] = []
		for name in ((try? fm.contentsOfDirectory(atPath: Base.sessions)) ?? []).sorted() where name.hasSuffix(".json") {
			let manifest = Base.json(Base.sessions + "/" + name)
			guard let pid = manifest["pid"] as? Int, Base.alive(pid), let id = manifest["sessionId"] as? String else { continue }
			let dir = manifest["cwd"] as? String ?? ""
			var log = ""
			for project in (try? fm.contentsOfDirectory(atPath: Base.claude + "/projects")) ?? [] {
				let path = Base.claude + "/projects/" + project + "/" + id + ".jsonl"
				if fm.fileExists(atPath: path) {
					log = path
					break
				}
			}
			var one = One(pid: pid, id: id, name: manifest["name"] as? String ?? (dir as NSString).lastPathComponent, dir: dir, status: manifest["status"] as? String ?? "idle",
				socket: manifest["messagingSocketPath"] as? String ?? "", log: log)
			read(&one)
			one.check = check(one.log)
			found.append(one)
		}
		return found
	}

	static func read(_ one: inout One) {
		guard let handle = FileHandle(forReadingAtPath: one.log) else { return }
		let size = handle.seekToEndOfFile()
		handle.seek(toFileOffset: size > 900000 ? size - 900000 : 0)
		let lines = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n")
		handle.closeFile()
		let label = try? NSRegularExpression(pattern: "^(Q\\d+)[,:.]?\\s*(.*)$", options: [.anchorsMatchLines])
		for line in lines where line.contains("\"type\":\"assistant\"") || line.contains("\"type\":\"user\"") {
			guard let entry = Base.parse(String(line)), let role = entry["type"] as? String else { continue }
			let message = (entry["message"] as? Json)?["content"]
			let content = message as? [Json] ?? []
			if role == "user" {
				one.dialog = ""
				let said = (message as? String ?? content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: " ")).lowercased()
				guard !said.isEmpty, !said.hasPrefix("<") else { continue }
				one.open.removeAll { said.range(of: "\\b" + $0.0.lowercased() + "\\b", options: .regularExpression) != nil }
				continue
			}
			guard role == "assistant" else { continue }
			for block in content {
				if block["type"] as? String == "text", let text = block["text"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
					one.said.append(text)
					for match in label?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
						guard let name = Range(match.range(at: 1), in: text), let words = Range(match.range(at: 2), in: text) else { continue }
						one.open.removeAll { $0.0 == String(text[name]) }
						one.open.append((String(text[name]), String(text[words])))
					}
				}
				if block["type"] as? String == "tool_use", let tool = block["name"] as? String {
					let input = block["input"] as? Json ?? [:]
					let subject = (input["file_path"] ?? input["command"] ?? input["description"] ?? input["pattern"] ?? "") as? String ?? ""
					one.act = tool + (subject.isEmpty ? "" : " " + (subject.split(separator: "\n").first.map(String.init) ?? "").prefix(120))
					one.dialog = ["AskUserQuestion", "ExitPlanMode"].contains(tool) ? tool : ""
				}
			}
		}
		one.said = Array(one.said.suffix(40))
	}

	public static func check(_ log: String) -> Check? {
		guard let handle = FileHandle(forReadingAtPath: log) else { return nil }
		let size = handle.seekToEndOfFile()
		handle.seek(toFileOffset: size > 600000 ? size - 600000 : 0)
		let lines = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n")
		handle.closeFile()
		let stamp = ISO8601DateFormatter()
		stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		var found: Check?
		for line in lines where line.contains("\"type\":\"assistant\"") || line.contains("\"type\":\"user\"") {
			guard let entry = Base.parse(String(line)), let role = entry["type"] as? String else { continue }
			let at = (entry["timestamp"] as? String).flatMap { stamp.date(from: $0) }?.timeIntervalSince1970 ?? 0
			let message = (entry["message"] as? Json)?["content"]
			let content = message as? [Json] ?? []
			let texts = content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }
			if role == "user" {
				let said = message as? String ?? texts.joined(separator: "\n")
				guard !said.isEmpty else { continue }
				found = said.contains(marker) ? Check(asked: at, state: "", what: "", at: 0) : nil
				continue
			}
			guard role == "assistant", let asked = found, asked.state.isEmpty else { continue }
			for row in texts.joined(separator: "\n").split(separator: "\n") {
				let said = row.trimmingCharacters(in: CharacterSet(charactersIn: " \t`*-_>"))
				guard let state = ["waiting", "in use", "done"].first(where: { said.lowercased().hasPrefix($0) }) else { continue }
				let rest = said.dropFirst(state.count)
				let what = (rest.firstIndex(of: ":").map { rest[rest.index(after: $0)...] } ?? rest).trimmingCharacters(in: CharacterSet(charactersIn: " \t`*_"))
				found = Check(asked: asked.asked, state: state, what: String(what.prefix(160)), at: at)
				break
			}
		}
		return found
	}

	static func find(_ key: String) -> One? {
		let agents = all()
		return agents.first { $0.name == key } ?? agents.first { String($0.pid) == key } ?? agents.first { $0.id.hasPrefix(key) }
	}

	static func held(_ one: One) -> String {
		let top = Base.run("/usr/bin/git", ["worktree", "list", "--porcelain"], dir: one.dir).out.split(separator: "\n").first.map(String.init) ?? ""
		guard top.hasPrefix("worktree ") else { return "" }
		guard let store = Index.open(), let project = Index.project(store, String(top.dropFirst(9))) else { return "" }
		return Tasks.sessions(project, [one.name, one.id]).filter { held in !store.rows("SELECT 1 FROM tasks WHERE project_id = ? AND id = ? AND status != 'done'", [project, held.task]).isEmpty }.map { String($0.task) }.joined(separator: " ")
	}

	public static func post(_ path: String, _ text: String) -> Bool {
		let fd = socket(AF_UNIX, SOCK_STREAM, 0)
		guard fd >= 0 else { return false }
		defer { close(fd) }
		var address = sockaddr_un()
		address.sun_family = sa_family_t(AF_UNIX)
		let bytes = Array(path.utf8)
		guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return false }
		withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
		let joined = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
		guard joined == 0 else { return false }
		let line = Array((text.replacingOccurrences(of: "\n", with: " ⏎ ") + "\n").utf8)
		return write(fd, line, line.count) == line.count
	}

	static func row(_ one: One) -> String {
		let tasks = held(one)
		return "\(one.name)\t\(one.state)\t\(one.pid)\t\(one.dir)\t\(tasks.isEmpty ? "no task" : "tasks " + tasks)\t\(one.check?.text ?? "")"
	}

	public static func run(_ args: [String]) -> Int32 {
		let rest = Array(args.dropFirst())
		switch args.first ?? "list" {
		case "list":
			let agents = all()
			guard !agents.isEmpty else {
				Base.say("no session is running")
				return 0
			}
			for one in agents.sorted(by: { (states.firstIndex(of: $0.state) == 1 ? 0 : 1, $0.name) < (states.firstIndex(of: $1.state) == 1 ? 0 : 1, $1.name) }) {
				Base.say(row(one))
			}
			return 0
		case "get", "explain", "read", "prompt", "wait":
			guard let key = rest.first else { return Base.fail(args[0] == "prompt" ? promptUsage : usage, 2) }
			guard let one = find(key) else { return Base.fail("agent \(key): no running session has that name, pid or session id", 2) }
			return act(args[0], one, Array(rest.dropFirst()))
		default:
			return Base.fail(usage, 2)
		}
	}

	static func act(_ verb: String, _ one: One, _ rest: [String]) -> Int32 {
		switch verb {
		case "get":
			Base.say(row(one))
			Base.say("session: \(one.id)")
			Base.say("log: \(one.log)")
			for question in one.open {
				Base.say("open: \(question.0) \(question.1)")
			}
			return 0
		case "explain":
			Base.say("\(one.name): \(one.state), \(one.why)")
			return 0
		case "read":
			let count = rest.first.flatMap { Int($0) } ?? 3
			Base.say(one.said.suffix(max(1, count)).joined(separator: "\n\n"))
			return 0
		case "prompt":
			let text = rest.joined(separator: " ")
			guard !text.isEmpty else { return Base.fail(promptUsage, 2) }
			guard !one.socket.isEmpty, post(one.socket, text) else { return Base.fail("agent \(one.name): its session takes no message, nothing sent") }
			Base.say("sent to \(one.name)")
			return 0
		case "wait":
			var wanted = rest
			var limit = 600.0
			if let last = wanted.last, let seconds = Double(last) {
				limit = seconds
				wanted.removeLast()
			}
			guard !wanted.isEmpty, wanted.allSatisfy(states.contains) else { return Base.fail(usage, 2) }
			let until = Base.now + limit
			while true {
				guard let now = find(String(one.pid)) else {
					Base.say("\(one.name): its session ended")
					return 4
				}
				if wanted.contains(now.state) {
					Base.say("\(now.name): \(now.state), \(now.why)")
					return 0
				}
				if Base.now >= until {
					Base.say("\(now.name): still \(now.state) after \(Int(limit)) seconds, \(now.why)")
					return 3
				}
				Thread.sleep(forTimeInterval: 2)
			}
		default:
			return Base.fail(usage, 2)
		}
	}
}

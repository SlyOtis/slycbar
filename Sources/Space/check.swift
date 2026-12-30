import Foundation

extension Space {
	static func level(_ name: String) -> Int? {
		var v: Int32 = 0
		var n = MemoryLayout<Int32>.size
		return sysctlbyname(name, &v, &n, nil, 0) == 0 ? Int(v) : nil
	}

	static func probe(_ path: String, _ bytes: Int) -> [Check]? {
		var dir = path
		while !folder(dir), dir != "/" { dir = dirname(dir) }
		var s = statfs()
		guard statfs(dir, &s) == 0, let ncpu = level("hw.ncpu"), let used = level("kern.memorystatus_level") else { return nil }
		let load = lines(sh("ps", ["-A", "-o", "%cpu="]).out)
		guard ncpu > 0, !load.isEmpty else { return nil }
		let free = Int(s.f_bavail) * Int(s.f_bsize) / 1024
		let disk = (free - bytes / 1024) / 1024
		let mem = 100 - used
		let cpu = Int(load.reduce(0.0) { $0 + num(at(words($1), 0)) } / Double(ncpu))
		let least = Int(env("SPACE_MIN_FREE_MB", "2048")) ?? 2048
		let most = Int(env("SPACE_MAX_MEM", "90")) ?? 90
		let busy = Int(env("SPACE_MAX_CPU", "90")) ?? 90
		return [
			Check(name: "disk", value: disk, limit: least, over: disk < least),
			Check(name: "mem", value: mem, limit: most, over: mem > most),
			Check(name: "cpu", value: cpu, limit: busy, over: cpu > busy),
		]
	}

	static func check(_ a: [String]) -> Int32 {
		if at(a, 0) == "-h" || at(a, 0) == "--help" {
			err("""
			slycbar space check [path] [bytes]

			Reads free disk, memory used and cpu used once and prints one tab separated row each: name, value, limit and
			ok or over. disk is the megabytes free on the volume of path (home when none is given) after bytes are written
			there, over when under SPACE_MIN_FREE_MB (2048); mem is the percent of memory used, over when above
			SPACE_MAX_MEM (90); cpu is the percent of all cores used, over when above SPACE_MAX_CPU (90). Exits 0 when all
			three are ok, 1 when any is over and 2 when a source cannot be read.

			""")
			return 2
		}
		guard let rows = probe(at(a, 0).isEmpty ? env("HOME", NSHomeDirectory()) : a[0], Int(at(a, 1)) ?? 0) else {
			err("slycbar space check: df, sysctl or ps read nothing\n")
			return 2
		}
		for r in rows { put("\(r.name)\t\(r.value)\t\(r.limit)\t\(r.over ? "over" : "ok")\n") }
		return rows.contains { $0.over } ? 1 : 0
	}

	static func free(_ a: [String]) -> Int32 {
		var kinds = "orphan,stale,cache,redundant,data,running,rogue"
		var i = 0
		var bad = false
		while i < a.count {
			if a[i] == "--kind" {
				kinds = at(a, i + 1)
				i += 2
			} else {
				bad = true
				break
			}
		}
		if bad || isatty(0) == 1 {
			err("""
			slycbar space candidates | slycbar space free [--kind orphan,stale,cache,redundant,data,running,rogue]

			Reads the rows slycbar space candidates prints, kind, kb, action, target, why and group, and prints one block per
			group of things that belong together, the easiest to remove first and what loses the most last: the group and
			what removing it costs on a line, a blank line, then each reason with its size, equal reasons counted as one,
			directly followed by its own commands, one kill for every process, one rm for every path and each command of a
			tool, every command on its own line, and a blank line. Nothing else is printed.

			""")
			return 2
		}
		let groups = Space.costs
		var rank: [String: Int] = [:]
		var cost: [String: String] = [:]
		for (n, g) in groups.enumerated() {
			rank[g.0] = n + 1
			cost[g.0] = g.1
		}
		let want = Set(kinds.isEmpty ? [] : cut(kinds, by: 44))
		var sorted: [(rank: Int, size: String, line: String)] = []
		for l in lines(String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)) {
			let v = l.isEmpty ? [] : tabs(l)
			guard v.count >= 5, want.contains(v[0]) else { continue }
			let g = v.count >= 6 && !v[5].isEmpty ? v[5] : v[0]
			let kb = num(v[1])
			let r = rank[g] ?? 999
			let inverse = f("%012ld", Int(999999999999 - kb))
			sorted.append((r, inverse, "\(r)\t\(inverse)\t\(v[2])\t\(v[3])\t\(g)\t\(Int(kb))\t\(v[4])\t\(cost[g] ?? "")"))
		}
		sorted.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.size != $1.size ? before($0.size, $1.size) : before($0.line, $1.line) }

		var group = ""
		var note = ""
		var order: [String] = []
		var kb: [String: Double] = [:]
		var count: [String: Int] = [:]
		var mem: [String: Bool] = [:]
		var cmds: [String: String] = [:]
		var seen: Set<String> = []
		func flush() {
			if order.isEmpty { return }
			var s = "== \(group)\(note.isEmpty ? "" : ": \(note)")\n\n"
			for w in order {
				let k = kb[w] ?? 0
				var size = k >= 1048576 ? f(", %.1fG", k / 1048576) : k >= 1024 ? f(", %.0fM", k / 1024) : ""
				if !size.isEmpty, mem[w] == true { size += " of memory" }
				let n = count[w] ?? 0
				s += "  \(n > 1 ? "\(n) × " : "")\(w)\(size)\n\(cmds[w] ?? "")\n"
			}
			put(s)
			order = []
			kb = [:]
			count = [:]
			mem = [:]
			cmds = [:]
		}
		for e in sorted {
			let v = tabs(e.line)
			let action = at(v, 2)
			if at(v, 4) != group {
				flush()
				group = at(v, 4)
				note = at(v, 7)
			}
			guard let t = command(action, at(v, 3)) else { continue }
			guard seen.insert(action + "\t" + at(v, 3)).inserted else { continue }
			let w = at(v, 6)
			if count[w] == nil { order.append(w) }
			count[w, default: 0] += 1
			kb[w, default: 0] += num(at(v, 5))
			mem[w] = action == "kill" || at(v, 4) == "containers" || at(v, 4) == "open applications"
			cmds[w, default: ""] += t + "\n"
		}
		flush()
		return 0
	}
}

extension Space {
	static let costs: [(String, String)] = [
		("processes", "nothing is lost, each starts again when it is needed"),
		("servers", "the server stops, it is started again with its recipe"),
		("containers", "the container stops, its volumes and data stay"),
		("open applications", "the application quits, it opens again when it is asked for"),
		("sessions", "the session ends, its transcript stays and claude --continue resumes it"),
		("rogue sessions", "the session ends, its transcript stays and claude --continue resumes it from ghostty"),
		("trash", "already thrown away"),
		("temp files", "left behind by a program that is done with them"),
		("logs", "the history in them is gone, programs write new ones"),
		("package caches", "downloaded again on the next install or build"),
		("browser caches", "downloaded again on the next run"),
		("tool caches", "rebuilt by the tool on its next run"),
		("app caches", "rebuilt by the application when it runs next, it starts slower once"),
		("docker", "images and layers are pulled or built again"),
		("git objects", "nothing is lost, git packs what it keeps"),
		("dumps", "a crash or a profile run writes a new one, a database dump is gone for good"),
		("snapshots", "the local snapshot is gone, what is on the backup disk stays"),
		("worktrees", "the branch keeps every commit"),
		("build folders", "built again on the next build"),
		("toolchains and images", "downloaded again when something asks for them"),
		("models", "downloaded again from where it came from, a model trained or tuned here is gone for good"),
		("applications", "installed again from its source, settings under Library stay"),
		("browser profiles", "the logins in them are gone"),
		("transcripts", "the session can no longer be resumed"),
		("projects", "cloned again from the remote"),
		("installers", "downloaded again if the source still has them"),
		("emulators", "the saved state is gone"),
		("device backups", "the backup of the device is gone for good"),
		("open worktrees", "uncommitted changes and commits no branch holds are gone for good"),
		("docker volumes", "the data in them is gone"),
		("files", "gone for good"),
		("folders", "gone for good"),
		("large folders", "gone for good unless something builds or downloads it again"),
		("recent large folders", "written lately or too large to tell, gone for good unless something builds or downloads it again"),
		("large folders in use", "a process or a claude session works in it now, that work breaks and the folder is gone for good"),
		("unpushed projects", "work that is on no remote is gone for good"),
		("", ""),
	]

	public struct Group {
		public let name: String
		public let cost: String
		public let kb: Int
		public let count: Int
		public let command: String
		public let targets: [String]
	}

	public static func command(_ action: String, _ target: String) -> String? {
		switch action {
		case "kill":
			var t = target
			while t.hasSuffix(" ") { t.removeLast() }
			return "kill " + t
		case "rm":
			return "rm -rf \"" + target.replacingOccurrences(of: "\"", with: "\\\"") + "\""
		case "run":
			return target
		default:
			return nil
		}
	}

	public static func groups(_ rows: [Row]) -> [Group] {
		var order: [String] = []
		var held: [String: [Row]] = [:]
		for r in rows {
			if held[r.group] == nil { order.append(r.group) }
			held[r.group, default: []].append(r)
		}
		let cost = Dictionary(costs, uniquingKeysWith: { a, _ in a })
		var out: [Group] = []
		for name in order {
			var seen: Set<String> = []
			var cmds: [String] = []
			var targets: [String] = []
			for r in held[name] ?? [] {
				guard let c = command(r.action, r.target), seen.insert(c).inserted else { continue }
				cmds.append(c)
				targets.append(r.target)
			}
			guard !cmds.isEmpty else { continue }
			out.append(Group(name: name, cost: cost[name] ?? "", kb: (held[name] ?? []).reduce(0) { $0 + $1.kb }, count: cmds.count, command: cmds.joined(separator: "\n"), targets: targets))
		}
		return out.sorted { $0.kb != $1.kb ? $0.kb > $1.kb : before($0.name, $1.name) }
	}
}

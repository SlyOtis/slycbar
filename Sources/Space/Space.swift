import Foundation

public enum Space {
	public struct Row {
		public let kind: String
		public let kb: Int
		public let action: String
		public let target: String
		public let why: String
		public let group: String

		public init(kind: String, kb: Int, action: String, target: String, why: String, group: String? = nil) {
			self.kind = kind
			self.kb = kb
			self.action = action
			self.target = target
			self.why = why
			self.group = group ?? kind
		}

		var line: String { "\(kind)\t\(kb)\t\(action)\t\(target)\t\(why)\t\(group)\n" }
	}

	public struct Check {
		public let name: String
		public let value: Int
		public let limit: Int
		public let over: Bool

		public init(name: String, value: Int, limit: Int, over: Bool) {
			self.name = name
			self.value = value
			self.limit = limit
			self.over = over
		}
	}

	public static func run(_ args: [String]) -> Int32 {
		do { return try route(args) } catch let h as Halt { return h.code } catch { return 1 }
	}

	public static func check(path: String, bytes: Int) -> [Check]? { probe(path, bytes) }

	public static func running() -> [Row] {
		let w = Work()
		w.quiet = true
		var rows: [Row] = []
		try? w.running { rows.append($0) }
		return rows
	}

	public static func candidates(days: Int?, each: ((Row) -> Void)? = nil) -> [Row] {
		var rows: [Row] = []
		_ = scan(days: days) {
			rows.append($0)
			each?($0)
		}
		return rows
	}

	public static func scan(days: Int?, _ each: (Row) -> Void) -> Bool {
		let w = Work()
		w.quiet = true
		do {
			try w.candidates(days.map { "\($0)" } ?? "", each)
			return true
		} catch {
			return false
		}
	}

	static func usage() -> Halt {
		err("""
		slycbar space all                 disk, then memory and cpu, one pass
		slycbar space disk                free space, home, library, the usual suspects, docker, models, simulators, trash, installers
		slycbar space build [days]        build artifacts under ~/Projects, largest first, stale when the project is untouched for days (60)
		slycbar space mem                 swap, pressure, load, the heaviest processes, dev servers, orphans, claude sessions with their tree
		slycbar space candidates [days] [--json]   one tab separated row per thing that can go: kind (orphan, stale, cache, redundant, data), kb, action, target, why, group, with every docker image no container uses, every ollama, hugging face and lm studio model, every model file over 500M and every folder over 1G in home, /private/tmp, the per-user temp folder and /Users/Shared as a row of its own, one in use under large folders in use; pipe it to slycbar space free, or with --json one array of objects with those keys
		slycbar space running             what runs now, read without a disk walk and without starting orbstack: idle and rogue claude sessions, listening servers, lost processes, what closed sessions left by the space_guard log, duplicates, processes over 150M, headless browsers, open applications, containers, orbstack; pipe it to slycbar space free
		slycbar space pause               stop every claude session and its process tree except the one asking, with kill -STOP
		slycbar space resume              continue what pause stopped

		""")
		return Halt(code: 2)
	}

	static func route(_ a: [String]) throws -> Int32 {
		let days = at(a, 1)
		switch at(a, 0) {
		case "running":
			try Work().running { put($0.line) }
		case "pause":
			return try Work().pause()
		case "resume":
			return Work().resume()
		case "all":
			let w = Work()
			try w.disk()
			w.mem()
		case "disk":
			try Work().disk()
		case "build":
			guard days.isEmpty || Int(days) != nil else { throw usage() }
			_ = Work().build(days, show: true)
		case "mem":
			Work().mem()
		case "candidates":
			let json = a.contains("--json")
			let days = a.dropFirst().first { $0 != "--json" } ?? ""
			guard days.isEmpty || Int(days) != nil else { throw usage() }
			let w = Work()
			w.quiet = true
			if json {
				var rows: [[String: Any]] = []
				try w.candidates(days) { rows.append(["kind": $0.kind, "kb": $0.kb, "action": $0.action, "target": $0.target, "why": $0.why, "group": $0.group]) }
				put(String(decoding: try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .withoutEscapingSlashes]), as: UTF8.self) + "\n")
			} else {
				try w.candidates(days) { put($0.line) }
			}
		case "check":
			return check(Array(a.dropFirst()))
		case "free":
			return free(Array(a.dropFirst()))
		case "log":
			return Work().record(Array(a.dropFirst()))
		default:
			throw usage()
		}
		return 0
	}
}

final class Work {
	static let artifacts = "node_modules|target|\\.svelte-kit|dist|build|\\.gradle|\\.next|\\.nuxt|\\.turbo|\\.vite|DerivedData|\\.parcel-cache|vendor|\\.build|\\.output|\\.angular|\\.expo|__pycache__|\\.venv|\\.mypy_cache|\\.pytest_cache|\\.ruff_cache|\\.tox|zig-cache|\\.zig-cache|zig-out|_build|\\.dart_tool|cmake-build-[^/]*|\\.cxx"
	static let caches: Set<String> = [".turbo", ".parcel-cache", ".vite", ".svelte-kit", ".nuxt", ".angular", ".expo", ".mypy_cache", ".pytest_cache", ".ruff_cache", ".tox", "zig-cache", ".zig-cache", ".dart_tool", "__pycache__"]
	static let dev = "vite|esbuild|air$|go-build|go run|cargo run|rust-analyzer|gopls|tsserver|playwright|chrome-headless|remote-debugging-port|pnpm dlx|npm exec|mcp|pagecast|nimpress dev|storybook|webpack|tailwindcss|ollama|whisper"
	static let system = re("^(/Applications/|/System/|/Library/|/usr/libexec/|/usr/sbin/|/usr/bin/|/sbin/|/bin/|<defunct>|[(]|-?(/bin/)?(zsh|bash|sh|login)( |$))")

	let home = env("HOME", NSHomeDirectory())
	let projects: String
	let limit: Double
	let rss: Int
	let stale: Int
	let orphan: Int
	let idle: Int
	let unused: Int
	let log: String
	let cache: String
	let fresh: String
	let paused: String
	let now = Int(Date().timeIntervalSince1970)
	var quiet = false
	var read = false
	var sizes: [(kb: String, path: String)] = []
	var known: [String: String] = [:]
	var active: [String] = []
	var guarded: Set<String> = []
	var claimed: [String] = []
	var sought: DispatchGroup?
	var caught = ""
	let big: Int
	let model: Int
	let outside: [String]

	init() {
		big = Int(env("SPACE_LARGE_MB", "1024")) ?? 1024
		model = Int(env("SPACE_MODEL_MB", "500")) ?? 500
		var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
		let user = confstr(_CS_DARWIN_USER_TEMP_DIR, &buf, buf.count) > 0 ? dirname(real(String(cString: buf))) : ""
		outside = (ProcessInfo.processInfo.environment["SPACE_OUTSIDE"].map { cut($0, by: 58) } ?? ["/private/tmp", user, "/Users/Shared"]).filter { !$0.isEmpty && folder($0) }
		projects = env("SPACE_PROJECTS", home + "/Projects")
		limit = Double(env("SPACE_DU_TIMEOUT", "60")) ?? 60
		rss = Int(env("SPACE_RSS_MB", "150")) ?? 150
		stale = Int(env("SPACE_STALE_DAYS", "60")) ?? 60
		orphan = Int(env("SPACE_ORPHAN_MIN", "30")) ?? 30
		idle = Int(env("SPACE_IDLE_HOURS", "6")) ?? 6
		unused = Int(env("SPACE_UNUSED_DAYS", "14")) ?? 14
		log = env("SPACE_LOG", home + "/.claude/space-n-resources.log")
		cache = env("SPACE_CACHE", env("TMPDIR", "/tmp") + "/space-n-resources.du")
		fresh = env("SPACE_CACHE_MIN", "30")
		paused = env("TMPDIR", "/tmp") + "/space-n-resources.paused"
	}

	var clock = Date()

	/// With SPACE_TRACE set, the seconds each part of the scan took, on stderr.
	func lap(_ part: String) {
		guard ProcessInfo.processInfo.environment["SPACE_TRACE"] != nil else { return }
		err(f("%6.1fs  %@\n", Date().timeIntervalSince(clock), part))
		clock = Date()
	}

	func note(_ s: String) {
		if !quiet { err(s + "\n") }
	}

	func section(_ s: String) { put("\n== \(s)\n") }

	func size(_ path: String) -> String { sh("du", ["-sk", path], limit: limit).out }

	func human(_ l: [String]) -> String {
		l.map {
			let w = words($0)
			let k = num(at(w, 0))
			let rest = w.dropFirst().joined(separator: " ")
			return (k >= 1048576 ? f("%6.1fG  ", k / 1048576) : f("%6.0fM  ", k / 1024)) + rest + "\n"
		}.joined()
	}

	func cwd(_ pid: String) -> String {
		lines(sh("lsof", ["-a", "-p", pid, "-d", "cwd", "-Fn"]).out).filter { $0.hasPrefix("n") }.map { String($0.dropFirst()) }.joined(separator: "\n")
	}

	func moved(_ dir: String) -> Int? {
		let name = String(String.UnicodeScalarView(dir.unicodeScalars.map { s in
			s.isASCII && (CharacterSet.alphanumerics.contains(s)) ? s : "-"
		}))
		return glob(home + "/.claude/projects/" + name, ".jsonl").compactMap { stamp($0) }.max()
	}
}

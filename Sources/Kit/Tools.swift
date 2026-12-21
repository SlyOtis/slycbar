import Foundation
import Store

public enum Tools {
	public static let defaults: Json = ["font": "Liga Roboto Mono", "ligatures": true, "smoothing": true, "traces": true, "accent": "#b4632f", "read": "#56a8f5", "edited": "#ef8221", "wrote": "#6aab73",
		"context.compact": 400000.0, "context.clear": 150000.0, "agents": true, "meters": true, "stats": true, "warp": true, "chat": true, "graph": false, "drawing": false, "hide.answered": true, "sounds": true, "idle.ask": 30.0, "width": 214.0, "scale": 1.1, "split.preview": 0.5, "split.sides": 0.5, "split.review": 0.5, "split.board": 0.5, "zoom": 1.2, "accept": "cmd+return", "reject": "opt+return", "ask": "ctrl+return",
		"bare": false, "workers": 3.0, "claude.program": "claude", "model.judge": "haiku", "model.planner": "haiku,sonnet,opus", "model.lead": "haiku,sonnet,opus", "model.tester": "haiku,sonnet,opus", "model.worker": "haiku,sonnet,opus", "model.reviewer": "haiku,sonnet,opus", "ollama.address": "http://127.0.0.1:11434", "ollama.context": 32768.0,
		"timeout.planner": 10.0, "timeout.lead": 10.0, "timeout.tester": 10.0, "timeout.worker": 60.0, "timeout.reviewer": 15.0, "timeout.grace": 30.0, "loop.sendbacks": 5.0, "loop.runs": 0.0,
		"memory.owner": "Martin Ottersland", "memory.jobs": 6.0, "memory.batch": 12.0, "memory.roots": Base.home + "/Projects", "memory.state": Base.claude + "/state/memory", "memory.table": false,
		"vectors": true, "vectors.address": "http://127.0.0.1:11434", "vectors.model": "nomic-embed-text", "vectors.memory": true, "vectors.tasks": false, "vectors.symbols": false, "vectors.design": false]

	public static func standard(_ key: String) -> Any? {
		defaults[key] ?? (key.hasPrefix("zoom.code.") || key.hasPrefix("zoom.preview.") ? 1.0 as Any? : key.hasPrefix("split.") ? 0.5 as Any? : nil)
	}

	public static func stored(_ key: String) -> String? {
		Index.open()?.rows("SELECT value FROM settings WHERE key = ?", [key]).first?.text(0)
	}

	public static func text(_ key: String) -> String {
		stored(key).flatMap { $0.isEmpty ? nil : $0 } ?? defaults[key] as? String ?? ""
	}

	public static func number(_ key: String) -> Double {
		stored(key).flatMap { Double($0) } ?? defaults[key] as? Double ?? 0
	}

	public static func flag(_ key: String) -> Bool {
		stored(key).map { $0 == "true" } ?? defaults[key] as? Bool ?? false
	}
}

extension Tools {
	public static func running() -> Bool {
		Base.alive(Int(State.feed("pid").body) ?? 0)
	}

	public static func settings(_ args: [String]) -> Int32 {
		guard let store = Index.open() else { return Base.fail("settings: no store at \(Index.database)") }
		var stored: Json = [:]
		for row in store.rows("SELECT key, value FROM settings") {
			let kind = Tools.standard(row.text(0))
			if kind is Bool {
				stored[row.text(0)] = row.text(1) == "true"
			} else if kind is Double {
				stored[row.text(0)] = Double(row.text(1))
			} else {
				stored[row.text(0)] = row.text(1)
			}
		}
		guard let key = args.first else {
			Base.say(Base.text(defaults.merging(stored) { _, set in set }, pretty: true))
			return 0
		}
		guard let standard = Tools.standard(key) else { return Base.fail("unknown setting \(key), one of " + defaults.keys.sorted().joined(separator: ", ")) }
		guard args.count > 1 else {
			Base.say(Base.text(["value": stored[key] ?? standard]))
			return 0
		}
		if standard is Bool {
			guard args[1] == "true" || args[1] == "false" else { return Base.fail("\(key) is true or false") }
			stored[key] = args[1] == "true"
		} else if standard is Double {
			guard let number = Double(args[1]) else { return Base.fail("\(key) is a number") }
			stored[key] = number
		} else if (standard as? String)?.hasPrefix("#") == true {
			guard args[1].range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil else { return Base.fail("\(key) is a colour as #rrggbb") }
			stored[key] = args[1].lowercased()
		} else {
			stored[key] = args[1...].joined(separator: " ")
		}
		let at = ISO8601DateFormatter()
		at.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		let kept = "\(stored[key] ?? "")" != "\(standard)"
		guard kept ? store.exec("INSERT INTO settings (key, value, at) VALUES (?, ?, ?) ON CONFLICT (key) DO UPDATE SET value = excluded.value, at = excluded.at", [key, "\(stored[key] ?? "")", at.string(from: Date())]) : store.exec("DELETE FROM settings WHERE key = ?", [key]) else { return Base.fail("settings: \(key) was not stored, \(store.error)") }
		Base.say(Base.text(defaults.merging(stored) { _, set in set }, pretty: true))
		return 0
	}

	/// A store that is not the home store, read without its own cache, is a scratch store: the legacy files of the real home are not read into it.
	public static func apart(_ path: String, _ env: [String: String] = Base.env, _ home: String = Base.home) -> Bool {
		env["SLYCBAR_CACHE"] == nil && (env["SLYCBAR_DB"] != nil || path != home + "/.slycbar/slycbar.db")
	}

	/// The legacy files of the machine, and the facts of each root a side passes with the flattening it reads them by.
	public static func take(_ store: Store, facts roots: [String] = [], _ flat: (Any, [String]) -> [[Any?]] = { _, _ in [] }) {
		guard !store.held else { return }
		let fm = FileManager.default
		let stamp = Tasks.stamp()
		let keys = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"]
		let folder = (store.path as NSString).deletingLastPathComponent
		let apart = Tools.apart(store.path)
		let marked = Set(store.rows("SELECT path FROM legacy_files").map { $0.text(0) })
		var legacy: [(path: String, table: String, sql: String, rows: [[Any?]])] = []
		let usage = "INSERT INTO account_usage (\(Accounts.usageColumns)) SELECT " + (1...17).map { "?\($0)" }.joined(separator: ", ") + " WHERE EXISTS (SELECT 1 FROM accounts WHERE email = ?1) ON CONFLICT DO NOTHING"
		let facts = "INSERT INTO project_facts (project_id, key, name, kind, value) VALUES ((SELECT id FROM projects WHERE root = ?), ?, ?, ?, ?) ON CONFLICT DO NOTHING"
		var sources: [(String, String, String)] = [
			(folder + "/hosts.json", "hosts", "INSERT INTO hosts (host, version, at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING"),
			(folder + "/settings.json", "settings", "INSERT INTO settings (key, value, at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING"),
			(Base.cache + "/impact.json", "transcript_tallies", "INSERT INTO transcript_tallies (path, size, changed, input, cache_write, cache_read, output) VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING"),
			(Base.tray + "/accounts.json", "accounts", "INSERT INTO accounts (email, name, org, plan) VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING"),
			(Base.tray + "/usage.json", "account_usage", usage),
			(Base.tray + "/active", "accounts.active", "UPDATE accounts SET active = true WHERE email = ? AND NOT EXISTS (SELECT 1 FROM accounts WHERE active)"),
		]
		for root in roots {
			sources.append((root + "/.claude/slyed.json", "project_facts", facts))
		}
		for (path, table, sql) in sources where fm.fileExists(atPath: path) && !marked.contains(path) && !(apart && path.hasPrefix(Base.cache)) {
			let lines = table == "accounts.active" ? Base.read(path).split(separator: "\n").map(String.init) : []
			guard let read = table == "accounts.active" ? (lines.count > 1 ? [lines[1]: lines[0]] : [:]) : Base.parse(Base.read(path)) else {
				FileHandle.standardError.write(Data("store: \(path) is not json and is left as it is\n".utf8))
				continue
			}
			var rows: [[Any?]] = []
			for (key, value) in read.sorted(by: { $0.key < $1.key }) {
				switch table {
				case "hosts":
					if let version = value as? String { rows.append([key, version, stamp]) }
				case "accounts":
					guard let one = value as? Json else { continue }
					rows.append([key, one["name"] as? String ?? key, one["org"] as? String ?? "", one["plan"] as? String ?? ""])
				case "account_usage":
					guard let one = value as? Json else { continue }
					rows.append(Accounts.values(key, one))
				case "accounts.active":
					rows.append([key])
				case "project_facts":
					rows += flat(value, []).map { [((path as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent, key] + $0 }
				case "settings":
					guard let kind = Tools.standard(key) else { continue }
					var typed: Any?
					if kind is Bool {
						typed = (value as? NSNumber)?.boolValue
					} else if kind is Double {
						typed = (value as? NSNumber)?.doubleValue
					} else {
						typed = value as? String
					}
					if let typed, "\(typed)" != "\(kind)" { rows.append([key, "\(typed)", stamp]) }
				case "transcript_tallies":
					let stamped = ((value as? Json)?["stamp"] as? String ?? "").split(separator: " ").compactMap { Int($0) }
					guard stamped.count == 2 else { continue }
					rows.append([key, stamped[0], stamped[1]] + keys.map { ((value as? Json)?[$0] as? NSNumber)?.doubleValue ?? 0 })
				default:
					continue
				}
			}
			legacy.append((path, table, sql, rows))
		}
		var taken: [String: Int] = [:]
		guard store.transaction({
			for one in legacy where store.rows("SELECT 1 FROM legacy_files WHERE path = ?", [one.path]).isEmpty {
				if one.table == "project_facts" {
					store.exec("INSERT INTO projects (root, state, at) VALUES (?, '', ?) ON CONFLICT DO NOTHING", [((one.path as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent, stamp])
				}
				store.many(one.sql, one.rows)
				store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [one.path, stamp])
				taken[one.path] = one.rows.count
			}
		}) else {
			FileHandle.standardError.write(Data("store: the legacy files failed, \(store.error)\n".utf8))
			return
		}
		for one in legacy where taken[one.path] != nil {
			FileHandle.standardError.write(Data("store: \(one.path) taken in, \(taken[one.path] ?? 0) rows into \(one.table)\n  rm \(one.path)\n".utf8))
		}
		for name in apart ? [] : ["resources", "space", "doctor"] {
			let path = Base.tray + "/" + name + ".tsv"
			guard fm.fileExists(atPath: path), !marked.contains(path) else { continue }
			store.exec("INSERT INTO feeds (name, body, at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING", [name, Base.read(path), ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Base.modified(path)))])
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [path, stamp])
			FileHandle.standardError.write(Data("store: \(path) taken in as the feed \(name)\n  rm \(path)\n".utf8))
		}
		let switches = Base.tray + "/switches"
		if !apart, fm.fileExists(atPath: switches), !marked.contains(switches) {
			var made = 0
			for line in Base.read(switches).split(separator: "\n") {
				let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
				guard parts.count == 2, let at = Double(parts[0]) else { continue }
				store.exec("INSERT INTO account_switches (email, at) VALUES (?, ?)", [parts[1], ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: at))])
				made += 1
			}
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [switches, stamp])
			FileHandle.standardError.write(Data("store: \(switches) taken in, \(made) rows into account_switches\n  rm \(switches)\n".utf8))
		}
		for name in apart ? [] : ["pid", "space.pid", "doctor.pid"] {
			let path = Base.tray + "/" + name
			guard fm.fileExists(atPath: path), !marked.contains(path) else { continue }
			store.exec("INSERT INTO legacy_files (path, at) VALUES (?, ?)", [path, stamp])
			FileHandle.standardError.write(Data("store: \(path) is rewritten by the process that owns it and is not read\n  rm \(path)\n".utf8))
		}
	}
}

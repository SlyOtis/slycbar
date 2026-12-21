import Foundation
import Store

public enum Tools {
	public static func running() -> Bool {
		Base.alive(Int(State.feed("pid").body) ?? 0)
	}

	/// A store that is not the home store, read without its own cache, is a scratch store: the legacy files of the real home are not read into it.
	public static func apart(_ path: String, _ env: [String: String] = Base.env, _ home: String = Base.home) -> Bool {
		env["SLYCBAR_CACHE"] == nil && (env["SLYCBAR_DB"] != nil || path != home + "/.slycbar/slycbar.db")
	}

	/// The legacy files of the machine slycbar wrote before its store: hosts, transcript tallies, accounts and their usage, the tray feeds and the account switches.
	public static func take(_ store: Store) {
		guard !store.held else { return }
		let fm = FileManager.default
		let stamp = Base.stamp()
		let keys = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"]
		let folder = (store.path as NSString).deletingLastPathComponent
		let apart = Tools.apart(store.path)
		let marked = Set(store.rows("SELECT path FROM legacy_files").map { $0.text(0) })
		var legacy: [(path: String, table: String, sql: String, rows: [[Any?]])] = []
		let usage = "INSERT INTO account_usage (\(Accounts.usageColumns)) SELECT " + (1...17).map { "?\($0)" }.joined(separator: ", ") + " WHERE EXISTS (SELECT 1 FROM accounts WHERE email = ?1) ON CONFLICT DO NOTHING"
		let sources: [(String, String, String)] = [
			(folder + "/hosts.json", "hosts", "INSERT INTO hosts (host, version, at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING"),
			(Base.cache + "/impact.json", "transcript_tallies", "INSERT INTO transcript_tallies (path, size, changed, input, cache_write, cache_read, output) VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING"),
			(Base.tray + "/accounts.json", "accounts", "INSERT INTO accounts (email, name, org, plan) VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING"),
			(Base.tray + "/usage.json", "account_usage", usage),
			(Base.tray + "/active", "accounts.active", "UPDATE accounts SET active = true WHERE email = ? AND NOT EXISTS (SELECT 1 FROM accounts WHERE active)"),
		]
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

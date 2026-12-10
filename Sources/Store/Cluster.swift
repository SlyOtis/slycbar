import Foundation

public struct Cluster {
	public static let prefix = "/opt/homebrew/opt/postgresql@18"
	public static let port = 5439
	public static let user = "slycbar"
	public static let database = "slycbar"

	public let home: String
	public let database: String
	public let socket: String

	public init(_ named: String) {
		let parts = named.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
		home = parts[0]
		database = parts.count > 1 && !parts[1].isEmpty ? parts[1] : Cluster.database
		let near = home + "/s"
		var hash: UInt64 = 14695981039346656037
		for byte in home.utf8 {
			hash = (hash ^ UInt64(byte)) &* 1099511628211
		}
		socket = (near + "/.s.PGSQL.\(Cluster.port)").utf8.count <= 103 ? near : "/tmp/slycbar-" + String(hash >> 32, radix: 16)
	}

	public var data: String { home + "/data" }
	public var log: String { home + "/postgres.log" }
	public var mark: String { home + "/store" }
	public var owner: String { socket + (database == Cluster.database ? "/owner" : "/owner-" + database) }
	public var info: String { "host=\(socket) port=\(Cluster.port) user=\(Cluster.user) dbname=\(database) connect_timeout=5 options='-c client_min_messages=warning -c TimeZone=UTC'" }
	public static var installed: Bool { FileManager.default.isExecutableFile(atPath: prefix + "/bin/initdb") }
	public var created: Bool { FileManager.default.fileExists(atPath: data + "/PG_VERSION") }
	public var held: Bool { FileManager.default.fileExists(atPath: home + "/stopped") }
	public var ready: Bool { Cluster.run("pg_isready", ["-h", socket, "-p", String(Cluster.port), "-U", Cluster.user, "-d", Cluster.database]).code == 0 }

	public func hold(_ stopped: Bool) {
		if stopped {
			try? FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
			FileManager.default.createFile(atPath: home + "/stopped", contents: Data())
		} else {
			try? FileManager.default.removeItem(atPath: home + "/stopped")
		}
	}

	@discardableResult
	public func start() -> Bool {
		guard Cluster.installed, !held else { return false }
		let fm = FileManager.default
		try? fm.createDirectory(atPath: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		try? fm.createDirectory(atPath: socket, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		let lock = open(home + "/lock", O_CREAT | O_RDWR, 0o600)
		guard lock >= 0 else { return false }
		flock(lock, LOCK_EX)
		defer {
			flock(lock, LOCK_UN)
			close(lock)
		}
		if ready { return true }
		if !created {
			let made = Cluster.run("initdb", ["-D", data, "-U", Cluster.user, "--auth-local=trust", "--auth-host=reject", "-E", "UTF8", "--locale-provider=builtin", "--locale=C.UTF-8"])
			guard made.code == 0 else { return false }
			let conf = "\nlisten_addresses = ''\nport = \(Cluster.port)\nunix_socket_directories = '\(socket)'\nunix_socket_permissions = 0700\nmax_connections = 200\n"
			guard let handle = FileHandle(forWritingAtPath: data + "/postgresql.conf") else { return false }
			handle.seekToEndOfFile()
			handle.write(Data(conf.utf8))
			handle.closeFile()
		}
		return Cluster.run("pg_ctl", ["-D", data, "-l", log, "-w", "-t", "30", "start"]).code == 0 || ready
	}

	@discardableResult
	public func drop() -> Bool {
		guard let admin = Connection(info.replacingOccurrences(of: "dbname=" + database, with: "dbname=postgres")) else { return false }
		return admin.script("DROP DATABASE IF EXISTS \(database) WITH (FORCE)").error == nil
	}

	@discardableResult
	public func stop() -> Bool {
		guard created else { return true }
		return Cluster.run("pg_ctl", ["-D", data, "-m", "fast", "-w", "-t", "30", "stop"]).code == 0 || !ready
	}

	static func run(_ tool: String, _ args: [String]) -> (code: Int32, out: String) {
		let task = Process()
		task.executableURL = URL(fileURLWithPath: prefix + "/bin/" + tool)
		task.environment = ProcessInfo.processInfo.environment.merging(["LC_ALL": "C", "LANG": "C"]) { _, new in new }
		task.arguments = args
		let pipe = Pipe()
		task.standardOutput = pipe
		task.standardError = pipe
		do {
			try task.run()
		} catch {
			return (127, "\(error)")
		}
		let out = pipe.fileHandleForReading.readDataToEndOfFile()
		task.waitUntilExit()
		return (task.terminationStatus, String(decoding: out, as: UTF8.self))
	}
}

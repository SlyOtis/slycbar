import Foundation

/// A connection to the PostgreSQL cluster of the store, started when it is down. The store reads and writes its own schema through it; the graph tables of Slyed in the database are never created, migrated or touched here.
public final class Postgres {
	public static func home(_ database: String) -> String? {
		if let set = ProcessInfo.processInfo.environment["SLYCBAR_PG"], !set.isEmpty { return set }
		return database == NSHomeDirectory() + "/.slycbar/slycbar.db" ? NSHomeDirectory() + "/.slycbar/pg" : nil
	}

	public let cluster: Cluster
	private let direct: Connection
	private let lock = NSLock()

	public init?(_ home: String, start: Bool = true) {
		cluster = Cluster(home)
		guard let made = Postgres.connect(cluster) ?? (start && cluster.start() ? Postgres.connect(cluster) : nil) else { return nil }
		direct = made
	}

	static func connect(_ cluster: Cluster) -> Connection? {
		if let made = Connection(cluster.info) { return made }
		guard Connection.problem(cluster.info).contains("does not exist"), let admin = Connection(cluster.info.replacingOccurrences(of: "dbname=" + cluster.database, with: "dbname=postgres")) else { return nil }
		_ = admin.script("CREATE DATABASE " + cluster.database)
		return Connection(cluster.info)
	}

	static func text(_ value: Any?) -> String? {
		guard let value else { return nil }
		if Mirror(reflecting: value).displayStyle == .optional {
			return text(Mirror(reflecting: value).children.first?.value)
		}
		switch value {
		case let text as String: return text
		case let flag as Bool: return flag ? "true" : "false"
		case let number as Double where number.rounded() == number && abs(number) < 1e15: return String(Int64(number))
		case let data as Data: return "\\x" + data.map { String(format: "%02x", $0) }.joined()
		default: return "\(value)"
		}
	}

	func call(_ steps: [(sql: String, args: [Any?])]) -> Reply {
		let steps = steps.map { (sql: $0.sql, args: $0.args.map { Postgres.text($0) }) }
		lock.lock()
		defer { lock.unlock() }
		return direct.batch(steps)
	}
}

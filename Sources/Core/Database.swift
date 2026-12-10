import Foundation
import Store

enum Database {
	static let usage = "usage: slybar store start|stop|status [--json]|migrate|import [--dry]|cutover; the graph store is the PostgreSQL 18 cluster under ~/.slycbar/pg, SLYCBAR_PG moves it"

	static func status(_ home: String) -> Json {
		let cluster = Cluster(home)
		let state = !cluster.created ? "absent" : cluster.held ? "stopped" : cluster.ready ? "running" : "down"
		var out: Json = ["cluster": state, "home": home, "socket": cluster.socket, "installed": Cluster.installed]
		guard state == "running", let graph = GraphStore(home, start: false) else { return out }
		let counts = graph.counts()
		out["version"] = graph.version
		out["owner"] = graph.remote
		out["nodes"] = counts.nodes
		out["edges"] = counts.edges
		out["revisions"] = counts.revisions
		out["blobs"] = counts.blobs
		out["file_revisions"] = counts.files
		out["blob_bytes"] = counts.bytes
		out["vectors"] = graph.vectors
		return out
	}

	static func show(_ found: Json, _ piped: Bool) {
		guard !piped else { return Base.say(Base.text(found)) }
		for key in ["cluster", "home", "socket", "version", "owner", "nodes", "edges", "revisions", "blobs", "file_revisions", "blob_bytes", "vectors"] {
			guard let value = found[key] else { continue }
			let shown = (value as? Bool).map { key == "vectors" ? ($0 ? "on" : "off") : ($0 ? "up" : "down") } ?? "\(value)"
			Base.say(key.padding(toLength: 16, withPad: " ", startingAt: 0) + shown)
		}
	}

	static func migrate() -> Int32 {
		let from = Store(reading: Index.database)?.version ?? 0
		guard let store = Index.open() else { return Base.fail("store: \(Index.database) did not open", 1) }
		Base.say("store: \(Index.database) moved from step \(from) to \(store.version)")
		guard let home = GraphStore.home(Index.database), Cluster.installed else { return 0 }
		guard let graph = Index.graph() else { return Base.fail("store: the cluster at \(home) did not start, see \(Cluster(home).log)") }
		if !graph.remote { Base.say("store: \(home) moved from step \(graph.steps.from) to \(graph.steps.to)") }
		return 0
	}

	static func absorb(_ dry: Bool) -> Int32 {
		guard Store.cluster(Index.database) != nil else { return Base.fail("store: SLYCBAR_STORE names the folder of the cluster the import copies into, and the live store is not copied yet", 2) }
		guard let source = Store(reading: Index.database, postgres: false) else { return Base.fail("store: \(Index.database) did not open", 1) }
		guard let target = Store(Index.database) else { return Base.fail("store: the PostgreSQL store of \(Index.database) did not open", 1) }
		return target.absorb(source, dry: dry) { Base.say($0) } ? 0 : 1
	}

	static func cutover() -> Int32 {
		let path = Index.database
		let fm = FileManager.default
		guard Store.live(path), Store.installed else { return Base.fail("store: only the installed slybar moves the live store, just install does that", 2) }
		guard let home = GraphStore.home(path) else { return Base.fail("store: the graph store of \(path) is not kept, SLYCBAR_PG names its folder", 2) }
		if Store.cluster(path) != nil {
			Base.say("store: \(path) is kept in PostgreSQL at \(home) already")
			return 0
		}
		guard Cluster.installed else { return Base.fail("store: PostgreSQL 18 is not at \(Cluster.prefix), brew install postgresql@18 pgvector") }
		guard fm.fileExists(atPath: path) else {
			Base.write(Cluster(home).mark, "postgres\n")
			Base.say("store: \(path) does not exist, the store is PostgreSQL at \(home)")
			return 0
		}
		guard let source = Store(reading: path, postgres: false), source.version == Store.migrations.count else { return Base.fail("store: \(path) is not at step \(Store.migrations.count), slybar store migrate moves it first, SQLite stays the store") }
		guard Cluster(home).start(), let target = Store(path, into: home) else { return Base.fail("store: the cluster at \(home) did not start or the store did not open, SQLite stays the store, see \(Cluster(home).log)") }
		let copied = target.absorb(source, dry: false) { Base.say($0) }
		let differing = Store.copied.filter { source.rows("SELECT count(*) FROM \($0)").first?.int(0) != target.rows("SELECT count(*) FROM \($0)").first?.int(0) }
		guard copied, differing.isEmpty else {
			for table in differing {
				Base.say("store: \(table) holds \(source.rows("SELECT count(*) FROM \(table)").first?.int(0) ?? -1) rows in SQLite and \(target.rows("SELECT count(*) FROM \(table)").first?.int(0) ?? -1) in PostgreSQL")
			}
			return Base.fail("store: the copy differs from \(path), SQLite stays the store")
		}
		Base.write(Cluster(home).mark, "postgres\n")
		for suffix in ["", "-wal", "-shm"] where fm.fileExists(atPath: path + suffix) {
			try? fm.moveItem(atPath: path + suffix, toPath: path + suffix + ".before-postgres")
		}
		Base.say("store: \(Store.copied.count) tables copied to PostgreSQL at \(home), \(path) is kept as \(path).before-postgres")
		return 0
	}

	static func run(_ args: [String]) -> Int32 {
		let piped = args.contains("--json") || isatty(1) == 0
		let words = args.filter { $0 != "--json" && $0 != "--dry" }
		guard words.count == 1, ["start", "stop", "status", "migrate", "import", "cutover"].contains(words[0]), !args.contains("--dry") || words[0] == "import" else { return Base.fail(usage, 2) }
		if words[0] == "migrate" { return migrate() }
		if words[0] == "import" { return absorb(args.contains("--dry")) }
		if words[0] == "cutover" { return cutover() }
		guard let home = GraphStore.home(Index.database) else { return Base.fail("store: the graph store of \(Index.database) is not kept, SLYCBAR_PG names its folder", 2) }
		let cluster = Cluster(home)
		switch words[0] {
		case "start":
			guard Cluster.installed else { return Base.fail("store: PostgreSQL 18 is not at \(Cluster.prefix), brew install postgresql@18 pgvector") }
			cluster.hold(false)
			guard Index.graph() != nil else { return Base.fail("store: the cluster at \(home) did not start, see \(cluster.log)") }
		case "stop":
			cluster.hold(true)
			guard cluster.stop() else { return Base.fail("store: the cluster at \(home) did not stop, see \(cluster.log)") }
		default:
			break
		}
		show(status(home), piped)
		return 0
	}
}

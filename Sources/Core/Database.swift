import Foundation
import Store

enum Database {
	static let usage = "usage: slybar store start|stop|status [--json]; the graph store is the PostgreSQL 18 cluster under ~/.slycbar/pg, SLYCBAR_PG moves it"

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

	static func run(_ args: [String]) -> Int32 {
		let piped = args.contains("--json") || isatty(1) == 0
		let words = args.filter { $0 != "--json" }
		guard words.count == 1, ["start", "stop", "status"].contains(words[0]) else { return Base.fail(usage, 2) }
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

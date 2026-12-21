import Foundation
import Store
import Testing
@testable import Kit

private let sharedCluster: String = {
	let fm = FileManager.default
	let tmp = NSTemporaryDirectory()
	for name in (try? fm.contentsOfDirectory(atPath: tmp)) ?? [] where name.hasPrefix("slycbar-pg-") {
		guard let pid = Int32(name.dropFirst("slycbar-pg-".count).prefix { $0.isNumber }), kill(pid, 0) != 0, errno == ESRCH else { continue }
		let left = Cluster(tmp + name)
		left.stop()
		try? fm.removeItem(atPath: tmp + name)
		try? fm.removeItem(atPath: left.home)
		try? fm.removeItem(atPath: left.socket)
	}
	let home = tmp + "slycbar-pg-\(getpid())"
	atexit {
		let own = Cluster(NSTemporaryDirectory() + "slycbar-pg-\(getpid())")
		own.stop()
		try? FileManager.default.removeItem(atPath: own.home)
		try? FileManager.default.removeItem(atPath: own.socket)
	}
	if !Cluster(home).start() {
		Issue.record("the shared test cluster did not start at \(home), see \(home)/postgres.log")
	}
	return home
}()

let sqliteStore = (ProcessInfo.processInfo.environment["SLYCBAR_STORE"] ?? "").isEmpty

func storeSteps(_ store: Store) -> Int {
	store.postgres ? Store.tables.count : Store.migrations.count
}

func storeTables(_ store: Store) -> Set<String> {
	Set(store.rows(store.postgres ? "SELECT table_name FROM information_schema.tables WHERE table_schema = current_schema()" : "SELECT name FROM sqlite_master WHERE type = 'table'").map { $0.text(0) })
}

func storeColumns(_ store: Store, _ table: String) -> [String] {
	store.rows(store.postgres ? "SELECT column_name FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = ? ORDER BY ordinal_position" : "SELECT name FROM pragma_table_info(?) ORDER BY cid", [table]).map { $0.text(0) }
}

func clusterHome(alone: Bool = false) -> String {
	let serial = UInt32.random(in: 0..<1_000_000)
	return alone ? NSTemporaryDirectory() + "slycbar-pg-\(getpid())-\(serial)" : sharedCluster + "#t\(serial)"
}

func clusterDiscard(_ home: String) {
	let cluster = Cluster(home)
	if home.contains("#") {
		cluster.drop()
	} else {
		cluster.stop()
		try? FileManager.default.removeItem(atPath: home)
		try? FileManager.default.removeItem(atPath: cluster.socket)
	}
	try? FileManager.default.removeItem(atPath: home + "-db")
	try? FileManager.default.removeItem(atPath: home + "-home")
}

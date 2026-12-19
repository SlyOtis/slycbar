import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

private final class Anchor {}

private struct Owned {
	let root = NSTemporaryDirectory() + "slycbar-owner-\(getpid())-\(UInt32.random(in: 0..<1000000))"
	var home: String { root + "/home" }
	var live: String { home + "/.slycbar/slycbar.db" }
	var apart: String { root + "/apart/slycbar.db" }
	var installed: String { home + "/.local/bin/slybar" }
	var built: String { (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent + "/slybar" }

	init() {
		for dir in ["/home/.local/bin", "/cache", "/claude"] {
			try? FileManager.default.createDirectory(atPath: root + dir, withIntermediateDirectories: true)
		}
	}

	func env(_ db: String) -> [String: String] {
		Base.tools().merging(["HOME": home, "SLYCBAR_DB": db, "SLYCBAR_PG": "", "SLYCBAR_CACHE": root + "/cache", "CLAUDE_CONFIG_DIR": root + "/claude"]) { $1 }
	}

	func behind(_ db: String) -> Int {
		let store = Store(db, migrations: Array(Store.migrations.prefix(Store.migrations.count - 1)), postgres: false)
		return store?.version ?? -1
	}

	func step(_ db: String) -> Int {
		Store(reading: db, postgres: false)?.version ?? -1
	}

	func run(_ binary: String, _ db: String, _ args: [String]) -> (code: Int32, out: String) {
		Base.run("/bin/sh", ["-c", "exec \"$0\" \"$@\" 2>&1", binary] + args, dir: root, env: env(db))
	}

	func remove() {
		try? FileManager.default.removeItem(atPath: root)
	}
}

@Test func theLiveStoreAndTheInstalledBinaryAreKnownByPath() {
	let home = NSHomeDirectory()
	#expect(Store.live(home + "/.slycbar/slycbar.db") && Store.live(home + "/.slycbar/pg"))
	#expect(!Store.live(home + "/.slycbar/other.db") && !Store.live(NSTemporaryDirectory() + "slycbar.db"))
	#expect(!Store.installed)
}

@Test(.enabled(if: sqliteStore)) func aBuildAtAnotherPathLeavesTheLiveStoreAtItsStepAndSaysSo() throws {
	let x = Owned()
	defer { x.remove() }
	let before = x.behind(x.live)
	#expect(before == Store.migrations.count - 1)
	let line = "store: \(x.live) is at step \(before) and this build knows \(Store.migrations.count); only the installed slybar migrates the live store, just install does that"
	let read = x.run(x.built, x.live, ["settings"])
	#expect(read.code == 0 && read.out.contains(line), "\(read)")
	let write = x.run(x.built, x.live, ["settings", "zoom", "1.5"])
	#expect(write.code != 0 && write.out.contains(line), "\(write)")
	#expect(x.step(x.live) == before)
}

@Test(.enabled(if: sqliteStore)) func aBuildAtAnotherPathWorksOnTheLiveStoreAtItsOwnStep() throws {
	let x = Owned()
	defer { x.remove() }
	#expect(Store(x.live)?.version == Store.migrations.count)
	let write = x.run(x.built, x.live, ["settings", "zoom", "1.5"])
	#expect(write.code == 0 && !write.out.contains("store: "), "\(write)")
	#expect(x.run(x.built, x.live, ["settings", "zoom"]).out.contains("1.5"))
}

@Test(.enabled(if: sqliteStore)) func theInstalledPathMigratesTheLiveStoreAndSaysFromAndTo() throws {
	let x = Owned()
	defer { x.remove() }
	let before = x.behind(x.live)
	try FileManager.default.copyItem(atPath: x.built, toPath: x.installed)
	let moved = x.run(x.installed, x.live, ["store", "migrate"])
	#expect(moved.code == 0 && moved.out.contains("store: \(x.live) moved from step \(before) to \(Store.migrations.count)"), "\(moved)")
	#expect(x.step(x.live) == Store.migrations.count)
}

@Test(.enabled(if: sqliteStore)) func aStoreNamedBySlycbarDbMigratesFromAnyPath() throws {
	let x = Owned()
	defer { x.remove() }
	let before = x.behind(x.apart)
	let moved = x.run(x.built, x.apart, ["store", "migrate"])
	#expect(moved.code == 0 && moved.out.contains("moved from step \(before) to \(Store.migrations.count)") && !moved.out.contains("only the installed"), "\(moved)")
	#expect(x.step(x.apart) == Store.migrations.count)
}

import Foundation
import Store
import Testing
@testable import Kit

private final class Anchor {}

@Test func theCutoverCopiesTheLiveFileMarksPostgresAndKeepsTheFileBesideIt() throws {
	let root = NSTemporaryDirectory() + "slycbar-cutover-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
	let pg = clusterHome(alone: true)
	defer {
		clusterDiscard(pg)
		try? FileManager.default.removeItem(atPath: root)
	}
	let fm = FileManager.default
	let home = root + "/home"
	for dir in ["/home/.local/bin", "/home/.slycbar", "/cache", "/claude"] {
		try fm.createDirectory(atPath: root + dir, withIntermediateDirectories: true)
	}
	let built = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent + "/slyed"
	let installed = home + "/.local/bin/slyed"
	try fm.copyItem(atPath: built, toPath: installed)
	let live = home + "/.slycbar/slycbar.db"
	let old = try #require(Store(live, postgres: false))
	#expect(old.exec("INSERT INTO projects (root, state, at) VALUES ('/x', 'on', '2026-01-01T00:00:00Z')"))
	#expect(old.exec("INSERT INTO settings (key, value, at) VALUES ('zoom', '1.5', '2026-01-01T00:00:00Z')"))
	let env = Base.tools().merging(["HOME": home, "SLYCBAR_DB": live, "SLYCBAR_PG": pg, "SLYCBAR_CACHE": root + "/cache", "CLAUDE_CONFIG_DIR": root + "/claude"]) { $1 }
	let refused = Base.run("/bin/sh", ["-c", "exec \"$0\" \"$@\" 2>&1", built, "store", "cutover"], dir: root, env: env)
	#expect(refused.code == 2 && refused.out.contains("only the installed slyed moves the live store"), "\(refused)")
	#expect(fm.fileExists(atPath: live) && !fm.fileExists(atPath: Cluster(pg).mark))

	let moved = Base.run("/bin/sh", ["-c", "exec \"$0\" \"$@\" 2>&1", installed, "store", "cutover"], dir: root, env: env)
	#expect(moved.code == 0 && moved.out.contains("tables copied to PostgreSQL"), "\(moved)")
	#expect(!fm.fileExists(atPath: live) && fm.fileExists(atPath: live + ".before-postgres") && fm.fileExists(atPath: Cluster(pg).mark))
	let now = try #require(Store(live, into: pg))
	#expect(now.rows("SELECT count(*) FROM projects").first?.int(0) == 1 && now.rows("SELECT value FROM settings WHERE key = 'zoom'").first?.text(0) == "1.5")

	let again = Base.run("/bin/sh", ["-c", "exec \"$0\" \"$@\" 2>&1", installed, "store", "cutover"], dir: root, env: env)
	#expect(again.code == 0 && again.out.contains("already"), "\(again)")
}

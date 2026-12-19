import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

private final class Anchor {}

private func filled(_ source: Store, like target: Store) -> [String] {
	source.run("PRAGMA foreign_keys = OFF")
	var left: [String] = []
	for table in Store.copied {
		let columns = source.rows("SELECT name FROM pragma_table_info(?) ORDER BY cid", [table]).map { $0.text(0) }
		let kinds = Dictionary(uniqueKeysWithValues: target.rows("SELECT column_name, data_type FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = ?", [table]).map { ($0.text(0), $0.text(1)) })
		let values: [Any?] = columns.map { column in
			switch kinds[column] ?? "text" {
			case "timestamp with time zone": return "2026-01-01T00:00:00Z"
			case "boolean": return 1
			case "bytea": return Data([1, 2, 3])
			case "jsonb": return "{}"
			case "integer", "bigint": return 1
			case "double precision", "numeric", "real": return 1.5
			default: return "x"
			}
		}
		if !source.exec("INSERT OR REPLACE INTO \(table) (\(columns.joined(separator: ", "))) VALUES (\(columns.map { _ in "?" }.joined(separator: ", ")))", values) { left.append(table) }
	}
	return left
}

private func held(_ store: Store) -> [String: Int] {
	Dictionary(uniqueKeysWithValues: Store.copied.map { ($0, store.rows("SELECT count(*) FROM \($0)").first?.int(0) ?? -1) })
}

@Test func theImportCopiesEveryTableOfAFilledFileAndASecondRunChangesNothing() throws {
	let home = clusterHome()
	let dir = NSTemporaryDirectory() + "slycbar-import-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
	defer {
		clusterDiscard(home)
		try? FileManager.default.removeItem(atPath: dir)
	}
	let path = dir + "/slycbar.db"
	let target = try #require(Store(path, into: home))
	let source = try #require(Store(path, postgres: false))
	let left = filled(source, like: target)
	#expect(left.isEmpty, "\(left)")
	let counts = held(source)
	#expect(counts.values.allSatisfy { $0 >= 1 })

	var first: [String] = []
	#expect(target.absorb(source, dry: false) { first.append($0) })
	#expect(first.count == Store.copied.count && first.allSatisfy { $0.hasSuffix("copied") || $0.hasSuffix("kept") }, "\(first.filter { !$0.hasSuffix("copied") && !$0.hasSuffix("kept") })")
	#expect(held(target) == counts)

	var second: [String] = []
	#expect(target.absorb(source, dry: false) { second.append($0) })
	#expect(second.count == Store.copied.count && second.allSatisfy { $0.hasSuffix("kept") })
	#expect(held(target) == counts && held(source) == counts)
}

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
	let built = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent + "/slybar"
	let installed = home + "/.local/bin/slybar"
	try fm.copyItem(atPath: built, toPath: installed)
	let live = home + "/.slycbar/slycbar.db"
	let old = try #require(Store(live, postgres: false))
	#expect(old.exec("INSERT INTO projects (root, state, at) VALUES ('/x', 'on', '2026-01-01T00:00:00Z')"))
	#expect(old.exec("INSERT INTO settings (key, value, at) VALUES ('zoom', '1.5', '2026-01-01T00:00:00Z')"))
	let env = Base.tools().merging(["HOME": home, "SLYCBAR_DB": live, "SLYCBAR_PG": pg, "SLYCBAR_CACHE": root + "/cache", "CLAUDE_CONFIG_DIR": root + "/claude"]) { $1 }
	let refused = Base.run("/bin/sh", ["-c", "exec \"$0\" \"$@\" 2>&1", built, "store", "cutover"], dir: root, env: env)
	#expect(refused.code == 2 && refused.out.contains("only the installed slybar moves the live store"), "\(refused)")
	#expect(fm.fileExists(atPath: live) && !fm.fileExists(atPath: Cluster(pg).mark))

	let moved = Base.run("/bin/sh", ["-c", "exec \"$0\" \"$@\" 2>&1", installed, "store", "cutover"], dir: root, env: env)
	#expect(moved.code == 0 && moved.out.contains("tables copied to PostgreSQL"), "\(moved)")
	#expect(!fm.fileExists(atPath: live) && fm.fileExists(atPath: live + ".before-postgres") && fm.fileExists(atPath: Cluster(pg).mark))
	let now = try #require(Store(live, into: pg))
	#expect(now.rows("SELECT count(*) FROM projects").first?.int(0) == 1 && now.rows("SELECT value FROM settings WHERE key = 'zoom'").first?.text(0) == "1.5")

	let again = Base.run("/bin/sh", ["-c", "exec \"$0\" \"$@\" 2>&1", installed, "store", "cutover"], dir: root, env: env)
	#expect(again.code == 0 && again.out.contains("already"), "\(again)")
}

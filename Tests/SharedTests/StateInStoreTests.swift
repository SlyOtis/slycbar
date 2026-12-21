import Foundation
import Store
import Testing
@testable import Kit

private struct Scratch {
	let root = NSTemporaryDirectory() + "slycbar-state-\(getpid())-\(UInt32.random(in: 0..<1000000))"
	var db: String { root + "/store/slycbar.db" }
	let pg = clusterHome()

	func store() throws -> Store {
		try #require(Store(db))
	}

	func remove() {
		clusterDiscard(pg)
		try? FileManager.default.removeItem(atPath: root)
	}
}

@Test func hostsSettingsAndTranscriptTalliesExistAfterMigration() throws {
	let x = Scratch()
	defer { x.remove() }
	let store = try x.store()
	#expect(store.version == storeSteps(store))
	let tables = storeTables(store)
	#expect(tables.isSuperset(of: ["hosts", "settings", "transcript_tallies"]))
	#expect(storeColumns(store, "hosts") == ["host", "version", "at"])
	#expect(storeColumns(store, "settings") == ["key", "value", "at"])
	#expect(storeColumns(store, "transcript_tallies") == ["path", "size", "changed", "input", "cache_write", "cache_read", "output"])
}

@Test(.enabled(if: sqliteStore)) func theReviewsStepAddsItsTablesAndTheSkipColumnToAStoreAtTheStepBefore() throws {
	let path = NSTemporaryDirectory() + "slycbar-reviews-\(getpid())-\(UInt32.random(in: 0..<100000)).db"
	defer { ["", "-wal", "-shm"].forEach { try? FileManager.default.removeItem(atPath: path + $0) } }
	let before = try #require(Store(path, migrations: Array(Store.migrations.dropLast(7 + 4))))
	#expect(before.version == Store.migrations.count - 7 - 4)
	#expect(!storeColumns(before, "questions").contains("skipped_at"))
	let after = try #require(Store(path))
	#expect(after.version == Store.migrations.count)
	let tables = storeTables(after)
	#expect(tables.isSuperset(of: ["reviews", "review_changes", "review_comments", "review_hunks", "review_watches", "review_focus", "review_groups", "review_group_hunks", "review_reminders"]))
	#expect(storeColumns(after, "questions").contains("skipped_at"))
}

@Test(.enabled(if: sqliteStore)) func theFeedsStepAddsTheTableOfTheTrayHandOffs() throws {
	let path = NSTemporaryDirectory() + "slycbar-feeds-\(getpid())-\(UInt32.random(in: 0..<100000)).db"
	defer { ["", "-wal", "-shm"].forEach { try? FileManager.default.removeItem(atPath: path + $0) } }
	let before = try #require(Store(path, migrations: Array(Store.migrations.dropLast(6 + 4))))
	#expect(before.version == Store.migrations.count - 6 - 4)
	#expect(!storeTables(before).contains("feeds"))
	let after = try #require(Store(path))
	#expect(storeColumns(after, "feeds") == ["name", "body", "at"])
	#expect(after.exec("INSERT INTO feeds (name, body, at) VALUES ('state', '{}', '2026-01-01T00:00:00Z') ON CONFLICT (name) DO UPDATE SET body = excluded.body, at = excluded.at"))
	#expect(after.exec("INSERT INTO feeds (name, body, at) VALUES ('state', '{\"a\":1}', 'u') ON CONFLICT (name) DO UPDATE SET body = excluded.body, at = excluded.at"))
	#expect(after.rows("SELECT name, body FROM feeds").map { [$0.text(0), $0.text(1)] } == [["state", "{\"a\":1}"]])
}

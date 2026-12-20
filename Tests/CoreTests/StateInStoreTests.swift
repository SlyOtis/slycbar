import Foundation
import Testing
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Store
@testable import Core
@testable import Kit

private final class Anchor {}

private struct Scratch {
	let root = NSTemporaryDirectory() + "slycbar-state-\(getpid())-\(UInt32.random(in: 0..<1000000))"
	var db: String { root + "/store/slycbar.db" }
	var home: String { root + "/home" }
	var cache: String { root + "/cache" }
	var claude: String { root + "/claude" }
	let pg = clusterHome()

	init() {
		try? FileManager.default.createDirectory(atPath: root + "/home/.slycbar", withIntermediateDirectories: true)
		try? FileManager.default.createDirectory(atPath: root + "/cache", withIntermediateDirectories: true)
		try? FileManager.default.createDirectory(atPath: root + "/claude/projects/p", withIntermediateDirectories: true)
	}

	var env: [String: String] {
		Base.tools().merging(["HOME": home, "SLYCBAR_DB": db, "SLYCBAR_PG": pg, "SLYCBAR_CACHE": cache, "CLAUDE_CONFIG_DIR": claude]) { $1 }
	}

	var slybar: String {
		(Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent + "/slyed"
	}

	func said(_ args: [String], input: String? = nil) -> (code: Int32, out: String) {
		Base.run(slybar, args, input: input, dir: root, env: env)
	}

	func complained(_ args: [String]) -> String {
		let file = root + "/stderr.txt"
		try? FileManager.default.removeItem(atPath: file)
		Base.run("/bin/sh", ["-c", "exec \"$0\" \"$@\" 2> \"\(file)\"", slybar] + args, dir: root, env: env)
		return Base.read(file)
	}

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

@Test func aSettingWrittenIsReadBackAndADefaultLeavesNoRow() throws {
	let x = Scratch()
	defer { x.remove() }
	#expect(x.said(["settings", "zoom", "1.5"]).code == 0)
	#expect(x.said(["settings", "traces", "false"]).code == 0)
	#expect(x.said(["settings", "accent", "#112233"]).code == 0)
	#expect(x.said(["settings", "zoom"]).out.contains("1.5"))
	let all = try #require(Base.parse(x.said(["settings"]).out))
	#expect(all["zoom"] as? Double == 1.5)
	#expect(all["traces"] as? Bool == false)
	#expect(all["accent"] as? String == "#112233")
	#expect(all["font"] as? String == "Liga Roboto Mono")
	let store = try x.store()
	#expect(Set(store.rows("SELECT key FROM settings").map { $0.text(0) }) == ["zoom", "traces", "accent"])
	#expect(store.rows("SELECT value FROM settings WHERE key = 'zoom'").first?.text(0) == "1.5")
	#expect(x.said(["settings", "zoom", "1.2"]).code == 0)
	#expect(x.said(["settings", "traces", "true"]).code == 0)
	#expect(store.rows("SELECT key FROM settings").map { $0.text(0) } == ["accent"])
	#expect(try #require(Base.parse(x.said(["settings"]).out))["zoom"] as? Double == 1.2)
	#expect(x.said(["settings", "zoom", "big"]).code != 0)
	#expect(x.said(["settings", "nothing", "1"]).code != 0)
	#expect(store.rows("SELECT count(*) FROM settings").first?.int(0) == 1)
}

@Test func theContextLimitIsReadFromTheStoredSetting() throws {
	let x = Scratch()
	defer { x.remove() }
	let log = x.root + "/s.jsonl"
	let row: Json = ["type": "assistant", "message": ["role": "assistant", "content": [["type": "text", "text": "ok"] as Json], "usage": ["input_tokens": 1000, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0] as Json] as Json]
	Base.write(log, Base.text(row) + "\n")
	let input = Base.text(["hook_event_name": "UserPromptSubmit", "session_id": "s1", "cwd": x.root, "transcript_path": log, "prompt": "go on"] as Json)
	#expect(x.said(["project", "on", "--root", x.root]).code == 0)
	#expect(!Base.run((x.slybar as NSString).deletingLastPathComponent + "/slycbar", ["guard"], input: input, dir: x.root, env: x.env).out.contains("compact now"))
	#expect(x.said(["settings", "context.compact", "1000"]).code == 0)
	#expect(Base.run((x.slybar as NSString).deletingLastPathComponent + "/slycbar", ["guard"], input: input, dir: x.root, env: x.env).out.contains("compact now"))
}

private func legacy(_ x: Scratch) -> (hosts: String, settings: String, impact: String) {
	let hosts = x.root + "/store/hosts.json"
	let settings = x.root + "/store/settings.json"
	let impact = x.cache + "/impact.json"
	try? FileManager.default.createDirectory(atPath: x.root + "/store", withIntermediateDirectories: true)
	Base.write(hosts, Base.text(["codex": "v1-aaa", "claude": "v1-bbb"] as Json, pretty: true))
	Base.write(settings, Base.text(["zoom": 1.5, "traces": false, "accent": "#112233", "zoom.code.swift": 1.3, "font": "Liga Roboto Mono", "split.review": 0.5, "bogus": 3] as Json, pretty: true))
	Base.write(impact, Base.text(["/a.jsonl": ["stamp": "100 200", "input_tokens": 1, "cache_creation_input_tokens": 2, "cache_read_input_tokens": 3, "output_tokens": 4] as Json, "/b.jsonl": ["stamp": "broken"] as Json] as Json))
	return (hosts, settings, impact)
}

@Test func aStoreAlreadyAtTheLastStepTakesTheLegacyFilesInOnTheNextOpenAndOnlyOnce() throws {
	let x = Scratch()
	defer { x.remove() }
	let store = try x.store()
	#expect(store.version == storeSteps(store))
	#expect(store.rows("SELECT count(*) FROM hosts").first?.int(0) == 0)
	#expect(store.rows("SELECT count(*) FROM settings").first?.int(0) == 0)
	#expect(store.rows("SELECT count(*) FROM transcript_tallies").first?.int(0) == 0)
	let files = legacy(x)
	let first = x.complained(["settings"])
	for path in [files.hosts, files.settings, files.impact] {
		#expect(first.contains("  rm \(path)\n"))
	}
	#expect(store.rows("SELECT host, version FROM hosts ORDER BY host").map { [$0.text(0), $0.text(1)] } == [["claude", "v1-bbb"], ["codex", "v1-aaa"]])
	#expect(store.rows("SELECT key, value FROM settings ORDER BY key").map { [$0.text(0), $0.text(1)] } == [["accent", "#112233"], ["traces", "false"], ["zoom", "1.5"], ["zoom.code.swift", "1.3"]])
	#expect(store.rows("SELECT path, size, changed, input, cache_write, cache_read, output FROM transcript_tallies").map { [$0.text(0), String($0.int(1)), String($0.int(2)), String($0.real(3)), String($0.real(4)), String($0.real(5)), String($0.real(6))] } == [["/a.jsonl", "100", "200", "1.0", "2.0", "3.0", "4.0"]])
	#expect(store.rows("SELECT count(*) FROM legacy_files").first?.int(0) == 3)
	#expect(x.complained(["settings"]).isEmpty)
	#expect(x.said(["settings", "zoom", "1.2"]).code == 0)
	#expect(x.complained(["settings"]).isEmpty)
	#expect(store.rows("SELECT count(*) FROM hosts").first?.int(0) == 2)
	#expect(store.rows("SELECT key FROM settings ORDER BY key").map { $0.text(0) } == ["accent", "traces", "zoom.code.swift"])
	#expect(store.rows("SELECT count(*) FROM transcript_tallies").first?.int(0) == 1)
	#expect(FileManager.default.fileExists(atPath: files.hosts) && FileManager.default.fileExists(atPath: files.settings) && FileManager.default.fileExists(atPath: files.impact))
}

@Test func theLegacyImportKeepsWhatTheStoreAlreadyHoldsAndLeavesAFileThatIsNotJson() throws {
	let x = Scratch()
	defer { x.remove() }
	let store = try x.store()
	#expect(store.exec("INSERT INTO hosts (host, version, at) VALUES ('codex', 'v2-new', '2026-01-01T00:00:00Z')"))
	let files = legacy(x)
	Base.write(files.impact, "not json")
	let said = x.complained(["settings"])
	#expect(said.contains("\(files.impact) is not json and is left as it is"))
	#expect(!said.contains("rm \(files.impact)"))
	#expect(store.rows("SELECT host, version FROM hosts ORDER BY host").map { [$0.text(0), $0.text(1)] } == [["claude", "v1-bbb"], ["codex", "v2-new"]])
	#expect(store.rows("SELECT path FROM legacy_files ORDER BY path").map { $0.text(0) } == [files.hosts, files.settings].sorted())
	#expect(store.rows("SELECT count(*) FROM transcript_tallies").first?.int(0) == 0)
}

private func facted(_ x: Scratch) -> String {
	let app = x.root + "/app"
	try? FileManager.default.createDirectory(atPath: app + "/.claude", withIntermediateDirectories: true)
	Base.run("/usr/bin/git", ["-C", app, "init", "-q", "-b", "main"], env: x.env)
	return app
}

private let sample: Json = ["branch": "main", "gate": "just test", "expire": 14, "fanout": true, "cut": [], "links": [".env", "web/node_modules"], "sizes": ["s": ["turns": 20, "model": "sonnet"] as Json] as Json,
	"format": [] as [String], "after": [["paths": ["Sources", "Package.swift"], "say": "changed", "run": "just install", "restart": false] as Json, ["paths": ["editor"], "say": "again", "run": "just build"] as Json]]

@Test func projectFactsAreRowsAndComeBackAsTheJsonThatWentIn() throws {
	let x = Scratch()
	defer { x.remove() }
	let app = facted(x)
	let store = try x.store()
	#expect(storeColumns(store, "project_facts") == ["project_id", "key", "name", "kind", "value"])
	#expect(x.said(["project", "facts", "-", "--root", app], input: Base.text(sample)).code == 0)
	let read = try #require(Base.parse(x.said(["project", "facts", "--root", app]).out))
	#expect(NSDictionary(dictionary: read).isEqual(to: sample))
	#expect(store.rows("SELECT kind FROM project_facts WHERE key = 'cut'").map { $0.text(0) } == ["array"])
	#expect(store.rows("SELECT kind, value FROM project_facts WHERE key = 'expire'").map { [$0.text(0), $0.text(1)] } == [["number", "14"]])
	#expect(store.rows("SELECT kind, value FROM project_facts WHERE key = 'fanout'").map { [$0.text(0), $0.text(1)] } == [["bool", "true"]])
	#expect(x.said(["project", "facts", "gate", "\"just check\"", "--root", app]).code == 0)
	#expect(x.said(["project", "facts", "gate", "--root", app]).out.contains("just check"))
	#expect(x.said(["project", "facts", "links", "null", "--root", app]).code == 0)
	#expect(store.rows("SELECT count(*) FROM project_facts WHERE key = 'links'").first?.int(0) == 0)
	#expect(x.said(["project", "facts", "gate", "not json", "--root", app]).code != 0)
	#expect(!FileManager.default.fileExists(atPath: app + "/.claude/slyed.json"))
}

@Test func aRepoFactsFileIsTakenInOnceAndNeverReadAgain() throws {
	let x = Scratch()
	defer { x.remove() }
	let app = facted(x)
	let file = app + "/.claude/slyed.json"
	Base.write(file, Base.text(sample, pretty: true))
	let first = x.complained(["project", "facts", "--root", app])
	#expect(first.contains("  rm \(file)\n"))
	let read = try #require(Base.parse(x.said(["project", "facts", "--root", app]).out))
	#expect(NSDictionary(dictionary: read).isEqual(to: sample))
	Base.write(file, Base.text(["gate": "changed later"] as Json))
	#expect(x.complained(["project", "facts", "--root", app]).isEmpty)
	#expect(try #require(Base.parse(x.said(["project", "facts", "--root", app]).out))["gate"] as? String == "just test")
	let store = try x.store()
	#expect(store.rows("SELECT count(*) FROM legacy_files WHERE path = ?", [file]).first?.int(0) == 1)
	#expect(FileManager.default.fileExists(atPath: file))
}

@Test func accountsUsageAndTheActiveMarkAreTakenInAndReadBackAsTheirJson() throws {
	let x = Scratch()
	defer { x.remove() }
	let tray = x.cache + "/tray"
	try FileManager.default.createDirectory(atPath: tray, withIntermediateDirectories: true)
	Base.write(tray + "/accounts.json", Base.text(["a@acme.test": ["name": "Work", "org": "Acme", "plan": "Max"] as Json, "b@acme.test": ["name": "Home", "org": "", "plan": "Pro"] as Json] as Json))
	let usage: Json = ["five": ["pct": 37.5, "reset": 1800000000] as Json, "seven": ["pct": 41, "reset": 1800500000] as Json, "fable": NSNull(),
		"credits": ["pct": 10, "used": 5.5, "limit": 50, "currency": "USD", "places": 2] as Json, "at": 1799999000, "error": NSNull(), "retry": NSNull(), "wait": NSNull(), "due": 1799990000]
	Base.write(tray + "/usage.json", Base.text(["a@acme.test": usage, "gone@acme.test": ["due": 5] as Json, "b@acme.test": ["due": 7, "retry": 9, "wait": 300, "error": "login"] as Json] as Json))
	Base.write(tray + "/active", "Work\na@acme.test\n")
	let first = x.complained(["settings"])
	for name in ["accounts.json", "usage.json", "active"] {
		#expect(first.contains("  rm \(tray)/\(name)\n"))
	}
	let store = try x.store()
	#expect(store.rows("SELECT email, name, org, plan, active FROM accounts ORDER BY email").map { [$0.text(0), $0.text(1), $0.text(2), $0.text(3), String($0.int(4))] } == [["a@acme.test", "Work", "Acme", "Max", "1"], ["b@acme.test", "Home", "", "Pro", "0"]])
	#expect(store.rows("SELECT count(*) FROM account_usage").first?.int(0) == 2)
	let held = Accounts.usages(store)
	let one = try #require(held["a@acme.test"] as? Json)
	#expect((one["five"] as? Json)?["pct"] as? Double == 37.5)
	#expect((one["five"] as? Json)?["reset"] as? Int == 1800000000)
	#expect(one["fable"] is NSNull)
	#expect((one["credits"] as? Json)?["currency"] as? String == "USD")
	#expect(one["at"] as? Int == 1799999000)
	#expect(one["due"] as? Int == 1799990000)
	let two = try #require(held["b@acme.test"] as? Json)
	#expect(two["five"] == nil)
	#expect(two["retry"] as? Double == 9)
	#expect(two["error"] as? String == "login")
	#expect(x.complained(["settings"]).isEmpty)
	#expect(store.exec("DELETE FROM accounts WHERE email = 'b@acme.test'"))
	#expect(store.rows("SELECT count(*) FROM account_usage").first?.int(0) == 1)
	let values = Accounts.values("a@acme.test", one)
	#expect(values.count == Accounts.usageColumns.components(separatedBy: ", ").count)
}

@Test func aLegacyReviewPlanIsTakenInOnceWithItsProposedTextItsSessionAndItsGate() throws {
	let x = Scratch()
	defer { x.remove() }
	let store = try x.store()
	let folder = x.cache + "/plans/20261208T010101Z-7"
	try FileManager.default.createDirectory(atPath: folder + "/proposed", withIntermediateDirectories: true)
	Base.write(folder + "/proposed/1-a.txt", "alpha\n")
	Base.write(folder + "/proposed/1-a.txt.base", "before\n")
	Base.write(folder + "/plan.json", Base.text(["title": "old plan", "session": "s1", "dir": "/repo", "state": "sent", "round": 2, "changes": [["title": "a", "path": "/repo/a.txt", "proposed": folder + "/proposed/1-a.txt", "base": folder + "/proposed/1-a.txt.base", "status": "accepted", "comments": [["side": "proposed", "line": 1, "end": 1, "text": "ok", "status": "accepted"] as Json]] as Json, ["title": "gone", "path": "/repo/b.txt", "proposed": folder + "/proposed/missing"] as Json]] as Json, pretty: true))
	Base.write(x.cache + "/plans.json", Base.text(["s1": folder + "/plan.json"] as Json))
	let first = x.complained(["settings"])
	#expect(first.contains("  rm -r \(folder)\n"))
	#expect(first.contains("  rm \(x.cache)/plans.json\n"))
	#expect(store.rows("SELECT title, session, state, round, gated FROM reviews").map { [$0.text(0), $0.text(1), $0.text(2), String($0.int(3)), String($0.int(4))] } == [["old plan", "s1", "sent", "2", "1"]])
	let changes = store.rows("SELECT n, proposed, base, status FROM review_changes ORDER BY n").map { [String($0.int(0)), $0.text(1), $0.text(2), $0.text(3)] }
	#expect(changes == [["1", "alpha\n", "before\n", "accepted"]])
	#expect(store.rows("SELECT text, status FROM review_comments").map { [$0.text(0), $0.text(1)] } == [["ok", "accepted"]])
	#expect(x.complained(["settings"]).isEmpty)
	#expect(store.rows("SELECT count(*) FROM reviews").first?.int(0) == 1)
	#expect(FileManager.default.fileExists(atPath: folder + "/plan.json"))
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

@Test(.enabled(if: sqliteStore)) func theScoutStepKeepsOnlyTheItemsSomeoneTouchedAndMovesTheRestIntoTheFeed() throws {
	let path = NSTemporaryDirectory() + "slycbar-scout-\(getpid())-\(UInt32.random(in: 0..<100000)).db"
	defer { ["", "-wal", "-shm"].forEach { try? FileManager.default.removeItem(atPath: path + $0) } }
	let before = try #require(Store(path, migrations: Array(Store.migrations.dropLast(3 + 4))))
	#expect(before.version == Store.migrations.count - 3 - 4)
	func item(_ key: String, _ score: Int, mark: String = "", note: String = "", image: String = "") -> Int {
		return before.rows("INSERT INTO scout_items (key, source, kind, title, url, link, image, score, description, language, topics, readme, hash, mark, note, first_seen, last_seen) VALUES (?, 's', 'repo', ?, 'u', '', ?, ?, 'd', 'Go', 'x,y', 'r', '', ?, ?, 'f', 'l') RETURNING id", [key, key, image, score, mark, note]).first?.int(0) ?? 0
	}
	let marked = item("a", 10, mark: "look")
	let noted = item("b", 10, note: "n")
	let boarded = item("c", 10, image: "https://x/c.png")
	let rising = item("d", 1200)
	let flat = item("e", 7)
	for (id, day, score) in [(rising, Scout.day(20), 50), (rising, Scout.day(2), 900), (rising, Scout.day(0), 1200), (flat, Scout.day(0), 7), (marked, Scout.day(0), 10)] {
		before.exec("INSERT INTO scout_scores (item_id, day, score) VALUES (?, ?, ?)", [id, day, score])
	}
	let project = before.rows("INSERT INTO projects (root, state, at) VALUES ('/r', 'on', '2026-01-01T00:00:00Z') RETURNING id").first?.int(0) ?? 0
	let board = before.rows("INSERT INTO design_boards (project_id, name, kind, round, at) VALUES (?, 'inspiration', 'inspiration', 1, '2026-01-01T00:00:00Z') RETURNING id", [project]).first?.int(0) ?? 0
	before.exec("INSERT INTO design_images (board_id, name, source, hash, width, height, image, thumb, palette, note, round, at) VALUES (?, 'c.png', 'https://x/c.png', 'h', 1, 1, zeroblob(1), zeroblob(1), '', '', 1, '2026-01-01T00:00:00Z')", [board])
	before.exec("INSERT INTO project_rules (project_id, kind, target, systems, at) VALUES ((SELECT id FROM projects WHERE root = '/r'), 'item', ?, '', '2026-01-01T00:00:00Z')", [String(rising)])
	let after = try #require(Store(path))
	#expect(after.version == Store.migrations.count)
	#expect(after.rows("SELECT key FROM scout_items ORDER BY key").map { $0.text(0) } == ["a", "b", "c"])
	#expect(after.rows("SELECT item_id FROM scout_scores").map { $0.int(0) } == [marked])
	#expect(after.rows("SELECT target FROM project_rules WHERE kind = 'item'").map { $0.text(0) } == ["d"])
	let body = try #require(after.rows("SELECT body FROM feeds WHERE name = 'scout'").first?.text(0))
	let feed = try #require(try JSONSerialization.jsonObject(with: Data(body.utf8)) as? [[String: Any]])
	#expect(feed.map { $0["key"] as? String } == ["d", "e"])
	#expect(feed.first?["week"] as? Int == 1150)
	#expect(feed.last?["week"] as? Int == 0)
	#expect(feed.first?["topics"] as? String == "x,y")
	#expect(storeColumns(after, "account_switches") == ["id", "email", "at"])
}

private func picture() throws -> Data {
	let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
	context.setFillColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1)
	context.fill(CGRect(x: 0, y: 0, width: 32, height: 64))
	let out = NSMutableData()
	let target = try #require(CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil))
	CGImageDestinationAddImage(target, try #require(context.makeImage()), nil)
	#expect(CGImageDestinationFinalize(target))
	return out as Data
}

@Test func aTasksFolderGivesItsFocusAndImagesToTheStoreOnceItsFilesAreInAndNamesItsRemoval() throws {
	let x = Scratch()
	defer { x.remove() }
	let app = facted(x)
	let board = app + "/.claude/tasks"
	try FileManager.default.createDirectory(atPath: board + "/1", withIntermediateDirectories: true)
	Base.write(board + "/focus", "frontend\n")
	Base.write(board + "/1-first.md", "# First\n\nwords\n")
	try picture().write(to: URL(fileURLWithPath: board + "/1/shot.png"))
	let store = try x.store()
	let first = x.complained(["project", "facts", "--root", app])
	let project = try #require(store.rows("SELECT id FROM projects WHERE root = ?", [app]).first?.int(0))
	#expect(!first.contains("rm -r"))
	#expect(store.rows("SELECT to_value FROM task_board_revisions WHERE project_id = ? AND key = 'focus'", [project]).map { $0.text(0) } == ["frontend"])
	#expect(store.rows("SELECT count(*) FROM design_images").first?.int(0) == 0)
	#expect(store.exec("INSERT INTO tasks (project_id, id, slug, words, created_at) VALUES (?, 1, 'first', 'words', '2026-01-01T00:00:00Z')", [project]))
	let second = x.complained(["project", "facts", "--root", app])
	#expect(second.contains("  rm -r \(board)\n"))
	#expect(second.contains("1 images"))
	let image = try #require(store.rows("SELECT id FROM design_images").first?.int(0))
	let graph = try #require(GraphStore(x.pg, remote: false))
	#expect(graph.rows("SELECT target FROM edges WHERE project = $1::int AND source_kind = 'task' AND source = '1' AND rel = 'images'", [project]).map { $0.text(0) } == [String(image)])
	#expect(store.rows("SELECT count(*) FROM design_boards WHERE project_id = ? AND kind = 'screens'", [project]).first?.int(0) == 1)
	#expect(x.complained(["project", "facts", "--root", app]).isEmpty)
	#expect(store.rows("SELECT count(*) FROM design_images").first?.int(0) == 1)
	#expect(FileManager.default.fileExists(atPath: board + "/1-first.md"))
}

@Test func aFocusAlreadyInTheStoreIsKeptAndTheTaskFilesNotInTheStoreHoldBackTheRemovalLine() throws {
	let x = Scratch()
	defer { x.remove() }
	let app = facted(x)
	let board = app + "/.claude/tasks"
	try FileManager.default.createDirectory(atPath: board, withIntermediateDirectories: true)
	Base.write(board + "/focus", "frontend\n")
	Base.write(board + "/2-second.md", "# Second\n")
	let store = try x.store()
	let project = try #require(Index.project(store, app, create: true))
	#expect(store.exec("INSERT INTO task_board_revisions (project_id, key, agent, at, from_value, to_value) VALUES (?, 'focus', 'me', '2026-01-01T00:00:00Z', NULL, 'data')", [project]))
	let said = x.complained(["project", "facts", "--root", app])
	#expect(!said.contains("rm -r"))
	#expect(store.rows("SELECT to_value FROM task_board_revisions WHERE project_id = ? AND key = 'focus' ORDER BY id DESC", [project]).first?.text(0) == "data")
	#expect(store.rows("SELECT count(*) FROM legacy_files WHERE path = ?", [board + "/focus"]).first?.int(0) == 1)
}

@Test func onlyALoginWithAPlanIsListedAsAnAgentSubscription() throws {
	let x = Scratch()
	defer { x.remove() }
	let fm = FileManager.default
	for folder in [".codex", ".gemini", ".ollama/models", ".continue", ".pi/agent"] {
		try fm.createDirectory(atPath: x.home + "/" + folder, withIntermediateDirectories: true)
	}
	Base.write(x.home + "/.codex/auth.json", Base.text(["OPENAI_API_KEY": "sk-test"] as Json))
	Base.write(x.home + "/.gemini/oauth_creds.json", Base.text(["refresh_token": "x"] as Json))
	Base.write(x.home + "/.continue/config.json", Base.text(["models": [["provider": "openai", "apiKey": "sk-test"] as Json]] as Json))
	Base.write(x.home + "/.pi/agent/auth.json", Base.text(["anthropic": ["key": "x"] as Json] as Json))
	func listed() throws -> [Json] {
		let out = Base.run((x.slybar as NSString).deletingLastPathComponent + "/slycbar", ["subscriptions", "--json"], dir: x.root, env: x.env).out
		return try #require(try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [Json])
	}
	#expect(try listed().isEmpty)
	func part(_ json: Json) -> String {
		Data(Base.text(json).utf8).base64EncodedString().replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
	}
	let token = [part(["alg": "none"]), part(["email": "me@acme.test", "https://api.openai.com/auth": ["chatgpt_plan_type": "plus"] as Json]), "x"].joined(separator: ".")
	Base.write(x.home + "/.codex/auth.json", Base.text(["tokens": ["id_token": token] as Json] as Json))
	let found = try listed()
	#expect(found.count == 1)
	#expect(found.first?["agent"] as? String == "Codex")
	#expect(found.first?["plan"] as? String == "plus")
	#expect(found.first?["account"] as? String == "me@acme.test")
}

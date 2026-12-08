import Foundation
import Testing
import Store
@testable import Core

private final class Anchor {}

private struct Scratch {
	let root = NSTemporaryDirectory() + "slycbar-state-\(getpid())-\(UInt32.random(in: 0..<1000000))"
	var db: String { root + "/store/slycbar.db" }
	var home: String { root + "/home" }
	var cache: String { root + "/cache" }
	var claude: String { root + "/claude" }

	init() {
		try? FileManager.default.createDirectory(atPath: root + "/home/.slycbar", withIntermediateDirectories: true)
		try? FileManager.default.createDirectory(atPath: root + "/cache", withIntermediateDirectories: true)
		try? FileManager.default.createDirectory(atPath: root + "/claude/projects/p", withIntermediateDirectories: true)
	}

	var env: [String: String] {
		Base.tools().merging(["HOME": home, "SLYCBAR_DB": db, "SLYCBAR_CACHE": cache, "CLAUDE_CONFIG_DIR": claude]) { $1 }
	}

	var slybar: String {
		(Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent + "/slybar"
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
		try? FileManager.default.removeItem(atPath: root)
	}
}

@Test func hostsSettingsAndTranscriptTalliesExistAfterMigration() throws {
	let x = Scratch()
	defer { x.remove() }
	let store = try x.store()
	#expect(store.version == Store.migrations.count)
	let tables = Set(store.rows("SELECT name FROM sqlite_master WHERE type = 'table'").map { $0.text(0) })
	#expect(tables.isSuperset(of: ["hosts", "settings", "transcript_tallies"]))
	#expect(store.rows("SELECT name FROM pragma_table_info('hosts')").map { $0.text(0) } == ["host", "version", "at"])
	#expect(store.rows("SELECT name FROM pragma_table_info('settings')").map { $0.text(0) } == ["key", "value", "at"])
	#expect(store.rows("SELECT name FROM pragma_table_info('transcript_tallies')").map { $0.text(0) } == ["path", "size", "changed", "input", "cache_write", "cache_read", "output"])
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
	#expect(!x.said(["guard"], input: input).out.contains("compact now"))
	#expect(x.said(["settings", "context.compact", "1000"]).code == 0)
	#expect(x.said(["guard"], input: input).out.contains("compact now"))
}

@Test func theImpactTalliesAreWrittenOnlyForAChangedStamp() throws {
	let x = Scratch()
	defer { x.remove() }
	let first = x.claude + "/projects/p/a.jsonl"
	let second = x.claude + "/projects/p/b.jsonl"
	func turn(_ id: String, _ input: Int) -> String {
		"{\"type\":\"assistant\",\"message\":{\"id\":\"msg_\(id)\",\"usage\":{\"input_tokens\":\(input),\"cache_creation_input_tokens\":20,\"cache_read_input_tokens\":30,\"output_tokens\":5}}}\n"
	}
	Base.write(first, turn("1", 10))
	Base.write(second, turn("2", 100))
	#expect(x.said(["impact", "fill"]).code == 0)
	let store = try x.store()
	let sums = { store.rows("SELECT path, input, cache_write, cache_read, output FROM transcript_tallies ORDER BY path").map { [$0.text(0), String($0.real(1)), String($0.real(2)), String($0.real(3)), String($0.real(4))] } }
	#expect(sums() == [[first, "10.0", "20.0", "30.0", "5.0"], [second, "100.0", "20.0", "30.0", "5.0"]])
	#expect(store.exec("UPDATE transcript_tallies SET input = 7777 WHERE path = ?", [first]))
	#expect(x.said(["impact", "fill"]).code == 0)
	#expect(sums()[0][1] == "7777.0")
	Base.write(first, turn("1", 10) + turn("3", 40))
	#expect(x.said(["impact", "fill"]).code == 0)
	#expect(sums()[0][1] == "50.0")
	#expect(sums()[1][1] == "100.0")
	try FileManager.default.removeItem(atPath: second)
	#expect(x.said(["impact", "fill"]).code == 0)
	#expect(sums().map { $0[0] } == [first])
}


private func legacy(_ x: Scratch) -> (hosts: String, settings: String, impact: String) {
	let hosts = x.root + "/store/hosts.json"
	let settings = x.root + "/store/settings.json"
	let impact = x.cache + "/impact.json"
	Base.write(hosts, Base.text(["codex": "v1-aaa", "claude": "v1-bbb"] as Json, pretty: true))
	Base.write(settings, Base.text(["zoom": 1.5, "traces": false, "accent": "#112233", "zoom.code.swift": 1.3, "font": "Liga Roboto Mono", "split.review": 0.5, "bogus": 3] as Json, pretty: true))
	Base.write(impact, Base.text(["/a.jsonl": ["stamp": "100 200", "input_tokens": 1, "cache_creation_input_tokens": 2, "cache_read_input_tokens": 3, "output_tokens": 4] as Json, "/b.jsonl": ["stamp": "broken"] as Json] as Json))
	return (hosts, settings, impact)
}

@Test func aStoreAlreadyAtTheLastStepTakesTheLegacyFilesInOnTheNextOpenAndOnlyOnce() throws {
	let x = Scratch()
	defer { x.remove() }
	let store = try x.store()
	#expect(store.version == Store.migrations.count)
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
	#expect(store.exec("INSERT INTO hosts (host, version, at) VALUES ('codex', 'v2-new', 't')"))
	let files = legacy(x)
	Base.write(files.impact, "not json")
	let said = x.complained(["settings"])
	#expect(said.contains("\(files.impact) is not json and is left as it is"))
	#expect(!said.contains("rm \(files.impact)"))
	#expect(store.rows("SELECT host, version FROM hosts ORDER BY host").map { [$0.text(0), $0.text(1)] } == [["claude", "v1-bbb"], ["codex", "v2-new"]])
	#expect(store.rows("SELECT path FROM legacy_files ORDER BY path").map { $0.text(0) } == [files.hosts, files.settings].sorted())
	#expect(store.rows("SELECT count(*) FROM transcript_tallies").first?.int(0) == 0)
}

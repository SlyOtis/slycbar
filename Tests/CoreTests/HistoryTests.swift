import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

@Test func historyKeepsSymbolsAcrossCommits() throws {
	let fm = FileManager.default
	let root = NSTemporaryDirectory() + "slycbar-history-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: root) }
	try fm.createDirectory(atPath: root + "/pkg", withIntermediateDirectories: true)
	var tick = 0
	func git(_ args: [String]) -> String {
		tick += 1
		let date = "2024-01-01T10:\(String(format: "%02d", tick)):00Z"
		let identity = ["GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com", "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com", "GIT_AUTHOR_DATE": date, "GIT_COMMITTER_DATE": date, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
		return Base.run("/usr/bin/git", ["-C", root] + args, env: Base.tools().merging(identity) { $1 }).out.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	func put(_ path: String, _ text: String) {
		fm.createFile(atPath: root + "/" + path, contents: Data(text.utf8))
	}
	func commit(_ message: String) -> String {
		_ = git(["add", "-A"])
		_ = git(["commit", "-q", "-m", message])
		return git(["rev-parse", "HEAD"])
	}
	_ = git(["init", "-q", "-b", "main"])
	put("pkg/hist.go", "package pkg\n\nfunc HistAlpha() int {\n\treturn 1\n}\n")
	put("pkg/histkeep.go", "package pkg\n\nfunc HistKeep() int {\n\treturn 7\n}\n")
	put("notes.md", "# notes\n")
	let first = commit("first")
	put("pkg/hist.go", "package pkg\n\nfunc HistAlpha() int {\n\treturn 2\n}\n")
	let second = commit("second")
	try fm.moveItem(atPath: root + "/pkg/hist.go", toPath: root + "/pkg/histmoved.go")
	let third = commit("third")
	try fm.removeItem(atPath: root + "/pkg/histmoved.go")
	let fourth = commit("fourth")

	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let store = try #require(Index.open())
	let project = try #require(Index.project(store, root, create: true))

	let one = try #require(History.record(store, project, root, first))
	#expect(!one.skipped && one.files == 2 && one.blobs == 2 && one.branch == "main")
	#expect(Cache.get(store, Index.digest(Data("package pkg\n\nfunc HistKeep() int {\n\treturn 7\n}\n".utf8)), "pkg/histkeep.go") != nil)
	let again = try #require(History.record(store, project, root, first))
	#expect(again.skipped)
	let two = try #require(History.record(store, project, root, second))
	#expect(two.files == 2 && two.blobs == 1)
	let three = try #require(History.record(store, project, root, third))
	#expect(three.files == 2 && three.blobs == 0)
	let four = try #require(History.record(store, project, root, fourth))
	#expect(four.files == 1 && four.blobs == 0)

	#expect(store.rows("SELECT count(DISTINCT blob_id) FROM trees WHERE project_id = ?", [project]).first?.int(0) == 3)
	#expect(store.rows("SELECT count(*) FROM trees WHERE project_id = ?", [project]).first?.int(0) == 7)
	let commits = store.rows("SELECT sha, parent, branch FROM commits WHERE project_id = ? ORDER BY at", [project])
	#expect(commits.map { $0.text(0) } == [first, second, third, fourth])
	#expect(commits.map { $0.text(1) } == ["", first, second, third])
	#expect(store.rows("SELECT key FROM symbol_keys WHERE project_id = ? AND key = 'go:.HistKeep:function'", [project]).count == 1)

	let events = History.events(store, project, "HistAlpha")
	#expect(events.map(\.event) == ["added", "changed", "moved", "removed"])
	#expect(events.map(\.sha) == [first, second, third, fourth])
	#expect(events.map(\.path) == ["pkg/hist.go", "pkg/hist.go", "pkg/histmoved.go", "pkg/histmoved.go"])
	#expect(events[2].from == "pkg/hist.go")
	#expect(events.allSatisfy { $0.branch == "main" && $0.symbol == "HistAlpha" && $0.kind == "function" })
	#expect(History.events(store, project, "HistKeep").map(\.event) == ["added"])
	#expect(History.events(store, project, "HistMissing").isEmpty)

	let early = History.definitions(store, project, second, "HistAlpha")
	#expect(early.map { $0.text(3) + ":" + String($0.int(4)) + "-" + String($0.int(5)) } == ["pkg/hist.go:3-5"])
	#expect(early.first?.text(0) == "function" && early.first?.text(6).contains("HistAlpha() int") == true)
	#expect(History.definitions(store, project, third, "HistAlpha").map { $0.text(3) } == ["pkg/histmoved.go"])
	#expect(History.definitions(store, project, fourth, "HistAlpha").isEmpty)
	#expect(History.files(store, project, first, nil).map { $0.text(0) } == ["pkg/hist.go", "pkg/histkeep.go"])
	#expect(History.files(store, project, third, "pkg").map { $0.text(0) } == ["pkg/histkeep.go", "pkg/histmoved.go"])
	#expect(History.files(store, project, third, "other").isEmpty)

	let refreshed = try #require(Index.refresh(root))
	#expect(refreshed.files == 2)
	#expect(store.rows("SELECT count(*) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.key_id IS NULL", [project]).first?.int(0) == 0)
	#expect(store.rows("SELECT k.key FROM symbols s JOIN files f ON f.id = s.file_id JOIN symbol_keys k ON k.id = s.key_id WHERE f.project_id = ? AND s.name = 'HistKeep'", [project]).map { $0.text(0) } == ["go:.HistKeep:function"])
}

@Test func ownersCountCommitsAndBusFactor() throws {
	let fm = FileManager.default
	let root = NSTemporaryDirectory() + "slycbar-owners-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: root) }
	try fm.createDirectory(atPath: root + "/pkg", withIntermediateDirectories: true)
	var tick = 0
	func commit(_ who: String, _ path: String, _ text: String) {
		tick += 1
		let date = "2024-01-0\(tick)T10:00:00Z"
		let identity = ["GIT_AUTHOR_NAME": who, "GIT_AUTHOR_EMAIL": who + "@example.com", "GIT_COMMITTER_NAME": who, "GIT_COMMITTER_EMAIL": who + "@example.com", "GIT_AUTHOR_DATE": date, "GIT_COMMITTER_DATE": date, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
		fm.createFile(atPath: root + "/" + path, contents: Data(text.utf8))
		for args in [["add", "-A"], ["commit", "-q", "-m", "change \(tick)"]] {
			Base.run("/usr/bin/git", ["-C", root] + args, env: Base.tools().merging(identity) { $1 })
		}
	}
	Base.run("/usr/bin/git", ["-C", root, "init", "-q", "-b", "main"])
	for version in 1...4 { commit("Ada", "pkg/x.go", "package pkg\n// \(version)\n") }
	commit("Bob", "pkg/x.go", "package pkg\n// 5\n")
	commit("Bob", "pkg/y.go", "package pkg\n")
	try fm.moveItem(atPath: root + "/pkg/y.go", toPath: root + "/pkg/z.go")
	commit("Bob", "pkg/z.go", "package pkg\n")

	let file = Owners.commits(root, "pkg/x.go", follow: true)
	#expect(file.total == 5 && file.bus == 1)
	#expect(file.people.map { $0.text(0) + ":" + String($0.int(1)) + ":" + $0.text(2) } == ["Ada:4:2024-01-04", "Bob:1:2024-01-05"])
	let folder = Owners.commits(root, "pkg", follow: false)
	#expect(folder.total == 6 && folder.bus == 2)
	#expect(folder.people.map { $0.text(0) + ":" + String($0.int(1)) } == ["Ada:4", "Bob:2"])
}

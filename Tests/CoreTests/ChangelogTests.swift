import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

private func commit(_ root: String, _ files: [String: String], _ message: String) -> String {
	let fm = FileManager.default
	let identity = ["GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com", "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
	func git(_ args: [String]) -> String {
		Base.run("/usr/bin/git", ["-C", root] + args, env: Base.tools().merging(identity) { $1 }).out.trimmingCharacters(in: .whitespacesAndNewlines)
	}
	if !fm.fileExists(atPath: root + "/.git") {
		try? fm.createDirectory(atPath: root, withIntermediateDirectories: true)
		_ = git(["init", "-q", "-b", "main"])
	}
	for (path, text) in files {
		try? fm.createDirectory(atPath: (root + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		fm.createFile(atPath: root + "/" + path, contents: Data(text.utf8))
	}
	_ = git(["add", "-A"])
	_ = git(["commit", "-q", "-m", message])
	return git(["rev-parse", "HEAD"])
}

@Test func subjectsAreGroupedAsGitCliffGroupsThem() {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	#expect(Changelog.group("feat: add the board", "", Changelog.builtin) == "Features")
	#expect(Changelog.group("fix(ui): a crash", "", Changelog.builtin) == "Bug Fixes")
	#expect(Changelog.group("docs: the pages", "", Changelog.builtin) == "Documentation")
	#expect(Changelog.group("perf: faster index", "", Changelog.builtin) == "Performance")
	#expect(Changelog.group("refactor: split the store", "", Changelog.builtin) == "Refactor")
	#expect(Changelog.group("style: spacing", "", Changelog.builtin) == "Styling")
	#expect(Changelog.group("test: the parser", "", Changelog.builtin) == "Testing")
	#expect(Changelog.group("chore: tidy", "", Changelog.builtin) == "Miscellaneous Tasks")
	#expect(Changelog.group("ci: cache", "", Changelog.builtin) == "Miscellaneous Tasks")
	#expect(Changelog.group("revert: the board", "", Changelog.builtin) == "Revert")
	#expect(Changelog.group("Fix the board", "", Changelog.builtin) == "Bug Fixes")
	#expect(Changelog.group("Task columns, one questions table", "", Changelog.builtin) == "Other")
	#expect(Changelog.group("Plain subject", "this closes a security hole", Changelog.builtin) == "Security")
	#expect(Changelog.group("feat: add the board", "this closes a security hole", Changelog.builtin) == "Features")
}

@Test func taskKindWinsAndGroupsKeepGitCliffOrder() {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let commits: [Json] = [
		["sha": "a1", "subject": "Task columns", "body": ""],
		["sha": "b2", "subject": "docs: the pages", "body": ""],
		["sha": "c3", "subject": "Mend the list", "body": ""],
		["sha": "d4", "subject": "fix: the crash", "body": ""],
		["sha": "e5", "subject": "Merge branch 'x'", "body": ""],
	]
	let sorted = Changelog.grouped(commits, ["a1": "feature", "c3": "bug"], Changelog.builtin)
	#expect(sorted.groups.map(\.name) == ["Features", "Bug Fixes", "Documentation"])
	#expect(sorted.groups[0].commits.map { $0["sha"] as? String ?? "" } == ["a1"])
	#expect(sorted.groups[1].commits.map { $0["sha"] as? String ?? "" } == ["c3", "d4"])
	#expect(sorted.skipped.map { $0["sha"] as? String ?? "" } == ["e5"])
	#expect(Changelog.grouped(commits, [:], Changelog.builtin).groups.map(\.name) == ["Bug Fixes", "Documentation", "Other"])
}

@Test func mergesVersionBumpsAndDependencyChoresAreSkipped() {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	for subject in ["Merge branch 'main' into fix/1", "Merge pull request #4 from a/b", "chore(release): prepare for v1.2.0", "chore(deps): bump swift-log", "chore(deps-dev): bump vite", "chore(pr): sync", "chore(pull): sync", "chore: bump version to 1.2.0", "Bump v0.3.1", "release v1.2.0", "v1.2.0"] {
		#expect(Changelog.group(subject, "", Changelog.builtin) == nil, "\(subject)")
	}
	for subject in ["feat: bump the zoom level to 1.5.0", "chore: tidy the board", "Release notes page opens"] {
		#expect(Changelog.group(subject, "", Changelog.builtin) != nil, "\(subject)")
	}
	let sorted = Changelog.grouped([["sha": "a", "subject": "chore(deps): bump x", "body": ""], ["sha": "b", "subject": "feat: add x", "body": ""]], [:], Changelog.builtin)
	#expect(sorted.groups.flatMap(\.commits).count == 1)
	#expect(sorted.skipped.count == 1)
}

@Test func pathFilterKeepsCommitsAndFilesUnderTheFolders() throws {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let root = NSTemporaryDirectory() + "slycbar-changelog-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? FileManager.default.removeItem(atPath: root) }
	let one = commit(root, ["web/a.txt": "one\n"], "feat: web page\n\nThe page opens.")
	let two = commit(root, ["api/b.txt": "two\n"], "fix: api answer")
	let three = commit(root, ["web/a.txt": "one\nmore\n", "api/b.txt": "two\nmore\n"], "feat: both")

	let all = try #require(Changelog.history(["--reverse", one + ".." + three], [], root))
	#expect(all.map { $0["sha"] as? String ?? "" } == [two, three])
	let web = try #require(Changelog.history(["--reverse", "HEAD"], ["web"], root))
	#expect(web.map { $0["sha"] as? String ?? "" } == [one, three])
	#expect(web[0]["subject"] as? String == "feat: web page")
	#expect(web[0]["body"] as? String == "The page opens.")
	#expect(web[0]["author"] as? String == "Test")
	let api = try #require(Changelog.history(["--reverse", "HEAD"], ["api/"], root))
	#expect(api.map { $0["sha"] as? String ?? "" } == [two, three])
	#expect(try #require(Changelog.history(["--no-walk", two], ["web"], root)).isEmpty)
	#expect(try #require(Changelog.history(["--no-walk", two], ["api"], root)).count == 1)
	#expect(Changelog.history(["--no-walk", "nope"], [], root) == nil)

	let both = Changelog.changes(three, [], root)
	#expect(both.files.map(\.path).sorted() == ["api/b.txt", "web/a.txt"])
	#expect(both.files.allSatisfy { $0.added == 1 && $0.removed == 0 })
	let only = Changelog.changes(three, ["web"], root)
	#expect(only.files.map(\.path) == ["web/a.txt"])
	#expect(only.diffs.map(\.path) == ["web/a.txt"])
	#expect(only.diffs[0].text.hasPrefix("diff --git a/web/a.txt b/web/a.txt"))
	#expect(only.diffs[0].text.contains("+more"))
}

@Test func diffsAreCutLargestFirstAndNamed() {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let line = String(repeating: "x", count: 99) + "\n"
	let small = (path: "small.txt", text: String(repeating: line, count: 5))
	let big = (path: "big.txt", text: String(repeating: line, count: 80))
	let mid = (path: "mid.txt", text: String(repeating: line, count: 30))

	let whole = Changelog.cut([small, big, mid], 100000)
	#expect(whole.cut.isEmpty)
	#expect(whole.text == [small.text, big.text, mid.text].joined(separator: "\n"))

	let trimmed = Changelog.cut([small, big, mid], 9000)
	#expect(trimmed.cut.count == 1)
	#expect(trimmed.cut[0]["path"] as? String == "big.txt")
	#expect(trimmed.cut[0]["size"] as? Int == big.text.count)
	#expect((trimmed.cut[0]["kept"] as? Int ?? 0) >= Changelog.diffLeast)
	#expect(trimmed.text.contains(small.text))
	#expect(trimmed.text.contains(mid.text))
	#expect(trimmed.text.hasSuffix("\n[cut]") == false)
	#expect(trimmed.text.contains("\n[cut]"))
	#expect(trimmed.text.count <= 9000 + 20)

	let dropped = Changelog.cut([small, big, mid], 3000)
	let names = dropped.cut.map { $0["path"] as? String ?? "" }
	#expect(names.contains("big.txt") && names.contains("mid.txt"))
	#expect(dropped.cut.allSatisfy { ($0["kept"] as? Int ?? 1) < ($0["size"] as? Int ?? 0) })
	#expect(dropped.text.count <= 3000 + 40)
}

@Test func diffsSplitPerFile() {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let diff = "diff --git a/one.txt b/one.txt\nindex 1..2 100644\n--- a/one.txt\n+++ b/one.txt\n@@ -1 +1 @@\n-a\n+b\ndiff --git a/dir/two.txt b/dir/two.txt\nnew file mode 100644\n+c"
	let split = Changelog.parts(diff)
	#expect(split.map(\.path) == ["one.txt", "dir/two.txt"])
	#expect(split[0].text.hasSuffix("+b"))
	#expect(split[1].text.hasPrefix("diff --git a/dir/two.txt"))
	#expect(Changelog.parts("").isEmpty)
}

@Test func theModelAnswerIsParsed() {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let routes = ["/", "/news", "/settings"]
	let plain = Changelog.parse("[{\"text\": \"The news page orders posts by weight\", \"route\": \"/news\", \"task\": 12, \"group\": \"Features\"}, {\"text\": \"Settings keep the language\", \"route\": \"/nowhere\", \"task\": \"#99\", \"group\": \"Bug Fixes\"}]", routes, [], [12])
	#expect(plain.lines.count == 2)
	#expect(plain.skipped.isEmpty)
	#expect(plain.lines[0]["route"] as? String == "/news")
	#expect(plain.lines[0]["task"] as? Int == 12)
	#expect(plain.lines[0]["group"] as? String == "Features")
	#expect(plain.lines[1]["route"] as? String == "")
	#expect(plain.lines[1]["task"] == nil)

	let empty = Changelog.parse("[]\nThe change renames a function and adds a test.", routes, [], [])
	#expect(empty.lines.isEmpty)
	#expect(empty.skipped == "The change renames a function and adds a test.")

	let fenced = Changelog.parse("```json\n[{\"text\": \"Posts open in a new tab\", \"route\": \"/\", \"task\": \"7\", \"group\": \"Features\"}]\n```", routes, [], [7])
	#expect(fenced.lines.count == 1)
	#expect(fenced.lines[0]["task"] as? Int == 7)
	#expect(fenced.skipped.isEmpty)

	let fencedEmpty = Changelog.parse("```json\n[]\n```\nOnly tests changed.", routes, [], [])
	#expect(fencedEmpty.lines.isEmpty)
	#expect(fencedEmpty.skipped == "Only tests changed.")

	let seen = Changelog.parse("[{\"text\": \"Posts open in a new tab\"}, {\"text\": \"posts open in a new tab\"}, {\"text\": \"  \"}, {\"text\": \"Posts can be pinned\"}]", routes, ["Posts open in a new tab"], [])
	#expect(seen.lines.map { $0["text"] as? String ?? "" } == ["Posts can be pinned"])
	#expect(seen.skipped == "")

	let none = Changelog.parse("[]", routes, [], [])
	#expect(none.lines.isEmpty && none.skipped.isEmpty)
}

@Test func writeCarriesTheCompareLinkOnlyWithGithubAndAPreviousTag() {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let tags = ["v0.9.0", "v0.10.0", "v0.2.0"]
	#expect(Changelog.compare("git@github.com:nimling/slycbar.git", tags, "v0.11.0") == "[Compare v0.10.0...v0.11.0](https://github.com/nimling/slycbar/compare/v0.10.0...v0.11.0)")
	#expect(Changelog.compare("https://github.com/nimling/slycbar.git", tags, "v0.10.0") == "[Compare v0.9.0...v0.10.0](https://github.com/nimling/slycbar/compare/v0.9.0...v0.10.0)")
	#expect(Changelog.compare("https://github.com/nimling/slycbar", tags, "v0.3.0") == "[Compare v0.2.0...v0.3.0](https://github.com/nimling/slycbar/compare/v0.2.0...v0.3.0)")
	#expect(Changelog.compare("https://github.com/nimling/slycbar", tags, "v0.1.0") == nil)
	#expect(Changelog.compare("https://github.com/nimling/slycbar", [], "v0.1.0") == nil)
	#expect(Changelog.compare("https://gitlab.com/nimling/slycbar.git", tags, "v0.11.0") == nil)
	#expect(Changelog.compare("", tags, "v0.11.0") == nil)
}

@Test func aFixtureFolderGroupsItsCommitsAsItsConfigSays() throws {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let base = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("ChangelogFixtures").path
	let names = try FileManager.default.contentsOfDirectory(atPath: base).sorted()
	#expect(names.count >= 5)
	for name in names {
		let dir = base + "/" + name
		let loaded = Changelog.rules(dir + "/changelog.json")
		let rules = try #require(loaded.rules, "\(name): \(loaded.error)")
		let input = Base.json(dir + "/input.json")
		let held = input["held"] as? [String: String] ?? [:]
		let sorted = Changelog.grouped(input["commits"] as? [Json] ?? [], held, rules)
		let groups: [Json] = sorted.groups.map { ["name": $0.name, "shas": $0.commits.map { $0["sha"] as? String ?? "" }] }
		let actual: Json = ["groups": groups, "skipped": sorted.skipped.map { $0["sha"] as? String ?? "" }]
		#expect(Base.text(actual, pretty: true) == Base.text(Base.json(dir + "/expected.json"), pretty: true), "\(name)")
	}
}

@Test func aConfigThatCannotBeReadIsNamedNotSkipped() {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let dir = NSTemporaryDirectory() + "slycbar-changelog-config-\(getpid())-\(UInt32.random(in: 0..<100000))"
	try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
	defer { try? FileManager.default.removeItem(atPath: dir) }
	#expect(Changelog.rules(dir + "/none.json").rules != nil)
	Base.write(dir + "/text.json", "not json")
	#expect(Changelog.rules(dir + "/text.json").rules == nil)
	Base.write(dir + "/regex.json", "{\"parsers\": [{\"message\": \"^(feat\", \"group\": \"Features\"}]}")
	let regex = Changelog.rules(dir + "/regex.json")
	#expect(regex.rules == nil)
	#expect(regex.error.contains("parser 1"))
	Base.write(dir + "/group.json", "{\"parsers\": [{\"message\": \"^feat\"}]}")
	#expect(Changelog.rules(dir + "/group.json").error.contains("names no group"))
}

@Test func changeFilesAreReadIntoLinesAndTheHighestBump() throws {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let dir = NSTemporaryDirectory() + "slycbar-changes-\(getpid())-\(UInt32.random(in: 0..<100000))"
	try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
	defer { try? FileManager.default.removeItem(atPath: dir) }
	Base.write(dir + "/a-news.md", "---\nbump: minor\nroute: /news\n---\n\nThe news page orders posts\nby weight.\n")
	Base.write(dir + "/b-crash.md", "---\nbump: \"patch\"\n---\nSettings keep the language.\n")
	Base.write(dir + "/README.md", "not a change")
	Base.write(dir + "/notes.txt", "not a change")
	let found = Changelog.sets(dir)
	#expect(found.error.isEmpty)
	#expect(found.bump == "minor")
	#expect(found.files == [dir + "/a-news.md", dir + "/b-crash.md"])
	#expect(found.lines.map { $0["text"] as? String ?? "" } == ["The news page orders posts by weight.", "Settings keep the language."])
	#expect(found.lines[0]["route"] as? String == "/news")
	Base.write(dir + "/c-major.md", "---\nbump: major\n---\nThe board is rebuilt.\n")
	#expect(Changelog.sets(dir).bump == "major")
	Base.write(dir + "/d-none.md", "---\nbump: huge\n---\nA line.\n")
	#expect(Changelog.sets(dir).error.contains("d-none.md names no bump"))
	Base.write(dir + "/d-none.md", "---\nbump: patch\n---\n\n")
	#expect(Changelog.sets(dir).error.contains("holds no line"))
}

@Test func anEntryIsNotWrittenBeforeItsDate() throws {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let noon = try #require(Changelog.until("2026-12-10T12:00"))
	let day = try #require(Changelog.until("2026-12-10"))
	#expect(noon.timeIntervalSince(day) == 12 * 3600)
	#expect(Changelog.until("2026-13-10") == nil)
	#expect(Changelog.until("tomorrow") == nil)
	#expect(Changelog.early("2026-12-10T12:00", noon.addingTimeInterval(-60)))
	#expect(!Changelog.early("2026-12-10T12:00", noon))
	#expect(!Changelog.early("2026-12-10T12:00", noon.addingTimeInterval(60)))
	#expect(!Changelog.early("", Date.distantPast))
	#expect(Changelog.early("2026-12-10", day.addingTimeInterval(-1)))
	#expect(!Changelog.early("2026-12-10", day))
}

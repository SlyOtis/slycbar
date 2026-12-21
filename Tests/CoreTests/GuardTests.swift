import Foundation
import Testing
@testable import Core
@testable import Kit

@Test func aCommandFindsItsFamilyPastCdAndEnv() {
	#expect(Compress.family("cd web && FOO=1 pnpm exec vitest run") == "tests")
	#expect(Compress.family("go vet ./...") == "go")
	#expect(Compress.family("git -C x status --short") == "status")
	#expect(Compress.family("just test-hurl cv") == "hurl")
	#expect(Compress.family("pnpm exec vue-tsc --noEmit") == "lint")
	#expect(Compress.family("smig up --env=.env") == "smig")
	#expect(Compress.family("rg -n foo src") == "grep")
	#expect(Compress.family("echo hi") == nil)
}

@Test func aCommandHasAFamilyOnlyWhenEveryStepIsInIt() {
	#expect(Compress.family("grep -n x a.css; cat b.svelte c.svelte") == nil)
	#expect(Compress.family("grep -n x a.css && sed -n 1,40p b.svelte") == nil)
	#expect(Compress.family("grep -n x a.css\ncat b.svelte") == nil)
	#expect(Compress.family("cd web && grep -n x a.css; rg -n y src | head") == "grep")
	#expect(Compress.family("export A=1; git status && git -C x status -s") == "status")
	#expect(Compress.family("cd web") == nil)
}

@Test func onlyTheOutputOfAFamilyCommandThatPrintsIsCut() {
	let long: Json = ["stdout": (0..<400).map { "src/a.go:\($0): match \($0)" }.joined(separator: "\n"), "stderr": "", "interrupted": false]
	#expect((Compress.cut(["command": "grep -rn match src"], long)?["stdout"] as? String)?.contains("slyed compress get") == true)
	#expect(Compress.cut(["command": "git log > out.txt"], long) == nil)
	#expect(Compress.cut(["command": "git diff | tee d.txt"], long) == nil)
	#expect(Compress.cut(["command": "go test ./...", "run_in_background": true], long) == nil)
	#expect(Compress.cut(["command": "git add -p"], long) == nil)
	#expect(Compress.cut(["command": "ls -la"], long) == nil)
	#expect(Compress.cut(["command": "grep -rn match src; cat src/a.svelte"], long) == nil)
	#expect(Compress.cut(["command": "grep -n match a.css && sed -n 1,9p b.svelte"], long) == nil)
	#expect((Compress.cut(["command": "cd src && grep -rn match . ; rg -n match ."], long)?["stdout"] as? String)?.contains("slyed compress get") == true)
	#expect(Compress.cut(["command": "git log -5"], ["stdout": "short", "stderr": ""]) == nil)
	#expect(Compress.cut(["command": "rg -n match src"], long)?["interrupted"] as? Bool == false)
}

@Test func goKeepsFailuresAndCountsPassingPackages() {
	let text = (0..<30).map { "ok  \tpkg/\($0)\t0.1s" }.joined(separator: "\n") + "\n--- FAIL: TestX (0.00s)\n    x_test.go:12: want 1 got 2\nFAIL\tpkg/x\t0.2s\n"
	let out = Compress.squeeze("go", text)
	#expect(out.contains("--- FAIL: TestX"))
	#expect(out.contains("x_test.go:12"))
	#expect(out.contains("30 packages ok"))
	#expect(!out.contains("pkg/3\t"))
}

@Test func diffKeepsCountsPerFile() {
	let body = (0..<100).map { "+line \($0)" }.joined(separator: "\n")
	let out = Compress.squeeze("diff", "diff --git a/x.go b/x.go\nindex 1..2\n--- a/x.go\n+++ b/x.go\n@@ -1 +1,100 @@\n" + body)
	#expect(out.contains("1 files, +100 -0"))
	#expect(out.contains("x.go (+100 -0)"))
	#expect(out.contains("more changed lines"))
}

@Test func lintKeepsErrorsAndCountsWarnings() {
	let text = "/r/web/a.vue\n  1:1  warning  x  vue/one\n  2:1  warning  y  vue/one\n  3:1  error  z  no-undef\n\n✖ 3 problems (1 error, 2 warnings)\n"
	let out = Compress.squeeze("lint", text)
	#expect(out.contains("/r/web/a.vue"))
	#expect(out.contains("no-undef"))
	#expect(out.contains("vue/one ×2"))
	#expect(out.contains("✖ 3 problems"))
}

@Test func fitKeepsHeadAndTail() {
	let text = (0..<1000).map { "line \($0)" }.joined(separator: "\n")
	let out = Compress.fit(text, 1200)
	#expect(out.hasPrefix("line 0\n"))
	#expect(out.hasSuffix("line 999"))
	#expect(out.contains("lines elided"))
	#expect(out.utf8.count <= 1300)
}

@Test func pollingIsRefused() {
	#expect(Guard.polls(["command": "sleep 30"]) != nil)
	#expect(Guard.polls(["command": "sleep 1"]) == nil)
	#expect(Guard.polls(["command": "until curl -s x; do sleep 2; done"]) != nil)
	#expect(Guard.polls(["command": "echo 'sleep 60'"]) == nil)
	#expect(Guard.polls(["command": "sleep 60", "run_in_background": true]) == nil)
}

@Test func aGrepPatternIsAnIdentifierOrNot() {
	#expect(Guard.plain("\\bGetCvs\\b") == "GetCvs")
	#expect(Guard.plain("func GetCvs") == "GetCvs")
	#expect(Guard.plain("Get.*Cvs") == nil)
	#expect(Guard.plain("abc") == nil)
}

@Test func aLongHandbackNeedsItsLines() {
	let long = Array(repeating: "word", count: 90).joined(separator: " ")
	#expect(Guard.handback(long) != nil)
	#expect(Guard.handback("done\nnot looked: none") == nil)
	#expect(Guard.handback(long + "\n#12 built the thing (slyed tasks report 12 put go built abc \"x\")\nnot looked: web") == nil)
	#expect(Guard.handback("short") != nil)
}

@Test func aLateResultAddsNothing() {
	#expect(Guard.deadline(0.1, "late") { Thread.sleep(forTimeInterval: 1); return "slow" } == "late")
	#expect(Guard.deadline(1, "late") { "fast" } == "fast")
}

private func repo(_ files: [String: String], facts: Json = [:]) -> String {
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let dir = NSTemporaryDirectory() + "slycbar-guard-\(getpid())-\(UInt32.random(in: 0..<100000))"
	let identity = ["GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com", "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
	try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
	_ = Base.run("/usr/bin/git", ["-C", dir, "init", "-q", "-b", "main"], env: Base.tools().merging(identity) { $1 })
	for (path, text) in files {
		try? FileManager.default.createDirectory(atPath: (dir + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		Base.write(dir + "/" + path, text)
	}
	_ = Base.run("/usr/bin/git", ["-C", dir, "add", "-A"], env: Base.tools().merging(identity) { $1 })
	_ = Base.run("/usr/bin/git", ["-C", dir, "commit", "-q", "-m", "first"], env: Base.tools().merging(identity) { $1 })
	if !facts.isEmpty, let found = Guard.project(dir) { _ = Tasks.facts(put: facts, of: found.root) }
	return dir
}

@Test func aCommandIsSplitIntoItsWordsWithHeredocsKept() {
	let words = Guard.tokens("cd web && gh pr create --title 'feat: a b' --body \"$(cat <<'EOF'\nOne\n\n## What\nIt \"opens\" (a page).\nEOF\n)\" --base main; echo done")
	#expect(words.count == 3)
	#expect(words[0] == ["cd", "web"])
	#expect(words[1].prefix(4) == ["gh", "pr", "create", "--title"])
	#expect(words[1][4] == "feat: a b")
	#expect(words[1][6] == "One\n\n## What\nIt \"opens\" (a page).")
	#expect(words[1].suffix(2) == ["--base", "main"])
	#expect(words[2] == ["echo", "done"])
	#expect(Guard.tokens("git -C \"my dir\" push origin main") == [["git", "-C", "my dir", "push", "origin", "main"]])
}

@Test func aShapeNamesTheKeysAndTypesOfAnObject() {
	let shape: Json = ["name": "string", "type": "block|hook", "title?": "string", "files": [["path": "string", "size?": "number"] as Json], "on": "boolean"]
	#expect(Guard.shaped(shape, ["name": "a", "type": "hook", "files": [["path": "x"]], "on": true] as Json, "i").isEmpty)
	let bad = Guard.shaped(shape, ["name": 3, "type": "lib", "title": "t", "files": [["path": "x", "size": "big"], ["size": 1]], "on": 1] as Json, "i")
	#expect(bad.contains("i.name is number, expected string"))
	#expect(bad.contains("i.type is string, expected block|hook"))
	#expect(bad.contains("i.files[0].size is string, expected number"))
	#expect(bad.contains("i.files[1].path is missing"))
	#expect(bad.contains("i.on is number, expected boolean"))
	#expect(Guard.shaped(shape, ["a"], "i") == ["i is array, expected an object"])
}

@Test func aRegistryFileIsHeldToItsDeclaredShape() {
	let registry = "{\"name\": \"x\", \"items\": [{\"name\": \"a\", \"type\": \"lib\"}, {\"name\": \"b\"}, {\"name\": \"a\", \"type\": \"lib\"}]}"
	let dir = repo(["registry.json": registry])
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let rule: Json = ["file": "registry.json", "items": "items", "shape": ["name": "string", "type": "lib|hook"] as Json, "unique": "name"]
	let problems = Guard.registry(dir, rule)
	#expect(problems == ["registry.json items[1].type is missing", "registry.json items[2].name a is held twice"])
	#expect(Guard.registry(dir, ["file": "registry.json", "items": "nothing", "shape": "any"]) == ["registry.json has no nothing"])
	#expect(Guard.registry(dir, ["file": "missing.json", "items": "items", "shape": "any"]) == ["missing.json is not json"])
	#expect(Guard.registry(dir, ["file": "registry.json", "items": "name", "shape": "any"]) == ["registry.json name is string, expected an array"])
}

@Test func aFileOverItsBudgetFailsAndAMissingOneIsNamed() {
	let dir = repo(["small.txt": "12345", "big.txt": String(repeating: "x", count: 100)])
	defer { try? FileManager.default.removeItem(atPath: dir) }
	#expect(Guard.sizes(dir, ["small.txt": 5, "big.txt": 100]).isEmpty)
	#expect(Guard.sizes(dir, ["small.txt": 4]) == ["small.txt: 5 bytes, 1 over its budget of 4"])
	#expect(Guard.sizes(dir, ["gone.txt": 10]) == ["gone.txt: missing, its budget is 10 bytes"])
	#expect(Guard.sizes(dir, ["small.txt": "ten"]) == ["small.txt: the budget is not a number of bytes"])
}

@Test func aPullRequestBodyIsHeldToTheShapeTheProjectDeclares() {
	let rules: Json = ["title": ["pattern": "^(feat|fix): \\S", "max": 30] as Json, "body": ["max": 400, "match": ["^Closes #\\d+"], "forbid": ["Test plan"], "boxes": true,
		"sections": [["name": "What", "max": 20] as Json, ["name": "Why"] as Json]] as Json]
	let good = "Closes #4\n\n## What\nIt opens.\n\n## Why\nIt was shut.\n\n- [x] done\n"
	#expect(Guard.shape("feat: open it", good, rules).isEmpty)
	let bad = Guard.shape("Open it, a very long title that is over", "## Why\n\n## What\nThis is far more than twenty characters.\n\nTest plan\n- [ ] open\n<!-- Closes #9 -->", rules)
	#expect(bad.contains("the title \"Open it, a very long title that is over\" does not match ^(feat|fix): \\S"))
	#expect(bad.contains("the title has 39 characters, the limit is 30"))
	#expect(bad.contains("the body does not match ^Closes #\\d+"))
	#expect(bad.contains("the body matches Test plan, which this project forbids"))
	#expect(bad.contains("\"## What\" has 62 characters, the limit is 20"))
	#expect(bad.contains("\"## Why\" is empty"))
	#expect(bad.contains("\"## Why\" is out of order"))
	#expect(bad.contains("1 checklist boxes are not ticked"))
	#expect(Guard.shape(nil, nil, rules).isEmpty)
	#expect(Guard.shape("feat: x", "## Why\nx", ["body": ["sections": [["name": "What"] as Json]] as Json]) == ["the body has no \"## What\" section"])
}

@Test func aPullRequestCommandIsRefusedOnlyWhereTheProjectDeclaresAShape() {
	let rules = "{\"pr\": {\"title\": {\"pattern\": \"^feat: \"}, \"body\": {\"match\": [\"^Closes #\\\\d+\"]}}}"
	let shaped = repo([".claude/guard.json": rules])
	let bare = repo(["a.txt": "a"])
	defer {
		try? FileManager.default.removeItem(atPath: shaped)
		try? FileManager.default.removeItem(atPath: bare)
	}
	let heredoc = "gh pr create --title \"feat: x\" --body \"$(cat <<'EOF'\nCloses #3\n\nIt opens.\nEOF\n)\""
	#expect(Guard.pulled(heredoc, shaped) == nil)
	#expect(Guard.pulled("gh pr create --title \"fix: x\" --body \"Closes #3\"", shaped)?.contains("does not match ^feat: ") == true)
	#expect(Guard.pulled("gh pr create --title \"feat: x\" --body \"No issue\"", shaped)?.contains("the body does not match") == true)
	#expect(Guard.pulled("gh pr create --fill", shaped)?.contains("is not given") == true)
	#expect(Guard.pulled("gh pr edit 4 --add-label x", shaped) == nil)
	#expect(Guard.pulled("gh pr edit 4 --body-file body.md", shaped)?.contains("the body does not match") == true)
	#expect(Guard.pulled("gh pr view 4", shaped) == nil)
	#expect(Guard.pulled("gh pr create --fill", bare) == nil)
	Base.write(shaped + "/body.md", "Closes #7\nText")
	#expect(Guard.pulled("gh pr edit 4 --body-file body.md", shaped) == nil)
}

@Test func aPushWaitsForTheGateOfTheProject() {
	let failing = repo(["a.txt": "a"], facts: ["gate": "echo broken; exit 3"])
	let passing = repo(["a.txt": "a"], facts: ["gate": "true"])
	let none = repo(["a.txt": "a"])
	defer { [failing, passing, none].forEach { try? FileManager.default.removeItem(atPath: $0) } }
	let reason = Guard.pushed("git push origin main", failing)
	#expect(reason?.contains("exited 3") == true)
	#expect(reason?.contains("broken") == true)
	#expect(Guard.pushed("cd x && git push", failing) != nil)
	#expect(Guard.pushed("git push --dry-run", failing) == nil)
	#expect(Guard.pushed("git status", failing) == nil)
	#expect(Guard.pushed("git push", passing) == nil)
	#expect(Guard.pushed("git push", none) == nil)
	#expect(Guard.pushed("git -C \(failing) push", none) != nil)
	#expect(!Base.read(passing + "/.git/slycbar-gate").isEmpty)
	#expect(Tasks.facts(put: ["gate": "exit 9"], of: Guard.project(passing)!.root))
	Base.write(passing + "/changed.txt", "x")
	#expect(Guard.pushed("git push", passing)?.contains("exited 9") == true)
}

@Test func aFormatterRunsOnTheEditedFileOnlyWhereOneIsConfigured() {
	let dir = repo(["a.txt": "a"], facts: ["format": ["txt": "perl -pi -e 's/hello/HELLO/'", "bad": "exit 4;"]])
	let bare = repo(["a.txt": "a"])
	defer {
		try? FileManager.default.removeItem(atPath: dir)
		try? FileManager.default.removeItem(atPath: bare)
	}
	Base.write(dir + "/one.txt", "hello\n")
	Base.write(dir + "/one.md", "hello\n")
	Base.write(dir + "/one.bad", "hello\n")
	#expect(Guard.format(dir + "/one.md") == nil)
	#expect(Guard.format(dir + "/gone.txt") == nil)
	#expect(Guard.format(bare + "/a.txt") == nil)
	#expect(Base.read(bare + "/a.txt") == "a")
	#expect(Guard.format(dir + "/one.bad")?.contains("exited 4") == true)
	#expect(Guard.format(dir + "/one.txt") == nil)
	#expect(Base.read(dir + "/one.txt") == "HELLO\n")
	#expect(Base.read(dir + "/one.md") == "hello\n")
}

@Test func aNotDonePointNamedUnderQuestionsIsHeld() {
	let reply = "**Done**\n\nBuilt.\n\n**Not done**\n\n1. The notifier.\n2. The board.\n\n**Questions**\n\nQ15, on 1 and 2: which order?\n"
	#expect(Guard.unheld(reply) == nil)
	let part = "**Not done**\n\n1. The notifier.\n2. The board.\n\n**Questions**\n\nQ3, on 2: which order?\n"
	#expect(Guard.unheld(part)?.contains("1. The notifier.") == true)
	#expect(Guard.unheld(part)?.contains("2. The board.") == false)
}

@Test func aNotDonePointThatNamesWhatItWaitsOnIsHeld() {
	let reply = "**Not done**\n\n1. The merge, waits on your review.\n2. The deploy, blocked by the gate\n3. The rename, see Q4\n"
	#expect(Guard.unheld(reply) == nil)
}

@Test func aNotDonePointNothingBlocksRefusesTheStop() {
	let reply = "**Done**\n\nBuilt.\n\n**Not done**\n\n1. The notifier is not changed.\n2. The merge, waits on your word.\n3. The docs\n   are not written.\n\n**Questions**\n\nQ1, on 2: which branch?\n"
	let reason = Guard.unheld(reply)
	#expect(reason?.contains("1. The notifier is not changed.") == true)
	#expect(reason?.contains("3. The docs are not written.") == true)
	#expect(reason?.contains("2. The merge") == false)
	#expect(reason?.contains("the mcp tool `ask`") == true)
	#expect(reason?.contains("under **Questions**") == false)
	#expect(Guard.unheld("**Done**\n\nAll of it.\n") == nil)
}

@Test func aMarkdownFileUnderTheTaskFolderIsHeldLikeAnyOtherAndTheFocusFileIsNotAMarkdownPath() {
	#expect(Guard.shelled("echo x > .claude/tasks/1-a.md", "/app") == "/app/.claude/tasks/1-a.md")
	#expect(Guard.docs("Bash", ["command": "echo x > .claude/tasks/1-a.md"], "", "/app", "")?.reason.contains("/app/.claude/tasks/1-a.md") == true)
	let shelled = Guard.docs("Bash", ["command": "echo x > .claude/tasks/1-a.md"], "", "/app", "")?.reason ?? ""
	#expect(shelled.contains("Write or Edit tool"))
	#expect(!shelled.contains("review"))
	#expect(Guard.shelled("echo frontend > .claude/tasks/focus", "/app") == nil)
}

@Test func aMarkdownFileIsWrittenWithoutAReviewAndAnInstructionFileNeedsTheAgentMarkdownSkill() throws {
	let folder = NSTemporaryDirectory() + "slycbar-docs-\(getpid())-\(UInt32.random(in: 0..<100000))"
	try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
	defer { try? FileManager.default.removeItem(atPath: folder) }
	let bare = folder + "/bare.jsonl"
	let loaded = folder + "/loaded.jsonl"
	Base.write(bare, "{\"type\":\"user\",\"message\":\"hello\"}\n{\"name\":\"Skill\",\"input\":{\"skill\":\"clean-code\"}}\n")
	Base.write(loaded, "{\"type\":\"assistant\"}\n{\"name\":\"Skill\",\"input\":{\"skill\":\"agent-markdown\"}}\n")
	#expect(Guard.docs("Write", ["content": "# x"], "/app/README.md", "/app", bare) == nil)
	#expect(Guard.docs("Write", ["content": "# x"], "/app/docs/page.nimpress", "/app", bare) == nil)
	#expect(Guard.docs("Write", ["content": "# x"], "/app/.nimpress/page.md", "/app", bare) == nil)
	let refused = Guard.docs("Write", ["content": "# x"], "/app/.claude/rules/x.md", "/app", bare)
	#expect(refused?.ask == false)
	#expect(refused?.reason.contains("agent-markdown") == true)
	#expect(Guard.docs("Write", ["content": "# x"], "/app/CLAUDE.md", "/app", bare)?.reason.contains("agent-markdown") == true)
	#expect(Guard.docs("Write", ["content": "# x"], "/app/.claude/rules/x.md", "/app", loaded) == nil)
	#expect(Guard.docs("Edit", ["old_string": "a", "new_string": "b"], "/app/.claude/state/x.md", "/app", bare) == nil)
}

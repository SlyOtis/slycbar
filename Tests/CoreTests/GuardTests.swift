import Foundation
import Testing
@testable import Core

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

@Test func onlyAFamilyCommandThatPrintsIsRewritten() {
	#expect(Compress.rewrite(["command": "git log -5"]) != nil)
	#expect(Compress.rewrite(["command": "git log > out.txt"]) == nil)
	#expect(Compress.rewrite(["command": "git diff | tee d.txt"]) == nil)
	#expect(Compress.rewrite(["command": "go test ./... 2>&1"]) != nil)
	#expect(Compress.rewrite(["command": "go test ./...", "run_in_background": true]) == nil)
	#expect(Compress.rewrite(["command": "git add -p"]) == nil)
	#expect(Compress.rewrite(["command": "ls -la"]) == nil)
	#expect((Compress.rewrite(["command": "grep -rn 'it''s' ."])?["command"] as? String)?.contains("compress wrap -- 'grep -rn '\\''it'\\'''\\''s'\\'' .'") == true)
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
	#expect(Guard.handback(long + "\n#12 built the thing (slybar tasks report 12 put go built abc \"x\")\nnot looked: web") == nil)
	#expect(Guard.handback("short") != nil)
}

@Test func aLateResultAddsNothing() {
	#expect(Guard.deadline(0.1, "late") { Thread.sleep(forTimeInterval: 1); return "slow" } == "late")
	#expect(Guard.deadline(1, "late") { "fast" } == "fast")
}

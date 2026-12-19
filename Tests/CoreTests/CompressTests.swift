import Foundation
import Testing
@testable import Core
@testable import Kit

@Test func aUserPipelineOfTheSameNameReplacesTheBuiltInOne() {
	let own = #"[{"name": "go", "match": "^go\\s+run\\b", "steps": ["dedup"]}, {"name": "mine", "match": "^make\\b", "steps": [{"step": "truncate", "lines": 3}]}]"#
	let all = Compress.load(Compress.builtin, own)
	#expect(all.filter { $0.name == "go" }.count == 1)
	#expect(all.first { $0.name == "go" }?.steps.map(\.name) == ["dedup"])
	#expect(all.prefix(2).map(\.name) == ["go", "mine"])
	#expect(all.contains { $0.name == "grep" && $0.steps.map(\.name) == ["grep_group"] })
	#expect(all.count == Compress.load(Compress.builtin, "[]").count + 1)
}

@Test func aBrokenUserPipelineIsSkipped() {
	let own = #"[{"name": "bad", "match": "(", "steps": ["dedup"]}, {"name": "none"}, {"name": "go", "match": "^(", "steps": ["dedup"]}]"#
	let all = Compress.load(Compress.builtin, own)
	#expect(!all.contains { $0.name == "bad" || $0.name == "none" })
	#expect(all.first { $0.name == "go" }?.steps.map(\.name) == ["go"])
	#expect(Compress.load(Compress.builtin, "not json").count == Compress.load(Compress.builtin, "[]").count)
}

@Test func everyBuiltInStepExists() {
	for chain in Compress.load(Compress.builtin, "[]") {
		for step in chain.steps { #expect(Compress.steps[step.name] != nil) }
	}
}

@Test func theLogPipelineDedupesAndCutsAtTwoHundred() {
	let all = (0..<300).map { "line \($0)" } + Array(repeating: "same", count: 4)
	let want = Array(Compress.dedupe(all).prefix(200)).joined(separator: "\n")
	#expect(Compress.squeeze("log", all.joined(separator: "\n")) == want)
}

@Test func theGrepPipelineIsTheGroupedGrep() {
	let text = (0..<50).map { "src/a.go:\($0): match \($0)" }.joined(separator: "\n")
	#expect(Compress.squeeze("grep", text) == Compress.grep(Compress.lines(text)).joined(separator: "\n"))
	#expect(Compress.squeeze("grep", text).hasPrefix("50 matches in 1 files"))
}

@Test func theCommandsOfTheBuiltInFamiliesStillMatch() {
	#expect(Compress.family("git -C x log -5") == "gitlog")
	#expect(Compress.family("git show HEAD") == "diff")
	#expect(Compress.family("just test-hurl x") == "hurl")
	#expect(Compress.family("cat web/pnpm-lock.yaml") == "lock")
	#expect(Compress.family("cat package.json") == nil)
}

@Test func rleCollapsesRunsOfLinesThatTrimEqual() {
	let out = Compress.rle(["a", "  b", "b", "b   ", "c", "c", ""], 3)
	#expect(out == ["a", "  b", "[… ×3 identical lines …]", "c", "c", ""])
	#expect(Compress.rle(["", "", "", ""], 3).count == 4)
}

@Test func truncateClipsLinesAndWindows() {
	let step = Compress.steps["truncate"]!
	let all = ["short", String(repeating: "x", count: 50)] + (0..<10).map { "l\($0)" }
	#expect(step(["lines": 4], all) == Array(all.prefix(4)))
	#expect(step(["lines": 4, "more": "lines"], all).last == "  +8 more lines")
	#expect(step(["chars": 10], all)[1] == String(repeating: "x", count: 10) + "…")
	#expect(step([:], all) == all)
}

@Test func lockfileKeepsNameAtVersion() {
	let cargo = (0..<30).flatMap { ["[[package]]", "name = \"crate\($0)\"", "version = \"1.\($0).0\"", "source = \"registry+https://github.com/rust-lang/crates.io-index\"", "checksum = \"abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789\"", ""] }
	let out = Compress.lockfile(cargo)
	#expect(out.first == "Cargo.lock: 30 packages")
	#expect(out.contains("crate7@1.7.0"))
	#expect(out.count == 31)
	let npm = #"{"name": "x", "lockfileVersion": 3, "packages": {"": {"name": "x"}, "node_modules/left-pad": {"version": "1.3.0", "resolved": "https://registry.npmjs.org/left-pad/-/left-pad-1.3.0.tgz", "integrity": "sha512-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}}}"#
	#expect(Compress.lockfile(Compress.lines(npm)) == ["package-lock.json: 1 packages", "left-pad@1.3.0"])
	let plain = ["just", "text"]
	#expect(Compress.lockfile(plain) == plain)
}

@Test func minifyJsonCompactsAndLeavesOtherTextAlone() {
	#expect(Compress.minify(["{", "  \"b\": 1,", "  \"a\": [1, 2]", "}"]) == ["{\"a\":[1,2],\"b\":1}"])
	#expect(Compress.minify(["not", "json"]) == ["not", "json"])
}

@Test func aPipelineBelowTheFloorIsCounted() {
	let long = (0..<200).map { "line \($0)" }
	let raw = long.joined(separator: "\n")
	let cut = Compress.cutting("log", [raw, raw])
	#expect(cut.before == raw.utf8.count * 2)
	#expect(Compress.off(cut.before, cut.after) < Compress.floor)
	let same = Array(repeating: "same line", count: 100).joined(separator: "\n")
	let more = Compress.cutting("log", [same])
	#expect(Compress.off(more.before, more.after) > Compress.floor)
	#expect(Compress.off(0, 0) == 0)
	#expect(Compress.off(200, 50) == 75)
}

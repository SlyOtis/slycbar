import Foundation
import Testing
@testable import Core

@Test func scopeRefusesWhatIsNotARepoPath() {
	#expect(Tasks.outside("Sources/Core/Tasks.swift") == nil)
	#expect(Tasks.outside("web/src/**") == nil)
	#expect(Tasks.outside("/etc/hosts") != nil)
	#expect(Tasks.outside("../lcp/src") != nil)
	#expect(Tasks.outside("GET:/api/tasks") != nil)
	#expect(Tasks.outside("a b") != nil)
	#expect(Tasks.outside("") != nil)
}

@Test func scopeOwnsPathsDirectoriesAndGlobs() {
	#expect(Tasks.owned(["Sources/Core"], "Sources/Core/Tasks.swift"))
	#expect(Tasks.owned(["Sources/Core/Tasks.swift"], "Sources/Core/Tasks.swift"))
	#expect(Tasks.owned(["web/src/**"], "web/src/pages/a.vue"))
	#expect(Tasks.owned(["*.md"], "README.md"))
	#expect(!Tasks.owned(["Sources/Core"], "Sources/CoreTests/a.swift"))
	#expect(Tasks.overlap(["Sources"], ["Sources/Core/Store.swift"]))
	#expect(Tasks.overlap(["Sources/Core/Store.swift"], ["Sources"]))
	#expect(!Tasks.overlap(["Sources/Core"], ["Tests"]))
	#expect(!Tasks.overlap([], ["Tests"]))
}

@Test func stepLinesParse() {
	let one = Tasks.step("Sources/Core/Tasks.swift:246 next skip drafts whose depends are open")
	#expect(one?.path == "Sources/Core/Tasks.swift")
	#expect(one?.line == 246)
	#expect(one?.symbol == "next")
	#expect(one?.what == "skip drafts whose depends are open")
	#expect(Tasks.step("a.go:3 - no symbol here")?.symbol == "")
	#expect(Tasks.step("a.go next what") == nil)
	#expect(Tasks.step("a.go:0 next what") == nil)
	#expect(Tasks.step("../a.go:3 next what") == nil)
}

@Test func titlesAlike() {
	#expect(Tasks.words("The Board of the tasks") == ["board", "tasks"])
	#expect(Tasks.alike("Scope as the one authority", "scope the one authority") == 1)
	#expect(Tasks.alike("Cheaper worktrees with links", "Cheaper worktrees, sparse") >= 0.6)
	#expect(Tasks.alike("Duplicates at take", "Plan steps and alignment") == 0)
	#expect(Tasks.alike("", "anything") == 0)
}

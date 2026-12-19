import Foundation
import Testing
@testable import Core
@testable import Kit

func lanesLog(_ commits: [(String, [String], String)]) -> String {
	commits.map { "\u{1e}" + $0.0 + "\u{1f}" + $0.1.joined(separator: " ") + "\u{1f}" + String($0.0.prefix(3)) + "\u{1f}subject\u{1f}who\u{1f}100\u{1f}" + $0.2 + "\n" }.joined()
}

@Test func lanesKeepALineOnOneLane() {
	let rows = Lanes.rows(lanesLog([("ccc", ["bbb"], "HEAD -> refs/heads/main"), ("bbb", ["aaa"], ""), ("aaa", [], "")]))
	#expect(rows.map(\.lane) == [0, 0, 0])
	#expect(rows.map(\.width) == [1, 1, 1])
	#expect(rows[0].joins.isEmpty && rows[0].leaves.map(\.at) == [0])
	#expect(rows[1].joins.map(\.at) == [0] && rows[1].leaves.map(\.at) == [0])
	#expect(rows[2].joins.map(\.at) == [0] && rows[2].leaves.isEmpty)
	#expect(rows[0].head && rows[0].branches == ["main"])
}

@Test func lanesOpenALaneAtAMergeAndCloseItAtTheFork() {
	let rows = Lanes.rows(lanesLog([("mmm", ["bbb", "ccc"], ""), ("bbb", ["aaa"], ""), ("ccc", ["aaa"], ""), ("aaa", [], "")]))
	#expect(rows.map(\.lane) == [0, 0, 1, 0])
	#expect(rows[0].leaves.map(\.at) == [0, 1])
	#expect(rows[0].leaves[0].color != rows[0].leaves[1].color)
	#expect(rows[1].through.map(\.at) == [1])
	#expect(rows[2].through.map(\.at) == [0] && rows[2].leaves.map(\.at) == [0])
	#expect(rows[3].joins.map(\.at) == [0] && rows[3].through.isEmpty)
	#expect(rows.map(\.width) == [2, 2, 2, 1])
}

@Test func lanesJoinTwoTipsIntoOneParent() {
	let rows = Lanes.rows(lanesLog([("t11", ["aaa"], ""), ("t22", ["aaa"], ""), ("aaa", [], "")]))
	#expect(rows.map(\.lane) == [0, 1, 0])
	#expect(rows[1].joins.isEmpty && rows[1].leaves.map(\.at) == [0])
	#expect(rows[2].joins.map(\.at) == [0])
}

@Test func lanesCollectEveryLaneThatWaitsForOneCommit() {
	let rows = Lanes.rows(lanesLog([("t11", ["aaa"], ""), ("t22", ["bbb"], ""), ("t33", ["aaa"], ""), ("bbb", ["aaa"], ""), ("aaa", [], "")]))
	#expect(rows.map(\.lane) == [0, 1, 2, 1, 0])
	#expect(rows[2].leaves.map(\.at) == [0])
	#expect(rows[3].leaves.map(\.at) == [0])
	#expect(rows[4].joins.map(\.at) == [0])
}

@Test func lanesPutAnUncommittedRowOnItsHead() {
	let rows = Lanes.rows(lanesLog([("bbb", ["aaa"], ""), ("aaa", [], "")]), [(path: "/work/tree", head: "bbb")])
	#expect(rows.map(\.id) == ["/work/tree", "bbb", "aaa"])
	#expect(rows[0].pending && !rows[1].pending)
	#expect(rows.map(\.lane) == [0, 0, 0])
	#expect(rows[1].joins.map(\.at) == [0])
}

@Test func lanesSortTheDecorations() {
	let rows = Lanes.rows(lanesLog([("aaa", [], "HEAD -> refs/heads/feat/6-git, refs/remotes/origin/main, refs/remotes/origin/HEAD, tag: refs/tags/v1, refs/stash, refs/heads/main")]))
	#expect(rows[0].branches == ["feat/6-git", "main"])
	#expect(rows[0].remotes == ["origin/main"])
	#expect(rows[0].head)
	#expect(Lanes.rows("").isEmpty)
}

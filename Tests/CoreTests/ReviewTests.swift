import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

private func scratch() -> String {
	let dir = NSTemporaryDirectory() + "slycbar-review-\(getpid())-\(UInt32.random(in: 0..<100000))"
	try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
	return dir
}

private func git(_ dir: String, _ args: [String]) -> String {
	let identity = ["GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com", "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
	return Base.run("/usr/bin/git", ["-C", dir] + args, env: Base.tools().merging(identity) { $1 }).out.trimmingCharacters(in: .whitespacesAndNewlines)
}

@Test func theSecondsOfAWaitAreANumberAboveZero() {
	#expect(Review.bound(nil) == 600)
	#expect(Review.bound(30) == 30)
	#expect(Review.bound("45") == 45)
	#expect(Review.bound(2.2) == 3)
	#expect(Review.bound(0) == nil)
	#expect(Review.bound(-5) == nil)
	#expect(Review.bound("soon") == nil)
	#expect(Review.bound(NSNull()) == nil)
}

private func reviews(_ dir: String) -> Store {
	Store(dir + "/store.db")!
}

@Test func aWaitReturnsAtItsBoundAndSaysHowLongItWaited() throws {
	let dir = scratch()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let store = reviews(dir)
	let id = try #require(Review.write(store, nil, ["state": "open", "changes": [] as [Json]] as Json))
	let started = Base.now
	let found = Review.wait(store, id, 1)
	#expect(found["waited"] as? Int == 1)
	#expect(found["plan"] as? Int == id)
	#expect(Base.now - started < 2.5)
	#expect(Review.wait(store, id, -4)["waited"] as? Int == 1)
	Review.write(store, id, ["state": "approved", "changes": [] as [Json]] as Json)
	let done = Review.wait(store, id, 600)
	#expect(done["waited"] == nil)
	#expect(done["state"] as? String == "approved")
}

@Test func aWaitWakesWhenANamedTargetChanges() throws {
	let dir = scratch()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	Base.write(dir + "/build.log", "one")
	Base.write(dir + "/still.log", "one")
	let store = reviews(dir)
	let id = try #require(Review.write(store, nil, ["state": "open", "dir": dir, "changes": [] as [Json], "watch": ["build": "build.log", "still": dir + "/still.log"]] as Json))
	Thread.detachNewThread {
		Thread.sleep(forTimeInterval: 0.4)
		Base.write(dir + "/build.log", "two")
	}
	let started = Base.now
	let found = Review.wait(store, id, 10)
	#expect(found["woke"] as? [String] == ["build"])
	#expect(found["waited"] == nil)
	#expect(Base.now - started < 5)
	#expect((found["watch"] as? [String: String])?.keys.sorted() == ["build", "still"])
}

@Test func aReviewIsStaleOnceTheHeadHasMoved() throws {
	let dir = scratch()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	_ = git(dir, ["init", "-q", "-b", "main"])
	Base.write(dir + "/a.txt", "one\n")
	_ = git(dir, ["add", "-A"])
	_ = git(dir, ["commit", "-q", "-m", "first"])
	let first = git(dir, ["rev-parse", "HEAD"])
	let store = reviews(dir)
	let placed = Review.place(store, ["changes": [["path": dir + "/a.txt", "contents": "two\n"] as Json]] as Json, nil)
	#expect(placed.failed == nil)
	let id = try #require(placed.id)
	#expect(Review.read(store, id)["head"] as? String == first)
	let fresh = Review.status(store, id)
	#expect(fresh["head"] as? String == first)
	#expect(fresh["current"] as? String == first)
	#expect(fresh["stale"] as? Bool == false)
	Base.write(dir + "/a.txt", "two\n")
	_ = git(dir, ["commit", "-q", "-am", "second"])
	let moved = Review.status(store, id)
	#expect(moved["head"] as? String == first)
	#expect(moved["current"] as? String == git(dir, ["rev-parse", "HEAD"]))
	#expect(moved["stale"] as? Bool == true)
	#expect(Review.place(store, ["changes": [["path": dir + "/a.txt", "contents": "three\n"] as Json]] as Json, id).failed == nil)
	#expect(Review.status(store, id)["stale"] as? Bool == false)
}

@Test func aReviewIsARowAndTheToolsHandBackTheProposedText() throws {
	let dir = scratch()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	Base.write(dir + "/left.txt", "left\n")
	Base.write(dir + "/right.txt", "right\n")
	let store = reviews(dir)
	let one: Json = ["title": "one", "why": "1. all of it", "path": "/repo/a.txt", "contents": "alpha\nbeta\n"]
	let two: Json = ["title": "two", "path": "/repo/b.txt", "proposed": dir + "/right.txt", "base": dir + "/left.txt", "diff": ["patience", "ignore-all-space"], "comments": [["side": "proposed", "line": 1, "end": 1, "text": "why", "question": true, "sent": true] as Json]]
	let placed = Review.place(store, ["title": "plan", "dir": "/repo", "changes": [one, two], "watch": ["log": "build.log"], "focus": ["1.1"], "groups": [["title": "all", "hunks": ["1.1", "2.1"], "collapsed": true] as Json], "view": "single"] as Json, nil)
	#expect(placed.failed == nil)
	let id = try #require(placed.id)
	let found = Review.status(store, id)
	#expect(found["plan"] as? Int == id)
	let changes = try #require(found["changes"] as? [Json])
	#expect(changes.map { $0["proposed"] as? String } == ["alpha\nbeta\n", "right\n"])
	#expect(found["hunks"] is NSNull)
	let read = Review.read(store, id)
	let held = try #require(read["changes"] as? [Json])
	#expect(held[1]["base"] as? String == "left\n")
	#expect(held[0]["base"] == nil)
	#expect(held[1]["diff"] as? [String] == ["patience", "ignore-all-space"])
	#expect((held[1]["comments"] as? [Json])?.first?["question"] as? Bool == true)
	#expect(read["focus"] as? [String] == ["1.1"])
	#expect((read["groups"] as? [Json])?.first?["hunks"] as? [String] == ["1.1", "2.1"])
	#expect(read["view"] as? String == "single")
	#expect(read["watch"] as? [String: String] == ["log": "build.log"])
	#expect(Review.place(store, ["changes": [["path": "/repo/c.txt"] as Json]] as Json, nil).failed?.contains("proposed contents") == true)
	#expect(Review.place(store, ["changes": [["path": "/repo/c.txt", "proposed": dir + "/missing.txt"] as Json]] as Json, nil).failed?.contains("no proposed file") == true)
	#expect(Review.cut(store, id, [["hunk": "1.1", "change": 1, "path": "/repo/a.txt", "side": "proposed", "line": 1, "end": 2, "added": 2, "removed": 0]]))
	let cut = try #require(Review.status(store, id)["hunks"] as? [Json])
	#expect(cut.first?["hunk"] as? String == "1.1")
	#expect(cut.first?["added"] as? Int == 2)
}

@Test func aJudgementKeepsTheStatusesTheCommentsAndTheEditedProposal() throws {
	let dir = scratch()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let store = reviews(dir)
	let id = try #require(Review.place(store, ["changes": [["path": "/repo/a.txt", "contents": "one\n"] as Json, ["path": "/repo/b.txt", "contents": "two\n"] as Json]] as Json, nil).id)
	let before = Review.read(store, id)["rev"] as? Int ?? 0
	#expect(Review.judge(store, id, ["state": "sent", "sent": "now", "changes": [["status": "accepted", "comments": [["side": "proposed", "line": 1, "end": 1, "text": "ok", "status": "accepted"] as Json]] as Json, ["proposed": "three\n"] as Json], "comments": [["text": "all", "change": 1] as Json]] as Json))
	let read = Review.read(store, id)
	let changes = try #require(read["changes"] as? [Json])
	#expect(changes[0]["status"] as? String == "accepted")
	#expect((changes[0]["comments"] as? [Json])?.first?["status"] as? String == "accepted")
	#expect(changes[1]["proposed"] as? String == "three\n")
	#expect(changes[1]["edited"] as? Bool == true)
	#expect(read["state"] as? String == "sent")
	#expect((read["comments"] as? [Json])?.first?["change"] as? Int == 1)
	#expect((read["rev"] as? Int ?? 0) > before)
	#expect(Review.place(store, ["changes": [["path": "/repo/a.txt"] as Json, ["path": "/repo/b.txt", "contents": "four\n"] as Json]] as Json, id).failed == nil)
	let again = try #require(Review.read(store, id)["changes"] as? [Json])
	#expect(again[0]["status"] as? String == "accepted")
	#expect(again[1]["status"] as? String == "pending")
	#expect(Review.read(store, id)["round"] as? Int == 2)
}

@Test func theGateAnswersFromTheReviewOfTheSessionAndRemindsOnce() throws {
	let dir = scratch()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let store = reviews(dir)
	#expect(Review.gate(store, "s1")?.contains("was not put up for review") == true)
	#expect(Review.gate(store, "s1") == nil)
	let id = try #require(Review.place(store, ["session": "s1", "changes": [["path": "/repo/a.txt", "contents": "one\n"] as Json]] as Json, nil).id)
	store.exec("UPDATE reviews SET gated = true WHERE id = ?", [id])
	#expect(Review.gate(store, "s1")?.contains("review \(id), is open") == true)
	Review.judge(store, id, ["changes": [["status": "accepted"] as Json]] as Json)
	#expect(Review.gate(store, "s1") == nil)
	#expect(store.rows("SELECT gated FROM reviews WHERE id = ?", [id]).first?.int(0) == 0)
}

@Test func theLabelOfAStateAddsItsOwnAndRemovesTheOthers() {
	#expect(Review.labels(nil, "open") == nil)
	#expect(Review.labels(false, "open") == nil)
	let all = Review.labels(true, "open")
	#expect(all?.add == "review/open")
	#expect(all?.remove == ["review/approved", "review/sent"])
	#expect(Review.labels(true, "revising")?.add == "review/open")
	#expect(Review.labels(true, "sent")?.add == "review/sent")
	let named = Review.labels(["approved": "pr/approved", "sent": "pr/awaiting-changes"] as Json, "approved")
	#expect(named?.add == "pr/approved")
	#expect(named?.remove == ["pr/awaiting-changes", "review/open"])
}

@Test func aFreshReviewersAnswerBecomesNotesOnTheChanges() {
	let reply = "```json\n[{\"change\": 1, \"side\": \"proposed\", \"line\": 4, \"end\": 6, \"severity\": \"blocker\", \"text\": \"The guard is gone.\"}, {\"change\": \"2\", \"text\": \"Name it by what it does.\", \"severity\": \"nit\"}, {\"change\": 9, \"text\": \"No such change.\"}, {\"change\": 1, \"text\": \"  \"}]\n```"
	let heard = Review.notes(reply, 2)
	#expect(heard.blockers.count == 1)
	#expect(heard.nits.count == 1)
	#expect(heard.blockers[0]["text"] as? String == "The guard is gone.")
	let first = heard.notes[0]?[0]
	#expect(first?["side"] as? String == "proposed")
	#expect(first?["line"] as? Int == 4)
	#expect(first?["end"] as? Int == 6)
	#expect(first?["text"] as? String == "blocker: The guard is gone.")
	#expect(first?["by"] as? String == "verify")
	let second = heard.notes[1]?[0]
	#expect(second?["side"] as? String == "change")
	#expect(second?["line"] as? Int == 0)
	#expect(second?["text"] as? String == "nit: Name it by what it does.")
	#expect(Review.notes("[]", 2).blockers.isEmpty)
}

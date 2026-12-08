import Foundation
import Testing
@testable import Core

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

@Test func aWaitReturnsAtItsBoundAndSaysHowLongItWaited() {
	let dir = scratch()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	Base.write(dir + "/plan.json", "{\"state\": \"open\", \"changes\": []}")
	let started = Base.now
	let found = Review.wait(dir + "/plan.json", 1)
	#expect(found["waited"] as? Int == 1)
	#expect(Base.now - started < 2.5)
	#expect(Review.wait(dir + "/plan.json", -4)["waited"] as? Int == 1)
	Base.write(dir + "/plan.json", "{\"state\": \"approved\", \"changes\": []}")
	let done = Review.wait(dir + "/plan.json", 600)
	#expect(done["waited"] == nil)
	#expect(done["state"] as? String == "approved")
}

@Test func aWaitWakesWhenANamedTargetChanges() {
	let dir = scratch()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	Base.write(dir + "/build.log", "one")
	Base.write(dir + "/still.log", "one")
	Base.write(dir + "/plan.json", "{\"state\": \"open\", \"dir\": \"\(dir)\", \"changes\": [], \"watch\": {\"build\": \"build.log\", \"still\": \"\(dir)/still.log\"}}")
	Thread.detachNewThread {
		Thread.sleep(forTimeInterval: 0.4)
		Base.write(dir + "/build.log", "two")
	}
	let started = Base.now
	let found = Review.wait(dir + "/plan.json", 10)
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
	let plan = scratch() + "/plan.json"
	defer { try? FileManager.default.removeItem(atPath: (plan as NSString).deletingLastPathComponent) }
	#expect(Review.place(["changes": [["path": dir + "/a.txt", "contents": "two\n"] as Json]] as Json, plan) == nil)
	let put = Base.json(plan)
	#expect(put["head"] as? String == first)
	let fresh = Review.status(plan)
	#expect(fresh["head"] as? String == first)
	#expect(fresh["current"] as? String == first)
	#expect(fresh["stale"] as? Bool == false)
	Base.write(dir + "/a.txt", "two\n")
	_ = git(dir, ["commit", "-q", "-am", "second"])
	let moved = Review.status(plan)
	#expect(moved["head"] as? String == first)
	#expect(moved["current"] as? String == git(dir, ["rev-parse", "HEAD"]))
	#expect(moved["stale"] as? Bool == true)
	#expect(Review.place(["changes": [["path": dir + "/a.txt", "contents": "three\n"] as Json]] as Json, plan) == nil)
	#expect(Review.status(plan)["stale"] as? Bool == false)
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

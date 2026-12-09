import Foundation
import Testing
@testable import Core

private final class Anchor {}

private struct Hooked {
	let root = NSTemporaryDirectory() + "slycbar-hooked-\(getpid())-\(UInt32.random(in: 0..<100000))"
	var app: String { root + "/app" }
	var log: String { root + "/log.jsonl" }
	var env: [String: String] {
		Base.tools().merging(["HOME": root + "/home", "SLYCBAR_DB": root + "/store/slycbar.db", "SLYCBAR_CACHE": root + "/cache", "CLAUDE_CONFIG_DIR": root + "/claude"]) { $1 }
	}

	init() {
		try? FileManager.default.createDirectory(atPath: root + "/app", withIntermediateDirectories: true)
		let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
		Base.run(products + "/slybar", ["project", "on", "--root", app], dir: app, env: env)
	}

	func usage(_ tokens: Int) {
		let row: Json = ["type": "assistant", "message": ["role": "assistant", "content": [["type": "text", "text": "ok"] as Json], "usage": ["input_tokens": tokens, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0] as Json] as Json]
		Base.write(log, Base.text(row) + "\n")
	}

	func hook(_ event: String, _ more: Json = [:]) -> String {
		let input: Json = ["hook_event_name": event, "session_id": "s1", "cwd": app, "transcript_path": log].merging(more) { $1 }
		let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
		return Base.run(products + "/slybar", ["guard"], input: Base.text(input), dir: app, env: env).out
	}

	func prompt() -> String {
		hook("UserPromptSubmit", ["prompt": "go on"])
	}
}

@Test func theContextSignalIsSentOnAStateChangeAndThenOnlyEveryTenthPrompt() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.usage(450_000)
	#expect(x.prompt().contains("compact now"))
	for _ in 2...Context.every { #expect(!x.prompt().contains("slybar context")) }
	#expect(x.prompt().contains("compact now"))
	#expect(!x.prompt().contains("slybar context"))
	x.usage(1_000)
	#expect(x.prompt().isEmpty)
	x.usage(450_000)
	#expect(x.prompt().contains("compact now"))
}

@Test func nothingIsSentOrWrittenWhileTheSessionIsFarBelowItsLimit() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.usage(Int(Context.far * Context.limit("context.clear")) - 1)
	#expect(x.prompt().isEmpty)
	#expect(x.hook("Stop").isEmpty)
	#expect(!FileManager.default.fileExists(atPath: x.root + "/cache/context/s1"))
	x.usage(Int(Context.limit("context.compact")) - 1)
	#expect(!x.prompt().contains("slybar context"))
}

@Test func theHandOverRidesWithCompactNow() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.usage(450_000)
	let said = x.prompt()
	#expect(said.contains("compact now"))
	#expect(said.contains("what the task is, where it stands now, what was found, what comes next, and what must be kept word for word"))
	#expect(said.contains("slybar tasks section <id> \\\"Hand over\\\""))
	#expect(said.contains("final **Hand over** header"))
}

@Test func theSameCallFailingThreeTimesInARowIsToldOnceWithTheCallNamed() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let call: Json = ["command": "pnpm test --filter nope"]
	for round in 1...4 {
		_ = x.hook("PreToolUse", ["tool_name": "Bash", "tool_input": call])
		let said = x.hook("PostToolUseFailure", ["tool_name": "Bash", "tool_input": call, "error": "exit 1"])
		#expect(said.contains("failed 3 times in a row") == (round == 3))
		#expect(said.contains("pnpm test --filter nope") == (round == 3))
	}
	_ = x.hook("PreToolUse", ["tool_name": "Bash", "tool_input": ["command": "ls"] as Json])
	#expect(x.hook("PostToolUseFailure", ["tool_name": "Bash", "tool_input": ["command": "ls"] as Json, "error": "exit 1"]).isEmpty)
}

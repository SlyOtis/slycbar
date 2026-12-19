import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

private final class Anchor {}

private struct Hooked {
	let root = NSTemporaryDirectory() + "slycbar-hooked-\(getpid())-\(UInt32.random(in: 0..<100000))"
	var app: String { root + "/app" }
	var log: String { root + "/log.jsonl" }
	var env: [String: String] {
		Base.tools().merging(["HOME": root + "/home", "SLYCBAR_FROM": "slyed", "SLYCBAR_DB": root + "/store/slycbar.db", "SLYCBAR_CACHE": root + "/cache", "CLAUDE_CONFIG_DIR": root + "/claude"]) { $1 }
	}

	init(state: String = "on") {
		try? FileManager.default.createDirectory(atPath: root + "/app", withIntermediateDirectories: true)
		if !state.isEmpty { slybar(["project", state, "--root", app]) }
	}

	@discardableResult
	func slybar(_ args: [String], input: String? = nil, loud: Bool = false) -> (code: Int32, out: String) {
		let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
		return Base.run("/bin/sh", ["-c", "\"$0\" \"$@\"" + (loud ? " 2>&1" : ""), products + "/slybar"] + args, input: input, dir: app, env: env)
	}

	func agent() {
		let folder = (log as NSString).deletingPathExtension + "/subagents"
		try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		Base.write(folder + "/agent-a.meta.json", "{\"agentType\":\"swift\"}")
		Base.write(folder + "/agent-a.jsonl", "{}\n")
	}

	func usage(_ tokens: Int) {
		let row: Json = ["type": "assistant", "message": ["role": "assistant", "content": [["type": "text", "text": "ok"] as Json], "usage": ["input_tokens": tokens, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0] as Json] as Json]
		Base.write(log, Base.text(row) + "\n")
	}

	func hook(_ event: String, _ more: Json = [:], initiator: Bool = false) -> String {
		let input: Json = ["hook_event_name": event, "session_id": "s1", "cwd": app, "transcript_path": log].merging(more) { $1 }
		return slybar(initiator ? ["guard", "--init"] : ["guard"], input: Base.text(input)).out
	}

	func prompt() -> String {
		hook("UserPromptSubmit", ["prompt": "go on"])
	}
}

@Test func theContextSignalIsSentOnAStateChangeAndThenOnlyEveryTenthPrompt() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.agent()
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
	x.agent()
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
	x.agent()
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

private func context(_ said: String) -> String {
	((Base.parse(said)?["hookSpecificOutput"] as? Json)?["additionalContext"] as? String) ?? ""
}

@Test func clearNowIsSaidWithoutABoardAndNeverWhileAnAgentRuns() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.usage(200_000)
	let said = x.prompt()
	#expect(said.contains("clear now (200k)"))
	#expect(said.contains("Hand the user /clear alone in a code block"))
	#expect(said.contains("final **Hand over** header"))
	#expect(!x.prompt().contains("slybar context"))
	let busy = Hooked()
	defer { try? FileManager.default.removeItem(atPath: busy.root) }
	busy.agent()
	busy.usage(200_000)
	#expect(busy.prompt().isEmpty)
	#expect(busy.hook("Stop").isEmpty)
	#expect(busy.hook("PostToolUse", ["tool_name": "Agent"]).isEmpty)
}

@Test func theTwoPluginsRegisterTheirOwnHooksAndTheInitiatorCarriesNothingElse() throws {
	let full = Tools.hooks("claude")
	#expect(Set(full.keys) == ["SessionStart", "UserPromptSubmit", "Stop", "SubagentStop", "PreToolUse", "PostToolUse", "PostToolUseFailure"])
	#expect(!Base.text(full).contains("--init"))
	let start = Tools.hooks("claude", initiator: true)
	#expect(Set(start.keys) == ["SessionStart", "UserPromptSubmit", "Stop", "PostToolUse"])
	for (event, groups) in start {
		let group = try #require((groups as? [Json])?.first)
		#expect((groups as? [Json])?.count == 1)
		#expect(group["matcher"] as? String == (event == "PostToolUse" ? "Agent|Task" : nil))
		let hook = try #require((group["hooks"] as? [Json])?.first)
		#expect(hook["command"] as? String == Base.bin)
		#expect(hook["args"] as? [String] == ["guard", "--init"])
	}
	let dir = NSTemporaryDirectory() + "slycbar-plugins-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? FileManager.default.removeItem(atPath: dir) }
	Tools.plugins(dir, "v1.0-test")
	#expect(Base.json(dir + "/hooks/hooks.json")["hooks"] as? NSDictionary == full as NSDictionary)
	#expect(Base.json(dir + "/init/hooks/hooks.json")["hooks"] as? NSDictionary == start as NSDictionary)
	#expect(Base.json(dir + "/init/.claude-plugin/plugin.json") as NSDictionary == ["name": "slycbar-init", "version": "v1.0-test", "description": Tools.asks, "author": ["name": "Slytech"]] as NSDictionary)
	#expect(((try? FileManager.default.subpathsOfDirectory(atPath: dir + "/init")) ?? []).sorted() == [".claude-plugin", ".claude-plugin/plugin.json", "hooks", "hooks/hooks.json"])
	#expect(Base.json(dir + "/.claude-plugin/plugin.json")["name"] as? String == "slycbar")
	#expect(FileManager.default.fileExists(atPath: dir + "/.mcp.json"))
	let listed = Base.json(dir + "/.claude-plugin/marketplace.json")["plugins"] as? [Json] ?? []
	#expect(listed.map { $0["name"] as? String } == ["slycbar", "slycbar-init"])
	#expect(listed.map { $0["source"] as? String } == ["./", "./init"])
	#expect(listed.map { $0["version"] as? String } == ["v1.0-test", "v1.0-test"])
}

@Test func theInitiatorAsksAFolderNeverAskedAboutAndSaysNothingElse() {
	let x = Hooked(state: "")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.usage(200_000)
	#expect(context(x.hook("SessionStart", initiator: true)) == Consent.question(x.app))
	#expect(x.hook("UserPromptSubmit", ["prompt": "go on"], initiator: true).isEmpty)
	#expect(Base.parse(x.hook("Stop", initiator: true)) as NSDictionary? == ["systemMessage": "clear now (200k)"] as NSDictionary)
	#expect(x.hook("PostToolUse", ["tool_name": "Agent"], initiator: true).isEmpty)
	#expect(x.hook("UserPromptSubmit", ["prompt": "go on"], initiator: true).isEmpty)
}

@Test func theQuestionIsAskedOnTheFirstPromptWhenSessionStartDidNotAskAndThenNeverAgain() {
	let x = Hooked(state: "")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	#expect(context(x.hook("UserPromptSubmit", ["prompt": "go on"], initiator: true)) == Consent.question(x.app))
	for _ in 0..<3 { #expect(x.hook("UserPromptSubmit", ["prompt": "go on"], initiator: true).isEmpty) }
}

@Test func theInitiatorSaysNothingWhereSlycbarIsOff() {
	let x = Hooked(state: "off")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	for tokens in [1_000, 200_000, 450_000] {
		x.usage(tokens)
		for event in ["SessionStart", "UserPromptSubmit", "Stop"] { #expect(x.hook(event, initiator: true).isEmpty) }
		#expect(x.hook("PostToolUse", ["tool_name": "Agent"], initiator: true).isEmpty)
	}
	#expect(!FileManager.default.fileExists(atPath: x.root + "/cache/context/s1"))
	#expect(x.prompt().isEmpty)
}

@Test func theInitiatorIsSilentInASessionTheFullPluginIsLoadedIn() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.usage(200_000)
	_ = x.hook("SessionStart")
	#expect(FileManager.default.fileExists(atPath: x.root + "/cache/loaded/s1"))
	#expect(x.hook("SessionStart", initiator: true).isEmpty)
	#expect(x.hook("UserPromptSubmit", ["prompt": "go on"], initiator: true).isEmpty)
	#expect(x.prompt().contains("clear now (200k)"))
	#expect(x.hook("UserPromptSubmit", ["prompt": "go on"], initiator: true).isEmpty)
	#expect(x.hook("PostToolUse", ["tool_name": "Agent"], initiator: true).isEmpty)
	#expect(x.hook("Stop", initiator: true).isEmpty)
	#expect(!FileManager.default.fileExists(atPath: x.root + "/cache/loaded/s1.told"))
}

@Test func theInitiatorSaysOnceHowToLoadTheFullPluginWhereSlycbarIsOn() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.usage(200_000)
	let first = context(x.hook("SessionStart", initiator: true))
	#expect(first == Consent.reload(x.app))
	#expect(first.contains("its full plugin is not loaded in this session"))
	#expect(first.contains("/reload-plugins loads it into this session now, or claude --continue after a restart"))
	#expect(!first.contains("slybar project on --root"))
	let next = x.hook("UserPromptSubmit", ["prompt": "go on"], initiator: true)
	#expect(!next.contains("not loaded"))
	#expect(next.contains("clear now (200k)"))
	try? FileManager.default.removeItem(atPath: x.app + "/.claude/settings.local.json")
	let later = context(x.hook("UserPromptSubmit", ["prompt": "go on", "session_id": "s2"], initiator: true))
	#expect(later.hasPrefix("slycbar is on in \(x.app) and its full plugin is not loaded in this session. Run slybar project on --root \(x.app) first"))
	#expect(later.contains("clear now"))
}

@Test func projectOnSwitchesTheFullPluginOnInTheFolderAndOffSwitchesItOffKeepingTheOtherKeys() {
	let x = Hooked(state: "")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let file = x.app + "/.claude/settings.local.json"
	#expect(x.slybar(["project", "on", "--root", x.app]).code == 0)
	#expect(Base.json(file) as NSDictionary == ["enabledPlugins": ["slycbar@slycbar": true]] as NSDictionary)
	Base.write(file, "{\"permissions\": {\"allow\": [\"Bash(ls:*)\"]}, \"enabledPlugins\": {\"other@market\": true}}")
	let kept: Json = ["allow": ["Bash(ls:*)"]]
	let on = x.slybar(["project", "on", "--root", x.app])
	#expect(on.code == 0)
	#expect(!on.out.contains("/reload-plugins"))
	#expect(Base.json(file) as NSDictionary == ["permissions": kept, "enabledPlugins": ["other@market": true, "slycbar@slycbar": true]] as NSDictionary)
	#expect(x.slybar(["project", "off", "--root", x.app]).code == 0)
	#expect(Base.json(file) as NSDictionary == ["permissions": kept, "enabledPlugins": ["other@market": true, "slycbar@slycbar": false]] as NSDictionary)
	#expect(!FileManager.default.fileExists(atPath: x.root + "/claude/settings.json"))
}

@Test func pluginStatusReadsWhatClaudeInstalledAndProjectOnNamesTheReloadOnlyWhenItIsCurrent() throws {
	let x = Hooked(state: "")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let fm = FileManager.default
	func record(_ version: String) {
		try? fm.createDirectory(atPath: x.root + "/claude/plugins", withIntermediateDirectories: true)
		Base.write(x.root + "/claude/plugins/installed_plugins.json", Base.text(["version": 2, "plugins": ["slycbar@slycbar": [["scope": "user", "version": version]], "slycbar-init@slycbar": [["scope": "user", "version": version]]]] as Json))
	}
	func generate(_ version: String) {
		for folder in ["", "/init"] {
			try? fm.createDirectory(atPath: x.root + "/home/.slycbar/plugin" + folder + "/.claude-plugin", withIntermediateDirectories: true)
			Base.write(x.root + "/home/.slycbar/plugin" + folder + "/.claude-plugin/plugin.json", Base.text(["version": version] as Json))
		}
	}
	#expect(x.slybar(["plugin", "status"], loud: true).out.contains("the slycbar plugin is not installed"))
	record("v1.0-old")
	generate("v1.0-old")
	Base.write(x.root + "/claude/settings.json", "{\"enabledPlugins\": {\"slycbar@slycbar\": false, \"slycbar-init@slycbar\": true}}")
	let stale = x.slybar(["plugin", "status"], loud: true)
	#expect(stale.code == 1)
	#expect(stale.out.contains("slycbar@slycbar  installed v1.0-old  generated v1.0-old  user off  project unset in "))
	#expect(stale.out.contains("slycbar-init@slycbar  installed v1.0-old  generated v1.0-old  user on  project unset in "))
	#expect(stale.out.contains("run slybar plugin install --claude"))
	let found = try #require(stale.out.range(of: "this checkout carries v1\\.0-[0-9a-f]{12}", options: .regularExpression))
	let carried = String(stale.out[found].dropFirst("this checkout carries ".count))
	record(carried)
	#expect(x.slybar(["plugin", "status"], loud: true).code == 1)
	generate(carried)
	let on = x.slybar(["project", "on", "--root", x.app])
	#expect(on.out.contains("tell the user that /reload-plugins loads it into this session now, or claude --continue after a restart"))
	#expect(!x.slybar(["project", "on", "--root", x.app]).out.contains("/reload-plugins"))
	let current = x.slybar(["plugin", "status"], loud: true)
	#expect(current.code == 0)
	#expect(current.out.contains("slycbar@slycbar  installed \(carried)  generated \(carried)  user off  project on in "))
	#expect(current.out.contains("slycbar-init@slycbar  installed \(carried)  generated \(carried)  user on  project unset in "))
	#expect(current.out.contains("the slycbar plugin \(carried) is current for claude"))
}

@Test func aCallOnAScratchStoreWithTheAccountsOwnHomeNeverInstallsThePlugin() {
	#expect(Tools.scratch(["SLYCBAR_DB": "/x/slycbar.db"], "/Users/a", "/Users/a"))
	#expect(!Tools.scratch(["SLYCBAR_DB": "/x/slycbar.db"], "/x/home", "/Users/a"))
	#expect(!Tools.scratch([:], "/Users/a", "/Users/a"))
}

@Test(.enabled(if: Base.shell("command -v claude") == 0)) func projectOnInstallsAStalePluginInsideTheTestHomeAndNamesAFailedStep() {
	let x = Hooked(state: "")
	defer {
		Base.run("/bin/chmod", ["-R", "u+w", x.root])
		try? FileManager.default.removeItem(atPath: x.root)
	}
	let fm = FileManager.default
	let own = [NSHomeDirectory() + "/.slycbar/plugin/.claude-plugin/plugin.json", NSHomeDirectory() + "/.slycbar/plugin/hooks/hooks.json"]
	let before = own.map(Base.modified)
	func stale() {
		try? fm.createDirectory(atPath: x.root + "/home/.slycbar/plugin/.claude-plugin", withIntermediateDirectories: true)
		Base.write(x.root + "/home/.slycbar/plugin/.claude-plugin/plugin.json", "{\"version\": \"v1.0-old\"}")
	}
	stale()
	let on = x.slybar(["project", "on", "--root", x.app], loud: true)
	#expect(on.code == 0)
	#expect(on.out.contains("installed slycbar@slycbar and slycbar-init@slycbar v1.0-"))
	#expect(on.out.contains("tell the user that /reload-plugins loads it into this session now"))
	#expect(Base.json(x.root + "/home/.slycbar/plugin/init/hooks/hooks.json")["hooks"] != nil)
	#expect(Base.json(x.root + "/claude/settings.json")["enabledPlugins"] as? NSDictionary == ["slycbar@slycbar": false, "slycbar-init@slycbar": true] as NSDictionary)
	#expect(x.slybar(["plugin", "status"], loud: true).code == 0)
	x.slybar(["project", "off", "--root", x.app])
	stale()
	Base.run("/bin/chmod", ["-R", "a-w", x.root + "/claude"])
	let failed = x.slybar(["project", "on", "--root", x.app], loud: true)
	#expect(failed.code == 1)
	#expect(failed.out.contains("plugin: claude plugin marketplace add "))
	#expect(failed.out.contains("the plugin install failed at the step named above"))
	#expect(!failed.out.contains("tell the user"))
	#expect(Tools.switched(Tools.full, x.app + "/.claude/settings.local.json") == true)
	#expect(x.slybar(["project", "--json", "--root", x.app]).out.contains("\"state\":\"on\""))
	#expect(own.map(Base.modified) == before)
}

@Test func clearIsSaidWhileAnAgentRunsOnceTheBoardHoldsTheWorkAndTheLineSaysWhereReportsLand() throws {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.agent()
	x.usage(200_000)
	#expect(x.prompt().isEmpty)
	let store = try #require(Store(x.root + "/store/slycbar.db"))
	_ = Base.run("/usr/bin/git", ["init", "-q", "-b", "main"], dir: x.app)
	let main = Tasks.primary(x.app)
	#expect(!main.isEmpty)
	if store.rows("SELECT id FROM projects WHERE root = ?", [main]).isEmpty { #expect(store.exec("INSERT INTO projects (root, state, at) VALUES (?, 'on', '2026-01-01T00:00:00Z')", [main])) }
	let project = try #require(store.rows("SELECT id FROM projects WHERE root = ?", [main]).first?.int(0))
	#expect(store.exec("INSERT INTO tasks (project_id, id, slug, status, words, created_at) VALUES (?, 1, 'a', 'doing', 'words', '2026-01-01T00:00:00Z')", [project]))
	let said = context(x.prompt())
	#expect(said.contains("clear now"))
	#expect(said.contains("slybar tasks close remove --apply"))
	#expect(said.contains("slybar tasks report"))
	#expect(said.contains("what the task is, where it stands now"))
}

@Test func theSizesTheGuardUsesShrinkAsThePlanUsageFills() throws {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.usage(1_000)
	#expect(x.prompt().isEmpty)
	let store = try #require(Store(x.root + "/store/slycbar.db"))
	#expect(store.exec("INSERT INTO statusline_sessions (session, five_pct, seven_pct, input_at) VALUES ('s1', 80, 10, 1)"))
	x.usage(70_000)
	#expect(x.prompt().contains("clear now (70k)"))
	let calm = Hooked()
	defer { try? FileManager.default.removeItem(atPath: calm.root) }
	calm.usage(70_000)
	#expect(calm.prompt().isEmpty)
}

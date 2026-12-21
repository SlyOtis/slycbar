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
		return Base.run("/bin/sh", ["-c", "\"$0\" \"$@\"" + (loud ? " 2>&1" : ""), products + "/slyed"] + args, input: input, dir: app, env: env)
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

	/// A board of one done task: the repo holds work a fresh session can continue from.
	@discardableResult
	func board(_ state: String = "on") -> Bool {
		_ = Base.run("/usr/bin/git", ["init", "-q", "-b", "main"], dir: app)
		let main = Tasks.primary(app)
		guard !main.isEmpty, let store = Store(root + "/store/slycbar.db") else { return false }
		if store.rows("SELECT id FROM projects WHERE root = ?", [main]).isEmpty { store.exec("INSERT INTO projects (root, state, at) VALUES (?, ?, '2026-01-01T00:00:00Z')", [main, state]) }
		guard let project = store.rows("SELECT id FROM projects WHERE root = ?", [main]).first?.int(0) else { return false }
		return store.exec("INSERT INTO tasks (project_id, id, slug, status, words, created_at) VALUES (?, 1, 'a', 'done', 'words', '2026-01-01T00:00:00Z')", [project])
	}

	func machine(_ args: [String], input: String? = nil, loud: Bool = false) -> (code: Int32, out: String) {
		let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
		guard loud else { return Base.run(products + "/slycbar", args, input: input, dir: app, env: env) }
		return Base.run("/bin/sh", ["-c", "\"$0\" \"$@\" 2>&1", products + "/slycbar"] + args, input: input, dir: app, env: env)
	}

	func event(_ name: String, _ more: Json) -> String {
		Base.text(["hook_event_name": name, "session_id": "s1", "cwd": app, "transcript_path": log].merging(more) { $1 } as Json)
	}

	/// The hook of Slyed, `slyed guard`: the whole of it, or one part with `--part`.
	func hook(_ name: String, _ more: Json = [:], initiator: Bool = false, part: String = "") -> String {
		slybar(initiator ? ["guard", "--init"] : ["guard"] + (part.isEmpty ? [] : ["--part", part]), input: event(name, more)).out
	}

	/// The hook of slycbar, `slycbar guard`: the process log and the disk, cpu and memory check.
	func machineHook(_ name: String, _ more: Json = [:]) -> String {
		machine(["guard"], input: event(name, more)).out
	}

	func prompt() -> String {
		hook("UserPromptSubmit", ["prompt": "go on"])
	}
}

@Test func theContextSignalIsSentOncePerCrossingOfAThresholdAndNeverRepeated() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.agent()
	x.usage(450_000)
	#expect(x.prompt().contains("compact now"))
	for _ in 1...25 { #expect(!x.prompt().contains("slyed context")) }
	x.usage(1_000)
	#expect(x.prompt().isEmpty)
	x.usage(450_000)
	#expect(x.prompt().contains("compact now"))
	#expect(!x.prompt().contains("slyed context"))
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
	#expect(!x.prompt().contains("slyed context"))
}

@Test func theHandOverRidesWithCompactNow() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.agent()
	x.usage(450_000)
	let said = x.prompt()
	#expect(said.contains("compact now"))
	#expect(said.contains("what the task is, where it stands now, what was found, what comes next, and what must be kept word for word"))
	#expect(said.contains("slyed tasks section <id> \\\"Hand over\\\""))
	#expect(said.contains("No hand over is written into the reply"))
}

@Test func theContextLineNamesSlyedTasksOnlyWhereTasksAreOn() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.agent()
	x.slybar(["project", "off", "tasks", "--root", x.app])
	x.usage(450_000)
	let said = x.prompt()
	#expect(said.contains("compact now"))
	#expect(!said.contains("slyed tasks"))
	#expect(said.contains("No hand over is written into the reply"))
	#expect(!said.contains("five parts"))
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

private func fact(_ x: Hooked, _ key: String) -> Any? {
	Base.parse(x.slybar(["project", "facts", key, "--root", x.app]).out)?["value"]
}

private func context(_ said: String) -> String {
	((Base.parse(said)?["hookSpecificOutput"] as? Json)?["additionalContext"] as? String) ?? ""
}

@Test func clearNowIsNeverSaidWithoutABoardAndNeverWhileAnAgentRuns() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.usage(200_000)
	#expect(x.prompt().isEmpty)
	x.usage(450_000)
	#expect(x.prompt().contains("compact now"))
	let held = Hooked()
	defer { try? FileManager.default.removeItem(atPath: held.root) }
	#expect(held.board())
	held.usage(200_000)
	let said = held.prompt()
	#expect(said.contains("clear now (200k)"))
	#expect(said.contains("Hand the user /clear alone in a code block"))
	#expect(said.contains("slyed continue"))
	#expect(said.contains("slyed tasks board --open"))
	#expect(!said.contains("hand over"))
	#expect(!held.prompt().contains("slyed context"))
	let busy = Hooked()
	defer { try? FileManager.default.removeItem(atPath: busy.root) }
	busy.agent()
	busy.usage(200_000)
	#expect(busy.prompt().isEmpty)
	#expect(busy.hook("Stop").isEmpty)
	#expect(busy.hook("PostToolUse", ["tool_name": "Agent"]).isEmpty)
}

@Test func theTwoPluginsRegisterTheirOwnHooksAndTheInitiatorCarriesNothingElse() throws {
	#expect(Tools.hooks("claude", Tools.full).isEmpty)
	let graphs = Tools.hooks("claude", Tools.part("graphs")), memory = Tools.hooks("claude", Tools.part("memory")), tasks = Tools.hooks("claude", Tools.part("tasks"))
	#expect(Set(graphs.keys) == ["PreToolUse"])
	#expect(Set(memory.keys) == ["SessionStart", "UserPromptSubmit", "Stop", "PreToolUse"])
	#expect(Set(tasks.keys) == ["SessionStart", "UserPromptSubmit", "Stop", "SubagentStop", "PreToolUse", "PostToolUse", "PostToolUseFailure"])
	for (name, hooks) in [("graphs", graphs), ("memory", memory), ("tasks", tasks)] {
		#expect(!Base.text(hooks).contains("--init"))
		#expect(Base.text(hooks).contains("\"--part\",\"\(name)\"") || Base.text(hooks).contains("\"--part\", \"\(name)\""))
	}
	#expect(!Base.text(graphs).contains("Edit"))
	#expect(!Base.text(memory).contains("Bash"))
	let machine = Tools.hooks("claude", Tools.light)
	#expect(Set(machine.keys) == ["UserPromptSubmit", "Stop", "PreToolUse", "PostToolUse"])
	for (_, groups) in machine {
		let hook = try #require(((groups as? [Json])?.first?["hooks"] as? [Json])?.first)
		#expect(hook["command"] as? String == Side.slycbar.bin)
		#expect(hook["args"] as? [String] == ["guard"])
	}
	let start = Tools.hooks("claude", Tools.initiator)
	#expect(Set(start.keys) == ["SessionStart", "UserPromptSubmit"])
	for (_, groups) in start {
		let group = try #require((groups as? [Json])?.first)
		#expect((groups as? [Json])?.count == 1)
		#expect(group["matcher"] == nil)
		let hook = try #require((group["hooks"] as? [Json])?.first)
		#expect(hook["command"] as? String == Side.slyed.bin)
		#expect(hook["args"] as? [String] == ["guard", "--init"])
	}
	let dir = NSTemporaryDirectory() + "slycbar-plugins-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? FileManager.default.removeItem(atPath: dir) }
	Tools.plugins(dir, "v2.0-test")
	#expect(Base.json(dir + "/slyed/hooks/hooks.json")["hooks"] as? NSDictionary == [:] as NSDictionary)
	#expect(Base.json(dir + "/slyed-tasks/hooks/hooks.json")["hooks"] as? NSDictionary == tasks as NSDictionary)
	#expect(!FileManager.default.fileExists(atPath: dir + "/slyed-tasks/skills"))
	#expect(Base.json(dir + "/slycbar/hooks/hooks.json")["hooks"] as? NSDictionary == machine as NSDictionary)
	#expect(Base.json(dir + "/slyed-init/hooks/hooks.json")["hooks"] as? NSDictionary == start as NSDictionary)
	#expect(Base.json(dir + "/slyed-init/.claude-plugin/plugin.json") as NSDictionary == ["name": "slyed-init", "version": "v2.0-test", "description": Tools.abouts[Tools.initiator] ?? "", "author": ["name": "Slytech"]] as NSDictionary)
	#expect(((try? FileManager.default.subpathsOfDirectory(atPath: dir + "/slyed-init")) ?? []).sorted() == [".claude-plugin", ".claude-plugin/plugin.json", "hooks", "hooks/hooks.json"])
	#expect(FileManager.default.fileExists(atPath: dir + "/slyed/.mcp.json"))
	#expect(!FileManager.default.fileExists(atPath: dir + "/slycbar/.mcp.json"))
	#expect(FileManager.default.fileExists(atPath: dir + "/slycbar/skills/space-n-resources/SKILL.md"))
	#expect(!FileManager.default.fileExists(atPath: dir + "/slyed/skills/space-n-resources"))
	#expect(FileManager.default.fileExists(atPath: dir + "/slyed/skills/tasks/SKILL.md"))
	let listed = Base.json(dir + "/.claude-plugin/marketplace.json")["plugins"] as? [Json] ?? []
	#expect(listed.map { $0["name"] as? String } == ["slycbar", "slyed", "slyed-init", "slyed-graphs", "slyed-memory", "slyed-tasks"])
	#expect(listed.map { $0["source"] as? String } == ["./slycbar", "./slyed", "./slyed-init", "./slyed-graphs", "./slyed-memory", "./slyed-tasks"])
	#expect(Set(listed.map { $0["version"] as? String }) == ["v2.0-test"])
}

@Test func aSessionSwitchedOffIsSilentInItsPluginAndTheOtherKeepsWorking() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	#expect(x.board())
	x.usage(200_000)
	#expect(x.slybar(["project", "off", "--session", "s1"]).code == 0)
	#expect(x.prompt().isEmpty)
	#expect(x.slybar(["project", "on", "--session", "s1"]).code == 0)
	#expect(x.prompt().contains("clear now (200k)"))
	#expect(x.machine(["plugin", "off", "--session", "s1"]).code == 0)
	#expect(x.machineHook("UserPromptSubmit", ["prompt": "go on"]).isEmpty)
	#expect(x.machine(["plugin", "on", "--session", "s1"]).code == 0)
	#expect(!x.machineHook("UserPromptSubmit", ["prompt": "go on"]).contains("clear now"))
	try? FileManager.default.removeItem(atPath: x.root + "/cache/loaded/s1")
	#expect(x.slybar(["project", "off", "--session", "s1"]).code == 0)
	#expect(x.hook("SessionStart").isEmpty)
	#expect(!FileManager.default.fileExists(atPath: x.root + "/cache/loaded/s1"))
}

@Test func slycbarGuardSaysNothingOfTheContextAndNeverRefusesARepeatedCall() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	#expect(x.board())
	x.agent()
	x.usage(450_000)
	for event in ["UserPromptSubmit", "Stop"] {
		let said = x.machineHook(event, ["prompt": "go on"])
		#expect(!said.contains("compact now"))
		#expect(!said.contains("clear now"))
		#expect(!said.contains("slyed context"))
	}
	#expect(!FileManager.default.fileExists(atPath: x.root + "/cache/context/s1"))
	let call: Json = ["command": "pnpm test --filter nope"]
	for _ in 1...5 {
		let said = x.machineHook("PreToolUse", ["tool_name": "Bash", "tool_input": call])
		#expect(!said.contains("has run"))
		#expect(!said.contains("deny"))
	}
	#expect(x.machineHook("PostToolUse", ["tool_name": "Agent"]).isEmpty)
	for _ in 1...3 { _ = x.machineHook("PostToolUseFailure", ["tool_name": "Bash", "tool_input": call, "error": "exit 1"]) }
	#expect(x.machineHook("PostToolUseFailure", ["tool_name": "Bash", "tool_input": call, "error": "exit 1"]).isEmpty)
	#expect(!x.machineHook("PreToolUse", ["tool_name": "Bash", "tool_input": ["command": "sleep 30"] as Json]).contains("polls"))
}

@Test func theClearGuardBelongsToTheTasksPartAndNotToTheMemoryPart() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.agent()
	x.usage(450_000)
	#expect(!x.hook("UserPromptSubmit", ["prompt": "go on"], part: "memory").contains("compact now"))
	#expect(!x.hook("UserPromptSubmit", ["prompt": "go on"], part: "graphs").contains("compact now"))
	#expect(x.hook("UserPromptSubmit", ["prompt": "go on"], part: "tasks").contains("compact now"))
}

@Test func theRepeatedCallGuardAndThePollNoteRunInSlyedGuardOnTheTasksPartOnly() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let call: Json = ["command": "pnpm test --filter nope"]
	for round in 1...5 {
		let said = x.hook("PreToolUse", ["tool_name": "Bash", "tool_input": call], part: "tasks")
		#expect(said.contains("has run \(round) times in a row") == (round >= 3))
		#expect(said.contains("permissionDecision") == (round == 5))
	}
	let other: Json = ["command": "echo hi"]
	for _ in 1...5 { #expect(x.hook("PreToolUse", ["tool_name": "Bash", "tool_input": other], part: "memory").isEmpty) }
	let poll = context(x.hook("PreToolUse", ["tool_name": "Bash", "tool_input": ["command": "sleep 30"] as Json], part: "tasks"))
	#expect(poll.contains("this command polls"))
}

@Test func aPostToolUseOfAnAgentOnSlyedGuardRecordsTheContextSignalAndSaysNothing() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	#expect(x.board())
	x.usage(1_000)
	#expect(x.hook("PostToolUse", ["tool_name": "Agent"]).isEmpty)
	#expect(!FileManager.default.fileExists(atPath: x.root + "/cache/context/s1"))
	x.usage(200_000)
	#expect(x.hook("PostToolUse", ["tool_name": "Agent"]).isEmpty)
	#expect(Base.read(x.root + "/cache/context/s1").hasPrefix("clear"))
	#expect(x.prompt().contains("clear now (200k)"))
}

private let partsOn: Json = ["slyed-graphs@slycbar": true, "slyed-memory@slycbar": true, "slyed-tasks@slycbar": true]
private let partsOff: Json = ["slyed-graphs@slycbar": false, "slyed-memory@slycbar": false, "slyed-tasks@slycbar": false]

private func plugins(_ held: Json, _ more: Json = [:]) -> NSDictionary {
	more.merging(held) { $1 } as NSDictionary
}

@Test func pluginOffWritesTheFolderSwitchForTheSlycbarPluginOnly() {
	let x = Hooked(state: "")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let file = x.app + "/.claude/settings.local.json"
	#expect(x.machine(["plugin", "off", "--root", x.app]).code == 0)
	#expect(Base.json(file) as NSDictionary == ["enabledPlugins": ["slycbar@slycbar": false]] as NSDictionary)
	#expect(x.slybar(["project", "on", "--root", x.app]).code == 0)
	#expect(Base.json(file) as NSDictionary == ["permissions": ["allow": Permissions.grants(x.app)] as Json, "enabledPlugins": plugins(partsOn, ["slycbar@slycbar": false, "slyed@slycbar": true])] as NSDictionary)
}

@Test func theInitiatorAsksAFolderNeverAskedAboutAndSaysNothingElse() {
	let x = Hooked(state: "")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	#expect(x.board(""))
	x.usage(200_000)
	#expect(context(x.hook("SessionStart", initiator: true)) == Consent.question(x.app))
	#expect(x.hook("UserPromptSubmit", ["prompt": "go on"], initiator: true).isEmpty)
	#expect(x.hook("Stop", initiator: true).isEmpty)
	#expect(x.hook("Stop").isEmpty)
	#expect(x.machineHook("Stop").isEmpty)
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
}

@Test func theInitiatorIsSilentInASessionTheFullPluginIsLoadedIn() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	#expect(x.board())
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
	#expect(!first.contains("slyed project on --root"))
	let next = x.hook("UserPromptSubmit", ["prompt": "go on"], initiator: true)
	#expect(!next.contains("not loaded"))
	#expect(!next.contains("clear now"))
	try? FileManager.default.removeItem(atPath: x.app + "/.claude/settings.local.json")
	let later = context(x.hook("UserPromptSubmit", ["prompt": "go on", "session_id": "s2"], initiator: true))
	#expect(later.hasPrefix("Slyed is on in \(x.app) and its full plugin is not loaded in this session. Run slyed project on --root \(x.app) first"))
}

@Test func projectOnSwitchesTheFullPluginOnInTheFolderAndOffSwitchesItOffKeepingTheOtherKeys() {
	let x = Hooked(state: "")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let file = x.app + "/.claude/settings.local.json"
	#expect(x.slybar(["project", "on", "--root", x.app]).code == 0)
	let grants = Permissions.grants(x.app)
	#expect(Base.json(file) as NSDictionary == ["permissions": ["allow": grants] as Json, "enabledPlugins": plugins(partsOn, ["slyed@slycbar": true])] as NSDictionary)
	Base.write(file, "{\"permissions\": {\"allow\": [\"Bash(ls:*)\"]}, \"enabledPlugins\": {\"other@market\": true}}")
	let kept: Json = ["allow": ["Bash(ls:*)"]]
	let on = x.slybar(["project", "on", "--root", x.app])
	#expect(on.code == 0)
	#expect(!on.out.contains("/reload-plugins"))
	#expect(Base.json(file) as NSDictionary == ["permissions": ["allow": ["Bash(ls:*)"] + grants] as Json, "enabledPlugins": plugins(partsOn, ["other@market": true, "slyed@slycbar": true])] as NSDictionary)
	#expect(x.slybar(["project", "off", "--root", x.app]).code == 0)
	#expect(Base.json(file) as NSDictionary == ["permissions": kept, "enabledPlugins": plugins(partsOff, ["other@market": true, "slyed@slycbar": false])] as NSDictionary)
	#expect(!FileManager.default.fileExists(atPath: x.root + "/claude/settings.json"))
}

@Test func pluginStatusReadsWhatClaudeInstalledAndProjectOnNamesTheReloadOnlyWhenItIsCurrent() throws {
	let x = Hooked(state: "")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let fm = FileManager.default
	func record(_ version: String) {
		try? fm.createDirectory(atPath: x.root + "/claude/plugins", withIntermediateDirectories: true)
		Base.write(x.root + "/claude/plugins/installed_plugins.json", Base.text(["version": 2, "plugins": Dictionary(uniqueKeysWithValues: (["slyed@slycbar", "slyed-init@slycbar"] + Tools.parts.map { Tools.part($0) }).map { ($0, [["scope": "user", "version": version] as Json]) }) as Json] as Json))
	}
	func generate(_ version: String) {
		for folder in ["/slyed", "/slyed-init", "/slyed-graphs", "/slyed-memory", "/slyed-tasks"] {
			try? fm.createDirectory(atPath: x.root + "/home/.slycbar/plugin" + folder + "/.claude-plugin", withIntermediateDirectories: true)
			Base.write(x.root + "/home/.slycbar/plugin" + folder + "/.claude-plugin/plugin.json", Base.text(["version": version] as Json))
		}
	}
	#expect(x.slybar(["plugin", "status"], loud: true).out.contains("the slyed plugin is not installed"))
	record("v1.0-old")
	generate("v1.0-old")
	Base.write(x.root + "/claude/settings.json", "{\"enabledPlugins\": {\"slyed@slycbar\": false, \"slyed-init@slycbar\": true}}")
	let stale = x.slybar(["plugin", "status"], loud: true)
	#expect(stale.code == 1)
	#expect(stale.out.contains("slyed@slycbar  installed v1.0-old  generated v1.0-old  user off  project unset in "))
	#expect(stale.out.contains("slyed-init@slycbar  installed v1.0-old  generated v1.0-old  user on  project unset in "))
	#expect(stale.out.contains("run slyed plugin install --claude"))
	let found = try #require(stale.out.range(of: "this checkout carries v2\\.0-[0-9a-f]{12}", options: .regularExpression))
	let carried = String(stale.out[found].dropFirst("this checkout carries ".count))
	record(carried)
	#expect(x.slybar(["plugin", "status"], loud: true).code == 1)
	generate(carried)
	let on = x.slybar(["project", "on", "--root", x.app])
	#expect(on.out.contains("tell the user that /reload-plugins loads it into this session now, or claude --continue after a restart"))
	#expect(!x.slybar(["project", "on", "--root", x.app]).out.contains("/reload-plugins"))
	let current = x.slybar(["plugin", "status"], loud: true)
	#expect(current.code == 0)
	#expect(current.out.contains("slyed@slycbar  installed \(carried)  generated \(carried)  user off  project on in "))
	#expect(current.out.contains("slyed-init@slycbar  installed \(carried)  generated \(carried)  user on  project unset in "))
	#expect(current.out.contains("the slyed plugin \(carried) is current for claude"))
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
	let own = [NSHomeDirectory() + "/.slycbar/plugin/slyed/.claude-plugin/plugin.json", NSHomeDirectory() + "/.slycbar/plugin/slyed/hooks/hooks.json"]
	let before = own.map(Base.modified)
	func stale() {
		try? fm.createDirectory(atPath: x.root + "/home/.slycbar/plugin/slyed/.claude-plugin", withIntermediateDirectories: true)
		Base.write(x.root + "/home/.slycbar/plugin/slyed/.claude-plugin/plugin.json", "{\"version\": \"v1.0-old\"}")
	}
	stale()
	let on = x.slybar(["project", "on", "--root", x.app], loud: true)
	#expect(on.code == 0)
	#expect(on.out.contains("installed slyed@slycbar, slyed-init@slycbar and slyed-graphs@slycbar, slyed-memory@slycbar, slyed-tasks@slycbar v2.0-"))
	#expect(on.out.contains("tell the user that /reload-plugins loads it into this session now"))
	#expect(Base.json(x.root + "/home/.slycbar/plugin/slyed-init/hooks/hooks.json")["hooks"] != nil)
	#expect(Base.json(x.root + "/claude/settings.json")["enabledPlugins"] as? NSDictionary == ["slyed@slycbar": false, "slyed-init@slycbar": true, "slyed-graphs@slycbar": false, "slyed-memory@slycbar": false, "slyed-tasks@slycbar": false] as NSDictionary)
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
	#expect(said.contains("nothing needs this chat"))
	#expect(said.contains("slyed continue"))
	#expect(!said.contains("slyed tasks close remove"))
	#expect(!said.contains("what the task is, where it stands now"))
}

@Test func theSizesTheGuardUsesShrinkAsThePlanUsageFills() throws {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	#expect(x.board())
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

@Test func projectOnGrantsDeletionInsideTheRootOnlyAndTheGrantsNameNothingOutsideIt() {
	let x = Hooked(state: "")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let grants = Permissions.grants(x.app)
	#expect(grants.contains("Bash(git rm:*)"))
	#expect(grants.contains("Bash(rm -rf \(x.app)/*)"))
	#expect(grants.contains("Bash(rmdir \(x.app)/*)"))
	#expect(grants.filter { $0 != "Bash(git rm:*)" }.allSatisfy { $0.contains(" \(x.app)/*)") })
	#expect(!grants.contains { $0.hasPrefix("Bash(rm *") || $0.contains("(rm:*)") || $0.contains("/tmp") })
}

@Test func projectOffTakesOutOnlyWhatSlyedWroteAndKeepsAnEntryTheUserHeldBefore() {
	let x = Hooked(state: "")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let file = x.app + "/.claude/settings.local.json"
	try? FileManager.default.createDirectory(atPath: x.app + "/.claude", withIntermediateDirectories: true)
	Base.write(file, "{\"permissions\": {\"allow\": [\"Bash(git rm:*)\", \"Bash(ls:*)\"], \"deny\": [\"Bash(curl:*)\"]}}")
	#expect(x.slybar(["project", "on", "--root", x.app]).code == 0)
	let held = Permissions.grants(x.app)
	let allow = (Base.json(file)["permissions"] as? Json)?["allow"] as? [String] ?? []
	#expect(allow == ["Bash(git rm:*)", "Bash(ls:*)"] + held.dropFirst())
	#expect(x.slybar(["project", "on", "--root", x.app]).code == 0)
	#expect((Base.json(file)["permissions"] as? Json)?["allow"] as? [String] == allow)
	#expect(x.slybar(["project", "off", "--root", x.app]).code == 0)
	let after = Base.json(file)
	#expect((after["permissions"] as? Json) as NSDictionary? == ["allow": ["Bash(git rm:*)", "Bash(ls:*)"], "deny": ["Bash(curl:*)"]] as NSDictionary)
	#expect((after["enabledPlugins"] as? Json) as NSDictionary? == plugins(partsOff, ["slyed@slycbar": false]))
	#expect(x.slybar(["project", "on", "--root", x.app]).code == 0)
	#expect((fact(x, "managed") as? Json)?["allow"] as? [String] == Array(held.dropFirst()))
}

@Test func projectOnWritesTheChosenPluginsAndStoresThemWithTheReplyRulesAndOffRemovesOnlyThose() {
	let x = Hooked(state: "")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let file = x.app + "/.claude/settings.local.json"
	try? FileManager.default.createDirectory(atPath: x.app + "/.claude", withIntermediateDirectories: true)
	Base.write(file, "{\"enabledPlugins\": {\"mine@market\": true, \"off@market\": false}}")
	#expect(x.slybar(["project", "on", "--root", x.app, "--plugins", "mine@market,nimon@nimtech,off@market", "--reply", ".claude/rules/answers.md"]).code == 0)
	let written = Base.json(file)["enabledPlugins"] as? Json ?? [:]
	#expect(written as NSDictionary == plugins(partsOn, ["mine@market": true, "off@market": false, "nimon@nimtech": true, "slyed@slycbar": true]))
	let raw = x.slybar(["project", "--json", "--root", x.app]).out
	let shown = Base.parse(raw) ?? [:]
	#expect(shown["reply"] as? String == ".claude/rules/answers.md")
	#expect(shown["plugins"] as? [String] == ["mine@market", "nimon@nimtech", "off@market"])
	#expect((fact(x, "managed") as? Json)?["plugins"] as? [String] == ["nimon@nimtech"])
	#expect(x.slybar(["project", "off", "--root", x.app]).code == 0)
	#expect((Base.json(file)["enabledPlugins"] as? Json) as NSDictionary? == plugins(partsOff, ["mine@market": true, "off@market": false, "slyed@slycbar": false]))
	#expect(x.slybar(["project", "on", "--root", x.app]).code == 0)
	#expect((Base.json(file)["enabledPlugins"] as? Json)?["nimon@nimtech"] as? Bool == true)
	#expect(fact(x, "reply") as? String == ".claude/rules/answers.md")
}

@Test func projectOnRefusesAPluginNameWithoutAMarketplaceAndChangesNothing() {
	let x = Hooked(state: "")
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let ran = x.slybar(["project", "on", "--root", x.app, "--plugins", "nimon"], loud: true)
	#expect(ran.code == 2)
	#expect(!FileManager.default.fileExists(atPath: x.app + "/.claude/settings.local.json"))
}

@Test func agentsPromptIsSlyedsAndEveryOtherAgentsFormStaysSlycbars() {
	let x = Hooked()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let handed = x.machine(["agents", "prompt", "X", "hello"], loud: true)
	#expect(handed.code == 2)
	#expect(handed.out.contains("agent X: no running session"))
	#expect(x.slybar(["agents", "prompt"], loud: true).out.contains("usage: slyed agents prompt <agent> <text>"))
	#expect(x.slybar(["agents", "list"], loud: true).out.contains("no session is running"))
}

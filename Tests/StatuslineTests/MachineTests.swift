import Foundation
import Store
import Testing
import SlycbarCore
@testable import Kit

private final class Anchor {}

/// A scratch home for the slycbar cli: its store, cache, Claude config and one session log.
private struct Machine {
	let root = NSTemporaryDirectory() + "slycbar-machine-\(getpid())-\(UInt32.random(in: 0..<100000))"
	var app: String { root + "/app" }
	var home: String { root + "/home" }
	var log: String { root + "/log.jsonl" }
	var env: [String: String] {
		Base.tools().merging(["HOME": home, "SLYCBAR_DIR": root + "/store", "SLYCBAR_CACHE": root + "/cache", "CLAUDE_CONFIG_DIR": root + "/claude"]) { $1 }
	}

	init() {
		try? FileManager.default.createDirectory(atPath: app, withIntermediateDirectories: true)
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

	func machine(_ args: [String], input: String? = nil, loud: Bool = false) -> (code: Int32, out: String) {
		let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
		guard loud else { return Base.run(products + "/slycbar", args, input: input, dir: app, env: env) }
		return Base.run("/bin/sh", ["-c", "\"$0\" \"$@\" 2>&1", products + "/slycbar"] + args, input: input, dir: app, env: env)
	}

	/// The cli as installed in this home, at ~/.local/bin/slycbar, on the live store of this home, with stderr in the output.
	func installed(_ args: [String]) throws -> String {
		let products = (Bundle(for: Anchor.self).bundlePath as NSString).deletingLastPathComponent
		let bin = home + "/.local/bin/slycbar"
		if !FileManager.default.fileExists(atPath: bin) {
			try FileManager.default.createDirectory(atPath: home + "/.local/bin", withIntermediateDirectories: true)
			try FileManager.default.copyItem(atPath: products + "/slycbar", toPath: bin)
		}
		var live = env
		live["SLYCBAR_DIR"] = nil
		return Base.run("/bin/sh", ["-c", "\"$0\" \"$@\" 2>&1", bin] + args, dir: app, env: live).out
	}

	func event(_ name: String, _ more: Json) -> String {
		Base.text(["hook_event_name": name, "session_id": "s1", "cwd": app, "transcript_path": log].merging(more) { $1 } as Json)
	}

	/// The hook of slycbar, `slycbar guard`: the process log and the disk, cpu and memory check.
	func machineHook(_ name: String, _ more: Json = [:]) -> String {
		machine(["guard"], input: event(name, more)).out
	}
}

@Test func aSessionSwitchedOffIsSilentInTheSlycbarPluginUntilItIsOnAgain() {
	let x = Machine()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.usage(200_000)
	#expect(x.machine(["plugin", "off", "--session", "s1"]).code == 0)
	#expect(x.machineHook("UserPromptSubmit", ["prompt": "go on"]).isEmpty)
	#expect(x.machine(["plugin", "on", "--session", "s1"]).code == 0)
	#expect(!x.machineHook("UserPromptSubmit", ["prompt": "go on"]).contains("clear now"))
}

@Test func slycbarGuardSaysNothingOfTheContextAndNeverRefusesARepeatedCall() {
	let x = Machine()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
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

@Test func slycbarGuardSaysNothingAtStop() {
	let x = Machine()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	x.usage(200_000)
	#expect(x.machineHook("Stop").isEmpty)
}

@Test func pluginOffWritesTheFolderSwitchForTheSlycbarPluginOnly() {
	let x = Machine()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let file = x.app + "/.claude/settings.local.json"
	#expect(x.machine(["plugin", "off", "--root", x.app]).code == 0)
	#expect(Base.json(file) as NSDictionary == ["enabledPlugins": ["slycbar@slycbar": false]] as NSDictionary)
}

@Test func agentsListIsSlycbars() {
	let x = Machine()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	#expect(x.machine(["agents", "list"], loud: true).out.contains("no session is running"))
}

@Test func aCommandSlycbarDoesNotKnowPrintsTheUsageAndIsHandedToNoOtherCli() {
	let x = Machine()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	for args in [["tasks", "board"], ["settings"], ["agents", "prompt", "x", "hello"], ["guard", "--root", x.app], ["mcp"]] {
		let ran = x.machine(args, loud: true)
		#expect(ran.code == 2, "\(args)")
		#expect(ran.out.hasPrefix("usage: slycbar"), "\(args): \(ran.out)")
	}
}

@Test func theSlycbarPluginCarriesTheMachineGuardAndItsSkillsAndNoServer() throws {
	let machine = SlycbarCore.suite.hooks("claude", Side.plugin)
	#expect(Set(machine.keys) == ["UserPromptSubmit", "Stop", "PreToolUse", "PostToolUse"])
	for (_, groups) in machine {
		let hook = try #require(((groups as? [Json])?.first?["hooks"] as? [Json])?.first)
		#expect(hook["command"] as? String == Side.bin)
		#expect(hook["args"] as? [String] == ["guard"])
	}
	let dir = NSTemporaryDirectory() + "slycbar-plugins-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? FileManager.default.removeItem(atPath: dir) }
	Tools.plugins(dir, "v2.0-test", SlycbarCore.suite)
	#expect(Base.json(dir + "/slycbar/hooks/hooks.json")["hooks"] as? NSDictionary == machine as NSDictionary)
	#expect(!FileManager.default.fileExists(atPath: dir + "/slycbar/.mcp.json"))
	#expect(FileManager.default.fileExists(atPath: dir + "/slycbar/skills/space-n-resources/SKILL.md"))
	#expect(!FileManager.default.fileExists(atPath: dir + "/slycbar/skills/tasks"))
	let listed = Base.json(dir + "/.claude-plugin/marketplace.json")["plugins"] as? [Json] ?? []
	#expect(listed.map { $0["name"] as? String } == ["slycbar"])
}

@Test func onlyALoginWithAPlanIsListedAsAnAgentSubscription() throws {
	let x = Machine()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let fm = FileManager.default
	for folder in [".codex", ".gemini", ".ollama/models", ".continue", ".pi/agent"] {
		try fm.createDirectory(atPath: x.home + "/" + folder, withIntermediateDirectories: true)
	}
	Base.write(x.home + "/.codex/auth.json", Base.text(["OPENAI_API_KEY": "sk-test"] as Json))
	Base.write(x.home + "/.gemini/oauth_creds.json", Base.text(["refresh_token": "x"] as Json))
	Base.write(x.home + "/.continue/config.json", Base.text(["models": [["provider": "openai", "apiKey": "sk-test"] as Json]] as Json))
	Base.write(x.home + "/.pi/agent/auth.json", Base.text(["anthropic": ["key": "x"] as Json] as Json))
	func listed() throws -> [Json] {
		let out = x.machine(["subscriptions", "--json"]).out
		return try #require(try JSONSerialization.jsonObject(with: Data(out.utf8)) as? [Json])
	}
	#expect(try listed().isEmpty)
	func part(_ json: Json) -> String {
		Data(Base.text(json).utf8).base64EncodedString().replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
	}
	let token = [part(["alg": "none"]), part(["email": "me@acme.test", "https://api.openai.com/auth": ["chatgpt_plan_type": "plus"] as Json]), "x"].joined(separator: ".")
	Base.write(x.home + "/.codex/auth.json", Base.text(["tokens": ["id_token": token] as Json] as Json))
	let found = try listed()
	#expect(found.count == 1)
	#expect(found.first?["agent"] as? String == "Codex")
	#expect(found.first?["plan"] as? String == "plus")
	#expect(found.first?["account"] as? String == "me@acme.test")
}

@Test func stateReadsTheAccountsAndTheNewestSessionFromFiles() throws {
	let x = Machine()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let store = Store(x.root + "/store")
	store.edit(Store.accounts) {
		$0["accounts"] = ["a@acme.test": ["name": "A", "plan": "Max", "usage": ["seven": ["pct": 21, "reset": 1_797_919_200] as Json, "at": 1_797_900_000] as Json] as Json]
	}
	store.edit(Store.session("old")) { $0["input_at"] = Base.now - 100; $0["model"] = "Old" }
	store.edit(Store.session("new")) { $0["input_at"] = Base.now; $0["model"] = "New"; $0["five_pct"] = 9; $0["seven_pct"] = 3 }
	try FileManager.default.createDirectory(atPath: x.root + "/claude", withIntermediateDirectories: true)
	Base.write(x.root + "/claude/.claude.json", Base.text(["oauthAccount": ["emailAddress": "a@acme.test"] as Json] as Json))
	store.edit(Store.session("old")) { $0["agents_running"] = 1 }
	let all = try #require(Base.parse(x.machine(["state"]).out))
	let account = try #require((all["accounts"] as? [Json])?.first)
	#expect(account["email"] as? String == "a@acme.test")
	#expect(account["plan"] as? String == "Max")
	#expect(account["active"] as? Bool == true)
	#expect((account["seven"] as? Json)?["pct"] as? Int == 21)
	let bar = try #require(all["bar"] as? Json)
	#expect(bar["model"] as? String == "New")
	#expect((bar["seven"] as? Json)?["used_percentage"] as? Int == 3)
}

@Test func theInstalledSlycbarOpensNoDatabaseAndLeavesSlyedsAlone() throws {
	let x = Machine()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	let folder = x.home + "/.slycbar"
	try FileManager.default.createDirectory(atPath: folder + "/pg", withIntermediateDirectories: true)
	Base.write(folder + "/pg/store", "postgres\n")
	Base.write(folder + "/slycbar.db", "")
	_ = try x.installed(["state"])
	#expect(try FileManager.default.contentsOfDirectory(atPath: folder + "/pg") == ["store"])
	#expect(Base.read(folder + "/slycbar.db").isEmpty)
	#expect(!FileManager.default.fileExists(atPath: folder + "/bar.db"))
}

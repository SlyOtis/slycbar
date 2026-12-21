import Foundation
import Testing
@testable import Kit

private func suite(_ side: Side, _ plugins: [String], server: (name: String, tools: String)? = nil) -> Suite {
	Suite(side: side, plugins: plugins, abouts: [:], skills: [:], hooks: { _, _ in [:] }, server: server, done: { $0 })
}

@Test func eachSuiteWritesItsOwnPluginsAndKeepsTheOtherSuitesEntriesInTheMarketplace() {
	let one = suite(.slycbar, ["one@slycbar"]), two = suite(.slyed, ["two@slycbar", "three@slycbar"], server: ("two", "a, b"))
	let dir = NSTemporaryDirectory() + "slycbar-suites-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? FileManager.default.removeItem(atPath: dir) }
	Tools.plugins(dir, "v2.0-test", one)
	Tools.plugins(dir, "v2.0-test", two)
	let listed = Base.json(dir + "/.claude-plugin/marketplace.json")["plugins"] as? [Json] ?? []
	#expect(listed.map { $0["name"] as? String } == ["one", "two", "three"])
	#expect(listed.map { $0["source"] as? String } == ["./one", "./two", "./three"])
	#expect(Set(listed.map { $0["version"] as? String }) == ["v2.0-test"])
	#expect(FileManager.default.fileExists(atPath: dir + "/two/.mcp.json"))
	#expect(!FileManager.default.fileExists(atPath: dir + "/one/.mcp.json"))
	Tools.plugins(dir, "v2.0-next", one)
	let kept = Base.json(dir + "/.claude-plugin/marketplace.json")["plugins"] as? [Json] ?? []
	#expect(kept.map { $0["name"] as? String } == ["one", "two", "three"])
	#expect(kept.map { $0["version"] as? String } == ["v2.0-next", "v2.0-test", "v2.0-test"])
	#expect(FileManager.default.fileExists(atPath: dir + "/three/.claude-plugin/plugin.json"))
	#expect(Tools.version(one) != Tools.version(two))
}

@Test func agentsPromptIsSlyedsAndEveryOtherAgentsFormStaysSlycbars() {
	#expect(Side.of("agents", ["prompt", "X", "hello"]) == .slyed)
	#expect(Side.of("agents", ["list"]) == .slycbar)
	#expect(Side.of("guard") == nil)
	#expect(Side.of("tasks") == .slyed)
}

import Foundation
import Testing
@testable import Kit

private func suite(_ plugins: [String]) -> Suite {
	Suite(plugins: plugins, abouts: [:], skills: [:], hooks: { _, _ in [:] }, done: { $0 })
}

@Test func theMarketplaceListsOnlyTheSuitesPluginsAndDropsSlyedsEntriesButNotTheirFolders() throws {
	let dir = NSTemporaryDirectory() + "slycbar-suites-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let fm = FileManager.default
	for folder in ["slyed", "slyed-init"] {
		try fm.createDirectory(atPath: dir + "/" + folder + "/.claude-plugin", withIntermediateDirectories: true)
		Base.write(dir + "/" + folder + "/.claude-plugin/plugin.json", Base.text(["name": folder, "version": "v2.0-slyed"] as Json))
	}
	try fm.createDirectory(atPath: dir + "/.claude-plugin", withIntermediateDirectories: true)
	let theirs: [Json] = ["slyed", "slyed-init"].map { ["name": $0, "description": "", "source": "./" + $0, "version": "v2.0-slyed"] }
	Base.write(dir + "/.claude-plugin/marketplace.json", Base.text(["name": "slycbar", "plugins": theirs] as Json))
	let one = suite(["one@slycbar"])
	Tools.plugins(dir, "v2.0-test", one)
	let listed = Base.json(dir + "/.claude-plugin/marketplace.json")["plugins"] as? [Json] ?? []
	#expect(listed.map { $0["name"] as? String } == ["one"])
	#expect(listed.map { $0["source"] as? String } == ["./one"])
	#expect(listed.map { $0["version"] as? String } == ["v2.0-test"])
	#expect(!fm.fileExists(atPath: dir + "/one/.mcp.json"))
	for folder in ["slyed", "slyed-init"] {
		#expect(Base.json(dir + "/" + folder + "/.claude-plugin/plugin.json")["version"] as? String == "v2.0-slyed")
	}
	Tools.plugins(dir, "v2.0-next", one)
	let kept = Base.json(dir + "/.claude-plugin/marketplace.json")["plugins"] as? [Json] ?? []
	#expect(kept.map { $0["name"] as? String } == ["one"])
	#expect(kept.map { $0["version"] as? String } == ["v2.0-next"])
}

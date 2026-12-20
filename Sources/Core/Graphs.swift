import Foundation
import Kit

/// One door to the helper graphs of a folder: the code index, memory and the graph store that joins them.
enum Graphs {
	static let usage = "usage: slyed graphs [<terms>...] [--root path]; with no terms it lists the graphs this folder has on and the command that reaches each, with terms it finds them in the graph store the folder has on"

	static func run(_ args: [String]) -> Int32 {
		let (named, words) = Memory.options(args)
		let folder = named["root"].map(Memory.absolute) ?? FileManager.default.currentDirectoryPath
		let root = Consent.root(folder) ?? folder
		let index = Consent.allows(root, "index"), memory = Consent.allows(root, "memory")
		guard index || memory else { return Base.fail("graphs: no graph is on for \(root); slyed project on --parts graphs,memory turns them on", 3) }
		guard words.isEmpty else { return Graph.run(["find"] + words) }
		Base.say("graphs on in \(root)")
		if index { Base.say("  index   code, symbols and what reaches them: slyed index find <symbol>, slyed index uses <symbol>") }
		if memory { Base.say("  memory  what the user ruled: slyed memory search <words>") }
		Base.say("  graph   both, joined with tasks and commits: slyed graph find <terms>, slyed graphs <terms>")
		return 0
	}
}

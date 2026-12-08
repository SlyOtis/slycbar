import AppKit
import SwiftUI

final class Grove: ObservableObject {
	static let states = ["work", "dirty", "merged", "stale", "prunable"]
	static let names = ["work": "In work", "dirty": "Dirty", "merged": "Merged and clean", "stale": "Stale", "prunable": "Prunable"]
	static let tones: [String: Int] = ["work": 0x56a8f5, "dirty": 0xe8bf6a, "merged": 0x6aab73, "stale": 0xb46331, "prunable": 0xa05a5a]
	static let views = [("tree", "list.bullet.indent", "Tree: the branches with their worktrees, the changes of the selected one and its history"), ("cards", "square.grid.2x2", "Cards: one card per repo, every worktree a branch off its trunk"), ("list", "list.bullet", "List: one sortable table over every project, click a column to sort by it"),
		("graph", "point.3.connected.trianglepath.dotted", "Graph: the worktrees of this repo with their tasks, the files each changes, and the sessions, tools and files behind them")]
	static let columns: [(String, String, CGFloat)] = [("repo", "Repo", 1), ("branch", "Branch", 2), ("task", "Task", 1.2), ("state", "State", 1.1), ("drift", "Ahead / behind", 1), ("dirty", "Dirty", 0.7), ("age", "Age", 0.8)]
	@Published var view = "tree"
	@Published var filter = ""
	@Published var query = ""
	@Published var column = "repo"
	@Published var rising = true
	@Published var busy = false
	@Published var folded: Set<String> = []
	@Published var opened: Set<String> = []
	@Published var divergences: [String: Divergence] = [:]
	var load: () -> Void = {}
	static let unused = 14
	static let listed = 60

	func read(_ tree: Worktree) {
		guard !tree.prunable, divergences[tree.path]?.of != tree else { return }
		DispatchQueue.global().async {
			let found = Divergence.read(tree)
			DispatchQueue.main.async { self.divergences[tree.path] = found }
		}
	}

	func unfolded(_ all: [Worktree]) -> Bool {
		!all.contains { folded.contains($0.repo) || !opened.contains($0.path) }
	}

	func fold(_ all: [Worktree]) {
		let open = unfolded(all)
		folded = open ? Set(all.map(\.repo)) : []
		opened = open ? [] : Set(all.map(\.path))
	}

	static func hue(_ state: String) -> NSColor {
		state == "stale" ? NSColor(Ink.accent) : Sheet.tone(tones[state] ?? 0x9aa0a8)
	}

	static func tone(_ state: String) -> Color {
		Color(nsColor: hue(state))
	}

	func shown(_ all: [Worktree]) -> [Worktree] {
		let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
		return all.filter { tree in
			(filter.isEmpty || (filter == "stale" && tree.stale) || (filter == "dirty" && tree.dirty > 0) || (filter == "merged" && tree.merged) || (filter == "task" && tree.task > 0 && tree.status != "done"))
				&& (needle.isEmpty || [tree.branch, (tree.repo as NSString).lastPathComponent, tree.task > 0 ? "#\(tree.task) \(tree.status)" : ""].contains { $0.lowercased().contains(needle) })
		}
	}

	func ordered(_ list: [Worktree]) -> [Worktree] {
		let sorted = list.sorted { a, b in
			switch column {
			case "branch": return (a.branch, a.repo) < (b.branch, b.repo)
			case "task": return (a.task, a.branch) < (b.task, b.branch)
			case "state": return (Grove.states.firstIndex(of: a.state) ?? 0, a.branch) < (Grove.states.firstIndex(of: b.state) ?? 0, b.branch)
			case "drift": return (a.ahead - a.behind, a.branch) < (b.ahead - b.behind, b.branch)
			case "dirty": return (a.dirty, a.branch) < (b.dirty, b.branch)
			case "age": return (b.at, a.branch) < (a.at, b.branch)
			default: return (a.repo, a.branch) < (b.repo, b.branch)
			}
		}
		return rising ? sorted : sorted.reversed()
	}
}

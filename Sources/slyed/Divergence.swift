import AppKit
import SwiftUI

struct Divergence: Equatable {
	struct Delta: Identifiable, Equatable {
		let code: String
		let path: String
		let added: Int
		let removed: Int
		var id: String { code + path }
	}

	let of: Worktree
	let committed: [Delta]
	let working: [Delta]

	static func read(_ tree: Worktree) -> Divergence {
		func split(_ args: [String]) -> [String] {
			String(decoding: git(tree.path, args).out, as: UTF8.self).split(separator: "\0").map(String.init)
		}
		func counted(_ args: [String]) -> [String: (Int, Int)] {
			var found: [String: (Int, Int)] = [:]
			for line in split(args) {
				let parts = line.split(separator: "\t", maxSplits: 2).map(String.init)
				if parts.count == 3 {
					found[parts[2]] = (Int(parts[0]) ?? 0, Int(parts[1]) ?? 0)
				}
			}
			return found
		}
		var committed: [Delta] = []
		if !tree.primary.isEmpty {
			let range = tree.primary + "...HEAD"
			let sizes = counted(["diff", "--numstat", "-z", "--no-renames", range, "--"])
			let names = split(["diff", "--name-status", "-z", "--no-renames", range, "--"])
			for at in stride(from: 0, to: names.count - 1, by: 2) {
				let path = names[at + 1]
				committed.append(Delta(code: String(names[at].prefix(1)), path: path, added: sizes[path]?.0 ?? 0, removed: sizes[path]?.1 ?? 0))
			}
		}
		let sizes = counted(["diff", "--numstat", "-z", "--no-renames", "HEAD", "--"])
		var working: [Delta] = []
		var skip = false
		for part in split(["status", "--porcelain=v1", "-z"]) {
			if skip {
				skip = false
				continue
			}
			guard part.count > 3 else { continue }
			let code = String(part.prefix(2))
			let path = String(part.dropFirst(3))
			let mark = code == "??" ? "U" : code.first == " " ? String(code.last!) : String(code.first!)
			working.append(Delta(code: mark, path: path, added: sizes[path]?.0 ?? 0, removed: sizes[path]?.1 ?? 0))
			skip = code.hasPrefix("R") || code.hasPrefix("C")
		}
		return Divergence(of: tree, committed: committed, working: working)
	}
}

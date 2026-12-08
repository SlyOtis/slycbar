import Foundation

public enum Lanes {
	public struct Lane: Equatable {
		public var at: Int
		public var color: Int
	}

	public struct Row: Equatable {
		public var id = ""
		public var short = ""
		public var parents: [String] = []
		public var subject = ""
		public var who = ""
		public var at = 0.0
		public var branches: [String] = []
		public var remotes: [String] = []
		public var head = false
		public var pending = false
		public var lane = 0
		public var color = 0
		public var width = 1
		public var joins: [Lane] = []
		public var through: [Lane] = []
		public var leaves: [Lane] = []
	}

	public static let format = "--format=%x1e%H%x1f%P%x1f%h%x1f%s%x1f%an%x1f%ct%x1f%D"

	public static func rows(_ text: String, _ pending: [(path: String, head: String)] = []) -> [Row] {
		var ordered: [Row] = []
		for record in text.split(separator: "\u{1e}") {
			let parts = record.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
			guard parts.count == 7 else { continue }
			var row = Row(id: parts[0], short: parts[2], parents: parts[1].split(separator: " ").map(String.init), subject: parts[3], who: parts[4], at: Double(parts[5]) ?? 0)
			for ref in parts[6].trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: ", ") {
				if ref == "HEAD" {
					row.head = true
				} else if ref.hasPrefix("HEAD -> refs/heads/") {
					row.head = true
					row.branches.append(String(ref.dropFirst(19)))
				} else if ref.hasPrefix("refs/heads/") {
					row.branches.append(String(ref.dropFirst(11)))
				} else if ref.hasPrefix("refs/remotes/"), !ref.hasSuffix("/HEAD") {
					row.remotes.append(String(ref.dropFirst(13)))
				}
			}
			for wip in pending where wip.head == row.id {
				ordered.append(Row(id: wip.path, parents: [wip.head], pending: true))
			}
			ordered.append(row)
		}
		var active: [String?] = []
		var tint: [Int] = []
		var born = 0
		func free(_ skip: Int) -> Int {
			if let at = active.indices.first(where: { active[$0] == nil && $0 != skip }) {
				return at
			}
			active.append(nil)
			tint.append(0)
			return active.count - 1
		}
		for at in ordered.indices {
			let into = active.indices.filter { active[$0] == ordered[at].id }
			var lane = into.first ?? -1
			if lane < 0 {
				lane = free(-1)
				tint[lane] = born
				born += 1
			}
			ordered[at].lane = lane
			ordered[at].color = tint[lane]
			ordered[at].joins = into.map { Lane(at: $0, color: tint[$0]) }
			ordered[at].through = active.indices.filter { active[$0] != nil && !into.contains($0) }.map { Lane(at: $0, color: tint[$0]) }
			for one in into {
				active[one] = nil
			}
			for (n, parent) in ordered[at].parents.enumerated() {
				if let held = active.firstIndex(where: { $0 == parent }) {
					ordered[at].leaves.append(Lane(at: held, color: tint[held]))
				} else if n == 0 {
					active[lane] = parent
					ordered[at].leaves.append(Lane(at: lane, color: tint[lane]))
				} else {
					let held = free(lane)
					active[held] = parent
					tint[held] = born
					born += 1
					ordered[at].leaves.append(Lane(at: held, color: tint[held]))
				}
			}
			ordered[at].width = (ordered[at].joins + ordered[at].through + ordered[at].leaves).map(\.at).reduce(lane, max) + 1
			while let last = active.last, last == nil {
				active.removeLast()
				tint.removeLast()
			}
		}
		return ordered
	}
}

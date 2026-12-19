import Foundation
import Kit
import Store

enum Owners {
	static func commits(_ root: String, _ path: String, follow: Bool) -> (total: Int, bus: Int, people: [Row]) {
		let log = Base.run("/usr/bin/git", ["-C", root, "log", "--no-merges", "--diff-filter=ACDMT", "--format=%aN%x09%as"] + (follow ? ["--follow"] : []) + ["--", path]).out
		var counts: [String: (commits: Int, last: String)] = [:]
		for line in log.split(separator: "\n") {
			let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
			guard fields.count == 2, !fields[0].hasSuffix("[bot]") else { continue }
			var entry = counts[fields[0], default: (0, "")]
			entry.commits += 1
			entry.last = max(entry.last, fields[1])
			counts[fields[0]] = entry
		}
		let ranked = counts.sorted { $0.value.commits != $1.value.commits ? $0.value.commits > $1.value.commits : $0.key < $1.key }
		let total = ranked.reduce(0) { $0 + $1.value.commits }
		var covered = 0
		var bus = 0
		for person in ranked where covered * 10 < total * 8 {
			covered += person.value.commits
			bus += 1
		}
		return (total, bus, ranked.map { [$0.key, Int64($0.value.commits), $0.value.last] as Row })
	}
}

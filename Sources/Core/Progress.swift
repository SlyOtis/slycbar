import Foundation
import Kit
import Store

// A long read of a project's files kept in the feed `index:<root>` for Slyed: the phase (`indexing`, `mapping`,
// `vectors`), the files done of the total and the path read now, relative to the root, written at most every 100 ms
// and dropped when the read ends. Steps may come from several threads.
final class Progress {
	static let every: TimeInterval = 0.1
	let name: String
	private var phase: String
	private var total: Int
	private var done = 0
	private var path = ""
	private var last = Date.distantPast
	private let lock = NSLock()

	init(_ root: String, _ phase: String, total: Int = 0) {
		name = "index:" + root
		self.phase = phase
		self.total = total
		write()
	}

	static func root(_ project: Int) -> String? {
		Index.open()?.rows("SELECT root FROM projects WHERE id = ?", [project]).first?.text(0)
	}

	var body: String {
		Base.text(["phase": phase, "done": done, "total": total, "path": path] as Json)
	}

	func moved(_ phase: String, total: Int = 0) {
		lock.lock()
		defer { lock.unlock() }
		self.phase = phase
		self.total = total
		done = 0
		path = ""
		write()
	}

	func step(_ path: String, by count: Int = 1) {
		lock.lock()
		defer { lock.unlock() }
		done += count
		self.path = path
		guard Date().timeIntervalSince(last) >= Progress.every else { return }
		write()
	}

	func end() {
		lock.lock()
		defer { lock.unlock() }
		State.put(name, nil)
	}

	private func write() {
		last = Date()
		State.put(name, body)
	}
}

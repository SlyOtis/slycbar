import AppKit
import SwiftUI

// The runs of `slybar index` in progress, from the store feeds `index:<root>` that `Core.Progress` writes: the phase,
// the files done of the total and the path read now, relative to the root. The feeds are read off the main thread every
// 300 ms while a run is active: while `Model.indexing` holds a root that `Model.reindex` started (`held`), after a wake,
// or once a probe every 5 s finds a feed of a run started outside Slyed; polling turns slow again when the run ends. A
// feed not written for two minutes is a run that died and is left out.
final class Indexing: ObservableObject {
	static let shared = Indexing()
	static let fast = 0.3
	static let probe = 5.0
	static let grace = 4.0
	static let stale = 120.0

	struct Run: Equatable {
		let root: String
		let phase: String
		let path: String
		let done: Int
		let total: Int
	}

	@Published var runs: [Run] = []
	var held = false {
		didSet {
			if held, !oldValue { wake() }
		}
	}
	private var due: DispatchWorkItem?
	private var woken = Date.distantPast
	private var reading = false
	private let reader = DispatchQueue(label: "slyed.indexing", qos: .utility)

	private init() {
		after(Indexing.probe)
	}

	func wake() {
		woken = Date()
		after(0.05)
	}

	private func after(_ delay: Double) {
		due?.cancel()
		let next = DispatchWorkItem { [weak self] in self?.read() }
		due = next
		DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: next)
	}

	private func read() {
		guard !reading else { return }
		reading = true
		let since = ISO8601DateFormatter().string(from: Date(timeIntervalSinceNow: -Indexing.stale))
		reader.async {
			var found: [Run] = []
			each("SELECT name, body FROM feeds WHERE name >= 'index:' AND name < 'index;' AND at > ? ORDER BY name", [since]) { row in
				guard row.count == 2, let body = (try? JSONSerialization.jsonObject(with: Data(row[1].utf8))) as? [String: Any] else { return }
				found.append(Run(root: String(row[0].dropFirst(6)), phase: body["phase"] as? String ?? "", path: body["path"] as? String ?? "", done: body["done"] as? Int ?? 0, total: body["total"] as? Int ?? 0))
			}
			DispatchQueue.main.async {
				self.reading = false
				if self.runs != found {
					self.runs = found
				}
				let active = !found.isEmpty || self.held || Date().timeIntervalSince(self.woken) < Indexing.grace
				self.after(active ? Indexing.fast : Indexing.probe)
			}
		}
	}
}

// The bottom left line of the window, the one place that shows what is indexed, mapped or read: the run read now as
// `<phase> <relative path>`, the project a run of `Model.reindex` started on (`building`, "*" for every project) until
// its feed is written, and nothing when no run is active. The run of the open project is shown before another.
struct Indexed: View {
	@ObservedObject var indexing = Indexing.shared
	let base: String
	let building: Set<String>

	var body: some View {
		Group {
			if let run = indexing.runs.first(where: { $0.root == base || base.hasPrefix($0.root + "/") }) ?? indexing.runs.first {
				Text(run.phase + " " + run.path).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
					.tip(run.phase + " " + (run.root as NSString).lastPathComponent + (run.total > 0 ? ", \(run.done) of \(run.total)" : "") + (run.path.isEmpty ? "" : "\n" + run.path))
			} else if let top = building.sorted().first {
				Text("indexing " + (top == "*" ? "every project" : (top as NSString).lastPathComponent)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
			} else {
				Color.clear.frame(width: 0, height: 0)
			}
		}
		.onAppear { indexing.held = !building.isEmpty }
		.onChange(of: building) { _, now in indexing.held = !now.isEmpty }
	}
}

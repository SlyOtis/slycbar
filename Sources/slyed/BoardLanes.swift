import AppKit
import SwiftUI

// The lane controls of the board: one lane's task rows read again with `slybar tasks rows --status`, mapped to cards as
// `Host.stream` maps them (a task with an empty status shows as draft, so the draft lane only adds), and the done
// tasks that landed in a commit hidden from the board. slybar has no command that archives a done task, so they stay in
// the store and are hidden in this board only, kept by card id in the user defaults.
final class BoardLanes: ObservableObject {
	static let shared = BoardLanes()
	static let cli = NSHomeDirectory() + "/.local/bin/slybar"
	@Published var busy: Set<String> = []
	@Published var cleaned = Set(UserDefaults.standard.stringArray(forKey: "board.cleaned") ?? [])

	static func rows(_ repo: String, _ status: String, _ keys: [String]) -> [[String: String]]? {
		let ran = call(cli, ["tasks", "rows", "--json", "--status", status, "--keys", keys.joined(separator: ",")], dir: repo)
		guard ran.code == 0, let list = (try? JSONSerialization.jsonObject(with: ran.out)) as? [[String: Any]] else { return nil }
		return list.map { $0.compactMapValues { $0 as? String } }
	}

	func reload(_ status: String, _ live: Live, _ model: Model) {
		guard !busy.contains(status) else { return }
		busy.insert(status)
		let repos = live.repos
		DispatchQueue.global(qos: .userInitiated).async {
			let stamp = ISO8601DateFormatter()
			var read: Set<String> = []
			var fresh: [Card] = []
			for repo in repos {
				guard let rows = BoardLanes.rows(repo, status, ["title", "type", "domain", "status", "tree", "session", "updated_at"]) else { continue }
				read.insert(repo)
				for task in rows {
					let number = task["id"] ?? ""
					fresh.append(Card(id: repo + "#" + number, repo: repo, number: number, title: task["title"] ?? "", kind: task["type"] ?? "", domain: task["domain"] ?? "", status: task["status"].flatMap { $0.isEmpty ? nil : $0 } ?? "draft",
						tree: task["tree"] ?? "", session: task["session"] ?? "", updated: stamp.date(from: task["updated_at"] ?? "") ?? .distantPast, questions: Int(task["asked"] ?? "") ?? 0))
				}
			}
			let ids = Set(fresh.map(\.id))
			DispatchQueue.main.async {
				self.busy.remove(status)
				guard !read.isEmpty else {
					model.status = "slybar tasks rows failed, the " + status + " lane is as it was"
					return
				}
				var cards = live.cards.filter { !ids.contains($0.id) && !(status != "draft" && read.contains($0.repo) && $0.status == status) } + fresh
				cards.sort { $0.updated > $1.updated }
				if live.cards != cards {
					live.cards = cards
				}
				model.status = "\(fresh.count) " + status + " tasks read again"
			}
		}
	}

	func clean(_ live: Live, _ model: Model) {
		guard !busy.contains("clean") else { return }
		busy.insert("clean")
		let repos = live.repos
		let shown = Set(live.cards.filter { $0.status == "done" }.map(\.id)).subtracting(cleaned)
		DispatchQueue.global(qos: .userInitiated).async {
			var landed: [String] = []
			for repo in repos {
				for task in BoardLanes.rows(repo, "done", ["commits"]) ?? [] where !["", "[]"].contains(task["commits"] ?? "") {
					landed.append(repo + "#" + (task["id"] ?? ""))
				}
			}
			let found = landed.filter(shown.contains)
			DispatchQueue.main.async {
				self.busy.remove("clean")
				guard !found.isEmpty else {
					model.status = "no done task on the board has landed in a commit"
					return
				}
				let alert = NSAlert()
				alert.messageText = "Hide \(found.count) verified done task\(found.count == 1 ? "" : "s") from the board?"
				alert.informativeText = "Verified: done and landed in a commit, as slybar tasks serve and land record it. slybar has no command that archives a done task, so they stay in the store and are hidden in this board only."
				alert.addButton(withTitle: "Hide \(found.count)")
				alert.addButton(withTitle: "Cancel")
				guard alert.runModal() == .alertFirstButtonReturn else { return }
				self.cleaned.formUnion(found)
				UserDefaults.standard.set(Array(self.cleaned).sorted(), forKey: "board.cleaned")
				model.status = "\(found.count) verified done tasks hidden from the board"
			}
		}
	}

	func unclean(_ model: Model) {
		let count = cleaned.count
		cleaned = []
		UserDefaults.standard.removeObject(forKey: "board.cleaned")
		model.status = "\(count) hidden done tasks shown again"
	}
}

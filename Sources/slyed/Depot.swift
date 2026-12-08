import AppKit
import SwiftUI

final class Depot: ObservableObject {
	@Published var dir = ""
	@Published var focus = ""
	@Published var primary = ""
	@Published var primaryBranch = ""
	@Published var primaryDirty = 0
	@Published var branch = ""
	@Published var tracking = ""
	@Published var state = ""
	@Published var changes: [Change] = []
	@Published var branches: [String] = []
	@Published var commits: [Commit] = []
	@Published var stashes: [String] = []
	@Published var message = ""
	@Published var said = ""
	@Published var failed = false
	@Published var armedGit = ""
	@Published var base = "HEAD"
	var act: ([String]) -> Void = { _ in }
	var compare: (String) -> Void = { _ in }
	var load: () -> Void = {}
	var disarmGit: Timer?

	func git(_ args: [String], _ sure: String) {
		if !sure.isEmpty && armedGit != sure {
			armedGit = sure
			disarmGit?.invalidate()
			disarmGit = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in self?.armedGit = "" }
			return
		}
		armedGit = ""
		act(args)
	}

	func commit(_ amend: Bool) {
		if amend {
			git(message.isEmpty ? ["commit", "--amend", "--no-edit"] : ["commit", "--amend", "-m", message], "amend the last commit")
		} else if !message.isEmpty {
			act(["commit", "-m", message])
		}
	}
}

import AppKit
import Core
import SwiftUI

struct Checkout: Equatable {
	let path: String
	let head: String
	let branch: String
	let dirty: Int
}

final class Depot: ObservableObject {
	@Published var dir = ""
	@Published var primary = ""
	@Published var primaryBranch = ""
	@Published var branch = ""
	@Published var tracking = ""
	@Published var state = ""
	@Published var changes: [Change] = []
	@Published var rows: [Lanes.Row] = []
	@Published var checkouts: [Checkout] = []
	@Published var drift: [String: [Int]] = [:]
	@Published var reach = 300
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

	func ask(_ sure: String) -> Bool {
		if !sure.isEmpty && armedGit != sure {
			armedGit = sure
			disarmGit?.invalidate()
			disarmGit = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in self?.armedGit = "" }
			return false
		}
		armedGit = ""
		return true
	}

	func git(_ args: [String], _ sure: String) {
		if ask(sure) {
			act(args)
		}
	}

	func commit(_ amend: Bool) {
		if amend {
			git(message.isEmpty ? ["commit", "--amend", "--no-edit"] : ["commit", "--amend", "-m", message], "amend the last commit")
		} else if !message.isEmpty {
			act(["commit", "-m", message])
		}
	}
}

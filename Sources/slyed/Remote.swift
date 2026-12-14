import AppKit
import SwiftUI

final class Remote: ObservableObject {
	static let reasons = [("", "every reason"), ("author", "my pull requests"), ("review_requested", "review requested"), ("assign", "assigned to me"), ("mention", "mentioned"), ("comment", "commented"), ("team_mention", "my team mentioned")]
	static let kinds = ["comment": "comment", "review_comment": "code comment", "review": "review"]
	static let verbs = ["pull": "opened", "comment": "commented on", "review_comment": "commented on code in", "review": "reviewed"]
	@Published var items: [Pull] = [] { didSet { settle() } }
	@Published var reason = "" { didSet { settle() } }
	@Published var news = false { didSet { settle() } }
	@Published var state = "" { didSet { settle() } }
	@Published var opened = 0
	@Published var body = ""
	@Published var notes: [PullNote] = []
	@Published var busy = ""
	var shown: [Pull] = []
	var load: () -> Void = {}
	var open: (Pull) -> Void = { _ in }
	var visit: (String) -> Void = { _ in }

	var current: Pull? {
		items.first { $0.id == opened }
	}

	var filtered: Bool {
		!reason.isEmpty || news || !state.isEmpty
	}

	func clear() {
		reason = ""
		news = false
		state = ""
	}

	func settle() {
		shown = items.filter { one in
			(reason.isEmpty || one.reasons.contains(reason)) && (!news || one.unseen > 0) && (state.isEmpty || one.state == state)
		}
	}
}

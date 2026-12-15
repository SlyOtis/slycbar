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
	@Published var noted: [Int: [PullNote]] = [:]
	@Published var info = PullInfo()
	@Published var expanded: Set<Int> = []
	@Published var filed: [Int: [PullFile]] = [:]
	@Published var folded: Set<Int> = []
	@Published var reading: Set<Int> = []
	@Published var busy = ""
	@Published var spot = ""
	@Published var draft = ""
	var plan: [String] = []
	var verb = ""
	var blank = false
	var shown: [Pull] = []
	var load: () -> Void = {}
	var open: (Pull) -> Void = { _ in }
	var visit: (String) -> Void = { _ in }
	var home: (String) -> Void = { _ in }
	var expand: (Pull) -> Void = { _ in }
	var compare: (PullFile, Pull) -> Void = { _, _ in }
	var review: (Pull, String) -> Void = { _, _ in }
	var ask: (Pull) -> Void = { _ in }
	var send: (Pull, [String], String) -> Void = { _, _, _ in }
	var act: (Pull, String) -> Void = { _, _ in }

	var notes: [PullNote] {
		noted[opened] ?? []
	}

	var current: Pull? {
		items.first { $0.id == opened }
	}

	var filtered: Bool {
		!reason.isEmpty || news || !state.isEmpty
	}

	static func parse(_ stamp: String) -> Date? {
		ISO8601DateFormatter().date(from: stamp)
	}

	static func age(_ stamp: String) -> String {
		parse(stamp).map { Board.age($0) } ?? ""
	}

	static func full(_ stamp: String) -> String {
		parse(stamp).map { $0.formatted(date: .abbreviated, time: .shortened) } ?? stamp
	}

	func start(_ at: String, _ args: [String], _ word: String, blank empty: Bool = false) {
		plan = args
		verb = word
		blank = empty
		spot = at
	}

	func cancel() {
		spot = ""
		plan = []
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

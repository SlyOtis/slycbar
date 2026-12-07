import AppKit
import SwiftUI

final class Recall: ObservableObject {
	static let domains = ["access", "api", "database", "ui", "workflow", "code", "naming", "git", "deploy", "testing", "tooling", "infra", "docs", "product"]
	static let orders = [("newest", "arrow.down", "Newest first"), ("oldest", "arrow.up", "Oldest first"), ("relevance", "text.magnifyingglass", "Most relevant to the search first"), ("domain", "scope", "By domain, newest first in each"), ("repo", "folder", "By repo, newest first in each")]
	@Published var stores: [MemoStore] = []
	@Published var memos: [Memo] = []
	@Published var sessions: [MemoSession] = []
	@Published var store = ""
	@Published var session: String?
	@Published var project: String?
	@Published var open: Set<String> = []
	@Published var query = ""
	@Published var scores: [String: Double] = [:]
	@Published var order = "newest"
	@Published var domain = ""
	@Published var picked = ""
	@Published var busy = ""
	@Published var adding = false
	@Published var q = ""
	@Published var a = ""
	@Published var c = ""
	@Published var k = ""
	@Published var lessons: [Lesson] = []
	@Published var drafts = false
	@Published var graph = false
	@Published var lesson = ""
	@Published var why = ""
	var load: () -> Void = {}
	var seek: () -> Void = {}
	var save: () -> Void = {}
	var drop: () -> Void = {}
	var align: () -> Void = {}
	var decide: (String, String) -> Void = { _, _ in }
	var auto: (Bool) -> Void = { _ in }
	var turn: () -> Void = {}

	var told: [Lesson] {
		lessons.filter { store.isEmpty || $0.store == store }
	}

	var drafted: Lesson? {
		lessons.first { $0.id == lesson }
	}

	func choose(_ one: Lesson) {
		lesson = one.id
		picked = ""
		adding = false
		q = one.q
		a = one.a
		c = one.c
		k = one.k.joined(separator: ", ")
		why = one.reason
	}

	var shown: [Memo] {
		let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
		let list = memos.filter { memo in
			(store.isEmpty || memo.store == store) && (session == nil || memo.s == session) && (project == nil || memo.p == project) && (domain.isEmpty || memo.c == domain)
				&& (needle.isEmpty || scores[memo.id] != nil || (memo.q + " " + memo.a + " " + memo.k.joined(separator: " ")).lowercased().contains(needle))
		}
		switch order {
		case "oldest": return list.sorted { $0.t < $1.t }
		case "relevance": return list.sorted { (scores[$0.id] ?? 0, $0.t) > (scores[$1.id] ?? 0, $1.t) }
		case "domain": return list.sorted { ($0.c, $1.t) < ($1.c, $0.t) }
		case "repo": return list.sorted { ($0.p, $1.t) < ($1.p, $0.t) }
		default: return list.sorted { $0.t > $1.t }
		}
	}

	var memo: Memo? {
		memos.first { $0.id == picked }
	}

	func pick(_ memo: Memo) {
		picked = memo.id
		adding = false
		q = memo.q
		a = memo.a
		c = memo.c
		k = memo.k.joined(separator: ", ")
	}

	func blank() {
		picked = ""
		adding = true
		q = ""
		a = ""
		c = ""
		k = ""
	}

	func short(_ label: String) -> String {
		label.replacingOccurrences(of: "~/Projects/", with: "")
	}
}

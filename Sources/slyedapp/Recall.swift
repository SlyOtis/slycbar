import AppKit
import SwiftUI

final class Recall: ObservableObject {
	static let domains = ["access", "api", "database", "ui", "workflow", "code", "naming", "git", "deploy", "testing", "tooling", "infra", "docs", "product"]
	static let orders = [("newest", "arrow.down", "Newest first"), ("oldest", "arrow.up", "Oldest first"), ("relevance", "text.magnifyingglass", "Most relevant to the search first"), ("domain", "scope", "By domain, newest first in each"), ("repo", "folder", "By repo, newest first in each")]
	static func tone(_ domain: String) -> (icon: String, tint: Color) {
		switch domain {
		case "access": return ("lock", Ink.bad)
		case "api": return ("arrow.left.arrow.right", Ink.info)
		case "database": return ("cylinder", Ink.good)
		case "ui": return ("macwindow", Ink.accent)
		case "workflow": return ("arrow.triangle.2.circlepath", Ink.busy)
		case "code": return ("chevron.left.forwardslash.chevron.right", Ink.info)
		case "naming": return ("textformat", Ink.warn)
		case "git": return ("arrow.triangle.branch", Ink.busy)
		case "deploy": return ("shippingbox", Ink.warn)
		case "testing": return ("checkmark.seal", Ink.good)
		case "tooling": return ("wrench.adjustable", Ink.warn)
		case "infra": return ("server.rack", Ink.info)
		case "docs": return ("doc.text", Ink.dim)
		case "product": return ("sparkles", Ink.accent)
		default: return ("scope", Ink.dim)
		}
	}

	struct Challenged: Equatable {
		let ref: String
		let q: String
		let a: String
		let by: [String]
	}

	@Published var stores: [MemoStore] = []
	@Published var challenged: [String: Challenged] = [:]
	@Published var memos: [Memo] = [] { didSet { settle() } }
	@Published var sessions: [MemoSession] = []
	@Published var store = "" { didSet { settle() } }
	@Published var session: String? { didSet { settle() } }
	@Published var project: String? { didSet { settle() } }
	@Published var open: Set<String> = []
	@Published var query = "" { didSet { settle() } }
	@Published var scores: [String: Double] = [:] { didSet { settle() } }
	@Published var order = "newest" { didSet { settle() } }
	@Published var domain = "" { didSet { settle() } }
	@Published var picked = ""
	@Published var busy = ""
	@Published var adding = false
	@Published var q = ""
	@Published var a = ""
	@Published var c = ""
	@Published var k = ""
	@Published var lessons: [Lesson] = [] { didSet {
		waiting = lessons.filter { $0.status == "waiting" && !$0.reason.isEmpty }
		decided = lessons.filter { $0.status != "waiting" }
	} }
	var waiting: [Lesson] = []
	var decided: [Lesson] = []
	var shown: [Memo] = []
	@Published var inbox = ""
	@Published var lesson = ""
	@Published var why = ""
	var load: () -> Void = {}
	var seek: () -> Void = {}
	var save: () -> Void = {}
	var drop: () -> Void = {}
	var align: () -> Void = {}
	var extract: () -> Void = {}
	var decide: (String, String) -> Void = { _, _ in }
	var auto: (Bool) -> Void = { _ in }
	var turn: () -> Void = {}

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
		why = ""
	}

	func settle() {
		let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
		let list = memos.filter { memo in
			(store.isEmpty || memo.store == store) && (session == nil || memo.s == session) && (project == nil || memo.p == project) && (domain.isEmpty || memo.c == domain)
				&& (needle.isEmpty || scores[memo.id] != nil || (memo.q + " " + memo.a + " " + memo.k.joined(separator: " ")).lowercased().contains(needle))
		}
		switch order {
		case "oldest": shown = list.sorted { $0.t < $1.t }
		case "relevance": shown = list.sorted { (scores[$0.id] ?? 0, $0.t) > (scores[$1.id] ?? 0, $1.t) }
		case "domain": shown = list.sorted { ($0.c, $1.t) < ($1.c, $0.t) }
		case "repo": shown = list.sorted { ($0.p, $1.t) < ($1.p, $0.t) }
		default: shown = list.sorted { $0.t > $1.t }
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

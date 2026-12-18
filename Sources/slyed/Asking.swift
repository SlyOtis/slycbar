import AppKit
import SwiftUI

// The open Q-labelled questions of one session's last reply, read from its transcript (`Agent.questions`, or a
// subagent's `Feed.questions`), shown as a section of the questions panel and answered through `Model.answer`.
final class Asking: ObservableObject {
	static let shared = Asking()
	@Published var sid = ""
	@Published var feed = ""
	@Published var name = ""
	@Published var held: [String] = []
	@Published var label = ""
	@Published var draft = ""
	@Published var focus = 0

	static func parts(_ entry: String) -> (label: String, text: String) {
		if let tab = entry.firstIndex(of: "\t") {
			return (String(entry[..<tab]), String(entry[entry.index(after: tab)...]))
		}
		let label = entry.prefix { $0 != " " }
		return (String(label), String(entry.dropFirst(label.count)).trimmingCharacters(in: .whitespaces))
	}

	func open(_ model: Model, sid: String, feed: String, name: String, questions: [String], label: String, draft: String = "") {
		self.sid = sid
		self.feed = feed
		self.name = name
		held = questions
		self.label = label.isEmpty ? questions.first.map { Asking.parts($0).label } ?? "" : label
		if !draft.isEmpty {
			self.draft = draft
		}
		focus += 1
		if !model.questionsOpen {
			model.openQuestions()
		}
	}

	func shown(_ model: Model) -> [String] {
		if !feed.isEmpty, let one = model.live.feeds.first(where: { $0.id == feed }), one.id != model.tick.agents.first(where: { $0.sid == sid })?.logs.first {
			return one.questions
		}
		return model.tick.agents.first { $0.sid == sid }?.questions ?? held
	}

	func send(_ model: Model) {
		let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard let agent = model.tick.agents.first(where: { $0.sid == sid }) else {
			model.status = name + " is not running, there is nobody to answer"
			return
		}
		guard !text.isEmpty else {
			model.status = "write the answer to " + label + " first"
			return
		}
		let named = label.isEmpty || text.range(of: "\\b" + label + "\\b", options: [.regularExpression, .caseInsensitive]) != nil
		draft = ""
		model.answer(agent, named ? text : label + ": " + text)
	}
}

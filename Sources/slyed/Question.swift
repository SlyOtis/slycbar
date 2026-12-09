import AppKit
import SwiftUI

struct Question: Identifiable {
	let id: Int
	let label: String
	let task: String
	let kind: String
	let domain: String
	let title: String
	let text: String
	var status = "pending"
	var answer = ""
	var why = ""
	var shape = "text"
	var choices: [String] = []
	var options: [String] = []
	var summary = ""
	var unchecked: [String] = []
	var project = ""
	var session = ""
	var agent = ""
	var at = ""
	var command = ""
	var link = ""
	var delivered = ""
	var point = ""
	var context = ""
	var turn = ""

	var said: String {
		guard !task.isEmpty, let lead = text.range(of: #"^(\[#"# + task + #"\]\([^)]*\)|#"# + task + #")[,:]?\s+"#, options: .regularExpression) else { return text }
		let rest = text[lead.upperBound...]
		return rest.prefix(1).uppercased() + rest.dropFirst()
	}

	var todo: Bool {
		shape == "todo"
	}

	var item: String {
		todo ? "todo" : shape == "decision" ? "decision" : "question"
	}

	var badge: String {
		todo ? "circle" : shape == "decision" ? "signpost.right" : "questionmark.circle"
	}

	var picks: [String] {
		shape == "yes-no" ? ["yes", "no"] : choices
	}

	var tint: Color {
		status == "answered" ? Ink.good : status == "skipped" ? Ink.bad : Ink.dim
	}

	var mark: String {
		status == "answered" ? (todo ? "checkmark.square.fill" : "checkmark.circle.fill") : status == "skipped" ? "forward.circle.fill" : todo ? "square" : "circle.dashed"
	}

	var when: String {
		guard let date = ISO8601DateFormatter().date(from: at) else { return String(at.prefix(10)) }
		let formatter = DateFormatter()
		formatter.dateFormat = Calendar.current.isDateInToday(date) ? "'today' HH:mm" : "d MMM HH:mm"
		return formatter.string(from: date)
	}
}

struct Outline {
	var files: [String] = []
	var symbols: [String] = []
	var earlier: (label: String, text: String, answer: String)?

	var empty: Bool {
		files.isEmpty && symbols.isEmpty && earlier == nil
	}

	static func load(_ root: String, _ asked: Question) -> Outline {
		var found = Outline()
		var id = ""
		let owner = asked.kind == "session" ? "q.task_id IS NULL AND q.session = ?" : "q.task_id = ?"
		each("SELECT q.id FROM questions q JOIN projects p ON p.id = q.project_id WHERE p.root = ? AND q.label = ? AND lower(trim(q.text)) = lower(trim(?)) AND " + owner + " ORDER BY q.id DESC LIMIT 1", [root, asked.label, asked.text, asked.kind == "session" ? asked.session : asked.task]) { id = $0[0] }
		guard !id.isEmpty else { return found }
		each("SELECT path, target FROM links WHERE source_kind = 'question' AND source_id = ? AND rel = 'names' AND target_kind = 'file' ORDER BY path, CAST(target AS INTEGER)", [id]) { row in
			found.files.append(row[0] + (row[1].isEmpty ? "" : ":" + row[1]))
		}
		each("SELECT l.target, l.path, l.project_id FROM links l WHERE l.source_kind = 'question' AND l.source_id = ? AND l.rel = 'names' AND l.target_kind = 'symbol' ORDER BY l.target, l.path", [id]) { row in
			var at = ""
			each("SELECT s.line FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND f.path = ? AND s.name = ? ORDER BY s.line LIMIT 1", [row[2], row[1], String(row[0].split(whereSeparator: { ".:".contains($0) }).last ?? "")]) { at = ":" + $0[0] }
			found.symbols.append("`" + row[0] + "` " + row[1] + at)
		}
		each("SELECT q.label, q.text, coalesce(q.answer, '') FROM links l JOIN questions q ON q.id = CAST(l.target AS INTEGER) WHERE l.source_kind = 'question' AND l.source_id = ? AND l.rel = 'follows' AND l.target_kind = 'question' LIMIT 1", [id]) { row in
			found.earlier = (row[0], row[1], row[2])
		}
		return found
	}
}

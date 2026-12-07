import AppKit
import SwiftUI

final class Chronicle: ObservableObject {
	@Published var version = ""
	@Published var range = ""
	@Published var folder = ""
	@Published var stem = ""
	@Published var keys: [String] = []
	@Published var values: [String] = []
	@Published var routes: [String] = []
	@Published var items: [LogItem] = []
	@Published var loose: [LogCommit] = []
	@Published var lines: [LogLine] = []
	@Published var summary = ""
	@Published var written = ""
	@Published var open: Set<String> = []
	@Published var at = -1
	@Published var part = "lines"
	@Published var busy = ""
	var load: () -> Void = {}
	var include: (Int, Bool) -> Void = { _, _ in }
	var change: (Int) -> Void = { _ in }
	var describe: () -> Void = {}
	var ask: () -> Void = {}
	var write: () -> Void = {}
	var target: () -> Void = {}
	var draft: (String) -> Void = { _ in }

	var line: LogLine? {
		at >= 0 && at < lines.count ? lines[at] : nil
	}

	var decided: Int {
		lines.filter { $0.status != "pending" }.count
	}

	var preview: (head: String, body: String) {
		let pairs = keys.isEmpty ? [("key", stem), ("name", stem), ("description", "")] : Array(zip(keys, values))
		let head = pairs.map { key, value -> String in
			let raw = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
			return key + ": " + (key == "description" ? summary : raw == stem ? version : raw.range(of: "^\\d{4}-\\d{2}-\\d{2}T", options: .regularExpression) != nil ? "the time of the write" : raw)
		}
		let body = lines.filter { $0.status == "accepted" }.map { $0.route.isEmpty ? "- " + $0.text : "- [" + $0.text + "](" + $0.route + ")" }
		return ((["---"] + head + ["---"]).joined(separator: "\n"), body.joined(separator: "\n"))
	}
}

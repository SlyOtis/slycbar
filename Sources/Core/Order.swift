import Foundation

public enum Order {
	public static func compose(_ words: String, about: [(label: String, value: String)]) -> String {
		let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
		let lines = about.filter { !$0.value.isEmpty }.map { "- " + $0.label + ": " + $0.value }
		return lines.isEmpty ? text : text + "\n\nWhat the order points at:\n" + lines.joined(separator: "\n")
	}

	public static func split(_ args: [String]) -> (words: String, about: [(label: String, value: String)]) {
		var rest: [String] = []
		var about: [(label: String, value: String)] = []
		var at = 0
		while at < args.count {
			if args[at] == "--about", at + 1 < args.count {
				if let cut = args[at + 1].range(of: ": ") {
					about.append((label: String(args[at + 1][..<cut.lowerBound]), value: String(args[at + 1][cut.upperBound...])))
				}
				at += 2
			} else {
				rest.append(args[at])
				at += 1
			}
		}
		return (words: rest.joined(separator: " "), about: about)
	}
}

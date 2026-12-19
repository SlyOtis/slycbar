import AppKit
import SwiftUI
import SQLite3
import SwiftTreeSitter
import TreeSitterBash
import TreeSitterCSS
import TreeSitterGo
import TreeSitterHTML
import TreeSitterJSON
import TreeSitterJavaScript
import TreeSitterPython
import TreeSitterRust
import TreeSitterSwift
import TreeSitterSvelte
import TreeSitterTSX
import TreeSitterTypeScript

enum Grammar {
	static var known: [String: (Language, Query, Query?)] = [:]
	static var missed: Set<String> = []

	static func pair(_ ext: String) -> (Language, Query, Query?)? {
		if let hit = known[ext] {
			return hit
		}
		guard !missed.contains(ext) else { return nil }
		var pointer: OpaquePointer?
		var names: [String] = []
		switch ext {
		case "json", "jsonc", "jsonl", "map": (pointer, names) = (tree_sitter_json(), ["json"])
		case "js", "jsx", "mjs", "cjs", "javascript": (pointer, names) = (tree_sitter_javascript(), ["javascript"])
		case "ts", "mts", "cts", "typescript": (pointer, names) = (tree_sitter_typescript(), ["javascript", "typescript"])
		case "tsx": (pointer, names) = (tree_sitter_tsx(), ["javascript", "typescript"])
		case "go": (pointer, names) = (tree_sitter_go(), ["go"])
		case "py", "pyi", "python": (pointer, names) = (tree_sitter_python(), ["python"])
		case "rs", "rust": (pointer, names) = (tree_sitter_rust(), ["rust"])
		case "sh", "bash", "zsh": (pointer, names) = (tree_sitter_bash(), ["bash"])
		case "html", "htm", "vue": (pointer, names) = (tree_sitter_html(), ["html"])
		case "svelte": (pointer, names) = (tree_sitter_svelte(), ["html", "svelte"])
		case "css": (pointer, names) = (tree_sitter_css(), ["css"])
		case "swift": (pointer, names) = (tree_sitter_swift(), ["swift"])
		default: break
		}
		let rules = names.compactMap { FileManager.default.contents(atPath: pages + "/queries/" + $0 + ".scm") }.reduce(Data()) { $0 + $1 + Data("\n".utf8) }
		guard let pointer, !rules.isEmpty, let query = try? Query(language: Language(pointer), data: rules) else {
			if pointer != nil {
				note("unknown.log", ext + " grammar rules did not load")
			}
			missed.insert(ext)
			return nil
		}
		let spliced = names.compactMap { FileManager.default.contents(atPath: pages + "/queries/" + $0 + ".injections.scm") }.reduce(Data()) { $0 + $1 + Data("\n".utf8) }
		let injections = spliced.isEmpty ? nil : try? Query(language: Language(pointer), data: spliced)
		known[ext] = (Language(pointer), query, injections)
		return known[ext]
	}

	static func tone(_ parts: [String]) -> NSColor? {
		switch parts.first ?? "" {
		case "keyword", "include", "conditional", "repeat", "exception": return Sheet.tone(0xcf8e6d)
		case "string": return Sheet.tone(parts.contains("key") || parts.contains("special") ? 0x56a8f5 : 0x6aab73)
		case "number", "float": return Sheet.tone(0x2aacb8)
		case "boolean", "constant": return Sheet.tone(0xc77dbb)
		case "comment": return Sheet.tone(0x7a7e85)
		case "function", "method": return Sheet.tone(0x56a8f5)
		case "type", "constructor", "namespace", "module": return Sheet.tone(0x57c1c8)
		case "property", "attribute", "label": return Sheet.tone(0xc9a26d)
		case "variable": return parts.contains("builtin") ? Sheet.tone(0xcf8e6d) : nil
		case "operator": return Sheet.tone(0xa9b7c6)
		case "punctuation": return Sheet.tone(0x9aa0a8)
		case "tag": return Sheet.tone(0xd5b778)
		case "escape", "embedded": return Sheet.tone(0x42c3d4)
		default: return nil
		}
	}
}

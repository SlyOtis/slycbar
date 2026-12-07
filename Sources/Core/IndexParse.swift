import Foundation

struct Sym {
	var kind: String
	var name: String
	var container: String?
	var line: Int
	var end: Int
	var exported: Bool
	var signature: String
}

struct Imp {
	var raw: String
	var line: Int
	var uses = 0
}

struct Dep {
	var source: String
	var name: String
	var version: String
	var line: Int
}

struct Lit {
	var kind: String
	var value: String
	var line: Int
}

struct Parsed {
	var language: String
	var lines: Int
	var symbols: [Sym] = []
	var imports: [Imp] = []
	var deps: [Dep] = []
	var literals: [Lit] = []
	var view: [UInt8] = []
}

struct Cursor {
	let b: [UInt8]
	var i = 0

	init(_ b: [UInt8]) {
		self.b = b
	}

	static func ident(_ c: UInt8) -> Bool {
		(c >= 97 && c <= 122) || (c >= 65 && c <= 90) || (c >= 48 && c <= 57) || c == 95 || c == 36 || c >= 128
	}

	var peek: UInt8 { i < b.count ? b[i] : 0 }

	mutating func space() {
		while i < b.count, b[i] == 32 || b[i] == 9 { i += 1 }
	}

	mutating func word() -> String {
		space()
		let start = i
		while i < b.count, Cursor.ident(b[i]) { i += 1 }
		return String(decoding: b[start..<i], as: UTF8.self)
	}

	mutating func dotted() -> String {
		space()
		let start = i
		while i < b.count, Cursor.ident(b[i]) || b[i] == 46 { i += 1 }
		return String(decoding: b[start..<i], as: UTF8.self)
	}

	func ahead() -> String {
		var copy = self
		return copy.word()
	}

	mutating func skipGroup() {
		guard peek == 40 else { return }
		var depth = 0
		while i < b.count {
			if b[i] == 40 { depth += 1 }
			if b[i] == 41 {
				depth -= 1
				if depth == 0 {
					i += 1
					return
				}
			}
			i += 1
		}
	}

	var rest: String {
		String(decoding: b[min(i, b.count)...], as: UTF8.self)
	}
}

enum Scope {
	case type
	case scope
	case body
	case members
}

struct Found {
	var kind: String
	var name: String
	var exported = true
	var emit = true
	var frame: Scope? = nil
	var frameName: String? = nil
	var container: String? = nil
	var also: [String] = []
}

struct Frame {
	var open: Int
	var sym: Int?
	var scope: Scope
	var name: String
}

struct Braces {
	var depth = 0
	var stack: [Frame] = []
	var pending: Frame?

	var allowed: Bool {
		depth == (stack.last?.open ?? 0) && (stack.last?.scope ?? .scope) != .body
	}

	var container: String? {
		stack.last.flatMap { $0.name.isEmpty ? nil : $0.name }
	}

	var inType: Bool {
		stack.last?.scope == .type
	}

	var inMembers: Bool {
		stack.last?.scope == .members
	}

	mutating func walk(_ line: [UInt8], _ at: Int, _ syms: inout [Sym]) {
		for c in line {
			if c == 123 {
				depth += 1
				if var frame = pending {
					frame.open = depth
					stack.append(frame)
					pending = nil
				}
			} else if c == 125 {
				if let top = stack.last, top.open == depth {
					if let sym = top.sym {
						syms[sym].end = at
					}
					stack.removeLast()
				}
				depth -= 1
			}
		}
	}
}

enum Parse {
	static let extensions: [String: String] = [
		"go": "go", "ts": "ts", "tsx": "ts", "mts": "ts", "cts": "ts", "js": "js", "jsx": "js", "mjs": "js", "cjs": "js",
		"vue": "vue", "svelte": "svelte", "swift": "swift", "rs": "rust", "sql": "sql", "sh": "shell", "bash": "shell", "zsh": "shell",
	]
	static let documents: [String: String] = ["md": "markdown", "mdx": "markdown"]
	static let manifests: [String: String] = ["go.mod": "gomod", "Cargo.toml": "cargo", "package.json": "npm"]
	static let generating = try? NSRegularExpression(pattern: "@generated\\b|\\b(auto-?generated|generated)\\b.*(do not|don't|never) (edit|modify|change)|\\b(auto-?generated|generated)\\b.*(by hand|will be overwritten)|(do not|don't) (edit|modify).*\\bgenerated\\b", options: [.caseInsensitive])

	static func document(_ path: String) -> Bool {
		documents[(path as NSString).pathExtension.lowercased()] != nil
	}

	static func generated(_ bytes: [UInt8]) -> String {
		for line in lines(Array(bytes.prefix(2048))).prefix(12) {
			let text = String(decoding: line, as: UTF8.self)
			if generating?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
				return String(text.trimmingCharacters(in: CharacterSet(charactersIn: "/*#<>!-; \t\r")).prefix(160))
			}
		}
		return ""
	}
	static let groups: [String: String] = ["ts": "web", "js": "web", "vue": "web", "svelte": "web"]

	static func language(_ path: String) -> String? {
		let name = (path as NSString).lastPathComponent
		if let manifest = manifests[name] {
			return manifest
		}
		if name.hasSuffix(".min.js") {
			return nil
		}
		return extensions[(name as NSString).pathExtension.lowercased()]
	}

	static func group(_ language: String) -> String {
		groups[language] ?? language
	}

	static func lines(_ bytes: [UInt8]) -> [[UInt8]] {
		bytes.split(separator: 10, omittingEmptySubsequences: false).map { Array($0) }
	}

	static func mask(_ bytes: [UInt8], _ language: String) -> (code: [UInt8], plain: [UInt8]) {
		let slashes = ["go", "ts", "js", "vue", "svelte", "swift", "rust"].contains(language)
		let block = slashes || language == "sql"
		let dash = language == "sql"
		let nested = language == "swift" || language == "rust"
		let rust = language == "rust"
		let swift = language == "swift"
		let sql = language == "sql"
		let go = language == "go"
		var quotes: [UInt8] = [34, 39]
		switch language {
		case "go", "ts", "js", "vue", "svelte": quotes = [34, 39, 96]
		case "swift", "rust": quotes = [34]
		case "sql": quotes = [39]
		default: break
		}
		var code = bytes
		var plain = bytes
		let n = bytes.count
		func blank(_ from: Int, _ to: Int, _ both: Bool) {
			var k = from
			while k < to {
				if bytes[k] != 10, bytes[k] != 13 {
					code[k] = 32
					if both { plain[k] = 32 }
				}
				k += 1
			}
		}
		var i = 0
		if language == "shell" {
			var stack: [UInt8] = []
			var heredocs: [(word: [UInt8], strip: Bool)] = []
			while i < n {
				let c = bytes[i]
				let next: UInt8 = i + 1 < n ? bytes[i + 1] : 0
				if stack.last == 34 {
					if c == 92 {
						blank(i, min(i + 2, n), false)
						i += 2
					} else if c == 34 {
						stack.removeLast()
						i += 1
					} else if c == 36, next == 40 {
						stack.append(41)
						i += 2
					} else if c == 96 {
						stack.append(96)
						i += 1
					} else {
						blank(i, i + 1, false)
						i += 1
					}
					continue
				}
				if c == 10, !heredocs.isEmpty {
					var j = i + 1
					for doc in heredocs {
						while j < n {
							var end = j
							while end < n, bytes[end] != 10 { end += 1 }
							var from = j
							while doc.strip, from < end, bytes[from] == 9 { from += 1 }
							if bytes[from..<end].elementsEqual(doc.word) {
								j = end
								break
							}
							blank(j, end, false)
							j = end + 1
						}
					}
					heredocs = []
					i = min(j, n)
					continue
				}
				if c == 92 {
					i += 2
					continue
				}
				if c == 35, i == 0 || [32, 9, 10, 59, 38, 124, 40].contains(bytes[i - 1]) {
					var j = i
					while j < n, bytes[j] != 10 { j += 1 }
					blank(i, j, true)
					i = j
					continue
				}
				if c == 39 {
					let escaped = i > 0 && bytes[i - 1] == 36
					var j = i + 1
					while j < n, bytes[j] != 39 { j += escaped && bytes[j] == 92 ? 2 : 1 }
					blank(i + 1, min(j, n), false)
					i = j + 1
					continue
				}
				if c == 34 {
					stack.append(34)
					i += 1
					continue
				}
				if c == 96 {
					if stack.last == 96 { stack.removeLast() } else { stack.append(96) }
					i += 1
					continue
				}
				if c == 36, next == 40 {
					stack.append(i + 2 < n && bytes[i + 2] == 40 ? 43 : 41)
					i += 2
					continue
				}
				if c == 40, !stack.isEmpty {
					stack.append(40)
				} else if c == 41, stack.last == 40 || stack.last == 41 || stack.last == 43 {
					stack.removeLast()
				} else if c == 60, next == 60, i + 2 < n, bytes[i + 2] != 60, i == 0 || bytes[i - 1] != 60, !stack.contains(43) {
					var j = i + 2
					let strip = j < n && bytes[j] == 45
					if strip { j += 1 }
					while j < n, bytes[j] == 32 || bytes[j] == 9 { j += 1 }
					while j < n, bytes[j] == 39 || bytes[j] == 34 || bytes[j] == 92 { j += 1 }
					let start = j
					while j < n, Cursor.ident(bytes[j]) || bytes[j] == 45 { j += 1 }
					if j > start, !(bytes[start] >= 48 && bytes[start] <= 57) {
						heredocs.append((Array(bytes[start..<j]), strip))
						while j < n, bytes[j] == 39 || bytes[j] == 34 { j += 1 }
						i = j
						continue
					}
				}
				i += 1
			}
			return (code, plain)
		}
		while i < n {
			let c = bytes[i]
			let next: UInt8 = i + 1 < n ? bytes[i + 1] : 0
			if (slashes && c == 47 && next == 47) || (dash && c == 45 && next == 45) {
				var j = i
				while j < n, bytes[j] != 10 { j += 1 }
				blank(i, j, true)
				i = j
				continue
			}
			if block, c == 47, next == 42 {
				var depth = 1
				var j = i + 2
				while j < n, depth > 0 {
					if bytes[j] == 47, j + 1 < n, bytes[j + 1] == 42, nested {
						depth += 1
						j += 2
					} else if bytes[j] == 42, j + 1 < n, bytes[j + 1] == 47 {
						depth -= 1
						j += 2
					} else {
						j += 1
					}
				}
				blank(i, j, true)
				i = j
				continue
			}
			if rust, c == 114, i == 0 || !Cursor.ident(bytes[i - 1]), next == 34 || next == 35 {
				var j = i + 1
				var hashes = 0
				while j < n, bytes[j] == 35 {
					hashes += 1
					j += 1
				}
				if j < n, bytes[j] == 34 {
					var end = j + 1
					while end < n {
						if bytes[end] == 34 {
							var h = 0
							while h < hashes, end + 1 + h < n, bytes[end + 1 + h] == 35 { h += 1 }
							if h == hashes { break }
						}
						end += 1
					}
					blank(j + 1, min(end, n), false)
					i = min(end + 1 + hashes, n)
					continue
				}
			}
			if rust, c == 39 {
				if next == 92 {
					var j = i + 2
					while j < n, j < i + 8, bytes[j] != 39 { j += 1 }
					blank(i + 1, min(j, n), false)
					i = min(j + 1, n)
				} else if i + 2 < n, bytes[i + 2] == 39 {
					blank(i + 1, i + 2, false)
					i += 3
				} else {
					i += 1
				}
				continue
			}
			if swift, c == 34, next == 34, i + 2 < n, bytes[i + 2] == 34 {
				var j = i + 3
				while j + 2 < n, !(bytes[j] == 34 && bytes[j + 1] == 34 && bytes[j + 2] == 34) {
					j += bytes[j] == 92 ? 2 : 1
				}
				blank(i + 3, min(j, n), false)
				i = min(j + 3, n)
				continue
			}
			if quotes.contains(c) {
				let raw = (go && c == 96) || sql
				let lined = c != 96 && !sql
				var j = i + 1
				while j < n {
					if bytes[j] == 92, !raw {
						j += 2
						continue
					}
					if bytes[j] == c || (lined && bytes[j] == 10) { break }
					j += 1
				}
				blank(i + 1, min(j, n), false)
				i = bytes.indices.contains(j) && bytes[j] == c ? j + 1 : min(j, n)
				continue
			}
			i += 1
		}
		return (code, plain)
	}

	static func signature(_ line: [UInt8]) -> String {
		var text = String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespaces)
		if text.hasSuffix("{") {
			text = String(text.dropLast()).trimmingCharacters(in: .whitespaces)
		}
		return String(text.prefix(140))
	}

	static func declare(_ code: [[UInt8]], _ plain: [[UInt8]], _ find: ([UInt8], Braces) -> Found?) -> [Sym] {
		var out: [Sym] = []
		var br = Braces()
		for (at, line) in code.enumerated() {
			if br.allowed, let found = find(line, br) {
				var sym: Int?
				if found.emit {
					let kind = found.kind == "function" && br.inType ? "method" : found.kind
					out.append(Sym(kind: kind, name: found.name, container: found.container ?? br.container, line: at + 1, end: at + 1, exported: found.exported, signature: signature(plain[at])))
					sym = out.count - 1
					for name in found.also {
						out.append(Sym(kind: kind, name: name, container: found.container ?? br.container, line: at + 1, end: at + 1, exported: found.exported, signature: signature(plain[at])))
					}
				}
				if let scope = found.frame {
					br.pending = Frame(open: 0, sym: sym, scope: scope, name: found.frameName ?? found.name)
				}
			}
			br.walk(line, at + 1, &out)
			if let pending = br.pending, pending.scope == .body {
				br.pending = nil
			}
		}
		return out
	}

	static func upper(_ name: String) -> Bool {
		name.first.map { $0.isUppercase } ?? false
	}

	static func go(_ line: [UInt8], _ block: inout String?) -> Found? {
		var c = Cursor(line)
		if let kind = block {
			c.space()
			if c.peek == 41 {
				block = nil
				return nil
			}
			let name = c.word()
			guard !name.isEmpty, name != "_", !(name.first?.isNumber ?? true) else { return nil }
			let opens = line.contains(123)
			return Found(kind: kind == "type" ? "type" : "const", name: name, exported: upper(name), frame: opens ? .body : nil)
		}
		let word = c.word()
		switch word {
		case "package":
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "package", name: name)
		case "func":
			c.space()
			var receiver: String?
			if c.peek == 40 {
				let start = c.i + 1
				c.skipGroup()
				let inside = String(decoding: c.b[start..<max(start, c.i - 1)], as: UTF8.self)
				var type = inside.split(separator: " ").last.map(String.init) ?? ""
				type = String(type.drop { $0 == "*" })
				receiver = String(type.prefix { $0 != "[" })
			}
			let name = c.word()
			guard !name.isEmpty else { return nil }
			return Found(kind: receiver == nil ? "function" : "method", name: name, exported: upper(name), frame: .body, container: receiver)
		case "type", "const", "var":
			c.space()
			if c.peek == 40 {
				block = word
				return nil
			}
			let name = c.word()
			guard !name.isEmpty, name != "_" else { return nil }
			return Found(kind: word == "type" ? "type" : "const", name: name, exported: upper(name), frame: line.contains(123) ? .body : nil)
		default:
			return nil
		}
	}

	static let tsModifiers: Set<String> = ["export", "default", "declare", "async", "public", "private", "protected", "static", "readonly", "abstract", "override", "get", "set", "accessor"]
	static let tsNotMethods: Set<String> = ["if", "for", "while", "switch", "catch", "return", "function", "constructor", "super", "new", "await", "typeof", "else", "do", "with", "import", "delete", "void", "yield", "throw", "case"]

	static func members(_ text: String) -> [String] {
		text.components(separatedBy: ",").compactMap { part in
			let name = String(part.trimmingCharacters(in: .whitespaces).prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" })
			return name.isEmpty || name.first?.isNumber == true ? nil : name
		}
	}

	static func ts(_ line: [UInt8], _ br: Braces) -> Found? {
		if br.inMembers {
			let names = members(String(decoding: line, as: UTF8.self).components(separatedBy: "//")[0])
			return names.first.map { Found(kind: "const", name: $0, also: Array(names.dropFirst())) }
		}
		var c = Cursor(line)
		var exported = false
		var hidden = false
		var word = ""
		while true {
			word = c.word()
			guard tsModifiers.contains(word) else { break }
			var look = c
			look.space()
			let after = look.peek
			guard Cursor.ident(after) || after == 42 else { break }
			if word == "export" { exported = true }
			if word == "private" || word == "protected" { hidden = true }
		}
		let member = br.inType
		switch word {
		case "function":
			c.space()
			if c.peek == 42 { c.i += 1 }
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "function", name: name, exported: exported, frame: .body)
		case "class":
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "type", name: name, exported: exported, frame: .type)
		case "interface", "enum":
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "type", name: name, exported: exported, frame: word == "enum" ? .members : .scope)
		case "type":
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "type", name: name, exported: exported, frame: line.contains(123) ? .body : nil)
		case "namespace", "module":
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "module", name: name, exported: exported, frame: .scope)
		case "const", "let", "var":
			let name = c.word()
			guard !name.isEmpty else { return nil }
			if name == "enum" {
				let named = c.word()
				return named.isEmpty ? nil : Found(kind: "type", name: named, exported: exported, frame: .members)
			}
			let tail = c.rest
			guard let eq = tail.firstIndex(of: "=") else { return Found(kind: "const", name: name, exported: exported) }
			let value = tail[tail.index(after: eq)...].trimmingCharacters(in: .whitespaces)
			let fn = value.hasPrefix("function") || value.hasPrefix("async") || value.hasPrefix("(") && value.contains("=>") || value.range(of: #"^[\w$]+\s*=>"#, options: .regularExpression) != nil
			return Found(kind: fn ? "function" : "const", name: name, exported: exported, frame: line.contains(123) ? .body : nil)
		default:
			guard member, !word.isEmpty, !tsNotMethods.contains(word) else { return nil }
			c.space()
			if c.peek == 40 || c.peek == 60 {
				return Found(kind: "function", name: word, exported: !hidden, frame: .body)
			}
			if c.peek == 61 || c.peek == 58 {
				let tail = c.rest
				if tail.contains("=>") || tail.contains("function") {
					return Found(kind: "function", name: word, exported: !hidden, frame: .body)
				}
				return Found(kind: "const", name: word, exported: !hidden)
			}
			return nil
		}
	}

	static let swiftModifiers: Set<String> = ["public", "open", "internal", "fileprivate", "private", "package", "final", "static", "class", "override", "mutating", "nonmutating", "lazy", "indirect", "required", "convenience", "nonisolated", "async", "weak", "unowned", "dynamic", "optional", "prefix", "postfix", "infix", "isolated", "consuming", "borrowing", "distributed"]
	static let swiftClassModifier: Set<String> = ["func", "var", "let", "final", "override", "public", "private", "fileprivate", "internal", "open", "static", "subscript", "nonisolated", "dynamic"]

	static func swift(_ line: [UInt8], _ br: Braces) -> Found? {
		var c = Cursor(line)
		var hidden = false
		var word = ""
		while true {
			c.space()
			if c.peek == 64 {
				c.i += 1
				_ = c.word()
				c.skipGroup()
				continue
			}
			word = c.word()
			guard swiftModifiers.contains(word) else { break }
			if word == "class", !swiftClassModifier.contains(c.ahead()) { break }
			if word == "private" || word == "fileprivate" { hidden = true }
			c.skipGroup()
		}
		let exported = !hidden
		switch word {
		case "func":
			c.space()
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "function", name: name, exported: exported, frame: .body)
		case "init":
			return Found(kind: "function", name: "init", exported: exported, frame: .body)
		case "struct", "class", "enum", "protocol", "actor":
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "type", name: name, exported: exported, frame: .type)
		case "extension":
			let name = c.dotted()
			return name.isEmpty ? nil : Found(kind: "type", name: name, exported: exported, frame: .type)
		case "typealias":
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "type", name: name, exported: exported)
		case "let", "var":
			let name = c.word()
			guard !name.isEmpty else { return nil }
			return Found(kind: "const", name: name, exported: exported, frame: .body)
		case "case":
			guard br.inType else { return nil }
			var depth = 0
			let flat = String(c.rest.unicodeScalars.filter { scalar in
				if scalar == "(" { depth += 1 }
				if scalar == ")" { depth -= 1 }
				return depth == 0 && scalar != ")"
			}.map(Character.init))
			let names = members(flat)
			return names.first.map { Found(kind: "const", name: $0, exported: exported, also: Array(names.dropFirst())) }
		default:
			return nil
		}
	}

	static let rustModifiers: Set<String> = ["pub", "async", "unsafe", "extern", "default"]

	static func rustImpl(_ text: String) -> String {
		var rest = Substring(text.trimmingCharacters(in: .whitespaces))
		if rest.hasPrefix("<") {
			var depth = 0
			var cut = rest.startIndex
			for index in rest.indices {
				if rest[index] == "<" { depth += 1 }
				if rest[index] == ">" { depth -= 1 }
				if depth == 0 {
					cut = rest.index(after: index)
					break
				}
			}
			rest = rest[cut...]
		}
		var head = String(rest)
		if let brace = head.firstIndex(of: "{") { head = String(head[..<brace]) }
		if let wheres = head.range(of: " where ") { head = String(head[..<wheres.lowerBound]) }
		if let target = head.range(of: " for ") { head = String(head[target.upperBound...]) }
		head = head.replacingOccurrences(of: "&", with: "").replacingOccurrences(of: "mut ", with: "").replacingOccurrences(of: "dyn ", with: "").trimmingCharacters(in: .whitespaces)
		head = String(head.prefix { $0 != "<" && $0 != " " })
		return head.components(separatedBy: "::").last ?? head
	}

	static func rust(_ line: [UInt8], _ br: Braces) -> Found? {
		var c = Cursor(line)
		var exported = false
		var word = ""
		c.space()
		if c.peek == 35 { return nil }
		while true {
			c.space()
			word = c.word()
			if word == "const" {
				let next = c.ahead()
				if next == "fn" || next == "unsafe" || next == "async" || next == "extern" { continue }
			}
			guard rustModifiers.contains(word) else { break }
			if word == "pub" {
				exported = true
				c.space()
				c.skipGroup()
			}
			if word == "extern" {
				c.space()
				if c.peek == 34 {
					c.i += 1
					while c.i < c.b.count, c.b[c.i] != 34 { c.i += 1 }
					c.i += 1
				}
			}
		}
		switch word {
		case "fn":
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "function", name: name, exported: exported, frame: .body)
		case "struct", "enum", "union":
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "type", name: name, exported: exported, frame: line.contains(123) ? .scope : nil)
		case "trait":
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "type", name: name, exported: exported, frame: .type)
		case "type":
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "type", name: name, exported: exported)
		case "const", "static":
			var name = c.word()
			if name == "mut" { name = c.word() }
			return name.isEmpty || name == "_" ? nil : Found(kind: "const", name: name, exported: exported, frame: line.contains(123) ? .body : nil)
		case "mod":
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "module", name: name, exported: exported, frame: line.contains(123) ? .scope : nil)
		case "impl":
			let name = rustImpl(c.rest)
			return Found(kind: "type", name: name, emit: false, frame: .type, frameName: name)
		case "macro_rules":
			c.space()
			if c.peek == 33 { c.i += 1 }
			let name = c.word()
			return name.isEmpty ? nil : Found(kind: "function", name: name, exported: exported, frame: .body)
		default:
			return nil
		}
	}

	static func shell(_ line: [UInt8], _ br: Braces) -> Found? {
		var text = String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespaces)
		var name = ""
		if text.hasPrefix("function ") {
			text = String(text.dropFirst(9)).trimmingCharacters(in: .whitespaces)
			name = String(text.prefix { !" ({\t".contains($0) })
		} else if let open = text.range(of: "()") {
			let head = text[..<open.lowerBound].trimmingCharacters(in: .whitespaces)
			if !head.isEmpty, head.allSatisfy({ $0.isLetter || $0.isNumber || "_-:.".contains($0) }), !(head.first?.isNumber ?? true) {
				name = head
			}
		}
		return name.isEmpty ? nil : Found(kind: "function", name: name, frame: .body)
	}

	static func cache(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
		try! NSRegularExpression(pattern: pattern, options: options)
	}

	static let tsImports: [NSRegularExpression] = [
		cache(#"\bimport\s+(?:type\s+)?[\w$*{}\s,]+?\s*from\s*['"]([^'"\n]+)['"]"#),
		cache(#"\bimport\s*['"]([^'"\n]+)['"]"#),
		cache(#"\bexport\s+(?:type\s+)?(?:\*(?:\s+as\s+[\w$]+)?|\{[^}]*\})\s*from\s*['"]([^'"\n]+)['"]"#),
		cache(#"\b(?:require|import)\s*\(\s*['"]([^'"\n]+)['"]\s*\)"#),
	]
	static let rustUse = cache(#"\buse\s+([^;]*?);"#, [.dotMatchesLineSeparators])
	static let rustMod = cache(#"^\s*(?:pub(?:\([^)]*\))?\s+)?mod\s+([A-Za-z_]\w*)\s*;"#, [.anchorsMatchLines])
	static let sqlCreate = cache(#"\bcreate\s+(?:or\s+replace\s+)?(?:unique\s+)?(?:(?:temp|temporary|unlogged|global|local|recursive)\s+)*(table|function|procedure|view|materialized\s+view|type|domain)\s+(?:if\s+not\s+exists\s+)?((?:"[^"]+"|[\w$]+)(?:\s*\.\s*(?:"[^"]+"|[\w$]+))*)"#, [.caseInsensitive])
	static let shellRun = cache(#"(?:^|[\s;&|(`])(?:bash|sh|zsh)\s+(?:-[A-Za-z]+\s+)*["']?([^\s"';|&)]+\.(?:sh|bash|zsh))"#)
	static let scriptStart = Array("<script".utf8)
	static let swiftPackage = cache(#"\.package\([^)]*?url:\s*"([^"]+)"[^"]*"([^"]*)""#)
	static let swiftTarget = cache(#"\.(?:target|executableTarget|testTarget|plugin|macro|binaryTarget|systemLibrary)\(\s*name:\s*"([^"]+)""#)

	static func starts(_ text: NSString) -> [Int] {
		var out = [0]
		var at = 0
		while at < text.length {
			let range = text.range(of: "\n", range: NSRange(location: at, length: text.length - at))
			if range.location == NSNotFound { break }
			out.append(range.location + 1)
			at = range.location + 1
		}
		return out
	}

	static func line(_ starts: [Int], _ offset: Int) -> Int {
		var low = 0
		var high = starts.count - 1
		while low < high {
			let mid = (low + high + 1) / 2
			if starts[mid] <= offset { low = mid } else { high = mid - 1 }
		}
		return low + 1
	}

	static func matches(_ regex: NSRegularExpression, _ text: NSString, _ code: [[UInt8]], _ key: String, _ group: Int = 1) -> [Imp] {
		let table = starts(text)
		var out: [Imp] = []
		for found in regex.matches(in: text as String, range: NSRange(location: 0, length: text.length)) {
			let at = line(table, found.range.location)
			guard at <= code.count, key.isEmpty || String(decoding: code[at - 1], as: UTF8.self).contains(key) else { continue }
			out.append(Imp(raw: text.substring(with: found.range(at: group)), line: at))
		}
		return out
	}

	static func find(_ bytes: [UInt8], _ needle: [UInt8], from: Int) -> Int? {
		guard !needle.isEmpty, bytes.count >= needle.count, from <= bytes.count - needle.count else { return nil }
		var i = from
		let first = needle[0]
		while i <= bytes.count - needle.count {
			if bytes[i] == first, bytes[i..<i + needle.count].elementsEqual(needle) { return i }
			i += 1
		}
		return nil
	}

	static func blocks(_ bytes: [UInt8], _ tag: String) -> [Range<Int>] {
		var out: [Range<Int>] = []
		let open = Array(("<" + tag).utf8)
		let close = Array(("</" + tag).utf8)
		var at = 0
		while let start = find(bytes, open, from: at) {
			guard start + open.count < bytes.count, [32, 62, 10, 9].contains(bytes[start + open.count]) else {
				at = start + open.count
				continue
			}
			guard let gt = find(bytes, [62], from: start) else { break }
			let end = find(bytes, close, from: gt) ?? bytes.count
			out.append(gt + 1..<end)
			at = end + close.count
		}
		return out
	}

	static func blankOutside(_ bytes: [UInt8], _ keep: [Range<Int>]) -> [UInt8] {
		var out = bytes.map { $0 == 10 || $0 == 13 ? $0 : 32 }
		for range in keep {
			for k in range { out[k] = bytes[k] }
		}
		return out
	}

	static func template(_ code: [UInt8], _ scripts: [Range<Int>], _ styles: [Range<Int>]) -> [UInt8] {
		var out = [UInt8](repeating: 32, count: code.count)
		for k in code.indices where code[k] == 10 { out[k] = 10 }
		var skip = [Bool](repeating: false, count: code.count)
		for range in scripts + styles {
			for k in range { skip[k] = true }
		}
		let n = code.count
		var i = 0
		func copy(_ from: Int, _ to: Int) {
			var k = from
			while k < to {
				if code[k] != 10 { out[k] = code[k] }
				k += 1
			}
		}
		while i < n {
			if skip[i] {
				i += 1
				continue
			}
			let c = code[i]
			if c == 123, i + 1 < n, code[i + 1] == 123 {
				var j = i + 2
				while j + 1 < n, !(code[j] == 125 && code[j + 1] == 125) { j += 1 }
				copy(i + 2, min(j, n))
				i = min(j + 2, n)
				continue
			}
			if c == 60, i + 1 < n, code[i + 1] >= 65, code[i + 1] <= 90 {
				var j = i + 1
				while j < n, Cursor.ident(code[j]) || code[j] == 46 { j += 1 }
				copy(i + 1, j)
				i = j
				continue
			}
			if c == 32 || c == 10 || c == 9, i + 1 < n, code[i + 1] == 58 || code[i + 1] == 64 || code[i + 1] == 35 || (code[i + 1] == 118 && i + 2 < n && code[i + 2] == 45) {
				var j = i + 1
				while j < n, code[j] != 61, code[j] != 62, code[j] != 32, code[j] != 10 { j += 1 }
				if j + 1 < n, code[j] == 61, code[j + 1] == 34 {
					var end = j + 2
					while end < n, code[end] != 34 { end += 1 }
					copy(j + 2, min(end, n))
					i = min(end + 1, n)
					continue
				}
				i = j
				continue
			}
			i += 1
		}
		return out
	}

	static func rustUses(_ spec: String) -> [String] {
		func expand(_ prefix: String, _ text: String) -> [String] {
			let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
			guard let open = clean.firstIndex(of: "{") else {
				let one = clean.components(separatedBy: " as ")[0].trimmingCharacters(in: .whitespaces)
				if one == "self" { return [String(prefix.dropLast(2))] }
				return one.isEmpty ? [] : [prefix + one]
			}
			let head = prefix + clean[..<open].trimmingCharacters(in: .whitespaces)
			guard let close = clean.lastIndex(of: "}") else { return [] }
			let inside = clean[clean.index(after: open)..<close]
			var parts: [String] = []
			var depth = 0
			var current = ""
			for ch in inside {
				if ch == "{" { depth += 1 }
				if ch == "}" { depth -= 1 }
				if ch == ",", depth == 0 {
					parts.append(current)
					current = ""
				} else {
					current.append(ch)
				}
			}
			parts.append(current)
			return parts.flatMap { expand(head, $0) }
		}
		return expand("", spec)
	}

	static func run(_ path: String, _ data: Data) -> Parsed {
		let language = Self.language(path) ?? documents[(path as NSString).pathExtension.lowercased()] ?? "text"
		let bytes = [UInt8](data)
		var parsed = Parsed(language: language, lines: bytes.isEmpty ? 0 : bytes.reduce(1) { $0 + ($1 == 10 ? 1 : 0) })
		let name = (path as NSString).lastPathComponent
		switch language {
		case "markdown":
			return parsed
		case "gomod":
			let text = String(decoding: bytes, as: UTF8.self)
			var requiring = false
			for (at, line) in text.components(separatedBy: "\n").enumerated() {
				if line.hasPrefix("module ") {
					let module = line.dropFirst(7).trimmingCharacters(in: .whitespaces)
					parsed.symbols.append(Sym(kind: "module", name: module, container: nil, line: at + 1, end: at + 1, exported: true, signature: line))
				}
				var body = (line.components(separatedBy: "//").first ?? "").trimmingCharacters(in: .whitespaces)
				if requiring {
					if body.hasPrefix(")") {
						requiring = false
						continue
					}
				} else if body.hasPrefix("require") {
					body = body.dropFirst(7).trimmingCharacters(in: .whitespaces)
					if body.hasPrefix("(") {
						requiring = true
						continue
					}
				} else {
					continue
				}
				let parts = body.split(whereSeparator: { $0 == " " || $0 == "\t" })
				if parts.count >= 2 { parsed.deps.append(Dep(source: "go.mod", name: String(parts[0]), version: String(parts[1]), line: at + 1)) }
			}
			return parsed
		case "cargo":
			let text = String(decoding: bytes, as: UTF8.self)
			var inPackage = false
			var inDeps = false
			for (at, line) in text.components(separatedBy: "\n").enumerated() {
				let trimmed = line.trimmingCharacters(in: .whitespaces)
				if trimmed.hasPrefix("[") {
					inPackage = trimmed == "[package]"
					inDeps = trimmed.hasSuffix("dependencies]")
					continue
				}
				if inPackage, trimmed.hasPrefix("name"), let quote = trimmed.firstIndex(of: "\"") {
					let module = trimmed[trimmed.index(after: quote)...].prefix { $0 != "\"" }
					parsed.symbols.append(Sym(kind: "module", name: String(module), container: nil, line: at + 1, end: at + 1, exported: true, signature: trimmed))
				}
				if inDeps, !trimmed.hasPrefix("#"), let eq = trimmed.firstIndex(of: "=") {
					let name = trimmed[..<eq].trimmingCharacters(in: .whitespaces)
					var rest = trimmed[trimmed.index(after: eq)...]
					if let found = rest.range(of: "version") { rest = rest[found.upperBound...] }
					let version = rest.drop { $0 != "\"" }.dropFirst().prefix { $0 != "\"" }
					if !name.isEmpty { parsed.deps.append(Dep(source: "Cargo.toml", name: name, version: String(version), line: at + 1)) }
				}
			}
			return parsed
		case "npm":
			if let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
				let lines = String(decoding: bytes, as: UTF8.self).components(separatedBy: "\n")
				if let module = object["name"] as? String {
					let at = lines.firstIndex { $0.contains("\"name\"") } ?? 0
					parsed.symbols.append(Sym(kind: "module", name: module, container: nil, line: at + 1, end: at + 1, exported: true, signature: "package.json name"))
				}
				for key in ["dependencies", "devDependencies", "peerDependencies", "optionalDependencies"] {
					guard let all = object[key] as? [String: Any] else { continue }
					for (name, version) in all.sorted(by: { $0.key < $1.key }) {
						let at = lines.firstIndex { $0.contains("\"" + name + "\"") } ?? 0
						parsed.deps.append(Dep(source: "package.json", name: name, version: version as? String ?? "", line: at + 1))
					}
				}
			}
			return parsed
		default:
			break
		}
		let masked = mask(bytes, language)
		var codeBytes = masked.code
		var plainBytes = masked.plain
		var scripts: [Range<Int>] = []
		var styles: [Range<Int>] = []
		if language == "vue" || language == "svelte" {
			scripts = blocks(bytes, "script")
			styles = blocks(bytes, "style")
			var codeOut = [UInt8](repeating: 32, count: bytes.count)
			var plainOut = codeOut
			for k in bytes.indices where bytes[k] == 10 || bytes[k] == 13 {
				codeOut[k] = bytes[k]
				plainOut[k] = bytes[k]
			}
			for range in scripts {
				let part = mask(Array(bytes[range]), "ts")
				for (offset, k) in range.enumerated() {
					codeOut[k] = part.code[offset]
					plainOut[k] = part.plain[offset]
				}
			}
			codeBytes = codeOut
			plainBytes = plainOut
		}
		let code = lines(codeBytes)
		let plain = lines(plainBytes)
		let text = String(decoding: plainBytes, as: UTF8.self) as NSString
		parsed.view = codeBytes
		switch language {
		case "go":
			var block: String?
			parsed.symbols = declare(code, plain) { line, _ in go(line, &block) }
			var inside = false
			for (at, line) in plain.enumerated() {
				let trimmed = String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespaces)
				var spec = ""
				if inside {
					if trimmed.hasPrefix(")") { inside = false; continue }
					spec = trimmed
				} else if trimmed.hasPrefix("import") {
					let rest = trimmed.dropFirst(6).trimmingCharacters(in: .whitespaces)
					if rest.hasPrefix("(") {
						inside = !rest.contains(")")
						spec = rest.contains(")") ? "" : String(rest.dropFirst())
					} else {
						spec = rest
					}
				}
				if let first = spec.firstIndex(of: "\""), let last = spec.lastIndex(of: "\""), first < last {
					parsed.imports.append(Imp(raw: String(spec[spec.index(after: first)..<last]), line: at + 1))
				}
			}
		case "ts", "js", "vue", "svelte":
			parsed.symbols = declare(code, plain) { line, br in ts(line, br) }
			if language == "vue" || language == "svelte" {
				let stem = (name as NSString).deletingPathExtension
				let title = stem.contains("_") || stem.contains("-") ? stem.split(whereSeparator: { $0 == "_" || $0 == "-" }).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined() : stem
				if title.allSatisfy({ Cursor.ident($0.asciiValue ?? 128) }) {
					parsed.symbols.append(Sym(kind: "component", name: title, container: nil, line: 1, end: max(1, parsed.lines), exported: true, signature: language + " component"))
				}
				parsed.view = template(bytes, scripts, styles)
				for range in scripts {
					for k in range { parsed.view[k] = codeBytes[k] }
				}
			}
			for regex in tsImports {
				parsed.imports += matches(regex, text, code, "")
			}
			parsed.imports = parsed.imports.filter { found in
				let source = String(decoding: code[found.line - 1], as: UTF8.self)
				return source.contains("import") || source.contains("export") || source.contains("require")
			}
		case "swift":
			parsed.symbols = declare(code, plain) { line, br in swift(line, br) }
			for (at, line) in code.enumerated() {
				var c = Cursor(line)
				var word = ""
				while true {
					c.space()
					if c.peek == 64 {
						c.i += 1
						_ = c.word()
						continue
					}
					word = c.word()
					if word == "public" || word == "internal" || word == "package" { continue }
					break
				}
				if word == "import" {
					var module = c.word()
					if ["struct", "class", "enum", "protocol", "func", "var", "let", "typealias"].contains(module) { module = c.word() }
					if !module.isEmpty { parsed.imports.append(Imp(raw: module, line: at + 1)) }
				}
			}
			if name == "Package.swift" {
				let table = starts(text)
				for found in swiftTarget.matches(in: text as String, range: NSRange(location: 0, length: text.length)) {
					let at = line(table, found.range.location)
					parsed.symbols.append(Sym(kind: "module", name: text.substring(with: found.range(at: 1)), container: nil, line: at, end: at, exported: true, signature: signature(plain[at - 1])))
				}
				for found in swiftPackage.matches(in: text as String, range: NSRange(location: 0, length: text.length)) {
					var package = (text.substring(with: found.range(at: 1)) as NSString).lastPathComponent
					if package.hasSuffix(".git") { package = String(package.dropLast(4)) }
					parsed.deps.append(Dep(source: "Package.swift", name: package, version: text.substring(with: found.range(at: 2)), line: line(table, found.range.location)))
				}
			}
		case "rust":
			var syms = declare(code, plain) { line, br in rust(line, br) }
			let codeText = String(decoding: codeBytes, as: UTF8.self) as NSString
			let table = starts(codeText)
			for found in rustUse.matches(in: codeText as String, range: NSRange(location: 0, length: codeText.length)) {
				let at = line(table, found.range.location)
				for path in rustUses(codeText.substring(with: found.range(at: 1))) {
					parsed.imports.append(Imp(raw: path, line: at))
				}
			}
			for found in rustMod.matches(in: codeText as String, range: NSRange(location: 0, length: codeText.length)) {
				parsed.imports.append(Imp(raw: "mod " + codeText.substring(with: found.range(at: 1)), line: line(table, found.range.location)))
			}
			syms.sort { $0.line < $1.line }
			parsed.symbols = syms
		case "sql":
			let codeText = String(decoding: codeBytes, as: UTF8.self) as NSString
			let table = starts(codeText)
			for found in sqlCreate.matches(in: codeText as String, range: NSRange(location: 0, length: codeText.length)) {
				let kindWord = codeText.substring(with: found.range(at: 1)).lowercased()
				let kind = kindWord.hasPrefix("function") || kindWord == "procedure" ? "sql_function" : kindWord.hasSuffix("view") ? "view" : kindWord == "table" ? "table" : "type"
				let parts = codeText.substring(with: found.range(at: 2)).components(separatedBy: ".").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" \n\t")) }
				guard let last = parts.last, !last.isEmpty else { continue }
				let start = line(table, found.range.location)
				var end = start
				var cursor = found.range.location + found.range.length
				var closed = false
				while cursor < codeText.length, !closed {
					let semi = codeText.range(of: ";", range: NSRange(location: cursor, length: codeText.length - cursor))
					let dollar = codeText.range(of: "$", range: NSRange(location: cursor, length: codeText.length - cursor))
					if semi.location == NSNotFound { end = parsed.lines; break }
					if dollar.location != NSNotFound, dollar.location < semi.location {
						let rest = NSRange(location: dollar.location + 1, length: codeText.length - dollar.location - 1)
						let tagEnd = codeText.range(of: "$", range: rest)
						guard tagEnd.location != NSNotFound else { cursor = semi.location + 1; continue }
						let tag = codeText.substring(with: NSRange(location: dollar.location, length: tagEnd.location - dollar.location + 1))
						if tag.contains(" ") || tag.contains("\n") || tag.contains(",") || tag.contains(")") {
							cursor = dollar.location + 1
							continue
						}
						let after = NSRange(location: tagEnd.location + 1, length: codeText.length - tagEnd.location - 1)
						let closing = codeText.range(of: tag, range: after)
						cursor = closing.location == NSNotFound ? codeText.length : closing.location + closing.length
						continue
					}
					end = line(table, semi.location)
					closed = true
				}
				parsed.symbols.append(Sym(kind: kind, name: last, container: parts.count > 1 ? parts[parts.count - 2] : nil, line: start, end: max(start, end), exported: true, signature: signature(plain[start - 1])))
			}
		case "shell":
			parsed.symbols = declare(code, plain) { line, br in shell(line, br) }
			for (at, line) in plain.enumerated() {
				let trimmed = String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespaces)
				for found in shellRun.matches(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)) {
					parsed.imports.append(Imp(raw: (trimmed as NSString).substring(with: found.range(at: 1)), line: at + 1))
				}
				guard trimmed.hasPrefix("source ") || trimmed.hasPrefix(". ") else { continue }
				let arg = trimmed.drop { $0 != " " }.trimmingCharacters(in: .whitespaces)
				let target = arg.components(separatedBy: " ")[0].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
				if !target.isEmpty { parsed.imports.append(Imp(raw: target, line: at + 1)) }
			}
		default:
			break
		}
		let bound = parsed.imports.map { bindings($0, language, plain) }
		let importing = Set(bound.flatMap(\.lines))
		if !parsed.imports.isEmpty {
			let counted = counts(parsed.view, Set(bound.flatMap(\.names)), importing, dotted: language == "go")
			for at in parsed.imports.indices {
				parsed.imports[at].uses = bound[at].names.reduce(0) { $0 + (counted[$1] ?? 0) }
			}
		}
		if language != "sql" {
			parsed.literals = literals(codeBytes, plainBytes, language, importing)
		}
		return parsed
	}

	static let modules = Base.env["GOMODCACHE"] ?? (Base.env["GOPATH"] ?? Base.home + "/go") + "/pkg/mod"
	static var clauses: [String: String?] = [:]
	static let held = NSLock()

	static func clause(_ path: String) -> String? {
		guard path.split(separator: "/").first?.contains(".") == true else { return nil }
		held.lock()
		if let known = clauses[path] {
			held.unlock()
			return known
		}
		held.unlock()
		let fm = FileManager.default
		var parts = path.map { $0.isUppercase ? "!" + $0.lowercased() : String($0) }.joined().split(separator: "/").map(String.init)
		var below: [String] = []
		var folder: String?
		while let last = parts.last, folder == nil {
			let parent = ([modules] + parts.dropLast()).joined(separator: "/")
			if let version = ((try? fm.contentsOfDirectory(atPath: parent)) ?? []).filter({ $0.hasPrefix(last + "@") }).sorted().last {
				folder = ([parent, version] + below).joined(separator: "/")
			} else {
				below.insert(parts.removeLast(), at: 0)
			}
		}
		var name: String?
		if let folder, let file = ((try? fm.contentsOfDirectory(atPath: folder)) ?? []).sorted().first(where: { $0.hasSuffix(".go") && !$0.hasSuffix("_test.go") }) {
			name = Base.read(folder + "/" + file).split(separator: "\n").first { $0.hasPrefix("package ") }.flatMap { $0.dropFirst(8).split(separator: " ").first.map(String.init) }
		}
		held.lock()
		clauses[path] = name
		held.unlock()
		return name
	}

	static func bindings(_ imp: Imp, _ language: String, _ plain: [[UInt8]]) -> (names: [String], lines: [Int]) {
		guard imp.line >= 1, imp.line <= plain.count else { return ([], []) }
		func text(_ at: Int) -> String { String(decoding: plain[at - 1], as: UTF8.self) }
		func words(_ text: String) -> [String] { text.split(whereSeparator: { !Cursor.ident($0.asciiValue ?? 128) }).map(String.init) }
		switch language {
		case "go":
			let line = text(imp.line)
			if let quote = line.firstIndex(of: "\""), let alias = words(String(line[..<quote])).filter({ $0 != "import" }).last {
				return (alias == "_" ? [] : [alias], [imp.line])
			}
			if let named = clause(imp.raw) {
				return ([named], [imp.line])
			}
			var parts = imp.raw.split(separator: "/").map(String.init)
			if parts.count > 1, let last = parts.last, last.hasPrefix("v"), Int(last.dropFirst()) != nil { parts.removeLast() }
			var name = parts.last ?? imp.raw
			if let dot = name.firstIndex(of: ".") { name = String(name[..<dot]) }
			if name.hasPrefix("go-") { name = String(name.dropFirst(3)) }
			return ([name.replacingOccurrences(of: "-", with: "_")], [imp.line])
		case "ts", "js", "vue", "svelte":
			var start = imp.line
			while start > 1, imp.line - start < 40, !text(start).contains("import"), !text(start).contains("require") { start -= 1 }
			var end = imp.line
			while end < plain.count, end - imp.line < 40, !text(end).contains("from"), !text(end).contains("require"), !text(end).contains("import(") { end += 1 }
			let joined = (start...end).map(text).joined(separator: " ")
			var head = ""
			if let from = joined.range(of: "from", options: .backwards) {
				head = String(joined[..<from.lowerBound])
			} else if joined.contains("require"), let eq = joined.firstIndex(of: "=") {
				head = String(joined[..<eq])
			}
			var out: [String] = []
			for word in words(head) {
				if word == "as" {
					if !out.isEmpty { out.removeLast() }
					continue
				}
				if ["import", "export", "type", "typeof", "default", "const", "let", "var", "require"].contains(word) { continue }
				out.append(word)
			}
			return (out, Array(start...end))
		case "rust":
			let last = imp.raw.components(separatedBy: "::").last ?? ""
			guard !imp.raw.hasPrefix("mod "), last != "self", !last.isEmpty, last.utf8.allSatisfy(Cursor.ident) else { return ([], [imp.line]) }
			return ([last], [imp.line])
		default:
			return ([], [imp.line])
		}
	}

	static func counts(_ view: [UInt8], _ wanted: Set<String>, _ skip: Set<Int>, dotted: Bool) -> [String: Int] {
		guard let longest = wanted.map(\.utf8.count).max() else { return [:] }
		var out: [String: Int] = [:]
		var line = 1
		var i = 0
		let n = view.count
		while i < n {
			let c = view[i]
			if c == 10 {
				line += 1
				i += 1
				continue
			}
			guard Cursor.ident(c) else {
				i += 1
				continue
			}
			let start = i
			while i < n, Cursor.ident(view[i]) { i += 1 }
			if i - start > longest || skip.contains(line) || (start > 0 && view[start - 1] == 46) || (dotted && !(i < n && view[i] == 46)) { continue }
			let name = String(decoding: view[start..<i], as: UTF8.self)
			if wanted.contains(name) { out[name, default: 0] += 1 }
		}
		return out
	}

	static func literals(_ code: [UInt8], _ plain: [UInt8], _ language: String, _ skip: Set<Int>) -> [Lit] {
		let quotes: Set<UInt8> = ["go", "ts", "js", "vue", "svelte"].contains(language) ? [34, 39, 96] : language == "swift" || language == "rust" ? [34] : [34, 39]
		var out: [Lit] = []
		var line = 1
		var i = 0
		let n = min(code.count, plain.count)
		while i < n, out.count < 4000 {
			let c = plain[i]
			if c == 10 {
				line += 1
				i += 1
				continue
			}
			if quotes.contains(c), code[i] == c {
				var j = i + 1
				while j < n, plain[j] != c, plain[j] != 10 { j += plain[j] == 92 && j + 1 < n && plain[j + 1] != 10 ? 2 : 1 }
				let closed = j < n && plain[j] == c
				if closed, j - i - 1 >= 2, j - i - 1 <= 120, !skip.contains(line) {
					let value = String(decoding: plain[(i + 1)..<j], as: UTF8.self)
					if value.contains(where: { $0.isLetter || $0.isNumber }) { out.append(Lit(kind: "string", value: value, line: line)) }
				}
				i = closed ? j + 1 : i + 1
				continue
			}
			if code[i] >= 48, code[i] <= 57, i == 0 || (!Cursor.ident(code[i - 1]) && code[i - 1] != 46) {
				var j = i
				while j < n, Cursor.ident(code[j]) || (code[j] == 46 && j + 1 < n && code[j + 1] >= 48 && code[j + 1] <= 57) { j += 1 }
				if j - i >= 2, !skip.contains(line) { out.append(Lit(kind: "number", value: String(decoding: code[i..<j], as: UTF8.self), line: line)) }
				i = j
				continue
			}
			i += 1
		}
		return out
	}

	struct Names {
		var set: Set<String>
		var members: Set<String>
		var minLen = 3
		var maxLen = 0
		var firsts = [Bool](repeating: false, count: 256)

		init(_ names: Set<String>, members: Set<String>) {
			set = names
			self.members = members
			for name in names {
				maxLen = max(maxLen, name.utf8.count)
				if let first = name.utf8.first { firsts[Int(first)] = true }
			}
		}
	}

	static func tokens(_ view: [UInt8], _ language: String, _ names: Names, _ owned: Set<String>) -> [(name: String, line: Int, qualified: Bool)] {
		var out: [(String, Int, Bool)] = []
		let dash = language == "shell"
		var line = 1
		var i = 0
		let n = view.count
		while i < n {
			let c = view[i]
			if c == 10 {
				line += 1
				i += 1
				continue
			}
			guard Cursor.ident(c) else {
				i += 1
				continue
			}
			let start = i
			while i < n, Cursor.ident(view[i]) || (dash && view[i] == 45 && i + 1 < n && Cursor.ident(view[i + 1])) { i += 1 }
			let length = i - start
			if length < names.minLen || length > names.maxLen || !names.firsts[Int(c)] || (c >= 48 && c <= 57) { continue }
			let name = String(decoding: view[start..<i], as: UTF8.self)
			guard names.set.contains(name) else { continue }
			let qualified = start > 0 && (view[start - 1] == 46 || (start > 1 && view[start - 1] == 58 && view[start - 2] == 58))
			if names.members.contains(name), !qualified, !owned.contains(name) { continue }
			out.append((name, line, qualified))
		}
		return out
	}
}

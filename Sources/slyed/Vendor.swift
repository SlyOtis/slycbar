import Foundation

enum Vendor {
	static let fm = FileManager.default
	static let family: Set<String> = ["ts", "tsx", "mts", "cts", "js", "jsx", "mjs", "cjs", "vue", "svelte"]

	static func file(_ path: String) -> Bool {
		var folder: ObjCBool = false
		return fm.fileExists(atPath: path, isDirectory: &folder) && !folder.boolValue
	}

	static func manifest(_ dir: String) -> [String: Any] {
		fm.contents(atPath: dir + "/package.json").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
	}

	static func origin(_ path: String) -> String {
		guard let at = path.range(of: "/node_modules/", options: .backwards) else { return "" }
		let rest = path[at.upperBound...].split(separator: "/").map(String.init)
		guard let first = rest.first else { return "" }
		let count = first.hasPrefix("@") ? 2 : 1
		guard rest.count > count else { return "" }
		let name = rest.prefix(count).joined(separator: "/")
		let version = manifest(String(path[..<at.upperBound]) + name)["version"] as? String ?? ""
		return name + (version.isEmpty ? "" : "@" + version) + " · " + rest.dropFirst(count).joined(separator: "/")
	}

	static func find(_ raw: String, _ name: String, _ file: String, _ root: String) -> Place? {
		let ext = (file as NSString).pathExtension.lowercased()
		if family.contains(ext) {
			return node(raw, name, file, root)
		}
		return ext == "swift" ? checkout(raw, name, root) : ext == "go" ? module(raw, name, root) : nil
	}

	static func pick(_ value: Any?) -> String? {
		if let text = value as? String {
			return text
		}
		guard let table = value as? [String: Any] else { return nil }
		for key in ["types", "import", "default", "require", "node"] {
			if let found = pick(table[key]) {
				return found
			}
		}
		return nil
	}

	static func variants(_ path: String) -> [String] {
		let clean = (path as NSString).standardizingPath
		let stem = (clean as NSString).deletingPathExtension
		var out: [String] = []
		switch (clean as NSString).pathExtension {
		case "js": out.append(stem + ".d.ts")
		case "mjs": out.append(stem + ".d.mts")
		case "cjs": out.append(stem + ".d.cts")
		default: break
		}
		return out + [clean, clean + ".d.ts", clean + ".ts", clean + ".js", clean + "/index.d.ts", clean + "/index.js"]
	}

	static func entry(_ home: String, _ subpath: String) -> String? {
		guard fm.fileExists(atPath: home) else { return nil }
		let info = manifest(home)
		var named: [String] = []
		if let exports = info["exports"] {
			let table = exports as? [String: Any]
			let keyed = table?.keys.contains { $0.hasPrefix(".") } == true
			if let chosen = pick(keyed ? table?[subpath.isEmpty ? "." : "./" + subpath] : subpath.isEmpty ? exports : nil) {
				named.append(chosen)
			}
		}
		if subpath.isEmpty {
			named += ["types", "typings", "module", "main"].compactMap { info[$0] as? String }
			named.append("index")
		} else {
			named.append(subpath)
		}
		for text in named {
			if let path = variants(home + "/" + text).first(where: file) {
				return path
			}
		}
		return nil
	}

	static func node(_ raw: String, _ name: String, _ file: String, _ root: String) -> Place? {
		let parts = raw.split(separator: "/").map(String.init)
		guard let first = parts.first, !first.hasPrefix("."), !first.hasPrefix("~"), !first.hasPrefix("node:") else { return nil }
		let count = first.hasPrefix("@") ? 2 : 1
		guard parts.count >= count else { return nil }
		let package = parts.prefix(count).joined(separator: "/")
		let subpath = parts.dropFirst(count).joined(separator: "/")
		var dir = (file as NSString).deletingLastPathComponent
		while true {
			for candidate in [package, "@types/" + package.replacingOccurrences(of: "@", with: "").replacingOccurrences(of: "/", with: "__")] {
				let home = dir + "/node_modules/" + candidate
				guard let found = entry(home, subpath) else { continue }
				let version = manifest(home)["version"] as? String ?? ""
				let label = candidate + (version.isEmpty ? "" : "@" + version)
				func within(_ path: String) -> String { path.hasPrefix(home + "/") ? String(path.dropFirst(home.count + 1)) : (path as NSString).lastPathComponent }
				if !name.isEmpty, let hit = declare(found, name, 0) {
					return Place(path: hit.path, line: hit.line, kind: hit.kind, signature: hit.signature, doc: Place.doc(hit.path, hit.line), origin: label + " · " + within(hit.path))
				}
				return Place(path: found, line: nil, kind: "module", signature: within(found), origin: label + " · " + within(found))
			}
			if dir == root || dir.count <= 1 {
				return nil
			}
			dir = (dir as NSString).deletingLastPathComponent
		}
	}

	static func declare(_ path: String, _ name: String, _ depth: Int) -> (path: String, line: Int, kind: String, signature: String)? {
		guard depth < 5, let facts = try? fm.attributesOfItem(atPath: path), (facts[.size] as? NSNumber)?.intValue ?? 0 < 4_000_000, let data = fm.contents(atPath: path) else { return nil }
		let text = String(decoding: data, as: UTF8.self)
		let whole = text as NSString
		let all = NSRange(location: 0, length: whole.length)
		let safe = NSRegularExpression.escapedPattern(for: name)
		if let pattern = try? NSRegularExpression(pattern: "^[ \\t]*(?:export[ \\t]+)?(?:declare[ \\t]+)?(?:default[ \\t]+)?(?:abstract[ \\t]+)?(function|class|interface|type|enum|const|let|var|namespace)[ \\t]+" + safe + "\\b", options: [.anchorsMatchLines]), let hit = pattern.firstMatch(in: text, range: all) {
			let kind = whole.substring(with: hit.range(at: 1))
			return (path, whole.substring(to: hit.range.location).reduce(1) { $1 == "\n" ? $0 + 1 : $0 }, kind == "function" ? "function" : kind == "const" ? "const" : kind == "let" || kind == "var" ? "variable" : kind == "namespace" ? "module" : "type", String(whole.substring(with: whole.lineRange(for: hit.range)).trimmingCharacters(in: .whitespaces).prefix(200)))
		}
		guard let exports = try? NSRegularExpression(pattern: "export[ \\t]+(?:type[ \\t]+)?(\\*|\\{[^}]*\\})[ \\t]+from[ \\t]+[\"']([^\"']+)[\"']") else { return nil }
		for match in exports.matches(in: text, range: all) {
			let clause = whole.substring(with: match.range(at: 1))
			let spec = whole.substring(with: match.range(at: 2))
			guard spec.hasPrefix("."), clause == "*" || clause.range(of: "\\b" + safe + "\\b", options: .regularExpression) != nil else { continue }
			for candidate in variants((path as NSString).deletingLastPathComponent + "/" + spec) where file(candidate) {
				if let hit = declare(candidate, name, depth + 1) {
					return hit
				}
			}
		}
		return nil
	}

	static func search(_ dir: String, _ ext: String, _ pattern: String) -> (path: String, line: Int, text: String)? {
		guard let walker = fm.enumerator(atPath: dir), let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return nil }
		var seen = 0
		for case let item as String in walker where item.hasSuffix("." + ext) && !item.hasSuffix("_test.go") {
			seen += 1
			guard seen <= 600, let facts = try? fm.attributesOfItem(atPath: dir + "/" + item), (facts[.size] as? NSNumber)?.intValue ?? 0 < 1_000_000, let data = fm.contents(atPath: dir + "/" + item) else { continue }
			let text = String(decoding: data, as: UTF8.self)
			let whole = text as NSString
			if let hit = regex.firstMatch(in: text, range: NSRange(location: 0, length: whole.length)) {
				return (dir + "/" + item, whole.substring(to: hit.range.location).reduce(1) { $1 == "\n" ? $0 + 1 : $0 }, String(whole.substring(with: whole.lineRange(for: hit.range)).trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)))
			}
		}
		return nil
	}

	static func checkout(_ module: String, _ name: String, _ root: String) -> Place? {
		let base = root + "/.build/checkouts"
		guard let packages = try? fm.contentsOfDirectory(atPath: base) else { return nil }
		let safe = NSRegularExpression.escapedPattern(for: name)
		let pattern = name.isEmpty ? "^" : "^[ \\t]*(?:@\\w+(?:\\([^)]*\\))?[ \\t]+)*(?:(?:public|open|internal|package|final|static|indirect|mutating|nonisolated)[ \\t]+)*(func|class|struct|enum|protocol|actor|typealias|var|let)[ \\t]+" + safe + "\\b"
		for package in packages.sorted() {
			let dir = base + "/" + package + "/Sources/" + module
			guard let hit = search(dir, "swift", pattern) else { continue }
			let pins = ((fm.contents(atPath: root + "/Package.resolved").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })?["pins"] as? [[String: Any]]) ?? []
			let version = (pins.first { ($0["identity"] as? String)?.lowercased() == package.lowercased() }?["state"] as? [String: Any])?["version"] as? String ?? ""
			let word = hit.text.split(whereSeparator: { " \t(".contains($0) }).first(where: { ["func", "class", "struct", "enum", "protocol", "actor", "typealias", "var", "let"].contains($0) }).map(String.init) ?? ""
			return Place(path: hit.path, line: name.isEmpty ? nil : hit.line, kind: name.isEmpty ? "module" : word == "func" ? "function" : word == "var" ? "variable" : word == "let" ? "const" : "type", signature: hit.text, doc: name.isEmpty ? "" : Place.doc(hit.path, hit.line), origin: package + (version.isEmpty ? "" : "@" + version) + " · " + (hit.path as NSString).lastPathComponent)
		}
		return nil
	}

	static func module(_ raw: String, _ name: String, _ root: String) -> Place? {
		let env = ProcessInfo.processInfo.environment
		let cache = env["GOMODCACHE"] ?? ((env["GOPATH"]?.split(separator: ":").first.map(String.init) ?? NSHomeDirectory() + "/go") + "/pkg/mod")
		let parts = raw.split(separator: "/").map(String.init)
		let safe = NSRegularExpression.escapedPattern(for: name)
		let pattern = name.isEmpty ? "^" : "^(?:func[ \\t]+(?:\\([^)]*\\)[ \\t]*)?|type[ \\t]+|var[ \\t]+|const[ \\t]+)" + safe + "\\b"
		for count in stride(from: parts.count, through: 1, by: -1) {
			let named = parts.prefix(count).joined(separator: "/")
			let path = named.map { $0.isUppercase ? "!" + $0.lowercased() : String($0) }.joined()
			let parent = cache + "/" + (path as NSString).deletingLastPathComponent
			let leaf = (path as NSString).lastPathComponent
			guard let entries = try? fm.contentsOfDirectory(atPath: parent) else { continue }
			let versions = entries.filter { $0.hasPrefix(leaf + "@") }.sorted()
			var pinned = ""
			each("SELECT d.version FROM dependencies d JOIN files f ON f.id = d.file_id WHERE f.project_id = (SELECT id FROM projects WHERE root = ?1) AND d.name = ?2 LIMIT 1", [root, named]) { pinned = $0[0] }
			guard let chosen = versions.first(where: { $0 == leaf + "@" + pinned }) ?? versions.last else { continue }
			let home = parent + "/" + chosen
			let dir = ([home] + parts.dropFirst(count)).joined(separator: "/")
			guard let hit = search(dir, "go", pattern) else { return nil }
			let spot = hit.path.hasPrefix(home + "/") ? String(hit.path.dropFirst(home.count + 1)) : (hit.path as NSString).lastPathComponent
			return Place(path: hit.path, line: name.isEmpty ? nil : hit.line, kind: name.isEmpty ? "module" : hit.text.hasPrefix("func") ? "function" : hit.text.hasPrefix("type") ? "type" : "const", signature: hit.text, doc: name.isEmpty ? "" : Place.doc(hit.path, hit.line), origin: named + "@" + (chosen.split(separator: "@").last.map(String.init) ?? "") + " · " + spot)
		}
		return nil
	}
}

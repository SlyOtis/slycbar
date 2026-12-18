import CryptoKit
import Foundation
import Store

struct Resolver {
	var ids: [String: Int] = [:]
	var goDirs: Set<String> = []
	var goModules: [(dir: String, module: String)] = []
	var swiftModules: [String: String] = [:]
	var packageDirs: Set<String> = []
	var crateRoots: Set<String> = []

	static let exts = [".ts", ".tsx", ".vue", ".svelte", ".js", ".jsx", ".mjs", ".cjs", ".mts", ".d.ts"]

	init(_ files: [(id: Int, path: String, language: String)], modules: [(path: String, name: String)]) {
		for file in files {
			ids[file.path] = file.id
			let dir = Index.dir(file.path)
			let base = (file.path as NSString).lastPathComponent
			if file.language == "go" { goDirs.insert(dir) }
			if file.language == "npm" { packageDirs.insert(dir) }
			if base == "main.rs" || base == "lib.rs" { crateRoots.insert(dir) }
			if file.language == "swift", let range = file.path.range(of: "Sources/") {
				let rest = file.path[range.upperBound...]
				if let name = rest.split(separator: "/").first, rest.contains("/") {
					let prefix = String(file.path[..<range.upperBound]) + name
					swiftModules[String(name)] = swiftModules[String(name)] ?? prefix
				}
			}
		}
		for module in modules {
			goModules.append((Index.dir(module.path), module.name))
		}
		goModules.sort { $0.module.count > $1.module.count }
	}

	static func normal(_ path: String) -> String? {
		var out: [Substring] = []
		for part in path.split(separator: "/", omittingEmptySubsequences: true) {
			if part == "." { continue }
			if part == ".." {
				guard !out.isEmpty else { return nil }
				out.removeLast()
			} else {
				out.append(part)
			}
		}
		return out.joined(separator: "/")
	}

	func probe(_ base: String) -> Int? {
		guard let base = Resolver.normal(base) else { return nil }
		if let id = ids[base] { return id }
		for ext in Resolver.exts {
			if let id = ids[base + ext] { return id }
		}
		for ext in Resolver.exts {
			if let id = ids[base + "/index" + ext] { return id }
		}
		for swap in [".js", ".mjs", ".cjs", ".jsx"] where base.hasSuffix(swap) {
			let stem = String(base.dropLast(swap.count))
			for ext in [".ts", ".tsx", ".mts"] {
				if let id = ids[stem + ext] { return id }
			}
		}
		return nil
	}

	func packageDir(_ from: String) -> String {
		var at = Index.dir(from)
		while true {
			if packageDirs.contains(at) { return at == "." ? "" : at }
			if at == "." { return "" }
			at = Index.dir(at)
		}
	}

	func moduleDir(_ from: String) -> String {
		let base = (from as NSString).lastPathComponent
		let dir = Index.dir(from)
		if base == "main.rs" || base == "lib.rs" || base == "mod.rs" { return dir }
		let stem = (base as NSString).deletingPathExtension
		return dir == "." ? stem : dir + "/" + stem
	}

	func crateRoot(_ from: String) -> String? {
		var at = Index.dir(from)
		while true {
			if crateRoots.contains(at) { return at }
			if at == "." { return nil }
			at = Index.dir(at)
		}
	}

	func rustFile(_ base: String, _ segments: [String]) -> Int? {
		var count = segments.count
		while count > 0 {
			let joined = (base.isEmpty || base == "." ? "" : base + "/") + segments[0..<count].joined(separator: "/")
			if let id = ids[joined + ".rs"] ?? ids[joined + "/mod.rs"] { return id }
			count -= 1
		}
		return nil
	}

	func resolve(_ from: String, _ language: String, _ raw: String) -> (file: Int?, dir: String?, module: String?) {
		switch language {
		case "ts", "js", "vue", "svelte":
			if raw.hasPrefix(".") {
				if let id = probe(Index.dir(from) == "." ? raw : Index.dir(from) + "/" + raw) { return (id, nil, nil) }
				return (nil, nil, raw)
			}
			if raw.hasPrefix("@/") || raw.hasPrefix("~/") {
				let pkg = packageDir(from)
				let rest = String(raw.dropFirst(2))
				if let id = probe(pkg + "/src/" + rest) ?? probe(pkg + "/" + rest) { return (id, nil, nil) }
				return (nil, nil, raw)
			}
			let bare = raw.hasPrefix("node:") ? String(raw.dropFirst(5)) : raw
			let parts = bare.split(separator: "/")
			let name = bare.hasPrefix("@") && parts.count > 1 ? parts[0] + "/" + parts[1] : String(parts.first ?? "")
			return (nil, nil, name)
		case "go":
			for module in goModules where raw == module.module || raw.hasPrefix(module.module + "/") {
				let rest = String(raw.dropFirst(module.module.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
				let dir = rest.isEmpty ? module.dir : module.dir == "." ? rest : module.dir + "/" + rest
				if goDirs.contains(dir) { return (nil, dir, nil) }
				break
			}
			return (nil, nil, raw)
		case "swift":
			if let dir = swiftModules[raw] { return (nil, dir, nil) }
			return (nil, nil, raw)
		case "rust":
			let here = moduleDir(from)
			if raw.hasPrefix("mod ") {
				let name = String(raw.dropFirst(4))
				if let id = rustFile(here, [name]) { return (id, nil, nil) }
				return (nil, nil, raw)
			}
			var segments = raw.components(separatedBy: "::")
			guard let first = segments.first else { return (nil, nil, raw) }
			var bases: [String] = []
			switch first {
			case "crate":
				segments.removeFirst()
				if let root = crateRoot(from) { bases = [root] }
			case "self":
				segments.removeFirst()
				bases = [here]
			case "super":
				var base = here
				while segments.first == "super" {
					segments.removeFirst()
					base = Index.dir(base)
				}
				bases = [base]
			case "std", "core", "alloc":
				return (nil, nil, first)
			default:
				bases = [crateRoot(from) ?? "", here].filter { !$0.isEmpty }
			}
			for base in bases {
				if let id = rustFile(base, segments) { return (id, nil, nil) }
			}
			return (nil, nil, first == "crate" || first == "self" || first == "super" ? raw : first)
		case "shell", "just", "make", "docker", "compose", "workflow", "npm":
			var path = raw
			if path.hasPrefix("${"), let close = path.firstIndex(of: "}") {
				path = String(path[path.index(after: close)...])
			} else if path.hasPrefix("$") {
				path = String(path.dropFirst().drop { $0.isLetter || $0.isNumber || $0 == "_" })
			}
			let leading = path != raw
			if leading {
				guard path.hasPrefix("/") else { return (nil, nil, raw) }
				path = String(path.dropFirst())
			}
			guard !path.contains("$") else { return (nil, nil, raw) }
			for base in leading ? Index.ancestors(Index.dir(from)) + ["."] : [Index.dir(from), "."] {
				if let normal = Resolver.normal(base == "." ? path : base + "/" + path), let id = ids[normal] { return (id, nil, nil) }
			}
			return (nil, nil, raw)
		default:
			return (nil, nil, raw)
		}
	}
}

enum Index {
	static let usage = "usage: slybar index [--full]|all [--full]|files [<dir>] [--json]|find <symbol> [--limit n]|deps <file>|deps --outside|uses [<symbol>|<file>|<folder>] [--limit n]|tests [<file>...] [--json]|stat|history [n|--all]|checkout <path> [<commit>]|checkout --tree <commit> <folder>|revisions <path>|at <sha> find <symbol>|at <sha> files [dir]|log <symbol> [--limit n]|repeats [--min n] [--limit n] [--json]|toc <file.md> [--json]|generated [<path>...] [--json]|manifest [<folder>]|baseline|drift [--json]"
	static let largest = 1_500_000
	static let common = 40
	static let skipped: Set<String> = ["node_modules", "vendor", "dist", "build", "target", ".build", ".git", ".svelte-kit", ".nuxt", ".output", "Pods", "DerivedData", ".venv", "coverage"]
	static let named = "'function','method','type','const','variable','component','table','view','sql_function'"

	static func dir(_ path: String) -> String {
		let out = (path as NSString).deletingLastPathComponent
		return out.isEmpty ? "." : out
	}

	static func root(_ from: String) -> String {
		Memory.root(from) ?? from
	}

	static var database = Base.env["SLYCBAR_DB"] ?? Base.home + "/.slycbar/slycbar.db"
	static var opened: Store?

	static func open() -> Store? {
		if let opened, opened.path == database { return opened }
		opened = Store(database)
		if let opened {
			Tools.take(opened, [])
		}
		return opened
	}

	static var graphed: GraphStore?
	static var attempted = ""

	static func graph() -> GraphStore? {
		if let graphed { return graphed }
		guard let home = GraphStore.home(database), attempted != home else { return nil }
		attempted = home
		guard let made = GraphStore(home) else { return nil }
		graphed = made
		if !made.remote, let store = open() {
			made.importLinks(from: store)
		}
		return made
	}

	static func project(_ store: Store, _ root: String, create: Bool = false) -> Int? {
		if let found = store.rows("SELECT id FROM projects WHERE root = ?", [root]).first { return found.int(0) }
		guard create, let made = store.rows("INSERT INTO projects (root, state, at) VALUES (?, '', ?) RETURNING id", [root, Tasks.stamp()]).first?.int(0) else { return nil }
		return made
	}

	static func listing(_ root: String) -> [String] {
		var out: [String] = []
		let git = Base.run("/usr/bin/git", ["-C", root, "ls-files", "-z", "-co", "--exclude-standard"])
		if git.code == 0, !git.out.isEmpty {
			out = git.out.split(separator: "\0").map(String.init)
		} else if let walker = FileManager.default.enumerator(atPath: root) {
			for case let path as String in walker {
				if skipped.contains((path as NSString).lastPathComponent) {
					walker.skipDescendants()
					continue
				}
				out.append(path)
			}
		}
		return out.filter { path in
			(Parse.language(path) != nil || Parse.document(path)) && !path.split(separator: "/").contains { skipped.contains(String($0)) } && !Consent.ruled(root, "path", path, "index") && !Consent.ruled(root, "node", path, "index")
		}
	}

	static func digest(_ data: Data) -> String {
		Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
	}

	struct Job {
		var path: String
		var size: Int
		var mtime: Double
		var id: Int?
		var hash: String
	}

	struct Result {
		var hash = ""
		var generated = ""
		var parsed: Parsed?
		var same = false
		var fresh = false
	}

	struct Summary {
		var files = 0
		var added = 0
		var changed = 0
		var removed = 0
		var symbols = 0
		var imports = 0
		var refs = 0
		var seconds = 0.0
		var counted = -1.0
		var created = false
	}

	static func names(_ store: Store, _ project: Int) -> (top: [String: Set<String>], members: [String: Set<String>]) {
		var counts: [String: [String: (total: Int, top: Int)]] = [:]
		for row in store.rows("SELECT f.language, s.name, s.container IS NULL, count(*) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.kind IN (\(named)) GROUP BY f.language, s.name, s.container IS NULL", [project]) {
			let group = Parse.group(row.text(0))
			var entry = counts[group, default: [:]][row.text(1), default: (0, 0)]
			entry.total += row.int(3)
			if row.int(2) == 1 { entry.top += row.int(3) }
			counts[group, default: [:]][row.text(1)] = entry
		}
		var top: [String: Set<String>] = [:]
		var members: [String: Set<String>] = [:]
		for (group, all) in counts {
			for (name, entry) in all where name.utf8.count >= 3 && entry.total <= common {
				if entry.top > 0 { top[group, default: []].insert(name) } else { members[group, default: []].insert(name) }
			}
		}
		return (top, members)
	}

	static func scan(_ store: Store, _ fileId: Int, _ path: String, _ language: String, _ view: [UInt8], _ names: (top: [String: Set<String>], members: [String: Set<String>]), _ only: Set<String>?, _ symbols: [(name: String, line: Int, member: Bool)]) -> [[Any?]] {
		let group = Parse.group(language)
		let top = names.top[group] ?? []
		let members = names.members[group] ?? []
		var all = top.union(members)
		if let only { all = all.intersection(only) }
		guard !all.isEmpty else { return [] }
		let owned = Set(symbols.filter { $0.member }.map { $0.name })
		let defined = Set(symbols.map { "\($0.name):\($0.line)" })
		var out: [[Any?]] = []
		let found = Parse.tokens(view, language, Parse.Names(all, members: members.subtracting(top)), owned)
		var seen = defined
		for token in found where seen.insert("\(token.name):\(token.line)").inserted {
			out.append([fileId, token.line, token.name, token.qualified])
		}
		return out
	}

	static func fileSymbols(_ store: Store, _ fileId: Int) -> [(name: String, line: Int, member: Bool)] {
		store.rows("SELECT name, line, container IS NOT NULL FROM symbols WHERE file_id = ?", [fileId]).map { ($0.text(0), $0.int(1), $0.int(2) == 1) }
	}

	static func resolveImports(_ store: Store, _ project: Int) {
		var files: [(id: Int, path: String, language: String)] = []
		for row in store.rows("SELECT id, path, language FROM files WHERE project_id = ?", [project]) {
			files.append((row.int(0), row.text(1), row.text(2)))
		}
		let modules = store.rows("SELECT f.path, s.name FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND f.language = 'gomod' AND s.kind = 'module'", [project]).map { (path: $0.text(0), name: $0.text(1)) }
		let resolver = Resolver(files, modules: modules)
		let owner = Dictionary(uniqueKeysWithValues: files.map { ($0.id, ($0.path, $0.language)) })
		var updates: [[Any?]] = []
		for row in store.rows("SELECT i.id, i.file_id, i.raw, i.to_file_id, i.to_dir, i.to_module FROM imports i JOIN files f ON f.id = i.file_id WHERE f.project_id = ?", [project]) {
			guard let from = owner[row.int(1)] else { continue }
			let out = resolver.resolve(from.0, from.1, row.text(2))
			let same = (out.file ?? 0) == row.int(3) && (out.dir ?? "") == row.text(4) && (out.module ?? "") == row.text(5)
			if !same { updates.append([out.file, out.dir, out.module, row.int(0)]) }
		}
		store.many("UPDATE imports SET to_file_id = ?, to_dir = ?, to_module = ? WHERE id = ?", updates)
	}

	static func resolveRefs(_ store: Store, _ project: Int) {
		struct Def {
			var id: Int
			var file: Int
			var dir: String
			var path: String
			var member: Bool
		}
		var info: [Int: (dir: String, language: String, path: String)] = [:]
		for row in store.rows("SELECT id, path, language FROM files WHERE project_id = ?", [project]) {
			info[row.int(0)] = (dir(row.text(1)), row.text(2), row.text(1))
		}
		var defs: [String: [Def]] = [:]
		for row in store.rows("SELECT s.id, s.file_id, s.name, f.language, s.container IS NOT NULL FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.kind IN (\(named))", [project]) {
			defs[Parse.group(row.text(3)) + ":" + row.text(2), default: []].append(Def(id: row.int(0), file: row.int(1), dir: info[row.int(1)]?.dir ?? "", path: info[row.int(1)]?.path ?? "", member: row.int(4) == 1))
		}
		var viaFile: [Int: Set<Int>] = [:]
		var viaDir: [Int: Set<String>] = [:]
		for row in store.rows("SELECT i.file_id, i.to_file_id, i.to_dir FROM imports i JOIN files f ON f.id = i.file_id WHERE f.project_id = ? AND (i.to_file_id IS NOT NULL OR i.to_dir IS NOT NULL)", [project]) {
			if row.has(1) { viaFile[row.int(0), default: []].insert(row.int(1)) }
			if row.has(2) { viaDir[row.int(0), default: []].insert(row.text(2)) }
		}
		var updates: [[Any?]] = []
		for row in store.rows("SELECT r.id, r.file_id, r.name, r.symbol_id, r.qualified FROM refs r JOIN files f ON f.id = r.file_id WHERE f.project_id = ?", [project]) {
			let home = info[row.int(1)].map { Parse.group($0.language) }
			var all = home.flatMap { defs[$0 + ":" + row.text(2)] } ?? []
			let carried = all.isEmpty
			if carried, let home { all = (Parse.reaching[home] ?? []).compactMap { defs[$0 + ":" + row.text(2)] }.first ?? [] }
			guard let here = info[row.int(1)], !all.isEmpty else {
				if row.has(3) { updates.append([nil, row.int(0)]) }
				continue
			}
			func rank(_ def: Def) -> Int {
				let depth = { (dir: String) in dir == "." ? 0 : dir.split(separator: "/").count }
				return def.dir == here.dir || def.dir == "." || here.dir.hasPrefix(def.dir + "/") ? depth(here.dir) - depth(def.dir) : 1000
			}
			func only(_ list: [Def]) -> Int? { list.count == 1 ? list[0].id : nil }
			func reached(_ def: Def) -> Bool {
				viaFile[row.int(1)]?.contains(def.file) == true || (viaDir[row.int(1)]?.contains { def.dir == $0 || (here.language != "go" && def.dir.hasPrefix($0 + "/")) } == true)
			}
			func target(_ dir: String) -> String? {
				let parts = dir.split(separator: "/").map(String.init)
				guard let at = parts.firstIndex(where: { $0 == "Sources" || $0 == "Tests" }), at + 1 < parts.count else { return nil }
				return parts[0...(at + 1)].joined(separator: "/")
			}
			if row.int(4) == 1 { all = all.filter { $0.member || reached($0) } }
			var picked: Int?
			let sameFile = all.filter { $0.file == row.int(1) }
			let sameDir = all.filter { $0.dir == here.dir }
			let imported = all.filter(reached)
			let closed = ["go", "web", "swift", "rust"].contains(Parse.group(here.language))
			let sameTarget = here.language == "swift" ? all.filter { target($0.dir) != nil && target($0.dir) == target(here.dir) } : []
			if carried {
				picked = all.min { (rank($0), $0.path) < (rank($1), $1.path) }?.id
			} else if !sameFile.isEmpty {
				picked = only(sameFile)
			} else if !imported.isEmpty {
				picked = only(imported)
			} else if !sameDir.isEmpty {
				picked = only(sameDir)
			} else if closed {
				picked = only(sameTarget)
			} else {
				picked = only(all)
			}
			if (picked ?? 0) != row.int(3) { updates.append([picked, row.int(0)]) }
		}
		store.many("UPDATE refs SET symbol_id = ? WHERE id = ?", updates)
	}

	static func callers(_ store: Store, _ project: Int) {
		var spans: [Int: [(id: Int, line: Int, end: Int)]] = [:]
		for row in store.rows("SELECT s.id, s.file_id, s.line, s.end_line FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.kind IN ('function','method','type','const','variable','component') ORDER BY s.end_line - s.line, s.id", [project]) {
			spans[row.int(1), default: []].append((row.int(0), row.int(2), row.int(3)))
		}
		var updates: [[Any?]] = []
		for row in store.rows("SELECT r.id, r.file_id, r.line, r.caller_id FROM refs r JOIN files f ON f.id = r.file_id WHERE f.project_id = ?", [project]) {
			let line = row.int(2)
			let found = spans[row.int(1)]?.first { $0.line <= line && $0.end >= line }?.id
			if (found ?? 0) != row.int(3) { updates.append([found, row.int(0)]) }
		}
		store.many("UPDATE refs SET caller_id = ? WHERE id = ?", updates)
	}

	static let tested = "f.path NOT LIKE '%\\_test.%' ESCAPE '\\' AND f.path NOT LIKE '%.test.%' AND f.path NOT LIKE '%.spec.%' AND f.path NOT LIKE 'test/%' AND f.path NOT LIKE '%/test/%'"

	static func ancestors(_ dir: String) -> [String] {
		var out: [String] = []
		var at = dir
		while at != "." && !at.isEmpty {
			out.append(at)
			at = Index.dir(at)
		}
		return out
	}

	static func resolveDependencies(_ store: Store, _ project: Int) {
		var declared: [(id: Int, dir: String, source: String, name: String, key: String)] = []
		for row in store.rows("SELECT d.id, f.dir, d.source, d.name FROM dependencies d JOIN files f ON f.id = d.file_id WHERE f.project_id = ?", [project]) {
			let key = row.text(2) == "Package.swift" ? row.text(3).lowercased().filter { $0.isLetter || $0.isNumber } : row.text(2) == "Cargo.toml" ? row.text(3).replacingOccurrences(of: "-", with: "_") : row.text(3)
			declared.append((row.int(0), row.text(1), row.text(2), row.text(3), key))
		}
		declared.sort { $0.dir.count > $1.dir.count }
		let sources = ["go": "go.mod", "ts": "package.json", "js": "package.json", "vue": "package.json", "svelte": "package.json", "swift": "Package.swift", "rust": "Cargo.toml"]
		var updates: [[Any?]] = []
		for row in store.rows("SELECT i.id, f.dir, f.language, i.to_module, i.dependency_id FROM imports i JOIN files f ON f.id = i.file_id WHERE f.project_id = ? AND (i.to_module IS NOT NULL OR i.dependency_id IS NOT NULL)", [project]) {
			var found: Int?
			if row.has(3), let source = sources[row.text(2)] {
				let module = row.text(3)
				let near = { (dir: String) in dir == "." || row.text(1) == dir || row.text(1).hasPrefix(dir + "/") }
				let matching = declared.filter { entry in
					guard entry.source == source else { return false }
					switch source {
					case "go.mod": return module == entry.name || module.hasPrefix(entry.name + "/")
					case "Package.swift": return module.lowercased().filter { $0.isLetter || $0.isNumber }.hasPrefix(entry.key)
					case "Cargo.toml": return module.components(separatedBy: "::")[0] == entry.key
					default: return module == entry.name
					}
				}
				found = (matching.filter { near($0.dir) }.max { $0.name.count < $1.name.count } ?? matching.max { $0.name.count < $1.name.count })?.id
			}
			if (found ?? 0) != row.int(4) { updates.append([found, row.int(0)]) }
		}
		store.many("UPDATE imports SET dependency_id = ? WHERE id = ?", updates)
	}

	static func tally(_ store: Store, _ project: Int) {
		callers(store, project)
		resolveDependencies(store, project)
		store.run("""
		DELETE FROM file_links WHERE project_id = \(project);
		INSERT INTO file_links (from_id, to_id, project_id, refs, imports)
		SELECT from_id, to_id, \(project), sum(refs), sum(imports) FROM (
			SELECT r.file_id AS from_id, s.file_id AS to_id, count(*) AS refs, 0 AS imports FROM refs r JOIN symbols s ON s.id = r.symbol_id JOIN files rf ON rf.id = r.file_id WHERE rf.project_id = \(project) AND s.file_id != r.file_id GROUP BY 1, 2
			UNION ALL
			SELECT i.file_id, i.to_file_id, 0, count(*) FROM imports i JOIN files g ON g.id = i.file_id WHERE g.project_id = \(project) AND i.to_file_id IS NOT NULL AND i.to_file_id != i.file_id GROUP BY 1, 2
		) GROUP BY from_id, to_id;
		DELETE FROM symbol_uses WHERE project_id = \(project);
		INSERT INTO symbol_uses (symbol_id, project_id, refs, files, callers, outside, calls, tasks, unused)
		SELECT s.id, \(project), count(r.id), count(DISTINCT r.file_id), count(DISTINCT r.caller_id), coalesce(sum(CASE WHEN r.file_id != s.file_id THEN 1 ELSE 0 END), 0),
			(SELECT count(DISTINCT o.symbol_id) FROM refs o WHERE o.caller_id = s.id AND o.symbol_id IS NOT NULL), 0, false
		FROM symbols s JOIN files sf ON sf.id = s.file_id LEFT JOIN refs r ON r.symbol_id = s.id WHERE sf.project_id = \(project) GROUP BY s.id;
		UPDATE symbol_uses SET unused = true WHERE project_id = \(project) AND refs = 0 AND symbol_id IN (
			SELECT s.id FROM symbols s JOIN files f ON f.id = s.file_id
			WHERE f.project_id = \(project) AND s.exported AND s.kind IN (\(named)) AND length(s.name) >= 3 AND s.name NOT IN ('main', 'init') AND \(tested)
			AND NOT EXISTS (SELECT 1 FROM refs n JOIN files nf ON nf.id = n.file_id WHERE nf.project_id = \(project) AND n.name = s.name)
			AND EXISTS (SELECT 1 FROM files g JOIN refs n ON n.file_id = g.id WHERE g.project_id = \(project) AND g.language = f.language)
			AND (SELECT count(*) FROM symbols t JOIN files tf ON tf.id = t.file_id WHERE tf.project_id = \(project) AND t.name = s.name AND t.kind IN (\(named))) <= \(common));
		UPDATE symbol_uses SET tasks = t.n FROM (
			SELECT s.id, count(DISTINCT c.task_id) AS n FROM task_change_symbols x JOIN task_changes c ON c.id = x.change_id JOIN files f ON f.project_id = c.project_id AND f.path = c.path JOIN symbols s ON s.file_id = f.id AND s.name = x.name WHERE c.project_id = \(project) GROUP BY s.id
		) t WHERE symbol_uses.project_id = \(project) AND symbol_uses.symbol_id = t.id;
		DELETE FROM file_uses WHERE project_id = \(project);
		WITH importing AS (
			SELECT target, count(DISTINCT source) AS n FROM (
				SELECT i.to_file_id AS target, i.file_id AS source FROM imports i JOIN files g ON g.id = i.file_id WHERE g.project_id = \(project) AND i.to_file_id IS NOT NULL AND i.to_file_id != i.file_id
				UNION ALL
				SELECT f.id, i.file_id FROM imports i JOIN files f ON f.dir = i.to_dir JOIN files g ON g.id = i.file_id WHERE f.project_id = \(project) AND g.project_id = \(project) AND g.dir != f.dir
			) GROUP BY target
		),
		outgoing AS (SELECT i.file_id AS f, count(*) AS n FROM imports i JOIN files g ON g.id = i.file_id WHERE g.project_id = \(project) GROUP BY i.file_id),
		incoming AS (SELECT to_id AS f, sum(refs) AS n, count(*) AS u FROM file_links WHERE project_id = \(project) AND refs > 0 GROUP BY to_id),
		outward AS (SELECT from_id AS f, sum(refs) AS n, count(*) AS u FROM file_links WHERE project_id = \(project) AND refs > 0 GROUP BY from_id),
		dead AS (SELECT s.file_id AS f, count(*) AS n FROM symbols s JOIN symbol_uses u ON u.symbol_id = s.id WHERE u.project_id = \(project) AND u.unused GROUP BY s.file_id),
		work AS (SELECT f.id AS f, count(DISTINCT c.task_id) AS t, count(DISTINCT c.commit_sha) AS c FROM task_changes c JOIN files f ON f.project_id = c.project_id AND f.path = c.path WHERE c.project_id = \(project) GROUP BY f.id)
		INSERT INTO file_uses (file_id, project_id, importers, imports, refs_in, refs_out, used_by, uses, unused, tasks, commits)
		SELECT f.id, \(project), coalesce(importing.n, 0), coalesce(outgoing.n, 0), coalesce(incoming.n, 0), coalesce(outward.n, 0), coalesce(incoming.u, 0), coalesce(outward.u, 0), coalesce(dead.n, 0), coalesce(work.t, 0), coalesce(work.c, 0)
		FROM files f LEFT JOIN importing ON importing.target = f.id LEFT JOIN outgoing ON outgoing.f = f.id LEFT JOIN incoming ON incoming.f = f.id
		LEFT JOIN outward ON outward.f = f.id LEFT JOIN dead ON dead.f = f.id LEFT JOIN work ON work.f = f.id WHERE f.project_id = \(project);
		DELETE FROM file_pairs WHERE project_id = \(project);
		INSERT INTO file_pairs (a_id, b_id, project_id, tasks, commits)
		SELECT fa.id, fb.id, \(project), count(DISTINCT a.task_id), count(DISTINCT a.commit_sha)
		FROM task_changes a JOIN task_changes b ON b.project_id = a.project_id AND b.commit_sha = a.commit_sha AND b.path > a.path
		JOIN files fa ON fa.project_id = a.project_id AND fa.path = a.path JOIN files fb ON fb.project_id = a.project_id AND fb.path = b.path
		WHERE a.project_id = \(project) AND a.commit_sha IN (SELECT commit_sha FROM task_changes WHERE project_id = \(project) GROUP BY commit_sha HAVING count(DISTINCT path) <= \(common))
		GROUP BY fa.id, fb.id;
		DELETE FROM dependency_uses WHERE project_id = \(project);
		INSERT INTO dependency_uses (dependency_id, project_id, files, imports, uses)
		SELECT d.id, \(project), count(DISTINCT i.file_id), count(i.id), coalesce(sum(i.uses), 0) FROM dependencies d JOIN files df ON df.id = d.file_id LEFT JOIN imports i ON i.dependency_id = d.id WHERE df.project_id = \(project) GROUP BY d.id;
		DELETE FROM literal_uses WHERE project_id = \(project);
		INSERT INTO literal_uses (project_id, kind, value, places, files)
		SELECT \(project), l.kind, l.value, count(*), count(DISTINCT l.file_id) FROM literals l JOIN files f ON f.id = l.file_id WHERE f.project_id = \(project) GROUP BY l.kind, l.value HAVING count(*) >= 2;
		""")
		struct Dir {
			var files = 0, symbols = 0, refsIn = 0, refsOut = 0, unused = 0
			var usedBy: Set<Int> = [], uses: Set<Int> = [], importers: Set<Int> = [], tasks: Set<Int> = []
		}
		var dirs: [String: Dir] = [:]
		var above: [Int: [String]] = [:]
		for row in store.rows("SELECT f.id, f.dir, (SELECT count(*) FROM symbols s WHERE s.file_id = f.id), u.unused FROM files f LEFT JOIN file_uses u ON u.file_id = f.id WHERE f.project_id = ?", [project]) {
			let all = ancestors(row.text(1))
			above[row.int(0)] = all
			for dir in all {
				dirs[dir, default: Dir()].files += 1
				dirs[dir]!.symbols += row.int(2)
				dirs[dir]!.unused += row.int(3)
			}
		}
		for row in store.rows("SELECT from_id, to_id, refs FROM file_links WHERE project_id = ? AND refs > 0", [project]) {
			let from = Set(above[row.int(0)] ?? []), to = Set(above[row.int(1)] ?? [])
			for dir in to.subtracting(from) {
				dirs[dir]?.refsIn += row.int(2)
				dirs[dir]?.usedBy.insert(row.int(0))
			}
			for dir in from.subtracting(to) {
				dirs[dir]?.refsOut += row.int(2)
				dirs[dir]?.uses.insert(row.int(1))
			}
		}
		for row in store.rows("SELECT i.file_id, coalesce(t.dir, i.to_dir) FROM imports i JOIN files g ON g.id = i.file_id LEFT JOIN files t ON t.id = i.to_file_id WHERE g.project_id = ? AND (i.to_file_id IS NOT NULL OR i.to_dir IS NOT NULL)", [project]) {
			let from = Set(above[row.int(0)] ?? [])
			for dir in ancestors(row.text(1)) where !from.contains(dir) {
				dirs[dir]?.importers.insert(row.int(0))
			}
		}
		for row in store.rows("SELECT f.id, c.task_id FROM task_changes c JOIN files f ON f.project_id = c.project_id AND f.path = c.path WHERE c.project_id = ?", [project]) {
			for dir in above[row.int(0)] ?? [] { dirs[dir]?.tasks.insert(row.int(1)) }
		}
		store.exec("DELETE FROM dir_uses WHERE project_id = ?", [project])
		store.many("INSERT INTO dir_uses (project_id, dir, depth, files, symbols, refs_in, refs_out, used_by, uses, importers, unused, tasks) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", dirs.map { dir, all in
			[project, dir, dir.split(separator: "/").count, all.files, all.symbols, all.refsIn, all.refsOut, all.usedBy.count, all.uses.count, all.importers.count, all.unused, all.tasks.count]
		})
	}

	static func refresh(_ root: String, full: Bool = false) -> Summary? {
		let started = Date()
		guard let store = open() else { return nil }
		let existed = Index.project(store, root) != nil
		guard let project = Index.project(store, root, create: true) else { return nil }
		var summary = Summary(created: !existed)
		if full {
			store.exec("DELETE FROM files WHERE project_id = ?", [project])
		}
		var known: [String: Job] = [:]
		for row in store.rows("SELECT id, path, hash, size, mtime FROM files WHERE project_id = ?", [project]) {
			known[row.text(1)] = Job(path: row.text(1), size: row.int(3), mtime: row.real(4), id: row.int(0), hash: row.text(2))
		}
		let held = known.removeValue(forKey: ".")
		let tag = "." + String(Parse.version)
		var jobs: [Job] = []
		var present: Set<String> = []
		var unchanged = 0
		for path in listing(root) {
			var info = stat()
			guard stat(root + "/" + path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, Int(info.st_size) <= largest else { continue }
			present.insert(path)
			let mtime = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
			if let old = known[path], old.hash.hasSuffix(tag), old.size == Int(info.st_size), old.mtime == mtime {
				unchanged += 1
				continue
			}
			jobs.append(Job(path: path, size: Int(info.st_size), mtime: mtime, id: known[path]?.id, hash: known[path]?.hash ?? ""))
		}
		let progress = Progress(root, "indexing", total: jobs.count)
		defer { progress.end() }
		var results = [Result](repeating: Result(), count: jobs.count)
		results.withUnsafeMutableBufferPointer { buffer in
			let slots = buffer
			DispatchQueue.concurrentPerform(iterations: jobs.count) { at in
				let job = jobs[at]
				progress.step(job.path)
				guard let data = FileManager.default.contents(atPath: root + "/" + job.path) else { return }
				let hash = digest(data)
				let marker = Parse.language(job.path) == "env" ? "" : Parse.generated([UInt8](data.prefix(2048)))
				if job.id != nil, hash + tag == job.hash {
					slots[at] = Result(hash: hash, generated: marker, parsed: nil, same: true)
				} else {
					let hit = Cache.get(store, hash, job.path)
					slots[at] = Result(hash: hash, generated: marker, parsed: hit ?? Parse.run(job.path, data), same: false, fresh: hit == nil)
				}
			}
		}
		let before = names(store, project)
		let stamp = ISO8601DateFormatter().string(from: started)
		var changedIds: [Int: Parsed] = [:]
		var changedPaths: [Int: String] = [:]
		var moved: [[Any?]] = []
		var cached: [(hash: String, path: String, parsed: Parsed)] = []
		store.transaction {
			for path in known.keys where !present.contains(path) {
				store.exec("DELETE FROM files WHERE id = ?", [known[path]!.id])
				moved.append([path, "removed"])
				summary.removed += 1
			}
			for (at, job) in jobs.enumerated() {
				let result = results[at]
				guard !result.hash.isEmpty else { continue }
				if result.same, let id = job.id {
					store.exec("UPDATE files SET size = ?, mtime = ?, generated = ? WHERE id = ?", [job.size, job.mtime, result.generated, id])
					unchanged += 1
					continue
				}
				guard let parsed = result.parsed else { continue }
				if result.fresh { cached.append((result.hash, job.path, parsed)) }
				var id = job.id ?? 0
				if job.id != nil {
					store.exec("DELETE FROM symbols WHERE file_id = ?", [id])
					store.exec("DELETE FROM imports WHERE file_id = ?", [id])
					store.exec("DELETE FROM refs WHERE file_id = ?", [id])
					store.exec("DELETE FROM literals WHERE file_id = ?", [id])
					store.exec("DELETE FROM dependencies WHERE file_id = ?", [id])
					store.exec("UPDATE files SET language = ?, hash = ?, size = ?, mtime = ?, lines = ?, indexed_at = ?, generated = ? WHERE id = ?", [parsed.language, result.hash + tag, job.size, job.mtime, parsed.lines, stamp, result.generated, id])
					summary.changed += 1
					moved.append([job.path, "changed"])
				} else {
					id = store.rows("INSERT INTO files (project_id, path, language, hash, size, mtime, lines, indexed_at, generated) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id", [project, job.path, parsed.language, result.hash + tag, job.size, job.mtime, parsed.lines, stamp, result.generated]).first?.int(0) ?? 0
					summary.added += 1
					moved.append([job.path, "added"])
				}
				store.many("INSERT INTO symbols (file_id, kind, name, container, line, end_line, exported, signature) VALUES (?, ?, ?, ?, ?, ?, ?, ?)", parsed.symbols.map { [id, $0.kind, $0.name, $0.container, $0.line, $0.end, $0.exported, $0.signature] })
				store.many("INSERT INTO imports (file_id, raw, line, uses) VALUES (?, ?, ?, ?)", parsed.imports.map { [id, $0.raw, $0.line, $0.uses] })
				store.many("INSERT INTO dependencies (file_id, source, name, version, line) VALUES (?, ?, ?, ?, ?)", parsed.deps.map { [id, $0.source, $0.name, $0.version, $0.line] })
				store.many("INSERT INTO literals (file_id, kind, value, line) VALUES (?, ?, ?, ?)", parsed.literals.map { [id, $0.kind, $0.value, $0.line] })
				changedIds[id] = parsed
				changedPaths[id] = job.path
			}
			let folders = Set(present.flatMap { ancestors(dir($0)) }).sorted()
			let listed = digest(Data(folders.joined(separator: "\n").utf8)) + tag
			if held?.hash != listed {
				var folder = held?.id ?? 0
				if held == nil {
					folder = store.rows("INSERT INTO files (project_id, path, language, hash, size, mtime, lines, indexed_at, generated) VALUES (?, '.', 'directory', ?, ?, 0, ?, ?, '') RETURNING id", [project, listed, folders.count, folders.count, stamp]).first?.int(0) ?? 0
				} else {
					store.exec("DELETE FROM symbols WHERE file_id = ?", [folder])
					store.exec("UPDATE files SET hash = ?, size = ?, lines = ?, indexed_at = ? WHERE id = ?", [listed, folders.count, folders.count, stamp, folder])
				}
				store.many("INSERT INTO symbols (file_id, kind, name, container, line, end_line, exported, signature) VALUES (?, ?, ?, ?, ?, ?, ?, ?)", folders.enumerated().map { at, path in
					[folder, "directory", (path as NSString).lastPathComponent, dir(path) == "." ? nil : dir(path), at + 1, at + 1, 1, path]
				})
			}
			progress.moved("mapping", total: changedIds.count)
			History.resolve(store, project)
			resolveImports(store, project)
			let after = names(store, project)
			var grouped: [String: [(Int, String)]] = [:]
			var languages: [Int: String] = [:]
			for row in store.rows("SELECT id, path, language FROM files WHERE project_id = ?", [project]) {
				languages[row.int(0)] = row.text(2)
				if changedIds[row.int(0)] == nil { grouped[Parse.group(row.text(2)), default: []].append((row.int(0), row.text(1))) }
			}
			var added: [String: Set<String>] = [:]
			for (group, set) in after.top.merging(after.members, uniquingKeysWith: { $0.union($1) }) {
				let old = (before.top[group] ?? []).union(before.members[group] ?? [])
				let new = set.subtracting(old)
				if !new.isEmpty { added[group] = new }
			}
			for group in Set(before.top.keys).union(before.members.keys) {
				let old = (before.top[group] ?? []).union(before.members[group] ?? [])
				let now = (after.top[group] ?? []).union(after.members[group] ?? [])
				for name in old.subtracting(now) {
					store.exec("DELETE FROM refs WHERE name = ? AND file_id IN (SELECT id FROM files WHERE project_id = ? AND language IN (\(Parse.extensions.values.filter { Parse.group($0) == group }.map { "'\($0)'" }.joined(separator: ","))))", [name, project])
				}
			}
			var inserts: [[Any?]] = []
			for (id, parsed) in changedIds {
				progress.step(changedPaths[id] ?? "")
				let language = parsed.language
				let symbols = parsed.symbols.filter { named.contains("'" + $0.kind + "'") }.map { (name: $0.name, line: $0.line, member: $0.container != nil) }
				inserts += scan(store, id, changedPaths[id] ?? "", language, parsed.view, after, nil, symbols)
				inserts += parsed.refs.map { [id, $0.line, $0.name, 0] }
				if inserts.count > 20000 {
					store.many("INSERT INTO refs (file_id, line, name, qualified) VALUES (?, ?, ?, ?)", inserts)
					inserts = []
				}
			}
			for (group, new) in added {
				for (id, path) in grouped[group] ?? [] {
					guard let data = FileManager.default.contents(atPath: root + "/" + path) else { continue }
					let hash = digest(data)
					let hit = Cache.get(store, hash, path)
					let parsed = hit ?? Parse.run(path, data)
					if hit == nil { cached.append((hash, path, parsed)) }
					let symbols = fileSymbols(store, id)
					inserts += scan(store, id, path, parsed.language, parsed.view, after, new, symbols)
					if inserts.count > 20000 {
						store.many("INSERT INTO refs (file_id, line, name, qualified) VALUES (?, ?, ?, ?)", inserts)
						inserts = []
					}
				}
			}
			store.many("INSERT INTO refs (file_id, line, name, qualified) VALUES (?, ?, ?, ?)", inserts)
			Cache.put(store, cached)
			Cache.prune(store)
			if summary.added + summary.changed + summary.removed > 0 || full {
				resolveRefs(store, project)
			}
			let marker = store.rows("SELECT coalesce(max(id), 0) FROM task_changes WHERE project_id = ?", [project]).first?.int(0) ?? 0
			let previous = store.rows("SELECT task_changes FROM index_runs WHERE project_id = ? ORDER BY id DESC LIMIT 1", [project]).first?.int(0)
			if summary.added + summary.changed + summary.removed > 0 || full || previous != marker || store.rows("SELECT count(*) FROM symbol_uses WHERE project_id = ?", [project]).first?.int(0) == 0 {
				let counting = Date()
				tally(store, project)
				summary.counted = Date().timeIntervalSince(counting)
			}
			summary.files = present.count
			summary.symbols = store.rows("SELECT count(*) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ?", [project]).first?.int(0) ?? 0
			summary.imports = store.rows("SELECT count(*) FROM imports i JOIN files f ON f.id = i.file_id WHERE f.project_id = ?", [project]).first?.int(0) ?? 0
			summary.refs = store.rows("SELECT count(*) FROM refs r JOIN files f ON f.id = r.file_id WHERE f.project_id = ?", [project]).first?.int(0) ?? 0
			summary.seconds = Date().timeIntervalSince(started)
			let sha = Base.run("/usr/bin/git", ["-C", root, "rev-parse", "HEAD"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
			let run = store.rows("INSERT INTO index_runs (project_id, commit_sha, started_at, seconds, files, added, changed, removed, symbols, imports, refs, task_changes) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id", [project, sha, stamp, summary.seconds, summary.files, summary.added, summary.changed, summary.removed, summary.symbols, summary.imports, summary.refs, marker]).first?.int(0) ?? 0
			store.many("INSERT INTO index_run_files (run_id, path, change) VALUES (?, ?, ?)", moved.map { [run] + $0 })
			if summary.counted >= 0 {
				store.exec("INSERT INTO index_run_uses (run_id, path, refs_in, used_by, importers) SELECT ?, f.path, u.refs_in, u.used_by, u.importers FROM file_uses u JOIN files f ON f.id = u.file_id WHERE u.project_id = ? AND (u.refs_in > 0 OR u.importers > 0)", [run, project])
			}
		}
		return summary
	}

	static func report(_ summary: Summary) -> String {
		"index: \(summary.files) files (\(summary.added) added, \(summary.changed) changed, \(summary.removed) removed), \(summary.symbols) symbols, \(summary.imports) imports, \(summary.refs) references in \(String(format: "%.2f", summary.seconds))s" + (summary.counted < 0 ? "" : ", usage counted in \(String(format: "%.2f", summary.counted))s")
	}

	static func off(_ top: String) -> String {
		"index: the index is off for \(top), nothing is written; slybar project on index turns it on"
	}

	static func run(_ args: [String]) -> Int32 {
		let here = FileManager.default.currentDirectoryPath
		let top = root(here)
		switch args.first ?? "" {
		case "", "--full":
			guard Consent.allows(top, "index") else { return Base.fail(off(top), 3) }
			guard let summary = refresh(top, full: args.first == "--full") else { return Base.fail("index: cannot open \(database)", 1) }
			Base.say(report(summary))
			if let store = open(), let project = Index.project(store, top) {
				let done = Memory.link(top, store, project)
				if done.records > 0 { Base.say(Memory.linking(done)) }
				let head = Base.run("/usr/bin/git", ["-C", top, "rev-parse", "--verify", "--quiet", "HEAD"])
				let sha = head.out.trimmingCharacters(in: .whitespacesAndNewlines)
				if head.code == 0 { _ = History.run(store, project, top, [sha]) }
			}
			return 0
		case "all": return all(Array(args.dropFirst()))
		case "files": return files(Array(args.dropFirst()), top, here)
		case "history":
			guard Consent.allows(top, "index") else { return Base.fail(off(top), 3) }
			return History.history(Array(args.dropFirst()), top)
		case "repeats":
			guard Consent.allows(top, "index") else { return Base.fail(off(top), 3) }
			return Trail.repeats(Array(args.dropFirst()), top)
		case "checkout": return History.checkout(Array(args.dropFirst()), top)
		case "revisions": return History.revisions(Array(args.dropFirst()), top)
		case "at": return History.at(Array(args.dropFirst()), top)
		case "log": return History.log(Array(args.dropFirst()), top)
		case "find": return find(Array(args.dropFirst()), top)
		case "deps": return deps(Array(args.dropFirst()), top, here)
		case "uses": return uses(Array(args.dropFirst()), top, here)
		case "tests": return tests(Array(args.dropFirst()), top, here)
		case "stat": return status(top)
		case "toc": return Docs.toc(Array(args.dropFirst()), here)
		case "generated": return Docs.generated(Array(args.dropFirst()), top, here)
		case "manifest": return Manifest.run(Array(args.dropFirst()), here)
		case "baseline": return Docs.baseline(top)
		case "drift": return Docs.drift(Array(args.dropFirst()), top)
		default: return Base.fail(usage, 2)
		}
	}

	static func opened(_ root: String) -> (store: Store, project: Int)? {
		guard let store = open(), let project = Index.project(store, root) else {
			_ = Base.fail("index: no index of \(root) in \(database), run slybar index", 1)
			return nil
		}
		return (store, project)
	}

	static func enclosing(_ store: Store, _ file: Int, _ line: Int) -> String {
		let row = store.rows("SELECT name, container FROM symbols WHERE file_id = ? AND line <= ? AND end_line >= ? AND kind IN ('function','method','type','const','variable','component') ORDER BY end_line - line LIMIT 1", [file, line, line]).first
		guard let row else { return "" }
		return (row.has(1) ? row.text(1) + "." : "") + row.text(0)
	}

	static func find(_ args: [String], _ root: String) -> Int32 {
		var words = args
		var limit = 200
		if let at = words.firstIndex(of: "--limit"), at + 1 < words.count {
			limit = Int(words[at + 1]) ?? limit
			words.removeSubrange(at...at + 1)
		}
		guard let query = words.first, let (store, project) = opened(root) else { return words.isEmpty ? Base.fail(usage, 2) : 1 }
		let parts = query.replacingOccurrences(of: "::", with: ".").components(separatedBy: ".")
		let name = parts.last ?? query
		let container = parts.count > 1 ? parts[parts.count - 2] : nil
		let defs = store.rows("SELECT s.id, s.kind, s.name, s.container, f.path, s.line, s.end_line, s.exported, s.signature FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.name = ? AND (CAST(? AS text) IS NULL OR s.container = ? OR f.path LIKE '%' || ? || '%') ORDER BY f.path, s.line", [project, name, container, container, container])
		Base.say("definitions \(defs.count)")
		var number: [Int: Int] = [:]
		for (at, row) in defs.enumerated() {
			number[row.int(0)] = at + 1
			Base.say("  \(at + 1)\t\(row.text(1))\t\(row.has(3) ? row.text(3) + "." : "")\(row.text(2))\t\(row.text(4)):\(row.int(5))-\(row.int(6))\t\(row.int(7) == 1 ? "exported" : "private")\t\(row.text(8))")
		}
		let ids = defs.map { String($0.int(0)) }.joined(separator: ",")
		let scope = container == nil ? "" : " AND (r.symbol_id IS NULL OR r.symbol_id IN (\(ids.isEmpty ? "0" : ids)))"
		let refs = store.rows("SELECT r.file_id, f.path, r.line, r.symbol_id, r.qualified FROM refs r JOIN files f ON f.id = r.file_id WHERE f.project_id = ? AND r.name = ?\(scope) ORDER BY f.path, r.line", [project, name])
		Base.say("references \(refs.count)")
		for row in refs.prefix(limit) {
			let target = row.has(3) ? number[row.int(3)].map { "->\($0)" } ?? "->other" : "->?"
			let within = enclosing(store, row.int(0), row.int(2))
			Base.say("  \(row.text(1)):\(row.int(2))\t\(within.isEmpty ? "" : "in " + within)\t\(target)\(row.int(4) == 1 ? "\tqualified" : "")")
		}
		if refs.count > limit {
			Base.say("  \(refs.count - limit) more, --limit \(refs.count) shows all")
		}
		return defs.isEmpty && refs.isEmpty ? 1 : 0
	}

	static func deps(_ args: [String], _ root: String, _ here: String) -> Int32 {
		guard let given = args.first, let (store, project) = opened(root) else { return args.isEmpty ? Base.fail(usage, 2) : 1 }
		if given == "--outside" {
			let declared = store.rows("SELECT d.name, d.version, f.path, d.line, coalesce(u.files, 0), coalesce(u.imports, 0), coalesce(u.uses, 0) FROM dependencies d JOIN files f ON f.id = d.file_id LEFT JOIN dependency_uses u ON u.dependency_id = d.id WHERE f.project_id = ? ORDER BY u.files DESC, u.uses DESC, d.name", [project])
			Base.say("dependencies \(declared.count)")
			for row in declared {
				Base.say("  \(row.text(0))\t\(row.text(1))\t\(row.text(2)):\(row.int(3))\timported by \(row.int(4)) files, \(row.int(5)) imports, \(row.int(6)) uses")
			}
			let loose = store.rows("SELECT i.to_module, count(DISTINCT i.file_id), count(*), sum(i.uses) FROM imports i JOIN files f ON f.id = i.file_id WHERE f.project_id = ? AND i.to_module IS NOT NULL AND i.dependency_id IS NULL GROUP BY i.to_module ORDER BY 2 DESC, 1", [project])
			Base.say("outside modules no manifest declares \(loose.count)")
			for row in loose {
				Base.say("  \(row.text(0))\timported by \(row.int(1)) files, \(row.int(2)) imports, \(row.int(3)) uses")
			}
			return 0
		}
		let absolute = given.hasPrefix("/") ? given : here + "/" + given
		var path = Resolver.normal(absolute.hasPrefix(root + "/") ? String(absolute.dropFirst(root.count + 1)) : given) ?? given
		if store.rows("SELECT id FROM files WHERE project_id = ? AND path = ?", [project, path]).isEmpty { path = given }
		guard let file = store.rows("SELECT id, language FROM files WHERE project_id = ? AND path = ?", [project, path]).first else { return Base.fail("index: \(given) is not indexed", 1) }
		let language = file.text(1)
		let imports = store.rows("SELECT i.line, i.raw, t.path, i.to_dir, i.to_module FROM imports i LEFT JOIN files t ON t.id = i.to_file_id WHERE i.file_id = ? ORDER BY i.line", [file.int(0)])
		Base.say("imports \(imports.count)")
		for row in imports {
			let target = row.has(2) ? row.text(2) : row.has(3) ? row.text(3) + "/" : "module " + row.text(4)
			Base.say("  \(path):\(row.int(0))\t\(target)")
		}
		var ancestors: [String] = []
		var at = dir(path)
		while true {
			ancestors.append(at)
			if at == "." { break }
			at = dir(at)
		}
		let marks = ancestors.map { _ in "?" }.joined(separator: ",")
		let importers = store.rows("SELECT f.path, i.line, i.to_file_id, i.to_dir, f.language FROM imports i JOIN files f ON f.id = i.file_id WHERE f.project_id = ? AND (i.to_file_id = ? OR i.to_dir IN (\(marks))) ORDER BY f.path, i.line", [project, file.int(0)] + ancestors)
		let kept = importers.filter { row in
			if row.int(2) == file.int(0) { return true }
			let target = row.text(3)
			return language == "go" ? target == dir(path) && row.text(0) != path : language == "swift" && path.hasPrefix(target + "/") && row.text(0) != path
		}
		Base.say("importers \(kept.count)")
		for row in kept {
			Base.say("  \(row.text(0)):\(row.int(1))")
		}
		return 0
	}

	static let testing = try? NSRegularExpression(pattern: "(^|/)(tests?|__tests__|specs?|e2e)/|_test\\.[a-z]+$|\\.(test|spec)\\.[a-z]+$|(^|/)test_[^/]+$|Tests?\\.[a-z]+$", options: [.caseInsensitive])

	static func tests(_ args: [String], _ root: String, _ here: String) -> Int32 {
		let (named, rest) = Memory.options(args)
		guard let (store, project) = opened(root) else { return 1 }
		var changed = rest.map { given -> String in
			let absolute = given.hasPrefix("/") ? given : here + "/" + given
			return Resolver.normal(absolute.hasPrefix(root + "/") ? String(absolute.dropFirst(root.count + 1)) : given) ?? given
		}
		if changed.isEmpty {
			let edited = Base.run("/usr/bin/git", ["-C", root, "diff", "--name-only", "HEAD"]).out
			let added = Base.run("/usr/bin/git", ["-C", root, "ls-files", "--others", "--exclude-standard"]).out
			changed = (edited + "\n" + added).split(separator: "\n").map(String.init)
		}
		var paths: [Int: String] = [:]
		var ids: [String: Int] = [:]
		for row in store.rows("SELECT id, path FROM files WHERE project_id = ?", [project]) {
			paths[row.int(0)] = row.text(1)
			ids[row.text(1)] = row.int(0)
		}
		var users: [Int: [Int]] = [:]
		for row in store.rows("SELECT from_id, to_id FROM file_links WHERE project_id = ?", [project]) {
			users[row.int(1), default: []].append(row.int(0))
		}
		var reached: [Int: (hops: Int, through: Int)] = [:]
		var front = changed.compactMap { ids[$0] }
		front.forEach { reached[$0] = (0, $0) }
		var hops = 0
		while !front.isEmpty {
			hops += 1
			var next: [Int] = []
			for file in front {
				for user in users[file] ?? [] where reached[user] == nil {
					reached[user] = (hops, file)
					next.append(user)
				}
			}
			front = next
		}
		let found = reached.compactMap { id, way -> (path: String, hops: Int, through: String)? in
			guard let path = paths[id], testing?.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) != nil else { return nil }
			return (path, way.hops, paths[way.through] ?? "")
		}.sorted { ($0.hops, $0.path) < ($1.hops, $1.path) }
		if named["json"] != nil {
			Base.say(Base.text(["changed": changed, "tests": found.map { ["path": $0.path, "hops": $0.hops, "through": $0.through] as Json }] as Json))
			return 0
		}
		Base.say("tests: \(found.count) test files reach \(changed.count) changed files")
		for test in found {
			Base.say(test.hops == 0 ? "\(test.path)\tchanged" : "\(test.path)\t\(test.hops) hops, through \(test.through)")
		}
		return 0
	}

	static func uses(_ args: [String], _ root: String, _ here: String) -> Int32 {
		var words = args
		var limit = 20
		if let at = words.firstIndex(of: "--limit"), at + 1 < words.count {
			limit = Int(words[at + 1]) ?? limit
			words.removeSubrange(at...at + 1)
		}
		guard let (store, project) = opened(root) else { return 1 }
		func list(_ title: String, _ rows: [Row], _ line: (Row) -> String) {
			guard !rows.isEmpty else { return }
			Base.say(title)
			for row in rows { Base.say("  " + line(row)) }
		}
		func plural(_ count: Int, _ word: String) -> String {
			"\(count) \(word)\(count == 1 ? "" : "s")"
		}
		func owners(_ found: (total: Int, bus: Int, people: [Row])) {
			list("owners \(found.people.count), bus factor \(found.bus), \(plural(found.total, "commit"))", Array(found.people.prefix(limit))) { "\($0.text(0))\t\($0.int(1)) of \(found.total) commits (\($0.int(1) * 100 / max(found.total, 1))%)\tlast \($0.text(2))" }
		}
		let symbolLine: (Row) -> String = { "\($0.text(0))\t\($0.has(1) ? $0.text(1) + "." : "")\($0.text(2))\t\($0.text(3)):\($0.int(4))\trefs \($0.int(5)) from \(plural($0.int(6), "file")) in \(plural($0.int(7), "caller")), \($0.int(8)) outside, calls \($0.int(9)), \(plural($0.int(10), "task"))\($0.int(11) == 1 ? ", unused" : "")" }
		let symbolColumns = "s.kind, s.container, s.name, f.path, s.line, u.refs, u.files, u.callers, u.outside, u.calls, u.tasks, u.unused"
		func tasks(_ rows: [Row]) {
			list("tasks", rows) { "#\($0.int(0)) \($0.text(1))" }
		}
		func rulings(_ rows: [Row]) {
			list("rulings \(rows.count)", Array(rows.prefix(limit))) { "\($0.text(0))\t\($0.text(1))\tQ \($0.text(2))" }
		}
		let ruled = "SELECT (CASE WHEN r.project_id IS NULL THEN 'g' ELSE 'p' END) || r.n, string_agg(x.v, ','), r.q FROM (SELECT DISTINCT l.source_id AS id, l.target_kind || ' ' || l.target AS v FROM links l WHERE l.project_id = \(project) AND l.source_kind = 'record' AND %@) x JOIN memory_records r ON r.id = x.id WHERE r.replaced_by IS NULL GROUP BY r.id ORDER BY r.t DESC"
		guard let given = words.first else {
			list("most used symbols", store.rows("SELECT \(symbolColumns) FROM symbol_uses u JOIN symbols s ON s.id = u.symbol_id JOIN files f ON f.id = s.file_id WHERE u.project_id = ? ORDER BY u.files DESC, u.refs DESC LIMIT ?", [project, limit]), symbolLine)
			list("most used files", store.rows("SELECT f.path, u.used_by, u.refs_in, u.importers, u.tasks FROM file_uses u JOIN files f ON f.id = u.file_id WHERE u.project_id = ? ORDER BY u.used_by + u.importers DESC, u.refs_in DESC LIMIT ?", [project, limit])) { "\($0.text(0))\tused by \(plural($0.int(1), "file")), \($0.int(2)) refs in, imported by \($0.int(3)), \(plural($0.int(4), "task"))" }
			list("most used folders", store.rows("SELECT dir, used_by, refs_in, uses, files, tasks FROM dir_uses WHERE project_id = ? AND depth <= 3 ORDER BY used_by DESC, refs_in DESC LIMIT ?", [project, limit])) { "\($0.text(0))\tused by \(plural($0.int(1), "file")) outside (\($0.int(2)) refs), uses \(plural($0.int(3), "file")) outside, \(plural($0.int(4), "file")), \(plural($0.int(5), "task"))" }
			let unused = store.rows("SELECT count(*) FROM symbol_uses WHERE project_id = ? AND unused = true", [project]).first?.int(0) ?? 0
			list("unused exports \(unused)", store.rows("SELECT \(symbolColumns) FROM symbol_uses u JOIN symbols s ON s.id = u.symbol_id JOIN files f ON f.id = s.file_id WHERE u.project_id = ? AND u.unused = true ORDER BY f.path, s.line LIMIT ?", [project, limit]), symbolLine)
			list("changed together", store.rows("SELECT a.path, b.path, p.tasks, p.commits FROM file_pairs p JOIN files a ON a.id = p.a_id JOIN files b ON b.id = p.b_id WHERE p.project_id = ? ORDER BY p.commits DESC, p.tasks DESC LIMIT ?", [project, limit])) { "\($0.text(0))\t\($0.text(1))\t\(plural($0.int(2), "task")), \(plural($0.int(3), "commit"))" }
			list("most worked files", store.rows("SELECT f.path, u.tasks, u.commits FROM file_uses u JOIN files f ON f.id = u.file_id WHERE u.project_id = ? AND u.tasks > 0 ORDER BY u.tasks DESC, u.commits DESC LIMIT ?", [project, limit])) { "\($0.text(0))\t\(plural($0.int(1), "task")), \(plural($0.int(2), "commit"))" }
			list("most used dependencies", store.rows("SELECT d.name, d.version, f.path, u.files, u.uses FROM dependency_uses u JOIN dependencies d ON d.id = u.dependency_id JOIN files f ON f.id = d.file_id WHERE u.project_id = ? ORDER BY u.files DESC, u.uses DESC LIMIT ?", [project, limit])) { "\($0.text(0))\t\($0.text(1))\t\($0.text(2))\timported by \(plural($0.int(3), "file")), \(plural($0.int(4), "use"))" }
			list("most shared values", store.rows("SELECT kind, value, places, files FROM literal_uses WHERE project_id = ? AND files >= 2 ORDER BY files DESC, places DESC LIMIT ?", [project, limit])) { "\($0.text(0))\t\($0.text(1))\t\(plural($0.int(2), "place")) in \(plural($0.int(3), "file"))" }
			return 0
		}
		let absolute = given.hasPrefix("/") ? given : here + "/" + given
		let local = Resolver.normal(absolute.hasPrefix(root + "/") ? String(absolute.dropFirst(root.count + 1)) : given) ?? given
		for path in [local, given] {
			if let file = store.rows("SELECT f.id, u.importers, u.imports, u.refs_in, u.used_by, u.refs_out, u.uses, u.unused, u.tasks, u.commits FROM files f JOIN file_uses u ON u.file_id = f.id WHERE f.project_id = ? AND f.path = ?", [project, path]).first {
				let id = file.int(0)
				Base.say("file \(path): imported by \(plural(file.int(1), "file")), \(plural(file.int(2), "import")), \(file.int(3)) refs in from \(plural(file.int(4), "file")), \(file.int(5)) refs out to \(plural(file.int(6), "file")), \(file.int(7)) unused exports, \(plural(file.int(8), "task")), \(plural(file.int(9), "commit"))")
				list("used by", store.rows("SELECT f.path, l.refs, l.imports FROM file_links l JOIN files f ON f.id = l.from_id WHERE l.project_id = ? AND l.to_id = ? ORDER BY l.refs DESC, f.path LIMIT ?", [project, id, limit])) { "\($0.text(0))\t\($0.int(1)) refs\($0.int(2) > 0 ? ", imports" : "")" }
				list("uses", store.rows("SELECT f.path, l.refs, l.imports FROM file_links l JOIN files f ON f.id = l.to_id WHERE l.project_id = ? AND l.from_id = ? ORDER BY l.refs DESC, f.path LIMIT ?", [project, id, limit])) { "\($0.text(0))\t\($0.int(1)) refs\($0.int(2) > 0 ? ", imports" : "")" }
				list("symbols", store.rows("SELECT \(symbolColumns) FROM symbols s JOIN files f ON f.id = s.file_id JOIN symbol_uses u ON u.symbol_id = s.id WHERE u.project_id = ? AND s.file_id = ? AND s.kind IN (\(named)) ORDER BY u.refs DESC, s.line LIMIT ?", [project, id, limit]), symbolLine)
				list("changes with", store.rows("SELECT f.path, p.tasks, p.commits FROM file_pairs p JOIN files f ON f.id = CASE WHEN p.a_id = ?1 THEN p.b_id ELSE p.a_id END WHERE p.project_id = ?3 AND (p.a_id = ?1 OR p.b_id = ?1) ORDER BY p.commits DESC, p.tasks DESC LIMIT ?2", [id, limit, project])) { "\($0.text(0))\t\(plural($0.int(1), "task")), \(plural($0.int(2), "commit"))" }
				list("dependencies", store.rows("SELECT d.name, d.version, m.path, i.uses, coalesce(u.files, 0), coalesce(u.uses, 0) FROM imports i JOIN dependencies d ON d.id = i.dependency_id JOIN files m ON m.id = d.file_id LEFT JOIN dependency_uses u ON u.project_id = ? AND u.dependency_id = d.id WHERE i.file_id = ? ORDER BY i.uses DESC LIMIT ?", [project, id, limit])) { "\($0.text(0))\t\($0.text(1))\t\($0.text(2))\t\(plural($0.int(3), "use")) here, imported by \(plural($0.int(4), "file")), \(plural($0.int(5), "use"))" }
				list("shared values", store.rows("SELECT l.kind, l.value, (SELECT string_agg(CAST(x.line AS text), ',' ORDER BY x.line) FROM (SELECT DISTINCT m.line FROM literals m WHERE m.file_id = l.file_id AND m.kind = l.kind AND m.value = l.value) x), u.places, u.files FROM literals l JOIN literal_uses u ON u.project_id = ? AND u.kind = l.kind AND u.value = l.value WHERE l.file_id = ? AND u.files >= 2 GROUP BY l.kind, l.value, l.file_id, u.places, u.files ORDER BY u.files DESC LIMIT ?", [project, id, limit])) { "\($0.text(0))\t\($0.text(1))\tat \($0.text(2))\t\(plural($0.int(3), "place")) in \(plural($0.int(4), "file"))" }
				owners(Owners.commits(root, path, follow: true))
				tasks(store.rows("SELECT DISTINCT t.id, t.slug FROM task_changes c JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id WHERE c.project_id = ? AND c.path = ? ORDER BY t.id DESC LIMIT ?", [project, path, limit]))
				rulings(store.rows(ruled.replacingOccurrences(of: "%@", with: "l.path = ?"), [path]))
				return 0
			}
			if let dir = store.rows("SELECT files, symbols, used_by, refs_in, uses, refs_out, importers, unused, tasks FROM dir_uses WHERE project_id = ? AND dir = ?", [project, path]).first {
				Base.say("folder \(path): \(plural(dir.int(0), "file")), \(plural(dir.int(1), "symbol")), used by \(plural(dir.int(2), "file")) outside (\(dir.int(3)) refs), uses \(plural(dir.int(4), "file")) outside (\(dir.int(5)) refs), imported by \(plural(dir.int(6), "file")), \(dir.int(7)) unused exports, \(plural(dir.int(8), "task"))")
				let inside = "(%@.dir = ?1 OR %@.dir LIKE ?1 || '/%')"
				let a = inside.replacingOccurrences(of: "%@", with: "a"), b = inside.replacingOccurrences(of: "%@", with: "b")
				list("used by folders", store.rows("SELECT a.dir, sum(l.refs), count(DISTINCT l.from_id) FROM file_links l JOIN files a ON a.id = l.from_id JOIN files b ON b.id = l.to_id WHERE l.project_id = ?3 AND l.refs > 0 AND \(b) AND NOT \(a) GROUP BY a.dir ORDER BY 2 DESC LIMIT ?2", [path, limit, project])) { "\($0.text(0))\t\($0.int(1)) refs from \(plural($0.int(2), "file"))" }
				list("uses folders", store.rows("SELECT b.dir, sum(l.refs), count(DISTINCT l.to_id) FROM file_links l JOIN files a ON a.id = l.from_id JOIN files b ON b.id = l.to_id WHERE l.project_id = ?3 AND l.refs > 0 AND \(a) AND NOT \(b) GROUP BY b.dir ORDER BY 2 DESC LIMIT ?2", [path, limit, project])) { "\($0.text(0))\t\($0.int(1)) refs to \(plural($0.int(2), "file"))" }
				list("most used files", store.rows("SELECT f.path, u.used_by, u.refs_in FROM files f JOIN file_uses u ON u.file_id = f.id WHERE f.project_id = ?3 AND (f.dir = ?1 OR f.dir LIKE ?1 || '/%') ORDER BY u.used_by DESC, u.refs_in DESC LIMIT ?2", [path, limit, project])) { "\($0.text(0))\tused by \(plural($0.int(1), "file")), \($0.int(2)) refs in" }
				list("most used symbols", store.rows("SELECT \(symbolColumns) FROM symbol_uses u JOIN symbols s ON s.id = u.symbol_id JOIN files f ON f.id = s.file_id WHERE u.project_id = ?3 AND (f.dir = ?1 OR f.dir LIKE ?1 || '/%') ORDER BY u.outside DESC, u.refs DESC LIMIT ?2", [path, limit, project]), symbolLine)
				list("unused exports", store.rows("SELECT \(symbolColumns) FROM symbol_uses u JOIN symbols s ON s.id = u.symbol_id JOIN files f ON f.id = s.file_id WHERE u.project_id = ?3 AND u.unused = true AND (f.dir = ?1 OR f.dir LIKE ?1 || '/%') ORDER BY f.path, s.line LIMIT ?2", [path, limit, project]), symbolLine)
				owners(Owners.commits(root, path, follow: false))
				tasks(store.rows("SELECT DISTINCT t.id, t.slug FROM task_changes c JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id WHERE c.project_id = ?3 AND c.path LIKE ?1 || '/%' ORDER BY t.id DESC LIMIT ?2", [path, limit, project]))
				rulings(store.rows(ruled.replacingOccurrences(of: "%@", with: "(l.path = ?1 OR l.path LIKE ?1 || '/%')"), [path]))
				return 0
			}
		}
		let parts = given.replacingOccurrences(of: "::", with: ".").components(separatedBy: ".")
		let name = parts.last ?? given
		let container = parts.count > 1 ? parts[parts.count - 2] : nil
		let defs = store.rows("SELECT \(symbolColumns), s.id FROM symbols s JOIN files f ON f.id = s.file_id JOIN symbol_uses u ON u.symbol_id = s.id WHERE u.project_id = ? AND s.name = ? AND (CAST(? AS text) IS NULL OR s.container = ? OR f.path LIKE '%' || ? || '%') ORDER BY u.refs DESC, f.path, s.line", [project, name, container, container, container])
		if defs.isEmpty, let dep = store.rows("SELECT d.id, d.name, d.version, f.path, d.line, coalesce(u.files, 0), coalesce(u.imports, 0), coalesce(u.uses, 0) FROM dependencies d JOIN files f ON f.id = d.file_id LEFT JOIN dependency_uses u ON u.dependency_id = d.id WHERE f.project_id = ? AND d.name = ? ORDER BY u.files DESC LIMIT 1", [project, given]).first {
			Base.say("dependency \(dep.text(1)) \(dep.text(2)) from \(dep.text(3)):\(dep.int(4)): imported by \(plural(dep.int(5), "file")), \(plural(dep.int(6), "import")), \(plural(dep.int(7), "use"))")
			list("imported in", store.rows("SELECT f.path, i.line, i.raw, i.uses FROM imports i JOIN files f ON f.id = i.file_id JOIN dependencies d ON d.id = i.dependency_id WHERE f.project_id = ? AND d.name = ? ORDER BY i.uses DESC, f.path LIMIT ?", [project, given, limit])) { "\($0.text(0)):\($0.int(1))\t\($0.text(2))\t\(plural($0.int(3), "use"))" }
			return 0
		}
		if defs.isEmpty {
			let places = store.rows("SELECT l.kind, f.path, l.line FROM literals l JOIN files f ON f.id = l.file_id WHERE f.project_id = ? AND l.value = ? ORDER BY f.path, l.line", [project, given])
			guard !places.isEmpty else { return Base.fail("index: \(given) is no symbol, file, folder, dependency or value in the index", 1) }
			Base.say("value \(given): \(places[0].text(0)) in \(plural(places.count, "place")) across \(plural(Set(places.map { $0.text(1) }).count, "file"))")
			list("used in", Array(places.prefix(limit))) { "\($0.text(1)):\($0.int(2))" }
			return 0
		}
		list("definitions \(defs.count)", Array(defs.prefix(limit)), symbolLine)
		let ids = defs.map { String($0.int(12)) }.joined(separator: ",")
		list("used in", store.rows("SELECT f.path, count(*), (SELECT string_agg(CAST(x.line AS text), ',' ORDER BY x.line) FROM (SELECT DISTINCT m.line FROM refs m WHERE m.file_id = f.id AND m.symbol_id IN (\(ids))) x) FROM refs r JOIN files f ON f.id = r.file_id WHERE r.symbol_id IN (\(ids)) GROUP BY f.id, f.path ORDER BY 2 DESC, f.path LIMIT ?", [limit])) { "\($0.text(0))\t\(plural($0.int(1), "ref")) at \($0.text(2))" }
		list("callers", store.rows("SELECT coalesce(c.container || '.', '') || c.name, f.path, c.line, count(*) FROM refs r JOIN symbols c ON c.id = r.caller_id JOIN files f ON f.id = c.file_id WHERE r.symbol_id IN (\(ids)) GROUP BY c.id, f.path ORDER BY 4 DESC LIMIT ?", [limit])) { "\($0.text(0))\t\($0.text(1)):\($0.int(2))\t\(plural($0.int(3), "ref"))" }
		list("calls", store.rows("SELECT coalesce(t.container || '.', '') || t.name, f.path, t.line, count(*) FROM refs r JOIN symbols t ON t.id = r.symbol_id JOIN files f ON f.id = t.file_id WHERE r.caller_id IN (\(ids)) GROUP BY t.id, f.path ORDER BY 4 DESC LIMIT ?", [limit])) { "\($0.text(0))\t\($0.text(1)):\($0.int(2))\t\(plural($0.int(3), "ref"))" }
		tasks(store.rows("SELECT DISTINCT t.id, t.slug FROM task_change_symbols x JOIN task_changes c ON c.id = x.change_id JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id JOIN files f ON f.project_id = c.project_id AND f.path = c.path JOIN symbols s ON s.file_id = f.id AND s.name = x.name WHERE c.project_id = ? AND s.id IN (\(ids)) ORDER BY t.id DESC LIMIT ?", [project, limit]))
		rulings(store.rows(ruled.replacingOccurrences(of: "%@", with: "l.target_kind = 'symbol' AND l.target = ? AND l.path IN (SELECT f.path FROM symbols s JOIN files f ON f.id = s.file_id WHERE s.id IN (\(ids)))"), [name]))
		return 0
	}

	static func status(_ root: String) -> Int32 {
		guard let (store, project) = opened(root) else { return 1 }
		let size = ((try? FileManager.default.attributesOfItem(atPath: database)[.size]) as? NSNumber)?.intValue ?? 0
		Base.say("database: \(database) (\(store.postgres ? "PostgreSQL" : "\(size / 1024) KiB")), schema \(store.version)")
		let totals = store.rows("SELECT (SELECT count(*) FROM files WHERE project_id = ?1), (SELECT count(*) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ?1), (SELECT count(*) FROM imports i JOIN files f ON f.id = i.file_id WHERE f.project_id = ?1), (SELECT count(*) FROM imports i JOIN files f ON f.id = i.file_id WHERE f.project_id = ?1 AND (i.to_file_id IS NOT NULL OR i.to_dir IS NOT NULL)), (SELECT count(*) FROM refs r JOIN files f ON f.id = r.file_id WHERE f.project_id = ?1), (SELECT count(*) FROM refs r JOIN files f ON f.id = r.file_id WHERE f.project_id = ?1 AND r.symbol_id IS NOT NULL)", [project])[0]
		Base.say("files: \(totals.int(0))  symbols: \(totals.int(1))  imports: \(totals.int(2)) (\(totals.int(3)) resolved inside the project)  references: \(totals.int(4)) (\(totals.int(5)) resolved to one definition)")
		for row in store.rows("SELECT f.language, count(*), sum(f.lines), (SELECT count(*) FROM symbols s JOIN files g ON g.id = s.file_id WHERE g.project_id = f.project_id AND g.language = f.language) FROM files f WHERE f.project_id = ? GROUP BY f.language, f.project_id ORDER BY 2 DESC, 1", [project]) {
			Base.say("  \(row.text(0))\t\(row.int(1)) files\t\(row.int(3)) symbols\t\(row.int(2)) lines")
		}
		for row in store.rows("SELECT s.kind, count(*) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? GROUP BY s.kind ORDER BY 2 DESC, 1", [project]) {
			Base.say("  \(row.text(0))\t\(row.int(1))")
		}
		if let last = store.rows("SELECT commit_sha, started_at, seconds, added, changed, removed FROM index_runs WHERE project_id = ? ORDER BY id DESC LIMIT 1", [project]).first {
			Base.say("last run: \(last.text(1)) commit \(String(last.text(0).prefix(9))) \(String(format: "%.2f", last.real(2)))s, \(last.int(3)) added, \(last.int(4)) changed, \(last.int(5)) removed")
		}
		return 0
	}
}

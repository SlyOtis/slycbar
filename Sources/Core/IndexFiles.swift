import Foundation
import Kit
import Store

extension Index {
	// Every project the store knows indexed again, one after another; a root that is gone or has the index off is skipped.
	static func all(_ args: [String]) -> Int32 {
		guard args.allSatisfy({ $0 == "--full" }) else { return Base.fail(usage, 2) }
		guard let store = open() else { return Base.fail("index: cannot open \(database)", 1) }
		let roots = store.rows("SELECT root FROM projects ORDER BY root").map { $0.text(0) }
		var done = 0
		for root in roots {
			let name = (root as NSString).lastPathComponent
			var folder: ObjCBool = false
			guard root.hasPrefix("/"), FileManager.default.fileExists(atPath: root, isDirectory: &folder), folder.boolValue else {
				Base.say("\(name): \(root) is gone, skipped")
				continue
			}
			guard Consent.allows(root, "index") else {
				Base.say("\(name): the index is off, skipped")
				continue
			}
			guard let summary = refresh(root, full: args.contains("--full")) else {
				Base.say("\(name): not indexed, \(database) did not open")
				continue
			}
			Base.say("\(name): files \(summary.files), changed \(summary.added + summary.changed + summary.removed), \(String(format: "%.2f", summary.seconds))s")
			done += 1
		}
		Base.say("index: \(done) of \(roots.count) projects indexed")
		return 0
	}

	// Each file under a folder with its state in the index, from one query of the files table and one stat walk:
	// indexed when its row holds its size, its time and the parse version, stale when it changed since its row,
	// missing when the index reads it and holds no row, ignored when the index does not read it.
	static func states(_ root: String, _ dir: String) -> [(path: String, state: String, at: String)] {
		let fm = FileManager.default
		let base = dir.isEmpty ? root : root + "/" + dir
		var held: [String: (hash: String, size: Int, mtime: Double, at: String)] = [:]
		if let store = open(), let project = project(store, root) {
			for row in store.rows("SELECT path, hash, size, mtime, indexed_at FROM files WHERE project_id = ? AND path <> '.' AND (? = '' OR path = ? OR substr(path, 1, length(?) + 1) = ? || '/')", [project, dir, dir, dir, dir]) {
				held[row.text(0)] = (row.text(1), row.int(2), row.real(3), row.text(4))
			}
		}
		let read = Set(listing(root).filter { dir.isEmpty || $0.hasPrefix(dir + "/") })
		let tag = "." + String(Parse.version)
		var out: [(path: String, state: String, at: String)] = []
		guard let walker = fm.enumerator(atPath: base) else { return [] }
		for case let name as String in walker {
			if skipped.contains((name as NSString).lastPathComponent) {
				walker.skipDescendants()
				continue
			}
			var info = stat()
			guard stat(base + "/" + name, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { continue }
			let path = dir.isEmpty ? name : dir + "/" + name
			let mtime = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
			if let row = held[path] {
				out.append((path, row.hash.hasSuffix(tag) && row.size == Int(info.st_size) && row.mtime == mtime ? "indexed" : "stale", row.at))
			} else {
				out.append((path, read.contains(path) && Int(info.st_size) <= largest ? "missing" : "ignored", ""))
			}
		}
		return out.sorted { $0.path < $1.path }
	}

	static func files(_ args: [String], _ root: String, _ here: String) -> Int32 {
		let (named, rest) = Memory.options(args)
		guard rest.count <= 1 else { return Base.fail(usage, 2) }
		let given = rest.first ?? root
		let full = "/" + (Resolver.normal(given.hasPrefix("/") ? given : here + "/" + given) ?? "")
		guard full == root || full.hasPrefix(root + "/") else { return Base.fail("index: \(given) is outside \(root)", 2) }
		let dir = full == root ? "" : String(full.dropFirst(root.count + 1))
		let found = states(root, dir)
		if named["json"] != nil {
			Base.say(Base.text(found.map { ["path": $0.path, "state": $0.state, "at": $0.at] as Json }))
			return 0
		}
		found.forEach { Base.say("\($0.state)\t\($0.path)") }
		return 0
	}
}

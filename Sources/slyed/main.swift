import AppKit
import UserNotifications
import Charts
import Combine
import Network
import SQLite3
import SwiftTreeSitter
import SwiftUI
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
import UniformTypeIdentifiers
import AVKit
import CoreAudio
import PDFKit
import SceneKit
import WebKit
import WidgetKit
import tray

let cache = (ProcessInfo.processInfo.environment["SLYCBAR_CACHE"] ?? NSHomeDirectory() + "/.cache/slycbar") + "/editor"
let pages = (Bundle.main.resourcePath ?? "") + "/editor"
let database = ProcessInfo.processInfo.environment["SLYCBAR_DB"] ?? NSHomeDirectory() + "/.slycbar/slycbar.db"

let probing = #"""
(function () { if (window.top !== window) return; var arm = (function (root, send, own) {
  var doc = root.ownerDocument
  var ring = doc.createElement('div')
  var armed = false
  var over = null
  function trail(el) {
    var parts = []
    for (var at = el; at && at.nodeType === 1 && at !== root && parts.length < 6; at = at.parentElement) {
      var names = typeof at.className === 'string' ? at.className.trim() : (at.getAttribute('class') || '').trim()
      parts.unshift(at.localName + (at.id ? '#' + at.id : '') + (names ? '.' + names.split(/\s+/).slice(0, 3).join('.') : ''))
    }
    return parts.join(' > ')
  }
  function arm(on) {
    armed = on
    over = null
    ring.style.cssText = 'display:none'
    root.style.cursor = on ? 'crosshair' : ''
    if (on && !ring.parentNode) (doc.body || doc.documentElement).appendChild(ring)
    send({ armed: on })
  }
  root.addEventListener('mousemove', function (event) {
    var el = event.target
    if (!armed || el === over || el === root || el === ring || el.nodeType !== 1 || el.closest('.zoomer')) return
    over = el
    var box = el.getBoundingClientRect()
    ring.style.cssText = 'position:fixed;z-index:2147483647;pointer-events:none;box-sizing:border-box;border:2px solid #ef8221;border-radius:4px;background:rgba(239,130,33,0.14);left:' + box.left + 'px;top:' + box.top + 'px;width:' + box.width + 'px;height:' + box.height + 'px'
  }, true)
  root.addEventListener('click', function (event) {
    if (!armed || event.target.closest('.zoomer')) return
    event.preventDefault()
    event.stopPropagation()
    var el = over || event.target
    var files = []
    doc.querySelectorAll('link[href], script[src], img[src], source[src], iframe[src]').forEach(function (used) {
      var url = used.href || used.src
      if (url && files.indexOf(url) < 0) files.push(url)
    })
    var picked = { trail: trail(el), id: el.id || '', text: (el.textContent || '').trim().replace(/\s+/g, ' ').slice(0, 300), html: el.outerHTML.slice(0, 1200), files: files }
    arm(false)
    send({ picked: picked })
  }, true)
  doc.addEventListener('keydown', function (event) {
    if (event.key === 'Escape' && armed) arm(false)
    if (!own || armed || event.key !== 'c' || event.metaKey || event.ctrlKey || event.altKey) return
    if (event.target.isContentEditable || /^(input|textarea|select)$/.test(event.target.localName)) return
    event.preventDefault()
    arm(true)
  }, true)
  return arm
})(document.documentElement, function (said) { window.webkit.messageHandlers.editor.postMessage(said) }, true) })()
"""#


func tools() -> [String: String] {
	var env = ProcessInfo.processInfo.environment
	let home = NSHomeDirectory()
	env["PATH"] = ["/opt/homebrew/bin", home + "/Library/pnpm", home + "/.cargo/bin", home + "/go/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
	env["S"] = cache + "/servers"
	env["SLYCBAR_FROM"] = "slyed"
	return env
}

func each(_ db: OpaquePointer?, _ sql: String, _ args: [String] = [], _ body: ([String]) -> Void) {
	var statement: OpaquePointer?
	guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
	defer { sqlite3_finalize(statement) }
	let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
	for (at, arg) in args.enumerated() {
		sqlite3_bind_text(statement, Int32(at + 1), arg, -1, transient)
	}
	while sqlite3_step(statement) == SQLITE_ROW {
		body((0..<sqlite3_column_count(statement)).map { sqlite3_column_text(statement, $0).map { String(cString: $0) } ?? "" })
	}
}

func taskRows(_ main: String) -> [[String: String]] {
	var db: OpaquePointer?
	guard sqlite3_open_v2(database, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
		sqlite3_close(db)
		return []
	}
	defer { sqlite3_close(db) }
	sqlite3_busy_timeout(db, 2000)
	var known = false
	each(db, "SELECT id FROM projects WHERE root = ?", [main]) { _ in known = true }
	guard known else { return [] }
	var order: [String] = []
	var found: [String: [String: String]] = [:]
	let keys = ["parent", "depends", "relations", "title", "type", "domain", "size", "status", "tree", "session", "review", "blocked_from", "retries", "github", "assignee", "description", "tags", "scope", "repos", "skills", "base", "commits", "created_at", "updated_at", "images"]
	each(db, "SELECT t.id, t.file, " + keys.map { "t." + $0 }.joined(separator: ", ") + " FROM tasks t WHERE t.project_id = (SELECT id FROM projects WHERE root = ?) ORDER BY t.id", [main]) { row in
		order.append(row[0])
		found[row[0]] = ["id": row[0], "path": main + "/.claude/tasks/" + row[1], "asked": "0"].merging(zip(keys, row.dropFirst(2)).map { ($0, $1) }) { _, new in new }
	}
	each(db, "SELECT task_id, count(*) FROM questions WHERE project_id = (SELECT id FROM projects WHERE root = ?) AND task_id IS NOT NULL AND answer IS NULL GROUP BY task_id", [main]) { row in
		found[row[0]]?["asked"] = row[1]
	}
	return order.compactMap { found[$0] }
}

func taskFocus(_ main: String) -> String {
	var db: OpaquePointer?
	guard sqlite3_open_v2(database, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
		sqlite3_close(db)
		return ""
	}
	defer { sqlite3_close(db) }
	sqlite3_busy_timeout(db, 2000)
	var focus = ""
	each(db, "SELECT coalesce(to_value, '') FROM task_board_revisions WHERE project_id = (SELECT id FROM projects WHERE root = ?) AND key = 'focus' ORDER BY id DESC LIMIT 1", [main]) { focus = $0[0] }
	return focus
}

func call(_ path: String, _ args: [String], dir: String? = nil) -> (code: Int32, out: Data) {
	let task = Process()
	let pipe = Pipe()
	task.executableURL = URL(fileURLWithPath: path)
	task.arguments = args
	if let dir {
		task.currentDirectoryURL = URL(fileURLWithPath: dir)
	}
	task.environment = tools()
	task.standardOutput = pipe
	task.standardError = FileHandle.nullDevice
	do {
		try task.run()
	} catch {
		return (127, Data())
	}
	let data = pipe.fileHandleForReading.readDataToEndOfFile()
	task.waitUntilExit()
	return (task.terminationStatus, data)
}

func git(_ dir: String, _ args: [String]) -> (code: Int32, out: Data) {
	call("/usr/bin/git", ["-C", dir] + args)
}

func note(_ file: String, _ line: String) {
	try? FileManager.default.createDirectory(atPath: cache, withIntermediateDirectories: true)
	let path = cache + "/" + file
	if !FileManager.default.fileExists(atPath: path) {
		FileManager.default.createFile(atPath: path, contents: nil)
	}
	guard let handle = FileHandle(forWritingAtPath: path) else { return }
	handle.seekToEndOfFile()
	handle.write(Data((ISO8601DateFormatter().string(from: Date()) + " " + line + "\n").utf8))
	handle.closeFile()
}

struct Entry {
	let name: String
	let languages: [String: String]
	let check: String
	let install: String
	let run: String
	let options: [String: Any]?

	init?(_ json: [String: Any]) {
		guard let name = json["name"] as? String, let languages = json["languages"] as? [String: String], let check = json["check"] as? String, let install = json["install"] as? String, let run = json["run"] as? String else { return nil }
		self.name = name
		self.languages = languages
		self.check = check
		self.install = install
		self.run = run
		options = json["options"] as? [String: Any]
	}
}

final class Server {
	let process = Process()
	let input = Pipe()
	let output = Pipe()
	var next = 1
	var waiting: [Int: (Any?) -> Void] = [:]
	var versions: [String: Int] = [:]
	var ready = false
	var held: [() -> Void] = []
	var diagnosed: (String, [[String: Any]]) -> Void = { _, _ in }
	var tsserver: ([Any]) -> Void = { _ in }

	init?(command: String, root: String, options: [String: Any]?) {
		process.executableURL = URL(fileURLWithPath: "/bin/bash")
		process.arguments = ["-c", command]
		process.environment = tools()
		process.currentDirectoryURL = URL(fileURLWithPath: root)
		process.standardInput = input
		process.standardOutput = output
		process.standardError = FileHandle.nullDevice
		do {
			try process.run()
		} catch {
			return nil
		}
		Thread.detachNewThread { [weak self] in self?.read() }
		let uri = URL(fileURLWithPath: root).absoluteString
		var params: [String: Any] = [
			"processId": ProcessInfo.processInfo.processIdentifier,
			"rootUri": uri,
			"workspaceFolders": [["uri": uri, "name": (root as NSString).lastPathComponent]],
			"capabilities": [
				"textDocument": [
					"synchronization": ["didSave": true],
					"completion": ["completionItem": ["snippetSupport": false, "documentationFormat": ["plaintext", "markdown"]]],
					"hover": ["contentFormat": ["plaintext", "markdown"]],
					"publishDiagnostics": [:] as [String: Any],
				],
				"workspace": ["configuration": true, "workspaceFolders": true],
			],
		]
		if let options {
			params["initializationOptions"] = options
		}
		request("initialize", params) { [weak self] _ in
			guard let self else { return }
			self.notify("initialized", [:])
			self.ready = true
			self.held.forEach { $0() }
			self.held = []
		}
	}

	func write(_ message: [String: Any]) {
		var body = message
		body["jsonrpc"] = "2.0"
		guard process.isRunning, let data = try? JSONSerialization.data(withJSONObject: body) else { return }
		let handle = input.fileHandleForWriting
		try? handle.write(contentsOf: Data("Content-Length: \(data.count)\r\n\r\n".utf8) + data)
	}

	func request(_ method: String, _ params: [String: Any], _ reply: @escaping (Any?) -> Void) {
		let id = next
		next += 1
		waiting[id] = reply
		write(["id": id, "method": method, "params": params])
	}

	func notify(_ method: String, _ params: Any) {
		write(["method": method, "params": params])
	}

	func when(_ work: @escaping () -> Void) {
		if ready {
			work()
		} else {
			held.append(work)
		}
	}

	func sync(_ path: String, _ language: String, _ text: String) {
		let uri = URL(fileURLWithPath: path).absoluteString
		if let version = versions[uri] {
			versions[uri] = version + 1
			notify("textDocument/didChange", ["textDocument": ["uri": uri, "version": version + 1], "contentChanges": [["text": text]]])
		} else {
			versions[uri] = 1
			notify("textDocument/didOpen", ["textDocument": ["uri": uri, "languageId": language, "version": 1, "text": text]])
		}
	}

	func take(_ message: [String: Any]) {
		let method = message["method"] as? String
		if let id = message["id"] as? Int, method == nil {
			let reply = waiting.removeValue(forKey: id)
			reply?(message["result"])
			return
		}
		if let id = message["id"], let method {
			let items = ((message["params"] as? [String: Any])?["items"] as? [Any])?.count ?? 0
			write(["id": id, "result": method == "workspace/configuration" ? Array(repeating: NSNull(), count: items) as Any : NSNull()])
			return
		}
		if method == "tsserver/request", let params = message["params"] as? [Any] {
			tsserver(params)
			return
		}
		if method == "textDocument/publishDiagnostics", let params = message["params"] as? [String: Any],
			let uri = params["uri"] as? String, let url = URL(string: uri) {
			diagnosed(url.path, params["diagnostics"] as? [[String: Any]] ?? [])
		}
	}

	func read() {
		let handle = output.fileHandleForReading
		var buffer = Data()
		let mark = Data("Content-Length:".utf8)
		let gap = Data("\r\n\r\n".utf8)
		while true {
			let chunk = handle.availableData
			if chunk.isEmpty {
				return
			}
			buffer.append(chunk)
			while let start = buffer.range(of: mark), let end = buffer.range(of: gap, in: start.lowerBound..<buffer.endIndex) {
				let head = String(decoding: buffer[start.lowerBound..<end.lowerBound], as: UTF8.self)
				let first = head.split(separator: "\r\n").first ?? ""
				guard let length = Int(first.dropFirst(15).trimmingCharacters(in: .whitespaces)) else {
					buffer.removeSubrange(buffer.startIndex..<end.upperBound)
					continue
				}
				guard buffer.endIndex - end.upperBound >= length else { break }
				let body = buffer[end.upperBound..<end.upperBound + length]
				buffer = Data(buffer[(end.upperBound + length)...])
				if let message = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
					DispatchQueue.main.async { self.take(message) }
				}
			}
		}
	}
}

final class Servers {
	let entries: [Entry]
	var live: [String: Server] = [:]
	var waiting: [String: [(Server?) -> Void]] = [:]
	var failed: Set<String> = []
	var status: (String) -> Void = { _ in }
	var diagnosed: (String, [[String: Any]]) -> Void = { _, _ in }
	var text: (String) -> String = { _ in "" }

	init() {
		let data = FileManager.default.contents(atPath: pages + "/servers.json") ?? Data("[]".utf8)
		let own = (FileManager.default.contents(atPath: NSHomeDirectory() + "/.slycbar/servers.json").flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]] ?? []).compactMap(Entry.init)
		entries = own + ((try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []).compactMap(Entry.init).filter { entry in !own.contains { $0.name == entry.name } }
	}

	func tsserver(_ params: [Any], _ root: String, _ asker: Server?) {
		guard let call = params.first as? [Any], call.count == 3 else { return }
		let file = (call[2] as? [String: Any])?["file"] as? String
		with(root + "/index.ts", root) { server, _ in
			guard let server else {
				asker?.notify("tsserver/response", [[call[0], NSNull()]])
				return
			}
			server.when {
				if let file, file.hasSuffix(".vue") {
					server.sync(file, "vue", self.text(file))
				}
				server.request("workspace/executeCommand", ["command": "typescript.tsserverRequest", "arguments": [call[1], call[2], ["isAsync": true, "lowPriority": true]]]) { result in
					asker?.notify("tsserver/response", [[call[0], (result as? [String: Any])?["body"] ?? NSNull()]])
				}
			}
		}
	}

	func entry(_ path: String) -> (Entry, String)? {
		let name = (path as NSString).lastPathComponent.lowercased()
		let ext = (name as NSString).pathExtension
		for entry in entries {
			if let language = entry.languages[ext] ?? entry.languages[name] {
				return (entry, language)
			}
		}
		return nil
	}

	func bash(_ command: String, _ done: @escaping (Bool) -> Void) {
		DispatchQueue.global().async {
			let code = call("/bin/bash", ["-c", command]).code
			DispatchQueue.main.async { done(code == 0) }
		}
	}

	func start(_ entry: Entry, _ root: String, _ key: String) {
		let server = Server(command: entry.run, root: root, options: entry.options)
		server?.diagnosed = { [weak self] path, list in self?.diagnosed(path, list) }
		server?.tsserver = { [weak self, weak server] params in self?.tsserver(params, root, server) }
		live[key] = server
		status(server == nil ? entry.name + " did not start" : entry.name)
		if server == nil {
			failed.insert(key)
		}
		waiting.removeValue(forKey: key)?.forEach { $0(server) }
	}

	func with(_ path: String, _ root: String, _ then: @escaping (Server?, String) -> Void) {
		guard let (entry, language) = entry(path) else {
			status("")
			then(nil, "")
			return
		}
		let key = entry.name + " " + root
		if let server = live[key], server.process.isRunning {
			status(entry.name)
			then(server, language)
			return
		}
		if failed.contains(key) {
			then(nil, language)
			return
		}
		let first = waiting[key] == nil
		waiting[key, default: []].append { then($0, language) }
		guard first else { return }
		bash(entry.check) { found in
			if found {
				self.start(entry, root, key)
				return
			}
			self.status("installing " + entry.name + "…")
			note("servers.log", "install " + entry.name)
			self.bash(entry.install) { ok in
				note("servers.log", (ok ? "installed " : "install failed ") + entry.name)
				if ok {
					self.start(entry, root, key)
				} else {
					self.failed.insert(key)
					self.status(entry.name + " did not install")
					self.waiting.removeValue(forKey: key)?.forEach { $0(nil) }
				}
			}
		}
	}
}

final class Index {
	var db: OpaquePointer?
	var filled: [String: Int] = [:]
	var scanning: Set<String> = []
	let queue = DispatchQueue(label: "no.slytech.slyed.index", qos: .userInitiated)
	let fleeting = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
	static let sources: Set<String> = ["swift", "go", "rs", "ts", "tsx", "mts", "js", "jsx", "mjs", "cjs", "vue", "svelte", "py", "rb", "java", "kt", "c", "h", "cpp", "hpp", "m", "mm", "cs", "php", "lua", "zig", "dart", "ex", "exs", "scala", "sh", "tengo"]
	static let loose: Set<String> = ["const", "let", "var", "val"]
	static let declared = try? NSRegularExpression(pattern: "^([ \\t]*)(?:(?:export|default|public|private|internal|fileprivate|open|static|final|async|pub|override|abstract|declare|unsafe|extern|inline|virtual|mutating|nonisolated)[ \\t]+)*(func|function|fn|def|class|struct|enum|protocol|interface|type|trait|extension|impl|module|const|let|var|val)[ \\t]+(?:\\([^)\\n]*\\)[ \\t]*)?([A-Za-z_$][\\w$]*)", options: [.anchorsMatchLines])

	init() {
		queue.async {
			try? FileManager.default.createDirectory(atPath: cache, withIntermediateDirectories: true)
			guard sqlite3_open(cache + "/index.sqlite", &self.db) == SQLITE_OK else {
				self.db = nil
				return
			}
			["PRAGMA journal_mode = WAL", "PRAGMA synchronous = NORMAL", "PRAGMA temp_store = MEMORY", "PRAGMA mmap_size = 268435456",
				"CREATE TABLE IF NOT EXISTS files (id INTEGER PRIMARY KEY, root TEXT NOT NULL, path TEXT NOT NULL, name TEXT NOT NULL, stamp REAL NOT NULL DEFAULT 0)",
				"CREATE UNIQUE INDEX IF NOT EXISTS files_path ON files (root, path)",
				"CREATE VIRTUAL TABLE IF NOT EXISTS names USING fts5(path, tokenize = 'trigram')",
				"CREATE TABLE IF NOT EXISTS symbols (id INTEGER PRIMARY KEY, file INTEGER NOT NULL, name TEXT NOT NULL, kind TEXT NOT NULL, line INTEGER NOT NULL)",
				"CREATE INDEX IF NOT EXISTS symbols_file ON symbols (file)",
				"CREATE VIRTUAL TABLE IF NOT EXISTS marks USING fts5(name, tokenize = 'trigram')"].forEach { self.ask($0) }
		}
	}

	func bind(_ statement: OpaquePointer?, _ args: [Any]) {
		for (at, arg) in args.enumerated() {
			if let number = arg as? Int {
				sqlite3_bind_int64(statement, Int32(at + 1), Int64(number))
			} else if let number = arg as? Double {
				sqlite3_bind_double(statement, Int32(at + 1), number)
			} else {
				sqlite3_bind_text(statement, Int32(at + 1), arg as? String ?? "", -1, fleeting)
			}
		}
	}

	@discardableResult
	func ask(_ sql: String, _ args: [Any] = []) -> [[String]] {
		var statement: OpaquePointer?
		guard db != nil, sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
		defer { sqlite3_finalize(statement) }
		bind(statement, args)
		var found: [[String]] = []
		let wide = sqlite3_column_count(statement)
		while sqlite3_step(statement) == SQLITE_ROW {
			found.append((0..<wide).map { sqlite3_column_text(statement, $0).map { String(cString: $0) } ?? "" })
		}
		return found
	}

	func each(_ sql: String, _ sets: [[Any]]) {
		var statement: OpaquePointer?
		guard db != nil, sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
		for args in sets {
			bind(statement, args)
			sqlite3_step(statement)
			sqlite3_reset(statement)
		}
		sqlite3_finalize(statement)
	}

	func put(_ root: String, _ paths: [String]) {
		queue.sync {
			var hasher = Hasher()
			hasher.combine(paths)
			let sum = hasher.finalize()
			guard db != nil, filled[root] != sum else { return }
			let had = Set(ask("SELECT path FROM files WHERE root = ?", [root]).map { $0[0] })
			let kept = Set(paths)
			let gone = had.subtracting(kept).map { [root, $0] as [Any] }
			ask("BEGIN")
			let owned = "(SELECT id FROM files WHERE root = ? AND path = ?)"
			each("DELETE FROM marks WHERE rowid IN (SELECT id FROM symbols WHERE file IN " + owned + ")", gone)
			each("DELETE FROM symbols WHERE file IN " + owned, gone)
			each("DELETE FROM names WHERE rowid IN " + owned, gone)
			each("DELETE FROM files WHERE root = ? AND path = ?", gone)
			var file: OpaquePointer?
			var name: OpaquePointer?
			if sqlite3_prepare_v2(db, "INSERT INTO files (root, path, name) VALUES (?, ?, ?)", -1, &file, nil) == SQLITE_OK,
				sqlite3_prepare_v2(db, "INSERT INTO names (rowid, path) VALUES (?, ?)", -1, &name, nil) == SQLITE_OK {
				for path in paths where !had.contains(path) {
					bind(file, [root, path, (path as NSString).lastPathComponent])
					sqlite3_step(file)
					sqlite3_reset(file)
					bind(name, [Int(sqlite3_last_insert_rowid(db)), path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : path])
					sqlite3_step(name)
					sqlite3_reset(name)
				}
			}
			sqlite3_finalize(file)
			sqlite3_finalize(name)
			ask("COMMIT")
			filled[root] = sum
		}
		scan(root)
	}

	static func symbols(_ text: String) -> [(String, String, Int)] {
		guard let declared else { return [] }
		let whole = text as NSString
		var found: [(String, String, Int)] = []
		var line = 1
		var at = 0
		for match in declared.matches(in: text, range: NSRange(location: 0, length: whole.length)) {
			var seek = NSRange(location: at, length: match.range.location - at)
			while seek.length > 0 {
				let hit = whole.range(of: "\n", options: .literal, range: seek)
				guard hit.location != NSNotFound else { break }
				line += 1
				seek = NSRange(location: hit.location + 1, length: match.range.location - hit.location - 1)
			}
			at = match.range.location
			let kind = whole.substring(with: match.range(at: 2))
			if loose.contains(kind), match.range(at: 1).length > 0 { continue }
			found.append((whole.substring(with: match.range(at: 3)), kind, line))
			if found.count >= 400 { break }
		}
		return found
	}

	func keep(_ batch: [(Int, Double, [(String, String, Int)])]) {
		guard db != nil, !batch.isEmpty else { return }
		ask("BEGIN")
		each("DELETE FROM marks WHERE rowid IN (SELECT id FROM symbols WHERE file = ?)", batch.map { [$0.0] })
		each("DELETE FROM symbols WHERE file = ?", batch.map { [$0.0] })
		var symbol: OpaquePointer?
		var mark: OpaquePointer?
		if sqlite3_prepare_v2(db, "INSERT INTO symbols (file, name, kind, line) VALUES (?, ?, ?, ?)", -1, &symbol, nil) == SQLITE_OK,
			sqlite3_prepare_v2(db, "INSERT INTO marks (rowid, name) VALUES (?, ?)", -1, &mark, nil) == SQLITE_OK {
			for (file, _, symbols) in batch {
				for (name, kind, line) in symbols {
					bind(symbol, [file, name, kind, line])
					sqlite3_step(symbol)
					sqlite3_reset(symbol)
					bind(mark, [Int(sqlite3_last_insert_rowid(db)), name])
					sqlite3_step(mark)
					sqlite3_reset(mark)
				}
			}
		}
		sqlite3_finalize(symbol)
		sqlite3_finalize(mark)
		each("UPDATE files SET stamp = ? WHERE id = ?", batch.map { [$0.1, $0.0] })
		ask("COMMIT")
	}

	func scan(_ root: String) {
		queue.async {
			guard self.db != nil, !self.scanning.contains(root) else { return }
			self.scanning.insert(root)
			let known = self.ask("SELECT id, path, stamp FROM files WHERE root = ?", [root])
			DispatchQueue.global(qos: .utility).async {
				let fm = FileManager.default
				var batch: [(Int, Double, [(String, String, Int)])] = []
				for row in known where Index.sources.contains((row[1] as NSString).pathExtension.lowercased()) {
					guard let id = Int(row[0]), let facts = try? fm.attributesOfItem(atPath: row[1]), let changed = facts[.modificationDate] as? Date, (facts[.size] as? NSNumber)?.intValue ?? 0 < 512000 else { continue }
					let stamp = changed.timeIntervalSince1970
					guard abs(stamp - (Double(row[2]) ?? 0)) > 0.01, let data = fm.contents(atPath: row[1]) else { continue }
					batch.append((id, stamp, Index.symbols(String(decoding: data, as: UTF8.self))))
					if batch.count >= 200 {
						let held = batch
						batch = []
						self.queue.async { self.keep(held) }
					}
				}
				let held = batch
				self.queue.async {
					self.keep(held)
					self.scanning.remove(root)
				}
			}
		}
	}

	func get(_ root: String, _ text: String, _ limit: Int) -> [String] {
		queue.sync {
			let q = text.lowercased()
			guard !q.isEmpty else {
				return ask("SELECT path FROM files WHERE root = ? ORDER BY path LIMIT ?", [root, limit]).map { $0[0] }
			}
			var found: [String] = []
			if q.count > 2 {
				found = ask("SELECT f.path FROM names JOIN files f ON f.id = names.rowid WHERE names MATCH ? AND f.root = ? LIMIT 400", ["\"" + q.replacingOccurrences(of: "\"", with: "\"\"") + "\"", root]).map { $0[0] }
			}
			if found.count < limit {
				let held = Set(found)
				let apart = "%" + q.map { "%_\\".contains($0) ? "\\" + String($0) : String($0) }.joined(separator: "%") + "%"
				found += ask("SELECT path FROM files WHERE root = ? AND substr(path, ?) LIKE ? ESCAPE '\\' LIMIT 400", [root, root.count + 2, apart]).map { $0[0] }.filter { !held.contains($0) }
			}
			var ranked: [(Int, String)] = []
			for path in found {
				let name = (path as NSString).lastPathComponent.lowercased()
				if let hit = name.range(of: q) {
					ranked.append((name.distance(from: name.startIndex, to: hit.lowerBound) * 10 + name.count, path))
				} else {
					ranked.append((10000 + path.count, path))
				}
			}
			ranked.sort { $0.0 < $1.0 }
			var best = ranked.prefix(limit).map { $0.1 }
			if best.count < limit, q.count > 3 {
				let letters = Array(q.filter { $0 != "\"" })
				let grams = Set((0..<max(0, letters.count - 2)).map { String(letters[$0..<$0 + 3]) })
				let near = ask("SELECT f.path FROM names JOIN files f ON f.id = names.rowid WHERE names MATCH ? AND f.root = ? ORDER BY bm25(names) LIMIT ?", [grams.sorted().map { "\"" + $0 + "\"" }.joined(separator: " OR "), root, limit * 2]).map { $0[0] }
				best += near.filter { !best.contains($0) }.prefix(limit - best.count)
			}
			return best
		}
	}

	func getSymbols(_ root: String, _ text: String, _ limit: Int) -> [[String]] {
		queue.sync {
			let q = text.lowercased()
			guard q.count > 2 else { return [] }
			let found = ask("SELECT s.name, s.kind, f.path, s.line FROM marks JOIN symbols s ON s.id = marks.rowid JOIN files f ON f.id = s.file WHERE marks MATCH ? AND f.root = ? LIMIT 300", ["\"" + q.replacingOccurrences(of: "\"", with: "\"\"") + "\"", root])
			return Array(found.map { row -> (Int, [String]) in
				let name = row[0].lowercased()
				return (name == q ? 0 : name.hasPrefix(q) ? name.count : 1000 + name.count, row)
			}.sorted { $0.0 < $1.0 }.prefix(limit).map { $0.1 })
		}
	}
}

struct Hit: Identifiable {
	let id: String
	let section: String
	let icon: String
	let title: String
	let detail: String
	let hint: String
	let run: () -> Void
}

struct Agent: Identifiable, Equatable {
	let id: Int
	let name: String
	let dir: String
	let status: String
	let files: [String]
	let acts: [String: String]
	let socket: String
	let last: String
	let questions: [String]
	let sid: String
	let logs: [String]

	var state: String {
		status == "busy" ? "working" : questions.isEmpty && status == "idle" ? "idle" : "blocked"
	}

	var why: String {
		if status == "busy" { return "the session reports busy" }
		if !questions.isEmpty { return questions.map { $0.components(separatedBy: "\t")[0] }.joined(separator: ", ") + " has no answer" }
		return "the session reports " + status
	}

	var color: Color {
		state == "working" ? Color(red: 0.95, green: 0.65, blue: 0.42) : state == "idle" ? Color.white.opacity(0.4) : Color(red: 0.92, green: 0.74, blue: 0.33)
	}
}

struct Scan {
	var read = 0
	var last = ""
	var open: [(String, String)] = []
	var touched: [(String, String)] = []
}

struct Waiting: Identifiable, Equatable {
	let id: String
	let title: String
	let pending: Int
	let agent: String
	let repo: String
}

struct Card: Identifiable, Equatable {
	let id: String
	let repo: String
	let number: String
	let title: String
	let kind: String
	let domain: String
	let status: String
	let tree: String
	let session: String
	let updated: Date
	let questions: Int
}

struct Feed: Identifiable, Equatable {
	let id: String
	let group: String
	let name: String
	let detail: String
	let model: String
	let busy: Bool
	let lines: [String]
	let questions: [String]
	let trees: Set<String>
	let files: [String]
	let tools: [String: Int]
}

enum Pling {
	static let engine = AVAudioEngine()
	static let player = AVAudioPlayerNode()
	static let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
	static let notes: [String: [Double]] = ["draft": [392], "open": [440], "doing": [523.25], "staged": [587.33], "review": [659.25, 783.99], "testing": [698.46], "blocked": [440, 349.23], "done": [523.25, 659.25, 783.99], "question": [659.25, 880], "waiting": [587.33, 739.99]]

	static var meeting: Bool {
		var device = AudioDeviceID(0)
		var size = UInt32(MemoryLayout<AudioDeviceID>.size)
		var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
		guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return false }
		var running = UInt32(0)
		size = UInt32(MemoryLayout<UInt32>.size)
		address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
		return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr && running != 0
	}

	static func play(_ name: String) {
		guard !meeting, let notes = notes[name] else { return }
		let rate = format.sampleRate
		let step = Int(rate * 0.11)
		let tail = Int(rate * 0.5)
		let count = step * (notes.count - 1) + tail
		guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), let samples = buffer.floatChannelData?[0] else { return }
		buffer.frameLength = AVAudioFrameCount(count)
		for at in 0..<count { samples[at] = 0 }
		for (n, pitch) in notes.enumerated() {
			for at in 0..<tail {
				let time = Double(at) / rate
				let wave = sin(2 * .pi * pitch * time) + 0.25 * sin(4 * .pi * pitch * time)
				samples[n * step + at] += Float(0.09 * min(1, time / 0.012) * exp(-time * 9) * wave)
			}
		}
		if player.engine == nil {
			engine.attach(player)
			engine.connect(player, to: engine.mainMixerNode, format: format)
		}
		if !engine.isRunning {
			try? engine.start()
		}
		player.scheduleBuffer(buffer)
		player.play()
	}
}

struct Move: Identifiable, Equatable {
	let id: String
	let card: String
	let number: String
	let title: String
	let domain: String
	let from: String
	let to: String
	let at: Date
}

final class Live: ObservableObject {
	@Published var cards: [Card] = []
	@Published var feeds: [Feed] = []
	@Published var focus: [String: String] = [:]
	@Published var repos: [String] = []
	@Published var trees: [String: String] = [:]
	@Published var commits: [Commit] = []
	@Published var moves: [Move] = []
}

final class Pulse: ObservableObject {
	@Published var draft = ""
	@Published var stats: [String] = []
	@Published var cursor = ""
	@Published var zoom = 0.95
	@Published var mark = ""
	@Published var focus = 0
}

struct Node: Identifiable {
	let path: String
	let depth: Int
	let dir: Bool
	var id: String { path }
}

final class Model: ObservableObject {
	@Published var root = "" {
		didSet {
			laid = nil
			if !stepping, oldValue != root, !oldValue.isEmpty {
				turned(oldValue)
			}
		}
	}
	var stepping = false
	var turned: (String) -> Void = { _ in }
	var back: () -> Void = {}
	var forward: () -> Void = {}
	@Published var hidden: Set<String> = []
	@Published var earlier = false
	@Published var later = false

	func label(_ path: String) -> String {
		path == NSHomeDirectory() ? "~" : path == "/" ? "/" : (path as NSString).lastPathComponent
	}
	@Published var roots: [String] = UserDefaults.standard.stringArray(forKey: "roots") ?? []

	@Published var icons: [String: NSImage] = [:]
	var sought: Set<String> = []

	func icon(_ folder: String) -> NSImage? {
		if let known = icons[folder] {
			return known
		}
		guard !sought.contains(folder) else { return nil }
		sought.insert(folder)
		DispatchQueue.global().async {
			let fm = FileManager.default
			let skip: Set<String> = ["node_modules", "target", "Pods", "vendor", "DerivedData"]
			var level = [folder]
			var found: String?
			var seen = 0
			for _ in 0..<5 where found == nil && !level.isEmpty {
				var next: [String] = []
				for dir in level where found == nil {
					for name in ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted() {
						seen += 1
						let path = dir + "/" + name
						if name == ".favicon" || name == "favicon.svg" {
							found = path
							break
						}
						var isDir: ObjCBool = false
						if !name.hasPrefix("."), !skip.contains(name), fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
							next.append(path)
						}
					}
					if seen > 20000 { break }
				}
				level = seen > 20000 ? [] : next
			}
			guard let found, let image = NSImage(contentsOfFile: found) else { return }
			DispatchQueue.main.async { self.icons[folder] = image }
		}
		return nil
	}

	func adopt(_ path: String) {
		if !roots.contains(path) {
			roots.append(path)
		}
		root = path
		UserDefaults.standard.set(roots, forKey: "roots")
	}

	func drop(_ path: String) {
		roots.removeAll { $0 == path }
		UserDefaults.standard.set(roots, forKey: "roots")
	}
	@Published var file = ""
	@Published var open: Set<String> = [] {
		didSet { laid = nil }
	}
	@Published var kids: [String: [(String, Bool)]] = [:] {
		didSet { laid = nil }
	}
	var laid: [Node]?
	@Published var dirty: Set<String> = []
	@Published var ignored: [String] = []
	@Published var marks: [String: String] = [:]
	@Published var diff = false
	@Published var sides = false
	@Published var gitOpen = false
	@Published var boardOpen = false
	@Published var seen = false
	@Published var filter: Set<String> = []
	@Published var needle = ""
	@Published var scope = ""
	@Published var graph = false
	@Published var drawing = false
	@Published var whole = false
	@Published var atlas = ""
	@Published var inspected = ""
	@Published var graphAim = ""
	@Published var indexed = 0
	@Published var setOpen = false
	@Published var set: [String: Any] = [:]
	var store: (String, String) -> Void = { _, _ in }
	let live = Live()
	var stream: () -> Void = {}
	@Published var branch = ""
	@Published var tracking = ""
	@Published var state = ""
	@Published var changes: [Change] = []
	@Published var branches: [String] = []
	@Published var commits: [Commit] = []
	@Published var stashes: [String] = []
	@Published var message = ""
	@Published var said = ""
	@Published var failed = false
	@Published var armedGit = ""
	@Published var base = "HEAD"
	var act: ([String]) -> Void = { _ in }
	var compare: (String) -> Void = { _ in }
	var disarmGit: Timer?

	func git(_ args: [String], _ sure: String) {
		if !sure.isEmpty && armedGit != sure {
			armedGit = sure
			disarmGit?.invalidate()
			disarmGit = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in self?.armedGit = "" }
			return
		}
		armedGit = ""
		act(args)
	}

	func commit(_ amend: Bool) {
		if amend {
			git(message.isEmpty ? ["commit", "--amend", "--no-edit"] : ["commit", "--amend", "-m", message], "amend the last commit")
		} else if !message.isEmpty {
			act(["commit", "-m", message])
		}
	}
	var openGit: () -> Void = {}
	var choose: () -> Void = {}
	var changed: () -> Void = {}

	func prompt(_ title: String, _ value: String) -> String? {
		let alert = NSAlert()
		alert.messageText = title
		alert.addButton(withTitle: "OK")
		alert.addButton(withTitle: "Cancel")
		let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
		field.stringValue = value
		alert.accessoryView = field
		alert.window.initialFirstResponder = field
		guard alert.runModal() == .alertFirstButtonReturn else { return nil }
		let name = field.stringValue.trimmingCharacters(in: .whitespaces)
		return name.isEmpty || name.contains("/") ? nil : name
	}

	func enter(_ path: String) {
		roots.removeAll { $0 == root }
		ask(path)
	}

	func make(_ folder: String, _ dir: Bool) {
		guard let name = prompt(dir ? "New folder in " + (folder as NSString).lastPathComponent : "New file in " + (folder as NSString).lastPathComponent, "") else { return }
		let path = folder + "/" + name
		guard !FileManager.default.fileExists(atPath: path) else {
			status = name + " already exists"
			return
		}
		if dir {
			try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
		} else {
			FileManager.default.createFile(atPath: path, contents: nil)
		}
		open.insert(folder)
		changed()
		if !dir {
			ask(path)
		}
	}

	func rename(_ path: String) {
		guard let name = prompt("Rename " + (path as NSString).lastPathComponent, (path as NSString).lastPathComponent) else { return }
		let next = (path as NSString).deletingLastPathComponent + "/" + name
		guard !FileManager.default.fileExists(atPath: next) else {
			status = name + " already exists"
			return
		}
		do {
			try FileManager.default.moveItem(atPath: path, toPath: next)
		} catch {
			status = "not renamed: " + error.localizedDescription
			return
		}
		changed()
		if file == path {
			ask(next)
		}
	}

	func duplicate(_ path: String) {
		let ext = (path as NSString).pathExtension
		let stem = (path as NSString).deletingPathExtension
		var next = stem + " copy" + (ext.isEmpty ? "" : "." + ext)
		var n = 2
		while FileManager.default.fileExists(atPath: next) {
			next = stem + " copy \(n)" + (ext.isEmpty ? "" : "." + ext)
			n += 1
		}
		try? FileManager.default.copyItem(atPath: path, toPath: next)
		changed()
	}

	func trash(_ path: String) {
		do {
			try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
			status = (path as NSString).lastPathComponent + " moved to the Trash"
		} catch {
			status = "not moved: " + error.localizedDescription
		}
		changed()
	}
	var warp: () -> Void = {}
	var impact: () -> Void = {}
	@Published var tracked = false
	@Published var status = "" {
		didSet {
			shown += 1
			let mine = shown
			guard !status.isEmpty else { return }
			DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
				if mine == self.shown {
					self.status = ""
				}
			}
		}
	}
	var shown = 0
	@Published var server = ""
	@Published var preview = false
	@Published var media = ""
	@Published var sheeted = false
	@Published var twinned = false
	@Published var noting = false
	@Published var mode = "both"
	@Published var pane = ""
	var ask: (String) -> Void = { _ in }
	var up: () -> Void = {}
	var flip: () -> Void = {}
	var flipSides: () -> Void = {}
	var show: (String) -> Void = { _ in }
	@Published var side = true
	@Published var width = UserDefaults.standard.double(forKey: "width") == 0 ? 214 : UserDefaults.standard.double(forKey: "width")
	@Published var over = false
	@Published var scale = UserDefaults.standard.double(forKey: "scale") == 0 ? 1.1 : UserDefaults.standard.double(forKey: "scale")
	@Published var zoomed = UserDefaults.standard.double(forKey: "zoom") == 0 ? 1.2 : UserDefaults.standard.double(forKey: "zoom")
	@Published var palette = ""
	@Published var query = "" { didSet { search() } }
	@Published var results: [String] = []
	@Published var hits: [Hit] = []
	@Published var busy = false
	var actions: [Hit] = []
	var count: Int { palette == "search" ? hits.count : results.count }
	@Published var at = 0
	@Published var agents: [Agent] = []
	@Published var meters: [Meter] = []
	@Published var account = ""
	let pulse = Pulse()
	let sight = Sight()
	var format: () -> Void = {}
	@Published var high = UserDefaults.standard.double(forKey: "high")
	var grown = 160.0
	@Published var fitted = 160.0
	var resting = true

	func fit(_ tall: Double) {
		grown = tall
		if resting {
			fitted = tall
		}
	}
	var dragged = 0.0
	var comment: (String) -> Void = { _ in }
	var audit: (Agent) -> Void = { _ in }
	struct Talk {
		let agent: Agent?
		let title: String
		let detail: String
		let file: String
		var lines: [String]
	}

	struct Kit {
		var top = ""
		var file = ""
		var tasks: [(path: String, id: String, title: String, status: String)] = []
		var agents: [String] = []
		var skills: [String] = []
		var memory: [(line: Int, kind: String, asked: String, answer: String)] = []
	}

	@Published var talk: Talk?
	@Published var reply = ""
	@Published var kitOpen = false
	@Published var kit = Kit()
	var converse: (Agent?, String, String, String) -> Void = { _, _, _, _ in }
	@Published var requesting = false
	@Published var request = ""
	@Published var wanted = "feature"
	@Published var layer = "frontend"
	var take: (String, String, String, String) -> Void = { _, _, _, _ in }
	var aim: (String, String) -> Void = { _, _ in }
	@Published var waiting: [Waiting] = []
	@Published var folded = false
	var reopen: (String) -> Void = { _ in }
	var rereview: (String) -> Void = { _ in }
	var judgeAll: (String, String) -> Void = { _, _ in }
	@Published var splits: [String: Double] = [:]
	var openKit: () -> Void = {}
	@Published var memoryOpen = false
	let recall = Recall()
	var openMemory: () -> Void = {}
	@Published var drafted = 0
	let chronicle = Chronicle()
	var openChangelog: () -> Void = {}
	var stepLine: (Bool) -> Void = { _ in }
	var addLine: () -> Void = {}
	var judgeLine: (String) -> Void = { _ in }
	let studio = Studio()
	var openDesign: () -> Void = {}
	var stepDesign: (Bool) -> Void = { _ in }
	var judgeDesign: (String) -> Void = { _ in }
	var urlDesign: () -> Void = {}
	@Published var standing = Standing()
	@Published var worktrees: [Worktree] = []
	var untree: ([String]) -> Void = { _ in }
	var gate: (String, String, String, Bool) -> Void = { _, _, _, _ in }
	var allow: (String, Bool) -> Void = { _, _ in }
	var unrule: (Int) -> Void = { _ in }
	var openProject: () -> Void = {}
	var openWorktrees: () -> Void = {}
	let grove = Grove()
	@Published var layers = false
	let lookout = Lookout()
	@Published var screen = ""
	@Published var unseen: [String: Int] = [:]
	@Published var canvas = ""
	let lectern = Lectern()
	var openScout: () -> Void = {}
	var stepScout: (Bool) -> Void = { _ in }
	var judgeScout: (String) -> Void = { _ in }

	func tell() {
		let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
		guard let agent = talk?.agent, !text.isEmpty else { return }
		reply = ""
		answer(agent, text)
	}

	func board() {
		boardOpen.toggle()
		if boardOpen {
			kitOpen = false
			memoryOpen = false
			screen = ""
			inspected = ""
			stream()
		}
	}

	func seek() {
		scope = "board"
		palette = "search"
		query = needle
	}

	func passes(_ card: Card) -> Bool {
		guard filter.isEmpty || filter.contains(card.domain) else { return false }
		let words = needle.lowercased().split(separator: " ")
		guard !words.isEmpty else { return true }
		let hay = ["#" + card.number, card.title, card.kind, card.domain, card.status, card.tree, card.session, (card.repo as NSString).lastPathComponent].joined(separator: " ").lowercased()
		return words.allSatisfy { hay.contains($0) }
	}

	var repo: String {
		live.repos.first { root == $0 || root.hasPrefix($0 + "/") } ?? live.repos.first ?? ""
	}

	func chat() {
		let on = hidden.contains("chat")
		if on { hidden.remove("chat") } else { hidden.insert("chat") }
		store("chat", on ? "true" : "false")
		stream()
	}

	func lower(_ on: Bool, _ drawn: Bool = false) {
		if hidden.contains("chat") {
			hidden.remove("chat")
			store("chat", "true")
		}
		graph = on
		drawing = drawn
		store("graph", on ? "true" : "false")
		store("drawing", drawn ? "true" : "false")
		stream()
	}

	func chart(_ path: String) {
		guard atlas != path else {
			atlas = ""
			return
		}
		atlas = path
		if !boardOpen {
			board()
		}
		lower(true)
		whole = true
	}

	func indexNow(_ path: String) {
		let dir = (path as NSString).deletingLastPathComponent
		let cli = NSHomeDirectory() + "/.local/bin/slybar"
		status = "indexing " + (projectRoot(path) as NSString).lastPathComponent
		DispatchQueue.global().async {
			let ran = slyed.call(cli, ["index"], dir: dir)
			let said = String(decoding: ran.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			DispatchQueue.main.async {
				self.status = said.isEmpty ? "slybar index failed in " + dir : said
				self.indexed += 1
			}
		}
	}

	func inspect(_ path: String) {
		boardOpen = false
		kitOpen = false
		memoryOpen = false
		screen = ""
		inspected = inspected == path ? "" : path
	}

	func aim(_ root: String, _ relative: String, _ symbol: Int) {
		inspected = ""
		graphAim = root + "\t" + relative + "\t\(symbol)\t\(Date().timeIntervalSince1970)"
		if atlas != root {
			chart(root)
		} else if !boardOpen {
			board()
			lower(true)
			whole = true
		}
	}
	@Published var asking: Agent?
	var answer: (Agent, String) -> Void = { _, _ in }
	@Published var counts: [String: (Int, Int)] = [:]
	var review: (String, String) -> Void = { _, _ in }
	var get: (String, String, Int) -> [String] = { _, _, _ in [] }
	var getSymbols: (String, String, Int) -> [[String]] = { _, _, _ in [] }
	var recent: [String] = []
	var top = ""
	var line: (Int) -> Void = { _ in }
	var done: () -> Void = {}
	var jump: (String, Int?) -> Void = { _, _ in }
	@Published var proposal = ""
	@Published var claude = false
	var decide: (Bool) -> Void = { _ in }
	var asked = 0
	@Published var plan = ""
	@Published var heading = ""
	@Published var steps: [Step] = []
	@Published var step = -1
	@Published var hunks: [Hunk] = []
	@Published var hunk = -1
	@Published var questions: [Question] = []

	var unanswered: [Question] {
		questions.filter { $0.status != "answered" || set["hide.answered"] as? Bool == false }
	}

	func origin(_ asked: Question) -> String {
		guard asked.kind == "session" else { return "#" + asked.task }
		return agents.first { $0.sid == asked.task }?.name ?? "session " + asked.task.prefix(8)
	}
	@Published var question = -1
	var openQuestions: () -> Void = {}
	var respond: (Int, String) -> Void = { _, _ in }
	@Published var region = ""
	@Published var comparing = ""
	@Published var remarks: [Note] = []
	@Published var phase = ""
	@Published var round = 1
	@Published var folder = ""
	@Published var deep = UserDefaults.standard.double(forKey: "deep")
	var depth = 0.0
	var visit: (Int) -> Void = { _ in }
	var judge: (Int, String) -> Void = { _, _ in }
	var walk: (Bool) -> Void = { _ in }
	var resume: () -> Void = {}
	var leave: () -> Void = {}

	@Published var view = "sides"
	var look: (String) -> Void = { _ in }
	var magnify: (Double) -> Void = { _ in }
	var enlarge: (Double) -> Void = { _ in }
	var remark: () -> Void = {}
	var inquire: (String) -> Void = { _ in }
	var unmark: () -> Void = {}

	var decided: Int { hunks.filter { $0.on && $0.status != "pending" }.count + questions.filter { $0.status != "pending" }.count }
	var aimed: Int { hunks.filter { $0.on }.count + questions.count }
	var reviewing: Bool { !plan.isEmpty && hunk >= 0 && hunk < hunks.count }
	var questioning: Bool { !plan.isEmpty && question >= 0 && question < questions.count }

	func follow(_ url: URL) -> OpenURLAction.Result {
		let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
		guard url.scheme == "slyed", let path = items.first(where: { $0.name == "path" })?.value else { return .systemAction }
		jump(path, items.first(where: { $0.name == "line" })?.value.flatMap { Int($0) })
		return .handled
	}

	func trail() -> [String] {
		var list = [root]
		let home = NSHomeDirectory()
		var at = root
		while at.count > 1, at != home {
			at = (at as NSString).deletingLastPathComponent
			list.insert(at, at: 0)
		}
		return list
	}

	func climb(_ path: String) {
		roots.removeAll { $0 == root }
		open.insert(root)
		ask(path)
	}

	func above() -> [String] {
		var list: [String] = []
		var at = root
		while at.count > 1 {
			at = (at as NSString).deletingLastPathComponent
			list.append(at)
		}
		return list
	}

	func hint(_ agent: Agent, _ path: String) -> String {
		agent.name + " " + (agent.acts[path] ?? "") + " " + short(path)
	}

	func short(_ path: String) -> String {
		(path as NSString).abbreviatingWithTildeInPath
	}

	func relative(_ path: String) -> String {
		let base = top.isEmpty ? root : top
		return path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : path
	}

	func search() {
		let q = query.lowercased()
		at = 0
		if palette == "line" || palette == "comment" || palette == "answer" {
			results = []
			return
		}
		if palette == "search", scope == "board" {
			needle = query
			hits = []
			busy = false
			return
		}
		if palette == "search" {
			asked += 1
			let mine = asked
			let base = top.isEmpty ? root : top
			let text = query
			let q = text.lowercased()
			let commands = actions.filter { q.isEmpty || $0.title.lowercased().contains(q) }
			hits = Array(commands.prefix(q.isEmpty ? 12 : 5))
			guard text.count > 1 else {
				busy = false
				return
			}
			busy = true
			let get = self.get
			let getSymbols = self.getSymbols
			let jump = self.jump
			let short = self.short
			DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
				guard mine == self.asked else { return }
				var found: [Hit] = []
				for path in get(base, q, 5) {
					found.append(Hit(id: "file " + path, section: "Files", icon: "doc", title: (path as NSString).lastPathComponent, detail: short((path as NSString).deletingLastPathComponent), hint: "") { jump(path, nil) })
				}
				for row in getSymbols(base, q, 6) where row.count == 4 {
					found.append(Hit(id: "symbol " + row[2] + ":" + row[3] + " " + row[0], section: "Symbols", icon: "curlybraces", title: row[0], detail: (row[2] as NSString).lastPathComponent + ":" + row[3], hint: row[1]) { jump(row[2], Int(row[3])) })
				}
				let out = call("/usr/bin/env", ["rg", "--line-number", "--no-heading", "--color", "never", "--smart-case", "--max-count", "3", "--max-columns", "160", "--max-filesize", "1M", "--fixed-strings", "--", text, base]).out
				for line in String(decoding: out, as: UTF8.self).split(separator: "\n").prefix(8) {
					let parts = line.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
					guard parts.count == 3, let number = Int(parts[1]) else { continue }
					let path = String(parts[0])
					found.append(Hit(id: "text " + line, section: "In files", icon: "text.magnifyingglass", title: parts[2].trimmingCharacters(in: .whitespaces), detail: (path as NSString).lastPathComponent + ":" + parts[1], hint: "") { jump(path, number) })
				}
				if text.count > 2 {
					let mac = String(decoding: call("/usr/bin/mdfind", ["-name", text, "-onlyin", NSHomeDirectory()]).out, as: UTF8.self).split(separator: "\n")
					for line in mac.filter({ !$0.contains("/Library/") && !$0.contains("/node_modules/") && !$0.contains("/.") }).prefix(6) {
						let path = String(line)
						guard !found.contains(where: { $0.id == "file " + path }) else { continue }
						found.append(Hit(id: "mac " + path, section: "On this Mac", icon: "externaldrive", title: (path as NSString).lastPathComponent, detail: short((path as NSString).deletingLastPathComponent), hint: "") { jump(path, nil) })
					}
				}
				DispatchQueue.main.async {
					if mine == self.asked {
						self.hits = Array(commands.prefix(5)) + found
						self.busy = false
					}
				}
			}
			return
		}
		if palette == "files" && (query.hasPrefix("/") || query.hasPrefix("~")) {
			let full = (query as NSString).expandingTildeInPath
			let dir = query.hasSuffix("/") ? full : (full as NSString).deletingLastPathComponent
			let start = query.hasSuffix("/") ? "" : (full as NSString).lastPathComponent.lowercased()
			let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { start.isEmpty || $0.lowercased().hasPrefix(start) }.sorted().prefix(14)
			results = names.map { name in
				let path = (dir as NSString).appendingPathComponent(name)
				var isDir: ObjCBool = false
				FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
				return isDir.boolValue ? path + "/" : path
			}
			return
		}
		if palette != "recent" {
			asked += 1
			let mine = asked
			let get = self.get
			let base = top.isEmpty ? root : top
			DispatchQueue.global(qos: .userInitiated).async {
				let found = get(base, q, 14)
				DispatchQueue.main.async {
					if mine == self.asked, self.palette == "files" {
						self.results = found
					}
				}
			}
			return
		}
		let from = recent
		if q.isEmpty {
			results = Array(from.prefix(14))
			return
		}
		var hits: [(Int, String)] = []
		for path in from {
			let name = (path as NSString).lastPathComponent.lowercased()
			if let found = name.range(of: q) {
				hits.append((name.distance(from: name.startIndex, to: found.lowerBound) * 10 + name.count, path))
				continue
			}
			var rest = Substring(q)
			for ch in path.lowercased() where ch == rest.first {
				rest = rest.dropFirst()
				if rest.isEmpty { break }
			}
			if rest.isEmpty {
				hits.append((10000 + path.count, path))
			}
		}
		hits.sort { $0.0 < $1.0 }
		results = hits.prefix(14).map { $0.1 }
	}

	func close() {
		palette = ""
		scope = ""
		query = ""
		done()
	}

	func pick() {
		if palette == "search" {
			guard scope != "board" else {
				close()
				return
			}
			guard at < hits.count else { return }
			let hit = hits[at]
			close()
			hit.run()
			return
		}
		if palette == "answer" {
			let text = query
			let agent = asking
			close()
			if let agent, !text.trimmingCharacters(in: .whitespaces).isEmpty {
				answer(agent, text)
			}
			return
		}
		if palette == "comment" {
			let text = query
			close()
			if !text.trimmingCharacters(in: .whitespaces).isEmpty {
				comment(text)
			}
			return
		}
		if palette == "line" {
			let number = Int(query.trimmingCharacters(in: .whitespaces))
			close()
			if let number {
				line(number)
			}
			return
		}
		guard at < results.count else { return }
		let parts = results[at].components(separatedBy: "\t")
		if parts[0].hasSuffix("/") {
			ask(String(parts[0].dropLast()))
			query = (parts[0] as NSString).abbreviatingWithTildeInPath + "/"
			return
		}
		close()
		jump(parts[0], parts.count > 1 ? Int(parts[1]) : nil)
	}

	func list(_ dir: String) -> [(String, Bool)] {
		if let known = kids[dir] {
			return known
		}
		let urls = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: [.isDirectoryKey])) ?? []
		var found: [(String, Bool)] = []
		for url in urls where url.lastPathComponent != ".git" && url.lastPathComponent != ".DS_Store" {
			let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
			found.append((url.path, values?.isDirectory ?? false))
		}
		found.sort { (a: (String, Bool), b: (String, Bool)) -> Bool in
			a.1 != b.1 ? a.1 : a.0.localizedStandardCompare(b.0) == .orderedAscending
		}
		DispatchQueue.main.async { self.kids[dir] = found }
		return found
	}

	func nodes() -> [Node] {
		if let laid {
			return laid
		}
		let found = rows(root, 0)
		laid = found
		return found
	}

	func rows(_ dir: String, _ depth: Int) -> [Node] {
		list(dir).flatMap { path, isDir in
			[Node(path: path, depth: depth, dir: isDir)] + (isDir && open.contains(path) ? rows(path, depth + 1) : [])
		}
	}

	func under(_ path: String, _ list: [String]) -> Bool {
		list.contains { path == $0 || path.hasPrefix($0 + "/") }
	}

	func mark(_ path: String, _ dir: Bool) -> String {
		if let own = marks[path] {
			return own
		}
		if let above = marks.first(where: { path.hasPrefix($0.key + "/") && $0.value == "?" }) {
			return above.value
		}
		return dir && marks.keys.contains(where: { $0.hasPrefix(path + "/") }) ? "·" : ""
	}
}

struct Ruling: Identifiable, Equatable {
	let id: Int
	let kind: String
	let target: String
	let systems: [String]
}

struct Worktree: Identifiable, Equatable {
	var id: String { path }
	let repo: String
	let path: String
	let branch: String
	let subject: String
	let primary: String
	let age: String
	let at: Date
	let ahead: Int
	let behind: Int
	let merged: Bool
	let dirty: Int
	let prunable: Bool
	let stale: Bool
	let task: Int
	let status: String

	var state: String {
		prunable ? "prunable" : stale ? "stale" : dirty > 0 ? "dirty" : merged ? "merged" : "work"
	}
}

struct Standing: Equatable {
	static let systems = ["memory", "index", "tasks", "improve", "scout", "guard", "changelog", "design"]
	static let reach: [String: [String]] = ["path": ["index", "memory"], "node": ["index", "memory"], "session": ["memory"], "agent": ["memory"], "task": ["memory", "changelog"], "record": ["memory"], "draft": ["memory"], "image": ["design"], "board": ["design"], "item": ["scout"], "source": ["scout"]]
	var root = ""
	var state = ""
	var off: Set<String> = []
	var rules: [Ruling] = []

	func on(_ system: String) -> Bool {
		state == "on" && !off.contains(system)
	}

	func rule(_ kind: String, _ target: String) -> Ruling? {
		rules.first { $0.kind == kind && ($0.target == target || ["path", "node"].contains(kind) && target.hasPrefix($0.target + "/")) }
	}

	func leaves(_ kind: String, _ target: String, _ system: String) -> Bool {
		rule(kind, target).map { $0.systems.isEmpty || $0.systems.contains(system) } ?? false
	}
}

struct Gate: View {
	@ObservedObject var model: Model
	let kind: String
	let target: String
	let title: String

	var body: some View {
		if !target.isEmpty, !model.standing.root.isEmpty {
			Menu("slycbar · " + title) {
				if model.standing.state != "on" {
					Text(model.standing.state.isEmpty ? "This project waits on the slycbar choice" : "slycbar is off for this project")
				}
				ForEach(Standing.reach[kind] ?? [], id: \.self) { system in
					let out = model.standing.leaves(kind, target, system)
					Button((out ? "Include in " : "Leave out of ") + system + (out ? " (left out now)" : " (included now)") + (model.standing.on(system) ? "" : ", " + system + " is off here")) { model.gate(kind, target, system, out) }
				}
				if let rule = model.standing.rule(kind, target), rule.target != target {
					Text("Left out through " + rule.kind + " " + rule.target)
				}
			}
		}
	}
}

struct Switches: View {
	@ObservedObject var model: Model

	var body: some View {
		Menu("slycbar for This Project") {
			Text(model.standing.state.isEmpty ? "Not set up yet, every part waits on the choice" : model.standing.state == "on" ? "On" : "Off, nothing runs here")
			Button(model.standing.state == "on" ? "Turn slycbar Off Here" : "Turn slycbar On Here") { model.allow("", model.standing.state != "on") }
			Divider()
			ForEach(Standing.systems, id: \.self) { system in
				Button((model.standing.on(system) ? "Exclude " : "Include ") + system + (model.standing.on(system) ? " (on now)" : " (off now)")) { model.allow(system, !model.standing.on(system)) }
			}
			Divider()
			Button("Project Settings…") { model.openProject() }
		}
	}
}

struct Ops: View {
	@ObservedObject var model: Model
	let path: String
	let dir: Bool
	var top = false

	var body: some View {
		let folder = dir ? path : (path as NSString).deletingLastPathComponent
		Button("New File…") { model.make(folder, false) }
		Button("New Folder…") { model.make(folder, true) }
		Divider()
		if top {
			Button("Go to Parent Folder") { model.up() }
			Menu("Go Up To") {
				ForEach(model.above(), id: \.self) { parent in
					Button(model.short(parent)) { model.climb(parent) }
				}
			}
			Button(model.atlas == path ? "Hide Code Graph" : "Code Graph") { model.chart(path) }
			Button(model.screen == "changelog" ? "Close Changelog" : "Changelog") { model.openChangelog() }
			Button(model.screen == "design" ? "Close Designer" : "Designer") { model.openDesign() }
			Button(model.screen == "scout" ? "Close Inspiration" : "Inspiration") { model.openScout() }
			Button(model.screen == "project" ? "Close Project Settings" : "Project Settings") { model.openProject() }
			Button(model.screen == "worktrees" ? "Close Worktrees" : "Worktrees") { model.openWorktrees() }
			Switches(model: model)
			Button("Open Folder…") { model.choose() }
			if model.roots.count > 1 {
				Button("Close This Project") { model.drop(path) }
			}
		} else {
			if dir {
				Button("Go Into This Folder") { model.enter(path) }
				Button("Open as a Project") { model.ask(path) }
			} else {
				Button("Index Now") { model.indexNow(path) }
				Button(model.inspected == path ? "Hide Function Graph" : "Inspect Function Graph") { model.inspect(path) }
				Divider()
			}
			Button("Rename…") { model.rename(path) }
			Button("Duplicate") { model.duplicate(path) }
			Button("Move to Trash") { model.trash(path) }
			Gate(model: model, kind: "path", target: model.relative(path), title: dir ? "this folder" : "this file")
		}
		Divider()
		Button("Copy Path") { copy(path) }
		Button("Copy Relative Path") { copy(model.relative(path)) }
		Button("Copy Name") { copy((path as NSString).lastPathComponent) }
		Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
	}
}

struct More: View {
	@ObservedObject var model: Model
	let path: String
	let dir: Bool
	var top = false

	var body: some View {
		Menu {
			Ops(model: model, path: path, dir: dir, top: top)
		} label: {
			Text("⋮").font(.system(size: 13 * model.scale, weight: .bold)).foregroundStyle(Ink.dim).frame(width: 14 * model.scale, height: 13 * model.scale)
		}
		.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 14 * model.scale, height: 13 * model.scale).fixedSize()
		.tip("File and folder actions")
	}
}

struct Row: View {
	@ObservedObject var model: Model
	let node: Node
	@State private var over = false

	var body: some View {
		let name = (node.path as NSString).lastPathComponent
		let hidden = model.under(node.path, model.ignored)
		let mark = model.mark(node.path, node.dir)
		let tint = mark == "?" ? Color(red: 0.42, green: 0.78, blue: 0.56) : mark.isEmpty ? Color.white.opacity(0.88) : Color(red: 0.92, green: 0.74, blue: 0.33)
		HStack(spacing: 5) {
			Text(node.dir ? (model.open.contains(node.path) ? "▾" : "▸") : "").font(.system(size: 9)).foregroundStyle(Color.white.opacity(0.5)).frame(width: 10)
			Image(systemName: node.dir ? "folder" : "doc").font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.5)).frame(width: 14)
			Text(name).foregroundStyle(tint).italic(hidden).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
			if let count = model.counts[node.path] {
				Counts(added: count.0, removed: count.1)
			}
			if let agent = model.agents.first(where: { $0.files.contains(node.path) }) {
				Badge(text: agent.acts[node.path] ?? "open", color: agent.color, scale: model.scale).tip(agent.name + " " + (agent.acts[node.path] ?? "") + ", " + agent.status)
			}
			if model.dirty.contains(node.path) {
				Circle().fill(Color.white.opacity(0.7)).frame(width: 6, height: 6)
			} else if !mark.isEmpty && mark != "·" {
				Text(mark == "?" ? "U" : mark).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
			}
			More(model: model, path: node.path, dir: node.dir).opacity(over ? 1 : 0).allowsHitTesting(over).padding(.leading, -5)
		}
		.font(.system(size: 12 * model.scale))
		.opacity(hidden ? 0.4 : 1)
		.padding(.leading, 8 + Double(node.depth) * 12)
		.padding(.trailing, 8)
		.padding(.vertical, 3)
		.background(RoundedRectangle(cornerRadius: 8).fill(node.path == model.file ? Ink.hover : over ? Color.white.opacity(0.05) : Color.clear))
		.contentShape(Rectangle())
		.onHover { over = $0 }
		.onTapGesture(count: 2) {
			if node.dir {
				model.enter(node.path)
			}
		}
		.onTapGesture {
			if node.dir {
				if model.open.contains(node.path) {
					model.open.remove(node.path)
				} else {
					model.open.insert(node.path)
				}
			} else {
				model.ask(node.path)
			}
		}
		.tip(hidden ? node.path + " · ignored by git" : node.path)
		.contextMenu {
			Ops(model: model, path: node.path, dir: node.dir)
		}
	}
}

final class Sheet: NSView, NSTextViewDelegate {
	struct Item {
		let section: Int
		let hunk: Int
		let top: CGFloat
		let tall: CGFloat
		let rows: Int
	}

	struct Section {
		let title: String
		let detail: String
		let added: Int
		let removed: Int
		let ids: [Int]
	}

	var hunks: [Hunk] = []
	var paths: [String] = []
	var current = -1
	var view = "sides"
	var split = 0.5
	var resized: (Double) -> Void = { _ in }
	var dents: [Int: Int] = [:]
	var sections: [Section] = []
	var items: [Item] = []
	var spots: [Int: Int] = [:]
	var opened: Set<Int> = []
	var pairs: [Int: [(Int, Int)]] = [:]
	var cuts: [Int: [Int: NSRange]] = [:]
	let inked = NSCache<NSNumber, NSAttributedString>()
	var shift: CGFloat = 0
	var scale = 0.95
	var digits = 5
	var pick: (Int) -> Void = { _ in }
	var fog = false
	var chosen: (hunk: Int, from: Int, to: Int)? {
		didSet { marked() }
	}
	var marked: () -> Void = {}
	var build: (NSMenu) -> Void = { _ in }
	var amend: (Int, Int, Int, String) -> Void = { _, _, _, _ in }
	var editable = false
	var slate: NSTextView?
	var editing: (hunk: Int, from: Int, to: Int)?
	var pressed = -1
	var others: [(hunk: Int, from: Int, to: Int)] = []
	var notes: [Int: [(row: Int, text: String)]] = [:]
	var shown: [Int: [(at: Int, lines: [String])]] = [:]
	var anchor: (Int, Int)?
	var fogging = false
	var font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
	var plain = NSFont.systemFont(ofSize: 11)
	var bold = NSFont.systemFont(ofSize: 11, weight: .semibold)
	var wide: CGFloat = 7
	var tall: CGFloat = 18
	var head: CGFloat = 22
	var band: CGFloat = 30
	var gap: CGFloat = 8
	static let words: Set<String> = ["func", "function", "fn", "def", "class", "struct", "enum", "protocol", "interface", "type", "trait", "extension", "impl", "module", "package", "import", "from", "export", "default", "const", "let", "var", "val", "static", "final", "public", "private", "internal", "return", "if", "else", "for", "while", "do", "switch", "case", "break", "continue", "guard", "defer", "try", "catch", "throw", "throws", "async", "await", "new", "in", "of", "as", "is", "where", "select", "insert", "update", "delete", "create", "table", "go", "chan", "range", "map", "self", "this", "super", "extends", "implements", "override", "use", "pub", "mut", "match", "end", "then", "elif", "lambda", "with", "yield", "and", "or", "not"]
	static let atoms: Set<String> = ["true", "false", "null", "nil", "None", "True", "False", "undefined"]
	static let keyed: Set<String> = ["json", "jsonc", "jsonl", "json5", "yaml", "yml", "toml", "lock", "map"]
	static let hashed: Set<String> = ["sh", "bash", "zsh", "py", "rb", "yaml", "yml", "toml", "conf", "cfg", "ini", "env", "tf", "just", "justfile", ".justfile", "mk"]
	static let recipes: Set<String> = ["just", "justfile", ".justfile"]

	override var isFlipped: Bool { true }
	override var isOpaque: Bool { true }

	static func tone(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
		NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
	}

	func measure() {
		let size = CGFloat(12 * scale)
		let family = "Liga Roboto Mono"
		if !NSFontManager.shared.availableFontFamilies.contains(family) {
			for name in (try? FileManager.default.contentsOfDirectory(atPath: pages + "/fonts")) ?? [] where name.hasPrefix("LigaRobotoMono") && name.hasSuffix(".ttf") {
				CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: pages + "/fonts/" + name) as CFURL, .process, nil)
			}
		}
		font = NSFontManager.shared.availableFontFamilies.contains(family) ? NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: family]), size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular) : .monospacedSystemFont(ofSize: size, weight: .regular)
		plain = .systemFont(ofSize: size * 0.9)
		bold = .systemFont(ofSize: size * 0.9, weight: .semibold)
		wide = ("0" as NSString).size(withAttributes: [.font: font]).width
		tall = (size * 1.5).rounded(.up)
		head = (size * 1.9).rounded(.up)
		band = (size * 2.6).rounded(.up)
		gap = (size * 0.6).rounded(.up)
		inked.removeAllObjects()
	}

	func arrange() {
		let sides = view == "sides"
		items = []
		spots = [:]
		shown = [:]
		let across = enclosingScrollView?.contentSize.width ?? bounds.width
		var top: CGFloat = 0
		for (n, section) in sections.enumerated() {
			items.append(Item(section: n, hunk: -1, top: top, tall: band, rows: 0))
			top += band
			for id in section.ids where id < hunks.count {
				let hunk = hunks[id]
				let rows = hunk.on || opened.contains(id) ? (sides ? hunk.pairs : hunk.rows.count) : 0
				var extra: CGFloat = 0
				if rows > 0, let own = notes[id], !own.isEmpty {
					let matched = sides ? match(id, hunk.rows) : []
					let cols = max(24, Int((across - wide * 10) / (wide * 0.9)))
					let placed = own.map { note in (at: sides ? (matched.firstIndex { $0.0 == note.row || $0.1 == note.row } ?? 0) : note.row, lines: Sheet.fold(note.text, cols)) }.sorted { $0.at < $1.at }
					shown[id] = placed
					extra = placed.reduce(0) { $0 + CGFloat($1.lines.count) * tall + 8 }
				}
				let high = head + CGFloat(rows) * tall + extra
				spots[id] = items.count
				items.append(Item(section: n, hunk: id, top: top, tall: high, rows: rows))
				top += high + gap
			}
			top += gap * 2
		}
		let room = enclosingScrollView?.contentSize ?? .zero
		setFrameSize(NSSize(width: room.width, height: max(room.height, top + room.height * 0.4)))
		place()
		needsDisplay = true
	}

	func proposed(_ id: Int) -> [Int] {
		let rows = hunks[id].rows
		guard view == "sides" else {
			return rows.indices.filter { (rows[$0]["b"] as? Int ?? 0) > 0 }
		}
		return match(id, rows).enumerated().filter { $0.element.1 >= 0 && (rows[$0.element.1]["b"] as? Int ?? 0) > 0 }.map(\.offset)
	}

	func edit(_ id: Int) {
		guard editable, id >= 0, id < hunks.count else { return }
		let rows = hunks[id].rows.filter { ($0["b"] as? Int ?? 0) > 0 }
		guard let from = rows.first?["b"] as? Int, let to = rows.last?["b"] as? Int else { return }
		settle(false)
		let slate = NSTextView()
		slate.delegate = self
		slate.isRichText = false
		slate.allowsUndo = true
		slate.isAutomaticQuoteSubstitutionEnabled = false
		slate.isAutomaticDashSubstitutionEnabled = false
		slate.isAutomaticTextReplacementEnabled = false
		slate.isAutomaticSpellingCorrectionEnabled = false
		slate.isContinuousSpellCheckingEnabled = false
		slate.isVerticallyResizable = false
		slate.textContainerInset = .zero
		slate.textContainer?.lineFragmentPadding = 0
		slate.textContainer?.widthTracksTextView = true
		slate.backgroundColor = Sheet.tone(0x2b2d33)
		slate.insertionPointColor = .white
		let style = NSMutableParagraphStyle()
		style.minimumLineHeight = tall
		style.maximumLineHeight = tall
		slate.defaultParagraphStyle = style
		slate.typingAttributes = [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.92), .paragraphStyle: style]
		slate.string = rows.map { $0["s"] as? String ?? "" }.joined(separator: "\n")
		slate.textStorage?.setAttributes(slate.typingAttributes, range: NSRange(location: 0, length: (slate.string as NSString).length))
		slate.toolTip = "The proposed lines \(from) to \(to) of change " + hunks[id].label + ": ⌘↩ or a click outside writes them into the plan, esc puts them back"
		editing = (id, from, to)
		self.slate = slate
		addSubview(slate)
		place()
		window?.makeFirstResponder(slate)
	}

	func place() {
		guard let editing, let slate else { return }
		let lines = editing.hunk < hunks.count ? proposed(editing.hunk) : []
		guard let at = spots[editing.hunk], items[at].rows > 0, let first = lines.first, let last = lines.last else {
			settle(false)
			return
		}
		let item = items[at]
		let sides = view == "sides"
		let x = (sides ? (bounds.width * split).rounded(.down) : 0) + CGFloat(digits + 1) * wide * (sides ? 1 : 2) + wide * 2
		let y = item.top + head + CGFloat(first) * tall + lift(editing.hunk, first)
		let end = item.top + head + CGFloat(last + 1) * tall + lift(editing.hunk, last)
		slate.frame = NSRect(x: x, y: y, width: max(wide * 10, bounds.width - x), height: end - y)
		if let layout = slate.layoutManager, let container = slate.textContainer {
			layout.ensureLayout(for: container)
			slate.frame.size.height = max(end - y, layout.usedRect(for: container).height + tall)
		}
	}

	func settle(_ keep: Bool) {
		guard let editing, let slate else { return }
		self.editing = nil
		self.slate = nil
		slate.delegate = nil
		if window?.firstResponder === slate {
			window?.makeFirstResponder(nil)
		}
		slate.removeFromSuperview()
		if keep {
			amend(editing.hunk, editing.from, editing.to, slate.string)
		}
	}

	func textDidChange(_ notification: Notification) {
		place()
	}

	func textDidEndEditing(_ notification: Notification) {
		guard let ended = notification.object as? NSTextView, ended === slate else { return }
		DispatchQueue.main.async { [weak self] in
			guard let self, self.slate === ended else { return }
			self.settle(true)
		}
	}

	func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
		guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
		settle(false)
		return true
	}

	func focus(_ id: Int) {
		opened.insert(id)
		current = id
		arrange()
		guard let at = spots[id], let scroll = enclosingScrollView else { return }
		let item = items[at]
		let room = scroll.contentSize.height
		scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, item.tall < room ? item.top - (room - item.tall) / 2 : item.top - band)))
		scroll.reflectScrolledClipView(scroll.contentView)
		needsDisplay = true
	}

	func first(_ edge: CGFloat) -> Int {
		var low = 0
		var high = items.count
		while low < high {
			let mid = (low + high) / 2
			if items[mid].top + items[mid].tall < edge {
				low = mid + 1
			} else {
				high = mid
			}
		}
		return low
	}

	func match(_ id: Int, _ rows: [[String: Any]]) -> [(Int, Int)] {
		if let known = pairs[id] {
			return known
		}
		if pairs.count > 600 {
			pairs = [:]
			cuts = [:]
			dents = [:]
		}
		var dent = Int.max
		var out: [(Int, Int)] = []
		var marks: [Int: NSRange] = [:]
		var minus: [Int] = []
		var plus: [Int] = []
		let flush = {
			for n in 0..<max(minus.count, plus.count) {
				let left = n < minus.count ? minus[n] : -1
				let right = n < plus.count ? plus[n] : -1
				if left >= 0, right >= 0 {
					let a = (rows[left]["s"] as? String ?? "") as NSString
					let b = (rows[right]["s"] as? String ?? "") as NSString
					let short = min(a.length, b.length)
					var lead = 0
					while lead < short, a.character(at: lead) == b.character(at: lead) { lead += 1 }
					var trail = 0
					while trail < short - lead, a.character(at: a.length - 1 - trail) == b.character(at: b.length - 1 - trail) { trail += 1 }
					if Double(lead + trail) >= Double(short) * 0.4 {
						marks[left] = NSRange(location: lead, length: a.length - trail - lead)
						marks[right] = NSRange(location: lead, length: b.length - trail - lead)
					}
				}
				out.append((left, right))
			}
			minus = []
			plus = []
		}
		for (n, row) in rows.enumerated() {
			let mark = row["t"] as? String
			let text = row["s"] as? String ?? ""
			if text.contains(where: { $0 != " " && $0 != "\t" }) {
				dent = min(dent, text.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) })
			}
			if mark == " " {
				flush()
				out.append((n, n))
			} else if mark == "-" {
				minus.append(n)
			} else {
				plus.append(n)
			}
		}
		flush()
		pairs[id] = out
		dents[id] = dent == Int.max ? 0 : dent
		cuts[id] = marks
		return out
	}

	func ink(_ id: Int, _ n: Int, _ row: [String: Any], _ ext: String) -> NSAttributedString {
		let key = NSNumber(value: id << 20 | n)
		if let known = inked.object(forKey: key) {
			return known
		}
		let mark = row["t"] as? String ?? " "
		let text = String((row["s"] as? String ?? "").prefix(4000)).replacingOccurrences(of: "\t", with: "    ")
		let whole = text as NSString
		let out = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: mark == "+" ? Sheet.tone(0xa9d9b1) : mark == "-" ? Sheet.tone(0xf2a3ab) : NSColor.white.withAlphaComponent(0.8)])
		if Prose.exts.contains(ext) {
			Prose.line(whole, NSRange(location: 0, length: whole.length)) { out.addAttribute(.foregroundColor, value: $1, range: $0) }
		} else {
			Sheet.tones(whole, NSRange(location: 0, length: whole.length), ext, false) { out.addAttribute(.foregroundColor, value: $1, range: $0) }
		}
		let size = whole.length
		if let cut = cuts[id]?[n], cut.length > 0, cut.location + cut.length <= size {
			out.addAttribute(.backgroundColor, value: mark == "+" ? Sheet.tone(0x6aab73, 0.38) : Sheet.tone(0xf75464, 0.36), range: cut)
		}
		inked.setObject(out, forKey: key)
		return out
	}

	static let lingo: [String: Set<String>] = {
		let sets: [(String, String)] = [
			("swift", "func class struct enum protocol extension import let var static final public private internal fileprivate open return if else for while repeat switch case default break continue guard defer do try catch throw throws rethrows async await in as is where self Self super init deinit typealias associatedtype some any inout mutating nonisolated override lazy weak unowned actor"),
			("go", "func type struct interface package import const var return if else for range switch case default break continue go defer chan map select fallthrough goto"),
			("js jsx mjs cjs ts tsx mts cts vue svelte", "function class extends implements interface type enum import from export default const let var static public private protected readonly return if else for while do switch case break continue try catch finally throw new async await yield in of as is typeof instanceof this super delete void namespace declare abstract"),
			("py pyi", "def class import from as return if elif else for while break continue try except finally raise with yield lambda pass global nonlocal in is not and or async await assert del self"),
			("rs", "fn struct enum trait impl mod use pub crate self Self super let mut const static return if else for while loop match break continue in as where async await move dyn ref unsafe type"),
			("c h cpp hpp cc m mm java kt kts cs dart scala zig", "class struct enum interface union typedef namespace using import package public private protected static final const void return if else for while do switch case default break continue try catch finally throw throws new delete this super extends implements override virtual inline extern sizeof fun val var when object companion null"),
			("sql", "select from where insert into values update set delete create table alter drop index view join left right inner outer on group by order having limit offset as and or not null is in exists union all distinct primary key foreign references default constraint begin commit function returns language declare end if then else case when"),
			("sh bash zsh fish mk", "if then else elif fi for while do done case esac in function return export local readonly set unset source alias exit break continue"),
			("just justfile .justfile", "set export unexport alias import mod if else assert shell positional-arguments dotenv-load allow-duplicate-recipes fallback"),
		]
		var found: [String: Set<String>] = [:]
		for (kinds, words) in sets {
			let set = Set(words.split(separator: " ").map(String.init))
			kinds.split(separator: " ").forEach { found[String($0)] = set }
		}
		return found
	}()

	@discardableResult
	static func tones(_ whole: NSString, _ range: NSRange, _ ext: String, _ inside: Bool, _ each: (NSRange, NSColor) -> Void) -> Bool {
		var at = range.location
		let size = range.location + range.length
		let known = lingo[ext] ?? words
		var open = inside
		if recipes.contains(ext), at < size {
			var end = at
			while end < size, whole.character(at: end) == 64 { end += 1 }
			let from = end
			while end < size, let scalar = UnicodeScalar(whole.character(at: end)), CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "-" { end += 1 }
			let rest = whole.substring(with: NSRange(location: end, length: size - end))
			if end > from, let colon = rest.firstIndex(of: ":"), !rest[rest.index(after: colon)...].hasPrefix("="), !rest[..<colon].contains("=") {
				each(NSRange(location: from, length: end - from), tone(0x56a8f5))
				at = end
			}
		}
		while at < size {
			if open {
				let close = whole.range(of: "*/", options: .literal, range: NSRange(location: at, length: size - at))
				let end = close.location == NSNotFound ? size : close.location + 2
				each(NSRange(location: at, length: end - at), tone(0x7a7e85))
				open = close.location == NSNotFound
				at = end
				continue
			}
			if recipes.contains(ext), whole.character(at: at) == 123, at + 1 < size, whole.character(at: at + 1) == 123 {
				let close = whole.range(of: "}}", options: .literal, range: NSRange(location: at, length: size - at))
				let end = close.location == NSNotFound ? size : close.location + 2
				each(NSRange(location: at, length: end - at), tone(0x42c3d4))
				at = end
				continue
			}
			let c = whole.character(at: at)
			if c == 47, at + 1 < size, whole.character(at: at + 1) == 42 {
				open = true
			} else if c == 34 || c == 39 || c == 96 {
				var end = at + 1
				while end < size, whole.character(at: end) != c, whole.character(at: end) != 10 {
					end += whole.character(at: end) == 92 ? 2 : 1
				}
				end = min(size, end + 1)
				var next = end
				while next < size, whole.character(at: next) == 32 { next += 1 }
				let key = next < size && whole.character(at: next) == 58 && keyed.contains(ext)
				each(NSRange(location: at, length: end - at), tone(key ? 0x56a8f5 : 0x6aab73))
				at = end
			} else if (c == 47 && at + 1 < size && whole.character(at: at + 1) == 47) || (c == 35 && hashed.contains(ext) && (at == range.location || whole.character(at: at - 1) == 32 || whole.character(at: at - 1) == 10)) || (c == 45 && ext == "sql" && at + 1 < size && whole.character(at: at + 1) == 45) {
				var end = at
				while end < size, whole.character(at: end) != 10 { end += 1 }
				each(NSRange(location: at, length: end - at), tone(0x7a7e85))
				at = end
			} else if c >= 48 && c <= 57 {
				var end = at + 1
				while end < size, let scalar = UnicodeScalar(whole.character(at: end)), CharacterSet.alphanumerics.contains(scalar) || scalar == "." || scalar == "_" { end += 1 }
				each(NSRange(location: at, length: end - at), tone(0x2aacb8))
				at = end
			} else if (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 36 || c == 64 {
				var end = at + 1
				while end < size, let scalar = UnicodeScalar(whole.character(at: end)), CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "$" { end += 1 }
				let word = whole.substring(with: NSRange(location: at, length: end - at))
				if atoms.contains(word) {
					each(NSRange(location: at, length: end - at), tone(0xc77dbb))
				} else if known.contains(word) || (ext == "sql" && known.contains(word.lowercased())) {
					each(NSRange(location: at, length: end - at), tone(0xcf8e6d))
				} else if c == 64 {
					each(NSRange(location: at, length: end - at), tone(0xb3ae60))
				} else if end < size, whole.character(at: end) == 40 {
					each(NSRange(location: at, length: end - at), tone(0x56a8f5))
				} else if c >= 65 && c <= 90 {
					each(NSRange(location: at, length: end - at), tone(0x57c1c8))
				}
				at = end
			} else {
				at += 1
			}
		}
		return open
	}

	func number(_ value: Int, _ x: CGFloat, _ y: CGFloat) {
		guard value > 0 else { return }
		let text = String(value) as NSString
		let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.3)]
		text.draw(at: NSPoint(x: x + CGFloat(digits) * wide - text.size(withAttributes: attributes).width, y: y), withAttributes: attributes)
	}

	func line(_ id: Int, _ n: Int, _ row: [String: Any], _ ext: String, _ left: Bool?, _ x: CGFloat, _ width: CGFloat, _ y: CGFloat) {
		let mark = row["t"] as? String ?? " "
		if mark != " " {
			(mark == "+" ? Sheet.tone(0x6aab73, 0.13) : Sheet.tone(0xf75464, 0.12)).setFill()
			NSRect(x: x, y: y, width: width, height: tall).fill()
		}
		let inset = (tall - font.ascender + font.descender) / 2
		var at = x
		if left != false {
			number(row["a"] as? Int ?? 0, at, y + inset)
			at += CGFloat(digits + 1) * wide
		}
		if left != true {
			number(row["b"] as? Int ?? 0, at, y + inset)
			at += CGFloat(digits + 1) * wide
		}
		(mark as NSString).draw(at: NSPoint(x: at + wide / 2, y: y + inset), withAttributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.4)])
		at += wide * 2
		NSGraphicsContext.saveGraphicsState()
		NSRect(x: at, y: y, width: x + width - at, height: tall).clip()
		if fogging {
			let haze = NSShadow()
			haze.shadowOffset = NSSize(width: -30000, height: 0)
			haze.shadowBlurRadius = 3
			haze.shadowColor = NSColor.white.withAlphaComponent(0.55)
			haze.set()
			ink(id, n, row, ext).draw(at: NSPoint(x: at - shift - CGFloat(dents[id] ?? 0) * wide + 30000, y: y + inset))
		} else {
			ink(id, n, row, ext).draw(at: NSPoint(x: at - shift - CGFloat(dents[id] ?? 0) * wide, y: y + inset))
		}
		NSGraphicsContext.restoreGraphicsState()
	}

	func title(_ section: Section, _ n: Int, _ y: CGFloat) {
		Sheet.tone(0x26282d).setFill()
		NSRect(x: 0, y: y, width: bounds.width, height: band).fill()
		NSColor.white.withAlphaComponent(0.1).setFill()
		NSRect(x: 0, y: y + band - 1, width: bounds.width, height: 1).fill()
		let name = "\(n + 1). " + section.title as NSString
		let inset = (band - bold.ascender + bold.descender) / 2
		name.draw(at: NSPoint(x: wide * 1.5, y: y + inset), withAttributes: [.font: bold, .foregroundColor: NSColor.white.withAlphaComponent(0.92)])
		let after = wide * 3 + name.size(withAttributes: [.font: bold]).width
		let counts = NSMutableAttributedString()
		if section.added > 0 {
			counts.append(NSAttributedString(string: "+\(section.added) ", attributes: [.font: font, .foregroundColor: Sheet.tone(0x6aab73)]))
		}
		if section.removed > 0 {
			counts.append(NSAttributedString(string: "−\(section.removed)", attributes: [.font: font, .foregroundColor: Sheet.tone(0xf75464)]))
		}
		let edge = bounds.width - counts.size().width - wide * 1.5
		counts.draw(at: NSPoint(x: edge, y: y + inset))
		NSGraphicsContext.saveGraphicsState()
		NSRect(x: after, y: y, width: max(0, edge - after - wide), height: band).clip()
		(section.detail as NSString).draw(at: NSPoint(x: after, y: y + inset), withAttributes: [.font: plain, .foregroundColor: NSColor.white.withAlphaComponent(0.5)])
		NSGraphicsContext.restoreGraphicsState()
	}

	func paint(_ item: Item, _ dirty: NSRect) {
		let hunk = hunks[item.hunk]
		let path = hunk.change < paths.count ? paths[hunk.change] : ""
		let ext = (path as NSString).pathExtension.lowercased()
		NSColor.white.withAlphaComponent(0.04).setFill()
		NSRect(x: 0, y: item.top, width: bounds.width, height: head).fill()
		let inset = (head - bold.ascender + bold.descender) / 2
		let label = hunk.label as NSString
		label.draw(at: NSPoint(x: wide * 1.5, y: item.top + inset), withAttributes: [.font: bold, .foregroundColor: NSColor.white.withAlphaComponent(0.9)])
		var said = hunk.status
		if sections[item.section].title != (path as NSString).lastPathComponent {
			said = (path as NSString).lastPathComponent + "  " + said
		}
		if item.rows == 0 {
			said += "  \(hunk.rows.count) lines, collapsed"
		}
		if !hunk.text.isEmpty {
			said += "  “" + hunk.text.replacingOccurrences(of: "\n", with: " ") + "”"
		}
		let tint = hunk.status == "accepted" ? Sheet.tone(0x6aab73) : hunk.status == "rejected" ? Sheet.tone(0xf75464) : NSColor.white.withAlphaComponent(0.5)
		(said as NSString).draw(at: NSPoint(x: wide * 3 + label.size(withAttributes: [.font: bold]).width, y: item.top + inset), withAttributes: [.font: plain, .foregroundColor: tint])
		fogging = fog && item.hunk != current
		if item.rows > 0 {
			let body = item.top + head
			let noted = shown[item.hunk]
			let from = noted != nil ? 0 : max(0, Int(((dirty.minY - body) / tall).rounded(.down)))
			let to = noted != nil ? item.rows : min(item.rows, Int(((dirty.maxY - body) / tall).rounded(.up)))
			let matched = match(item.hunk, hunk.rows)
			if from < to {
				if view == "sides" {
					let half = (bounds.width * split).rounded(.down)
					for n in from..<to where n < matched.count {
						let y = body + CGFloat(n) * tall + lift(item.hunk, n)
						let (left, right) = matched[n]
						if left >= 0 {
							line(item.hunk, left, hunk.rows[left], ext, true, 0, half, y)
						} else {
							NSColor.white.withAlphaComponent(0.025).setFill()
							NSRect(x: 0, y: y, width: half, height: tall).fill()
						}
						if right >= 0 {
							line(item.hunk, right, hunk.rows[right], ext, false, half, bounds.width - half, y)
						} else {
							NSColor.white.withAlphaComponent(0.025).setFill()
							NSRect(x: half, y: y, width: bounds.width - half, height: tall).fill()
						}
					}
					NSColor.white.withAlphaComponent(0.1).setFill()
					NSRect(x: half, y: body + CGFloat(from) * tall, width: 1, height: noted != nil ? item.tall - head : CGFloat(to - from) * tall).fill()
				} else {
					for n in from..<to where n < hunk.rows.count {
						line(item.hunk, n, hunk.rows[n], ext, nil, 0, bounds.width, body + CGFloat(n) * tall + lift(item.hunk, n))
					}
				}
			}
		}
		for extra in shown[item.hunk] ?? [] where item.rows > 0 {
			let y = item.top + head + CGFloat(extra.at + 1) * tall + lift(item.hunk, extra.at)
			let box = NSRect(x: wide * 3, y: y + 2, width: bounds.width - wide * 6, height: CGFloat(extra.lines.count) * tall + 4)
			Sheet.tone(0x2b2d33).setFill()
			NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
			Sheet.tone(0xef8221).setFill()
			NSBezierPath(roundedRect: NSRect(x: box.minX, y: box.minY, width: 3, height: box.height), xRadius: 1.5, yRadius: 1.5).fill()
			for (n, text) in extra.lines.enumerated() {
				(text as NSString).draw(at: NSPoint(x: box.minX + wide * 1.5, y: box.minY + 2 + CGFloat(n) * tall + (tall - plain.ascender + plain.descender) / 2), withAttributes: [.font: plain, .foregroundColor: NSColor.white.withAlphaComponent(text.hasPrefix("→") ? 0.92 : 0.7)])
			}
		}
		for pick in others + (chosen.map { [$0] } ?? []) where pick.hunk == item.hunk && item.rows > 0 {
			let top = item.top + head + CGFloat(pick.from) * tall + lift(item.hunk, pick.from)
			let end = item.top + head + CGFloat(pick.to + 1) * tall + lift(item.hunk, pick.to)
			NSColor(srgbRed: 0.47, green: 0.63, blue: 0.9, alpha: 0.22).setFill()
			NSRect(x: 0, y: top, width: bounds.width, height: end - top).fill(using: .sourceOver)
		}
		if hunk.status != "pending" {
			tint.setFill()
			NSRect(x: 0, y: item.top, width: 3, height: item.tall).fill()
		}
		if item.hunk != current {
			Sheet.tone(0x1e1f22, item.rows == 0 ? 0.5 : 0.35).setFill()
			NSRect(x: 0, y: item.top, width: bounds.width, height: item.tall).fill(using: .sourceOver)
		}
	}

	override func draw(_ dirty: NSRect) {
		Sheet.tone(0x1e1f22).setFill()
		dirty.fill()
		guard !items.isEmpty else { return }
		var at = first(dirty.minY)
		while at < items.count, items[at].top <= dirty.maxY {
			let item = items[at]
			if item.hunk < 0 {
				title(sections[item.section], item.section, item.top)
			} else if item.hunk < hunks.count {
				paint(item, dirty)
			}
			at += 1
		}
		let seen = visibleRect
		let over = items[min(items.count - 1, first(seen.minY + 1))]
		title(sections[over.section], over.section, seen.minY)
	}

	override func scrollWheel(with event: NSEvent) {
		guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else {
			super.scrollWheel(with: event)
			return
		}
		shift = max(0, min(40000, shift - event.scrollingDeltaX * (event.hasPreciseScrollingDeltas ? 1 : wide * 4)))
		needsDisplay = true
	}

	static func fold(_ text: String, _ cols: Int) -> [String] {
		var out: [String] = []
		for part in text.components(separatedBy: "\n") {
			var line = ""
			for word in part.split(separator: " ", omittingEmptySubsequences: false) {
				if !line.isEmpty, line.count + word.count + 1 > cols {
					out.append(line)
					line = String(word)
				} else {
					line += (line.isEmpty ? "" : " ") + word
				}
			}
			out.append(line)
		}
		return out
	}

	func lift(_ id: Int, _ n: Int) -> CGFloat {
		(shown[id] ?? []).reduce(0) { $0 + ($1.at < n ? CGFloat($1.lines.count) * tall + 8 : 0) }
	}

	func row(_ point: NSPoint) -> (Int, Int)? {
		let at = first(point.y)
		guard at < items.count, items[at].hunk >= 0, items[at].rows > 0, point.y >= items[at].top + head else { return nil }
		let item = items[at]
		guard shown[item.hunk] != nil else {
			return (item.hunk, min(item.rows - 1, Int((point.y - item.top - head) / tall)))
		}
		for n in 0..<item.rows {
			let y = item.top + head + CGFloat(n) * tall + lift(item.hunk, n)
			if point.y >= y, point.y < y + tall {
				return (item.hunk, n)
			}
		}
		return nil
	}

	func read(_ pick: (hunk: Int, from: Int, to: Int)) -> (hunk: Int, line: Int, end: Int, text: String)? {
		guard pick.hunk >= 0, pick.hunk < hunks.count else { return nil }
		let rows = hunks[pick.hunk].rows
		let matched = view == "sides" ? match(pick.hunk, rows) : []
		var picked: [Int] = []
		for n in pick.from...max(pick.from, pick.to) where n < (view == "sides" ? matched.count : rows.count) {
			let pair = view == "sides" ? matched[n] : (n, n)
			for at in [pair.0, pair.1] where at >= 0 && !picked.contains(at) {
				picked.append(at)
			}
		}
		picked.sort()
		let numbers = picked.compactMap { rows[$0]["b"] as? Int }.filter { $0 > 0 }
		let olds = picked.compactMap { rows[$0]["a"] as? Int }.filter { $0 > 0 }
		let text = picked.map { (rows[$0]["t"] as? String ?? " ") + (rows[$0]["s"] as? String ?? "") }.joined(separator: "\n")
		return (pick.hunk, numbers.first ?? olds.first ?? 1, numbers.last ?? olds.last ?? 1, text)
	}

	func selections() -> [(hunk: Int, line: Int, end: Int, text: String)] {
		let picks = others + (chosen.map { [$0] } ?? [])
		if picks.isEmpty, current >= 0, current < hunks.count {
			let last = max(0, (view == "sides" ? hunks[current].pairs : hunks[current].rows.count) - 1)
			return read((hunk: current, from: 0, to: last)).map { [$0] } ?? []
		}
		return picks.compactMap { read($0) }
	}

	override func mouseDown(with event: NSEvent) {
		let point = convert(event.locationInWindow, from: nil)
		if view == "sides", abs(point.x - (bounds.width * split).rounded(.down)) < 5 {
			while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
				split = min(0.8, max(0.2, Double(convert(next.locationInWindow, from: nil).x / max(bounds.width, 1))))
				place()
				needsDisplay = true
				if next.type == .leftMouseUp { break }
			}
			resized(split)
			return
		}
		if editing != nil {
			settle(true)
		}
		if event.clickCount == 2, pressed >= 0 {
			let id = pressed
			pressed = -1
			chosen = nil
			anchor = nil
			edit(id)
			return
		}
		pressed = -1
		if editable, let hit = row(point), view != "sides" || point.x > (bounds.width * split).rounded(.down) {
			pressed = hit.0
		}
		let more = event.modifierFlags.contains(.command)
		if more, let chosen {
			others.append(chosen)
		} else if !more {
			others = []
		}
		if let hit = row(point) {
			anchor = hit
			chosen = (hit.0, hit.1, hit.1)
			needsDisplay = true
			return
		}
		anchor = nil
		let at = first(point.y)
		guard at < items.count, items[at].hunk >= 0, point.y >= items[at].top else {
			chosen = nil
			needsDisplay = true
			return
		}
		if more, items[at].rows > 0 {
			chosen = (items[at].hunk, 0, items[at].rows - 1)
			needsDisplay = true
			return
		}
		chosen = nil
		needsDisplay = true
		pick(items[at].hunk)
	}

	override func menu(for event: NSEvent) -> NSMenu? {
		if chosen == nil, others.isEmpty, let hit = row(convert(event.locationInWindow, from: nil)) {
			chosen = (hit.0, hit.1, hit.1)
			needsDisplay = true
		}
		let menu = NSMenu()
		build(menu)
		return menu
	}

	override func mouseDragged(with event: NSEvent) {
		guard let anchor, let hit = row(convert(event.locationInWindow, from: nil)), hit.0 == anchor.0 else { return }
		chosen = (anchor.0, min(anchor.1, hit.1), max(anchor.1, hit.1))
		needsDisplay = true
	}

	override func mouseUp(with event: NSEvent) {
		guard let anchor else { return }
		self.anchor = nil
		if anchor.0 != current, others.isEmpty {
			let kept = chosen
			pick(anchor.0)
			chosen = kept
			needsDisplay = true
		}
	}
}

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

extension NSString {
	func ch(_ at: Int) -> unichar {
		at >= 0 && at < length ? character(at: at) : 0
	}
}

enum Prose {
	struct Region {
		enum Kind { case front, fence, math, comment, table }
		let kind: Kind
		let range: NSRange
		let body: NSRange
		let lang: String
		let inner: [Region]
	}

	static let exts: Set<String> = ["md", "markdown", "mdx"]
	static let dim = Sheet.tone(0x7a7e85)
	static let mark = Sheet.tone(0x9aa0a8)
	static let heading = Sheet.tone(0x57c1c8)
	static let keyword = Sheet.tone(0xcf8e6d)
	static let literal = Sheet.tone(0x6aab73)
	static let link = Sheet.tone(0x56a8f5)
	static let name = Sheet.tone(0xc9a26d)
	static let tag = Sheet.tone(0xd5b778)
	static let constant = Sheet.tone(0xc77dbb)
	static let number = Sheet.tone(0x2aacb8)
	static let escape = Sheet.tone(0x42c3d4)
	static let emphasis = Sheet.tone(0xb3ae60)
	static let hot = Sheet.tone(0xe8bf6a)
	static let plain = Sheet.tone(0xa9b7c6)

	static func space(_ c: unichar) -> Bool {
		c == 32 || c == 9 || c == 13
	}

	static func alnum(_ c: unichar) -> Bool {
		c >= 128 || (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
	}

	static func letter(_ c: unichar) -> Bool {
		(c >= 65 && c <= 90) || (c >= 97 && c <= 122)
	}

	static func slug(_ c: unichar) -> Bool {
		(c >= 48 && c <= 57) || (c >= 97 && c <= 122)
	}

	static func fences(_ regions: [Region]) -> [Region] {
		regions.flatMap { $0.kind == .fence ? [$0] + fences($0.inner) : [] }
	}

	static func scan(_ whole: NSString, _ range: NSRange, _ front: Bool) -> [Region] {
		var out: [Region] = []
		let size = range.location + range.length
		var at = range.location
		var head = front
		var prior = -1
		var dollars = true
		let ends: (Int) -> Int = { from in
			var e = from
			while e < size, whole.character(at: e) != 10 { e += 1 }
			return e
		}
		let trim: (Int, Int) -> String = { from, to in
			whole.substring(with: NSRange(location: from, length: to - from)).trimmingCharacters(in: .whitespacesAndNewlines)
		}
		lines: while at < size {
			let eol = ends(at)
			let next = min(size, eol + 1)
			let before = prior
			prior = -1
			var p = at
			while p < eol, whole.ch(p) == 32 || whole.ch(p) == 9 { p += 1 }
			let c = whole.ch(p)
			if head {
				head = false
				if trim(at, eol) == "---" {
					var stop = next
					while stop < size {
						let e = ends(stop)
						let t = trim(stop, e)
						if t == "---" || t == "..." {
							let after = min(size, e + 1)
							out.append(Region(kind: .front, range: NSRange(location: at, length: after - at), body: NSRange(location: next, length: stop - next), lang: "yaml", inner: []))
							at = after
							continue lines
						}
						stop = min(size, e + 1)
					}
				}
			}
			if c == 96 || c == 126 {
				var run = p
				while run < eol, whole.ch(run) == c { run += 1 }
				let tick = whole.range(of: "`", options: .literal, range: NSRange(location: run, length: eol - run)).location
				if run - p >= 3, c == 126 || tick == NSNotFound {
					var word = String(trim(run, eol).prefix { $0 != " " && $0 != "\t" && $0 != "{" }).lowercased()
					if word == "curl" {
						word = "sh"
					}
					var shut = size
					var after = size
					var stop = next
					while stop < size {
						let e = ends(stop)
						var q = stop
						while q < e, whole.ch(q) == 32 || whole.ch(q) == 9 { q += 1 }
						var r = q
						while r < e, whole.ch(r) == c { r += 1 }
						if r - q >= run - p, trim(r, e).isEmpty {
							shut = stop
							after = min(size, e + 1)
							break
						}
						stop = min(size, e + 1)
					}
					let body = NSRange(location: next, length: shut - next)
					out.append(Region(kind: .fence, range: NSRange(location: at, length: after - at), body: body, lang: word, inner: exts.contains(word) ? scan(whole, body, true) : []))
					at = after
					continue lines
				}
			}
			if c == 36, dollars, whole.ch(p + 1) == 36 {
				let tail = trim(p + 2, eol)
				if !(tail.hasSuffix("$$") && tail.count > 2) {
					var stop = next
					var after = -1
					while stop < size {
						let e = ends(stop)
						if trim(stop, e).hasSuffix("$$") {
							after = min(size, e + 1)
							break
						}
						stop = min(size, e + 1)
					}
					if after >= 0 {
						out.append(Region(kind: .math, range: NSRange(location: at, length: after - at), body: NSRange(location: next, length: after - next), lang: "", inner: []))
						at = after
						continue lines
					}
					dollars = false
				}
			}
			if c == 60, p + 4 <= eol, whole.ch(p + 1) == 33, whole.ch(p + 2) == 45, whole.ch(p + 3) == 45 {
				let close = whole.range(of: "-->", options: .literal, range: NSRange(location: p + 4, length: size - p - 4))
				if close.location == NSNotFound || close.location >= eol {
					let after = close.location == NSNotFound ? size : min(size, ends(close.location) + 1)
					out.append(Region(kind: .comment, range: NSRange(location: at, length: after - at), body: NSRange(location: at, length: after - at), lang: "", inner: []))
					at = after
					continue lines
				}
			}
			if before >= 0 {
				var dash = false
				var pipe = false
				var cells = true
				for j in p..<eol {
					let d = whole.ch(j)
					if d == 45 {
						dash = true
					} else if d == 124 {
						pipe = true
					} else if d != 58 && !space(d) {
						cells = false
						break
					}
				}
				if dash, pipe, cells {
					var stop = next
					while stop < size {
						let e = ends(stop)
						if trim(stop, e).isEmpty || whole.range(of: "|", options: .literal, range: NSRange(location: stop, length: e - stop)).location == NSNotFound { break }
						stop = min(size, e + 1)
					}
					out.append(Region(kind: .table, range: NSRange(location: before, length: stop - before), body: NSRange(location: at, length: next - at), lang: "", inner: []))
					at = stop
					continue lines
				}
			}
			if p < eol, whole.range(of: "|", options: .literal, range: NSRange(location: p, length: eol - p)).location != NSNotFound {
				prior = at
			}
			at = next
		}
		return out
	}

	static func tones(_ whole: NSString, _ range: NSRange, _ regions: [Region], _ each: (NSRange, NSColor) -> Void) {
		let size = range.location + range.length
		var at = range.location
		var low = 0
		var high = regions.count
		while low < high {
			let mid = (low + high) / 2
			if regions[mid].range.location + regions[mid].range.length <= at {
				low = mid + 1
			} else {
				high = mid
			}
		}
		var n = low
		while at < size {
			if n < regions.count, regions[n].range.location <= at {
				let stop = min(size, regions[n].range.location + regions[n].range.length)
				fill(whole, regions[n], NSRange(location: at, length: stop - at), each)
				at = stop
				n += 1
				continue
			}
			let row = whole.lineRange(for: NSRange(location: at, length: 0))
			if row.length < 4000 {
				line(whole, row, each)
			}
			at = row.location + max(1, row.length)
		}
	}

	static func fill(_ whole: NSString, _ region: Region, _ part: NSRange, _ each: (NSRange, NSColor) -> Void) {
		let size = part.location + part.length
		var at = part.location
		let end = region.range.location + region.range.length
		switch region.kind {
		case .comment:
			each(part, dim)
		case .math:
			while at < size {
				let row = whole.lineRange(for: NSRange(location: at, length: 0))
				each(row, constant)
				if row.location == region.range.location {
					let hit = whole.range(of: "$$", options: .literal, range: row)
					if hit.location != NSNotFound {
						each(hit, dim)
					}
				}
				if row.location + row.length == end {
					let hit = whole.range(of: "$$", options: [.literal, .backwards], range: row)
					if hit.location != NSNotFound {
						each(hit, dim)
					}
				}
				at = row.location + max(1, row.length)
			}
		case .front:
			while at < size {
				let row = whole.lineRange(for: NSRange(location: at, length: 0))
				if row.location == region.range.location || row.location + row.length == end {
					each(row, dim)
				} else if row.length < 4000 {
					Sheet.tones(whole, row, region.lang, false, each)
				}
				at = row.location + max(1, row.length)
			}
		case .table:
			while at < size {
				let row = whole.lineRange(for: NSRange(location: at, length: 0))
				if row.location == region.body.location {
					each(row, dim)
				} else if row.length < 4000 {
					var stop = row.location + row.length
					while stop > row.location, whole.ch(stop - 1) == 10 || whole.ch(stop - 1) == 13 { stop -= 1 }
					var from = row.location
					var cut = row.location
					while cut <= stop {
						if cut == stop || (whole.ch(cut) == 124 && whole.ch(cut - 1) != 92) {
							if cut < stop {
								each(NSRange(location: cut, length: 1), dim)
							}
							var a = from
							var b = cut
							while a < b, space(whole.ch(a)) { a += 1 }
							while b > a, space(whole.ch(b - 1)) { b -= 1 }
							if b > a {
								if row.location == region.range.location {
									each(NSRange(location: a, length: b - a), heading)
								}
								inline(whole, a, b, each)
							}
							from = cut + 1
						}
						cut += 1
					}
				}
				at = row.location + max(1, row.length)
			}
		case .fence:
			let body = region.body
			let open = NSRange(location: region.range.location, length: body.location - region.range.location)
			let shut = NSRange(location: body.location + body.length, length: end - body.location - body.length)
			if NSIntersectionRange(part, open).length > 0 {
				var p = open.location
				var eol = open.location + open.length
				while eol > p, whole.ch(eol - 1) == 10 || whole.ch(eol - 1) == 13 { eol -= 1 }
				while p < eol, space(whole.ch(p)) { p += 1 }
				each(NSRange(location: p, length: eol - p), dim)
				let brace = whole.range(of: "{", options: .literal, range: NSRange(location: p, length: eol - p))
				if brace.location != NSNotFound, let stop = braces(whole, brace.location, eol) {
					_ = object(whole, brace.location, stop, each)
				}
			}
			let inside = NSIntersectionRange(part, body)
			if inside.length > 0 {
				if exts.contains(region.lang) {
					tones(whole, inside, region.inner, each)
				} else if Grammar.pair(region.lang) == nil {
					if Sheet.lingo[region.lang] != nil || Sheet.keyed.contains(region.lang) || Sheet.hashed.contains(region.lang) {
						let floor = max(body.location, inside.location - 20000)
						let back = NSRange(location: floor, length: inside.location - floor)
						let opened = whole.range(of: "/*", options: [.literal, .backwards], range: back)
						let closed = whole.range(of: "*/", options: [.literal, .backwards], range: back)
						var comment = opened.location != NSNotFound && (closed.location == NSNotFound || closed.location < opened.location)
						var row = inside.location
						while row < inside.location + inside.length {
							let found = whole.lineRange(for: NSRange(location: row, length: 0))
							if found.length < 4000 {
								comment = Sheet.tones(whole, found, region.lang, comment, each)
							}
							row = found.location + max(1, found.length)
						}
					} else {
						each(inside, plain)
					}
				}
			}
			let closing = NSIntersectionRange(part, shut)
			if closing.length > 0 {
				each(closing, dim)
			}
		}
	}

	static func line(_ whole: NSString, _ row: NSRange, _ each: (NSRange, NSColor) -> Void) {
		var eol = row.location + row.length
		while eol > row.location, whole.ch(eol - 1) == 10 || whole.ch(eol - 1) == 13 { eol -= 1 }
		var i = row.location
		while i < eol, space(whole.ch(i)) { i += 1 }
		guard i < eol else { return }
		let c = whole.ch(i)
		if c == 45 || c == 42 || c == 95 {
			var j = i
			var count = 0
			while j < eol, whole.ch(j) == c || space(whole.ch(j)) {
				if whole.ch(j) == c {
					count += 1
				}
				j += 1
			}
			if j == eol, count >= 3 {
				each(NSRange(location: i, length: eol - i), dim)
				return
			}
		}
		if c == 61 {
			var j = i
			while j < eol, whole.ch(j) == 61 { j += 1 }
			while j < eol, space(whole.ch(j)) { j += 1 }
			if j == eol {
				each(NSRange(location: i, length: eol - i), dim)
				return
			}
		}
		if c == 36, whole.ch(i + 1) == 36 {
			var e = eol
			while e > i, space(whole.ch(e - 1)) { e -= 1 }
			if e - i > 4, whole.ch(e - 1) == 36, whole.ch(e - 2) == 36 {
				each(NSRange(location: i, length: e - i), constant)
				each(NSRange(location: i, length: 2), dim)
				each(NSRange(location: e - 2, length: 2), dim)
				return
			}
		}
		var quoted = false
		var listed = false
		while i < eol {
			let d = whole.ch(i)
			if d == 62 {
				each(NSRange(location: i, length: 1), dim)
				i += 1
				quoted = true
				while i < eol, space(whole.ch(i)) { i += 1 }
				continue
			}
			var after = -1
			var role = keyword
			if (d == 45 || d == 42 || d == 43) && (i + 1 >= eol || space(whole.ch(i + 1))) {
				after = i + 1
			} else if d >= 48 && d <= 57 {
				var j = i
				while j < eol, whole.ch(j) >= 48, whole.ch(j) <= 57 {
					while j < eol, whole.ch(j) >= 48, whole.ch(j) <= 57 { j += 1 }
					let m = whole.ch(j)
					guard j < eol, m == 46 || m == 41 else { break }
					if j + 1 >= eol || space(whole.ch(j + 1)) {
						after = j + 1
						role = number
						break
					}
					guard m == 46, whole.ch(j + 1) >= 48, whole.ch(j + 1) <= 57 else { break }
					j += 1
				}
			}
			guard after > 0 else { break }
			each(NSRange(location: i, length: after - i), role)
			i = after
			listed = true
			while i < eol, space(whole.ch(i)) { i += 1 }
			if i + 2 < eol, whole.ch(i) == 91, whole.ch(i + 2) == 93, whole.ch(i + 1) == 32 || whole.ch(i + 1) == 120 || whole.ch(i + 1) == 88, i + 3 >= eol || space(whole.ch(i + 3)) {
				each(NSRange(location: i, length: 3), constant)
				i += 3
				while i < eol, space(whole.ch(i)) { i += 1 }
			}
		}
		guard i < eol else { return }
		let d = whole.ch(i)
		if d == 35 {
			var n = 0
			while i + n < eol, whole.ch(i + n) == 35 { n += 1 }
			if n <= 6, i + n == eol || space(whole.ch(i + n)) {
				each(NSRange(location: i, length: n), dim)
				var te = eol
				while te > i + n, space(whole.ch(te - 1)) { te -= 1 }
				var k = te
				while k > i + n, whole.ch(k - 1) == 35 { k -= 1 }
				if k < te, k > i + n, space(whole.ch(k - 1)) {
					each(NSRange(location: k, length: te - k), dim)
					te = k
					while te > i + n, space(whole.ch(te - 1)) { te -= 1 }
				}
				var ts = i + n
				while ts < te, space(whole.ch(ts)) { ts += 1 }
				if ts < te {
					each(NSRange(location: ts, length: te - ts), heading)
					inline(whole, ts, te, each)
				}
				return
			}
		}
		if d == 58 {
			var k = 0
			while i + k < eol, whole.ch(i + k) == 58 { k += 1 }
			var j = i + k
			while j < eol, space(whole.ch(j)) { j += 1 }
			let ns = j
			while j < eol, alnum(whole.ch(j)) || whole.ch(j) == 45 || whole.ch(j) == 95 { j += 1 }
			if k >= 3, ns == eol {
				each(NSRange(location: i, length: k), keyword)
				return
			}
			if j > ns, k >= 3 || (k == 2 && ns == i + k && whole.substring(with: NSRange(location: ns, length: j - ns)) == "tab") {
				each(NSRange(location: i, length: k), keyword)
				each(NSRange(location: ns, length: j - ns), keyword)
				var rs = j
				while rs < eol, space(whole.ch(rs)) { rs += 1 }
				var re = eol
				while re > rs, space(whole.ch(re - 1)) { re -= 1 }
				let brace = whole.range(of: "{", options: .literal, range: NSRange(location: rs, length: re - rs))
				if brace.location != NSNotFound, let stop = braces(whole, brace.location, re), object(whole, brace.location, stop, each) {
					re = brace.location
					while re > rs, space(whole.ch(re - 1)) { re -= 1 }
				}
				if re > rs {
					each(NSRange(location: rs, length: re - rs), literal)
				}
				return
			}
			if k == 1, !quoted, !listed, i + 1 < eol, space(whole.ch(i + 1)) {
				each(NSRange(location: i, length: 1), keyword)
				inline(whole, i + 1, eol, each)
				return
			}
		}
		if d == 42, whole.ch(i + 1) == 91 {
			let close = whole.range(of: "]:", options: .literal, range: NSRange(location: i + 2, length: eol - i - 2))
			if close.location != NSNotFound {
				each(NSRange(location: i, length: 2), dim)
				each(NSRange(location: i + 2, length: close.location - i - 2), name)
				each(close, dim)
				inline(whole, close.location + 2, eol, each)
				return
			}
		}
		if d == 91, let close = fold(whole, i + 1, eol, 91, 93), close + 1 < eol, whole.ch(close + 1) == 58, close + 2 >= eol || space(whole.ch(close + 2)) {
			if whole.ch(i + 1) == 94 {
				each(NSRange(location: i, length: close + 2 - i), constant)
				inline(whole, close + 2, eol, each)
				return
			}
			each(NSRange(location: i, length: 1), mark)
			each(NSRange(location: i + 1, length: close - i - 1), link)
			each(NSRange(location: close, length: 2), mark)
			var k = close + 2
			while k < eol, space(whole.ch(k)) { k += 1 }
			let us = k
			if whole.ch(k) == 60 {
				while k < eol, whole.ch(k) != 62 { k += 1 }
				k = min(eol, k + 1)
			} else {
				while k < eol, !space(whole.ch(k)) { k += 1 }
			}
			each(NSRange(location: us, length: k - us), escape)
			while k < eol, space(whole.ch(k)) { k += 1 }
			if k < eol {
				each(NSRange(location: k, length: eol - k), literal)
			}
			return
		}
		var tone: NSColor? = quoted ? mark : nil
		let upto = row.location + row.length
		if !quoted, !listed, d != 60, upto < whole.length {
			let ahead = whole.lineRange(for: NSRange(location: upto, length: 0))
			var q = ahead.location
			var e = ahead.location + ahead.length
			while e > q, whole.ch(e - 1) == 10 || whole.ch(e - 1) == 13 { e -= 1 }
			while q < e, space(whole.ch(q)) { q += 1 }
			if q < e {
				let u = whole.ch(q)
				if u == 61 || u == 45 {
					var r = q
					while r < e, whole.ch(r) == u { r += 1 }
					var s = r
					while s < e, space(whole.ch(s)) { s += 1 }
					if s == e, u == 61 || r - q >= 2 {
						tone = heading
					}
				} else if u == 58, space(whole.ch(q + 1)) {
					tone = name
				}
			}
		}
		if let tone {
			each(NSRange(location: i, length: eol - i), tone)
		}
		inline(whole, i, eol, each)
	}

	static func inline(_ whole: NSString, _ from: Int, _ to: Int, _ each: (NSRange, NSColor) -> Void) {
		var j = from
		while j < to {
			let c = whole.ch(j)
			let last: unichar = j > from ? whole.ch(j - 1) : 32
			let after: unichar = j + 1 < to ? whole.ch(j + 1) : 32
			if c == 92 {
				if j + 1 < to {
					each(NSRange(location: j, length: 2), escape)
				}
				j += 2
			} else if c == 96 {
				let span = ticks(whole, j, to)
				if span.close >= 0 {
					each(NSRange(location: j, length: span.close + span.run - j), literal)
					each(NSRange(location: j, length: span.run), dim)
					each(NSRange(location: span.close, length: span.run), dim)
					j = span.close + span.run
				} else {
					j += span.run
				}
			} else if c == 60 {
				j = markup(whole, j, to, each) ?? j + 1
			} else if c == 91 || (c == 33 && after == 91) {
				let image = c == 33
				let open = image ? j + 1 : j
				if !image, whole.ch(open + 1) == 94, let close = fold(whole, open + 1, to, 91, 93) {
					each(NSRange(location: open, length: close + 1 - open), constant)
					j = close + 1
				} else if let close = fold(whole, open + 1, to, 91, 93) {
					var next = close + 1
					var linked = false
					if next < to, whole.ch(next) == 40, let stop = target(whole, next, to, each) {
						next = stop
						linked = true
					} else if next < to, whole.ch(next) == 91, let tail = fold(whole, next + 1, to, 91, 93) {
						each(NSRange(location: next, length: tail + 1 - next), name)
						next = tail + 1
						linked = true
					}
					if linked {
						each(NSRange(location: j, length: open + 1 - j), mark)
						each(NSRange(location: open + 1, length: close - open - 1), image ? name : link)
						each(NSRange(location: close, length: 1), mark)
						inline(whole, open + 1, close, each)
						j = next
					} else {
						j = open + 1
					}
				} else {
					j = open + 1
				}
			} else if c == 42 || c == 95 || c == 61 || c == 126 || c == 94 || c == 43 {
				var k = j
				while k < to, whole.ch(k) == c { k += 1 }
				let n = k - j
				let kind = (c == 42 || c == 95) && n <= 3 || (c == 126 || c == 94) && n <= 2 || (c == 61 || c == 43) && n == 2
				if c == 94, n == 1, whole.ch(k) == 91, k < to, let close = fold(whole, k + 1, to, 91, 93) {
					each(NSRange(location: j, length: 2), constant)
					each(NSRange(location: close, length: 1), constant)
					j += 2
				} else if kind, k < to, !space(whole.ch(k)), c != 95 || !alnum(last), case let end = closer(whole, k, to, c, n), end >= 0 {
					var valid = true
					for m in k..<end {
						let d = whole.ch(m)
						if (c == 126 || c == 94) && n == 1 && space(d) {
							valid = false
						}
						if c == 43 && !(alnum(d) || d == 43 || d == 45 || space(d)) {
							valid = false
						}
					}
					if valid {
						let all = NSRange(location: j, length: end + n - j)
						let inner = NSRange(location: k, length: end - k)
						if c == 42 || c == 95 {
							each(NSRange(location: j, length: n), dim)
							each(NSRange(location: end, length: n), dim)
							each(inner, n == 1 ? emphasis : name)
							inline(whole, k, end, each)
						} else if c == 126 && n == 2 {
							each(all, dim)
						} else if c == 126 || (c == 94 && n == 1) {
							each(all, number)
						} else if c == 94 {
							each(all, literal)
						} else if c == 61 {
							each(all, hot)
						} else {
							each(all, escape)
						}
						j = end + n
					} else {
						j = k
					}
				} else {
					j = k
				}
			} else if c == 36, after != 36, after != 32, j + 1 < to {
				var m = j + 1
				var hit = -1
				while m < to {
					let d = whole.ch(m)
					if d == 92 {
						m += 2
						continue
					}
					if d == 36 {
						hit = m
						break
					}
					m += 1
				}
				if hit > j + 1, !space(whole.ch(hit - 1)), whole.ch(hit + 1) < 48 || whole.ch(hit + 1) > 57 {
					each(NSRange(location: j, length: hit + 1 - j), constant)
					j = hit + 1
				} else {
					j += 1
				}
			} else if c == 58, !alnum(last), slug(after) {
				var k = j + 1
				while k < to, slug(whole.ch(k)) || (whole.ch(k) == 45 && slug(whole.ch(k + 1))) { k += 1 }
				if k < to, whole.ch(k) == 58 {
					each(NSRange(location: j, length: k + 1 - j), escape)
					j = k + 1
				} else {
					j += 1
				}
			} else if c == 104, !alnum(last), j + 8 < to, whole.range(of: "http", options: [.anchored, .literal], range: NSRange(location: j, length: 4)).location != NSNotFound {
				var k = j + 4
				if whole.ch(k) == 115 {
					k += 1
				}
				if whole.ch(k) == 58, whole.ch(k + 1) == 47, whole.ch(k + 2) == 47 {
					k += 3
					while k < to, !space(whole.ch(k)), whole.ch(k) != 60, whole.ch(k) != 62, whole.ch(k) != 41, whole.ch(k) != 93, whole.ch(k) != 34 { k += 1 }
					while k > j, [46, 44, 59, 58, 33, 63].contains(whole.ch(k - 1)) { k -= 1 }
					each(NSRange(location: j, length: k - j), escape)
					j = k
				} else {
					j += 1
				}
			} else if c == 123, let stop = braces(whole, j, to), j == from || [41, 93, 96, 42, 95, 58].contains(last) || (space(last) && whole.substring(with: NSRange(location: stop, length: to - stop)).allSatisfy({ $0 == " " || $0 == "\t" })), object(whole, j, stop, each) {
				j = stop
			} else {
				j += 1
			}
		}
	}

	static func ticks(_ whole: NSString, _ at: Int, _ to: Int) -> (run: Int, close: Int) {
		var k = at
		while k < to, whole.ch(k) == 96 { k += 1 }
		let run = k - at
		var m = k
		while m < to {
			if whole.ch(m) == 96 {
				var n = m
				while n < to, whole.ch(n) == 96 { n += 1 }
				if n - m == run {
					return (run, m)
				}
				m = n
			} else {
				m += 1
			}
		}
		return (run, -1)
	}

	static func closer(_ whole: NSString, _ from: Int, _ to: Int, _ c: unichar, _ n: Int) -> Int {
		var j = from
		while j < to {
			let d = whole.ch(j)
			if d == 92 {
				j += 2
			} else if d == 96 {
				let span = ticks(whole, j, to)
				j = span.close >= 0 ? span.close + span.run : j + span.run
			} else if d == c {
				var r = j
				while r < to, whole.ch(r) == c { r += 1 }
				if r - j == n, !space(whole.ch(j - 1)), c != 95 || !(r < to && alnum(whole.ch(r))) {
					return j
				}
				j = r
			} else {
				j += 1
			}
		}
		return -1
	}

	static func fold(_ whole: NSString, _ from: Int, _ to: Int, _ open: unichar, _ close: unichar) -> Int? {
		var depth = 0
		var j = from
		while j < to {
			let c = whole.ch(j)
			if c == 92 {
				j += 2
				continue
			}
			if c == open {
				depth += 1
			} else if c == close {
				if depth == 0 {
					return j
				}
				depth -= 1
			}
			j += 1
		}
		return nil
	}

	static func braces(_ whole: NSString, _ at: Int, _ to: Int) -> Int? {
		var depth = 0
		var quoted = false
		var j = at
		while j < to {
			let c = whole.ch(j)
			if c == 92 {
				j += 2
				continue
			}
			if c == 34 {
				quoted.toggle()
			} else if !quoted {
				if c == 123 {
					depth += 1
				} else if c == 125 {
					depth -= 1
					if depth == 0 {
						return j + 1
					}
				}
			}
			j += 1
		}
		return nil
	}

	static func object(_ whole: NSString, _ at: Int, _ end: Int, _ each: (NSRange, NSColor) -> Void) -> Bool {
		var k = at + 1
		while k < end - 1, space(whole.ch(k)) { k += 1 }
		guard k < end - 1 else { return false }
		let c = whole.ch(k)
		var m = k
		while m < end - 1, alnum(whole.ch(m)) || whole.ch(m) == 45 || whole.ch(m) == 95 || whole.ch(m) == 58 { m += 1 }
		if c == 34 {
			each(NSRange(location: at, length: 1), mark)
			each(NSRange(location: end - 1, length: 1), mark)
			Sheet.tones(whole, NSRange(location: at + 1, length: end - at - 2), "json", false, each)
			return true
		}
		guard c == 46 || c == 35 || (m > k && m < end - 1 && whole.ch(m) == 61) else { return false }
		each(NSRange(location: at, length: 1), mark)
		each(NSRange(location: end - 1, length: 1), mark)
		var j = k
		while j < end - 1 {
			let t = whole.ch(j)
			if space(t) {
				j += 1
				continue
			}
			let s = j
			if t == 46 || t == 35 {
				j += 1
				while j < end - 1, !space(whole.ch(j)) { j += 1 }
				each(NSRange(location: s, length: j - s), heading)
			} else {
				while j < end - 1, !space(whole.ch(j)), whole.ch(j) != 61 { j += 1 }
				if j < end - 1, whole.ch(j) == 61 {
					each(NSRange(location: s, length: j - s), name)
					each(NSRange(location: j, length: 1), mark)
					j += 1
					let vs = j
					if j < end - 1, whole.ch(j) == 34 {
						j += 1
						while j < end - 1, whole.ch(j) != 34 { j += 1 }
						j = min(end - 1, j + 1)
					} else {
						while j < end - 1, !space(whole.ch(j)) { j += 1 }
					}
					each(NSRange(location: vs, length: j - vs), literal)
				}
			}
		}
		return true
	}

	static func target(_ whole: NSString, _ at: Int, _ to: Int, _ each: (NSRange, NSColor) -> Void) -> Int? {
		var k = at + 1
		while k < to, space(whole.ch(k)) { k += 1 }
		let us = k
		if whole.ch(k) == 60 {
			while k < to, whole.ch(k) != 62 { k += 1 }
			guard k < to else { return nil }
			k += 1
		} else {
			var depth = 0
			while k < to {
				let c = whole.ch(k)
				if c == 92 {
					k += 2
					continue
				}
				if space(c) {
					break
				}
				if c == 40 {
					depth += 1
				} else if c == 41 {
					if depth == 0 {
						break
					}
					depth -= 1
				}
				k += 1
			}
		}
		let ue = min(k, to)
		while k < to, space(whole.ch(k)) { k += 1 }
		var title: NSRange?
		if k < to, whole.ch(k) == 34 || whole.ch(k) == 39 || whole.ch(k) == 40 {
			let q: unichar = whole.ch(k) == 40 ? 41 : whole.ch(k)
			let ts = k
			k += 1
			while k < to, whole.ch(k) != q { k += whole.ch(k) == 92 ? 2 : 1 }
			guard k < to else { return nil }
			k += 1
			title = NSRange(location: ts, length: k - ts)
			while k < to, space(whole.ch(k)) { k += 1 }
		}
		guard k < to, whole.ch(k) == 41 else { return nil }
		each(NSRange(location: at, length: 1), mark)
		each(NSRange(location: k, length: 1), mark)
		if ue > us {
			each(NSRange(location: us, length: ue - us), escape)
		}
		if let title {
			each(title, literal)
		}
		return k + 1
	}

	static func markup(_ whole: NSString, _ at: Int, _ to: Int, _ each: (NSRange, NSColor) -> Void) -> Int? {
		guard at + 1 < to else { return nil }
		let d = whole.ch(at + 1)
		if d == 33 {
			guard at + 3 < to, whole.ch(at + 2) == 45, whole.ch(at + 3) == 45 else { return nil }
			let close = whole.range(of: "-->", options: .literal, range: NSRange(location: at + 4, length: to - at - 4))
			let end = close.location == NSNotFound ? to : close.location + 3
			each(NSRange(location: at, length: end - at), dim)
			return end
		}
		var m = at + 1
		while m < to, !space(whole.ch(m)), whole.ch(m) != 60, whole.ch(m) != 62 { m += 1 }
		if m < to, whole.ch(m) == 62, m > at + 1 {
			let body = NSRange(location: at + 1, length: m - at - 1)
			let colon = whole.range(of: ":", options: .literal, range: body).location
			let mail = whole.range(of: "@", options: .literal, range: body).location
			if (letter(d) && colon != NSNotFound && colon - at >= 3) || (mail != NSNotFound && colon == NSNotFound) {
				each(NSRange(location: at, length: 1), mark)
				each(body, escape)
				each(NSRange(location: m, length: 1), mark)
				return m + 1
			}
		}
		var k = at + 1
		if d == 47 {
			k += 1
		}
		guard k < to, letter(whole.ch(k)) else { return nil }
		each(NSRange(location: at, length: k - at), mark)
		let ns = k
		while k < to, alnum(whole.ch(k)) || whole.ch(k) == 58 || whole.ch(k) == 46 || whole.ch(k) == 45 || whole.ch(k) == 95 { k += 1 }
		each(NSRange(location: ns, length: k - ns), tag)
		while k < to {
			let e = whole.ch(k)
			if space(e) {
				k += 1
			} else if e == 62 {
				each(NSRange(location: k, length: 1), mark)
				return k + 1
			} else if e == 47 {
				each(NSRange(location: k, length: 1), mark)
				k += 1
			} else if e == 123 {
				k = braces(whole, k, to) ?? k + 1
			} else {
				let s = k
				while k < to, !space(whole.ch(k)), whole.ch(k) != 61, whole.ch(k) != 62, whole.ch(k) != 47, whole.ch(k) != 34, whole.ch(k) != 39, whole.ch(k) != 123 { k += 1 }
				if k == s {
					k += 1
					continue
				}
				each(NSRange(location: s, length: k - s), name)
				var w = k
				while w < to, space(whole.ch(w)) { w += 1 }
				if w < to, whole.ch(w) == 61 {
					each(NSRange(location: w, length: 1), mark)
					k = w + 1
					while k < to, space(whole.ch(k)) { k += 1 }
					let vs = k
					if k < to, whole.ch(k) == 34 || whole.ch(k) == 39 {
						let q = whole.ch(k)
						k += 1
						while k < to, whole.ch(k) != q { k += 1 }
						k = min(to, k + 1)
						each(NSRange(location: vs, length: k - vs), literal)
					} else if k < to, whole.ch(k) == 123 {
						k = braces(whole, k, to) ?? to
					} else {
						while k < to, !space(whole.ch(k)), whole.ch(k) != 62 { k += 1 }
						each(NSRange(location: vs, length: k - vs), literal)
					}
				}
			}
		}
		return k
	}
}

final class Gutter: NSView, NSViewToolTipOwner {
	weak var pad: Pad?

	override var isFlipped: Bool { true }

	func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
		guard let pad, let layout = pad.layoutManager, let container = pad.textContainer else { return "" }
		let at = layout.characterIndex(for: NSPoint(x: 1, y: point.y + pad.visibleRect.minY - pad.textContainerInset.height), in: container, fractionOfDistanceBetweenInsertionPoints: nil)
		let line = pad.line(at) + 1
		var told: [String] = []
		for entry in pad.traced.reversed() where line >= entry["from"] as? Int ?? 0 && line <= entry["to"] as? Int ?? 0 {
			let text = "\(entry["who"] as? String ?? "") \(entry["act"] as? String ?? "read") lines \(entry["from"] as? Int ?? 0)–\(entry["to"] as? Int ?? 0), \(entry["when"] as? String ?? "")"
			if !told.contains(text) {
				told.append(text)
			}
		}
		return told.prefix(8).joined(separator: "\n")
	}

	override func draw(_ rect: NSRect) {
		Sheet.tone(0x1e1f22).setFill()
		bounds.fill()
		removeAllToolTips()
		guard let pad, let layout = pad.layoutManager, let container = pad.textContainer else { return }
		let seen = pad.visibleRect
		let glyphs = layout.glyphRange(forBoundingRect: seen, in: container)
		let attributes: [NSAttributedString.Key: Any] = [.font: pad.font ?? .monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: NSColor.white.withAlphaComponent(0.3)]
		let inset = pad.textContainerInset.height
		var drawn = -1
		layout.enumerateLineFragments(forGlyphRange: glyphs) { box, _, _, range, _ in
			let at = layout.characterIndexForGlyph(at: range.location)
			let line = pad.line(at)
			guard line != drawn, pad.starts[line] == at else { return }
			drawn = line
			let y = box.minY + inset - seen.minY
			let text = String(line + 1) as NSString
			let size = text.size(withAttributes: attributes)
			text.draw(at: NSPoint(x: self.bounds.width - size.width - 8, y: y + (box.height - size.height) / 2), withAttributes: attributes)
			if let act = pad.trace(line + 1) {
				Sheet.tone(act == "wrote" ? pad.tints[2] : act == "edited" ? pad.tints[1] : pad.tints[0], act == "read" ? 0.8 : 1).setFill()
				NSRect(x: self.bounds.width - 3, y: y + 1, width: 2, height: box.height - 2).fill()
				self.addToolTip(NSRect(x: 0, y: y, width: self.bounds.width, height: box.height), owner: self, userData: nil)
			}
			if let change = pad.changes.first(where: { line + 1 >= $0.from && line + 1 <= $0.to }) {
				Sheet.tone(change.gone ? 0xf75464 : pad.shade).setFill()
				NSRect(x: self.bounds.width - 6, y: change.gone ? y - 1.5 : y, width: 3, height: change.gone ? 3 : box.height).fill()
			}
			if pad.folds.contains(where: { pad.line($0.location) == line }) {
				("▸" as NSString).draw(at: NSPoint(x: 1, y: y + (box.height - size.height) / 2), withAttributes: attributes)
			} else if let grave = pad.flagged[line + 1] {
				Sheet.tone(grave ? 0xf75464 : 0xe8bf6a).setFill()
				NSBezierPath(ovalIn: NSRect(x: 2, y: y + box.height / 2 - 2, width: 4, height: 4)).fill()
			}
		}
	}

	override func mouseDown(with event: NSEvent) {
		guard let pad, let layout = pad.layoutManager, let container = pad.textContainer else { return }
		let point = convert(event.locationInWindow, from: nil)
		let at = layout.characterIndex(for: NSPoint(x: 1, y: point.y + pad.visibleRect.minY - pad.textContainerInset.height), in: container, fractionOfDistanceBetweenInsertionPoints: nil)
		let line = pad.line(at) + 1
		guard let change = pad.changes.first(where: { line >= $0.from && line <= $0.to }), pad.isEditable else {
			pad.fold(line, nil)
			return
		}
		let menu = NSMenu()
		let back = menu.addItem(withTitle: "Revert This Change", action: #selector(Pad.settled(_:)), keyEquivalent: "")
		back.tag = change.id * 2 + 1
		back.target = pad
		let keep = menu.addItem(withTitle: "Keep This Change", action: #selector(Pad.settled(_:)), keyEquivalent: "")
		keep.tag = change.id * 2
		keep.target = pad
		NSMenu.popUpContextMenu(menu, with: event, for: self)
	}
}

final class Pad: NSTextView, NSLayoutManagerDelegate, NSTextStorageDelegate {
	var path = ""
	var ext = ""
	var starts: [Int] = [0]
	var traced: [[String: Any]] = []
	var tracing = true
	var tints = [0x56a8f5, 0xef8221, 0x6aab73]
	var flagged: [Int: Bool] = [:]
	var notes: [(NSRange, String)] = []
	var changes: [(from: Int, to: Int, id: Int, gone: Bool)] = []
	var folds: [NSRange] = []
	var grown: [NSRange] = []
	var carets: [Int] = []
	var asked: [NSRange] = []
	var tree: MutableTree?
	var layers: [(range: NSRange, tree: MutableTree, query: Query)] = []
	var blocks: [Prose.Region]?
	var parsing = 0
	var shade = 0x6aab73
	var scrolled: () -> Void = {}
	var offered: [String] = []
	var loading = false
	var settling: DispatchWorkItem?
	var hovering: DispatchWorkItem?
	var offering: DispatchWorkItem?
	weak var gutter: Gutter?
	var edited: (String) -> Void = { _ in }
	var moved: () -> Void = {}
	var ask: (String, String, Int, Int, Any?, @escaping (Any?) -> Void) -> Void = { _, _, _, _, _, answer in answer(nil) }
	var go: (String, Int) -> Void = { _, _ in }
	var resolve: (Int, Bool) -> Void = { _, _ in }
	var tidied: () -> Void = {}
	var build: (NSMenu) -> Void = { _ in }

	static func make() -> (NSView, Pad) {
		let box = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
		let scroll = NSScrollView(frame: NSRect(x: 40, y: 0, width: 560, height: 400))
		let pad = Pad(frame: NSRect(x: 0, y: 0, width: 560, height: 400))
		pad.isRichText = false
		pad.allowsUndo = true
		pad.usesFindBar = true
		pad.isIncrementalSearchingEnabled = true
		pad.isAutomaticQuoteSubstitutionEnabled = false
		pad.isAutomaticDashSubstitutionEnabled = false
		pad.isAutomaticTextReplacementEnabled = false
		pad.isAutomaticSpellingCorrectionEnabled = false
		pad.isContinuousSpellCheckingEnabled = false
		pad.isGrammarCheckingEnabled = false
		pad.smartInsertDeleteEnabled = false
		pad.backgroundColor = Sheet.tone(0x1e1f22)
		pad.textColor = Sheet.tone(0xbcbec4)
		pad.insertionPointColor = .white
		pad.selectedTextAttributes = [.backgroundColor: NSColor(srgbRed: 0.47, green: 0.63, blue: 0.9, alpha: 0.28)]
		pad.textContainerInset = NSSize(width: 4, height: 6)
		pad.minSize = .zero
		pad.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
		pad.isVerticallyResizable = true
		pad.autoresizingMask = []
		pad.layoutManager?.allowsNonContiguousLayout = true
		pad.layoutManager?.delegate = pad
		pad.textStorage?.delegate = pad
		pad.wrap(false)
		scroll.documentView = pad
		scroll.hasVerticalScroller = true
		scroll.hasHorizontalScroller = false
		scroll.scrollerStyle = .overlay
		scroll.verticalScroller = Scroller()
		scroll.backgroundColor = Sheet.tone(0x1e1f22)
		scroll.autoresizingMask = [.width, .height]
		let gutter = Gutter(frame: NSRect(x: 0, y: 0, width: 40, height: 400))
		gutter.pad = pad
		gutter.autoresizingMask = [.height]
		pad.gutter = gutter
		box.addSubview(gutter)
		box.addSubview(scroll)
		scroll.contentView.postsBoundsChangedNotifications = true
		NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak pad] _ in
			pad?.tint()
			pad?.gutter?.needsDisplay = true
			pad?.scrolled()
		}
		pad.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: pad))
		return (box, pad)
	}

	func wrap(_ on: Bool) {
		isHorizontallyResizable = !on
		textContainer?.widthTracksTextView = on
		textContainer?.containerSize = NSSize(width: on ? (enclosingScrollView?.contentSize.width ?? 400) : CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
		if on, let scroll = enclosingScrollView {
			setFrameSize(NSSize(width: scroll.contentSize.width, height: frame.height))
			autoresizingMask = [.width]
		} else {
			autoresizingMask = []
		}
	}

	func fit() {
		guard let gutter, let scroll = enclosingScrollView, let box = gutter.superview, let font else { return }
		let wide = (CGFloat(max(2, String(starts.count).count)) + 2.5) * ("0" as NSString).size(withAttributes: [.font: font]).width
		gutter.frame = NSRect(x: 0, y: 0, width: wide, height: box.bounds.height)
		scroll.frame = NSRect(x: wide, y: 0, width: max(0, box.bounds.width - wide), height: box.bounds.height)
		gutter.needsDisplay = true
	}

	func size(_ scale: Double) {
		let size = CGFloat(12 * scale)
		let family = "Liga Roboto Mono"
		let face = NSFontManager.shared.availableFontFamilies.contains(family) ? NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: family]), size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular) : NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
		let style = NSMutableParagraphStyle()
		style.lineHeightMultiple = 1.25
		style.tabStops = []
		style.defaultTabInterval = (" " as NSString).size(withAttributes: [.font: face]).width * 4
		font = face
		defaultParagraphStyle = style
		typingAttributes = [.font: face, .foregroundColor: Sheet.tone(0xbcbec4), .paragraphStyle: style]
		if let storage = textStorage {
			loading = true
			storage.setAttributes(typingAttributes, range: NSRange(location: 0, length: storage.length))
			loading = false
		}
		fit()
		tint()
	}

	func load(_ path: String, _ text: String) {
		loading = true
		self.path = path
		ext = (path as NSString).pathExtension.lowercased()
		if ext.isEmpty {
			ext = (path as NSString).lastPathComponent.lowercased()
		}
		traced = []
		flagged = [:]
		notes = []
		changes = []
		folds = []
		grown = []
		asked = []
		string = text
		textStorage?.setAttributes(typingAttributes, range: NSRange(location: 0, length: (text as NSString).length))
		undoManager?.removeAllActions()
		loading = false
		tree = nil
		layers = []
		blocks = nil
		parse()
		wrap(["md", "markdown", "mdx", "txt"].contains(ext))
		index()
		setSelectedRange(NSRange(location: 0, length: 0))
		scroll(.zero)
		tint()
		moved()
	}

	func index() {
		let whole = string as NSString
		var found = [0]
		found.reserveCapacity(whole.length / 30)
		var at = 0
		while at < whole.length {
			let hit = whole.range(of: "\n", options: .literal, range: NSRange(location: at, length: whole.length - at))
			guard hit.location != NSNotFound else { break }
			at = hit.location + 1
			found.append(at)
		}
		let digits = String(starts.count).count
		starts = found
		if String(found.count).count != digits || gutter?.frame.width ?? 0 < 10 {
			fit()
		}
		gutter?.needsDisplay = true
	}

	func line(_ at: Int) -> Int {
		var low = 0
		var high = starts.count
		while low < high {
			let mid = (low + high) / 2
			if starts[mid] <= at {
				low = mid + 1
			} else {
				high = mid
			}
		}
		return max(0, low - 1)
	}

	func span(_ line: Int) -> NSRange {
		let n = min(max(1, line), starts.count) - 1
		let end = n + 1 < starts.count ? starts[n + 1] - 1 : (string as NSString).length
		return NSRange(location: starts[n], length: max(0, end - starts[n]))
	}

	func rows(_ range: NSRange) -> NSRange {
		(string as NSString).lineRange(for: range)
	}

	func trace(_ line: Int) -> String? {
		guard tracing else { return nil }
		var found: String?
		for entry in traced where line >= entry["from"] as? Int ?? 0 && line <= entry["to"] as? Int ?? 0 {
			let act = entry["act"] as? String ?? "read"
			if act == "wrote" { return act }
			if act == "edited" || found == nil { found = act }
		}
		return found
	}

	func tint() {
		guard let layout = layoutManager, let container = textContainer else { return }
		let whole = string as NSString
		guard whole.length > 0 else { return }
		let seen = layout.characterRange(forGlyphRange: layout.glyphRange(forBoundingRect: visibleRect, in: container), actualGlyphRange: nil)
		let range = whole.lineRange(for: seen)
		layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
		layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: range)
		let back = NSRange(location: max(0, range.location - 20000), length: range.location - max(0, range.location - 20000))
		let opened = whole.range(of: "/*", options: [.literal, .backwards], range: back)
		let closed = whole.range(of: "*/", options: [.literal, .backwards], range: back)
		var inside = opened.location != NSNotFound && (closed.location == NSNotFound || closed.location < opened.location)
		var at = range.location
		var passes: [(MutableTree, Query, NSRange)] = []
		let injected = layers.map { ($0.tree, $0.query, NSIntersectionRange($0.range, range)) }
		if Prose.exts.contains(ext) {
			Prose.tones(whole, range, regions()) { layout.addTemporaryAttribute(.foregroundColor, value: $1, forCharacterRange: $0) }
			passes = injected
			at = range.location + range.length
		} else if let tree, let found = Grammar.pair(ext) {
			passes = [(tree, found.1, range)] + injected
			at = range.location + range.length
		}
		for (layer, query, part) in passes where part.length > 0 {
			let cursor = query.execute(in: layer)
			cursor.setRange(part)
			for named in cursor.resolve(with: .init(string: string)).highlights() {
				let lit = NSIntersectionRange(named.range, part)
				if lit.length > 0, let color = Grammar.tone(named.nameComponents) {
					layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: lit)
				}
			}
		}
		while at < range.location + range.length {
			let row = whole.lineRange(for: NSRange(location: at, length: 0))
			if row.length < 4000 {
				inside = Sheet.tones(whole, row, ext, inside) { layout.addTemporaryAttribute(.foregroundColor, value: $1, forCharacterRange: $0) }
			}
			at = row.location + max(1, row.length)
		}
		for change in changes where !change.gone {
			let from = span(change.from)
			let to = span(change.to)
			let lit = NSIntersectionRange(NSRange(location: from.location, length: to.location + to.length - from.location + 1), range)
			if lit.length > 0 {
				layout.addTemporaryAttribute(.backgroundColor, value: Sheet.tone(shade, 0.12), forCharacterRange: lit)
			}
		}
		pair()
	}

	func regions() -> [Prose.Region] {
		if let blocks {
			return blocks
		}
		let whole = string as NSString
		let found = Prose.scan(whole, NSRange(location: 0, length: whole.length), true)
		blocks = found
		return found
	}

	func parse() {
		parsing += 1
		let mine = parsing
		let text = string
		if Prose.exts.contains(ext), (text as NSString).length < 2000000 {
			tree = nil
			let jobs = Prose.fences(regions()).filter { $0.body.length > 0 }.compactMap { region in Grammar.pair(region.lang).map { (region, $0) } }
			guard !jobs.isEmpty else {
				layers = []
				return
			}
			DispatchQueue.global(qos: .userInitiated).async {
				let built = jobs.compactMap { region, pair -> (range: NSRange, tree: MutableTree, query: Query)? in
					let parser = Parser()
					guard (try? parser.setLanguage(pair.0)) != nil else { return nil }
					parser.includedRanges = [NamedRange(name: region.lang, range: region.body).tsRange]
					return parser.parse(text).map { (region.body, $0, pair.1) }
				}
				DispatchQueue.main.async {
					guard mine == self.parsing else { return }
					self.layers = built
					self.tint()
				}
			}
			return
		}
		guard (text as NSString).length < 2000000, let found = Grammar.pair(ext) else {
			tree = nil
			layers = []
			return
		}
		DispatchQueue.global(qos: .userInitiated).async {
			let parser = Parser()
			guard (try? parser.setLanguage(found.0)) != nil, let made = parser.parse(text) else { return }
			DispatchQueue.main.async {
				guard mine == self.parsing else { return }
				self.tree = made
				self.tint()
				var picked: [NSRange: (NamedRange, Int)] = [:]
				if let rules = found.2 {
					let context = Predicate.Context(string: text)
					for match in rules.execute(in: made).resolve(with: context) {
						guard let hit = match.injection(with: context.textProvider) else { continue }
						if let had = picked[hit.range], had.1 >= match.captures.count { continue }
						picked[hit.range] = (hit, match.captures.count)
					}
				}
				let jobs = picked.values.compactMap { hit, _ in Grammar.pair(hit.name).map { (hit, $0) } }
				guard !jobs.isEmpty else {
					self.layers = []
					return
				}
				DispatchQueue.global(qos: .userInitiated).async {
					let built = jobs.compactMap { hit, pair -> (range: NSRange, tree: MutableTree, query: Query)? in
						let parser = Parser()
						guard (try? parser.setLanguage(pair.0)) != nil else { return nil }
						parser.includedRanges = [hit.tsRange]
						return parser.parse(text).map { (hit.range, $0, pair.1) }
					}
					DispatchQueue.main.async {
						guard mine == self.parsing else { return }
						self.layers = built
						self.tint()
					}
				}
			}
		}
	}

	func pair() {
		guard let layout = layoutManager else { return }
		let whole = string as NSString
		let at = selectedRange().location
		let opens: [unichar] = [40, 91, 123]
		let closes: [unichar] = [41, 93, 125]
		for spot in [at - 1, at] where spot >= 0 && spot < whole.length && selectedRange().length == 0 {
			let c = whole.character(at: spot)
			guard let kind = opens.firstIndex(of: c) ?? closes.firstIndex(of: c) else { continue }
			let forward = opens.contains(c)
			var depth = 0
			var seek = spot
			var steps = 0
			while seek >= 0, seek < whole.length, steps < 20000 {
				let d = whole.character(at: seek)
				if d == opens[kind] { depth += forward ? 1 : -1 }
				if d == closes[kind] { depth += forward ? -1 : 1 }
				if depth == 0 {
					for hit in [spot, seek] {
						layout.addTemporaryAttribute(.backgroundColor, value: NSColor.white.withAlphaComponent(0.18), forCharacterRange: NSRange(location: hit, length: 1))
					}
					return
				}
				seek += forward ? 1 : -1
				steps += 1
			}
			return
		}
	}

	func mark(_ list: [[String: Any]]) {
		guard let layout = layoutManager else { return }
		let whole = string as NSString
		let all = NSRange(location: 0, length: whole.length)
		layout.removeTemporaryAttribute(.underlineStyle, forCharacterRange: all)
		layout.removeTemporaryAttribute(.underlineColor, forCharacterRange: all)
		flagged = [:]
		notes = []
		for entry in list.prefix(2000) {
			let line = entry["line"] as? Int ?? 1
			let last = entry["endLine"] as? Int ?? line
			let grave = entry["severity"] as? String != "warning"
			let from = span(line)
			let to = span(last)
			let start = min(from.location + from.length, from.location + max(0, (entry["column"] as? Int ?? 1) - 1))
			let end = max(start + 1, min(to.location + to.length, to.location + max(0, (entry["endColumn"] as? Int ?? 1) - 1)))
			let range = NSRange(location: start, length: min(whole.length, end) - start)
			guard range.length > 0 else { continue }
			layout.addTemporaryAttributes([.underlineStyle: NSUnderlineStyle.thick.rawValue, .underlineColor: Sheet.tone(grave ? 0xf75464 : 0xe8bf6a)], forCharacterRange: range)
			flagged[line] = grave || flagged[line] == true
			notes.append((range, entry["message"] as? String ?? ""))
		}
		gutter?.needsDisplay = true
	}

	func show(_ line: Int, _ end: Int) {
		let first = span(line)
		let range = end > line ? NSRange(location: first.location, length: span(end).location + span(end).length - first.location) : NSRange(location: first.location, length: 0)
		setSelectedRange(range)
		if let scroll = enclosingScrollView, let layout = layoutManager, let container = textContainer {
			let box = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: NSRange(location: first.location, length: 0), actualCharacterRange: nil), in: container)
			scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, box.midY - scroll.contentSize.height / 2)))
			scroll.reflectScrolledClipView(scroll.contentView)
		}
		window?.makeFirstResponder(self)
	}

	func spot() -> (line: Int, end: Int, text: String, column: Int) {
		let range = selectedRange()
		let first = line(range.location)
		let last = line(max(range.location, range.location + range.length - (range.length > 0 ? 1 : 0)))
		let from = starts[first]
		let to = span(last + 1)
		return (first + 1, last + 1, (string as NSString).substring(with: NSRange(location: from, length: to.location + to.length - from)), range.location - from + 1)
	}

	func put(_ range: NSRange, _ text: String, _ select: NSRange? = nil) {
		guard shouldChangeText(in: range, replacementString: text) else { return }
		textStorage?.replaceCharacters(in: range, with: text)
		didChangeText()
		if let select {
			setSelectedRange(select)
		}
	}

	func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int) {
		guard mask.contains(.editedCharacters), !loading else { return }
		let start = range.location
		asked = asked.compactMap { held in
			if held.location + held.length <= start { return held }
			if held.location >= start + range.length - delta { return NSRange(location: held.location + delta, length: held.length) }
			return held.length + delta > 0 ? NSRange(location: min(held.location, start), length: held.length + delta) : nil
		}
		folds = folds.compactMap { fold in
			if fold.location + fold.length <= start { return fold }
			if fold.location >= start + range.length - delta { return NSRange(location: fold.location + delta, length: fold.length) }
			return nil
		}
	}

	func layoutManager(_ layout: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>, properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>, font: NSFont, forGlyphRange range: NSRange) -> Int {
		guard !folds.isEmpty else { return 0 }
		var changed = false
		var own = Array(UnsafeBufferPointer(start: properties, count: range.length))
		for n in 0..<range.length where folds.contains(where: { NSLocationInRange(characterIndexes[n], $0) }) {
			own[n] = .null
			changed = true
		}
		guard changed else { return 0 }
		layout.setGlyphs(glyphs, properties: own, characterIndexes: characterIndexes, font: font, forGlyphRange: range)
		return range.length
	}

	func fold(_ line: Int, _ shut: Bool?) {
		guard let layout = layoutManager else { return }
		let whole = string as NSString
		let head = span(line)
		if let at = folds.firstIndex(where: { $0.location == head.location + head.length }) {
			guard shut != true else { return }
			let range = folds.remove(at: at)
			layout.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
			layout.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
		} else if shut != false {
			func dent(_ n: Int) -> Int? {
				let text = whole.substring(with: span(n))
				return text.contains { $0 != " " && $0 != "\t" } ? text.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } : nil
			}
			guard let own = dent(line) else { return }
			var last = line
			var n = line + 1
			while n <= starts.count {
				if let deep = dent(n) {
					if deep <= own { break }
					last = n
				}
				n += 1
			}
			guard last > line else { return }
			let end = span(last)
			let range = NSRange(location: head.location + head.length, length: end.location + end.length - head.location - head.length)
			folds.append(range)
			if NSIntersectionRange(selectedRange(), range).length > 0 || NSLocationInRange(selectedRange().location, range) {
				setSelectedRange(NSRange(location: range.location, length: 0))
			}
			layout.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
			layout.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
		}
		gutter?.needsDisplay = true
		tint()
	}

	func foldAll(_ shut: Bool) {
		if shut {
			var n = 1
			while n <= starts.count {
				fold(n, true)
				if let made = folds.last, line(made.location) + 1 == n {
					n = line(made.location + made.length) + 2
				} else {
					n += 1
				}
			}
		} else {
			let all = folds
			folds = []
			for range in all {
				layoutManager?.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
				layoutManager?.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
			}
			gutter?.needsDisplay = true
		}
	}

	override func didChangeText() {
		super.didChangeText()
		guard !loading else { return }
		grown = []
		blocks = nil
		index()
		tint()
		settling?.cancel()
		let work = DispatchWorkItem { [weak self] in
			guard let self else { return }
			self.edited(self.string)
		}
		settling = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
		parse()
	}

	override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
		super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
		if !loading, !stillSelecting {
			tint()
			moved()
		}
	}

	override func insertNewline(_ sender: Any?) {
		let whole = string as NSString
		let row = whole.lineRange(for: NSRange(location: selectedRange().location, length: 0))
		let lead = whole.substring(with: row).prefix { $0 == " " || $0 == "\t" }
		super.insertNewline(sender)
		if !lead.isEmpty {
			insertText(String(lead), replacementRange: selectedRange())
		}
	}

	override func insertTab(_ sender: Any?) {
		insertText(["go", "swift", "mk", "makefile", "justfile"].contains(ext) ? "\t" : "    ", replacementRange: selectedRange())
	}

	override func insertText(_ string: Any, replacementRange: NSRange) {
		if let typed = string as? String, spread(typed, false) {
			return
		}
		super.insertText(string, replacementRange: replacementRange)
		guard let typed = string as? String, typed.count == 1, let c = typed.unicodeScalars.first else { return }
		offering?.cancel()
		if typed == "." {
			complete(nil)
		} else if CharacterSet.alphanumerics.contains(c) || typed == "_" {
			let at = selectedRange().location
			let whole = self.string as NSString
			var from = at
			while from > 0, let s = UnicodeScalar(whole.character(at: from - 1)), CharacterSet.alphanumerics.contains(s) || s == "_" { from -= 1 }
			guard at - from >= 2 else { return }
			let work = DispatchWorkItem { [weak self] in self?.complete(nil) }
			offering = work
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
		}
	}

	override func complete(_ sender: Any?) {
		let at = selectedRange().location
		let row = line(at)
		ask("textDocument/completion", string, row, at - starts[row], nil) { [weak self] reply in
			guard let self else { return }
			let items = (reply as? [String: Any])?["items"] as? [[String: Any]] ?? reply as? [[String: Any]] ?? []
			self.offered = items.prefix(400).compactMap { ($0["insertText"] as? String) ?? ($0["label"] as? String) }
			guard !self.offered.isEmpty, self.selectedRange().location == at else { return }
			self.offer(sender)
		}
	}

	func offer(_ sender: Any?) {
		super.complete(sender)
	}

	override func completions(forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String]? {
		let typed = (string as NSString).substring(with: charRange).lowercased()
		index.pointee = -1
		return offered.filter { typed.isEmpty || ($0.lowercased().hasPrefix(typed) && $0.lowercased() != typed) }
	}

	func local(_ at: Int) -> String {
		let whole = string as NSString
		let word = selectionRange(forProposedRange: NSRange(location: at, length: 0), granularity: .selectByWord)
		guard word.length > 0, word.length < 80 else { return "" }
		let name = whole.substring(with: word)
		guard name.range(of: "^[A-Za-z_$][\\w$]*$", options: .regularExpression) != nil, whole.length < 3000000 else { return "" }
		let safe = NSRegularExpression.escapedPattern(for: name)
		guard let every = try? NSRegularExpression(pattern: "\\b" + safe + "\\b"), let declared = try? NSRegularExpression(pattern: "^.*\\b(func|function|fn|def|class|struct|enum|protocol|interface|type|trait|const|let|var|val|static|local)\\s+" + safe + "\\b.*$", options: [.anchorsMatchLines]) else { return "" }
		let all = NSRange(location: 0, length: whole.length)
		let here = line(at)
		var lines: [String] = []
		for match in declared.matches(in: string, range: all).prefix(6) where line(match.range.location) != here {
			lines.append("line \(line(match.range.location) + 1)  " + whole.substring(with: match.range).trimmingCharacters(in: .whitespaces).prefix(140))
		}
		let uses = every.numberOfMatches(in: string, range: all)
		lines.append(name + " · \(uses) " + (uses == 1 ? "use" : "uses") + " in this file")
		return lines.joined(separator: "\n")
	}

	override func mouseMoved(with event: NSEvent) {
		super.mouseMoved(with: event)
		hovering?.cancel()
		Tips.shared.hide()
		let point = convert(event.locationInWindow, from: nil)
		let work = DispatchWorkItem { [weak self] in
			guard let self, let layout = self.layoutManager, let container = self.textContainer else { return }
			let spot = NSPoint(x: point.x - self.textContainerInset.width, y: point.y - self.textContainerInset.height)
			var part: CGFloat = 0
			let at = layout.characterIndex(for: spot, in: container, fractionOfDistanceBetweenInsertionPoints: &part)
			guard at < (self.string as NSString).length, layout.boundingRect(forGlyphRange: NSRange(location: layout.glyphIndexForCharacter(at: at), length: 1), in: container).insetBy(dx: -2, dy: 0).contains(spot) else { return }
			if let note = self.notes.first(where: { NSLocationInRange(at, $0.0) }) {
				Tips.shared.show(note.1)
				return
			}
			let near = self.local(at)
			let row = self.line(at)
			self.ask("textDocument/hover", self.string, row, at - self.starts[row], nil) { reply in
				let contents = (reply as? [String: Any])?["contents"]
				let text = contents as? String ?? (contents as? [String: Any])?["value"] as? String ?? (contents as? [Any])?.compactMap { $0 as? String ?? ($0 as? [String: Any])?["value"] as? String }.joined(separator: "\n") ?? ""
				let said = [String(text.prefix(600)), near].filter { !$0.isEmpty }.joined(separator: "\n")
				if !said.isEmpty {
					Tips.shared.show(said)
				}
			}
		}
		hovering = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
	}

	func declare() {
		let at = selectedRange().location
		let row = line(at)
		ask("textDocument/definition", string, row, at - starts[row], nil) { [weak self] reply in
			guard let first = (reply as? [[String: Any]])?.first ?? reply as? [String: Any], let uri = first["targetUri"] as? String ?? first["uri"] as? String, let url = URL(string: uri) else { return }
			let range = first["targetSelectionRange"] as? [String: Any] ?? first["range"] as? [String: Any]
			self?.go(url.path, (((range?["start"] as? [String: Any])?["line"] as? Int) ?? 0) + 1)
		}
	}

	func tidy(_ done: @escaping (Bool) -> Void) {
		let before = string
		let whole = before as NSString
		ask("textDocument/formatting", before, 0, 0, ["tabSize": 4, "insertSpaces": !before.prefix(4000).contains("\t")]) { [weak self] reply in
			guard let self, let edits = reply as? [[String: Any]], !edits.isEmpty, self.string == before, let storage = self.textStorage else {
				done(false)
				return
			}
			func offset(_ point: [String: Any]?) -> Int {
				let row = min(point?["line"] as? Int ?? 0, self.starts.count - 1)
				return min(whole.length, self.starts[row] + (point?["character"] as? Int ?? 0))
			}
			let sorted = edits.compactMap { edit -> (NSRange, String)? in
				guard let range = edit["range"] as? [String: Any], let text = edit["newText"] as? String else { return nil }
				let from = offset(range["start"] as? [String: Any])
				return (NSRange(location: from, length: max(0, offset(range["end"] as? [String: Any]) - from)), text)
			}.sorted { $0.0.location > $1.0.location }
			guard self.shouldChangeText(in: NSRange(location: 0, length: whole.length), replacementString: nil) else {
				done(false)
				return
			}
			storage.beginEditing()
			for (range, text) in sorted {
				storage.replaceCharacters(in: range, with: text)
			}
			storage.endEditing()
			self.didChangeText()
			done(true)
		}
	}

	@objc func settled(_ sender: NSMenuItem) {
		resolve(sender.tag / 2, sender.tag % 2 == 1)
	}

	func grow() {
		let whole = string as NSString
		let range = selectedRange()
		var next = selectionRange(forProposedRange: range, granularity: .selectByWord)
		if next.length <= range.length {
			var depth = 0
			var from = range.location - 1
			next = NSRange(location: 0, length: whole.length)
			while from >= 0, range.location - from < 100000 {
				let c = whole.character(at: from)
				if c == 41 || c == 93 || c == 125 { depth += 1 }
				if c == 40 || c == 91 || c == 123 {
					if depth == 0 {
						var to = range.location + range.length
						var deep = 0
						while to < whole.length {
							let d = whole.character(at: to)
							if d == 40 || d == 91 || d == 123 { deep += 1 }
							if d == 41 || d == 93 || d == 125 {
								if deep == 0 { break }
								deep -= 1
							}
							to += 1
						}
						let inner = NSRange(location: from + 1, length: max(0, to - from - 1))
						next = inner.length > range.length ? inner : NSRange(location: from, length: min(whole.length, to + 1) - from)
						break
					}
					depth -= 1
				}
				from -= 1
			}
		}
		guard next.length > range.length else { return }
		let kept = grown + [range]
		setSelectedRange(next)
		grown = kept
	}

	func shrink() {
		guard let last = grown.popLast() else { return }
		let kept = grown
		setSelectedRange(last)
		grown = kept
	}

	func toggle() {
		let whole = string as NSString
		let block = rows(selectedRange())
		let mark = Sheet.hashed.contains(ext) || ["py", "rb", "toml", "yaml", "yml"].contains(ext) ? "#" : ext == "sql" || ext == "lua" ? "--" : "//"
		let lines = whole.substring(with: block).components(separatedBy: "\n")
		let live = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
		let on = !live.isEmpty && live.allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix(mark) }
		let out = lines.map { text -> String in
			guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return text }
			let lead = String(text.prefix { $0 == " " || $0 == "\t" })
			let rest = String(text.dropFirst(lead.count))
			if on {
				let cut = rest.dropFirst(mark.count)
				return lead + (cut.hasPrefix(" ") ? String(cut.dropFirst()) : String(cut))
			}
			return lead + mark + " " + rest
		}.joined(separator: "\n")
		put(block, out, NSRange(location: block.location, length: (out as NSString).length - (out.hasSuffix("\n") ? 1 : 0)))
	}

	func shift(_ down: Bool) {
		let whole = string as NSString
		let block = rows(selectedRange())
		let chosen = selectedRange()
		if down {
			guard block.location + block.length < whole.length else { return }
			let next = whole.lineRange(for: NSRange(location: block.location + block.length, length: 0))
			var moving = whole.substring(with: block)
			var other = whole.substring(with: next)
			if !other.hasSuffix("\n") {
				other += "\n"
				moving = String(moving.dropLast())
			}
			put(NSRange(location: block.location, length: block.length + next.length), other + moving, NSRange(location: chosen.location + (other as NSString).length, length: chosen.length))
		} else {
			guard block.location > 0 else { return }
			let before = whole.lineRange(for: NSRange(location: block.location - 1, length: 0))
			var moving = whole.substring(with: block)
			var other = whole.substring(with: before)
			if !moving.hasSuffix("\n") {
				moving += "\n"
				other = String(other.dropLast())
			}
			put(NSRange(location: before.location, length: before.length + block.length), moving + other, NSRange(location: chosen.location - before.length, length: chosen.length))
		}
	}

	func more(_ all: Bool) {
		let whole = string as NSString
		var ranges = selectedRanges.map { $0.rangeValue }
		if ranges.count == 1, ranges[0].length == 0 {
			setSelectedRange(selectionRange(forProposedRange: ranges[0], granularity: .selectByWord))
			return
		}
		guard let first = ranges.first, first.length > 0 else { return }
		let word = whole.substring(with: first)
		var from = all ? 0 : (ranges.last.map { $0.location + $0.length } ?? 0)
		while from < whole.length {
			let hit = whole.range(of: word, options: .literal, range: NSRange(location: from, length: whole.length - from))
			guard hit.location != NSNotFound else { break }
			if !ranges.contains(where: { NSEqualRanges($0, hit) }) {
				ranges.append(hit)
				if !all { break }
			}
			from = hit.location + hit.length
		}
		setSelectedRanges(ranges.sorted { $0.location < $1.location }.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: false)
		if let last = ranges.last, !all {
			scrollRangeToVisible(last)
		}
	}

	override func mouseDown(with event: NSEvent) {
		if event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, isEditable {
			let at = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
			if selectedRange().length == 0, at != selectedRange().location, !carets.contains(at) {
				carets.append(at)
				needsDisplay = true
			}
			return
		}
		carets = []
		super.mouseDown(with: event)
	}

	func spread(_ text: String, _ back: Bool) -> Bool {
		guard !carets.isEmpty, selectedRange().length == 0, let storage = textStorage else { return false }
		let own = selectedRange().location
		let points = Array(Set(carets + [own])).sorted().filter { !back || $0 > 0 }
		let ranges = points.map { back ? NSRange(location: $0 - 1, length: 1) : NSRange(location: $0, length: 0) }
		guard !ranges.isEmpty, shouldChangeText(inRanges: ranges.map { NSValue(range: $0) }, replacementStrings: ranges.map { _ in text }) else { return true }
		storage.beginEditing()
		for range in ranges.reversed() {
			storage.replaceCharacters(in: range, with: text)
		}
		storage.endEditing()
		let step = back ? -1 : (text as NSString).length
		let moved = points.enumerated().map { $1 + step * ($0 + 1) }
		let kept = points.firstIndex(of: own).map { moved[$0] } ?? moved[0]
		didChangeText()
		setSelectedRange(NSRange(location: kept, length: 0))
		carets = moved.filter { $0 != kept }
		needsDisplay = true
		return true
	}

	override func deleteBackward(_ sender: Any?) {
		if !spread("", true) {
			super.deleteBackward(sender)
		}
	}

	override func draw(_ dirtyRect: NSRect) {
		super.draw(dirtyRect)
		guard let layout = layoutManager, let container = textContainer else { return }
		let whole = string as NSString
		for held in asked where held.location + held.length <= whole.length {
			let box = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: whole.lineRange(for: held), actualCharacterRange: nil), in: container)
			let frame = NSRect(x: textContainerInset.width + 1, y: box.minY + textContainerInset.height, width: max(40, min(box.width, visibleRect.width - textContainerInset.width * 2 - 4)), height: box.height).offsetBy(dx: visibleRect.minX, dy: 0)
			let path = NSBezierPath(roundedRect: frame.insetBy(dx: 0, dy: 0.5), xRadius: 6, yRadius: 6)
			path.setLineDash([4, 3], count: 2, phase: 0)
			path.lineWidth = 1.2
			Sheet.tone(0xef8221, 0.9).setStroke()
			path.stroke()
		}
		guard !carets.isEmpty else { return }
		NSColor.white.setFill()
		let size = (string as NSString).length
		for at in carets where at <= size {
			let glyph = layout.glyphIndexForCharacter(at: min(at, max(0, size - 1)))
			var box = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: size == 0 ? 0 : 1), in: container)
			if at == size, size > 0 {
				box.origin.x = box.maxX
			}
			NSRect(x: box.minX + textContainerInset.width, y: box.minY + textContainerInset.height, width: 1.5, height: box.height).fill()
		}
	}

	func top() -> Int {
		guard let layout = layoutManager, let container = textContainer else { return 1 }
		return line(layout.characterIndex(for: NSPoint(x: 1, y: max(0, visibleRect.minY - textContainerInset.height + 2)), in: container, fractionOfDistanceBetweenInsertionPoints: nil)) + 1
	}

	func rise(_ line: Int) {
		guard let scroll = enclosingScrollView, let layout = layoutManager, let container = textContainer else { return }
		let box = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: NSRange(location: span(line).location, length: 0), actualCharacterRange: nil), in: container)
		scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX, y: max(0, box.minY)))
		scroll.reflectScrolledClipView(scroll.contentView)
	}

	override func menu(for event: NSEvent) -> NSMenu? {
		let menu = NSMenu()
		build(menu)
		return menu
	}

	func search(_ action: NSTextFinder.Action) {
		let item = NSMenuItem()
		item.tag = action.rawValue
		performTextFinderAction(item)
	}

	override func keyDown(with event: NSEvent) {
		let held = event.modifierFlags.intersection([.command, .control, .option, .shift])
		let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
		let code = event.keyCode
		let whole = string as NSString
		let range = selectedRange()
		let row = rows(range)
		switch (held, key, code) {
		case ([.command], "d", _):
			let text = whole.substring(with: row)
			put(NSRange(location: row.location + row.length, length: 0), text.hasSuffix("\n") ? text : "\n" + text, NSRange(location: range.location + (text as NSString).length + (text.hasSuffix("\n") ? 0 : 1), length: range.length))
		case ([.command], "y", _), ([.command], _, 51):
			put(row, "", NSRange(location: min(row.location, whole.length - row.length), length: 0))
		case ([.option, .shift], _, 126), ([.command, .shift], _, 126):
			shift(false)
		case ([.option, .shift], _, 125), ([.command, .shift], _, 125):
			shift(true)
		case ([.option], _, 126):
			grow()
		case ([.option], _, 125):
			shrink()
		case ([.command], "/", _):
			toggle()
		case ([.command, .option], "/", _):
			let text = whole.substring(with: range)
			let on = text.hasPrefix("/*") && text.hasSuffix("*/") && text.count >= 4
			let out = on ? String(text.dropFirst(2).dropLast(2)) : "/*" + text + "*/"
			put(range, out, NSRange(location: range.location, length: (out as NSString).length))
		case ([.shift], _, 36):
			let end = span(line(range.location + range.length) + 1)
			let lead = whole.substring(with: end).prefix { $0 == " " || $0 == "\t" }
			put(NSRange(location: end.location + end.length, length: 0), "\n" + lead, NSRange(location: end.location + end.length + 1 + lead.count, length: 0))
		case ([.command, .option], _, 36):
			let head = span(line(range.location) + 1)
			let lead = whole.substring(with: head).prefix { $0 == " " || $0 == "\t" }
			put(NSRange(location: head.location, length: 0), lead + "\n", NSRange(location: head.location + lead.count, length: 0))
		case ([.command], _, 36):
			put(range, "\n", NSRange(location: range.location, length: 0))
		case ([.control, .shift], "j", _):
			let first = span(line(range.location) + 1)
			let last = span(max(line(range.location) + 2, line(range.location + range.length) + 1))
			guard last.location > first.location else { return }
			let all = NSRange(location: first.location, length: last.location + last.length - first.location)
			let parts = whole.substring(with: all).components(separatedBy: "\n")
			let joined = parts.enumerated().map { $0 == 0 ? $1.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) : $1.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
			put(all, joined, NSRange(location: first.location + (parts[0].replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) as NSString).length, length: 0))
		case ([.command, .shift], "u", _):
			let word = range.length > 0 ? range : selectionRange(forProposedRange: range, granularity: .selectByWord)
			let text = whole.substring(with: word)
			put(word, text == text.uppercased() ? text.lowercased() : text.uppercased(), range)
		case ([.control, .option], "i", _):
			let lines = whole.substring(with: row).components(separatedBy: "\n")
			let above = row.location > 0 ? whole.substring(with: whole.lineRange(for: NSRange(location: row.location - 1, length: 0))) : ""
			var lead = String(above.prefix { $0 == " " || $0 == "\t" })
			if above.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("{") || above.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(":") {
				lead += lead.contains("\t") || ["go", "swift"].contains(ext) ? "\t" : "    "
			}
			let out = lines.map { $0.trimmingCharacters(in: .whitespaces).isEmpty ? $0 : lead + $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
			put(row, out, NSRange(location: row.location, length: 0))
		case ([.command, .option], "l", _):
			tidied()
		case ([.command], "r", _):
			search(.showReplaceInterface)
		case ([], _, 99), ([.command], "g", _):
			search(.nextMatch)
		case ([.shift], _, 99), ([.command, .shift], "g", _):
			search(.previousMatch)
		case ([.control], "g", _):
			more(false)
		case ([.control, .command], "g", _):
			more(true)
		case ([.control], "-", _):
			fold(line(range.location) + 1, true)
		case ([.control], "=", _):
			fold(line(range.location) + 1, false)
		case ([.control, .shift], "-", _), ([.control, .shift], "_", _):
			foldAll(true)
		case ([.control, .shift], "=", _), ([.control, .shift], "+", _):
			foldAll(false)
		default:
			if !carets.isEmpty, (code >= 123 && code <= 126) || code == 53 {
				carets = []
				needsDisplay = true
			}
			super.keyDown(with: event)
		}
	}
}

final class Sight: ObservableObject {
	@Published var path = ""
	@Published var text = ""
	@Published var kind = ""
	@Published var media = ""
	@Published var zoom = 1.0
	@Published var vitals = ""
	var held: (String, Date, NSImage?) = ("", .distantPast, nil)

	func picture() -> NSImage? {
		let changed = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
		if held.0 != path || held.1 != changed {
			held = (path, changed, NSImage(contentsOfFile: path))
		}
		return held.2
	}
}

struct Reel: View {
	let path: String
	@State private var player = AVPlayer()

	var body: some View {
		VideoPlayer(player: player)
			.onAppear { player.replaceCurrentItem(with: AVPlayerItem(url: URL(fileURLWithPath: path))) }
			.onChange(of: path) { _, next in player.replaceCurrentItem(with: AVPlayerItem(url: URL(fileURLWithPath: next))) }
			.onDisappear { player.pause() }
	}
}

struct Paper: NSViewRepresentable {
	let path: String

	func makeNSView(context: Context) -> PDFView {
		let view = PDFView()
		view.autoScales = true
		view.backgroundColor = Sheet.tone(0x1e1f22)
		return view
	}

	func updateNSView(_ view: PDFView, context: Context) {
		if view.document?.documentURL?.path != path {
			view.document = PDFDocument(url: URL(fileURLWithPath: path))
		}
	}
}

final class Aim {
	var x = 0.0
	var y = 0.0
	var toX = 0.0
	var toY = 0.0
	var last = Date()
}

struct Idle: View {
	@ObservedObject var sight: Sight
	@State private var aim = Aim()
	@State private var start = Date()
	static let owl: Image = {
		let side = 160
		guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
			return Image(nsImage: NSApp.applicationIconImage)
		}
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
		NSApp.applicationIconImage.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
		NSGraphicsContext.restoreGraphicsState()
		return rep.cgImage.map { Image(decorative: $0, scale: 1) } ?? Image(nsImage: NSApp.applicationIconImage)
	}()

	static func shade(_ hex: Int, _ alpha: Double) -> GraphicsContext.Shading {
		.color(Color(nsColor: Sheet.tone(hex, CGFloat(alpha))))
	}

	static func sky(_ context: GraphicsContext, _ size: CGSize, _ t: Double) {
		let layers: [(period: Double, reverse: Bool, opacity: Double, dots: [(w: CGFloat, h: CGFloat, fx: CGFloat, fy: CGFloat, d: CGFloat, hex: Int, alpha: Double)])] = [
			(120, false, 1, [(190, 170, 0.2, 0.3, 1.5, 0xffffff, 0.7), (130, 210, 0.7, 0.6, 1, 0xfbb168, 0.8)]),
			(80, true, 0.7, [(310, 260, 0.4, 0.8, 2, 0x78beff, 0.6), (90, 120, 0.85, 0.15, 1, 0xffffff, 0.5)]),
			(50, false, 0.6, [(520, 440, 0.55, 0.45, 3, 0xef8221, 0.5)]),
		]
		for layer in layers {
			let run = t.truncatingRemainder(dividingBy: layer.period) / layer.period
			let p = CGFloat(layer.reverse ? 1 - run : run)
			var g = context
			g.opacity = layer.opacity
			g.translateBy(x: size.width / 2, y: size.height / 2)
			g.rotate(by: .degrees(8 * Double(p)))
			g.translateBy(x: -size.width / 2 - 0.24 * size.width * p, y: -size.height / 2 + 0.18 * size.height * p)
			for dot in layer.dots {
				var path = Path()
				var y = -size.height / 2 + dot.fy * dot.h
				while y < size.height * 1.5 {
					var x = -size.width / 2 + dot.fx * dot.w
					while x < size.width * 1.5 {
						path.addEllipse(in: CGRect(x: x - dot.d / 2, y: y - dot.d / 2, width: dot.d, height: dot.d))
						x += dot.w
					}
					y += dot.h
				}
				g.fill(path, with: shade(dot.hex, dot.alpha))
			}
		}
	}

	static func floor(_ context: GraphicsContext, _ size: CGSize, _ t: Double) {
		let tilt = 74.0 * Double.pi / 180
		let deep = Double(size.height) * 0.52
		let base = Double(size.height) * 1.08
		let cx = Double(size.width) / 2
		let cy = Double(size.height) / 2
		func at(_ x: Double, _ d: Double) -> CGPoint {
			let k = 900 / (900 + d * sin(tilt))
			return CGPoint(x: cx + (x - cx) * k, y: cy + (base - d * cos(tilt) - cy) * k)
		}
		func fade(_ d: Double) -> Double {
			max(0, min(1, (0.85 - d / deep) / 0.75)) * 0.5 * 0.35
		}
		let wide = Double(size.width)
		var k = -Double(Int(wide / 60))
		while k * 60 <= wide {
			let x = cx + k * 60
			for part in 0..<10 {
				let from = deep * Double(part) / 10
				let to = deep * Double(part + 1) / 10
				var line = Path()
				line.move(to: at(x, from))
				line.addLine(to: at(x, to))
				context.stroke(line, with: shade(0xef8221, fade((from + to) / 2)), lineWidth: 1)
			}
			k += 1
		}
		var d = 60 - t.truncatingRemainder(dividingBy: 4) / 4 * 60
		while d < deep {
			var line = Path()
			line.move(to: at(cx - wide, d))
			line.addLine(to: at(cx + wide, d))
			context.stroke(line, with: shade(0x78a0ff, fade(d)), lineWidth: 1)
			d += 60
		}
	}

	static func tunnel(_ context: GraphicsContext, _ size: CGSize, _ t: Double, _ aim: Aim) {
		let side = min(size.width, size.height) * 0.18
		for n in 0..<8 {
			let p = (t + Double(n) * 1.5).truncatingRemainder(dividingBy: 12) / 12
			let alpha = p < 0.15 ? p / 0.15 * 0.55 : 0.55 * (1 - (p - 0.15) / 0.85)
			let scale = CGFloat(0.2 + 8.8 * p)
			var g = context
			g.translateBy(x: size.width / 2 + CGFloat(aim.x * 60), y: size.height * 0.44 + CGFloat(aim.y * 60))
			g.rotate(by: .degrees(120 * p))
			g.scaleBy(x: scale, y: scale)
			let box = CGRect(x: -side / 2, y: -side / 2, width: side, height: side)
			let round = n % 2 == 0
			g.stroke(round ? Path(ellipseIn: box) : Path(roundedRect: box, cornerRadius: side * 0.28), with: shade(round ? 0xef8221 : 0x8caaff, alpha * 0.9), lineWidth: 1 / scale)
		}
	}

	static func core(_ context: GraphicsContext, _ size: CGSize, _ t: Double, _ aim: Aim, _ owl: GraphicsContext.ResolvedImage) {
		let s = Double(min(size.width, size.height)) * 0.38
		let cx = Double(size.width) / 2
		let cy = Double(size.height) * 0.44
		let degree = Double.pi / 180
		let yaw = aim.x * 34 * degree
		let pitch = -aim.y * 34 * degree
		func place(_ x: Double, _ y: Double, _ z: Double) -> (CGPoint, Double) {
			let x1 = x * cos(yaw) + z * sin(yaw)
			let z1 = -x * sin(yaw) + z * cos(yaw)
			let y2 = y * cos(pitch) - z1 * sin(pitch)
			let z2 = y * sin(pitch) + z1 * cos(pitch)
			let k = 900 / (900 - z2)
			return (CGPoint(x: cx + x1 * k, y: cy + y2 * k), k)
		}
		func plane(_ x: Double, _ y: Double, _ z: Double, _ spin: Double, _ tilt: Double) -> (Double, Double, Double) {
			let xs = x * cos(spin) - y * sin(spin)
			let ys = x * sin(spin) + y * cos(spin)
			return (xs, ys * cos(tilt) - z * sin(tilt), ys * sin(tilt) + z * cos(tilt))
		}
		func ring(_ r: Double, _ spin: Double, _ tilt: Double, _ hex: Int, _ alpha: Double, _ dash: [CGFloat]) {
			var path = Path()
			for i in 0...120 {
				let a = Double(i) / 120 * 2 * Double.pi
				let q = plane(r * cos(a), r * sin(a), 0, spin, tilt)
				let point = place(q.0, q.1, q.2).0
				if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
			}
			context.stroke(path, with: shade(hex, alpha), style: StrokeStyle(lineWidth: 1, dash: dash))
		}
		ring(s / 2, t / 40 * 2 * Double.pi, 0, 0xef8221, 0.45, [4, 4])
		ring(s / 2 * 1.28, t / 26 * 2 * Double.pi, 64 * degree, 0xfbb168, 0.3, [1, 3])
		ring(s / 2 * 1.6, -t / 38 * 2 * Double.pi, 64 * degree, 0x8caaff, 0.28, [])
		let spin = t / 30 * 2 * Double.pi
		for n in 0..<6 {
			let a = Double(n) * Double.pi / 3
			let q = plane(0.87 * s * cos(a), 0.87 * s * sin(a), 0, spin, 64 * degree)
			let (point, k) = place(q.0, q.1, q.2)
			let side = CGFloat(0.2 * s * k)
			var g = context
			g.opacity = 0.8
			g.draw(owl, in: CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side))
		}
		let far = -t / 55 * 2 * Double.pi
		let spots: [(Double, Double, Double)] = [(-0.46, -0.04, 12), (0.38, -0.06, 17), (-0.04, -0.47, 9), (-0.04, 0.40, 21)]
		let corners: [(Double, Double, Double)] = [(-1, -1, -1), (1, -1, -1), (1, 1, -1), (-1, 1, -1), (-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1)]
		let edges: [(Int, Int, Bool)] = [(0, 1, true), (1, 5, true), (5, 4, true), (4, 0, true), (3, 2, true), (2, 6, true), (6, 7, true), (7, 3, true), (0, 3, false), (1, 2, false), (5, 6, false), (4, 7, false)]
		let half = 0.06 * s
		for spot in spots {
			let ax = t / spot.2 * 2 * Double.pi
			let ay = t / spot.2 * 4 * Double.pi
			let points: [CGPoint] = corners.map { corner in
				let y1 = corner.1 * cos(ax) - corner.2 * sin(ax)
				let z1 = corner.1 * sin(ax) + corner.2 * cos(ax)
				let x2 = corner.0 * cos(ay) + z1 * sin(ay)
				let z2 = -corner.0 * sin(ay) + z1 * cos(ay)
				let q = plane(spot.0 * 2.56 * s + x2 * half, spot.1 * 2.56 * s + y1 * half, z2 * half, far, 64 * degree)
				return place(q.0, q.1, q.2).0
			}
			for edge in edges {
				var line = Path()
				line.move(to: points[edge.0])
				line.addLine(to: points[edge.1])
				context.stroke(line, with: edge.2 ? shade(0xef8221, 0.7) : shade(0x8cc8ff, 0.6), lineWidth: 1)
			}
		}
		let (middle, k) = place(0, 0, 40)
		let body = 0.56 * s * k
		for delay in [2.0, 4.0, 0.0] {
			let p = (t + delay).truncatingRemainder(dividingBy: 6) / 6
			let side = CGFloat(body * (1 + 2.4 * p))
			var g = context
			g.opacity = 0.45 * (1 - p)
			g.draw(owl, in: CGRect(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side))
		}
		let side = CGFloat(body * (1 + 0.05 * (0.5 - 0.5 * cos(t / 6 * 2 * Double.pi))))
		context.draw(owl, in: CGRect(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side))
	}

	var body: some View {
		GeometryReader { box in
			ZStack(alignment: .bottom) {
				TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
					Canvas { context, size in
						let step = timeline.date.timeIntervalSince(aim.last)
						let ease = 1 - exp(-max(0, step) / 0.18)
						aim.x += (aim.toX - aim.x) * ease
						aim.y += (aim.toY - aim.y) * ease
						aim.last = timeline.date
						let t = timeline.date.timeIntervalSince(start)
						let reach = Double(hypot(max(size.width / 2, size.width / 2), max(size.height * 0.44, size.height * 0.56)))
						context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [Color(nsColor: Sheet.tone(0x262a33)), Color(nsColor: Sheet.tone(0x15161a))]), center: CGPoint(x: size.width / 2, y: size.height * 0.44), startRadius: 0, endRadius: CGFloat(reach * 0.6)))
						Idle.sky(context, size, t)
						Idle.floor(context, size, t)
						Idle.tunnel(context, size, t, aim)
						Idle.core(context, size, t, aim, context.resolve(Idle.owl))
					}
				}
				VStack(spacing: 4) {
					Text("Slyed").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.white.opacity(0.9))
					Text("See every change before it lands").font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.5))
					Text("Open a file from the sidebar · ⌘K to search").font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.5))
					Text(sight.vitals).font(.system(size: 10)).monospacedDigit().foregroundStyle(Color.white.opacity(0.35))
				}
				.padding(.bottom, box.size.height * 0.09)
				.allowsHitTesting(false)
			}
			.onContinuousHover { phase in
				if case .active(let point) = phase {
					aim.toX = Double(point.x / max(box.size.width, 1)) - 0.5
					aim.toY = Double(point.y / max(box.size.height, 1)) - 0.5
				}
			}
		}
	}
}

struct Stage: View {
	@ObservedObject var sight: Sight
	let web: WKWebView
	let shown: Bool

	func picture(_ image: NSImage?) -> some View {
		GeometryReader { box in
			ScrollView([.horizontal, .vertical]) {
				if let image {
					Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
						.frame(width: min(box.size.width * 0.94, max(image.size.width, box.size.width * 0.3)) * sight.zoom)
						.frame(minWidth: box.size.width, minHeight: box.size.height)
				}
			}
		}
	}

	var body: some View {
		ZStack {
			Color(red: 0.118, green: 0.122, blue: 0.133)
			Web(view: web).opacity(sight.kind == "html" || sight.kind == "markdown" ? 1 : 0).allowsHitTesting(sight.kind == "html" || sight.kind == "markdown")
			if shown {
				if sight.media == "image" {
					picture(sight.picture())
				} else if sight.kind == "svg" {
					picture(NSImage(data: Data(sight.text.utf8)))
				} else if sight.media == "pdf" {
					Paper(path: sight.path)
				} else if sight.media == "video" || sight.media == "audio" {
					Reel(path: sight.path)
				} else if sight.kind != "html" && sight.kind != "markdown" {
					Idle(sight: sight)
				}
			}
		}
	}
}

struct Enlarger: View {
	@ObservedObject var sight: Sight
	let model: Model
	@State private var over = false

	func key(_ title: String, _ tip: String, _ action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Text(title).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.fg)
				.padding(.horizontal, 7).padding(.vertical, 3).contentShape(Rectangle())
		}
		.buttonStyle(.plain).focusable(false).tip(tip)
	}

	var body: some View {
		HStack(spacing: 0) {
			key("−", "Zoom the preview out") { model.enlarge(-0.05) }
			key("\(Int((sight.zoom * 100).rounded()))%", "Zoom of this kind of preview, click to reset") { model.enlarge(0) }
			key("+", "Zoom the preview in") { model.enlarge(0.05) }
		}
		.background(Capsule().fill(Color(red: 0.118, green: 0.122, blue: 0.133).opacity(0.9)))
		.overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
		.opacity(over ? 1 : 0.4)
		.onHover { over = $0 }
		.padding(.trailing, 16).padding(.bottom, 12)
	}
}

struct Zoomer: View {
	@ObservedObject var pulse: Pulse
	let model: Model
	@State private var over = false

	func key(_ title: String, _ tip: String, _ action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Text(title).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.fg)
				.padding(.horizontal, 7).padding(.vertical, 3).contentShape(Rectangle())
		}
		.buttonStyle(.plain).focusable(false).tip(tip)
	}

	var body: some View {
		HStack(spacing: 6) {
			if pulse.cursor.contains(" selected") {
				Button(action: { model.remark() }) {
					Image(systemName: "text.bubble").font(.system(size: 13.2)).foregroundStyle(Ink.fg)
						.frame(width: 22.2, height: 20.2).contentShape(Capsule())
				}
				.buttonStyle(.plain).focusable(false).tip("Comment on the selected lines and send it to the agent with the file and line range, ⇧⌘M")
				.background(Capsule().fill(Color(red: 0.118, green: 0.122, blue: 0.133).opacity(0.9)))
				.overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
				.opacity(over ? 1 : 0.4)
			}
			HStack(spacing: 0) {
				key("−", "Zoom out, ⌘−") { model.magnify(-0.05) }
				key("\(Int((pulse.zoom * 100).rounded()))%", "Zoom of this file type, click to reset") { model.magnify(0) }
				key("+", "Zoom in, ⌘+") { model.magnify(0.05) }
			}
			.background(Capsule().fill(Color(red: 0.118, green: 0.122, blue: 0.133).opacity(0.9)))
			.overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
			.opacity(over ? 1 : 0.4)
		}
		.onHover { over = $0 }
		.padding(.trailing, 16).padding(.bottom, 12)
	}
}

struct Native: NSViewRepresentable {
	let view: NSView
	func makeNSView(context: Context) -> NSView { view }
	func updateNSView(_ view: NSView, context: Context) {}
}

struct Web: NSViewRepresentable {
	let view: WKWebView
	func makeNSView(context: Context) -> WKWebView { view }
	func updateNSView(_ view: WKWebView, context: Context) {}
}

enum Ink {
	static let fg = Color.white.opacity(0.92)
	static let dim = Color.white.opacity(0.6)
	static let line = Color.white.opacity(0.08)
	static let hover = Color.white.opacity(0.1)
	static var accent = Color(red: 0.706, green: 0.388, blue: 0.184)
	static let pane = Color.black.opacity(0.28)
}

func copy(_ text: String) {
	NSPasteboard.general.clearContents()
	NSPasteboard.general.setString(text, forType: .string)
}

final class Tips: ObservableObject {
	static let shared = Tips()
	@Published var text = ""
	@Published var at = CGPoint.zero
	var wait: Timer?

	func show(_ text: String) {
		wait?.invalidate()
		wait = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in
			guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
			let point = window.mouseLocationOutsideOfEventStream
			self.at = CGPoint(x: point.x, y: window.frame.height - point.y)
			self.text = text
		}
	}

	func hide() {
		wait?.invalidate()
		text = ""
	}
}

struct Tipped: ViewModifier {
	let text: String

	func body(content: Content) -> some View {
		content.onHover { over in
			if over && !text.isEmpty {
				Tips.shared.show(text)
			} else {
				Tips.shared.hide()
			}
		}
	}
}

struct Movable: ViewModifier {
	@State private var at = CGSize.zero
	@State private var from = CGSize.zero

	func body(content: Content) -> some View {
		content.offset(at).gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global).onChanged { drag in
			at = CGSize(width: from.width + drag.translation.width, height: from.height + drag.translation.height)
		}.onEnded { _ in from = at })
	}
}

extension View {
	func tip(_ text: String) -> some View {
		modifier(Tipped(text: text))
	}

	func movable() -> some View {
		modifier(Movable())
	}
}

struct Bubble: View {
	@ObservedObject var tips = Tips.shared

	var body: some View {
		GeometryReader { box in
			if !tips.text.isEmpty {
				Text(tips.text).font(.system(size: 11)).foregroundStyle(Ink.fg).lineLimit(3)
					.padding(.horizontal, 8).padding(.vertical, 4)
					.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
					.overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Ink.line, lineWidth: 1))
					.frame(maxWidth: 360, alignment: .leading)
					.fixedSize()
					.position(x: min(max(tips.at.x, 190), box.size.width - 190), y: tips.at.y + 26 > box.size.height - 20 ? tips.at.y - 22 : tips.at.y + 26)
					.transition(.opacity)
			}
		}
		.allowsHitTesting(false)
		.animation(.easeOut(duration: 0.12), value: tips.text)
	}
}

struct Icon: View {
	let name: String
	var on = false
	var tint = Ink.accent
	var size = 12.0
	let tip: String
	let action: () -> Void
	@State private var over = false

	var body: some View {
		Button(action: action) {
			Image(systemName: name).font(.system(size: size * 1.1))
				.foregroundStyle(on ? tint : over ? Color.white : Ink.dim)
				.frame(width: size * 1.1 + 9, height: size * 1.1 + 7)
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain).focusable(false)
		.onHover { over = $0 }
		.tip(tip)
	}
}

struct Tally: View {
	let count: Int

	var body: some View {
		if count > 0 {
			Text("\(count)").font(.system(size: 8, weight: .bold)).monospacedDigit().foregroundStyle(Color.white)
				.padding(.horizontal, 3).background(Capsule().fill(Ink.accent)).offset(x: 3, y: -2).allowsHitTesting(false)
		}
	}
}

struct Toggles<Content: View>: View {
	@ViewBuilder let content: () -> Content

	var body: some View {
		HStack(spacing: 0) { content() }
			.padding(.horizontal, 2).padding(.vertical, 1)
			.background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
			.overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.line, lineWidth: 1))
	}
}

struct Badge: View {
	let text: String
	let color: Color
	var scale = 1.0

	var body: some View {
		Image(systemName: text == "reads" ? "eye" : text == "writes" ? "square.and.pencil" : text == "edits" ? "pencil" : "circle").font(.system(size: 9 * scale, weight: .semibold)).foregroundStyle(color)
			.frame(width: 16 * scale, height: 14 * scale).background(Capsule().fill(color.opacity(0.18))).tip(text)
	}
}

struct Counts: View {
	let added: Int
	let removed: Int

	var body: some View {
		(Text(added > 0 ? "↑\(added)" : "").foregroundColor(Color(red: 0.42, green: 0.78, blue: 0.56)) + Text(added > 0 && removed > 0 ? " " : "") + Text(removed > 0 ? "↓\(removed)" : "").foregroundColor(Color(red: 1, green: 0.49, blue: 0.43)))
			.font(.system(size: 10, weight: .medium)).monospacedDigit().fixedSize()
	}
}

struct Meter: Identifiable, Equatable {
	let id: String
	let value: String
	let part: Double
	let color: Color
}

struct Meters: View {
	let meters: [Meter]
	let account: String
	let scale: Double

	var body: some View {
		let parts = account.components(separatedBy: " · ")
		let letters = parts[0].split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
		VStack(alignment: .leading, spacing: 8) {
			if !account.isEmpty {
				HStack(spacing: 8) {
					Text(letters).font(.system(size: 10 * scale, weight: .bold)).foregroundStyle(Color.white)
						.frame(width: 24 * scale, height: 24 * scale)
						.background(Circle().fill(LinearGradient(colors: [Ink.accent, Ink.accent.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)))
					VStack(alignment: .leading, spacing: 0) {
						Text(parts[0]).font(.system(size: 12 * scale, weight: .semibold)).lineLimit(1)
						if parts.count > 1 {
							Text(parts[1]).font(.system(size: 10 * scale)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
						}
					}
					Spacer(minLength: 0)
				}
				.tip("The Claude account that is signed in")
			}
			Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 5) {
				ForEach(meters) { meter in
					GridRow {
						Text(meter.id).font(.system(size: 10 * scale)).foregroundStyle(Ink.dim)
						GeometryReader { box in
							ZStack(alignment: .leading) {
								Capsule().fill(Ink.hover)
								Capsule().fill(LinearGradient(colors: [meter.color.opacity(0.6), meter.color], startPoint: .leading, endPoint: .trailing))
									.frame(width: max(4, box.size.width * min(1, max(0, meter.part))))
									.shadow(color: meter.color.opacity(0.6), radius: 3)
							}
						}
						.frame(height: 4)
						Text(meter.value + "%").font(.system(size: 10 * scale, weight: .semibold)).monospacedDigit().gridColumnAlignment(.trailing)
					}
					.tip(meter.id + " " + meter.value + "%")
				}
			}
		}
		.padding(10)
	}
}

struct Markdown: View {
	let text: String
	var base = ""
	var scale = 1.0

	struct Block: Identifiable {
		let id: Int
		let kind: String
		let mark: String
		let text: String
	}

	var blocks: [Block] {
		var out: [Block] = []
		var code: [String]?
		for raw in text.components(separatedBy: "\n") {
			let line = raw.trimmingCharacters(in: .whitespaces)
			if line.hasPrefix("```") {
				if let lines = code {
					out.append(Block(id: out.count, kind: "code", mark: "", text: lines.joined(separator: "\n")))
					code = nil
				} else {
					code = []
				}
				continue
			}
			if code != nil {
				code?.append(raw)
				continue
			}
			if line.isEmpty { continue }
			if line.hasPrefix("|"), line.hasSuffix("|") {
				if line.contains(where: { $0.isLetter || $0.isNumber }) {
					out.append(Block(id: out.count, kind: "row", mark: "", text: String(line.dropFirst().dropLast())))
				}
				continue
			}
			if let found = line.firstMatch(of: #/^#{1,6}\s+(.*)$/#) {
				out.append(Block(id: out.count, kind: "head", mark: "", text: String(found.1)))
			} else if line.hasPrefix("**"), line.hasSuffix("**"), line.count > 4, !line.dropFirst(2).dropLast(2).contains("**") {
				out.append(Block(id: out.count, kind: "head", mark: "", text: String(line.dropFirst(2).dropLast(2))))
			} else if let found = line.firstMatch(of: #/^(Q\d+)[,:.]?\s*(.*)$/#) {
				out.append(Block(id: out.count, kind: "ask", mark: String(found.1), text: String(found.2)))
			} else if let found = line.firstMatch(of: #/^(\d+)[.)]\s+(.*)$/#) {
				out.append(Block(id: out.count, kind: "item", mark: String(found.1) + ".", text: String(found.2)))
			} else if let found = line.firstMatch(of: #/^[-*·•]\s+(.*)$/#) {
				out.append(Block(id: out.count, kind: "item", mark: "•", text: String(found.1)))
			} else {
				out.append(Block(id: out.count, kind: "text", mark: "", text: line))
			}
		}
		if let lines = code {
			out.append(Block(id: out.count, kind: "code", mark: "", text: lines.joined(separator: "\n")))
		}
		return out
	}

	func inline(_ text: String) -> AttributedString {
		var out = (try? AttributedString(markdown: text, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
		let code = out.runs.filter { $0.inlinePresentationIntent?.contains(.code) == true }.map { $0.range }
		for range in code {
			out[range].foregroundColor = Color(red: 0.34, green: 0.66, blue: 0.96)
			out[range].font = .system(size: 11.5 * scale, design: .monospaced)
		}
		let plain = String(out.characters)
		for found in plain.matches(of: #/\b[Qq]\d+\b/#) {
			let lower = out.index(out.startIndex, offsetByCharacters: plain.distance(from: plain.startIndex, to: found.range.lowerBound))
			let upper = out.index(lower, offsetByCharacters: found.output.count)
			out[lower..<upper].foregroundColor = Color(red: 0.94, green: 0.51, blue: 0.13)
			out[lower..<upper].inlinePresentationIntent = .stronglyEmphasized
		}
		guard !base.isEmpty else { return out }
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-_.~/")
		var from = out.startIndex
		for found in String(out.characters).matches(of: #/(/?[\w.\-]+(?:/[\w.\-]+)*\.\w+):(\d+)/#) {
			let path = String(found.1)
			let full = path.hasPrefix("/") ? path : base + "/" + path
			guard let range = out[from...].range(of: String(found.0)) else { continue }
			from = range.upperBound
			guard FileManager.default.fileExists(atPath: full), let url = URL(string: "slyed://open?path=" + (full.addingPercentEncoding(withAllowedCharacters: allowed) ?? full) + "&line=" + found.2) else { continue }
			out[range].link = url
		}
		return out
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			ForEach(blocks) { block in
				switch block.kind {
				case "head":
					Text(inline(block.text)).font(.system(size: 13 * scale, weight: .semibold)).padding(.top, 4)
				case "code":
					Text(block.text).font(.system(size: 11 * scale, design: .monospaced)).foregroundStyle(Color(red: 0.34, green: 0.66, blue: 0.96))
						.padding(8).frame(maxWidth: .infinity, alignment: .leading)
						.background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
				case "ask":
					HStack(alignment: .firstTextBaseline, spacing: 8) {
						Text(block.mark).font(.system(size: 11 * scale, weight: .bold)).foregroundStyle(Color.white).padding(.horizontal, 6).padding(.vertical, 1)
							.background(Capsule().fill(Ink.accent))
						Text(inline(block.text)).font(.system(size: 12 * scale))
					}
					.padding(7).frame(maxWidth: .infinity, alignment: .leading)
					.background(RoundedRectangle(cornerRadius: 7).fill(Ink.accent.opacity(0.14)))
				case "row":
					HStack(alignment: .firstTextBaseline, spacing: 8) {
						ForEach(Array(block.text.components(separatedBy: "|").enumerated()), id: \.offset) { _, cell in
							Text(inline(cell.trimmingCharacters(in: .whitespaces))).font(.system(size: 12 * scale)).frame(maxWidth: .infinity, alignment: .leading)
						}
					}
					.padding(.vertical, 2)
				case "item":
					HStack(alignment: .firstTextBaseline, spacing: 6) {
						Text(block.mark).font(.system(size: 12 * scale)).monospacedDigit().foregroundStyle(Ink.dim).frame(minWidth: 20, alignment: .trailing)
						Text(inline(block.text)).font(.system(size: 12 * scale))
					}
				default:
					Text(inline(block.text)).font(.system(size: 12 * scale))
				}
			}
		}
		.lineSpacing(3)
		.textSelection(.enabled)
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

struct Change: Identifiable {
	let path: String
	let staged: String
	let work: String
	var id: String { path }
	var conflict: Bool { staged == "U" || work == "U" || (staged == "A" && work == "A") || (staged == "D" && work == "D") }
}

struct Commit: Identifiable, Equatable {
	let id: String
	let subject: String
	let who: String
	let when: String
	var repo = ""
	var refs = ""
	var files: [String] = []
	var at = 0.0
}

struct Note: Identifiable {
	let id: Int
	let side: String
	let line: Int
	let end: Int
	let text: String
	var question = false
	var answer = ""
	var change = -1
	var sent = false
	var status = ""

	var spot: String {
		(status.isEmpty ? "" : status + " ") + (side == "change" ? "the whole change" : side == "plan" ? (change >= 0 ? "the plan, at change \(change + 1)" : "the plan") : (side == "base" ? "current " : "proposed ") + "\(line)" + (end > line ? "-\(end)" : ""))
	}
}

struct Hunk: Identifiable {
	let id: Int
	let change: Int
	let part: Int
	let side: String
	let line: Int
	let end: Int
	let rows: [[String: Any]]
	var status = "pending"
	var text = ""
	var sent = false
	var why = ""
	var on = true
	var added = 0
	var removed = 0
	var pairs = 0

	var label: String { "\(change + 1).\(part)" }

	var tint: Color {
		status == "accepted" ? Color(red: 0.42, green: 0.78, blue: 0.56) : status == "rejected" ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.dim
	}

	var mark: String {
		status == "accepted" ? "checkmark.circle.fill" : status == "rejected" ? "xmark.circle.fill" : "circle.dashed"
	}
}

struct Step: Identifiable {
	let id: Int
	let title: String
	let why: String
	let path: String
	let proposed: String
	let base: String
	var status: String
	var notes: [Note]
	var added = 0
	var removed = 0
	var diff: [String] = []

	var tint: Color {
		status == "accepted" ? Color(red: 0.42, green: 0.78, blue: 0.56) : status == "rejected" ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.dim
	}

	var mark: String {
		status == "accepted" ? "checkmark.circle.fill" : status == "rejected" ? "xmark.circle.fill" : "circle.dashed"
	}
}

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

	var picks: [String] {
		shape == "yes-no" ? ["yes", "no"] : choices
	}

	var tint: Color {
		status == "answered" ? Color(red: 0.42, green: 0.78, blue: 0.56) : status == "skipped" ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.dim
	}

	var mark: String {
		status == "answered" ? "checkmark.circle.fill" : status == "skipped" ? "forward.circle.fill" : "circle.dashed"
	}
}

struct Act: View {
	let name: String
	let tip: String
	var danger = false
	let action: () -> Void
	@State private var over = false

	var body: some View {
		Button(action: action) {
			Image(systemName: name).font(.system(size: 13.2)).foregroundStyle(over ? (danger ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.fg) : Ink.dim)
				.frame(width: 22.2, height: 20.2).contentShape(Rectangle())
		}
		.buttonStyle(.plain).focusable(false).onHover { over = $0 }.tip(tip)
	}
}

struct Pill: View {
	let title: String
	let on: Bool
	let action: () -> Void
	@State private var over = false

	var body: some View {
		Button(action: action) {
			Text(title).font(.system(size: 11))
				.foregroundStyle(on ? Color.white : over ? Ink.fg : Ink.dim)
				.padding(.horizontal, 8).padding(.vertical, 1)
				.background(Capsule().fill(on ? Ink.accent : Color.clear))
				.overlay(Capsule().strokeBorder(on ? Ink.accent : Ink.line, lineWidth: 1))
				.contentShape(Capsule())
		}
		.buttonStyle(.plain).focusable(false)
		.onHover { over = $0 }
	}
}

struct Queue: View {
	@ObservedObject var model: Model
	@ObservedObject var live: Live

	var body: some View {
		let repo = model.repo
		let focus = live.focus[repo] ?? ""
		let named = Board.domains.contains { $0.0 == focus }
		if !repo.isEmpty {
			Menu {
				ForEach(Board.domains.dropLast(), id: \.0) { domain in
					Toggle(domain.0, isOn: Binding(get: { focus == domain.0 }, set: { _ in model.aim(repo, focus == domain.0 ? "none" : domain.0) }))
				}
				Divider()
				Button("No Focus") { model.aim(repo, "none") }.disabled(!named)
			} label: {
				Label(named ? focus : "focus", systemImage: "scope").labelStyle(.titleAndIcon).font(.system(size: 11, weight: .semibold)).foregroundStyle(named ? Ink.accent : Ink.dim)
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
			.tip("Focus: the domain first in the queue of " + (repo as NSString).lastPathComponent + ", then frontend, data, access, backend; bugs before features; documentation last")
			Icon(name: "plus.bubble", on: model.requesting, tip: "New request: a task with its kind and domain in " + (repo as NSString).lastPathComponent) { model.requesting = true }
		}
	}
}

struct Board: View {
	@ObservedObject var model: Model
	@State private var tall: CGFloat = 600
	@State private var across: CGFloat = 900
	@ObservedObject var live: Live
	@Namespace private var places
	@State private var grown: Set<String> = []
	static let order = ["draft", "open", "doing", "staged", "review", "blocked", "done"]
	static let asked = Color(red: 0.92, green: 0.74, blue: 0.33)
	static let domains: [(String, Int)] = [("frontend", 0x56a8f5), ("data", 0x6aab73), ("access", 0xe8bf6a), ("backend", 0xc77dbb), ("documentation", 0x9aa0a8)]

	static func place(_ card: Card, _ focus: String) -> Int {
		if !card.domain.isEmpty, card.domain == focus { return 0 }
		if card.domain == "documentation" { return 7 }
		return (domains.firstIndex { $0.0 == card.domain } ?? 5) + 1
	}

	func label(_ text: String, _ tint: Color) -> some View {
		Text(text).font(.system(size: 9.5, weight: .medium)).foregroundStyle(tint).padding(.horizontal, 5).padding(.vertical, 0.5).background(Capsule().fill(tint.opacity(0.16)))
	}

	static let tones: [String: Int] = ["draft": 0x9aa0a8, "open": 0x9aa0a8, "doing": 0xf2a66b, "staged": 0x57c1c8, "review": 0x56a8f5, "testing": 0xc77dbb, "blocked": 0xe8bf6a, "done": 0x6aab73]

	static func tone(_ status: String) -> Color {
		Color(nsColor: Sheet.tone(tones[status] ?? 0x9aa0a8))
	}

	static func age(_ date: Date) -> String {
		let seconds = max(0, Date().timeIntervalSince(date))
		return seconds < 60 ? "now" : seconds < 3600 ? "\(Int(seconds / 60))m" : seconds < 86400 ? "\(Int(seconds / 3600))h" : "\(Int(seconds / 86400))d"
	}

	func queued(_ cards: [Card]) -> [Card] {
		cards.sorted { a, b in
			let left = (Board.place(a, live.focus[a.repo] ?? ""), a.kind == "bug" ? 0 : 1, Int(a.number) ?? 0)
			let right = (Board.place(b, live.focus[b.repo] ?? ""), b.kind == "bug" ? 0 : 1, Int(b.number) ?? 0)
			return left < right
		}
	}
	static let tools: [String: (String, Int)] = ["Bash": ("terminal", 0x2aacb8), "Read": ("eye", 0x56a8f5), "Edit": ("pencil", 0xef8221), "MultiEdit": ("pencil", 0xef8221), "Write": ("square.and.pencil", 0x6aab73), "NotebookEdit": ("pencil", 0xef8221),
		"Grep": ("magnifyingglass", 0xc77dbb), "Glob": ("magnifyingglass", 0xc77dbb), "Agent": ("person.2", 0xd5b778), "Task": ("person.2", 0xd5b778), "SendMessage": ("paperplane", 0xd5b778), "ListAgents": ("person.3", 0xd5b778),
		"SubagentHandback": ("arrowshape.turn.up.left", 0xd5b778), "WebFetch": ("globe", 0x57c1c8), "WebSearch": ("globe", 0x57c1c8), "Skill": ("sparkles", 0xc9a26d), "ToolSearch": ("shippingbox", 0x9aa0a8),
		"TodoWrite": ("checklist", 0x9aa0a8), "AskUserQuestion": ("questionmark.bubble", 0xe8bf6a), "ExitPlanMode": ("checkmark.seal", 0x6aab73), "EnterPlanMode": ("map", 0x9aa0a8), "Monitor": ("waveform.path.ecg", 0x2aacb8)]

	func log(_ id: String, _ lines: [String], _ wide: Bool) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
				let key = id + "\n" + line
				let open = wide || grown.contains(key)
				let said = line.hasPrefix("›")
				let tool = said ? "" : String(line.prefix { $0 != " " })
				let rest = said ? String(line.dropFirst(2)) : String(line.dropFirst(tool.count).drop { $0 == " " })
				let known = Board.tools[tool] ?? ("wrench.and.screwdriver", 0x9aa0a8)
				let tint = said ? Ink.accent : Color(nsColor: Sheet.tone(known.1))
				let lead = said ? "" : String(rest.prefix { $0 != " " })
				let shown: AttributedString = said ? Markdown(text: rest).inline(rest) : { var head = AttributedString(lead); head.foregroundColor = tint; var tail = AttributedString(String(rest.dropFirst(lead.count))); tail.foregroundColor = Ink.dim; return head + tail }()
				Hover { over in
					HStack(alignment: .firstTextBaseline, spacing: 5) {
						Image(systemName: said ? "text.bubble" : known.0).font(.system(size: 9)).foregroundStyle(tint).frame(width: 12).tip(said ? "Said" : tool)
						Text(shown).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Ink.fg)
							.lineLimit(open ? nil : 1).truncationMode(.tail).fixedSize(horizontal: false, vertical: open)
						if over, !wide {
							Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim)
						}
					}
					.padding(.horizontal, 4).padding(.vertical, 1)
					.frame(maxWidth: .infinity, alignment: .leading)
					.background(RoundedRectangle(cornerRadius: 4).fill(over ? Ink.hover : open && !wide ? Color.white.opacity(0.04) : Color.clear))
					.contentShape(Rectangle())
					.onTapGesture {
						guard !wide else { return }
						if open { grown.remove(key) } else { grown.insert(key) }
					}
				}
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	func head(_ title: String, _ count: Int) -> some View {
		HStack(spacing: 6) {
			Circle().fill(Board.tone(title)).frame(width: 6, height: 6)
			Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
			Text("\(count)").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
			Spacer(minLength: 0)
		}
	}

	func card(_ card: Card, _ workers: [Feed], _ repos: Int) -> some View {
		let asking = card.questions > 0 || workers.contains { !$0.questions.isEmpty }
		let moved = live.moves.first { $0.card == card.id && !$0.from.isEmpty && Date().timeIntervalSince($0.at) < 90 }
		let glow: Color = moved.map { Board.tone($0.to) } ?? .clear
		let fill: Color = moved == nil ? Color.white.opacity(0.05) : glow.opacity(0.12)
		let edge: Color = asking ? Board.asked.opacity(0.6) : moved == nil ? Ink.line : glow.opacity(0.7)
		return VStack(alignment: .leading, spacing: 3) {
			HStack(spacing: 5) {
				Text("#" + card.number).font(.system(size: 10, design: .monospaced)).foregroundStyle(Ink.accent)
				if !card.kind.isEmpty {
					label(card.kind, card.kind == "bug" ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.dim)
				}
				if let tone = Board.domains.first(where: { $0.0 == card.domain }) {
					label(card.domain, Color(nsColor: Sheet.tone(tone.1)))
				}
				if repos > 1 {
					Text((card.repo as NSString).lastPathComponent).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
				}
				Spacer(minLength: 2)
				ForEach(workers) { feed in
					Circle().fill(feed.busy ? Color(red: 0.95, green: 0.65, blue: 0.42) : Color.white.opacity(0.4)).frame(width: 6, height: 6).tip(feed.name + " · " + feed.detail)
				}
				if asking {
					Image(systemName: "questionmark.bubble.fill").font(.system(size: 10)).foregroundStyle(Board.asked).tip("Open questions")
				}
				Text(Board.age(card.updated)).font(.system(size: 9.5)).monospacedDigit().foregroundStyle(Ink.dim).tip("Last changed " + card.updated.formatted(date: .abbreviated, time: .shortened))
			}
			Text(card.title).font(.system(size: 12)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
			if let moved {
				HStack(spacing: 4) {
					Text(moved.from).foregroundStyle(Board.tone(moved.from))
					Image(systemName: "arrow.right").font(.system(size: 7, weight: .bold))
					Text(moved.to).foregroundStyle(Board.tone(moved.to))
				}
				.font(.system(size: 9.5, weight: .medium)).foregroundStyle(Ink.dim)
			}
			if !card.tree.isEmpty {
				Label(card.tree, systemImage: "arrow.triangle.branch").font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
			}
		}
		.padding(8)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(RoundedRectangle(cornerRadius: 9).fill(fill))
		.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(edge, lineWidth: 1))
		.shadow(color: glow.opacity(0.45), radius: 8)
		.matchedGeometryEffect(id: card.id, in: places)
		.contentShape(Rectangle())
		.onTapGesture {
			let agent = model.agents.first { $0.name == card.session } ?? workers.first.flatMap { feed in model.agents.first { $0.sid == feed.group } }
			model.converse(agent, "#" + card.number + " " + card.title, agent?.logs.first ?? "", card.id)
		}
		.tip(card.id + (card.session.isEmpty ? "" : " · " + card.session))
		.contextMenu {
			Button("Copy Path") { copy(card.id) }
			Gate(model: model, kind: "task", target: card.number, title: "task #" + card.number)
			Gate(model: model, kind: "session", target: model.agents.first { $0.name == card.session }?.sid ?? "", title: "its session")
			if let tree = live.trees[card.tree] {
				Button("Open Worktree") {
					model.boardOpen = false
					model.adopt(tree)
				}
			}
		}
	}

	func cell(_ feed: Feed) -> some View {
		let wide = grown.contains(feed.id)
		return VStack(alignment: .leading, spacing: 4) {
			HStack(spacing: 6) {
				Circle().fill(feed.busy ? Color(red: 0.95, green: 0.65, blue: 0.42) : Color.white.opacity(0.4)).frame(width: 6, height: 6)
				Text(feed.name).font(.system(size: 11, weight: .semibold)).lineLimit(1).layoutPriority(1)
				Text(feed.detail).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail)
				Spacer(minLength: 2)
				if !feed.model.isEmpty {
					Text(feed.model.replacingOccurrences(of: "claude-", with: "")).font(.system(size: 10)).foregroundStyle(Ink.accent).lineLimit(1).fixedSize()
						.padding(.horizontal, 5).background(Capsule().fill(Ink.accent.opacity(0.16))).tip("Model " + feed.model)
				}
				if !feed.questions.isEmpty {
					HStack(spacing: 2) {
						Image(systemName: "questionmark.bubble")
						Text("\(feed.questions.count)").monospacedDigit()
					}
					.font(.system(size: 10)).foregroundStyle(Board.asked).fixedSize()
					.padding(.horizontal, 5).background(Capsule().fill(Board.asked.opacity(0.16)))
					.tip(feed.questions.joined(separator: "\n"))
				}
				Act(name: wide ? "chevron.up" : "chevron.down", tip: wide ? "Collapse" : "Expand the work log") {
					if wide { grown.remove(feed.id) } else { grown.insert(feed.id) }
				}
			}
			ViewThatFits(in: .vertical) {
				log(feed.id, feed.lines, wide)
				ScrollView {
					log(feed.id, feed.lines, wide)
				}
				.defaultScrollAnchor(.bottom)
				.scrollIndicators(.never)
			}
			.frame(maxHeight: wide ? 520 : 150)
			if wide {
				ForEach(feed.questions, id: \.self) { asked in
					Text(asked).font(.system(size: 11)).foregroundStyle(Board.asked).fixedSize(horizontal: false, vertical: true)
				}
			}
		}
		.padding(8)
		.background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.04)))
		.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(feed.questions.isEmpty ? Ink.line : Board.asked.opacity(0.6), lineWidth: 1))
		.contentShape(Rectangle())
		.onTapGesture { model.converse(model.agents.first { $0.sid == feed.group }, feed.name + (feed.detail.isEmpty ? "" : " · " + feed.detail), feed.id, "") }
	}

	var body: some View {
		let picked = live.cards.filter(model.passes)
		let lanes = Dictionary(grouping: picked, by: \.status)
		let present = Set(live.cards.map(\.status))
		let repos = Set(live.cards.map(\.repo)).count
		let cells = Dictionary(grouping: live.feeds, by: \.group)
		let working = live.feeds.reduce(into: [String: [Feed]]()) { found, feed in feed.trees.forEach { found[$0, default: []].append(feed) } }
		let shown = Board.order.filter { ["draft", "doing", "review", "blocked", "done"].contains($0) || present.contains($0) } + present.subtracting(Board.order).sorted()
		let found = live.feeds.map(\.group).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
		let groups = found.filter { id in model.agents.first { $0.sid == id }?.state == "blocked" } + found.filter { id in model.agents.first { $0.sid == id }?.state != "blocked" }
		let chat = !model.hidden.contains("chat")
		let whole = chat && model.graph && model.whole
		let usual = 1 / Double(max(shown.count, 1))
		let shares = shown.map { model.splits["split.lane." + $0] ?? usual }
		let sum = CGFloat(max(shares.reduce(0, +), 0.01))
		let room = max(across - 6 * CGFloat(max(shown.count - 1, 0)), 1)
		VStack(spacing: 0) {
			if !whole {
				HStack(alignment: .top, spacing: 0) {
					ForEach(Array(shown.enumerated()), id: \.element) { at, status in
						if at > 0 {
							Splitter(model: model, key: "split.lane." + shown[at - 1], total: room / sum, next: "split.lane." + status, usual: usual)
						}
						let cards = status == "done" ? lanes[status] ?? [] : queued(lanes[status] ?? [])
						VStack(alignment: .leading, spacing: 6) {
							head(status, cards.count)
							ScrollView {
								LazyVStack(spacing: 6) { ForEach(cards) { card($0, working[$0.tree] ?? [], repos) } }
							}
							.scrollIndicators(.never)
						}
						.padding(8)
						.frame(width: room * CGFloat(shares[at]) / sum)
						.frame(maxHeight: .infinity, alignment: .top)
						.background(RoundedRectangle(cornerRadius: 10).fill(Ink.pane))
					}
				}
				.frame(height: chat ? max(80, (tall - 8) * (model.splits["split.board"] ?? 0.5)) : nil)
				.frame(maxHeight: chat ? nil : .infinity)
			}
			if chat, !whole {
				Splitter(model: model, key: "split.board", total: tall, down: true)
			}
			if chat, model.drawing {
				Drawing(model: model, scope: "repo").transition(.opacity)
			} else if chat, model.graph {
				Orbit(model: model, live: live, cards: picked).transition(.opacity)
			} else if chat {
				ScrollView(.horizontal) {
					HStack(alignment: .top, spacing: 8) {
						ForEach(groups, id: \.self) { group in
							let agent = model.agents.first { $0.sid == group }
							VStack(alignment: .leading, spacing: 6) {
								HStack(spacing: 6) {
									Circle().fill(agent?.color ?? Ink.dim).frame(width: 7, height: 7)
									Text(agent?.name ?? group).font(.system(size: 12, weight: .semibold)).lineLimit(1).layoutPriority(1)
									if let agent {
										label(agent.state, agent.color).tip(agent.why)
									}
									Text(model.short(agent?.dir ?? "")).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
									Spacer(minLength: 0)
								}
								.contentShape(Rectangle())
								.onTapGesture {
									if let agent {
										model.converse(agent, agent.name, agent.logs.first ?? "", "")
									}
								}
								ScrollView {
									VStack(spacing: 8) {
										ForEach(cells[group] ?? []) { cell($0) }
									}
									.background(Thin())
								}
								.scrollIndicators(.visible)
							}
							.padding(8)
							.frame(maxHeight: .infinity, alignment: .top)
							.background(RoundedRectangle(cornerRadius: 10).fill(Ink.pane))
							.containerRelativeFrame(.horizontal, count: min(max(groups.count, 1), 4), spacing: 8)
						}
					}
				}
				.scrollIndicators(.never)
				.frame(maxHeight: .infinity)
			}
		}
		.foregroundStyle(Ink.fg)
		.background(GeometryReader { area in Color.clear.onAppear { tall = area.size.height; across = area.size.width }.onChange(of: area.size) { _, next in tall = next.height; across = next.width } })
		.animation(.spring(response: 0.45, dampingFraction: 0.82), value: live.cards.map { $0.id + $0.status })
	}
}

final class Galaxy: SCNView, SCNSceneRendererDelegate {
	struct Spot {
		let id: String
		let kind: String
		let title: String
		let detail: String
		let color: NSColor
		let size: CGFloat
		let at: SCNVector3
		let live: Bool
		let label: String
		let target: String
		var font: CGFloat = 0
	}

	let world = SCNNode()
	let wires = SCNNode()
	let sparks = SCNNode()
	let eye = SCNNode()
	let lock = NSLock()
	var nodes: [String: SCNNode] = [:]
	var spots: [String: Spot] = [:]
	var pairs: [(SCNNode, SCNNode, SIMD4<Float>, Bool)] = []
	var played: Set<String> = []
	var sign = ""
	var lit = ""
	var aim = SCNVector3(0, 0.5, 0)
	var yaw: CGFloat = 0
	var pitch: CGFloat = 0.215
	var far: CGFloat = 25.6
	var pressed = NSPoint.zero
	var dragged = false
	var near: Set<String> = []
	var hover: (String) -> Void = { _ in }
	var pick: (String) -> Void = { _ in }
	var read: (Spot) -> String = { _ in "" }
	var moved: (CGFloat, SCNVector3) -> Void = { _, _ in }
	var homed = ""
	let strand: SCNMaterial = {
		let material = SCNMaterial()
		material.lightingModel = .constant
		material.diffuse.contents = NSColor.white
		material.blendMode = .add
		material.writesToDepthBuffer = false
		return material
	}()

	override var mouseDownCanMoveWindow: Bool { false }

	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	func start() {
		let deep = NSColor(red: 0.012, green: 0.016, blue: 0.04, alpha: 1)
		let scene = SCNScene()
		scene.background.contents = deep
		scene.fogStartDistance = 30
		scene.fogEndDistance = 110
		scene.fogColor = deep
		self.scene = scene
		antialiasingMode = .multisampling4X
		allowsCameraControl = false
		preferredFramesPerSecond = 30
		isPlaying = true
		delegate = self
		let camera = SCNCamera()
		camera.fieldOfView = 46
		camera.zFar = 300
		camera.wantsHDR = true
		camera.wantsExposureAdaptation = false
		camera.bloomIntensity = 1.5
		camera.bloomThreshold = 0.72
		camera.bloomBlurRadius = 14
		camera.vignettingIntensity = 0.7
		camera.vignettingPower = 1.1
		camera.colorFringeStrength = 0.7
		camera.colorFringeIntensity = 0.5
		eye.camera = camera
		scene.rootNode.addChildNode(eye)
		pointOfView = eye
		place()
		let key = SCNNode()
		key.light = SCNLight()
		key.light?.type = .omni
		key.light?.intensity = 900
		key.position = SCNVector3(0, 16, 12)
		let fill = SCNNode()
		fill.light = SCNLight()
		fill.light?.type = .ambient
		fill.light?.intensity = 280
		fill.light?.color = NSColor(red: 0.55, green: 0.62, blue: 1, alpha: 1)
		for node in [key, fill, world, wires, sparks] {
			scene.rootNode.addChildNode(node)
		}
		wires.categoryBitMask = 2
		sparks.categoryBitMask = 2
		world.addChildNode(stars())
	}

	func place() {
		let level: CGFloat = far * cos(pitch)
		let high: CGFloat = far * sin(pitch)
		eye.position = SCNVector3(aim.x + level * sin(yaw), aim.y + high, aim.z + level * cos(yaw))
		eye.look(at: aim)
		reveal()
		moved(far, aim)
	}

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
		if let window {
			NotificationCenter.default.addObserver(self, selector: #selector(wake), name: NSWindow.didChangeOcclusionStateNotification, object: window)
		}
		wake()
	}

	@objc func wake() {
		isPlaying = window?.occlusionState.contains(.visible) == true
		lock.lock()
		let running = pairs.contains { $0.3 }
		lock.unlock()
		rendersContinuously = isPlaying && running
	}

	func stars() -> SCNNode {
		var seed: UInt64 = 7
		func next() -> CGFloat {
			seed = seed &* 6364136223846793005 &+ 1442695040888963407
			return CGFloat(seed >> 33) / CGFloat(UInt64(1) << 31)
		}
		var points: [SCNVector3] = []
		for _ in 0..<1100 {
			let around = next() * .pi * 2
			let up = acos(next() * 2 - 1)
			let far = 48 + next() * 46
			points.append(SCNVector3(far * sin(up) * cos(around), far * cos(up), far * sin(up) * sin(around)))
		}
		let element = SCNGeometryElement(indices: (0..<UInt32(points.count)).map { $0 }, primitiveType: .point)
		element.pointSize = 2
		element.minimumPointScreenSpaceRadius = 0.5
		element.maximumPointScreenSpaceRadius = 1.4
		let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points)], elements: [element])
		let material = SCNMaterial()
		material.lightingModel = .constant
		material.diffuse.contents = NSColor(red: 0.62, green: 0.68, blue: 0.86, alpha: 1)
		geometry.firstMaterial = material
		let node = SCNNode(geometry: geometry)
		node.categoryBitMask = 2
		return node
	}

	func disc(_ radius: CGFloat, _ material: SCNMaterial) -> SCNNode {
		let plane = SCNPlane(width: radius * 2, height: radius * 2)
		plane.cornerRadius = radius
		plane.cornerSegmentCount = 24
		plane.firstMaterial = material
		return SCNNode(geometry: plane)
	}

	func body(_ spot: Spot) -> SCNNode {
		let material = SCNMaterial()
		material.lightingModel = .constant
		material.diffuse.contents = spot.color
		material.isDoubleSided = true
		let node = disc(spot.size, material)
		node.name = "~body"
		return node
	}

	func halo(_ spot: Spot) -> SCNNode {
		let material = SCNMaterial()
		material.lightingModel = .constant
		material.diffuse.contents = spot.color.withAlphaComponent(1).blended(withFraction: 0.78, of: .black)
		material.blendMode = .add
		material.writesToDepthBuffer = false
		material.isDoubleSided = true
		let node = disc(spot.size * 2, material)
		node.name = "~halo"
		node.position = SCNVector3(0, 0, -0.01)
		return node
	}

	func plate(_ text: String, _ height: CGFloat, _ size: CGFloat, _ tint: NSColor, _ name: String) -> SCNNode {
		let shown = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: name == "~label" ? .semibold : .regular), .foregroundColor: tint])
		let box = shown.boundingRect(with: NSSize(width: size * 26, height: 10000), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
		let image = NSImage(size: NSSize(width: ceil(box.width) + 12, height: ceil(box.height) + 6), flipped: false) { _ in
			shown.draw(with: NSRect(x: 6, y: 3, width: ceil(box.width), height: ceil(box.height)), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
			return true
		}
		let wide = image.size.width / image.size.height * height
		let plane = SCNPlane(width: wide, height: height)
		let material = SCNMaterial()
		material.lightingModel = .constant
		material.diffuse.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil) ?? image
		material.isDoubleSided = true
		material.writesToDepthBuffer = false
		plane.firstMaterial = material
		let node = SCNNode(geometry: plane)
		node.name = name
		node.categoryBitMask = 2
		node.renderingOrder = 20
		node.pivot = SCNMatrix4MakeTranslation(-wide / 2, name == "~label" ? 0 : height / 2, 0)
		return node
	}

	func dress(_ node: SCNNode, _ spot: Spot) {
		node.childNodes.forEach { $0.removeFromParentNode() }
		let face = SCNNode()
		face.name = "~face"
		face.constraints = [SCNBillboardConstraint()]
		face.addChildNode(halo(spot))
		face.addChildNode(body(spot))
		if !spot.label.isEmpty {
			let tag = plate(spot.label, spot.font > 0 ? spot.font : spot.kind == "session" ? 0.36 : Orbit.code.contains(spot.kind) || spot.id.hasPrefix("f:") ? min(0.24, max(0.03, spot.size * 1.4)) : 0.24, 40, NSColor(white: 0.72, alpha: 1), "~label")
			tag.position = SCNVector3(spot.size * 2 + 0.08, 0, 0)
			face.addChildNode(tag)
		}
		node.addChildNode(face)
		for part in face.childNodes where part.name == "~body" || part.name == "~halo" {
			part.removeAction(forKey: "pulse")
			if spot.live {
				let wide = SCNAction.scale(to: spot.kind == "file" ? 1.5 : 1.22, duration: 0.75)
				wide.timingMode = .easeInEaseOut
				let back = SCNAction.scale(to: 1, duration: 0.75)
				back.timingMode = .easeInEaseOut
				part.runAction(.repeatForever(.sequence([wide, back])), forKey: "pulse")
			}
		}
		near.remove(spot.id)
	}

	func flash(_ node: SCNNode) {
		guard let halo = node.childNode(withName: "~halo", recursively: true) else { return }
		let burst = SCNAction.scale(to: 3.2, duration: 0.3)
		burst.timingMode = .easeOut
		let settle = SCNAction.scale(to: 1, duration: 1.4)
		settle.timingMode = .easeInEaseOut
		halo.runAction(.sequence([burst, settle]), forKey: "flash")
	}

	func reveal() {
		let at = eye.position
		var close: [(String, CGFloat)] = []
		for (id, node) in nodes {
			let p = node.position
			let x: CGFloat = p.x - at.x
			let y: CGFloat = p.y - at.y
			let z: CGFloat = p.z - at.z
			let gap = (x * x + y * y + z * z).squareRoot()
			if gap < min(6, far * 0.6) {
				close.append((id, gap))
			}
		}
		let next = Set(close.sorted { $0.1 < $1.1 }.prefix(10).map { $0.0 })
		for id in near.subtracting(next) {
			nodes[id]?.childNode(withName: "~text", recursively: true)?.isHidden = true
		}
		for id in next {
			guard let node = nodes[id], let spot = spots[id], let face = node.childNode(withName: "~face", recursively: false) else { continue }
			if let shown = face.childNode(withName: "~text", recursively: false) {
				shown.isHidden = false
				continue
			}
			let text = read(spot)
			guard !text.isEmpty else { continue }
			let lines = CGFloat(min(text.split(separator: "\n", omittingEmptySubsequences: false).count, 18))
			let block = plate(text, 0.11 * max(lines, 1) * min(1, far / 10), 22, NSColor(white: 0.86, alpha: 1), "~text")
			block.position = SCNVector3(spot.size * 2 + 0.08, -0.2, 0)
			face.addChildNode(block)
		}
		near = next
	}

	func show(_ list: [Spot], _ links: [(String, String)], _ flashes: [String: String]) {
		let sign = list.map { spot in
			[spot.id, spot.label, spot.live ? "1" : "0", String(format: "%.2f,%.2f,%.2f,%.2f,%.3f", spot.at.x, spot.at.y, spot.at.z, spot.size, spot.font), spot.color.description].joined(separator: "\u{1f}")
		}.joined(separator: "\n") + links.map { $0.0 + ">" + $0.1 }.joined(separator: "\n") + flashes.values.sorted().joined()
		guard sign != self.sign else { return }
		self.sign = sign
		var seen: Set<String> = []
		for spot in list where !seen.contains(spot.id) {
			seen.insert(spot.id)
			if let node = nodes[spot.id], let old = spots[spot.id] {
				if old.at.x != spot.at.x || old.at.y != spot.at.y || old.at.z != spot.at.z {
					let move = SCNAction.move(to: spot.at, duration: 0.9)
					move.timingMode = .easeInEaseOut
					node.runAction(move, forKey: "move")
				}
				if old.color != spot.color || old.size != spot.size || old.label != spot.label || old.font != spot.font || old.live != spot.live {
					dress(node, spot)
				}
			} else {
				let node = SCNNode()
				node.name = spot.id
				node.position = spot.at
				dress(node, spot)
				node.scale = SCNVector3(0.01, 0.01, 0.01)
				let grow = SCNAction.scale(to: 1, duration: 0.7)
				grow.timingMode = .easeOut
				node.runAction(grow)
				world.addChildNode(node)
				nodes[spot.id] = node
				if !spots.isEmpty {
					flash(node)
				}
			}
			spots[spot.id] = spot
			if let move = flashes[spot.id], !played.contains(move), let node = nodes[spot.id] {
				played.insert(move)
				flash(node)
			}
		}
		for (id, node) in nodes where !seen.contains(id) {
			let shrink = SCNAction.group([.fadeOut(duration: 0.5), .scale(to: 0.01, duration: 0.5)])
			node.name = nil
			node.runAction(.sequence([shrink, .removeFromParentNode()]))
			nodes[id] = nil
			spots[id] = nil
			near.remove(id)
		}
		let wired = links.compactMap { link -> (SCNNode, SCNNode, SIMD4<Float>, Bool)? in
			guard let a = nodes[link.0], let b = nodes[link.1], let from = spots[link.0], let to = spots[link.1] else { return nil }
			let mixed = (from.color.usingColorSpace(.sRGB) ?? from.color).blended(withFraction: 0.5, of: to.color.usingColorSpace(.sRGB) ?? to.color) ?? from.color
			let tint = mixed.usingColorSpace(.sRGB) ?? mixed
			return (a, b, SIMD4<Float>(Float(tint.redComponent), Float(tint.greenComponent), Float(tint.blueComponent), 1), from.live || to.live)
		}
		lock.lock()
		pairs = wired
		lock.unlock()
		wake()
		reveal()
	}

	func line(_ points: [SCNVector3], _ tints: [SIMD4<Float>], _ kind: SCNGeometryPrimitiveType) -> SCNGeometry {
		let colors = tints.withUnsafeBufferPointer { Data(buffer: $0) }
		let element = SCNGeometryElement(indices: (0..<UInt32(points.count)).map { $0 }, primitiveType: kind)
		if kind == .point {
			element.pointSize = 7
			element.minimumPointScreenSpaceRadius = 2
			element.maximumPointScreenSpaceRadius = 5
		}
		let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(data: colors, semantic: .color, vectorCount: tints.count, usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)], elements: [element])
		geometry.firstMaterial = strand
		return geometry
	}

	func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
		lock.lock()
		let list = pairs
		lock.unlock()
		var points: [SCNVector3] = []
		var tints: [SIMD4<Float>] = []
		var dots: [SCNVector3] = []
		var glows: [SIMD4<Float>] = []
		for (n, pair) in list.enumerated() {
			let a = pair.0.presentation.worldPosition
			let b = pair.1.presentation.worldPosition
			points.append(a)
			points.append(b)
			let dim: Float = pair.3 ? 0.42 : 0.2
			tints.append(SIMD4<Float>(pair.2.x * dim, pair.2.y * dim, pair.2.z * dim, 1))
			tints.append(SIMD4<Float>(pair.2.x * dim * 0.5, pair.2.y * dim * 0.5, pair.2.z * dim * 0.5, 1))
			if pair.3 {
				let along = CGFloat((time * 0.4 + Double(n) * 0.137).truncatingRemainder(dividingBy: 1))
				dots.append(SCNVector3(a.x + (b.x - a.x) * along, a.y + (b.y - a.y) * along, a.z + (b.z - a.z) * along))
				glows.append(SIMD4<Float>(pair.2.x * 2.4, pair.2.y * 2.4, pair.2.z * 2.4, 1))
			}
		}
		wires.geometry = points.isEmpty ? nil : line(points, tints, .line)
		sparks.geometry = dots.isEmpty ? nil : line(dots, glows, .point)
	}

	func spot(at point: NSPoint) -> String {
		let side = eye.worldRight
		var best = ""
		var depth: CGFloat = 2
		for (id, node) in nodes {
			guard let spot = spots[id] else { continue }
			let center = node.presentation.worldPosition
			let seen = projectPoint(center)
			guard seen.z > 0, seen.z < 1 else { continue }
			let span: CGFloat = spot.size * 2
			let rim = projectPoint(SCNVector3(center.x + CGFloat(side.x) * span, center.y + CGFloat(side.y) * span, center.z + CGFloat(side.z) * span))
			let reach = max(6, hypot(rim.x - seen.x, rim.y - seen.y))
			if hypot(point.x - seen.x, point.y - seen.y) <= reach, seen.z < depth {
				best = id
				depth = seen.z
			}
		}
		return best
	}

	func light(_ id: String) {
		guard id != lit else { return }
		if let node = nodes[lit], let halo = node.childNode(withName: "~halo", recursively: true) {
			halo.runAction(.scale(to: 1, duration: 0.2), forKey: "lit")
		}
		lit = id
		if let node = nodes[id], let halo = node.childNode(withName: "~halo", recursively: true) {
			halo.runAction(.scale(to: 1.7, duration: 0.2), forKey: "lit")
		}
		hover(id)
	}

	override func updateTrackingAreas() {
		super.updateTrackingAreas()
		trackingAreas.forEach(removeTrackingArea)
		addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
	}

	override func mouseMoved(with event: NSEvent) {
		light(spot(at: convert(event.locationInWindow, from: nil)))
	}

	override func mouseExited(with event: NSEvent) {
		light("")
	}

	override func mouseDown(with event: NSEvent) {
		pressed = convert(event.locationInWindow, from: nil)
		dragged = false
	}

	override func mouseDragged(with event: NSEvent) {
		dragged = dragged || hypot(convert(event.locationInWindow, from: nil).x - pressed.x, convert(event.locationInWindow, from: nil).y - pressed.y) > 3
		guard dragged else { return }
		if event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.option) {
			pan(event.deltaX, event.deltaY)
		} else {
			yaw -= event.deltaX * 0.008
			pitch = min(1.45, max(-1.45, pitch + event.deltaY * 0.008))
			place()
		}
	}

	override func mouseUp(with event: NSEvent) {
		guard !dragged else { return }
		let id = spot(at: convert(event.locationInWindow, from: nil))
		if !id.isEmpty {
			pick(id)
		}
	}

	override func rightMouseDragged(with event: NSEvent) {
		pan(event.deltaX, event.deltaY)
	}

	override func otherMouseDragged(with event: NSEvent) {
		pan(event.deltaX, event.deltaY)
	}

	func pan(_ dx: CGFloat, _ dy: CGFloat) {
		let right = eye.worldRight
		let up = eye.worldUp
		let step: CGFloat = far * 0.0016
		let x: CGFloat = (CGFloat(right.x) * dx - CGFloat(up.x) * dy) * step
		let y: CGFloat = (CGFloat(right.y) * dx - CGFloat(up.y) * dy) * step
		let z: CGFloat = (CGFloat(right.z) * dx - CGFloat(up.z) * dy) * step
		aim = SCNVector3(aim.x - x, aim.y - y, aim.z - z)
		place()
	}

	func zoom(_ by: CGFloat) {
		far = min(90, max(1.5, far * exp(-by)))
		place()
	}

	override func scrollWheel(with event: NSEvent) {
		zoom(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1))
	}

	override func magnify(with event: NSEvent) {
		zoom(event.magnification * 1.4)
	}
}

struct Graph: NSViewRepresentable {
	let spots: [Galaxy.Spot]
	let links: [(String, String)]
	let flashes: [String: String]
	let hover: (String) -> Void
	let pick: (String) -> Void
	let read: (Galaxy.Spot) -> String
	var home: (String, SCNVector3, CGFloat)? = nil
	var moved: (CGFloat, SCNVector3) -> Void = { _, _ in }

	func makeNSView(context: Context) -> Galaxy {
		let view = Galaxy(frame: .zero, options: nil)
		view.start()
		return view
	}

	func updateNSView(_ view: Galaxy, context: Context) {
		view.hover = hover
		view.pick = pick
		view.read = read
		view.moved = moved
		view.show(spots, links, flashes)
		if let home, home.0 != view.homed {
			view.homed = home.0
			view.aim = home.1
			view.far = home.2
			view.place()
		}
	}

	static func dismantleNSView(_ view: Galaxy, coordinator: ()) {
		view.isPlaying = false
		view.rendersContinuously = false
		NotificationCenter.default.removeObserver(view)
		view.delegate = nil
		view.lock.lock()
		view.pairs = []
		view.lock.unlock()
		view.nodes = [:]
		view.spots = [:]
		view.scene = nil
	}
}

struct Drawing: View {
	struct Node {
		let id: String
		let kind: String
		let label: String
		let parent: String
		let layer: Int
		let form: String
		let note: String
		let path: String
		let line: Int?
		let state: String
	}

	struct Tier {
		var slots: [String: CGFloat] = [:]
		var rows: [String: Int] = [:]
		var bands: [String] = []
		var width: CGFloat = 0
	}

	struct Tie {
		let from: String
		let to: String
		let rel: String
		let weight: Int
	}

	static let cli = NSHomeDirectory() + "/.local/bin/slybar"
	static let kinds: [(String, String, Int)] = [("project", "projects", 0xd5b778), ("plan", "plans", 0xf2a66b), ("package", "packages", 0xe8bf6a), ("dir", "dirs", 0xe06c75), ("file", "files", 0x6aab73), ("symbol", "symbols", 0xe5c07b), ("dependency", "dependencies", 0xb48ead), ("external", "externals", 0x2aacb8), ("task", "tasks", 0x56a8f5), ("record", "records", 0xff7eb6)]
	static let others = [0x57c1c8, 0xc9a26d, 0x7aa2f7, 0xf7768e, 0x9ece6a, 0xbb9af7]
	static let lift: [String: CGFloat] = ["task": 1.4, "record": -1.4, "plan": 0.8]
	@ObservedObject var model: Model
	let scope: String
	@State private var chosen = ""
	@State private var term = ""
	@State private var nodes: [Node] = []
	@State private var ties: [Tie] = []
	@State private var laid: ([Galaxy.Spot], [(String, String)]) = ([], [])
	@State private var title = ""
	@State private var base = ""
	@State private var zoom: CGFloat = 1
	@State private var pinch: CGFloat = 1
	@State private var problem = ""
	@State private var loading = false
	@State private var plans: [(Int, String)] = []
	@State private var over = ""
	@State private var kept = ""
	@State private var home: (String, SCNVector3, CGFloat)?

	var shown: String {
		chosen.isEmpty ? scope : chosen
	}

	static func tint(_ kind: String) -> NSColor {
		Sheet.tone(kinds.first { $0.0 == kind }?.2 ?? others[kind.utf8.reduce(0) { $0 + Int($1) } % others.count])
	}

	static func args(_ scope: String) -> [String] {
		let words = scope.split(separator: " ", maxSplits: 1).map(String.init)
		guard words.count > 1 else { return ["graph"] + words }
		return ["graph", words[0]] + (words[0] == "find" ? words[1].split(separator: " ").map(String.init) : [words[1]])
	}

	static func aim(_ node: Node) -> String? {
		switch node.kind {
		case "dir", "package", "file": return node.path.isEmpty ? nil : "box " + node.path
		case "symbol": return "box " + node.label
		default: return nil
		}
	}

	static func lay(_ nodes: [Node], _ ties: [Tie]) -> ([Galaxy.Spot], [(String, String)]) {
		var degree: [String: Int] = [:]
		for tie in ties {
			degree[tie.from, default: 0] += 1
			degree[tie.to, default: 0] += 1
		}
		func reach(_ count: Int) -> CGFloat {
			0.7 + 0.3 * sqrt(CGFloat(count))
		}
		let gold: CGFloat = 2.39996
		let known = Dictionary(nodes.map { ($0.id, $0) }) { first, _ in first }
		func home(_ node: Node) -> String {
			var up = known[node.parent]
			while let held = up, !["dir", "package", "plan"].contains(held.kind) {
				up = known[held.parent]
			}
			return up?.id ?? ""
		}
		let outer = nodes.filter { $0.kind == "dependency" || $0.kind == "external" }
		let homes = Dictionary(grouping: nodes.filter { !["project", "dir", "package", "plan", "dependency", "external"].contains($0.kind) && !home($0).isEmpty }, by: home)
		let groups = homes.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
		let anchors = Dictionary(uniqueKeysWithValues: groups.compactMap { group in known[group.key].map { (group.key, $0) } })
		let taken = Set(anchors.values.map(\.id) + outer.map(\.id) + groups.flatMap { $0.value.map(\.id) })
		let middle = nodes.filter { !taken.contains($0.id) }
		let wide = groups.map { reach($0.value.count) }.max() ?? 0
		let heart = middle.isEmpty ? 0 : reach(middle.count)
		let girth = groups.reduce(CGFloat(0)) { $0 + 2 * reach($1.value.count) + 0.6 }
		var ring = groups.count > 1 ? max(girth / (2 * .pi), wide * 1.2) : 0
		if heart > 0, !groups.isEmpty {
			ring = max(ring, heart + wide + 0.8)
		}
		let rim = max(max(ring + wide, heart) + 3, CGFloat(outer.count) * 0.55 / (2 * .pi))
		var at: [String: SCNVector3] = [:]
		for (n, group) in groups.enumerated() {
			let around = CGFloat(n) / CGFloat(groups.count) * .pi * 2
			let center = SCNVector3(ring * cos(around), 0, ring * sin(around))
			if let anchor = anchors[group.key] {
				at[anchor.id] = center
			}
			for (m, node) in group.value.enumerated() {
				let turn = CGFloat(m) * gold
				let out = 0.5 + 0.3 * sqrt(CGFloat(m + 1))
				at[node.id] = SCNVector3(center.x + out * cos(turn), CGFloat(m % 5 - 2) * 0.2, center.z + out * sin(turn))
			}
		}
		for (m, node) in middle.enumerated() {
			let turn = CGFloat(m) * gold
			let out = heart * sqrt(CGFloat(m) / CGFloat(middle.count))
			at[node.id] = SCNVector3(out * cos(turn), (lift[node.kind] ?? 0) + CGFloat(m % 3 - 1) * 0.15, out * sin(turn))
		}
		for (n, node) in outer.enumerated() {
			let around = CGFloat(n) / CGFloat(outer.count) * .pi * 2
			at[node.id] = SCNVector3(rim * cos(around), CGFloat(n % 3 - 1) * 0.7, rim * sin(around))
		}
		let named = Set(nodes.sorted { (degree[$0.id] ?? 0, $1.id) > (degree[$1.id] ?? 0, $0.id) }.prefix(40).map(\.id))
		let spots = nodes.compactMap { node -> Galaxy.Spot? in
			guard let place = at[node.id] else { return nil }
			let base = tint(node.kind)
			let tone = node.state == "planned" ? base.blended(withFraction: 0.55, of: NSColor(white: 0.3, alpha: 1)) ?? base : base
			let site = node.path.isEmpty ? "" : node.path + (node.line.map { ":\($0)" } ?? "")
			return Galaxy.Spot(id: node.id, kind: node.kind, title: node.label, detail: [site, node.note].filter { !$0.isEmpty }.joined(separator: "\n"), color: tone, size: min(0.45, 0.08 + 0.06 * log2(1 + CGFloat(degree[node.id] ?? 0))),
				at: place, live: false, label: named.contains(node.id) ? String(node.label.prefix(28)) : "", target: node.path)
		}
		var once: Set<String> = []
		let links = ties.filter { at[$0.from] != nil && at[$0.to] != nil && once.insert($0.from + ">" + $0.to).inserted }.map { ($0.from, $0.to) }
		return (spots, links)
	}

	static func band(_ node: Node) -> String {
		node.kind == "dir" ? "folder" : node.kind == "symbol" ? (node.form.isEmpty ? "symbol" : node.form) : node.kind
	}

	static func tier(_ nodes: [Node]) -> Tier {
		let known = Set(nodes.map(\.id))
		var kids: [String: [Node]] = [:]
		var tops: [Node] = []
		for node in nodes.sorted(by: { ($0.kind, $0.label) < ($1.kind, $1.label) }) {
			if known.contains(node.parent) {
				kids[node.parent, default: []].append(node)
			} else {
				tops.append(node)
			}
		}
		var out = Tier()
		func walk(_ node: Node) {
			let held = kids[node.id] ?? []
			guard let first = held.first, let last = held.last else {
				out.slots[node.id] = out.width + 0.5
				out.width += 1
				return
			}
			held.forEach(walk)
			out.slots[node.id] = ((out.slots[first.id] ?? 0) + (out.slots[last.id] ?? 0)) / 2
		}
		tops.forEach(walk)
		let layers = Array(Set(nodes.map(\.layer))).sorted()
		for node in nodes {
			out.rows[node.id] = layers.firstIndex(of: node.layer) ?? 0
		}
		out.bands = layers.map { layer in
			var seen: [String] = []
			for node in nodes where node.layer == layer && !seen.contains(band(node)) {
				seen.append(band(node))
			}
			return seen.joined(separator: " · ")
		}
		return out
	}

	func layerPick(_ node: Node) {
		if ["dir", "package", "file"].contains(node.kind), let aim = Drawing.aim(node) {
			chosen = aim
		} else {
			pick(node.id)
		}
	}

	func climb(_ node: Node) {
		if node.kind == "project" {
			chosen = "repo"
		} else if let aim = Drawing.aim(node) {
			chosen = aim
		}
	}

	var trail: some View {
		let known = Dictionary(nodes.map { ($0.id, $0) }) { first, _ in first }
		var chain: [Node] = []
		var up = known[base]
		while let node = up {
			chain.insert(node, at: 0)
			up = known[node.parent]
		}
		return HStack(spacing: 4) {
			ForEach(Array(chain.enumerated()), id: \.element.id) { at, node in
				if at > 0 {
					Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim)
				}
				Hover { over in
					Text(node.kind == "dir" ? (node.label as NSString).lastPathComponent : node.label).font(.system(size: 11, weight: node.id == base ? .semibold : .regular)).foregroundStyle(node.id == base ? Ink.fg : over ? Color.white : Ink.dim).lineLimit(1)
						.padding(.horizontal, 6).padding(.vertical, 2)
						.background(RoundedRectangle(cornerRadius: 5).fill(over ? Ink.hover : Color.clear))
						.contentShape(Rectangle())
						.onTapGesture { climb(node) }
				}
				.tip(node.path.isEmpty ? node.label : node.path)
			}
			Spacer(minLength: 0)
		}
		.padding(.horizontal, 10).padding(.vertical, 3).background(Ink.pane)
	}

	func box(_ node: Node, _ width: CGFloat, _ height: CGFloat) -> some View {
		let tint = Color(nsColor: Drawing.tint(node.kind))
		let root = node.id == base
		return VStack(spacing: 1) {
			Text(node.kind == "dir" || node.kind == "file" ? (node.label as NSString).lastPathComponent : node.label).font(.system(size: 10.5, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
			Text(Drawing.band(node)).font(.system(size: 8.5)).foregroundStyle(Ink.dim).lineLimit(1)
		}
		.padding(.horizontal, 4)
		.frame(width: width, height: height)
		.background(RoundedRectangle(cornerRadius: 7).fill(tint.opacity(node.state == "planned" ? 0.08 : over == node.id ? 0.3 : 0.16)))
		.overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(root ? Ink.accent : tint.opacity(over == node.id ? 1 : 0.55), lineWidth: root ? 2 : 1))
		.contentShape(Rectangle())
		.onHover { inside in
			over = inside ? node.id : ""
			if inside { kept = node.id }
		}
		.onTapGesture { layerPick(node) }
	}

	var layered: some View {
		let tier = Drawing.tier(nodes)
		let level = min(3, max(0.3, zoom * pinch))
		return GeometryReader { area in
			let across = min(max(area.size.width / 6, 120), 190)
			let down = min(max(area.size.height / 5, 56), 84)
			let gutter = across * 0.7
			let wide = gutter + tier.width * across
			let high = CGFloat(max(tier.bands.count, 1)) * down
			let spot = { (id: String) -> CGPoint in CGPoint(x: gutter + (tier.slots[id] ?? 0) * across, y: (CGFloat(tier.rows[id] ?? 0) + 0.5) * down) }
			ScrollView([.horizontal, .vertical]) {
				ZStack(alignment: .topLeading) {
					ForEach(Array(tier.bands.enumerated()), id: \.offset) { at, name in
						Rectangle().fill(at % 2 == 0 ? Color.white.opacity(0.025) : Color.clear).frame(width: wide, height: down).position(x: wide / 2, y: (CGFloat(at) + 0.5) * down)
						Text(name.uppercased()).font(.system(size: 9, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).lineLimit(2)
							.frame(width: gutter - 10, alignment: .leading).position(x: 5 + (gutter - 10) / 2, y: (CGFloat(at) + 0.5) * down)
					}
					Canvas { context, _ in
						let half = down * 0.32
						for node in nodes where tier.slots[node.parent] != nil {
							let from = spot(node.parent), to = spot(node.id)
							let mid = (from.y + to.y) / 2
							var line = Path()
							line.move(to: CGPoint(x: from.x, y: from.y + half))
							line.addLine(to: CGPoint(x: from.x, y: mid))
							line.addLine(to: CGPoint(x: to.x, y: mid))
							line.addLine(to: CGPoint(x: to.x, y: to.y - half))
							context.stroke(line, with: .color(Color.white.opacity(0.22)), lineWidth: 1)
						}
						for tie in ties where tie.rel == "imports" || tie.rel == "calls" {
							guard tier.slots[tie.from] != nil, tier.slots[tie.to] != nil else { continue }
							var line = Path()
							line.move(to: spot(tie.from))
							line.addLine(to: spot(tie.to))
							context.stroke(line, with: .color(Color(nsColor: Drawing.tint(tie.rel == "imports" ? "dependency" : "symbol")).opacity(0.45)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
						}
					}
					.frame(width: wide, height: high)
					ForEach(nodes, id: \.id) { node in
						box(node, across * 0.88, down * 0.64).position(spot(node.id))
					}
				}
				.frame(width: wide, height: high)
				.scaleEffect(level, anchor: .topLeading)
				.frame(width: wide * level, height: high * level, alignment: .topLeading)
			}
			.scrollIndicators(.visible)
			.gesture(MagnifyGesture().onChanged { pinch = $0.magnification }.onEnded { done in
				zoom = min(3, max(0.3, zoom * done.magnification))
				pinch = 1
			})
		}
	}

	func load() {
		let scope = shown
		let dir = model.repo
		loading = true
		DispatchQueue.global().async {
			let ran = call(Drawing.cli, Drawing.args(scope) + ["--json", "--limit", "400"], dir: dir.isEmpty ? nil : dir)
			let found = (try? JSONSerialization.jsonObject(with: ran.out)) as? [String: Any]
			let got = (found?["nodes"] as? [[String: Any]] ?? []).map { one in
				Node(id: one["id"] as? String ?? "", kind: one["kind"] as? String ?? "", label: one["label"] as? String ?? "", parent: one["parent"] as? String ?? "", layer: one["layer"] as? Int ?? 0, form: one["form"] as? String ?? "", note: one["note"] as? String ?? "", path: one["path"] as? String ?? "", line: one["line"] as? Int, state: one["state"] as? String ?? "")
			}
			let tied = (found?["edges"] as? [[String: Any]] ?? []).map { one in
				Tie(from: one["from"] as? String ?? "", to: one["to"] as? String ?? "", rel: one["rel"] as? String ?? "", weight: one["weight"] as? Int ?? 1)
			}
			let spread = Drawing.lay(got, tied)
			let far = spread.0.map { hypot($0.at.x, $0.at.z) }.max() ?? 0
			DispatchQueue.main.async {
				guard scope == shown else { return }
				nodes = got
				ties = tied
				laid = spread
				title = found?["title"] as? String ?? ""
				base = found?["root"] as? String ?? ""
				problem = dir.isEmpty ? "no repo is open" : found == nil ? "slybar graph " + scope + " answered nothing in " + (dir as NSString).lastPathComponent : got.isEmpty ? "nothing to draw for " + scope : ""
				kept = ""
				home = (scope + "\t\(Date().timeIntervalSince1970)", SCNVector3(0, 0, 0), min(90, max(8, far * 2.4 + 4)))
				loading = false
			}
		}
	}

	func listPlans() {
		let dir = model.repo
		DispatchQueue.global().async {
			let ran = call(Drawing.cli, ["graph", "plan", "list", "--json"], dir: dir.isEmpty ? nil : dir)
			let found = String(decoding: ran.out, as: UTF8.self).split(separator: "\n").compactMap { line in
				(try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any]
			}.compactMap { one in
				(one["id"] as? Int).map { ($0, one["title"] as? String ?? "") }
			}
			DispatchQueue.main.async { plans = found }
		}
	}

	func source(_ flag: String, _ name: String) {
		let scope = shown
		let dir = model.repo
		DispatchQueue.global().async {
			let ran = call(Drawing.cli, Drawing.args(scope) + [flag, "--limit", "400"], dir: dir.isEmpty ? nil : dir)
			let text = String(decoding: ran.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			DispatchQueue.main.async {
				guard ran.code == 0, !text.isEmpty else {
					model.status = "slybar graph " + scope + " gave no " + name + " source"
					return
				}
				copy(text)
				model.status = name + " source of " + scope + " copied"
			}
		}
	}

	func pick(_ id: String) {
		guard let node = nodes.first(where: { $0.id == id }) else { return }
		let places = node.path.hasPrefix("/") ? [node.path] : [model.repo + "/" + node.path, model.repo + "/.claude/tasks/" + node.path]
		let file = node.path.isEmpty ? nil : places.first { place in
			var folder: ObjCBool = false
			return FileManager.default.fileExists(atPath: place, isDirectory: &folder) && !folder.boolValue
		}
		if let file {
			model.boardOpen = false
			model.memoryOpen = false
			model.inspected = ""
			model.jump(file, node.line)
		} else if let aim = Drawing.aim(node) {
			chosen = aim
		}
	}

	func choice(_ name: String, _ value: String, _ tip: String) -> some View {
		Hover { over in
			Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(shown == value ? Ink.fg : over ? Color.white : Ink.dim)
				.padding(.horizontal, 7).padding(.vertical, 3)
				.background(RoundedRectangle(cornerRadius: 6).fill(shown == value ? Ink.accent.opacity(0.22) : Color.clear))
				.contentShape(Rectangle())
				.onTapGesture { chosen = value }
		}
		.tip(tip)
	}

	func find() {
		let text = term.trimmingCharacters(in: .whitespacesAndNewlines)
		if !text.isEmpty {
			chosen = "find " + text
		}
	}

	var strip: some View {
		HStack(spacing: 8) {
			Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(Ink.accent)
			Toggles {
				choice("Repo", "repo", "Every folder of this repo and what each imports")
				choice("External", "external", "What this repo imports from outside it")
				choice("All", "all", "Every indexed project")
				if !model.file.isEmpty {
					choice("This file", "box " + model.file, "The open file with its symbols, callers, dependencies, tasks and records")
				}
			}
			Menu {
				if plans.isEmpty {
					Button("No plans in this repo") {}.disabled(true)
				}
				ForEach(plans, id: \.0) { plan in
					Button("#\(plan.0) " + plan.1) { chosen = "plan \(plan.0)" }
				}
			} label: {
				Image(systemName: "square.stack.3d.up").font(.system(size: 12)).foregroundStyle(shown.hasPrefix("plan ") ? Ink.accent : Ink.dim)
				if shown.hasPrefix("plan ") {
					Text(shown).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.accent)
				}
			}
			.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip("The plans drawn in this repo")
			TextField("Find words or /regexp/", text: $term)
				.textFieldStyle(.plain).font(.system(size: 11.5)).padding(.horizontal, 8).padding(.vertical, 3)
				.background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06))).frame(maxWidth: 220)
				.onSubmit { find() }
			Toggles {
				Icon(name: "circle.hexagongrid", on: !model.layers, tip: "Web: the graph in 3D, clustered by the folder that holds each node") { model.layers = false }
				Icon(name: "list.bullet.indent", on: model.layers, tip: "Layers: the graph top down, one band per layer, parents joined to what they contain") { model.layers = true }
			}
			Text(loading ? "reading the index" : problem.isEmpty ? title + " · \(nodes.count) nodes · \(ties.count) edges" : problem)
				.font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
			Spacer(minLength: 8)
			if model.layers {
				Icon(name: "minus.magnifyingglass", tip: "Zoom out, or pinch") { zoom = max(0.3, zoom / 1.25) }
				Icon(name: "plus.magnifyingglass", tip: "Zoom in, or pinch") { zoom = min(3, zoom * 1.25) }
			}
			Icon(name: "doc.on.doc", tip: "Copy the D2 source of this graph") { source("--d2", "D2") }
			Icon(name: "square.on.square", tip: "Copy the Mermaid source of this graph") { source("--mermaid", "Mermaid") }
		}
		.padding(.horizontal, 10).padding(.vertical, 5).background(Ink.pane)
	}

	func header(_ node: Node) -> some View {
		let tied = ties.filter { $0.from == node.id || $0.to == node.id }
		let rels = Dictionary(grouping: tied, by: \.rel).map { $0.key + " " + String($0.value.reduce(0) { $0 + $1.weight }) }.sorted().joined(separator: " · ")
		let color = Color(nsColor: Drawing.tint(node.kind))
		return VStack(alignment: .leading, spacing: 2) {
			HStack(spacing: 7) {
				Circle().fill(color).frame(width: 8, height: 8).shadow(color: color, radius: 4)
				Text(node.kind.uppercased()).font(.system(size: 9.5, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
				Text(node.label).font(.system(size: 12, weight: .semibold)).lineLimit(2)
				if !node.state.isEmpty {
					Text(node.state).font(.system(size: 9.5, weight: .medium)).foregroundStyle(Ink.dim).padding(.horizontal, 5).background(Capsule().fill(Ink.hover))
				}
				if let aim = Drawing.aim(node) {
					Icon(name: "scope", on: shown == aim, size: 10, tip: "Draw " + aim) { chosen = aim }
				}
			}
			if !node.note.isEmpty {
				Text(node.note).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(3).padding(.leading, 15)
			}
			if !node.path.isEmpty {
				Text(node.path + (node.line.map { ":\($0)" } ?? "")).font(.system(size: 10.5)).foregroundStyle(Ink.accent).lineLimit(1).truncationMode(.head).padding(.leading, 15)
			}
			Text(tied.isEmpty ? "no links" : "\(tied.count) links · " + rels).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(2).padding(.leading, 15)
		}
		.padding(8)
		.frame(maxWidth: 460, alignment: .leading)
		.background(RoundedRectangle(cornerRadius: 8).fill(Ink.pane))
	}

	var body: some View {
		let counted = Dictionary(grouping: nodes, by: \.kind).mapValues(\.count)
		let known = Drawing.kinds.map(\.0)
		let present = known.filter { counted[$0] != nil } + counted.keys.filter { !known.contains($0) }.sorted()
		let node = nodes.first { $0.id == (over.isEmpty ? kept : over) }
		VStack(spacing: 0) {
			strip
			Rectangle().fill(Ink.line).frame(height: 1)
			if model.layers {
				trail
			}
			ZStack(alignment: .topLeading) {
				if model.layers {
					layered
				} else {
					Graph(spots: laid.0, links: laid.1, flashes: [:], hover: { id in
						over = id
						if !id.isEmpty { kept = id }
					}, pick: pick, read: { $0.detail }, home: home)
				}
				if nodes.isEmpty {
					Text(loading ? "reading the index" : problem).font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, maxHeight: .infinity)
						.allowsHitTesting(false)
				}
				if let node {
					header(node).padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
				}
				VStack(alignment: .leading, spacing: 0) {
					Spacer(minLength: 0)
					HStack(spacing: 12) {
						ForEach(present, id: \.self) { kind in
							HStack(spacing: 5) {
								Circle().fill(Color(nsColor: Drawing.tint(kind))).frame(width: 6, height: 6).shadow(color: Color(nsColor: Drawing.tint(kind)), radius: 3)
								Text("\(counted[kind] ?? 0) " + (Drawing.kinds.first { $0.0 == kind }?.1 ?? kind)).monospacedDigit()
							}
						}
						Spacer(minLength: 8)
						Text(model.layers ? "scroll pans, pinch zooms, click a folder or file re-roots the tree on it, a symbol opens the code, dashed lines are imports and calls" : "drag orbits, shift or right drag pans, scroll or pinch zooms, click opens the code, a folder re-scopes").foregroundStyle(Ink.dim.opacity(0.7))
					}
					.font(.system(size: 10.5)).foregroundStyle(Ink.dim)
				}
				.padding(10)
				.allowsHitTesting(false)
			}
		}
		.clipShape(RoundedRectangle(cornerRadius: 10))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.onAppear {
			load()
			listPlans()
		}
		.onChange(of: scope) { chosen = "" }
		.onChange(of: shown) { load() }
		.onChange(of: model.repo) {
			load()
			listPlans()
		}
		.onChange(of: model.indexed) {
			load()
			listPlans()
		}
	}
}

struct Orbit: View {
	@ObservedObject var model: Model
	@ObservedObject var live: Live
	let cards: [Card]
	@State private var over = ""
	@State private var code = Code()
	@State private var lens = ""
	@State private var home: (String, SCNVector3, CGFloat)?
	static let kinds: [(String, String, Int)] = [("session", "sessions", 0xf2a66b), ("agent", "agents", 0xd5b778), ("task", "tasks", 0x56a8f5), ("commit", "commits", 0x57c1c8), ("file", "files", 0x6aab73), ("tool", "tools", 0x2aacb8), ("skill", "skills", 0xc9a26d), ("search", "searches", 0xff7eb6), ("module", "modules", 0xe06c75), ("package", "packages", 0xb48ead), ("symbol", "symbols", 0xe5c07b)]
	static let code: Set<String> = ["module", "package", "symbol"]

	static func tint(_ kind: String) -> NSColor {
		Sheet.tone(kinds.first { $0.0 == kind }?.2 ?? 0x9aa0a8)
	}

	static func lay(_ agents: [Agent], _ feeds: [Feed], _ cards: [Card], _ commits: [Commit], _ trees: [String: String], _ repos: [String], _ moves: [Move], code: ([Galaxy.Spot], [(String, String)]) = ([], [])) -> ([Galaxy.Spot], [(String, String)], [String: String]) {
		func hash(_ text: String) -> CGFloat {
			var mixed: UInt64 = 1469598103934665603
			for byte in text.utf8 {
				mixed = (mixed ^ UInt64(byte)) &* 1099511628211
			}
			return CGFloat(mixed % 10007) / 10007
		}
		var spots: [Galaxy.Spot] = []
		var links: [(String, String)] = []
		var at: [String: SCNVector3] = [:]
		for spot in code.0 where at[spot.id] == nil {
			spots.append(spot)
			at[spot.id] = spot.at
		}
		func put(_ spot: Galaxy.Spot) {
			guard at[spot.id] == nil, spots.count < 420 + code.0.count else { return }
			spots.append(spot)
			at[spot.id] = spot.at
		}
		let roots = (repos + Array(trees.values)).sorted { $0.count > $1.count }
		func local(_ path: String) -> String {
			roots.first { path.hasPrefix($0 + "/") }.map { String(path.dropFirst($0.count + 1)) } ?? path
		}
		for (n, agent) in agents.enumerated() {
			let around = CGFloat(n) / CGFloat(max(agents.count, 1)) * .pi * 2
			let far: CGFloat = agents.count > 1 ? 2.9 : 0
			put(Galaxy.Spot(id: "s:" + agent.sid, kind: "session", title: agent.name, detail: agent.state + " · " + agent.dir, color: Orbit.tint("session"), size: 0.46,
				at: SCNVector3(far * cos(around), 4.8, far * sin(around)), live: agent.state == "working", label: agent.name, target: agent.dir))
		}
		let helpers = Dictionary(grouping: feeds.filter { feed in agents.first { $0.sid == feed.group }?.logs.first != feed.id }, by: \.group)
		for (group, list) in helpers {
			guard let center = at["s:" + group] else { continue }
			for (k, feed) in list.enumerated() {
				let around = CGFloat(k) / CGFloat(list.count) * .pi * 2 + hash(group) * .pi
				put(Galaxy.Spot(id: "a:" + feed.id, kind: "agent", title: feed.name, detail: [feed.detail, feed.model].filter { !$0.isEmpty }.joined(separator: " · "), color: Orbit.tint("agent"), size: 0.2,
					at: SCNVector3(center.x + 1.3 * cos(around), center.y + (k % 2 == 0 ? 0.4 : -0.4), center.z + 1.3 * sin(around)), live: feed.busy, label: feed.name, target: ""))
				links.append(("a:" + feed.id, "s:" + group))
			}
		}
		let shown = Array(commits.prefix(40))
		var files = 0
		let now = Date().timeIntervalSince1970
		for (n, commit) in shown.enumerated() {
			let around = CGFloat(n) * 0.42 + .pi / 2
			let high = 2.6 - CGFloat(n) * 0.36
			let id = "c:" + commit.repo + ":" + commit.id
			let fresh = now - commit.at < 900
			put(Galaxy.Spot(id: id, kind: "commit", title: commit.subject, detail: [commit.id, commit.who, commit.when, (commit.repo as NSString).lastPathComponent].joined(separator: " · "), color: Orbit.tint("commit"), size: n == 0 ? 0.2 : 0.14,
				at: SCNVector3(5.6 * cos(around), high, 5.6 * sin(around)), live: fresh, label: n < 5 ? String(commit.subject.prefix(34)) : "", target: commit.repo))
			if n > 0, shown[n - 1].repo == commit.repo {
				links.append(("c:" + commit.repo + ":" + shown[n - 1].id, id))
			}
			for file in commit.files.prefix(14) {
				let key = "f:" + file
				if at[key] == nil, files < 170 {
					let side = around + (hash(file) - 0.5) * 0.55
					let far = 7.4 + hash(file + "r") * 1.9
					let folder = file.split(separator: "/").first.map(String.init) ?? file
					put(Galaxy.Spot(id: key, kind: "file", title: (file as NSString).lastPathComponent, detail: file, color: Orbit.tint("file"), size: 0.075,
						at: SCNVector3(far * cos(side), high + (hash(file + "y") - 0.5) * 0.9, far * sin(side)), live: false, label: "", target: commit.repo + "/" + file))
					files += 1
				}
				if at[key] != nil {
					links.append((key, id))
				}
			}
		}
		for agent in agents {
			guard let center = at["s:" + agent.sid] else { continue }
			for (k, path) in agent.files.enumerated() {
				let key = "f:" + local(path)
				let act = agent.acts[path] ?? "reads"
				let around = hash(path) * .pi * 2
				put(Galaxy.Spot(id: key, kind: "file", title: (path as NSString).lastPathComponent, detail: local(path) + " · " + act + " by " + agent.name, color: Orbit.tint("file"), size: 0.09,
					at: SCNVector3(center.x + 2.2 * cos(around), center.y - 1.4 - CGFloat(k) * 0.14, center.z + 2.2 * sin(around)), live: act != "reads", label: "", target: path))
				links.append(("s:" + agent.sid, key))
			}
		}
		let recent = Date().addingTimeInterval(-3 * 86400)
		let order = Board.domains.map(\.0)
		func carried(_ card: Card, _ commit: Commit) -> Bool {
			!card.tree.isEmpty && (commit.refs.contains(card.tree) || commit.subject.contains(card.tree))
		}
		let tasks = cards.filter { card in card.status != "done" || card.updated > recent || shown.contains { carried(card, $0) } }
			.sorted { ((order.firstIndex(of: $0.domain) ?? 9), Int($0.number) ?? 0) < ((order.firstIndex(of: $1.domain) ?? 9), Int($1.number) ?? 0) }.prefix(70)
		let slots = CGFloat(tasks.count) + CGFloat(Set(tasks.map(\.domain)).count) * 1.5
		var slot: CGFloat = 0
		var last: String?
		let lift: [String: CGFloat] = ["doing": 0.9, "staged": 0.5, "review": 0.5, "testing": 0.3, "blocked": -0.4, "done": -1]
		for card in tasks {
			if card.domain != last {
				slot += 1.5
				last = card.domain
			}
			let around = slot / max(slots, 1) * .pi * 2
			slot += 1
			let base = Sheet.tone(Board.domains.first { $0.0 == card.domain }?.1 ?? 0x9aa0a8)
			let id = "t:" + card.id
			let move = moves.first { $0.card == card.id }
			put(Galaxy.Spot(id: id, kind: "task", title: "#" + card.number + " " + card.title, detail: [move.map { ($0.from.isEmpty ? "" : $0.from + " to ") + $0.to + " " + Board.age($0.at) } ?? card.status, card.kind, card.domain, card.tree, card.session].filter { !$0.isEmpty }.joined(separator: " · "),
				color: card.status == "done" ? base.blended(withFraction: 0.55, of: NSColor(white: 0.3, alpha: 1)) ?? base : base, size: card.status == "doing" ? 0.3 : card.status == "done" ? 0.15 : 0.22,
				at: SCNVector3(9.2 * cos(around), 1.2 + (lift[card.status] ?? 0), 9.2 * sin(around)), live: card.status == "doing", label: "#" + card.number + (move.map { " " + $0.to + " " + Board.age($0.at) } ?? ""), target: card.id))
			if let agent = agents.first(where: { $0.name == card.session }) {
				links.append(("s:" + agent.sid, id))
			}
			for feed in feeds where !card.tree.isEmpty && feed.trees.contains(card.tree) {
				links.append((agents.first { $0.sid == feed.group }?.logs.first == feed.id ? "s:" + feed.group : "a:" + feed.id, id))
			}
			for commit in shown where carried(card, commit) {
				links.append((id, "c:" + commit.repo + ":" + commit.id))
			}
		}
		let searching: Set<String> = ["Grep", "Glob", "WebSearch", "ToolSearch"]
		for feed in feeds {
			let main = agents.first { $0.sid == feed.group }?.logs.first == feed.id
			let task = tasks.first { !$0.tree.isEmpty && feed.trees.contains($0.tree) }.map { "t:" + $0.id }
			let owner = task ?? (main ? "s:" + feed.group : "a:" + feed.id)
			guard let center = at[owner] else { continue }
			let used = feed.tools.sorted { $0.value > $1.value }.prefix(8)
			for (k, entry) in used.enumerated() {
				let skill = entry.key.hasPrefix("Skill ")
				let name = skill ? String(entry.key.dropFirst(6)) : entry.key
				let id = (skill ? "k:" : "o:") + feed.id + "\t" + entry.key
				let around = CGFloat(k) / CGFloat(max(used.count, 1)) * .pi * 2 + hash(feed.id) * .pi
				put(Galaxy.Spot(id: id, kind: skill ? "skill" : "tool", title: name, detail: "\(entry.value) calls by " + feed.name, color: Orbit.tint(skill ? "skill" : "tool"), size: 0.07 + min(CGFloat(entry.value), 40) * 0.003,
					at: SCNVector3(center.x + 1.1 * cos(around), center.y - 0.9, center.z + 1.1 * sin(around)), live: false, label: name + " \(entry.value)", target: feed.id))
				links.append((owner, id))
			}
			var asked: [String] = []
			for line in feed.lines.reversed() {
				let tool = String(line.prefix { $0 != " " })
				let rest = String(line.dropFirst(tool.count)).trimmingCharacters(in: .whitespaces)
				if searching.contains(tool), !rest.isEmpty, !asked.contains(rest), asked.count < 4 {
					asked.append(rest)
				}
			}
			for (k, query) in asked.enumerated() {
				let id = "q:" + feed.id + "\t" + query
				let around = CGFloat(k) / 4 * .pi * 2 + hash(query) * 0.6
				put(Galaxy.Spot(id: id, kind: "search", title: query, detail: "searched by " + feed.name, color: Orbit.tint("search"), size: 0.07,
					at: SCNVector3(center.x + 1.4 * cos(around), center.y + 0.7, center.z + 1.4 * sin(around)), live: false, label: String(query.prefix(28)), target: feed.id))
				links.append((owner, id))
			}
			guard !main else { continue }
			let touched = feed.files.suffix(12)
			for (k, entry) in touched.enumerated() {
				let parts = entry.components(separatedBy: "\t")
				guard parts.count == 2 else { continue }
				let key = "f:" + local(parts[1])
				let around = hash(parts[1]) * .pi * 2
				put(Galaxy.Spot(id: key, kind: "file", title: (parts[1] as NSString).lastPathComponent, detail: local(parts[1]) + " · " + parts[0] + " by " + feed.name, color: Orbit.tint("file"), size: 0.09,
					at: SCNVector3(center.x + 1.8 * cos(around), center.y - 1.3 - CGFloat(k) * 0.1, center.z + 1.8 * sin(around)), live: parts[0] != "reads", label: "", target: parts[1]))
				links.append((owner, key))
			}
			if feed.files.count > touched.count {
				let id = "m:" + feed.id
				put(Galaxy.Spot(id: id, kind: "file", title: "\(feed.files.count - touched.count) more files", detail: "read or touched earlier by " + feed.name, color: Orbit.tint("file").blended(withFraction: 0.5, of: .gray) ?? Orbit.tint("file"), size: 0.12,
					at: SCNVector3(center.x, center.y - 2.1, center.z), live: false, label: "+\(feed.files.count - touched.count) files", target: feed.id))
				links.append((owner, id))
			}
		}
		for link in code.1 {
			if link.0.hasPrefix("c?") {
				let sha = link.0.dropFirst(2)
				if let commit = shown.first(where: { !$0.id.isEmpty && sha.hasPrefix($0.id) }) { links.append(("c:" + commit.repo + ":" + commit.id, link.1)) }
			} else {
				links.append(link)
			}
		}
		var once: Set<String> = []
		links = links.filter { at[$0.0] != nil && at[$0.1] != nil && once.insert($0.0 + ">" + $0.1).inserted }
		var flashes: [String: String] = [:]
		for move in moves where Date().timeIntervalSince(move.at) < 8 && !move.from.isEmpty {
			flashes["t:" + move.card] = move.id
		}
		return (spots, links, flashes)
	}

	func pick(_ id: String) {
		let key = String(id.dropFirst(2))
		switch id.prefix(2) {
		case "s:":
			if let agent = model.agents.first(where: { $0.sid == key }) {
				model.converse(agent, agent.name, agent.logs.first ?? "", "")
			}
		case "a:":
			if let feed = live.feeds.first(where: { $0.id == key }) {
				model.converse(model.agents.first { $0.sid == feed.group }, feed.name + (feed.detail.isEmpty ? "" : " · " + feed.detail), feed.id, "")
			}
		case "t:":
			if let card = cards.first(where: { $0.id == key }) {
				let agent = model.agents.first { $0.name == card.session }
				model.converse(agent, "#" + card.number + " " + card.title, agent?.logs.first ?? "", card.id)
			}
		case "c:":
			if let commit = live.commits.first(where: { $0.repo + ":" + $0.id == key }) {
				guard let file = commit.files.first, FileManager.default.fileExists(atPath: commit.repo + "/" + file) else {
					copy(commit.id)
					model.status = commit.id + " copied · " + commit.subject
					return
				}
				model.boardOpen = false
				model.jump(commit.repo + "/" + file, nil)
				model.compare(commit.id + "^")
				model.status = commit.id + " · " + commit.subject + " · \(commit.files.count) files"
			}
		case "y:":
			if let place = code.placed[id] {
				model.boardOpen = false
				model.jump(place.path, place.line)
			}
		case "d:":
			if let place = code.placed[id] {
				home = (id + "\t\(Date().timeIntervalSince1970)", place.at, place.kind == "module" ? 12 : 6)
			}
		case "o:", "k:", "q:", "m:":
			let owner = key.components(separatedBy: "\t")[0]
			if let feed = live.feeds.first(where: { $0.id == owner }) {
				model.converse(model.agents.first { $0.sid == feed.group }, feed.name + (feed.detail.isEmpty ? "" : " · " + feed.detail), feed.id, "")
			}
		default:
			let laid = Orbit.lay(model.agents, live.feeds, cards, live.commits, live.trees, live.repos, live.moves, code: model.atlas.isEmpty ? ([], []) : code.laid).0
			if let path = laid.first(where: { $0.id == id })?.target, FileManager.default.fileExists(atPath: path) {
				model.boardOpen = false
				model.jump(path, nil)
			}
		}
	}

	func read(_ spot: Galaxy.Spot) -> String {
		let key = String(spot.id.dropFirst(2))
		func head(_ path: String, _ count: Int) -> String {
			guard let handle = FileHandle(forReadingAtPath: path) else { return "" }
			let text = String(decoding: handle.readData(ofLength: 6000), as: UTF8.self)
			handle.closeFile()
			return text.split(separator: "\n", omittingEmptySubsequences: false).prefix(count).joined(separator: "\n")
		}
		switch spot.id.prefix(2) {
		case "t:":
			let text = head(key, 60)
			let parts = text.components(separatedBy: "\n---\n")
			let words = text.hasPrefix("---\n") && parts.count > 1 ? parts.dropFirst().joined(separator: "\n---\n") : text
			return ([spot.title] + words.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n", omittingEmptySubsequences: false).prefix(16).map(String.init)).joined(separator: "\n")
		case "c:":
			guard let commit = live.commits.first(where: { $0.repo + ":" + $0.id == key }) else { return spot.title }
			let message = String(decoding: git(commit.repo, ["log", "-1", "--format=%B", commit.id]).out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			return ((message.isEmpty ? commit.subject : message).split(separator: "\n").prefix(6).map(String.init) + commit.files.prefix(10).map { "· " + $0 }).joined(separator: "\n")
		case "y:", "d:":
			return code.read(spot.id)
		case "f:":
			let counts = code.read(spot.id)
			return counts.isEmpty ? head(spot.target, 14) : counts + "\n" + head(spot.target, 8)
		case "s:":
			return String((model.agents.first { $0.sid == key }?.last ?? "").prefix(900)).split(separator: "\n", omittingEmptySubsequences: false).prefix(16).joined(separator: "\n")
		case "a:":
			return (live.feeds.first { $0.id == key }?.lines.suffix(10) ?? []).joined(separator: "\n")
		case "o:", "k:", "q:":
			let parts = key.components(separatedBy: "\t")
			let name = parts.count > 1 ? parts[1] : ""
			let lines = live.feeds.first { $0.id == parts[0] }?.lines ?? []
			let hits = spot.id.hasPrefix("q:") ? lines.filter { $0.contains(name) } : spot.id.hasPrefix("k:") ? lines.filter { $0.hasPrefix("Skill ") } : lines.filter { $0.hasPrefix(name + " ") }
			return hits.suffix(8).joined(separator: "\n")
		default:
			return spot.detail
		}
	}

	func chart() {
		code.open(model.atlas)
		lens = code.shown
		guard !model.atlas.isEmpty else { return }
		code.lay(code.far, code.center)
		lens = code.shown
		home = ("atlas\t" + model.atlas + "\t\(Date().timeIntervalSince1970)", code.center, code.far)
		aim()
	}

	func aim() {
		let parts = model.graphAim.components(separatedBy: "\t")
		guard parts.count >= 3, parts[0] == model.atlas, let file = code.files.values.first(where: { $0.path == parts[0] + "/" + parts[1] }) else { return }
		code.lay(2.5, file.at)
		lens = code.shown
		home = ("aim\t" + model.graphAim, file.at, 2.5)
		over = parts[2] == "0" ? file.id : "y:" + parts[2]
	}

	func zoomed(_ far: CGFloat, _ aim: SCNVector3) {
		guard !model.atlas.isEmpty, code.key(far, aim) != code.key else { return }
		DispatchQueue.main.async {
			guard code.key(far, aim) != code.key else { return }
			code.lay(far, aim)
			lens = code.shown
		}
	}

	var body: some View {
		let laid = Orbit.lay(model.agents, live.feeds, cards, live.commits, live.trees, live.repos, live.moves, code: model.atlas.isEmpty ? ([], []) : code.laid)
		let counted = Dictionary(grouping: laid.0, by: \.kind).mapValues(\.count)
		let spot = laid.0.first { $0.id == over }
		ZStack(alignment: .topLeading) {
			Graph(spots: laid.0, links: laid.1, flashes: laid.2, hover: { over = $0 }, pick: pick, read: read, home: home, moved: zoomed)
			VStack(alignment: .leading, spacing: 0) {
				if let spot {
					HStack(spacing: 7) {
						Circle().fill(Color(nsColor: spot.color)).frame(width: 8, height: 8).shadow(color: Color(nsColor: spot.color), radius: 4)
						Text(spot.kind.uppercased()).font(.system(size: 9.5, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
						Text(spot.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
					}
					Text(spot.detail).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(2).padding(.leading, 15)
					let tie = "l.project_id = (SELECT id FROM projects WHERE root = ?1) AND " + (spot.id.hasPrefix("f:") ? "l.path = ?2" : "l.target_kind = 'symbol' AND EXISTS (SELECT 1 FROM symbols s JOIN files f ON f.id = s.file_id WHERE s.id = ?2 AND s.name = l.target AND f.path = l.path)")
					let ruled = spot.id.hasPrefix("f:") || spot.id.hasPrefix("y:") ? code.texts("SELECT count(DISTINCT r.id), (SELECT CASE WHEN r.project_id IS NULL THEN 'g' ELSE 'p' END || r.n || '  ' || r.q FROM links l JOIN memory_records r ON r.id = l.source_id AND r.replaced_by IS NULL WHERE l.source_kind = 'record' AND \(tie) ORDER BY r.t DESC LIMIT 1) FROM links l JOIN memory_records r ON r.id = l.source_id AND r.replaced_by IS NULL WHERE l.source_kind = 'record' AND \(tie)", [String(spot.id.dropFirst(2))]).first ?? [] : []
					if ruled.count == 2, let count = Int(ruled[0]), count > 0 {
						Text("\(count) ruling\(count == 1 ? "" : "s") · " + ruled[1]).font(.system(size: 11)).foregroundStyle(Ink.fg).lineLimit(2).padding(.leading, 15).padding(.top, 2)
					}
					if spot.id.hasPrefix("f:") || spot.id.hasPrefix("y:") {
						HStack(spacing: 14) {
							ForEach(code.series(spot.id), id: \.0) { entry in
								Spark(title: entry.0, values: entry.1, tint: Color(nsColor: spot.color))
							}
						}
						.padding(.leading, 15).padding(.top, 4)
					}
				}
				Spacer(minLength: 0)
				HStack(spacing: 12) {
					ForEach(Orbit.kinds, id: \.0) { kind in
						HStack(spacing: 5) {
							Circle().fill(Color(nsColor: Sheet.tone(kind.2))).frame(width: 6, height: 6).shadow(color: Color(nsColor: Sheet.tone(kind.2)), radius: 3)
							Text("\(counted[kind.0] ?? 0) " + kind.1).monospacedDigit()
						}
					}
					Spacer(minLength: 8)
					if !model.atlas.isEmpty {
						Text(lens).foregroundStyle(Ink.fg)
					}
					Text("drag orbits, shift or right drag pans, scroll or pinch zooms, come close to read, click opens, ⌘↵ fills the window").foregroundStyle(Ink.dim.opacity(0.7))
				}
				.font(.system(size: 10.5)).foregroundStyle(Ink.dim)
			}
			.padding(10)
			.allowsHitTesting(false)
			.animation(.easeOut(duration: 0.15), value: over)
		}
		.clipShape(RoundedRectangle(cornerRadius: 10))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.onAppear { chart() }
		.onChange(of: model.atlas) { chart() }
		.onChange(of: model.graphAim) { aim() }
	}
}

extension Orbit {
	final class Code {
		struct Place {
			var id: String
			var kind: String
			var title: String
			var label: String
			var detail: String
			var at: SCNVector3
			var size: CGFloat
			var weight: Int
			var path: String
			var line: Int?
		}

		static let names = ["modules", "packages", "files", "symbols"]
		static let named = "'function','method','type','const','component','table','view','sql_function'"
		var root = ""
		var db: OpaquePointer?
		var key = ""
		var shown = ""
		var center = SCNVector3(0, -14, 0)
		var far: CGFloat = 40
		var modules: [Place] = []
		var packages: [Place] = []
		var files: [Int: Place] = [:]
		var counts: [Int: Int] = [:]
		var pairs: [(String, String, Int)] = []
		var work: [(String, String)] = []
		var placed: [String: Place] = [:]
		var sparks: [String: [(String, [Int])]] = [:]
		var laid: ([Galaxy.Spot], [(String, String)]) = ([], [])

		deinit {
			sqlite3_close(db)
		}

		func rows(_ sql: String, _ args: [String] = []) -> [[Int]] {
			var out: [[Int]] = []
			each(db, sql, [root] + args) { out.append($0.map { Int($0) ?? 0 }) }
			return out
		}

		func texts(_ sql: String, _ args: [String] = []) -> [[String]] {
			var out: [[String]] = []
			each(db, sql, [root] + args) { out.append($0) }
			return out
		}

		static func level(_ far: CGFloat) -> Int {
			far >= 16 ? 0 : far >= 8 ? 1 : far >= 3.5 ? 2 : 3
		}

		static func module(_ dir: String) -> String {
			let parts = dir.split(separator: "/")
			return parts.count <= 2 ? dir : parts.prefix(2).joined(separator: "/")
		}

		static func grow(_ base: CGFloat, _ step: CGFloat, _ count: Int) -> CGFloat {
			base + step * log2(1 + CGFloat(count))
		}

		static func pack(_ radii: [CGFloat]) -> ([CGPoint], CGFloat) {
			let order = radii.indices.sorted { radii[$0] > radii[$1] }
			var out = [CGPoint](repeating: .zero, count: radii.count)
			var done: [(CGPoint, CGFloat)] = []
			var angle: CGFloat = 0
			var reach: CGFloat = 0
			var bound: CGFloat = 0
			for index in order {
				let radius = radii[index]
				var point = CGPoint.zero
				if let first = done.first {
					reach = max(reach, first.1 + radius + 0.02)
					var tries = 0
					while true {
						point = CGPoint(x: reach * cos(angle), y: reach * sin(angle))
						if !done.contains(where: { hypot($0.0.x - point.x, $0.0.y - point.y) < $0.1 + radius + 0.02 }) { break }
						let step = max(radius, 0.01) * 0.6 / max(reach, radius)
						angle += step
						reach += (2 * radius + 0.02) * step / (2 * .pi)
						tries += 1
						if tries % 300 == 0 { reach += radius }
					}
				}
				out[index] = point
				done.append((point, radius))
				bound = max(bound, hypot(point.x, point.y) + radius)
			}
			return (out, bound)
		}

		func open(_ root: String) {
			sqlite3_close(db)
			db = nil
			self.root = root
			key = ""
			shown = ""
			modules = []
			packages = []
			files = [:]
			counts = [:]
			pairs = []
			work = []
			placed = [:]
			sparks = [:]
			laid = ([], [])
			guard !root.isEmpty else { return }
			let started = Date()
			guard sqlite3_open_v2(database, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
				shown = "no index at " + database + ", run slybar index in " + root
				return
			}
			sqlite3_busy_timeout(db, 2000)
			guard !texts("SELECT id FROM projects WHERE root = ?1").isEmpty else {
				shown = "no index at " + database + ", run slybar index in " + root
				return
			}
			guard (rows("SELECT count(*) FROM symbol_uses WHERE project_id = (SELECT id FROM projects WHERE root = ?1)").first?.first ?? 0) > 0 else {
				shown = "no usage counts in " + database + ", run slybar index in " + root
				return
			}
			struct File {
				var id: Int
				var path: String
				var dir: String
				var used: Int
				var line: String
				var count: Int
			}
			var byDir: [String: [File]] = [:]
			for row in texts("SELECT f.id, f.path, f.dir, coalesce(u.used_by, 0), coalesce(u.refs_in, 0), coalesce(u.importers, 0), coalesce(u.uses, 0), coalesce(u.unused, 0), coalesce(u.tasks, 0), (SELECT count(*) FROM symbols s WHERE s.file_id = f.id AND s.kind IN (\(Code.named))) FROM files f LEFT JOIN file_uses u ON u.file_id = f.id WHERE f.project_id = (SELECT id FROM projects WHERE root = ?1)") {
				let n = row.map { Int($0) ?? 0 }
				let line = "used by \(n[3]) files (\(n[4]) refs) · imported by \(n[5]) · uses \(n[6]) files · \(n[7]) unused · \(n[8]) tasks"
				byDir[row[2], default: []].append(File(id: n[0], path: row[1], dir: row[2], used: n[3] + n[5], line: line, count: n[9]))
			}
			var stats: [String: String] = [:]
			var used: [String: Int] = [:]
			for row in texts("SELECT dir, files, symbols, used_by, refs_in, uses, importers, unused, tasks FROM dir_uses WHERE project_id = (SELECT id FROM projects WHERE root = ?1)") {
				let n = row.map { Int($0) ?? 0 }
				stats[row[0]] = "\(n[1]) files · \(n[2]) symbols · used by \(n[3]) files outside (\(n[4]) refs) · uses \(n[5]) · imported by \(n[6]) · \(n[7]) unused · \(n[8]) tasks"
				used[row[0]] = n[3] + n[6]
			}
			let grouped = Dictionary(grouping: byDir.keys, by: Code.module)
			var moduleRadii: [CGFloat] = []
			var inner: [(String, [(String, CGPoint, CGFloat, [(File, CGPoint, CGFloat)])])] = []
			for module in grouped.keys.sorted() {
				var made: [(String, CGPoint, CGFloat, [(File, CGPoint, CGFloat)])] = []
				var radii: [CGFloat] = []
				for dir in grouped[module]!.sorted() {
					let list = byDir[dir]!.sorted { $0.path < $1.path }
					let sizes = list.map { Code.grow(0.03, 0.022, $0.used) }
					let (points, bound) = Code.pack(zip(list, sizes).map { max($1 * 1.8, 0.06 + 0.05 * sqrt(CGFloat($0.count))) })
					made.append((dir, .zero, bound + 0.12, list.indices.map { (list[$0], points[$0], sizes[$0]) }))
					radii.append(bound + 0.12)
				}
				let (points, bound) = Code.pack(radii)
				for at in made.indices { made[at].1 = points[at] }
				inner.append((module, made))
				moduleRadii.append(bound + 0.35)
			}
			let (spots, bound) = Code.pack(moduleRadii)
			center = SCNVector3(0, -4 - bound, 0)
			far = min(88, max(20, bound * 2.4))
			for (at, entry) in inner.enumerated() {
				let module = entry.0
				let middle = SCNVector3(center.x + spots[at].x, center.y + spots[at].y, center.z)
				let name = module == "." ? (root as NSString).lastPathComponent : module
				modules.append(Place(id: "d:" + module, kind: "module", title: name, label: name, detail: stats[module] ?? "", at: middle, size: Code.grow(0.22, 0.07, used[module] ?? 0), weight: used[module] ?? 0, path: root + "/" + module))
				for (dir, point, _, list) in entry.1 {
					let spot = SCNVector3(middle.x + point.x, middle.y + point.y, middle.z)
					let short = dir == module ? (dir as NSString).lastPathComponent : String(dir.dropFirst(module.count + 1))
					packages.append(Place(id: "d:" + dir, kind: "package", title: dir, label: short, detail: stats[dir] ?? "", at: spot, size: Code.grow(0.1, 0.04, used[dir] ?? 0), weight: used[dir] ?? 0, path: root + "/" + dir))
					for (file, offset, size) in list {
						let name = (file.path as NSString).lastPathComponent
						files[file.id] = Place(id: "f:" + file.path, kind: "file", title: name, label: name, detail: file.line, at: SCNVector3(spot.x + offset.x, spot.y + offset.y, spot.z), size: size, weight: file.used, path: root + "/" + file.path)
						counts[file.id] = file.count
					}
				}
			}
			for row in texts("SELECT a.dir, b.dir, sum(l.refs + l.imports) FROM file_links l JOIN files a ON a.id = l.from_id JOIN files b ON b.id = l.to_id WHERE l.project_id = (SELECT id FROM projects WHERE root = ?1) AND a.dir != b.dir GROUP BY a.dir, b.dir ORDER BY 3 DESC") {
				pairs.append((row[0], row[1], Int(row[2]) ?? 0))
			}
			for row in texts("SELECT DISTINCT f.dir, t.file FROM task_changes c JOIN files f ON f.project_id = c.project_id AND f.path = c.path JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id WHERE c.project_id = (SELECT id FROM projects WHERE root = ?1)") {
				work.append((row[0], root + "/.claude/tasks/" + row[1]))
			}
			shown = String(format: "opened in %.0f ms", Date().timeIntervalSince(started) * 1000)
		}

		func key(_ far: CGFloat, _ aim: SCNVector3) -> String {
			let level = Code.level(far)
			guard level >= 2 else { return "\(level)" }
			let grid = max(0.3, far * 0.3)
			return "\(level):\(Int(log2(far) * 2)):\(Int((aim.x / grid).rounded())):\(Int((aim.y / grid).rounded()))"
		}

		func lay(_ far: CGFloat, _ aim: SCNVector3) {
			guard db != nil else { return }
			let started = Date()
			let level = Code.level(far)
			key = key(far, aim)
			var list: [Place] = []
			var links: [(String, String)] = []
			var labeled = 40
			func gap(_ at: SCNVector3) -> CGFloat {
				let x: CGFloat = at.x - aim.x
				let y: CGFloat = at.y - aim.y
				return (x * x + y * y).squareRoot()
			}
			func near(_ cap: Int) -> [Int] {
				let reach: CGFloat = far * 0.9
				let close: [(Int, CGFloat)] = files.map { ($0.key, gap($0.value.at)) }.filter { $0.1 < reach }
				return close.sorted { $0.1 < $1.1 }.prefix(cap).map(\.0)
			}
			switch level {
			case 0:
				list = modules
				var sum: [String: Int] = [:]
				for pair in pairs {
					let from = Code.module(pair.0), to = Code.module(pair.1)
					if from != to { sum[from + "\t" + to, default: 0] += pair.2 }
				}
				links = sum.sorted { $0.value > $1.value }.prefix(250).map { entry in
					let ends = entry.key.components(separatedBy: "\t")
					return ("d:" + ends[0], "d:" + ends[1])
				}
				links += work.map { ("t:" + $0.1, "d:" + Code.module($0.0)) }
				labeled = list.count
			case 1:
				list = packages
				links = pairs.prefix(400).map { ("d:" + $0.0, "d:" + $0.1) } + work.map { ("t:" + $0.1, "d:" + $0.0) }
				labeled = 60
			case 2:
				let ids = near(600)
				list = ids.compactMap { files[$0] }
				let joined = ids.map(String.init).joined(separator: ",")
				for row in rows("SELECT from_id, to_id FROM file_links WHERE from_id IN (\(joined)) AND to_id IN (\(joined)) ORDER BY refs + imports DESC LIMIT 900") {
					if let from = files[row[0]], let to = files[row[1]] { links.append((from.id, to.id)) }
				}
				for row in texts("SELECT f.path, t.file, c.commit_sha FROM task_changes c JOIN files f ON f.project_id = c.project_id AND f.path = c.path JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id WHERE c.project_id = (SELECT id FROM projects WHERE root = ?1) AND f.id IN (\(joined))") {
					links.append(("t:" + root + "/.claude/tasks/" + row[1], "f:" + row[0]))
					links.append(("c?" + row[2], "f:" + row[0]))
				}
				labeled = 60
			default:
				let ids = near(40)
				list = ids.compactMap { files[$0] }
				let joined = ids.map(String.init).joined(separator: ",")
				var index: [Int: Int] = [:]
				var symbols: [Int] = []
				for row in texts("SELECT s.id, s.file_id, s.kind, coalesce(s.container || '.', '') || s.name, s.line, u.refs, u.files, u.callers, u.calls, u.tasks, u.unused FROM symbols s JOIN symbol_uses u ON u.symbol_id = s.id WHERE s.file_id IN (\(joined)) AND s.kind IN (\(Code.named)) ORDER BY s.file_id, s.line") {
					let n = row.map { Int($0) ?? 0 }
					guard let file = files[n[1]] else { continue }
					let k = index[n[1], default: 0]
					index[n[1]] = k + 1
					let turn = CGFloat(k) * 2.39996
					let reach = 0.05 * sqrt(CGFloat(k) + 1)
					list.append(Place(id: "y:\(n[0])", kind: "symbol", title: row[3], label: row[3], detail: "\(row[2]) · \(n[5]) refs from \(n[6]) files in \(n[7]) callers · calls \(n[8]) · \(n[9]) tasks" + (n[10] == 1 ? " · unused" : ""),
						at: SCNVector3(file.at.x + reach * cos(turn), file.at.y + reach * sin(turn), file.at.z + 0.02), size: Code.grow(0.012, 0.007, n[5]), weight: n[5], path: file.path, line: n[4]))
					symbols.append(n[0])
				}
				let all = symbols.map(String.init).joined(separator: ",")
				for row in rows("SELECT caller_id, symbol_id FROM refs WHERE caller_id IN (\(all)) AND symbol_id IN (\(all)) AND caller_id != symbol_id GROUP BY 1, 2 ORDER BY count(*) DESC LIMIT 900") {
					links.append(("y:\(row[0])", "y:\(row[1])"))
				}
				for row in texts("SELECT DISTINCT s.id, t.file FROM task_change_symbols x JOIN task_changes c ON c.id = x.change_id JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id JOIN files f ON f.project_id = c.project_id AND f.path = c.path JOIN symbols s ON s.file_id = f.id AND s.name = x.name WHERE c.project_id = (SELECT id FROM projects WHERE root = ?1) AND s.id IN (\(all))") {
					links.append(("t:" + root + "/.claude/tasks/" + row[1], "y:" + row[0]))
				}
				labeled = 80
			}
			let font: CGFloat = 0.013 * [self.far, 12, 5.5, 2.5][level]
			var boxes: [CGRect] = []
			var named: Set<String> = []
			for place in list.sorted(by: { $0.weight > $1.weight }) where named.count < labeled {
				let box = CGRect(x: place.at.x + place.size * 2 + 0.08, y: place.at.y - font * 0.6, width: font * (0.42 * CGFloat(place.label.count) + 0.25), height: font * 1.2)
				guard !boxes.contains(where: { $0.intersects(box) }) else { continue }
				boxes.append(box)
				named.insert(place.id)
			}
			placed = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
			laid = (list.map { place in
				let tint = Orbit.tint(place.kind)
				let color = place.detail.hasSuffix("unused") ? tint.blended(withFraction: 0.6, of: .gray) ?? tint : tint
				return Galaxy.Spot(id: place.id, kind: place.kind, title: place.title, detail: place.detail, color: color, size: place.size, at: place.at, live: false, label: named.contains(place.id) ? place.label : "", target: place.path, font: font)
			}, links)
			shown = "\(Code.names[level]) · \(list.count) shown · \(String(format: "%.0f", Date().timeIntervalSince(started) * 1000)) ms · scroll for " + (level < 3 ? Code.names[level + 1] : "files")
		}

		func series(_ id: String) -> [(String, [Int])] {
			if let known = sparks[id] { return known }
			var out: [(String, [Int])] = []
			let key = String(id.dropFirst(2))
			if id.hasPrefix("f:") {
				out.append(("commits per week", Inspection.weeks(Inspection.commits(root, key))))
				out.append(("task changes per week", Inspection.weeks(texts("SELECT at FROM task_changes WHERE project_id = (SELECT id FROM projects WHERE root = ?1) AND path = ?2", [key]).compactMap { Inspection.stamp($0[0]) })))
				out.append(("refs in by index run", texts(Inspection.runs, [key]).map { Int($0[0]) ?? 0 }.reversed()))
			} else if id.hasPrefix("y:") {
				out.append(("task changes per week", Inspection.weeks(texts(Inspection.symbolChanges, [key]).compactMap { Inspection.stamp($0[0]) })))
				out.append(("refs per file", texts("SELECT count(*) FROM refs r JOIN files f ON f.id = r.file_id WHERE f.project_id = (SELECT id FROM projects WHERE root = ?1) AND r.symbol_id = ?2 GROUP BY r.file_id ORDER BY 1 DESC LIMIT 24", [key]).map { Int($0[0]) ?? 0 }))
			}
			sparks[id] = out
			return out
		}

		func read(_ id: String) -> String {
			guard let place = placed[id] else { return "" }
			var lines = [place.title, place.detail]
			switch place.kind {
			case "symbol":
				let symbol = String(id.dropFirst(2))
				lines += texts("SELECT f.path, count(*) FROM refs r JOIN files f ON f.id = r.file_id WHERE f.project_id = (SELECT id FROM projects WHERE root = ?1) AND r.symbol_id = ?2 GROUP BY f.path ORDER BY 2 DESC LIMIT 6", [symbol]).map { "· " + $0[0] + "  " + $0[1] }
				lines += texts("SELECT coalesce(c.container || '.', '') || c.name, count(*) FROM refs r JOIN symbols c ON c.id = r.caller_id JOIN files f ON f.id = c.file_id WHERE f.project_id = (SELECT id FROM projects WHERE root = ?1) AND r.symbol_id = ?2 GROUP BY c.id ORDER BY 2 DESC LIMIT 4", [symbol]).map { "← " + $0[0] + "  " + $0[1] }
			case "file":
				let path = String(id.dropFirst(2))
				lines += texts("SELECT a.path, l.refs FROM file_links l JOIN files a ON a.id = l.from_id JOIN files b ON b.id = l.to_id WHERE l.project_id = (SELECT id FROM projects WHERE root = ?1) AND b.path = ?2 ORDER BY l.refs DESC LIMIT 6", [path]).map { "· " + $0[0] + "  " + $0[1] }
			default:
				let dir = String(id.dropFirst(2))
				lines += texts("SELECT a.dir, sum(l.refs) FROM file_links l JOIN files a ON a.id = l.from_id JOIN files b ON b.id = l.to_id WHERE l.project_id = (SELECT id FROM projects WHERE root = ?1) AND l.refs > 0 AND (b.dir = ?2 OR b.dir LIKE ?2 || '/%') AND NOT (a.dir = ?2 OR a.dir LIKE ?2 || '/%') GROUP BY a.dir ORDER BY 2 DESC LIMIT 6", [dir]).map { "· " + $0[0] + "  " + $0[1] }
			}
			return lines.filter { !$0.isEmpty }.joined(separator: "\n")
		}
	}
}

func projectRoot(_ path: String) -> String {
	var folder: ObjCBool = false
	let dir = FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue ? path : (path as NSString).deletingLastPathComponent
	let top = String(decoding: git(dir, ["rev-parse", "--show-toplevel"]).out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
	return top.isEmpty ? dir : top
}

struct Spark: View {
	let title: String
	let values: [Int]
	var tint = Ink.accent

	var body: some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(title + " · \(values.reduce(0, +))").font(.system(size: 9.5)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
			Chart(Array(values.enumerated()), id: \.offset) { entry in
				AreaMark(x: .value("at", entry.offset), y: .value("count", entry.element)).foregroundStyle(tint.opacity(0.22))
				LineMark(x: .value("at", entry.offset), y: .value("count", entry.element)).foregroundStyle(tint).lineStyle(StrokeStyle(lineWidth: 1.3))
			}
			.chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
			.frame(width: 132, height: 26)
		}
	}
}

struct Inspection {
	struct Link: Identifiable {
		var id: String
		var title: String
		var path: String
		var line: Int
		var count: Int
		var symbol: Int
	}

	struct Symbol: Identifiable {
		var id: Int
		var kind: String
		var name: String
		var line: Int
		var refs: Int
		var files: Int
		var unused: Bool
		var callers: [Link] = []
		var calls: [Link] = []
		var changes: [Int] = []
	}

	struct Value: Identifiable {
		var id: String
		var kind: String
		var value: String
		var lines: String
		var places: Int
		var files: Int
		var elsewhere: [Link] = []
	}

	struct Dependency: Identifiable {
		var id: String
		var name: String
		var version: String
		var manifest: String
		var line: Int
		var here: Int
		var files: Int
		var uses: Int
	}

	static let runs = "SELECT coalesce(u.refs_in, 0) FROM index_runs r LEFT JOIN index_run_uses u ON u.run_id = r.id AND u.path = ?2 WHERE r.project_id = (SELECT id FROM projects WHERE root = ?1) AND r.id IN (SELECT DISTINCT run_id FROM index_run_uses) ORDER BY r.id DESC LIMIT 30"
	static let symbolChanges = "SELECT c.at FROM task_change_symbols x JOIN task_changes c ON c.id = x.change_id JOIN symbols s ON s.name = x.name JOIN files f ON f.id = s.file_id AND f.path = c.path WHERE c.project_id = (SELECT id FROM projects WHERE root = ?1) AND s.id = ?2"
	static let named = "'function','method','type','component','table','view','sql_function'"

	var root = ""
	var relative = ""
	var problem = ""
	var symbols: [Symbol] = []
	var constants: [Symbol] = []
	var values: [Value] = []
	var dependencies: [Dependency] = []
	var commits: [Int] = []
	var changes: [Int] = []
	var refs: [Int] = []
	var tasks: [Link] = []
	var millis = 0.0

	static func stamp(_ text: String) -> Double? {
		if let date = ISO8601DateFormatter().date(from: text) { return date.timeIntervalSince1970 }
		let day = DateFormatter()
		day.dateFormat = "yyyy-MM-dd"
		return day.date(from: String(text.prefix(10)))?.timeIntervalSince1970
	}

	static func weeks(_ stamps: [Double], _ count: Int = 26) -> [Int] {
		var out = [Int](repeating: 0, count: count)
		let now = Date().timeIntervalSince1970
		for stamp in stamps {
			let back = Int((now - stamp) / 604800)
			if back >= 0, back < count { out[count - 1 - back] += 1 }
		}
		return out
	}

	static func commits(_ root: String, _ relative: String) -> [Double] {
		String(decoding: git(root, ["log", "--since=26 weeks ago", "--format=%ct", "--", relative]).out, as: UTF8.self).split(separator: "\n").compactMap { Double($0) }
	}

	static func load(_ path: String) -> Inspection {
		let started = Date()
		var out = Inspection()
		out.root = projectRoot(path)
		out.relative = path.hasPrefix(out.root + "/") ? String(path.dropFirst(out.root.count + 1)) : (path as NSString).lastPathComponent
		var db: OpaquePointer?
		guard sqlite3_open_v2(database, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
			sqlite3_close(db)
			out.problem = "no index at " + database + ", Index Now builds it"
			return out
		}
		defer { sqlite3_close(db) }
		sqlite3_busy_timeout(db, 2000)
		let root = out.root
		func rows(_ sql: String, _ args: [String] = []) -> [[String]] {
			var found: [[String]] = []
			each(db, sql, [root] + args) { found.append($0) }
			return found
		}
		guard !rows("SELECT id FROM projects WHERE root = ?1").isEmpty else {
			out.problem = "no index at " + database + ", Index Now builds it"
			return out
		}
		guard let file = rows("SELECT id FROM files WHERE project_id = (SELECT id FROM projects WHERE root = ?1) AND path = ?2", [out.relative]).first?.first else {
			out.problem = out.relative + " is not in the index, Index Now adds it"
			return out
		}
		let n = { (text: String) in Int(text) ?? 0 }
		var callers: [Int: [Link]] = [:]
		var calls: [Int: [Link]] = [:]
		var changed: [Int: [Double]] = [:]
		for row in rows("SELECT r.symbol_id, c.id, coalesce(c.container || '.', '') || c.name, f.path, c.line, count(*) FROM refs r JOIN symbols c ON c.id = r.caller_id JOIN files f ON f.id = c.file_id JOIN symbols s ON s.id = r.symbol_id WHERE s.file_id = ?2 GROUP BY r.symbol_id, c.id ORDER BY 6 DESC", [file]) {
			callers[n(row[0]), default: []].append(Link(id: "c\(row[0]):\(row[1])", title: row[2], path: row[3], line: n(row[4]), count: n(row[5]), symbol: n(row[1])))
		}
		for row in rows("SELECT r.caller_id, t.id, coalesce(t.container || '.', '') || t.name, f.path, t.line, count(*) FROM refs r JOIN symbols t ON t.id = r.symbol_id JOIN files f ON f.id = t.file_id JOIN symbols s ON s.id = r.caller_id WHERE s.file_id = ?2 GROUP BY r.caller_id, t.id ORDER BY 6 DESC", [file]) {
			calls[n(row[0]), default: []].append(Link(id: "t\(row[0]):\(row[1])", title: row[2], path: row[3], line: n(row[4]), count: n(row[5]), symbol: n(row[1])))
		}
		for row in rows("SELECT s.id, f.path, min(r.line), count(*) FROM refs r JOIN files f ON f.id = r.file_id JOIN symbols s ON s.id = r.symbol_id WHERE s.file_id = ?2 AND s.kind = 'const' GROUP BY s.id, f.path ORDER BY 4 DESC", [file]) {
			calls[n(row[0]), default: []].append(Link(id: "u\(row[0]):\(row[1])", title: row[1], path: row[1], line: n(row[2]), count: n(row[3]), symbol: 0))
		}
		for row in rows("SELECT s.id, c.at FROM task_change_symbols x JOIN task_changes c ON c.id = x.change_id JOIN symbols s ON s.name = x.name AND s.file_id = ?2 WHERE c.project_id = (SELECT id FROM projects WHERE root = ?1) AND c.path = ?3", [file, out.relative]) {
			if let at = stamp(row[1]) { changed[n(row[0]), default: []].append(at) }
		}
		for row in rows("SELECT s.id, s.kind, coalesce(s.container || '.', '') || s.name, s.line, coalesce(u.refs, 0), coalesce(u.files, 0), coalesce(u.unused, 0) FROM symbols s LEFT JOIN symbol_uses u ON u.symbol_id = s.id WHERE s.file_id = ?2 AND s.kind IN (\(named), 'const') ORDER BY s.line", [file]) {
			let id = n(row[0])
			let symbol = Symbol(id: id, kind: row[1], name: row[2], line: n(row[3]), refs: n(row[4]), files: n(row[5]), unused: row[6] == "1", callers: callers[id] ?? [], calls: calls[id] ?? [], changes: weeks(changed[id] ?? []))
			if row[1] == "const" { out.constants.append(symbol) } else { out.symbols.append(symbol) }
		}
		for row in rows("SELECT l.kind, l.value, group_concat(DISTINCT l.line), u.places, u.files FROM literals l JOIN literal_uses u ON u.project_id = (SELECT id FROM projects WHERE root = ?1) AND u.kind = l.kind AND u.value = l.value WHERE l.file_id = ?2 GROUP BY l.kind, l.value ORDER BY u.files DESC, u.places DESC LIMIT 60", [file]) {
			let elsewhere = rows("SELECT f.path, l.line FROM literals l JOIN files f ON f.id = l.file_id WHERE f.project_id = (SELECT id FROM projects WHERE root = ?1) AND l.kind = ?2 AND l.value = ?3 AND l.file_id != ?4 ORDER BY f.path LIMIT 6", [row[0], row[1], file]).map { Link(id: $0[0] + ":" + $0[1], title: $0[0], path: $0[0], line: n($0[1]), count: 1, symbol: 0) }
			out.values.append(Value(id: row[0] + ":" + row[1], kind: row[0], value: row[1], lines: row[2], places: n(row[3]), files: n(row[4]), elsewhere: elsewhere))
		}
		for row in rows("SELECT d.name, d.version, m.path, d.line, i.uses, coalesce(u.files, 0), coalesce(u.uses, 0) FROM imports i JOIN dependencies d ON d.id = i.dependency_id JOIN files m ON m.id = d.file_id LEFT JOIN dependency_uses u ON u.dependency_id = d.id WHERE i.file_id = ?2 ORDER BY u.files DESC", [file]) {
			out.dependencies.append(Dependency(id: row[0] + row[2], name: row[0], version: row[1], manifest: row[2], line: n(row[3]), here: n(row[4]), files: n(row[5]), uses: n(row[6])))
		}
		for row in rows("SELECT i.to_module, i.uses, (SELECT count(DISTINCT o.file_id) FROM imports o JOIN files p ON p.id = o.file_id WHERE p.project_id = (SELECT id FROM projects WHERE root = ?1) AND o.to_module = i.to_module), (SELECT coalesce(sum(o.uses), 0) FROM imports o JOIN files p ON p.id = o.file_id WHERE p.project_id = (SELECT id FROM projects WHERE root = ?1) AND o.to_module = i.to_module) FROM imports i WHERE i.file_id = ?2 AND i.to_module IS NOT NULL AND i.dependency_id IS NULL", [file]) {
			out.dependencies.append(Dependency(id: "std:" + row[0], name: row[0], version: "", manifest: "", line: 0, here: n(row[1]), files: n(row[2]), uses: n(row[3])))
		}
		for row in rows("SELECT DISTINCT t.slug, t.file FROM task_changes c JOIN tasks t ON t.project_id = c.project_id AND t.id = c.task_id WHERE c.project_id = (SELECT id FROM projects WHERE root = ?1) AND c.path = ?2 ORDER BY t.id DESC", [out.relative]) {
			out.tasks.append(Link(id: row[1], title: row[0], path: ".claude/tasks/" + row[1], line: 1, count: 0, symbol: 0))
		}
		out.commits = weeks(commits(out.root, out.relative))
		out.changes = weeks(rows("SELECT at FROM task_changes WHERE project_id = (SELECT id FROM projects WHERE root = ?1) AND path = ?2", [out.relative]).compactMap { stamp($0[0]) })
		out.refs = rows(runs, [out.relative]).map { n($0[0]) }.reversed()
		out.millis = Date().timeIntervalSince(started) * 1000
		return out
	}
}

struct FunctionGraph: View {
	@ObservedObject var model: Model
	let path: String
	@State private var seen = Inspection()
	@State private var open: Set<Int> = []
	@State private var loading = true
	@State private var drawn = false

	func load() {
		loading = true
		let path = path
		DispatchQueue.global().async {
			let found = Inspection.load(path)
			DispatchQueue.main.async {
				seen = found
				open = found.symbols.count <= 12 ? Set(found.symbols.map(\.id)) : []
				loading = false
				model.status = (found.relative as NSString).lastPathComponent + String(format: " function graph opened in %.0f ms", found.millis)
			}
		}
	}

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
	}

	func go(_ relative: String, _ line: Int) {
		model.inspected = ""
		model.jump(seen.root + "/" + relative, line)
	}

	func graph(_ relative: String, _ symbol: Int) -> some View {
		Button { model.aim(seen.root, relative, symbol) } label: {
			Image(systemName: "scope").font(.system(size: 10)).foregroundStyle(Ink.dim)
		}
		.buttonStyle(.plain).tip("Move the code graph to it")
	}

	func link(_ mark: String, _ item: Inspection.Link) -> some View {
		HStack(spacing: 6) {
			Text(mark).font(.system(size: 10)).foregroundStyle(Ink.dim).frame(width: 12)
			Button { go(item.path, item.line) } label: {
				HStack(spacing: 6) {
					Text(item.title).font(.system(size: 11.5)).foregroundStyle(Ink.fg).lineLimit(1)
					Text(item.path + ":\(item.line)").font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
				}
			}
			.buttonStyle(.plain)
			if item.count > 1 {
				Text("\(item.count)×").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
			}
			if item.symbol > 0 {
				graph(item.path, item.symbol)
			}
		}
		.padding(.leading, 22)
	}

	func row(_ symbol: Inspection.Symbol) -> some View {
		VStack(alignment: .leading, spacing: 3) {
			HStack(spacing: 6) {
				Image(systemName: open.contains(symbol.id) ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 10, height: 16)
					.contentShape(Rectangle())
					.onTapGesture { if open.contains(symbol.id) { open.remove(symbol.id) } else { open.insert(symbol.id) } }
				Text(symbol.kind).font(.system(size: 9.5)).foregroundStyle(Color(nsColor: Orbit.tint("symbol"))).frame(width: 58, alignment: .leading)
					.contextMenu { Gate(model: model, kind: "node", target: model.relative(path), title: "this file's graph") }
				Button { go(seen.relative, symbol.line) } label: {
					Text(symbol.name).font(.system(size: 12, weight: .medium)).foregroundStyle(symbol.unused ? Ink.dim : Ink.fg).lineLimit(1)
				}
				.buttonStyle(.plain)
				Text(":\(symbol.line)").font(.system(size: 10)).foregroundStyle(Ink.dim)
				graph(seen.relative, symbol.id)
				Spacer(minLength: 8)
				Text("\(symbol.refs) refs · \(symbol.files) files · \(symbol.callers.count) in · \(symbol.calls.count) out" + (symbol.unused ? " · unused" : "")).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
				if symbol.changes.contains(where: { $0 > 0 }) {
					Spark(title: "tasks", values: symbol.changes)
				}
			}
			if open.contains(symbol.id) {
				ForEach(symbol.callers) { link("←", $0) }
				ForEach(symbol.calls) { link(symbol.kind == "const" ? "·" : "→", $0) }
			}
		}
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack(spacing: 8) {
				Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(Ink.accent)
				Text(seen.relative.isEmpty ? (path as NSString).lastPathComponent : seen.relative).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.head)
				Text(loading ? "reading the index" : seen.problem.isEmpty ? String(format: "%d functions and types · %d constants · %d shared values · %d dependencies · %.0f ms", seen.symbols.count, seen.constants.count, seen.values.count, seen.dependencies.count, seen.millis) : seen.problem)
					.font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
				Spacer(minLength: 8)
				Button("Index Now") { model.indexNow(path) }.controlSize(.small)
				Button("Code Graph") { model.aim(seen.root, seen.relative, 0) }.controlSize(.small)
				Button(drawn ? "Functions" : "Drawing") { drawn.toggle() }.controlSize(.small).tip(drawn ? "Back to the functions and types of this file" : "Draw this file with its symbols, callers, dependencies, tasks and records as a node graph")
				Button { model.inspected = "" } label: { Image(systemName: "xmark").font(.system(size: 11)) }.buttonStyle(.plain).tip("Close the function graph")
			}
			if drawn {
				Drawing(model: model, scope: "box " + path)
			} else {
				HStack(spacing: 18) {
					Spark(title: "commits per week", values: seen.commits)
					Spark(title: "task changes per week", values: seen.changes, tint: Color(nsColor: Orbit.tint("task")))
					Spark(title: "refs in by index run", values: seen.refs, tint: Color(nsColor: Orbit.tint("file")))
				}
				ScrollView {
					LazyVStack(alignment: .leading, spacing: 4) {
						head("functions and types \(seen.symbols.count)")
						ForEach(seen.symbols) { row($0) }
						head("constants and variables \(seen.constants.count)")
						ForEach(seen.constants) { row($0) }
						head("shared values \(seen.values.count)")
						ForEach(seen.values) { value in
							VStack(alignment: .leading, spacing: 2) {
								HStack(spacing: 6) {
									Text(value.kind).font(.system(size: 9.5)).foregroundStyle(Ink.dim).frame(width: 68, alignment: .leading)
									Button { go(seen.relative, Int(value.lines.split(separator: ",").first ?? "") ?? 1) } label: {
										Text(value.kind == "string" ? "\"" + value.value + "\"" : value.value).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Ink.fg).lineLimit(1)
									}
									.buttonStyle(.plain)
									Text("at " + value.lines).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
									Spacer(minLength: 8)
									Text("\(value.places) places in \(value.files) files").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
								}
								ForEach(value.elsewhere) { link("·", $0) }
							}
						}
						head("dependencies \(seen.dependencies.count)")
						if !seen.dependencies.isEmpty {
							Chart(seen.dependencies) { dep in
								BarMark(x: .value("files", dep.files), y: .value("dependency", dep.name)).foregroundStyle(Color(nsColor: Orbit.tint(dep.manifest.isEmpty ? "package" : "module")))
							}
							.chartXAxisLabel("files importing it, repo wide")
							.frame(height: CGFloat(seen.dependencies.count) * 18 + 30)
						}
						ForEach(seen.dependencies) { dep in
							HStack(spacing: 6) {
								Text(dep.name).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
								Text(dep.version).font(.system(size: 10)).foregroundStyle(Ink.dim)
								if dep.manifest.isEmpty {
									Text("no manifest, standard library or undeclared").font(.system(size: 10)).foregroundStyle(Ink.dim)
								} else {
									Button { go(dep.manifest, dep.line) } label: {
										Text(dep.manifest + ":\(dep.line)").font(.system(size: 10)).foregroundStyle(Ink.accent)
									}
									.buttonStyle(.plain)
								}
								Spacer(minLength: 8)
								Text("\(dep.here) uses here · \(dep.files) files · \(dep.uses) uses repo wide").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
							}
						}
						head("tasks \(seen.tasks.count)")
						ForEach(seen.tasks) { link("#", $0) }
					}
					.padding(.bottom, 12)
				}
			}
		}
		.padding(12)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .windowBackgroundColor)))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
		.onAppear { load() }
		.onChange(of: path) { load() }
		.onChange(of: model.indexed) { load() }
	}
}

struct GitPanel: View {
	@ObservedObject var model: Model
	@State private var name = ""

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
	}

	func file(_ change: Change, _ staged: Bool) -> some View {
		let code = change.conflict ? "!" : staged ? change.staged : change.work == "?" ? "U" : change.work
		let tint = change.conflict ? Color(red: 1, green: 0.49, blue: 0.43) : code == "U" || code == "A" ? Color(red: 0.42, green: 0.78, blue: 0.56) : code == "D" ? Color(red: 1, green: 0.49, blue: 0.43) : Color(red: 0.92, green: 0.74, blue: 0.33)
		return HStack(spacing: 6) {
			Text(code).font(.system(size: 10, weight: .bold)).foregroundStyle(tint).frame(width: 12)
			Text((change.path as NSString).lastPathComponent).font(.system(size: 12)).lineLimit(1)
			Text((change.path as NSString).deletingLastPathComponent).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
			Spacer(minLength: 2)
			if let count = model.counts[model.top + "/" + change.path], !staged {
				Counts(added: count.0, removed: count.1)
			}
			if staged {
				Act(name: "minus", tip: "Unstage") { model.git(["restore", "--staged", "--", change.path], "") }
			} else {
				Act(name: "arrow.uturn.backward", tip: "Discard the changes in this file, asks first", danger: true) {
					model.git(change.work == "?" ? ["clean", "-f", "--", change.path] : ["restore", "--", change.path], "discard " + change.path)
				}
				Act(name: "plus", tip: change.conflict ? "Mark as resolved" : "Stage") { model.git(["add", "--", change.path], "") }
			}
		}
		.padding(.horizontal, 4).padding(.vertical, 2)
		.contentShape(Rectangle())
		.onTapGesture { model.review(model.top + "/" + change.path, "") }
	}

	var body: some View {
		let staged = model.changes.filter { $0.staged != " " && $0.staged != "?" && !$0.conflict }
		let work = model.changes.filter { $0.work != " " || $0.conflict }
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "arrow.triangle.branch").font(.system(size: 13)).foregroundStyle(Ink.accent)
				Text(model.branch.isEmpty ? "no repository" : model.branch).font(.system(size: 14, weight: .semibold))
				if !model.tracking.isEmpty {
					Text(model.tracking).font(.system(size: 11)).foregroundStyle(Ink.dim)
				}
				if !model.state.isEmpty {
					Text(model.state).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.white).padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Color(red: 0.79, green: 0.29, blue: 0.23)))
					Pill(title: "continue", on: false) { model.git([model.state == "merging" ? "merge" : model.state == "rebasing" ? "rebase" : "cherry-pick", "--continue"], "") }
					Pill(title: "abort", on: false) { model.git([model.state == "merging" ? "merge" : model.state == "rebasing" ? "rebase" : "cherry-pick", "--abort"], "abort the " + model.state) }
				}
				Spacer(minLength: 8)
				Icon(name: "arrow.triangle.2.circlepath", tip: "Fetch from every remote and prune") { model.git(["fetch", "--all", "--prune"], "") }
				Icon(name: "arrow.down", tip: "Pull, fast forward only") { model.git(["pull", "--ff-only"], "") }
				Icon(name: "arrow.up", tip: "Push the current branch") { model.git(["push"], "") }
				Icon(name: "xmark", tip: "Close, esc") { model.gitOpen = false }
			}
			.padding(.horizontal, 14).padding(.vertical, 10)
			Rectangle().fill(Ink.line).frame(height: 1)
			HStack(alignment: .top, spacing: 0) {
				VStack(alignment: .leading, spacing: 3) {
					HStack {
						head("Staged · \(staged.count)")
						Act(name: "minus.circle", tip: "Unstage everything") { model.git(["reset", "-q"], "") }
					}
					ScrollView { VStack(spacing: 0) { ForEach(staged) { file($0, true) } } }.scrollIndicators(.never).frame(maxHeight: 130)
					HStack {
						head("Changes · \(work.count)")
						Act(name: "plus.circle", tip: "Stage everything") { model.git(["add", "-A"], "") }
					}
					ScrollView { VStack(spacing: 0) { ForEach(work) { file($0, false) } } }.scrollIndicators(.never)
					TextField("Commit message", text: $model.message, axis: .vertical).textFieldStyle(.plain).font(.system(size: 12)).lineLimit(1...4)
						.padding(7).background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
						.onSubmit { model.commit(false) }
					HStack(spacing: 6) {
						Pill(title: "commit", on: !staged.isEmpty && !model.message.isEmpty) { model.commit(false) }
						Pill(title: "amend", on: false) { model.commit(true) }
						Spacer(minLength: 0)
						Pill(title: "stash", on: false) { model.git(["stash", "push", "-u"], "") }
					}
				}
				.padding(10).frame(width: 330)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 3) {
					head("Branches")
					HStack(spacing: 6) {
						TextField("new branch", text: $name).textFieldStyle(.plain).font(.system(size: 12)).padding(5).background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
							.onSubmit {
								if !name.isEmpty {
									model.git(["switch", "-c", name], "")
									name = ""
								}
							}
					}
					ScrollView {
						VStack(spacing: 0) {
							ForEach(model.branches, id: \.self) { branch in
								HStack(spacing: 5) {
									Image(systemName: branch == model.branch ? "checkmark" : "arrow.triangle.branch").font(.system(size: 9)).foregroundStyle(branch == model.branch ? Ink.accent : Ink.dim).frame(width: 12)
									Text(branch).font(.system(size: 12, weight: branch == model.branch ? .semibold : .regular)).lineLimit(1).truncationMode(.middle)
									Spacer(minLength: 2)
									Act(name: "plus.forwardslash.minus", tip: "Compare open files against \(branch)") { model.compare(branch) }
									if branch != model.branch {
										Act(name: "arrow.triangle.merge", tip: "Merge \(branch) into \(model.branch)") { model.git(["merge", "--no-edit", branch], "") }
										Act(name: "arrow.right.circle", tip: "Switch to \(branch)") { model.git(["switch", branch], "") }
										Act(name: "trash", tip: "Delete \(branch), asks first", danger: true) { model.git(["branch", "-d", branch], "delete branch " + branch) }
									}
								}
								.padding(.horizontal, 4).padding(.vertical, 2)
							}
						}
					}
					.scrollIndicators(.never)
					head("Stashes · \(model.stashes.count)")
					ScrollView {
						VStack(spacing: 0) {
							ForEach(model.stashes, id: \.self) { entry in
								let parts = entry.components(separatedBy: "\t")
								HStack(spacing: 5) {
									Text(parts.count > 1 ? parts[1] : parts[0]).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
									Spacer(minLength: 2)
									Act(name: "arrow.down.to.line", tip: "Pop this stash") { model.git(["stash", "pop", parts[0]], "") }
									Act(name: "trash", tip: "Drop this stash, asks first", danger: true) { model.git(["stash", "drop", parts[0]], "drop " + parts[0]) }
								}
								.padding(.horizontal, 4).padding(.vertical, 2)
							}
						}
					}
					.scrollIndicators(.never).frame(maxHeight: 90)
				}
				.padding(10).frame(width: 290)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 3) {
					head("History")
					ScrollView {
						VStack(spacing: 0) {
							ForEach(model.commits) { commit in
								HStack(spacing: 6) {
									Text(commit.id).font(.system(size: 10, design: .monospaced)).foregroundStyle(Ink.accent)
									Text(commit.subject).font(.system(size: 12)).lineLimit(1)
									Spacer(minLength: 2)
									Text(commit.when).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
									Act(name: "plus.forwardslash.minus", tip: "Compare open files against \(commit.id)") { model.compare(commit.id) }
									Act(name: "arrow.down.left.circle", tip: "Cherry-pick \(commit.id) onto \(model.branch)") { model.git(["cherry-pick", commit.id], "") }
									Act(name: "arrow.uturn.backward.circle", tip: "Revert \(commit.id) with a new commit") { model.git(["revert", "--no-edit", commit.id], "") }
								}
								.padding(.horizontal, 4).padding(.vertical, 2)
								.tip(commit.subject + " · " + commit.who)
							}
						}
					}
					.scrollIndicators(.never)
				}
				.padding(10).frame(maxWidth: .infinity)
			}
			Rectangle().fill(Ink.line).frame(height: 1)
			HStack(spacing: 8) {
				if !model.armedGit.isEmpty {
					Text("click again to " + model.armedGit).foregroundStyle(Color(red: 1, green: 0.49, blue: 0.43))
				} else {
					Text(model.said).foregroundStyle(model.failed ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.dim).lineLimit(2)
				}
				Spacer(minLength: 0)
				Text("comparing against " + model.base).foregroundStyle(Ink.dim)
				if model.base != "HEAD" {
					Pill(title: "HEAD", on: false) { model.compare("HEAD") }
				}
			}
			.font(.system(size: 11)).padding(.horizontal, 14).padding(.vertical, 6)
		}
		.foregroundStyle(Ink.fg)
		.frame(width: 1000, height: 580)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
		.overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Ink.line, lineWidth: 1))
		.shadow(color: .black.opacity(0.45), radius: 28, y: 10)
	}
}

struct Tuning: View {
	@ObservedObject var model: Model
	@State private var typed: [String: String] = [:]

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
	}

	func flag(_ key: String) -> some View {
		Toggle(isOn: Binding(get: { model.set[key] as? Bool ?? true }, set: { model.store(key, $0 ? "true" : "false") })) {
			Text(key).font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
		}
		.toggleStyle(.switch).controlSize(.mini)
	}

	func field(_ key: String) -> some View {
		let stored = model.set[key] as? String ?? ""
		let rgb = stored.hasPrefix("#") ? Int(stored.dropFirst(), radix: 16) : nil
		return HStack(spacing: 8) {
			Text(key).font(.system(size: 12))
			Spacer(minLength: 8)
			if let rgb {
				RoundedRectangle(cornerRadius: 4).fill(Color(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)).frame(width: 16, height: 16)
			}
			TextField(stored, text: Binding(get: { typed[key] ?? stored }, set: { typed[key] = $0 }))
				.textFieldStyle(.plain).font(.system(size: 12, design: .monospaced)).multilineTextAlignment(.trailing)
				.padding(.horizontal, 6).padding(.vertical, 3).frame(width: rgb == nil ? 200 : 90)
				.background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
				.onSubmit {
					if let text = typed.removeValue(forKey: key), !text.isEmpty {
						model.store(key, text)
					}
				}
		}
	}

	func dial(_ key: String, _ range: ClosedRange<Double>, _ step: Double) -> some View {
		let value = (model.set[key] as? NSNumber)?.doubleValue ?? range.lowerBound
		return HStack(spacing: 8) {
			Text(key).font(.system(size: 12))
			Spacer(minLength: 8)
			Text(String(format: step < 1 ? "%.2f" : "%.0f", value)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
			Stepper("", value: Binding(get: { value }, set: { model.store(key, String(format: "%.2f", min(range.upperBound, max(range.lowerBound, $0)))) }), step: step).labelsHidden().controlSize(.small)
		}
	}

	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "gearshape").font(.system(size: 13)).foregroundStyle(Ink.accent)
				Text("Settings").font(.system(size: 14, weight: .semibold))
				Text("~/.slycbar/settings.json").font(.system(size: 11)).foregroundStyle(Ink.dim)
				Spacer(minLength: 8)
				Icon(name: "xmark", tip: "Close, esc") { model.setOpen = false }
			}
			.padding(.horizontal, 14).padding(.vertical, 10)
			Rectangle().fill(Ink.line).frame(height: 1)
			VStack(alignment: .leading, spacing: 6) {
				head("Editor")
				field("font")
				flag("ligatures")
				flag("smoothing")
				flag("traces")
				dial("zoom", 0.5...3, 0.05)
				head("Colours")
				field("accent")
				field("read")
				field("edited")
				field("wrote")
				head("Review keys")
				field("accept")
				field("reject")
				field("ask")
				head("Sidebar")
				flag("agents")
				flag("meters")
				flag("stats")
				flag("warp")
				flag("hide.answered")
				flag("sounds")
				dial("width", 140...900, 10)
				dial("scale", 0.7...2, 0.05)
				dial("split.preview", 0.2...0.8, 0.05)
				dial("split.sides", 0.2...0.8, 0.05)
				dial("split.review", 0.2...0.8, 0.05)
				dial("split.board", 0.2...0.8, 0.05)
			}
			.padding(.horizontal, 14).padding(.bottom, 14)
		}
		.foregroundStyle(Ink.fg)
		.frame(width: 440)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
		.overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Ink.line, lineWidth: 1))
		.shadow(color: .black.opacity(0.45), radius: 28, y: 10)
	}
}

struct Talking: View {
	@ObservedObject var model: Model
	@FocusState private var focus: Bool
	@State private var picked: [String] = []

	func send() {
		let text = model.reply.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !picked.isEmpty || !text.isEmpty else { return }
		model.reply = (picked.map { $0.lowercased() } + [text]).filter { !$0.isEmpty }.joined(separator: " ")
		picked = []
		model.tell()
	}

	func composer(_ agent: Agent) -> some View {
		var asked: [String: String] = [:]
		for entry in agent.questions {
			let parts = entry.components(separatedBy: "\t")
			asked[parts[0]] = asked[parts[0]] ?? (parts.count > 1 ? parts[1] : "")
		}
		let names: [String] = agent.questions.map { $0.components(separatedBy: "\t")[0] }
		let empty: Bool = picked.isEmpty && model.reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
		let edge: Color = focus ? Ink.accent : Ink.line
		let ring: Color = Ink.accent.opacity(focus ? 0.25 : 0)
		return VStack(spacing: 0) {
			Rectangle().fill(Ink.line).frame(height: 1)
			if !names.isEmpty {
				ScrollView(.horizontal) {
					HStack(spacing: 5) {
						Text("open").font(.system(size: 10)).foregroundStyle(Ink.dim)
						ForEach(names, id: \.self) { name in
							let on: Bool = picked.contains(name)
							let face: Color = on ? Ink.accent : Color.white
							let fill: Color = on ? Ink.accent.opacity(0.16) : Ink.accent
							let hint: String = (asked[name] ?? "") + (on ? ", click detaches" : ", click attaches")
							Button(action: { if on { picked.removeAll { $0 == name } } else { picked.append(name) } }) {
								Text(name).font(.system(size: 11, weight: .bold)).foregroundStyle(face).padding(.horizontal, 7).padding(.vertical, 2)
									.background(Capsule().fill(fill))
									.overlay(Capsule().strokeBorder(Ink.accent, lineWidth: 1))
							}
							.buttonStyle(.plain).focusable(false).tip(hint)
						}
					}
					.padding(.horizontal, 12).padding(.top, 8)
				}
				.scrollIndicators(.never)
			}
			VStack(alignment: .leading, spacing: 6) {
				if !picked.isEmpty {
					HStack(spacing: 4) {
						ForEach(picked, id: \.self) { name in
							let hint: String = (asked[name] ?? name) + ", click detaches"
							HStack(spacing: 4) {
								Text(name).font(.system(size: 11, weight: .semibold, design: .monospaced))
								Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
							}
							.foregroundStyle(Ink.accent).padding(.horizontal, 7).padding(.vertical, 2)
							.background(Capsule().fill(Ink.accent.opacity(0.16)))
							.overlay(Capsule().strokeBorder(Ink.accent.opacity(0.5), lineWidth: 1))
							.contentShape(Capsule())
							.onTapGesture { picked.removeAll { $0 == name } }
							.tip(hint)
						}
					}
				}
				TextField("Answer " + agent.name, text: $model.reply, axis: .vertical)
					.textFieldStyle(.plain).font(.system(size: 13)).lineLimit(2...8).focused($focus)
					.onSubmit { send() }
				HStack(spacing: 5) {
					Text("↵").font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(Ink.dim)
						.padding(.horizontal, 5).padding(.vertical, 1).background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.08)))
					Text("sends").font(.system(size: 10)).foregroundStyle(Ink.dim)
					Spacer(minLength: 8)
					Button(action: { send() }) {
						HStack(spacing: 6) {
							Image(systemName: "paperplane.fill").font(.system(size: 11))
							Text("Send").font(.system(size: 12, weight: .medium))
							Text("↵").font(.system(size: 10, weight: .medium, design: .monospaced))
								.padding(.horizontal, 5).padding(.vertical, 1).background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.18)))
						}
						.foregroundStyle(Color.white).padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 5)
						.background(Capsule().fill(Ink.accent))
					}
					.buttonStyle(.plain).focusable(false).disabled(empty).opacity(empty ? 0.5 : 1).tip("Send to " + agent.name)
					.padding(3)
					.background(Capsule().fill(Color.white.opacity(0.06)))
					.overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
				}
			}
			.padding(10)
			.background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.03)))
			.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(edge, lineWidth: 1))
			.background(RoundedRectangle(cornerRadius: 10).stroke(ring, lineWidth: 6))
			.contentShape(Rectangle())
			.onTapGesture { focus = true }
			.padding(12)
		}
	}

	func transcript(_ talk: Model.Talk) -> some View {
		VStack(alignment: .leading, spacing: 10) {
			ForEach(Array(talk.lines.enumerated()), id: \.offset) { _, line in
				if line.hasPrefix("· ") {
					Text(line).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Ink.dim).textSelection(.enabled)
				} else {
					Markdown(text: line, base: talk.agent?.dir ?? "")
				}
			}
		}
		.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Thin())
	}

	var body: some View {
		if let talk = model.talk {
			VStack(spacing: 0) {
				HStack(spacing: 8) {
					Circle().fill(talk.agent?.color ?? Ink.dim).frame(width: 9, height: 9)
					Text(talk.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
					Text(talk.detail).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
					Spacer(minLength: 8)
					if !talk.file.isEmpty {
						Icon(name: "square.and.pencil", tip: "Open the task file in the editor") {
							model.talk = nil
							model.boardOpen = false
							model.jump(talk.file, nil)
						}
					}
					Icon(name: "xmark", tip: "Close, esc") { model.talk = nil }
				}
				.padding(.horizontal, 14).padding(.vertical, 10)
				Rectangle().fill(Ink.line).frame(height: 1)
				ViewThatFits(in: .vertical) {
					transcript(talk)
					ScrollView {
						transcript(talk)
					}
					.defaultScrollAnchor(.bottom)
					.scrollIndicators(.visible)
				}
				if let agent = talk.agent {
					composer(agent)
				}
			}
			.foregroundStyle(Ink.fg)
			.focusEffectDisabled()
			.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
			.overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Ink.line, lineWidth: 1))
			.shadow(color: .black.opacity(0.45), radius: 28, y: 10)
			.frame(maxWidth: 900, maxHeight: 720)
			.environment(\.openURL, OpenURLAction { model.follow($0) })
			.onAppear { focus = true }
		}
	}
}

struct Request: View {
	@ObservedObject var model: Model
	@ObservedObject var live: Live
	@FocusState private var focus: Bool

	var body: some View {
		let repo = live.repos.first { model.root == $0 || model.root.hasPrefix($0 + "/") } ?? live.repos.first ?? ""
		let empty = model.request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
		VStack(alignment: .leading, spacing: 8) {
			HStack(spacing: 8) {
				Image(systemName: "plus.bubble").font(.system(size: 12)).foregroundStyle(Ink.accent)
				Text("New request").font(.system(size: 14, weight: .semibold))
				Text(model.short(repo)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
				Spacer(minLength: 8)
				Icon(name: "xmark", tip: "Close, esc") { model.requesting = false }
			}
			TextField("What is wanted, in your own words; the first line is the title", text: $model.request, axis: .vertical)
				.textFieldStyle(.plain).font(.system(size: 13)).lineLimit(3...12).focused($focus)
				.onSubmit { model.take(repo, model.wanted, model.layer, model.request) }
				.padding(8)
				.background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.03)))
				.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(focus ? Ink.accent : Ink.line, lineWidth: 1))
			HStack(spacing: 5) {
				ForEach(["feature", "bug"], id: \.self) { kind in
					Pill(title: kind, on: model.wanted == kind) { model.wanted = kind }
				}
				Rectangle().fill(Ink.line).frame(width: 1, height: 14).padding(.horizontal, 3)
				ForEach(Board.domains, id: \.0) { domain in
					Pill(title: domain.0, on: model.layer == domain.0) { model.layer = domain.0 }
				}
				Spacer(minLength: 8)
				Button(action: { model.take(repo, model.wanted, model.layer, model.request) }) {
					HStack(spacing: 6) {
						Image(systemName: "paperplane.fill").font(.system(size: 11))
						Text("Take").font(.system(size: 12, weight: .medium))
						Text("↵").font(.system(size: 10, weight: .medium, design: .monospaced))
							.padding(.horizontal, 5).padding(.vertical, 1).background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.18)))
					}
					.foregroundStyle(Color.white).padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 5)
					.background(Capsule().fill(Ink.accent))
				}
				.buttonStyle(.plain).focusable(false).disabled(empty || repo.isEmpty).opacity(empty || repo.isEmpty ? 0.5 : 1).tip("Write the task file and tell the session of this project")
			}
		}
		.padding(14)
		.foregroundStyle(Ink.fg)
		.focusEffectDisabled()
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
		.overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Ink.line, lineWidth: 1))
		.shadow(color: .black.opacity(0.45), radius: 28, y: 10)
		.frame(maxWidth: 760)
		.onAppear { focus = true }
	}
}

struct KitPanel: View {
	@ObservedObject var model: Model

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
	}

	func open(_ path: String, _ line: Int?) {
		model.kitOpen = false
		model.boardOpen = false
		model.jump(path, line)
	}

	func row(_ title: String, _ detail: String, _ path: String) -> some View {
		Hover { over in
			HStack(spacing: 6) {
				Text(title).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
				Spacer(minLength: 2)
				Text(detail).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
			}
			.padding(.horizontal, 4).padding(.vertical, 3)
			.background(RoundedRectangle(cornerRadius: 6).fill(over ? Ink.hover : Color.clear))
			.contentShape(Rectangle())
			.onTapGesture { open(path, nil) }
		}
		.tip(path)
	}

	var body: some View {
		let kit = model.kit
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "shippingbox").font(.system(size: 13)).foregroundStyle(Ink.accent)
				Text("Project").font(.system(size: 14, weight: .semibold))
				Text(model.short(kit.top) + "/.claude").font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
				Spacer(minLength: 8)
			}
			.padding(.horizontal, 14).padding(.vertical, 10)
			Rectangle().fill(Ink.line).frame(height: 1)
			HStack(alignment: .top, spacing: 0) {
				VStack(alignment: .leading, spacing: 3) {
					head("Tasks · \(kit.tasks.count)")
					ScrollView {
						VStack(spacing: 0) {
							ForEach(Array(kit.tasks.enumerated()), id: \.offset) { _, task in
								row("#" + task.id + " " + task.title, task.status, task.path)
							}
						}
					}
					.scrollIndicators(.never)
				}
				.padding(10).frame(width: 340)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 3) {
					head("Agents · \(kit.agents.count)")
					ForEach(kit.agents, id: \.self) { path in
						row(((path as NSString).lastPathComponent as NSString).deletingPathExtension, "", path)
					}
					head("Skills · \(kit.skills.count)")
					ScrollView {
						VStack(spacing: 0) {
							ForEach(kit.skills, id: \.self) { path in
								row(((path as NSString).deletingLastPathComponent as NSString).lastPathComponent, "", path)
							}
						}
					}
					.scrollIndicators(.never)
					head("Facts")
					row("slyed.json", FileManager.default.fileExists(atPath: kit.top + "/.claude/slyed.json") ? "" : "not written, run slyed-init", kit.top + "/.claude/slyed.json")
				}
				.padding(10).frame(width: 250)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 3) {
					head("Memory · \(kit.memory.count)")
					ScrollView {
						LazyVStack(alignment: .leading, spacing: 2) {
							ForEach(Array(kit.memory.enumerated()), id: \.offset) { _, entry in
								Hover { over in
									VStack(alignment: .leading, spacing: 1) {
										HStack(spacing: 6) {
											Text(entry.kind).font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.accent)
											Text(entry.asked).font(.system(size: 12, weight: .semibold)).lineLimit(2)
										}
										Text(entry.answer).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(3)
									}
									.padding(.horizontal, 4).padding(.vertical, 4)
									.frame(maxWidth: .infinity, alignment: .leading)
									.background(RoundedRectangle(cornerRadius: 6).fill(over ? Ink.hover : Color.clear))
									.contentShape(Rectangle())
								}
							}
						}
						.background(Thin())
					}
					.scrollIndicators(.visible)
				}
				.padding(10).frame(maxWidth: .infinity)
			}
		}
		.foregroundStyle(Ink.fg)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
	}
}

struct Memo: Identifiable, Equatable {
	let id: String
	let store: String
	let n: String
	let t: String
	let p: String
	let c: String
	let k: [String]
	let q: String
	let a: String
	let s: String
	let ties: [String]
}

struct MemoStore: Identifiable, Equatable {
	let id: String
	let repo: String
	let label: String
	let rows: Int
	var parent = ""
	var task = ""
	var projects: [String: Int] = [:]
	var auto = false
	var waiting = 0
}

struct Lesson: Identifiable, Equatable {
	let id: String
	let n: Int
	let store: String
	let q: String
	let a: String
	let c: String
	let k: [String]
	let session: String
	let transcript: String
	let turn: String
	let near: [String]
	let status: String
	let ref: String
	let reason: String
	let at: String

	var tint: Color {
		status == "accepted" || status == "superseded" ? Color(red: 0.42, green: 0.78, blue: 0.56) : status == "rejected" ? Color(red: 1, green: 0.49, blue: 0.43) : status == "auto" ? Color(red: 0.34, green: 0.66, blue: 0.96) : Ink.dim
	}

	var mark: String {
		status == "accepted" ? "checkmark.circle.fill" : status == "superseded" ? "arrow.triangle.2.circlepath.circle.fill" : status == "rejected" ? "xmark.circle.fill" : status == "auto" ? "bolt.circle.fill" : "circle.dashed"
	}
}

struct MemoSession: Identifiable, Equatable {
	let id: String
	let store: String
	let session: String
	let title: String
	let rows: Int
	let t: String
	let transcript: String
}

final class Recall: ObservableObject {
	static let domains = ["access", "api", "database", "ui", "workflow", "code", "naming", "git", "deploy", "testing", "tooling", "infra", "docs", "product"]
	static let orders = [("newest", "arrow.down", "Newest first"), ("oldest", "arrow.up", "Oldest first"), ("relevance", "text.magnifyingglass", "Most relevant to the search first"), ("domain", "scope", "By domain, newest first in each"), ("repo", "folder", "By repo, newest first in each")]
	@Published var stores: [MemoStore] = []
	@Published var memos: [Memo] = []
	@Published var sessions: [MemoSession] = []
	@Published var store = ""
	@Published var session: String?
	@Published var project: String?
	@Published var open: Set<String> = []
	@Published var query = ""
	@Published var scores: [String: Double] = [:]
	@Published var order = "newest"
	@Published var domain = ""
	@Published var picked = ""
	@Published var busy = ""
	@Published var adding = false
	@Published var q = ""
	@Published var a = ""
	@Published var c = ""
	@Published var k = ""
	@Published var lessons: [Lesson] = []
	@Published var drafts = false
	@Published var graph = false
	@Published var lesson = ""
	@Published var why = ""
	var load: () -> Void = {}
	var seek: () -> Void = {}
	var save: () -> Void = {}
	var drop: () -> Void = {}
	var align: () -> Void = {}
	var decide: (String, String) -> Void = { _, _ in }
	var auto: (Bool) -> Void = { _ in }
	var turn: () -> Void = {}

	var told: [Lesson] {
		lessons.filter { store.isEmpty || $0.store == store }
	}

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
		why = one.reason
	}

	var shown: [Memo] {
		let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
		let list = memos.filter { memo in
			(store.isEmpty || memo.store == store) && (session == nil || memo.s == session) && (project == nil || memo.p == project) && (domain.isEmpty || memo.c == domain)
				&& (needle.isEmpty || scores[memo.id] != nil || (memo.q + " " + memo.a + " " + memo.k.joined(separator: " ")).lowercased().contains(needle))
		}
		switch order {
		case "oldest": return list.sorted { $0.t < $1.t }
		case "relevance": return list.sorted { (scores[$0.id] ?? 0, $0.t) > (scores[$1.id] ?? 0, $1.t) }
		case "domain": return list.sorted { ($0.c, $1.t) < ($1.c, $0.t) }
		case "repo": return list.sorted { ($0.p, $1.t) < ($1.p, $0.t) }
		default: return list.sorted { $0.t > $1.t }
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

struct MemoryPanel: View {
	@ObservedObject var model: Model
	@ObservedObject var recall: Recall
	@State private var over = ""
	@State private var drawn = false

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
	}

	func entry(_ icon: String, _ title: String, _ detail: String, _ on: Bool, _ tip: String, depth: Int = 0, fold: Bool? = nil, toggle: @escaping () -> Void = {}, _ action: @escaping () -> Void) -> some View {
		Hover { over in
			HStack(spacing: 6) {
				if let fold {
					Image(systemName: fold ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 10, height: 16)
						.contentShape(Rectangle()).onTapGesture(perform: toggle)
				} else {
					Color.clear.frame(width: 10, height: 1)
				}
				Image(systemName: icon).font(.system(size: 11)).foregroundStyle(on ? Ink.accent : Ink.dim).frame(width: 16)
				Text(title).font(.system(size: 12, weight: depth == 0 ? .medium : .regular)).foregroundStyle(depth == 0 || on ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.middle)
				Spacer(minLength: 2)
				Text(detail).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
			}
			.padding(.leading, 4 + Double(depth) * 14).padding(.trailing, 6).padding(.vertical, 4)
			.background(RoundedRectangle(cornerRadius: 6).fill(on ? Ink.accent.opacity(0.22) : over ? Ink.hover : Color.clear))
			.contentShape(Rectangle())
			.onTapGesture(perform: action)
		}
		.tip(tip)
	}

	func pick(_ store: String, _ session: String? = nil, _ project: String? = nil) {
		let same = recall.store == store && recall.session == session && recall.project == project
		recall.store = store
		recall.session = same && (session != nil || project != nil) ? nil : session
		recall.project = same && (session != nil || project != nil) ? nil : project
		if !store.isEmpty {
			recall.open.insert(store)
		}
		recall.seek()
	}

	func fold(_ store: String) {
		if recall.open.contains(store) {
			recall.open.remove(store)
		} else {
			recall.open.insert(store)
		}
	}

	func sessions(_ store: MemoStore, _ list: [MemoSession], _ depth: Int, _ blank: Bool) -> some View {
		ForEach(list.filter { !$0.session.isEmpty || blank }) { one in
			entry("text.bubble", one.session.isEmpty ? "no session" : one.title.isEmpty ? String(one.session.prefix(8)) : one.title, "\(one.rows)", recall.store == store.id && recall.session == one.session,
				one.session.isEmpty ? "Records written before the session was kept on the record" : one.session + "  " + String(one.t.prefix(10)), depth: depth) {
				pick(store.id, one.session)
			}
			.opacity(one.session.isEmpty ? 0.75 : 1)
		}
	}

	func tree(_ store: MemoStore, _ tasks: [MemoStore], _ talks: [String: [MemoSession]]) -> some View {
		let open = recall.open.contains(store.id)
		let projects = store.projects.count > 1 || store.projects.keys.first.map { $0 != store.label } == true ? store.projects.sorted { ($0.value, $1.key) > ($1.value, $0.key) } : []
		let own = talks[store.id] ?? []
		return VStack(spacing: 2) {
			entry("folder", recall.short(store.label), "\(store.rows)", recall.store == store.id && recall.session == nil && recall.project == nil, store.repo,
				fold: projects.isEmpty && tasks.isEmpty && own.isEmpty ? nil : open, toggle: { fold(store.id) }) {
				pick(store.id)
			}
			if open {
				ForEach(projects, id: \.key) { one in
					entry("shippingbox", recall.short(one.key), "\(one.value)", recall.store == store.id && recall.project == one.key, "Records written in " + one.key, depth: 1) {
						pick(store.id, nil, one.key)
					}
				}
				ForEach(tasks) { task in
					entry("arrow.triangle.branch", task.task, "\(task.rows)", recall.store == task.id && recall.session == nil, task.repo, depth: 1) {
						pick(task.id)
					}
					sessions(task, talks[task.id] ?? [], 2, false)
				}
				sessions(store, own.filter { !$0.session.isEmpty } + own.filter { $0.session.isEmpty }, 1, true)
			}
		}
	}

	func field(_ title: String, _ text: Binding<String>, _ tall: Double) -> some View {
		VStack(alignment: .leading, spacing: 3) {
			head(title)
			TextEditor(text: text).font(.system(size: 12)).scrollContentBackground(.hidden).padding(4)
				.frame(minHeight: tall, maxHeight: tall > 60 ? .infinity : tall)
				.background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
		}
	}

	func card(_ memo: Memo) -> some View {
		Hover { over in
			let on = recall.picked == memo.id
			VStack(alignment: .leading, spacing: 4) {
				HStack(alignment: .firstTextBaseline, spacing: 6) {
					Label(memo.c.isEmpty ? "no domain" : memo.c, systemImage: "scope").font(.system(size: 9.5, weight: .medium)).foregroundStyle(memo.c.isEmpty ? Ink.dim : Ink.accent)
						.padding(.horizontal, 5).padding(.vertical, 0.5).background(Capsule().fill((memo.c.isEmpty ? Ink.dim : Ink.accent).opacity(0.16))).fixedSize()
					Text(memo.q).font(.system(size: 12, weight: .semibold)).lineLimit(2)
					Spacer(minLength: 4)
					if let score = recall.scores[memo.id] {
						Text(String(format: "%.1f", score)).font(.system(size: 9)).monospacedDigit().foregroundStyle(Ink.dim)
					}
				}
				Text(memo.a).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(2)
				HStack(spacing: 10) {
					Text(String(memo.t.prefix(10))).monospacedDigit()
					if recall.store.isEmpty || recall.project == nil {
						Label(recall.short(memo.p), systemImage: "folder")
					}
					if !memo.k.isEmpty {
						Text(memo.k.joined(separator: " · "))
					}
				}
				.font(.system(size: 9.5)).foregroundStyle(Ink.dim).lineLimit(1)
			}
			.padding(8)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(RoundedRectangle(cornerRadius: 9).fill(on ? Ink.accent.opacity(0.22) : over ? Ink.hover : Color.white.opacity(0.08)))
			.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
			.contentShape(Rectangle())
			.onTapGesture { recall.pick(memo) }
			.contextMenu { Gate(model: model, kind: "record", target: (memo.store == "global" ? "g" : "p") + memo.n, title: "this record") }
		}
	}

	func web(_ shown: [Memo]) -> ([Galaxy.Spot], [(String, String)]) {
		let list = Array(shown.prefix(400))
		var spots: [Galaxy.Spot] = []
		var links: [(String, String)] = []
		var at: [String: SCNVector3] = [:]
		func put(_ id: String, _ kind: String, _ title: String, _ detail: String, _ tone: Int, _ size: CGFloat, _ place: SCNVector3, _ label: String) {
			spots.append(Galaxy.Spot(id: id, kind: kind, title: title, detail: detail, color: Sheet.tone(tone), size: size, at: place, live: false, label: label, target: ""))
			at[id] = place
		}
		let repos = Dictionary(grouping: list, by: \.p).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
		for (n, repo) in repos.enumerated() {
			let around = CGFloat(n) / CGFloat(repos.count) * .pi * 2
			let far: CGFloat = repos.count > 1 ? 3 + CGFloat(repos.count) * 0.55 : 0
			let home = SCNVector3(far * cos(around), 0, far * sin(around))
			put("p:" + repo.key, "repo", recall.short(repo.key), "\(repo.value.count) records", 0xe06c75, 0.4, home, recall.short(repo.key))
			let talks = Dictionary(grouping: repo.value.filter { !$0.s.isEmpty }, by: \.s).sorted { $0.key < $1.key }
			for (m, talk) in talks.enumerated() {
				let turn = CGFloat(m) / CGFloat(talks.count) * .pi * 2
				let title = recall.sessions.first { $0.session == talk.key && !$0.title.isEmpty }?.title ?? String(talk.key.prefix(8))
				put("s:" + repo.key + "\t" + talk.key, "session", title, "\(talk.value.count) records · " + recall.short(repo.key), 0xf2a66b, 0.18, SCNVector3(home.x + 1.1 * cos(turn), 1.1, home.z + 1.1 * sin(turn)), "")
				links.append(("s:" + repo.key + "\t" + talk.key, "p:" + repo.key))
			}
			for (m, memo) in repo.value.enumerated() {
				let turn = CGFloat(m) * 2.39996
				let out = 0.5 + 1.9 * sqrt(CGFloat(m + 1) / CGFloat(repo.value.count))
				put("r:" + memo.id, "record", memo.q, memo.a, 0xe5c07b, 0.09, SCNVector3(home.x + out * cos(turn), -0.6 - CGFloat(m % 5) * 0.22, home.z + out * sin(turn)), "")
				links.append(("r:" + memo.id, memo.s.isEmpty ? "p:" + repo.key : "s:" + repo.key + "\t" + memo.s))
			}
		}
		let domains = Dictionary(grouping: list.filter { !$0.c.isEmpty }, by: \.c).sorted { $0.key < $1.key }
		for (n, domain) in domains.enumerated() {
			let around = CGFloat(n) / CGFloat(domains.count) * .pi * 2
			put("c:" + domain.key, "domain", domain.key, "\(domain.value.count) records", 0x56a8f5, 0.3, SCNVector3(2.4 * cos(around), 5, 2.4 * sin(around)), domain.key)
			for memo in domain.value {
				links.append(("r:" + memo.id, "c:" + domain.key))
			}
		}
		var tagged: [String: [Memo]] = [:]
		for memo in list {
			for tag in memo.k {
				tagged[tag, default: []].append(memo)
			}
		}
		for (n, tag) in tagged.filter({ $0.value.count > 1 }).sorted(by: { ($0.value.count, $1.key) > ($1.value.count, $0.key) }).prefix(60).enumerated() {
			let places = tag.value.compactMap { at["r:" + $0.id] }
			let count = CGFloat(places.count)
			let turn = CGFloat(n) * 2.39996
			put("k:" + tag.key, "tag", tag.key, "\(tag.value.count) records", 0x6aab73, 0.12, SCNVector3(places.reduce(0) { $0 + $1.x } / count + 0.8 * cos(turn), -3, places.reduce(0) { $0 + $1.z } / count + 0.8 * sin(turn)), tag.key)
			for memo in tag.value {
				links.append(("r:" + memo.id, "k:" + tag.key))
			}
		}
		var tied: [String: [Memo]] = [:]
		for memo in list {
			for tie in memo.ties {
				tied[tie, default: []].append(memo)
			}
		}
		for (n, tie) in tied.sorted(by: { ($0.value.count, $1.key) > ($1.value.count, $0.key) }).prefix(200).enumerated() {
			let parts = tie.key.components(separatedBy: "\t")
			let places = tie.value.compactMap { at["r:" + $0.id] }
			let count = CGFloat(places.count)
			let turn = CGFloat(n) * 2.39996
			let name = parts.count > 2 && !parts[2].isEmpty && parts[0] != "file" ? parts[1] + " in " + parts[2] : parts.count > 1 ? parts[1] : tie.key
			put("x:" + tie.key, parts[0], name, "\(tie.value.count) records", parts[0] == "file" ? 0x57c1c8 : parts[0] == "symbol" ? 0xb48ead : 0xff7eb6, 0.1, SCNVector3(places.reduce(0) { $0 + $1.x } / count + 0.9 * cos(turn), -5, places.reduce(0) { $0 + $1.z } / count + 0.9 * sin(turn)), tie.value.count > 1 ? (name as NSString).lastPathComponent : "")
			for memo in tie.value {
				links.append(("r:" + memo.id, "x:" + tie.key))
			}
		}
		return (spots, links)
	}

	func chart(_ shown: [Memo]) -> some View {
		let laid = web(shown)
		let spot = laid.0.first { $0.id == over }
		let counted = Dictionary(grouping: laid.0, by: \.kind).mapValues(\.count)
		return ZStack(alignment: .topLeading) {
			Graph(spots: laid.0, links: laid.1, flashes: [:], hover: { over = $0 }, pick: { id in
				let key = String(id.dropFirst(2))
				if id.hasPrefix("r:"), let memo = recall.memos.first(where: { $0.id == key }) {
					recall.pick(memo)
				}
				if id.hasPrefix("c:") {
					recall.domain = key
				}
			}, read: { $0.kind == "record" ? $0.title + "\n" + $0.detail : $0.detail }, home: ("memory\t\(counted["repo"] ?? 0)", SCNVector3(0, 0, 0), min(90, 10 + CGFloat(counted["repo"] ?? 0) * 1.5)))
			VStack(alignment: .leading, spacing: 0) {
				if let spot {
					HStack(spacing: 7) {
						Circle().fill(Color(nsColor: spot.color)).frame(width: 8, height: 8).shadow(color: Color(nsColor: spot.color), radius: 4)
						Text(spot.kind.uppercased()).font(.system(size: 9.5, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
						Text(spot.title).font(.system(size: 12, weight: .semibold)).lineLimit(2)
					}
					Text(spot.detail).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(3).padding(.leading, 15)
				}
				Spacer(minLength: 0)
				HStack(spacing: 12) {
					ForEach([("repo", "repos", 0xe06c75), ("session", "sessions", 0xf2a66b), ("record", "records", 0xe5c07b), ("domain", "domains", 0x56a8f5), ("tag", "tags", 0x6aab73), ("file", "files", 0x57c1c8), ("symbol", "symbols", 0xb48ead)], id: \.0) { kind in
						HStack(spacing: 5) {
							Circle().fill(Color(nsColor: Sheet.tone(kind.2))).frame(width: 6, height: 6).shadow(color: Color(nsColor: Sheet.tone(kind.2)), radius: 3)
							Text("\(counted[kind.0] ?? 0) " + kind.1).monospacedDigit()
						}
					}
					Spacer(minLength: 8)
					Text("drag orbits, shift or right drag pans, scroll or pinch zooms, click a record opens it, click a domain filters").foregroundStyle(Ink.dim.opacity(0.7))
				}
				.font(.system(size: 10.5)).foregroundStyle(Ink.dim)
			}
			.padding(10)
			.allowsHitTesting(false)
		}
		.clipShape(RoundedRectangle(cornerRadius: 10))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}

	func draft(_ one: Lesson) -> some View {
		Hover { over in
			let on = recall.lesson == one.id
			VStack(alignment: .leading, spacing: 4) {
				HStack(alignment: .firstTextBaseline, spacing: 6) {
					Image(systemName: one.mark).font(.system(size: 11)).foregroundStyle(one.tint)
					Text("d\(one.n)").font(.system(size: 10.5, weight: .bold)).monospacedDigit()
					Text(one.status == "auto" ? "auto approved" : one.status).font(.system(size: 9.5, weight: .medium)).foregroundStyle(one.tint)
					Text(one.q).font(.system(size: 12, weight: .semibold)).lineLimit(2)
					Spacer(minLength: 4)
				}
				Text(one.a).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(2)
				HStack(spacing: 10) {
					Text(String(one.at.prefix(10))).monospacedDigit()
					Label(one.c.isEmpty ? "no domain" : one.c, systemImage: "scope")
					if !one.ref.isEmpty {
						Text(one.ref).monospacedDigit()
					}
					if !one.reason.isEmpty {
						Text(one.reason)
					}
				}
				.font(.system(size: 9.5)).foregroundStyle(Ink.dim).lineLimit(1)
			}
			.padding(8)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(RoundedRectangle(cornerRadius: 9).fill(on ? Ink.accent.opacity(0.22) : over ? Ink.hover : Color.white.opacity(0.08)))
			.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
			.contentShape(Rectangle())
			.onTapGesture { recall.choose(one) }
			.contextMenu { Gate(model: model, kind: "draft", target: "d\(one.n)", title: "this draft") }
		}
	}

	func lesson(_ one: Lesson) -> some View {
		let written = !one.ref.isEmpty && ["auto", "accepted", "superseded"].contains(one.status)
		return VStack(alignment: .leading, spacing: 10) {
			head("d\(one.n) · " + (one.status == "auto" ? "auto approved as " + one.ref : written ? one.status + " as " + one.ref : one.status))
			field("Question", $recall.q, 54)
			field("Answer", $recall.a, 140)
			HStack(spacing: 8) {
				Menu {
					Button("no domain") { recall.c = "" }
					ForEach(Recall.domains, id: \.self) { name in
						Button(name) { recall.c = name }
					}
				} label: {
					Image(systemName: "scope").font(.system(size: 12)).foregroundStyle(recall.c.isEmpty ? Ink.dim : Ink.accent)
					Text(recall.c.isEmpty ? "no domain" : recall.c).font(.system(size: 11)).foregroundStyle(recall.c.isEmpty ? Ink.dim : Ink.fg)
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip("The one domain of the lesson")
				Spacer(minLength: 4)
			}
			field("Tags, comma separated", $recall.k, 30)
			if !one.near.isEmpty {
				VStack(alignment: .leading, spacing: 3) {
					head("Nearest records the judge was shown")
					ForEach(one.near, id: \.self) { line in
						Text(line).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(2)
					}
				}
			}
			field("Reason, kept with a rejection", $recall.why, 30)
			Rectangle().fill(Ink.line).frame(height: 1)
			HStack(spacing: 6) {
				Act(name: "checkmark", tip: written ? "Save the edit into the record " + one.ref : "Accept: write the lesson into memory as edited here") { recall.decide(written ? "edit" : "accept", "") }
				Act(name: "xmark", tip: written ? "Reject: drop the record " + one.ref + " with the reason" : "Reject with the reason", danger: true) { recall.decide("reject", "") }
				Menu {
					ForEach(one.near, id: \.self) { line in
						let ref = String(line.prefix { $0 != " " })
						Button(line) { recall.decide("supersede", ref) }
					}
					if one.near.isEmpty {
						Text("no record was near")
					}
				} label: {
					Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 13)).foregroundStyle(Ink.dim)
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip("Supersede: this lesson replaces a record it was shown, the later word stands")
				Spacer(minLength: 4)
				if !one.transcript.isEmpty {
					Act(name: "text.bubble", tip: "Open the turn it came from") { recall.turn() }
				}
			}
		}
	}

	var body: some View {
		let shown = recall.shown
		let memo = recall.memo
		let talks = Dictionary(grouping: recall.sessions, by: \.store)
		let tasks = Dictionary(grouping: recall.stores.filter { !$0.parent.isEmpty }, by: \.parent)
		let repos = recall.stores.filter { $0.parent.isEmpty }
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "brain").font(.system(size: 13)).foregroundStyle(Ink.accent)
				Text("Memory").font(.system(size: 14, weight: .semibold))
				TextField("Search every record, words or /regexp/", text: $recall.query)
					.textFieldStyle(.plain).font(.system(size: 12)).padding(.horizontal, 8).padding(.vertical, 4)
					.background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06))).frame(maxWidth: 340)
					.onChange(of: recall.query) { _ in recall.seek() }
				Menu {
					Button("every domain") { recall.domain = "" }
					ForEach(Recall.domains, id: \.self) { name in
						Button(name) { recall.domain = name }
					}
				} label: {
					Image(systemName: "scope").font(.system(size: 13)).foregroundStyle(recall.domain.isEmpty ? Ink.dim : Ink.accent)
					if !recall.domain.isEmpty {
						Text(recall.domain).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.accent)
					}
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip(recall.domain.isEmpty ? "Every domain; pick one to see only its records" : "Only the records of " + recall.domain)
				Toggles {
					ForEach(Recall.orders, id: \.0) { order in
						Icon(name: order.1, on: recall.order == order.0, tip: order.2) { recall.order = order.0 }
					}
				}
				Toggles {
					Icon(name: "list.bullet", on: !recall.drafts && !recall.graph, tip: "Records: what memory holds") {
							recall.drafts = false
							recall.graph = false
						}
					Icon(name: "tray.and.arrow.down", on: recall.drafts && !recall.graph, tip: "Drafts: the lessons the judge proposed, waiting and auto approved, to accept, reject, edit or supersede") {
							recall.drafts = true
							recall.graph = false
						}
					Icon(name: "circle.hexagongrid", on: recall.graph, tip: "Graph: the records shown, tied to their repo, session, domain and tags") { recall.graph = true }
				}
				let waiting = recall.told.filter { $0.status == "waiting" }.count
				if waiting > 0 {
					Text("\(waiting) waiting").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Color.white)
						.padding(.horizontal, 6).padding(.vertical, 1).background(Capsule().fill(Ink.accent))
				}
				if let picked = recall.stores.first(where: { $0.id == recall.store }), !picked.repo.isEmpty {
					Icon(name: picked.auto ? "bolt.fill" : "bolt.slash", on: picked.auto, tip: picked.auto ? "Auto is on for " + recall.short(picked.label) + ": a lesson the judge is certain of is written at once and stays listed as auto approved; click to make lessons wait" : "Auto is off for " + recall.short(picked.label) + ": a lesson waits for accept or reject; click to approve them at once") { recall.auto(!picked.auto) }
				}
				if !recall.busy.isEmpty {
					ProgressView().controlSize(.small)
					Text(recall.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
				}
				Spacer(minLength: 8)
				Icon(name: "plus", tip: "Store a new record in the repo picked on the left") { recall.blank() }
				Icon(name: "wand.and.stars", tip: "Align and clean the repo picked on the left: the judge rewrites every row by its rules and drops what is uncertain, contradicted, restated or about another repo") { recall.align() }
				Icon(name: "arrow.clockwise", tip: "Read every store again") { recall.load() }
			}
			.padding(.horizontal, 14).padding(.vertical, 10).background(Ink.pane)
			Rectangle().fill(Ink.line).frame(height: 1)
			HStack(alignment: .top, spacing: 0) {
				VStack(alignment: .leading, spacing: 3) {
					head("Repos · \(repos.count)")
					ScrollView {
						VStack(spacing: 0) {
							entry("brain", "Every repo", "\(recall.memos.count)", recall.store.isEmpty, "Every store") {
								pick("")
							}
							.padding(.bottom, 4)
							ForEach(repos) { store in
								Rectangle().fill(Ink.line).frame(height: 1)
								tree(store, tasks[store.id] ?? [], talks).padding(.vertical, 4)
							}
						}
					}
					.scrollIndicators(.never).frame(maxHeight: .infinity)
				}
				.padding(10).frame(width: 250).frame(maxHeight: .infinity, alignment: .top).background(Ink.pane)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 3) {
					HStack(spacing: 8) {
						head(recall.graph ? "Graph · \(min(shown.count, 400)) of \(shown.count) records" : recall.drafts ? "Drafts · \(recall.told.count)" : "Records · \(shown.count)")
						if recall.graph, !recall.query.trimmingCharacters(in: .whitespaces).isEmpty {
							Toggles {
								Icon(name: "circle.hexagongrid", on: !drawn, tip: "Records graph: the records shown, tied to their repo, session, domain and tags") { drawn = false }
								Icon(name: "point.3.connected.trianglepath.dotted", on: drawn, tip: "Drawing: what slybar graph find draws for the search text, with the files, symbols, plans and records it matches") { drawn = true }
							}
						}
					}
					if recall.graph {
						if drawn, !recall.query.trimmingCharacters(in: .whitespaces).isEmpty {
							Drawing(model: model, scope: "find " + recall.query.trimmingCharacters(in: .whitespaces))
						} else {
							chart(shown)
						}
					} else {
						ScrollView {
							LazyVStack(alignment: .leading, spacing: 8) {
								if recall.drafts {
									ForEach(recall.told) { one in
										draft(one)
									}
								} else {
									ForEach(shown) { one in
										card(one)
									}
								}
							}
							.padding(.trailing, 6)
						}
						.scrollIndicators(.visible)
					}
				}
				.padding(10).frame(maxWidth: .infinity)
				Rectangle().fill(Ink.line).frame(width: 1)
				VStack(alignment: .leading, spacing: 10) {
					if recall.drafts, let one = recall.drafted {
						lesson(one)
					} else if recall.drafts {
						head("Draft")
						Text("Pick a draft to accept, reject with a reason, edit before accepting, or let it supersede a record. Auto, the bolt above, approves at once and keeps the draft here to adjust.").font(.system(size: 12)).foregroundStyle(Ink.dim)
						Spacer()
					} else if recall.adding || memo != nil {
						head(recall.adding ? "New record in " + recall.short(recall.stores.first { $0.id == recall.store }?.label ?? "the repo picked on the left") : (memo.map { ($0.store == "global" ? "g" : "p") + $0.n } ?? ""))
						field("Question", $recall.q, 54)
						field("Answer", $recall.a, 160)
						HStack(spacing: 8) {
							Menu {
								Button("no domain") { recall.c = "" }
								ForEach(Recall.domains, id: \.self) { name in
									Button(name) { recall.c = name }
								}
							} label: {
								Image(systemName: "scope").font(.system(size: 12)).foregroundStyle(recall.c.isEmpty ? Ink.dim : Ink.accent)
								Text(recall.c.isEmpty ? "no domain" : recall.c).font(.system(size: 11)).foregroundStyle(recall.c.isEmpty ? Ink.dim : Ink.fg)
							}
							.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip("The one domain of the record")
							Spacer(minLength: 4)
						}
						field("Tags, comma separated", $recall.k, 30)
						if let memo, !recall.adding {
							VStack(alignment: .leading, spacing: 3) {
								Label(String(memo.t.prefix(19)).replacingOccurrences(of: "T", with: " "), systemImage: "clock")
								Label(recall.short(memo.p), systemImage: "folder")
								if !memo.s.isEmpty {
									Label(recall.sessions.first { $0.store == memo.store && $0.session == memo.s }.map { $0.title.isEmpty ? memo.s : $0.title } ?? memo.s, systemImage: "text.bubble")
								}
							}
							.font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
						}
						Rectangle().fill(Ink.line).frame(height: 1)
						HStack(spacing: 6) {
							Act(name: "checkmark", tip: recall.adding ? "Store the record in the repo picked on the left" : "Save the record") { recall.save() }
							if memo != nil, !recall.adding {
								Act(name: "trash", tip: "Drop the record from its store", danger: true) { recall.drop() }
							}
							Spacer(minLength: 4)
							if let memo, !recall.adding {
								if let log = recall.sessions.first(where: { $0.store == memo.store && $0.session == memo.s && !$0.transcript.isEmpty })?.transcript {
									Act(name: "text.bubble", tip: "Open the transcript of the session that wrote it") {
										model.memoryOpen = false
										model.jump(log, nil)
									}
								}
								if let repo = recall.stores.first(where: { $0.id == memo.store })?.repo, !repo.isEmpty {
									Act(name: "folder", tip: "Open the repo in Slyed") {
										model.memoryOpen = false
										model.adopt(repo)
									}
								}
							}
						}
					} else {
						head("Record")
						Text("Pick a record to read, align or drop it, or + to store a new one in the repo picked on the left.").font(.system(size: 12)).foregroundStyle(Ink.dim)
						Spacer()
					}
				}
				.padding(10).frame(width: 380).frame(maxHeight: .infinity, alignment: .top).background(Ink.pane)
			}
		}
		.foregroundStyle(Ink.fg)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
		.background(Color.black.opacity(0.42))
	}
}

struct Verdict: View {
	let accept: Bool
	let on: Bool
	let tip: String
	var symbol = ""
	let action: () -> Void
	@State private var over = false

	var body: some View {
		let green = Color(red: 0.42, green: 0.78, blue: 0.56)
		let red = symbol.isEmpty ? Color(red: 1, green: 0.49, blue: 0.43) : Color(red: 0.34, green: 0.66, blue: 0.96)
		let filled = accept || on
		Button(action: action) {
			Image(systemName: !symbol.isEmpty ? symbol : accept ? "checkmark" : "xmark")
				.font(.system(size: accept ? 15 : 11, weight: .bold))
				.foregroundStyle(filled ? Color.white : over ? red : Ink.fg)
				.frame(width: accept ? 34 : 26, height: accept ? 34 : 26)
				.background(Capsule().fill(accept ? green.opacity(on ? 1 : over ? 0.95 : 0.8) : on ? red : Color.clear))
				.overlay(Capsule().strokeBorder(filled ? Color.white.opacity(on ? 0.5 : 0) : over ? red : Ink.dim.opacity(0.6), lineWidth: 1))
				.contentShape(Capsule())
		}
		.buttonStyle(.plain).focusable(false)
		.onHover { over = $0 }
		.tip(tip)
	}
}

struct Remark: View {
	let note: Note
	var base = ""

	var body: some View {
		VStack(alignment: .leading, spacing: 1) {
			HStack(alignment: .firstTextBaseline, spacing: 6) {
				Image(systemName: note.question ? "questionmark.bubble" : "text.bubble").font(.system(size: 10)).foregroundStyle(note.question ? Color(red: 0.34, green: 0.66, blue: 0.96) : Ink.accent)
				Text(note.spot).font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(Ink.accent)
				Markdown(text: note.text, base: base)
				if !note.sent {
					Text("unsent").font(.system(size: 9)).foregroundStyle(Ink.dim)
				}
			}
			if !note.answer.isEmpty {
				Markdown(text: note.answer, base: base).foregroundStyle(Ink.dim).padding(.leading, 16)
			}
		}
	}
}

struct Draft: View {
	@ObservedObject var pulse: Pulse
	@FocusState private var typing: Bool
	let hint: String
	let deep: Double

	var body: some View {
		TextField(hint, text: $pulse.draft, axis: .vertical)
			.textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...(deep > 0 ? max(6, Int((deep - 160) / 17)) : 6))
			.padding(.horizontal, 4).padding(.top, 4)
			.frame(maxHeight: deep > 0 ? .infinity : nil, alignment: .topLeading)
			.focused($typing)
			.onChange(of: pulse.focus) { _, _ in typing = true }
	}
}

struct Readout: View {
	@ObservedObject var pulse: Pulse
	let cursor: Bool

	var body: some View {
		if cursor {
			Text(pulse.cursor)
		} else {
			ForEach(pulse.stats, id: \.self) { Text($0) }
		}
	}
}

struct Marked: View {
	@ObservedObject var pulse: Pulse
	let model: Model
	var aim = ""

	var body: some View {
		if pulse.mark.isEmpty, !aim.isEmpty {
			Label(aim, systemImage: "scope").labelStyle(.titleAndIcon).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.dim)
				.padding(.horizontal, 8).padding(.vertical, 2)
				.overlay(Capsule().strokeBorder(Ink.line, lineWidth: 1))
				.tip("What a question or comment is about when no lines are selected")
		}
		if !pulse.mark.isEmpty {
			HStack(spacing: 5) {
				Image(systemName: "text.viewfinder").font(.system(size: 10, weight: .semibold))
				Text(pulse.mark.replacingOccurrences(of: "\n", with: "   +   ")).font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1).truncationMode(.middle)
				Button(action: { model.unmark() }) {
					Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).contentShape(Rectangle())
				}
				.buttonStyle(.plain).focusable(false)
			}
			.foregroundStyle(Color.white)
			.padding(.horizontal, 8).padding(.vertical, 3)
			.background(Capsule().fill(Ink.accent.opacity(0.75)))
			.tip("The selected lines go with the question or the comment; × clears the selection")
		}
	}
}

struct Splitter: View {
	@ObservedObject var model: Model
	let key: String
	let total: CGFloat
	var down = false
	var next = ""
	var usual = 0.5
	@State private var from: (Double, Double)?

	var body: some View {
		Rectangle().fill(Color.clear).frame(width: down ? nil : 6, height: down ? 8 : nil).frame(maxWidth: down ? .infinity : nil, maxHeight: down ? nil : .infinity).contentShape(Rectangle())
			.overlay(Capsule().fill(Color.white.opacity(0.18)).frame(width: down ? 28 : 2, height: down ? 2 : 28))
			.onHover { over in
				if over { (down ? NSCursor.resizeUpDown : NSCursor.resizeLeftRight).push() } else { NSCursor.pop() }
			}
			.gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { drag in
				let start = from ?? (model.splits[key] ?? usual, model.splits[next] ?? usual)
				from = start
				let moved = Double((down ? drag.translation.height : drag.translation.width) / max(total, 1))
				if next.isEmpty {
					model.splits[key] = min(0.8, max(0.2, start.0 + moved))
				} else {
					let shift = min(start.1 - 0.05, max(0.05 - start.0, moved))
					model.splits[key] = start.0 + shift
					model.splits[next] = start.1 - shift
				}
			}.onEnded { _ in
				from = nil
				model.store(key, String(format: "%.3f", model.splits[key] ?? usual))
				if !next.isEmpty {
					model.store(next, String(format: "%.3f", model.splits[next] ?? usual))
				}
			})
			.tip("Drag to resize; the split is remembered")
	}
}

struct QuestionsPanel: View {
	@ObservedObject var model: Model

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			ScrollViewReader { proxy in
				ScrollView {
					VStack(alignment: .leading, spacing: 6) {
						ForEach(model.unanswered) { asked in
							let current = asked.id == model.question
							VStack(alignment: .leading, spacing: 4) {
								HStack(spacing: 7) {
									Image(systemName: asked.mark).font(.system(size: 12)).foregroundStyle(asked.tint)
									Text(asked.label).font(.system(size: 12, weight: .bold)).monospacedDigit()
									Text(model.origin(asked)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
									Text(asked.kind).font(.system(size: 11)).foregroundStyle(Ink.dim)
									Text(asked.domain.isEmpty ? "no domain" : asked.domain).font(.system(size: 11)).foregroundStyle(Ink.dim)
									Text(asked.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(current ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.tail)
									Spacer(minLength: 2)
								}
								Markdown(text: asked.text, base: model.folder).frame(maxWidth: .infinity, alignment: .leading)
								if !asked.why.isEmpty {
									Text(asked.why).font(.system(size: 11)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading)
								}
								if asked.status == "pending", !asked.picks.isEmpty {
									HStack(spacing: 6) {
										ForEach(asked.picks, id: \.self) { pick in
											Button(pick) { model.respond(asked.id, pick) }.buttonStyle(.bordered).controlSize(.small)
										}
									}
								}
								if !asked.answer.isEmpty {
									HStack(alignment: .firstTextBaseline, spacing: 6) {
										Image(systemName: "arrowshape.turn.up.left").font(.system(size: 10)).foregroundStyle(asked.tint)
										Text(asked.answer).font(.system(size: 12)).foregroundStyle(Ink.dim).textSelection(.enabled)
									}
								}
							}
							.padding(10)
							.frame(maxWidth: .infinity, alignment: .leading)
							.background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: Sheet.tone(0x2b2d33))))
							.background(RoundedRectangle(cornerRadius: 8).fill(current ? Ink.hover : Color.clear))
							.overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(current ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
							.contentShape(Rectangle())
							.onTapGesture { model.visit(asked.id) }
							.id(asked.id)
						}
					}
					.background(Thin())
				}
				.scrollIndicators(.visible)
				.onChange(of: model.question) { _, at in
					withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(at, anchor: .center) }
				}
			}
		}
		.foregroundStyle(Ink.fg)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}
}

struct Feedback: View {
	@ObservedObject var model: Model

	var body: some View {
		if model.reviewing || model.sheeted || model.noting || model.questioning {
			card
		}
	}

	var card: some View {
		let hunk = model.reviewing ? model.hunks[model.hunk] : nil
		let step = hunk.map { model.steps[$0.change] }
		let asked = model.questioning ? model.questions[model.question] : nil
		return VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 7) {
				if let hunk, let step {
					Image(systemName: hunk.mark).font(.system(size: 12)).foregroundStyle(hunk.tint)
					Text(hunk.label).font(.system(size: 13, weight: .bold)).monospacedDigit()
					Text("\(model.hunk + 1) of \(model.hunks.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
					Text(step.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
					Text(model.short(step.path) + ":\(hunk.line)" + (hunk.end > hunk.line ? "-\(hunk.end)" : "")).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
						.textSelection(.enabled)
					Spacer(minLength: 6)
					Counts(added: step.added, removed: step.removed)
					Text(model.phase + (model.round > 1 ? " · round \(model.round)" : "") + " · \(model.decided)/\(model.aimed)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim)
						.padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Ink.hover))
						.contentShape(Capsule())
						.contextMenu {
							Button("Decline All") { model.judgeAll(model.plan, "rejected") }
							Button("Approve All") { model.judgeAll(model.plan, "accepted") }
						}
						.tip("Right click to decline or approve every open hunk; ⇧⌘↩ or ⇧⌃↩ approves all, ⇧⌥↩ declines all")
				} else if let asked {
					Image(systemName: asked.mark).font(.system(size: 12)).foregroundStyle(asked.tint)
					Text(asked.label).font(.system(size: 13, weight: .bold)).monospacedDigit()
					Text("\(model.question + 1) of \(model.questions.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
					Text(asked.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
					Text([asked.kind == "session" ? "" : "#" + asked.task, asked.kind, asked.domain].filter { $0 != "#" && !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
					Spacer(minLength: 6)
					Text("\(model.decided)/\(model.aimed)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim)
						.padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Ink.hover))
				} else {
					Image(systemName: "sparkles").font(.system(size: 12)).foregroundStyle(Ink.accent)
					Text(model.comparing.isEmpty ? (model.file as NSString).lastPathComponent : model.comparing).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
					Text(model.short(model.file)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
					Spacer(minLength: 6)
					if model.sheeted, !model.region.isEmpty {
						Text(model.region).font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim)
							.padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Ink.hover))
					}
					if !model.sheeted {
						Icon(name: "xmark", tip: "Close") { model.noting = false }
					}
				}
			}
			if let asked {
				ScrollView {
					Markdown(text: asked.text, base: model.folder).frame(maxWidth: .infinity, alignment: .leading)
				}
				.scrollIndicators(.never)
				.frame(maxHeight: 120)
				.fixedSize(horizontal: false, vertical: true)
			}
			if let hunk, !hunk.why.isEmpty {
				HStack(alignment: .firstTextBaseline, spacing: 6) {
					Image(systemName: "sparkles").font(.system(size: 10)).foregroundStyle(Ink.accent)
					Markdown(text: hunk.why, base: model.folder)
				}
			}
			if let step, !step.notes.isEmpty || !model.remarks.isEmpty {
				ScrollView {
					VStack(alignment: .leading, spacing: 4) {
						ForEach(step.notes) { Remark(note: $0, base: model.folder) }
						ForEach(model.remarks) { Remark(note: $0, base: model.folder) }
					}
					.frame(maxWidth: .infinity, alignment: .leading)
				}
				.scrollIndicators(.never)
				.frame(maxHeight: 120)
				.fixedSize(horizontal: false, vertical: true)
			}
			VStack(spacing: 4) {
				Draft(pulse: model.pulse, hint: asked != nil ? "Answer \(asked?.label ?? ""), it is written with slybar tasks answer" : hunk != nil ? "Comment on \(hunk?.label ?? ""), it goes with accept or reject" : model.sheeted ? "Ask Claude Code about the selected lines, or this change when nothing is selected" : "Ask Claude Code about the selected lines, or tell it what to change there", deep: model.deep)
				HStack(spacing: 2) {
					if model.sheeted || asked != nil {
						Icon(name: "chevron.up", tip: "Previous change, ⌥↑") { model.walk(false) }
						Icon(name: "chevron.down", tip: "Next change, ⌥↓") { model.walk(true) }
					}
					if asked == nil {
						Marked(pulse: model.pulse, model: model, aim: hunk != nil ? "" : model.sheeted ? "the change in focus" : "the line under the cursor").padding(.leading, 8)
					}
					Spacer(minLength: 6)
					if let asked {
						Verdict(accept: false, on: asked.status == "skipped", tip: "Skip \(asked.label), it stays open on the task, ⌥↩") { model.judge(model.question, "rejected") }
							.padding(.trailing, 6)
						Verdict(accept: true, on: asked.status == "answered", tip: "Answer \(asked.label) with the text in the field, ⌘↩") { model.judge(model.question, "accepted") }
					} else if let hunk {
						Verdict(accept: false, on: false, tip: "Ask Claude Code about the selected lines, or this change, with the text in the field", symbol: "questionmark") {
							model.inquire(model.pulse.draft)
							model.pulse.draft = ""
						}
						.padding(.trailing, 6)
						Verdict(accept: false, on: hunk.status == "rejected", tip: "Reject \(hunk.label) with the comment, ⌥↩") { model.judge(model.hunk, "rejected") }
							.padding(.trailing, 6)
						Verdict(accept: true, on: hunk.status == "accepted", tip: "Accept \(hunk.label) with or without the comment, ⌘↩") { model.judge(model.hunk, "accepted") }
					} else {
						if !model.sheeted {
							Icon(name: "pencil.line", tip: "Send as an instruction to change the selected lines") {
								model.comment(model.pulse.draft)
								model.pulse.draft = ""
							}
						}
						Verdict(accept: false, on: false, tip: "Send the question with the selected lines and their git history, ⌘↩", symbol: "questionmark") {
							model.inquire(model.pulse.draft)
							model.pulse.draft = ""
						}
					}
				}
			}
			.modifier(Composer(deep: model.deep))
		}
		.modifier(Glass(model: model))
	}
}

struct Composer: ViewModifier {
	let deep: Double

	func body(content: Content) -> some View {
		content
			.frame(maxHeight: deep > 0 ? .infinity : nil)
			.padding(8)
			.background(RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: [Color.white.opacity(0.1), Color.white.opacity(0.03)], startPoint: .top, endPoint: .bottom)))
			.overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(LinearGradient(colors: [Color.white.opacity(0.35), Ink.accent.opacity(0.3), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
	}
}

struct Screen: ViewModifier {
	@ObservedObject var model: Model

	func body(content: Content) -> some View {
		content
			.foregroundStyle(Ink.fg)
			.padding(10)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
			.background(Ink.pane)
			.clipShape(RoundedRectangle(cornerRadius: 10))
			.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
			.environment(\.openURL, OpenURLAction { model.follow($0) })
	}
}

struct Dock: ViewModifier {
	func body(content: Content) -> some View {
		content
			.padding(.top, 6)
			.overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
	}
}

struct Glass: ViewModifier {
	@ObservedObject var model: Model

	func body(content: Content) -> some View {
		content
			.foregroundStyle(Ink.fg)
			.padding(10)
			.frame(maxWidth: .infinity, maxHeight: model.deep > 0 ? .infinity : nil, alignment: .topLeading)
			.frame(height: model.deep > 0 ? model.deep : nil)
			.background(GeometryReader { box in
				Color.clear.onAppear { model.depth = box.size.height }.onChange(of: box.size.height) { _, tall in model.depth = tall }
			})
			.background(RoundedRectangle(cornerRadius: 14).fill(LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0.02), Ink.accent.opacity(0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)))
			.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
			.overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(LinearGradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0.06), Color.white.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
			.shadow(color: .black.opacity(0.35), radius: 16, y: 6)
			.environment(\.openURL, OpenURLAction { model.follow($0) })
			.overlay(alignment: .top) {
				Color.clear.frame(height: 7)
					.contentShape(Rectangle())
					.onHover { $0 ? NSCursor.resizeUpDown.push() : NSCursor.pop() }
					.gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { drag in
						model.deep = min(900, max(110, (model.deep > 0 ? model.deep : model.depth) - drag.translation.height + model.dragged))
						model.dragged = drag.translation.height
						UserDefaults.standard.set(model.deep, forKey: "deep")
					}.onEnded { _ in model.dragged = 0 })
					.onTapGesture(count: 2) {
						model.deep = 0
						UserDefaults.standard.set(0, forKey: "deep")
					}
					.tip("Drag to resize the panel, double click to fit it")
			}
	}
}

struct LogCommit: Identifiable, Equatable {
	let id: String
	let subject: String
	let author: String
	let at: String
	let files: [String]
}

struct LogItem: Identifiable, Equatable {
	let id: Int
	let kind: String
	let domain: String
	let title: String
	let result: String
	var included: Bool
	let commits: [LogCommit]
}

struct LogLine: Identifiable, Equatable {
	let id: Int
	var text: String
	var route: String
	let task: Int
	let origin: String
	var status: String
	var comment: String

	var tint: Color {
		status == "accepted" ? Color(red: 0.42, green: 0.78, blue: 0.56) : status == "rejected" ? Color(red: 1, green: 0.49, blue: 0.43) : Ink.dim
	}

	var mark: String {
		status == "accepted" ? "checkmark.circle.fill" : status == "rejected" ? "xmark.circle.fill" : "circle.dashed"
	}
}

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

struct ChangelogSection: View {
	@ObservedObject var model: Model
	@ObservedObject var chronicle: Chronicle

	func chip(_ text: String, _ icon: String) -> some View {
		Label(text.isEmpty ? "none" : text, systemImage: icon).font(.system(size: 9.5, weight: .medium)).foregroundStyle(text.isEmpty ? Ink.dim : Ink.accent)
			.padding(.horizontal, 5).padding(.vertical, 0.5).background(Capsule().fill((text.isEmpty ? Ink.dim : Ink.accent).opacity(0.16))).fixedSize()
	}

	func route(_ at: Int) -> some View {
		Menu {
			Button("no route") {
				chronicle.lines[at].route = ""
				chronicle.change(at)
			}
			ForEach(chronicle.routes, id: \.self) { path in
				Button(path) {
					chronicle.lines[at].route = path
					chronicle.change(at)
				}
			}
		} label: {
			Label(chronicle.lines[at].route.isEmpty ? "no route" : chronicle.lines[at].route, systemImage: "link").font(.system(size: 10.5)).foregroundStyle(chronicle.lines[at].route.isEmpty ? Ink.dim : Ink.fg)
		}
		.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip("The router path the line links to, where the page has one")
	}

	var lines: some View {
		ScrollViewReader { proxy in
			ScrollView {
				VStack(alignment: .leading, spacing: 4) {
					if chronicle.lines.isEmpty {
						Text("No line yet. Draft asks the Claude Code session of this repo for lines from the range, or write one below and press +.").font(.system(size: 12)).foregroundStyle(Ink.dim)
					}
					ForEach(Array(chronicle.lines.indices), id: \.self) { at in
						let one = chronicle.lines[at]
						let current = at == chronicle.at
						VStack(alignment: .leading, spacing: 2) {
							HStack(spacing: 7) {
								Image(systemName: one.mark).font(.system(size: 11)).foregroundStyle(one.tint)
								Text("\(at + 1)").font(.system(size: 12, weight: .bold)).monospacedDigit()
								TextField("the line", text: $chronicle.lines[at].text, axis: .vertical).textFieldStyle(.plain).font(.system(size: 12)).strikethrough(one.status == "rejected")
									.foregroundStyle(one.status == "rejected" ? Ink.dim : Ink.fg)
									.onSubmit { chronicle.change(at) }
								Spacer(minLength: 4)
								if one.task > 0, let item = chronicle.items.first(where: { $0.id == one.task }) {
									chip(item.kind, "tag")
									chip(item.domain, "scope")
								}
								if one.task > 0 {
									Text("#\(one.task)").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
								}
								route(at)
								Text(one.origin == "draft" ? "drafted" : "yours").font(.system(size: 9.5)).foregroundStyle(Ink.dim)
							}
							if !one.comment.isEmpty {
								Label(one.comment, systemImage: "text.bubble").font(.system(size: 10.5)).foregroundStyle(Ink.dim).padding(.leading, 30)
							}
						}
						.padding(.horizontal, 7).padding(.vertical, 4)
						.background(RoundedRectangle(cornerRadius: 7).fill(current ? Ink.hover : Color.white.opacity(0.03)))
						.overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(current ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
						.contentShape(Rectangle())
						.onTapGesture { chronicle.at = at }
						.contextMenu { Gate(model: model, kind: "task", target: one.task > 0 ? String(one.task) : "", title: "task #\(one.task)") }
						.id(at)
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
			}
			.scrollIndicators(.visible)
			.onChange(of: chronicle.at) { _, at in
				withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(at, anchor: .center) }
			}
		}
	}

	var range: some View {
		ScrollView {
			LazyVStack(alignment: .leading, spacing: 3) {
				if chronicle.items.isEmpty {
					Text("No done task holds a commit of " + chronicle.range + ".").font(.system(size: 12)).foregroundStyle(Ink.dim)
				}
				ForEach(chronicle.items) { item in
					let open = chronicle.open.contains(String(item.id))
					VStack(alignment: .leading, spacing: 3) {
						HStack(spacing: 6) {
							Image(systemName: item.included ? "checkmark.square.fill" : "square").font(.system(size: 12)).foregroundStyle(item.included ? Ink.accent : Ink.dim)
								.contentShape(Rectangle()).onTapGesture { chronicle.include(item.id, !item.included) }
								.tip(item.included ? "Included in the draft; click to leave it out" : "Left out of the draft; click to include it")
							Text("#\(item.id)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
							chip(item.kind, "tag")
							chip(item.domain, "scope")
							Text(item.title).font(.system(size: 12)).foregroundStyle(item.included ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.tail)
							Spacer(minLength: 4)
							Text("\(item.commits.count) commits").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
							Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 12)
						}
						.contentShape(Rectangle())
						.onTapGesture {
							if open { chronicle.open.remove(String(item.id)) } else { chronicle.open.insert(String(item.id)) }
						}
						if open {
							if !item.result.isEmpty {
								Text(item.result).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(6).padding(.leading, 18).textSelection(.enabled)
							}
							ForEach(item.commits) { commit in
								VStack(alignment: .leading, spacing: 1) {
									Text(String(commit.id.prefix(9)) + "  " + commit.subject).font(.system(size: 11, design: .monospaced)).lineLimit(1)
									ForEach(commit.files, id: \.self) { Text($0).font(.system(size: 10, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head) }
								}
								.padding(.leading, 18)
							}
						}
					}
					.padding(.vertical, 2)
				}
				if !chronicle.loose.isEmpty {
					Text("COMMITS NO TASK HOLDS · \(chronicle.loose.count)").font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).padding(.top, 6)
					ForEach(chronicle.loose) { commit in
						Text(String(commit.id.prefix(9)) + "  " + commit.subject + "  " + commit.author).font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1)
					}
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.scrollIndicators(.visible)
	}

	var preview: some View {
		let shown = chronicle.preview
		return ScrollView {
			VStack(alignment: .leading, spacing: 6) {
				Text(shown.head).font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.dim).textSelection(.enabled)
				if shown.body.isEmpty {
					Text("No accepted line, nothing would be written.").font(.system(size: 12)).foregroundStyle(Ink.dim)
				} else {
					Markdown(text: shown.body)
				}
			}
			.frame(maxWidth: .infinity, alignment: .leading)
		}
		.scrollIndicators(.visible)
	}

	var body: some View {
		let line = chronicle.line
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 7) {
				if let line {
					Image(systemName: line.mark).font(.system(size: 12)).foregroundStyle(line.tint)
					Text("\(chronicle.at + 1)").font(.system(size: 13, weight: .bold)).monospacedDigit()
					Text("\(chronicle.at + 1) of \(chronicle.lines.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
				} else {
					Image(systemName: "list.bullet.rectangle").font(.system(size: 12)).foregroundStyle(Ink.accent)
				}
				Text("Changelog").font(.system(size: 13, weight: .semibold))
				TextField("version", text: $chronicle.version).textFieldStyle(.plain).font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 84)
					.onSubmit { chronicle.load() }.tip("The version this entry releases; return reads it again")
				Text(chronicle.range).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
				Spacer(minLength: 6)
				if !chronicle.busy.isEmpty {
					ProgressView().controlSize(.small)
					Text(chronicle.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
				}
				Toggles {
					Icon(name: "list.number", on: chronicle.part == "lines", tip: "The lines of the entry") { chronicle.part = "lines" }
					Icon(name: "checklist", on: chronicle.part == "range", tip: "The done tasks of the range and the commits no task holds, each included or left out") { chronicle.part = "range" }
					Icon(name: "eye", on: chronicle.part == "preview", tip: "The file as it is written: the accepted lines in the repo's own format") { chronicle.part = "preview" }
				}
				Icon(name: "folder", on: !chronicle.folder.isEmpty, tip: chronicle.folder.isEmpty ? "Pick the folder the changelog files live in, kept for this project" : "Written into " + chronicle.folder + "; click to pick another") { chronicle.target() }
				Icon(name: "sparkles", tip: "Draft: hand the included tasks to the Claude Code session of this repo; its lines come back here to accept or reject") { chronicle.ask() }
				Icon(name: "square.and.arrow.down", tip: chronicle.written.isEmpty ? "Write the accepted lines as " + chronicle.version + ".md" : "Written to " + chronicle.written + "; write it again with the accepted lines") { chronicle.write() }
				Text("\(chronicle.decided)/\(chronicle.lines.count)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim)
					.padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Ink.hover))
				Icon(name: "xmark", tip: "Close, esc") { model.screen = "" }
			}
			TextField("One sentence saying what the release is", text: $chronicle.summary).textFieldStyle(.plain).font(.system(size: 12))
				.padding(.horizontal, 7).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
				.onSubmit { chronicle.describe() }
			Group {
				switch chronicle.part {
				case "range": range
				case "preview": preview
				default: lines
				}
			}
			.frame(maxHeight: .infinity)
			VStack(spacing: 4) {
				Draft(pulse: model.pulse, hint: line == nil ? "Write a line, + adds it to the entry" : "Comment on line \(chronicle.at + 1), it goes with accept or reject; + adds the text as a new line", deep: 0)
				HStack(spacing: 2) {
					Icon(name: "chevron.up", tip: "Previous line, ⌥↑") { model.stepLine(false) }
					Icon(name: "chevron.down", tip: "Next line, ⌥↓") { model.stepLine(true) }
					Spacer(minLength: 6)
					Icon(name: "plus", tip: "Add the text in the field as a line of this entry") { model.addLine() }
						.padding(.trailing, 6)
					if let line {
						Verdict(accept: false, on: line.status == "rejected", tip: "Reject line \(chronicle.at + 1) with the comment, ⌥↩") { model.judgeLine("rejected") }
							.padding(.trailing, 6)
						Verdict(accept: true, on: line.status == "accepted", tip: "Accept line \(chronicle.at + 1) with or without the comment, ⌘↩") { model.judgeLine("accepted") }
					}
				}
			}
			.modifier(Dock())
		}
		.modifier(Screen(model: model))
	}
}

func plate(_ db: String, _ id: Int, _ full: Bool) -> NSImage? {
	var handle: OpaquePointer?
	guard sqlite3_open_v2(db, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
		sqlite3_close(handle)
		return nil
	}
	defer { sqlite3_close(handle) }
	sqlite3_busy_timeout(handle, 2000)
	var statement: OpaquePointer?
	guard sqlite3_prepare_v2(handle, full ? "SELECT image FROM design_images WHERE id = ?" : "SELECT thumb FROM design_images WHERE id = ?", -1, &statement, nil) == SQLITE_OK else { return nil }
	defer { sqlite3_finalize(statement) }
	sqlite3_bind_int64(statement, 1, Int64(id))
	guard sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_blob(statement, 0) else { return nil }
	return NSImage(data: Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0))))
}

final class Plates {
	static let shared = Plates()
	let held = NSCache<NSString, NSImage>()
	let queue = DispatchQueue(label: "no.slytech.slyed.plates", qos: .userInitiated, attributes: .concurrent)

	func get(_ key: String, _ load: @escaping () -> NSImage?, _ done: @escaping (NSImage?) -> Void) {
		if let image = held.object(forKey: key as NSString) {
			done(image)
			return
		}
		queue.async {
			let image = load()
			if let image { self.held.setObject(image, forKey: key as NSString) }
			DispatchQueue.main.async { done(image) }
		}
	}
}

struct Plate: View {
	var db = ""
	var id = 0
	var full = false
	var url = ""
	@State private var image: NSImage?
	@State private var shown = ""

	var key: String {
		url.isEmpty ? "\(db)#\(id)#\(full)" : url
	}

	var body: some View {
		ZStack {
			if let image {
				Image(nsImage: image).resizable().aspectRatio(contentMode: full ? .fit : .fill)
			} else {
				Rectangle().fill(Color.white.opacity(0.05))
			}
		}
		.onAppear { fetch() }
		.onChange(of: key) { _, _ in fetch() }
	}

	func fetch() {
		guard shown != key || image == nil else { return }
		shown = key
		let wanted = key
		let (db, id, full, url) = (db, id, full, url)
		guard !url.isEmpty || id > 0 else { return }
		Plates.shared.get(wanted, { url.isEmpty ? plate(db, id, full) : URL(string: url).flatMap { NSImage(contentsOf: $0) } }) { found in
			if wanted == key { image = found }
		}
	}
}

struct Pin: Identifiable, Equatable {
	let id: Int
	let image: Int
	let n: Int
	let frame: CGRect
	let text: String
	var status: String
	let round: Int

	var tint: Color {
		status == "resolved" ? Color(red: 0.42, green: 0.78, blue: 0.56) : status == "present" ? Color(red: 1, green: 0.49, blue: 0.43) : status == "partial" ? Color(red: 0.92, green: 0.74, blue: 0.33) : Ink.dim
	}

	var mark: String {
		status == "resolved" ? "checkmark.circle.fill" : status == "present" ? "xmark.circle.fill" : status == "partial" ? "circle.lefthalf.filled" : "questionmark.circle"
	}
}

struct Shot: Identifiable, Equatable {
	let id: Int
	let board: Int
	let name: String
	let source: String
	let width: Int
	let height: Int
	let palette: [String]
	var note: String
	let round: Int
	let pins: [Pin]
}

struct Mood: Identifiable, Equatable {
	let id: Int
	let name: String
	let kind: String
	let round: Int
	let images: Int
}

struct Look: Equatable {
	var colors: [String: String] = [:]
	var family = "system-ui"
	var type = "1rem"
	var typeRatio = 1.25
	var radius = "0.5em"
	var radiusRatio = 2.0
	var spacing = "1rem"
	var spacingRatio = 1.5
	var takes = "[]"

	static let roles = ["background", "surface", "text", "muted", "accent", "accent2"]

	init() {}

	init(_ spec: [String: Any]) {
		colors = spec["colors"] as? [String: String] ?? [:]
		let type = spec["type"] as? [String: Any] ?? [:]
		let radius = spec["radius"] as? [String: Any] ?? [:]
		let spacing = spec["spacing"] as? [String: Any] ?? [:]
		family = type["family"] as? String ?? family
		self.type = type["base"] as? String ?? self.type
		typeRatio = (type["ratio"] as? NSNumber)?.doubleValue ?? typeRatio
		self.radius = radius["base"] as? String ?? self.radius
		radiusRatio = (radius["ratio"] as? NSNumber)?.doubleValue ?? radiusRatio
		self.spacing = spacing["base"] as? String ?? self.spacing
		spacingRatio = (spacing["ratio"] as? NSNumber)?.doubleValue ?? spacingRatio
		takes = (try? JSONSerialization.data(withJSONObject: spec["takes"] ?? [])).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
	}

	func spec(_ concept: String) -> [String: Any] {
		["concept": concept, "colors": colors, "type": ["family": family, "base": type, "ratio": typeRatio], "radius": ["base": radius, "ratio": radiusRatio], "spacing": ["base": spacing, "ratio": spacingRatio],
			"takes": (try? JSONSerialization.jsonObject(with: Data(takes.utf8))) ?? []]
	}

	static func amount(_ value: String) -> Double {
		Double(value.prefix { $0.isNumber || $0 == "." }) ?? 1
	}

	static func tone(_ hex: String) -> Color {
		Color(nsColor: Sheet.tone(Int(hex.dropFirst(), radix: 16) ?? 0x808080))
	}

	static func hex(_ color: Color) -> String {
		let rgb = NSColor(color).usingColorSpace(.sRGB) ?? .gray
		return String(format: "#%02x%02x%02x", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255), Int(rgb.blueComponent * 255))
	}
}

struct Concept: Identifiable, Equatable {
	let id: Int
	let name: String
	let chosen: Bool
	let palette: [String]
	var look: Look
	let takes: [Int: [String]]
}

final class Studio: ObservableObject {
	static let takes = ["palette", "type", "layout", "motion", "components"]
	@Published var store = ""
	@Published var boards: [Mood] = []
	@Published var shots: [Shot] = []
	@Published var concepts: [Concept] = []
	@Published var board = 0
	@Published var part = "grid"
	@Published var at = -1
	@Published var picked: Set<Int> = []
	@Published var zoom = 150.0
	@Published var opened = 0
	@Published var region: CGRect?
	@Published var concept = 0
	@Published var compare: Set<Int> = []
	@Published var look = Look()
	@Published var busy = ""
	var load: () -> Void = {}
	var add: ([String]) -> Void = { _ in }
	var drop: ([NSItemProvider]) -> Void = { _ in }
	var paste: () -> Void = {}
	var files: () -> Void = {}
	var make: () -> Void = {}
	var take: (Int, Int, [String]) -> Void = { _, _, _ in }
	var finding: (Int, String) -> Void = { _, _ in }
	var pin: () -> Void = {}
	var round: () -> Void = {}
	var keep: () -> Void = {}
	var remove: () -> Void = {}

	var shown: [Shot] {
		shots.filter { $0.board == board }
	}

	var pins: [Pin] {
		shown.flatMap(\.pins).sorted { $0.n < $1.n }
	}

	var current: Concept? {
		concepts.first { $0.id == concept }
	}

	var mood: Mood? {
		boards.first { $0.id == board }
	}

	var count: Int {
		part == "grid" ? shown.count : part == "findings" ? pins.count : part == "concepts" ? concepts.count : 0
	}

	var compared: [Concept] {
		let set = concepts.filter { compare.contains($0.id) }
		return Array((set.count >= 2 ? set : concepts).prefix(4))
	}
}

struct DesignSection: View {
	@ObservedObject var model: Model
	@ObservedObject var studio: Studio

	func chip(_ text: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
		Text(text).font(.system(size: 9.5, weight: .medium)).foregroundStyle(on ? Color.white : Ink.dim)
			.padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(on ? Ink.accent : Color.white.opacity(0.06))).fixedSize()
			.contentShape(Capsule()).onTapGesture(perform: action)
	}

	func swatches(_ palette: [String], _ size: Double = 12) -> some View {
		HStack(spacing: 2) {
			ForEach(palette, id: \.self) { hex in
				RoundedRectangle(cornerRadius: 3).fill(Look.tone(hex)).frame(width: size, height: size).tip(hex)
			}
		}
	}

	func cell(_ at: Int, _ shot: Shot) -> some View {
		let current = at == studio.at
		let held = studio.current?.takes[shot.id] != nil
		return VStack(alignment: .leading, spacing: 3) {
			Plate(db: studio.store, id: shot.id)
				.frame(height: studio.zoom * 0.75)
				.frame(maxWidth: .infinity)
				.clipped()
				.clipShape(RoundedRectangle(cornerRadius: 7))
				.overlay(alignment: .topLeading) {
					Text("\(at + 1)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(Color.white)
						.padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(Color.black.opacity(0.55))).padding(4)
				}
				.overlay(alignment: .topTrailing) {
					if held {
						Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(Ink.accent).padding(4).tip("In " + (studio.current?.name ?? "the concept"))
					}
				}
				.overlay(alignment: .bottomTrailing) {
					if !shot.pins.isEmpty {
						Label("\(shot.pins.count)", systemImage: "pin").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color.white)
							.padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(Color.black.opacity(0.55))).padding(4)
					}
				}
				.overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(studio.picked.contains(shot.id) ? Ink.accent : current ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: studio.picked.contains(shot.id) ? 2 : 1))
			swatches(shot.palette, 9)
			if !shot.note.isEmpty {
				Text(shot.note).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(2)
			}
		}
		.contentShape(Rectangle())
		.onTapGesture(count: 2) {
			studio.at = at
			studio.opened = shot.id
			studio.region = nil
		}
		.onTapGesture {
			studio.at = at
			if NSEvent.modifierFlags.contains(.command) {
				if studio.picked.contains(shot.id) { studio.picked.remove(shot.id) } else { studio.picked.insert(shot.id) }
			} else {
				studio.picked = [shot.id]
			}
		}
		.tip(shot.name + "  \(shot.width)×\(shot.height)")
		.contextMenu { Gate(model: model, kind: "image", target: String(shot.id), title: "image \(at + 1)") }
	}

	var grid: some View {
		ScrollViewReader { proxy in
			ScrollView {
				if studio.shown.isEmpty {
					Text("No image on this board. Drop images or urls here, paste one, pick files, or let an agent run slybar design add.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading)
				}
				LazyVGrid(columns: [GridItem(.adaptive(minimum: studio.zoom, maximum: studio.zoom * 2), spacing: 8)], alignment: .leading, spacing: 8) {
					ForEach(Array(studio.shown.enumerated()), id: \.element.id) { at, shot in
						cell(at, shot).id(at)
					}
				}
			}
			.scrollIndicators(.visible)
			.onChange(of: studio.at) { _, at in
				withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(at, anchor: .center) }
			}
		}
		.onDrop(of: [.fileURL, .url, .image], isTargeted: nil) { providers in
			studio.drop(providers)
			return true
		}
	}

	var large: some View {
		let shot = studio.shots.first { $0.id == studio.opened }
		return GeometryReader { box in
			let ratio = Double(shot?.width ?? 1) / Double(max(shot?.height ?? 1, 1))
			let wide = min(box.size.width, box.size.height * ratio)
			let tall = wide / ratio
			ZStack(alignment: .topLeading) {
				Plate(db: studio.store, id: studio.opened, full: true).frame(width: wide, height: tall)
				ForEach(shot?.pins ?? []) { pin in
					Rectangle().strokeBorder(pin.tint, lineWidth: 2)
						.background(pin.tint.opacity(0.12))
						.frame(width: max(8, pin.frame.width * wide), height: max(8, pin.frame.height * tall))
						.overlay(alignment: .topLeading) {
							Text("\(pin.n)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(Color.white).padding(.horizontal, 4).background(Capsule().fill(pin.tint)).offset(x: -6, y: -8)
						}
						.offset(x: pin.frame.minX * wide, y: pin.frame.minY * tall)
						.tip("\(pin.n) \(pin.status): \(pin.text)")
				}
				if let region = studio.region {
					Rectangle().strokeBorder(Ink.accent, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
						.frame(width: region.width * wide, height: region.height * tall)
						.offset(x: region.minX * wide, y: region.minY * tall)
				}
			}
			.frame(width: wide, height: tall)
			.contentShape(Rectangle())
			.gesture(DragGesture(minimumDistance: 4).onChanged { drag in
				let a = CGPoint(x: min(max(drag.startLocation.x / wide, 0), 1), y: min(max(drag.startLocation.y / tall, 0), 1))
				let b = CGPoint(x: min(max(drag.location.x / wide, 0), 1), y: min(max(drag.location.y / tall, 0), 1))
				studio.region = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
			})
			.frame(maxWidth: .infinity, maxHeight: .infinity)
		}
		.overlay(alignment: .topTrailing) {
			Icon(name: "xmark", tip: "Back to the grid") {
				studio.opened = 0
				studio.region = nil
			}
		}
	}

	var findings: some View {
		ScrollViewReader { proxy in
			ScrollView {
				VStack(alignment: .leading, spacing: 4) {
					if studio.pins.isEmpty {
						Text("No finding on this board. Double click an image, drag a rectangle over the spot and pin it with the text in the field.").font(.system(size: 12)).foregroundStyle(Ink.dim)
					}
					ForEach(Array(studio.pins.enumerated()), id: \.element.id) { at, pin in
						let current = at == studio.at
						HStack(alignment: .top, spacing: 8) {
							Plate(db: studio.store, id: pin.image).frame(width: 56, height: 40).clipShape(RoundedRectangle(cornerRadius: 5))
							VStack(alignment: .leading, spacing: 2) {
								HStack(spacing: 6) {
									Image(systemName: pin.mark).font(.system(size: 11)).foregroundStyle(pin.tint)
									Text("\(pin.n)").font(.system(size: 12, weight: .bold)).monospacedDigit()
									Text(pin.status == "present" ? "still present" : pin.status == "partial" ? "partly resolved" : pin.status).font(.system(size: 10.5)).foregroundStyle(pin.tint)
									Text("round \(pin.round)").font(.system(size: 10)).foregroundStyle(Ink.dim)
								}
								Text(pin.text).font(.system(size: 12)).textSelection(.enabled)
							}
							Spacer(minLength: 0)
						}
						.padding(6)
						.background(RoundedRectangle(cornerRadius: 7).fill(current ? Ink.hover : Color.white.opacity(0.03)))
						.overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(current ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
						.contentShape(Rectangle())
						.onTapGesture { studio.at = at }
						.onTapGesture(count: 2) {
							studio.at = at
							studio.opened = pin.image
							studio.part = "grid"
						}
						.id(at)
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
			}
			.scrollIndicators(.visible)
			.onChange(of: studio.at) { _, at in
				withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(at, anchor: .center) }
			}
		}
	}

	var concepts: some View {
		ScrollView(.horizontal) {
			HStack(alignment: .top, spacing: 8) {
				if studio.concepts.isEmpty {
					Text("No concept yet. Write a name in the field and press + to make one; accept an image on the grid to put it in the concept in focus.").font(.system(size: 12)).foregroundStyle(Ink.dim)
				}
				ForEach(studio.compared) { one in
					let at = studio.concepts.firstIndex { $0.id == one.id } ?? 0
					let current = at == studio.at
					VStack(alignment: .leading, spacing: 6) {
						HStack(spacing: 6) {
							Text("\(at + 1)").font(.system(size: 12, weight: .bold)).monospacedDigit()
							Text(one.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
							if one.chosen {
								Label("chosen", systemImage: "checkmark.seal.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color(red: 0.42, green: 0.78, blue: 0.56))
							}
							Spacer(minLength: 2)
							Image(systemName: studio.compare.contains(one.id) ? "rectangle.split.2x1.fill" : "rectangle.split.2x1").font(.system(size: 11)).foregroundStyle(studio.compare.contains(one.id) ? Ink.accent : Ink.dim)
								.contentShape(Rectangle()).onTapGesture {
									if studio.compare.contains(one.id) { studio.compare.remove(one.id) } else if studio.compare.count < 4 { studio.compare.insert(one.id) }
								}
								.tip("Compare side by side, two to four")
						}
						swatches(one.palette, 16)
						ForEach(one.takes.keys.sorted(), id: \.self) { image in
							HStack(alignment: .top, spacing: 6) {
								Plate(db: studio.store, id: image).frame(width: 64, height: 46).clipShape(RoundedRectangle(cornerRadius: 5))
								VStack(alignment: .leading, spacing: 3) {
									Text(studio.shots.first { $0.id == image }?.name ?? "image \(image)").font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1)
									HStack(spacing: 3) {
										ForEach(Studio.takes, id: \.self) { take in
											let on = one.takes[image]?.contains(take) == true
											chip(take, on) {
												var next = one.takes[image] ?? []
												if on { next.removeAll { $0 == take } } else { next.append(take) }
												studio.take(one.id, image, next)
											}
										}
									}
								}
							}
						}
					}
					.padding(8)
					.frame(width: 300, alignment: .topLeading)
					.background(RoundedRectangle(cornerRadius: 8).fill(current ? Ink.hover : Color.white.opacity(0.03)))
					.overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(one.chosen ? Color(red: 0.42, green: 0.78, blue: 0.56).opacity(0.7) : current ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
					.contentShape(Rectangle())
					.onTapGesture {
						studio.at = at
						studio.concept = one.id
					}
				}
			}
		}
		.scrollIndicators(.visible)
	}

	func color(_ role: String) -> Binding<Color> {
		Binding(get: { Look.tone(studio.look.colors[role] ?? "#808080") }, set: { studio.look.colors[role] = Look.hex($0) })
	}

	func ratio(_ title: String, _ base: Binding<String>, _ ratio: Binding<Double>) -> some View {
		HStack(spacing: 6) {
			Text(title).font(.system(size: 11)).foregroundStyle(Ink.dim).frame(width: 52, alignment: .leading)
			TextField("base", text: base).textFieldStyle(.plain).font(.system(size: 12)).monospacedDigit().frame(width: 56)
				.padding(.horizontal, 5).background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.06)))
			Text("×").foregroundStyle(Ink.dim)
			TextField("ratio", value: ratio, format: .number.precision(.fractionLength(0...3))).textFieldStyle(.plain).font(.system(size: 12)).monospacedDigit().frame(width: 48)
				.padding(.horizontal, 5).background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.06)))
		}
	}

	var spec: some View {
		let look = studio.look
		let unit = 13.0
		let type = Look.amount(look.type) * unit
		let gap = Look.amount(look.spacing) * unit
		let corner = Look.amount(look.radius) * type
		return HStack(alignment: .top, spacing: 12) {
			VStack(alignment: .leading, spacing: 6) {
				Text(studio.concepts.first { $0.chosen }.map { "From " + $0.name } ?? "Choose a concept first").font(.system(size: 12, weight: .semibold))
				ForEach(Look.roles, id: \.self) { role in
					HStack(spacing: 6) {
						ColorPicker("", selection: color(role), supportsOpacity: false).labelsHidden().frame(width: 30)
						Text(role).font(.system(size: 11)).frame(width: 70, alignment: .leading)
						Text(look.colors[role] ?? "").font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.dim)
					}
				}
				HStack(spacing: 6) {
					Text("family").font(.system(size: 11)).foregroundStyle(Ink.dim).frame(width: 52, alignment: .leading)
					TextField("family", text: $studio.look.family).textFieldStyle(.plain).font(.system(size: 12)).padding(.horizontal, 5).background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.06)))
				}
				ratio("type", $studio.look.type, $studio.look.typeRatio)
				ratio("radius", $studio.look.radius, $studio.look.radiusRatio)
				ratio("spacing", $studio.look.spacing, $studio.look.spacingRatio)
				Text("Bases are rem or em, scales are ratios; nothing is a pixel size.").font(.system(size: 10.5)).foregroundStyle(Ink.dim)
			}
			.frame(width: 260, alignment: .topLeading)
			VStack(alignment: .leading, spacing: gap * 0.75) {
				Text("Heading one").font(.custom(look.family, size: type * pow(look.typeRatio, 4))).fontWeight(.bold)
				Text("Heading two").font(.custom(look.family, size: type * pow(look.typeRatio, 3))).fontWeight(.semibold)
				Text("A paragraph at the base size, set in the family and colours of the spec, so the scale reads as it will in the app.").font(.custom(look.family, size: type)).foregroundStyle(Look.tone(look.colors["text"] ?? "#f2f2f2"))
				Text("Muted text a step down").font(.custom(look.family, size: type / look.typeRatio)).foregroundStyle(Look.tone(look.colors["muted"] ?? "#888888"))
				HStack(spacing: gap * 0.5) {
					Text("Primary").font(.custom(look.family, size: type)).foregroundStyle(Look.tone(look.colors["background"] ?? "#16171a"))
						.padding(.horizontal, gap).padding(.vertical, gap * 0.5).background(RoundedRectangle(cornerRadius: corner).fill(Look.tone(look.colors["accent"] ?? "#b4632f")))
					Text("Secondary").font(.custom(look.family, size: type)).foregroundStyle(Look.tone(look.colors["accent2"] ?? "#5a8fd6"))
						.padding(.horizontal, gap).padding(.vertical, gap * 0.5).overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(Look.tone(look.colors["accent2"] ?? "#5a8fd6"), lineWidth: 1))
				}
				VStack(alignment: .leading, spacing: gap * 0.5) {
					Text("A surface").font(.custom(look.family, size: type * look.typeRatio)).fontWeight(.semibold)
					Text("Cards sit on the surface colour with the base radius.").font(.custom(look.family, size: type)).foregroundStyle(Look.tone(look.colors["muted"] ?? "#888888"))
				}
				.padding(gap).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: corner * look.radiusRatio).fill(Look.tone(look.colors["surface"] ?? "#222326")))
			}
			.foregroundStyle(Look.tone(look.colors["text"] ?? "#f2f2f2"))
			.padding(gap * 1.5)
			.frame(maxWidth: .infinity, alignment: .topLeading)
			.background(RoundedRectangle(cornerRadius: 10).fill(Look.tone(look.colors["background"] ?? "#16171a")))
		}
	}

	var body: some View {
		let shot = studio.part == "grid" && studio.at >= 0 && studio.at < studio.shown.count ? studio.shown[studio.at] : nil
		let pin = studio.part == "findings" && studio.at >= 0 && studio.at < studio.pins.count ? studio.pins[studio.at] : nil
		let concept = studio.part == "concepts" && studio.at >= 0 && studio.at < studio.concepts.count ? studio.concepts[studio.at] : nil
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 7) {
				Image(systemName: "paintpalette").font(.system(size: 12)).foregroundStyle(Ink.accent)
				if studio.count > 0, studio.at >= 0 {
					Text("\(studio.at + 1)").font(.system(size: 13, weight: .bold)).monospacedDigit()
					Text("\(studio.at + 1) of \(studio.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
				}
				Text("Designer").font(.system(size: 13, weight: .semibold))
				Menu {
					ForEach(studio.boards) { one in
						Button(one.name + " · \(one.images)") {
							studio.board = one.id
							studio.at = studio.shown.isEmpty ? -1 : 0
							studio.picked = []
							studio.opened = 0
						}
					}
					Divider()
					Gate(model: model, kind: "board", target: studio.mood?.name ?? "", title: "this board")
				} label: {
					Label(studio.mood.map { $0.name + ($0.kind == "screens" ? " · round \($0.round)" : "") } ?? "no board", systemImage: "square.grid.2x2").font(.system(size: 11, weight: .medium))
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip("The board: inspiration boards, and the screenshots of the app with their findings")
				if let current = studio.current {
					Label(current.name, systemImage: "rectangle.stack").font(.system(size: 11)).foregroundStyle(Ink.dim).tip("The concept an accepted image goes into")
				}
				Spacer(minLength: 6)
				if !studio.busy.isEmpty {
					ProgressView().controlSize(.small)
					Text(studio.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
				}
				if studio.part == "grid" {
					Slider(value: $studio.zoom, in: 80...360).frame(width: 90).controlSize(.mini).tip("Zoom the grid")
				}
				Toggles {
					Icon(name: "square.grid.3x3", on: studio.part == "grid", tip: "The images of the board") { studio.part = "grid"; studio.at = studio.shown.isEmpty ? -1 : 0 }
					Icon(name: "pin", on: studio.part == "findings", tip: "The findings pinned on the board, numbered across rounds") { studio.part = "findings"; studio.at = studio.pins.isEmpty ? -1 : 0 }
					Icon(name: "rectangle.split.3x1", on: studio.part == "concepts", tip: "The concepts side by side, two to four compared") { studio.part = "concepts"; studio.at = studio.concepts.isEmpty ? -1 : 0 }
					Icon(name: "textformat.size", on: studio.part == "spec", tip: "The spec built from the chosen concept, live") { studio.part = "spec" }
				}
				Icon(name: "photo.badge.plus", tip: "Add image files") { studio.files() }
				Icon(name: "doc.on.clipboard", tip: "Paste an image, files or a url") { studio.paste() }
				Icon(name: "xmark", tip: "Close, esc") { model.screen = "" }
			}
			Group {
				switch studio.part {
				case "findings": findings
				case "concepts": concepts
				case "spec": ScrollView { spec }.scrollIndicators(.visible)
				default:
					if studio.opened > 0 { large } else { grid }
				}
			}
			.frame(maxHeight: .infinity)
			.frame(minHeight: studio.opened > 0 && studio.part == "grid" ? 260 : nil)
			VStack(spacing: 4) {
				Draft(pulse: model.pulse, hint: studio.part == "spec" ? "Edit the spec above and keep it" : studio.opened > 0 ? "Drag a rectangle on the image, write the finding here and pin it" : shot != nil ? "A note on image \(studio.at + 1), it goes with accept or reject; or a url to add, or a name for a new concept" : pin != nil ? "A comment on finding \(pin?.n ?? 0), it goes with its status" : "A name for a new concept, or a url to add", deep: 0)
				HStack(spacing: 2) {
					if studio.part != "spec" {
						Icon(name: "chevron.up", tip: "Previous, ⌥↑") { model.stepDesign(false) }
						Icon(name: "chevron.down", tip: "Next, ⌥↓") { model.stepDesign(true) }
					}
					if studio.part == "grid", !studio.picked.isEmpty {
						Text("\(studio.picked.count) selected").font(.system(size: 11)).foregroundStyle(Ink.dim).padding(.leading, 6)
						Icon(name: "trash", tip: "Take the selected images off the board") { studio.remove() }
					}
					if let mood = studio.mood, mood.kind == "screens", studio.part != "spec" {
						Icon(name: "arrow.clockwise.circle", tip: "New round: every finding not resolved becomes unverified, round \(mood.round + 1)") { studio.round() }
					}
					Spacer(minLength: 6)
					Icon(name: "link.badge.plus", tip: "Add the url in the field to the board") { model.urlDesign() }
					Icon(name: "plus.rectangle.on.rectangle", tip: "Make a concept named by the field") { studio.make() }
						.padding(.trailing, 6)
					if studio.opened > 0, studio.part == "grid" {
						Verdict(accept: true, on: false, tip: "Pin the rectangle with the text in the field", symbol: "pin") { studio.pin() }
					} else if studio.part == "spec" {
						Verdict(accept: true, on: false, tip: "Keep the spec; agents read it with slybar design get") { studio.keep() }
					} else if let pin {
						Verdict(accept: false, on: pin.status == "unverified", tip: "Unverified", symbol: "questionmark") { studio.finding(pin.id, "unverified") }
							.padding(.trailing, 6)
						Verdict(accept: false, on: pin.status == "partial", tip: "Partly resolved", symbol: "circle.lefthalf.filled") { studio.finding(pin.id, "partial") }
							.padding(.trailing, 6)
						Verdict(accept: false, on: pin.status == "present", tip: "Still present, ⌥↩") { model.judgeDesign("rejected") }
							.padding(.trailing, 6)
						Verdict(accept: true, on: pin.status == "resolved", tip: "Resolved, ⌘↩") { model.judgeDesign("accepted") }
					} else if let concept {
						Verdict(accept: false, on: false, tip: "Leave \(concept.name) out of the comparison, ⌥↩") { model.judgeDesign("rejected") }
							.padding(.trailing, 6)
						Verdict(accept: true, on: concept.chosen, tip: "Choose \(concept.name), the spec is built from it, ⌘↩") { model.judgeDesign("accepted") }
					} else if let shot {
						let held = studio.current?.takes[shot.id] != nil
						Verdict(accept: false, on: false, tip: "Leave image \(studio.at + 1) out of the concept, with the note, ⌥↩") { model.judgeDesign("rejected") }
							.padding(.trailing, 6)
						Verdict(accept: true, on: held, tip: "Pick image \(studio.at + 1) into " + (studio.current?.name ?? "a new concept") + ", with the note, ⌘↩") { model.judgeDesign("accepted") }
					}
				}
			}
			.modifier(Dock())
		}
		.modifier(Screen(model: model))
	}
}

struct Find: Identifiable, Equatable {
	let id: Int
	let source: String
	let kind: String
	let title: String
	let url: String
	let link: String
	let image: String
	let score: Int
	let description: String
	let language: String
	let topics: [String]
	var mark: String
	let note: String
	let first: String
	let history: [Int]
	let growth: Double
}

final class Lookout: ObservableObject {
	static let marks = [("", "every mark"), ("look", "to look at"), ("analysed", "analysed"), ("seen", "seen"), ("none", "unmarked")]
	@Published var items: [Find] = []
	@Published var query = ""
	@Published var ranks: [Int: Double] = [:]
	@Published var source = ""
	@Published var mark = ""
	@Published var order = "new"
	@Published var at = -1
	@Published var busy = ""
	var load: () -> Void = {}
	var seek: () -> Void = {}
	var open: (Find) -> Void = { _ in }
	var board: (Find) -> Void = { _ in }
	var analyse: (Find) -> Void = { _ in }

	var sources: [String] {
		Array(Set(items.map { $0.source.components(separatedBy: " ").prefix(2).joined(separator: " ") })).sorted()
	}

	var shown: [Find] {
		let list = items.filter { item in
			(source.isEmpty || item.source.hasPrefix(source)) && (mark.isEmpty || (mark == "none" ? item.mark.isEmpty : item.mark == mark)) && (query.trimmingCharacters(in: .whitespaces).isEmpty || ranks[item.id] != nil)
		}
		if !ranks.isEmpty, !query.trimmingCharacters(in: .whitespaces).isEmpty {
			return list.sorted { (ranks[$0.id] ?? 0) > (ranks[$1.id] ?? 0) }
		}
		switch order {
		case "rising": return list.sorted { ($0.growth, $0.score) > ($1.growth, $1.score) }
		case "top": return list.sorted { $0.score > $1.score }
		default: return list.sorted { ($0.first, $0.score) > ($1.first, $1.score) }
		}
	}
}

struct ScoutSection: View {
	@ObservedObject var model: Model
	@ObservedObject var lookout: Lookout

	func growth(_ history: [Int]) -> [Int] {
		zip(history.dropFirst(), history).map { $0 - $1 }
	}

	func picture(_ item: Find) -> some View {
		ZStack {
			if item.image.isEmpty {
				Rectangle().fill(Color.white.opacity(0.04))
				Image(systemName: item.kind == "repo" ? "chevron.left.forwardslash.chevron.right" : "text.bubble").font(.system(size: 22)).foregroundStyle(Ink.dim)
			} else {
				Plate(url: item.image)
			}
		}
		.frame(height: 110)
		.frame(maxWidth: .infinity)
		.clipped()
		.clipShape(RoundedRectangle(cornerRadius: 7))
	}

	func card(_ at: Int, _ item: Find) -> some View {
		let current = at == lookout.at
		return VStack(alignment: .leading, spacing: 4) {
			picture(item)
			.overlay(alignment: .topLeading) {
				Text("\(at + 1)").font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(Color.white)
					.padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(Color.black.opacity(0.55))).padding(4)
			}
			.overlay(alignment: .topTrailing) {
				if !item.mark.isEmpty {
					Text(item.mark == "look" ? "to look at" : item.mark).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Color.white)
						.padding(.horizontal, 5).padding(.vertical, 1).background(Capsule().fill(Ink.accent)).padding(4)
				}
			}
			Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(2)
			HStack(spacing: 6) {
				Text(item.source).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
				Spacer(minLength: 2)
				Label("\(item.score)", systemImage: item.kind == "repo" ? "star" : "arrow.up").font(.system(size: 10, weight: .medium)).monospacedDigit()
			}
			if item.history.count > 1 {
				Spark(title: "growth", values: growth(item.history)).tip(item.history.map(String.init).joined(separator: " → "))
			}
			if !item.description.isEmpty {
				Text(item.description).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(3)
			}
			HStack(spacing: 3) {
				ForEach(([item.language] + item.topics).filter { !$0.isEmpty }.prefix(4), id: \.self) { tag in
					Text(tag).font(.system(size: 9)).foregroundStyle(Ink.dim).padding(.horizontal, 4).padding(.vertical, 0.5).background(Capsule().fill(Color.white.opacity(0.06))).lineLimit(1)
				}
				Spacer(minLength: 0)
				Act(name: "safari", tip: "Open in Slyb") { lookout.open(item) }
				if !item.image.isEmpty {
					Act(name: "photo.badge.plus", tip: "Add the image to the designer board of this project") { lookout.board(item) }
				}
				if item.kind == "repo" || item.url.contains("github.com/") {
					Act(name: "doc.text.magnifyingglass", tip: "Analyse now: shallow clone and a findings note against slycbar") { lookout.analyse(item) }
				}
			}
			if !item.note.isEmpty {
				Text(item.note).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(current ? 30 : 3).textSelection(.enabled)
			}
		}
		.padding(6)
		.background(RoundedRectangle(cornerRadius: 9).fill(current ? Ink.hover : Color.white.opacity(0.03)))
		.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(current ? Ink.accent.opacity(0.6) : Ink.line, lineWidth: 1))
		.contentShape(Rectangle())
		.onTapGesture { lookout.at = at }
		.tip(item.url)
		.contextMenu {
			Gate(model: model, kind: "item", target: String(item.id), title: "this item")
			Gate(model: model, kind: "source", target: item.source, title: item.source)
		}
	}

	var body: some View {
		let shown = lookout.shown
		let item = lookout.at >= 0 && lookout.at < shown.count ? shown[lookout.at] : nil
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 7) {
				Image(systemName: "binoculars").font(.system(size: 12)).foregroundStyle(Ink.accent)
				if item != nil {
					Text("\(lookout.at + 1)").font(.system(size: 13, weight: .bold)).monospacedDigit()
					Text("\(lookout.at + 1) of \(shown.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
				}
				Text("Inspiration").font(.system(size: 13, weight: .semibold))
				TextField("Search the posts and repos, words or /regexp/", text: $lookout.query).textFieldStyle(.plain).font(.system(size: 12))
					.padding(.horizontal, 7).padding(.vertical, 3).background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06))).frame(maxWidth: 300)
					.onChange(of: lookout.query) { _, _ in lookout.seek() }
				Menu {
					Button("every source") { lookout.source = "" }
					ForEach(lookout.sources, id: \.self) { name in
						Button(name) { lookout.source = name }
					}
				} label: {
					Label(lookout.source.isEmpty ? "every source" : lookout.source, systemImage: "antenna.radiowaves.left.and.right").font(.system(size: 11))
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
				Menu {
					ForEach(Lookout.marks, id: \.0) { one in
						Button(one.1) { lookout.mark = one.0 }
					}
				} label: {
					Label(Lookout.marks.first { $0.0 == lookout.mark }?.1 ?? "every mark", systemImage: "bookmark").font(.system(size: 11))
				}
				.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
				Spacer(minLength: 6)
				if !lookout.busy.isEmpty {
					ProgressView().controlSize(.small)
					Text(lookout.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
				}
				Toggles {
					Icon(name: "sparkle", on: lookout.order == "new", tip: "New first") { lookout.order = "new" }
					Icon(name: "chart.line.uptrend.xyaxis", on: lookout.order == "rising", tip: "Rising: the most growth per day first") { lookout.order = "rising" }
					Icon(name: "star", on: lookout.order == "top", tip: "Top: the highest score first") { lookout.order = "top" }
				}
				Icon(name: "xmark", tip: "Close, esc") { model.screen = "" }
			}
			ScrollViewReader { proxy in
				ScrollView {
					if shown.isEmpty {
						Text(lookout.items.isEmpty ? "Nothing fetched yet. slybar scout fetch reads the sources once a day; slybar tasks next starts it when it is due." : "Nothing matches.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading)
					}
					LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 360), spacing: 8)], alignment: .leading, spacing: 8) {
						ForEach(Array(shown.enumerated()), id: \.element.id) { at, one in
							card(at, one).id(at)
						}
					}
				}
				.scrollIndicators(.visible)
				.onChange(of: lookout.at) { _, at in
					withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(at, anchor: .center) }
				}
			}
			.frame(maxHeight: .infinity)
			HStack(spacing: 2) {
				Icon(name: "chevron.up", tip: "Previous, ⌥↑") { model.stepScout(false) }
				Icon(name: "chevron.down", tip: "Next, ⌥↓") { model.stepScout(true) }
				if let item {
					Text(item.title).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).padding(.leading, 6)
				}
				Spacer(minLength: 6)
				if let item {
					Verdict(accept: false, on: item.mark == "seen", tip: "Seen, nothing to take", symbol: "eye") { model.judgeScout("seen") }
						.padding(.trailing, 6)
					Verdict(accept: false, on: item.mark == "dropped", tip: "Drop it, ⌥↩") { model.judgeScout("dropped") }
						.padding(.trailing, 6)
					Verdict(accept: true, on: item.mark == "look", tip: "Look at it: marked for analysis, ⌘↩") { model.judgeScout("look") }
				}
			}
			.modifier(Dock())
		}
		.modifier(Screen(model: model))
	}
}

final class Grove: ObservableObject {
	static let states = ["work", "dirty", "merged", "stale", "prunable"]
	static let names = ["work": "In work", "dirty": "Dirty", "merged": "Merged and clean", "stale": "Stale", "prunable": "Prunable"]
	static let tones: [String: Int] = ["work": 0x56a8f5, "dirty": 0xe8bf6a, "merged": 0x6aab73, "stale": 0xb46331, "prunable": 0xa05a5a]
	static let views = [("cards", "square.grid.2x2", "Cards: one card per repo, every worktree a branch off its trunk"), ("list", "list.bullet", "List: one sortable table over every project, click a column to sort by it"),
		("lanes", "rectangle.split.3x1", "Lanes: a column per state"), ("graph", "circle.hexagongrid", "Graph: the repos, their worktrees and tasks as a web, click a worktree to open its folder")]
	static let columns: [(String, String, CGFloat)] = [("repo", "Repo", 1), ("branch", "Branch", 2), ("task", "Task", 1.2), ("state", "State", 1.1), ("drift", "Ahead / behind", 1), ("dirty", "Dirty", 0.7), ("age", "Age", 0.8)]
	@Published var view = "cards"
	@Published var filter = ""
	@Published var query = ""
	@Published var column = "repo"
	@Published var rising = true
	var load: () -> Void = {}

	static func hue(_ state: String) -> NSColor {
		state == "stale" ? NSColor(Ink.accent) : Sheet.tone(tones[state] ?? 0x9aa0a8)
	}

	static func tone(_ state: String) -> Color {
		Color(nsColor: hue(state))
	}

	func shown(_ all: [Worktree]) -> [Worktree] {
		let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
		return all.filter { tree in
			(filter.isEmpty || (filter == "stale" && tree.stale) || (filter == "dirty" && tree.dirty > 0) || (filter == "merged" && tree.merged) || (filter == "task" && tree.task > 0 && tree.status != "done"))
				&& (needle.isEmpty || [tree.branch, (tree.repo as NSString).lastPathComponent, tree.task > 0 ? "#\(tree.task) \(tree.status)" : ""].contains { $0.lowercased().contains(needle) })
		}
	}

	func ordered(_ list: [Worktree]) -> [Worktree] {
		let sorted = list.sorted { a, b in
			switch column {
			case "branch": return (a.branch, a.repo) < (b.branch, b.repo)
			case "task": return (a.task, a.branch) < (b.task, b.branch)
			case "state": return (Grove.states.firstIndex(of: a.state) ?? 0, a.branch) < (Grove.states.firstIndex(of: b.state) ?? 0, b.branch)
			case "drift": return (a.ahead - a.behind, a.branch) < (b.ahead - b.behind, b.branch)
			case "dirty": return (a.dirty, a.branch) < (b.dirty, b.branch)
			case "age": return (b.at, a.branch) < (a.at, b.branch)
			default: return (a.repo, a.branch) < (b.repo, b.branch)
			}
		}
		return rising ? sorted : sorted.reversed()
	}
}

struct Columns: Layout {
	let weights: [CGFloat]

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
		let total = weights.reduce(0, +)
		let width = proposal.width ?? 0
		return CGSize(width: width, height: zip(subviews, weights).map { $0.sizeThatFits(ProposedViewSize(width: width * $1 / total - 6, height: nil)).height }.max() ?? 0)
	}

	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
		let total = weights.reduce(0, +)
		var x = bounds.minX
		for (view, weight) in zip(subviews, weights) {
			let width = bounds.width * weight / total
			view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: width - 6, height: nil))
			x += width
		}
	}
}

struct Lift: ViewModifier {
	let over: Bool

	func body(content: Content) -> some View {
		content
			.offset(y: over ? -1 : 0)
			.shadow(color: Color.black.opacity(over ? 0.35 : 0), radius: 6, y: 2)
			.animation(.easeOut(duration: 0.12), value: over)
	}
}

struct WorktreeSection: View {
	@ObservedObject var model: Model
	@ObservedObject var grove: Grove
	@Namespace private var places
	@State private var spotted = ""

	func enter(_ path: String) {
		model.screen = ""
		model.adopt(path)
	}

	func openTask(_ tree: Worktree) {
		guard let row = taskRows(tree.repo).first(where: { $0["id"] == String(tree.task) }) else {
			model.status = "task #\(tree.task) is not in the store of " + (tree.repo as NSString).lastPathComponent
			return
		}
		let agent = model.agents.first { $0.name == (row["session"] ?? "") }
		model.converse(agent, "#\(tree.task) " + (row["title"] ?? ""), agent?.logs.first ?? "", row["path"] ?? "")
	}

	func tag(_ text: String, _ tint: Color) -> some View {
		Text(text).font(.system(size: 9.5, weight: .medium)).foregroundStyle(tint).padding(.horizontal, 5).padding(.vertical, 0.5).background(Capsule().fill(tint.opacity(0.16))).lineLimit(1).fixedSize()
	}

	func work(_ tree: Worktree) -> String {
		"#\(tree.task)" + (tree.status.isEmpty ? "" : " " + tree.status)
	}

	func drift(_ tree: Worktree) -> some View {
		(Text("+\(tree.ahead)").foregroundColor(Grove.tone("merged")) + Text(" ") + Text("−\(tree.behind)").foregroundColor(Color(red: 1, green: 0.49, blue: 0.43)))
			.font(.system(size: 10, weight: .medium, design: .monospaced)).monospacedDigit().fixedSize()
			.tip("\(tree.ahead) commits ahead of and \(tree.behind) behind the primary checkout" + (tree.primary.isEmpty ? "" : ", " + tree.primary))
	}

	func actions(_ tree: Worktree) -> some View {
		HStack(spacing: 0) {
			Act(name: "folder", tip: "Open the worktree folder in Slyed") { enter(tree.path) }.disabled(tree.prunable)
			Act(name: "arrow.up.forward.app", tip: "Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: tree.path)]) }.disabled(tree.prunable)
			Act(name: "doc.on.doc", tip: "Copy the path") {
				copy(tree.path)
				model.status = "path copied"
			}
			if tree.task > 0 {
				Act(name: "checklist", tip: "Open task #\(tree.task)") { openTask(tree) }
			}
			Act(name: "trash", tip: tree.dirty > 0 ? "git refuses to remove a worktree with \(tree.dirty) changed files" : tree.prunable ? "Prune the record of the missing worktree" : "Remove the worktree", danger: true) { model.untree([tree.path]) }
				.disabled(tree.dirty > 0).opacity(tree.dirty > 0 ? 0.35 : 1)
		}
		.padding(.horizontal, 2)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
		.overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Ink.line, lineWidth: 1))
		.padding(2)
	}

	func head(_ all: [Worktree]) -> some View {
		let stale = all.filter(\.stale).map(\.path)
		let red = Color(red: 1, green: 0.49, blue: 0.43)
		return HStack(spacing: 7) {
			Image(systemName: "arrow.triangle.branch").font(.system(size: 12)).foregroundStyle(Ink.accent)
			Text("Worktrees").font(.system(size: 13, weight: .semibold))
			TextField("Search the branch, repo and task", text: $grove.query).textFieldStyle(.plain).font(.system(size: 12))
				.padding(.horizontal, 7).padding(.vertical, 3).background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06))).frame(maxWidth: 300)
			Spacer(minLength: 6)
			Toggles {
				ForEach(Grove.views, id: \.0) { one in
					Icon(name: one.1, on: grove.view == one.0, tip: one.2) { grove.view = one.0 }
				}
			}
			Button { model.untree(stale) } label: {
				Label("Remove stale \(stale.count)", systemImage: "trash").font(.system(size: 11, weight: .medium)).foregroundStyle(stale.isEmpty ? Ink.dim : red)
					.padding(.horizontal, 8).padding(.vertical, 2).overlay(Capsule().strokeBorder(stale.isEmpty ? Ink.line : red.opacity(0.6), lineWidth: 1))
			}
			.buttonStyle(.plain).focusable(false).disabled(stale.isEmpty)
			.tip("Remove the \(stale.count) stale worktrees: merged, clean and their task done; git refuses a dirty or locked one")
			Icon(name: "arrow.clockwise", tip: "Read the worktrees again") { grove.load() }
			Icon(name: "xmark", tip: "Close, esc") { model.screen = "" }
		}
	}

	func strip(_ all: [Worktree]) -> some View {
		let chips: [(String, String, Int, Color)] = [("", "worktrees", all.count, Ink.fg), ("stale", "stale", all.filter(\.stale).count, Grove.tone("stale")), ("dirty", "dirty", all.filter { $0.dirty > 0 }.count, Grove.tone("dirty")),
			("merged", "merged", all.filter(\.merged).count, Grove.tone("merged")), ("task", "with an open task", all.filter { $0.task > 0 && $0.status != "done" }.count, Grove.tone("work"))]
		return HStack(spacing: 8) {
			ForEach(chips, id: \.1) { chip in
				let on = grove.filter == chip.0
				Hover { over in
					VStack(alignment: .leading, spacing: 0) {
						Text("\(chip.2)").font(.system(size: 20, weight: .bold)).monospacedDigit().foregroundStyle(chip.3)
						Text(chip.1).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1)
					}
					.padding(.horizontal, 10).padding(.vertical, 6)
					.frame(maxWidth: .infinity, alignment: .leading)
					.background(RoundedRectangle(cornerRadius: 9).fill(on ? chip.3.opacity(0.16) : over ? Ink.hover : Color.white.opacity(0.04)))
					.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? chip.3.opacity(0.7) : Ink.line, lineWidth: 1))
					.contentShape(Rectangle())
					.onTapGesture { grove.filter = on ? "" : chip.0 }
				}
			}
		}
	}

	func chips(_ tree: Worktree) -> some View {
		HStack(spacing: 4) {
			if tree.task > 0 {
				tag(work(tree), Board.tone(tree.status))
			}
			if tree.ahead > 0 || tree.behind > 0 {
				drift(tree)
			}
			if tree.dirty > 0 {
				tag("\(tree.dirty) dirty", Grove.tone("dirty"))
			}
			if ["stale", "prunable", "merged"].contains(tree.state) {
				tag(tree.state, Grove.tone(tree.state))
			}
		}
	}

	func trunk(_ tint: Color, _ last: Bool) -> some View {
		Canvas { context, size in
			let x: CGFloat = 5.5, mid = size.height / 2
			var line = Path()
			line.move(to: CGPoint(x: x, y: 0))
			line.addLine(to: CGPoint(x: x, y: last ? mid - 7 : size.height))
			context.stroke(line, with: .color(Color.white.opacity(0.2)), lineWidth: 1.5)
			var branch = Path()
			branch.move(to: CGPoint(x: x, y: mid - 7))
			branch.addQuadCurve(to: CGPoint(x: x + 10, y: mid), control: CGPoint(x: x, y: mid))
			branch.addLine(to: CGPoint(x: x + 14, y: mid))
			context.stroke(branch, with: .color(tint.opacity(0.8)), lineWidth: 1.5)
			let node = CGRect(x: x + 14, y: mid - 4.5, width: 9, height: 9)
			context.fill(Path(ellipseIn: node.insetBy(dx: -3, dy: -3)), with: .color(tint.opacity(0.2)))
			context.fill(Path(ellipseIn: node), with: .color(tint))
		}
		.frame(width: 30)
	}

	func branch(_ tree: Worktree) -> some View {
		Text(tree.branch.isEmpty ? "detached" : tree.branch).font(.system(size: 12, weight: .semibold, design: .monospaced)).lineLimit(1).truncationMode(.middle)
	}

	func row(_ tree: Worktree, _ last: Bool) -> some View {
		Hover { over in
			HStack(spacing: 4) {
				trunk(Grove.tone(tree.state), last)
				VStack(alignment: .leading, spacing: 3) {
					HStack(spacing: 6) {
						branch(tree)
						Spacer(minLength: 4)
						Text(tree.age).font(.system(size: 10.5)).foregroundStyle(Ink.dim)
					}
					if !tree.subject.isEmpty {
						Text(tree.subject).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.tail)
					}
					chips(tree)
				}
				.padding(.vertical, 5).padding(.trailing, 6)
				.frame(maxWidth: .infinity, alignment: .leading)
			}
			.background(RoundedRectangle(cornerRadius: 7).fill(over ? Ink.hover : Color.clear))
			.contentShape(Rectangle())
			.overlay(alignment: .topTrailing) {
				if over {
					actions(tree)
				}
			}
			.modifier(Lift(over: over))
		}
		.tip(tree.path)
		.transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
	}

	func card(_ repo: String, _ trees: [Worktree]) -> some View {
		let primary = trees.first?.primary ?? ""
		return VStack(alignment: .leading, spacing: 2) {
			HStack(spacing: 6) {
				Circle().strokeBorder(Ink.dim, lineWidth: 1.5).frame(width: 9, height: 9).padding(.leading, 1)
				Text((repo as NSString).lastPathComponent).font(.system(size: 13, weight: .semibold)).lineLimit(1).tip(repo)
				Text("\(trees.count)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim).padding(.horizontal, 5).background(Capsule().fill(Color.white.opacity(0.08)))
				Spacer(minLength: 4)
				Label(primary.isEmpty ? "detached" : primary, systemImage: "arrow.triangle.branch").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).tip("The branch of the primary checkout")
			}
			.padding(.bottom, 2)
			ForEach(Array(trees.enumerated()), id: \.element.id) { at, tree in
				row(tree, at == trees.count - 1)
			}
		}
		.padding(10)
		.background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.03)))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
	}

	func cards(_ shown: [Worktree]) -> some View {
		ScrollView {
			LazyVGrid(columns: [GridItem(.adaptive(minimum: 340, maximum: 560), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) {
				ForEach(Array(Set(shown.map(\.repo))).sorted(), id: \.self) { repo in
					card(repo, shown.filter { $0.repo == repo })
				}
			}
			.animation(.spring(response: 0.45, dampingFraction: 0.82), value: shown.map(\.id))
		}
		.scrollIndicators(.visible)
		.frame(maxHeight: .infinity)
	}

	func line(_ tree: Worktree) -> some View {
		Hover { over in
			Columns(weights: Grove.columns.map(\.2)) {
				Text((tree.repo as NSString).lastPathComponent).font(.system(size: 11.5)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
				HStack(spacing: 6) {
					Circle().fill(Grove.tone(tree.state)).frame(width: 7, height: 7)
					branch(tree)
				}
				Group {
					if tree.task > 0 { tag(work(tree), Board.tone(tree.status)) } else { Text("–").foregroundStyle(Ink.dim) }
				}
				tag(tree.state == "work" ? "in work" : tree.state, Grove.tone(tree.state))
				Group {
					if tree.ahead > 0 || tree.behind > 0 { drift(tree) } else { Text("–").foregroundStyle(Ink.dim) }
				}
				Text(tree.dirty > 0 ? "\(tree.dirty)" : "–").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(tree.dirty > 0 ? Grove.tone("dirty") : Ink.dim)
				Text(tree.age).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1)
			}
			.padding(.horizontal, 10).padding(.vertical, 6)
			.background(RoundedRectangle(cornerRadius: 7).fill(over ? Ink.hover : Color.clear))
			.contentShape(Rectangle())
			.overlay(alignment: .trailing) {
				if over {
					actions(tree)
				}
			}
			.modifier(Lift(over: over))
		}
		.tip(tree.subject.isEmpty ? tree.path : tree.subject)
		.transition(.opacity)
	}

	func list(_ shown: [Worktree]) -> some View {
		let sorted = grove.ordered(shown)
		return VStack(spacing: 0) {
			Columns(weights: Grove.columns.map(\.2)) {
				ForEach(Grove.columns, id: \.0) { column in
					Button {
						if grove.column == column.0 {
							grove.rising.toggle()
						} else {
							grove.column = column.0
							grove.rising = true
						}
					} label: {
						HStack(spacing: 3) {
							Text(column.1.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).lineLimit(1)
							if grove.column == column.0 {
								Image(systemName: grove.rising ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .bold))
							}
						}
						.foregroundStyle(grove.column == column.0 ? Ink.fg : Ink.dim)
						.contentShape(Rectangle())
					}
					.buttonStyle(.plain).focusable(false).tip("Sort by " + column.1.lowercased())
				}
			}
			.padding(.horizontal, 10).padding(.vertical, 6)
			Rectangle().fill(Ink.line).frame(height: 1)
			ScrollView {
				LazyVStack(spacing: 1) {
					ForEach(sorted) { line($0) }
				}
				.animation(.spring(response: 0.45, dampingFraction: 0.82), value: sorted.map(\.id))
			}
			.scrollIndicators(.visible)
			.frame(maxHeight: .infinity)
		}
		.background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.03)))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
	}

	func tile(_ tree: Worktree) -> some View {
		let tint = Grove.tone(tree.state)
		return Hover { over in
			VStack(alignment: .leading, spacing: 3) {
				HStack(spacing: 6) {
					branch(tree)
					Spacer(minLength: 4)
					Text(tree.age).font(.system(size: 10)).foregroundStyle(Ink.dim)
				}
				if !tree.subject.isEmpty {
					Text(tree.subject).font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(2)
				}
				HStack(spacing: 4) {
					Label((tree.repo as NSString).lastPathComponent, systemImage: "folder").font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
					Spacer(minLength: 2)
					chips(tree)
				}
			}
			.padding(8)
			.frame(maxWidth: .infinity, alignment: .leading)
			.background(RoundedRectangle(cornerRadius: 9).fill(over ? Ink.hover : Color.white.opacity(0.05)))
			.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(tint.opacity(over ? 0.8 : 0.35), lineWidth: 1))
			.contentShape(Rectangle())
			.overlay(alignment: .topTrailing) {
				if over {
					actions(tree)
				}
			}
			.modifier(Lift(over: over))
		}
		.matchedGeometryEffect(id: tree.id, in: places)
		.tip(tree.path)
		.transition(.opacity)
	}

	func lanes(_ shown: [Worktree]) -> some View {
		HStack(alignment: .top, spacing: 8) {
			ForEach(Grove.states, id: \.self) { state in
				let held = shown.filter { $0.state == state }
				VStack(alignment: .leading, spacing: 6) {
					HStack(spacing: 6) {
						Circle().fill(Grove.tone(state)).frame(width: 7, height: 7)
						Text(Grove.names[state] ?? state).font(.system(size: 11, weight: .semibold)).lineLimit(1)
						Text("\(held.count)").font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Ink.dim)
						Spacer(minLength: 2)
					}
					ScrollView {
						LazyVStack(spacing: 6) {
							ForEach(held) { tile($0) }
						}
					}
					.scrollIndicators(.never)
				}
				.padding(8)
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
				.background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.03)))
				.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
			}
		}
		.frame(maxHeight: .infinity)
		.animation(.spring(response: 0.45, dampingFraction: 0.82), value: shown.map { $0.id + $0.state })
	}

	func web(_ shown: [Worktree]) -> ([Galaxy.Spot], [(String, String)]) {
		var spots: [Galaxy.Spot] = []
		var links: [(String, String)] = []
		let repos = Dictionary(grouping: shown, by: \.repo).sorted { $0.key < $1.key }
		for (n, repo) in repos.enumerated() {
			let around = CGFloat(n) / CGFloat(repos.count) * .pi * 2
			let far: CGFloat = repos.count > 1 ? 3 + CGFloat(repos.count) * 0.55 : 0
			let home = SCNVector3(far * cos(around), 0, far * sin(around))
			let name = (repo.key as NSString).lastPathComponent
			spots.append(Galaxy.Spot(id: "r:" + repo.key, kind: "repo", title: name, detail: "\(repo.value.count) worktrees · primary " + (repo.value.first?.primary ?? ""), color: Sheet.tone(0xe06c75), size: 0.4, at: home, live: false, label: name, target: ""))
			for (m, tree) in repo.value.enumerated() {
				let turn = CGFloat(m) / CGFloat(repo.value.count) * .pi * 2
				let title = tree.branch.isEmpty ? "detached" : tree.branch
				spots.append(Galaxy.Spot(id: "w:" + tree.path, kind: "worktree", title: title, detail: [tree.state == "work" ? "in work" : tree.state, tree.subject, "+\(tree.ahead) −\(tree.behind)", tree.dirty > 0 ? "\(tree.dirty) dirty" : "", tree.age].filter { !$0.isEmpty }.joined(separator: " · "),
					color: Grove.hue(tree.state), size: 0.2, at: SCNVector3(home.x + 1.4 * cos(turn), 0.4, home.z + 1.4 * sin(turn)), live: false, label: title, target: tree.path))
				links.append(("w:" + tree.path, "r:" + repo.key))
				if tree.task > 0 {
					let key = "t:" + repo.key + "\t\(tree.task)"
					spots.append(Galaxy.Spot(id: key, kind: "task", title: work(tree), detail: "the task of " + title, color: Sheet.tone(Board.tones[tree.status] ?? 0x9aa0a8), size: 0.12, at: SCNVector3(home.x + 2.3 * cos(turn), -0.5, home.z + 2.3 * sin(turn)), live: false, label: "", target: ""))
					links.append((key, "w:" + tree.path))
				}
			}
		}
		return (spots, links)
	}

	func chart(_ shown: [Worktree]) -> some View {
		let laid = web(shown)
		let spot = laid.0.first { $0.id == spotted }
		let counted = Dictionary(grouping: shown, by: \.state).mapValues(\.count)
		let repos = Set(shown.map(\.repo)).count
		return ZStack(alignment: .topLeading) {
			Graph(spots: laid.0, links: laid.1, flashes: [:], hover: { spotted = $0 }, pick: { id in
				if id.hasPrefix("w:") {
					enter(String(id.dropFirst(2)))
				}
			}, read: { $0.detail }, home: ("worktrees\t\(repos)", SCNVector3(0, 0, 0), min(90, 8 + CGFloat(repos) * 1.5)))
			VStack(alignment: .leading, spacing: 0) {
				if let spot {
					HStack(spacing: 7) {
						Circle().fill(Color(nsColor: spot.color)).frame(width: 8, height: 8).shadow(color: Color(nsColor: spot.color), radius: 4)
						Text(spot.kind.uppercased()).font(.system(size: 9.5, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
						Text(spot.title).font(.system(size: 12, weight: .semibold)).lineLimit(2)
					}
					Text(spot.detail).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(3).padding(.leading, 15)
				}
				Spacer(minLength: 0)
				HStack(spacing: 12) {
					ForEach(Grove.states, id: \.self) { state in
						HStack(spacing: 5) {
							Circle().fill(Grove.tone(state)).frame(width: 6, height: 6).shadow(color: Grove.tone(state), radius: 3)
							Text("\(counted[state] ?? 0) " + (Grove.names[state] ?? state).lowercased()).monospacedDigit()
						}
					}
					Spacer(minLength: 8)
					Text("drag orbits, shift or right drag pans, scroll or pinch zooms, click a worktree opens its folder").foregroundStyle(Ink.dim.opacity(0.7))
				}
				.font(.system(size: 10.5)).foregroundStyle(Ink.dim)
			}
			.padding(10)
			.allowsHitTesting(false)
		}
		.clipShape(RoundedRectangle(cornerRadius: 10))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}

	var body: some View {
		let all = model.worktrees
		let shown = grove.shown(all)
		VStack(alignment: .leading, spacing: 8) {
			head(all)
			strip(all)
			if all.isEmpty {
				VStack(spacing: 6) {
					Image(systemName: "arrow.triangle.branch").font(.system(size: 26)).foregroundStyle(Ink.dim)
					Text("No linked worktrees in any project.").font(.system(size: 12)).foregroundStyle(Ink.dim)
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity)
			} else if shown.isEmpty {
				Text("Nothing matches.").font(.system(size: 12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, maxHeight: .infinity)
			} else {
				switch grove.view {
				case "list": list(shown)
				case "lanes": lanes(shown)
				case "graph": chart(shown)
				default: cards(shown)
				}
			}
		}
		.modifier(Screen(model: model))
	}
}

struct ProjectSection: View {
	@ObservedObject var model: Model

	static let about = ["memory": "the judge, drafts and recall of rulings", "index": "the code store, code graph and Grep context", "tasks": "the task board and its worktrees", "improve": "the daily improve pass",
		"scout": "the feed search the improve pass reads", "guard": "output compression and hints beyond the safety denies", "changelog": "the changelog section", "design": "the designer and the spec agents read"]

	func toggle(_ system: String) -> Binding<Bool> {
		Binding(get: { model.standing.on(system) }, set: { model.allow(system, $0) })
	}

	var body: some View {
		let standing = model.standing
		VStack(alignment: .leading, spacing: 6) {
			HStack(spacing: 7) {
				Image(systemName: "switch.2").font(.system(size: 12)).foregroundStyle(Ink.accent)
				Text("slycbar for " + (standing.root as NSString).lastPathComponent).font(.system(size: 13, weight: .semibold))
				Text(standing.state.isEmpty ? "waits on the choice, nothing runs until it is made" : standing.state == "on" ? "on" : "off, nothing runs here").font(.system(size: 11)).foregroundStyle(standing.state == "on" ? Ink.dim : Ink.accent)
				Spacer(minLength: 6)
				Pill(title: "Worktrees \(model.worktrees.count)", on: false) { model.openWorktrees() }
					.tip("Every linked worktree of every project, with its branch, task and what is stale")
				Toggle("slycbar here", isOn: Binding(get: { standing.state == "on" }, set: { model.allow("", $0) })).toggleStyle(.switch).controlSize(.small).font(.system(size: 11))
					.tip("Off stops every part for every session in this repo at once; on picks up where it was, nothing is deleted")
				Icon(name: "xmark", tip: "Close, esc") { model.screen = "" }
			}
			ScrollView {
				VStack(alignment: .leading, spacing: 4) {
					LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 8)], alignment: .leading, spacing: 6) {
						ForEach(Standing.systems, id: \.self) { system in
							HStack(spacing: 6) {
								Toggle(system, isOn: toggle(system)).toggleStyle(.switch).controlSize(.mini).font(.system(size: 12, weight: .medium)).disabled(standing.state != "on")
								Text(ProjectSection.about[system] ?? "").font(.system(size: 10.5)).foregroundStyle(Ink.dim).lineLimit(2)
							}
							.padding(6).frame(maxWidth: .infinity, alignment: .leading)
							.background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.04)))
						}
					}
					Text("LEFT OUT · \(standing.rules.count)").font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).padding(.top, 6)
					if standing.rules.isEmpty {
						Text("Nothing is left out. Every item's right click menu leaves it out of the parts it reaches.").font(.system(size: 11)).foregroundStyle(Ink.dim)
					}
					ForEach(standing.rules) { rule in
						HStack(spacing: 6) {
							Text(rule.kind).font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.accent).frame(width: 52, alignment: .leading)
							Text(rule.target).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
							Spacer(minLength: 4)
							Text(rule.systems.isEmpty ? "every part" : rule.systems.joined(separator: ", ")).font(.system(size: 10.5)).foregroundStyle(Ink.dim)
							Act(name: "trash", tip: "Include it again", danger: true) { model.unrule(rule.id) }
						}
						.padding(.horizontal, 6).padding(.vertical, 3)
						.background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.03)))
					}
				}
				.frame(maxWidth: .infinity, alignment: .leading)
			}
			.scrollIndicators(.visible)
			.frame(maxHeight: .infinity)
		}
		.modifier(Screen(model: model))
	}
}

final class Lectern: ObservableObject {
	@Published var path = ""
	@Published var busy = ""
	@Published var web: WKWebView?
	@Published var colors = ["#111111", "#ffffff", "#7c9cff", "#ff9f6b", "#f2f2f2", "#9a9ca3"]
	var ready = false
	var editing = false
	var run: (String) -> Void = { _ in }
}

struct Choice<Content: View>: View {
	let name: String
	let tip: String
	@ViewBuilder let content: () -> Content

	var body: some View {
		Menu(content: content) {
			Image(systemName: name).font(.system(size: 13.2)).foregroundStyle(Ink.dim).frame(width: 22.2, height: 20.2).contentShape(Rectangle())
		}
		.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tip(tip)
	}
}

struct CanvasBar: View {
	@ObservedObject var lectern: Lectern

	var body: some View {
		HStack(spacing: 6) {
			if !lectern.busy.isEmpty {
				ProgressView().controlSize(.small)
			}
			Choice(name: "square.on.circle", tip: "Pathfinder, groups, layers and artboards of the selection") {
				ForEach([("union", "Unite"), ("subtract", "Subtract the Others from the First"), ("intersect", "Intersect"), ("exclude", "Exclude Overlap")], id: \.0) { pair in
					Button(pair.1) { lectern.run("slides.board.boolean('" + pair.0 + "')") }
				}
				Divider()
				Button("Group, ⌘G") { lectern.run("slides.board.group()") }
				Button("Ungroup, ⇧⌘G") { lectern.run("slides.board.ungroup()") }
				Divider()
				ForEach([("front", "Bring to Front"), ("forward", "Bring Forward"), ("backward", "Send Backward"), ("back", "Send to Back")], id: \.0) { pair in
					Button(pair.1) { lectern.run("slides.board.layer('" + pair.0 + "')") }
				}
				Divider()
				Button("New Artboard") { lectern.run("slides.board.artboard()") }
			}
			Choice(name: "paintbrush", tip: "Fill and stroke of the selection from the design spec's colours") {
				ForEach(lectern.colors, id: \.self) { colour in
					Menu(colour) {
						Button("Fill") { lectern.run("slides.board.style({ fill: '" + colour + "' })") }
						Button("Stroke") { lectern.run("slides.board.style({ stroke: '" + colour + "' })") }
					}
				}
				Divider()
				Button("No Fill") { lectern.run("slides.board.style({ fill: '' })") }
				Button("No Stroke") { lectern.run("slides.board.style({ stroke: '' })") }
				Menu("Stroke Width") {
					ForEach(["1", "2", "4", "8", "16"], id: \.self) { width in Button(width) { lectern.run("slides.board.style({ weight: " + width + " })") } }
				}
				Menu("Text Size") {
					ForEach(["16", "24", "40", "64", "96"], id: \.self) { size in Button(size) { lectern.run("slides.board.style({ size: " + size + " })") } }
				}
			}
			Icon(name: "trash", tip: "Delete the selection, ⌫") { lectern.run("slides.board.remove()") }
		}
	}
}

struct Easel: View {
	@ObservedObject var lectern: Lectern

	var body: some View {
		Group {
			if let web = lectern.web {
				Web(view: web)
			} else {
				Color.clear
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(Ink.pane)
		.clipShape(RoundedRectangle(cornerRadius: 10))
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
	}
}

struct Palette: View {
	@ObservedObject var model: Model
	@FocusState private var focus: Bool

	var body: some View {
		VStack(spacing: 0) {
			if model.palette == "answer", let agent = model.asking {
				VStack(alignment: .leading, spacing: 6) {
					HStack(spacing: 8) {
						Circle().fill(agent.color).frame(width: 9, height: 9).shadow(color: agent.color, radius: 5)
						Text(agent.name).font(.system(size: 14, weight: .semibold))
						Text(agent.status).font(.system(size: 10, weight: .semibold)).foregroundStyle(agent.color).padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(agent.color.opacity(0.18)))
						Spacer(minLength: 0)
						Text(model.short(agent.dir)).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
					}
					ScrollView {
						Markdown(text: agent.last.isEmpty ? "No message read from this session." : agent.last)
					}
						.frame(maxHeight: 360)
					if !agent.questions.isEmpty {
						ScrollView(.horizontal) {
							HStack(spacing: 5) {
								Text("open").font(.system(size: 10)).foregroundStyle(Ink.dim)
								ForEach(agent.questions, id: \.self) { entry in
									let parts = entry.components(separatedBy: "\t")
									Button(action: { model.query += (model.query.isEmpty || model.query.hasSuffix(" ") ? "" : " ") + parts[0].lowercased() + " " }) {
										Text(parts[0]).font(.system(size: 11, weight: .bold)).foregroundStyle(Color.white).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(Ink.accent))
									}
									.buttonStyle(.plain).focusable(false).tip(parts.count > 1 ? parts[1] : "")
								}
							}
						}
						.scrollIndicators(.never)
					}
				}
				.padding(10)
				Rectangle().fill(Ink.line).frame(height: 1)
			}
			HStack(spacing: 8) {
				Image(systemName: model.palette == "answer" ? "arrowshape.turn.up.left" : model.palette == "comment" ? "text.bubble" : model.palette == "line" ? "number" : "magnifyingglass").font(.system(size: 13)).foregroundStyle(Ink.dim)
				if model.scope == "board" {
					HStack(spacing: 3) {
						Text("@board").font(.system(size: 11, weight: .semibold))
						Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
					}
					.foregroundStyle(Color.white).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(Ink.accent))
					.contentShape(Capsule())
					.onTapGesture {
						model.scope = ""
						model.search()
					}
					.tip("Scoped to the board; click searches everywhere")
				}
			TextField(model.palette == "line" ? "Go to line" : model.palette == "answer" ? "Answer the agent" : model.palette == "comment" ? (model.step >= 0 ? "Comment on this change, it goes with accept or reject" : "Comment to the agent on this spot") : model.palette == "recent" ? "Recent files" : model.scope == "board" ? "Search the tasks: number, title, kind, status, branch, session" : model.palette == "search" ? "Search actions, files and text" : "Go to file, or type / or ~ to browse", text: $model.query)
				.textFieldStyle(.plain).font(.system(size: 14)).padding(.vertical, 10)
				.focused($focus)
				.onSubmit { model.pick() }
				.onKeyPress(.downArrow) { model.at = min(model.at + 1, max(0, model.count - 1)); return .handled }
				.onKeyPress(.upArrow) { model.at = max(model.at - 1, 0); return .handled }
				.onKeyPress(.escape) { model.close(); return .handled }
				if model.busy && model.palette == "search" {
					ProgressView().controlSize(.small)
				}
				Text("esc").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.dim).padding(.horizontal, 6).padding(.vertical, 2).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Ink.line, lineWidth: 1))
					.onTapGesture { model.close() }
			}
			.padding(.horizontal, 12)
			if model.palette == "search", model.scope == "board" {
				Rectangle().fill(Ink.line).frame(height: 1)
				let shown = model.live.cards.filter(model.passes).count
				HStack(spacing: 6) {
					Text("DOMAIN").font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim)
					ForEach(Board.domains, id: \.0) { domain in
						let on = model.filter.contains(domain.0)
						Pill(title: domain.0, on: on) {
							if on { model.filter.remove(domain.0) } else { model.filter.insert(domain.0) }
						}
						.tip(on ? "Shown, click hides " + domain.0 : "Show only " + domain.0 + (model.filter.isEmpty ? "" : " beside the domains picked"))
					}
					if !model.filter.isEmpty {
						Act(name: "xmark.circle", tip: "Show every domain") { model.filter = [] }
					}
					Spacer(minLength: 6)
					Text("\(shown) of \(model.live.cards.count) tasks").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
				}
				.padding(.horizontal, 12).padding(.vertical, 7)
			}
			if model.palette == "search" && !model.hits.isEmpty {
				Rectangle().fill(Ink.line).frame(height: 1)
				ScrollView {
					VStack(alignment: .leading, spacing: 0) {
						ForEach(Array(model.hits.enumerated()), id: \.element.id) { at, hit in
							if at == 0 || model.hits[at - 1].section != hit.section {
								Text(hit.section.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 3)
							}
							HStack(spacing: 9) {
								Image(systemName: hit.icon).font(.system(size: 12)).foregroundStyle(at == model.at ? Color.white : Ink.dim).frame(width: 18)
								Text(hit.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
								Text(hit.detail).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
								Spacer(minLength: 6)
								if !hit.hint.isEmpty {
									Text(hit.hint).font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.dim).padding(.horizontal, 5).padding(.vertical, 1)
										.overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.line, lineWidth: 1))
								}
							}
							.padding(.horizontal, 10).padding(.vertical, 5)
							.background(RoundedRectangle(cornerRadius: 7).fill(at == model.at ? Ink.accent.opacity(0.55) : Color.clear).padding(.horizontal, 4))
							.contentShape(Rectangle())
							.onTapGesture {
								model.at = at
								model.pick()
							}
						}
					}
					.padding(.bottom, 6)
				}
				.scrollIndicators(.never)
				.frame(maxHeight: 420)
				Rectangle().fill(Ink.line).frame(height: 1)
				HStack(spacing: 12) {
					Text("↑↓ move")
					Text("↵ open")
					Text("esc close")
					Spacer(minLength: 0)
				}
				.font(.system(size: 10)).foregroundStyle(Ink.dim).padding(.horizontal, 12).padding(.vertical, 5)
			}
			if model.palette != "line" && model.palette != "search" && !model.results.isEmpty {
				Rectangle().fill(Ink.line).frame(height: 1)
				VStack(spacing: 0) {
					ForEach(Array(model.results.enumerated()), id: \.element) { at, entry in
						let parts = entry.components(separatedBy: "\t")
						let path = parts[0].hasSuffix("/") ? String(parts[0].dropLast()) : parts[0]
						HStack(spacing: 8) {
							Text((path as NSString).lastPathComponent + (parts[0].hasSuffix("/") ? "/" : parts.count > 1 ? ":" + parts[1] : "")).fontWeight(.semibold).fixedSize()
							Text(parts.count > 2 ? parts[2] : model.short((path as NSString).deletingLastPathComponent)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(parts.count > 2 ? .tail : .head)
							Spacer(minLength: 0)
						}
						.font(.system(size: 12))
						.padding(.horizontal, 10).padding(.vertical, 4)
						.background(at == model.at ? Ink.accent.opacity(0.5) : Color.clear)
						.contentShape(Rectangle())
						.onTapGesture {
							model.at = at
							model.pick()
						}
					}
				}
				.padding(.vertical, 4)
			}
		}
		.foregroundStyle(Ink.fg)
		.frame(width: 560)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
		.overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(model.palette == "answer" ? AnyShapeStyle(LinearGradient(colors: [Ink.accent, Ink.accent.opacity(0.15), Color(red: 0.34, green: 0.66, blue: 0.96).opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(Ink.line), lineWidth: 1))
		.shadow(color: .black.opacity(0.4), radius: 24, y: 8)
		.onAppear { focus = true }
	}
}

final class Handle: NSView {
	var across = true
	var moved: (CGPoint, Bool) -> Void = { _, _ in }

	override var mouseDownCanMoveWindow: Bool { false }

	override func resetCursorRects() {
		addCursorRect(bounds, cursor: across ? .resizeLeftRight : .resizeUpDown)
	}

	override func mouseDown(with event: NSEvent) {
		if event.clickCount == 2 {
			moved(.zero, true)
		}
	}

	override func mouseDragged(with event: NSEvent) {
		guard let window else { return }
		moved(CGPoint(x: event.locationInWindow.x, y: window.contentLayoutRect.height - event.locationInWindow.y + (window.frame.height - window.contentLayoutRect.height)), false)
	}
}

struct Grip: NSViewRepresentable {
	let across: Bool
	let moved: (CGPoint, Bool) -> Void

	func makeNSView(context: Context) -> Handle {
		let view = Handle()
		view.across = across
		view.moved = moved
		return view
	}

	func updateNSView(_ view: Handle, context: Context) {
		view.moved = moved
	}
}

struct Trail: View {
	@ObservedObject var model: Model

	var body: some View {
		ScrollViewReader { proxy in
			ScrollView(.horizontal) {
				HStack(spacing: 1) {
					ForEach(Array(model.trail().dropLast().enumerated()), id: \.element) { at, path in
						if at > 0 {
							Image(systemName: "chevron.right").font(.system(size: 6, weight: .semibold)).foregroundStyle(Ink.dim.opacity(0.6))
						}
						Hover { over in
							Text(path == "/" ? "/" : path == NSHomeDirectory() ? "~" : (path as NSString).lastPathComponent)
								.font(.system(size: 9.5 * model.scale))
								.foregroundStyle(over ? Ink.fg : Ink.dim)
								.padding(.horizontal, 3).padding(.vertical, 1)
								.background(Capsule().fill(over ? Ink.hover : Color.clear))
								.contentShape(Rectangle())
								.onTapGesture { model.climb(path) }
						}
						.tip("Go up to " + path)
						.id(path)
					}
				}
			}
			.scrollIndicators(.never)
			.onAppear { proxy.scrollTo(model.trail().dropLast().last, anchor: .trailing) }
			.onChange(of: model.root) { _, _ in proxy.scrollTo(model.trail().dropLast().last, anchor: .trailing) }
		}
	}
}

struct Mark: View {
	@ObservedObject var model: Model
	let path: String
	let on: Bool

	var body: some View {
		if let image = model.icon(path) {
			Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
				.frame(width: 18 * model.scale, height: 18 * model.scale).clipShape(RoundedRectangle(cornerRadius: 4)).opacity(on ? 1 : 0.7)
		} else {
			Image(systemName: on ? "folder.fill" : "folder").font(.system(size: 11 * model.scale)).foregroundStyle(on ? Ink.accent : Ink.dim).frame(width: 18 * model.scale)
		}
	}
}

struct Project: View {
	@ObservedObject var model: Model
	let path: String
	@State private var over = false

	var body: some View {
		let on = path == model.root
		HStack(spacing: 7) {
			Mark(model: model, path: path, on: on)
			VStack(alignment: .leading, spacing: 0) {
				Text(model.label(path)).font(.system(size: 12 * model.scale, weight: .semibold)).lineLimit(1)
				if on {
					Trail(model: model)
				} else {
					Text(model.short((path as NSString).deletingLastPathComponent)).font(.system(size: 9.5 * model.scale)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
				}
			}
			Spacer(minLength: 2)
			if on {
				More(model: model, path: path, dir: true, top: true)
			} else {
				Icon(name: "xmark", tip: "Close this project") { model.drop(path) }.opacity(over ? 1 : 0).allowsHitTesting(over)
			}
		}
		.padding(.horizontal, 6).padding(.vertical, 3)
		.background(RoundedRectangle(cornerRadius: 8).fill(on ? Ink.hover : over ? Color.white.opacity(0.05) : Color.clear))
		.contentShape(Rectangle())
		.onHover { over = $0 }
		.onTapGesture {
			if !on {
				model.ask(path)
			}
		}
		.tip(path)
		.contextMenu {
			Ops(model: model, path: path, dir: true, top: on)
		}
	}
}

struct Hover<Content: View>: View {
	@State private var over = false
	@ViewBuilder let content: (Bool) -> Content

	var body: some View {
		content(over).onHover { over = $0 }
	}
}

struct Shell: View {
	static let titles = ["changelog": "Changelog", "design": "Designer", "scout": "Inspiration", "project": "Project Settings", "worktrees": "Worktrees"]
	@ObservedObject var model: Model
	let web: WKWebView
	let sheet: NSScrollView
	let pad: NSView
	let twin: NSView

	var files: some View {
		VStack(alignment: .leading, spacing: 4) {
			HStack(spacing: 6) {
				Mark(model: model, path: model.root, on: true)
				VStack(alignment: .leading, spacing: 0) {
					Text(model.label(model.root)).font(.system(size: 12 * model.scale, weight: .semibold)).lineLimit(1).truncationMode(.tail).tip(model.root)
						.contextMenu { Ops(model: model, path: model.root, dir: true, top: true) }
					if model.standing.state != "on", !model.standing.root.isEmpty {
						Text(model.standing.state.isEmpty ? "waits on the slycbar choice" : "slycbar off").font(.system(size: 9.5 * model.scale, weight: .semibold)).foregroundStyle(Color(red: 0.92, green: 0.74, blue: 0.33))
							.onTapGesture { model.openProject() }.tip("Open the slycbar settings of this project")
					}
					Trail(model: model)
				}
				Spacer(minLength: 0)
				More(model: model, path: model.root, dir: true, top: true)
			}
			.padding(.trailing, 6)
			ScrollView {
				LazyVStack(spacing: 1) {
					ForEach(model.nodes()) { Row(model: model, node: $0) }
				}
				.background(Thin())
			}
			.scrollIndicators(.visible)
		}
		.padding(EdgeInsets(top: 6, leading: 6, bottom: 0, trailing: 0))
	}

	func projects(_ paths: ArraySlice<String>) -> some View {
		VStack(spacing: 0) {
			ForEach(paths, id: \.self) { path in
				Project(model: model, path: path)
					.background(RoundedRectangle(cornerRadius: 10).fill(Ink.pane))
					.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
					.padding(.bottom, 4)
			}
		}
	}

	var review: some View {
		let shown: [Waiting] = model.waiting.contains { $0.id == model.plan } || model.plan.isEmpty ? model.waiting : [Waiting(id: model.plan, title: model.heading, pending: model.aimed - model.decided, agent: "", repo: (model.folder as NSString).lastPathComponent)] + model.waiting
		return LazyVStack(alignment: .leading, spacing: 4, pinnedViews: [.sectionHeaders]) {
			Section {
			ForEach(shown) { set in
				let current: Bool = set.id == model.plan
				let open: Bool = current && !model.folded
				VStack(alignment: .leading, spacing: 0) {
					HStack(alignment: .firstTextBaseline, spacing: 5) {
						Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 8 * model.scale, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 10)
						VStack(alignment: .leading, spacing: 1) {
							Text(set.title).font(.system(size: 12 * model.scale, weight: current ? .semibold : .regular)).foregroundStyle(current ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.tail)
							Text([set.repo, set.agent].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 10 * model.scale)).foregroundStyle(Ink.dim).lineLimit(1)
							if current {
								let accepted = model.questions.isEmpty ? model.steps.filter { $0.status == "accepted" }.count : model.questions.filter { $0.status == "answered" }.count
								let rejected = model.questions.isEmpty ? model.steps.filter { $0.status == "rejected" }.count : model.questions.filter { $0.status == "skipped" }.count
								let total = model.questions.isEmpty ? model.steps.count : model.questions.count
								let notes = model.steps.reduce(0) { $0 + $1.notes.count } + model.remarks.count
								HStack(spacing: 6) {
									Text(model.phase + (model.round > 1 ? " \(model.round)" : ""))
									if model.questions.isEmpty {
										Counts(added: model.steps.reduce(0) { $0 + $1.added }, removed: model.steps.reduce(0) { $0 + $1.removed })
									}
									Text("\(accepted)").foregroundStyle(Color(red: 0.42, green: 0.78, blue: 0.56))
									Text("\(rejected)").foregroundStyle(Color(red: 1, green: 0.49, blue: 0.43))
									Text("\(total - accepted - rejected) pending")
									if notes > 0 {
										Label("\(notes)", systemImage: "text.bubble").labelStyle(.titleAndIcon).foregroundStyle(Ink.accent)
									}
								}
								.font(.system(size: 10 * model.scale)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
								.tip(model.questions.isEmpty ? "\(model.steps.count) changes in \(Set(model.steps.map { $0.path }).count) files, \(accepted) accepted, \(rejected) rejected, \(notes) comments" : "\(total) questions, \(accepted) answered, \(rejected) skipped")
							}
						}
						Spacer(minLength: 2)
						Text("\(set.pending)").font(.system(size: 10 * model.scale, weight: .semibold)).monospacedDigit().foregroundStyle(set.pending > 0 ? Board.asked : Ink.dim)
							.padding(.horizontal, 5).background(Capsule().fill(Board.asked.opacity(set.pending > 0 ? 0.16 : 0)))
					}
					.padding(.horizontal, 4).padding(.vertical, 3)
					.contentShape(Rectangle())
					.onTapGesture {
						if current {
							model.folded.toggle()
						} else {
							model.folded = false
							model.reopen(set.id)
						}
					}
					.tip(set.title + ", \(set.pending) to decide" + (current ? "; click folds it" : "; click opens it"))
					.contextMenu {
						Button("Re-review…") { model.rereview(set.id) }
						Divider()
						Button("Decline All") { model.judgeAll(set.id, "rejected") }
						Button("Approve All") { model.judgeAll(set.id, "accepted") }
					}
					if open {
						detail
					}
				}
				.background(RoundedRectangle(cornerRadius: 6).fill(current ? Ink.hover : Color.clear))
				.overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(open ? Ink.line : Color.clear, lineWidth: 1))
			}
			} header: {
				HStack(spacing: 4) {
					Image(systemName: "checklist").font(.system(size: 10 * model.scale)).foregroundStyle(Ink.accent)
					Text("REVIEWS").font(.system(size: 10 * model.scale)).tracking(0.6).foregroundStyle(Ink.dim)
					Text("\(shown.count)").font(.system(size: 10 * model.scale)).monospacedDigit().foregroundStyle(Ink.dim)
					Spacer(minLength: 0)
				}
				.padding(.horizontal, 4).padding(.top, 6).padding(.bottom, 2)
				.background(.ultraThinMaterial)
			}
		}
		.padding(.horizontal, 6).padding(.bottom, 6)
	}

	var detail: some View {
		VStack(alignment: .leading, spacing: 4) {
			if !model.remarks.isEmpty {
				Label("\(model.remarks.count) on the plan", systemImage: model.remarks.contains { $0.question } ? "questionmark.bubble" : "text.bubble").labelStyle(.titleAndIcon)
					.font(.system(size: 11 * model.scale)).foregroundStyle(Ink.accent).padding(.horizontal, 4)
					.tip(model.remarks.map { ($0.question ? "? " : "") + $0.text }.joined(separator: "\n"))
			}
			ForEach(model.unanswered) { asked in
				HStack(spacing: 5) {
					Image(systemName: asked.mark).font(.system(size: 10 * model.scale)).foregroundStyle(asked.tint)
					Text(asked.label).monospacedDigit().foregroundStyle(Ink.dim)
					Text(asked.title).foregroundStyle(asked.id == model.question ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.tail)
					Spacer(minLength: 2)
					Text(model.origin(asked)).font(.system(size: 10 * model.scale)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
				}
				.font(.system(size: 12 * model.scale))
				.padding(.horizontal, 4).padding(.vertical, 2)
				.background(RoundedRectangle(cornerRadius: 6).fill(asked.id == model.question ? Ink.hover : Color.clear))
				.contentShape(Rectangle())
				.onTapGesture { model.visit(asked.id) }
				.tip(asked.text)
			}
			ForEach(Array(model.steps.enumerated()), id: \.element.id) { at, step in
				HStack(spacing: 5) {
					Image(systemName: step.mark).font(.system(size: 10 * model.scale)).foregroundStyle(step.tint)
					Text("\(at + 1)").monospacedDigit().foregroundStyle(Ink.dim)
					Text(step.title).foregroundStyle(at == model.step ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.tail)
					Spacer(minLength: 2)
					if !step.notes.isEmpty {
						Label("\(step.notes.count)", systemImage: step.notes.contains { $0.question } ? "questionmark.bubble" : "text.bubble").labelStyle(.titleAndIcon).font(.system(size: 10 * model.scale)).foregroundStyle(Ink.accent)
					}
					Counts(added: step.added, removed: step.removed)
				}
				.font(.system(size: 12 * model.scale))
				.padding(.horizontal, 4).padding(.vertical, 2)
				.background(RoundedRectangle(cornerRadius: 6).fill(at == model.step ? Ink.hover : Color.clear))
				.contentShape(Rectangle())
				.onTapGesture { model.visit(at) }
				.tip(model.short(step.path) + (step.why.isEmpty ? "" : " · " + step.why))
				.contextMenu {
					Button("Copy Path") { copy(step.path) }
					Button("Copy Proposed Path") { copy(step.proposed) }
				}
			}
		}
		.padding(6)
	}

	var agents: some View {
		LazyVStack(alignment: .leading, spacing: 4, pinnedViews: [.sectionHeaders]) {
			Section {
				VStack(alignment: .leading, spacing: 1) {
					ForEach(model.agents) { agent in
						HStack(spacing: 6) {
							Circle().fill(agent.color).frame(width: 7, height: 7)
							Text(agent.name).fontWeight(.semibold).lineLimit(1)
							Text(agent.status).foregroundStyle(Ink.dim)
							Spacer(minLength: 0)
							Act(name: "checklist", tip: "Review what " + agent.name + " wrote, in the order it wrote it") { model.audit(agent) }
						}
						.font(.system(size: 12 * model.scale))
						.padding(.horizontal, 4).padding(.top, 4)
						.contentShape(Rectangle())
						.onTapGesture {
							model.asking = agent
							model.palette = "answer"
							model.query = ""
						}
						.tip(agent.status == "busy" || agent.status == "idle" ? agent.dir : agent.name + " is waiting, click to answer")
						.contextMenu { Gate(model: model, kind: "agent", target: agent.sid, title: "this session") }
						ForEach(agent.files, id: \.self) { path in
							HStack(spacing: 5) {
								Text((path as NSString).lastPathComponent).foregroundStyle(path == model.file ? Ink.fg : Ink.dim).lineLimit(1).truncationMode(.middle)
								Spacer(minLength: 2)
								if let count = model.counts[path] {
									Counts(added: count.0, removed: count.1)
								}
								Badge(text: agent.acts[path] ?? "open", color: agent.color, scale: model.scale)
							}
								.font(.system(size: 12 * model.scale))
								.padding(.leading, 17).padding(.vertical, 2)
								.frame(maxWidth: .infinity, alignment: .leading)
								.background(RoundedRectangle(cornerRadius: 6).fill(path == model.file ? Ink.hover : Color.clear))
								.contentShape(Rectangle())
								.onTapGesture { model.review(path, agent.acts[path] == "reads" ? agent.name : "") }
								.tip(model.hint(agent, path))
								.onHover { model.status = $0 ? model.hint(agent, path) : "" }
								.contextMenu { Button("Copy Path") { copy(path) } }
						}
					}
				}
			} header: {
				HStack(spacing: 0) {
					Text("AGENTS").font(.system(size: 10 * model.scale)).tracking(0.6).foregroundStyle(Ink.dim).padding(.horizontal, 4)
					Spacer(minLength: 0)
					Icon(name: "square.grid.3x1.below.line.grid.1x2", on: model.boardOpen, size: 12 * model.scale, tip: "Board: the tasks and the live work of every agent, esc closes") {
						model.board()
					}
					.padding(.trailing, -5)
				}
				.padding(.top, 6).padding(.bottom, 2)
				.background(.ultraThinMaterial)
			}
		}
		.padding(.horizontal, 6).padding(.bottom, 6)
	}

	func panes(_ coding: Bool, _ wide: CGFloat) -> some View {
		let both: Bool = coding && model.preview && model.mode == "both"
		let twinned: Bool = coding && model.twinned
		let across: CGFloat = max(wide - 6, 1)
		let left: CGFloat? = twinned && !both ? across * CGFloat(model.splits["split.sides"] ?? 0.5) : nil
		let middle: CGFloat? = both && !twinned ? across * CGFloat(model.splits["split.preview"] ?? 0.5) : nil
		return HStack(spacing: both && twinned ? 6 : 0) {
			Native(view: twin).frame(width: left).frame(maxWidth: twinned ? .infinity : 0, maxHeight: .infinity)
				.clipShape(RoundedRectangle(cornerRadius: 10))
				.opacity(coding && model.twinned ? 1 : 0)
			if twinned, !both {
				Splitter(model: model, key: "split.sides", total: across)
			}
			Native(view: pad).frame(width: middle).frame(maxWidth: coding && !(model.preview && model.mode == "preview") ? .infinity : 0, maxHeight: .infinity)
				.clipShape(RoundedRectangle(cornerRadius: 10))
				.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(model.pane == "code" ? Ink.accent.opacity(0.25) : Ink.line, lineWidth: 1).opacity(both ? 1 : 0))
				.opacity(coding && !(model.preview && model.mode == "preview") ? 1 : 0)
				.overlay(alignment: .bottomTrailing) {
					if coding, !(model.preview && model.mode == "preview") {
						Zoomer(pulse: model.pulse, model: model)
					}
				}
			if both, !twinned {
				Splitter(model: model, key: "split.preview", total: across)
			}
			Stage(sight: model.sight, web: web, shown: model.seen && (!coding || (model.preview && model.mode != "code")) && !model.boardOpen && !model.kitOpen && !model.memoryOpen && !model.sheeted).frame(maxWidth: !coding || (model.preview && model.mode != "code") ? .infinity : 0, maxHeight: .infinity)
				.clipShape(RoundedRectangle(cornerRadius: 10))
				.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(model.pane == "preview" ? Ink.accent.opacity(0.25) : Ink.line, lineWidth: 1).opacity(both ? 1 : 0))
				.opacity(!coding || (model.preview && model.mode != "code") ? 1 : 0)
				.overlay(alignment: .bottomTrailing) {
					if !coding || (model.preview && model.mode != "code") {
						Enlarger(sight: model.sight, model: model)
					}
				}
		}
		.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1).opacity(coding && model.preview && model.mode == "both" ? 0 : 1))
		.shadow(color: .black.opacity(0.4), radius: 9, y: 2)
	}

	var body: some View {
		let coding = !model.file.isEmpty && model.media.isEmpty
		let easel = coding && model.screen.isEmpty && model.mode == "canvas" && !model.canvas.isEmpty && !model.boardOpen && !model.kitOpen && !model.memoryOpen
		let framed = !model.screen.isEmpty || easel
		return 		VStack(spacing: 0) {
			HStack(spacing: 6) {
				Spacer().frame(width: 70)
				Icon(name: "sidebar.left", tip: "Files, ⌘1") { withAnimation(.easeOut(duration: 0.2)) { model.side.toggle() } }
				Icon(name: "chevron.left", tip: "Back, ⌘[") { model.back() }.disabled(!model.earlier).opacity(model.earlier ? 1 : 0.3)
				Icon(name: "chevron.right", tip: "Forward, ⌘]") { model.forward() }.disabled(!model.later).opacity(model.later ? 1 : 0.3)
				Text(!model.screen.isEmpty ? Shell.titles[model.screen] ?? "" : model.file.isEmpty ? "Slyed" : (model.file as NSString).lastPathComponent).font(.system(size: 13, weight: .semibold))
				if model.screen.isEmpty, model.dirty.contains(model.file) {
					Circle().fill(Ink.dim).frame(width: 6, height: 6)
				}
				if model.screen.isEmpty, !model.file.isEmpty {
					Text(model.short(model.file)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
						.textSelection(.enabled)
						.tip("Click to copy the path")
						.onTapGesture {
							copy(model.file)
							model.status = "path copied"
						}
						.contextMenu {
							Button("Copy Path") { copy(model.file) }
							Button("Copy Relative Path") { copy(model.relative(model.file)) }
							Button("Copy File Name") { copy((model.file as NSString).lastPathComponent) }
							Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: model.file)]) }
						}
				}
				Spacer(minLength: 8)
				if let agent = model.agents.first(where: { $0.files.contains(model.file) }) {
					HStack(spacing: 4) {
						Circle().fill(agent.color).frame(width: 7, height: 7)
						Text(agent.name + " " + agent.status).font(.system(size: 11)).foregroundStyle(Ink.dim)
					}
					.tip("An agent touched this file recently")
				}
				if model.preview || !model.canvas.isEmpty, model.screen.isEmpty, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
					Toggles {
						Icon(name: "chevron.left.forwardslash.chevron.right", on: model.mode == "code", tip: "Code") { model.show("code") }
						Icon(name: "rectangle.split.2x1", on: model.mode == "both", tip: "Code and preview") { model.show("both") }
						Icon(name: "eye", on: model.mode == "preview", tip: "Preview") { model.show("preview") }
						if !model.canvas.isEmpty {
							Icon(name: "scribble.variable", on: model.mode == "canvas", tip: "Drawing: the artboards, pen, shapes and layers") { model.show("canvas") }
						}
					}
				}
				if easel {
					CanvasBar(lectern: model.lectern)
				}
				if !model.screen.isEmpty {
					Icon(name: "xmark", tip: "Close " + (Shell.titles[model.screen] ?? "") + ", esc or ⌘W") { model.screen = "" }
				}
				if !model.comparing.isEmpty {
					Text(model.comparing + (model.region.isEmpty ? "" : " · " + model.region)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
					Icon(name: "chevron.up", tip: "Previous changed region") { model.walk(false) }
					Icon(name: "chevron.down", tip: "Next changed region") { model.walk(true) }
					Icon(name: "xmark", tip: "Close the comparison") { model.leave() }
				}
				if !model.proposal.isEmpty {
					Text("Claude Code proposes a change to " + model.proposal).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
					Pill(title: "accept", on: true) { model.decide(true) }
					Pill(title: "reject", on: false) { model.decide(false) }
				}
					if model.reviewing, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
						Toggles {
							Icon(name: "rectangle", on: model.view == "single", tip: "Single view, each change in one column") { model.look("single") }
							Icon(name: "rectangle.split.2x1", on: model.view == "sides", tip: "Side by side, the current lines left and the proposed right") { model.look("sides") }
						}
					}
				if !model.repo.isEmpty {
					Icon(name: "questionmark.bubble", on: model.questioning, tip: "Questions: every open question of this repository, to go through one by one") { model.openQuestions() }
				}
				if !model.plan.isEmpty {
					Icon(name: "checklist", tip: "Review, ⇧⌘R") { model.resume() }
				}
				if model.boardOpen {
					let chat = !model.hidden.contains("chat")
					Icon(name: "magnifyingglass", on: !model.needle.isEmpty || !model.filter.isEmpty, tip: "Search the board: the tasks by number, title, kind, status, branch and session, filtered by domain") { model.seek() }
					Queue(model: model, live: model.live)
					Icon(name: chat ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right", on: chat, tip: chat ? "Hide the agents below the lanes" : "Show the agents below the lanes") { model.chat() }
				}
				if !model.agents.isEmpty || model.boardOpen {
					Icon(name: "square.grid.3x1.below.line.grid.1x2", on: model.boardOpen, tip: "Board: the tasks and the live work of every agent, esc closes") { model.board() }
				}
				if model.tracked, !model.boardOpen, !model.kitOpen, !model.memoryOpen, model.diff || model.sides || model.counts[model.file] != nil || model.dirty.contains(model.file) {
					Toggles {
						Icon(name: "plus.forwardslash.minus", on: model.diff, tip: "Inline diff against " + model.base + ", ⇧⌘D", action: model.flip)
						Icon(name: "arrow.left.arrow.right", on: model.sides, tip: "Side by side with " + model.base, action: model.flipSides)
					}
				}
				if !model.top.isEmpty {
					Icon(name: "arrow.triangle.branch", on: model.gitOpen, tip: "Git: stage, commit, branches, merge, cherry-pick, stash, ⌘9") { model.openGit() }
				}
				if !model.waiting.isEmpty {
					Menu {
						ForEach(model.waiting) { review in
							Button(review.agent + ": " + review.title + " (\(review.pending) to decide)") { model.reopen(review.id) }
						}
					} label: {
						Label("\(model.waiting.count)", systemImage: "checklist").labelStyle(.titleAndIcon).font(.system(size: 11, weight: .semibold)).foregroundStyle(Board.asked)
					}
					.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
					.tip("Reviews a running session waits on; pick one to open it")
				}
				Icon(name: "shippingbox", on: model.kitOpen, tip: "Project: its tasks, agents, skills and memory") { model.openKit() }
				Icon(name: "brain", on: model.memoryOpen, tip: "Memory: browse, search, sort, align and clean every record by repo and session, ⌘8" + (model.drafted > 0 ? "; \(model.drafted) drafts of this repo wait for accept or reject" : "")) { model.openMemory() }
					.overlay(alignment: .topTrailing) { Tally(count: model.drafted) }
				Icon(name: "list.bullet.rectangle", on: model.screen == "changelog", tip: "Changelog: the done tasks of the range since the newest version tag, drafted, reviewed line by line and written in the repo's own format, ⌘6") { model.openChangelog() }
					.overlay(alignment: .topTrailing) { Tally(count: model.unseen["changelog"] ?? 0) }
				Icon(name: "paintpalette", on: model.screen == "design", tip: "Designer: inspiration boards, the app's screenshots and their findings, concepts compared and the spec agents read, ⌘7") { model.openDesign() }
					.overlay(alignment: .topTrailing) { Tally(count: model.unseen["design"] ?? 0) }
				Icon(name: "binoculars", on: model.screen == "scout", tip: "Inspiration: the top posts of the AI subreddits and the rising GitHub repos, searchable, with their growth, ⌘5") { model.openScout() }
					.overlay(alignment: .topTrailing) { Tally(count: model.unseen["scout"] ?? 0) }
				Icon(name: "switch.2", on: model.screen == "project", tint: model.standing.state.isEmpty && !model.standing.root.isEmpty ? Color(red: 0.92, green: 0.74, blue: 0.33) : Ink.accent, tip: model.standing.state.isEmpty ? "slycbar waits on the choice for this project: pick the parts to turn on, ⌘4" : "slycbar for this project: every part with its switch and what is left out, ⌘4") { model.openProject() }
					.overlay(alignment: .topTrailing) { Tally(count: model.unseen["project"] ?? 0) }
				Icon(name: "arrow.triangle.branch", on: model.screen == "worktrees", tip: "Worktrees: every linked worktree of every project with its branch, task, drift from the primary checkout and what is stale, ⌘3") { model.openWorktrees() }
			}
			.padding(.trailing, 8)
			.frame(height: 26)
			HStack(spacing: 0) {
				if model.side, !(model.boardOpen && model.graph && model.whole && !model.hidden.contains("chat")) {
					VStack(spacing: 0) {
						let open = (model.roots.contains(model.root) ? model.roots : model.roots + [model.root]).split(separator: model.root, omittingEmptySubsequences: false)
						ForEach(Array(open.enumerated()), id: \.offset) { index, group in
							if index > 0 {
								files.frame(minHeight: 120, maxHeight: .infinity)
									.background(RoundedRectangle(cornerRadius: 10).fill(Ink.pane))
									.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(LinearGradient(colors: [Color.white.opacity(0.3), Color.white.opacity(0.05), Color.white.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
									.padding(.bottom, 4)
							}
							if !group.isEmpty {
								ViewThatFits(in: .vertical) {
									projects(group)
									ScrollView { projects(group).background(Thin()) }.scrollIndicators(.visible)
								}
							}
						}
						if !model.plan.isEmpty || !model.waiting.isEmpty {
							ScrollView {
								review.fixedSize(horizontal: false, vertical: true).background(Thin())
							}
							.scrollIndicators(.visible)
							.frame(maxHeight: 300)
							.fixedSize(horizontal: false, vertical: true)
							.background(RoundedRectangle(cornerRadius: 9).fill(Ink.accent.opacity(0.1)))
							.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Ink.accent.opacity(0.45), lineWidth: 1))
							.padding(.bottom, 4)
						}
						if !model.agents.isEmpty, !model.hidden.contains("agents") {
							Color.clear.frame(height: 4)
								.contentShape(Rectangle())
								.onHover { $0 ? NSCursor.resizeUpDown.push() : NSCursor.pop() }
								.gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { drag in
									model.high = max(40, (model.high > 0 ? model.high : model.grown) - drag.translation.height + model.dragged)
									model.dragged = drag.translation.height
									UserDefaults.standard.set(model.high, forKey: "high")
								}.onEnded { _ in model.dragged = 0 })
								.onTapGesture(count: 2) {
									model.high = 0
									UserDefaults.standard.set(0, forKey: "high")
								}
								.tip("Drag to resize, double click to fit the agents")
							ScrollView {
								agents.fixedSize(horizontal: false, vertical: true)
									.background(GeometryReader { box in
										Color.clear.onAppear { model.fit(box.size.height) }.onChange(of: box.size.height) { _, tall in model.fit(tall) }
									})
									.background(Thin())
							}
							.scrollIndicators(.visible)
							.frame(minHeight: min(model.fitted, 60), maxHeight: model.high > 0 ? min(model.high, model.fitted) : model.fitted)
							.layoutPriority(1)
							.background(RoundedRectangle(cornerRadius: 9).fill(Color(red: 0.282, green: 0.463, blue: 0.839).opacity(0.1)))
							.overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color(red: 0.45, green: 0.6, blue: 0.9).opacity(0.3), lineWidth: 1))
							.onHover {
								model.resting = !$0
								if !$0 {
									model.fitted = model.grown
								}
							}
						}
						if !model.meters.isEmpty, !model.hidden.contains("meters") {
							Color.clear.frame(height: 4)
							Meters(meters: model.meters, account: model.account, scale: model.scale)
								.fixedSize(horizontal: false, vertical: true)
								.layoutPriority(2)
						}
					}
					.frame(width: model.width)
					.padding(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 0))
					.onHover { model.over = $0 }
					.transition(.move(edge: .leading).combined(with: .opacity))
					Grip(across: true) { at, _ in
						model.width = min(900, max(140, at.x - 9))
						UserDefaults.standard.set(model.width, forKey: "width")
					}
					.frame(width: 7)
				}
				VStack(spacing: 0) {
					VStack(spacing: 6) {
						ZStack {
							GeometryReader { area in panes(coding, area.size.width) }
							.opacity(model.boardOpen || model.kitOpen || model.memoryOpen || model.sheeted || model.questioning || framed ? 0 : 1).allowsHitTesting(!model.boardOpen && !model.kitOpen && !model.memoryOpen && !model.sheeted && !model.questioning && !framed)
							if !model.boardOpen, !model.kitOpen, !model.memoryOpen, model.sheeted {
								Zoomer(pulse: model.pulse, model: model).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
							}
							if model.sheeted, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
								Native(view: sheet).frame(maxWidth: .infinity, maxHeight: .infinity)
									.clipShape(RoundedRectangle(cornerRadius: 10))
									.overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.line, lineWidth: 1))
							}
							if model.questioning, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
								QuestionsPanel(model: model).transition(.opacity)
							}
							if !model.screen.isEmpty, !model.boardOpen, !model.kitOpen, !model.memoryOpen, !model.questioning {
								switch model.screen {
								case "changelog": ChangelogSection(model: model, chronicle: model.chronicle)
								case "design": DesignSection(model: model, studio: model.studio)
								case "scout": ScoutSection(model: model, lookout: model.lookout)
								case "worktrees": WorktreeSection(model: model, grove: model.grove)
								default: ProjectSection(model: model)
								}
							}
							if easel, !model.sheeted, !model.questioning {
								Easel(lectern: model.lectern)
							}
							if model.boardOpen {
								Board(model: model, live: model.live).transition(.opacity)
							}
							if model.kitOpen {
								KitPanel(model: model).transition(.opacity)
							}
							if model.memoryOpen {
								MemoryPanel(model: model, recall: model.recall).transition(.opacity)
							}
							if !model.inspected.isEmpty, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
								FunctionGraph(model: model, path: model.inspected).transition(.opacity)
							}
						}
						if model.reviewing || model.sheeted || model.noting || model.questioning, !model.boardOpen, !model.kitOpen, !model.memoryOpen {
							Feedback(model: model)
						}
					}
					.padding(EdgeInsets(top: 2, leading: model.side ? 0 : 6, bottom: 2, trailing: 6))
					HStack(spacing: 10) {
						if model.boardOpen {
							let chat = !model.hidden.contains("chat")
							Toggles {
								Icon(name: "rectangle.split.3x1", on: chat && !model.graph && !model.drawing, size: 11, tip: "Agents: the live work of every session below the lanes") { model.lower(false) }
								Icon(name: "circle.hexagongrid", on: chat && model.graph, size: 11, tip: "Graph: sessions, agents, tasks, commits and the files they changed, in 3D and live") { model.lower(true) }
								Icon(name: "point.3.connected.trianglepath.dotted", on: chat && model.drawing, size: 11, tip: "Drawing: the folders, files, symbols, dependencies, plans and records of the repo, drawn from slybar graph") { model.lower(false, true) }
							}
						}
						if !model.status.isEmpty {
							Label(model.status, systemImage: "info.circle").labelStyle(.titleAndIcon).font(.system(size: 11, weight: .medium)).lineLimit(1)
								.foregroundStyle(Ink.fg).padding(.horizontal, 8).padding(.vertical, 2)
								.background(Capsule().fill(Ink.accent.opacity(0.35)))
								.overlay(Capsule().strokeBorder(Ink.accent.opacity(0.6), lineWidth: 1))
								.transition(.opacity)
						}
						if let count = model.counts[model.file] {
							Counts(added: count.0, removed: count.1).tip("Lines added and removed against HEAD")
						}
						if !model.hidden.contains("stats") {
							Readout(pulse: model.pulse, cursor: false)
						}
						Spacer(minLength: 8)
						if model.claude {
							Text("Claude Code").tip("A Claude Code session is connected to this editor through /ide")
						}
						Text(model.server)
						Readout(pulse: model.pulse, cursor: true)
						Icon(name: "wand.and.stars", tip: "Format the file", action: model.format)
						Hover { over in
							Button(action: model.impact) {
								Text("☢").font(.system(size: 17)).foregroundStyle(over ? Ink.fg : Ink.dim).contentShape(Rectangle())
							}
							.buttonStyle(.plain).focusable(false)
						}
						.tip("What your total token usage costs the planet in energy and water")
						Hover { over in
							Button(action: model.warp) {
								Text("WARP").font(.custom("Impact", size: 11)).tracking(1.5).foregroundStyle(over ? Ink.fg : Ink.dim).contentShape(Rectangle())
							}
							.buttonStyle(.plain).focusable(false)
						}
						.tip("Warp through the git history of what is open, by who did what")
						.opacity(model.hidden.contains("warp") ? 0 : 1).allowsHitTesting(!model.hidden.contains("warp")).frame(maxWidth: model.hidden.contains("warp") ? 0 : nil)
					}
					.font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
					.padding(.leading, 12).padding(.trailing, 6).frame(height: 22).padding(.bottom, 5)
				}
			}
		}
		.foregroundStyle(Ink.fg)
		.background(alignment: .leading) {
			if model.side {
				Ink.accent.opacity(0.14).frame(width: model.width + 9)
			}
		}
		.background(Color(red: 0.031, green: 0.039, blue: 0.071).opacity(0.34))
		.overlay(alignment: .top) {
			ZStack(alignment: .top) {
			if model.talk != nil {
				ZStack {
					Color.black.opacity(0.4).contentShape(Rectangle()).onTapGesture { model.talk = nil }
					Talking(model: model).movable().padding(24).transition(.scale(scale: 0.95).combined(with: .opacity))
				}
			}
			if model.requesting {
				ZStack {
					Color.black.opacity(0.4).contentShape(Rectangle()).onTapGesture { model.requesting = false }
					Request(model: model, live: model.live).movable().padding(24).transition(.scale(scale: 0.95).combined(with: .opacity))
				}
			}
			if model.setOpen {
				ZStack(alignment: .top) {
					Color.black.opacity(0.25).contentShape(Rectangle()).onTapGesture { model.setOpen = false }
					Tuning(model: model).movable().padding(.top, 60).transition(.scale(scale: 0.95, anchor: .top).combined(with: .opacity))
				}
			}
			if model.gitOpen {
				ZStack(alignment: .top) {
					Color.black.opacity(0.25).contentShape(Rectangle()).onTapGesture { model.gitOpen = false }
					GitPanel(model: model).movable().padding(.top, 60).transition(.scale(scale: 0.95, anchor: .top).combined(with: .opacity))
				}
			}
			if !model.palette.isEmpty {
				ZStack(alignment: .top) {
					Color.black.opacity(0.2).contentShape(Rectangle()).onTapGesture { model.close() }
					Palette(model: model).movable().padding(.top, 70).transition(.scale(scale: 0.92, anchor: .top).combined(with: .opacity).combined(with: .offset(y: -14)))
				}
			}
			}
			.animation(.spring(response: 0.32, dampingFraction: 0.78), value: model.palette.isEmpty)
		}
		.overlay { Bubble() }
		.ignoresSafeArea()
		.preferredColorScheme(.dark)
	}
}

final class Files: NSObject, WKURLSchemeHandler {
	func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
		guard let url = task.request.url, url.host == "file", let handle = FileHandle(forReadingAtPath: url.path) else {
			task.didFailWithError(URLError(.fileDoesNotExist))
			return
		}
		defer { handle.closeFile() }
		let size = handle.seekToEndOfFile()
		let type = UTType(filenameExtension: (url.path as NSString).pathExtension)?.preferredMIMEType ?? "application/octet-stream"
		var from: UInt64 = 0
		var to = size == 0 ? 0 : size - 1
		var status = 200
		var fields = ["Content-Type": type, "Accept-Ranges": "bytes"]
		if let range = task.request.value(forHTTPHeaderField: "Range"), range.hasPrefix("bytes="), size > 0 {
			let parts = range.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
			from = min(UInt64(parts.first ?? "") ?? 0, size - 1)
			to = min(parts.count > 1 ? UInt64(parts[1]) ?? size - 1 : size - 1, min(size - 1, from + 4194303))
			status = 206
			fields["Content-Range"] = "bytes \(from)-\(to)/\(size)"
		}
		handle.seek(toFileOffset: from)
		let data = size == 0 ? Data() : handle.readData(ofLength: Int(to - from + 1))
		fields["Content-Length"] = String(data.count)
		task.didReceive(HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: fields)!)
		task.didReceive(data)
		task.didFinish()
	}

	func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

struct Proposal {
	let tab: String
	let path: String
	let contents: String
	let client: ObjectIdentifier
	let answer: ([[String: Any]]?) -> Void
}

final class Ide {
	var authToken = ""
	var listener: NWListener?
	var port = 0
	var lock = ""
	var clients: [ObjectIdentifier: NWConnection] = [:]
	var workspaceFolders: () -> [String] = { [] }
	var call: (String, [String: Any], ObjectIdentifier, @escaping ([[String: Any]]?) -> Void) -> Void = { _, _, _, answer in answer(nil) }
	var connected: () -> Void = {}
	var closed: (ObjectIdentifier) -> Void = { _ in }
	let tools: [[String: Any]] = [
		Ide.tool("openDiff", "Open a diff of proposed file contents and wait until it is accepted or rejected", ["old_file_path", "new_file_path", "new_file_contents", "tab_name"], ["old_file_path", "new_file_path", "new_file_contents", "tab_name"]),
		Ide.tool("close_tab", "Close the diff opened under a tab name", ["tab_name"], ["tab_name"]),
		Ide.tool("closeAllDiffTabs", "Close every diff this client opened", [], []),
		Ide.tool("getDiagnostics", "Language server diagnostics for one file uri, or for every file the editor has diagnostics on", ["uri"], []),
	]

	static func tool(_ name: String, _ description: String, _ properties: [String], _ required: [String]) -> [String: Any] {
		["name": name, "description": description, "inputSchema": ["type": "object", "properties": Dictionary(uniqueKeysWithValues: properties.map { ($0, ["type": "string"]) }), "required": required] as [String: Any]]
	}

	func start() {
		var bytes = [UInt8](repeating: 0, count: 32)
		guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return }
		let authToken = bytes.map { String(format: "%02x", $0) }.joined()
		self.authToken = authToken
		let options = NWProtocolWebSocket.Options()
		options.autoReplyPing = true
		options.setClientRequestHandler(.main) { subprotocols, headers in
			let allowed = headers.contains { $0.name.lowercased() == "x-claude-code-ide-authorization" && $0.value == authToken }
			return NWProtocolWebSocket.Response(status: allowed ? .accept : .reject, subprotocol: allowed && subprotocols.contains("mcp") ? "mcp" : nil)
		}
		let parameters = NWParameters.tcp
		parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
		parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
		guard let listener = try? NWListener(using: parameters) else { return }
		listener.newConnectionHandler = { [weak self] in self?.accept($0) }
		listener.stateUpdateHandler = { [weak self] state in
			guard let self, case .ready = state, let port = listener.port?.rawValue else { return }
			self.port = Int(port)
			self.write()
		}
		listener.start(queue: .main)
		self.listener = listener
	}

	func write() {
		guard port > 0 else { return }
		let dir = (ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude") + "/ide"
		try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		lock = dir + "/\(port).lock"
		let body: [String: Any] = ["pid": Int(ProcessInfo.processInfo.processIdentifier), "workspaceFolders": workspaceFolders(), "ideName": "Slyed", "transport": "ws", "runningInWindows": false, "authToken": authToken]
		guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
		try? FileManager.default.removeItem(atPath: lock + ".next")
		guard FileManager.default.createFile(atPath: lock + ".next", contents: data, attributes: [.posixPermissions: 0o600]) else { return }
		rename(lock + ".next", lock)
	}

	func stop() {
		listener?.cancel()
		clients.values.forEach { $0.cancel() }
		if !lock.isEmpty {
			try? FileManager.default.removeItem(atPath: lock)
		}
	}

	func accept(_ connection: NWConnection) {
		let id = ObjectIdentifier(connection)
		clients[id] = connection
		connection.stateUpdateHandler = { [weak self] state in
			switch state {
			case .failed, .cancelled:
				guard let self, self.clients.removeValue(forKey: id) != nil else { return }
				self.closed(id)
			default:
				break
			}
		}
		connection.start(queue: .main)
		read(connection)
	}

	func read(_ connection: NWConnection) {
		connection.receiveMessage { [weak self] data, context, _, error in
			let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
			guard let self, error == nil, let meta, meta.opcode != .close else {
				connection.cancel()
				return
			}
			if let data, let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
				self.take(message, connection)
			}
			self.read(connection)
		}
	}

	func send(_ message: [String: Any], _ connection: NWConnection) {
		var body = message
		body["jsonrpc"] = "2.0"
		guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
		let context = NWConnection.ContentContext(identifier: "text", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
		connection.send(content: data, contentContext: context, isComplete: true, completion: .idempotent)
	}

	func notify(_ method: String, _ params: [String: Any]) {
		clients.values.forEach { send(["method": method, "params": params], $0) }
	}

	func take(_ message: [String: Any], _ connection: NWConnection) {
		guard let method = message["method"] as? String else { return }
		let params = message["params"] as? [String: Any] ?? [:]
		guard let id = message["id"] else {
			if method == "ide_connected" {
				connected()
			}
			return
		}
		switch method {
		case "initialize":
			let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
			send(["id": id, "result": ["protocolVersion": params["protocolVersion"] as? String ?? "2025-03-26", "capabilities": ["tools": [:] as [String: Any]], "serverInfo": ["name": "Slyed", "version": version]] as [String: Any]], connection)
		case "ping":
			send(["id": id, "result": [:] as [String: Any]], connection)
		case "tools/list":
			send(["id": id, "result": ["tools": tools]], connection)
		case "tools/call":
			call(params["name"] as? String ?? "", params["arguments"] as? [String: Any] ?? [:], ObjectIdentifier(connection)) { [weak self] content in
				if let content {
					self?.send(["id": id, "result": ["content": content]], connection)
				} else {
					self?.send(["id": id, "error": ["code": -32602, "message": "Unknown tool"] as [String: Any]], connection)
				}
			}
		default:
			send(["id": id, "error": ["code": -32601, "message": "Method not found"] as [String: Any]], connection)
		}
	}
}

final class Host: NSObject, NSApplicationDelegate, NSWindowDelegate, WKScriptMessageHandlerWithReply {
	let model = Model()
	let servers = Servers()
	let index = Index()
	let sheet = Sheet()
	let editor = Pad.make()
	var pad: Pad { editor.1 }
	var original: String?
	var sections: [Sheet.Section] = []
	var spread = ""
	var cuts: [Hunk] = []
	var kept: Set<String> = []
	var marking = 0
	var tally: [String] = []
	var zooms: [String: Double] = [:]
	var reloading: DispatchWorkItem?
	let mirror = Pad.make()
	var twin: Pad { mirror.1 }
	var mirrored = ""
	var fogged = false
	var chords: [String: (NSEvent.ModifierFlags, UInt16)] = [:]
	var staged = false
	let scroller = NSScrollView()
	let bar = tray.Host(script: Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? "", dir: (cache as NSString).deletingLastPathComponent + "/tray", show: CommandLine.arguments.contains("show"))
	var quiet = false
	var ending = false
	var seeking = false
	var tuned = Date.distantFuture
	var win: NSWindow!
	var heed: NSKeyValueObservation?
	var web: WKWebView!
	var ready = false
	var first: [String] = []
	var drafts: [String: String] = [:]
	var top = ""
	var past: [String] = [] {
		didSet { model.earlier = !past.isEmpty }
	}
	var ahead: [String] = [] {
		didSet { model.later = !ahead.isEmpty }
	}
	var rolled = 0.0
	var picked: [String: Any] = [:]
	var parsed: [Int: (String, Agent)] = [:]
	var scans: [String: Scan] = [:]
	var located: [String: String] = [:]
	var planned: [String: (Date, String, Waiting?)] = [:]
	var heard: (String, Int, [String]) = ("", 0, [])
	var resumed = false
	var streaming = false
	var streamed: [String: (Int, Feed)] = [:]
	var worktrees: [String: String] = [:]
	var listed = Date.distantPast
	let reader = DispatchQueue(label: "no.slytech.slyed.stream", qos: .utility)
	var carded: [String: (Date, Card)] = [:]
	var primaries: [String: String] = [:]
	var traced = Date.distantPast
	var swiped = 0.0
	var fired = false
	var pending: Int?
	var pendingEnd: Int?
	var reading = ""
	let ide = Ide()
	let quit = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
	var proposals: [Proposal] = []
	var before = ""
	var held = false
	var displayed = false
	var diagnostics: [String: [[String: Any]]] = [:]
	var spotted = ""
	var folders: AnyCancellable?
	var closing: AnyCancellable?
	var easing: AnyCancellable?
	var heeding: NSObjectProtocol?
	var body: [String: Any] = [:]
	var stamped = Date.distantPast
	var firstPlan = ""
	var searched = 0
	var firstPair: (String, String)?
	var drawn = false
	var cutRound = 0
	var repos: [String: String] = [:]
	var loading = 0
	var writing = 0
	let writer = DispatchQueue(label: "no.slytech.slyed.plan", qos: .utility)
	var bands: [(String, [Int])] = []
	var order: [Int] = []
	var deferred: (String, () -> Void)?

	func stamp(_ path: String) -> Date {
		(try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
	}

	func load(plan path: String) {
		guard let data = FileManager.default.contents(atPath: path), let read = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
			model.status = "the plan at " + model.short(path) + " is not readable json"
			return
		}
		if let asked = read["questions"] as? [[String: Any]] {
			let again = model.plan == path
			let held = model.question
			if !again {
				leave()
			}
			if !again || asked.count > model.questions.count, model.set["sounds"] as? Bool != false {
				Pling.play("question")
			}
			body = read
			stamped = stamp(path)
			model.questions = asked.enumerated().map { at, row in
				Question(id: at, label: row["label"] as? String ?? "", task: row["task"] as? String ?? "", kind: row["kind"] as? String ?? "", domain: row["domain"] as? String ?? "", title: row["title"] as? String ?? "", text: row["text"] as? String ?? "", status: row["status"] as? String ?? "pending", answer: row["answer"] as? String ?? "", why: row["why"] as? String ?? "", shape: row["shape"] as? String ?? "text", choices: row["choices"] as? [String] ?? [])
			}
			model.plan = path
			model.heading = read["title"] as? String ?? (path as NSString).lastPathComponent
			model.phase = read["state"] as? String ?? "open"
			model.round = read["round"] as? Int ?? 1
			model.folder = read["dir"] as? String ?? ""
			model.side = true
			model.boardOpen = false
			model.kitOpen = false
			model.memoryOpen = false
			turn(again && held >= 0 && held < model.questions.count ? held : model.questions.firstIndex { $0.status == "pending" } ?? 0)
			return
		}
		model.questions = []
		model.question = -1
		let fresh = model.plan != path
		let kept = fresh ? [] : model.steps
		let held = fresh ? -1 : model.hunk
		body = read
		stamped = stamp(path)
		let parse = { (c: [String: Any], n: Int) -> Note in
			let line = c["line"] as? Int ?? 0
			return Note(id: n, side: c["side"] as? String ?? (line > 0 ? "proposed" : "change"), line: line, end: c["end"] as? Int ?? line, text: c["text"] as? String ?? "",
				question: c["question"] as? Bool ?? false, answer: c["answer"] as? String ?? "", change: (c["change"] as? Int ?? 0) - 1, sent: c["sent"] as? Bool ?? false, status: c["status"] as? String ?? "")
		}
		let steps = (read["changes"] as? [[String: Any]] ?? []).enumerated().map { at, change -> Step in
			let notes = (change["comments"] as? [[String: Any]] ?? []).enumerated().map { parse($1, $0) }
			let target = change["path"] as? String ?? ""
			var step = Step(id: at, title: change["title"] as? String ?? (target as NSString).lastPathComponent, why: change["why"] as? String ?? "", path: target,
				proposed: change["proposed"] as? String ?? "", base: change["base"] as? String ?? "", status: change["status"] as? String ?? "pending", notes: notes)
			step.diff = change["diff"] as? [String] ?? []
			if at < kept.count, kept[at].path == step.path, kept[at].proposed == step.proposed {
				step.added = kept[at].added
				step.removed = kept[at].removed
			}
			return step
		}
		model.plan = path
		model.heading = read["title"] as? String ?? (path as NSString).lastPathComponent
		model.steps = steps
		model.remarks = (read["comments"] as? [[String: Any]] ?? []).enumerated().map { n, c in
			let note = parse(c, n)
			return Note(id: n, side: "plan", line: 0, end: 0, text: note.text, question: note.question, answer: note.answer, change: note.change, sent: note.sent)
		}
		model.phase = read["state"] as? String ?? "open"
		model.round = read["round"] as? Int ?? 1
		model.folder = read["dir"] as? String ?? ""
		model.side = true
		model.view = read["view"] as? String == "single" ? "single" : "sides"
		let focus = Set(read["focus"] as? [String] ?? [])
		let groups = (read["groups"] as? [[String: Any]] ?? []).map { (title: $0["title"] as? String ?? "", hunks: $0["hunks"] as? [String] ?? [], collapsed: $0["collapsed"] as? Bool ?? false) }
		let shown = Set(groups.filter { !$0.collapsed }.flatMap { $0.hunks })
		let same = kept.count == steps.count && zip(kept, steps).allSatisfy { $0.path == $1.path && $0.proposed == $1.proposed && $0.base == $1.base && $0.diff == $1.diff }
		let cut = fresh || !same || model.hunks.isEmpty || model.round != cutRound ? [] : model.hunks
		cutRound = model.round
		if fresh {
			model.step = -1
			model.hunk = -1
			model.hunks = []
		}
		DispatchQueue.global().async {
			var found = cut.isEmpty ? self.split(steps) : cut
			var steps = steps
			var verdicts: [Int: [String: Note]] = [:]
			for (at, step) in steps.enumerated() {
				for note in step.notes where !note.status.isEmpty {
					verdicts[at, default: [:]]["\(note.side) \(note.line) \(note.end)"] = note
				}
			}
			let whys = steps.map { step in step.why.split(separator: "\n").compactMap { $0.trimmingCharacters(in: .whitespaces).firstMatch(of: #/^\d+[.)]\s+(.*)$/#).map { String($0.1) } } }
			var used: [Int: Set<Int>] = [:]
			var added = Array(repeating: 0, count: steps.count)
			var removed = Array(repeating: 0, count: steps.count)
			for at in found.indices {
				var hunk = found[at]
				let note = verdicts[hunk.change]?["\(hunk.side) \(hunk.line) \(hunk.end)"]
				hunk.status = note?.status ?? "pending"
				hunk.text = note?.text ?? ""
				hunk.sent = note?.sent ?? false
				if let note {
					used[hunk.change, default: []].insert(note.id)
				}
				hunk.why = whys[hunk.change].isEmpty ? steps[hunk.change].why : hunk.part <= whys[hunk.change].count ? whys[hunk.change][hunk.part - 1] : ""
				hunk.on = (focus.isEmpty && groups.isEmpty) || focus.contains(hunk.label) || shown.contains(hunk.label)
				added[hunk.change] += hunk.added
				removed[hunk.change] += hunk.removed
				found[at] = hunk
			}
			let missed = !(focus.isEmpty && groups.isEmpty) && !found.contains { $0.on }
			if missed {
				for at in found.indices {
					found[at].on = true
				}
			}
			for at in steps.indices {
				steps[at].notes.removeAll { used[at]?.contains($0.id) == true }
				steps[at].added = added[at]
				steps[at].removed = removed[at]
			}
			var bands: [(String, [Int])] = []
			if !groups.isEmpty {
				let ids = Dictionary(found.map { ($0.label, $0.id) }) { first, _ in first }
				var taken: Set<Int> = []
				for group in groups {
					bands.append((group.title, group.hunks.compactMap { ids[$0] }.filter { taken.insert($0).inserted }))
				}
				let rest = found.indices.filter { !taken.contains($0) }
				if !rest.isEmpty {
					bands.append(("Everything else", rest))
				}
			}
			if cut.isEmpty {
				let lines = found.compactMap { hunk -> String? in
					let row: [String: Any] = ["hunk": hunk.label, "change": hunk.change + 1, "path": steps[hunk.change].path, "side": hunk.side, "line": hunk.line, "end": hunk.end, "added": hunk.added, "removed": hunk.removed]
					return (try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) }
				}
				try? (lines.joined(separator: "\n") + "\n").write(toFile: (path as NSString).deletingLastPathComponent + "/hunks.jsonl", atomically: true, encoding: .utf8)
			}
			DispatchQueue.main.async {
				guard self.model.plan == path, self.model.steps.count == steps.count else { return }
				self.model.steps = steps
				self.model.hunks = found
				self.bands = bands
				let parts = Dictionary(grouping: found, by: \.change)
				self.spread = ""
				self.sections = bands.isEmpty
					? steps.enumerated().map { n, step in Sheet.Section(title: (step.path as NSString).lastPathComponent, detail: self.model.short(step.path) + (step.title == (step.path as NSString).lastPathComponent ? "" : "  " + step.title), added: step.added, removed: step.removed, ids: (parts[n] ?? []).map(\.id)) }
					: bands.map { band in Sheet.Section(title: band.0, detail: "\(band.1.count) " + (band.1.count == 1 ? "change" : "changes"), added: band.1.reduce(0) { $0 + found[$1].added }, removed: band.1.reduce(0) { $0 + found[$1].removed }, ids: band.1) }
				self.order = bands.isEmpty ? Array(found.indices) : bands.flatMap { $0.1 }
				self.drawn = false
				let then = self.deferred?.0 == path ? self.deferred?.1 : nil
				self.deferred = nil
				guard !found.isEmpty else {
					self.model.status = "the plan changes nothing against the files on disk"
					return
				}
				if missed {
					self.model.status = "the focus names no hunk of this plan, every hunk is shown"
				}
				if let then {
					then()
					return
				}
				let start = self.order.first { found[$0].on && found[$0].status == "pending" } ?? self.order.first { found[$0].on } ?? 0
				if fresh {
					self.seek(start, record: false)
				} else if held >= 0 {
					self.seek(held < found.count && found[held].on ? held : start, record: false)
				}
			}
		}
	}

	func pairs(_ rows: [[String: Any]]) -> Int {
		var count = 0
		var minus = 0
		var plus = 0
		for row in rows {
			let mark = row["t"] as? String
			if mark == " " {
				count += max(minus, plus) + 1
				minus = 0
				plus = 0
			} else if mark == "-" {
				minus += 1
			} else {
				plus += 1
			}
		}
		return count + max(minus, plus)
	}

	func split(_ steps: [Step]) -> [Hunk] {
		let fm = FileManager.default
		var found: [Hunk] = []
		for (change, step) in steps.enumerated() {
			let left = !step.base.isEmpty ? step.base : fm.fileExists(atPath: step.path) ? step.path : "/dev/null"
			let out = String(decoding: call("/usr/bin/git", ["diff", "--no-index", "--no-color", "-U3"] + self.flags(step.diff) + ["--", left, step.proposed]).out, as: UTF8.self)
			var old = 0
			var new = 0
			var rows: [[String: Any]] = []
			var part = 0
			let close = {
				var runs: [(Int, Int)] = []
				for (at, row) in rows.enumerated() where row["t"] as? String != " " {
					if let last = runs.last, last.1 == at - 1 {
						runs[runs.count - 1].1 = at
					} else {
						runs.append((at, at))
					}
				}
				for (n, run) in runs.enumerated() {
					let before = n == 0 ? 0 : runs[n - 1].1 + 1 + min(3, run.0 - runs[n - 1].1 - 1)
					let after = n == runs.count - 1 ? rows.count - 1 : run.1 + min(3, runs[n + 1].0 - run.1 - 1)
					let own = Array(rows[run.0...run.1])
					let plus = own.filter { $0["t"] as? String == "+" }.compactMap { $0["b"] as? Int }
					let minus = own.filter { $0["t"] as? String == "-" }.compactMap { $0["a"] as? Int }
					let lines = plus.isEmpty ? minus : plus
					part += 1
					var hunk = Hunk(id: found.count, change: change, part: part, side: plus.isEmpty ? "base" : "proposed", line: lines.first ?? 1, end: lines.last ?? 1, rows: Array(rows[before...after]))
					hunk.added = plus.count
					hunk.removed = minus.count
					hunk.pairs = self.pairs(hunk.rows)
					found.append(hunk)
				}
				rows = []
			}
			for line in out.split(separator: "\n", omittingEmptySubsequences: false) {
				if line.hasPrefix("@@") {
					close()
					let parts = line.split(separator: " ")
					guard parts.count > 2 else { continue }
					old = Int(parts[1].dropFirst().split(separator: ",").first ?? "") ?? 0
					new = Int(parts[2].dropFirst().split(separator: ",").first ?? "") ?? 0
					continue
				}
				guard old + new > 0 || !rows.isEmpty, let mark = line.first, mark == " " || mark == "+" || mark == "-" else { continue }
				let text = String(line.dropFirst())
				if mark == " " {
					rows.append(["t": " ", "a": old, "b": new, "s": text])
					old += 1
					new += 1
				} else if mark == "+" {
					rows.append(["t": "+", "a": 0, "b": new, "s": text])
					new += 1
				} else {
					rows.append(["t": "-", "a": old, "b": 0, "s": text])
					old += 1
				}
			}
			close()
		}
		return found
	}

	func flags(_ asked: [String]) -> [String] {
		let ways = ["myers", "minimal", "patience", "histogram"]
		let loose = ["ignore-all-space", "ignore-space-change", "ignore-space-at-eol", "ignore-blank-lines", "ignore-cr-at-eol"]
		return ["--diff-algorithm=" + (asked.first { ways.contains($0) } ?? "histogram")] + asked.filter { loose.contains($0) }.map { "--" + $0 }
	}

	func repo(_ dir: String) -> String {
		if let known = repos[dir] {
			return known
		}
		let found = git(dir, ["rev-parse", "--show-toplevel"])
		let top = found.code == 0 ? String(decoding: found.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : ""
		repos[dir] = top
		return top
	}

	func anchor(_ path: String, top: Bool = false) {
		var dir = (path as NSString).deletingLastPathComponent
		while dir.count > 1, !FileManager.default.fileExists(atPath: dir) {
			dir = (dir as NSString).deletingLastPathComponent
		}
		model.stepping = true
		let repo = top ? self.repo(dir) : ""
		if !repo.isEmpty {
			model.adopt(repo)
		} else if let held = model.roots.filter({ path.hasPrefix($0 + "/") }).max(by: { $0.count < $1.count }) {
			model.root = held
		} else {
			let project = self.repo(dir)
			model.adopt(project.isEmpty ? dir : project)
		}
		model.stepping = false
		var at = dir
		while at.count > model.root.count {
			model.open.insert(at)
			at = (at as NSString).deletingLastPathComponent
		}
	}

	func here(_ root: String) -> String {
		root + "\t" + (model.reviewing ? "\t\(model.hunk)" : model.file)
	}

	func record(_ place: String) {
		guard place != "\t", place != past.last else { return }
		past.append(place)
		ahead = []
	}

	func go(_ place: String) {
		let parts = place.components(separatedBy: "\t")
		if !parts[0].isEmpty, parts[0] != model.root {
			model.stepping = true
			if model.roots.contains(parts[0]) {
				model.root = parts[0]
			} else {
				model.roots = model.roots.map { $0 == model.root ? parts[0] : $0 }
				model.adopt(parts[0])
			}
			model.stepping = false
		}
		if parts.count > 2, let at = Int(parts[2]), at < model.hunks.count {
			seek(at, record: false)
		} else if parts.count > 1, !parts[1].isEmpty, parts[1] != model.file || model.step >= 0 || !model.comparing.isEmpty {
			show(parts[1], record: false)
		} else {
			refresh()
		}
	}

	func seek(_ at: Int, record: Bool = true) {
		guard at >= 0, at < model.hunks.count else { return }
		guard model.proposal.isEmpty else {
			model.status = "answer the open Claude Code proposal first"
			return
		}
		let step = model.steps[model.hunks[at].change]
		model.boardOpen = false
		model.kitOpen = false
		model.memoryOpen = false
		let draw = {
			if record, at != self.model.hunk {
				self.record(self.here(self.model.root))
			}
			self.loading += 1
			self.displayed = false
			self.model.file = step.path
			self.model.tracked = false
			self.model.diff = false
			self.model.sides = false
			self.model.preview = false
			self.model.comparing = ""
			self.model.region = ""
			self.win.title = self.model.hunks[at].label + " " + step.title
			let turned = !self.drawn || self.model.step != self.model.hunks[at].change
			if turned {
				self.anchor(step.path, top: true)
			}
			self.model.hunk = at
			self.model.step = self.model.hunks[at].change
			self.model.pulse.draft = self.model.hunks[at].text
			self.drawn = true
			if self.spread != self.model.plan {
				self.fill(self.model.hunks, self.model.steps.map(\.path), self.sections, self.model.view)
				self.sheet.editable = true
				self.inline()
				self.spread = self.model.plan
			}
			self.model.sheeted = true
			self.sheet.focus(at)
			if turned {
				self.refresh()
			}
		}
		stash()
		draw()
	}

	func openQuestions() {
		let repo = model.repo
		guard !repo.isEmpty else {
			model.status = "no repository is open, its board holds the questions"
			return
		}
		let cli = NSHomeDirectory() + "/.local/bin/slybar"
		DispatchQueue.global().async {
			let ran = call(cli, ["tasks", "questions"], dir: repo)
			let said = String(decoding: ran.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			DispatchQueue.main.async {
				if ran.code != 0 {
					self.model.status = said.isEmpty ? "slybar tasks questions failed on " + (repo as NSString).lastPathComponent : said
				}
			}
		}
	}

	func turn(_ at: Int) {
		guard at >= 0, at < model.questions.count else { return }
		model.question = at
		model.pulse.draft = model.questions[at].answer
		model.sheeted = false
		win.title = model.questions[at].label + " " + model.questions[at].title
	}

	func rule(_ at: Int, _ status: String) {
		guard at >= 0, at < model.questions.count else { return }
		guard model.questions[at].status != "answered" else {
			model.status = model.questions[at].label + " is answered and written to task " + model.questions[at].task
			return
		}
		let text = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		let asked = model.questions[at]
		let next = {
			self.persist()
			guard let more = self.model.questions.indices.first(where: { $0 > at && self.model.questions[$0].status == "pending" }) ?? self.model.questions.indices.first(where: { self.model.questions[$0].status == "pending" }) else {
				self.finish()
				return
			}
			self.turn(more)
		}
		if status == "skipped" {
			model.questions[at].status = model.questions[at].status == "skipped" ? "pending" : "skipped"
			if model.questions[at].status == "pending" {
				persist()
				return
			}
			next()
			return
		}
		guard !text.isEmpty else {
			model.status = "write the answer to " + asked.label + " first"
			return
		}
		let cli = NSHomeDirectory() + "/.local/bin/slybar"
		let folder = model.folder
		DispatchQueue.global().async {
			let ran = call(cli, ["tasks", "answer", asked.task, asked.label, text], dir: folder)
			let said = String(decoding: ran.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			DispatchQueue.main.async {
				guard ran.code == 0, self.model.questions.indices.contains(at), self.model.questions[at].label == asked.label else {
					self.model.status = said.isEmpty ? "slybar tasks answer failed for " + asked.label : said
					return
				}
				self.model.questions[at].status = "answered"
				self.model.questions[at].answer = text
				self.model.status = said
				next()
			}
		}
	}

	func judge(_ at: Int, _ status: String) {
		if model.questioning {
			rule(at, status == "accepted" ? "answered" : "skipped")
			return
		}
		guard at >= 0, at < model.hunks.count else { return }
		let text = at == model.hunk ? model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines) : model.hunks[at].text
		model.hunks[at].status = model.hunks[at].status == status && model.hunks[at].text == text ? "pending" : status
		model.hunks[at].text = text
		model.hunks[at].sent = false
		let change = model.hunks[at].change
		let marks = model.hunks.filter { $0.change == change }.map { $0.status }
		model.steps[change].status = marks.contains("rejected") ? "rejected" : marks.allSatisfy { $0 == "accepted" } ? "accepted" : "pending"
		persist()
		guard model.hunks.contains(where: { $0.on && $0.status == "pending" }) else {
			finish()
			return
		}
		if at < sheet.hunks.count {
			sheet.hunks[at].status = model.hunks[at].status
			sheet.hunks[at].text = model.hunks[at].text
		}
		sheet.needsDisplay = true
		if at == model.hunk, model.hunks[at].status != "pending", let next = order.drop(while: { $0 != at }).dropFirst().first(where: { model.hunks[$0].on && model.hunks[$0].status == "pending" }) ?? order.first(where: { model.hunks[$0].on && model.hunks[$0].status == "pending" }) {
			seek(next)
		}
	}

	func walk(_ forward: Bool) {
		if model.questioning {
			let next = model.question + (forward ? 1 : -1)
			if model.questions.indices.contains(next) {
				turn(next)
			} else {
				model.status = forward ? "this is the last question" : "this is the first question"
			}
			return
		}
		if !model.comparing.isEmpty {
			let next = sheet.current + (forward ? 1 : -1)
			if next >= 0, next < sheet.hunks.count {
				sheet.focus(next)
				model.region = "region \(next + 1) of \(sheet.hunks.count)"
			} else {
				model.status = forward ? "no later difference" : "no earlier difference"
			}
			return
		}
		guard !model.hunks.isEmpty else { return }
		var next = (order.firstIndex(of: model.hunk) ?? (forward ? -1 : order.count)) + (forward ? 1 : -1)
		while next >= 0, next < order.count, !model.hunks[order[next]].on {
			next += forward ? 1 : -1
		}
		guard next >= 0, next < order.count else {
			model.status = forward ? "this is the last change" : "this is the first change"
			return
		}
		seek(order[next])
	}

	func look(_ view: String) {
		guard model.reviewing, model.view != view else { return }
		model.view = view
		persist { $0["view"] = view }
		sheet.view = view
		sheet.focus(model.hunk)
	}

	func ask(_ text: String) {
		let asked = text.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !asked.isEmpty else {
			model.status = "write the question first"
			return
		}
		var chosen = (hunk: -1, line: 1, end: 1, text: "")
		var path = model.file
		var what = "the open file"
		var planned = ""
		var why = ""
		if model.sheeted {
			let all = sheet.selections().filter { $0.hunk < sheet.hunks.count }
			guard let found = all.first else {
				model.status = "nothing is selected in the diff"
				return
			}
			chosen = (found.hunk, found.line, found.end, all.map { one in (all.count > 1 ? "lines \(one.line)-\(one.end) of change " + sheet.hunks[one.hunk].label + ":\n" : "") + one.text }.joined(separator: "\n\n"))
			let hunk = sheet.hunks[found.hunk]
			if model.reviewing, hunk.change < model.steps.count {
				let next = (model.steps[hunk.change].notes.map(\.id).max() ?? -1) + 1
				model.steps[hunk.change].notes.append(Note(id: next, side: hunk.side, line: found.line, end: found.end, text: asked, question: true, sent: true))
				persist()
				inline()
				sheet.arrange()
				planned = "\nWrite the answer into the review so it shows under those lines: read the plan with review_status and the plan path " + model.plan + ", set answer on the comment with this text under change \(hunk.change + 1), and call review_open with that plan path and that change as its path and its comments."
			}
			path = hunk.change < sheet.paths.count ? sheet.paths[hunk.change] : model.file
			what = model.reviewing ? "the review \"" + model.heading + "\", change " + hunk.label : !model.comparing.isEmpty ? "the comparison " + model.comparing : "the diff of " + model.short(path) + " against " + model.base
			why = model.reviewing ? hunk.why : ""
		} else {
			guard pad.path == model.file, !model.file.isEmpty else { return }
			let spot = pad.spot()
			chosen = (-1, spot.line, spot.end, spot.text)
			let from = pad.span(spot.line)
			let to = pad.span(spot.end)
			pad.asked.append(NSRange(location: from.location, length: to.location + to.length - from.location))
			pad.needsDisplay = true
		}
		let sid = body["session"] as? String ?? ""
		let agent = (model.reviewing ? model.agents.first { $0.sid == sid } : nil) ?? model.agents.first { $0.files.contains(path) } ?? model.agents.first { !$0.dir.isEmpty && path.hasPrefix($0.dir + "/") }
		model.status = "gathering the history of those lines…"
		DispatchQueue.global(qos: .userInitiated).async {
			let dir = (path as NSString).deletingLastPathComponent
			let name = (path as NSString).lastPathComponent
			var history = String(decoding: git(dir, ["log", "-n", "6", "--date=short", "--format=%x01%h %ad %an: %s", "-L\(chosen.line),\(chosen.end):" + name]).out, as: UTF8.self).split(separator: "\n").filter { $0.hasPrefix("\u{1}") }.map { String($0.dropFirst()) }
			if history.isEmpty {
				history = String(decoding: git(dir, ["log", "-n", "6", "--date=short", "--format=%h %ad %an: %s", "--", name]).out, as: UTF8.self).split(separator: "\n").map(String.init)
			}
			let pending = String(decoding: git(dir, ["diff", "--stat", "HEAD", "--", name]).out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			var message = "Question from Slyed on \(path):\(chosen.line)" + (chosen.end > chosen.line ? "-\(chosen.end)" : "") + ", in " + what + ". " + asked
			message += "\nSelected lines, + added, - removed:\n" + chosen.text
			if !why.isEmpty {
				message += "\nWhy given for this change: " + why
			}
			if !history.isEmpty {
				message += "\nCommits that touched these lines:\n" + history.joined(separator: "\n")
			}
			if !pending.isEmpty {
				message += "\nUncommitted in this file: " + pending
			}
			message += "\nAnswer about this selection only, from the code and its history, and change no file." + planned
			DispatchQueue.main.async {
				slyed.copy(message)
				guard let agent, !agent.socket.isEmpty else {
					self.model.status = "no Claude Code session on this file, the question is copied"
					return
				}
				self.model.status = self.post(agent.socket, message) ? "question sent to " + agent.name : "not sent to " + agent.name + ", the question is copied"
				note("comments.log", agent.name + " question " + path + ":\(chosen.line)")
				self.converse(agent, agent.name, agent.logs.first ?? "", "")
			}
		}
	}

	func retalk() {
		guard let talk = model.talk, let agent = talk.agent, talk.file.isEmpty, let log = model.agents.first(where: { $0.id == agent.id })?.logs.first else {
			heard = ("", 0, [])
			return
		}
		let title = talk.title
		let had = heard.0 == log ? heard : (log, 0, [])
		DispatchQueue.global(qos: .utility).async {
			let (read, lines) = self.statements(log, had.1, had.2)
			DispatchQueue.main.async {
				self.heard = (log, read, lines)
				if self.model.talk?.title == title, !lines.isEmpty, self.model.talk?.lines.count != lines.count || self.model.talk?.lines.last != lines.last {
					self.model.talk?.lines = lines
				}
			}
		}
	}

	func inline() {
		var found: [Int: [(row: Int, text: String)]] = [:]
		for hunk in model.hunks where hunk.change < model.steps.count {
			for note in model.steps[hunk.change].notes where note.status.isEmpty && (note.side == "base" || note.side == "proposed") {
				let key = note.side == "base" ? "a" : "b"
				guard let row = hunk.rows.lastIndex(where: { ($0[key] as? Int ?? 0) == note.end }) else { continue }
				found[hunk.id, default: []].append((row, (note.question ? "? " : "") + note.text + (note.answer.isEmpty ? "" : "\n→ " + note.answer)))
			}
		}
		sheet.notes = found
	}

	func chord(_ text: String) -> (NSEvent.ModifierFlags, UInt16)? {
		let codes: [String: UInt16] = ["return": 36, "enter": 36, "space": 49, "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "/": 44, ".": 47, ",": 43]
		var flags: NSEvent.ModifierFlags = []
		var code: UInt16?
		for part in text.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
			switch part {
			case "cmd", "command", "⌘": flags.insert(.command)
			case "opt", "option", "alt", "⌥": flags.insert(.option)
			case "ctrl", "control", "⌃": flags.insert(.control)
			case "shift", "⇧": flags.insert(.shift)
			default: code = codes[part]
			}
		}
		return code.map { (flags, $0) }
	}

	func struck(_ name: String, _ event: NSEvent) -> Bool {
		guard let chord = chords[name] else { return false }
		return event.modifierFlags.intersection([.command, .control, .option, .shift]) == chord.0 && (event.keyCode == chord.1 || (chord.1 == 36 && event.keyCode == 76))
	}

	func resume() {
		guard !model.plan.isEmpty else {
			model.status = "no review is open, an agent opens one with slybar review"
			return
		}
		seek(model.hunk >= 0 ? model.hunk : order.first { model.hunks[$0].on && model.hunks[$0].status == "pending" } ?? order.first { model.hunks[$0].on } ?? 0)
	}

	func finish() {
		let approved = model.hunks.allSatisfy { !$0.on || $0.status == "accepted" } && model.questions.allSatisfy { $0.status == "answered" }
		for at in model.hunks.indices {
			model.hunks[at].sent = true
		}
		for at in model.remarks.indices {
			model.remarks[at].sent = true
		}
		for at in model.steps.indices {
			for n in model.steps[at].notes.indices {
				model.steps[at].notes[n].sent = true
			}
		}
		let state = approved ? "approved" : "sent"
		let stamp = ISO8601DateFormatter().string(from: Date())
		persist {
			$0["state"] = state
			$0["sent"] = stamp
		}
		annotate()
		let said = body["live"] as? Bool == true ? relay() : approved ? (model.questions.isEmpty ? "every change is accepted, the review is back with Claude Code" : "every question is answered, the review is back with Claude Code") : "the review is back with Claude Code"
		note("comments.log", "review " + state + " " + model.plan)
		leave()
		model.status = said
	}

	func within(_ plan: String, _ run: @escaping () -> Void) {
		if plan == model.plan, !model.hunks.isEmpty {
			run()
			return
		}
		deferred = (plan, run)
		load(plan: plan)
	}

	func judgeAll(_ plan: String, _ status: String) {
		within(plan) {
			for at in self.model.hunks.indices where self.model.hunks[at].status == "pending" {
				self.model.hunks[at].status = status
				self.model.hunks[at].sent = false
			}
			for change in self.model.steps.indices {
				let marks = self.model.hunks.filter { $0.change == change }.map { $0.status }
				self.model.steps[change].status = marks.contains("rejected") ? "rejected" : marks.allSatisfy { $0 == "accepted" } ? "accepted" : "pending"
			}
			self.persist()
			self.finish()
		}
	}

	func rereview(_ plan: String) {
		let alert = NSAlert()
		alert.messageText = "Re-review"
		alert.informativeText = "What the session is to look at again. It revises the plan and puts it up for review again."
		alert.addButton(withTitle: "Send")
		alert.addButton(withTitle: "Cancel")
		let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
		alert.accessoryView = field
		alert.window.initialFirstResponder = field
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		let asked = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !asked.isEmpty else {
			model.status = "write the prompt first"
			return
		}
		within(plan) {
			let sid = self.body["session"] as? String ?? ""
			let message = "Re-review requested from Slyed of the review \"" + self.model.heading + "\" at " + plan + ". " + asked + "\nRevise the plan as a whole on this, put every change up again with review_open and that plan path, and wait with review_wait."
			self.model.remarks.append(Note(id: self.model.remarks.count, side: "plan", line: 0, end: 0, text: asked, sent: true))
			self.persist {
				$0["state"] = "sent"
				$0["sent"] = ISO8601DateFormatter().string(from: Date())
			}
			slyed.copy(message)
			note("comments.log", "review rereview " + plan)
			self.leave()
			guard let agent = self.model.agents.first(where: { $0.sid == sid }), !agent.socket.isEmpty else {
				self.model.status = "the session is gone, the re-review is copied"
				return
			}
			self.model.status = self.post(agent.socket, message) ? "re-review sent to " + agent.name : "not sent to " + agent.name + ", the re-review is copied"
		}
	}

	func audit(_ agent: Agent) {
		let sid = agent.sid
		let ref = "refs/slyed/" + sid
		let folder = cache + "/live/" + sid
		let path = folder + "/plan.json"
		DispatchQueue.global().async {
			let fm = FileManager.default
			func text(_ args: [String], _ at: String) -> String { String(decoding: git(at, args).out, as: UTF8.self) }
			let top = text(["rev-parse", "--show-toplevel"], agent.dir).trimmingCharacters(in: .whitespacesAndNewlines)
			let ids = top.isEmpty ? [] : text(["rev-list", "--reverse", ref, "--not", "--branches", "--remotes"], top).split(separator: "\n").map(String.init)
			let old = (fm.contents(atPath: path).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })?["changes"] as? [[String: Any]] ?? []
			try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
			var changes: [[String: Any]] = []
			for id in ids {
				let why = text(["log", "-1", "--format=%B", id], top).trimmingCharacters(in: .whitespacesAndNewlines)
				guard why != "base" else { continue }
				for name in text(["diff-tree", "--no-commit-id", "--name-only", "-r", "-z", id], top).split(separator: "\0").map(String.init) {
					if let kept = old.first(where: { $0["commit"] as? String == id && $0["path"] as? String == top + "/" + name }) {
						changes.append(kept)
						continue
					}
					let stem = folder + "/" + id.prefix(10) + "." + (name as NSString).lastPathComponent
					let before = git(top, ["show", id + "^:" + name])
					let after = git(top, ["show", id + ":" + name])
					fm.createFile(atPath: stem + ".base", contents: before.code == 0 ? before.out : Data())
					fm.createFile(atPath: stem, contents: after.code == 0 ? after.out : Data())
					changes.append(["commit": id, "title": String((why.split(separator: "\n").first ?? Substring(name)).prefix(90)), "why": why, "path": top + "/" + name, "base": stem + ".base", "proposed": stem, "status": "pending", "comments": [] as [Any]])
				}
			}
			DispatchQueue.main.async {
				guard !changes.isEmpty else {
					self.model.status = agent.name + " has no snapshotted changes on " + ref
					return
				}
				let plan: [String: Any] = ["title": agent.name + ", changes as written", "session": sid, "dir": top, "live": true, "state": "open", "round": 1, "changes": changes]
				guard let data = try? JSONSerialization.data(withJSONObject: plan, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), (try? data.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil else {
					self.model.status = "the review of " + agent.name + " was not written to " + self.model.short(path)
					return
				}
				self.load(plan: path)
			}
		}
	}

	func annotate() {
		let raw = body["changes"] as? [[String: Any]] ?? []
		var marks: [String: (dir: String, said: [String])] = [:]
		for hunk in model.hunks where hunk.change < raw.count {
			guard let commit = raw[hunk.change]["commit"] as? String else { continue }
			marks[commit, default: ((model.steps[hunk.change].path as NSString).deletingLastPathComponent, [])].said.append("\(hunk.part) " + hunk.status + (hunk.text.isEmpty ? "" : " " + hunk.text))
		}
		DispatchQueue.global().async {
			for (commit, mark) in marks {
				_ = git(mark.dir, ["notes", "--ref=slyed", "add", "-f", "-m", mark.said.joined(separator: "\n"), commit])
			}
		}
	}

	func relay() -> String {
		let sid = body["session"] as? String ?? ""
		let top = body["dir"] as? String ?? ""
		let rejected = model.hunks.filter { $0.status == "rejected" }
		var lines = ["Review from Slyed of the changes you wrote: \(model.hunks.filter { $0.status == "accepted" }.count) accepted, \(rejected.count) rejected."]
		for hunk in model.hunks {
			let path = model.steps[hunk.change].path
			let spot = (path.hasPrefix(top + "/") ? String(path.dropFirst(top.count + 1)) : path) + ":\(hunk.line)" + (hunk.end > hunk.line ? "-\(hunk.end)" : "")
			if hunk.status == "rejected" || !hunk.text.isEmpty {
				lines.append(hunk.status + " " + spot + (hunk.text.isEmpty ? "" : ": " + hunk.text))
			}
		}
		if !rejected.isEmpty {
			lines.append("Redo only the rejected spots.")
		}
		let message = lines.joined(separator: "\n")
		slyed.copy(message)
		if let holder = model.agents.first(where: { $0.sid == sid }), !rejected.isEmpty {
			let body = lines.filter { $0.hasPrefix("rejected ") }.map { "- " + $0 }.joined(separator: "\n")
			DispatchQueue.global().async { self.minute(self.held(holder), "Review", body) }
		}
		guard let agent = model.agents.first(where: { $0.sid == sid }), !agent.socket.isEmpty else { return "the session is gone, the review is copied" }
		return post(agent.socket, message) ? "the review is sent to " + agent.name : "not sent to " + agent.name + ", the review is copied"
	}

	func statements(_ log: String, _ from: Int, _ had: [String]) -> (Int, [String]) {
		guard let handle = FileHandle(forReadingAtPath: log) else { return (0, []) }
		let size = Int(handle.seekToEndOfFile())
		let kept = from > 0 && from <= size
		let begin = kept ? from : max(0, size - 2500000)
		handle.seek(toFileOffset: UInt64(begin))
		let data = handle.readDataToEndOfFile()
		handle.closeFile()
		let cut = data.lastIndex(of: 10).map { $0 - data.startIndex + 1 } ?? 0
		let text = String(decoding: data.prefix(cut), as: UTF8.self)
		var found = kept ? had : []
		for line in text.split(separator: "\n") where line.contains("\"type\":\"assistant\"") {
			guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
			for block in ((entry["message"] as? [String: Any])?["content"] as? [[String: Any]]) ?? [] {
				if block["type"] as? String == "text", let said = block["text"] as? String, !said.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
					found.append(said)
				}
				if block["type"] as? String == "tool_use", let tool = block["name"] as? String {
					let input = block["input"] as? [String: Any] ?? [:]
					let subject = ["file_path", "notebook_path", "command", "pattern", "description", "url", "query", "prompt", "skill"].lazy.compactMap { input[$0] as? String }.first ?? ""
					found.append("· " + tool + " " + (subject.split(separator: "\n").first.map(String.init) ?? "").prefix(220))
				}
			}
		}
		return (begin + cut, Array(found.suffix(90)))
	}

	func converse(_ agent: Agent?, _ title: String, _ log: String, _ file: String) {
		model.reply = ""
		model.talk = Model.Talk(agent: agent, title: title, detail: file.isEmpty ? model.short(agent?.dir ?? "") : model.short(file), file: file, lines: [])
		DispatchQueue.global().async {
			var lines: [String] = []
			if !file.isEmpty {
				let parts = self.decode(file).components(separatedBy: "\n---\n")
				lines.append(parts.count > 1 ? parts.dropFirst().joined(separator: "\n---\n") : parts[0])
			}
			let (read, said) = log.isEmpty ? (0, []) : self.statements(log, 0, [])
			lines += said
			DispatchQueue.main.async {
				if file.isEmpty {
					self.heard = (log, read, said)
				}
				guard self.model.talk?.title == title else { return }
				self.model.talk?.lines = lines.isEmpty ? ["Nothing is read from this session yet."] : lines
			}
		}
	}

	func amend(_ at: Int, _ from: Int, _ to: Int, _ text: String) {
		guard model.reviewing, at >= 0, at < model.hunks.count else { return }
		let hunk = model.hunks[at]
		let step = model.steps[hunk.change]
		guard var lines = (try? String(contentsOfFile: step.proposed, encoding: .utf8))?.components(separatedBy: "\n"), from >= 1, from <= lines.count else {
			model.status = "the proposed lines of " + hunk.label + " were not read"
			return
		}
		let span = (from - 1)..<min(to, lines.count)
		guard lines[span].joined(separator: "\n") != text else { return }
		lines.replaceSubrange(span, with: text.components(separatedBy: "\n"))
		do {
			try lines.joined(separator: "\n").write(toFile: step.proposed, atomically: true, encoding: .utf8)
		} catch {
			model.status = "not written: " + error.localizedDescription
			return
		}
		var raw = body["changes"] as? [[String: Any]] ?? []
		if step.id < raw.count {
			raw[step.id]["edited"] = true
			body["changes"] = raw
		}
		if let data = try? JSONSerialization.data(withJSONObject: body, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
			try? data.write(to: URL(fileURLWithPath: model.plan), options: .atomic)
		}
		model.hunks = []
		model.hunk = -1
		load(plan: model.plan)
		model.status = "change \(hunk.change + 1): the proposed lines are yours, cut again"
	}

	func alert(_ title: String, _ body: String) {
		let center = UNUserNotificationCenter.current()
		center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
			guard granted else { return }
			let content = UNMutableNotificationContent()
			content.title = title
			content.body = body
			center.add(UNNotificationRequest(identifier: title, content: content, trigger: nil))
		}
	}

	func take(_ repo: String, _ kind: String, _ domain: String, _ words: String) {
		let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !repo.isEmpty, !text.isEmpty else { return }
		let title = String((text.split(separator: "\n").first ?? "").prefix(90))
		let slug = title.lowercased().unicodeScalars.map { $0.isASCII && CharacterSet.alphanumerics.contains($0) ? String($0) : " " }.joined().split(separator: " ").prefix(6).joined(separator: "-")
		let cli = NSHomeDirectory() + "/.local/bin/slybar"
		DispatchQueue.global().async {
			let ran = call("/bin/bash", ["-c", "cd \"$1\" && \"$2\" tasks take \"$3\" \"$4\" \"$5\" \"$6\" \"$7\"", "take", repo, cli, title, slug.isEmpty ? "request" : slug, kind, domain, text])
			let lines = String(decoding: ran.out, as: UTF8.self).split(separator: "\n").map(String.init)
			DispatchQueue.main.async {
				self.model.status = lines.first ?? "slybar tasks did not run"
				guard ran.code == 0, lines.count > 1 else { return }
				self.model.requesting = false
				self.model.request = ""
				self.stream()
				if let agent = self.model.agents.first(where: { $0.dir == repo && !$0.socket.isEmpty }) {
					self.model.answer(agent, "New task from Slyed, " + kind + ", " + domain + ": " + lines[1] + "\nRead it, run slybar tasks next, and stop every task it names on a stop: line before anything else.")
				}
			}
		}
	}

	func aim(_ repo: String, _ domain: String) {
		let cli = NSHomeDirectory() + "/.local/bin/slybar"
		DispatchQueue.global().async {
			let ran = call("/bin/bash", ["-c", "cd \"$1\" && \"$2\" tasks focus \"$3\"", "focus", repo, cli, domain])
			DispatchQueue.main.async {
				self.model.status = String(decoding: ran.out, as: UTF8.self).split(separator: "\n").first.map(String.init) ?? "slybar tasks did not run"
				self.stream()
			}
		}
	}

	func held(_ agent: Agent) -> (main: String, ids: [String]) {
		let first = String(decoding: git(agent.dir, ["worktree", "list", "--porcelain"]).out, as: UTF8.self).split(separator: "\n").first.map(String.init) ?? ""
		guard first.hasPrefix("worktree ") else { return ("", []) }
		let main = String(first.dropFirst(9))
		return (main, taskRows(main).filter { $0["session"] == agent.name }.compactMap { $0["id"] })
	}

	func minute(_ held: (main: String, ids: [String]), _ heading: String, _ body: String) {
		guard !body.isEmpty else { return }
		let cli = NSHomeDirectory() + "/.local/bin/slybar"
		for id in held.ids {
			_ = call("/bin/bash", ["-c", "cd \"$1\" && printf '%s\\n' \"$4\" | \"$2\" tasks section \"$3\" \"$5\"", "section", held.main, cli, id, body, heading])
		}
	}

	func loadKit() {
		let base = top.isEmpty ? model.root : top
		DispatchQueue.global().async {
			let fm = FileManager.default
			let dir = base + "/.claude"
			var kit = Model.Kit()
			kit.top = base
			for task in taskRows(base).reversed() {
				kit.tasks.append((task["path"] ?? "", task["id"] ?? "", task["title"] ?? "", task["status"] ?? ""))
			}
			kit.agents = ((try? fm.contentsOfDirectory(atPath: dir + "/agents")) ?? []).filter { $0.hasSuffix(".md") }.sorted().map { dir + "/agents/" + $0 }
			kit.skills = ((try? fm.contentsOfDirectory(atPath: dir + "/skills")) ?? []).sorted().map { dir + "/skills/" + $0 + "/SKILL.md" }.filter { fm.fileExists(atPath: $0) }
			var db: OpaquePointer?
			if sqlite3_open_v2(database, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK {
				sqlite3_busy_timeout(db, 2000)
				each(db, "SELECT r.id, r.c, r.q, r.a FROM memory_records r WHERE r.project_id = (SELECT id FROM projects WHERE root = ?) AND r.replaced_by IS NULL ORDER BY r.id", [base]) { row in
					kit.memory.append((Int(row[0]) ?? 0, row[1], row[2], row[3]))
				}
			}
			sqlite3_close(db)
			DispatchQueue.main.async { self.model.kit = kit }
		}
	}

	@objc func kitPanel(_ sender: Any?) {
		model.kitOpen.toggle()
		if model.kitOpen {
			model.boardOpen = false
			model.memoryOpen = false
			model.screen = ""
			model.inspected = ""
			loadKit()
		}
	}

	@objc func memoryPanel(_ sender: Any?) {
		model.memoryOpen.toggle()
		if model.memoryOpen {
			model.boardOpen = false
			model.kitOpen = false
			model.screen = ""
			model.inspected = ""
			loadMemory()
			surface()
		}
	}

	func slybar(_ args: [String], in dir: String? = nil, _ done: @escaping (Int32, String) -> Void) {
		let cli = NSHomeDirectory() + "/.local/bin/slybar"
		DispatchQueue.global().async {
			let ran = call(cli, args, dir: dir)
			let text = String(decoding: ran.out, as: UTF8.self)
			DispatchQueue.main.async { done(ran.code, text) }
		}
	}

	@objc func changelogPanel(_ sender: Any?) {
		openScreen("changelog")
	}

	func loadChangelog() {
		let chronicle = model.chronicle
		let dir = top.isEmpty ? model.root : top
		let version = chronicle.version
		chronicle.busy = "reading the range"
		let cli = NSHomeDirectory() + "/.local/bin/slybar"
		DispatchQueue.global().async {
			let ran = call(cli, ["changelog", "--json"] + (version.isEmpty ? [] : ["--version", version]), dir: dir)
			let found = (try? JSONSerialization.jsonObject(with: ran.out)) as? [String: Any]
			let commit = { (one: [String: Any]) -> LogCommit in
				LogCommit(id: one["sha"] as? String ?? "", subject: one["subject"] as? String ?? "", author: one["author"] as? String ?? "", at: one["at"] as? String ?? "",
					files: (one["files"] as? [[String: Any]] ?? []).map { ($0["path"] as? String ?? "") + "  +\($0["added"] as? Int ?? 0) -\($0["removed"] as? Int ?? 0)" })
			}
			let items = (found?["items"] as? [[String: Any]] ?? []).map { one in
				LogItem(id: one["task"] as? Int ?? 0, kind: one["kind"] as? String ?? "", domain: one["domain"] as? String ?? "", title: one["title"] as? String ?? "", result: one["result"] as? String ?? "",
					included: one["included"] as? Bool ?? true, commits: (one["commits"] as? [[String: Any]] ?? []).map(commit))
			}
			let loose = (found?["loose"] as? [[String: Any]] ?? []).map(commit)
			let entry = found?["entry"] as? [String: Any] ?? [:]
			let lines = (entry["lines"] as? [[String: Any]] ?? []).map { one in
				LogLine(id: one["id"] as? Int ?? 0, text: one["text"] as? String ?? "", route: one["route"] as? String ?? "", task: one["task"] as? Int ?? 0, origin: one["origin"] as? String ?? "",
					status: one["status"] as? String ?? "pending", comment: one["comment"] as? String ?? "")
			}
			let example = found?["example"] as? [String: Any] ?? [:]
			DispatchQueue.main.async {
				chronicle.busy = ""
				guard let found else {
					self.model.status = "slybar changelog could not read the range of " + self.model.short(dir)
					return
				}
				chronicle.version = found["version"] as? String ?? ""
				chronicle.range = found["range"] as? String ?? ""
				chronicle.folder = found["folder"] as? String ?? ""
				chronicle.routes = found["routes"] as? [String] ?? []
				chronicle.keys = example["keys"] as? [String] ?? []
				chronicle.values = example["values"] as? [String] ?? []
				chronicle.stem = example["stem"] as? String ?? ""
				chronicle.summary = entry["description"] as? String ?? ""
				chronicle.written = entry["written"] as? String ?? ""
				chronicle.items = items
				chronicle.loose = loose
				chronicle.lines = lines
				if chronicle.at >= lines.count || chronicle.at < 0 {
					chronicle.at = lines.firstIndex { $0.status == "pending" } ?? (lines.isEmpty ? -1 : 0)
				}
			}
		}
	}

	func changeLine(_ at: Int) {
		let chronicle = model.chronicle
		guard at >= 0, at < chronicle.lines.count else { return }
		let line = chronicle.lines[at]
		slybar(["changelog", "line", String(line.id), "--text", line.text, "--route", line.route, "--status", line.status, "--comment", line.comment], in: top.isEmpty ? model.root : top) { code, _ in
			if code != 0 {
				self.model.status = "slybar changelog refused the change to line \(at + 1)"
			}
		}
	}

	func judgeLine(_ status: String) {
		let chronicle = model.chronicle
		guard chronicle.line != nil else { return }
		let at = chronicle.at
		let comment = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		chronicle.lines[at].status = status
		if !comment.isEmpty {
			chronicle.lines[at].comment = comment
		}
		model.pulse.draft = ""
		changeLine(at)
		let after = chronicle.lines.indices.filter { $0 > at } + chronicle.lines.indices.filter { $0 < at }
		if let next = after.first(where: { chronicle.lines[$0].status == "pending" }) {
			chronicle.at = next
		}
	}

	func stepLine(_ down: Bool) {
		let chronicle = model.chronicle
		guard !chronicle.lines.isEmpty else { return }
		chronicle.at = max(0, min(chronicle.lines.count - 1, chronicle.at + (down ? 1 : -1)))
	}

	func addLine() {
		let chronicle = model.chronicle
		let text = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !text.isEmpty, !chronicle.version.isEmpty else {
			model.status = "write the line in the field first"
			return
		}
		model.pulse.draft = ""
		slybar(["changelog", "add", chronicle.version, "--text", text], in: top.isEmpty ? model.root : top) { code, _ in
			guard code == 0 else {
				self.model.status = "slybar changelog refused the line"
				return
			}
			chronicle.at = chronicle.lines.count
			self.loadChangelog()
		}
	}

	func describeChangelog() {
		let chronicle = model.chronicle
		slybar(["changelog", "entry", chronicle.version, "--description", chronicle.summary], in: top.isEmpty ? model.root : top) { code, _ in
			self.model.status = code == 0 ? "the description of " + chronicle.version + " is kept" : "slybar changelog refused the description"
		}
	}

	func includeTask(_ task: Int, _ on: Bool) {
		let chronicle = model.chronicle
		guard let at = chronicle.items.firstIndex(where: { $0.id == task }) else { return }
		chronicle.items[at].included = on
		slybar(["changelog", "include", chronicle.version, String(task), on ? "on" : "off"], in: top.isEmpty ? model.root : top) { code, _ in
			if code != 0 {
				self.model.status = "slybar changelog refused to change #\(task)"
			}
		}
	}

	func targetChangelog() {
		let dir = top.isEmpty ? model.root : top
		let panel = NSOpenPanel()
		panel.canChooseDirectories = true
		panel.canChooseFiles = false
		panel.canCreateDirectories = true
		panel.directoryURL = URL(fileURLWithPath: model.chronicle.folder.isEmpty ? dir : dir + "/" + model.chronicle.folder)
		panel.message = "The folder the changelog files of " + model.short(dir) + " live in"
		guard panel.runModal() == .OK, let picked = panel.url?.path else { return }
		slybar(["changelog", "folder", picked], in: dir) { code, out in
			self.model.status = code == 0 ? out.trimmingCharacters(in: .whitespacesAndNewlines) : "slybar changelog refused the folder"
			self.loadChangelog()
		}
	}

	func writeChangelog() {
		let chronicle = model.chronicle
		guard !chronicle.folder.isEmpty else {
			targetChangelog()
			return
		}
		let accepted = chronicle.lines.filter { $0.status == "accepted" }.count
		let alert = NSAlert()
		alert.messageText = "Write " + chronicle.folder + "/" + chronicle.version + ".md?"
		alert.informativeText = "\(accepted) accepted lines are written in the format of the newest file in " + chronicle.folder + "; rejected and pending lines are left out."
		alert.addButton(withTitle: "Write")
		alert.addButton(withTitle: "Cancel")
		guard accepted > 0, alert.runModal() == .alertFirstButtonReturn else {
			if accepted == 0 {
				model.status = "no accepted line, nothing is written"
			}
			return
		}
		slybar(["changelog", "write", chronicle.version], in: top.isEmpty ? model.root : top) { code, out in
			self.model.status = code == 0 ? out.trimmingCharacters(in: .whitespacesAndNewlines) : "slybar changelog did not write " + chronicle.version
			self.loadChangelog()
			self.refresh()
		}
	}

	func draftChangelog() {
		let chronicle = model.chronicle
		let repo = top.isEmpty ? model.root : top
		let picked = chronicle.items.filter(\.included)
		guard !picked.isEmpty else {
			model.status = "no task of the range is included, nothing to draft"
			return
		}
		let tasks = picked.map { item in "#\(item.id) \(item.kind) \(item.domain): \(item.title)" + (item.result.isEmpty ? "" : ". Result: " + String(item.result.replacingOccurrences(of: "\n", with: " ").prefix(400))) }
		var message = "Draft the changelog lines of \(chronicle.version) for \(repo), range \(chronicle.range), from the done tasks below. One capability per line, in the present tense, naming what a person using the app now does or sees; leave out what nobody can see and never invent a benefit. Give a line the router path of its page where it has one, read from the routes of slybar changelog --json, and the number of the task it comes from. Change no file. Hand the lines back by piping a JSON array of {\"text\", \"route\", \"task\"} into: slybar changelog propose \(chronicle.version), run in \(repo). They come back in Slyed to be accepted or rejected."
		message += "\nTasks:\n" + tasks.joined(separator: "\n")
		if !chronicle.loose.isEmpty {
			message += "\nCommits no task holds:\n" + chronicle.loose.prefix(20).map { String($0.id.prefix(9)) + " " + $0.subject }.joined(separator: "\n")
		}
		slyed.copy(message)
		let agent = model.agents.first { !$0.socket.isEmpty && !$0.dir.isEmpty && (repo == $0.dir || repo.hasPrefix($0.dir + "/") || $0.dir.hasPrefix(repo + "/")) }
		guard let agent else {
			model.status = "no Claude Code session in " + model.short(repo) + ", the draft request is copied"
			return
		}
		model.status = post(agent.socket, message) ? "draft asked of " + agent.name : "not sent to " + agent.name + ", the draft request is copied"
		note("comments.log", agent.name + " changelog " + chronicle.version)
	}

	@objc func projectPanel(_ sender: Any?) {
		openScreen("project")
	}

	@objc func worktreePanel(_ sender: Any?) {
		openScreen("worktrees")
	}

	func loadStanding() {
		let dir = top.isEmpty ? model.root : top
		guard !dir.isEmpty else { return }
		slybar(["project", "--json"], in: dir) { code, out in
			guard code == 0, let found = try? JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any] else { return }
			let systems = found["systems"] as? [String: Bool] ?? [:]
			let state = found["state"] as? String ?? ""
			let standing = Standing(root: found["root"] as? String ?? dir, state: state == "unasked" ? "" : state, off: Set(systems.filter { !$0.value }.map(\.key)).subtracting(state == "on" ? [] : Standing.systems),
				rules: (found["rules"] as? [[String: Any]] ?? []).map { Ruling(id: $0["id"] as? Int ?? 0, kind: $0["kind"] as? String ?? "", target: $0["target"] as? String ?? "", systems: $0["systems"] as? [String] ?? []) })
			if self.model.standing != standing {
				self.model.standing = standing
			}
		}
	}

	func allowSystem(_ system: String, _ on: Bool) {
		let dir = model.standing.root.isEmpty ? (top.isEmpty ? model.root : top) : model.standing.root
		slybar(["project", on ? "on" : "off"] + (system.isEmpty ? [] : [system]), in: dir) { code, _ in
			self.model.status = code == 0 ? (system.isEmpty ? "slycbar " : system + " ") + (on ? "on" : "off") + " for " + (dir as NSString).lastPathComponent : "slybar project refused the change"
			self.loadStanding()
		}
	}

	func gateItem(_ kind: String, _ target: String, _ system: String, _ include: Bool) {
		let dir = model.standing.root
		guard !dir.isEmpty else { return }
		let reach = Standing.reach[kind] ?? []
		let held = model.standing.rules.first { $0.kind == kind && $0.target == target }
		var systems = Set(held.map { $0.systems.isEmpty ? reach : $0.systems } ?? [])
		if include { systems.remove(system) } else { systems.insert(system) }
		let args = systems.isEmpty ? (held.map { ["project", "rule", "drop", String($0.id)] } ?? []) : ["project", "rule", "add", kind, target, "--systems", systems.sorted().joined(separator: ",")]
		guard !args.isEmpty else {
			model.status = target + " is left out through " + (model.standing.rule(kind, target).map { $0.kind + " " + $0.target } ?? "a rule") + "; change that rule in Project Settings"
			return
		}
		slybar(args, in: dir) { code, out in
			self.model.status = code == 0 ? out.trimmingCharacters(in: .whitespacesAndNewlines) : "slybar project refused the rule"
			self.loadStanding()
		}
	}

	func unrule(_ id: Int) {
		slybar(["project", "rule", "drop", String(id)], in: model.standing.root) { code, out in
			self.model.status = code == 0 ? out.trimmingCharacters(in: .whitespacesAndNewlines) : "slybar project refused to drop the rule"
			self.loadStanding()
		}
	}

	func loadWorktrees() {
		slybar(["project", "worktrees", "--all", "--json"]) { code, out in
			guard code == 0 else { return }
			let ago = RelativeDateTimeFormatter()
			ago.unitsStyle = .abbreviated
			let stamp = ISO8601DateFormatter()
			let found = out.split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }.map { one in
				let task = one["task"] as? [String: Any]
				let made = (one["date"] as? String).flatMap { stamp.date(from: $0) }
				return Worktree(repo: one["repo"] as? String ?? "", path: one["path"] as? String ?? "", branch: one["branch"] as? String ?? "", subject: one["subject"] as? String ?? "", primary: one["primary"] as? String ?? "",
					age: made.map { ago.localizedString(for: $0, relativeTo: Date()) } ?? "", at: made ?? .distantPast,
					ahead: one["ahead"] as? Int ?? 0, behind: one["behind"] as? Int ?? 0,
					merged: one["merged"] as? Bool ?? false, dirty: one["dirty"] as? Int ?? 0, prunable: one["prunable"] as? Bool ?? false, stale: one["stale"] as? Bool ?? false,
					task: task?["id"] as? Int ?? 0, status: task?["status"] as? String ?? "")
			}
			if self.model.worktrees != found {
				self.model.worktrees = found
			}
		}
	}

	func dropWorktrees(_ paths: [String]) {
		slybar(["project", "worktrees", "drop"] + paths) { code, out in
			let said = out.split(separator: "\n").joined(separator: "; ")
			self.model.status = said.isEmpty ? (code == 0 ? "no worktree removed" : "slybar project refused to drop the worktree") : said
			self.loadWorktrees()
		}
	}

	@objc func scoutPanel(_ sender: Any?) {
		openScreen("scout")
	}

	func finds(_ out: Data) -> [Find] {
		String(decoding: out, as: UTF8.self).split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }.map { one in
			Find(id: one["id"] as? Int ?? 0, source: one["source"] as? String ?? "", kind: one["kind"] as? String ?? "", title: one["title"] as? String ?? "", url: one["url"] as? String ?? "", link: one["link"] as? String ?? "",
				image: one["image"] as? String ?? "", score: one["score"] as? Int ?? 0, description: one["description"] as? String ?? "", language: one["language"] as? String ?? "", topics: one["topics"] as? [String] ?? [],
				mark: one["mark"] as? String ?? "", note: one["note"] as? String ?? "", first: one["first_seen"] as? String ?? "", history: one["history"] as? [Int] ?? [], growth: (one["growth"] as? NSNumber)?.doubleValue ?? 0)
		}
	}

	func loadScout() {
		let lookout = model.lookout
		lookout.busy = "reading the sources"
		let cli = NSHomeDirectory() + "/.local/bin/slybar"
		DispatchQueue.global().async {
			let items = self.finds(call(cli, ["scout", "--json", "--limit", "400"]).out)
			DispatchQueue.main.async {
				lookout.busy = ""
				lookout.items = items
				if lookout.at >= lookout.shown.count {
					lookout.at = lookout.shown.isEmpty ? -1 : 0
				}
				if lookout.at < 0, !lookout.shown.isEmpty {
					lookout.at = 0
				}
			}
		}
	}

	func seekScout() {
		let lookout = model.lookout
		let text = lookout.query.trimmingCharacters(in: .whitespaces)
		searched += 1
		let mine = searched
		guard !text.isEmpty else {
			lookout.ranks = [:]
			return
		}
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
			guard mine == self.searched else { return }
			self.slybar(["scout", "search", "--json", "--top", "300", text]) { _, out in
				guard mine == self.searched else { return }
				var ranks: [Int: Double] = [:]
				for line in out.split(separator: "\n") {
					guard let hit = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let id = hit["id"] as? Int else { continue }
					ranks[id] = (hit["rank"] as? NSNumber)?.doubleValue ?? 0
				}
				lookout.ranks = ranks
				lookout.at = ranks.isEmpty ? -1 : 0
			}
		}
	}

	func stepScout(_ down: Bool) {
		let lookout = model.lookout
		let count = lookout.shown.count
		guard count > 0 else { return }
		lookout.at = max(0, min(count - 1, lookout.at + (down ? 1 : -1)))
	}

	func judgeScout(_ mark: String) {
		let lookout = model.lookout
		let shown = lookout.shown
		guard lookout.at >= 0, lookout.at < shown.count, let index = lookout.items.firstIndex(where: { $0.id == shown[lookout.at].id }) else { return }
		let item = lookout.items[index]
		let next = item.mark == mark ? "none" : mark
		lookout.items[index].mark = next == "none" ? "" : next
		slybar(["scout", "mark", String(item.id), next]) { code, _ in
			if code != 0 {
				self.model.status = "slybar scout refused the mark"
			}
		}
		stepScout(true)
	}

	func openFind(_ item: Find) {
		let url = item.kind == "post" && !item.link.isEmpty && !item.url.contains("github.com/") ? item.link : item.url
		DispatchQueue.global().async {
			let ran = call(NSHomeDirectory() + "/go/bin/slyb", ["tab", "create", url])
			DispatchQueue.main.async {
				if ran.code != 0, let target = URL(string: url) {
					NSWorkspace.shared.open(target)
				}
				self.model.status = ran.code == 0 ? "opened in Slyb" : "Slyb did not take it, opened in the default browser"
			}
		}
	}

	func boardFind(_ item: Find) {
		guard !item.image.isEmpty else { return }
		design(["add", item.image, "--board", model.studio.mood?.name ?? "inspiration", "--note", item.title]) { done in
			if done, self.model.screen == "design" {
				self.loadDesign()
			}
		}
	}

	func analyseFind(_ item: Find) {
		let alert = NSAlert()
		alert.messageText = "Analyse " + item.title + "?"
		alert.informativeText = "The repo is shallow cloned into the cache and read against what slycbar already has; the findings note is kept with the item and is searchable."
		alert.addButton(withTitle: "Analyse")
		alert.addButton(withTitle: "Cancel")
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		model.lookout.busy = "analysing " + item.title
		slybar(["scout", "analyse", String(item.id)]) { code, out in
			self.model.lookout.busy = ""
			self.model.status = code == 0 ? "analysed " + item.title : "slybar scout analyse did not finish " + item.title
			self.loadScout()
		}
	}

	@objc func designPanel(_ sender: Any?) {
		openScreen("design")
	}

	func openScreen(_ name: String) {
		guard model.screen != name else {
			model.screen = ""
			return
		}
		model.boardOpen = false
		model.kitOpen = false
		model.memoryOpen = false
		model.inspected = ""
		model.screen = name
		model.unseen[name] = nil
		loadScreen(name)
		surface()
	}

	func loadScreen(_ name: String) {
		switch name {
		case "changelog": loadChangelog()
		case "project":
			loadStanding()
			loadWorktrees()
		case "worktrees": loadWorktrees()
		case "scout": loadScout()
		case "design": loadDesign()
		default: break
		}
	}

	func changed(_ view: String, _ root: String) {
		let here = top.isEmpty ? model.root : top
		guard root.isEmpty || here.isEmpty || root == here || here.hasPrefix(root + "/") else { return }
		if model.screen == view {
			loadScreen(view)
		} else {
			model.unseen[view, default: 0] += 1
		}
	}

	func syncCanvas(_ screen: String, _ mode: String, _ file: String, _ canvas: String) {
		let lectern = model.lectern
		let wanted = screen.isEmpty && mode == "canvas" && !canvas.isEmpty ? file : ""
		guard wanted != lectern.path || (wanted.isEmpty && lectern.web != nil) else { return }
		if wanted.isEmpty {
			lectern.web?.configuration.userContentController.removeScriptMessageHandler(forName: "slides")
			lectern.web = nil
			lectern.ready = false
			lectern.path = ""
			return
		}
		lectern.path = wanted
		if lectern.web == nil {
			let stage = WKWebViewConfiguration()
			stage.setURLSchemeHandler(Files(), forURLScheme: "slyed")
			stage.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "slides")
			let made = WKWebView(frame: .zero, configuration: stage)
			made.setValue(false, forKey: "drawsBackground")
			let assets = "slyed://file" + (pages.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pages)
			made.loadHTMLString("<!doctype html><html><head><meta charset=\"utf-8\"><link rel=\"stylesheet\" href=\"" + assets + "/slides.css\"></head><body><div id=\"app\"></div><script type=\"module\" src=\"" + assets + "/slides.js\"></script></body></html>", baseURL: URL(string: "slyed://file/"))
			lectern.web = made
			return
		}
		loadSlides()
	}

	func loadSlides() {
		let lectern = model.lectern
		guard lectern.ready, !lectern.path.isEmpty else { return }
		let dir = (lectern.path as NSString).deletingLastPathComponent
		let path = lectern.path
		lectern.busy = "reading"
		let cli = NSHomeDirectory() + "/.local/bin/slybar"
		DispatchQueue.global().async {
			let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
			let spec = (try? JSONSerialization.jsonObject(with: call(cli, ["design", "get", "--json"], dir: dir).out)) as? [String: Any]
			let colors = ((spec?["colors"] as? [String: String]) ?? [:]).sorted { $0.key < $1.key }.map(\.value)
			DispatchQueue.main.async {
				guard lectern.path == path else { return }
				lectern.busy = ""
				if !colors.isEmpty { lectern.colors = Array(NSOrderedSet(array: colors + ["#111111", "#ffffff"]).array as? [String] ?? colors) }
				self.drawSlides(text)
			}
		}
	}

	func drawSlides(_ text: String) {
		let lectern = model.lectern
		guard lectern.ready, let web = lectern.web else { return }
		let assets = "slyed://file" + (pages.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pages)
		web.callAsyncJavaScript("slides.art(path, text, assets)", arguments: ["path": lectern.path, "text": text, "assets": assets], in: nil, in: .page) { _ in }
	}

	func saveDrawing(_ svg: String) {
		let path = model.lectern.path
		guard path.hasSuffix(".svg"), svg.contains("<svg") else { return }
		do {
			try svg.write(toFile: path, atomically: true, encoding: .utf8)
		} catch {
			model.status = "not saved: " + error.localizedDescription
		}
	}

	func slidesMessage(_ body: [String: Any]) {
		let lectern = model.lectern
		switch body["type"] as? String ?? "" {
		case "ready":
			lectern.ready = true
			loadSlides()
		case "editing":
			lectern.editing = body["on"] as? Bool ?? false
		case "draw":
			saveDrawing(body["svg"] as? String ?? "")
		case "status":
			model.status = body["text"] as? String ?? ""
		default: break
		}
	}

	func design(_ args: [String], _ done: @escaping (Bool) -> Void = { _ in }) {
		slybar(["design"] + args, in: top.isEmpty ? model.root : top) { code, out in
			if code != 0 {
				self.model.status = "slybar design " + (args.first ?? "") + " refused"
			} else if let said = out.split(separator: "\n").last {
				self.model.status = String(said)
			}
			done(code == 0)
		}
	}

	func loadDesign() {
		let studio = model.studio
		let dir = top.isEmpty ? model.root : top
		studio.busy = "reading the boards"
		let cli = NSHomeDirectory() + "/.local/bin/slybar"
		DispatchQueue.global().async {
			let found = (try? JSONSerialization.jsonObject(with: call(cli, ["design", "--json"], dir: dir).out)) as? [String: Any]
			let boards = (found?["boards"] as? [[String: Any]] ?? []).map { Mood(id: $0["id"] as? Int ?? 0, name: $0["name"] as? String ?? "", kind: $0["kind"] as? String ?? "", round: $0["round"] as? Int ?? 1, images: $0["images"] as? Int ?? 0) }
			let shots = (found?["images"] as? [[String: Any]] ?? []).map { one -> Shot in
				let id = one["id"] as? Int ?? 0
				let pins = (one["pins"] as? [[String: Any]] ?? []).map { pin in
					Pin(id: pin["id"] as? Int ?? 0, image: id, n: pin["n"] as? Int ?? 0, frame: CGRect(x: (pin["x"] as? NSNumber)?.doubleValue ?? 0, y: (pin["y"] as? NSNumber)?.doubleValue ?? 0, width: (pin["w"] as? NSNumber)?.doubleValue ?? 0, height: (pin["h"] as? NSNumber)?.doubleValue ?? 0),
						text: pin["text"] as? String ?? "", status: pin["status"] as? String ?? "unverified", round: pin["round"] as? Int ?? 1)
				}
				return Shot(id: id, board: one["board"] as? Int ?? 0, name: one["name"] as? String ?? "", source: one["source"] as? String ?? "", width: one["width"] as? Int ?? 1, height: one["height"] as? Int ?? 1,
					palette: one["palette"] as? [String] ?? [], note: one["note"] as? String ?? "", round: one["round"] as? Int ?? 1, pins: pins)
			}
			let concepts = (found?["concepts"] as? [[String: Any]] ?? []).map { one -> Concept in
				var takes: [Int: [String]] = [:]
				for image in one["images"] as? [[String: Any]] ?? [] {
					takes[image["image"] as? Int ?? 0] = image["takes"] as? [String] ?? []
				}
				return Concept(id: one["id"] as? Int ?? 0, name: one["name"] as? String ?? "", chosen: one["chosen"] as? Bool ?? false, palette: one["palette"] as? [String] ?? [], look: Look(one["spec"] as? [String: Any] ?? [:]), takes: takes)
			}
			DispatchQueue.main.async {
				studio.busy = ""
				guard let found else {
					self.model.status = "slybar design could not read the boards of " + self.model.short(dir)
					return
				}
				studio.store = found["store"] as? String ?? ""
				studio.boards = boards
				studio.shots = shots
				studio.concepts = concepts
				if !boards.contains(where: { $0.id == studio.board }) {
					studio.board = boards.first?.id ?? 0
				}
				if studio.concept == -1 {
					studio.concept = concepts.last?.id ?? 0
				} else if !concepts.contains(where: { $0.id == studio.concept }) {
					studio.concept = concepts.first { $0.chosen }?.id ?? concepts.last?.id ?? 0
				}
				if let chosen = concepts.first(where: { $0.chosen }), studio.look != chosen.look {
					studio.look = chosen.look
				}
				if studio.at >= studio.count {
					studio.at = studio.count - 1
				}
				if studio.at < 0, studio.count > 0 {
					studio.at = 0
				}
			}
		}
	}

	func addDesign(_ sources: [String]) {
		guard !sources.isEmpty else { return }
		model.studio.busy = "adding \(sources.count) images"
		design(["add"] + sources + ["--board", model.studio.mood?.name ?? "inspiration"]) { _ in
			for path in sources where path.hasPrefix(cache + "/design/") {
				try? FileManager.default.removeItem(atPath: path)
			}
			self.loadDesign()
		}
	}

	func pasted(_ data: Data?) -> String? {
		guard let data, let rep = NSBitmapImageRep(data: data), let png = rep.representation(using: .png, properties: [:]) else { return nil }
		try? FileManager.default.createDirectory(atPath: cache + "/design", withIntermediateDirectories: true)
		let path = cache + "/design/" + UUID().uuidString + ".png"
		return FileManager.default.createFile(atPath: path, contents: png) ? path : nil
	}

	func dropDesign(_ providers: [NSItemProvider]) {
		let group = DispatchGroup()
		let lock = NSLock()
		var sources: [String] = []
		func keep(_ source: String?) {
			guard let source else { return }
			lock.lock()
			sources.append(source)
			lock.unlock()
		}
		for provider in providers {
			group.enter()
			if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
				_ = provider.loadObject(ofClass: URL.self) { url, _ in
					keep(url?.path)
					group.leave()
				}
			} else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
				provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
					keep(self.pasted(data))
					group.leave()
				}
			} else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
				_ = provider.loadObject(ofClass: URL.self) { url, _ in
					keep(url?.absoluteString)
					group.leave()
				}
			} else {
				group.leave()
			}
		}
		group.notify(queue: .main) { self.addDesign(sources) }
	}

	func pasteDesign() {
		let board = NSPasteboard.general
		let urls = (board.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? []).map { $0.isFileURL ? $0.path : $0.absoluteString }
		if !urls.isEmpty {
			addDesign(urls)
		} else if let path = pasted(board.data(forType: .png) ?? board.data(forType: .tiff)) {
			addDesign([path])
		} else if let text = board.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), text.hasPrefix("http") {
			addDesign([text])
		} else {
			model.status = "nothing to paste: no image, file or url on the clipboard"
		}
	}

	func filesDesign() {
		let panel = NSOpenPanel()
		panel.allowsMultipleSelection = true
		panel.canChooseDirectories = false
		panel.allowedContentTypes = [.image]
		panel.message = "Images for the board " + (model.studio.mood?.name ?? "inspiration")
		guard panel.runModal() == .OK else { return }
		addDesign(panel.urls.map(\.path))
	}

	func urlDesign() {
		let text = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard text.hasPrefix("http://") || text.hasPrefix("https://") else {
			model.status = "write the url of the image in the field first"
			return
		}
		model.pulse.draft = ""
		addDesign([text])
	}

	func makeConcept() {
		let name = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !name.isEmpty else {
			model.status = "write the name of the concept in the field first"
			return
		}
		model.pulse.draft = ""
		let studio = model.studio
		design(["concept", name] + (studio.picked.isEmpty ? [] : ["--add", studio.picked.map(String.init).joined(separator: ",")])) { done in
			guard done else { return }
			studio.concept = -1
			self.loadDesign()
		}
	}

	func takeDesign(_ concept: Int, _ image: Int, _ takes: [String]) {
		guard let name = model.studio.concepts.first(where: { $0.id == concept })?.name else { return }
		design(["concept", name, "--take", "\(image)=" + takes.joined(separator: ",")]) { _ in self.loadDesign() }
	}

	func findingDesign(_ id: Int, _ status: String) {
		let studio = model.studio
		let comment = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		model.pulse.draft = ""
		var args = ["finding", String(id), "--status", status]
		if !comment.isEmpty, let pin = studio.pins.first(where: { $0.id == id }) {
			args += ["--text", pin.text + "\nround \(studio.mood?.round ?? pin.round): " + comment]
		}
		design(args) { _ in self.loadDesign() }
	}

	func pinDesign() {
		let studio = model.studio
		let text = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard studio.opened > 0, let region = studio.region, region.width > 0.005, region.height > 0.005 else {
			model.status = "drag a rectangle over the spot on the image first"
			return
		}
		guard !text.isEmpty else {
			model.status = "write the finding in the field first"
			return
		}
		model.pulse.draft = ""
		studio.region = nil
		design(["pin", String(studio.opened), "--x", String(format: "%.4f", region.minX), "--y", String(format: "%.4f", region.minY), "--w", String(format: "%.4f", region.width), "--h", String(format: "%.4f", region.height), "--text", text]) { _ in self.loadDesign() }
	}

	func roundDesign() {
		guard let mood = model.studio.mood else { return }
		let alert = NSAlert()
		alert.messageText = "Start round \(mood.round + 1) of " + mood.name + "?"
		alert.informativeText = "Every finding not resolved becomes unverified and keeps its number; new findings take new numbers."
		alert.addButton(withTitle: "Start")
		alert.addButton(withTitle: "Cancel")
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		design(["round", "--board", mood.name]) { _ in self.loadDesign() }
	}

	func keepDesign() {
		let studio = model.studio
		guard let chosen = studio.concepts.first(where: { $0.chosen }) else {
			model.status = "choose a concept first"
			return
		}
		guard let data = try? JSONSerialization.data(withJSONObject: studio.look.spec(chosen.name)) else { return }
		design(["spec", chosen.name, "--set", String(decoding: data, as: UTF8.self)]) { _ in self.loadDesign() }
	}

	func removeDesign() {
		let studio = model.studio
		guard !studio.picked.isEmpty else { return }
		let alert = NSAlert()
		alert.messageText = "Take \(studio.picked.count) images off " + (studio.mood?.name ?? "the board") + "?"
		alert.informativeText = "They leave the board, every concept that holds them and their findings."
		alert.addButton(withTitle: "Take off")
		alert.addButton(withTitle: "Cancel")
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		let ids = studio.picked.map(String.init)
		studio.picked = []
		studio.opened = 0
		design(["drop"] + ids) { _ in self.loadDesign() }
	}

	func stepDesign(_ down: Bool) {
		let studio = model.studio
		guard studio.count > 0 else { return }
		studio.at = max(0, min(studio.count - 1, studio.at + (down ? 1 : -1)))
		if studio.part == "grid", studio.at < studio.shown.count {
			studio.picked = [studio.shown[studio.at].id]
			if studio.opened > 0 {
				studio.opened = studio.shown[studio.at].id
				studio.region = nil
			}
		}
		if studio.part == "concepts", studio.at < studio.concepts.count {
			studio.concept = studio.concepts[studio.at].id
		}
	}

	func judgeDesign(_ status: String) {
		let studio = model.studio
		let accepted = status == "accepted"
		switch studio.part {
		case "findings":
			guard studio.at >= 0, studio.at < studio.pins.count else { return }
			findingDesign(studio.pins[studio.at].id, accepted ? "resolved" : "present")
			stepDesign(true)
		case "concepts":
			guard studio.at >= 0, studio.at < studio.concepts.count else { return }
			let concept = studio.concepts[studio.at]
			if accepted {
				design(["concept", concept.name, "--choose"]) { _ in self.loadDesign() }
			} else {
				studio.compare.remove(concept.id)
				stepDesign(true)
			}
		default:
			guard studio.at >= 0, studio.at < studio.shown.count else { return }
			let shot = studio.shown[studio.at]
			let note = model.pulse.draft.trimmingCharacters(in: .whitespacesAndNewlines)
			model.pulse.draft = ""
			let name = studio.current?.name ?? "Concept \(studio.concepts.count + 1)"
			let ids = (studio.picked.count > 1 ? studio.picked : [shot.id]).map(String.init).joined(separator: ",")
			design(["concept", name, accepted ? "--add" : "--remove", ids]) { done in
				guard done else { return }
				if note.isEmpty {
					self.loadDesign()
				} else {
					self.design(["note", String(shot.id), note]) { _ in self.loadDesign() }
				}
			}
			stepDesign(true)
		}
	}

	func loadMemory() {
		let recall = model.recall
		recall.busy = "reading every store"
		let cli = NSHomeDirectory() + "/.local/bin/slybar"
		DispatchQueue.global().async {
			func lines(_ args: [String]) -> [[String: Any]] {
				String(decoding: call(cli, ["memory"] + args).out, as: UTF8.self).split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
			}
			let fm = FileManager.default
			var stores = lines(["stores", "--json"]).map { MemoStore(id: $0["store"] as? String ?? "", repo: $0["repo"] as? String ?? "", label: $0["label"] as? String ?? "", rows: $0["rows"] as? Int ?? 0, auto: $0["auto"] as? Bool ?? false, waiting: $0["waiting"] as? Int ?? 0) }.filter { $0.rows > 0 || $0.waiting > 0 }
			let lessons = lines(["candidates", "--json", "--all"]).map { one in
				Lesson(id: (one["store"] as? String ?? "") + "#\(one["id"] as? Int ?? 0)", n: one["id"] as? Int ?? 0, store: one["store"] as? String ?? "", q: one["q"] as? String ?? "", a: one["a"] as? String ?? "", c: one["c"] as? String ?? "",
					k: one["k"] as? [String] ?? [], session: one["session"] as? String ?? "", transcript: one["transcript"] as? String ?? "", turn: one["turn"] as? String ?? "",
					near: (one["near"] as? String ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }.map { ($0["ref"] as? String ?? "") + "  " + ($0["q"] as? String ?? "") },
					status: one["status"] as? String ?? "", ref: one["ref"] as? String ?? "", reason: one["reason"] as? String ?? "", at: one["at"] as? String ?? "")
			}
			let ids = Set(stores.map(\.id))
			var boards: [String: [[String: String]]] = [:]
			for at in stores.indices {
				let link = String(decoding: fm.contents(atPath: stores[at].repo + "/.git") ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
				guard link.hasPrefix("gitdir: "), let cut = link.range(of: "/.git/worktrees/") else { continue }
				let main = String(link[link.index(link.startIndex, offsetBy: 8)..<cut.lowerBound])
				guard ids.contains(main) else { continue }
				let head = String(decoding: fm.contents(atPath: String(link.dropFirst(8)) + "/HEAD") ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
				let branch = head.hasPrefix("ref: refs/heads/") ? String(head.dropFirst(16)) : (stores[at].repo as NSString).lastPathComponent
				let number = String((branch as NSString).lastPathComponent.prefix { $0.isNumber })
				if boards[main] == nil {
					boards[main] = taskRows(main)
				}
				let title = boards[main]?.first { $0["id"] == number }?["title"] ?? ""
				stores[at].parent = main
				stores[at].task = title.isEmpty ? branch : "#" + number + " " + title
			}
			var memos: [Memo] = []
			var ties: [String: [String]] = [:]
			var db: OpaquePointer?
			if sqlite3_open_v2(database, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK {
				sqlite3_busy_timeout(db, 2000)
				each(db, "SELECT source_id, target_kind, target, path FROM links WHERE source_kind = 'record' ORDER BY id") { row in
					ties[row[0], default: []].append(row[1] + "\t" + row[2] + "\t" + row[3])
				}
				each(db, "SELECT coalesce(p.root, 'global'), r.id, r.n, r.t, r.p, r.c, r.k, r.q, r.a, r.s FROM memory_records r LEFT JOIN projects p ON p.id = r.project_id WHERE r.replaced_by IS NULL ORDER BY r.id") { row in
					guard let at = stores.firstIndex(where: { $0.id == row[0] }) else { return }
					let p = row[4].isEmpty ? stores[at].label : row[4]
					stores[at].projects[p, default: 0] += 1
					memos.append(Memo(id: row[0] + "#" + row[2], store: row[0], n: row[2], t: row[3], p: p, c: row[5], k: row[6].split(separator: ",").map(String.init), q: row[7], a: row[8], s: row[9], ties: ties[row[1]] ?? []))
				}
			}
			sqlite3_close(db)
			let sessions = lines(["sessions", "--json", "--all"]).map { one in
				MemoSession(id: (one["store"] as? String ?? "") + "#" + (one["session"] as? String ?? ""), store: one["store"] as? String ?? "", session: one["session"] as? String ?? "", title: one["title"] as? String ?? "",
					rows: one["rows"] as? Int ?? 0, t: one["t"] as? String ?? "", transcript: one["transcript"] as? String ?? "")
			}
			DispatchQueue.main.async {
				recall.stores = stores
				recall.memos = memos
				recall.sessions = sessions
				recall.lessons = lessons
				recall.busy = ""
				if let one = recall.drafted {
					recall.choose(one)
				}
				self.recount()
				if let memo = recall.memo {
					recall.pick(memo)
				}
				recall.seek()
			}
		}
	}

	func seekMemory() {
		let recall = model.recall
		let text = recall.query.trimmingCharacters(in: .whitespaces)
		searched += 1
		let mine = searched
		guard !text.isEmpty else {
			recall.scores = [:]
			if recall.order == "relevance" {
				recall.order = "newest"
			}
			return
		}
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
			guard mine == self.searched else { return }
			self.slybar(["memory", "search", "--json", "--depth", "1", "--top", "500"] + (recall.store.isEmpty ? ["--all"] : ["--store", recall.store]) + [text]) { _, out in
				guard mine == self.searched else { return }
				var scores: [String: Double] = [:]
				for line in out.split(separator: "\n") {
					guard let hit = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let store = hit["store"] as? String, let n = hit["n"] as? String else { continue }
					scores[store + "#" + n] = (hit["s"] as? NSNumber)?.doubleValue ?? 0
				}
				recall.scores = scores
				if recall.order == "newest", !scores.isEmpty {
					recall.order = "relevance"
				}
			}
		}
	}

	func saveMemory() {
		let recall = model.recall
		let q = recall.q.trimmingCharacters(in: .whitespacesAndNewlines)
		let a = recall.a.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !q.isEmpty, !a.isEmpty else {
			model.status = "a record needs a question and an answer"
			return
		}
		if recall.adding {
			guard !recall.store.isEmpty else {
				model.status = "pick the repo on the left to store into"
				return
			}
			let store = recall.store
			slybar(["memory", "store", "--store", store, "--q", q, "--a", a, "--k", recall.k] + (recall.c.isEmpty ? [] : ["--c", recall.c])) { code, out in
				let said = out.split(separator: "\n").first.map(String.init) ?? ""
				self.model.status = code == 0 ? said : "slybar memory store refused the record"
				guard code == 0 else { return }
				if let ref = said.split(separator: " ").dropFirst().first, said.hasPrefix("Recorded: ") {
					recall.picked = store + "#" + ref.dropFirst()
				}
				recall.adding = false
				self.loadMemory()
			}
			return
		}
		guard let memo = recall.memo else { return }
		slybar(["memory", "update", memo.n, "--store", memo.store, "--q", q, "--a", a, "--c", recall.c, "--k", recall.k]) { code, out in
			let said = out.split(separator: "\n").first.map(String.init) ?? ""
			self.model.status = code == 0 ? said : "slybar memory update refused the change"
			guard code == 0 else { return }
			let words = said.split(separator: " ")
			if words.count > 3 {
				recall.picked = memo.store + "#" + words[3].dropFirst()
			}
			self.loadMemory()
		}
	}

	func dropMemory() {
		let recall = model.recall
		guard let memo = recall.memo else { return }
		slybar(["memory", "drop", memo.n, "--store", memo.store, "--why", "dropped in Slyed"]) { code, out in
			self.model.status = code == 0 ? (out.split(separator: "\n").first.map(String.init) ?? "") : "slybar memory drop refused"
			guard code == 0 else { return }
			recall.picked = ""
			self.loadMemory()
		}
	}

	func alignMemory() {
		let recall = model.recall
		guard let store = recall.stores.first(where: { $0.id == recall.store }) else {
			model.status = "pick the repo on the left to align"
			return
		}
		let alert = NSAlert()
		alert.messageText = "Align " + recall.short(store.label) + "?"
		alert.informativeText = "The judge reads all \(store.rows) rows, rewrites each by its rules and drops what is uncertain, contradicted by a later row, restated or about another repo. What it drops is kept in the run folder it names."
		alert.addButton(withTitle: "Align")
		alert.addButton(withTitle: "Cancel")
		guard alert.runModal() == .alertFirstButtonReturn else { return }
		recall.busy = "aligning " + recall.short(store.label)
		slybar(["memory", "review", store.id]) { code, out in
			recall.busy = ""
			self.model.status = code == 0 ? (out.split(separator: "\n").last.map(String.init) ?? "") : "slybar memory review did not finish"
			self.loadMemory()
		}
	}

	func decideLesson(_ verb: String, _ ref: String) {
		let recall = model.recall
		guard let one = recall.drafted else { return }
		var args = ["memory", verb, "d\(one.n)", "--store", one.store]
		if verb == "supersede" {
			args.insert(ref, at: 3)
		}
		if verb == "reject" {
			args += ["--why", recall.why.trimmingCharacters(in: .whitespacesAndNewlines)]
		} else {
			args += ["--q", recall.q.trimmingCharacters(in: .whitespacesAndNewlines), "--a", recall.a.trimmingCharacters(in: .whitespacesAndNewlines), "--c", recall.c, "--k", recall.k]
		}
		slybar(args) { code, out in
			self.model.status = code == 0 ? (out.split(separator: "\n").last.map(String.init) ?? "") : "slybar memory " + verb + " refused d\(one.n)"
			guard code == 0 else { return }
			self.loadMemory()
		}
	}

	func autoMemory(_ on: Bool) {
		let recall = model.recall
		guard let store = recall.stores.first(where: { $0.id == recall.store }) else {
			model.status = "pick the repo on the left first"
			return
		}
		slybar(["memory", "auto", on ? "on" : "off", "--store", store.id]) { code, out in
			self.model.status = code == 0 ? out.trimmingCharacters(in: .whitespacesAndNewlines) : "slybar memory auto refused"
			self.loadMemory()
		}
	}

	func openTurn() {
		guard let one = model.recall.drafted, !one.transcript.isEmpty else { return }
		let wanted = "\"uuid\":\"" + one.turn + "\""
		DispatchQueue.global().async {
			let text = String(decoding: FileManager.default.contents(atPath: one.transcript) ?? Data(), as: UTF8.self)
			let line = one.turn.isEmpty ? nil : text.split(separator: "\n", omittingEmptySubsequences: false).firstIndex { $0.contains(wanted) }.map { $0 + 1 }
			DispatchQueue.main.async {
				self.model.memoryOpen = false
				self.model.jump(one.transcript, line)
			}
		}
	}

	func recount() {
		let top = self.top
		guard !top.isEmpty else { return }
		DispatchQueue.global().async {
			var db: OpaquePointer?
			var waiting = 0
			if sqlite3_open_v2(database, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK {
				sqlite3_busy_timeout(db, 2000)
				each(db, "SELECT count(*) FROM memory_candidates WHERE project_id = (SELECT id FROM projects WHERE root = ?) AND status = 'waiting'", [top]) { waiting = Int($0[0]) ?? 0 }
			}
			sqlite3_close(db)
			DispatchQueue.main.async {
				if self.model.drafted != waiting {
					self.model.drafted = waiting
				}
			}
		}
	}

	func recheck() {
		guard !model.plan.isEmpty, writing == 0, stamp(model.plan) > stamped else { return }
		load(plan: model.plan)
		model.status = "the plan changed on disk and was read again"
	}

	func persist(_ also: (inout [String: Any]) -> Void = { _ in }) {
		guard !model.plan.isEmpty else { return }
		if writing == 0, stamp(model.plan) > stamped, let data = FileManager.default.contents(atPath: model.plan), let read = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
			body = read
		}
		let entry = { (note: Note) -> [String: Any] in
			var item: [String: Any] = ["text": note.text]
			if note.side != "plan" {
				item["side"] = note.side
			}
			if note.side == "base" || note.side == "proposed" {
				item["line"] = note.line
				item["end"] = note.end
			}
			if note.question {
				item["question"] = true
			}
			if !note.answer.isEmpty {
				item["answer"] = note.answer
			}
			if note.change >= 0 {
				item["change"] = note.change + 1
			}
			if note.sent {
				item["sent"] = true
			}
			if !note.status.isEmpty {
				item["status"] = note.status
			}
			return item
		}
		var raw = body["changes"] as? [[String: Any]] ?? []
		for step in model.steps where step.id < raw.count {
			raw[step.id]["status"] = step.status
			raw[step.id]["comments"] = step.notes.map(entry) + model.hunks.filter { $0.change == step.id && $0.status != "pending" }.map { entry(Note(id: $0.id, side: $0.side, line: $0.line, end: $0.end, text: $0.text, sent: $0.sent, status: $0.status)) }
		}
		body["changes"] = raw
		body["comments"] = model.remarks.map(entry)
		if !model.questions.isEmpty {
			body["questions"] = model.questions.map { ["label": $0.label, "task": $0.task, "kind": $0.kind, "domain": $0.domain, "title": $0.title, "text": $0.text, "status": $0.status, "answer": $0.answer] as [String: Any] }
		}
		also(&body)
		let plan = model.plan
		let body = self.body
		writing += 1
		writer.async {
			var failed = "the plan is not json"
			if let data = try? JSONSerialization.data(withJSONObject: body, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
				do {
					try data.write(to: URL(fileURLWithPath: plan), options: .atomic)
					failed = ""
				} catch {
					failed = error.localizedDescription
				}
			}
			let written = self.stamp(plan)
			DispatchQueue.main.async {
				self.writing -= 1
				if !failed.isEmpty {
					self.model.status = "the plan was not saved: " + failed
				} else if self.model.plan == plan {
					self.stamped = written
				}
			}
		}
	}

	func stash() {
		if model.dirty.contains(model.file), pad.path == model.file {
			drafts[model.file] = pad.string
		}
	}

	func fill(_ hunks: [Hunk], _ paths: [String], _ sections: [Sheet.Section], _ view: String) {
		sheet.settle(false)
		sheet.editable = false
		sheet.hunks = hunks
		sheet.paths = paths
		sheet.sections = sections
		sheet.view = view
		sheet.digits = String(hunks.reduce(0) { max($0, $1.rows.last?["a"] as? Int ?? 0, $1.rows.last?["b"] as? Int ?? 0) }).count
		sheet.opened = []
		sheet.pairs = [:]
		sheet.cuts = [:]
		sheet.dents = [:]
		sheet.inked.removeAllObjects()
		sheet.current = -1
		sheet.shift = 0
		sheet.others = []
		sheet.notes = [:]
		sheet.chosen = nil
		sheet.fog = false
	}

	func lay(_ left: String, _ right: String, _ path: String, _ view: String) {
		loading += 1
		let mine = loading
		let name = (path as NSString).lastPathComponent
		spread = ""
		let step = Step(id: 0, title: name, why: "", path: path, proposed: right, base: left, status: "pending", notes: [])
		DispatchQueue.global(qos: .userInitiated).async {
			let found = self.trim(self.split([step]), path)
			DispatchQueue.main.async {
				guard mine == self.loading else { return }
				self.cuts = found
				self.fill(found, [path], [Sheet.Section(title: name, detail: self.model.short(path), added: found.reduce(0) { $0 + $1.added }, removed: found.reduce(0) { $0 + $1.removed }, ids: Array(found.indices))], view)
				self.sheet.fog = self.fogged
				self.fogged = false
				self.sheet.focus(0)
				self.model.sheeted = true
				self.model.region = found.isEmpty ? "no differences" : "region 1 of \(found.count)"
			}
		}
	}

	func sign(_ hunk: Hunk) -> String {
		hunk.rows.filter { $0["t"] as? String != " " }.map { ($0["t"] as? String ?? "") + ($0["s"] as? String ?? "") }.joined(separator: "\n")
	}

	func trim(_ found: [Hunk], _ path: String) -> [Hunk] {
		found.filter { !kept.contains(path + sign($0)) }.enumerated().map { n, old in
			var hunk = Hunk(id: n, change: old.change, part: n + 1, side: old.side, line: old.line, end: old.end, rows: old.rows)
			hunk.added = old.added
			hunk.removed = old.removed
			hunk.pairs = old.pairs
			return hunk
		}
	}

	func contrast() {
		guard model.diff || model.sides, model.tracked || !model.proposal.isEmpty, let original, pad.path == model.file else {
			if model.step < 0, model.comparing.isEmpty {
				model.sheeted = false
			}
			model.twinned = false
			pad.changes = []
			pad.tint()
			pad.gutter?.needsDisplay = true
			return
		}
		let path = model.file
		let dir = cache + "/diff"
		let name = (path as NSString).lastPathComponent
		try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		try? original.write(toFile: dir + "/base." + name, atomically: true, encoding: .utf8)
		var right = path
		if model.dirty.contains(path) || !model.proposal.isEmpty {
			right = dir + "/now." + name
			try? pad.string.write(toFile: right, atomically: true, encoding: .utf8)
		}
		model.sheeted = false
		model.twinned = model.sides
		if model.sides, mirrored != path {
			twin.load(dir + "/base." + name, original)
			twin.ext = pad.ext
			twin.wrap(false)
			twin.tint()
			mirrored = path
		}
		marking += 1
		let mine = marking
		let step = Step(id: 0, title: name, why: "", path: path, proposed: right, base: dir + "/base." + name, status: "pending", notes: [])
		DispatchQueue.global(qos: .userInitiated).async {
			let found = self.trim(self.split([step]), path)
			DispatchQueue.main.async {
				guard mine == self.marking, self.pad.path == path else { return }
				self.cuts = found
				self.pad.changes = found.map { hunk in
					let plus = hunk.rows.filter { $0["t"] as? String == "+" }.compactMap { $0["b"] as? Int }
					if let first = plus.first, let last = plus.last {
						return (first, last, hunk.id, false)
					}
					let at = hunk.rows.firstIndex { $0["t"] as? String == "-" } ?? 0
					let after = hunk.rows[at...].first { $0["t"] as? String == " " }?["b"] as? Int ?? self.pad.starts.count
					return (after, after, hunk.id, true)
				}
				self.pad.tint()
				self.pad.gutter?.needsDisplay = true
				self.twin.changes = found.compactMap { hunk in
					let minus = hunk.rows.filter { $0["t"] as? String == "-" }.compactMap { $0["a"] as? Int }
					return minus.first.map { ($0, minus.last ?? $0, hunk.id, false) }
				}
				self.twin.tint()
				self.twin.gutter?.needsDisplay = true
				self.model.region = found.isEmpty ? "no differences" : "\(found.count) " + (found.count == 1 ? "change" : "changes")
			}
		}
	}

	func resolve(_ id: Int, _ revert: Bool) {
		guard id >= 0, id < cuts.count, pad.path == model.file else { return }
		let hunk = cuts[id]
		guard revert else {
			kept.insert(model.file + sign(hunk))
			contrast()
			return
		}
		let plus = hunk.rows.filter { $0["t"] as? String == "+" }.compactMap { $0["b"] as? Int }
		let old = hunk.rows.filter { $0["t"] as? String == "-" }.compactMap { $0["s"] as? String }
		let size = (pad.string as NSString).length
		if let first = plus.first, let last = plus.last {
			let from = pad.span(first)
			let to = pad.span(last)
			var range = NSRange(location: from.location, length: to.location + to.length - from.location)
			if old.isEmpty {
				range.length = min(size - range.location, range.length + 1)
			}
			pad.put(range, old.joined(separator: "\n"))
		} else {
			let at = hunk.rows.firstIndex { $0["t"] as? String == "-" } ?? 0
			if let after = hunk.rows[at...].first(where: { $0["t"] as? String == " " })?["b"] as? Int {
				pad.put(NSRange(location: pad.span(after).location, length: 0), old.joined(separator: "\n") + "\n")
			} else {
				pad.put(NSRange(location: size, length: 0), (pad.string.hasSuffix("\n") || size == 0 ? "" : "\n") + old.joined(separator: "\n") + "\n")
			}
		}
		model.dirty.insert(model.file)
		win.isDocumentEdited = true
		contrast()
	}

	func pretty() {
		let path = model.file
		let text = pad.string
		DispatchQueue.global(qos: .userInitiated).async {
			let task = Process()
			let feed = Pipe()
			let out = Pipe()
			task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
			task.arguments = ["prettier", "--stdin-filepath", path]
			task.environment = tools()
			task.standardInput = feed
			task.standardOutput = out
			task.standardError = FileHandle.nullDevice
			var made = ""
			if (try? task.run()) != nil {
				DispatchQueue.global().async {
					feed.fileHandleForWriting.write(Data(text.utf8))
					feed.fileHandleForWriting.closeFile()
				}
				made = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
				task.waitUntilExit()
				if task.terminationStatus != 0 {
					made = ""
				}
			}
			DispatchQueue.main.async {
				guard !made.isEmpty, made != text, self.pad.string == text, self.pad.path == path else {
					self.model.status = "nothing to format"
					return
				}
				self.pad.put(NSRange(location: 0, length: (text as NSString).length), made, NSRange(location: 0, length: 0))
				self.model.status = "formatted"
			}
		}
	}

	func kind(_ path: String) -> String {
		let name = (path as NSString).lastPathComponent.lowercased()
		let last = name.contains(".") ? (name as NSString).pathExtension : name
		return "zoom.code." + (last.filter { $0.isLetter || $0.isNumber || "_+-".contains($0) }.isEmpty ? "plain" : last.filter { $0.isLetter || $0.isNumber || "_+-".contains($0) })
	}

	func scale(_ scale: Double) {
		model.pulse.zoom = scale
		guard abs(sheet.scale - scale) > 0.001 else { return }
		sheet.scale = scale
		sheet.measure()
		sheet.arrange()
		pad.size(scale)
		twin.size(scale)
	}

	func keep(_ key: String, _ value: Double) {
		let path = NSHomeDirectory() + "/.slycbar/settings.json"
		var stored = FileManager.default.contents(atPath: path).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
		stored[key] = NSDecimalNumber(string: String(format: "%.2f", min(3, max(0.5, value))))
		try? FileManager.default.createDirectory(atPath: NSHomeDirectory() + "/.slycbar", withIntermediateDirectories: true)
		try? JSONSerialization.data(withJSONObject: stored, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: path), options: .atomic)
	}

	func count() {
		let text = pad.string
		let whole = text as NSString
		guard whole.length < 2000000 else {
			tally = []
			return
		}
		let all = NSRange(location: 0, length: whole.length)
		func n(_ pattern: String) -> Int {
			(try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]))?.numberOfMatches(in: text, range: all) ?? 0
		}
		var out: [String] = []
		func add(_ count: Int, _ label: String) {
			if count > 0 {
				out.append("\(count) " + label)
			}
		}
		let words = n("\\S+")
		out.append("\(words) words")
		let ext = pad.ext
		if ["md", "markdown", "mdx", "txt", "text"].contains(ext) {
			add(n("^#{1,6}\\s"), "headings")
			add(n("\\]\\("), "links")
			add(n("^```") / 2, "code blocks")
			out.append("\(max(1, Int((Double(words) / 220).rounded(.up)))) min read")
		} else if ["json", "jsonl", "jsonc"].contains(ext) {
			add(n("\"(?:[^\"\\\\]|\\\\.)*\"\\s*:"), "keys")
			add(n("\\["), "arrays")
		} else if ["css", "scss", "less"].contains(ext) {
			add(n("\\{"), "rules")
			add(n("--[\\w-]+\\s*:"), "variables")
			add(n("@media"), "media queries")
		} else if ["html", "htm", "vue", "svelte", "xml", "svg"].contains(ext) {
			add(n("<[a-zA-Z][^>]*>"), "tags")
			add(n("(?i)<script\\b"), "scripts")
			add(n("(?i)<style\\b"), "styles")
		} else if ["yaml", "yml", "toml", "ini", "env", "conf", "cfg", "properties"].contains(ext) {
			add(n("^\\s*[\\w.\"'-]+\\s*[:=]"), "keys")
			add(n("^\\s*\\[[^\\]]+\\]"), "sections")
		} else {
			add(n("\\b(function|func|fn|def|sub|proc)\\b|=>"), "functions")
			add(n("\\b(const|let|var|val|local|my)\\s+[\\w$]+"), "variables")
			add(n("\\b(class|struct|interface|enum|trait|protocol)\\s+\\w+"), "types")
			add(n("^\\s*(import|from|use|require|#include|source|package)\\b"), "imports")
		}
		add(n("\\b(TODO|FIXME|XXX|HACK)\\b"), "todos")
		tally = out
	}

	func compare(_ left: String, _ right: String) {
		stash()
		model.step = -1
		model.hunk = -1
		model.comparing = model.short(left) + " ↔ " + model.short(right)
		model.region = ""
		displayed = false
		model.file = right
		model.media = ""
		model.tracked = false
		model.diff = false
		model.sides = true
		win.title = (left as NSString).lastPathComponent + " ↔ " + (right as NSString).lastPathComponent
		lay(left, right, right, "sides")
		fogged = true
	}

	func leave() {
		model.sheeted = false
		let path = model.file
		let pairing = model.step >= 0 || !model.comparing.isEmpty
		if model.comparing.isEmpty {
			model.plan = ""
			model.heading = ""
			model.steps = []
			model.remarks = []
			model.phase = ""
			model.round = 1
			model.folder = ""
			model.pulse.draft = ""
			model.hunks = []
			model.questions = []
			model.question = -1
			body = [:]
		}
		model.step = -1
		model.hunk = -1
		model.comparing = ""
		model.region = ""
		guard pairing else { return }
		model.sides = false
		if FileManager.default.fileExists(atPath: path) {
			show(path, record: false)
		} else {
			model.file = ""
			model.tracked = false
			stage("", "", "", "")
		}
	}

	func trace(_ path: String) {
		let agents = model.agents
		let home = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude"
		let draft = drafts[path]
		let who = reading
		reading = ""
		DispatchQueue.global(qos: .utility).async {
			let text = draft ?? self.decode(path)
			let fm = FileManager.default
			let clock = ISO8601DateFormatter()
			clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
			let shown = DateFormatter()
			shown.dateFormat = "d MMM HH:mm"
			let count = text.components(separatedBy: "\n").count
			var found: [[String: Any]] = []
			for agent in agents where !agent.sid.isEmpty {
				for project in (try? fm.contentsOfDirectory(atPath: home + "/projects")) ?? [] {
					guard let handle = FileHandle(forReadingAtPath: home + "/projects/" + project + "/" + agent.sid + ".jsonl") else { continue }
					let size = handle.seekToEndOfFile()
					handle.seek(toFileOffset: size > 2000000 ? size - 2000000 : 0)
					let body = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
					handle.closeFile()
					for line in body.split(separator: "\n") where line.contains(path) && line.contains("\"tool_use\"") {
						guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
						let when = (entry["timestamp"] as? String).flatMap { clock.date(from: $0) }.map { shown.string(from: $0) } ?? ""
						for block in (entry["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] {
							guard block["type"] as? String == "tool_use", let input = block["input"] as? [String: Any], input["file_path"] as? String == path, let tool = block["name"] as? String else { continue }
							if tool == "Read" {
								let from = max(1, input["offset"] as? Int ?? 1)
								found.append(["from": from, "to": min(count, from + (input["limit"] as? Int ?? 2000) - 1), "act": "read", "who": agent.name, "when": when])
							} else if tool == "Write" {
								found.append(["from": 1, "to": count, "act": "wrote", "who": agent.name, "when": when])
							} else if tool == "Edit", let new = input["new_string"] as? String, !new.isEmpty, let hit = text.range(of: new) {
								let from = text[..<hit.lowerBound].components(separatedBy: "\n").count
								found.append(["from": from, "to": from + new.components(separatedBy: "\n").count - 1, "act": "edited", "who": agent.name, "when": when])
							}
						}
					}
					break
				}
			}
			DispatchQueue.main.async {
				guard self.model.file == path else { return }
				self.pad.traced = Array(found.suffix(400))
				self.pad.gutter?.needsDisplay = true
				if !who.isEmpty, let read = found.last(where: { $0["act"] as? String == "read" && $0["who"] as? String == who }), let line = read["from"] as? Int {
					self.pad.show(line, 0)
				}
			}
		}
	}

	func tune() {
		let path = NSHomeDirectory() + "/.slycbar/settings.json"
		let changed = stamp(path)
		guard ready, changed != tuned else { return }
		tuned = changed
		let given = FileManager.default.contents(atPath: path).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
		pad.tracing = given["traces"] as? Bool != false
		for (name, usual) in [("accept", "cmd+return"), ("reject", "opt+return"), ("ask", "ctrl+return")] {
			chords[name] = chord(given[name] as? String ?? usual) ?? chord(usual)
		}
		zooms = given.filter { $0.key.hasPrefix("zoom.") }.compactMapValues { ($0 as? NSNumber)?.doubleValue }
		model.splits = given.filter { $0.key.hasPrefix("split.") }.compactMapValues { ($0 as? NSNumber)?.doubleValue }
		sheet.split = model.splits["split.review"] ?? 0.5
		sheet.needsDisplay = true
		pad.tints = ["read", "edited", "wrote"].enumerated().map { n, key in (given[key] as? String).flatMap { Int($0.dropFirst(), radix: 16) } ?? [0x56a8f5, 0xef8221, 0x6aab73][n] }
		pad.gutter?.needsDisplay = true
		model.hidden = Set(["agents", "meters", "stats", "warp", "chat"].filter { given[$0] as? Bool == false })
		model.graph = given["graph"] as? Bool == true
		model.drawing = given["drawing"] as? Bool == true
		if let hex = given["accent"] as? String, hex.count == 7, let rgb = Int(hex.dropFirst(), radix: 16) {
			Ink.accent = Color(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
		} else {
			Ink.accent = Color(red: 0.706, green: 0.388, blue: 0.184)
		}
		let kept = UserDefaults.standard
		if kept.double(forKey: "width") == 0, let wide = (given["width"] as? NSNumber)?.doubleValue {
			model.width = min(900, max(140, wide))
		}
		if kept.double(forKey: "scale") == 0, let scale = (given["scale"] as? NSNumber)?.doubleValue {
			model.scale = min(2, max(0.7, scale))
		}
		if kept.double(forKey: "zoom") == 0, let zoom = (given["zoom"] as? NSNumber)?.doubleValue {
			model.zoomed = min(3, max(0.5, zoom))
			scale(zooms[kind(model.file)] ?? model.zoomed * 0.8)
		}
		model.objectWillChange.send()
	}

	func decode(_ path: String) -> String {
		guard let data = FileManager.default.contents(atPath: path) else { return "" }
		return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
	}

	func propose() {
		guard let proposal = proposals.first else { return }
		let name = (proposal.path as NSString).lastPathComponent
		model.proposal = name
		stash()
		before = model.file
		held = model.dirty.contains(proposal.path)
		displayed = true
		loading += 1
		original = FileManager.default.fileExists(atPath: proposal.path) ? decode(proposal.path) : ""
		model.file = proposal.path
		model.media = ""
		model.preview = false
		model.tracked = false
		model.diff = true
		model.sides = false
		model.sheeted = false
		win.title = name
		pad.load(proposal.path, proposal.contents)
		count()
		contrast()
	}

	func restore(_ path: String, _ expected: String?, _ left: Int) {
		model.sheeted = false
		model.diff = false
		model.proposal = ""
		model.sides = false
		if !held {
			model.dirty.remove(path)
			drafts[path] = nil
		}
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
			guard self.model.proposal.isEmpty else { return }
			if !self.proposals.isEmpty {
				self.propose()
				return
			}
			if let expected, left > 0, self.decode(path) != expected {
				self.restore(path, expected, left - 1)
				return
			}
			let target = FileManager.default.fileExists(atPath: path) ? path : self.before
			if FileManager.default.fileExists(atPath: target) {
				self.show(target, record: false)
			} else {
				self.model.file = ""
				self.model.tracked = false
				self.stage("", "", "", "")
			}
		}
	}

	func decide(_ accepted: Bool) {
		guard !model.proposal.isEmpty, !proposals.isEmpty else { return }
		let proposal = proposals.removeFirst()
		guard accepted else {
			proposal.answer([["type": "text", "text": "DIFF_REJECTED"]])
			restore(proposal.path, nil, 0)
			return
		}
		let saved = displayed && pad.path == proposal.path ? pad.string : proposal.contents
		proposal.answer([["type": "text", "text": "FILE_SAVED"], ["type": "text", "text": saved]])
		restore(proposal.path, saved, 8)
	}

	func withdraw(_ match: (Proposal) -> Bool) {
		guard let first = proposals.first else { return }
		let shown = !model.proposal.isEmpty && match(first)
		proposals.removeAll(where: match)
		if shown {
			restore(first.path, nil, 0)
		}
	}

	func report(_ path: String, _ uri: String) -> [String: Any] {
		["uri": uri, "diagnostics": (diagnostics[path] ?? []).map { d -> [String: Any] in
			["message": d["message"] as? String ?? "", "severity": ["Error", "Warning", "Info", "Hint"][min(3, max(0, (d["severity"] as? Int ?? 1) - 1))],
				"range": d["range"] ?? [:] as [String: Any], "source": d["source"] ?? NSNull(), "code": d["code"] ?? NSNull()]
		}]
	}

	func tool(_ name: String, _ args: [String: Any], _ client: ObjectIdentifier, _ answer: @escaping ([[String: Any]]?) -> Void) {
		func text(_ value: String) -> [[String: Any]] { [["type": "text", "text": value]] }
		switch name {
		case "openDiff":
			guard let path = args["new_file_path"] as? String ?? args["old_file_path"] as? String, let contents = args["new_file_contents"] as? String else {
				answer(text("DIFF_REJECTED"))
				return
			}
			proposals.append(Proposal(tab: args["tab_name"] as? String ?? path, path: path, contents: contents, client: client, answer: answer))
			if model.proposal.isEmpty, proposals.count == 1 {
				propose()
			}
		case "close_tab":
			let tab = args["tab_name"] as? String ?? ""
			withdraw { $0.tab == tab && $0.client == client }
			answer(text("TAB_CLOSED"))
		case "closeAllDiffTabs":
			let count = proposals.filter { $0.client == client }.count
			withdraw { $0.client == client }
			answer(text("CLOSED_\(count)_DIFF_TABS"))
		case "getDiagnostics":
			var list: [[String: Any]] = []
			if let uri = args["uri"] as? String {
				let raw = uri.hasPrefix("file://") ? String(uri.dropFirst(7)) : uri
				let path = FileManager.default.fileExists(atPath: raw) ? raw : raw.removingPercentEncoding ?? raw
				if diagnostics[path] != nil {
					list = [report(path, uri)]
				}
			} else {
				list = diagnostics.keys.sorted().filter { !(diagnostics[$0] ?? []).isEmpty }.map { report($0, "file://" + $0) }
			}
			let data = (try? JSONSerialization.data(withJSONObject: list)) ?? Data("[]".utf8)
			answer(text(String(decoding: data, as: UTF8.self)))
		default:
			answer(nil)
		}
	}

	func select(_ path: String, _ cursor: String) {
		guard !ide.clients.isEmpty, model.proposal.isEmpty, !path.isEmpty, path + cursor != spotted else { return }
		spotted = path + cursor
		let fileUrl = URL(fileURLWithPath: path).absoluteString
		guard cursor.contains(" selected") else {
			let at = cursor.firstMatch(of: #/Ln (\d+), Col (\d+)/#)
			let position: [String: Any] = ["line": (at.flatMap { Int($0.1) } ?? 1) - 1, "character": (at.flatMap { Int($0.2) } ?? 1) - 1]
			ide.notify("selection_changed", ["selection": ["start": position, "end": position, "isEmpty": true] as [String: Any], "text": "", "filePath": path, "fileUrl": fileUrl])
			return
		}
		do {
			let spot = self.pad.spot()
			let from = spot.line
			let to = spot.end
			let text = spot.text
			let last = text.components(separatedBy: "\n").last?.utf16.count ?? 0
			self.ide.notify("selection_changed", ["selection": ["start": ["line": from - 1, "character": 0], "end": ["line": to - 1, "character": last], "isEmpty": false] as [String: Any], "text": text, "filePath": path, "fileUrl": fileUrl])
		}
	}

	@objc func mention(_ sender: Any?) {
		let path = model.file
		guard !path.isEmpty else { return }
		guard !ide.clients.isEmpty else {
			model.status = "Claude Code is not connected, run /ide in a session"
			return
		}
		do {
			let spot = self.pad.spot()
			let from = spot.line
			let to = spot.end
			self.ide.notify("at_mentioned", ["filePath": path, "lineStart": from - 1, "lineEnd": to - 1])
			self.model.status = "mentioned to Claude Code"
		}
	}

	func applicationWillTerminate(_ notification: Notification) {
		ide.stop()
	}

	func refresh() {
		let root = model.root
		guard !root.isEmpty else { return }
		DispatchQueue.global().async {
			let found = git(root, ["rev-parse", "--show-toplevel"])
			let top = found.code == 0 ? String(decoding: found.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : ""
			var ignored: [String] = []
			var marks: [String: String] = [:]
			var counts: [String: (Int, Int)] = [:]
			if !top.isEmpty {
				let parts = String(decoding: git(top, ["status", "--porcelain=v1", "-z", "--ignored"]).out, as: UTF8.self).split(separator: "\0").map(String.init)
				var skip = false
				for part in parts {
					if skip {
						skip = false
						continue
					}
					guard part.count > 3 else { continue }
					let code = String(part.prefix(2))
					var path = top + "/" + part.dropFirst(3)
					if path.hasSuffix("/") {
						path.removeLast()
					}
					if code == "!!" {
						ignored.append(path)
					} else {
						marks[path] = code == "??" ? "?" : code.trimmingCharacters(in: .whitespaces).prefix(1).description
					}
					skip = code.hasPrefix("R") || code.hasPrefix("C")
				}
			}
			if !top.isEmpty {
				for line in String(decoding: git(top, ["diff", "--numstat", "HEAD"]).out, as: UTF8.self).split(separator: "\n") {
					let parts = line.split(separator: "\t", maxSplits: 2)
					if parts.count == 3, let added = Int(parts[0]), let removed = Int(parts[1]) {
						counts[top + "/" + parts[2]] = (added, removed)
					}
				}
			}
			DispatchQueue.main.async {
				self.top = top
				self.model.top = top
				self.model.ignored = ignored
				self.model.marks = marks
				self.model.counts = counts
				self.model.kids = [:]
				self.recount()
				self.loadStanding()
			}
		}
	}

	func base(_ path: String, _ ref: String) -> String? {
		let dir = (path as NSString).deletingLastPathComponent
		let shown = git(dir, ["show", ref + ":./" + (path as NSString).lastPathComponent])
		return shown.code == 0 ? String(data: shown.out, encoding: .utf8) : nil
	}

	func root(for path: String) -> String {
		top.isEmpty || !path.hasPrefix(top + "/") ? (path as NSString).deletingLastPathComponent : top
	}

	func settle(_ path: String, _ text: String) {
		servers.with(path, root(for: path)) { server, language in
			server?.when { server?.sync(path, language, text) }
		}
	}

	func show(_ path: String, record: Bool = true) {
		var isDir: ObjCBool = false
		guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return }
		if isDir.boolValue {
			model.adopt(path)
			refresh()
			return
		}
		if record || model.file != path {
			model.boardOpen = false
			model.kitOpen = false
			model.memoryOpen = false
			model.screen = ""
		}
		let was = here(model.root)
		let moved = model.file != path || model.step >= 0 || !model.comparing.isEmpty
		if model.step >= 0 || !model.comparing.isEmpty {
			model.step = -1
			model.hunk = -1
			model.comparing = ""
			model.region = ""
			model.sides = false
		}
		displayed = false
		if record, moved {
			self.record(was)
		}
		model.recent.removeAll { $0 == path }
		model.recent.insert(path, at: 0)
		model.recent = Array(model.recent.prefix(30))
		anchor(path)
		let load = {
			let ext = (path as NSString).pathExtension.lowercased()
			let media = ["mp4", "mov", "m4v", "webm"].contains(ext) ? "video" : ["mp3", "m4a", "wav", "aac", "flac", "ogg", "aiff"].contains(ext) ? "audio" : ["png", "jpg", "jpeg", "gif", "webp", "heic", "bmp", "tiff", "ico", "icns"].contains(ext) ? "image" : ext == "pdf" ? "pdf" : ""
			let draft = self.drafts[path]
			let ref = self.model.base
			self.loading += 1
			let mine = self.loading
			DispatchQueue.global(qos: .userInitiated).async {
				let text = media.isEmpty ? draft ?? self.decode(path) : ""
				let original = media.isEmpty ? self.base(path, ref) : nil
				DispatchQueue.main.async {
					guard mine == self.loading else { return }
					self.model.status = ""
					self.original = original
					self.mirrored = ""
					self.model.file = path
					self.model.media = media
					self.model.tracked = original != nil
					self.model.sheeted = false
					self.win.title = (path as NSString).lastPathComponent
					self.win.representedURL = URL(fileURLWithPath: path)
					let kind = !media.isEmpty ? "" : ["md", "markdown", "mdx"].contains(ext) ? "markdown" : ["html", "htm"].contains(ext) ? "html" : ext == "svg" ? "svg" : ""
					self.model.preview = !kind.isEmpty
					let canvas = path.hasSuffix(".draw.svg") ? "drawing" : ""
					self.model.canvas = canvas
					if !canvas.isEmpty {
						self.model.mode = "canvas"
					} else if self.model.mode == "canvas" {
						self.model.mode = "both"
					}
					if media.isEmpty {
						self.pad.load(path, text)
						self.scale(self.zooms[self.kind(path)] ?? (self.model.zoomed * 0.8))
						self.count()
						if Sheet.lingo[self.pad.ext] == nil, !Sheet.keyed.contains(self.pad.ext), !Sheet.hashed.contains(self.pad.ext), !["md", "markdown", "mdx", "txt", "log", "html", "htm", "css", "scss", "less", "xml", "svg", "plist", "csv", "tsv"].contains(self.pad.ext) {
							note("unknown.log", self.pad.ext + " generic " + path)
						}
						self.win.isDocumentEdited = self.model.dirty.contains(path)
						self.settle(path, text)
						self.trace(path)
						self.contrast()
						if let line = self.pending {
							self.pad.show(line, self.pendingEnd ?? 0)
							self.pending = nil
							self.pendingEnd = nil
						} else {
							self.win.makeFirstResponder(self.pad)
						}
					}
					self.stage(path, kind.isEmpty ? "" : text, kind, media)
					self.refresh()
				}
			}
		}
		stash()
		load()
	}

	@objc func save(_ sender: Any?) {
		let path = model.file
		guard !path.isEmpty, pad.path == path else { return }
		guard model.step < 0, model.comparing.isEmpty, model.proposal.isEmpty else {
			model.status = "a review or comparison is read only"
			return
		}
		do {
			try pad.string.write(toFile: path, atomically: true, encoding: .utf8)
		} catch {
			model.status = "not saved: " + error.localizedDescription
			return
		}
		model.dirty.remove(path)
		drafts[path] = nil
		win.isDocumentEdited = false
		servers.with(path, root(for: path)) { server, _ in
			server?.when { server?.notify("textDocument/didSave", ["textDocument": ["uri": URL(fileURLWithPath: path).absoluteString]]) }
		}
		refresh()
		contrast()
	}

	@objc func pick(_ sender: Any?) {
		let panel = NSOpenPanel()
		panel.canChooseDirectories = true
		panel.canChooseFiles = true
		panel.showsHiddenFiles = true
		if panel.runModal() == .OK, let url = panel.url {
			show(url.path)
		}
	}

	func zoom(_ side: Bool, _ step: Double, _ shown: Bool? = nil) {
		if side {
			model.scale = step == 0 ? 1.1 : min(2, max(0.7, model.scale + step * 1.1))
			UserDefaults.standard.set(model.scale, forKey: "scale")
		} else if shown != true, model.sheeted || (model.media.isEmpty && !model.file.isEmpty && !(model.preview && (model.mode == "preview" || shown == nil && model.mode == "both" && model.pane == "preview"))) {
			let next = step == 0 ? model.zoomed * 0.8 : min(3, max(0.5, sheet.scale + step))
			zooms[kind(model.file)] = next
			keep(kind(model.file), next)
			scale(next)
		} else {
			let key = "zoom.preview." + (model.sight.kind.isEmpty ? model.sight.media : model.sight.kind)
			let next = step == 0 ? 1 : min(3, max(0.5, model.sight.zoom + step))
			zooms[key] = next
			keep(key, next)
			model.sight.zoom = next
			if model.sight.kind == "html" || model.sight.kind == "markdown" {
				web.pageZoom = next
			}
		}
	}

	@objc func zoomIn(_ sender: Any?) { zoom(model.over, 0.1) }
	@objc func zoomOut(_ sender: Any?) { zoom(model.over, -0.1) }
	@objc func zoomReset(_ sender: Any?) { zoom(model.over, 0) }

	@objc func side(_ sender: Any?) { withAnimation(.easeOut(duration: 0.2)) { model.side.toggle() } }

	@objc func tuning(_ sender: Any?) {
		model.setOpen.toggle()
		if model.setOpen {
			store("", "")
		}
	}

	func store(_ key: String, _ value: String) {
		let script = Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String ?? ""
		reader.async {
			let out = call(script, key.isEmpty ? ["settings"] : ["settings", key, value]).out
			let found = (try? JSONSerialization.jsonObject(with: out)) as? [String: Any]
			DispatchQueue.main.async {
				guard let found else {
					self.model.status = key.isEmpty ? "slybar settings did not answer" : key + " was not stored, slybar settings refused " + value
					return
				}
				self.model.set = found
				self.model.splits = found.filter { $0.key.hasPrefix("split.") }.compactMapValues { ($0 as? NSNumber)?.doubleValue }
				self.sheet.split = self.model.splits["split.review"] ?? 0.5
				self.sheet.needsDisplay = true
				let number = (found[key] as? NSNumber)?.doubleValue ?? 0
				if key == "width" {
					self.model.width = number
					UserDefaults.standard.set(number, forKey: "width")
				} else if key == "scale" {
					self.model.scale = number
					UserDefaults.standard.set(number, forKey: "scale")
				} else if key == "zoom" {
					self.model.zoomed = number
					self.scale(self.zooms[self.kind(self.model.file)] ?? number * 0.8)
					UserDefaults.standard.set(number, forKey: "zoom")
				}
				self.tune()
			}
		}
	}
	@objc func gitPanel(_ sender: Any?) {
		model.gitOpen.toggle()
		if model.gitOpen {
			reloadGit()
		}
	}

	func gitText(_ args: [String]) -> (code: Int32, text: String) {
		let task = Process()
		let pipe = Pipe()
		task.executableURL = URL(fileURLWithPath: "/usr/bin/git")
		task.arguments = ["-C", top] + args
		var env = tools()
		env["GIT_TERMINAL_PROMPT"] = "0"
		env["GIT_EDITOR"] = "true"
		task.environment = env
		task.standardOutput = pipe
		task.standardError = pipe
		do {
			try task.run()
		} catch {
			return (127, "git did not start")
		}
		let data = pipe.fileHandleForReading.readDataToEndOfFile()
		task.waitUntilExit()
		return (task.terminationStatus, String(decoding: data, as: UTF8.self))
	}

	func reloadGit() {
		guard !top.isEmpty else {
			model.branch = ""
			return
		}
		let top = self.top
		DispatchQueue.global().async {
			let status = String(decoding: git(top, ["status", "--porcelain=v1", "-b", "-z"]).out, as: UTF8.self).split(separator: "\0").map(String.init)
			var branch = ""
			var tracking = ""
			var changes: [Change] = []
			var skip = false
			for part in status {
				if skip {
					skip = false
					continue
				}
				if part.hasPrefix("## ") {
					let head = String(part.dropFirst(3))
					branch = head.components(separatedBy: "...")[0].replacingOccurrences(of: "No commits yet on ", with: "")
					if let from = head.range(of: "...") {
						tracking = String(head[from.upperBound...])
					}
					continue
				}
				guard part.count > 3 else { continue }
				let code = Array(part.prefix(2))
				changes.append(Change(path: String(part.dropFirst(3)), staged: String(code[0]), work: String(code[1])))
				skip = code[0] == "R" || code[0] == "C"
			}
			let branches = String(decoding: git(top, ["branch", "--format=%(refname:short)"]).out, as: UTF8.self).split(separator: "\n").map(String.init)
			let commits = String(decoding: git(top, ["log", "-n", "60", "--format=%h%x09%s%x09%an%x09%cr"]).out, as: UTF8.self).split(separator: "\n").compactMap { line -> Commit? in
				let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
				return parts.count == 4 ? Commit(id: parts[0], subject: parts[1], who: parts[2], when: parts[3]) : nil
			}
			let stashes = String(decoding: git(top, ["stash", "list", "--format=%gd%x09%s"]).out, as: UTF8.self).split(separator: "\n").map(String.init)
			let dir = String(decoding: git(top, ["rev-parse", "--absolute-git-dir"]).out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
			let fm = FileManager.default
			let state = fm.fileExists(atPath: dir + "/MERGE_HEAD") ? "merging" : fm.fileExists(atPath: dir + "/CHERRY_PICK_HEAD") ? "cherry-picking"
				: fm.fileExists(atPath: dir + "/rebase-merge") || fm.fileExists(atPath: dir + "/rebase-apply") ? "rebasing" : ""
			DispatchQueue.main.async {
				self.model.branch = branch
				self.model.tracking = tracking
				self.model.changes = changes
				self.model.branches = branches
				self.model.commits = commits
				self.model.stashes = stashes
				self.model.state = state
			}
		}
	}

	func gitRun(_ args: [String]) {
		guard !top.isEmpty else { return }
		model.said = "git " + args.prefix(3).joined(separator: " ") + "…"
		model.failed = false
		DispatchQueue.global().async {
			let result = self.gitText(args)
			DispatchQueue.main.async {
				let lines = result.text.split(separator: "\n").map(String.init)
				self.model.failed = result.code != 0
				self.model.said = (result.code != 0 ? lines.last { $0.contains("error") || $0.contains("fatal") || $0.contains("CONFLICT") } ?? lines.last : lines.last) ?? "done"
				if result.code == 0, args.first == "commit" {
					self.model.message = ""
				}
				self.refresh()
				self.reloadGit()
				if !self.model.file.isEmpty, !self.model.dirty.contains(self.model.file) {
					self.show(self.model.file, record: false)
				}
			}
		}
	}


	@objc func back(_ sender: Any?) {
		guard let place = past.popLast() else {
			model.status = "nothing earlier"
			return
		}
		ahead.append(here(model.root))
		go(place)
	}

	@objc func forward(_ sender: Any?) {
		guard let place = ahead.popLast() else {
			model.status = "nothing later"
			return
		}
		past.append(here(model.root))
		go(place)
	}

	@objc func declaration(_ sender: Any?) {
		pad.declare()
	}

	@objc func find(_ sender: Any?) {
		let item = NSMenuItem()
		item.tag = NSTextFinder.Action.showFindInterface.rawValue
		pad.performTextFinderAction(item)
	}

	@objc func format(_ sender: Any?) {
		pad.tidy { done in
			if done {
				self.model.status = "formatted by the language server"
			} else {
				self.pretty()
			}
		}
	}

	@objc func cutText(_ sender: Any?) { NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil) }
	@objc func copyText(_ sender: Any?) { NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil) }
	@objc func pasteText(_ sender: Any?) { NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) }
	@objc func copyPath(_ sender: Any?) { slyed.copy(model.file) }
	@objc func copyRelative(_ sender: Any?) { slyed.copy(model.relative(model.file)) }
	@objc func reveal(_ sender: Any?) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: model.file)]) }

	@objc func copySpot(_ sender: Any?) {
		let path = model.file
		do {
			let spot = self.pad.spot()
			let from = spot.line
			let to = spot.end
			slyed.copy(path + ":\(from)" + (to > from ? "-\(to)" : ""))
			self.model.status = "path and line copied"
		}
	}

	@objc func findServer(_ sender: Any?) {
		let path = model.file
		let script = (Bundle.main.object(forInfoDictionaryKey: "SlycbarCli") as? String) ?? ""
		model.status = "looking for a language server…"
		DispatchQueue.global().async {
			let out = call(script, ["server", path, "install"]).out
			let reply = (try? JSONSerialization.jsonObject(with: out)) as? [String: Any] ?? [:]
			DispatchQueue.main.async {
				if let name = reply["server"] as? String {
					self.servers.failed = []
					self.model.status = reply["installed"] as? Bool == true ? name + " is installed" : name + " did not install"
					self.show(path, record: false)
				} else {
					let found = reply["brew"] as? [String] ?? []
					self.model.status = found.isEmpty ? "brew has no language server for this file type" : "brew has " + found.joined(separator: ", ")
				}
			}
		}
	}

	func menu(_ menu: NSMenu) {
		menu.removeAllItems()
		func add(_ title: String, _ action: Selector, _ on: Bool = false) {
			let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
			item.target = self
			item.state = on ? .on : .off
		}
		add("Cut", #selector(cutText(_:)))
		add("Copy", #selector(copyText(_:)))
		add("Paste", #selector(pasteText(_:)))
		guard !model.file.isEmpty else { return }
		menu.addItem(.separator())
		add("Go to Declaration", #selector(declaration(_:)))
		add("Go to Line…", #selector(goLine(_:)))
		add("Search Everywhere…", #selector(goSearch(_:)))
		menu.addItem(.separator())
		add("Format File", #selector(format(_:)))
		add("Send to Agent…", #selector(goComment(_:)))
		add("Mention to Claude Code", #selector(mention(_:)))
		if model.tracked {
			add("Inline Diff", #selector(flip(_:)), model.diff)
			add("Side by Side Diff", #selector(flipSides(_:)), model.sides)
		}
		menu.addItem(.separator())
		add("Copy Path", #selector(copyPath(_:)))
		add("Copy Relative Path", #selector(copyRelative(_:)))
		add("Copy Path and Line", #selector(copySpot(_:)))
		add("Reveal in Finder", #selector(reveal(_:)))
		menu.addItem(.separator())
		if let (entry, _) = servers.entry(model.file) {
			let running = servers.live.contains { $0.key.hasPrefix(entry.name + " ") && $0.value.process.isRunning }
			add(running ? "Language Server: " + entry.name + " is running" : "Install and Start " + entry.name, #selector(findServer(_:)), running)
		} else {
			add("Find a Language Server with brew", #selector(findServer(_:)))
		}
	}

	@objc func goSearch(_ sender: Any?) {
		loadPool()
		model.palette = "search"
		model.query = ""
	}

	@objc func goComment(_ sender: Any?) {
		guard !model.file.isEmpty else { return }
		if model.sheeted {
			model.pulse.focus += 1
			return
		}
		if model.media.isEmpty, model.sight.kind != "html" || model.mode != "preview" {
			model.noting = true
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.model.pulse.focus += 1 }
			return
		}
		picked = [:]
		model.palette = "comment"
		model.query = ""
	}

	func post(_ path: String, _ text: String) -> Bool {
		let fd = socket(AF_UNIX, SOCK_STREAM, 0)
		guard fd >= 0 else { return false }
		defer { close(fd) }
		var address = sockaddr_un()
		address.sun_family = sa_family_t(AF_UNIX)
		let bytes = Array(path.utf8)
		guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return false }
		withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
		let joined = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
		guard joined == 0 else { return false }
		let line = Array((text.replacingOccurrences(of: "\n", with: " ⏎ ") + "\n").utf8)
		return write(fd, line, line.count) == line.count
	}

	func comment(_ text: String) {
		if model.reviewing {
			model.pulse.draft = text
			return
		}
		let path = model.file
		if picked.isEmpty, pad.path == path {
			let spot = pad.spot()
			let from = pad.span(spot.line)
			let to = pad.span(spot.end)
			pad.asked.append(NSRange(location: from.location, length: to.location + to.length - from.location))
			pad.needsDisplay = true
		}
		if !picked.isEmpty {
			let line = picked["line"] as? Int ?? 0
			let files = picked["files"] as? [String] ?? []
			var message = "Comment from Slyed on the preview of \(path)" + (line > 0 ? ":\(line)" : "") + ", on the element " + (picked["trail"] as? String ?? "") + ". " + text + "\nElement:\n" + (picked["html"] as? String ?? "")
			if !files.isEmpty {
				message += "\nFiles the preview is built from:\n" + files.joined(separator: "\n")
			}
			message += "\nChange only that element, in this file or in the files it is built from."
			picked = [:]
			hand(path, message, "preview")
			return
		}
		do {
			let spot = self.pad.spot()
			let from = spot.line
			let to = spot.end
			let dir = (path as NSString).deletingLastPathComponent
			DispatchQueue.global(qos: .userInitiated).async {
				var hunk = ""
				var keep = false
				for line in String(decoding: git(dir, ["diff", "-U0", "HEAD", "--", path]).out, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false) {
					if line.hasPrefix("@@") {
						let plus = line.split(separator: " ").first { $0.hasPrefix("+") }?.dropFirst().split(separator: ",") ?? []
						let start = Int(plus.first ?? "") ?? 0
						let count = plus.count > 1 ? Int(plus[1]) ?? 1 : 1
						keep = start <= to && start + max(count, 1) > from
					}
					if keep {
						hunk += line + "\n"
					}
				}
				var message = "Comment from Slyed on \(path):\(from)" + (to > from ? "-\(to)" : "") + ". " + text + "\nCode at that spot:\n" + (spot.text)
				if !hunk.isEmpty {
					message += "\nUncommitted change there:\n" + hunk
				}
				message += "\nChange only this spot."
				let whole = message
				DispatchQueue.main.async { self.hand(path, whole, String(from)) }
			}
		}
	}

	func hand(_ path: String, _ message: String, _ spot: String) {
		slyed.copy(message)
		let agent = model.agents.first { $0.files.contains(path) } ?? model.agents.first { !$0.dir.isEmpty && path.hasPrefix($0.dir + "/") }
		guard let agent, !agent.socket.isEmpty else {
			model.status = "no agent on this file, comment copied"
			return
		}
		model.status = post(agent.socket, message) ? "comment sent to " + agent.name : "not sent to " + agent.name + ", comment copied"
		note("comments.log", agent.name + " " + path + ":" + spot)
	}

	@objc func goLine(_ sender: Any?) {
		model.palette = "line"
		model.query = ""
	}

	@objc func goRecent(_ sender: Any?) {
		model.palette = "recent"
		model.query = ""
	}

	@objc func goFile(_ sender: Any?) {
		model.palette = "files"
		model.query = ""
		loadPool()
	}

	func loadPool() {
		let root = model.root
		let top = self.top
		DispatchQueue.global().async {
			var pool: [String] = []
			if !top.isEmpty {
				pool = String(decoding: git(top, ["ls-files", "-co", "--exclude-standard", "-z"]).out, as: UTF8.self).split(separator: "\0").prefix(40000).map { top + "/" + $0 }
			} else if let walk = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
				for case let url as URL in walk {
					if (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
						pool.append(url.path)
					}
					if pool.count >= 40000 { break }
				}
			}
			self.index.put(top.isEmpty ? root : top, pool)
			DispatchQueue.main.async {
				self.model.search()
			}
		}
	}

	func stream() {
		guard !streaming, model.boardOpen, win == nil || model.seen else { return }
		streaming = true
		let agents = model.agents
		let known = streamed
		let start = primaries
		let wired = worktrees
		let due = Date().timeIntervalSince(listed) > 30
		let tracing = model.graph && !model.hidden.contains("chat") && Date().timeIntervalSince(traced) > 4
		let root = model.root
		reader.async {
			let fm = FileManager.default
			func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
			var tops = start
			var repos: [String] = []
			for dir in [root] + agents.map(\.dir) where !dir.isEmpty {
				if tops[dir] == nil {
					let common = trim(String(decoding: git(dir, ["rev-parse", "--path-format=absolute", "--git-common-dir"]).out, as: UTF8.self))
					tops[dir] = common.hasSuffix("/.git") ? String(common.dropLast(5)) : ""
				}
				if let top = tops[dir], !top.isEmpty, !repos.contains(top) {
					repos.append(top)
				}
			}
			var worktrees = due ? [:] : wired
			for repo in due ? repos : [] {
				var path = ""
				for line in String(decoding: git(repo, ["worktree", "list", "--porcelain"]).out, as: UTF8.self).split(separator: "\n") {
					if line.hasPrefix("worktree ") {
						path = String(line.dropFirst(9))
					}
					if line.hasPrefix("branch refs/heads/"), path != repo {
						worktrees[path] = String(line.dropFirst(18))
					}
				}
			}
			var fresh: [String: (Int, Feed)] = [:]
			var feeds: [Feed] = []
			for agent in agents {
				for log in agent.logs {
					let size = ((try? fm.attributesOfItem(atPath: log)[.size]) as? NSNumber)?.intValue ?? 0
					let main = log == agent.logs.first
					var meta: [String: Any] = [:]
					if !main, let data = fm.contents(atPath: String(log.dropLast(6)) + ".meta.json") {
						meta = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
					}
					var lines: [String] = []
					var asked: [String] = []
					var trees: Set<String> = []
					var used = ""
					var files: [String] = []
					var tools: [String: Int] = [:]
					var read = 0
					if let hit = known[log], hit.0 <= size {
						read = hit.0
						used = hit.1.model
						lines = hit.1.lines
						asked = hit.1.questions
						trees = hit.1.trees
						files = hit.1.files
						tools = hit.1.tools
					}
					if size > read, let handle = FileHandle(forReadingAtPath: log) {
						let begin = read == 0 ? max(0, size - 300000) : max(read, size - 2000000)
						handle.seek(toFileOffset: UInt64(begin))
						let data = handle.readDataToEndOfFile()
						handle.closeFile()
						let cut = data.lastIndex(of: 10).map { $0 + 1 } ?? 0
						let text = String(decoding: data.prefix(cut), as: UTF8.self)
						read = begin + cut
						for (path, branch) in worktrees where text.contains(path + "/") || text.contains(path + " ") || text.contains(path + "\"") {
							trees.insert(branch)
						}
						for line in text.split(separator: "\n") where line.contains("\"type\":\"assistant\"") {
							guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
							if let branch = entry["gitBranch"] as? String, !branch.isEmpty {
								trees.insert(branch)
							}
							if let named = (entry["message"] as? [String: Any])?["model"] as? String, !named.hasPrefix("<") {
								used = named
							}
							for block in ((entry["message"] as? [String: Any])?["content"] as? [[String: Any]]) ?? [] {
								if block["type"] as? String == "text", let said = block["text"] as? String {
									let first = said.split(separator: "\n").map { trim(String($0)) }.first { !$0.isEmpty } ?? ""
									if !first.isEmpty {
										lines.append("› " + first.prefix(300))
									}
									asked = said.matches(of: #/(?m)^(Q\d+)[,:.]?\s*(.*)$/#).map { String($0.1) + " " + String($0.2) }
								}
								if block["type"] as? String == "tool_use", let tool = block["name"] as? String {
									let input = block["input"] as? [String: Any] ?? [:]
									let subject = ["file_path", "notebook_path", "command", "pattern", "description", "url", "query", "prompt", "skill"].lazy.compactMap { input[$0] as? String }.first ?? ""
									let shown = subject.hasPrefix("/") && !subject.contains(" ") ? (subject as NSString).lastPathComponent : subject.split(separator: "\n").first.map(String.init) ?? ""
									lines.append(tool + " " + shown.prefix(300))
									tools[tool == "Skill" ? "Skill " + subject : tool, default: 0] += 1
									if ["Read", "Edit", "MultiEdit", "Write", "NotebookEdit"].contains(tool), subject.hasPrefix("/") {
										let act = tool == "Read" ? "reads" : tool == "Write" ? "writes" : "edits"
										let held = files.first { $0.hasSuffix("\t" + subject) }?.components(separatedBy: "\t")[0] ?? "reads"
										files.removeAll { $0.hasSuffix("\t" + subject) }
										files.append((act == "reads" ? held : act) + "\t" + subject)
									}
								}
							}
						}
						lines = Array(lines.suffix(40))
						files = Array(files.suffix(60))
					}
					let feed = Feed(id: log, group: agent.sid, name: main ? agent.name : meta["agentType"] as? String ?? "agent", detail: main ? agent.status : meta["description"] as? String ?? "", model: used.isEmpty ? meta["model"] as? String ?? "" : used,
						busy: main ? agent.status == "busy" : meta["finished"] as? Bool != true, lines: lines, questions: main ? agent.questions.map { $0.replacingOccurrences(of: "\t", with: " ") } : asked, trees: trees, files: files, tools: tools)
					fresh[log] = (read, feed)
					feeds.append(feed)
				}
			}
			var cards: [Card] = []
			var kept: [String: (Date, Card)] = [:]
			let stamp = ISO8601DateFormatter()
			for repo in repos {
				for task in taskRows(repo) {
					let path = task["path"] ?? ""
					let updated = stamp.date(from: task["updated_at"] ?? "") ?? .distantPast
					let card = Card(id: path, repo: repo, number: task["id"] ?? "", title: task["title"] ?? (path as NSString).lastPathComponent, kind: task["type"] ?? "", domain: task["domain"] ?? "", status: task["status"].flatMap { $0.isEmpty ? nil : $0 } ?? "draft",
						tree: task["tree"] ?? "", session: task["session"] ?? "", updated: updated, questions: Int(task["asked"] ?? "") ?? 0)
					kept[path] = (updated, card)
					cards.append(card)
				}
			}
			cards.sort { $0.updated > $1.updated }
			var focus: [String: String] = [:]
			for repo in repos {
				focus[repo] = taskFocus(repo)
			}
			var commits: [Commit] = []
			let ago = RelativeDateTimeFormatter()
			ago.unitsStyle = .abbreviated
			for repo in tracing ? repos : [] {
				let out = String(decoding: git(repo, ["log", "--all", "--source", "-n", "48", "--format=%x1e%h%x1f%s%x1f%an%x1f%ct%x1f%S%x1f%D", "--name-only"]).out, as: UTF8.self)
				for record in out.split(separator: "\u{1e}") {
					let lines = record.split(separator: "\n").map(String.init)
					guard let head = lines.first else { continue }
					let parts = head.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
					guard parts.count == 6 else { continue }
					let at = Double(parts[3]) ?? 0
					commits.append(Commit(id: parts[0], subject: parts[1], who: parts[2], when: ago.localizedString(for: Date(timeIntervalSince1970: at), relativeTo: Date()),
						repo: repo, refs: parts[4] + ", " + parts[5], files: lines.dropFirst().filter { !$0.isEmpty }, at: at))
				}
			}
			commits.sort { $0.at > $1.at }
			DispatchQueue.main.async {
				self.streaming = false
				guard self.model.boardOpen else { return }
				self.streamed = fresh
				self.carded = kept
				self.primaries = tops
				if due {
					self.worktrees = worktrees
					self.listed = Date()
				}
				if tracing {
					self.traced = Date()
					if self.model.live.commits != commits {
						self.model.live.commits = commits
					}
				}
				let before = Dictionary(self.model.live.cards.map { ($0.id, $0.status) }) { first, _ in first }
				let watched = Set(self.model.live.repos)
				var moves = self.model.live.moves
				if before.isEmpty, moves.isEmpty {
					moves = cards.prefix(16).map { Move(id: $0.id + "\n" + $0.status, card: $0.id, number: $0.number, title: $0.title, domain: $0.domain, from: "", to: $0.status, at: $0.updated) }
				}
				for card in cards where before[card.id] != card.status && (before[card.id] != nil || (!before.isEmpty && watched.contains(card.repo))) {
					moves.insert(Move(id: card.id + "\n" + card.status + "\n\(Date().timeIntervalSince1970)", card: card.id, number: card.number, title: card.title, domain: card.domain, from: before[card.id] ?? "", to: card.status, at: Date()), at: 0)
					if before[card.id] != nil, self.model.set["sounds"] as? Bool != false {
						Pling.play(card.status)
					}
				}
				moves = Array(moves.sorted { $0.at > $1.at }.prefix(40))
				if self.model.live.moves != moves {
					self.model.live.moves = moves
				}
				if self.model.live.cards != cards {
					self.model.live.cards = cards
				}
				if self.model.live.feeds != feeds {
					self.model.live.feeds = feeds
				}
				if self.model.live.focus != focus {
					self.model.live.focus = focus
				}
				if self.model.live.repos != repos {
					self.model.live.repos = repos
				}
				let trees = Dictionary(self.worktrees.map { ($0.value, $0.key) }) { first, _ in first }
				if self.model.live.trees != trees {
					self.model.live.trees = trees
				}
			}
		}
	}

	func watch() {
		guard win == nil || win.isVisible else { return }
		let home = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude"
		let known = parsed
		let held = scans
		let found = located
		let read = planned
		DispatchQueue.global().async {
			let fm = FileManager.default
			var agents: [Agent] = []
			var fresh: [Int: (String, Agent)] = [:]
			var scans: [String: Scan] = [:]
			var located: [String: String] = [:]
			let pattern = try? NSRegularExpression(pattern: "\"name\":\"(Read|Edit|Write|MultiEdit|NotebookEdit)\",\"input\":\\{\"(?:file_path|notebook_path)\":\"([^\"\\\\]+)\"")
			func scan(_ log: String, _ main: Bool) -> Scan {
				var scan = held[log] ?? Scan()
				guard let handle = FileHandle(forReadingAtPath: log) else { return scan }
				let size = Int(handle.seekToEndOfFile())
				if size < scan.read {
					scan = Scan()
				}
				let begin = scan.read > 0 ? scan.read : max(0, size - (main ? 900000 : 500000))
				guard size > begin else {
					handle.closeFile()
					return scan
				}
				handle.seek(toFileOffset: UInt64(begin))
				let data = handle.readDataToEndOfFile()
				handle.closeFile()
				let cut = data.lastIndex(of: 10).map { $0 - data.startIndex + 1 } ?? 0
				scan.read = begin + cut
				let text = String(decoding: data.prefix(cut), as: UTF8.self)
				if main {
					for line in text.split(separator: "\n") where line.contains("\"type\":\"assistant\"") || line.contains("\"type\":\"user\"") {
						guard let entry = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let role = entry["type"] as? String else { continue }
						let message = (entry["message"] as? [String: Any])?["content"]
						let content = message as? [[String: Any]] ?? []
						if role == "user" {
							let said = (message as? String ?? content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: " ")).lowercased()
							guard !said.isEmpty, !said.hasPrefix("<") else { continue }
							scan.open.removeAll { said.firstMatch(of: try! Regex("\\b" + $0.0.lowercased() + "\\b")) != nil }
							continue
						}
						guard role == "assistant" else { continue }
						var parts: [String] = []
						for block in content {
							if let text = block["text"] as? String, block["type"] as? String == "text" {
								parts.append(text)
							}
							for question in (block["input"] as? [String: Any])?["questions"] as? [[String: Any]] ?? [] {
								let options = (question["options"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String }
								parts.append((question["question"] as? String ?? "") + (options.isEmpty ? "" : "\n- " + options.joined(separator: "\n- ")))
							}
						}
						guard !parts.isEmpty else { continue }
						let said = parts.joined(separator: "\n\n")
						scan.last = String(said.suffix(4000))
						for asked in said.matches(of: #/(?m)^(Q\d+)[,:.]?\s*(.*)$/#) {
							scan.open.removeAll { $0.0 == String(asked.1) }
							scan.open.append((String(asked.1), String(asked.2)))
						}
					}
				}
				for match in pattern?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
					guard let range = Range(match.range(at: 2), in: text), let tool = Range(match.range(at: 1), in: text) else { continue }
					let path = String(text[range])
					scan.touched.removeAll { $0.0 == path }
					scan.touched.insert((path, text[tool] == "Read" ? "reads" : text[tool] == "Write" ? "writes" : "edits"), at: 0)
				}
				scan.touched = Array(scan.touched.prefix(40))
				return scan
			}
			for name in ((try? fm.contentsOfDirectory(atPath: home + "/sessions")) ?? []).sorted() where name.hasSuffix(".json") {
				guard let data = fm.contents(atPath: home + "/sessions/" + name),
					let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
					let pid = manifest["pid"] as? Int, kill(pid_t(pid), 0) == 0,
					let id = manifest["sessionId"] as? String else { continue }
				let dir = manifest["cwd"] as? String ?? ""
				var logs: [String] = []
				var base = found[id].flatMap { fm.fileExists(atPath: $0 + ".jsonl") ? $0 : nil }
				if base == nil {
					base = ((try? fm.contentsOfDirectory(atPath: home + "/projects")) ?? []).lazy.map { home + "/projects/" + $0 + "/" + id }.first { fm.fileExists(atPath: $0 + ".jsonl") }
				}
				if let base {
					located[id] = base
					logs.append(base + ".jsonl")
					for sub in (try? fm.contentsOfDirectory(atPath: base + "/subagents")) ?? [] where sub.hasSuffix(".jsonl") {
						let path = base + "/subagents/" + sub
						let changed = (try? fm.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
						if Date().timeIntervalSince(changed) < 900 {
							logs.append(path)
						}
					}
				}
				let stamp = logs.map { $0 + ":" + String(((try? fm.attributesOfItem(atPath: $0)[.size]) as? NSNumber)?.intValue ?? 0) }.joined(separator: "|")
				if let hit = known[pid], hit.0 == stamp {
					let old = hit.1
					let agent = Agent(id: pid, name: manifest["name"] as? String ?? (dir as NSString).lastPathComponent, dir: dir, status: manifest["status"] as? String ?? "idle", files: old.files, acts: old.acts, socket: old.socket, last: old.last, questions: old.questions, sid: id, logs: logs)
					agents.append(agent)
					fresh[pid] = (stamp, agent)
					for log in logs {
						scans[log] = held[log]
					}
					continue
				}
				var files: [String] = []
				var acts: [String: String] = [:]
				for (at, log) in logs.enumerated() {
					let done = scan(log, at == 0)
					scans[log] = done
					for (path, act) in done.touched where files.count < 6 && !files.contains(path) && fm.fileExists(atPath: path) {
						files.append(path)
						acts[path] = act
					}
				}
				let main = logs.first.flatMap { scans[$0] } ?? Scan()
				agents.append(Agent(id: pid, name: manifest["name"] as? String ?? (dir as NSString).lastPathComponent, dir: dir, status: manifest["status"] as? String ?? "idle", files: files, acts: acts, socket: manifest["messagingSocketPath"] as? String ?? "", last: main.last, questions: main.open.map { $0.0 + "\t" + $0.1 }, sid: id, logs: logs))
				if let made = agents.last {
					fresh[pid] = (stamp, made)
				}
			}
			var waiting: [Waiting] = []
			let plans = (cache as NSString).deletingLastPathComponent + "/plans"
			var planned: [String: (Date, String, Waiting?)] = [:]
			for name in ((try? fm.contentsOfDirectory(atPath: plans)) ?? []).sorted().suffix(60) {
				let path = plans + "/" + name + "/plan.json"
				let changed = (try? fm.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
				var entry = read[path].flatMap { $0.0 == changed ? $0 : nil }
				if entry == nil {
					entry = (changed, "", nil)
					if let data = fm.contents(atPath: path), let plan = try? JSONSerialization.jsonObject(with: data) as? [String: Any], plan["live"] as? Bool != true,
						["open", "revising"].contains(plan["state"] as? String ?? "") {
						let pending = (plan["changes"] as? [[String: Any]] ?? []).filter { ($0["status"] as? String ?? "pending") == "pending" }.count
						var repo = ((plan["changes"] as? [[String: Any]] ?? []).first?["path"] as? String ?? "") as NSString
						while pending > 0, repo.length > 1, !fm.fileExists(atPath: repo.appendingPathComponent(".git")) {
							repo = repo.deletingLastPathComponent as NSString
						}
						entry = (changed, plan["session"] as? String ?? "", pending > 0 ? Waiting(id: path, title: plan["title"] as? String ?? name, pending: pending, agent: "", repo: repo.length > 1 ? repo.lastPathComponent : "") : nil)
					}
				}
				guard let entry else { continue }
				planned[path] = entry
				if let ready = entry.2, let holder = agents.first(where: { $0.sid == entry.1 }) {
					waiting.append(Waiting(id: ready.id, title: ready.title, pending: ready.pending, agent: holder.name, repo: ready.repo))
				}
			}
			var meters: [Meter] = []
			var account = ""
			func tone(_ pct: Double) -> Color { pct >= 90 ? Color(red: 0.788, green: 0.29, blue: 0.227) : pct >= 70 ? Color(red: 0.788, green: 0.541, blue: 0.106) : Color(red: 0.247, green: 0.604, blue: 0.353) }
			if let data = fm.contents(atPath: (cache as NSString).deletingLastPathComponent + "/tray/state.json"), let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
				let checks = (state["resources"] as? [String: Any])?["check"] as? [[String: Any]] ?? []
				for name in ["cpu", "mem"] {
					if let check = checks.first(where: { $0["name"] as? String == name }), let value = check["value"] as? Double {
						meters.append(Meter(id: name, value: "\(Int(value))", part: value / 100, color: tone(value * 90 / max(1, check["limit"] as? Double ?? 100))))
					}
				}
				if let active = (state["accounts"] as? [[String: Any]] ?? []).first(where: { $0["active"] as? Bool == true }) {
					account = (active["name"] as? String ?? "") + ((active["email"] as? String).map { " · " + $0 } ?? "")
					for (label, key) in [("5h", "five"), ("7d", "seven"), ("fable", "fable")] {
						if let pct = (active[key] as? [String: Any])?["pct"] as? Double {
							meters.append(Meter(id: label, value: "\(Int(pct.rounded()))", part: pct / 100, color: tone(pct)))
						}
					}
				}
			}
			DispatchQueue.main.async {
				let before = Dictionary(self.model.agents.map { ($0.id, $0.state) }) { first, _ in first }
				for agent in agents where agent.state == "blocked" && before[agent.id] != nil && before[agent.id] != "blocked" {
					self.alert(agent.name + " is blocked", agent.why)
				}
				if self.model.agents != agents {
					self.model.agents = agents
				}
				self.parsed = fresh
				self.scans = scans
				self.located = located
				self.planned = planned
				if self.seeking {
					self.seeking = false
					let edited = agents.flatMap { agent in agent.files.filter { agent.acts[$0] != "reads" } }
					if let latest = edited.max(by: { self.stamp($0) < self.stamp($1) }) {
						self.show(latest)
					}
				}
				if self.model.meters != meters {
					self.model.meters = meters
				}
				func share(_ id: String) -> Double { (Double(meters.first { $0.id == id }?.value ?? "") ?? 0) / 100 }
				let vitals = "cpu \(Int(share("cpu") * 100))% · memory \(Int(share("mem") * 100))% · \(agents.filter { $0.state == "working" }.count) working, \(agents.filter { $0.state == "blocked" }.count) blocked agents"
				if self.model.sight.vitals != vitals {
					self.model.sight.vitals = vitals
				}
				if self.model.account != account {
					self.model.account = account
				}
				if self.model.waiting != waiting {
					if self.model.set["sounds"] as? Bool != false, waiting.contains(where: { set in !self.model.waiting.contains { $0.id == set.id } }) {
						Pling.play("waiting")
					}
					self.model.waiting = waiting
				}
				if !self.resumed {
					self.resumed = true
					if self.model.plan.isEmpty, self.model.proposal.isEmpty, let first = waiting.first {
						self.load(plan: first.id)
						self.model.status = "\(waiting.count) reviews wait on you, opened the first"
					}
				}
			}
		}
	}

	@objc func openReview(_ sender: Any?) { resume() }
	@objc func nextStep(_ sender: Any?) { walk(true) }
	@objc func previousStep(_ sender: Any?) { walk(false) }
	@objc func acceptStep(_ sender: Any?) { judge(model.hunk, "accepted") }
	@objc func rejectStep(_ sender: Any?) { judge(model.hunk, "rejected") }
	@objc func closeReview(_ sender: Any?) { leave() }

	@objc func flipSides(_ sender: Any?) {
		guard model.step < 0, model.comparing.isEmpty, model.proposal.isEmpty else { return }
		model.sides.toggle()
		if model.sides {
			model.diff = false
		}
		contrast()
	}

	@objc func flip(_ sender: Any?) {
		guard model.step < 0, model.comparing.isEmpty, model.proposal.isEmpty else { return }
		model.diff.toggle()
		if model.diff {
			model.sides = false
		}
		contrast()
	}

	func lsp(_ method: String, _ path: String, _ text: String, _ line: Int, _ character: Int, _ options: Any?, _ reply: @escaping (Any?) -> Void) {
		var answered = false
		let answer: (Any?) -> Void = { result in
			guard !answered else { return }
			answered = true
			reply(result is NSNull ? nil : result)
		}
		servers.with(path, root(for: path)) { server, language in
			guard let server, server.ready else {
				answer(nil)
				return
			}
			server.sync(path, language, text)
			var params: [String: Any] = ["textDocument": ["uri": URL(fileURLWithPath: path).absoluteString], "position": ["line": line, "character": character]]
			if let options {
				params = ["textDocument": params["textDocument"] as Any, "options": options]
			}
			server.request(method, params, answer)
			DispatchQueue.main.asyncAfter(deadline: .now() + 4) { answer(nil) }
		}
	}

	func read() {
		let range = pad.selectedRange()
		let row = pad.line(range.location)
		let cursor = "Ln \(row + 1), Col \(range.location - pad.starts[row] + 1)" + (range.length > 0 ? " · \(range.length) selected" : "")
		let errors = pad.flagged.values.filter { $0 }.count
		var stats = ["\(pad.starts.count) lines", "\((pad.string as NSString).length) chars"] + tally
		if errors > 0 {
			stats.append("\(errors) errors")
		}
		if pad.flagged.count > errors {
			stats.append("\(pad.flagged.count - errors) warnings")
		}
		if model.pulse.stats != stats {
			model.pulse.stats = stats
		}
		if model.pulse.cursor != cursor {
			model.pulse.cursor = cursor
		}
		if !model.sheeted {
			let spot = pad.spot()
			let mark = range.length > 0 ? (pad.path as NSString).lastPathComponent + ":\(spot.line)" + (spot.end > spot.line ? "-\(spot.end)" : "") + " · \(spot.end - spot.line + 1) " + (spot.end == spot.line ? "line" : "lines") : ""
			if model.pulse.mark != mark {
				model.pulse.mark = mark
			}
		}
		select(pad.path, cursor)
	}

	func stage(_ path: String, _ text: String, _ kind: String, _ media: String) {
		let sight = model.sight
		sight.path = path
		sight.text = text
		sight.kind = kind
		sight.media = media
		sight.held = ("", .distantPast, nil)
		sight.zoom = zooms["zoom.preview." + (kind.isEmpty ? media : kind)] ?? 1
		reloading?.cancel()
		if kind == "html" {
			web.pageZoom = sight.zoom
			web.loadHTMLString(text, baseURL: URL(string: "slyed://file" + (((path as NSString).deletingLastPathComponent + "/").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "/")))
		} else if kind == "markdown" {
			web.pageZoom = sight.zoom
			let json = String(decoding: (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8), as: UTF8.self).replacingOccurrences(of: "</", with: "<\\/")
			let assets = "slyed://file" + (pages.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pages)
			let page = "<!doctype html><html><head><meta charset=\"utf-8\"><link rel=\"stylesheet\" href=\"" + assets + "/marblocks.css\"></head><body><div id=\"app\"></div><script src=\"" + assets + "/marblocks.js\"></script><script>marblocks(" + json + ")</script></body></html>"
			web.loadHTMLString(page, baseURL: URL(string: "slyed://file" + (((path as NSString).deletingLastPathComponent + "/").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "/")))
		} else if staged {
			web.loadHTMLString("", baseURL: nil)
		}
		staged = kind == "html" || kind == "markdown"
	}

	func feed(_ text: String) {
		model.sight.text = text
		guard model.sight.kind == "html" || model.sight.kind == "markdown" else { return }
		if model.sight.kind == "markdown" {
			let json = String(decoding: (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8), as: UTF8.self)
			web.evaluateJavaScript("marblocks(" + json + ")")
			return
		}
		reloading?.cancel()
		let path = model.sight.path
		let work = DispatchWorkItem { [unowned self] in
			guard self.model.sight.path == path else { return }
			self.web.loadHTMLString(text, baseURL: URL(string: "slyed://file" + (((path as NSString).deletingLastPathComponent + "/").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "/")))
		}
		reloading = work
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
	}

	func begin() {
		ready = true
		first.forEach { show($0) }
		first = []
		if !firstPlan.isEmpty {
			load(plan: firstPlan)
			firstPlan = ""
		}
		if let (left, right) = firstPair {
			compare(left, right)
			firstPair = nil
		}
		if model.root.isEmpty {
			model.root = model.roots.last ?? NSHomeDirectory()
			refresh()
		}
		tune()
	}

	func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
		replyHandler(nil, nil)
		if message.name == "slides" {
			if let body = message.body as? [String: Any] { slidesMessage(body) }
			return
		}
		guard message.frameInfo.isMainFrame, model.sight.kind == "html", !model.reviewing, let body = message.body as? [String: Any], let found = body["picked"] as? [String: Any] else { return }
		let source = pad.string
		let id = found["id"] as? String ?? ""
		let text = found["text"] as? String ?? ""
		var hit = id.isEmpty ? nil : source.range(of: "id=\"" + id + "\"")
		var size = min(40, text.count)
		while hit == nil, size >= 3 {
			hit = source.range(of: String(text.prefix(size)))
			size /= 2
		}
		let files = (found["files"] as? [String] ?? []).filter { $0.hasPrefix("slyed://file/") }.compactMap { URL(string: $0)?.path }
		picked = ["trail": found["trail"] as? String ?? "", "text": text, "html": found["html"] as? String ?? "", "files": files, "line": hit.map { source[..<$0.lowerBound].components(separatedBy: "\n").count } ?? 0]
		model.palette = "comment"
		model.query = ""
	}

	func surface() {
		guard win != nil else { return }
		NSApp.setActivationPolicy(.regular)
		win.makeKeyAndOrderFront(nil)
		NSApp.activate(ignoringOtherApps: true)
	}

	func windowWillClose(_ notification: Notification) {
		NSApp.setActivationPolicy(.accessory)
		model.seen = false
	}

	func windowDidChangeOcclusionState(_ notification: Notification) {
		let seen = win.occlusionState.contains(.visible) && win.isVisible
		if model.seen != seen {
			model.seen = seen
		}
		if seen {
			watch()
		}
	}

	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
		let why = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: kAEQuitReason)?.enumCodeValue ?? 0
		if ending || [kAELogOut, kAEReallyLogOut, kAEShowRestartDialog, kAEShowShutdownDialog].contains(why) {
			return .terminateNow
		}
		win?.close()
		return .terminateCancel
	}

	func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
		surface()
		return true
	}

	func application(_ application: NSApplication, open urls: [URL]) {
		for url in urls where url.scheme == "slycbar" {
			quiet = true
			if url.host == "reload" {
				WidgetCenter.shared.reloadAllTimelines()
			} else {
				bar.reveal()
			}
		}
		guard urls.contains(where: { $0.scheme != "slycbar" }) else { return }
		for url in urls where url.scheme == "slyed" {
			let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
			if url.host == "review", let plan = items.first(where: { $0.name == "plan" })?.value {
				if ready {
					load(plan: plan)
				} else {
					firstPlan = plan
				}
				continue
			}
			if url.host == "memory" {
				model.recall.store = items.first(where: { $0.name == "store" })?.value ?? ""
				model.recall.session = nil
				model.recall.project = nil
				model.recall.open.insert(model.recall.store)
				model.memoryOpen = false
				memoryPanel(nil)
				continue
			}
			if url.host == "compare", let left = items.first(where: { $0.name == "a" })?.value, let right = items.first(where: { $0.name == "b" })?.value {
				if ready {
					compare(left, right)
				} else {
					firstPair = (left, right)
				}
				continue
			}
			guard let path = items.first(where: { $0.name == "path" })?.value else { continue }
			pending = items.first(where: { $0.name == "line" })?.value.flatMap { Int($0) }
			pendingEnd = items.first(where: { $0.name == "end" })?.value.flatMap { Int($0) }
			if ready {
				show(path)
			} else {
				first.append(path)
			}
		}
		let paths = urls.filter { $0.isFileURL }.map { $0.path }
		if ready {
			paths.forEach { show($0) }
		} else {
			first += paths
		}
		surface()
	}

	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

	func windowDidBecomeKey(_ notification: Notification) {
		repos = [:]
		refresh()
		if model.gitOpen {
			reloadGit()
		}
	}

	func menu() {
		let main = NSMenu()
		func add(_ title: String, _ items: [(String, Selector?, String, NSEvent.ModifierFlags)]) {
			let top = NSMenuItem()
			let menu = NSMenu(title: title)
			for (name, action, key, flags) in items {
				if name == "-" {
					menu.addItem(.separator())
					continue
				}
				let item = menu.addItem(withTitle: name, action: action, keyEquivalent: key)
				item.keyEquivalentModifierMask = flags
			}
			top.submenu = menu
			main.addItem(top)
		}
		add("Slyed", [("Settings…", #selector(tuning(_:)), ",", .command), ("-", nil, "", []), ("Hide", #selector(NSApplication.hide(_:)), "h", .command), ("Quit", #selector(NSApplication.terminate(_:)), "q", .command)])
		add("File", [("Open…", #selector(pick(_:)), "o", .command), ("Save", #selector(save(_:)), "s", .command), ("-", nil, "", []), ("Close", #selector(NSWindow.performClose(_:)), "w", .command)])
		add("Edit", [("Undo", Selector(("undo:")), "z", .command), ("Redo", Selector(("redo:")), "z", [.command, .shift]), ("-", nil, "", []), ("Cut", #selector(NSText.cut(_:)), "x", .command), ("Copy", #selector(NSText.copy(_:)), "c", .command), ("Paste", #selector(NSText.paste(_:)), "v", .command), ("Select All", #selector(NSText.selectAll(_:)), "a", .command), ("Find…", #selector(find(_:)), "f", .command)])
		add("Navigate", [("Search Everywhere…", #selector(goSearch(_:)), "k", .command), ("Search Everywhere…", #selector(goSearch(_:)), "k", .control), ("Go to File…", #selector(goFile(_:)), "o", [.command, .shift]), ("Recent Files", #selector(goRecent(_:)), "e", .command), ("Go to Line…", #selector(goLine(_:)), "l", .command), ("-", nil, "", []), ("Back", #selector(back(_:)), "[", .command), ("Forward", #selector(forward(_:)), "]", .command), ("Declaration", #selector(declaration(_:)), "b", .command), ("-", nil, "", []), ("Comment to Agent…", #selector(goComment(_:)), "m", [.command, .shift]), ("Mention to Claude Code", #selector(mention(_:)), "k", [.command, .option])])
		add("Review", [("Open Review", #selector(openReview(_:)), "r", [.command, .shift]), ("-", nil, "", []),
			("Next", #selector(nextStep(_:)), "]", [.command, .option]), ("Previous", #selector(previousStep(_:)), "[", [.command, .option]), ("-", nil, "", []),
			("Accept Change", #selector(acceptStep(_:)), "y", [.command, .option]), ("Reject Change", #selector(rejectStep(_:)), "n", [.command, .option]), ("-", nil, "", []),
			("Close Review", #selector(closeReview(_:)), "", [])])
		add("View", [("Files", #selector(side(_:)), "1", .command), ("Changelog", #selector(changelogPanel(_:)), "6", .command), ("Designer", #selector(designPanel(_:)), "7", .command), ("Inspiration", #selector(scoutPanel(_:)), "5", .command), ("Project Settings", #selector(projectPanel(_:)), "4", .command), ("Worktrees", #selector(worktreePanel(_:)), "3", .command),("Memory", #selector(memoryPanel(_:)), "8", .command),("Git", #selector(gitPanel(_:)), "9", .command),("Inline Diff", #selector(flip(_:)), "d", [.command, .shift]), ("-", nil, "", []), ("Zoom In", #selector(zoomIn(_:)), "+", .command), ("Zoom In", #selector(zoomIn(_:)), "=", .command), ("Zoom Out", #selector(zoomOut(_:)), "-", .command), ("Actual Size", #selector(zoomReset(_:)), "0", .command), ("Increase Font Size", #selector(zoomIn(_:)), ".", [.control, .shift]), ("Decrease Font Size", #selector(zoomOut(_:)), ",", [.control, .shift]), ("Reset Font Size", #selector(zoomReset(_:)), "0", [.control, .shift])])
		NSApp.mainMenu = main
	}

	func applicationDidFinishLaunching(_ notification: Notification) {
		menu()
		let config = WKWebViewConfiguration()
		config.setURLSchemeHandler(Files(), forURLScheme: "slyed")
		config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "editor")
		config.userContentController.addUserScript(WKUserScript(source: probing, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
		web = WKWebView(frame: .zero, configuration: config)
		web.setValue(false, forKey: "drawsBackground")
		model.ask = { [unowned self] in self.show($0) }
		model.flip = { [unowned self] in self.flip(nil) }
		model.flipSides = { [unowned self] in self.flipSides(nil) }
		model.format = { [unowned self] in self.format(nil) }
		model.act = { [unowned self] in self.gitRun($0) }
		model.openGit = { [unowned self] in self.gitPanel(nil) }
		model.choose = { [unowned self] in self.pick(nil) }
		model.changed = { [unowned self] in self.refresh() }
		model.warp = { [unowned self] in
			let tray = (cache as NSString).deletingLastPathComponent + "/tray"
			let pid = pid_t((try? String(contentsOfFile: tray + "/pid", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
			guard pid > 0, kill(pid, 0) == 0 else {
				self.model.status = "the tray is not running"
				return
			}
			guard CGPreflightScreenCaptureAccess() else {
				CGRequestScreenCaptureAccess()
				NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
				self.model.status = "warp waits for Screen Recording to be allowed for Slyed in System Settings"
				return
			}
			let target = self.model.file.isEmpty ? self.model.root : self.model.file
			guard !self.model.file.isEmpty || !self.top.isEmpty else {
				self.model.status = "nothing to warp, " + self.model.short(target) + " is in no git repository"
				return
			}
			if !self.model.file.isEmpty {
				let dir = (target as NSString).deletingLastPathComponent
				guard !git(dir, ["log", "-n", "1", "--format=%h", "--follow", "--", target]).out.isEmpty || !git(dir, ["diff", "--numstat", "HEAD", "--", target]).out.isEmpty else {
					self.model.status = "nothing to warp, " + (target as NSString).lastPathComponent + " has no git history"
					return
				}
			}
			try? "open \(Int(Date().timeIntervalSince1970))\nchanges \(target)".write(toFile: tray + "/play", atomically: true, encoding: .utf8)
		}
		model.impact = { [unowned self] in
			let tray = (cache as NSString).deletingLastPathComponent + "/tray"
			let pid = pid_t((try? String(contentsOfFile: tray + "/pid", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
			guard pid > 0, kill(pid, 0) == 0 else {
				self.model.status = "the tray is not running"
				return
			}
			guard CGPreflightScreenCaptureAccess() else {
				CGRequestScreenCaptureAccess()
				NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
				self.model.status = "impact waits for Screen Recording to be allowed for Slyed in System Settings"
				return
			}
			try? "open \(Int(Date().timeIntervalSince1970))\nimpact".write(toFile: tray + "/play", atomically: true, encoding: .utf8)
		}
		model.compare = { [unowned self] ref in
			self.model.base = ref
			self.model.diff = true
			self.model.sides = false
			self.model.gitOpen = false
			if !self.model.file.isEmpty {
				self.show(self.model.file, record: false)
			}
		}
		let commands: [(String, String, String, Selector)] = [("Go to File…", "⇧⌘O", "doc.text.magnifyingglass", #selector(goFile(_:))), ("Recent Files", "⌘E", "clock", #selector(goRecent(_:))),
			("Go to Line…", "⌘L", "number", #selector(goLine(_:))), ("Go to Declaration", "⌘B", "arrow.turn.down.right", #selector(declaration(_:))), ("Back", "⌘[", "chevron.left", #selector(back(_:))),
			("Forward", "⌘]", "chevron.right", #selector(forward(_:))), ("Format File", "", "wand.and.stars", #selector(format(_:))), ("Save", "⌘S", "square.and.arrow.down", #selector(save(_:))),
			("Open…", "⌘O", "folder", #selector(pick(_:))), ("Toggle Files Sidebar", "⌘1", "sidebar.left", #selector(side(_:))), ("Inline Diff", "⇧⌘D", "plusminus", #selector(flip(_:))),
			("Side by Side Diff", "", "square.split.2x1", #selector(flipSides(_:))), ("Comment to Agent…", "⇧⌘M", "text.bubble", #selector(goComment(_:))), ("Mention to Claude Code", "⌥⌘K", "at", #selector(mention(_:))), ("Copy Path", "", "doc.on.doc", #selector(copyPath(_:))),
			("Copy Path and Line", "", "doc.on.doc", #selector(copySpot(_:))), ("Reveal in Finder", "", "folder", #selector(reveal(_:))), ("Zoom In", "⌘=", "plus.magnifyingglass", #selector(zoomIn(_:))),
			("Zoom Out", "⌘−", "minus.magnifyingglass", #selector(zoomOut(_:))), ("Actual Size", "⌘0", "1.magnifyingglass", #selector(zoomReset(_:))), ("Find a Language Server", "", "shippingbox", #selector(findServer(_:))),
			("Open Review", "⇧⌘R", "checklist", #selector(openReview(_:))), ("Next Change", "⌥⌘]", "chevron.down", #selector(nextStep(_:))),
			("Previous Change", "⌥⌘[", "chevron.up", #selector(previousStep(_:))), ("Accept Change", "⌥⌘Y", "checkmark.circle", #selector(acceptStep(_:))), ("Reject Change", "⌥⌘N", "xmark.circle", #selector(rejectStep(_:))), ("Close Review", "", "xmark", #selector(closeReview(_:)))]
		model.actions = commands.map { title, hint, icon, action in
			Hit(id: "action " + title, section: "Actions", icon: icon, title: title, detail: "", hint: hint) { [unowned self] in _ = self.perform(action, with: nil) }
		}
		model.show = { [unowned self] mode in
			self.model.mode = mode
		}
		model.review = { [unowned self] path, who in
			self.model.diff = true
			self.model.sides = false
			self.reading = who
			self.show(path)
		}
		model.comment = { [unowned self] in self.comment($0) }
		model.store = { [unowned self] in self.store($0, $1) }
		model.answer = { [unowned self] agent, text in
			self.model.status = self.post(agent.socket, text) ? "answer sent to " + agent.name : "not sent to " + agent.name
			let ruled = agent.questions.map { $0.components(separatedBy: "\t") }.filter { $0.count > 1 && text.range(of: "\\b" + $0[0] + "\\b", options: [.regularExpression, .caseInsensitive]) != nil }
			if !ruled.isEmpty {
				let body = ruled.map { "- " + $0[0] + ": " + $0[1] + "\n  " + text.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n")
				DispatchQueue.global().async { self.minute(self.held(agent), "Answers", body) }
			}
			if self.model.talk?.agent?.id == agent.id {
				self.model.talk?.lines.append("**You** " + text)
			}
			note("comments.log", agent.name + " answer")
		}
		model.jump = { [unowned self] path, line in
			self.pending = line
			self.show(path)
		}
		model.line = { [unowned self] in self.pad.show($0, 0) }
		model.done = { [unowned self] in
			self.win.makeFirstResponder(self.model.media.isEmpty && !self.model.file.isEmpty ? self.pad : self.web)
		}
		NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [unowned self] event in
			if let slate = self.sheet.slate, self.win.firstResponder === slate {
				if self.struck("accept", event) {
					self.sheet.settle(true)
					return nil
				}
				return event
			}
			if self.model.boardOpen, self.model.graph, !self.model.hidden.contains("chat"), self.model.palette.isEmpty, self.model.talk == nil, !self.model.requesting, event.keyCode == 36 || event.keyCode == 76, [.command, .control].contains(event.modifierFlags.intersection([.command, .control, .option, .shift])) {
				withAnimation(.easeOut(duration: 0.2)) { self.model.whole.toggle() }
				return nil
			}
			if self.model.reviewing || self.model.questioning, self.model.palette.isEmpty, !self.model.gitOpen, !self.model.boardOpen {
				let held = event.modifierFlags.intersection([.command, .control, .option, .shift])
				if held == .option, event.keyCode == 126 || event.keyCode == 125 {
					self.walk(event.keyCode == 125)
					return nil
				}
				if self.model.reviewing, self.struck("ask", event) {
					self.ask(self.model.pulse.draft)
					self.model.pulse.draft = ""
					return nil
				}
				if self.model.reviewing, event.keyCode == 36 || event.keyCode == 76, held == [.shift, .command] || held == [.shift, .control] || held == [.shift, .option] {
					self.judgeAll(self.model.plan, held == [.shift, .option] ? "rejected" : "accepted")
					return nil
				}
				if self.struck("accept", event) || self.struck("reject", event) {
					self.judge(self.model.reviewing ? self.model.hunk : self.model.question, self.struck("reject", event) ? "rejected" : "accepted")
					return nil
				}
			}
			if !self.model.reviewing, self.model.sheeted || self.model.noting, self.model.palette.isEmpty, !self.model.boardOpen, self.struck("ask", event) || self.struck("accept", event), !self.model.pulse.draft.isEmpty {
				self.ask(self.model.pulse.draft)
				self.model.pulse.draft = ""
				return nil
			}
			if self.model.screen == "changelog", !self.model.reviewing, !self.model.questioning, self.model.palette.isEmpty, !self.model.gitOpen, !self.model.boardOpen, !self.model.kitOpen, !self.model.memoryOpen {
				if event.modifierFlags.intersection([.command, .control, .option, .shift]) == .option, event.keyCode == 126 || event.keyCode == 125 {
					self.stepLine(event.keyCode == 125)
					return nil
				}
				if self.struck("accept", event) || self.struck("reject", event) {
					self.judgeLine(self.struck("reject", event) ? "rejected" : "accepted")
					return nil
				}
			}
			if event.keyCode == 53, self.model.memoryOpen {
				self.model.memoryOpen = false
				return nil
			}
			if !self.model.screen.isEmpty, self.model.palette.isEmpty, !self.model.boardOpen, !self.model.kitOpen, !self.model.gitOpen, event.charactersIgnoringModifiers == "w", event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command {
				self.model.screen = ""
				return nil
			}
			if self.model.screen == "scout", !self.model.reviewing, !self.model.questioning, self.model.palette.isEmpty, !self.model.gitOpen, !self.model.boardOpen, !self.model.kitOpen, !self.model.memoryOpen {
				if event.modifierFlags.intersection([.command, .control, .option, .shift]) == .option, event.keyCode == 126 || event.keyCode == 125 {
					self.stepScout(event.keyCode == 125)
					return nil
				}
				if self.struck("accept", event) || self.struck("reject", event) {
					self.judgeScout(self.struck("reject", event) ? "dropped" : "look")
					return nil
				}
			}
			if self.model.screen == "design", !self.model.reviewing, !self.model.questioning, self.model.palette.isEmpty, !self.model.gitOpen, !self.model.boardOpen, !self.model.kitOpen, !self.model.memoryOpen {
				if event.modifierFlags.intersection([.command, .control, .option, .shift]) == .option, event.keyCode == 126 || event.keyCode == 125 {
					self.stepDesign(event.keyCode == 125)
					return nil
				}
				if self.model.studio.part != "spec", self.model.studio.opened == 0, self.struck("accept", event) || self.struck("reject", event) {
					self.judgeDesign(self.struck("reject", event) ? "rejected" : "accepted")
					return nil
				}
				if event.keyCode == 53, self.model.studio.opened > 0 {
					self.model.studio.opened = 0
					self.model.studio.region = nil
					return nil
				}
			}
			if event.keyCode == 53, !self.model.screen.isEmpty, self.model.palette.isEmpty, !self.model.boardOpen, !self.model.kitOpen, !self.model.memoryOpen, !self.model.gitOpen, !self.model.setOpen, self.model.talk == nil, !self.model.requesting {
				self.model.screen = ""
				return nil
			}
			guard event.keyCode == 53, self.model.gitOpen || self.model.setOpen || self.model.kitOpen || self.model.talk != nil || self.model.requesting || !self.model.palette.isEmpty || self.model.boardOpen else { return event }
			if self.model.requesting {
				self.model.requesting = false
				return nil
			}
			if self.model.talk != nil {
				self.model.talk = nil
				return nil
			}
			if self.model.boardOpen, !self.model.needle.isEmpty, !self.model.gitOpen, !self.model.setOpen, !self.model.kitOpen, self.model.palette.isEmpty {
				self.model.needle = ""
				return nil
			}
			if !self.model.gitOpen && !self.model.setOpen && !self.model.kitOpen && self.model.palette.isEmpty {
				self.model.boardOpen = false
			}
			self.model.gitOpen = false
			self.model.setOpen = false
			self.model.kitOpen = false
			if !self.model.palette.isEmpty {
				self.model.close()
			}
			return nil
		}
		NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [unowned self] event in
			if event.modifierFlags.intersection([.command, .control, .option]).isEmpty, self.model.over, event.hasPreciseScrollingDeltas {
				if event.phase == .began {
					self.swiped = 0
					self.fired = false
				}
				if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) * 1.5 {
					self.swiped += event.scrollingDeltaX
					if !self.fired, abs(self.swiped) > 70, event.momentumPhase == [] {
						self.fired = true
						self.swiped > 0 ? self.back(nil) : self.forward(nil)
					}
					return nil
				}
				return event
			}
			guard event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) else { return event }
			self.rolled += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.1 : 1)
			if abs(self.rolled) >= 1 {
				self.zoom(self.model.over, self.rolled > 0 ? 0.05 : -0.05)
				self.rolled = 0
			}
			return nil
		}
		model.decide = { [unowned self] in self.decide($0) }
		model.visit = { [unowned self] change in self.model.questioning ? self.turn(change) : self.seek(self.model.hunks.firstIndex { $0.change == change } ?? -1) }
		model.judge = { [unowned self] in self.judge($0, $1) }
		model.audit = { [unowned self] in self.audit($0) }
		model.converse = { [unowned self] in self.converse($0, $1, $2, $3) }
		model.openKit = { [unowned self] in self.kitPanel(nil) }
		model.openMemory = { [unowned self] in self.memoryPanel(nil) }
		model.openQuestions = { [unowned self] in self.openQuestions() }
		model.respond = { [unowned self] at, pick in
			self.turn(at)
			self.model.pulse.draft = pick
			self.rule(at, "answered")
		}
		model.recall.load = { [unowned self] in self.loadMemory() }
		model.recall.seek = { [unowned self] in self.seekMemory() }
		model.recall.save = { [unowned self] in self.saveMemory() }
		model.recall.drop = { [unowned self] in self.dropMemory() }
		model.recall.align = { [unowned self] in self.alignMemory() }
		model.recall.decide = { [unowned self] in self.decideLesson($0, $1) }
		model.recall.auto = { [unowned self] in self.autoMemory($0) }
		model.recall.turn = { [unowned self] in self.openTurn() }
		model.openChangelog = { [unowned self] in self.changelogPanel(nil) }
		model.stepLine = { [unowned self] in self.stepLine($0) }
		model.addLine = { [unowned self] in self.addLine() }
		model.judgeLine = { [unowned self] in self.judgeLine($0) }
		model.chronicle.load = { [unowned self] in self.loadChangelog() }
		model.chronicle.include = { [unowned self] in self.includeTask($0, $1) }
		model.chronicle.change = { [unowned self] in self.changeLine($0) }
		model.chronicle.describe = { [unowned self] in self.describeChangelog() }
		model.chronicle.ask = { [unowned self] in self.draftChangelog() }
		model.chronicle.write = { [unowned self] in self.writeChangelog() }
		model.chronicle.target = { [unowned self] in self.targetChangelog() }
		model.openDesign = { [unowned self] in self.designPanel(nil) }
		model.lectern.run = { [unowned self] in self.model.lectern.web?.evaluateJavaScript($0) }
		model.stepDesign = { [unowned self] in self.stepDesign($0) }
		model.judgeDesign = { [unowned self] in self.judgeDesign($0) }
		model.urlDesign = { [unowned self] in self.urlDesign() }
		model.studio.load = { [unowned self] in self.loadDesign() }
		model.studio.add = { [unowned self] in self.addDesign($0) }
		model.studio.drop = { [unowned self] in self.dropDesign($0) }
		model.studio.paste = { [unowned self] in self.pasteDesign() }
		model.studio.files = { [unowned self] in self.filesDesign() }
		model.studio.make = { [unowned self] in self.makeConcept() }
		model.studio.take = { [unowned self] in self.takeDesign($0, $1, $2) }
		model.studio.finding = { [unowned self] in self.findingDesign($0, $1) }
		model.studio.pin = { [unowned self] in self.pinDesign() }
		model.studio.round = { [unowned self] in self.roundDesign() }
		model.studio.keep = { [unowned self] in self.keepDesign() }
		model.studio.remove = { [unowned self] in self.removeDesign() }
		model.openScout = { [unowned self] in self.scoutPanel(nil) }
		model.openProject = { [unowned self] in self.projectPanel(nil) }
		model.openWorktrees = { [unowned self] in self.worktreePanel(nil) }
		model.grove.load = { [unowned self] in self.loadWorktrees() }
		model.gate = { [unowned self] in self.gateItem($0, $1, $2, $3) }
		model.allow = { [unowned self] in self.allowSystem($0, $1) }
		model.unrule = { [unowned self] in self.unrule($0) }
		model.untree = { [unowned self] in self.dropWorktrees($0) }
		model.stepScout = { [unowned self] in self.stepScout($0) }
		model.judgeScout = { [unowned self] in self.judgeScout($0) }
		model.lookout.load = { [unowned self] in self.loadScout() }
		model.lookout.seek = { [unowned self] in self.seekScout() }
		model.lookout.open = { [unowned self] in self.openFind($0) }
		model.lookout.board = { [unowned self] in self.boardFind($0) }
		model.lookout.analyse = { [unowned self] in self.analyseFind($0) }
		model.take = { [unowned self] in self.take($0, $1, $2, $3) }
		model.aim = { [unowned self] in self.aim($0, $1) }
		model.reopen = { [unowned self] in self.load(plan: $0) }
		model.rereview = { [unowned self] in self.rereview($0) }
		model.judgeAll = { [unowned self] in self.judgeAll($0, $1) }
		sheet.amend = { [unowned self] in self.amend($0, $1, $2, $3) }
		sheet.resized = { [unowned self] part in
			self.model.splits["split.review"] = part
			self.store("split.review", String(format: "%.3f", part))
		}
		model.walk = { [unowned self] in self.walk($0) }
		model.get = { [unowned self] in self.index.get($0, $1, $2) }
		model.getSymbols = { [unowned self] in self.index.getSymbols($0, $1, $2) }
		model.look = { [unowned self] in self.look($0) }
		model.magnify = { [unowned self] in self.zoom(false, $0, false) }
		model.enlarge = { [unowned self] in self.zoom(false, $0, true) }
		model.remark = { [unowned self] in
			self.model.noting = true
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.model.pulse.focus += 1 }
		}
		sheet.build = { [unowned self] menu in
			let item = menu.addItem(withTitle: "Send to Agent…", action: #selector(self.goComment(_:)), keyEquivalent: "")
			item.target = self
		}
		model.inquire = { [unowned self] in self.ask($0) }
		model.unmark = { [unowned self] in
			if !self.model.sheeted {
				self.pad.setSelectedRange(NSRange(location: self.pad.selectedRange().location, length: 0))
			}
			self.sheet.others = []
			self.sheet.chosen = nil
			self.sheet.needsDisplay = true
			self.model.pulse.mark = ""
		}
		sheet.marked = { [unowned self] in
			guard self.sheet.chosen != nil || !self.sheet.others.isEmpty else {
				self.model.pulse.mark = ""
				return
			}
			self.model.pulse.mark = self.sheet.selections().filter { $0.hunk < self.sheet.hunks.count }.map { chosen in
				let change = self.sheet.hunks[chosen.hunk].change
				let name = change < self.sheet.paths.count ? (self.sheet.paths[change] as NSString).lastPathComponent : ""
				let count = chosen.text.split(separator: "\n", omittingEmptySubsequences: false).count
				return name + ":\(chosen.line)" + (chosen.end > chosen.line ? "-\(chosen.end)" : "") + " · \(count) " + (count == 1 ? "line" : "lines")
			}.joined(separator: "\n")
		}
		pad.build = { [unowned self] in self.menu($0) }
		let code = model.zoomed * 0.8
		sheet.scale = code
		sheet.measure()
		pad.size(code)
		pad.edited = { [unowned self] text in
			let path = self.pad.path
			self.model.dirty.insert(path)
			self.win.isDocumentEdited = true
			self.settle(path, text)
			self.count()
			self.read()
			if self.model.diff || self.model.sides {
				self.contrast()
			}
			if self.model.preview {
				self.feed(text)
			}
		}
		pad.moved = { [unowned self] in self.read() }
		twin.isEditable = false
		twin.shade = 0xf75464
		twin.size(code)
		model.pulse.zoom = code
		pad.scrolled = { [unowned self] in
			guard self.model.twinned else { return }
			let top = self.pad.top()
			var shift = 0
			for change in self.pad.changes where change.from < top && change.id < self.cuts.count {
				shift += self.cuts[change.id].removed - self.cuts[change.id].added
			}
			self.twin.rise(max(1, top + shift))
		}
		pad.resolve = { [unowned self] in self.resolve($0, $1) }
		pad.tidied = { [unowned self] in self.format(nil) }
		pad.ask = { [unowned self] method, text, line, character, options, answer in self.lsp(method, self.pad.path, text, line, character, options, answer) }
		pad.go = { [unowned self] path, line in
			self.pending = line
			self.show(path)
		}
		sheet.measure()
		sheet.pick = { [unowned self] id in
			if self.model.reviewing {
				self.seek(id)
			} else {
				self.sheet.focus(id)
				self.model.region = "region \(id + 1) of \(self.sheet.hunks.count)"
			}
		}
		sheet.autoresizingMask = [.width]
		scroller.documentView = sheet
		scroller.hasVerticalScroller = true
		scroller.scrollerStyle = .overlay
		scroller.verticalScroller = Scroller()
		scroller.backgroundColor = Sheet.tone(0x1e1f22)
		scroller.contentView.postsBoundsChangedNotifications = true
		scroller.contentView.postsFrameChangedNotifications = true
		NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroller.contentView, queue: .main) { [unowned self] _ in self.sheet.needsDisplay = true }
		NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: scroller.contentView, queue: .main) { [unowned self] _ in self.sheet.arrange() }
		model.resume = { [unowned self] in self.resume() }
		model.back = { [unowned self] in self.back(nil) }
		model.forward = { [unowned self] in self.forward(nil) }
		model.turned = { [unowned self] in self.record(self.here($0)) }
		NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { [unowned self] event in
			guard event.buttonNumber == 3 || event.buttonNumber == 4 else { return event }
			event.buttonNumber == 3 ? self.back(nil) : self.forward(nil)
			return nil
		}
		model.leave = { [unowned self] in self.leave() }
		ide.workspaceFolders = { [unowned self] in self.model.root.isEmpty || self.model.roots.contains(self.model.root) ? self.model.roots : self.model.roots + [self.model.root] }
		ide.call = { [unowned self] in self.tool($0, $1, $2, $3) }
		ide.connected = { [unowned self] in
			self.model.claude = true
			self.model.status = "Claude Code connected"
			self.spotted = ""
			self.select(self.model.file, self.model.pulse.cursor)
		}
		ide.closed = { [unowned self] client in
			self.model.claude = !self.ide.clients.isEmpty
			self.withdraw { $0.client == client }
		}
		folders = model.$roots.combineLatest(model.$root).receive(on: DispatchQueue.main).sink { [unowned self] _ in self.ide.write() }
		closing = model.$boardOpen.combineLatest(model.$memoryOpen, model.$kitOpen, model.$screen).receive(on: DispatchQueue.main).sink { [unowned self] board, memory, kit, screen in
			let (changelog, design, scout) = (screen == "changelog", screen == "design", screen == "scout")
			if !scout, !self.model.lookout.items.isEmpty {
				self.model.lookout.items = []
				self.model.lookout.ranks = [:]
			}
			if !design, !self.model.studio.shots.isEmpty || !self.model.studio.concepts.isEmpty {
				self.model.studio.shots = []
				self.model.studio.concepts = []
				self.model.studio.boards = []
				self.model.studio.picked = []
				self.model.studio.opened = 0
				Plates.shared.held.removeAllObjects()
			}
			if !changelog, !self.model.chronicle.items.isEmpty || !self.model.chronicle.lines.isEmpty {
				self.model.chronicle.items = []
				self.model.chronicle.loose = []
				self.model.chronicle.lines = []
				self.model.chronicle.routes = []
				self.model.chronicle.at = -1
			}
			if !board {
				self.streamed = [:]
				self.carded = [:]
				self.model.live.feeds = []
				self.model.live.commits = []
				self.model.live.cards = []
			}
			if !memory {
				self.model.recall.memos = []
				self.model.recall.stores = []
				self.model.recall.sessions = []
				self.model.recall.scores = [:]
				self.model.recall.lessons = []
			}
			if !kit {
				self.model.kit = Model.Kit()
			}
		}
		easing = model.$screen.combineLatest(model.$mode, model.$file, model.$canvas).receive(on: DispatchQueue.main).sink { [unowned self] screen, mode, file, canvas in self.syncCanvas(screen, mode, file, canvas) }
		heeding = DistributedNotificationCenter.default().addObserver(forName: Notification.Name("slycbar.changed"), object: nil, queue: .main) { [unowned self] note in
			let parts = (note.object as? String ?? "").components(separatedBy: "\t")
			if parts.count == 2 { self.changed(parts[0], parts[1]) }
		}
		signal(SIGTERM, SIG_IGN)
		quit.setEventHandler { [unowned self] in
			self.ending = true
			NSApp.terminate(nil)
		}
		quit.resume()
		ide.start()
		Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [unowned self] _ in
			self.watch()
			self.recheck()
			self.retalk()
			self.tune()
		}
		Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [unowned self] _ in
			if self.model.boardOpen {
				self.stream()
			}
		}
		model.stream = { [unowned self] in self.stream() }
		watch()
		model.up = { [unowned self] in
			let parent = (self.model.root as NSString).deletingLastPathComponent
			guard !parent.isEmpty, parent != self.model.root else { return }
			self.model.open.insert(self.model.root)
			self.model.roots.removeAll { $0 == self.model.root }
			self.model.adopt(parent)
			self.refresh()
		}
		servers.status = { [unowned self] in self.model.server = $0 }
		servers.text = { [unowned self] path in path == self.pad.path ? self.pad.string : self.drafts[path] ?? self.decode(path) }
		servers.diagnosed = { [unowned self] path, list in
			self.diagnostics[path] = list
			let rows: [[String: Any]] = list.map { d in
				let range = d["range"] as? [String: Any] ?? [:]
				let start = range["start"] as? [String: Any] ?? [:]
				let end = range["end"] as? [String: Any] ?? [:]
				return ["line": (start["line"] as? Int ?? 0) + 1, "column": (start["character"] as? Int ?? 0) + 1,
					"endLine": (end["line"] as? Int ?? 0) + 1, "endColumn": (end["character"] as? Int ?? 0) + 1,
					"message": d["message"] as? String ?? "", "severity": (d["severity"] as? Int ?? 1) == 1 ? "error" : "warning"]
			}
			if path == self.pad.path {
				self.pad.mark(rows)
				self.read()
			}
		}

		let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
		let size = NSSize(width: min(1280, screen.width * 0.7), height: min(860, screen.height * 0.8))
		win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
		win.title = "Slyed"
		win.isReleasedWhenClosed = false
		win.appearance = NSAppearance(named: .darkAqua)
		win.titlebarAppearsTransparent = true
		win.titleVisibility = .hidden
		win.isOpaque = false
		win.backgroundColor = .clear
		win.delegate = self
		heed = win.observe(\.firstResponder, options: [.new]) { [unowned self] window, _ in
			let held = window.firstResponder as? NSView
			let pane = held.map { $0.isDescendant(of: self.web) ? "preview" : $0.isDescendant(of: self.editor.0) ? "code" : "" } ?? ""
			DispatchQueue.main.async {
				if self.model.pane != pane {
					self.model.pane = pane
				}
			}
		}
		let shell = NSHostingView(rootView: Shell(model: model, web: web, sheet: scroller, pad: editor.0, twin: mirror.0))
		shell.sizingOptions = []
		let glass = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
		glass.material = .hudWindow
		glass.blendingMode = .behindWindow
		glass.state = .active
		shell.frame = glass.bounds
		shell.autoresizingMask = [.width, .height]
		glass.addSubview(shell)
		win.contentView = glass
		win.setFrameAutosaveName("editor")
		if win.frame.origin == .zero {
			win.center()
		}
		bar.edit = { [unowned self] in
			self.surface()
			self.seeking = true
			self.watch()
		}
		bar.start()
		if !CommandLine.arguments.contains("tray") {
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
				if !self.quiet {
					self.surface()
				}
			}
		}
		first += CommandLine.arguments.dropFirst().filter { $0.hasPrefix("/") }
		DispatchQueue.main.async { self.begin() }
	}
}

if CommandLine.arguments.count > 1 && CommandLine.arguments[1] == "default" {
	let named = ["public.plain-text", "public.source-code", "public.script", "public.shell-script", "public.json", "public.xml", "public.yaml", "public.css", "public.log",
		"public.comma-separated-values-text", "public.tab-separated-values-text", "net.daringfireball.markdown", "com.netscape.javascript-source", "public.swift-source",
		"public.c-source", "public.c-header", "public.c-plus-plus-source", "public.objective-c-source", "public.python-script", "public.ruby-script", "public.php-script",
		"public.perl-script", "com.sun.java-source", "public.make-source", "com.apple.property-list"]
	let extensions = ["ts", "tsx", "mts", "cts", "js", "jsx", "mjs", "cjs", "vue", "svelte", "go", "mod", "sum", "rs", "toml", "lock", "env", "ini", "conf", "cfg", "sql", "tengo", "tf", "tfvars", "hcl",
		"kt", "dart", "lua", "zig", "ex", "exs", "erl", "hs", "ml", "nim", "cs", "graphql", "proto", "gradle", "sh", "zsh", "bash", "fish", "yml", "yaml", "md", "txt", "json", "jsonl", "jsonc",
		"tsv", "csv", "log", "gitignore", "editorconfig", "tmpl", "scss", "less", "just", "mk", "diff", "patch", "swift", "py", "rb", "php", "java", "c", "h", "cpp", "hpp", "m", "mm", "xml", "plist", "css"]
	var types: [UTType] = []
	for type in named.compactMap({ UTType($0) }) + extensions.compactMap({ UTType(filenameExtension: $0) }) where !types.contains(type) {
		types.append(type)
	}
	let group = DispatchGroup()
	var failed: [String] = []
	for type in types {
		group.enter()
		NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type) { error in
			if error != nil {
				DispatchQueue.main.async { failed.append(type.identifier) }
			}
			group.leave()
		}
	}
	group.notify(queue: .main) {
		print("default for \(types.count - failed.count) of \(types.count) types")
		failed.forEach { print("not set: " + $0) }
		exit(failed.isEmpty ? 0 : 1)
	}
	RunLoop.main.run()
}

let host = Host()
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.delegate = host
NSApplication.shared.run()

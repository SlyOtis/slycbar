import AppKit
import UserNotifications
import Charts
import Combine
import Core
import Network
import SQLite3
import Store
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

let opening = NSLock()
var opened: Store?

func library() -> Store? {
	opening.lock()
	defer { opening.unlock() }
	if opened == nil {
		opened = Store(reading: database)
		if let opened {
			Core.reading(opened)
		}
	}
	return opened
}

func each(_ sql: String, _ args: [String] = [], _ body: ([String]) -> Void) {
	for row in library()?.rows(sql, args) ?? [] {
		body(row.map { ($0 as? String) ?? ($0 as? Int64).map { String($0) } ?? ($0 as? Double).map { String($0) } ?? "" })
	}
}

func taskRows(_ main: String, _ keys: [String] = ["parent", "depends", "relations", "title", "type", "domain", "size", "status", "tree", "session", "review", "blocked_from", "retries", "github", "assignee", "description", "tags", "scope", "repos", "skills", "base", "commits", "created_at", "updated_at", "images"]) -> [[String: String]] {
	var known = false
	each("SELECT id FROM projects WHERE root = ?", [main]) { _ in known = true }
	guard known else { return [] }
	var order: [String] = []
	var found: [String: [String: String]] = [:]
	each("SELECT t.id, " + keys.map { "t." + $0 }.joined(separator: ", ") + " FROM tasks t WHERE t.project_id = (SELECT id FROM projects WHERE root = ?) ORDER BY t.id", [main]) { row in
		order.append(row[0])
		found[row[0]] = ["id": row[0], "asked": "0"].merging(zip(keys, row.dropFirst()).map { ($0, $1) }) { _, new in new }
	}
	each("SELECT task_id, count(*) FROM questions WHERE project_id = (SELECT id FROM projects WHERE root = ?) AND task_id IS NOT NULL AND answer IS NULL GROUP BY task_id", [main]) { row in
		found[row[0]]?["asked"] = row[1]
	}
	return order.compactMap { found[$0] }
}

func taskText(_ main: String, _ id: String) -> String {
	var parts: [String] = []
	each("SELECT '# ' || title, words FROM tasks WHERE project_id = (SELECT id FROM projects WHERE root = ?) AND id = ?", [main, id]) { parts += [$0[0], $0[1]] }
	each("SELECT '## ' || heading, body FROM task_sections WHERE project_id = (SELECT id FROM projects WHERE root = ?) AND task_id = ? ORDER BY id", [main, id]) { parts += [$0[0], $0[1]] }
	return parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
}

func taskFocus(_ main: String) -> String {
	var focus = ""
	each("SELECT coalesce(to_value, '') FROM task_board_revisions WHERE project_id = (SELECT id FROM projects WHERE root = ?) AND key = 'focus' ORDER BY id DESC LIMIT 1", [main]) { focus = $0[0] }
	return focus
}

func call(_ path: String, _ args: [String], dir: String? = nil, input: Data? = nil) -> (code: Int32, out: Data) {
	let task = Process()
	let pipe = Pipe()
	let feed = Pipe()
	task.executableURL = URL(fileURLWithPath: path)
	task.arguments = args
	if let dir {
		task.currentDirectoryURL = URL(fileURLWithPath: dir)
	}
	task.environment = tools()
	task.standardOutput = pipe
	task.standardError = FileHandle.nullDevice
	if input != nil {
		task.standardInput = feed
	}
	do {
		try task.run()
	} catch {
		return (127, Data())
	}
	if let input {
		feed.fileHandleForWriting.write(input)
		feed.fileHandleForWriting.closeFile()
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

func copy(_ text: String) {
	NSPasteboard.general.clearContents()
	NSPasteboard.general.setString(text, forType: .string)
}

func projectRoot(_ path: String) -> String {
	var folder: ObjCBool = false
	let dir = FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue ? path : (path as NSString).deletingLastPathComponent
	let top = String(decoding: git(dir, ["rev-parse", "--show-toplevel"]).out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
	return top.isEmpty ? dir : top
}

func plate(_ id: Int, _ full: Bool) -> NSImage? {
	library()?.rows(full ? "SELECT image FROM design_images WHERE id = ?" : "SELECT thumb FROM design_images WHERE id = ?", [id]).first.flatMap { NSImage(data: $0.data(0)) }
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


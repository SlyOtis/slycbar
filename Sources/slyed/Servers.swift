import AppKit
import SwiftUI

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

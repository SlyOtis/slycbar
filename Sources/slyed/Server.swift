import AppKit
import SwiftUI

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
	let writer = DispatchQueue(label: "no.slytech.slyed.server", qos: .userInitiated)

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
		let handle = input.fileHandleForWriting
		writer.async {
			guard self.process.isRunning, let data = try? JSONSerialization.data(withJSONObject: body) else { return }
			try? handle.write(contentsOf: Data("Content-Length: \(data.count)\r\n\r\n".utf8) + data)
		}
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

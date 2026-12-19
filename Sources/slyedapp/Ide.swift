import AppKit
import SwiftUI
import Network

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

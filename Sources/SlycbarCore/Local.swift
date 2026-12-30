import Foundation
import Kit

/// The model runtimes that run on this Mac. Ollama: its version, the models it has loaded, the models it holds on disk and the processes connected to it.
public enum Local {
	static let usage = "usage: slycbar local [--json|unload <model>]; lists every model runtime running on this Mac, Ollama, with the models it has loaded, their memory, the share on the gpu and when each unloads, the models on disk, and the processes connected to it; unload takes a loaded model out of memory, on disk it stays"

	/// The host and port Ollama listens on: OLLAMA_HOST without its scheme, the port 11434 when it names none.
	static func host(_ env: [String: String] = Base.env) -> String {
		var host = (env["OLLAMA_HOST"] ?? "").replacing(#/^[a-z]+:\/\//#, with: "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
		if host.isEmpty || host.hasPrefix("0.0.0.0") {
			host = "127.0.0.1" + host.dropFirst(host.isEmpty ? 0 : 7)
		}
		return host.contains(":") ? host : host + ":11434"
	}

	/// The loaded models of an /api/ps body: name, memory in kb, the percent of it on the gpu, the context length and when it unloads in epoch seconds.
	static func loaded(body: String) -> [Json] {
		let stamp = ISO8601DateFormatter()
		return ((Base.parse(body)?["models"] as? [Json]) ?? []).map { one in
			let size = (one["size"] as? NSNumber)?.doubleValue ?? 0
			let vram = (one["size_vram"] as? NSNumber)?.doubleValue ?? 0
			let details = one["details"] as? Json ?? [:]
			let until = stamp.date(from: (one["expires_at"] as? String ?? "").replacing(#/\.\d+/#, with: ""))?.timeIntervalSince1970
			return ["name": one["name"] as? String ?? one["model"] as? String ?? "", "kb": Int(size / 1024), "gpu": size > 0 ? Int((vram * 100 / size).rounded()) : 0,
				"ctx": one["context_length"] ?? NSNull(), "until": until.map { NSNumber(value: Int($0)) } ?? NSNull(),
				"params": details["parameter_size"] as? String ?? "", "quant": details["quantization_level"] as? String ?? ""]
		}
	}

	/// How many models an /api/tags body holds and their size on disk in kb.
	static func held(body: String) -> (count: Int, kb: Int) {
		let models = (Base.parse(body)?["models"] as? [Json]) ?? []
		return (models.count, Int(models.reduce(0.0) { $0 + ((($1["size"] as? NSNumber)?.doubleValue) ?? 0) } / 1024))
	}

	/// The processes that hold a connection to the port, from `lsof -Fpcn`: pid and name, each once, the listening side left out.
	static func clients(lsof: String, port: String) -> [(pid: String, name: String)] {
		var found: [(pid: String, name: String)] = []
		var pid = "", name = ""
		for line in lsof.split(separator: "\n") {
			let value = String(line.dropFirst())
			switch line.first {
			case "p": pid = value
			case "c": name = value
			case "n" where value.hasSuffix(":" + port) && value.contains("->") && !found.contains { $0.pid == pid }: found.append((pid, name))
			default: break
			}
		}
		return found
	}

	public static func all() -> [Json] {
		let host = host()
		let version = Base.get("http://" + host + "/api/version", timeout: 1)
		guard version.code == 200 else { return [] }
		let held = held(body: Base.get("http://" + host + "/api/tags", timeout: 2).text)
		let port = String(host.split(separator: ":").last ?? "")
		let clients: [Json] = clients(lsof: Base.run("/usr/sbin/lsof", ["-nP", "-iTCP:" + port, "-sTCP:ESTABLISHED", "-Fpcn"]).out, port: port).filter { $0.pid != String(ProcessInfo.processInfo.processIdentifier) }.map {
			let command = Base.run("/bin/ps", ["-o", "args=", "-p", $0.pid]).out.trimmingCharacters(in: .whitespacesAndNewlines)
			return ["pid": Int($0.pid) ?? 0, "name": $0.name, "command": String(command.prefix(200))]
		}
		return [["name": "Ollama", "version": Base.parse(version.text)?["version"] as? String ?? "", "host": host, "installed": held.count, "kb": held.kb,
			"models": loaded(body: Base.get("http://" + host + "/api/ps", timeout: 2).text), "clients": clients]]
	}

	/// The body that asks Ollama to take a model out of memory at once.
	static func parting(_ name: String) -> Data {
		Data(Base.text(["model": name, "keep_alive": 0]).utf8)
	}

	/// Takes a loaded model out of memory; on disk it stays.
	static func unload(_ name: String) -> Bool {
		Base.get("http://" + host() + "/api/generate", body: parting(name), timeout: 20).code == 200
	}

	/// Whether the pid holds a connection to a runtime.
	static func client(_ pid: String) -> Bool {
		Int(pid) != nil && all().contains { ($0["clients"] as? [Json] ?? []).contains { $0["pid"] as? Int == Int(pid) } }
	}

	public static func run(_ args: [String]) -> Int32 {
		if args.count == 2, args[0] == "unload" {
			guard unload(args[1]) else { return Base.fail("slycbar: ollama did not unload \(args[1])") }
			Base.say("unloaded \(args[1])")
			return 0
		}
		guard args.allSatisfy({ $0 == "--json" }) else { return Base.fail(usage, 2) }
		let found = all()
		if args.contains("--json") || isatty(1) == 0 {
			Base.say(Base.text(found, pretty: true))
			return 0
		}
		for one in found {
			Base.say("\(one["name"] ?? "") \(one["version"] ?? "")  \(one["host"] ?? "")  \(one["installed"] ?? 0) models on disk")
			for model in one["models"] as? [Json] ?? [] {
				Base.say("  loaded  \(model["name"] ?? "")  \((model["kb"] as? Int ?? 0) / 1024)M  gpu \(model["gpu"] ?? 0)%")
			}
			for client in one["clients"] as? [Json] ?? [] {
				Base.say("  client  \(client["pid"] ?? 0)  \(client["command"] ?? "")")
			}
		}
		return 0
	}
}

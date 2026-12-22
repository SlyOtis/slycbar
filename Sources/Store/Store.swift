import Foundation

/// The files slycbar keeps under ~/.slycbar: json files changed one writer at a time, and plain text files whose modification time says when they were put.
public struct Store {
	public static let home = "/.slycbar"

	public let dir: String

	public init(_ dir: String) {
		self.dir = dir
	}

	public func path(_ name: String) -> String {
		dir + "/" + name
	}

	/// Runs body while no other process or thread writes under dir. It is not entered twice by one caller.
	private func alone<T>(_ or: T, _ body: () -> T) -> T {
		try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		let fd = open(path(".lock"), O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
		guard fd >= 0 else { return or }
		defer { close(fd) }
		while flock(fd, LOCK_EX) != 0 {
			guard errno == EINTR else { return or }
		}
		return body()
	}

	private func save(_ name: String, _ data: Data) -> Bool {
		let target = path(name)
		try? FileManager.default.createDirectory(atPath: (target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		return (try? data.write(to: URL(fileURLWithPath: target), options: .atomic)) != nil
	}

	/// nil when the file holds something that is not a json object.
	private func parsed(_ name: String) -> [String: Any]? {
		guard FileManager.default.fileExists(atPath: path(name)) else { return [:] }
		guard let data = FileManager.default.contents(atPath: path(name)) else { return nil }
		return data.isEmpty ? [:] : (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
	}

	public func json(_ name: String) -> [String: Any] {
		parsed(name) ?? [:]
	}

	/// Changes a json file. One that cannot be read as json is left as it is, and false is returned.
	@discardableResult
	public func edit(_ name: String, _ change: (inout [String: Any]) -> Void) -> Bool {
		alone(false) {
			guard var all = parsed(name) else { return false }
			change(&all)
			guard JSONSerialization.isValidJSONObject(all), let data = try? JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return false }
			return save(name, data + Data("\n".utf8))
		}
	}

	public func text(_ name: String) -> String {
		FileManager.default.contents(atPath: path(name)).map { String(decoding: $0, as: UTF8.self) } ?? ""
	}

	/// When the file was last written, in seconds, 0 when there is none.
	public func at(_ name: String) -> Double {
		((try? FileManager.default.attributesOfItem(atPath: path(name)))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
	}

	@discardableResult
	public func put(_ name: String, _ body: String) -> Bool {
		save(name, Data(body.utf8))
	}

	@discardableResult
	public func append(_ name: String, _ text: String) -> Bool {
		alone(false) {
			let target = path(name)
			try? FileManager.default.createDirectory(atPath: (target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
			let fd = open(target, O_CREAT | O_WRONLY | O_APPEND | O_CLOEXEC, 0o644)
			guard fd >= 0 else { return false }
			let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
			return (try? file.write(contentsOf: Data(text.utf8))) != nil
		}
	}

	public func drop(_ name: String) {
		try? FileManager.default.removeItem(atPath: path(name))
	}

	public func names(_ folder: String) -> [String] {
		((try? FileManager.default.contentsOfDirectory(atPath: path(folder))) ?? []).sorted()
	}

	/// Creates the file for one holder, after dropping one older than stale seconds. False while another holds it.
	public func claim(_ name: String, _ body: String, stale: Double) -> Bool {
		alone(false) {
			if FileManager.default.fileExists(atPath: path(name)), Date().timeIntervalSince1970 - at(name) <= stale { return false }
			return save(name, Data(body.utf8))
		}
	}
}

public extension Store {
	static let accounts = "accounts.json"
	static let hosts = "hosts.json"

	static func state(_ name: String) -> String { "state/" + name }
	static func session(_ session: String) -> String { "statusline/" + session.replacingOccurrences(of: "/", with: "_") + ".json" }
	static func tokens(_ session: String) -> String { "statusline/" + session.replacingOccurrences(of: "/", with: "_") + ".tokens" }
}

import Foundation
import Store

public enum Index {
	public static var database = Base.env["SLYCBAR_DB"] ?? Base.home + "/.slycbar/slycbar.db"
	public static var opened: Store?
	public static var opening: ((Store) -> Void)?

	private static let lock = NSRecursiveLock()
	private static var kept: [String: Store] = [:]

	public static func open() -> Store? {
		open(database)
	}

	public static func open(_ path: String) -> Store? {
		lock.lock()
		defer { lock.unlock() }
		if let opened, opened.path == path { return opened }
		if let found = kept[path] {
			opened = found
			return found
		}
		guard let made = Store(path) else { return nil }
		kept[path] = made
		opened = made
		opening?(made)
		return made
	}
}

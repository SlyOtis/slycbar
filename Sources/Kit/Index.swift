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

	public static var graphed: GraphStore?
	static var attempted = ""

	public static func graph() -> GraphStore? {
		lock.lock()
		defer { lock.unlock() }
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

	public static func project(_ store: Store, _ root: String, create: Bool = false) -> Int? {
		if let found = store.rows("SELECT id FROM projects WHERE root = ?", [root]).first { return found.int(0) }
		guard create, let made = store.rows("INSERT INTO projects (root, state, at) VALUES (?, '', ?) RETURNING id", [root, Tasks.stamp()]).first?.int(0) else { return nil }
		return made
	}
}

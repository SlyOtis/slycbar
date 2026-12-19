import Foundation
import Store

public enum Index {
	public static var database = Base.env["SLYCBAR_DB"] ?? Base.home + "/.slycbar/slycbar.db"
	public static var opened: Store?
	public static var opening: ((Store) -> Void)?

	public static func open() -> Store? {
		if let opened, opened.path == database { return opened }
		opened = Store(database)
		if let opened {
			opening?(opened)
		}
		return opened
	}

	public static var graphed: GraphStore?
	static var attempted = ""

	public static func graph() -> GraphStore? {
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

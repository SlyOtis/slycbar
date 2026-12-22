import Foundation
import Store

public enum State {
	public static func feed(_ name: String) -> (body: String, at: Double) {
		(Index.store.text(Store.state(name)), Index.store.at(Store.state(name)))
	}

	public static func put(_ name: String, _ body: String?) {
		if let body {
			Index.store.put(Store.state(name), body)
		} else {
			Index.store.drop(Store.state(name))
		}
	}
}

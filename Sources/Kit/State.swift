import Foundation
import Store

public enum State {
	public static func feed(_ name: String) -> (body: String, at: Double) {
		guard let found = Index.open()?.rows("SELECT body, at FROM feeds WHERE name = ?", [name]).first else { return ("", 0) }
		return (found.text(0), ISO8601DateFormatter().date(from: found.text(1))?.timeIntervalSince1970 ?? 0)
	}

	public static func put(_ name: String, _ body: String?) {
		guard let store = Index.open() else { return }
		if let body {
			store.exec("INSERT INTO feeds (name, body, at) VALUES (?, ?, ?) ON CONFLICT (name) DO UPDATE SET body = excluded.body, at = excluded.at", [name, body, ISO8601DateFormatter().string(from: Date())])
		} else {
			store.exec("DELETE FROM feeds WHERE name = ?", [name])
		}
	}
}

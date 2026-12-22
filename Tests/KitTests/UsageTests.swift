import Foundation
import Store
import Testing
@testable import Kit

@Test func aReadingIsKeptOnlyUnderTheAccountItsLoginBelongsTo() {
	let file = Index.store.path(Store.accounts)
	#expect(!file.hasPrefix(NSHomeDirectory() + "/.slycbar"), "SLYCBAR_DIR is a scratch folder in the tests")
	guard !file.hasPrefix(NSHomeDirectory() + "/.slycbar") else { return }
	defer { try? FileManager.default.removeItem(atPath: Index.store.dir) }
	Accounts.change("a@acme.test", add: true) { $0["name"] = "A" }
	let usage = "{\"five_hour\":null,\"seven_day\":{\"utilization\":21,\"resets_at\":\"2026-12-22T06:00:00.5+00:00\"},\"limits\":[]}"
	Accounts.take("a@acme.test", usage: (200, usage), profile: (200, "{\"account\":{\"email\":\"b@acme.test\"}}"))
	#expect(Accounts.usage("a@acme.test")["seven"] == nil)
	#expect(Accounts.usage("a@acme.test")["error"] as? String == "login · it belongs to b@acme.test")
	Accounts.take("a@acme.test", usage: (200, usage), profile: (200, "{\"account\":{\"email\":\"a@acme.test\"},\"organization\":{\"subscription_status\":\"active\"}}"))
	#expect((Accounts.usage("a@acme.test")["seven"] as? Json)?["pct"] as? Int == 21)
	#expect(!(Accounts.usage("a@acme.test")["error"] is String))
	#expect(Accounts.known().first?.row["subscription"] as? String == "active")
}

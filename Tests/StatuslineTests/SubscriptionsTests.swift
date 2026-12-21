import Foundation
import Testing
import Kit
@testable import SlycbarCore

@Suite("Subscriptions")
struct SubscriptionsTests {
	let body = """
	{"plan_type": "free", "rate_limit": {"allowed": true, "limit_reached": false,
	"primary_window": {"used_percent": 42, "limit_window_seconds": 18000, "reset_after_seconds": 600, "reset_at": 1766300000},
	"secondary_window": {"used_percent": 7.5, "limit_window_seconds": 604800, "reset_after_seconds": 90000}},
	"credits": {"has_credits": false}}
	"""

	@Test func bodyBecomesLimits() {
		let found = Subscriptions.limits(body: body, now: 1000)
		#expect(found.map(\.label) == ["5h", "7d"])
		#expect(found.map(\.pct) == [42, 7.5])
		#expect(found[0].reset == 1766300000)
		#expect(found[1].reset == 91000.0)
	}

	@Test func bodyWithoutWindowsGivesNothing() {
		#expect(Subscriptions.limits(body: "{\"error\": {\"message\": \"no\"}}", now: 0).isEmpty)
		#expect(Subscriptions.limits(body: "not json", now: 0).isEmpty)
	}

	@Test func askedAgainOnlyAfter180Seconds() {
		#expect(Subscriptions.due(written: 0, now: 1000))
		#expect(!Subscriptions.due(written: 1000, now: 1179))
		#expect(Subscriptions.due(written: 1000, now: 1180))
	}

	@Test func newerStoredLimitsWinOverTheLog() {
		let log = [Subscriptions.Limit(label: "5h", pct: 10, reset: 5)]
		let held: Json = ["limits": [["label": "5h", "pct": 55, "reset": 9]], "at": 2000]
		#expect(Subscriptions.pick(held: held, log: log, loggedAt: 1000).first?.pct == 55)
		#expect(Subscriptions.pick(held: held, log: log, loggedAt: 3000).first?.pct == 10)
		#expect(Subscriptions.pick(held: [:], log: log, loggedAt: 1000).first?.pct == 10)
		#expect(Subscriptions.pick(held: held, log: [], loggedAt: 0).first?.pct == 55)
	}

	@Test func failedAskKeepsTheLimitsAndStoresTheError() {
		let first = Subscriptions.settle(held: [:], code: 200, body: body, now: 2000)
		#expect((first["limits"] as? [Json])?.count == 2)
		#expect(first["error"] is NSNull)
		let failed = Subscriptions.settle(held: first, code: 401, body: "{}", now: 3000)
		#expect(failed["error"] as? String == "http 401")
		#expect((failed["limits"] as? [Json])?.count == 2)
		#expect((failed["at"] as? NSNumber)?.doubleValue == 2000)
	}

	@Test func foundCarriesLive() {
		#expect(Subscriptions.Found(agent: "Codex", live: true).json["live"] as? Bool == true)
		#expect(Subscriptions.Found(agent: "Cursor").json["live"] as? Bool == false)
	}
}

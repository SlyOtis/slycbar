import Foundation
import Store
import Testing
@testable import Kit
@testable import tray

@Test func everyAccountIsAskedEvery180SecondsAndAFailedRenewalWaits() throws {
	func next(_ json: String) throws -> Double { try JSONDecoder().decode(Reading.Account.self, from: Data(json.utf8)).next }
	#expect(try next("{\"email\":\"a\",\"active\":true,\"at\":1000,\"retry\":9000}") == 1180)
	#expect(try next("{\"email\":\"a\",\"active\":false,\"at\":1000}") == 1180)
	#expect(try next("{\"email\":\"a\",\"active\":false,\"at\":1000,\"retry\":9000}") == 9000)
}

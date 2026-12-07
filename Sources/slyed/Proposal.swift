import AppKit
import SwiftUI

struct Proposal {
	let tab: String
	let path: String
	let contents: String
	let client: ObjectIdentifier
	let answer: ([[String: Any]]?) -> Void
}

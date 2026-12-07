import AppKit
import SwiftUI

struct MemoSession: Identifiable, Equatable {
	let id: String
	let store: String
	let session: String
	let title: String
	let rows: Int
	let t: String
	let transcript: String
}

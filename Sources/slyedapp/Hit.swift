import AppKit
import SwiftUI

struct Hit: Identifiable {
	let id: String
	let section: String
	let icon: String
	let title: String
	let detail: String
	let hint: String
	let run: () -> Void
}

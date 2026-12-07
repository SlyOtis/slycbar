import AppKit
import SwiftUI

struct Counts: View {
	let added: Int
	let removed: Int

	var body: some View {
		(Text(added > 0 ? "↑\(added)" : "").foregroundColor(Ink.good) + Text(added > 0 && removed > 0 ? " " : "") + Text(removed > 0 ? "↓\(removed)" : "").foregroundColor(Ink.bad))
			.font(.system(size: 10, weight: .medium)).monospacedDigit().fixedSize()
	}
}

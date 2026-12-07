import AppKit
import SwiftUI

struct Counts: View {
	let added: Int
	let removed: Int

	var body: some View {
		(Text(added > 0 ? "↑\(added)" : "").foregroundColor(Color(red: 0.42, green: 0.78, blue: 0.56)) + Text(added > 0 && removed > 0 ? " " : "") + Text(removed > 0 ? "↓\(removed)" : "").foregroundColor(Color(red: 1, green: 0.49, blue: 0.43)))
			.font(.system(size: 10, weight: .medium)).monospacedDigit().fixedSize()
	}
}

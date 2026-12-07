import AppKit
import SwiftUI

struct Tally: View {
	let count: Int

	var body: some View {
		if count > 0 {
			Text("\(count)").font(.system(size: 8, weight: .bold)).monospacedDigit().foregroundStyle(Color.white)
				.padding(.horizontal, 3).background(Capsule().fill(Ink.accent)).offset(x: 3, y: -2).allowsHitTesting(false)
		}
	}
}

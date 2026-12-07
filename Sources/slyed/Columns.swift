import AppKit
import SwiftUI

struct Columns: Layout {
	let weights: [CGFloat]

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
		let total = weights.reduce(0, +)
		let width = proposal.width ?? 0
		return CGSize(width: width, height: zip(subviews, weights).map { $0.sizeThatFits(ProposedViewSize(width: width * $1 / total - 6, height: nil)).height }.max() ?? 0)
	}

	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
		let total = weights.reduce(0, +)
		var x = bounds.minX
		for (view, weight) in zip(subviews, weights) {
			let width = bounds.width * weight / total
			view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: width - 6, height: nil))
			x += width
		}
	}
}

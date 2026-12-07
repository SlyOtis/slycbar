import AppKit
import SwiftUI

struct Meters: View {
	@ObservedObject var tick: Tick
	let scale: Double

	var body: some View {
		let meters = tick.meters
		let account = tick.account
		let parts = account.components(separatedBy: " · ")
		let letters = parts[0].split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
		if !meters.isEmpty {
			Color.clear.frame(height: 4)
			VStack(alignment: .leading, spacing: 8) {
				if !account.isEmpty {
					HStack(spacing: 8) {
						Text(letters).font(.system(size: 10 * scale, weight: .bold)).foregroundStyle(Color.white)
							.frame(width: 24 * scale, height: 24 * scale)
							.background(Circle().fill(LinearGradient(colors: [Ink.accent, Ink.accent.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)))
						VStack(alignment: .leading, spacing: 0) {
							Text(parts[0]).font(.system(size: 12 * scale, weight: .semibold)).lineLimit(1)
							if parts.count > 1 {
								Text(parts[1]).font(.system(size: 10 * scale)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
							}
						}
						Spacer(minLength: 0)
					}
					.tip("The Claude account that is signed in")
				}
				Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 5) {
					ForEach(meters) { meter in
						GridRow {
							Text(meter.id).font(.system(size: 10 * scale)).foregroundStyle(Ink.dim)
							GeometryReader { box in
								ZStack(alignment: .leading) {
									Capsule().fill(Ink.hover)
									Capsule().fill(LinearGradient(colors: [meter.color.opacity(0.6), meter.color], startPoint: .leading, endPoint: .trailing))
										.frame(width: max(4, box.size.width * min(1, max(0, meter.part))))
										.shadow(color: meter.color.opacity(0.6), radius: 3)
								}
							}
							.frame(height: 4)
							Text(meter.value + "%").font(.system(size: 10 * scale, weight: .semibold)).monospacedDigit().gridColumnAlignment(.trailing)
						}
						.tip(meter.id + " " + meter.value + "%")
					}
				}
			}
			.padding(10)
			.fixedSize(horizontal: false, vertical: true)
			.layoutPriority(2)
		}
	}
}

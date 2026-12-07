import AppKit
import SwiftUI

struct Tuning: View {
	@ObservedObject var model: Model
	@State private var typed: [String: String] = [:]

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
	}

	func flag(_ key: String) -> some View {
		Toggle(isOn: Binding(get: { model.set[key] as? Bool ?? true }, set: { model.store(key, $0 ? "true" : "false") })) {
			Text(key).font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
		}
		.toggleStyle(.switch).controlSize(.mini)
	}

	func field(_ key: String) -> some View {
		let stored = model.set[key] as? String ?? ""
		let rgb = stored.hasPrefix("#") ? Int(stored.dropFirst(), radix: 16) : nil
		return HStack(spacing: 8) {
			Text(key).font(.system(size: 12))
			Spacer(minLength: 8)
			if let rgb {
				RoundedRectangle(cornerRadius: 4).fill(Color(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)).frame(width: 16, height: 16)
			}
			TextField(stored, text: Binding(get: { typed[key] ?? stored }, set: { typed[key] = $0 }))
				.textFieldStyle(.plain).font(.system(size: 12, design: .monospaced)).multilineTextAlignment(.trailing)
				.padding(.horizontal, 6).padding(.vertical, 3).frame(width: rgb == nil ? 200 : 90)
				.background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
				.onSubmit {
					if let text = typed.removeValue(forKey: key), !text.isEmpty {
						model.store(key, text)
					}
				}
		}
	}

	func dial(_ key: String, _ range: ClosedRange<Double>, _ step: Double) -> some View {
		let value = (model.set[key] as? NSNumber)?.doubleValue ?? range.lowerBound
		return HStack(spacing: 8) {
			Text(key).font(.system(size: 12))
			Spacer(minLength: 8)
			Text(String(format: step < 1 ? "%.2f" : "%.0f", value)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim)
			Stepper("", value: Binding(get: { value }, set: { model.store(key, String(format: "%.2f", min(range.upperBound, max(range.lowerBound, $0)))) }), step: step).labelsHidden().controlSize(.small)
		}
	}

	var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: 8) {
				Image(systemName: "gearshape").font(.system(size: 13)).foregroundStyle(Ink.accent)
				Text("Settings").font(.system(size: 14, weight: .semibold))
				Text("~/.slycbar/settings.json").font(.system(size: 11)).foregroundStyle(Ink.dim)
				Spacer(minLength: 8)
				Icon(name: "xmark", tip: "Close, esc") { model.setOpen = false }
			}
			.padding(.horizontal, 14).padding(.vertical, 10)
			Rectangle().fill(Ink.line).frame(height: 1)
			VStack(alignment: .leading, spacing: 6) {
				head("Editor")
				field("font")
				flag("ligatures")
				flag("smoothing")
				flag("traces")
				dial("zoom", 0.5...3, 0.05)
				head("Colours")
				field("accent")
				field("read")
				field("edited")
				field("wrote")
				head("Review keys")
				field("accept")
				field("reject")
				field("ask")
				head("Sidebar")
				flag("agents")
				flag("meters")
				flag("stats")
				flag("warp")
				flag("hide.answered")
				flag("sounds")
				dial("width", 140...900, 10)
				dial("scale", 0.7...2, 0.05)
				dial("split.preview", 0.2...0.8, 0.05)
				dial("split.sides", 0.2...0.8, 0.05)
				dial("split.review", 0.2...0.8, 0.05)
				dial("split.board", 0.2...0.8, 0.05)
			}
			.padding(.horizontal, 14).padding(.bottom, 14)
		}
		.foregroundStyle(Ink.fg)
		.frame(width: 440)
		.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
		.overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Ink.line, lineWidth: 1))
		.shadow(color: .black.opacity(0.45), radius: 28, y: 10)
	}
}

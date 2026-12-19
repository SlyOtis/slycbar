import AppKit
import SwiftUI

enum Ink {
	static let fg = Color.white.opacity(0.92)
	static let dim = Color.white.opacity(0.6)
	static let line = Color.white.opacity(0.08)
	static let hover = Color.white.opacity(0.1)
	static var accent = Color(red: 0.706, green: 0.388, blue: 0.184)
	static let pane = Color.black.opacity(0.28)
	static let tile = Color.white.opacity(0.04)
	static let well = Color.white.opacity(0.06)
	static let slab = Color(red: 0.118, green: 0.122, blue: 0.133)
	static let backdrop = Color(red: 0.031, green: 0.039, blue: 0.071).opacity(0.34)
	static let good = Color(red: 0.42, green: 0.78, blue: 0.56)
	static let bad = Color(red: 1, green: 0.49, blue: 0.43)
	static let warn = Color(red: 0.92, green: 0.74, blue: 0.33)
	static let info = Color(red: 0.34, green: 0.66, blue: 0.96)
	static let busy = Color(red: 0.95, green: 0.65, blue: 0.42)
	static let chip: CGFloat = 4
	static let row: CGFloat = 6
	static let group: CGFloat = 8
	static let card: CGFloat = 10
	static let float: CGFloat = 14
}

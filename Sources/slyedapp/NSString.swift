import AppKit
import SwiftUI

extension NSString {
	func ch(_ at: Int) -> unichar {
		at >= 0 && at < length ? character(at: at) : 0
	}
}

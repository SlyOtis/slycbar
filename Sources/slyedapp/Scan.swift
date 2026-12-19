import AppKit
import SwiftUI

struct Scan {
	var read = 0
	var last = ""
	var open: [(String, String)] = []
	var touched: [(String, String)] = []
}

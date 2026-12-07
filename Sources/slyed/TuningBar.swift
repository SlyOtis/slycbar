import AppKit
import SwiftUI

struct TuningBar: View {
	var body: some View {
		Text("~/.slycbar/settings.json").font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
	}
}

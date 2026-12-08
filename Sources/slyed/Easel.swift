import AppKit
import SwiftUI

struct Easel: View {
	@ObservedObject var lectern: Lectern

	var body: some View {
		Group {
			if let web = lectern.web {
				Web(view: web)
			} else {
				Color.clear
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(Ink.pane, ignoresSafeAreaEdges: [])
		.clipShape(RoundedRectangle(cornerRadius: Ink.card))
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1))
	}
}

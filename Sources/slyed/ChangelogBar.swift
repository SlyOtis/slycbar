import AppKit
import SwiftUI

struct ChangelogBar: View {
	@ObservedObject var chronicle: Chronicle

	var body: some View {
		HStack(spacing: 7) {
			if let line = chronicle.line {
				Image(systemName: line.mark).font(.system(size: 12)).foregroundStyle(line.tint)
				Text("\(chronicle.at + 1) of \(chronicle.lines.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).fixedSize()
			}
			TextField("version", text: $chronicle.version).textFieldStyle(.plain).font(.system(size: 12, weight: .semibold)).monospacedDigit().frame(width: 84)
				.onSubmit { chronicle.load() }.tip("The version this entry releases; return reads it again")
			Text(chronicle.range).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle).layoutPriority(-1)
			Spacer(minLength: 6)
			if !chronicle.busy.isEmpty {
				ProgressView().controlSize(.small)
				Text(chronicle.busy).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).layoutPriority(-1)
			}
			Toggles {
				Icon(name: "list.number", on: chronicle.part == "lines", tip: "The lines of the entry") { chronicle.part = "lines" }
				Icon(name: "checklist", on: chronicle.part == "range", tip: "The done tasks of the range and the commits no task holds, each included or left out") { chronicle.part = "range" }
				Icon(name: "eye", on: chronicle.part == "preview", tip: "The file as it is written: the accepted lines in the repo's own format") { chronicle.part = "preview" }
			}
			Icon(name: "folder", on: !chronicle.folder.isEmpty, tip: chronicle.folder.isEmpty ? "Pick the folder the changelog files live in, kept for this project" : "Written into " + chronicle.folder + "; click to pick another") { chronicle.target() }
			Icon(name: "sparkles", tip: "Draft: hand the included tasks to the Claude Code session of this repo; its lines come back here to accept or reject") { chronicle.ask() }
			Icon(name: "square.and.arrow.down", tip: chronicle.written.isEmpty ? "Write the accepted lines as " + chronicle.version + ".md" : "Written to " + chronicle.written + "; write it again with the accepted lines") { chronicle.write() }
			Text("\(chronicle.decided)/\(chronicle.lines.count)").font(.system(size: 10, weight: .semibold)).monospacedDigit().foregroundStyle(Ink.dim)
				.padding(.horizontal, 7).padding(.vertical, 1).background(Capsule().fill(Ink.hover)).fixedSize()
		}
	}
}

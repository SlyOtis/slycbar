import AppKit
import SwiftUI

struct GraphPage: View {
	@ObservedObject var model: Model
	@ObservedObject var progress = Indexing.shared
	let path: String

	var body: some View {
		let root = model.home(path)
		Group {
			if let key = model.building(root) {
				let run = progress.runs.first { $0.root == root || root.hasPrefix($0.root + "/") || $0.root.hasPrefix(root + "/") } ?? (key == "*" ? progress.runs.first : nil)
				let line = run.map { ($0.phase == "indexing" ? "files read" : $0.phase) + " \($0.done)" + ($0.total > 0 ? " of \($0.total)" : "") } ?? ""
				VStack(spacing: 10) {
					Text("Indexing " + model.label(run?.root ?? root) + "…" + (line.isEmpty ? "" : " " + line)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.middle)
					if line.isEmpty {
						ProgressView().progressViewStyle(.linear).tint(Ink.accent).frame(maxWidth: 260)
					}
				}
				.padding(24)
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				.background(RoundedRectangle(cornerRadius: Ink.card).fill(Ink.slab))
				.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1))
			} else if model.graphLens == "orbit" {
				Orbit(model: model, live: model.live, tick: model.tick, cards: [], within: root)
			} else {
				Drawing(model: model, scope: model.graphScope, within: root, lens: model.graphLens)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
	}
}

struct GraphBar: View {
	@ObservedObject var model: Model

	func choice(_ name: String, _ value: String, _ tip: String) -> some View {
		let on = model.graphLens != "orbit" && model.graphScope == value
		return Hover { over in
			Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(on ? Ink.fg : over ? Color.white : Ink.dim)
				.padding(.horizontal, 7).padding(.vertical, 3)
				.background(RoundedRectangle(cornerRadius: Ink.row).fill(on ? Ink.accent.opacity(0.22) : Color.clear))
				.contentShape(Rectangle())
				.cursor(.pointingHand).onTapGesture {
					model.graphScope = value
					if model.graphLens == "orbit" {
						model.graphLens = "layers"
					}
				}
		}
		.tip(tip)
	}

	static func folder(_ path: String) -> Bool {
		var folder: ObjCBool = false
		return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue
	}

	var body: some View {
		let path = model.graphed
		let root = model.home(path)
		let file = path != root ? path : model.file.hasPrefix(root + "/") ? model.file : ""
		let dir = file == path && GraphBar.folder(file)
		HStack(spacing: 7) {
			Text(model.short(path)).font(.system(size: 11)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
			Toggles {
				choice("Work", "work", "The worktrees, tasks and sessions of this repo: which tools each model called, what it ran and which files it read and edited, with when")
				choice("Code", "repo", "The folders, files and functions of this repo and what each calls, uses and imports")
				choice("Dependencies", "external", "What this repo imports from outside it")
				choice("Projects", "all", "Every indexed project and which depends on which")
				if !file.isEmpty {
					choice(dir ? "Folder" : "File", "box " + file, dir ? "This folder with its files, symbols, callers, dependencies, tasks and records" : "This file with its symbols, callers, dependencies, tasks and records")
				}
			}
			Toggles {
				Icon(name: "list.bullet.indent", on: model.graphLens == "layers", tip: "Layers: the graph top down, one band per layer, parents joined to what they contain") { model.graphLens = "layers" }
				Icon(name: "circle.hexagongrid", on: model.graphLens == "web", tip: "Web: the graph in 3D, clustered by the folder that holds each node") { model.graphLens = "web" }
				Icon(name: "cube.transparent", on: model.graphLens == "orbit", tip: "Code: the modules, folders, files and symbols of the project in 3D from the index, scroll in to go deeper") { model.graphLens = "orbit" }
			}
			Icon(name: "arrow.clockwise", tip: "Index Now") { model.indexNow(root) }
			Icon(name: "xmark", tip: "Close Graph, esc") { model.graphed = "" }
		}
	}
}

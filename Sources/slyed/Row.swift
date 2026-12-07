import AppKit
import SwiftUI

struct Row: View {
	@ObservedObject var model: Model
	let node: Node
	@State private var over = false

	var body: some View {
		let name = (node.path as NSString).lastPathComponent
		let hidden = model.under(node.path, model.ignored)
		let mark = model.mark(node.path, node.dir)
		let tint = mark == "?" ? Color(red: 0.42, green: 0.78, blue: 0.56) : mark.isEmpty ? Color.white.opacity(0.88) : Color(red: 0.92, green: 0.74, blue: 0.33)
		HStack(spacing: 5) {
			Text(node.dir ? (model.open.contains(node.path) ? "▾" : "▸") : "").font(.system(size: 9)).foregroundStyle(Color.white.opacity(0.5)).frame(width: 10)
			Image(systemName: node.dir ? "folder" : "doc").font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.5)).frame(width: 14)
			Text(name).foregroundStyle(tint).italic(hidden).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
			if let count = model.counts[node.path] {
				Counts(added: count.0, removed: count.1)
			}
			Crew(tick: model.tick) { crew in
				if let agent = crew.first(where: { $0.files.contains(node.path) }) {
					Badge(text: agent.acts[node.path] ?? "open", color: agent.color, scale: model.scale).tip(agent.name + " " + (agent.acts[node.path] ?? "") + ", " + agent.status)
				}
			}
			if model.dirty.contains(node.path) {
				Circle().fill(Color.white.opacity(0.7)).frame(width: 6, height: 6)
			} else if !mark.isEmpty && mark != "·" {
				Text(mark == "?" ? "U" : mark).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
			}
			More(model: model, path: node.path, dir: node.dir).opacity(over ? 1 : 0).allowsHitTesting(over).padding(.leading, -5)
		}
		.font(.system(size: 12 * model.scale))
		.opacity(hidden ? 0.4 : 1)
		.padding(.leading, 8 + Double(node.depth) * 12)
		.padding(.trailing, 8)
		.padding(.vertical, 3)
		.background(RoundedRectangle(cornerRadius: 8).fill(node.path == model.file ? Ink.hover : over ? Color.white.opacity(0.05) : Color.clear))
		.contentShape(Rectangle())
		.onHover { over = $0 }
		.onTapGesture(count: 2) {
			if node.dir {
				model.enter(node.path)
			}
		}
		.onTapGesture {
			if node.dir {
				if model.open.contains(node.path) {
					model.open.remove(node.path)
				} else {
					model.open.insert(node.path)
				}
			} else {
				model.ask(node.path)
			}
		}
		.tip(hidden ? node.path + " · ignored by git" : node.path)
		.contextMenu {
			Ops(model: model, path: node.path, dir: node.dir)
		}
	}
}

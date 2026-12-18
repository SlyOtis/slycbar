import AppKit
import SwiftUI

struct Row: View {
	@ObservedObject var model: Model
	let node: Node
	@State private var over = false

	static let signs: [String: [String]] = [
		"swift": ["swift"],
		"chevron.left.forwardslash.chevron.right": ["go", "js", "mjs", "cjs", "ts", "tsx", "jsx", "rs", "c", "h", "cpp", "hpp", "m", "mm", "java", "kt", "lua", "php", "zig", "vue", "svelte", "tengo"],
		"globe": ["html", "htm", "xml", "nimpress"],
		"paintbrush": ["css", "scss", "sass", "less"],
		"curlybraces": ["json", "jsonl", "yaml", "yml", "toml", "plist", "resolved", "lock", "mod", "sum"],
		"text.alignleft": ["txt", "rst"],
		"text.document": ["md", "mdx"],
		"checkmark.seal": ["license", "licence", "copying", "notice"],
		"photo": ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "bmp", "ico", "favicon"],
		"scribble.variable": ["svg"],
		"film": ["mp4", "mov", "webm", "mkv"],
		"waveform": ["m4a", "mp3", "wav", "aac", "flac"],
		"terminal": ["sh", "zsh", "bash", "fish", "justfile", "makefile", "dockerfile"],
		"cylinder": ["sql", "db", "sqlite"],
		"key": ["env", "pem", "key", "crt"],
		"arrow.triangle.branch": ["gitignore", "gitattributes", "gitmodules"],
		"doc.zipper": ["zip", "tar", "gz", "tgz", "dmg"],
		"doc.richtext": ["pdf"],
		"textformat": ["ttf", "otf", "woff", "woff2"],
		"tablecells": ["csv", "tsv", "xlsx"]
	]

	static let kinds: [String: String] = signs.reduce(into: [:]) { found, sign in sign.value.forEach { found[$0] = sign.key } }

	static func sign(_ name: String) -> String {
		let parts = name.lowercased().split(separator: ".").map(String.init)
		return parts.reversed().lazy.compactMap { kinds[$0] }.first ?? "doc"
	}

	var body: some View {
		let name = (node.path as NSString).lastPathComponent
		let hidden = model.under(node.path, model.ignored)
		let mark = model.mark(node.path, node.dir)
		let tint = mark == "?" ? Ink.good : mark.isEmpty ? Color.white.opacity(0.88) : Ink.warn
		HStack(spacing: 5) {
			Text(node.dir ? "▸" : "").font(.system(size: 9)).foregroundStyle(Color.white.opacity(0.5)).rotationEffect(.degrees(model.open.contains(node.path) ? 90 : 0)).frame(width: 10)
			Image(systemName: node.dir ? "folder" : Row.sign(name)).font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.5)).frame(width: 14)
			HStack(spacing: 4) {
				Text(name).foregroundStyle(tint).italic(hidden).lineLimit(1).truncationMode(.middle)
				Pip(dot: model.dots[node.path], live: model.dots[node.path].map { $0.state != "indexed" } == true && model.building(node.path) != nil)
			}
			.frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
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
		.background(RoundedRectangle(cornerRadius: Ink.group).fill(node.path == model.file || node.path == model.selected ? Ink.hover : over ? Ink.tile : Color.clear))
		.contentShape(Rectangle())
		.onHover { over = $0 }
		.onTapGesture(count: 2) {
			if node.dir {
				model.enter(node.path)
			}
		}
		.cursor(.pointingHand).onTapGesture {
			model.selected = node.path
			if node.dir {
				withAnimation(.easeOut(duration: 0.18)) {
					if model.open.contains(node.path) {
						model.open.remove(node.path)
					} else {
						model.open.insert(node.path)
					}
				}
			} else {
				model.treed = true
				model.ask(node.path)
			}
		}
		.tip(hidden ? node.path + " · ignored by git" : node.path)
		.contextMenu {
			Ops(model: model, path: node.path, dir: node.dir)
		}
	}
}

struct Pip: View {
	let dot: Model.Dot?
	let live: Bool

	var said: String {
		guard let dot else { return "" }
		if live {
			return "Indexing now"
		}
		switch dot.state {
		case "indexed": return dot.at.map { Board.age($0) == "now" ? "Indexed just now" : "Indexed " + Board.age($0) + " ago" } ?? "Indexed"
		case "stale": return "Changed since indexed"
		case "missing": return "Not indexed"
		default: return ""
		}
	}

	var body: some View {
		Group {
			if live {
				TimelineView(.animation(minimumInterval: 1 / 30)) { time in
					let lit = (sin(time.date.timeIntervalSinceReferenceDate * .pi / 0.9) + 1) / 2
					Circle().fill(Ink.accent).opacity(0.35 + 0.65 * lit)
				}
			} else if dot?.state == "indexed" {
				Circle().fill(Ink.good.opacity(0.45))
			} else if dot?.state == "stale" {
				Circle().fill(Ink.warn)
			} else if dot?.state == "missing" {
				Circle().strokeBorder(Ink.dim, lineWidth: 1)
			} else {
				Color.clear
			}
		}
		.frame(width: 5, height: 5)
		.tip(said)
	}
}

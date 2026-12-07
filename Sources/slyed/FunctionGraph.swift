import AppKit
import SwiftUI
import Charts

struct FunctionGraph: View {
	@ObservedObject var model: Model
	let path: String
	@State private var seen = Inspection()
	@State private var open: Set<Int> = []
	@State private var loading = true
	@State private var drawn = false

	func load() {
		loading = true
		let path = path
		DispatchQueue.global().async {
			let found = Inspection.load(path)
			DispatchQueue.main.async {
				seen = found
				open = found.symbols.count <= 12 ? Set(found.symbols.map(\.id)) : []
				loading = false
				model.status = (found.relative as NSString).lastPathComponent + String(format: " function graph opened in %.0f ms", found.millis)
			}
		}
	}

	func head(_ title: String) -> some View {
		Text(title.uppercased()).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
	}

	func go(_ relative: String, _ line: Int) {
		model.inspected = ""
		model.jump(seen.root + "/" + relative, line)
	}

	func graph(_ relative: String, _ symbol: Int) -> some View {
		Button { model.aim(seen.root, relative, symbol) } label: {
			Image(systemName: "scope").font(.system(size: 10)).foregroundStyle(Ink.dim)
		}
		.buttonStyle(.plain).tip("Move the code graph to it")
	}

	func link(_ mark: String, _ item: Inspection.Link) -> some View {
		HStack(spacing: 6) {
			Text(mark).font(.system(size: 10)).foregroundStyle(Ink.dim).frame(width: 12)
			Button { go(item.path, item.line) } label: {
				HStack(spacing: 6) {
					Text(item.title).font(.system(size: 12)).foregroundStyle(Ink.fg).lineLimit(1)
					Text(item.path + ":\(item.line)").font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1).truncationMode(.head)
				}
			}
			.buttonStyle(.plain)
			if item.count > 1 {
				Text("\(item.count)×").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
			}
			if item.symbol > 0 {
				graph(item.path, item.symbol)
			}
		}
		.padding(.leading, 22)
	}

	func row(_ symbol: Inspection.Symbol) -> some View {
		VStack(alignment: .leading, spacing: 3) {
			HStack(spacing: 6) {
				Image(systemName: open.contains(symbol.id) ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.dim).frame(width: 10, height: 16)
					.contentShape(Rectangle())
					.onTapGesture { if open.contains(symbol.id) { open.remove(symbol.id) } else { open.insert(symbol.id) } }
				Text(symbol.kind).font(.system(size: 9.5)).foregroundStyle(Color(nsColor: Orbit.tint("symbol"))).frame(width: 58, alignment: .leading)
					.contextMenu { Gate(model: model, kind: "node", target: model.relative(path), title: "this file's graph") }
				Button { go(seen.relative, symbol.line) } label: {
					Text(symbol.name).font(.system(size: 12, weight: .medium)).foregroundStyle(symbol.unused ? Ink.dim : Ink.fg).lineLimit(1)
				}
				.buttonStyle(.plain)
				Text(":\(symbol.line)").font(.system(size: 10)).foregroundStyle(Ink.dim)
				graph(seen.relative, symbol.id)
				Spacer(minLength: 8)
				Text("\(symbol.refs) refs · \(symbol.files) files · \(symbol.callers.count) in · \(symbol.calls.count) out" + (symbol.unused ? " · unused" : "")).font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
				if symbol.changes.contains(where: { $0 > 0 }) {
					Spark(title: "tasks", values: symbol.changes)
				}
			}
			if open.contains(symbol.id) {
				ForEach(symbol.callers) { link("←", $0) }
				ForEach(symbol.calls) { link(symbol.kind == "const" ? "·" : "→", $0) }
			}
		}
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack(spacing: 8) {
				Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(Ink.accent)
				Text(seen.relative.isEmpty ? (path as NSString).lastPathComponent : seen.relative).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.head)
				Text(loading ? "reading the index" : seen.problem.isEmpty ? String(format: "%d functions and types · %d constants · %d shared values · %d dependencies · %.0f ms", seen.symbols.count, seen.constants.count, seen.values.count, seen.dependencies.count, seen.millis) : seen.problem)
					.font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.dim).lineLimit(1)
				Spacer(minLength: 8)
				Button("Index Now") { model.indexNow(path) }.controlSize(.small)
				Button("Code Graph") { model.aim(seen.root, seen.relative, 0) }.controlSize(.small)
				Button(drawn ? "Functions" : "Drawing") { drawn.toggle() }.controlSize(.small).tip(drawn ? "Back to the functions and types of this file" : "Draw this file with its symbols, callers, dependencies, tasks and records as a node graph")
				Button { model.inspected = "" } label: { Image(systemName: "xmark").font(.system(size: 11)) }.buttonStyle(.plain).tip("Close the function graph")
			}
			if drawn {
				Drawing(model: model, scope: "box " + path)
			} else {
				HStack(spacing: 18) {
					Spark(title: "commits per week", values: seen.commits)
					Spark(title: "task changes per week", values: seen.changes, tint: Color(nsColor: Orbit.tint("task")))
					Spark(title: "refs in by index run", values: seen.refs, tint: Color(nsColor: Orbit.tint("file")))
				}
				ScrollView {
					LazyVStack(alignment: .leading, spacing: 4) {
						head("functions and types \(seen.symbols.count)")
						ForEach(seen.symbols) { row($0) }
						head("constants and variables \(seen.constants.count)")
						ForEach(seen.constants) { row($0) }
						head("shared values \(seen.values.count)")
						ForEach(seen.values) { value in
							VStack(alignment: .leading, spacing: 2) {
								HStack(spacing: 6) {
									Text(value.kind).font(.system(size: 9.5)).foregroundStyle(Ink.dim).frame(width: 68, alignment: .leading)
									Button { go(seen.relative, Int(value.lines.split(separator: ",").first ?? "") ?? 1) } label: {
										Text(value.kind == "string" ? "\"" + value.value + "\"" : value.value).font(.system(size: 12, design: .monospaced)).foregroundStyle(Ink.fg).lineLimit(1)
									}
									.buttonStyle(.plain)
									Text("at " + value.lines).font(.system(size: 10)).foregroundStyle(Ink.dim).lineLimit(1)
									Spacer(minLength: 8)
									Text("\(value.places) places in \(value.files) files").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
								}
								ForEach(value.elsewhere) { link("·", $0) }
							}
						}
						head("dependencies \(seen.dependencies.count)")
						if !seen.dependencies.isEmpty {
							Chart(seen.dependencies) { dep in
								BarMark(x: .value("files", dep.files), y: .value("dependency", dep.name)).foregroundStyle(Color(nsColor: Orbit.tint(dep.manifest.isEmpty ? "package" : "module")))
							}
							.chartXAxisLabel("files importing it, repo wide")
							.frame(height: CGFloat(seen.dependencies.count) * 18 + 30)
						}
						ForEach(seen.dependencies) { dep in
							HStack(spacing: 6) {
								Text(dep.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
								Text(dep.version).font(.system(size: 10)).foregroundStyle(Ink.dim)
								if dep.manifest.isEmpty {
									Text("no manifest, standard library or undeclared").font(.system(size: 10)).foregroundStyle(Ink.dim)
								} else {
									Button { go(dep.manifest, dep.line) } label: {
										Text(dep.manifest + ":\(dep.line)").font(.system(size: 10)).foregroundStyle(Ink.accent)
									}
									.buttonStyle(.plain)
								}
								Spacer(minLength: 8)
								Text("\(dep.here) uses here · \(dep.files) files · \(dep.uses) uses repo wide").font(.system(size: 10)).monospacedDigit().foregroundStyle(Ink.dim)
							}
						}
						head("tasks \(seen.tasks.count)")
						ForEach(seen.tasks) { link("#", $0) }
					}
					.padding(.bottom, 12)
				}
			}
		}
		.padding(12)
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.background(RoundedRectangle(cornerRadius: Ink.card).fill(Color(nsColor: .windowBackgroundColor)))
		.overlay(RoundedRectangle(cornerRadius: Ink.card).strokeBorder(Ink.line, lineWidth: 1))
		.onAppear { load() }
		.onChange(of: path) { load() }
		.onChange(of: model.indexed) { load() }
	}
}

import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

let graphSources = [
	"go.mod": "module example.com/app\n\ngo 1.22\n\nrequire github.com/labstack/echo/v4 v4.12.0\n",
	"core/store/store.go": "package store\n\nfunc FetchWidget() int { return 1 }\n",
	"launch/run.go": "package launch\n\nimport (\n\t\"fmt\"\n\t\"github.com/labstack/echo/v4\"\n\t\"example.com/app/core/store\"\n)\n\nfunc Launch() {\n\t_ = echo.New()\n\t_ = fmt.Sprint(1)\n\t_ = store.FetchWidget()\n}\n",
	"site/page.ts": "import { widget } from './part'\nexport const shown = widget\n",
	"site/part.ts": "export const widget = 1\n"
]

func graphIndexed(_ sources: [String: String] = graphSources) throws -> (root: String, store: Store, project: Int) {
	let fm = FileManager.default
	let root = NSTemporaryDirectory() + "slycbar-graph-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
	for (path, text) in sources {
		try? fm.createDirectory(atPath: (root + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		fm.createFile(atPath: root + "/" + path, contents: Data(text.utf8))
	}
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	_ = try #require(Index.refresh(root))
	let store = try #require(Index.open())
	let project = try #require(Index.project(store, root))
	return (root, store, project)
}

func graphNode(_ model: Graph.Model, _ id: String) -> Graph.Node? {
	model.nodes.first { $0.id == id }
}

func graphSymbol(_ model: Graph.Model, _ label: String) -> Graph.Node? {
	model.nodes.first { $0.kind == "symbol" && $0.label == label }
}

func graphWeight(_ model: Graph.Model, _ from: String, _ to: String, _ rel: String) -> Int? {
	model.edges.first { $0.from == from && $0.to == to && $0.rel == rel }?.weight
}

func graphTies(_ model: Graph.Model) -> [String] {
	model.edges.map { $0.from + ">" + $0.to + ":" + $0.rel + "x\($0.weight)" }
}

@Test func graphNodesSitBelowTheirParent() {
	var model = Graph.Model("t")
	model.node("a", "project", "A")
	model.node("b", "dir", "B", parent: "a")
	model.node("c", "file", "C", parent: "b")
	#expect(model.nodes.map(\.layer) == [0, 1, 2])
	#expect(graphTies(model) == ["a>b:containsx1", "b>c:containsx1"])
	model.node("b", "dir", "again", parent: "a")
	#expect(model.nodes.count == 3 && model.edges.count == 2)
	#expect(graphNode(model, "b")?.label == "B")
	model.node("d", "plan", "D", layer: 7)
	#expect(graphNode(model, "d")?.layer == 7 && model.edges.count == 2)
	model.node("e", "task", "E", parent: "missing")
	#expect(graphNode(model, "e")?.layer == 0)
	#expect(model.has("e") && !model.has("missing"))
}

@Test func graphAncestorsAreAddedSoNothingHangsLoose() {
	var model = Graph.Model("t")
	model.frame.name = "app"
	model.frame.packages = ["web"]
	model.file("web/src/a.ts")
	#expect(model.nodes.map(\.id) == ["project:0", "dir:web", "dir:web/src", "file:web/src/a.ts"])
	#expect(model.nodes.map(\.kind) == ["project", "package", "dir", "file"])
	#expect(model.nodes.map(\.layer) == [0, 1, 2, 3])
	#expect(model.nodes.map(\.parent) == ["", "project:0", "dir:web", "dir:web/src"])
	#expect(model.nodes.map(\.label) == ["app", "web", "web/src", "a.ts"])
	#expect(graphTies(model) == ["project:0>dir:web:containsx1", "dir:web>dir:web/src:containsx1", "dir:web/src>file:web/src/a.ts:containsx1"])

	let row: Row = [Int64(7), "Start", "Server", "method", Int64(12), "web/src/a.ts", "func (s *Server) Start() error"]
	model.symbol(row)
	let symbol = graphNode(model, "symbol:7")
	#expect(symbol?.label == "Server.Start" && symbol?.kind == "symbol" && symbol?.form == "method")
	#expect(symbol?.parent == "file:web/src/a.ts" && symbol?.layer == 4)
	#expect(symbol?.path == "web/src/a.ts" && symbol?.line == 12)
	#expect(symbol?.note == "method func (s *Server) Start() error")
	let bare: Row = [Int64(8), "free", nil, "function", Int64(2), "web/b.ts", ""]
	model.symbol(bare)
	#expect(graphNode(model, "symbol:8")?.label == "free" && graphNode(model, "symbol:8")?.parent == "file:web/b.ts")
	#expect(graphNode(model, "dir:web")?.layer == 1 && graphNode(model, "file:web/b.ts")?.layer == 2)

	model.dependency("vue", ("^3.5.0", "web/package.json", 4))
	let vue = graphNode(model, "dependency:vue")
	#expect(vue?.parent == "dir:web" && vue?.layer == 2 && vue?.note == "^3.5.0" && vue?.path == "web/package.json" && vue?.line == 4)
	model.dependency("loose", nil)
	#expect(graphNode(model, "dependency:loose")?.parent == "project:0")

	var root = Graph.Model("r")
	root.frame.name = "app"
	root.frame.packages = ["."]
	root.file("main.go")
	#expect(root.nodes.map(\.id) == ["project:0", "dir:.", "file:main.go"])
	#expect(root.nodes.map(\.kind) == ["project", "package", "file"])
	#expect(root.nodes.map(\.layer) == [0, 1, 2])
	#expect(graphNode(root, "dir:.")?.label == "app")

	var plain = Graph.Model("p")
	plain.frame.name = "app"
	plain.file("main.go")
	#expect(plain.nodes.map(\.id) == ["project:0", "file:main.go"])
	#expect(graphNode(plain, "file:main.go")?.parent == "project:0")
}

@Test func graphEdgesSumRepeatedWeights() {
	var model = Graph.Model("t")
	model.edge("a", "b", "calls", 2)
	model.edge("a", "b", "calls")
	model.edge("a", "b", "imports")
	model.edge("a", "a", "calls")
	model.edge("", "b", "calls")
	model.edge("a", "c", "calls", 0)
	#expect(graphTies(model) == ["a>b:callsx3", "a>b:importsx1"])
}

@Test func graphLimitAndDepthKeepAncestors() {
	func chain() -> Graph.Model {
		var model = Graph.Model("t")
		model.node("p", "project", "p")
		model.node("a", "dir", "a", parent: "p")
		model.node("b", "dir", "b", parent: "p")
		model.node("f1", "file", "f1", parent: "a")
		model.node("f2", "file", "f2", parent: "b")
		model.node("f3", "file", "f3", parent: "b")
		model.edge("f1", "f2", "calls")
		return model
	}
	var three = chain()
	three.limit(3)
	#expect(three.nodes.map(\.id) == ["p", "a", "b"])
	#expect(graphTies(three) == ["p>a:containsx1", "p>b:containsx1"])
	var one = chain()
	one.limit(1)
	#expect(one.nodes.map(\.id) == ["p", "b"])
	#expect(graphTies(one) == ["p>b:containsx1"])
	#expect(one.has("b") && !one.has("a"))
	var all = chain()
	all.limit(10)
	#expect(all.nodes.count == 6 && all.edges.count == 6)

	var shallow = chain()
	shallow.depth(1)
	#expect(shallow.nodes.map(\.id) == ["p", "a", "b"])
	var below = chain()
	below.root = "a"
	below.depth(1)
	#expect(below.nodes.count == 6)
	var held = chain()
	held.node("t", "task", "t", parent: "f1", layer: 1)
	held.depth(1)
	#expect(held.nodes.map(\.id) == ["p", "a", "b", "f1", "t"])
	#expect(graphWeight(held, "f1", "t", "contains") == 1)
}

@Test func graphJsonCarriesTheNodeFields() throws {
	var model = Graph.Model("shape")
	model.root = "file:a.go"
	model.file("a.go")
	model.node("symbol:1", "symbol", "Run", parent: "file:a.go", form: "function", note: "function func Run()", path: "a.go", line: 3, state: "planned")
	model.edge("symbol:1", "file:a.go", "calls", 2)
	let json = model.json
	#expect(Set(json.keys) == ["title", "root", "nodes", "edges"])
	#expect(json["title"] as? String == "shape" && json["root"] as? String == "file:a.go")
	let nodes = try #require(json["nodes"] as? [Json])
	#expect(nodes.count == 3)
	for node in nodes {
		#expect(Set(node.keys) == ["id", "kind", "label", "parent", "layer", "form", "note", "path", "line", "state"])
	}
	let file = try #require(nodes.first { $0["id"] as? String == "file:a.go" })
	#expect(file["line"] is NSNull && file["parent"] as? String == "project:0" && file["layer"] as? Int == 1)
	let symbol = try #require(nodes.first { $0["id"] as? String == "symbol:1" })
	#expect(symbol["line"] as? Int == 3 && symbol["state"] as? String == "planned" && symbol["form"] as? String == "function")
	#expect(symbol["note"] as? String == "function func Run()" && symbol["path"] as? String == "a.go" && symbol["label"] as? String == "Run")
	#expect(symbol["layer"] as? Int == 2 && symbol["kind"] as? String == "symbol")
	let edges = try #require(json["edges"] as? [Json])
	let calls = try #require(edges.first { $0["rel"] as? String == "calls" })
	#expect(Set(calls.keys) == ["from", "to", "rel", "weight"] && calls["weight"] as? Int == 2 && calls["from"] as? String == "symbol:1")
	let parsed = try #require(Base.parse(Base.text(json)))
	#expect((parsed["nodes"] as? [Json])?.count == 3)
}

@Test func graphRepoDrawsFoldersFilesAndSymbols() throws {
	let (root, store, project) = try graphIndexed()
	defer { try? FileManager.default.removeItem(atPath: root) }
	let model = Graph.repo(store, project, root, 200)
	let top = "project:\(project)"
	#expect(model.title == (root as NSString).lastPathComponent)
	#expect(graphNode(model, top)?.kind == "project" && graphNode(model, top)?.layer == 0 && graphNode(model, top)?.path == root)
	let base = graphNode(model, "dir:.")
	#expect(base?.kind == "package" && base?.parent == top && base?.layer == 1 && base?.label == (root as NSString).lastPathComponent)
	#expect(graphNode(model, "dir:launch")?.kind == "dir" && graphNode(model, "dir:launch")?.parent == "dir:." && graphNode(model, "dir:launch")?.layer == 2)
	#expect(graphNode(model, "dir:launch")?.note.hasPrefix("1 files, ") == true)
	#expect(graphNode(model, "dir:core")?.parent == "dir:." && graphNode(model, "dir:core/store")?.parent == "dir:core" && graphNode(model, "dir:core/store")?.layer == 3)
	#expect(graphNode(model, "dir:site")?.parent == "dir:.")
	let db = graphNode(model, "file:core/store/store.go")
	#expect(db?.kind == "file" && db?.parent == "dir:core/store" && db?.layer == 4 && db?.label == "store.go")
	#expect(graphNode(model, "file:launch/run.go")?.parent == "dir:launch")
	let thing = graphSymbol(model, "FetchWidget")
	#expect(thing?.parent == "file:core/store/store.go" && thing?.layer == 5 && thing?.line == 3 && thing?.form == "function" && thing?.path == "core/store/store.go")
	#expect(graphWeight(model, "dir:launch", "dir:core/store", "calls") == 1)
	#expect(graphWeight(model, "dir:launch", "dir:core/store", "imports") == 1)
	let echo = graphNode(model, "dependency:github.com/labstack/echo/v4")
	#expect(echo?.kind == "dependency" && echo?.parent == "dir:." && echo?.layer == 2 && echo?.note == "v4.12.0" && echo?.path == "go.mod" && echo?.line == 5)
	#expect(graphWeight(model, "dir:launch", "dependency:github.com/labstack/echo/v4", "imports") == 1)
	#expect(graphNode(model, "external:fmt") == nil)
	#expect(model.edges.filter { $0.rel == "contains" }.count == model.nodes.count - 1)
}

@Test func graphBoxOfAFileDirAndSymbol() throws {
	let (root, store, project) = try graphIndexed()
	defer { try? FileManager.default.removeItem(atPath: root) }
	let top = "project:\(project)"
	let echo = "dependency:github.com/labstack/echo/v4"

	let file = try #require(Graph.box(store, project, root, root, "launch/run.go"))
	#expect(file.title == "launch/run.go" && file.root == "file:launch/run.go")
	let center = graphNode(file, "file:launch/run.go")
	#expect(center?.kind == "file" && center?.parent == "dir:launch" && center?.layer == 3)
	let main = graphSymbol(file, "Launch")
	#expect(main?.parent == "file:launch/run.go" && main?.layer == 4 && main?.line == 9)
	#expect(graphWeight(file, "file:launch/run.go", "file:core/store/store.go", "calls") == 1)
	#expect(graphWeight(file, "file:launch/run.go", "dir:core/store", "imports") == 1)
	#expect(graphWeight(file, "file:launch/run.go", echo, "imports") == 1)
	#expect(graphNode(file, echo)?.note == "v4.12.0")
	#expect(graphNode(file, "external:fmt")?.kind == "external" && graphNode(file, "external:fmt")?.parent == top && graphNode(file, "external:fmt")?.layer == 1)
	#expect(graphWeight(file, "file:launch/run.go", "external:fmt", "imports") == 1)

	let absolute = try #require(Graph.box(store, project, root, root, root + "/launch/run.go"))
	#expect(absolute.root == "file:launch/run.go")

	let dir = try #require(Graph.box(store, project, root, root, "core"))
	#expect(dir.root == "dir:core" && graphNode(dir, "dir:core")?.layer == 2)
	#expect(graphNode(dir, "dir:core/store")?.parent == "dir:core")
	#expect(graphWeight(dir, "dir:launch", "dir:core", "calls") == 1)
	#expect(graphWeight(dir, "dir:launch", "dir:core", "imports") == 1)

	let cmd = try #require(Graph.box(store, project, root, root, "launch"))
	#expect(cmd.root == "dir:launch" && graphNode(cmd, "file:launch/run.go")?.parent == "dir:launch")
	#expect(graphWeight(cmd, "dir:launch", "dir:core/store", "calls") == 1)
	#expect(graphWeight(cmd, "dir:launch", "dir:core/store", "imports") == 1)
	#expect(graphWeight(cmd, "dir:launch", echo, "imports") == 1)
	#expect(graphWeight(cmd, "dir:launch", "external:fmt", "imports") == 1)

	let symbol = try #require(Graph.box(store, project, root, root, "FetchWidget"))
	let thing = try #require(graphSymbol(symbol, "FetchWidget"))
	#expect(symbol.title == "FetchWidget" && symbol.root == thing.id)
	#expect(thing.parent == "file:core/store/store.go" && thing.path == "core/store/store.go" && thing.line == 3)
	let caller = try #require(graphSymbol(symbol, "Launch"))
	#expect(caller.parent == "file:launch/run.go")
	#expect(graphWeight(symbol, caller.id, thing.id, "calls") == 1)
	let qualified = try #require(Graph.box(store, project, root, root, "store.FetchWidget"))
	#expect(graphSymbol(qualified, "FetchWidget") != nil)

	#expect(Graph.box(store, project, root, root, "NoSuchThing") == nil)
}

@Test func graphExternalListsWhatTheFoldersImport() throws {
	let (root, store, project) = try graphIndexed()
	defer { try? FileManager.default.removeItem(atPath: root) }
	let echo = "dependency:github.com/labstack/echo/v4"
	let model = Graph.external(store, project, root)
	#expect(model.title == "external " + (root as NSString).lastPathComponent)
	#expect(graphNode(model, "dir:launch")?.parent == "dir:.")
	#expect(graphNode(model, echo)?.kind == "dependency" && graphNode(model, echo)?.parent == "dir:." && graphNode(model, echo)?.path == "go.mod")
	#expect(graphNode(model, "external:fmt")?.kind == "external" && graphNode(model, "external:fmt")?.parent == "project:\(project)")
	#expect(graphWeight(model, "dir:launch", echo, "imports") == 1)
	#expect(graphWeight(model, "dir:launch", "external:fmt", "imports") == 1)
	#expect(model.nodes.filter { $0.kind == "file" || $0.kind == "symbol" }.isEmpty)
	#expect(graphNode(model, "dir:site") == nil)
}

@Test func graphFindStartsFromWhatTheTermsName() throws {
	let (root, store, project) = try graphIndexed()
	defer { try? FileManager.default.removeItem(atPath: root) }
	let found = try #require(Graph.find(store, project, root, root, ["FetchWidget"], [:]))
	#expect(found.title == "find FetchWidget")
	let thing = try #require(graphSymbol(found, "FetchWidget"))
	let caller = try #require(graphSymbol(found, "Launch"))
	#expect(thing.parent == "file:core/store/store.go" && caller.parent == "file:launch/run.go")
	#expect(graphWeight(found, caller.id, thing.id, "calls") == 1)
	#expect(graphNode(found, "dir:core/store")?.parent == "dir:core")

	let named = try #require(Graph.find(store, project, root, root, [], ["symbol": "FetchWidget"]))
	#expect(graphSymbol(named, "FetchWidget") != nil)

	let byFile = try #require(Graph.find(store, project, root, root, [], ["file": "launch/run.go"]))
	#expect(graphNode(byFile, "file:launch/run.go")?.parent == "dir:launch")
	#expect(graphWeight(byFile, "file:launch/run.go", "file:core/store/store.go", "calls") == 1)

	#expect(Graph.find(store, project, root, root, [], [:]) == nil)
	#expect(Graph.find(store, project, root, root, ["FetchWidget"], ["task": "x"]) == nil)
}

let graphRelated = [
	"go.mod": "module example.com/app\n\ngo 1.22\n",
	"core/store/store.go": "package store\n\nconst Limit = 5\n\nconst Spare = 6\n\ntype Widget struct{}\n\nfunc FetchWidget() int { return 1 }\n\nfunc Twin() int { return 2 }\n",
	"core/cache/cache.go": "package cache\n\nfunc Twin() int { return 3 }\n",
	"launch/run.go": "package launch\n\nimport \"example.com/app/core/store\"\n\nfunc Launch() int {\n\tvar w store.Widget\n\t_ = w\n\treturn store.FetchWidget() + store.Limit\n}\n",
	"launch/other.go": "package launch\n\nfunc Other() int { return Twin() }\n"
]

func graphSymbolTies(_ model: Graph.Model) -> Set<String> {
	let labels = Dictionary(uniqueKeysWithValues: model.nodes.filter { $0.kind == "symbol" }.map { ($0.id, $0.label) })
	return Set(model.edges.compactMap { edge in
		guard let from = labels[edge.from], let to = labels[edge.to] else { return nil }
		return "\(from)>\(to):\(edge.rel)x\(edge.weight)"
	})
}

@Test func graphSymbolsAreTiedByWhatTheyReference() throws {
	let (root, store, project) = try graphIndexed(graphRelated)
	defer { try? FileManager.default.removeItem(atPath: root) }
	let ties: Set<String> = ["Launch>FetchWidget:callsx1", "Launch>Widget:usesx1", "Launch>Limit:usesx1"]

	let repo = Graph.repo(store, project, root, 200)
	#expect(graphSymbolTies(repo) == ties)
	#expect(graphSymbol(repo, "Spare") == nil)
	let launch = try #require(graphSymbol(repo, "Launch"))
	let fetch = try #require(graphSymbol(repo, "FetchWidget"))
	#expect(launch.parent == "file:launch/run.go" && fetch.parent == "file:core/store/store.go")
	#expect(graphWeight(repo, launch.id, fetch.id, "calls") == 1)
	#expect(graphSymbol(repo, "Other") != nil && graphSymbol(repo, "Twin") != nil)

	let file = try #require(Graph.box(store, project, root, root, "launch/run.go"))
	#expect(graphSymbolTies(file) == ties)

	let around = try #require(Graph.box(store, project, root, root, "FetchWidget"))
	#expect(graphSymbolTies(around) == ["Launch>FetchWidget:callsx1"])

	let found = try #require(Graph.find(store, project, root, root, ["Widget"], [:]))
	#expect(graphSymbolTies(found).contains("Launch>Widget:usesx1"))

	let twin = try #require(Graph.box(store, project, root, root, "Twin"))
	#expect(graphSymbolTies(twin).isEmpty)
	let other = try #require(Graph.find(store, project, root, root, [], ["file": "launch/other.go"]))
	#expect(graphSymbolTies(other).isEmpty)

	let d2 = Graph.d2(repo)
	#expect(d2.contains("'calls'") && d2.contains("'uses'"))
	let mermaid = Graph.mermaid(repo)
	#expect(mermaid.contains("|\"calls\"|") && mermaid.contains("|\"uses\"|"))
}

@Test func graphLimitKeepsConnectedFunctionsOverConstants() {
	func drawn() -> Graph.Model {
		var model = Graph.Model("t")
		model.node("p", "project", "p")
		model.node("f", "file", "f", parent: "p")
		model.node("symbol:1", "symbol", "caller", parent: "f", form: "function")
		model.node("symbol:2", "symbol", "callee", parent: "f", form: "function")
		model.node("symbol:3", "symbol", "shared", parent: "f", form: "const")
		model.node("symbol:4", "symbol", "idle", parent: "f", form: "function")
		model.node("symbol:5", "symbol", "spare", parent: "f", form: "const")
		model.use("symbol:1", "symbol:2", 3)
		model.use("symbol:1", "symbol:3", 1)
		return model
	}
	var four = drawn()
	four.limit(4)
	#expect(four.nodes.map(\.id) == ["p", "f", "symbol:1", "symbol:2"])
	#expect(graphWeight(four, "symbol:1", "symbol:2", "calls") == 3)

	var five = drawn()
	five.limit(5)
	#expect(five.nodes.map(\.id) == ["p", "f", "symbol:1", "symbol:2", "symbol:3"])
	#expect(graphWeight(five, "symbol:1", "symbol:3", "uses") == 1)
	#expect(five.nodes.filter { $0.id == "symbol:4" || $0.id == "symbol:5" }.isEmpty)

	var six = drawn()
	six.limit(6)
	#expect(six.nodes.map(\.id) == ["p", "f", "symbol:1", "symbol:2", "symbol:3", "symbol:4"])
}

@Test func graphRepoLimitKeepsConnectedFunctionsOverConstants() throws {
	let (root, store, project) = try graphIndexed(graphRelated)
	defer { try? FileManager.default.removeItem(atPath: root) }
	let tight = Graph.repo(store, project, root, 3)
	#expect(Set(tight.nodes.filter { $0.kind == "symbol" }.map(\.label)) == ["Launch", "Widget", "FetchWidget"])
	#expect(graphSymbol(tight, "Spare") == nil && graphSymbol(tight, "Limit") == nil)
}

@Test func graphPlansGrowAndDrop() throws {
	let (root, store, project) = try graphIndexed()
	let out = root + "-out"
	defer {
		try? FileManager.default.removeItem(atPath: root)
		try? FileManager.default.removeItem(atPath: out)
	}
	func run(_ args: [String], _ named: [String: String] = [:], _ given: Set<String> = []) -> Int32 {
		Graph.plan(store, project, root, args, named, given)
	}
	func count(_ table: String) -> Int {
		store.rows("SELECT count(*) FROM \(table) WHERE project_id = ?", [project]).first?.int(0) ?? 0
	}
	func nodes(_ plan: Int) -> Int {
		store.rows("SELECT count(*) FROM plan_nodes WHERE plan_id = ?", [plan]).first?.int(0) ?? 0
	}
	func node(_ plan: Int, _ name: String) -> Row? {
		store.rows("SELECT id, kind, note, target_kind, target, state FROM plan_nodes WHERE plan_id = ? AND name = ?", [plan, name]).first
	}
	let before = count("plans")

	#expect(run(["new"]) == 2)
	#expect(run(["new", "Ghost"], ["task": "999"]) == 1)
	#expect(run(["new", "Ghost"], ["task": "x"]) == 1)
	#expect(count("plans") == before)
	#expect(run(["new", "Cache", "layer"]) == 0)
	#expect(count("plans") == before + 1)
	let made = try #require(store.rows("SELECT id, title, task_id FROM plans WHERE project_id = ? ORDER BY id DESC", [project]).first)
	#expect(made.text(1) == "Cache layer" && !made.has(2))
	let plan = made.int(0)
	let id = String(plan)

	#expect(run(["node", id]) == 2)
	#expect(run(["node", "9999999", "Cache"]) == 1)
	#expect(run(["node", id, "Cache"], ["file": "a", "symbol": "b"]) == 2)
	#expect(run(["node", id, "Cache"], ["state": "done"]) == 2)
	#expect(run(["node", id, "Cache"], ["file": ""]) == 2)
	#expect(nodes(plan) == 0)

	#expect(run(["node", id, "Cache"], ["kind": "store", "note": "holds rows", "file": "core/store/store.go"]) == 0)
	let cache = try #require(node(plan, "Cache"))
	#expect(cache.text(1) == "store" && cache.text(2) == "holds rows" && cache.text(3) == "file" && cache.text(4) == "core/store/store.go" && cache.text(5) == "planned")

	#expect(run(["node", id, "Cache"], ["state": "built"]) == 0)
	let built = try #require(node(plan, "Cache"))
	#expect(nodes(plan) == 1 && built.int(0) == cache.int(0))
	#expect(built.text(1) == "store" && built.text(2) == "holds rows" && built.text(3) == "file" && built.text(4) == "core/store/store.go" && built.text(5) == "built")

	#expect(run(["node", id, "Handler"], ["symbol": "FetchWidget"]) == 0)
	let handler = try #require(node(plan, "Handler"))
	#expect(handler.text(1) == "component" && handler.text(3) == "symbol" && handler.text(4) == "FetchWidget" && handler.text(5) == "planned" && handler.text(2) == "")
	#expect(run(["node", id, "Handler"], ["dependency": "github.com/labstack/echo/v4", "note": "web"]) == 0)
	let moved = try #require(node(plan, "Handler"))
	#expect(nodes(plan) == 2 && moved.text(3) == "dependency" && moved.text(4) == "github.com/labstack/echo/v4" && moved.text(2) == "web")
	#expect(run(["node", id, "Handler"], ["symbol": "FetchWidget"]) == 0)
	#expect(run(["node", id, "Task"], ["task": "999"]) == 1)

	#expect(run(["edge", id, "Handler"]) == 2)
	#expect(run(["edge", id, "Handler", "Nope"]) == 1)
	#expect(run(["edge", id, "Nope", "Cache"]) == 1)
	#expect(run(["edge", "9999999", "Handler", "Cache"]) == 1)
	#expect(count("links") == 0)
	#expect(run(["edge", id, "Handler", "Cache"], ["rel": "reads"]) == 0)
	#expect(run(["edge", id, "Handler", "Cache"], ["rel": "reads"]) == 0)
	#expect(run(["edge", id, "Cache", "Handler"]) == 0)
	let links = store.rows("SELECT source_kind, source_id, rel, target_kind, target FROM links WHERE project_id = ? ORDER BY id", [project])
	#expect(links.map { "\($0.text(0)):\($0.int(1)):\($0.text(2)):\($0.text(3)):\($0.text(4))" } == ["plan_node:\(handler.int(0)):reads:plan_node:\(cache.int(0))", "plan_node:\(cache.int(0)):uses:plan_node:\(handler.int(0))"])

	#expect(run(["new", "Keep"]) == 0)
	let keep = try #require(store.rows("SELECT id FROM plans WHERE project_id = ? ORDER BY id DESC", [project]).first).int(0)
	#expect(run(["node", String(keep), "One"]) == 0)
	#expect(run(["node", String(keep), "Two"]) == 0)
	#expect(run(["edge", String(keep), "One", "Two"], ["rel": "feeds"]) == 0)
	#expect(count("links") == 3)

	#expect(run([id], ["out": out + "/plan.json"], ["--json"]) == 0)
	let json = try #require(Base.parse(Base.read(out + "/plan.json")))
	#expect(json["title"] as? String == "Cache layer")
	let drawn = try #require(json["nodes"] as? [Json])
	let planNode = try #require(drawn.first { $0["id"] as? String == "plan:\(plan)" })
	#expect(planNode["kind"] as? String == "plan" && planNode["label"] as? String == "Cache layer" && planNode["layer"] as? Int == 0 && planNode["parent"] as? String == "")
	let cached = try #require(drawn.first { $0["id"] as? String == "node:\(cache.int(0))" })
	#expect(cached["kind"] as? String == "store" && cached["label"] as? String == "Cache" && cached["parent"] as? String == "plan:\(plan)")
	#expect(cached["state"] as? String == "built" && cached["path"] as? String == "core/store/store.go" && cached["line"] is NSNull && cached["layer"] as? Int == 4 && cached["note"] as? String == "holds rows")
	let handled = try #require(drawn.first { $0["id"] as? String == "node:\(handler.int(0))" })
	#expect(handled["kind"] as? String == "component" && handled["state"] as? String == "planned" && handled["path"] as? String == "core/store/store.go" && handled["line"] as? Int == 3 && handled["layer"] as? Int == 5)
	#expect(drawn.count == 3)
	let drawnEdges = try #require(json["edges"] as? [Json])
	let ties = drawnEdges.map { "\($0["from"] as? String ?? "")>\($0["to"] as? String ?? "")>\($0["rel"] as? String ?? "")" }
	#expect(Set(ties) == ["plan:\(plan)>node:\(cache.int(0))>contains", "plan:\(plan)>node:\(handler.int(0))>contains", "node:\(handler.int(0))>node:\(cache.int(0))>reads", "node:\(cache.int(0))>node:\(handler.int(0))>uses"])

	#expect(run(["drop"]) == 2)
	#expect(run(["drop", "9999999"]) == 1)
	#expect(run(["drop", id]) == 0)
	#expect(count("plans") == before + 1)
	#expect(store.rows("SELECT 1 FROM plans WHERE id = ?", [plan]).isEmpty)
	#expect(nodes(plan) == 0)
	#expect(store.rows("SELECT 1 FROM links WHERE project_id = ? AND (source_id IN (?, ?) OR target IN (?, ?))", [project, cache.int(0), handler.int(0), String(cache.int(0)), String(handler.int(0))]).isEmpty)
	#expect(nodes(keep) == 2 && count("links") == 1)
	#expect(store.rows("SELECT rel FROM links WHERE project_id = ?", [project]).first?.text(0) == "feeds")
	#expect(run([id]) == 1)
}

func graphSmall() -> Graph.Model {
	var model = Graph.Model("small")
	model.frame.name = "app"
	model.frame.packages = ["web"]
	model.top()
	model.dependency("vue", ("^3.5.0", "web/package.json", 4))
	model.node("node:1", "component", "Cache", parent: "project:0", state: "planned")
	model.node("node:2", "store", "Data: base", parent: "project:0")
	model.node("node:3", "component", "it's \"hi\"\nnow", parent: "project:0")
	model.edge("node:1", "dependency:vue", "uses")
	model.edge("node:1", "node:2", "reads")
	return model
}

@Test func graphD2NestsByParent() {
	let text = Graph.d2(graphSmall())
	#expect(text == """
	direction: right
	n0: 'app' {
		n1: 'web' {
			n2: 'vue' {
				shape: cloud
			}
		}
		n3: 'Cache' {
			style.stroke-dash: 3
		}
		n4: 'Data: base' {
			shape: cylinder
		}
		n5: 'it''s "hi" now'
	}
	n0.n3 -> n0.n1.n2: 'uses'
	n0.n3 -> n0.n4: 'reads'
	""")
	#expect(!text.contains("project:0") && !text.contains("dependency:vue") && !text.contains("contains"))
}

@Test func graphMermaidNestsByParent() {
	let text = Graph.mermaid(graphSmall())
	#expect(text == """
	flowchart LR
		subgraph n0["app"]
			subgraph n1["web"]
				n2(["vue"])
			end
			n3["Cache"]
			n4[("Data: base")]
			n5["it's #quot;hi#quot; now"]
		end
		n3 -->|"uses"| n2
		n3 -->|"reads"| n4
		style n3 stroke-dasharray: 5 5
	""")
	#expect(!text.contains("project:0") && !text.contains("dependency:vue") && !text.contains("contains"))
}

@Test func graphDescribeListsKindsInOrder() {
	let text = Graph.describe(graphSmall())
	let lines = text.components(separatedBy: "\n")
	#expect(lines.first == "small")
	#expect(lines.contains("project 1") && lines.contains("dependency 1") && lines.contains("store 1"))
	#expect(lines.firstIndex(of: "project 1") ?? 99 < lines.firstIndex(of: "dependency 1") ?? 0)
	#expect(lines.contains { $0.hasPrefix("  Cache") && $0.contains("[planned]") && $0.contains("-> uses vue") })
}

func graphGit(_ dir: String, _ args: [String]) -> (code: Int32, out: String) {
	Base.run("/usr/bin/git", ["-C", dir, "-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false"] + args)
}

@Test func worktreesReportBranchStateAndStale() throws {
	let fm = FileManager.default
	let base = NSTemporaryDirectory() + "slycbar-wt-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
	defer { try? fm.removeItem(atPath: base) }
	let repo = base + "/repo", tree = base + "/tree"
	try fm.createDirectory(atPath: repo, withIntermediateDirectories: true)
	func put(_ dir: String, _ file: String) {
		fm.createFile(atPath: dir + "/" + file, contents: Data(file.utf8))
	}
	func commit(_ dir: String, _ file: String, _ message: String) {
		put(dir, file)
		#expect(graphGit(dir, ["add", "."]).code == 0)
		#expect(graphGit(dir, ["commit", "-q", "-m", message]).code == 0)
	}
	#expect(Consent.linked(base + "/missing").isEmpty)
	#expect(graphGit(repo, ["init", "-q", "-b", "main"]).code == 0)
	commit(repo, "a.txt", "one")
	#expect(Consent.linked(repo).isEmpty)
	#expect(graphGit(repo, ["worktree", "add", "-q", "-b", "feat", tree]).code == 0)

	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let store = try #require(Index.open())
	func entry() throws -> Json {
		let all = Consent.worktrees(repo, store)
		#expect(all.count == 1)
		return try #require(all.first)
	}
	let linked = Consent.linked(repo)
	#expect(linked.count == 1)
	#expect(linked.first?["branch"] == "refs/heads/feat")

	var now = try entry()
	let real = { (path: String) in URL(fileURLWithPath: path).resolvingSymlinksInPath().path }
	#expect(real(now["path"] as? String ?? "") == real(tree))
	#expect(now["repo"] as? String == repo && now["primary"] as? String == "main")
	#expect(now["branch"] as? String == "feat" && now["subject"] as? String == "one")
	#expect(now["merged"] as? Bool == true && now["dirty"] as? Int == 0 && now["prunable"] as? Bool == false)
	#expect(now["ahead"] as? Int == 0 && now["behind"] as? Int == 0)
	#expect(now["stale"] as? Bool == true && now["task"] is NSNull)

	put(tree, "x.txt")
	now = try entry()
	#expect(now["dirty"] as? Int == 1 && now["merged"] as? Bool == true && now["stale"] as? Bool == false)
	try fm.removeItem(atPath: tree + "/x.txt")
	#expect(try entry()["stale"] as? Bool == true)

	commit(tree, "y.txt", "feature")
	now = try entry()
	#expect(now["ahead"] as? Int == 1 && now["behind"] as? Int == 0)
	#expect(now["merged"] as? Bool == false && now["dirty"] as? Int == 0 && now["stale"] as? Bool == false)
	#expect(now["subject"] as? String == "feature")

	commit(repo, "z.txt", "main work")
	now = try entry()
	#expect(now["ahead"] as? Int == 1 && now["behind"] as? Int == 1 && now["merged"] as? Bool == false && now["stale"] as? Bool == false)

	#expect(graphGit(repo, ["merge", "-q", "--no-edit", "feat"]).code == 0)
	now = try entry()
	#expect(now["ahead"] as? Int == 0 && now["behind"] as? Int == 2)
	#expect(now["merged"] as? Bool == true && now["dirty"] as? Int == 0 && now["stale"] as? Bool == true)

	put(tree, "w.txt")
	now = try entry()
	#expect(now["merged"] as? Bool == true && now["dirty"] as? Int == 1 && now["stale"] as? Bool == false)
}

import CoreGraphics
import Foundation
import ImageIO
import Store
import Testing
import UniformTypeIdentifiers
@testable import Core

private func fresh() throws -> (store: Store, dir: String) {
	let dir = NSTemporaryDirectory() + "slycbar-design-\(getpid())-\(UInt32.random(in: 0..<1000000))"
	try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
	let store = try #require(Store(dir + "/x.db"))
	#expect(store.exec("INSERT INTO projects (id, root, state, at) VALUES (0, '/design', '', 't')"))
	return (store, dir)
}

private func png(_ left: Double, _ right: Double) throws -> Data {
	let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
	context.setFillColor(red: left, green: left, blue: left, alpha: 1)
	context.fill(CGRect(x: 0, y: 0, width: 32, height: 64))
	context.setFillColor(red: right, green: right, blue: right, alpha: 1)
	context.fill(CGRect(x: 32, y: 0, width: 32, height: 64))
	let out = NSMutableData()
	let target = try #require(CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil))
	CGImageDestinationAddImage(target, try #require(context.makeImage()), nil)
	#expect(CGImageDestinationFinalize(target))
	return out as Data
}

private let entry: Json = ["family": "material-print-craft", "palette": "ink and cream", "type": "slab serif", "texture": "paper grain", "shape": "square", "motion": "none", "spatial": "dense", "cultural": "trade print", "nonnegotiables": ["one ink", "visible grain"], "connotation": "nostalgic quotation"]

@Test func entryNamesTheMissingField() {
	#expect(Design.entry(entry).isEmpty)
	var missing = entry
	missing["texture"] = nil
	#expect(Design.entry(missing) == ["texture is required"])
	var blank = entry
	blank["motion"] = "  "
	blank["nonnegotiables"] = ["one"]
	#expect(Design.entry(blank).count == 2)
	#expect(Design.entry(blank).contains("motion is required"))
}

@Test func entryTagsComeFromTheirVocabulary() {
	var tagged = entry
	tagged["sourceForms"] = ["Print process", "Software interface"]
	tagged["interfaceTasks"] = ["Compare values"]
	#expect(Design.entry(tagged).isEmpty)
	tagged["sourceForms"] = ["Print process", "Print process"]
	#expect(Design.entry(tagged).count == 1)
	tagged["sourceForms"] = ["Poster"]
	#expect(Design.entry(tagged).first?.hasPrefix("sourceForms lists each of") == true)
	tagged["sourceForms"] = nil
	tagged["extra"] = "x"
	#expect(Design.entry(tagged) == ["extra is not a field of an entry"])
}

@Test func conceptRefusesAnEntryWithoutWritingAnything() throws {
	let (store, dir) = try fresh()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	var bad = entry
	bad["shape"] = nil
	#expect(Design.concept(store, "paper", ["entry": Base.text(bad)]) == 1)
	#expect(store.rows("SELECT count(*) FROM design_concepts").first?.int(0) == 0)
	#expect(Design.concept(store, "paper", ["entry": Base.text(entry)]) == 0)
	let held = Design.spec(store, Tasks.project, "paper")
	#expect((held?["entry"] as? Json)?["family"] as? String == "material-print-craft")
	#expect(Design.lines(held ?? [:]).contains("cue shape: square"))
	#expect(Design.lines(held ?? [:]).contains("cue nonnegotiables: one ink; visible grain"))
}

@Test func findingNumbersNeverComeBack() throws {
	let (store, dir) = try fresh()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let held = Design.board(store, Design.screens)
	let image = try png(0, 1)
	#expect(Design.hold(store, held, (image, "a.png", "a.png"), Design.screens, "", [:]) != nil)
	let id = try #require(store.rows("SELECT id FROM design_images").first?.int(0))
	#expect(Design.pinned(store, id, "one", "present", [0, 0, 0, 0]) == 1)
	#expect(Design.pinned(store, id, "two", "present", [0, 0, 0, 0]) == 2)
	store.exec("DELETE FROM design_pins WHERE n = 2")
	#expect(Design.pinned(store, id, "three", "present", [0, 0, 0, 0]) == 3)
	#expect(Design.findings(store, Design.screens).map { $0["n"] as? Int } == [1, 3])
}

@Test func roundScopedToNamedFindings() throws {
	let (store, dir) = try fresh()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let held = Design.board(store, Design.screens)
	#expect(Design.hold(store, held, (try png(0, 1), "a.png", "a.png"), Design.screens, "", [:]) != nil)
	let id = try #require(store.rows("SELECT id FROM design_images").first?.int(0))
	for text in ["one", "two", "three"] { _ = Design.pinned(store, id, text, "present", [0, 0, 0, 0]) }
	store.exec("UPDATE design_pins SET status = 'resolved' WHERE n = 1")
	#expect(Design.rounds(store, Design.screens, [9]) == 1)
	#expect(Design.rounds(store, Design.screens, [2]) == 0)
	let statuses = Design.findings(store, Design.screens).map { "\($0["n"] ?? 0) \($0["status"] ?? "") \($0["round"] ?? 0)" }
	#expect(statuses == ["1 resolved 1", "2 unverified 2", "3 present 1"])
	#expect(Design.rounds(store, Design.screens, []) == 0)
	let all = Design.findings(store, Design.screens).map { "\($0["n"] ?? 0) \($0["status"] ?? "")" }
	#expect(all == ["1 resolved", "2 unverified", "3 unverified"])
	#expect(store.rows("SELECT round FROM design_boards").first?.int(0) == 3)
}

@Test func reportMapsAuditStatusesOntoFindings() throws {
	let (store, dir) = try fresh()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let held = Design.board(store, Design.screens)
	#expect(Design.hold(store, held, (try png(0, 1), "a.png", "a.png"), Design.screens, "", [:]) != nil)
	let id = try #require(store.rows("SELECT id FROM design_images").first?.int(0))
	let axe = dir + "/axe.json"
	try """
	{"violations": [{"id": "image-alt", "help": "Images need alt text"}], "passes": [{"id": "html-lang", "help": "Page has a lang"}], "incomplete": [{"id": "color-contrast", "help": "Contrast needs a look"}], "findings": [{"text": "Motion ignores reduced motion", "status": "warn", "x": 0.5, "y": 2}]}
	""".write(toFile: axe, atomically: true, encoding: .utf8)
	#expect(Design.report(store, axe, id) == 0)
	let got = Design.findings(store, Design.screens).map { "\($0["n"] ?? 0) \($0["status"] ?? "") \($0["text"] ?? "")" }
	#expect(got == ["1 partial Motion ignores reduced motion", "2 unverified color-contrast: Contrast needs a look", "3 resolved html-lang: Page has a lang", "4 present image-alt: Images need alt text"])
	#expect(store.rows("SELECT x, y FROM design_pins WHERE n = 1").first.map { [$0.real(0), $0.real(1)] } == [0.5, 1])
	let again = dir + "/again.json"
	try """
	[{"text": "Motion ignores reduced motion", "status": "pass"}]
	""".write(toFile: again, atomically: true, encoding: .utf8)
	#expect(Design.report(store, again, id) == 0)
	#expect(Design.findings(store, Design.screens).count == 4)
	#expect(Design.findings(store, Design.screens).first?["status"] as? String == "resolved")
	let bad = dir + "/bad.json"
	try """
	[{"text": "x", "status": "maybe"}, {"text": "y", "status": "fail"}]
	""".write(toFile: bad, atomically: true, encoding: .utf8)
	#expect(Design.report(store, bad, id) == 1)
	#expect(Design.report(store, bad, nil) == 1)
	#expect(Design.findings(store, Design.screens).count == 4)
}

@Test func tabSizeCheckHoldsOrLoses() throws {
	let (store, dir) = try fresh()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	#expect(Design.small(try png(0, 1))?.check == "holds")
	#expect(Design.small(try png(0.5, 0.5))?.check == "lost")
	let held = Design.board(store, "inspiration")
	#expect(Design.hold(store, held, (try png(0.5, 0.5), "flat.png", "flat.png"), "inspiration", "", [:])?.said.hasSuffix("lost at tab size") == true)
	#expect(Design.hold(store, held, (try png(0, 1), "split.png", "split.png"), "inspiration", "", [:])?.said.hasSuffix("lost at tab size") == false)
	let tab = try #require(store.rows("SELECT tab FROM design_images WHERE name = 'split.png'").first?.data(0))
	let source = try #require(CGImageSourceCreateWithData(tab as CFData, nil))
	let props = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
	#expect(props[kCGImagePropertyPixelWidth] as? Int == Design.tabsize)
	store.exec("UPDATE design_images SET tab = x'', small = ''")
	let lines = Design.renders(store, held.id)
	#expect(lines.count == 1)
	#expect(lines.first?.contains("flat.png") == true)
	#expect(store.rows("SELECT small FROM design_images ORDER BY id").map { $0.text(0) } == ["lost", "holds"])
	#expect(store.rows("SELECT length(tab) > 0 FROM design_images").allSatisfy { $0.int(0) == 1 })
}

@Test func ledgerKeepsSourceLicenceAndAuthor() throws {
	let (store, dir) = try fresh()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let held = Design.board(store, "inspiration")
	#expect(Design.hold(store, held, (try png(0, 1), "a.png", "https://example.com/a.png"), "inspiration", "", [:]) != nil)
	#expect(Design.hold(store, held, (try png(1, 0), "b.png", "b.png"), "inspiration", "", ["source": "https://example.com/page", "licence": "CC BY 4.0", "author": "Ann"]) != nil)
	let rows = Design.entries(store, "image")
	#expect(rows.map { $0["source"] as? String } == ["https://example.com/a.png", "https://example.com/page"])
	#expect(rows.map { $0["licence"] as? String } == ["", "CC BY 4.0"])
	let first = try #require(store.rows("SELECT id FROM design_images ORDER BY id").first?.int(0))
	#expect(Design.ledger(store, ["image", String(first)], ["licence": "CC0"], false) == 0)
	#expect(Design.entries(store, "image").first?["licence"] as? String == "CC0")
	#expect(Design.ledger(store, ["image", "99"], [:], false) == 1)
	#expect(Design.ledger(store, ["font", "Inter"], ["source": "https://rsms.me/inter", "licence": "OFL"], false) == 0)
	#expect(Design.ledger(store, ["icon", "Phosphor"], ["source": "https://phosphoricons.com"], false) == 0)
	#expect(Design.clean(store) == ["design: icon Phosphor has no licence"])
	#expect(Design.ledger(store, ["check"], [:], false) == 1)
	#expect(Design.ledger(store, ["drop", "icon", "Phosphor"], [:], false) == 0)
	#expect(Design.ledger(store, ["check"], [:], false) == 0)
	store.exec("DELETE FROM design_images WHERE id = ?", [first])
	#expect(Design.entries(store, "image").count == 1)
}

@Test func tokensAreValidatedAndOverlaid() throws {
	let good: Json = ["colors": ["background": "#101114", "surface": "#1a1b1f", "text": "#f2f2f2", "muted": "#8a8c93", "accent": "#f04e15", "accent2": "#c9cdd2"], "fonts": ["heading": ["family": "Space Grotesk", "weight": 700], "text": ["family": "Inter"]], "type": ["base": "1rem", "ratio": 1.25]]
	#expect(Design.tokens(good, true).isEmpty)
	var weak = good
	weak["colors"] = ["background": "#101114", "surface": "#1a1b1f", "text": "#202226", "muted": "#8a8c93", "accent": "#f04e15", "accent2": "#c9cdd2"]
	#expect(Design.tokens(weak, true).first?.hasPrefix("colors.text on colors.background has contrast") == true)
	var short = good
	short["colors"] = ["background": "#101114", "text": "#f2f2f2", "accent": "red"]
	#expect(Design.tokens(short, true) == ["colors.surface is required", "colors.muted is required", "colors.accent2 is required", "colors.accent is not #rrggbb"])
	#expect(Design.tokens(short, false) == ["colors.accent is not #rrggbb"])
	var odd = good
	odd["fonts"] = ["body": ["family": "Inter"], "mono": [:] as Json]
	odd["type"] = ["base": "big", "ratio": 5]
	#expect(Design.tokens(odd, true) == ["fonts.body is not one of heading, text, mono", "fonts.mono.family is required", "type.ratio is a number from 1 to 3", "type.base is a length such as 1rem"])
	let made = Design.overlay(["concept": "x", "colors": ["background": "#ffffff"], "type": ["family": "system-ui", "base": "1rem", "ratio": 1.25] as Json], good)
	#expect((made["colors"] as? Json)?["background"] as? String == "#101114")
	#expect((made["type"] as? Json)?["family"] as? String == "Inter")
	#expect(((made["type"] as? Json)?["steps"] as? Json)?["body"] as? String == "1rem")
	#expect(Design.families(made) == ["Inter", "Space Grotesk"])
	#expect(Design.contrast("#000000", "#ffffff") > 20.9)
}

@Test func specReadsATokensFileAndRefusesABadOne() throws {
	let (store, dir) = try fresh()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	#expect(Design.concept(store, "dark", [:]) == 0)
	let file = dir + "/tokens.json"
	try """
	{"colors": {"background": "#101114", "surface": "#1a1b1f", "text": "#f2f2f2", "muted": "#8a8c93", "accent": "#f04e15", "accent2": "#c9cdd2"}, "fonts": {"text": {"family": "Inter"}, "mono": {"family": "JetBrains Mono"}}}
	""".write(toFile: file, atomically: true, encoding: .utf8)
	#expect(Design.keep(store, "dark", ["set": file]) == 0)
	let held = try #require(Design.spec(store, Tasks.project, "dark"))
	#expect((held["colors"] as? Json)?["accent"] as? String == "#f04e15")
	#expect(held["concept"] as? String == "dark")
	#expect(Design.unrecorded(store, held) == ["Inter", "JetBrains Mono"])
	#expect(Design.keep(store, "dark", ["set": "{\"colors\": {\"background\": \"#000000\"}}"]) == 0)
	#expect(((Design.spec(store, Tasks.project, "dark")?["fonts"] as? Json)?["mono"] as? Json)?["family"] as? String == "JetBrains Mono")
	let bad = dir + "/bad.json"
	try "{\"colors\": {\"background\": \"#101114\", \"text\": \"#202226\"}}".write(toFile: bad, atomically: true, encoding: .utf8)
	#expect(Design.keep(store, "dark", ["set": bad]) == 1)
	#expect(Design.keep(store, "dark", ["build": "true", "tokens": file]) == 0)
	#expect(Design.keep(store, "dark", ["build": "true", "tokens": bad]) == 1)
	#expect((Design.spec(store, Tasks.project, "dark")?["colors"] as? Json)?["background"] as? String == "#101114")
}

@Test func csvReadsQuotesAndNewlines() {
	let table = Design.csv("a,b,c\r\n1,\"x, \"\"y\"\"\",3\n\"line\none\",,\n")
	#expect(table == [["a", "b", "c"], ["1", "x, \"y\"", "3"], ["line\none", "", ""]])
	#expect(Design.csv("").isEmpty)
	#expect(Design.csv("a,b").count == 1)
}

private let header = "No,UI_Category,Recommended_Pattern,Style_Priority,Color_Mood,Typography_Mood,Key_Effects,Decision_Rules,Anti_Patterns,Severity,Reasoning,Confidence"

@Test func catalogImportsSearchesAndValidates() throws {
	let (store, dir) = try fresh()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let file = dir + "/rules.csv"
	try """
	\(header)
	1,Dashboard,Data first,Minimal,Calm blue,Mono numerals,Subtle hover,"{""if_dense"":[""style:swiss""]}",Heavy shadows,HIGH,,
	2,Landing page,Hero + proof,Bold,Warm accent,Display serif,Scroll reveal,"{""if_video"":[""constraint:add-video""]}",Auto-play audio,MEDIUM,"quiet, trusted",0.9
	""".write(toFile: file, atomically: true, encoding: .utf8)
	#expect(Design.catalog(store, file) == 0)
	#expect(Design.catalog(store, file) == 0)
	#expect(store.rows("SELECT count(*) FROM design_rules").first?.int(0) == 2)
	#expect(Design.search(store, ["dashboard"], 8).first?["category"] as? String == "Dashboard")
	#expect(Design.search(store, ["serif", "warm"], 8).map { $0["category"] as? String } == ["Landing page"])
	#expect(Design.search(store, ["nothing"], 8).isEmpty)
	#expect(Design.rules(store, ["check"], [:], false) == 0)
	store.exec("UPDATE design_rules SET severity = 'URGENT', confidence = 4 WHERE category = 'Dashboard'")
	#expect(Design.rules(store, ["check"], [:], false) == 1)
	let broken = dir + "/broken.csv"
	try """
	\(header)
	1,Chat,Threads,Plain,Grey,Sans,Fade,"not json",Clutter,SEVERE,,high
	""".write(toFile: broken, atomically: true, encoding: .utf8)
	#expect(Design.catalog(store, broken) == 1)
	#expect(store.rows("SELECT count(*) FROM design_rules").first?.int(0) == 2)
	let thin = dir + "/thin.csv"
	try "UI_Category,Severity\nChat,HIGH\n".write(toFile: thin, atomically: true, encoding: .utf8)
	#expect(Design.catalog(store, thin) == 1)
	let json = dir + "/rules.json"
	try """
	{"rules": [{"UI_Category": "Docs", "Recommended_Pattern": "Search first", "Style_Priority": "Plain", "Color_Mood": "Neutral", "Typography_Mood": "Readable", "Key_Effects": "None", "Decision_Rules": {"if_api": ["pattern:reference"]}, "Anti_Patterns": "Walls of text", "Severity": "LOW", "Confidence": 0.7}]}
	""".write(toFile: json, atomically: true, encoding: .utf8)
	#expect(Design.catalog(store, json) == 0)
	#expect(store.rows("SELECT confidence FROM design_rules WHERE category = 'Docs'").first?.real(0) == 0.7)
}

@Test func specCitesRulesFromTheCatalog() throws {
	let (store, dir) = try fresh()
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let file = dir + "/rules.csv"
	try """
	\(header)
	1,Dashboard,Data first,Minimal,Calm blue,Mono numerals,Subtle hover,"{""if_dense"":[""style:swiss""]}",Heavy shadows,HIGH,,
	""".write(toFile: file, atomically: true, encoding: .utf8)
	#expect(Design.catalog(store, file) == 0)
	#expect(Design.concept(store, "dark", [:]) == 0)
	let id = try #require(store.rows("SELECT id FROM design_rules").first?.int(0))
	#expect(Design.keep(store, "dark", ["rule": "999"]) == 1)
	#expect(Design.keep(store, "dark", ["rule": String(id)]) == 0)
	#expect(Design.keep(store, "dark", [:]) == 2)
	let held = try #require(Design.spec(store, Tasks.project, "dark"))
	#expect((held["rules"] as? [Json])?.first?["category"] as? String == "Dashboard")
	#expect(Design.lines(held).contains("rule Dashboard: Data first, Minimal, Calm blue, Mono numerals, Subtle hover, avoid Heavy shadows"))
	#expect(Design.keep(store, "dark", ["build": "true"]) == 0)
	#expect((Design.spec(store, Tasks.project, "dark")?["rules"] as? [Json])?.count == 1)
}

@Test func shotTargetsBecomeAddresses() throws {
	#expect(Design.address("https://example.com/a") == "https://example.com/a")
	#expect(Design.address("/no/such/page.html") == nil)
	let file = NSTemporaryDirectory() + "slycbar-shot-\(getpid()).html"
	try "<html></html>".write(toFile: file, atomically: true, encoding: .utf8)
	defer { try? FileManager.default.removeItem(atPath: file) }
	#expect(Design.address(file)?.hasPrefix("file:///") == true)
	#expect(Design.address(file)?.hasSuffix(".html") == true)
}

private let homeScreen = "Sources/App/HomeView.swift#HomeView"

private func code(_ store: Store) {
	let views = [(1, "Sources/App/HomeView.swift", "HomeView"), (2, "Sources/App/CardView.swift", "CardView"), (3, "Sources/App/ButtonView.swift", "ButtonView"), (4, "Sources/App/SettingsView.swift", "SettingsView")]
	for (id, path, name) in views {
		#expect(store.exec("INSERT INTO files (id, project_id, path, language, hash, size, mtime, lines, indexed_at) VALUES (?, 0, ?, 'swift', 'h', 1, 0, 9, 't')", [id, path]))
		#expect(store.exec("INSERT INTO symbols (id, file_id, kind, name, container, line, end_line, exported, signature) VALUES (?, ?, 'type', ?, NULL, 1, 9, 1, ?)", [id, id, name, "struct \(name): View"]))
	}
	for (caller, target) in [(1, 2), (1, 3), (2, 3), (4, 3)] {
		#expect(store.exec("INSERT INTO refs (file_id, line, name, qualified, symbol_id, caller_id) VALUES (?, 2, 'x', 0, ?, ?)", [caller, target, caller]))
	}
}

private func edges(_ graph: GraphStore, _ rels: [String]) -> Set<String> {
	Set(graph.rows("SELECT source_kind || ':' || source || ' ' || rel || ' ' || target_kind || ':' || target FROM edges WHERE project = 0 AND rel = ANY($1::text[])", ["{" + rels.joined(separator: ",") + "}"]).map { $0.text(0) })
}

@Suite(.serialized) struct DesignGraphTests {
	@Test func theDesignIsImportedOnceAsScreensComponentsImagesAndFindings() throws {
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let (store, dir) = try fresh()
		defer { try? FileManager.default.removeItem(atPath: dir) }
		code(store)
		let graph = try #require(GraphStore(home, remote: false))
		let bytes = try png(0, 1)
		let screen = try #require(Design.hold(store, Design.board(store, Design.screens, project: 0), (bytes, "home.png", "home.png"), Design.screens, "", [:], project: 0))
		let mood = try #require(Design.hold(store, Design.board(store, "inspiration", project: 0), (try png(1, 0), "mood.png", "mood.png"), "inspiration", "", [:], project: 0))
		#expect(Design.pinned(store, screen.image, "the margin is too tight", "present", [0.1, 0.1, 0.2, 0.2]) == 1)
		#expect((Design.imports(graph, store) ?? 0) > 0)

		#expect(Design.drawn(graph, 0, "screen").keys.sorted() == ["Sources/App/HomeView.swift#HomeView", "Sources/App/SettingsView.swift#SettingsView"])
		#expect(Design.drawn(graph, 0, "component").keys.sorted() == ["Sources/App/ButtonView.swift#ButtonView", "Sources/App/CardView.swift#CardView"])
		let built = edges(graph, ["built from", "drawn by"])
		#expect(built.contains("screen:\(homeScreen) built from component:Sources/App/CardView.swift#CardView"))
		#expect(built.contains("screen:\(homeScreen) built from component:Sources/App/ButtonView.swift#ButtonView"))
		#expect(built.contains("component:Sources/App/CardView.swift#CardView built from component:Sources/App/ButtonView.swift#ButtonView"))
		#expect(built.contains("screen:Sources/App/SettingsView.swift#SettingsView built from component:Sources/App/ButtonView.swift#ButtonView"))
		#expect(built.contains("screen:\(homeScreen) drawn by symbol:\(homeScreen)") && built.contains("component:Sources/App/CardView.swift#CardView drawn by symbol:Sources/App/CardView.swift#CardView"))
		#expect(edges(graph, ["shows"]) == ["screen:\(homeScreen) shows image:\(screen.image)"])
		#expect(graph.rows("SELECT path FROM edges WHERE rel = 'shows'").first?.text(0) == "1")
		#expect(edges(graph, ["on"]) == ["image:\(screen.image) on board:screens", "image:\(mood.image) on board:inspiration", "finding:1 on image:\(screen.image)"])
		let hash = try #require(store.rows("SELECT hash FROM design_images WHERE id = ?", [screen.image]).first?.text(0))
		#expect(graph.rows("SELECT content FROM blobs WHERE hash = $1::text", [hash]).first?.data(0) == bytes)
		#expect(graph.rows("SELECT count(*) FROM blobs").first?.int(0) == 2)
		#expect(Design.drawn(graph, 0, "finding")["1"]?["status"] as? String == "present")
		#expect(Design.drawn(graph, 0, "screen")[homeScreen]?["image"] as? Int == screen.image)
		let text = try #require(Boxes.text(graph, 0, "design", "1"))
		#expect(text.contains("screen \(homeScreen) shows image \(screen.image), round 1") && text.contains("finding screens 1 present, image \(screen.image): the margin is too tight"))
		#expect(graph.rows("SELECT count(*) FROM revisions WHERE kind = 'design' AND change ->> 'box' = 'put' AND who = 'import'").first?.int(0) == 1)
		let counts = graph.counts()
		#expect(Design.imports(graph, store) == 0)
		#expect(graph.counts().revisions == counts.revisions && graph.counts().edges == counts.edges)
	}

	@Test func aSecondCaptureOfAScreenIsARevisionOfItAndTieCorrectsTheMatch() throws {
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let (store, dir) = try fresh()
		defer { try? FileManager.default.removeItem(atPath: dir) }
		code(store)
		let graph = try #require(GraphStore(home, remote: false))
		let held = Design.board(store, Design.screens, project: 0)
		let first = try #require(Design.hold(store, held, (try png(0, 1), "home.png", "home.png"), Design.screens, "", [:], project: 0))
		#expect(Design.mirror(graph, store, 0, dir, who: "agent-a") != nil)
		func shown() throws -> Json {
			try #require(Design.tree(graph, 0).first { $0["screen"] as? String == homeScreen })
		}
		#expect(try shown()["image"] as? Int == first.image && shown()["revisions"] as? Int == 1 && shown()["images"] as? Int == 1)
		#expect(Set(try shown()["components"] as? [String] ?? []) == ["CardView", "ButtonView"])

		let second = try #require(Design.hold(store, held, (try png(0.2, 0.9), "home.png", "home.png"), Design.screens, "", [:], project: 0))
		#expect(second.image != first.image)
		#expect(Design.mirror(graph, store, 0, dir, who: "agent-a") != nil)
		#expect(try shown()["image"] as? Int == second.image && shown()["revisions"] as? Int == 2 && shown()["images"] as? Int == 2)
		#expect(edges(graph, ["shows"]) == ["screen:\(homeScreen) shows image:\(first.image)", "screen:\(homeScreen) shows image:\(second.image)"])
		let drawn = graph.rows("SELECT change -> 'attrs' ->> 'image', change -> 'was' ->> 'image' FROM revisions WHERE project = 0 AND kind = 'screen' AND id = $1::text AND change -> 'attrs' ->> 'image' IS NOT NULL ORDER BY rev", [homeScreen])
		#expect(drawn.map { "\($0.text(0)) \($0.has(1) ? $0.text(1) : "-")" } == ["\(first.image) -", "\(second.image) \(first.image)"])
		#expect(Design.follow(graph, store, 0, dir, who: "agent-a").first?.hasPrefix("design: box revision") == true)
		#expect(Boxes.text(graph, 0, "design", "1")?.contains("screen \(homeScreen) shows image \(second.image), round 1") == true)

		let stray = try #require(Design.hold(store, held, (try png(0.5, 0.1), "other.png", "other.png"), Design.screens, "", [:], project: 0))
		#expect(Design.mirror(graph, store, 0, dir, who: "agent-a") != nil)
		#expect(edges(graph, ["shows"]).contains("screen:other shows image:\(stray.image)"))
		#expect(Design.tie(graph, store, 0, stray.image, Design.screen(Design.drawing(store, 0).parts, "HomeView"), who: "user"))
		#expect(!Design.tie(graph, store, 0, 99, homeScreen, who: "user"))
		#expect(Design.mirror(graph, store, 0, dir, who: "user") != nil)
		#expect(edges(graph, ["shows"]) == ["screen:\(homeScreen) shows image:\(first.image)", "screen:\(homeScreen) shows image:\(second.image)", "screen:\(homeScreen) shows image:\(stray.image)"])
		#expect(try shown()["image"] as? Int == stray.image && shown()["images"] as? Int == 3 && shown()["revisions"] as? Int == 3)
		#expect(Design.drawn(graph, 0, "screen")["other"]?["image"] == nil)
		#expect(!Design.tree(graph, 0).contains { $0["screen"] as? String == "other" })
		let counts = graph.counts()
		#expect(Design.mirror(graph, store, 0, dir, who: "user") != nil)
		#expect(graph.counts().revisions == counts.revisions && graph.counts().edges == counts.edges)
	}

	@Test func aDescribedFrontendTaskGetsItsScreensCapturedAndOneWithoutATargetIsRecorded() throws {
		let home = clusterHome()
		defer { clusterDiscard(home) }
		let (store, dir) = try fresh()
		let browsers = Design.browsers
		defer {
			Design.browsers = browsers
			try? FileManager.default.removeItem(atPath: dir)
		}
		code(store)
		let graph = try #require(GraphStore(home, remote: false))
		for n in 1...3 {
			try png(Double(n) / 10, 1 - Double(n) / 10).write(to: URL(fileURLWithPath: dir + "/shot-\(n).png"))
		}
		let stub = dir + "/chrome.sh"
		try "#!/bin/sh\nfor a in \"$@\"; do case \"$a\" in --screenshot=*) out=\"${a#--screenshot=}\";; esac; done\nn=$(cat '\(dir)/count' 2>/dev/null || echo 0)\nn=$((n+1))\necho $n > '\(dir)/count'\ncp '\(dir)/shot-'$n'.png' \"$out\"\n".write(toFile: stub, atomically: true, encoding: .utf8)
		try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub)
		Design.browsers = [stub]
		try "<html></html>".write(toFile: dir + "/home.html", atomically: true, encoding: .utf8)
		let target = try #require(Design.address(dir + "/home.html"))

		let first = Design.shot(store, graph, [target], Design.screens, "", ["screen": "HomeView", "who": "agent-a"])
		let before = try #require(first.first?.image)
		#expect(first.first?.said.hasSuffix("shows \(homeScreen)") == true)
		#expect(Design.drawn(graph, 0, "screen")[homeScreen]?["target"] as? String == target)
		#expect(edges(graph, ["shows"]) == ["screen:\(homeScreen) shows image:\(before)"])

		let columns = Tasks.fields.filter { $0 != "id" && $0 != "created_at" }
		for (id, began) in [(1, "2999-01-01T00:00:00Z"), (2, "2999-01-01T00:00:00Z"), (3, "2000-01-01T00:00:00Z"), (4, "2999-01-01T00:00:00Z")] {
			#expect(store.exec("INSERT INTO tasks (project_id, id, slug, words, created_at, \(columns.joined(separator: ", "))) VALUES (0, ?, ?, '', ?, \(columns.map { _ in "?" }.joined(separator: ", ")))", [id, "t\(id)", began] + columns.map { _ in "" as Any? }))
			#expect(store.exec("UPDATE tasks SET domain = 'frontend', images = '[]', status = 'doing' WHERE project_id = 0 AND id = ?", [id]))
		}
		for (task, path) in [(1, "Sources/App/CardView.swift"), (2, "Sources/App/SettingsView.swift"), (3, "Sources/App/HomeView.swift"), (4, "Sources/App/Other.swift")] {
			#expect(store.exec("INSERT INTO task_changes (project_id, task_id, commit_sha, author, at, subject, path, added, removed) VALUES (0, ?, 'c', 'a', 't', 's', ?, 1, 0)", [task, path]))
		}

		let done = Design.capture(store, graph, 0, dir, 1, who: "agent-a")
		let after = try #require(store.rows("SELECT images FROM tasks WHERE project_id = 0 AND id = 1").first?.text(0))
		let made = try #require(Int(after.filter { !"[] ".contains($0) }))
		#expect(made != before && done.contains { $0.hasSuffix("shows \(homeScreen)") }, "\(done)")
		#expect(edges(graph, ["produced"]) == ["task:1 produced image:\(made)"])
		#expect(edges(graph, ["shows"]).contains("screen:\(homeScreen) shows image:\(made)"))
		#expect(Design.tree(graph, 0).first { $0["screen"] as? String == homeScreen }?["revisions"] as? Int == 2)
		#expect(Boxes.text(graph, 0, "design", "1")?.contains("screen \(homeScreen) shows image \(made), round 1") == true)
		#expect(Design.capture(store, graph, 0, dir, 1, who: "agent-a") == ["design: task 1 holds an image, nothing is captured"])

		let bare = Design.capture(store, graph, 0, dir, 2, who: "agent-a")
		#expect(bare == ["design: task 2 touched 1 screens with no capture target, Sources/App/SettingsView.swift#SettingsView"])
		#expect(store.rows("SELECT body FROM task_sections WHERE project_id = 0 AND task_id = 2 AND heading = 'Screens without a capture target'").first?.text(0).hasPrefix("Sources/App/SettingsView.swift#SettingsView, ") == true)
		#expect(store.rows("SELECT images FROM tasks WHERE project_id = 0 AND id = 2").first?.text(0) == "[]")
		#expect(Design.capture(store, graph, 0, dir, 2, who: "agent-a").count == 1 && store.rows("SELECT count(*) FROM task_sections WHERE task_id = 2").first?.int(0) == 1)

		#expect(Design.capture(store, graph, 0, dir, 3, who: "agent-a") == ["design: task 3 has an image on a screen it touched since it began, nothing is captured"])
		#expect(Design.capture(store, graph, 0, dir, 4, who: "agent-a") == ["design: the files task 4 changed draw no screen"])
		#expect(Design.capture(store, graph, 0, dir, 9, who: "agent-a") == ["design: no task 9"])
		#expect(FileManager.default.contents(atPath: dir + "/count").map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) } == "2")
	}

	@Test func aChangeOfTheDesignByTheUserRevisesTheBoxAndMarksTheFrontendTasksStale() throws {
		let pg = clusterHome()
		let x = Served(pg: pg)
		defer {
			clusterDiscard(pg)
			try? FileManager.default.removeItem(atPath: x.root)
		}
		try #require(x.prepare("{}"))
		try #require(x.must(["project", "on"]) != nil)
		try #require(x.must(["tasks", "take", "Style the page", "style-page", "feature", "frontend"]) != nil)
		try #require(x.must(["tasks", "take", "Add the table", "add-table", "feature", "backend"]) != nil)
		let file = x.root + "/home.png"
		try png(0, 1).write(to: URL(fileURLWithPath: file))
		try #require(x.must(["design", "add", file, "--board", "screens"]) != nil)

		let store = try #require(Store(x.root + "/store/slycbar.db"))
		let project = try #require(store.rows("SELECT id FROM projects").first?.int(0))
		let graph = try #require(GraphStore(pg, remote: false))
		func stale() -> Set<String> {
			Set(graph.rows("SELECT source_kind || ':' || source || ' ' || target_kind || ':' || target || ' ' || path FROM edges WHERE project = $1::int AND rel = 'stale since'", [project]).map { $0.text(0) })
		}
		func revision(_ out: String) -> Int {
			out.firstMatch(of: #/box revision (\d+) by/#).flatMap { Int($0.1) } ?? 0
		}
		#expect(graph.rows("SELECT target FROM edges WHERE project = $1::int AND source_kind = 'design' AND rel = 'governs'", [project]).map { $0.text(0) } == ["1"])
		let made = Boxes.latest(graph, project, "design", "1")
		#expect(made != nil && made?.who != "user" && Boxes.text(graph, project, "design", "1")?.contains("shows image 1, round 1") == true)
		#expect(stale().isEmpty)

		#expect(store.exec("UPDATE tasks SET status = 'doing', session = 'sess-1' WHERE project_id = ? AND id = 1", [project]))
		let pinned = x.slybar(["design", "pin", "1", "--x", "0.1", "--y", "0.1", "--w", "0.2", "--h", "0.2", "--text", "the margin is too tight"], from: "slyed")
		let one = revision(pinned.out)
		#expect(pinned.code == 0 && one > (made?.rev ?? 0), "\(pinned)")
		#expect(pinned.out.contains("design: box revision \(one) by user") && pinned.out.contains("stale task 1 since revision \(one)") && !pinned.out.contains("stale task 2"))
		#expect(Boxes.latest(graph, project, "design", "1")?.who == "user" && Boxes.latest(graph, project, "design", "1")?.rev == one)
		#expect(Boxes.text(graph, project, "design", "1")?.contains("finding screens 1 present, image 1: the margin is too tight") == true)
		#expect(graph.rows("SELECT target FROM edges WHERE project = $1::int AND source_kind = 'design' AND rel = 'governs'", [project]).map { $0.text(0) } == ["1"])
		#expect(stale() == ["task:1 design:1 \(one)"])

		let settled = x.slybar(["design", "finding", "--n", "1", "--status", "resolved"], from: "slyed")
		let two = revision(settled.out)
		#expect(settled.code == 0 && two > one && settled.out.contains("stale task 1 since revision \(two)"), "\(settled)")
		#expect(Boxes.text(graph, project, "design", "1")?.contains("finding screens 1 resolved, image 1: the margin is too tight") == true)
		#expect(graph.rows("SELECT status FROM (SELECT attrs ->> 'status' AS status FROM nodes WHERE project = $1::int AND kind = 'finding') f", [project]).first?.text(0) == "resolved")
		let moved = graph.rows("SELECT change -> 'attrs' ->> 'status', change -> 'was' ->> 'status' FROM revisions WHERE project = $1::int AND kind = 'finding' AND change ? 'attrs' ORDER BY rev", [project])
		#expect(moved.map { "\($0.text(0)) \($0.has(1) ? $0.text(1) : "-")" } == ["present -", "resolved present"])

		let agent = x.slybar(["design", "finding", "--n", "1", "--status", "present"])
		#expect(agent.code == 0 && agent.out.contains("stale task 1 since revision") && !agent.out.contains("message sent") && !agent.out.contains("no session took"), "\(agent)")
		let shown = x.slybar(["design", "graph", "--json"])
		#expect(shown.code == 0 && shown.out.contains("\"screen\":\"home\"") && shown.out.contains("\"revisions\":1"), "\(shown)")
		let tied = x.slybar(["design", "tie", "1", "login"], from: "slyed")
		#expect(tied.code == 0 && tied.out.contains("design: image 1 shows login") && tied.out.contains("design: box revision"), "\(tied)")
		let listed = x.slybar(["design", "graph", "--json"])
		#expect(listed.out.contains("\"screen\":\"login\"") && listed.out.contains("\"image\":1") && listed.out.contains("\"width\":64") && !listed.out.contains("home"), "\(listed)")
		#expect(x.slybar(["design", "tie", "9", "login"]).code == 1 && x.slybar(["design", "tie", "1"]).code == 2)
		#expect(x.slybar(["design", "capture", "1"]).out.contains("design: the files task 1 changed draw no screen"))
		#expect(x.slybar(["design", "capture", "2"]).out.isEmpty && x.slybar(["design", "capture", "9"]).code == 1)
	}
}

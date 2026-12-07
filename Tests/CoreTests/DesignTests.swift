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
	#expect(Design.hold(store, held, (try png(0.5, 0.5), "flat.png", "flat.png"), "inspiration", "", [:])?.hasSuffix("lost at tab size") == true)
	#expect(Design.hold(store, held, (try png(0, 1), "split.png", "split.png"), "inspiration", "", [:])?.hasSuffix("lost at tab size") == false)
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

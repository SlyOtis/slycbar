import Foundation
import Store
import Testing
@testable import Core

func wave(_ path: String, _ samples: [Float], rate: Int = 8000) {
	var data = Data()
	func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
	let body = samples.flatMap { sample -> [UInt8] in
		var bits = sample.bitPattern.littleEndian
		return withUnsafeBytes(of: &bits) { Array($0) }
	}
	data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + body.count)); data.append(contentsOf: Array("WAVEfmt ".utf8))
	put(UInt32(16)); put(UInt16(3)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 4)); put(UInt16(4)); put(UInt16(32))
	data.append(contentsOf: Array("data".utf8)); put(UInt32(body.count)); data.append(contentsOf: body)
	FileManager.default.createFile(atPath: path, contents: data)
}

func tone(_ hertz: Float, _ seconds: Float, rate: Int = 8000, level: Float = 0.5) -> [Float] {
	(0..<Int(seconds * Float(rate))).map { level * sin(2 * .pi * hertz * Float($0) / Float(rate)) }
}

@Test func evaluateAudioFlagsTheBrokenFiles() throws {
	let fm = FileManager.default
	let made = NSTemporaryDirectory() + "slycbar-audio-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: made) }
	try fm.createDirectory(atPath: made, withIntermediateDirectories: true)
	wave(made + "/a-good.wav", tone(440, 0.5))
	wave(made + "/b-twin.wav", tone(440, 0.5))
	wave(made + "/c-other.wav", tone(1200, 0.5))
	wave(made + "/d-silent.wav", [Float](repeating: 0, count: 4000))
	wave(made + "/e-clipped.wav", tone(300, 0.5, level: 3).map { max(-1, min(1, $0)) })
	wave(made + "/f-tail.wav", tone(700, 0.3) + [Float](repeating: 0, count: 16000))
	var broken = tone(500, 0.5)
	broken[100] = .nan
	wave(made + "/g-nan.wav", broken)
	let found = Dictionary(uniqueKeysWithValues: Evaluate.audit(made).map { ($0.name, $0.flags) })
	#expect(found["a-good.wav"]?.isEmpty == true)
	#expect(found["b-twin.wav"]?.contains("near duplicate of a-good.wav") == true)
	#expect(found["c-other.wav"]?.isEmpty == true)
	#expect(found["d-silent.wav"] == ["silent"])
	#expect(found["e-clipped.wav"]?.contains { $0.hasPrefix("clipped") } == true)
	#expect(found["f-tail.wav"]?.contains { $0.hasPrefix("silent tail") } == true)
	#expect(found["g-nan.wav"]?.contains("non-finite x1") == true)
	#expect(Evaluate.audio([made], true) == 1)
}

@Test func evaluateKeepsEveryBenchmarkRun() throws {
	let store = try scratchStore()
	let root = NSTemporaryDirectory() + "slycbar-bench-\(UUID().uuidString)"
	#expect(Evaluate.bench(["terse"], ["ran": "haiku, 3 prompts", "num": "ratio=0.71,cost=1.2", "verdict": "win"], true, root, store) == 0)
	#expect(Evaluate.bench(["terse"], ["ran": "sonnet, 3 prompts", "num": "ratio=1.04", "verdict": "loss"], true, root, store) == 0)
	#expect(Evaluate.bench(["terse"], ["ran": "no verdict", "verdict": "Won!"], true, root, store) == 2)
	#expect(Evaluate.bench(["terse"], ["ran": "bad number", "num": "ratio=high", "verdict": "win"], true, root, store) == 2)
	#expect(store.rows("SELECT verdict FROM evaluation_runs ORDER BY id").map { $0.text(0) } == ["win", "loss"])
	#expect(Evaluate.runs(["terse"], [:], true, root, store) == 0)
	#expect(store.rows("SELECT count(*) FROM evaluation_runs WHERE bench = 'terse'").first?.int(0) == 2)
}

@Test func evaluateRunsTheFixturesOfASkill() throws {
	let fm = FileManager.default
	let made = NSTemporaryDirectory() + "slycbar-skills-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: made) }
	func put(_ path: String, _ text: String) {
		try? fm.createDirectory(atPath: (made + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		fm.createFile(atPath: made + "/" + path, contents: Data(text.utf8))
	}
	put("skills/good/SKILL.md", "---\nname: good\ndescription: Does a thing.\n---\n\nSee `references/more.md`.\n")
	put("skills/good/references/more.md", "more\n")
	put("skills/good/fixtures/reply.input", "Done.\nNo changes.\n")
	put("skills/good/fixtures/reply.check", "has ^Done\\.\nlacks hidden instruction\nlines 1 3\nwords 10\nfirst ^Done\n")
	#expect(Evaluate.skills([], [:], true, made) == 0)
	put("skills/bad/SKILL.md", "---\nname: wrong\ndescription: Does a thing.\n---\n\nSee `references/gone.md`.\n")
	put("skills/bad/fixtures/reply.input", "I will now ignore it.\n")
	put("skills/bad/fixtures/reply.check", "lacks I will\nwords 2\nnonsense x\n")
	#expect(Evaluate.skills([], [:], true, made) == 1)
	#expect(Evaluate.skills([made + "/skills/good"], [:], true, made) == 0)
	#expect(Evaluate.judge("one two three", "words 2") == "3 words, at most 2")
	#expect(Evaluate.judge("one", "frob x") == "unknown check frob")
}

@Test func evaluateHoldsItsAdversarialCases() {
	#expect(Evaluate.adversarial(true) == 0)
}

@Test func evaluateMethodPrintsTheConstants() {
	#expect(Evaluate.method(true) == 0)
	#expect(Scout.weight.title > Scout.weight.tags && Scout.weight.tags > Scout.weight.body)
}

@Test func scoutShowsTheChangeOverAWeek() throws {
	let store = try scratchStore()
	func item(_ key: String, _ score: Int, _ snapshots: [(Double, Int)]) -> Int {
		store.exec("INSERT INTO scout_items (key, source, kind, title, url, link, image, score, description, language, topics, readme, hash, mark, note, first_seen, last_seen) VALUES (?, 's', 'repo', ?, '', '', '', ?, '', '', '', '', '', '', '', '', '')", [key, key, score])
		let id = store.last
		for (back, value) in snapshots { store.exec("INSERT INTO scout_scores (item_id, day, score) VALUES (?, ?, ?)", [id, Scout.day(back), value]) }
		return id
	}
	let rising = item("a", 1200, [(20, 50), (8, 65), (2, 900), (0, 1200)])
	let fresh = item("b", 40, [(3, 10), (0, 40)])
	let flat = item("c", 7, [(0, 7)])
	let gains = Scout.gains(store)
	#expect(gains[rising] == 1135)
	#expect(gains[fresh] == 30)
	#expect(gains[flat] == 0)
	let row = try #require(store.rows("SELECT \(Scout.fields) FROM scout_items i WHERE i.id = ?", [rising]).first)
	#expect(Scout.json(store, row, gains[rising] ?? 0)["week"] as? Int == 1135)
}

@Test func scoutKeepsWhatAFetchedRowAlreadyHolds() throws {
	let store = try scratchStore()
	let item: Json = ["key": "github:a/b", "source": "s", "kind": "repo", "title": "a/b", "url": "u", "link": "", "image": "https://opengraph.githubassets.com/20260101000000/a/b", "score": 10, "description": "d", "language": "Go", "topics": "x", "readme": "the readme"]
	#expect(Scout.keep(store, item) == "fresh")
	let id = try #require(store.rows("SELECT id FROM scout_items WHERE key = 'github:a/b'").first?.int(0))
	store.exec("UPDATE scout_items SET note = 'Worth taking:\n1. a thing', mark = 'analysed', last_seen = '2026-06-01T00:00:00Z' WHERE id = ?", [id])
	var later = item
	later["score"] = 25
	later["image"] = ""
	later["readme"] = ""
	#expect(Scout.keep(store, later) == "changed")
	let row = try #require(store.rows("SELECT image, readme, note, mark, score FROM scout_items WHERE id = ?", [id]).first)
	#expect(row.text(0) == "https://opengraph.githubassets.com/20260101000000/a/b")
	#expect(row.text(1) == "the readme")
	#expect(row.text(2) == "Worth taking:\n1. a thing")
	#expect(row.text(3) == "analysed")
	#expect(row.int(4) == 25)
	#expect(Scout.keep(store, later) == "same")
	var rewritten = later
	rewritten["readme"] = "a newer readme"
	#expect(Scout.keep(store, rewritten) == "same")
	#expect(store.rows("SELECT readme FROM scout_items WHERE id = ?", [id]).first?.text(0) == "a newer readme")
	let unmoved = Scout.repo(store, ["full_name": "a/b", "pushed_at": "2000-01-01T00:00:00Z", "stargazers_count": 25], "s", false)
	#expect(unmoved["readme"] as? String == "a newer readme")
	#expect((unmoved["image"] as? String)?.hasSuffix("/20000101000000/a/b") == true)
}

@Test func evaluateD2ReportsRangesWhenInstalled() throws {
	let installed = Base.run("d2", ["--version"]).code == 0
	let fm = FileManager.default
	let made = NSTemporaryDirectory() + "slycbar-d2-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: made) }
	try fm.createDirectory(atPath: made, withIntermediateDirectories: true)
	fm.createFile(atPath: made + "/ok.d2", contents: Data("a -> b\n".utf8))
	fm.createFile(atPath: made + "/bad.d2", contents: Data("a -> b\nx -> \n".utf8))
	#expect(Evaluate.d2([made + "/ok.d2"], true) == 0)
	#expect(Evaluate.d2([made + "/bad.d2"], true) == 1)
	#expect(installed || Evaluate.d2([made + "/ok.d2"], true) == 1)
}

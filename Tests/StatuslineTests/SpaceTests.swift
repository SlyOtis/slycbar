import Foundation
import Testing
@testable import Space

@Suite(.serialized) struct SpaceScan {
	@Test func nimonAndMarkers() throws {
		let fm = FileManager.default
		let fx = "/tmp/slycbar-space-\(getpid())-\(UInt32.random(in: 0..<100000))"
		defer { try? fm.removeItem(atPath: fx) }
		let big = Data(count: 55 * 1024 * 1024)
		func file(_ path: String, _ data: Data = Data("x".utf8)) {
			try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
			fm.createFile(atPath: path, contents: data)
		}
		let tag = Data((Work.signature + "\n# cache\n").utf8)
		let proj = fx + "/Projects/acme/app"
		file(fx + "/.nimon/profiles/p1/Default/Cache/blob", big)
		file(fx + "/.nimon/profiles/p1/Default/Cookies")
		file(fx + "/.nimon/profiles/p1/Default/Login Data")
		file(fx + "/.nimon/run/old.log")
		file(fx + "/.nimon/run/new.log")
		try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -20 * 86400)], ofItemAtPath: fx + "/.nimon/run/old.log")
		file(proj + "/.nimon/localhost-1/bugs/a", big)
		file(proj + "/.nimon/localhost-1/shots/a", big)
		file(proj + "/.nimon/localhost-1/recordings/r1/frames/a", big)
		file(proj + "/.nimon/localhost-1/recordings/r2/frames/a", big)
		file(proj + "/.nimon/localhost-1/recordings/r2/r2.mp4")
		file(fx + "/.cargo/tagged/CACHEDIR.TAG", tag)
		file(fx + "/.cargo/tagged/blob", Data(count: 105 * 1024 * 1024))
		file(fx + "/.cargo/plain/blob", Data(count: 105 * 1024 * 1024))
		file(fx + "/.cargo/forged/CACHEDIR.TAG", Data("Signature: nope\n".utf8))
		file(fx + "/.cargo/forged/blob", Data(count: 105 * 1024 * 1024))
		file(fx + "/.cargo/small/CACHEDIR.TAG", tag)
		file(fx + "/.cargo/small/blob")

		setenv("HOME", fx, 1)
		let w = Work()
		var rows: [Space.Row] = []
		let covered = w.nimon([], { _ in false }) { rows.append($0) }
		w.markers([], [], covered, { _ in false }) { rows.append($0) }
		let targets = rows.map { $0.target }

		#expect(targets.contains { $0.contains("\"\(fx)/.nimon/profiles/p1/Default/Cache\"") || $0 == fx + "/.nimon/profiles/p1/Default/Cache" })
		#expect(!targets.contains { $0.contains("Cookies") || $0.contains("Login Data") })
		#expect(targets.contains { $0.contains("find \"\(fx)/.nimon/run\"") && $0.contains("-mtime +14") })
		let host = targets.first { $0.contains("localhost-1/bugs") } ?? ""
		#expect(host.contains("\"\(proj)/.nimon/localhost-1/bugs\""))
		#expect(host.contains("recordings/r2/frames"))
		#expect(!host.contains("recordings/r1/frames"))
		#expect(!host.contains("shots"))
		#expect(targets.contains(fx + "/.cargo/tagged"))
		#expect(!targets.contains(fx + "/.cargo/plain"))
		#expect(!targets.contains(fx + "/.cargo/forged"))
		#expect(!targets.contains(fx + "/.cargo/small"))
		#expect(rows.allSatisfy { $0.kind == "cache" || $0.kind == "stale" })
	}

	@Test func groupsCarryOneCommandEach() {
		let rows = [
			Space.Row(kind: "cache", kb: 100, action: "rm", target: "/a/b\"c", why: "w", group: "tool caches"),
			Space.Row(kind: "cache", kb: 50, action: "run", target: "go clean -cache", why: "w", group: "package caches"),
			Space.Row(kind: "cache", kb: 50, action: "run", target: "go clean -cache", why: "again", group: "package caches"),
			Space.Row(kind: "data", kb: 900, action: "run", target: "docker volume rm aa bb ", why: "w", group: "docker volumes"),
			Space.Row(kind: "orphan", kb: 5, action: "kill", target: "12 34 ", why: "w", group: "processes"),
			Space.Row(kind: "stale", kb: 1, action: "none", target: "x", why: "w", group: "nothing"),
		]
		let groups = Space.groups(rows)
		#expect(groups.map { $0.name } == ["docker volumes", "package caches", "tool caches", "processes"])
		#expect(groups[0].command == "docker volume rm aa bb ")
		#expect(groups[0].cost == "the data in them is gone")
		#expect(groups[2].command == "rm -rf \"/a/b\\\"c\"")
		#expect(groups[1].count == 1 && groups[1].kb == 100 && groups[1].targets == ["go clean -cache"])
		#expect(groups[3].command == "kill 12 34")
		#expect(Space.command("none", "x") == nil)
	}

	@Test func largeFoldersSplitIntoWhatCanGo() throws {
		let fm = FileManager.default
		let fx = "/tmp/slycbar-large-\(getpid())-\(UInt32.random(in: 0..<100000))"
		defer { try? fm.removeItem(atPath: fx) }
		func file(_ path: String, days: Double = 0) {
			try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
			fm.createFile(atPath: path, contents: Data("x".utf8))
			try? fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -days * 86400)], ofItemAtPath: path)
		}
		file(fx + "/Projects/grp/backup/a", days: 30)
		file(fx + "/Projects/grp/repo/.git/HEAD")
		file(fx + "/Projects/grp/repo/data/a")
		file(fx + "/Library/Mail/a")
		file(fx + "/Library/Application Support/Epic/Engine/a", days: 30)
		file(fx + "/Library/Application Support/com.apple.thing/a", days: 30)
		file(fx + "/.tool/one/a", days: 30)
		file(fx + "/.tool/two/a")
		file(fx + "/.tool/small/a")
		file(fx + "/listed/a")
		file(fx + "/Pictures/Photos.photoslibrary/a")
		file(fx + "/out/big/a", days: 30)
		file(fx + "/busy/sub/a")
		file(fx + "/Projects/grp/live/src/a")

		setenv("HOME", fx, 1)
		unsetenv("SPACE_PROJECTS")
		let w = Work()
		let g = 1048576
		w.sizes = [
			(20 * g, "/Projects"), (20 * g, "/Projects/grp"), (12 * g, "/Projects/grp/backup"), (8 * g, "/Projects/grp/repo"), (7 * g, "/Projects/grp/repo/data"),
			(30 * g, "/Library"), (9 * g, "/Library/Mail"), (21 * g, "/Library/Application Support"), (15 * g, "/Library/Application Support/Epic"),
			(15 * g, "/Library/Application Support/Epic/Engine"), (6 * g, "/Library/Application Support/com.apple.thing"),
			(10 * g, "/.tool"), (5 * g, "/.tool/one"), (4 * g, "/.tool/two"), (g / 2, "/.tool/small"), (3 * g, "/listed"),
			(40 * g, "/Pictures"), (40 * g, "/Pictures/Photos.photoslibrary"),
			(9 * g, "/out/big"), (4 * g, "/busy"), (6 * g, "/Projects/grp/live"), (5 * g, "/Projects/grp/live/src"),
		].map { (kb: "\($0.0)", path: fx + $0.1) }
		w.claimed = [fx + "/listed"]
		w.active = [fx + "/busy/sub", fx + "/Projects/grp/live"]
		var rows: [Space.Row] = []
		w.large([fx, fx + "/out"], []) { rows.append($0) }
		let group = Dictionary(rows.map { ($0.target, $0.group) }, uniquingKeysWith: { a, _ in a })

		#expect(Set(group.keys) == Set(["/Projects/grp/backup", "/Projects/grp/repo/data", "/Library/Application Support/Epic", "/.tool/one", "/.tool/two", "/out/big", "/busy", "/Projects/grp/live"].map { fx + $0 }))
		#expect(group[fx + "/Projects/grp/backup"] == "large folders")
		#expect(group[fx + "/.tool/one"] == "large folders")
		#expect(group[fx + "/.tool/two"] == "recent large folders")
		#expect(group[fx + "/Projects/grp/repo/data"] == "recent large folders")
		#expect(group[fx + "/busy"] == "large folders in use")
		#expect(group[fx + "/Projects/grp/live"] == "large folders in use")
		#expect(rows.allSatisfy { $0.kind == "data" && $0.action == "rm" })
		#expect(rows.first?.target == fx + "/Library/Application Support/Epic")
		#expect(rows.first?.why.hasPrefix("application data of Epic") == true)
	}

	@Test func ollamaModelsAreRowsOfTheirOwn() throws {
		let fm = FileManager.default
		let fx = "/tmp/slycbar-ollama-\(getpid())-\(UInt32.random(in: 0..<100000))"
		defer { try? fm.removeItem(atPath: fx) }
		let base = fx + "/models/manifests"
		func manifest(_ path: String, _ layers: [(String, Int)]) throws {
			try fm.createDirectory(atPath: (base + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
			let json: [String: Any] = ["config": ["digest": "sha256:c" + path, "size": 1024], "layers": layers.map { ["digest": "sha256:" + $0.0, "size": $0.1] }]
			fm.createFile(atPath: base + "/" + path, contents: try JSONSerialization.data(withJSONObject: json))
		}
		try manifest("registry.ollama.ai/library/one/latest", [("a", 3 * 1048576 * 1024), ("shared", 2 * 1048576 * 1024)])
		try manifest("registry.ollama.ai/acme/two/7b", [("b", 1048576 * 1024), ("shared", 2 * 1048576 * 1024)])
		try manifest("hf.co/Org/Three/Q4", [("c", 1048576 * 1024)])

		setenv("OLLAMA_MODELS", fx + "/models", 1)
		defer { unsetenv("OLLAMA_MODELS") }
		var rows: [Space.Row] = []
		Work().ollama { rows.append($0) }
		let kb = Dictionary(rows.map { (String($0.target.split(separator: " ").last ?? ""), $0.kb) }, uniquingKeysWith: { a, _ in a })

		#expect(kb == ["one:latest": 3 * 1048576 + 1, "acme/two:7b": 1048576 + 1, "hf.co/Org/Three:Q4": 1048576 + 1])
		#expect(rows.allSatisfy { $0.group == "models" && $0.action == "run" && $0.target.contains("ollama rm ") })
		#expect(rows.first { $0.target.hasSuffix("one:latest") }?.why.contains("2.0G of it shared") == true)
		#expect(kbytes("1.5GB") == 1572864 && kbytes("340MB") == 348160 && kbytes("12kB") == 12 && kbytes("0B") == 0)
	}
}

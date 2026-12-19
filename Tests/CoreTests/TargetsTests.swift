import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

private func listener() -> (fd: Int32, port: Int)? {
	let fd = socket(AF_INET, SOCK_STREAM, 0)
	guard fd >= 0 else { return nil }
	var address = sockaddr_in()
	address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
	address.sin_family = sa_family_t(AF_INET)
	address.sin_addr.s_addr = inet_addr("127.0.0.1")
	let bound = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
	var length = socklen_t(MemoryLayout<sockaddr_in>.size)
	guard bound == 0, listen(fd, 1) == 0, withUnsafeMutablePointer(to: &address, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) } }) == 0 else {
		close(fd)
		return nil
	}
	return (fd, Int(UInt16(bigEndian: address.sin_port)))
}

private func seeded(_ x: Served) -> Bool {
	guard x.prepare("{}") else { return false }
	try? FileManager.default.createDirectory(atPath: x.app + "/src", withIntermediateDirectories: true)
	Base.write(x.app + "/src/view.ts", "export function mount() {\n  const el = document.getElementById('hello')\n  if (el) el.innerHTML = '<span class=\"card wide\"></span>'\n}\n")
	Base.write(x.app + "/src/shell.ts", "export function shell() {\n  const root = document.getElementById('app')\n  if (root) root.innerHTML = '<div><section><ul><li></li></ul></section></div>'\n}\n")
	x.git(x.app, ["add", "-A"])
	x.git(x.app, ["commit", "-q", "-m", "view"])
	return x.must(["index"]) != nil
}

@Test func aSelectorGivesItsWordsAtTheStepNearestThePickedElement() {
	let words = Code.tokens("#main > ul.list li:nth-child(2) > span.name:hover, a.more")
	#expect(words.map(\.name) == ["main", "ul", "list", "li", "span", "name", "more"])
	#expect(words.map(\.step) == [3, 2, 2, 1, 0, 0, 0])
	#expect(words.map(\.mark) == ["#", "", ".", "", "", ".", "."])
	#expect(Code.tokens(":hover").isEmpty)
}

@Test func codeSelectorFindsTheFileBehindASelectorAndRanksItsLastStepsFirst() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(seeded(x))
	let plain = try #require(x.must(["code", "selector", "#hello .card"]))
	#expect(plain.hasPrefix("src/view.ts:3  2 of 2 of the selector: card hello\n"))
	let deep = try #require(x.must(["code", "selector", "#app > div > section > ul > li > span.card"]))
	#expect(deep.hasPrefix("src/view.ts:3  2 of 7 of the selector: card span\n"))
	#expect(deep.contains("src/shell.ts:3  5 of 7"))
	let none = x.slybar(["code", "selector", ".nowhere"])
	#expect(none.code == 1)
	#expect(x.slybar(["code", "selector", "::before"]).code == 2)
}

@Test func aTargetIsKeptOnItsTaskWithItsSourceFromTheIndexAndRowsPrintsItOnlyWhenAsked() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(seeded(x))
	try #require(x.must(["tasks", "take", "Show the card", "show-card", "feature", "frontend"]) != nil)
	let before = try #require(x.must(["tasks", "rows", "--keys", "title,status,type,domain", "--json"]))
	let open = try #require(listener())
	var listening = true
	defer { if listening { close(open.fd) } }
	let url = "http://127.0.0.1:\(open.port)/list?page=2"
	let added = try #require(x.must(["tasks", "target", "1", "--url", url, "--selector", "#hello .card", "--pid", String(getpid()), "--rect", "1,2,30,40"]))
	#expect(added.contains(" at src/view.ts:3"))
	#expect(x.slybar(["tasks", "target", "1", "--url", "nowhere", "--selector", "#hello"]).code == 2)
	#expect(x.slybar(["tasks", "target", "1", "--url", url, "--selector", "#hello", "--rect", "1,2"]).code == 2)
	#expect(x.slybar(["tasks", "target", "1", "--url", url, "--selector", "#hello", "--browser", "netscape"]).code == 2)
	let after = try #require(x.must(["tasks", "rows", "--keys", "title,status,type,domain", "--json"]))
	func parsed(_ text: String) -> [[String: String]] { (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [[String: String]] ?? [] }
	#expect(parsed(after) == parsed(before))
	#expect(parsed(after).first?.keys.sorted() == ["asked", "domain", "id", "status", "title", "type"])
	let rows = try #require(x.must(["tasks", "rows", "--keys", "title,targets", "--json"]))
	let listed = try #require((try? JSONSerialization.jsonObject(with: Data(rows.utf8))) as? [[String: String]])
	let held = try #require((try? JSONSerialization.jsonObject(with: Data((listed.first?["targets"] ?? "").utf8))) as? [[String: String]])
	#expect(held.count == 1)
	#expect(held.first?["url"] == url)
	#expect(held.first?["route"] == "/list")
	#expect(held.first?["selector"] == "#hello .card")
	#expect(held.first?["source"] == "src/view.ts:3")
	#expect(held.first?["rect"] == "1,2,30,40")
	#expect(held.first?["pid"] == String(getpid()))
	#expect(held.first?["browser"] == "")
	let one = Targets.Held(task: 1, id: "t", attrs: ["url": "http://localhost:\(open.port)/list", "selector": "#hello .card"], tab: ["browser": "zen", "tab": "9"], process: [:])
	var live = Targets.Live()
	live.ports = Targets.listening()
	live.folders = Targets.folders([Int(getpid())])
	live.tabs = [Targets.Tab(browser: "chrome", window: "1", tab: "7", title: "List", url: "http://127.0.0.1:\(open.port)/list#top"), Targets.Tab(browser: "safari", window: "1", tab: "1", title: "Other", url: "http://127.0.0.1:\(open.port)/other")]
	let found = Targets.resolve(one, live)
	#expect((found["process"] as? Json)?["pid"] as? Int == Int(getpid()))
	#expect((found["process"] as? Json)?["port"] as? Int == open.port)
	let tabs = found["tabs"] as? [Json] ?? []
	#expect(tabs.map { $0["browser"] as? String ?? "" } == ["chrome", "zen"])
	#expect(tabs.map { $0["live"] as? Bool ?? false } == [true, false])
	#expect(found["gone"] as? Bool == false)
	close(open.fd)
	listening = false
	#expect(Targets.resolve(one, Targets.Live(ports: Targets.listening()))["gone"] as? Bool == true)
}

@Test func indexFilesTellsEachFileItsStateAndIndexAllIndexesEveryProjectAndLeavesNoProgressBehind() throws {
	let x = Served()
	defer { try? FileManager.default.removeItem(atPath: x.root) }
	try #require(seeded(x))
	Base.write(x.app + "/src/view.ts", "export function mount() {}\n")
	Base.write(x.app + "/src/new.ts", "export const fresh = 1\n")
	let said = try #require(x.must(["index", "files", "src", "--json"]))
	let listed = try #require((try? JSONSerialization.jsonObject(with: Data(said.utf8))) as? [[String: String]])
	#expect(listed.map { "\($0["path"] ?? "") \($0["state"] ?? "")" } == ["src/new.ts missing", "src/shell.ts indexed", "src/view.ts stale"])
	#expect(listed.first { $0["path"] == "src/shell.ts" }?["at"]?.isEmpty == false)
	#expect(x.must(["index", "files"])?.contains("ignored\ta.txt") == true)
	#expect(x.slybar(["index", "files", "/etc"]).code == 2)
	let all = try #require(x.must(["index", "all"]))
	#expect(all.contains("app: files 3, changed 2, "))
	#expect(all.contains("index: 1 of"))
	#expect(x.must(["index", "files", "src"]) == "indexed\tsrc/new.ts\nindexed\tsrc/shell.ts\nindexed\tsrc/view.ts\n")
	let store = try #require(Store(x.root + "/store/slycbar.db"))
	#expect(store.rows("SELECT count(*) FROM feeds WHERE name LIKE 'index:%'").first?.int(0) == 0)
}

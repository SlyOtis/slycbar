import Foundation
import Store
import Testing

private func scratch() -> Store {
	Store(NSTemporaryDirectory() + "slycbar-store-\(getpid())-\(UInt32.random(in: 0..<1_000_000))")
}

@Test func aFileThatIsNotJsonIsLeftAsItIs() {
	let store = scratch()
	defer { try? FileManager.default.removeItem(atPath: store.dir) }
	#expect(store.put(Store.accounts, "{ broken"))
	#expect(!store.edit(Store.accounts) { $0["active"] = "a@acme.test" })
	#expect(store.text(Store.accounts) == "{ broken")
}

@Test func writersAtTheSameTimeLoseNoChange() async {
	let store = scratch()
	defer { try? FileManager.default.removeItem(atPath: store.dir) }
	await withTaskGroup(of: Void.self) { group in
		for at in 0..<200 {
			group.addTask {
				store.edit(Store.accounts) { $0["\(at)"] = at }
				store.append(Store.tokens("s1"), "msg_\(at)\t1\t2\n")
			}
		}
	}
	#expect(store.json(Store.accounts).count == 200)
	#expect(store.text(Store.tokens("s1")).split(separator: "\n").count == 200)
}

@Test func aClaimIsHeldUntilItIsDroppedOrStale() throws {
	let store = scratch()
	defer { try? FileManager.default.removeItem(atPath: store.dir) }
	let name = Store.state("lock")
	#expect(store.claim(name, "1", stale: 60))
	#expect(!store.claim(name, "2", stale: 60))
	try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -61)], ofItemAtPath: store.path(name))
	#expect(store.claim(name, "3", stale: 60))
	#expect(store.text(name) == "3")
	store.drop(name)
	#expect(store.claim(name, "4", stale: 60))
}

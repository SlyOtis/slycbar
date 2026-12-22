import Foundation
import Store

struct Tally {
	static let first = ["\"output_tokens\"", "\"type\":\"permission-mode\"", "<task-notification>", "running in background with ID: ", "moved to the background (ID: ", "Successfully stopped task: "].map { Array($0.utf8) }
	static let second = ["\"type\":\"assistant\"", "\"type\":\"user\"", "\"type\":\"queue-operation\"", "\"type\":\"permission-mode\""].map { Array($0.utf8) }

	let main: String
	var ids: [String] = []
	var tin: [String: Double] = [:]
	var tout: [String: Double] = [:]
	var order: [String] = []
	var kind: [String: String] = [:]
	var lts: [String: String] = [:]
	var st: [String: String] = [:]
	var sts: [String: String] = [:]
	var file = ""
	var mode = ""
	var carry: [UInt8] = []
	var touched: Set<String> = []

	init(_ store: Store, _ session: String, _ main: String) {
		self.main = main
		for line in store.text(Store.tokens(session)).utf8.split(separator: 10) {
			let part = line.split(separator: 9).map { String(Substring($0)) }
			guard part.count == 3, let into = Double(part[1]), let out = Double(part[2]) else { continue }
			if tout[part[0]] == nil { ids.append(part[0]) }
			tin[part[0]] = into
			tout[part[0]] = out
		}
		for row in store.json(Store.session(session))["background"] as? [[String: String]] ?? [] {
			let id = row["id"] ?? ""
			order.append(id)
			kind[id] = row["kind"] ?? ""
			lts[id] = row["launched_at"] ?? ""
			st[id] = row["status"] ?? ""
			sts[id] = row["status_at"] ?? ""
		}
	}

	static func less(_ a: String, _ b: String) -> Bool {
		a.utf8.lexicographicallyPrecedes(b.utf8)
	}

	static func word(_ b: UInt8) -> Bool {
		(b >= 97 && b <= 122) || (b >= 48 && b <= 57)
	}

	static func named(_ b: [UInt8], _ lead: String, _ tail: String) -> [String] {
		let lead = Array(lead.utf8)
		let tail = Array(tail.utf8)
		var out: [String] = []
		var at = 0
		while let i = b.find(lead, at) {
			var j = i + lead.count
			while j < b.count && word(b[j]) {
				j += 1
			}
			if j > i + lead.count && b[j...].starts(with: tail) {
				out.append(b[(i + lead.count)..<j].text)
				at = j + tail.count
			} else {
				at = i + 1
			}
		}
		return out
	}

	static func noted(_ b: [UInt8]) -> [(id: String, status: String)] {
		let a = Array("<task-id>".utf8)
		let z = Array("</task-id>".utf8)
		let s = Array("<status>".utf8)
		let e = Array("</status>".utf8)
		var out: [(id: String, status: String)] = []
		var at = 0
		while let i = b.find(a, at) {
			at = i + 1
			let from = i + a.count
			var j = from
			while j < b.count && b[j] != 60 {
				j += 1
			}
			guard j > from, b[j...].starts(with: z) else {
				continue
			}
			var k = j + z.count
			while let m = b.find(s, k) {
				let open = m + s.count
				var n = open
				while n < b.count && b[n] != 60 {
					n += 1
				}
				if n > open && b[n...].starts(with: e) {
					out.append((b[from..<j].text, b[open..<n].text))
					at = n + e.count
					break
				}
				k = m + 1
			}
		}
		return out
	}

	mutating func feed(_ p: UnsafeRawBufferPointer) {
		guard let base = p.baseAddress else {
			return
		}
		var at = 0
		while at < p.count {
			guard let hit = memchr(base + at, 10, p.count - at) else {
				carry.append(contentsOf: UnsafeRawBufferPointer(rebasing: p[at...]))
				return
			}
			let end = base.distance(to: UnsafeRawPointer(hit))
			if carry.isEmpty {
				line(UnsafeRawBufferPointer(rebasing: p[at..<end]))
			} else {
				carry.append(contentsOf: UnsafeRawBufferPointer(rebasing: p[at..<end]))
				flush()
			}
			at = end + 1
		}
	}

	mutating func flush() {
		let whole = carry
		carry = []
		whole.withUnsafeBytes { line($0) }
	}

	mutating func line(_ p: UnsafeRawBufferPointer) {
		guard Tally.first.contains(where: { p.find($0) != nil }), Tally.second.contains(where: { p.find($0) != nil }) else {
			return
		}
		if let o = Jq.parse([UInt8](p)) as? NSDictionary {
			take(o)
		}
	}

	mutating func take(_ o: NSDictionary) {
		if Jq.truthy(o["slycbar_file"]) {
			file = Jq.text(o["slycbar_file"])
			return
		}
		let type = o["type"] as? String
		if type == "permission-mode" {
			let m = Jq.truthy(o["permissionMode"]) ? Jq.text(o["permissionMode"]) : ""
			if file == main && !m.isEmpty {
				mode = m
			}
			return
		}
		if type == "assistant" {
			guard let m = o["message"] as? NSDictionary, Jq.truthy(m["id"]), let u = m["usage"] as? NSDictionary else {
				return
			}
			var all: [Double] = []
			for key in ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"] {
				if !Jq.truthy(u[key]) {
					all.append(0)
				} else if let n = Jq.number(u[key]) {
					all.append(n)
				} else {
					return
				}
			}
			let id = Jq.text(m["id"])
			if let was = tout[id] {
				if all[3] > was {
					tout[id] = all[3]
					touched.insert(id)
				}
			} else {
				ids.append(id)
				tin[id] = all[0] + all[1] + all[2]
				tout[id] = all[3]
				touched.insert(id)
			}
			return
		}
		let ts = Jq.truthy(o["timestamp"]) ? Jq.text(o["timestamp"]) : ""
		var c = ""
		if type == "user" {
			if let m = o["message"], !(m is NSNull) {
				guard let m = m as? NSDictionary else {
					return
				}
				c = Jq.text(m["content"])
			} else {
				c = "null"
			}
		} else if o["operation"] as? String == "enqueue" {
			c = Jq.truthy(o["content"]) ? Jq.text(o["content"]) : ""
		}
		let b = Array(c.utf8)
		for id in Tally.named(b, "running in background with ID: ", "") + Tally.named(b, "moved to the background (ID: ", ")") {
			if kind[id] == nil {
				order.append(id)
				kind[id] = "shell"
				lts[id] = ts
			} else if kind[id] == "" || Tally.less(ts, lts[id] ?? "") {
				kind[id] = "shell"
				lts[id] = ts
			}
		}
		let stopped = Tally.named(b, "Successfully stopped task: ", "").map { (id: $0, status: "stopped") }
		for note in stopped + Tally.noted(b) {
			if kind[note.id] == nil {
				order.append(note.id)
				kind[note.id] = ""
			}
			if !Tally.less(ts, sts[note.id] ?? "") {
				st[note.id] = note.status
				sts[note.id] = ts
			}
		}
	}

	var total: (tin: Double, tout: Double) {
		var a = 0.0
		var b = 0.0
		for id in ids {
			a += tin[id] ?? 0
			b += tout[id] ?? 0
		}
		return (a, b)
	}

	/// The tokens go first: read again after a stop between the two, the last line of a message is the one that counts.
	func write(_ store: Store, _ session: String, _ files: [String: Int]) {
		if !touched.isEmpty {
			store.append(Store.tokens(session), touched.sorted().map { "\($0)\t\(tin[$0] ?? 0)\t\(tout[$0] ?? 0)\n" }.joined())
		}
		store.edit(Store.session(session)) {
			if !mode.isEmpty {
				$0["mode"] = mode
			}
			$0["tokens_in"] = total.tin
			$0["tokens_out"] = total.tout
			$0["files"] = files
			$0["background"] = order.map { ["id": $0, "kind": kind[$0] ?? "", "launched_at": lts[$0] ?? "", "status": st[$0] ?? "", "status_at": sts[$0] ?? ""] }
		}
	}
}

extension Bar {
	func count(_ tp: String, _ session: String) {
		store.edit(Store.session(session)) { $0["scanner"] = Int(getpid()) }
		_ = scan(tp, session, 0)
	}

	func ended(_ path: String, _ size: Int) -> Bool {
		let fd = open(path, O_RDONLY)
		guard fd >= 0 else {
			return true
		}
		defer { close(fd) }
		var byte: UInt8 = 0
		return pread(fd, &byte, 1, off_t(max(size - 1, 0))) != 1 || byte == 10 || byte == 0
	}

	func scan(_ tp: String, _ session: String, _ limit: Int) -> (code: Int32, sum: String) {
		let dir = (tp.hasSuffix(".jsonl") ? String(tp.dropLast(6)) : tp) + "/subagents/"
		let files = [tp] + Sys.names(dir, "", ".jsonl").map { dir + $0 }.filter { Sys.file($0) }
		let old = record(session)["files"] as? [String: Int] ?? [:]
		var todo: [(path: String, off: Int)] = []
		var saved: [String: Int] = [:]
		var pending = 0
		for path in files {
			guard var size = Sys.info(path)?.size else {
				continue
			}
			var off = old[path] ?? 0
			if off > size {
				off = 0
			}
			if off != size {
				todo.append((path, off))
				pending += size - off
				if !ended(path, size) {
					size = off
				}
			}
			saved[path] = size
		}
		if todo.isEmpty, let sum = counted(session) {
			return (0, sum)
		}
		if limit > 0 && pending > limit {
			return (2, "")
		}
		var tally = Tally(store, session, Sys.leaf(tp))
		var buf = [UInt8](repeating: 0, count: 1 << 20)
		for item in todo {
			Array("{\"type\":\"permission-mode\",\"slycbar_file\":\"\(Sys.leaf(item.path))\"}\n".utf8).withUnsafeBytes { tally.feed($0) }
			let fd = open(item.path, O_RDONLY)
			guard fd >= 0 else {
				continue
			}
			lseek(fd, off_t(item.off), SEEK_SET)
			while true {
				let n = read(fd, &buf, buf.count)
				if n <= 0 {
					break
				}
				buf.withUnsafeBytes { tally.feed(UnsafeRawBufferPointer(rebasing: $0[0..<n])) }
			}
			close(fd)
		}
		if !tally.carry.isEmpty {
			tally.flush()
		}
		let sum = String(format: "%.0f %.0f", tally.total.tin, tally.total.tout)
		tally.write(store, session, saved)
		let oldest = Date().timeIntervalSince1970 - 30 * 86400
		for name in store.names("statusline") where name.hasSuffix(".json") && store.at("statusline/" + name) < oldest {
			store.drop("statusline/" + name)
			store.drop("statusline/" + name.dropLast(5) + ".tokens")
		}
		return (0, sum)
	}

	func record(_ session: String) -> [String: Any] {
		store.json(Store.session(session))
	}

	func counted(_ session: String) -> String? {
		let row = record(session)
		guard let into = row["tokens_in"] as? Double, let out = row["tokens_out"] as? Double else { return nil }
		return String(format: "%.0f %.0f", into, out)
	}
}

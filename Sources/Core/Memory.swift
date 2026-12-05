import CryptoKit
import Foundation

enum Memory {
	static let usage = "usage: slybar memory search [<terms|/regexp/>] [--file path] [--symbol name] [--c domain] [--top 8] [--depth 1|2] [--min 0] [--strong] [--json] [--store path|--all]|link [--all]|show <ref|n|fragment>|list [n] [--c domain]|domains|brief|stores [--json]|sessions [--json] [--all]|store --q <question> --a <answer> [--c domain] [--k tag,tag] [--session id]|update <ref> [--q text] [--a text] [--c domain] [--k tag,tag]|drop <ref>... [--why text]|judge [transcript|session] [session]|review [store]|classify [store]|harvest [--grep regexp] <transcript|dir>...|merge-driver %O %A %B|open [store]|candidates [--status waiting|auto|accepted|rejected|superseded] [--all] [--json]|accept <d<id>> [--q text] [--a text] [--c domain] [--k tag,tag]|edit <d<id>> [--q text] [--a text] [--c domain] [--k tag,tag]|reject <d<id>> [--why text]|supersede <d<id>> <ref>|auto [on|off]; show, list, domains, sessions, store, update and drop take --store <path>"
	static let domains = ["access", "api", "database", "ui", "workflow", "code", "naming", "git", "deploy", "testing", "tooling", "infra", "docs", "product"]
	static let global = Base.env["MEMORY_GLOBAL"] ?? Base.claude + "/memory.jsonl"
	static let state = Base.env["MEMORY_STATE"] ?? Base.claude + "/state/memory"
	static let owner = Base.env["MEMORY_OWNER"] ?? "Martin Ottersland"
	static let model = Base.env["MEMORY_JUDGE_MODEL"] ?? "haiku"
	static let jobs = Int(Base.env["MEMORY_JOBS"] ?? "") ?? 6
	static let batch = Int(Base.env["MEMORY_BATCH"] ?? "") ?? 12
	static let roots = (Base.env["MEMORY_ROOTS"] ?? Base.home + "/Projects").split(separator: ":").map(String.init)
	static let attribute = ".claude/memory.jsonl merge=memory"
	static let stop: Set<String> = Set("the and for are but not you all any can had her was one our out day get has him his how man new now old see two way who did its let put say she too use that this with from they have been were what when which their would there about into than then them these those only other after first never every does done also because before being both each more most must over same some such very will your rather through while where whether already against between without should could comes needs holds reads takes gives means still just like want here make know think look need okay yeah sure please thanks".split(separator: " ").map(String.init))

	struct Row {
		var n: String
		var t: String
		var p: String?
		var c: String?
		var k: [String]
		var q: String
		var a: String
		var s: String?
		var line = 0

		init?(_ json: Json, _ line: Int = 0) {
			guard let q = json["q"] as? String, let a = json["a"] as? String else { return nil }
			n = json["n"] as? String ?? Memory.hash(q, a)
			t = json["t"] as? String ?? ""
			p = json["p"] as? String
			c = json["c"] as? String
			k = json["k"] as? [String] ?? []
			self.q = q
			self.a = a
			s = json["s"] as? String
			self.line = line
		}

		var text: String {
			var out = "{\"n\":" + Memory.enc(n) + ",\"t\":" + Memory.enc(t) + ",\"p\":" + Memory.enc(p) + ",\"c\":" + Memory.enc(c) + ",\"k\":[" + k.map { Memory.enc($0) }.joined(separator: ",") + "],\"q\":" + Memory.enc(q) + ",\"a\":" + Memory.enc(a)
			if let s {
				out += ",\"s\":" + Memory.enc(s)
			}
			return out + "}"
		}
	}

	struct Hit {
		let row: Row
		let file: String
		let ref: String
		let score: Double
		let via: String?
	}

	struct Said {
		let type: String
		let uuid: String
		let cwd: String
		let text: String
		let genuine: Bool
	}

	static func enc(_ value: String?) -> String {
		guard let value, let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes]) else { return "null" }
		return String(decoding: data, as: UTF8.self)
	}

	static func hash(_ q: String, _ a: String) -> String {
		sha(q + "\n" + a, 8)
	}

	static func sha(_ text: String, _ length: Int) -> String {
		String(Insecure.SHA1.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined().prefix(length))
	}

	static func now() -> String {
		ISO8601DateFormatter().string(from: Date())
	}

	static func exists(_ path: String) -> Bool {
		FileManager.default.fileExists(atPath: path)
	}

	static func dirname(_ path: String) -> String {
		(path as NSString).deletingLastPathComponent
	}

	static func absolute(_ path: String) -> String {
		path.hasPrefix("/") ? path : path.hasPrefix("~/") ? Base.home + path.dropFirst(1) : FileManager.default.currentDirectoryPath + "/" + path
	}

	static func tag(_ path: String) -> String {
		path.hasPrefix(Base.home + "/") ? "~" + path.dropFirst(Base.home.count) : path
	}

	static func matches(_ text: String, _ pattern: String) -> Bool {
		text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
	}

	static func root(_ dir: String) -> String? {
		let found = Base.run("/usr/bin/git", ["-C", dir, "rev-parse", "--show-toplevel"])
		let top = found.out.trimmingCharacters(in: .whitespacesAndNewlines)
		return found.code == 0 && !top.isEmpty ? top : nil
	}

	static func project(_ dir: String) -> String? {
		guard let top = root(dir), top + "/.claude/memory.jsonl" != global else { return nil }
		return top + "/.claude/memory.jsonl"
	}

	static func repo(_ file: String) -> String {
		file == global ? "global" : tag(dirname(dirname(file)))
	}

	static func mark(_ file: String) -> String {
		file == global ? "g" : "p"
	}

	static func rows(_ file: String) -> [Row] {
		Base.read(file).split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { at, line in
			Base.parse(String(line)).flatMap { Row($0, at + 1) }
		}
	}

	static func save(_ file: String, _ rows: [Row]) {
		Base.write(file, rows.map(\.text).joined(separator: "\n") + (rows.isEmpty ? "" : "\n"))
	}

	static func options(_ args: [String]) -> (named: [String: String], rest: [String]) {
		var named: [String: String] = [:]
		var rest: [String] = []
		var at = 0
		while at < args.count {
			let word = args[at]
			if word.hasPrefix("--"), word.count > 2 {
				let key = String(word.dropFirst(2))
				if ["json", "all", "strong", "choose", "drop", "build"].contains(key) {
					named[key] = "true"
					at += 1
					continue
				}
				named[key] = at + 1 < args.count ? args[at + 1] : ""
				at += 2
				continue
			}
			rest.append(word)
			at += 1
		}
		return (named, rest)
	}

	static func everywhere(_ dir: String) -> [String] {
		let fm = FileManager.default
		var found: [String] = exists(global) ? [global] : []
		let skip: Set<String> = ["node_modules", "vendor", "target", "dist", "build", "Pods", "DerivedData"]
		var level = roots
		for depth in 0..<4 {
			var next: [String] = []
			for folder in level {
				let file = folder + "/.claude/memory.jsonl"
				if exists(file), !found.contains(file) {
					found.append(file)
				}
				guard depth < 3 else { continue }
				for name in (try? fm.contentsOfDirectory(atPath: folder)) ?? [] where !name.hasPrefix(".") && !skip.contains(name) {
					var isDir: ObjCBool = false
					if fm.fileExists(atPath: folder + "/" + name, isDirectory: &isDir), isDir.boolValue {
						next.append(folder + "/" + name)
					}
				}
			}
			level = next
		}
		if let own = project(dir), exists(own), !found.contains(own) {
			found.append(own)
		}
		return found
	}

	static func scope(_ named: [String: String], _ dir: String) -> [(file: String, mark: String)] {
		if let file = named["store"], !file.isEmpty {
			let path = absolute(file)
			return exists(path) ? [(path, mark(path))] : []
		}
		if named["all"] != nil {
			return everywhere(dir).map { ($0, mark($0)) }
		}
		var found: [(file: String, mark: String)] = []
		if let file = project(dir), exists(file) {
			found.append((file, "p"))
		}
		if exists(global) {
			found.append((global, "g"))
		}
		return found
	}

	static func lock() -> Bool {
		let fm = FileManager.default
		try? fm.createDirectory(atPath: state, withIntermediateDirectories: true)
		let path = state + "/write.lock"
		for _ in 0..<300 {
			if (try? fm.createDirectory(atPath: path, withIntermediateDirectories: false)) != nil {
				return true
			}
			if Base.now - Base.modified(path) > 300 {
				try? fm.removeItem(atPath: path)
				continue
			}
			Thread.sleep(forTimeInterval: 1)
		}
		return false
	}

	static func unlock() {
		try? FileManager.default.removeItem(atPath: state + "/write.lock")
	}

	static func locked<T>(_ work: () -> T) -> T? {
		guard lock() else {
			FileHandle.standardError.write(Data("memory: \(state)/write.lock held for five minutes\n".utf8))
			return nil
		}
		defer { unlock() }
		return work()
	}

	static func tags(_ given: Any?) -> [String] {
		let list = (given as? [String]) ?? (given as? String)?.split(separator: ",").map(String.init) ?? []
		return Array(Set(list.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty })).sorted().prefix(8).map { $0 }
	}

	static func append(_ file: String, _ records: [Json], _ p: String?, _ session: String?) -> [String] {
		try? FileManager.default.createDirectory(atPath: dirname(file), withIntermediateDirectories: true)
		var text = Base.read(file)
		var held = Set(rows(file).map(\.n))
		if !text.isEmpty, !text.hasSuffix("\n") {
			text += "\n"
		}
		let stamp = now()
		var said: [String] = []
		for record in records {
			guard var q = record["q"] as? String, let a = record["a"] as? String, !q.isEmpty, !a.isEmpty else { continue }
			if !q.hasSuffix("?") {
				q += "?"
			}
			let n = hash(q, a)
			guard !held.contains(n) else { continue }
			held.insert(n)
			guard var row = Row(["n": n, "q": q, "a": a]) else { continue }
			row.t = record["t"] as? String ?? stamp
			row.p = record["p"] as? String ?? p
			row.c = (record["c"] as? String).flatMap { domains.contains($0) ? $0 : nil }
			row.k = tags(record["k"])
			row.s = record["s"] as? String ?? session
			text += row.text + "\n"
			said.append("Recorded: " + mark(file) + n + " " + q)
		}
		guard !said.isEmpty else { return [] }
		Base.write(file, text)
		attr(file)
		if file != global, let top = root(dirname(dirname(file))), exists(Index.database(top)), let store = Index.open(top) {
			_ = link(top, store)
		}
		return said
	}

	static func attr(_ file: String) {
		guard file != global else { return }
		let top = dirname(dirname(file))
		guard root(top) != nil else { return }
		let path = top + "/.gitattributes"
		var lines = Base.read(path).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
		if !lines.contains(attribute) {
			if let at = lines.firstIndex(where: { $0.hasPrefix(".claude/memory.jsonl ") }) {
				lines[at] = attribute
			} else {
				if lines.last == "" {
					lines.removeLast()
				}
				lines += [attribute, ""]
			}
			Base.write(path, lines.joined(separator: "\n"))
		}
		guard Base.run("/usr/bin/git", ["-C", top, "config", "--local", "merge.memory.driver"]).out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
		Base.run("/usr/bin/git", ["-C", top, "config", "--local", "merge.memory.name", "memory rows, both sides kept, one per n"])
		Base.run("/usr/bin/git", ["-C", top, "config", "--local", "merge.memory.driver", Base.bin + " memory merge-driver %O %A %B"])
	}

	static func terms(_ text: String, _ limit: Int) -> [String] {
		let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789_./-")
		var counts: [String: Int] = [:]
		for raw in String(text.lowercased().map { allowed.contains($0) ? $0 : "\n" }).split(separator: "\n") {
			let word = raw.trimmingCharacters(in: CharacterSet(charactersIn: "./-"))
			guard word.count >= 4, !stop.contains(word) else { continue }
			counts[word, default: 0] += 1
		}
		return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key > $1.key }.prefix(limit).map(\.key)
	}

	static func rank(_ files: [(file: String, mark: String)], _ words: String, patterns: [String] = [], c: String = "", depth: Int = 2, top: Int = 8, min: Double = 0, limit: Int = 12, strong: Bool = false) -> [Hit] {
		var seenTerm: Set<String> = []
		let list: [(value: String, pattern: NSRegularExpression?)] = (patterns + terms(words, limit)).compactMap { word in
			if word.hasPrefix("/"), word.hasSuffix("/"), word.count > 2 {
				guard !seenTerm.contains(word) else { return nil }
				seenTerm.insert(word)
				return (word, try? NSRegularExpression(pattern: String(word.dropFirst().dropLast())))
			}
			var stem = word
			for end in ["ies", "ing", "ed", "es", "s"] where word.hasSuffix(end) {
				stem = String(word.dropLast(end.count))
				break
			}
			let value = stem.count >= 4 ? stem : word
			guard !seenTerm.contains(value) else { return nil }
			seenTerm.insert(value)
			return (value, nil)
		}
		guard !list.isEmpty else { return [] }
		func has(_ text: String, _ term: (value: String, pattern: NSRegularExpression?)) -> Bool {
			if term.value.hasPrefix("/") {
				guard let pattern = term.pattern else { return false }
				return pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
			}
			return text.contains(term.value)
		}
		var keys: Set<String> = []
		var pool: [(row: Row, file: String, ref: String)] = []
		for source in files {
			for row in rows(source.file) where (c.isEmpty || row.c == c) && !keys.contains(source.file + "#" + row.n) {
				keys.insert(source.file + "#" + row.n)
				pool.append((row, source.file, source.mark + row.n))
			}
		}
		let total = Double(pool.count)
		if strong {
			func stems(_ text: String) -> Set<String> {
				Set(terms(text, Int.max).map { $0.count > 4 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 })
			}
			let lines = words.split(separator: "\n").map { stems(String($0)) }.filter { !$0.isEmpty }
			let own = pool.map { stems($0.row.q) }
			var df: [String: Int] = [:]
			own.forEach { $0.forEach { df[$0, default: 0] += 1 } }
			func weight(_ word: String) -> Double { log((total + 1) / Double(df[word] ?? 1)) }
			var strongest: [Hit] = []
			for (at, item) in pool.enumerated() {
				let rare = own[at].filter { Double(df[$0] ?? 0) <= total * 0.02 }
				let whole = rare.reduce(0.0) { $0 + weight($1) }
				guard whole > 0 else { continue }
				let best = lines.map { line in rare.filter { line.contains($0) } }
					.filter { $0.count >= 3 }
					.map { $0.reduce(0.0) { $0 + weight($1) } }
					.filter { $0 / whole >= 0.5 }
					.max()
				guard let best, best >= min else { continue }
				strongest.append(Hit(row: item.row, file: item.file, ref: item.ref, score: (best * 10).rounded() / 10, via: nil))
			}
			return Array(strongest.sorted { $0.score != $1.score ? $0.score > $1.score : $0.row.t > $1.row.t }.prefix(top))
		}
		var matched: [(at: Int, h: [Int])] = []
		for (at, item) in pool.enumerated() {
			let q = item.row.q.lowercased()
			let a = item.row.a.lowercased()
			let k = (item.row.k + [item.row.c ?? ""]).joined(separator: " ")
			let h = list.map { (has(q, $0) ? 3 : 0) + (has(k, $0) ? 2 : 0) + (has(a, $0) ? 1 : 0) }
			if h.reduce(0, +) > 0 {
				matched.append((at, h))
			}
		}
		let df = list.indices.map { i in matched.filter { $0.h[i] > 0 }.count }
		var scored: [(at: Int, score: Double)] = matched.map { item in
			let raw = list.indices.reduce(0.0) { sum, i in item.h[i] > 0 ? sum + Double(item.h[i]) * log((total + 1) / Double(df[i])) : sum }
			return (item.at, (raw * 10).rounded() / 10)
		}.filter { $0.score > min }
		scored.sort { $0.score != $1.score ? $0.score > $1.score : pool[$0.at].row.t > pool[$1.at].row.t }
		var hits = scored.prefix(top).map { Hit(row: pool[$0.at].row, file: pool[$0.at].file, ref: pool[$0.at].ref, score: $0.score, via: nil) }
		if depth >= 2 {
			var seen = Set(hits.map { $0.file + "#" + $0.row.n })
			for hit in hits {
				let near = pool.filter { !seen.contains($0.file + "#" + $0.row.n) && $0.row.c == hit.row.c }
					.map { item in (item, item.row.k.filter { hit.row.k.contains($0) }.count) }
					.filter { $0.1 >= 2 }
					.max { $0.1 < $1.1 }
				guard let near else { continue }
				seen.insert(near.0.file + "#" + near.0.row.n)
				hits.append(Hit(row: near.0.row, file: near.0.file, ref: near.0.ref, score: (hit.score / 2 * 10).rounded() / 10, via: hit.ref))
			}
		}
		return Array(hits.sorted { $0.score > $1.score }.prefix(top))
	}

	static func number(_ value: Double) -> String {
		value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
	}

	static func json(_ hit: Hit) -> String {
		"{\"ref\":" + enc(hit.ref) + ",\"s\":" + number(hit.score) + ",\"c\":" + enc(hit.row.c) + ",\"t\":" + enc(hit.row.t) + ",\"q\":" + enc(hit.row.q) + ",\"a\":" + enc(hit.row.a) + ",\"n\":" + enc(hit.row.n) + ",\"store\":" + enc(hit.file) + "}"
	}

	static func search(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		let patterns = rest.filter { $0.hasPrefix("/") && $0.hasSuffix("/") && $0.count > 2 }
		let words = rest.filter { !patterns.contains($0) }.joined(separator: " ")
		let files = scope(named, dir)
		guard !files.isEmpty else { return Base.fail("memory: no store in this repo") }
		let path = named["file"].flatMap { $0.isEmpty ? nil : $0 }
		let symbol = named["symbol"].flatMap { $0.isEmpty ? nil : $0 }
		let asked = !patterns.isEmpty || !terms(words, 12).isEmpty
		guard asked || path != nil || symbol != nil else { return Base.fail(usage, 2) }
		var hits: [Hit] = []
		if path != nil || symbol != nil {
			guard let top = root(dir), exists(Index.database(top)), let store = Index.open(top) else { return Base.fail("memory: no index for \(dir), run slybar index") }
			let local = path.map { given in
				let full = absolute(given)
				return full.hasPrefix(top + "/") ? String(full.dropFirst(top.count + 1)) : given
			}
			let tied = linked(store, files, paths: local.map { [$0] } ?? [], symbols: symbol.map { [$0] } ?? [], top: asked ? 500 : Int(named["top"] ?? "") ?? 8)
			hits = asked ? [] : tied
			if asked {
				let refs = Set(tied.map(\.ref))
				hits = rank(files, words, patterns: patterns, c: named["c"] ?? "", depth: 1, top: 500, min: Double(named["min"] ?? "") ?? 0, limit: Int(Base.env["TERMS"] ?? "") ?? 12, strong: named["strong"] != nil).filter { refs.contains($0.ref) }.prefix(Int(named["top"] ?? "") ?? 8).map { $0 }
			}
		} else {
			hits = rank(files, words, patterns: patterns, c: named["c"] ?? "", depth: Int(named["depth"] ?? "") ?? 2, top: Int(named["top"] ?? "") ?? 8, min: Double(named["min"] ?? "") ?? 0, limit: Int(Base.env["TERMS"] ?? "") ?? 12, strong: named["strong"] != nil)
		}
		if named["json"] != nil {
			hits.forEach { Base.say(json($0)) }
			return 0
		}
		guard !hits.isEmpty else { return 0 }
		Base.say(hits.map { "[\(number($0.score))]" + ($0.via.map { " ~" + $0 } ?? "") + " \($0.ref)  \($0.row.c ?? "-")  \($0.row.t.prefix(10))\n  Q  \($0.row.q)\n  A  \($0.row.a)\n" }.joined(separator: "\n"))
		return 0
	}

	static func locate(_ ref: String, _ files: [(file: String, mark: String)]) -> (file: String, row: Row)? {
		for source in files {
			for row in rows(source.file) where source.mark + row.n == ref || row.n == ref {
				return (source.file, row)
			}
		}
		return nil
	}

	static func show(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard let wanted = rest.first, !wanted.isEmpty else { return Base.fail("usage: slybar memory show <ref | n | fragment>", 2) }
		for source in scope(named, dir) {
			for row in rows(source.file) where source.mark + row.n == wanted || row.n == wanted || row.q.lowercased().contains(wanted.lowercased()) {
				Base.say("\(source.mark)\(row.n)  \(row.c ?? "-")  \(row.t)  \(row.p ?? "-")\n  Q  \(row.q)\n  A  \(row.a)\n  k  \(row.k.joined(separator: ", "))" + (row.s.map { "\n  s  " + $0 } ?? "") + "\n")
			}
		}
		return 0
	}

	static func list(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		let count = Int(rest.first ?? "") ?? 15
		let c = named["c"] ?? ""
		let files = scope(named, dir)
		guard !files.isEmpty else { return Base.fail("memory: no store in this repo") }
		for source in files {
			let all = rows(source.file)
			Base.say(source.file)
			for row in all.filter({ c.isEmpty || $0.c == c }).sorted(by: { $0.t > $1.t }).prefix(count) {
				Base.say("  \(source.mark)\(row.n)  \(row.c ?? "-")  \(row.q)")
			}
			Base.say("  -- \(all.count) rows")
		}
		return 0
	}

	static func counts(_ file: String) -> String {
		let all = rows(file)
		let groups = Dictionary(grouping: all) { $0.c ?? "-" }.map { "\($0.key) \($0.value.count)" }.sorted()
		return "\(tag(file))  \(all.count) rows  " + groups.joined(separator: ", ")
	}

	static func brief(_ dir: String) -> String {
		guard root(dir) != nil else { return "" }
		let stores = scope([:], dir).map { counts($0.file) }
		return (stores + ["""
		Memory holds the user's answers and rulings. A record may be outdated: fresh evidence from the code wins over it. One that still holds is followed and named by its ref.
		Before deciding a name, a shape, a tool or a workflow, and before asking the user anything, search:
		  slybar memory search <terms|/regexp/> [--c domain]
		A question memory already answers is never put to the user.
		When the user says store, remember or keep something he ruled, stated or confirmed, or a fact learned in this session he asks to keep, write it at once as one record and name the ref it prints:
		  slybar memory store --c <domain> --k <tag,tag> --q '<question a later session would ask>?' --a '<the answer, whole and plain>'
		The domain is one of \(domains.joined(separator: ", ")). Nothing else is stored on the session's own judgment; the Stop hook judges every other turn.
		"""]).joined(separator: "\n")
	}

	static func stores(_ args: [String], _ dir: String) -> Int32 {
		let (named, _) = options(args)
		for file in everywhere(dir) {
			let count = rows(file).count
			if named["json"] != nil {
				let held = pending(file, create: false)
				let waiting = held?.rows("SELECT count(*) FROM memory_candidates WHERE status = 'waiting'").first?.int(0) ?? 0
				Base.say("{\"store\":" + enc(file) + ",\"repo\":" + enc(file == global ? "" : dirname(dirname(file))) + ",\"label\":" + enc(repo(file)) + ",\"rows\":\(count),\"auto\":\(held.map(automatic) ?? false),\"waiting\":\(waiting)}")
			} else {
				Base.say("\(tag(file))  \(count) rows")
			}
		}
		return 0
	}

	static func transcripts() -> [String: String] {
		let fm = FileManager.default
		let projects = Base.claude + "/projects"
		var found: [String: String] = [:]
		for folder in (try? fm.contentsOfDirectory(atPath: projects)) ?? [] {
			for name in (try? fm.contentsOfDirectory(atPath: projects + "/" + folder)) ?? [] where name.hasSuffix(".jsonl") {
				found[String(name.dropLast(6))] = projects + "/" + folder + "/" + name
			}
		}
		return found
	}

	static func title(_ path: String) -> String {
		var named = ""
		for line in Base.read(path).split(separator: "\n") where line.contains("Title\"") {
			guard let entry = Base.parse(String(line)) else { continue }
			if let text = entry["customTitle"] as? String ?? entry["aiTitle"] as? String, !text.isEmpty {
				named = text
			}
		}
		return named
	}

	static func sessions(_ args: [String], _ dir: String) -> Int32 {
		let (named, _) = options(args)
		let files = scope(named, dir)
		guard !files.isEmpty else { return Base.fail("memory: no store in this repo") }
		let logs = transcripts()
		var titles: [String: String] = [:]
		for source in files {
			let groups = Dictionary(grouping: rows(source.file)) { $0.s ?? "" }
			for (session, list) in groups.sorted(by: { ($0.value.map(\.t).max() ?? "") > ($1.value.map(\.t).max() ?? "") }) {
				let log = logs[session] ?? ""
				if titles[session] == nil {
					titles[session] = log.isEmpty ? "" : title(log)
				}
				let newest = list.map(\.t).max() ?? ""
				if named["json"] != nil {
					Base.say("{\"store\":" + enc(source.file) + ",\"session\":" + enc(session) + ",\"rows\":\(list.count),\"t\":" + enc(newest) + ",\"title\":" + enc(titles[session]) + ",\"transcript\":" + enc(log) + "}")
				} else {
					Base.say("\(repo(source.file))  \(session.isEmpty ? "-" : session)  \(list.count) rows  \(newest.prefix(10))  \(titles[session] ?? "")")
				}
			}
		}
		return 0
	}

	static func store(_ args: [String], _ dir: String) -> Int32 {
		let (named, _) = options(args)
		guard let q = named["q"], !q.isEmpty, let a = named["a"], !a.isEmpty else { return Base.fail("usage: slybar memory store --q <question> --a <answer> [--c domain] [--k tag,tag] [--store path] [--session id]", 2) }
		let c = named["c"] ?? ""
		guard c.isEmpty || domains.contains(c) else { return Base.fail("memory: the domain is one of " + domains.joined(separator: ", ")) }
		guard let file = named["store"].map(absolute) ?? project(dir) else { return Base.fail("memory: not in a git repo, nothing written; pass --store <path>") }
		guard file == global || Consent.allows(dirname(dirname(file)), "memory") else { return Base.fail("memory: memory is off for \(dirname(dirname(file))), nothing written; slybar project on memory turns it on") }
		let session = named["session"] ?? Review.session()["sessionId"] as? String
		var record: Json = ["q": q, "a": a, "k": tags(named["k"])]
		if !c.isEmpty {
			record["c"] = c
		}
		guard let said = locked({ append(file, [record], repo(file), session) }) else { return 1 }
		guard !said.isEmpty else {
			Base.say("memory: " + mark(file) + hash(q.hasSuffix("?") ? q : q + "?", a) + " is already held")
			return 0
		}
		said.forEach(Base.say)
		return 0
	}

	static func update(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard let ref = rest.first else { return Base.fail("usage: slybar memory update <ref> [--q text] [--a text] [--c domain] [--k tag,tag] [--store path]", 2) }
		if let c = named["c"], !c.isEmpty, !domains.contains(c) {
			return Base.fail("memory: the domain is one of " + domains.joined(separator: ", "))
		}
		guard let found = locate(ref, scope(named, dir)) else { return Base.fail("memory: no row \(ref)") }
		let result: Int32? = locked {
			var all = rows(found.file)
			guard let at = all.firstIndex(where: { $0.n == found.row.n }) else { return Base.fail("memory: no row \(ref)") }
			var row = all[at]
			if let q = named["q"], !q.isEmpty {
				row.q = q.hasSuffix("?") ? q : q + "?"
			}
			if let a = named["a"], !a.isEmpty {
				row.a = a
			}
			if let c = named["c"] {
				row.c = c.isEmpty ? nil : c
			}
			if let k = named["k"] {
				row.k = tags(k)
			}
			row.n = hash(row.q, row.a)
			guard row.n == found.row.n || !all.contains(where: { $0.n == row.n }) else { return Base.fail("memory: \(mark(found.file))\(row.n) already holds that question and answer") }
			all[at] = row
			save(found.file, all)
			Base.say("Updated: " + mark(found.file) + found.row.n + " -> " + mark(found.file) + row.n + " " + row.q)
			return 0
		}
		return result ?? 1
	}

	static func drop(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard !rest.isEmpty else { return Base.fail("usage: slybar memory drop <ref>... [--why text] [--store path]", 2) }
		let files = scope(named, dir)
		var picked: [String: Set<String>] = [:]
		for ref in rest {
			guard let found = locate(ref, files) else { return Base.fail("memory: no row \(ref)") }
			picked[found.file, default: []].insert(found.row.n)
		}
		let why = named["why"] ?? "dropped by hand"
		let result: Int32? = locked {
			try? FileManager.default.createDirectory(atPath: state, withIntermediateDirectories: true)
			var kept = Base.read(state + "/dropped.jsonl")
			for (file, gone) in picked {
				let all = rows(file)
				for row in all where gone.contains(row.n) {
					kept += String(row.text.dropLast()) + ",\"store\":" + enc(file) + ",\"drop\":" + enc(why) + ",\"dropped\":" + enc(now()) + "}\n"
					Base.say("Dropped: " + mark(file) + row.n + " " + row.q)
				}
				save(file, all.filter { !gone.contains($0.n) })
			}
			Base.write(state + "/dropped.jsonl", kept)
			return 0
		}
		return result ?? 1
	}

	static func said(_ line: Substring) -> Said? {
		guard line.contains("\"type\":\"user\"") || line.contains("\"type\":\"assistant\""), let entry = Base.parse(String(line)) else { return nil }
		let type = entry["type"] as? String ?? ""
		guard type == "user" || type == "assistant", entry["isSidechain"] as? Bool != true else { return nil }
		let content = (entry["message"] as? Json)?["content"]
		var text = ""
		var result = false
		if let plain = content as? String {
			text = plain
		} else if let parts = content as? [Json] {
			result = parts.contains { $0["type"] as? String == "tool_result" }
			text = parts.compactMap { part -> String? in
				guard part["type"] as? String == "text", let body = part["text"] as? String else { return nil }
				return body.range(of: "^\\s*<(system-reminder|command-|local-command)", options: .regularExpression) == nil ? body : nil
			}.joined(separator: "\n")
		}
		let genuine = type == "user" && entry["isMeta"] as? Bool != true && !result && !text.isEmpty && text.range(of: "^\\s*(<|\\[Request interrupted|Caveat:)", options: .regularExpression) == nil
		return Said(type: type, uuid: entry["uuid"] as? String ?? "", cwd: entry["cwd"] as? String ?? "", text: text, genuine: genuine)
	}

	static func entries(_ path: String, tail: Bool) -> [Said] {
		guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
		defer { try? handle.close() }
		let size = handle.seekToEndOfFile()
		let cut = tail && size > 1_000_000
		handle.seek(toFileOffset: cut ? size - 1_000_000 : 0)
		var lines = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n")
		if cut, !lines.isEmpty {
			lines.removeFirst()
		}
		return lines.compactMap(said)
	}

	static func turn(_ path: String) -> (prompt: String, prev: String, reply: String, uuid: String)? {
		let all = entries(path, tail: true)
		guard let at = all.lastIndex(where: \.genuine) else { return nil }
		let prev = all[..<at].last { $0.type == "assistant" && !$0.text.isEmpty }?.text ?? ""
		let reply = all[(at + 1)...].filter { $0.type == "assistant" && !$0.text.isEmpty }.map(\.text).joined(separator: "\n")
		return (all[at].text, prev, reply, all[at].uuid)
	}

	static func exchanges(_ path: String, _ pattern: String) -> [Json] {
		guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
		let head = String(decoding: handle.readData(ofLength: 400_000), as: UTF8.self)
		try? handle.close()
		guard head.contains("\"entrypoint\":\"cli\"") else { return [] }
		let session = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
		var out: [Json] = []
		var prev = ""
		for entry in entries(path, tail: false) {
			if entry.genuine {
				if pattern.isEmpty || matches(entry.text + " " + prev, pattern) {
					out.append(["id": entry.uuid, "s": session, "cwd": entry.cwd, "prompt": entry.text, "prev": String(prev.suffix(3000))])
				}
				prev = ""
			} else if entry.type == "assistant" {
				prev += "\n" + entry.text
			}
		}
		return out
	}

	static func transcript(_ given: String, _ dir: String) -> String? {
		if !given.isEmpty, exists(given) {
			return given
		}
		if !given.isEmpty, let found = transcripts()[given] {
			return found
		}
		let folder = Base.claude + "/projects/" + dir.replacingOccurrences(of: "[^A-Za-z0-9]", with: "-", options: .regularExpression)
		return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".jsonl") }.map { folder + "/" + $0 }.max { Base.modified($0) < Base.modified($1) }
	}

	static func ask(_ text: String, _ system: String = judgment) -> String? {
		var env = Base.tools()
		env["MEMORY_JUDGE"] = "1"
		let ran = Base.run("claude", ["-p", "--model", model, "--tools", "", "--no-session-persistence", "--strict-mcp-config", "--mcp-config", "{\"mcpServers\":{}}", "--settings", "{\"disableAllHooks\":true}", "--system-prompt", system], input: text, env: env)
		return ran.code == 0 ? ran.out : nil
	}

	static func array(_ out: String?) -> [Json] {
		guard let out, let open = out.firstIndex(of: "["), let close = out.lastIndex(of: "]"), open < close else { return [] }
		return (try? JSONSerialization.jsonObject(with: Data(out[open...close].utf8))) as? [Json] ?? []
	}

	static func parallel(_ inputs: [String], _ each: @escaping (Int, String?) -> Void) {
		let queue = OperationQueue()
		queue.maxConcurrentOperationCount = jobs
		for (at, input) in inputs.enumerated() {
			queue.addOperation { each(at, ask(input)) }
		}
		queue.waitUntilAllOperationsAreFinished()
	}

	static func tell(_ session: String, _ lines: [String]) {
		guard !lines.isEmpty else { return }
		guard !session.isEmpty else {
			lines.forEach(Base.say)
			return
		}
		try? FileManager.default.createDirectory(atPath: state, withIntermediateDirectories: true)
		Base.write(state + "/" + session + ".recorded", Base.read(state + "/" + session + ".recorded") + lines.joined(separator: "\n") + "\n")
	}

	static func judge(_ args: [String], _ dir: String) -> Int32 {
		guard let path = transcript(args.first ?? "", dir) else { return Base.fail("memory: no transcript for \(args.first ?? dir)") }
		let session = args.count > 1 ? args[1] : ""
		guard let turn = turn(path) else { return Base.fail("memory: no user prompt in \(path)") }
		guard let top = root(dir), let file = project(dir), Consent.allows(dir, "memory") else { return 0 }
		let id = session.isEmpty ? ((path as NSString).lastPathComponent as NSString).deletingPathExtension : session
		guard !Consent.ruled(dir, "session", id, "memory"), !Consent.ruled(dir, "agent", id, "memory") else { return 0 }
		let near = rank(scope([:], dir), turn.prompt + " " + turn.prev, depth: 1, top: 5, limit: 20).map { "{\"ref\":" + enc($0.ref) + ",\"q\":" + enc($0.row.q) + "}" }.joined(separator: "\n")
		let input = "TASK: TURN\nPROJECT: \(tag(top))\n\nNEAREST RECORDS:\n\(near.isEmpty ? "none" : near)\n\nASSISTANT BEFORE:\n\(String(turn.prev.suffix(6000)))\n\nUSER:\n\(turn.prompt)\n"
		guard let out = ask(input) else { return Base.fail("memory: claude -p --model \(model) failed") }
		let found = array(out)
		guard !found.isEmpty else {
			if session.isEmpty {
				Base.say("NO")
			}
			return 0
		}
		tell(session, found.compactMap { $0["unclear"] as? String }.map { "Unclear, not recorded. Ask the user this before going on: " + $0 })
		let owned = session.isEmpty ? ((path as NSString).lastPathComponent as NSString).deletingPathExtension : session
		let certain = found.filter { $0["certain"] as? Bool == true }
		guard !certain.isEmpty else { return 0 }
		guard let store = pending(file, create: true) else { return Base.fail("memory: no store beside \(file)") }
		let on = automatic(store)
		let held = Set(rows(file).map(\.n))
		var said: [String] = []
		for record in certain {
			guard var q = record["q"] as? String, let a = record["a"] as? String, !q.isEmpty, !a.isEmpty else { continue }
			if !q.hasSuffix("?") { q += "?" }
			guard !held.contains(hash(q, a)), store.rows("SELECT 1 FROM memory_candidates WHERE q = ? AND a = ? AND status IN ('waiting', 'rejected')", [q, a]).isEmpty else { continue }
			if on {
				guard let wrote = locked({ append(file, [record], tag(top), owned) }) else { return 1 }
				said += wrote
			}
			store.exec("INSERT INTO memory_candidates (store, q, a, c, k, session, transcript, turn, near, status, ref, reason, at, decided_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '', ?, ?)",
				[file, q, a, (record["c"] as? String).flatMap { domains.contains($0) ? $0 : nil } ?? "", tags(record["k"]).joined(separator: ","), owned, path, turn.uuid, near, on ? "auto" : "waiting", on ? mark(file) + hash(q, a) : "", now(), on ? now() : nil])
			if !on {
				said.append("Proposed for memory, waiting for the user in Slyed as d\(store.last): " + q)
			}
		}
		tell(session, said)
		return 0
	}

	static func pending(_ file: String, create: Bool) -> Store? {
		guard file != global else { return nil }
		let top = dirname(dirname(file))
		let path = Index.database(top)
		let existed = exists(path)
		guard existed || create, let made = Store(path) else { return nil }
		if !existed, Base.env["SLYCBAR_INDEX"] == nil { Index.exclude(top) }
		return made
	}

	static func automatic(_ store: Store) -> Bool {
		store.rows("SELECT auto FROM memory_modes WHERE id = 1").first?.int(0) == 1
	}

	static func target(_ named: [String: String], _ dir: String) -> (file: String, store: Store)? {
		guard let file = named["store"].map(absolute) ?? project(dir), let store = pending(file, create: true) else { return nil }
		return (file, store)
	}

	static func lesson(_ store: Store, _ id: String) -> Row? {
		guard let id = Int(id.hasPrefix("d") ? String(id.dropFirst()) : id) else { return nil }
		return store.rows("SELECT id, store, q, a, c, k, session, transcript, turn, near, status, ref, reason, at, coalesce(decided_at, '') FROM memory_candidates WHERE id = ?", [id]).first.flatMap { Row(["q": $0.text(2), "a": $0.text(3), "n": String($0.int(0)), "c": $0.text(4), "k": $0.text(5).split(separator: ",").map(String.init), "s": $0.text(6), "t": $0.text(13), "p": $0.text(10)]) }
	}

	static func candidates(_ args: [String], _ dir: String) -> Int32 {
		let (named, _) = options(args)
		let files = named["all"] != nil ? everywhere(dir).filter { $0 != global } : [named["store"].map(absolute) ?? project(dir)].compactMap { $0 }
		let wanted = named["status"] ?? ""
		for file in files {
			guard let store = pending(file, create: false) else { continue }
			for row in store.rows("SELECT id, q, a, c, k, session, transcript, turn, near, status, ref, reason, at, coalesce(decided_at, '') FROM memory_candidates WHERE ? = '' OR status = ? ORDER BY status != 'waiting', id DESC", [wanted, wanted]) where !Consent.ruled(dirname(dirname(file)), "draft", "d\(row.int(0))", "memory") {
				if named["json"] != nil || isatty(1) == 0 {
					Base.say("{\"id\":\(row.int(0)),\"store\":" + enc(file) + ",\"q\":" + enc(row.text(1)) + ",\"a\":" + enc(row.text(2)) + ",\"c\":" + enc(row.text(3)) + ",\"k\":[" + row.text(4).split(separator: ",").map { enc(String($0)) }.joined(separator: ",") + "],\"session\":" + enc(row.text(5)) + ",\"transcript\":" + enc(row.text(6)) + ",\"turn\":" + enc(row.text(7)) + ",\"near\":" + enc(row.text(8)) + ",\"status\":" + enc(row.text(9)) + ",\"ref\":" + enc(row.text(10)) + ",\"reason\":" + enc(row.text(11)) + ",\"at\":" + enc(row.text(12)) + ",\"decided_at\":" + enc(row.text(13)) + "}")
				} else {
					Base.say("d\(row.int(0))  \(row.text(9))\(row.text(10).isEmpty ? "" : " " + row.text(10))  \(repo(file))  \(row.text(3).isEmpty ? "-" : row.text(3))\n  Q  \(row.text(1))\n  A  \(row.text(2))" + (row.text(11).isEmpty ? "" : "\n  why  " + row.text(11)) + "\n")
				}
			}
		}
		return 0
	}

	static func decide(_ verb: String, _ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard let id = rest.first, let found = target(named, dir), let held = lesson(found.store, id) else { return Base.fail("usage: slybar memory accept|edit <d<id>> [--q text] [--a text] [--c domain] [--k tag,tag]|reject <d<id>> [--why text]|supersede <d<id>> <ref> [--store path]", 2) }
		if let c = named["c"], !c.isEmpty, !domains.contains(c) { return Base.fail("memory: the domain is one of " + domains.joined(separator: ", ")) }
		let (file, store) = found
		let row = store.rows("SELECT status, ref FROM memory_candidates WHERE id = ?", [Int(held.n) ?? 0]).first
		let status = row?.text(0) ?? ""
		let ref = row?.text(1) ?? ""
		var q = named["q"].flatMap { $0.isEmpty ? nil : $0 } ?? held.q
		if !q.hasSuffix("?") { q += "?" }
		let a = named["a"].flatMap { $0.isEmpty ? nil : $0 } ?? held.a
		let c = named["c"] ?? held.c ?? ""
		let k = named["k"].map { tags($0) } ?? held.k
		let written = !ref.isEmpty && ["auto", "accepted", "superseded"].contains(status)
		func settle(_ status: String, _ ref: String, _ reason: String) {
			store.exec("UPDATE memory_candidates SET q = ?, a = ?, c = ?, k = ?, status = ?, ref = ?, reason = ?, decided_at = ? WHERE id = ?", [q, a, c, k.joined(separator: ","), status, ref, reason, now(), Int(held.n) ?? 0])
		}
		switch verb {
		case "accept", "edit":
			if written {
				guard update([ref, "--store", file, "--q", q, "--a", a, "--c", c, "--k", k.joined(separator: ",")], dir) == 0 else { return 1 }
				settle(status, mark(file) + hash(q, a), "")
				return 0
			}
			guard verb == "accept" else {
				settle(status, ref, "")
				Base.say("Edited: d\(held.n) " + q)
				return 0
			}
			var record: Json = ["q": q, "a": a, "k": k]
			if !c.isEmpty { record["c"] = c }
			guard let said = locked({ append(file, [record], repo(file), held.s) }) else { return 1 }
			settle("accepted", mark(file) + hash(q, a), "")
			(said.isEmpty ? ["memory: " + mark(file) + hash(q, a) + " is already held"] : said).forEach(Base.say)
			return 0
		case "reject":
			let why = named["why"] ?? ""
			if written {
				guard drop([ref, "--store", file, "--why", why.isEmpty ? "rejected in review" : why], dir) == 0 else { return 1 }
			}
			settle("rejected", "", why)
			Base.say("Rejected: d\(held.n) " + q)
			return 0
		case "supersede":
			guard rest.count > 1, let old = locate(rest[1], [(file, mark(file))]) else { return Base.fail("memory: no record \(rest.count > 1 ? rest[1] : "") to supersede in \(file)") }
			let own = mark(file) + hash(q, a)
			if written, ref != mark(file) + old.row.n, own != mark(file) + old.row.n {
				guard drop([ref, "--store", file, "--why", "superseded the record " + mark(file) + old.row.n], dir) == 0 else { return 1 }
			}
			guard update([mark(file) + old.row.n, "--store", file, "--q", q, "--a", a, "--c", c, "--k", k.joined(separator: ",")], dir) == 0 else { return 1 }
			settle("superseded", own, "supersedes " + mark(file) + old.row.n)
			return 0
		default:
			return Base.fail(usage, 2)
		}
	}

	static func auto(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard let found = target(named, dir) else { return Base.fail("memory: not in a git repo; pass --store <path>") }
		let (file, store) = found
		if let wanted = rest.first {
			guard ["on", "off"].contains(wanted) else { return Base.fail("usage: slybar memory auto [on|off] [--store path]", 2) }
			store.exec("INSERT INTO memory_modes (id, auto, at) VALUES (1, ?, ?) ON CONFLICT (id) DO UPDATE SET auto = excluded.auto, at = excluded.at", [wanted == "on", now()])
		}
		Base.say("memory: auto " + (automatic(store) ? "on" : "off") + " for " + repo(file) + (automatic(store) ? ", a lesson the judge is certain of is written at once and kept for review" : ", a lesson waits for accept or reject"))
		return 0
	}

	static func stamped(_ name: String) -> String {
		let path = state + "/" + name + "/" + ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression)
		try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
		return path
	}

	static func chunks(_ lines: [String], _ size: Int) -> [[String]] {
		stride(from: 0, to: lines.count, by: size).map { Array(lines[$0..<Swift.min($0 + size, lines.count)]) }
	}

	static func review(_ args: [String], _ dir: String) -> Int32 {
		guard let file = args.first.map(absolute) ?? project(dir), exists(file) else { return Base.fail("memory: no store at \(args.first ?? dir)") }
		let folder = stamped("review")
		Base.write(folder + "/before.jsonl", Base.read(file))
		let all = rows(file).sorted { ($0.c ?? "", $0.k.sorted().first ?? "", $0.t) < ($1.c ?? "", $1.k.sorted().first ?? "", $1.t) }
		let lines = all.map { "{\"n\":" + enc($0.n) + ",\"t\":" + enc(String($0.t.prefix(10))) + ",\"q\":" + enc($0.q) + ",\"a\":" + enc($0.a) + "}" }
		Base.say("review: \(lines.count) rows of \(file), run \(folder)")
		let parts = chunks(lines, 30)
		let named = repo(file)
		var verdicts: [String: Json] = [:]
		var unanswered = 0
		let held = NSLock()
		parallel(parts.map { "TASK: REVIEW\nPROJECT: \(named)\n\nROWS:\n" + $0.joined(separator: "\n") + "\n" }) { _, out in
			held.lock()
			if out == nil {
				unanswered += 1
			}
			for verdict in array(out) {
				if let n = verdict["n"] as? String {
					verdicts[n] = verdict
				}
			}
			held.unlock()
		}
		Base.write(folder + "/verdicts.json", Base.text(verdicts))
		var dropped = ""
		let result: (Int, Int)? = locked {
			var kept: [Row] = []
			let current = rows(file)
			for row in current {
				guard let verdict = verdicts[row.n] else {
					kept.append(row)
					continue
				}
				if let why = verdict["drop"] as? String {
					dropped += String(row.text.dropLast()) + ",\"drop\":" + enc(why) + "}\n"
					continue
				}
				var next = row
				if verdict["certain"] as? Bool == true, let q = verdict["q"] as? String, let a = verdict["a"] as? String, !q.isEmpty, !a.isEmpty {
					next.q = q
					next.a = a
					next.c = (verdict["c"] as? String).flatMap { domains.contains($0) ? $0 : nil } ?? row.c
					next.k = verdict["k"] == nil ? row.k : tags(verdict["k"])
					next.n = hash(q, a)
				}
				kept.append(next)
			}
			var unique: [String: Row] = [:]
			for row in kept where unique[row.n] == nil {
				unique[row.n] = row
			}
			let ordered = unique.values.sorted { ($0.t, $0.n) < ($1.t, $1.n) }
			save(file, ordered)
			return (current.count, ordered.count)
		}
		Base.write(folder + "/dropped.jsonl", dropped)
		guard let result else { return 1 }
		Base.say("review: \(result.0) rows before, \(result.1) after, \(dropped.split(separator: "\n").count) dropped into \(folder)/dropped.jsonl, \(unanswered) batches unanswered")
		return 0
	}

	static func classify(_ args: [String], _ dir: String) -> Int32 {
		guard let file = args.first.map(absolute) ?? project(dir), exists(file) else { return Base.fail("memory: no store at \(args.first ?? dir)") }
		let lines = rows(file).filter { $0.c == nil }.map { "{\"n\":" + enc($0.n) + ",\"q\":" + enc($0.q) + ",\"a\":" + enc(String($0.a.prefix(500))) + "}" }
		Base.say("classify: \(lines.count) rows of \(file)")
		var found: [String: Json] = [:]
		let held = NSLock()
		parallel(chunks(lines, 40).map { "TASK: CLASSIFY\n\nROWS:\n" + $0.joined(separator: "\n") + "\n" }) { _, out in
			held.lock()
			for entry in array(out) {
				if let n = entry["n"] as? String {
					found[n] = entry
				}
			}
			held.unlock()
		}
		let left: Int? = locked {
			let all = rows(file).map { row -> Row in
				guard row.c == nil, let entry = found[row.n] else { return row }
				var next = row
				next.c = (entry["c"] as? String).flatMap { domains.contains($0) ? $0 : nil }
				next.k = tags(entry["k"])
				return next
			}
			save(file, all)
			return all.filter { $0.c == nil }.count
		}
		guard let left else { return 1 }
		Base.say("classify: \(left) rows still without a domain")
		return 0
	}

	static func harvest(_ args: [String], _ dir: String) -> Int32 {
		let (named, rest) = options(args)
		guard !rest.isEmpty else { return Base.fail("usage: slybar memory harvest [--grep regexp] <transcript.jsonl|dir>...", 2) }
		let fm = FileManager.default
		try? fm.createDirectory(atPath: state, withIntermediateDirectories: true)
		let done = Set(Base.read(state + "/harvested").split(separator: "\n").map(String.init))
		var files: [String] = []
		for given in rest.map(absolute) {
			var isDir: ObjCBool = false
			if fm.fileExists(atPath: given, isDirectory: &isDir), isDir.boolValue {
				files += ((try? fm.contentsOfDirectory(atPath: given)) ?? []).filter { $0.hasSuffix(".jsonl") }.map { given + "/" + $0 }
			} else {
				files.append(given)
			}
		}
		let all = files.flatMap { exchanges($0, named["grep"] ?? "") }.filter { !done.contains($0["id"] as? String ?? "") }
		Base.say("harvest: \(all.count) exchanges")
		guard !all.isEmpty else { return 0 }
		let parts = stride(from: 0, to: all.count, by: batch).map { Array(all[$0..<Swift.min($0 + batch, all.count)]) }
		var inputs: [String] = []
		for part in parts {
			let cwd = part.first?["cwd"] as? String ?? dir
			let words = String(part.map { ($0["prompt"] as? String ?? "") + " " + String(($0["prev"] as? String ?? "").suffix(400)) }.joined(separator: "\n").prefix(6000))
			let near = rank(scope([:], cwd), words, depth: 1, top: 8, limit: 24).map { "{\"ref\":" + enc($0.ref) + ",\"q\":" + enc($0.row.q) + "}" }.joined(separator: "\n")
			let body = part.map { "{\"id\":" + enc($0["id"] as? String) + ",\"project\":" + enc($0["cwd"] as? String) + ",\"assistant_before\":" + enc($0["prev"] as? String) + ",\"user\":" + enc($0["prompt"] as? String) + "}" }.joined(separator: "\n")
			inputs.append("TASK: EXCHANGES\n\nNEAREST RECORDS:\n\(near.isEmpty ? "none" : near)\n\nEXCHANGES:\n\(body)\n")
		}
		var failed = 0
		var written = 0
		let held = NSLock()
		parallel(inputs) { at, out in
			guard out != nil else {
				held.lock()
				failed += 1
				held.unlock()
				return
			}
			let part = parts[at]
			var byStore: [String: (p: String, records: [Json])] = [:]
			for record in array(out) where record["certain"] as? Bool == true {
				guard let from = part.first(where: { $0["id"] as? String == record["from"] as? String }), let cwd = from["cwd"] as? String, let top = root(cwd), let file = project(cwd) else { continue }
				var carried = record
				carried["s"] = from["s"]
				byStore[file, default: (tag(top), [])].records.append(carried)
			}
			let said: [String]? = locked {
				var lines: [String] = []
				for (file, group) in byStore {
					lines += append(file, group.records, group.p, nil)
				}
				Base.write(state + "/harvested", Base.read(state + "/harvested") + part.compactMap { $0["id"] as? String }.joined(separator: "\n") + "\n")
				return lines
			}
			held.lock()
			said?.forEach(Base.say)
			written += said?.count ?? 0
			held.unlock()
		}
		Base.say("harvest: done, \(written) records written, \(failed) batches failed")
		return failed == 0 ? 0 : 1
	}

	static func merge(_ args: [String]) -> Int32 {
		guard args.count >= 3 else { return Base.fail("usage: slybar memory merge-driver %O %A %B", 2) }
		let ours = args[1]
		var picked: [String: Row] = [:]
		for line in (Base.read(ours) + "\n" + Base.read(args[2])).split(separator: "\n") {
			guard let row = Base.parse(String(line)).flatMap({ Row($0) }) else { continue }
			if let held = picked[row.n], held.c != nil || row.c == nil { continue }
			picked[row.n] = row
		}
		save(ours, picked.values.sorted { ($0.t, $0.n) < ($1.t, $1.n) })
		return 0
	}

	struct Link: Hashable {
		let kind: String
		let target: String
		let path: String
	}

	static func mentions(_ text: String, _ root: String) -> (paths: [String], routes: [String], names: [(name: String, container: String?, code: Bool)], tasks: [Int], shas: [String]) {
		var quoted: Set<String> = []
		for (at, part) in text.components(separatedBy: "`").enumerated() where at % 2 == 1 {
			quoted.insert(part.trimmingCharacters(in: .whitespaces))
		}
		func shaped(_ word: String) -> Bool {
			word.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil
		}
		func hump(_ word: String) -> Bool {
			zip(word, word.dropFirst()).contains { $0.isLowercase && $1.isUppercase }
		}
		var paths: [String] = []
		var routes: [String] = []
		var names: [(name: String, container: String?, code: Bool)] = []
		var tasks: [Int] = []
		var shas: [String] = []
		let split = CharacterSet(charactersIn: "`'\"()[],;<>|=*!?&+").union(.whitespacesAndNewlines)
		for sentence in text.replacingOccurrences(of: "[.?!:]\\s+", with: "\n", options: .regularExpression).components(separatedBy: "\n") {
			for raw in sentence.components(separatedBy: split) where !raw.isEmpty {
				let token = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".:,"))
				guard token.count >= 3 else { continue }
				if token.hasPrefix("#"), let id = Int(token.dropFirst()) {
					tasks.append(id)
					continue
				}
				if token.range(of: "^[0-9a-f]{7,40}$", options: .regularExpression) != nil, token.contains(where: \.isLetter), token.contains(where: \.isNumber) {
					shas.append(token)
					continue
				}
				let local = token.hasPrefix(root + "/") ? String(token.dropFirst(root.count + 1)) : token
				if local.hasPrefix("/") {
					if local.range(of: "^(/[A-Za-z0-9_:{}.-]+)+/?$", options: .regularExpression) != nil, local.contains(where: \.isLetter) {
						let route = local.replacingOccurrences(of: "\\{([A-Za-z0-9_]+)\\}", with: ":$1", options: .regularExpression)
						routes.append(route.hasSuffix("/") ? String(route.dropLast()) : route)
					}
					continue
				}
				let plain = String(local.split(separator: ":").first ?? "")
				if plain.contains("/") {
					if plain.range(of: "^(\\./)?[A-Za-z0-9_.@-]+(/[A-Za-z0-9_.@-]+)+/?$", options: .regularExpression) != nil {
						var path = plain.hasPrefix("./") ? String(plain.dropFirst(2)) : plain
						if path.hasSuffix("/") { path.removeLast() }
						paths.append(path)
					}
					continue
				}
				if plain.range(of: "^[A-Za-z0-9_-]+\\.[A-Za-z]{1,5}$", options: .regularExpression) != nil, Parse.language(plain) != nil {
					paths.append(plain)
				}
				let parts = plain.components(separatedBy: ".")
				guard parts.count <= 2, parts.allSatisfy(shaped), let name = parts.last, name.count >= 4 else { continue }
				let container = parts.count == 2 ? parts[0] : nil
				let pascal = (name.first?.isUppercase ?? false) && name.dropFirst().contains(where: \.isLowercase)
				let code = name.contains("_") || hump(name) || container != nil || quoted.contains(token) || quoted.contains(plain)
				if code || pascal {
					names.append((name, container, code))
				}
			}
		}
		return (paths, routes, names, tasks, shas)
	}

	static func link(_ root: String, _ store: Store, all: Bool = false) -> (records: Int, linked: Int, kinds: [String: Int]) {
		var current: [String: Row] = [:]
		for source in scope([:], root) {
			for row in rows(source.file) {
				current[source.mark + row.n] = row
			}
		}
		let known = Set(store.rows("SELECT ref FROM memory_records").map { $0.text(0) })
		let todo = current.filter { all || !known.contains($0.key) }
		let gone = known.subtracting(current.keys)
		guard !todo.isEmpty || !gone.isEmpty else { return (0, 0, [:]) }
		let found = todo.mapValues { mentions($0.q + "\n" + $0.a, root) }
		var full: [String: String] = [:]
		let candidates = Array(Set(found.values.flatMap(\.shas)))
		if !candidates.isEmpty {
			let checked = Base.run("/usr/bin/git", ["-C", root, "cat-file", "--batch-check"], input: candidates.joined(separator: "\n") + "\n").out.split(separator: "\n")
			for (at, line) in checked.enumerated() where at < candidates.count {
				let parts = line.split(separator: " ")
				if parts.count == 3, parts[1] == "commit" {
					full[candidates[at]] = String(parts[0])
				}
			}
		}
		let tasks = Set(store.rows("SELECT id FROM tasks").map { $0.int(0) })
		var sessions: [String: [Int]] = [:]
		for row in store.rows("SELECT value, task_id FROM task_fields WHERE key = 'session' AND value != ''") {
			sessions[row.text(0), default: []].append(row.int(1))
		}
		var cache: [String: [Link]] = [:]
		func held(_ key: String, _ make: () -> [Link]) -> [Link] {
			if let known = cache[key] { return known }
			let made = make()
			cache[key] = made
			return made
		}
		func file(_ path: String) -> [Link] {
			held("f\t" + path) {
				var hits = store.rows("SELECT path FROM files WHERE path = ?", [path])
				if hits.isEmpty { hits = store.rows("SELECT path FROM files WHERE path LIKE '%/' || ? LIMIT 4", [path]) }
				if !hits.isEmpty { return hits.count <= 3 ? hits.map { Link(kind: "file", target: $0.text(0), path: $0.text(0)) } : [] }
				guard path.contains("/") else { return [] }
				var dirs = store.rows("SELECT dir FROM dir_uses WHERE dir = ?", [path])
				if dirs.isEmpty { dirs = store.rows("SELECT dir FROM dir_uses WHERE dir LIKE '%/' || ? LIMIT 4", [path]) }
				return dirs.count <= 3 ? dirs.map { Link(kind: "folder", target: $0.text(0), path: $0.text(0)) } : []
			}
		}
		func symbol(_ name: String, _ container: String?) -> [Link] {
			held("s\t" + name + "\t" + (container ?? "")) {
				let hits = store.rows("SELECT DISTINCT f.path FROM symbols s JOIN files f ON f.id = s.file_id WHERE s.name = ?1 AND s.kind IN (\(Index.named)) AND (?2 IS NULL OR s.container = ?2) LIMIT 4", [name, container])
				return hits.count <= 3 ? hits.map { Link(kind: "symbol", target: name, path: $0.text(0)) } : []
			}
		}
		func route(_ route: String) -> [Link] {
			held("r\t" + route) {
				var segments = route.split(separator: "/").map(String.init)
				var tries = ["/" + segments.joined(separator: "/")]
				while segments.count > 2 {
					segments.removeFirst()
					tries.append("/" + segments.joined(separator: "/"))
				}
				for value in tries {
					let hits = store.rows("SELECT DISTINCT f.path FROM literals l JOIN files f ON f.id = l.file_id WHERE l.value = ? LIMIT 4", [value])
					if !hits.isEmpty { return hits.count <= 3 ? hits.map { Link(kind: "route", target: route, path: $0.text(0)) } : [] }
				}
				return []
			}
		}
		var kinds: [String: Int] = [:]
		var linked = 0
		let stamp = now()
		store.transaction {
			for ref in gone {
				store.exec("DELETE FROM memory_records WHERE ref = ?", [ref])
			}
			for (ref, row) in todo {
				let seen = found[ref]!
				var links: Set<Link> = []
				seen.paths.forEach { links.formUnion(file($0).filter { !Consent.ruled(root, "path", $0.path, "memory") }) }
				seen.routes.forEach { links.formUnion(route($0)) }
				let named = Set(links.filter { $0.kind == "file" }.map(\.path))
				seen.names.forEach { found in links.formUnion(symbol(found.name, found.container).filter { found.code || named.contains($0.path) }) }
				for id in seen.tasks + (row.s.flatMap { sessions[$0] } ?? []) where tasks.contains(id) {
					links.insert(Link(kind: "task", target: String(id), path: ""))
				}
				for sha in seen.shas {
					if let commit = full[sha] { links.insert(Link(kind: "commit", target: commit, path: "")) }
				}
				store.exec("DELETE FROM memory_links WHERE ref = ?", [ref])
				store.exec("INSERT OR REPLACE INTO memory_records (ref, t, q, linked_at) VALUES (?, ?, ?, ?)", [ref, row.t, row.q, stamp])
				store.many("INSERT OR IGNORE INTO memory_links (ref, kind, target, path) VALUES (?, ?, ?, ?)", links.map { [ref, $0.kind, $0.target, $0.path] })
				if !links.isEmpty { linked += 1 }
				Set(links.map(\.kind)).forEach { kinds[$0, default: 0] += 1 }
			}
		}
		return (todo.count, linked, kinds)
	}

	static func linking(_ done: (records: Int, linked: Int, kinds: [String: Int])) -> String {
		"memory: \(done.records) records read, \(done.linked) linked" + (done.kinds.isEmpty ? "" : ", records per kind: " + done.kinds.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
	}

	static func linked(_ store: Store, _ files: [(file: String, mark: String)], paths: [String] = [], symbols: [String] = [], task: Int? = nil, top: Int = 8) -> [Hit] {
		func marks(_ count: Int) -> String { Array(repeating: "?", count: count).joined(separator: ", ") }
		var clauses: [String] = []
		var args: [Any?] = []
		if !paths.isEmpty {
			clauses.append("l.path IN (\(marks(paths.count)))")
			args += paths.map { $0 as Any? }
		}
		if !symbols.isEmpty {
			clauses.append("(l.kind = 'symbol' AND l.target IN (\(marks(symbols.count))))")
			args += symbols.map { $0 as Any? }
		}
		if let task {
			clauses.append("(l.kind = 'task' AND l.target = ?)")
			args.append(String(task))
		}
		guard !clauses.isEmpty else { return [] }
		let found = store.rows("SELECT l.ref, count(*), group_concat(DISTINCT l.kind || ' ' || l.target) FROM memory_links l JOIN memory_records r ON r.ref = l.ref WHERE \(clauses.joined(separator: " OR ")) GROUP BY l.ref ORDER BY count(*) DESC, r.t DESC LIMIT ?", args + [top])
		guard !found.isEmpty else { return [] }
		var held: [String: (file: String, row: Row)] = [:]
		for source in files {
			for row in rows(source.file) {
				held[source.mark + row.n] = (source.file, row)
			}
		}
		return found.compactMap { hit in held[hit.text(0)].map { Hit(row: $0.row, file: $0.file, ref: hit.text(0), score: Double(hit.int(1)), via: hit.text(2)) } }
	}

	static func open(_ args: [String]) -> Int32 {
		guard exists(Base.editApp) else { return Base.fail("Slyed is not installed, run slybar install") }
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-_.~")
		let url = "slyed://memory" + (args.first.map { "?store=" + (absolute($0).addingPercentEncoding(withAllowedCharacters: allowed) ?? $0) } ?? "")
		return Base.run("/usr/bin/open", [url]).code
	}

	static func run(_ args: [String]) -> Int32 {
		let dir = FileManager.default.currentDirectoryPath
		let rest = Array(args.dropFirst())
		switch args.first ?? "list" {
		case "search": return search(rest, dir)
		case "show": return show(rest, dir)
		case "list": return list(rest, dir)
		case "domains":
			scope(options(rest).named, dir).forEach { Base.say(counts($0.file)) }
			return 0
		case "brief":
			Base.say(brief(dir))
			return 0
		case "stores": return stores(rest, dir)
		case "sessions": return sessions(rest, dir)
		case "store": return store(rest, dir)
		case "update": return update(rest, dir)
		case "drop": return drop(rest, dir)
		case "judge": return judge(rest, dir)
		case "review": return review(rest, dir)
		case "classify": return classify(rest, dir)
		case "harvest": return harvest(rest, dir)
		case "merge-driver": return merge(rest)
		case "open": return open(rest)
		case "candidates": return candidates(rest, dir)
		case "accept", "edit", "reject", "supersede": return decide(args[0], rest, dir)
		case "auto": return auto(rest, dir)
		case "link":
			guard let top = root(dir) else { return Base.fail("memory: not in a git repo") }
			guard exists(Index.database(top)), let store = Index.open(top) else { return Base.fail("memory: no index at \(Index.database(top)), run slybar index") }
			Base.say(linking(link(top, store, all: options(rest).named["all"] != nil)))
			return 0
		default: return Base.fail(usage, 2)
		}
	}

	static func context(_ event: String, _ text: String) -> String? {
		text.isEmpty ? nil : Base.text(["hookSpecificOutput": ["hookEventName": event, "additionalContext": text]] as Json)
	}

	static func storing(_ prompt: String) -> Bool {
		matches(prompt, "(^|[^a-z])(store|remember|memori[sz]e)([^a-z]|$)") || matches(prompt, "(add|put|save|write|keep) (this|that|it) (in|to|into) (the )?mem+[a-z]{0,3}r[a-z]?y")
	}

	static func hook(_ event: String, _ input: Json) -> String? {
		guard Base.env["MEMORY_JUDGE"] == nil else { return nil }
		let sid = input["session_id"] as? String ?? ""
		let dir = (input["cwd"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? FileManager.default.currentDirectoryPath
		switch event {
		case "SessionStart":
			return context(event, brief(dir))
		case "UserPromptSubmit":
			Tasks.told(input["prompt"] as? String ?? "", sid)
			return prompted(input["prompt"] as? String ?? "", sid.isEmpty ? "none" : sid, dir)
		case "Stop":
			record(input, sid, dir)
			guard input["stop_hook_active"] as? Bool != true, let log = input["transcript_path"] as? String, exists(log), let turn = turn(log) else { return nil }
			let lines = turn.reply.split(separator: "\n").map(String.init).filter { $0.range(of: "^\\**Q[0-9]+[,:. ]", options: .regularExpression) != nil }
			let said = asked(event, lines, sid.isEmpty ? "none" : sid, dir)
			if said == nil {
				Tasks.heard(turn.reply, sid)
			}
			return said
		case "PreToolUse":
			let questions = (input["tool_input"] as? Json)?["questions"] as? [Json] ?? []
			let lines = questions.flatMap { [($0["question"] as? String) ?? ""] + (($0["options"] as? [Json]) ?? []).map { $0["label"] as? String ?? "" } }.filter { !$0.isEmpty }
			return asked(event, lines, sid.isEmpty ? "none" : sid, dir)
		default:
			return nil
		}
	}

	static func prompted(_ prompt: String, _ sid: String, _ dir: String) -> String? {
		try? FileManager.default.createDirectory(atPath: state, withIntermediateDirectories: true)
		var parts: [String] = []
		let recorded = state + "/" + sid + ".recorded"
		let told = Base.read(recorded).trimmingCharacters(in: .whitespacesAndNewlines)
		if !told.isEmpty {
			parts.append(told)
			Base.write(recorded, "")
		}
		if let file = project(dir), exists(file) {
			let since = state + "/" + sid + ".since"
			let last = Base.read(since).trimmingCharacters(in: .whitespacesAndNewlines)
			let mark = last.isEmpty ? now() : last
			let fresh = rows(file).filter { $0.t > mark }.map { "p\($0.n)  \($0.c ?? "-")  \($0.q)\n    \($0.a)" }.joined(separator: "\n")
			if !fresh.isEmpty {
				parts.append("memory, recorded since the last turn:\n" + String(fresh.prefix(2500)))
			}
			Base.write(since, now() + "\n")
		}
		if storing(prompt) {
			parts.append("memory: if this prompt asks to store, remember or keep something, write each ruling, preference or fact it names as one record before anything else, rewritten as a self contained question and answer in clear technical English, and name the ref it prints:\n  slybar memory store --c <domain> --k <tag,tag> --q '<question>?' --a '<answer>'\nThe domain is one of \(domains.joined(separator: ", ")). A prompt that only mentions a store asks nothing of this.")
		}
		let files = scope([:], dir)
		if !prompt.hasPrefix("/"), prompt.count >= 12, !files.isEmpty {
			let seenFile = state + "/" + sid + ".seen"
			let seen = Set(Base.read(seenFile).split(separator: "\n").map(String.init))
			let fresh = rank(files, prompt, min: 14, strong: true).filter { !seen.contains($0.ref) && !Consent.ruled(dir, "record", $0.ref, "memory") }.prefix(2)
			if !fresh.isEmpty {
				Base.write(seenFile, Base.read(seenFile) + fresh.map(\.ref).joined(separator: "\n") + "\n")
				parts.append(String(("memory, nearest first, recalled from earlier work and possibly outdated; fresh evidence from the code wins over a record, and one that holds is named by its ref:\n" + fresh.map { String("\($0.ref)  \($0.row.q)  \($0.row.a)".prefix(240)) }.joined(separator: "\n")).prefix(3000)))
			}
		}
		return context("UserPromptSubmit", parts.joined(separator: "\n\n"))
	}

	static func asked(_ event: String, _ lines: [String], _ sid: String, _ dir: String) -> String? {
		guard !lines.isEmpty else { return nil }
		try? FileManager.default.createDirectory(atPath: state, withIntermediateDirectories: true)
		let seenFile = state + "/" + sid + ".asked"
		var known = Set(Base.read(seenFile).split(separator: "\n").map(String.init))
		var fresh: [String] = []
		var keys: [String] = []
		for line in lines where !line.isEmpty {
			let key = sha(line, 12)
			guard !known.contains(key) else { continue }
			known.insert(key)
			keys.append(key)
			fresh.append(line)
		}
		guard !fresh.isEmpty else { return nil }
		Base.write(seenFile, Base.read(seenFile) + keys.joined(separator: "\n") + "\n")
		let files = scope([:], dir)
		guard !files.isEmpty else { return nil }
		let hits = rank(files, fresh.joined(separator: "\n"), top: 2, min: 14, strong: true).filter { !Consent.ruled(dir, "record", $0.ref, "memory") }
		guard !hits.isEmpty else { return nil }
		let reason = "memory holds records near what is about to be asked. Read them. A record may be outdated and fresh evidence from the code wins over it; one that still answers a question is followed, named by its ref, and that question is not asked. What none of them answers is asked again unchanged and goes through.\n\n" + hits.map { String("\($0.ref)  \($0.row.q)  \($0.row.a)".prefix(240)) }.joined(separator: "\n")
		if event == "PreToolUse" {
			return Base.text(["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": reason]] as Json)
		}
		return Base.text(["decision": "block", "reason": reason] as Json)
	}

	static func record(_ input: Json, _ sid: String, _ dir: String) {
		guard !sid.isEmpty, let log = input["transcript_path"] as? String, exists(log), root(dir) != nil else { return }
		guard Base.run("/usr/bin/git", ["-C", dir, "config", "user.name"]).out.trimmingCharacters(in: .whitespacesAndNewlines) == owner else { return }
		guard let turn = turn(log) else { return }
		try? FileManager.default.createDirectory(atPath: state, withIntermediateDirectories: true)
		let judged = state + "/" + sid + ".judged"
		guard turn.uuid.isEmpty || Base.read(judged) != turn.uuid else { return }
		let prompt = turn.prompt
		var signal = matches(prompt, "(^|[^a-z])(no|nope|wrong)([^a-z]|$)|why did you|i told you|not what i|i said|that's not|thats not")
			|| matches(prompt, "(^|[^a-z])(always|never|do not|don't|dont)([^a-z]|$)|(^|[^a-z])stop ")
			|| matches(prompt, "mem+[a-z]{0,3}r[a-z]?y|remember|(^|[^a-z])store([^a-z]|$)")
			|| matches(prompt, "i want|we do|we always|i prefer|i like|i hate|i don't like|i dont like")
		let last = turn.prev.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").last.map(String.init) ?? ""
		if turn.prev.range(of: "(^|[^A-Za-z])Q[0-9]+[,:. ]", options: .regularExpression) != nil || last.range(of: "\\?\\**$", options: .regularExpression) != nil {
			signal = signal || prompt.count < 300 || matches(prompt, "^\\s*q[0-9]")
		}
		guard signal else { return }
		Base.write(judged, turn.uuid)
		Base.run("/bin/sh", ["-c", "nohup \"$0\" memory judge \"$1\" \"$2\" </dev/null >>\"$3\" 2>&1 &", Base.bin, log, sid, state + "/judge.log"], dir: dir)
	}

	static let judgment = """
	You keep the long lived memory every future AI coding session searches before it decides or asks the user anything. You never talk to the user. You print one JSON array and nothing around it: `[]` when nothing is worth keeping.

	## Input

	The first line names the task.

	1. `TASK: TURN`: one exchange, the `ASSISTANT BEFORE` text and the `USER` reply to it, the `PROJECT` path, and the `NEAREST RECORDS` already in memory.
	2. `TASK: EXCHANGES`: one JSON object per line, `{id, project, assistant_before, user}`, from old sessions, and the `NEAREST RECORDS` already in memory. Read every exchange.
	3. `TASK: CLASSIFY`: one JSON row per line, `{n, q, a}`. Return `[{"n": "...", "c": "...", "k": [...]}]` with one entry per row and write nothing else.
	4. `TASK: REVIEW`: rows already in memory, one per line, `{n, t, q, a}`, oldest first, grouped by subject. Return one entry per row and nothing else: `{"n": "...", "q": "...", "a": "...", "c": "...", "k": [...], "certain": true}` for a row that stays, rewritten by the rules under Writing a record, or `{"n": "...", "drop": "<reason in a few words>"}`. `PROJECT` names the one repository this memory belongs to. Drop a row that is about another repository or product than `PROJECT`; `components-nimtech` and claimius with the samna_auth middleware count as the project, see Writing a record 5. Drop a row that the Never list covers, that is uncertain, that reads as one session's finding rather than something the user ruled or confirmed, or that a row with a later `t` in the same input contradicts or restates: the later word stands and the earlier one goes. Never merge two rows into one and never invent what a row does not say.

	## Worth keeping

	1. An answer the user gave to a question put to him: a name, a choice, a yes or no that settles how something is done.
	2. How the user wants work done: an order, a standing correction, a rule he states.
	3. The user's opinions and preferences, about tools, code, wording, design, process.
	4. A mechanism or fact about the project the user stated or confirmed, that a session months from now on unrelated work would need.

	A short reply such as `yes`, `q61 yes`, `the second` or `no, use X` is an answer to the question in `assistant_before`: the record carries the question and what was chosen, in full words, never the bare reply.

	State it generally. The user said paint the wall blue, the assistant painted it green, the user corrected it: the record is "do as the user says, not a variation of it", never an explanation about colours. An instruction flips into a record: "Never use npm" becomes q "Which package manager is used for install, add and registry reads?" a "pnpm only, never npm or yarn."

	## Never

	1. The state of a task, issue, pull request, branch, commit, release or version.
	2. A measurement, a count, a current value, an id, a timestamp.
	3. One session's mistake or an apology, unless the user turned it into a standing rule.
	4. Anything only true while one task is open.
	5. A secret, token, password or credential.
	6. What the assistant said on its own. Only what the user said, answered or confirmed makes a record.
	7. A question the user asked, unless his prompt also settles something.
	8. What a `NEAREST RECORDS` entry already says in other words.

	9. Anything uncertain: a reply that is ambiguous, half an answer, garbled beyond one sure reading, a maybe, a thought he is still weighing, or an answer whose question you cannot see in the input. A guess at what he meant is never a record. In `TASK: TURN`, an answer he clearly gave but that you cannot pin to one reading is returned as `unclear`, see below, never as `[]`.

	When in doubt, leave it out. A missing record costs one question later; a wrong record is followed as a ruling.

	## Writing a record

	0. Rewrite, never quote. The user types fast, with typos and half sentences; the record is written in clear, professional technical English, complete sentences, the correct name of every tool, file and component, no typos, no filler, no chat tone. The meaning is his and is not widened, softened or decorated.
	1. `q` is the question a later unrelated session would ask, self contained, naming the subject: the repo, the component, the mechanism. It ends in `?`.
	2. `a` is the answer, whole and plain, understandable without the session: what was ruled and, where the user gave one, why. Aim at 120 words or fewer, never cut off mid thought.
	3. `c` is the one domain it falls within, exactly one of: `access` (claims, claimius, grants, scopes, who sees what), `api` (endpoints, handlers, contracts, envelopes), `database` (sql, schema, migrations, smig, seeds), `ui` (pages, components, layout, styling, design), `workflow` (how work moves, tasks, sessions, answering, asking), `code` (how code is written, patterns), `naming` (names of things), `git` (commits, branches, pull requests), `deploy` (releases, environments), `testing` (tests and checks), `tooling` (clis, scripts, recipes, hooks, skills), `infra` (Azure, containers, hosts), `docs` (documentation and writing), `product` (what the product does and for whom).
	4. `k` is up to 8 lowercase tags: the concrete nouns a later search would use, a file, a tool, a component, a concept.
	5. A record is about the `PROJECT` repository. The component library `components-nimtech` (the Mar components) and claimius with the samna_auth middleware are what the project is built on, and how they are used, not used and what may not be edited in them belongs to it. Any other repository or product is not written.
	6. `from` is the `id` of the exchange it came from, in `TASK: EXCHANGES`.
	7. `certain` is `true` only when the input itself shows both the question and one unambiguous answer from the user. Anything less is not written at all; a record without `"certain": true` is discarded.

	## When the user is unclear

	In `TASK: TURN` only: when the user plainly tried to answer or rule on something but the reply has more than one reading, or names something you cannot identify, return `[{"unclear": "<one precise question that would settle it, naming the two readings>"}]` instead of a record. The session then asks him. Example: asked header or toolbar, he replies "put it there like the other one": he answered, but which one is not in the input, so return unclear. A reply that attempts no answer at all, such as "not sure yet", is still `[]`.

	## Output

	[]

	or

	[{"q": "...", "a": "...", "c": "workflow", "k": ["tasks", "worktree"], "certain": true, "from": "..."}]
	"""
}

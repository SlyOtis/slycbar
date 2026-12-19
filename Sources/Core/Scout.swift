import Foundation
import Kit
import Store

public enum Scout {
	static let usage = "usage: slyed scout [--json] [--limit n] [--sort week]|fetch [--force]|reddit login|status|logout|search <terms|/regexp/> [--source s] [--mark m] [--top n] [--json]|show <id|key>|keep <id|key>...|mark <id|key>... seen|look|analysed|dropped|none|analyse <id|key>|add <url|owner/name>...|sources|source add <reddit|github|trending> <name> [--query q]|source drop <id>; trending takes daily, weekly or monthly as its name and a language as --query; json in a pipe"
	static let evaluateUsage = "usage: slyed evaluate|evaluate answer <n> <text...> [--session id]|evaluate list [--all] [--json]|evaluate search [--top n] [--json]|evaluate method [--json]|evaluate bench <name> --ran <text> --verdict <word> [--num key=value,key=value]|evaluate runs [<name>] [--all] [--json]|evaluate skills [<path>...] [--json]|evaluate adversarial [--json]|evaluate audio <folder> [--json]|evaluate d2 <file.d2>... [--json]|evaluate verify [<ref|rule>...] [--sync] [--json]"
	static let questions = ["What did not work for you?", "Where did you stop?", "What was in the way?", "What tools are you missing?", "What should be restructured or optimized?"]
	static let marks = ["seen", "look", "analysed", "dropped"]
	static let folder = Base.cache + "/scout"
	static let agent = "macos:slybar-scout:1.0"
	static let weight = (title: 3.0, tags: 2.0, body: 1.0, pattern: 3.0)
	static let scale = 10.0
	static let reach = 24
	static let shown = 20
	static let recent = 7.0
	static let span = 30.0
	static let answers = 100
	private static var readmes = 0

	static func store() -> Store? {
		Index.open()
	}

	static func day(_ back: Double = 0) -> String {
		String(ISO8601DateFormatter().string(from: Date(timeIntervalSinceNow: -back * Improve.day)).prefix(10))
	}

	static func due() -> Bool {
		guard let store = store() else { return false }
		let last = store.rows("SELECT at FROM scout_runs ORDER BY id DESC LIMIT 1").first.flatMap { ISO8601DateFormatter().date(from: $0.text(0))?.timeIntervalSince1970 } ?? 0
		return Base.now - max(last, State.feed("scout.started").at) >= Improve.day
	}

	static func repos(_ text: String) -> [String] {
		var found: [String] = []
		for match in text.matches(of: #/github\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)/#) {
			let owner = String(match.1)
			let name = String(match.2).replacingOccurrences(of: ".git", with: "").trimmingCharacters(in: CharacterSet(charactersIn: ".-_"))
			let full = owner + "/" + name
			guard !name.isEmpty, !["orgs", "topics", "settings", "features", "marketplace", "sponsors", "apps", "login", "about"].contains(owner.lowercased()), !found.contains(full) else { continue }
			found.append(full)
		}
		return found
	}

	static func keep(_ store: Store, _ item: Json) -> String {
		let key = item["key"] as? String ?? ""
		let score = item["score"] as? Int ?? 0
		let held = store.rows("SELECT id, hash, image FROM scout_items WHERE key = ?", [key]).first
		let carried = item["image"] as? String ?? ""
		let image = carried.isEmpty ? held?.text(2) ?? "" : carried
		let readme = item["readme"] as? String ?? ""
		let hash = Memory.sha([item["title"] as? String ?? "", item["description"] as? String ?? "", item["topics"] as? String ?? "", image].joined(separator: "\n") + "\n\(score)", 16)
		let now = Tasks.stamp()
		guard let held else {
			let made = store.rows("INSERT INTO scout_items (key, source, kind, title, url, link, image, score, description, language, topics, readme, hash, mark, note, first_seen, last_seen) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '', '', ?, ?) RETURNING id",
				[key, item["source"] as? String ?? "", item["kind"] as? String ?? "", item["title"] as? String ?? "", item["url"] as? String ?? "", item["link"] as? String ?? "", image, score, item["description"] as? String ?? "", item["language"] as? String ?? "", item["topics"] as? String ?? "", readme, hash, item["first_seen"] as? String ?? now, now]).first?.int(0) ?? 0
			store.exec("INSERT INTO scout_scores (item_id, day, score) VALUES (?, ?, ?) ON CONFLICT (item_id, day) DO UPDATE SET score = excluded.score", [made, day(), score])
			return "fresh"
		}
		guard held.text(1) != hash else {
			store.exec("UPDATE scout_items SET readme = CASE WHEN ? = '' THEN readme ELSE ? END, last_seen = ? WHERE id = ?", [readme, readme, now, held.int(0)])
			return "same"
		}
		store.exec("UPDATE scout_items SET title = ?, image = ?, score = ?, description = ?, language = ?, topics = ?, readme = CASE WHEN ? = '' THEN readme ELSE ? END, hash = ?, last_seen = ? WHERE id = ?",
			[item["title"] as? String ?? "", image, score, item["description"] as? String ?? "", item["language"] as? String ?? "", item["topics"] as? String ?? "", readme, readme, hash, now, held.int(0)])
		store.exec("INSERT INTO scout_scores (item_id, day, score) VALUES (?, ?, ?) ON CONFLICT (item_id, day) DO UPDATE SET score = excluded.score", [held.int(0), day(), score])
		return "changed"
	}

	static let keychain = "slycbar-scout-reddit"

	static func token() -> String? {
		if let held = Accounts.secret(keychain, "token")?.split(separator: " ", maxSplits: 1), held.count == 2, let until = Double(held[0]), until > Base.now + 60 {
			return String(held[1])
		}
		guard let id = Accounts.secret(keychain, "client_id"), let secret = Accounts.secret(keychain, "client_secret"), !id.isEmpty, !secret.isEmpty else { return nil }
		let user = Accounts.secret(keychain, "username") ?? ""
		let password = Accounts.secret(keychain, "password") ?? ""
		func quoted(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
		func form(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? text }
		let grant = user.isEmpty || password.isEmpty ? "grant_type=client_credentials" : "grant_type=password&username=" + form(user) + "&password=" + form(password)
		let ran = Base.run("/usr/bin/curl", ["-sf", "--max-time", "30", "-A", agent, "-K", "-", "https://www.reddit.com/api/v1/access_token"], input: "user = " + quoted(id + ":" + secret) + "\ndata = " + quoted(grant) + "\n")
		guard ran.code == 0, let body = Base.parse(ran.out), let access = body["access_token"] as? String, !access.isEmpty else {
			FileHandle.standardError.write(Data("scout: reddit refused the token for the stored app\n".utf8))
			return nil
		}
		let lasts = (body["expires_in"] as? NSNumber)?.doubleValue ?? 3600
		Accounts.keep(keychain, "token", "\(Int(Base.now + lasts)) " + access)
		return access
	}

	static func reddit(_ words: [String]) -> Int32 {
		switch words.first ?? "status" {
		case "login":
			func ask(_ label: String, hidden: Bool) -> String {
				if isatty(0) == 0 { return readLine()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
				if hidden { return getpass(label + ": ").map { String(cString: $0) } ?? "" }
				FileHandle.standardError.write(Data((label + ": ").utf8))
				return readLine()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
			}
			let id = ask("client id of the reddit script app", hidden: false)
			let secret = ask("client secret", hidden: true)
			let user = ask("reddit username, empty for app only access", hidden: false)
			let password = user.isEmpty ? "" : ask("reddit password", hidden: true)
			guard !id.isEmpty, !secret.isEmpty else { return Base.fail("scout: a client id and a client secret are needed, nothing stored", 2) }
			for (account, value) in [("client_id", id), ("client_secret", secret), ("username", user), ("password", password)] {
				if value.isEmpty {
					Base.run("/usr/bin/security", ["delete-generic-password", "-s", keychain, "-a", account])
				} else {
					Accounts.keep(keychain, account, value)
				}
			}
			Base.run("/usr/bin/security", ["delete-generic-password", "-s", keychain, "-a", "token"])
			Base.say(token() == nil ? "scout: the reddit app is stored and reddit refused a token for it" : "scout: the reddit app is stored and a token was granted")
			return 0
		case "logout":
			for account in ["client_id", "client_secret", "username", "password", "token"] {
				Base.run("/usr/bin/security", ["delete-generic-password", "-s", keychain, "-a", account])
			}
			Base.say("scout: the reddit app is removed from the keychain")
			return 0
		case "status":
			let stored = !(Accounts.secret(keychain, "client_id") ?? "").isEmpty
			let user = !(Accounts.secret(keychain, "username") ?? "").isEmpty
			Base.say(stored ? "scout: the reddit app is stored, " + (user ? "password grant" : "app only grant") : "scout: the reddit sources require a reddit account; slyed scout reddit login stores its app and login")
			return 0
		default:
			return Base.fail("usage: slyed scout reddit login|status|logout", 2)
		}
	}

	static func gh(_ args: [String]) -> Any? {
		let ran = Base.run("gh", ["api"] + args)
		return ran.code == 0 ? try? JSONSerialization.jsonObject(with: Data(ran.out.utf8)) : nil
	}

	static func repo(_ store: Store, _ json: Json, _ source: String, _ force: Bool, _ previous: [String: Json]) -> Json {
		let full = json["full_name"] as? String ?? ""
		let key = "github:" + full.lowercased()
		let held = store.rows("SELECT readme, last_seen FROM scout_items WHERE key = ?", [key]).first
		let before = previous[key]
		let pushed = json["pushed_at"] as? String ?? ""
		let moved = force || pushed > held?.text(1) ?? before?["last_seen"] as? String ?? ""
		var readme = held?.text(0) ?? before?["readme"] as? String ?? ""
		if readme.isEmpty || moved, readmes < 80 {
			readmes += 1
			let ran = Base.run("gh", ["api", "repos/" + full + "/readme", "-H", "Accept: application/vnd.github.raw"])
			readme = ran.code == 0 ? String(ran.out.prefix(1500)) : readme
		}
		let version = (force ? Tasks.stamp() : pushed).filter(\.isNumber)
		let stars = json["stargazers_count"] as? Int ?? 0
		let created = json["created_at"] as? String ?? ""
		let young = ISO8601DateFormatter().date(from: created).map { Date().timeIntervalSince($0) < recent * Improve.day } ?? false
		return ["key": key, "source": source, "kind": "repo", "title": full, "url": json["html_url"] as? String ?? "https://github.com/" + full, "link": "", "image": "https://opengraph.githubassets.com/" + version + "/" + full,
			"score": stars, "description": json["description"] as? String ?? "", "language": json["language"] as? String ?? "", "topics": (json["topics"] as? [String] ?? []).joined(separator: ","), "readme": readme, "first_seen": created.isEmpty ? Tasks.stamp() : created, "week": young ? stars : 0]
	}

	static func feed(_ store: Store) -> [Json] {
		guard let body = store.rows("SELECT body FROM feeds WHERE name = 'scout'").first?.text(0) else { return [] }
		return (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [Json] ?? []
	}

	static func fetch(_ force: Bool) -> Int32 {
		guard let store = store() else { return Base.fail("scout: no store at \(Index.database)") }
		guard force || due() else {
			Base.say("scout: fetched within the last day, slyed scout fetch --force runs it again")
			return 0
		}
		State.put("scout.started", "")
		let started = Date()
		var counts: [String: Int] = [:]
		var failed: [String] = []
		var lost: Set<String> = []
		var linked: [String: String] = [:]
		var gathered: [String: Json] = [:]
		let now = Tasks.stamp()
		let before = feed(store)
		let previous = Dictionary(before.compactMap { item in (item["key"] as? String).map { ($0, item) } }, uniquingKeysWith: { first, _ in first })
		func gather(_ item: Json) {
			let key = item["key"] as? String ?? ""
			guard var held = gathered[key] else {
				var fresh = item
				fresh["last_seen"] = now
				gathered[key] = fresh
				return
			}
			held["week"] = max(held["week"] as? Int ?? 0, item["week"] as? Int ?? 0)
			held["score"] = max(held["score"] as? Int ?? 0, item["score"] as? Int ?? 0)
			gathered[key] = held
		}
		let bearer = token()
		if bearer == nil {
			Base.say("scout: the reddit sources require a reddit account and are skipped; slyed scout reddit login stores its app and login")
		}
		for source in store.rows("SELECT kind, name, query FROM scout_sources WHERE active ORDER BY id") {
			let name = source.text(1)
			if source.text(0) == "reddit" {
				guard let bearer else {
					lost.insert("r/" + name)
					continue
				}
				let ran = Base.run("/usr/bin/curl", ["-sfL", "--max-time", "30", "-A", agent, "-K", "-", "https://oauth.reddit.com/r/" + name + "/top?t=week&limit=50&raw_json=1"], input: "header = \"Authorization: bearer \(bearer)\"\n")
				guard ran.code == 0, let body = Base.parse(ran.out), let children = (body["data"] as? Json)?["children"] as? [Json] else {
					failed.append("r/" + name)
					lost.insert("r/" + name)
					continue
				}
				for child in children {
					guard let post = child["data"] as? Json, let id = post["id"] as? String else { continue }
					let preview = ((((post["preview"] as? Json)?["images"] as? [Json])?.first?["source"] as? Json)?["url"] as? String ?? "").replacingOccurrences(of: "&amp;", with: "&")
					let thumb = post["thumbnail"] as? String ?? ""
					let url = post["url"] as? String ?? ""
					let direct = url.range(of: #"\.(jpe?g|png|gif|webp)(\?.*)?$"#, options: [.regularExpression, .caseInsensitive]) == nil ? "" : url
					let text = url + "\n" + (post["selftext"] as? String ?? "")
					for full in repos(text) where linked[full] == nil { linked[full] = "r/" + name }
					let posted = (post["created_utc"] as? NSNumber).map { ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: $0.doubleValue)) } ?? Tasks.stamp()
					gather(["key": "reddit:" + id, "source": "r/" + name, "kind": "post", "title": post["title"] as? String ?? "", "url": url, "link": "https://www.reddit.com" + (post["permalink"] as? String ?? ""),
						"image": !preview.isEmpty ? preview : !direct.isEmpty ? direct : thumb.hasPrefix("http") ? thumb : "", "score": post["score"] as? Int ?? 0, "description": String((post["selftext"] as? String ?? "").prefix(600)), "language": "", "topics": post["link_flair_text"] as? String ?? "", "readme": "", "first_seen": posted, "week": post["score"] as? Int ?? 0])
				}
				continue
			}
			if source.text(0) == "trending" {
				let language = source.text(2).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
				let ran = Base.run("/usr/bin/curl", ["-sfL", "--max-time", "30", "-A", agent, "https://github.com/trending" + (language.isEmpty ? "" : "/" + language) + "?since=" + name])
				var page: [(full: String, gained: Int)] = []
				if ran.code == 0 {
					for block in ran.out.components(separatedBy: "<article").dropFirst() {
						guard let found = block.firstMatch(of: #/<h2 class="h3 lh-condensed">[\s\S]*?href="/([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)"/#) else { continue }
						let figure = block.firstMatch(of: #/([\d,]+)\s+stars\s+(today|this week|this month)/#)
						page.append((String(found.1), figure.map { $0.2 == "this month" ? 0 : Int($0.1.replacingOccurrences(of: ",", with: "")) ?? 0 } ?? 0))
					}
				}
				guard !page.isEmpty else {
					failed.append("trending " + name)
					lost.insert("trending " + name)
					continue
				}
				for (full, gained) in page {
					guard let json = gh(["repos/" + full]) as? Json else { continue }
					var item = repo(store, json, "trending " + name, force, previous)
					item["week"] = max(item["week"] as? Int ?? 0, gained)
					gather(item)
				}
				continue
			}
			for window in ["created:>=" + day(30), "pushed:>=" + day(7)] {
				guard let found = gh(["-X", "GET", "search/repositories", "-f", "q=" + source.text(2) + " " + window, "-f", "sort=stars", "-f", "order=desc", "-f", "per_page=30"]) as? Json, let items = found["items"] as? [Json] else {
					failed.append("github " + name)
					lost.insert("github " + name)
					continue
				}
				for json in items { gather(repo(store, json, "github " + name, force, previous)) }
			}
		}
		for (full, from) in linked.sorted(by: { $0.key < $1.key }).prefix(60) {
			guard let json = gh(["repos/" + full]) as? Json else { continue }
			gather(repo(store, json, from + " link", force, previous))
		}
		for key in gathered.keys.sorted() {
			guard let item = gathered[key] else { continue }
			if store.rows("SELECT 1 FROM scout_items WHERE key = ?", [key]).first != nil {
				counts[keep(store, item), default: 0] += 1
			} else if let held = previous[key] {
				counts[held["score"] as? Int == item["score"] as? Int ? "same" : "changed", default: 0] += 1
			} else {
				counts["fresh", default: 0] += 1
			}
		}
		for item in before where gathered[item["key"] as? String ?? ""] == nil {
			let from = item["source"] as? String ?? ""
			if lost.contains(from) || from.hasSuffix(" link") && lost.contains(String(from.dropLast(5))) {
				gathered[item["key"] as? String ?? ""] = item
			}
		}
		if !gathered.isEmpty {
			let body = Base.text(gathered.values.sorted { ($0["week"] as? Int ?? 0, $0["score"] as? Int ?? 0, $0["key"] as? String ?? "") > ($1["week"] as? Int ?? 0, $1["score"] as? Int ?? 0, $1["key"] as? String ?? "") })
			store.exec("INSERT INTO feeds (name, body, at) VALUES ('scout', ?, ?) ON CONFLICT (name) DO UPDATE SET body = excluded.body, at = excluded.at", [body, now])
		}
		let seconds = Date().timeIntervalSince(started)
		store.exec("INSERT INTO scout_runs (at, seconds, fresh, changed, same, failed) VALUES (?, ?, ?, ?, ?, ?)", [Tasks.stamp(), seconds, counts["fresh"] ?? 0, counts["changed"] ?? 0, counts["same"] ?? 0, failed.joined(separator: ", ")])
		Base.say("scout: \(counts["fresh"] ?? 0) new, \(counts["changed"] ?? 0) changed, \(counts["same"] ?? 0) unchanged in \(String(format: "%.0f", seconds))s" + (failed.isEmpty ? "" : ", failed: " + failed.joined(separator: ", ")))
		return failed.isEmpty ? 0 : 1
	}

	static let fields = "i.id, i.source, i.kind, i.title, i.url, i.link, i.image, i.score, i.description, i.language, i.topics, i.readme, i.mark, i.note, i.first_seen, i.last_seen, i.key"

	static func entries(_ store: Store) -> [Json] {
		let gained = gains(store)
		let history = histories(store)
		var held: [String: Json] = [:]
		var dropped: Set<String> = []
		for row in store.rows("SELECT \(fields) FROM scout_items i") {
			guard row.text(12) != "dropped" else {
				dropped.insert(row.text(16))
				continue
			}
			let scores = history[row.int(0)] ?? []
			let days = max(1.0, (ISO8601DateFormatter().date(from: row.text(15))?.timeIntervalSince(ISO8601DateFormatter().date(from: row.text(14)) ?? Date()) ?? 0) / Improve.day)
			held[row.text(16)] = ["id": row.int(0), "key": row.text(16), "source": row.text(1), "kind": row.text(2), "title": row.text(3), "url": row.text(4), "link": row.text(5), "image": row.text(6), "score": row.int(7), "description": row.text(8), "language": row.text(9),
				"topics": row.text(10).split(separator: ",").map(String.init), "readme": row.text(11), "mark": row.text(12), "note": row.text(13), "first_seen": row.text(14), "last_seen": row.text(15), "history": scores, "week": gained[row.int(0)] ?? 0, "growth": Double((scores.last ?? 0) - (scores.first ?? 0)) / days] as Json
		}
		var out: [Json] = []
		for fetched in feed(store) {
			let key = fetched["key"] as? String ?? ""
			let week = fetched["week"] as? Int ?? 0
			guard !dropped.contains(key) else { continue }
			guard var own = held.removeValue(forKey: key) else {
				var one = fetched
				one["topics"] = (fetched["topics"] as? String ?? "").split(separator: ",").map(String.init)
				one["mark"] = ""
				one["note"] = ""
				one["history"] = [Int]()
				one["growth"] = Double(week) / recent
				out.append(one)
				continue
			}
			own["week"] = max(own["week"] as? Int ?? 0, week)
			own["growth"] = max(own["growth"] as? Double ?? 0, Double(week) / recent)
			out.append(own)
		}
		return (out + held.values).filter(kept).sorted { ($0["week"] as? Int ?? 0, $0["score"] as? Int ?? 0, $0["key"] as? String ?? "") > ($1["week"] as? Int ?? 0, $1["score"] as? Int ?? 0, $1["key"] as? String ?? "") }
	}

	public static func found(_ store: Store, _ offset: Int, _ limit: Int) -> [[String: Any]] {
		entries(store).dropFirst(offset).prefix(limit).map { item in
			var one = item
			one["readme"] = nil
			return one
		}
	}

	static func adopt(_ store: Store, _ word: String, _ create: Bool = true) -> Int? {
		if let held = store.rows("SELECT id FROM scout_items WHERE key = ? OR CAST(id AS TEXT) = ?", [word, word]).first {
			return held.int(0)
		}
		guard create, let item = feed(store).first(where: { $0["key"] as? String == word }) else { return nil }
		keep(store, item)
		guard let id = store.rows("SELECT id FROM scout_items WHERE key = ?", [word]).first?.int(0) else { return nil }
		let week = item["week"] as? Int ?? 0
		if week > 0 {
			store.exec("INSERT INTO scout_scores (item_id, day, score) VALUES (?, ?, ?) ON CONFLICT DO NOTHING", [id, day(recent), max((item["score"] as? Int ?? 0) - week, 0)])
		}
		return id
	}

	static func gains(_ store: Store) -> [Int: Int] {
		var before: [Int: Int] = [:]
		for row in store.rows("SELECT s.item_id, s.score FROM scout_scores s WHERE s.day = (SELECT max(t.day) FROM scout_scores t WHERE t.item_id = s.item_id AND t.day <= ?)", [day(recent)]) {
			before[row.int(0)] = row.int(1)
		}
		for row in store.rows("SELECT s.item_id, s.score FROM scout_scores s WHERE s.day = (SELECT min(t.day) FROM scout_scores t WHERE t.item_id = s.item_id)") where before[row.int(0)] == nil {
			before[row.int(0)] = row.int(1)
		}
		var out: [Int: Int] = [:]
		for row in store.rows("SELECT id, score FROM scout_items") {
			out[row.int(0)] = before[row.int(0)].map { row.int(1) - $0 }
		}
		return out
	}

	static func histories(_ store: Store) -> [Int: [Int]] {
		var out: [Int: [Int]] = [:]
		for row in store.rows("SELECT item_id, score FROM scout_scores ORDER BY item_id, day") {
			out[row.int(0), default: []].append(row.int(1))
		}
		return out
	}

	static func kept(_ item: Json) -> Bool {
		let here = FileManager.default.currentDirectoryPath
		return !Consent.ruled(here, "item", item["key"] as? String ?? "", "scout") && !Consent.ruled(here, "source", item["source"] as? String ?? "", "scout")
	}

	static func rank(_ store: Store, _ words: String, source: String = "", mark: String = "", top: Int = 20) -> [(item: Json, score: Double)] {
		let patterns = words.split(separator: " ").map(String.init).filter { $0.hasPrefix("/") && $0.hasSuffix("/") && $0.count > 2 }.compactMap { try? NSRegularExpression(pattern: String($0.dropFirst().dropLast()), options: .caseInsensitive) }
		let terms = Memory.terms(words, reach)
		guard !terms.isEmpty || !patterns.isEmpty else { return [] }
		let pool = entries(store).filter { item in
			let from = item["source"] as? String ?? ""
			return (source.isEmpty || from == source || from.hasPrefix(source + " ")) && (mark.isEmpty || item["mark"] as? String == mark)
		}
		let total = Double(pool.count)
		let hay = pool.map { item in (title: (item["title"] as? String ?? "").lowercased(), tags: ((item["topics"] as? [String] ?? []).joined(separator: ",") + " " + (item["language"] as? String ?? "")).lowercased(), body: ((item["description"] as? String ?? "") + " " + (item["readme"] as? String ?? "") + " " + (item["note"] as? String ?? "")).lowercased()) }
		let df = terms.map { term in hay.filter { $0.title.contains(term) || $0.tags.contains(term) || $0.body.contains(term) }.count }
		var scored: [(item: Json, score: Double)] = []
		for (at, item) in pool.enumerated() {
			var score = 0.0
			for (n, term) in terms.enumerated() where df[n] > 0 {
				let h = (hay[at].title.contains(term) ? weight.title : 0) + (hay[at].tags.contains(term) ? weight.tags : 0) + (hay[at].body.contains(term) ? weight.body : 0)
				score += h * log((total + 1) / Double(df[n]))
			}
			for pattern in patterns {
				let text = hay[at].title + " " + hay[at].tags + " " + hay[at].body
				if pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil { score += weight.pattern }
			}
			if score > 0 { scored.append((item, (score * 10).rounded() / 10 + log10(Double(max(item["score"] as? Int ?? 0, 1))) / scale + log10(Double(max(item["week"] as? Int ?? 0, 0) + 1)) / scale)) }
		}
		return Array(scored.sorted { $0.score > $1.score }.prefix(top))
	}

	static func say(_ hits: [(item: Json, score: Double?)], _ piped: Bool) {
		for hit in hits {
			var item = hit.item
			item["readme"] = nil
			let week = item["week"] as? Int ?? 0
			if piped {
				if let score = hit.score { item["rank"] = score }
				Base.say(Base.text(item))
			} else {
				Base.say("\(item["id"].map { "\($0)" } ?? item["key"] as? String ?? "")  \(hit.score.map { String(format: "[%.1f] ", $0) } ?? "")\(item["source"] as? String ?? "")  \(item["score"] as? Int ?? 0)" + (week == 0 ? "" : String(format: "  %+d week", week)) + "  \(item["title"] as? String ?? "")" + ((item["mark"] as? String ?? "").isEmpty ? "" : "  " + (item["mark"] as? String ?? "")) + "\n    \(item["url"] as? String ?? "")" + ((item["description"] as? String ?? "").isEmpty ? "" : "\n    " + String((item["description"] as? String ?? "").prefix(160)).replacingOccurrences(of: "\n", with: " ")))
			}
		}
	}

	static func heard(_ store: Store, _ project: Int) -> String {
		store.rows("SELECT answer FROM evaluations WHERE project_id = ? AND at >= ? ORDER BY at DESC LIMIT ?", [project, day(span), answers]).map { $0.text(0) }.joined(separator: " ")
	}

	static func terms(_ root: String) -> String {
		guard let index = Index.open(), let project = Index.project(index, root) else { return "" }
		let dependencies = index.rows("SELECT d.name FROM dependencies d JOIN files g ON g.id = d.file_id WHERE g.project_id = ? GROUP BY d.name ORDER BY count(*) DESC LIMIT 30", [project]).map { $0.text(0) }
		let symbols = index.rows("SELECT s.name FROM symbols s JOIN symbol_uses u ON u.symbol_id = s.id WHERE u.project_id = ? AND s.kind IN ('function', 'type', 'component') ORDER BY u.refs DESC LIMIT 30", [project]).map { $0.text(0) }
		let open = index.rows("SELECT title FROM tasks WHERE project_id = ? AND status != 'done' LIMIT 40", [project]).map { $0.text(0) }
		return (dependencies + symbols + open).joined(separator: " ") + " " + heard(index, project)
	}

	static func worth(_ root: String, _ findings: [String]) -> [(full: String, url: String, why: String)] {
		guard Consent.allows(root, "scout"), let store = store() else { return [] }
		let words = findings.joined(separator: " ") + " " + terms(root)
		let matched = Set(Memory.terms(words, 24))
		return rank(store, words, top: 40).filter { $0.item["kind"] as? String == "repo" && !["analysed", "dropped", "seen"].contains($0.item["mark"] as? String ?? "") }.prefix(5).map { hit in
			let title = hit.item["title"] as? String ?? ""
			let description = hit.item["description"] as? String ?? ""
			let language = hit.item["language"] as? String ?? ""
			let hay = (title + " " + description + " " + (hit.item["topics"] as? [String] ?? []).joined(separator: ",") + " " + (hit.item["readme"] as? String ?? "")).lowercased()
			let why = matched.filter { hay.contains($0) }.sorted().prefix(6).joined(separator: ", ")
			return (title, hit.item["url"] as? String ?? "", "\(hit.item["score"] as? Int ?? 0) stars, \(language.isEmpty ? "" : language + ", ")matches " + why + (description.isEmpty ? "" : ": " + String(description.prefix(140))))
		}
	}

	static func analyse(_ store: Store, _ id: Int) -> Int32 {
		guard let row = store.rows("SELECT \(fields) FROM scout_items i WHERE i.id = ?", [id]).first else { return Base.fail("scout: no item \(id)") }
		let full = row.text(2) == "repo" ? row.text(3) : repos(row.text(4)).first ?? ""
		guard !full.isEmpty else { return Base.fail("scout: item \(id) is no github repo") }
		let dir = folder + "/" + full.replacingOccurrences(of: "/", with: "-")
		try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		if !FileManager.default.fileExists(atPath: dir + "/.git") {
			guard Base.run("/usr/bin/git", ["clone", "--depth", "1", "--quiet", "https://github.com/" + full + ".git", dir]).code == 0 else { return Base.fail("scout: git clone of \(full) failed") }
		}
		let files = Base.run("/usr/bin/git", ["-C", dir, "ls-files"]).out.split(separator: "\n").prefix(300).joined(separator: "\n")
		let readme = ["README.md", "readme.md", "README"].lazy.map { Base.read(dir + "/" + $0) }.first { !$0.isEmpty } ?? row.text(11)
		let skills = ((try? FileManager.default.contentsOfDirectory(atPath: Base.here + "/skills")) ?? []).sorted().joined(separator: ", ")
		let input = "REPO: \(full)\nDESCRIPTION: \(row.text(8))\n\nFILES:\n\(files)\n\nREADME:\n\(String(readme.prefix(8000)))\n\nSLYCBAR TODAY:\nskills: \(skills)\ncli: \(Core.usages[.slycbar] ?? "")\n\(Core.usages[.slyed] ?? "")\ntasks: \(Tasks.usage)\nmemory: \(Memory.usage)\nchangelog: \(Changelog.usage)\ndesign: \(Design.usage)\n"
		guard let note = Memory.ask(input, reading)?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else { return Base.fail("scout: claude -p did not write the note") }
		store.exec("UPDATE scout_items SET note = ?, mark = 'analysed' WHERE id = ?", [note, id])
		Base.say("scout: \(full) analysed, clone at \(dir)\n\n" + note)
		return 0
	}

	static let reading = """
	You read one open source repository for the owner of slycbar, a macOS Claude Code toolkit: the slyed cli, the Slyed editor, its tasks, memory, review, index, changelog, designer and improve passes. You never talk to the user and change no file. Write a short findings note in plain technical English, at most 220 words, in four parts, each a heading line and numbered lines under it:

	What it is: what the repo does and how, in two or three lines.
	Already in slycbar: what of it slycbar already has, naming the slycbar command or part.
	Worth taking: the ideas or mechanisms slycbar lacks and would gain from, each with where it would land in slycbar.
	Not for us: what does not fit, and why.

	Name only what the input shows. No marketing words, no guesses.
	"""

	static func run(_ args: [String]) -> Int32 {
		guard let store = store() else { return Base.fail("scout: no store at \(Index.database)") }
		let rest = Array(args.dropFirst())
		let (named, words) = Memory.options(rest)
		let piped = named["json"] != nil || isatty(1) == 0
		switch args.first ?? "" {
		case "fetch": return fetch(rest.contains("--force"))
		case "reddit": return reddit(words)
		case "search":
			let hits = rank(store, words.joined(separator: " "), source: named["source"] ?? "", mark: named["mark"] ?? "", top: Int(named["top"] ?? "") ?? 20)
			say(hits.map { (item: $0.item, score: Optional($0.score)) }, piped)
			return 0
		case "show":
			guard let word = words.first, let item = entries(store).first(where: { $0["key"] as? String == word || ($0["id"] as? Int).map(String.init) == word }) else { return Base.fail(usage, 2) }
			Base.say(piped ? Base.text(item) : "\(item["title"] as? String ?? "")\n\(item["url"] as? String ?? "")\n\(item["source"] as? String ?? "")  \(item["score"] as? Int ?? 0)  \(item["language"] as? String ?? "")  \((item["topics"] as? [String] ?? []).joined(separator: ","))\n\n\(item["description"] as? String ?? "")\n\n\((item["note"] as? String ?? "").isEmpty ? item["readme"] as? String ?? "" : item["note"] as? String ?? "")")
			return 0
		case "keep":
			let ids = words.compactMap { adopt(store, $0) }
			guard !ids.isEmpty else { return Base.fail(usage, 2) }
			Base.say("scout: \(ids.count) kept")
			return 0
		case "mark":
			guard let mark = words.last, marks.contains(mark) || mark == "none", words.count > 1 else { return Base.fail(usage, 2) }
			let ids = words.dropLast().compactMap { adopt(store, $0, mark != "none") }
			guard !ids.isEmpty else { return Base.fail(usage, 2) }
			ids.forEach { store.exec("UPDATE scout_items SET mark = ? WHERE id = ?", [mark == "none" ? "" : mark, $0]) }
			Base.say("scout: \(ids.count) marked \(mark)")
			return 0
		case "analyse":
			guard let word = words.first, let id = adopt(store, word) else { return Base.fail(usage, 2) }
			return analyse(store, id)
		case "add":
			let wanted: [String] = words.flatMap { (word: String) -> [String] in word.contains("github.com/") ? repos(word) : [word.trimmingCharacters(in: CharacterSet(charactersIn: "/"))] }.filter { $0.split(separator: "/").count == 2 }
			guard !wanted.isEmpty else { return Base.fail(usage, 2) }
			var missed = 0
			for full in wanted {
				guard let json = gh(["repos/" + full]) as? Json else {
					Base.say("scout: github has no repo \(full)")
					missed += 1
					continue
				}
				let item = repo(store, json, "added", false, [:])
				let state = keep(store, item)
				let id = store.rows("SELECT id FROM scout_items WHERE key = ?", [item["key"] as? String ?? ""]).first?.int(0) ?? 0
				store.exec("UPDATE scout_items SET mark = 'look' WHERE id = ? AND mark = ''", [id])
				Base.say("\(id)  \(state)  \(item["score"] as? Int ?? 0)  \(full)  \(String((item["description"] as? String ?? "").prefix(120)))")
			}
			return missed == 0 ? 0 : 1
		case "sources":
			for row in store.rows("SELECT id, kind, name, query, active FROM scout_sources ORDER BY id") {
				Base.say(piped ? Base.text(["id": row.int(0), "kind": row.text(1), "name": row.text(2), "query": row.text(3), "active": row.int(4) == 1] as Json) : "\(row.int(0))  \(row.text(1))  \(row.text(2))  \(row.text(3))\(row.int(4) == 1 ? "" : "  off")")
			}
			return 0
		case "source":
			if words.first == "add", words.count >= 3, ["reddit", "github", "trending"].contains(words[1]), words[1] != "trending" || ["daily", "weekly", "monthly"].contains(words[2]) {
				store.exec("INSERT INTO scout_sources (kind, name, query, active, at) VALUES (?, ?, ?, true, ?) ON CONFLICT DO NOTHING", [words[1], words[2], named["query"] ?? (words[1] == "github" ? "topic:" + words[2] : ""), Tasks.stamp()])
				Base.say("scout: source \(words[1]) \(words[2])")
				return 0
			}
			if words.first == "drop", words.count == 2, let id = Int(words[1]) {
				store.exec("UPDATE scout_sources SET active = false WHERE id = ?", [id])
				Base.say("scout: source \(id) off")
				return 0
			}
			return Base.fail(usage, 2)
		case "", "--json", "--limit", "--sort":
			let limit = Int(Memory.options(args).named["limit"] ?? "") ?? 400
			let weekly = Memory.options(args).named["sort"] == "week"
			let list = weekly ? entries(store) : entries(store).sorted { ($0["last_seen"] as? String ?? "", $0["score"] as? Int ?? 0) > ($1["last_seen"] as? String ?? "", $1["score"] as? Int ?? 0) }
			say(list.prefix(limit).map { (item: $0, score: nil as Double?) }, isatty(1) == 0 || args.contains("--json"))
			return 0
		default: return Base.fail(usage, 2)
		}
	}

	static func evaluate(_ args: [String]) -> Int32 {
		guard let store = store() else { return Base.fail("scout: no store at \(Index.database)") }
		let (named, words) = Memory.options(Array(args.dropFirst()))
		let piped = named["json"] != nil || isatty(1) == 0
		let root = Index.root(FileManager.default.currentDirectoryPath)
		switch args.first ?? "" {
		case "":
			for (at, question) in questions.enumerated() {
				Base.say("\(at + 1). \(question)\n    slyed evaluate answer \(at + 1) <text>")
			}
			return 0
		case "answer":
			guard let n = words.first.flatMap({ Int($0) }), (1...questions.count).contains(n), words.count > 1, let project = Index.project(store, root, create: true) else { return Base.fail(evaluateUsage, 2) }
			store.exec("INSERT INTO evaluations (project_id, session, question, answer, at) VALUES (?, ?, ?, ?, ?)", [project, named["session"] ?? "", questions[n - 1], words.dropFirst().joined(separator: " "), Tasks.stamp()])
			Base.say("evaluate: answer \(n) kept for \(root)")
			return 0
		case "list":
			let all = named["all"] != nil
			guard all || Index.project(store, root) != nil else { return 0 }
			for row in store.rows("SELECT e.id, e.session, e.question, e.answer, e.at, p.root FROM evaluations e JOIN projects p ON p.id = e.project_id WHERE (? = 1 OR p.root = ?) ORDER BY e.at DESC, e.id DESC", [all ? 1 : 0, root]) {
				Base.say(piped ? Base.text(["id": row.int(0), "session": row.text(1), "question": row.text(2), "answer": row.text(3), "at": row.text(4), "project": row.text(5)] as Json) : "\(row.int(0))  \(row.text(4))" + (all ? "  " + row.text(5) : "") + "\n    \(row.text(2))\n    \(row.text(3))")
			}
			return 0
		case "search":
			guard let project = Index.project(store, root) else { return 0 }
			let hits = rank(store, heard(store, project), top: Int(named["top"] ?? "") ?? shown)
			say(hits.map { (item: $0.item, score: Optional($0.score)) }, piped)
			return 0
		case "method": return Evaluate.method(piped)
		case "bench": return Evaluate.bench(words, named, piped, root, store)
		case "runs": return Evaluate.runs(words, named, piped, root, store)
		case "verify": return Evaluate.verify(words, named, piped, root, store)
		case "skills": return Evaluate.skills(words, named, piped, root)
		case "adversarial": return Evaluate.adversarial(piped)
		case "audio": return Evaluate.audio(words, piped)
		case "d2": return Evaluate.d2(words, piped)
		default: return Base.fail(evaluateUsage, 2)
		}
	}
}

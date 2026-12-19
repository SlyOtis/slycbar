import Foundation
import Kit
import Store

public enum Pulls {
	static let usage = "usage: slybar pulls [--json] [--limit n]|fetch [--force]|show <id|owner/repo#number> [--json]|seen [<id|owner/repo#number>...]|status [--json]|refresh <id|owner/repo#number>|comment <id>|reply <id> <comment>|line <id> <path> <line> LEFT|RIGHT|review <id> approve|request-changes|comment|merge <id> --method m|methods <id>|close <id>|reopen <id>|ready <id>|ask <id> [<path> <line> LEFT|RIGHT [<end>]]|diff <id|owner/repo#number> [--json]|file <file id> [--json]; fetch reads the pull requests of the gh login through its notifications and writes nothing to GitHub, comment, reply, line, review, merge, close, reopen and ready write one thing as that login and read the text from stdin, ask has Claude write a review of the pull request or the given lines from the question on stdin and writes nothing to GitHub; json in a pipe"
	static let feed = "pulls"
	static let lock = "pulls.lock"
	static let patience = 60.0
	static let retry = 300.0
	static let reseed = 86400.0
	static let reach = 60
	static let pages = 10
	static let shown = 30
	static let span = 60.0
	static let queries = [("author", "author"), ("review-requested", "review_requested"), ("assignee", "assign"), ("mentions", "mention")]
	static let fields = "p.id, p.repo, p.number, p.title, p.state, p.draft, p.author, p.url, p.head, p.base, p.additions, p.deletions, p.files, p.reasons, p.created_at, p.updated_at, p.first_seen, p.unseen, (SELECT count(*) FROM pull_items i WHERE i.pull_id = p.id), (SELECT count(*) FROM pull_items i WHERE i.pull_id = p.id AND i.unseen = 1)"

	struct Answer {
		let status: Int
		let headers: [String: String]
		let body: String
	}

	struct Candidate {
		let repo: String
		let number: Int
		var stamp: String
		var reasons: Set<String>
	}

	static func call(_ args: [String], _ headers: [String: String] = [:]) -> Answer {
		let ran = Base.run("gh", ["api", "-i", "-X", "GET"] + headers.sorted { $0.key < $1.key }.flatMap { ["-H", $0.key + ": " + $0.value] } + args)
		let cut = ran.out.range(of: "\r\n\r\n") ?? ran.out.range(of: "\n\n")
		let head = cut.map { String(ran.out[..<$0.lowerBound]) } ?? ran.out
		let lines = head.components(separatedBy: .newlines).filter { !$0.isEmpty }
		guard let first = lines.first, first.hasPrefix("HTTP/"), let status = first.split(separator: " ").dropFirst().first.flatMap({ Int($0) }) else { return Answer(status: 0, headers: [:], body: "") }
		var named: [String: String] = [:]
		for line in lines.dropFirst() {
			if let at = line.firstIndex(of: ":") {
				named[line[..<at].lowercased()] = line[line.index(after: at)...].trimmingCharacters(in: .whitespaces)
			}
		}
		return Answer(status: status, headers: named, body: cut.map { String(ran.out[$0.upperBound...]) } ?? "")
	}

	static func list(_ text: String) -> [Json]? {
		(try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [Json]
	}

	static func every(_ path: String) -> [Json]? {
		var out: [Json] = []
		for page in 1...pages {
			let got = call([path, "-f", "per_page=100", "-f", "page=\(page)"])
			guard got.status == 200, let one = list(got.body) else { return nil }
			out += one
			if one.count < 100 { break }
		}
		return out
	}

	static func state() -> Json {
		Base.parse(State.feed(feed).body) ?? [:]
	}

	static func mine(_ item: Json, _ user: String) -> Bool {
		((item["user"] as? Json)?["login"] as? String ?? "") == user
	}

	static func pull(_ store: Store, _ one: Candidate, _ user: String) -> (status: Int, fresh: Bool, comments: Int, arrived: [Json]) {
		let path = "repos/" + one.repo
		let detail = call([path + "/pulls/\(one.number)"])
		guard detail.status == 200, let pr = Base.parse(detail.body) else { return (detail.status, false, 0, []) }
		guard let talk = every(path + "/issues/\(one.number)/comments"), let inline = every(path + "/pulls/\(one.number)/comments"), let reviews = every(path + "/pulls/\(one.number)/reviews") else { return (0, false, 0, []) }
		struct Entry {
			let remote: String
			let kind: String
			let author: String
			let body: String
			let state: String
			let path: String
			let line: Int
			let url: String
			let created: String
			let updated: String
			let quiet: Bool
			var side = ""
			var reply = ""
		}
		var entries: [Entry] = []
		for item in talk {
			entries.append(Entry(remote: "comment:\(item["id"] as? Int ?? 0)", kind: "comment", author: (item["user"] as? Json)?["login"] as? String ?? "", body: item["body"] as? String ?? "", state: "", path: "", line: 0, url: item["html_url"] as? String ?? "", created: item["created_at"] as? String ?? "", updated: item["updated_at"] as? String ?? "", quiet: false))
		}
		for item in inline {
			entries.append(Entry(remote: "review_comment:\(item["id"] as? Int ?? 0)", kind: "review_comment", author: (item["user"] as? Json)?["login"] as? String ?? "", body: item["body"] as? String ?? "", state: "", path: item["path"] as? String ?? "", line: item["line"] as? Int ?? item["original_line"] as? Int ?? 0, url: item["html_url"] as? String ?? "", created: item["created_at"] as? String ?? "", updated: item["updated_at"] as? String ?? "", quiet: false, side: item["side"] as? String ?? "RIGHT", reply: (item["in_reply_to_id"] as? Int).map { "review_comment:\($0)" } ?? ""))
		}
		for item in reviews {
			let state = item["state"] as? String ?? ""
			let body = item["body"] as? String ?? ""
			entries.append(Entry(remote: "review:\(item["id"] as? Int ?? 0)", kind: "review", author: (item["user"] as? Json)?["login"] as? String ?? "", body: body, state: state, path: "", line: 0, url: item["html_url"] as? String ?? "", created: item["submitted_at"] as? String ?? item["created_at"] as? String ?? "", updated: item["submitted_at"] as? String ?? "", quiet: state == "PENDING" || state == "COMMENTED" && body.isEmpty))
		}
		let author = (pr["user"] as? Json)?["login"] as? String ?? ""
		let title = pr["title"] as? String ?? ""
		let sha = (pr["head"] as? Json)?["sha"] as? String ?? ""
		var checks = ""
		if !sha.isEmpty {
			let ran = call([path + "/commits/" + sha + "/check-runs", "-f", "per_page=100"])
			if ran.status == 200, let runs = Base.parse(ran.body)?["check_runs"] as? [Json] {
				checks = Base.text(runs.map { [$0["name"] as? String ?? "", $0["conclusion"] as? String ?? $0["status"] as? String ?? "", $0["html_url"] as? String ?? ""] })
			}
		}
		let labels = (pr["labels"] as? [Json] ?? []).compactMap { $0["name"] as? String }.joined(separator: ",")
		let assignees = (pr["assignees"] as? [Json] ?? []).compactMap { $0["login"] as? String }.joined(separator: ",")
		let requested = ((pr["requested_reviewers"] as? [Json] ?? []).compactMap { $0["login"] as? String } + (pr["requested_teams"] as? [Json] ?? []).compactMap { ($0["slug"] as? String).map { "team/" + $0 } }).joined(separator: ",")
		let now = Tasks.stamp()
		var fresh = false
		var comments = 0
		var arrived: [Json] = []
		let done = store.transaction {
			let held = store.rows("SELECT id, thread_at, reasons FROM pulls WHERE repo = ? AND number = ?", [one.repo, one.number]).first
			let state = pr["merged"] as? Bool == true ? "merged" : pr["state"] as? String ?? "open"
			let reasons = Set((held?.text(2) ?? "").split(separator: ",").map(String.init)).union(one.reasons).sorted().joined(separator: ",")
			let draft = pr["draft"] as? Bool == true ? 1 : 0
			let head = (pr["head"] as? Json)?["ref"] as? String ?? ""
			let base = (pr["base"] as? Json)?["ref"] as? String ?? ""
			let thread = max(held?.text(1) ?? "", one.stamp)
			var id = held?.int(0) ?? 0
			if held != nil {
				store.exec("UPDATE pulls SET title = ?, body = ?, state = ?, draft = ?, author = ?, url = ?, head = ?, base = ?, additions = ?, deletions = ?, files = ?, reasons = ?, created_at = ?, updated_at = ?, thread_at = ?, last_seen = ? WHERE id = ?",
					[title, pr["body"] as? String ?? "", state, draft, author, pr["html_url"] as? String ?? "", head, base, pr["additions"] as? Int ?? 0, pr["deletions"] as? Int ?? 0, pr["changed_files"] as? Int ?? 0, reasons, pr["created_at"] as? String ?? "", pr["updated_at"] as? String ?? "", thread, now, id])
			} else {
				fresh = true
				id = store.rows("INSERT INTO pulls (repo, number, title, body, state, draft, author, url, head, base, additions, deletions, files, reasons, created_at, updated_at, thread_at, first_seen, last_seen, unseen) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id",
					[one.repo, one.number, title, pr["body"] as? String ?? "", state, draft, author, pr["html_url"] as? String ?? "", head, base, pr["additions"] as? Int ?? 0, pr["deletions"] as? Int ?? 0, pr["changed_files"] as? Int ?? 0, reasons, pr["created_at"] as? String ?? "", pr["updated_at"] as? String ?? "", thread, now, now, author == user || state != "open" ? 0 : 1]).first?.int(0) ?? 0
				if author != user, state == "open" {
					arrived.append(["kind": "pull", "repo": one.repo, "number": one.number, "title": title, "author": author, "text": String((pr["body"] as? String ?? "").prefix(140))])
				}
			}
			store.exec("UPDATE pulls SET head_sha = ?, merge_state = ?, labels = ?, assignees = ?, requested = ?, merged_at = ?, closed_at = ?, merged_by = ?, checks = ? WHERE id = ?",
				[sha, pr["mergeable_state"] as? String ?? "", labels, assignees, requested, pr["merged_at"] as? String ?? "", pr["closed_at"] as? String ?? "", (pr["merged_by"] as? Json)?["login"] as? String ?? "", checks, id])
			for entry in entries {
				if store.rows("SELECT 1 FROM pull_items WHERE pull_id = ? AND remote = ?", [id, entry.remote]).first != nil {
					store.exec("UPDATE pull_items SET body = ?, state = ?, updated_at = ?, side = ?, reply_to = ? WHERE pull_id = ? AND remote = ?", [entry.body, entry.state, entry.updated, entry.side, entry.reply, id, entry.remote])
					continue
				}
				let counts = !fresh && !entry.quiet && entry.author != user
				store.exec("INSERT INTO pull_items (pull_id, remote, kind, author, body, state, path, line, url, created_at, updated_at, unseen, side, reply_to) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
					[id, entry.remote, entry.kind, entry.author, entry.body, entry.state, entry.path, entry.line, entry.url, entry.created, entry.updated, counts ? 1 : 0, entry.side, entry.reply])
				if counts {
					comments += 1
					arrived.append(["kind": entry.kind, "repo": one.repo, "number": one.number, "title": title, "author": entry.author, "text": String((entry.body.isEmpty ? entry.state.lowercased() : entry.body).prefix(140))])
				}
			}
		}
		return (done ? 200 : 0, fresh, comments, done ? arrived : [])
	}

	static func fetch(_ force: Bool) -> Int32 {
		guard let store = Index.open() else { return Base.fail("pulls: no store at \(Index.database)") }
		guard Base.lock(lock, wait: false, stale: 600) else {
			Base.say("pulls: a pull is running")
			return 0
		}
		defer { Base.unlock(lock) }
		var held = state()
		let started = Date()
		let now = Base.now
		guard force || now >= (held["next"] as? NSNumber)?.doubleValue ?? 0 else {
			Base.say("pulls: the next poll is in \(Int(((held["next"] as? NSNumber)?.doubleValue ?? 0) - now)) s, slybar pulls fetch --force polls now")
			return 0
		}
		func park(_ seconds: Double) {
			held["next"] = Base.now + seconds
			State.put(feed, Base.text(held))
		}
		var user = held["user"] as? String ?? ""
		if user.isEmpty {
			let who = call(["user"])
			guard who.status == 200, let login = Base.parse(who.body)?["login"] as? String, !login.isEmpty else {
				park(retry)
				return Base.fail("pulls: gh could not read the login, gh auth login signs it in")
			}
			user = login
			held["user"] = login
		}
		var headers: [String: String] = [:]
		if !force, let etag = held["etag"] as? String, !etag.isEmpty { headers["If-None-Match"] = etag }
		if !force, let modified = held["modified"] as? String, !modified.isEmpty { headers["If-Modified-Since"] = modified }
		let polled = call(["notifications", "-f", "participating=true", "-f", "per_page=50"], headers)
		guard polled.status == 200 || polled.status == 304 else {
			park(retry)
			return Base.fail("pulls: github answered \(polled.status) to the notifications poll")
		}
		let interval = max(Double(polled.headers["x-poll-interval"] ?? "") ?? patience, patience)
		var wanted: [String: Candidate] = [:]
		func want(_ repo: String, _ number: Int, _ stamp: String, _ reason: String) {
			guard !repo.isEmpty, number > 0 else { return }
			let key = repo + "#\(number)"
			var one = wanted[key] ?? Candidate(repo: repo, number: number, stamp: stamp, reasons: [])
			one.stamp = max(one.stamp, stamp)
			one.reasons.insert(reason)
			wanted[key] = one
		}
		if polled.status == 200 {
			held["etag"] = polled.headers["etag"] ?? ""
			held["modified"] = polled.headers["last-modified"] ?? ""
			for thread in list(polled.body) ?? [] {
				guard let subject = thread["subject"] as? Json, subject["type"] as? String == "PullRequest", let number = (subject["url"] as? String)?.split(separator: "/").last.flatMap({ Int($0) }) else { continue }
				want((thread["repository"] as? Json)?["full_name"] as? String ?? "", number, thread["updated_at"] as? String ?? "", thread["reason"] as? String ?? "")
			}
		}
		var failed: [String] = []
		if force || now - ((held["seeded"] as? NSNumber)?.doubleValue ?? 0) >= reseed {
			for (qualifier, reason) in queries {
				let found = call(["search/issues", "-f", "q=is:pr is:open \(qualifier):\(user) archived:false", "-f", "per_page=50"])
				guard found.status == 200, let items = Base.parse(found.body)?["items"] as? [Json] else {
					failed.append(qualifier)
					continue
				}
				for item in items {
					let parts = (item["repository_url"] as? String ?? "").split(separator: "/").suffix(2)
					want(parts.joined(separator: "/"), item["number"] as? Int ?? 0, item["updated_at"] as? String ?? "", reason)
				}
			}
			if failed.isEmpty { held["seeded"] = now }
		}
		let due = wanted.values.sorted { ($0.stamp, $0.repo, $0.number) > ($1.stamp, $1.repo, $1.number) }.filter { one in
			guard !force, let row = store.rows("SELECT thread_at, updated_at FROM pulls WHERE repo = ? AND number = ?", [one.repo, one.number]).first else { return true }
			return row.text(0) < one.stamp && row.text(1) < one.stamp
		}
		var retrying = due.count > reach || !failed.isEmpty
		var fresh = 0
		var changed = 0
		var comments = 0
		var arrived: [Json] = []
		for one in due.prefix(reach) {
			let got = pull(store, one, user)
			guard got.status == 200 else {
				failed.append(one.repo + "#\(one.number)")
				retrying = retrying || ![404, 410, 451].contains(got.status)
				continue
			}
			if got.fresh { fresh += 1 } else { changed += 1 }
			comments += got.comments
			arrived += got.arrived
		}
		store.exec("DELETE FROM pulls WHERE state != 'open' AND unseen = 0 AND updated_at < ? AND NOT EXISTS (SELECT 1 FROM pull_items i WHERE i.pull_id = pulls.id AND i.unseen = 1)", [ISO8601DateFormatter().string(from: Date(timeIntervalSinceNow: -span * Improve.day))])
		if retrying {
			held["etag"] = ""
			held["modified"] = ""
		}
		held["interval"] = interval
		held["next"] = Base.now + interval
		held["unseen"] = unseen(store)
		held["arrived"] = Array(arrived.prefix(shown))
		State.put(feed, Base.text(held))
		if !arrived.isEmpty { Base.notify("pulls", "") }
		Base.say("pulls: \(fresh) new, \(changed) changed, \(comments) new comments, \(wanted.count - due.count) unchanged in \(String(format: "%.0f", Date().timeIntervalSince(started)))s, next poll in \(Int(interval)) s" + (failed.isEmpty ? "" : ", failed: " + failed.joined(separator: ", ")))
		return failed.isEmpty ? 0 : 1
	}

	public static func unseen(_ store: Store) -> Int {
		store.rows("SELECT (SELECT count(*) FROM pulls WHERE unseen = 1) + (SELECT count(*) FROM pull_items WHERE unseen = 1)").first?.int(0) ?? 0
	}

	public static func arrived(_ store: Store) -> [[String: Any]] {
		guard let body = store.rows("SELECT body FROM feeds WHERE name = ?", [feed]).first?.text(0) else { return [] }
		return Base.parse(body)?["arrived"] as? [Json] ?? []
	}

	static func summary(_ row: Row) -> Json {
		["id": row.int(0), "repo": row.text(1), "number": row.int(2), "title": row.text(3), "state": row.text(4), "draft": row.int(5) == 1, "author": row.text(6), "url": row.text(7), "head": row.text(8), "base": row.text(9),
			"additions": row.int(10), "deletions": row.int(11), "files": row.int(12), "reasons": row.text(13).split(separator: ",").map(String.init), "created_at": row.text(14), "updated_at": row.text(15), "first_seen": row.text(16),
			"fresh": row.int(17) == 1, "comments": row.int(18), "unseen": row.int(17) + row.int(19)]
	}

	public static func listed(_ store: Store, _ limit: Int = 400) -> [[String: Any]] {
		store.rows("SELECT \(fields) FROM pulls p ORDER BY p.created_at DESC, p.id DESC LIMIT ?", [limit]).map(summary)
	}

	public static func read(_ store: Store, _ id: Int) -> [String: Any]? {
		guard let row = store.rows("SELECT \(fields), p.body FROM pulls p WHERE p.id = ?", [id]).first else { return nil }
		var one = summary(row)
		one["body"] = row.text(20)
		if let more = store.rows("SELECT merge_state, labels, assignees, requested, merged_at, closed_at, merged_by, checks, head_sha FROM pulls WHERE id = ?", [id]).first {
			one["merge_state"] = more.text(0)
			one["labels"] = more.text(1).split(separator: ",").map(String.init)
			one["assignees"] = more.text(2).split(separator: ",").map(String.init)
			one["requested"] = more.text(3).split(separator: ",").map(String.init)
			one["merged_at"] = more.text(4)
			one["closed_at"] = more.text(5)
			one["merged_by"] = more.text(6)
			one["checks"] = (try? JSONSerialization.jsonObject(with: Data(more.text(7).utf8))) as? [[String]] ?? []
			one["sha"] = more.text(8)
		}
		one["items"] = store.rows("SELECT kind, author, body, state, path, line, url, created_at, unseen, remote, side, reply_to FROM pull_items WHERE pull_id = ? ORDER BY created_at, id", [id]).map { item in
			["kind": item.text(0), "author": item.text(1), "body": item.text(2), "state": item.text(3), "path": item.text(4), "line": item.int(5), "url": item.text(6), "created_at": item.text(7), "unseen": item.int(8) == 1, "remote": item.text(9), "side": item.text(10), "reply_to": item.text(11)] as Json
		}
		return one
	}

	static func hunks(_ patch: String) -> [Json] {
		var out: [Json] = []
		var rows: [Json] = []
		var head = ""
		var old = 0
		var new = 0
		var start = 0
		var count = 0
		func close() {
			if !head.isEmpty { out.append(["head": head, "start": start, "count": count, "rows": rows]) }
			rows = []
		}
		let lines = patch.components(separatedBy: "\n")
		for (at, line) in lines.enumerated() {
			if line.hasPrefix("@@") {
				close()
				guard let found = line.firstMatch(of: #/^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,(\d+))? @@/#) else {
					head = ""
					continue
				}
				head = line
				old = Int(found.1) ?? 0
				new = Int(found.2) ?? 0
				start = new
				count = found.3.flatMap { Int($0) } ?? 1
			} else if head.isEmpty || line.hasPrefix("\\") {
				continue
			} else if line.hasPrefix("+") {
				rows.append(["t": "+", "a": 0, "b": new, "s": String(line.dropFirst())])
				new += 1
			} else if line.hasPrefix("-") {
				rows.append(["t": "-", "a": old, "b": 0, "s": String(line.dropFirst())])
				old += 1
			} else if !(line.isEmpty && at == lines.count - 1) {
				rows.append(["t": " ", "a": old, "b": new, "s": String(line.dropFirst())])
				old += 1
				new += 1
			}
		}
		close()
		return out
	}

	@discardableResult
	static func files(_ store: Store, _ id: Int) -> Bool {
		guard let row = store.rows("SELECT repo, number, head_sha FROM pulls WHERE id = ?", [id]).first else { return false }
		var sha = row.text(2)
		let path = "repos/" + row.text(0) + "/pulls/\(row.int(1))"
		if sha.isEmpty {
			let detail = call([path])
			guard detail.status == 200, let found = (Base.parse(detail.body)?["head"] as? Json)?["sha"] as? String, !found.isEmpty else { return false }
			sha = found
			store.exec("UPDATE pulls SET head_sha = ? WHERE id = ?", [sha, id])
		}
		let held = store.rows("SELECT count(*), min(sha), max(sha) FROM pull_files WHERE pull_id = ?", [id]).first
		if (held?.int(0) ?? 0) > 0, held?.text(1) == sha, held?.text(2) == sha { return true }
		guard let listed = every(path + "/files") else { return false }
		return store.transaction {
			store.exec("DELETE FROM pull_files WHERE pull_id = ?", [id])
			for file in listed {
				store.exec("INSERT INTO pull_files (pull_id, sha, path, previous, status, additions, deletions, patch) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
					[id, sha, file["filename"] as? String ?? "", file["previous_filename"] as? String ?? "", file["status"] as? String ?? "", file["additions"] as? Int ?? 0, file["deletions"] as? Int ?? 0, file["patch"] as? String ?? ""])
			}
		}
	}

	public static func filed(_ store: Store, _ id: Int) -> [[String: Any]] {
		store.rows("SELECT id, path, previous, status, additions, deletions, patch FROM pull_files WHERE pull_id = ? ORDER BY path", [id]).map { row in
			["id": row.int(0), "path": row.text(1), "previous": row.text(2), "status": row.text(3), "additions": row.int(4), "deletions": row.int(5), "hunks": hunks(row.text(6))] as Json
		}
	}

	static func sides(_ store: Store, _ fileId: Int) -> Json? {
		guard let row = store.rows("SELECT f.path, f.previous, f.status, f.patch, p.repo, f.sha FROM pull_files f JOIN pulls p ON p.id = f.pull_id WHERE f.id = ?", [fileId]).first else { return nil }
		let cuts = hunks(row.text(3))
		let all = cuts.flatMap { $0["rows"] as? [Json] ?? [] }
		func lines(_ mark: String) -> String {
			all.filter { $0["t"] as? String == mark }.compactMap { $0["s"] as? String }.joined(separator: "\n")
		}
		let status = row.text(2)
		var left = ""
		var right = ""
		if status == "added" {
			right = lines("+")
		} else if status == "removed" {
			left = lines("-")
		} else {
			let kept = Base.cache + "/pulls/" + row.text(5)
			let file = kept + "/" + row.text(0).replacingOccurrences(of: "/", with: "%2F")
			var text = Base.read(file)
			if text.isEmpty {
				let encoded = row.text(0).split(separator: "/").map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
				let ran = Base.run("gh", ["api", "-H", "Accept: application/vnd.github.raw", "repos/" + row.text(4) + "/contents/" + encoded + "?ref=" + row.text(5)])
				guard ran.code == 0 else { return nil }
				text = ran.out
				try? FileManager.default.createDirectory(atPath: kept, withIntermediateDirectories: true)
				Base.write(file, text)
			}
			right = text
			var head = text.components(separatedBy: "\n")
			let ends = head.last == ""
			if ends { head.removeLast() }
			var rebuilt: [String] = []
			var cursor = 1
			for cut in cuts {
				let start = cut["start"] as? Int ?? 0
				let upto = (cut["count"] as? Int ?? 1) == 0 ? start + 1 : start
				while cursor < upto, cursor <= head.count {
					rebuilt.append(head[cursor - 1])
					cursor += 1
				}
				for one in cut["rows"] as? [Json] ?? [] {
					switch one["t"] as? String ?? "" {
					case "+": cursor += 1
					case "-": rebuilt.append(one["s"] as? String ?? "")
					default:
						rebuilt.append(one["s"] as? String ?? "")
						cursor += 1
					}
				}
			}
			while cursor <= head.count {
				rebuilt.append(head[cursor - 1])
				cursor += 1
			}
			left = rebuilt.joined(separator: "\n") + (ends ? "\n" : "")
		}
		return ["path": row.text(0), "left": left, "right": right]
	}

	static func login() -> String? {
		if let held = state()["user"] as? String, !held.isEmpty { return held }
		let who = call(["user"])
		return who.status == 200 ? Base.parse(who.body)?["login"] as? String : nil
	}

	public static func refetch(_ store: Store, _ id: Int) -> Bool {
		guard let row = store.rows("SELECT repo, number FROM pulls WHERE id = ?", [id]).first, let user = login() else { return false }
		let got = pull(store, Candidate(repo: row.text(0), number: row.int(1), stamp: "", reasons: []), user)
		var held = state()
		held["unseen"] = unseen(store)
		State.put(feed, Base.text(held))
		return got.status == 200
	}



	static func said() -> String {
		String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
	}

	static func act(_ store: Store, _ id: Int, _ words: [String], input: String? = nil) -> Int32 {
		guard let row = store.rows("SELECT repo, number FROM pulls WHERE id = ?", [id]).first else { return Base.fail(usage, 2) }
		let ran = Base.run("gh", ["pr", words[0], "\(row.int(1))", "--repo", row.text(0)] + words.dropFirst(), input: input, quiet: false)
		guard ran.code == 0 else { return Base.fail("pulls: gh pr \(words[0]) was refused", 1) }
		return refetch(store, id) ? 0 : Base.fail("pulls: done, and the pull request could not be read again", 1)
	}

	static func post(_ store: Store, _ id: Int, _ path: String, _ fields: [String]) -> Int32 {
		guard let row = store.rows("SELECT repo, number FROM pulls WHERE id = ?", [id]).first else { return Base.fail(usage, 2) }
		let ran = Base.run("gh", ["api", "-i", "-X", "POST", "repos/" + row.text(0) + "/pulls/\(row.int(1))/" + path] + fields, quiet: false)
		guard ran.out.hasPrefix("HTTP/"), ran.out.split(separator: " ").dropFirst().first.map({ $0.hasPrefix("2") }) == true else { return Base.fail("pulls: github refused " + path, 1) }
		return refetch(store, id) ? 0 : Base.fail("pulls: done, and the pull request could not be read again", 1)
	}

	static func methods(_ store: Store, _ id: Int) -> [String] {
		guard let row = store.rows("SELECT repo FROM pulls WHERE id = ?", [id]).first else { return [] }
		let got = call(["repos/" + row.text(0)])
		guard got.status == 200, let repo = Base.parse(got.body) else { return [] }
		return [("squash", "allow_squash_merge"), ("merge", "allow_merge_commit"), ("rebase", "allow_rebase_merge")].filter { repo[$0.1] as? Bool == true }.map(\.0)
	}

	static func adopt(_ store: Store, _ word: String) -> Int? {
		if word.contains("#") {
			let parts = word.components(separatedBy: "#")
			guard parts.count == 2, let number = Int(parts[1]) else { return nil }
			return store.rows("SELECT id FROM pulls WHERE repo = ? AND number = ?", [parts[0], number]).first?.int(0)
		}
		guard let id = Int(word) else { return nil }
		return store.rows("SELECT id FROM pulls WHERE id = ?", [id]).first?.int(0)
	}

	static let reviewing = """
	You review a GitHub pull request for the person who will post your words on it as their own. You get the pull request, its conversation so far and its patches, and sometimes the lines they selected and what they want to know. Write only the text they would post: plain GitHub markdown, technical English, short, concrete, naming the file and the line for every point, the bugs and risks first, no greeting, no praise, no summary of what the change does, no heading. When nothing is wrong, say so in one line.
	"""

	static func ask(_ store: Store, _ id: Int, _ words: [String], _ wanted: String) -> Int32 {
		guard let one = read(store, id) else { return Base.fail(usage, 2) }
		files(store, id)
		var text = markdown(one) + "\n# Patches\n"
		for file in filed(store, id) {
			let rows = (file["hunks"] as? [Json] ?? []).flatMap { hunk in [hunk["head"] as? String ?? ""] + (hunk["rows"] as? [Json] ?? []).map { ($0["t"] as? String ?? " ") + ($0["s"] as? String ?? "") } }
			text += "\n## " + (file["path"] as? String ?? "") + " (" + (file["status"] as? String ?? "") + ")\n" + rows.joined(separator: "\n") + "\n"
		}
		text = String(text.prefix(120_000))
		if words.count > 3 {
			text += "\n# Selected\n" + words[1] + " line " + words[2] + " on the " + (words[3] == "LEFT" ? "base" : "head") + " side, lines " + words[2] + (words.count > 4 ? "-" + words[4] : "") + "\n"
		}
		text += "\n# Asked\n" + (wanted.isEmpty ? words.count > 3 ? "Review the selected lines." : "Review the pull request." : wanted)
		guard let answer = Memory.ask(text, reviewing)?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty else { return Base.fail("pulls: Claude gave no answer") }
		Base.say(answer)
		return 0
	}

	static func markdown(_ one: Json) -> String {
		var out = "# " + (one["title"] as? String ?? "") + "\n\n" + [one["repo"] as? String ?? "", "#\(one["number"] as? Int ?? 0)", one["state"] as? String ?? "", one["author"] as? String ?? "", (one["head"] as? String ?? "") + " into " + (one["base"] as? String ?? ""), one["url"] as? String ?? ""].joined(separator: " · ") + "\n\n" + (one["body"] as? String ?? "") + "\n"
		for item in one["items"] as? [Json] ?? [] {
			let place = (item["path"] as? String ?? "").isEmpty ? "" : " on " + (item["path"] as? String ?? "") + ((item["line"] as? Int ?? 0) > 0 ? ":\(item["line"] as? Int ?? 0)" : "")
			out += "\n## " + (item["kind"] as? String ?? "").replacingOccurrences(of: "_", with: " ") + " by " + (item["author"] as? String ?? "") + place + " at " + (item["created_at"] as? String ?? "") + ((item["state"] as? String ?? "").isEmpty ? "" : ", " + (item["state"] as? String ?? "").lowercased()) + "\n\n" + (item["body"] as? String ?? "") + "\n"
		}
		return out
	}

	static func run(_ args: [String]) -> Int32 {
		guard let store = Index.open() else { return Base.fail("pulls: no store at \(Index.database)") }
		let rest = Array(args.dropFirst())
		let (named, words) = Memory.options(rest)
		let piped = named["json"] != nil || isatty(1) == 0
		switch args.first ?? "" {
		case "fetch": return fetch(rest.contains("--force"))
		case "show":
			guard let word = words.first, let id = adopt(store, word), let one = read(store, id) else { return Base.fail(usage, 2) }
			Base.say(piped ? Base.text(one) : markdown(one))
			return 0
		case "comment", "reply", "line", "review", "merge", "close", "reopen", "ready", "methods":
			guard let word = words.first, let id = adopt(store, word) else { return Base.fail(usage, 2) }
			switch args[0] {
			case "methods":
				Base.say(methods(store, id).joined(separator: " "))
				return 0
			case "close", "reopen", "ready":
				return act(store, id, [args[0]])
			case "merge":
				guard let method = named["method"], methods(store, id).contains(method) else { return Base.fail("pulls: the repository does not allow that merge method, slybar pulls methods \(word) lists them", 2) }
				return act(store, id, ["merge", "--" + method])
			default:
				break
			}
			let body = said()
			switch args[0] {
			case "comment":
				guard !body.isEmpty else { return Base.fail(usage, 2) }
				return act(store, id, ["comment", "--body-file", "-"], input: body)
			case "review":
				guard words.count > 1, let flag = ["approve": "--approve", "request-changes": "--request-changes", "comment": "--comment"][words[1]], !body.isEmpty || words[1] == "approve" else { return Base.fail(usage, 2) }
				return act(store, id, ["review", flag] + (body.isEmpty ? [] : ["--body-file", "-"]), input: body)
			case "reply":
				guard words.count > 1, let comment = words[1].split(separator: ":").last.flatMap({ Int($0) }), !body.isEmpty else { return Base.fail(usage, 2) }
				return post(store, id, "comments/\(comment)/replies", ["-f", "body=" + body])
			default:
				guard words.count > 3, let line = Int(words[2]), ["LEFT", "RIGHT"].contains(words[3]), !body.isEmpty, let sha = store.rows("SELECT head_sha FROM pulls WHERE id = ?", [id]).first?.text(0), !sha.isEmpty else { return Base.fail(usage, 2) }
				return post(store, id, "comments", ["-f", "body=" + body, "-f", "commit_id=" + sha, "-f", "path=" + words[1], "-F", "line=\(line)", "-f", "side=" + words[3]])
			}
		case "ask":
			guard let word = words.first, let id = adopt(store, word) else { return Base.fail(usage, 2) }
			return ask(store, id, words, isatty(0) == 0 ? said() : "")
		case "refresh":
			guard let word = words.first, let id = adopt(store, word) else { return Base.fail(usage, 2) }
			return refetch(store, id) ? 0 : Base.fail("pulls: the pull request could not be read from github")
		case "diff":
			guard let word = words.first, let id = adopt(store, word) else { return Base.fail(usage, 2) }
			guard files(store, id) else { return Base.fail("pulls: the files of the pull request could not be read from github") }
			for one in filed(store, id) {
				Base.say(piped ? Base.text(one) : "\(one["id"] as? Int ?? 0)  \(one["status"] as? String ?? "")  +\(one["additions"] as? Int ?? 0) -\(one["deletions"] as? Int ?? 0)  \(one["path"] as? String ?? "")")
			}
			return 0
		case "file":
			guard let word = words.first, let id = Int(word), let one = sides(store, id) else { return Base.fail("pulls: the file could not be read from github") }
			Base.say(Base.text(one))
			return 0
		case "seen":
			let ids = words.compactMap { adopt(store, $0) }
			guard ids.count == words.count else { return Base.fail(usage, 2) }
			if ids.isEmpty {
				store.exec("UPDATE pull_items SET unseen = 0 WHERE unseen = 1")
				store.exec("UPDATE pulls SET unseen = 0 WHERE unseen = 1")
			}
			for id in ids {
				store.exec("UPDATE pull_items SET unseen = 0 WHERE pull_id = ? AND unseen = 1", [id])
				store.exec("UPDATE pulls SET unseen = 0 WHERE id = ? AND unseen = 1", [id])
			}
			var held = state()
			held["unseen"] = unseen(store)
			held["arrived"] = [Json]()
			State.put(feed, Base.text(held))
			Base.say("pulls: \(ids.isEmpty ? "everything" : "\(ids.count)") marked seen, \(held["unseen"] as? Int ?? 0) unseen left")
			return 0
		case "status":
			let held = state()
			let next = Int(((held["next"] as? NSNumber)?.doubleValue ?? 0) - Base.now)
			Base.say(piped ? Base.text(["user": held["user"] as? String ?? "", "unseen": unseen(store), "interval": held["interval"] as? Int ?? 0, "next": max(next, 0)] as Json) : "pulls: \(held["user"] as? String ?? "no gh login read yet"), \(unseen(store)) unseen, next poll in \(max(next, 0)) s")
			return 0
		case "", "--json", "--limit":
			let limit = Int(Memory.options(args).named["limit"] ?? "") ?? 400
			for one in listed(store, limit) {
				Base.say(piped ? Base.text(one) : "\(one["id"] as? Int ?? 0)  \(one["repo"] as? String ?? "")#\(one["number"] as? Int ?? 0)  \(one["state"] as? String ?? "")  \(one["author"] as? String ?? "")" + ((one["unseen"] as? Int ?? 0) > 0 ? "  \(one["unseen"] as? Int ?? 0) new" : "") + "  \(one["title"] as? String ?? "")")
			}
			return 0
		default: return Base.fail(usage, 2)
		}
	}
}

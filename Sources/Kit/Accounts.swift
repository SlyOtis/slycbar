import Foundation
import Store

public enum Accounts {
	public static func secret(_ service: String, _ account: String? = nil) -> String? {
		let found = Base.run("/usr/bin/security", ["find-generic-password", "-s", service] + (account.map { ["-a", $0] } ?? []) + ["-w"])
		return found.code == 0 ? found.out.trimmingCharacters(in: .newlines) : nil
	}

	@discardableResult
	public static func keep(_ service: String, _ account: String, _ value: String) -> Bool {
		let hex = Data(value.utf8).map { String(format: "%02x", $0) }.joined()
		for _ in 0..<3 {
			Base.run("/usr/bin/security", ["-i"], input: "add-generic-password -U -a \"\(account)\" -s \"\(service)\" -X \(hex)\n")
			if secret(service, account) == value {
				return true
			}
		}
		return false
	}

	static var all: Json { Index.store.json(Store.accounts)["accounts"] as? Json ?? [:] }

	/// The known accounts by email, each with its name, org, plan, subscription, subscribed and usage.
	public static func known() -> [(email: String, row: Json)] {
		all.keys.sorted().map { ($0, all[$0] as? Json ?? [:]) }
	}

	/// Changes the row of an account; add makes one that is not there yet.
	static func change(_ email: String, add: Bool = false, _ body: (inout Json) -> Void) {
		Index.store.edit(Store.accounts) { file in
			var all = file["accounts"] as? Json ?? [:]
			guard add || all[email] != nil else { return }
			var row = all[email] as? Json ?? [:]
			body(&row)
			all[email] = row
			file["accounts"] = all
		}
	}

	static func held(_ email: String) -> Bool {
		guard let left = ((all[email] as? Json)?["left"] as? NSNumber)?.intValue else { return false }
		let format = DateFormatter()
		format.locale = Locale(identifier: "en_US_POSIX")
		format.dateFormat = "EEE MMM d HH:mm:ss yyyy"
		return Base.run("/bin/ps", ["-axo", "lstart=,comm="]).out.split(separator: "\n").contains { line in
			let words = line.split(separator: " ")
			guard words.count > 5, words.last == "claude", let start = format.date(from: words.prefix(5).joined(separator: " ")) else { return false }
			return Int(start.timeIntervalSince1970) < left
		}
	}

	static func owner() -> String {
		for line in Base.run("/usr/bin/security", ["find-generic-password", "-s", Base.main]).out.split(separator: "\n") {
			let text = line.trimmingCharacters(in: .whitespaces)
			if text.hasPrefix("\"acct\"<blob>=\""), text.hasSuffix("\"") {
				return String(text.dropFirst(14).dropLast())
			}
		}
		return ""
	}

	public static func active() -> String {
		(Base.json(Base.config)["oauthAccount"] as? Json)?["emailAddress"] as? String ?? ""
	}

	public static func name(_ email: String) -> String {
		(all[email] as? Json)?["name"] as? String ?? email
	}

	/// Marks the account in use, and stamps the one before it with when it was left.
	static func mark(_ email: String) {
		guard Index.store.json(Store.accounts)["active"] as? String != email else { return }
		Index.store.edit(Store.accounts) { file in
			var all = file["accounts"] as? Json ?? [:]
			if let was = file["active"] as? String, was != email, var row = all[was] as? Json {
				row["left"] = Int(Base.now)
				all[was] = row
			}
			if var row = all[email] as? Json {
				row["left"] = nil
				all[email] = row
			}
			file["accounts"] = all
			file["active"] = email
		}
	}

	static func remember(_ email: String, _ oauth: Json, _ account: Json) {
		keep(Base.store, email, Base.text(["claudeAiOauth": oauth, "oauthAccount": account]))
		change(email, add: true) {
			$0["name"] = account["displayName"] as? String ?? account["fullName"] as? String ?? email
			$0["org"] = account["organizationName"] as? String ?? ""
			$0["plan"] = account["planDisplayName"] as? String ?? ""
		}
	}

	static func ask(_ path: String, _ token: String) -> (code: Int, text: String) {
		Base.get(Base.api + "/" + path, headers: ["Authorization": "Bearer " + token, "anthropic-beta": "oauth-2025-04-20"])
	}

	static func profile(_ token: String) -> Json? {
		let reply = ask("profile", token)
		guard reply.code == 200, let all = Base.parse(reply.text) else { return nil }
		let account = all["account"] as? Json ?? [:]
		let org = all["organization"] as? Json ?? [:]
		return ["accountUuid": account["uuid"] ?? NSNull(), "emailAddress": account["email"] ?? NSNull(), "displayName": account["display_name"] ?? NSNull(),
			"fullName": account["full_name"] ?? NSNull(), "organizationUuid": org["uuid"] ?? NSNull(), "organizationName": org["name"] ?? NSNull(),
			"planDisplayName": org["plan_display_name"] ?? NSNull()]
	}

	static func save() -> String {
		guard let oauth = secret(Base.main).flatMap(Base.parse)?["claudeAiOauth"] as? Json else { return "" }
		var email = active()
		var fresh = ""
		let known = (secret(Base.store, email).flatMap(Base.parse)?["claudeAiOauth"] as? Json)?["refreshToken"] as? String ?? ""
		if email.isEmpty || known != oauth["refreshToken"] as? String {
			var account = profile(oauth["accessToken"] as? String ?? "")
			if account == nil {
				guard !known.isEmpty, let stored = Base.json(Base.config)["oauthAccount"] as? Json else { return "" }
				account = stored
			}
			if account?["emailAddress"] as? String == email, let stored = Base.json(Base.config)["oauthAccount"] as? Json {
				account = stored
			}
			guard let account, let found = account["emailAddress"] as? String else { return "" }
			email = found
			remember(email, oauth, account)
			fresh = email
		}
		mark(email)
		return fresh
	}

	static func usage(_ email: String) -> Json {
		(all[email] as? Json)?["usage"] as? Json ?? [:]
	}

	static func usage(_ email: String, _ body: (inout Json) -> Void) {
		change(email) {
			var row = $0["usage"] as? Json ?? [:]
			body(&row)
			$0["usage"] = row
		}
	}

	static func token(_ email: String) -> String? {
		guard let text = secret(Base.store, email), var stored = Base.parse(text), var oauth = stored["claudeAiOauth"] as? Json else { return nil }
		let now = Base.now
		let exp = oauth["expiresAt"] as? Double ?? 0
		let access = oauth["accessToken"] as? String
		if exp > (now + 1800) * 1000 {
			return access
		}
		let row = usage(email)
		if (row["retry"] as? Double ?? 0) > now {
			return exp > now * 1000 ? access : nil
		}
		if held(email) {
			usage(email) { $0["error"] = "held by a running Claude Code session" }
			return exp > now * 1000 ? access : nil
		}
		let body = Base.text(["grant_type": "refresh_token", "refresh_token": oauth["refreshToken"] ?? "", "client_id": Base.client, "scope": (oauth["scopes"] as? [String] ?? []).joined(separator: " ")])
		let reply = Base.get(Base.token, headers: ["Content-Type": "application/json"], body: Data(body.utf8))
		guard reply.code == 200, let fresh = Base.parse(reply.text), let next = fresh["access_token"] as? String else {
			usage(email) {
				let wait = min(($0["wait"] as? Double ?? 150) * 2, 3600)
				$0["wait"] = Int(wait)
				$0["retry"] = Int(now + wait)
				$0["error"] = (reply.code == 400 || reply.code == 401 ? "login" : "token") + " · http \(reply.code) · " + String(reply.text.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(300))
			}
			return exp > now * 1000 ? access : nil
		}
		oauth["accessToken"] = next
		oauth["refreshToken"] = fresh["refresh_token"] ?? oauth["refreshToken"] ?? NSNull()
		let expires = (now.rounded(.down) + (fresh["expires_in"] as? Double ?? 0)) * 1000
		oauth["expiresAt"] = Int(expires)
		if let scope = fresh["scope"] as? String {
			oauth["scopes"] = scope.split(separator: " ").map(String.init)
		}
		if let lasts = fresh["refresh_token_expires_in"] as? Double {
			oauth["refreshTokenExpiresAt"] = Int((now.rounded(.down) + lasts) * 1000)
		}
		stored["claudeAiOauth"] = oauth
		guard keep(Base.store, email, Base.text(stored)) else {
			usage(email) { $0["error"] = "keychain · the renewed login could not be written" }
			return next
		}
		usage(email) {
			$0["retry"] = nil
			$0["wait"] = nil
		}
		return next
	}

	static func stamp(_ value: Any?) -> Any {
		guard var text = value as? String else { return NSNull() }
		if let dot = text.firstIndex(of: "."), let zone = text[dot...].firstIndex(where: { $0 == "+" || $0 == "Z" || $0 == "-" }) {
			text.removeSubrange(dot..<zone)
		}
		let format = ISO8601DateFormatter()
		return format.date(from: text).map { Int($0.timeIntervalSince1970) as Any } ?? NSNull()
	}

	static func slot(_ value: Any?, _ key: String) -> Any {
		guard let all = value as? Json else { return NSNull() }
		return ["pct": all[key] ?? NSNull(), "reset": stamp(all["resets_at"])] as Json
	}

	/// Asks the usage api with the account's own login: the one Claude Code uses when save() found it to be this account's, else the stored one.
	static func poll(_ email: String) {
		let current = Index.store.json(Store.accounts)["active"] as? String == email
		let token = current ? (secret(Base.main).flatMap(Base.parse)?["claudeAiOauth"] as? Json)?["accessToken"] as? String : Accounts.token(email)
		guard let token, !token.isEmpty else {
			usage(email) { $0["error"] = $0["error"] as? String ?? "token" }
			return
		}
		take(email, usage: ask("usage", token), profile: ask("profile", token))
	}

	/// Keeps a reply of the usage api under the account, only when the profile of the same login names that account.
	static func take(_ email: String, usage reply: (code: Int, text: String), profile: (code: Int, text: String)) {
		guard reply.code == 200, let all = Base.parse(reply.text) else {
			usage(email) { $0["error"] = "http \(reply.code)" }
			return
		}
		let about = profile.code == 200 ? Base.parse(profile.text) : nil
		if let owner = (about?["account"] as? Json)?["email"] as? String, owner.lowercased() != email.lowercased() {
			usage(email) { $0["error"] = "login · it belongs to \(owner)" }
			return
		}
		if let org = about?["organization"] as? Json {
			change(email) {
				$0["subscription"] = org["subscription_status"] as? String ?? ""
				$0["subscribed"] = org["subscription_created_at"] as? String ?? ""
			}
		}
		let scoped = (all["limits"] as? [Json] ?? []).first { ((($0["scope"] as? Json)?["model"] as? Json)?["display_name"] as? String) == "Fable" }
		var credits: Any = NSNull()
		if let extra = all["extra_usage"] as? Json, extra["is_enabled"] as? Bool == true {
			credits = ["pct": extra["utilization"] ?? NSNull(), "used": extra["used_credits"] ?? NSNull(), "limit": extra["monthly_limit"] ?? NSNull(),
				"currency": extra["currency"] as? String ?? "USD", "places": extra["decimal_places"] ?? 2] as Json
		}
		usage(email) {
			$0 = ["five": slot(all["five_hour"], "utilization"), "seven": slot(all["seven_day"], "utilization"), "fable": slot(scoped, "percent"),
				"credits": credits, "at": Int(Base.now), "error": NSNull(), "retry": $0["retry"] ?? NSNull(), "wait": $0["wait"] ?? NSNull()]
		}
	}

	public static func sync() {
		guard Base.lock("lock", wait: false, stale: 60) else { return }
		let email = save()
		if !email.isEmpty {
			poll(email)
		}
		Base.unlock("lock")
	}

	public static func refresh(_ only: String) -> Int32 {
		_ = Base.lock("lock", wait: true, stale: 60)
		defer { Base.unlock("lock") }
		_ = save()
		for email in only.isEmpty ? known().map(\.email) : [only] {
			poll(email)
		}
		return 0
	}

	public static func use(_ email: String) -> Int32 {
		_ = Base.lock("lock", wait: true, stale: 60)
		defer { Base.unlock("lock") }
		guard let stored = secret(Base.store, email).flatMap(Base.parse) else { return Base.fail("no stored login for \(email)") }
		if email == active() {
			return 0
		}
		_ = save()
		var main = secret(Base.main).flatMap(Base.parse) ?? [:]
		main["claudeAiOauth"] = stored["claudeAiOauth"] ?? NSNull()
		let user = owner()
		keep(Base.main, user.isEmpty ? NSUserName() : user, Base.text(main))
		Base.edit(Base.config) { $0["oauthAccount"] = stored["oauthAccount"] ?? NSNull() }
		mark(email)
		poll(email)
		return 0
	}

	static func items() -> Set<String> {
		var found: Set<String> = []
		for line in Base.run("/usr/bin/security", ["dump-keychain"]).out.split(separator: "\n") {
			let text = line.trimmingCharacters(in: .whitespaces)
			if text.hasPrefix("\"svce\"<blob>=\"Claude Code-credentials-"), text.hasSuffix("\"") {
				found.insert(String(text.dropFirst(14).dropLast()))
			}
		}
		return found
	}

	public static func login() -> Int32 {
		let dir = Base.tray + "/login"
		try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		let before = items()
		let main = secret(Base.main)
		var env = Base.tools()
		env["CLAUDE_CONFIG_DIR"] = dir
		let task = Process()
		task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
		task.arguments = ["claude", "auth", "login", "--claudeai"]
		task.environment = env
		try? task.run()
		task.waitUntilExit()
		let item = items().subtracting(before).sorted().first
		var stored: Json?
		if FileManager.default.fileExists(atPath: dir + "/.credentials.json") {
			stored = Base.json(dir + "/.credentials.json")
		} else if let item {
			stored = secret(item).flatMap(Base.parse)
		} else if let now = secret(Base.main), Base.text(Base.parse(now)?["claudeAiOauth"] ?? NSNull()) != Base.text(main.flatMap(Base.parse)?["claudeAiOauth"] ?? NSNull()) {
			stored = Base.parse(now)
			if let main {
				keep(Base.main, owner(), main)
			}
		}
		guard let oauth = stored?["claudeAiOauth"] as? Json else { return Base.fail("the login wrote no credentials slycbar can find") }
		var account = Base.json(dir + "/.claude.json")["oauthAccount"] as? Json
		if account == nil {
			account = profile(oauth["accessToken"] as? String ?? "")
		}
		guard let account, let email = account["emailAddress"] as? String else { return Base.fail("profile lookup failed") }
		_ = Base.lock("lock", wait: true, stale: 60)
		defer { Base.unlock("lock") }
		remember(email, oauth, account)
		if let item {
			Base.run("/usr/bin/security", ["delete-generic-password", "-s", item])
		}
		Base.write(dir + "/.claude.json", "{}")
		try? FileManager.default.removeItem(atPath: dir + "/.credentials.json")
		poll(email)
		Base.say("added \(email)")
		return 0
	}

	public static func forget(_ email: String) -> Int32 {
		_ = Base.lock("lock", wait: true, stale: 60)
		defer { Base.unlock("lock") }
		if email == active() {
			return Base.fail("switch away from \(email) before forgetting it")
		}
		Base.run("/usr/bin/security", ["delete-generic-password", "-s", Base.store, "-a", email])
		Index.store.edit(Store.accounts) { file in
			var all = file["accounts"] as? Json ?? [:]
			all[email] = nil
			file["accounts"] = all
		}
		return 0
	}
}

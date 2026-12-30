import Foundation

extension Work {
	static let weights = ["safetensors", "gguf", "ckpt", "pt", "pth", "onnx", "bin"]
	static let plain = re("^[A-Za-z0-9._/:@-]+$")
	static let bundles = re("\\.(app|photoslibrary|musiclibrary|tvlibrary|imovielibrary|fcpbundle|aplibrary)$")
	static let apple = re("^(group\\.)?com\\.apple\\.")
	static let engine = re("dev\\.orbstack|com\\.docker\\.docker|/OrbStack$")
	static let temp = re("^/private/tmp/claude-[0-9]+$")
	static let library: Set<String> = ["Application Support", "Caches", "Containers", "Group Containers", "Developer", "Logs", "Android", "pnpm"]

	func ls(_ dir: String) -> [String] {
		((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted(by: before).map { dir + "/" + $0 }
	}

	func short(_ path: String) -> String {
		path == home ? "~" : starts(path, home + "/") ? "~" + String(decoding: path.utf8.dropFirst(home.utf8.count), as: UTF8.self) : path
	}

	func amount(_ kb: Int) -> String {
		kb >= 1048576 ? f("%.1fG", Double(kb) / 1048576) : f("%.0fM", Double(kb) / 1024)
	}

	func quoted(_ paths: [String]) -> String {
		paths.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\\\"") + "\"" }.joined(separator: " ")
	}

	/// The session ids of the claude sessions that run now, read from their manifests.
	func sessions() -> [String] {
		glob(home + "/.claude/sessions", ".json").compactMap { path -> String? in
			guard let d = FileManager.default.contents(atPath: path), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
				let pid = (j["pid"] as? NSNumber)?.int32Value, kill(pid, 0) == 0 || errno == EPERM else { return nil }
			return j["sessionId"] as? String
		}
	}

	/// The copies of itself a chromium browser signs and runs from, one per start, left behind under the per-user X folder.
	func clones(_ held: Set<String>, _ emit: Emit) {
		for root in outside {
			for app in ls(root + "/X") where app.hasSuffix(".code_sign_clone") {
				claimed.append(app)
				let left = ls(app).filter { c in folder(c) && !held.contains { starts($0, c + "/") } }
				guard !left.isEmpty else { continue }
				let k = at(tabs(lines(sh("du", ["-skc"] + left, limit: limit).out).last ?? ""), 0)
				guard whole(k) > 102400 else { continue }
				emit(row("cache", k, "run", "rm -rf " + quoted(left),
					"\(left.count) code sign clones of \(basename(app, ".code_sign_clone")) no process runs from, left by earlier starts, clones share blocks so less than this may come back", "temp files"))
			}
		}
	}

	func models(_ held: Set<String>, _ emit: Emit) {
		ollama(emit)
		let opened = { (path: String) in held.contains { starts($0, path + "/") } }
		let hub = env("HF_HOME", home + "/.cache/huggingface") + "/hub"
		var stores = [env("OLLAMA_MODELS", home + "/.ollama/models"), hub]
		for d in ls(hub) where folder(d) {
			let part = basename(d).components(separatedBy: "--")
			guard part.count > 1, ["models", "datasets", "spaces"].contains(part[0]), !opened(d) else { continue }
			let k = known[d] ?? at(tabs(at(lines(size(d)), 0)), 0)
			guard whole(k) > 102400 else { continue }
			emit(row("data", k, "rm", d, "hugging face \(part[0].dropLast()) \(part.dropFirst().joined(separator: "/")), downloaded again when something asks for it", "models"))
		}
		for root in [home + "/.lmstudio/models", home + "/.cache/lm-studio/models"] where folder(root) {
			stores.append(root)
			for d in ls(root).flatMap({ ls($0) }) where folder(d) && !opened(d) {
				let k = known[d] ?? at(tabs(at(lines(size(d)), 0)), 0)
				guard whole(k) > 102400 else { continue }
				emit(row("data", k, "rm", d, "lm studio model \(basename(dirname(d)))/\(basename(d))", "models"))
			}
		}
		claimed += stores

		let skip = stores + [home + "/.Trash", home + "/OrbStack", home + "/Library/Mobile Documents"]
		let pruned = Array((["-name", "node_modules", "-o", "-name", ".git"] + skip.flatMap { ["-o", "-path", $0] }))
		let names = Array(Work.weights.flatMap { ["-o", "-name", "*." + $0] }.dropFirst())
		let found = sh("find", [home, "-xdev", "("] + pruned + [")", "-prune", "-o", "-type", "f", "-size", "+\(model)M", "("] + names + [")", "-print0"], limit: limit * 2).out
		let ref = mark(DateComponents(day: -unused))
		defer { drop(ref) }
		var r = stat()
		let edge = stat(ref, &r) == 0 ? r.st_mtimespec.tv_sec : 0
		for l in files(found) {
			let t = cut(l, by: 9, keep: false)
			let p = t.dropFirst().joined(separator: "\t")
			if p.hasSuffix(".bin"), !hit(re("(?i)model|checkpoint|weight|llm|whisper"), p) { continue }
			if held.contains(p) || claimed.contains(where: { p == $0 || starts(p, $0 + "/") }) { continue }
			if !git(dirname(p), ["ls-files", "--", basename(p)]).out.isEmpty { continue }
			let age = (stamp(p) ?? 0) > edge ? "written in the last \(unused) days" : "not written for \(unused) days"
			emit(row("data", at(t, 0), "rm", p, "model file in \(short(dirname(p))), \(age), no process holds it", "models"))
		}
	}

	/// One row per ollama model, sized by the blobs no other model shares, read from the manifests so a stopped server is listed too.
	func ollama(_ emit: Emit) {
		let base = env("OLLAMA_MODELS", home + "/.ollama/models") + "/manifests"
		guard folder(base) else { return }
		var found: [(name: String, blobs: [String: Int])] = []
		var users: [String: Int] = [:]
		for path in lines(sh("find", [base, "-type", "f", "!", "-name", ".*"]).out).sorted(by: before) {
			let part = cut(String(decoding: path.utf8.dropFirst(base.utf8.count + 1), as: UTF8.self), by: 47)
			guard part.count >= 4, let d = FileManager.default.contents(atPath: path), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
			let host = part[0], space = part.dropFirst().dropLast(2).joined(separator: "/"), model = part[part.count - 2]
			let name = (host == "registry.ollama.ai" ? (space == "library" ? "" : space + "/") : host + "/" + space + "/") + model + ":" + part[part.count - 1]
			var blobs: [String: Int] = [:]
			for layer in (j["layers"] as? [[String: Any]] ?? []) + [j["config"] as? [String: Any] ?? [:]] {
				if let digest = layer["digest"] as? String { blobs[digest] = (layer["size"] as? NSNumber)?.intValue ?? 0 }
			}
			for b in blobs.keys { users[b, default: 0] += 1 }
			found.append((name, blobs))
		}
		let up = sh("ollama", ["list"], limit: 10).code == 0
		let loaded = Set(lines(sh("ollama", ["ps"], limit: 10).out).dropFirst().map { at(words($0), 0) })
		for m in found where hit(Work.plain, m.name) && !loaded.contains(m.name) {
			let all = m.blobs.values.reduce(0, +) / 1024
			let own = m.blobs.filter { users[$0.key] == 1 }.values.reduce(0, +) / 1024
			guard all > 0 else { continue }
			emit(row("data", "\(own)", "run", "\(bin("ollama")) rm \(m.name)",
				"ollama model \(m.name), \(amount(all))\(all - own > 1024 ? ", \(amount(all - own)) of it shared with another model and kept" : "")\(up ? "" : ", ollama has to run for the command to work")", "models"))
		}
	}

	/// The git repository a path lies in, itself included, or nothing.
	func repo(_ path: String, _ seen: inout [String: String]) -> String {
		var d = path
		var walked: [String] = []
		var root = ""
		while d != "/", d != ".", d != home {
			if let r = seen[d] {
				root = r
				break
			}
			walked.append(d)
			if exists(d + "/.git") {
				root = d
				break
			}
			d = dirname(d)
		}
		for w in walked { seen[w] = root }
		return root
	}

	/// Every folder over `big` megabytes under the roots that no row above covers, as deep as the walk sized it. One a process or a running
	/// claude session works in is listed under `large folders in use`, so nothing large is left out.
	/// A folder is split into its large children when two or more of them hold four fifths of it, when it is a place things are kept in rather than a thing,
	/// when git tracks files in it, and when a row above, or a process or session while the walk sized its children, has a part of it.
	func large(_ roots: [String], _ held: Set<String>, _ emit: Emit) {
		let least = big * 1024
		var kids: [String: [(kb: Int, path: String)]] = [:]
		for s in sizes {
			let k = whole(s.kb)
			if k >= least { kids[dirname(s.path), default: []].append((k, s.path)) }
		}
		let commands = lines(sh("ps", ["-axo", "command="]).out)
		let live = sessions()
		let ref = mark(DateComponents(day: -unused))
		defer { drop(ref) }
		var repos: [String: String] = [:]
		let kept = Set([projects] + [
			"/Library", "/Library/Application Support", "/Library/Caches", "/Library/Containers", "/Library/Group Containers", "/Library/Developer",
			"/.claude", "/.claude/projects", "/.slycbar", "/Documents", "/Desktop", "/Downloads", "/Movies", "/Music", "/Pictures", "/.cache", "/.local", "/.local/share", "/.config",
		].map { home + $0 } + roots + roots.flatMap { r in ["/T", "/C", "/X"].map { r + $0 } })
		let data: Set<String> = [home + "/Library/Application Support", home + "/Library/Containers", home + "/Library/Group Containers"]
		let never: Set<String> = [home + "/.Trash", home + "/Applications", home + "/Library/Mobile Documents"]
		let deep = active.filter { $0.utf8.dropFirst(home.utf8.count).filter { $0 == 47 }.count >= 3 }

		func visit(_ dir: String) {
			for c in (kids[dir] ?? []).sorted(by: { $0.kb != $1.kb ? $0.kb > $1.kb : before($0.path, $1.path) }) {
				let p = c.path, name = basename(p), slash = p + "/"
				if name == ".git" || never.contains(p) || hit(Work.bundles, name) || hit(Work.apple, name) || hit(Work.engine, p) { continue }
				if dir == home + "/Library", !Work.library.contains(name) { continue }
				if claimed.contains(where: { p == $0 || starts(slash, $0 + "/") }) { continue }
				var split = kept.contains(p) || (dir == projects && !exists(p + "/.git")) || claimed.contains { starts($0, slash) }
				if !split {
					let root = repo(p, &repos)
					split = root == p || (!root.isEmpty && tracked(p))
				}
				if split {
					visit(p)
					continue
				}
				let what = hit(Work.temp, dirname(dir)) ? "scratch folder of a claude session for \(basename(dir))"
					: hit(Work.temp, dir) ? "scratch folders of claude sessions for \(name)"
					: data.contains(dir) ? "application data of \(name), its settings and state go with it" : "\(name) in \(short(dir))"
				let own = access(dir, W_OK) == 0
				let inner = kids[p] ?? []
				var use = live.contains { p.contains("/" + $0) } ? "a claude session that runs owns it" : deep.first { starts(slash, $0 + "/") }.map { "a process or claude session works in \(short($0))" }
				if use == nil {
					let part = live.contains { exists(slash + $0) || exists(slash + $0 + ".jsonl") } ? "a claude session that runs has a part of it"
						: commands.contains { $0.contains(slash) } ? "a process runs from it"
						: held.contains { starts($0, slash) } ? "a process holds files in it"
						: active.contains { starts($0 + "/", slash) } ? "a process or claude session works in it" : nil
					if part != nil, hit(Work.temp, p) || (inner.count > 1 && inner.reduce(0) { $0 + $1.kb } * 5 >= c.kb * 4) {
						visit(p)
						continue
					}
					use = part
				}
				if let use {
					emit(row("data", "\(c.kb)", own ? "rm" : "run", own ? p : "sudo rm -rf " + quoted([p]), "\(what), in use, \(use)", "large folders in use"))
					continue
				}
				if hit(Work.temp, p) || (inner.count > 1 && inner.reduce(0) { $0 + $1.kb } * 5 >= c.kb * 4) {
					visit(p)
					continue
				}
				let aged = sh("find", [p, "-type", "f", "-newer", ref, "-print", "-quit"], limit: limit / 3)
				let recent = !aged.out.isEmpty
				let unread = !recent && aged.code > 128
				let age = recent ? "written in the last \(unused) days" : unread ? "too large to read its age in \(Int(limit / 3))s" : "nothing written for \(unused) days"
				emit(row("data", "\(c.kb)", own ? "rm" : "run", own ? p : "sudo rm -rf " + quoted([p]), "\(what), \(age), no process works in it", recent || unread ? "recent large folders" : "large folders"))
			}
		}
		for r in roots { visit(r) }
	}
}

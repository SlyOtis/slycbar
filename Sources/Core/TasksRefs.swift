import Foundation
import Kit

/// The remote and the base branch the work lands on, read from the project facts `remote` and `base`, else from git.
extension Tasks {
	private static func named(_ key: String) -> String? {
		(facts[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
	}

	/// The remote of the project: the fact `remote`, else the first remote of the repo, else "" for a repo with none (local).
	static var remote: String {
		if let given = named("remote") { return given }
		return git(["remote"]).out.split(separator: "\n").first.map(String.init) ?? ""
	}

	/// The default branch of a repo: what the remote's HEAD points at, else the checked out branch, else `main` or `master` when one exists.
	static func defaultBranch(of root: String) -> String {
		let remote = git(["remote"], root).out.split(separator: "\n").first.map(String.init) ?? ""
		if !remote.isEmpty {
			let prefix = "refs/remotes/\(remote)/"
			let head = git(["symbolic-ref", "-q", prefix + "HEAD"], root)
			if head.code == 0, head.out.hasPrefix(prefix) { return String(head.out.dropFirst(prefix.count)) }
		}
		let current = git(["branch", "--show-current"], root).out
		if !current.isEmpty { return current }
		return ["main", "master"].first { git(["rev-parse", "--verify", "-q", "refs/heads/" + $0], root).code == 0 } ?? "main"
	}

	/// The branch the work is based on and lands on: the fact `base`, else the one the remote's HEAD names, else the default branch.
	static var baseBranch: String {
		named("base") ?? defaultBranch(of: main)
	}

	/// The ref a task branch is measured against and landed on: the remote's copy of the base branch, or the base branch itself without a remote or before it was fetched.
	static var trunk: String {
		let remote = remote
		guard !remote.isEmpty, git(["rev-parse", "--verify", "-q", "refs/remotes/\(remote)/\(baseBranch)"]).code == 0 else { return baseBranch }
		return remote + "/" + baseBranch
	}

	/// Fetches the base branch from the remote; offline or without a remote it changes nothing.
	static func sync() {
		let remote = remote
		if !remote.isEmpty { git(["fetch", "-q", remote, baseBranch]) }
	}

	/// How many commits `ref` holds that `trunk` does not, nil when git cannot say (a missing ref).
	static func ahead(of base: String, _ ref: String) -> Int? {
		let ran = git(["rev-list", "--count", base + ".." + ref])
		return ran.code == 0 ? Int(ran.out) : nil
	}

	/// Cuts the working branch from the trunk when it does not exist yet; false when git refused.
	static func cut(_ branch: String) -> Bool {
		guard !exists(branch) else { return true }
		let made = git(["branch", "-q", branch, trunk])
		if made.code == 0 { Base.say("branch: \(branch) cut from \(trunk)") }
		return made.code == 0
	}
}

extension Tasks {
	/// True when the remote holds the branch; false without a remote.
	static func onRemote(_ branch: String) -> Bool {
		let remote = remote
		return !remote.isEmpty && git(["ls-remote", "--exit-code", "--heads", remote, branch]).code == 0
	}
}

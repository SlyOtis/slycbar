import Foundation
import Kit

extension Tasks {
	/// The light path of a size s task: the work is committed on the working branch, the gate runs once there, and the task is done. No tree, no Trace section, no serve loop.
	static func light(_ args: [String]) -> Int32 {
		guard args.count == 1 else { return Base.fail("usage: slyed tasks light <id>", 2) }
		let id = args[0]
		guard let file = find(id) else { return missing(id) }
		guard get(file, "size") == "s" else { return Base.fail("light: task \(id) is size \(get(file, "size").isEmpty ? "unset" : get(file, "size")), the light path is for size s; slyed tasks label \(id) <kind> <domain> s sets it", 3) }
		let branch = git(["branch", "--show-current"]).out
		guard branch == dev else { return Base.fail("light: the primary checkout is on \(branch.isEmpty ? "no branch" : branch), the commit of a size s task goes on \(dev)", 3) }
		guard dirty(main).isEmpty else { return Base.fail("light: \(main) has uncommitted changes, commit the work path scoped first", 3) }
		let head = git(["rev-parse", "HEAD"]).out
		var status = "passed"
		if !gating.isEmpty {
			guard let ran = locked("\(gating) in \((main as NSString).lastPathComponent)", { execute(main) }) else { return Base.fail("gate: another gate has held the lock for thirty minutes", 4) }
			status = ran.code == 0 ? "passed" : "failed"
			record(file, gating, ran.code, "code", head, ran.out, status)
			if !ran.out.isEmpty { Base.say(ran.out) }
			Base.say("gate: \(status), exit \(ran.code), at \(head.prefix(9)) on \(dev)")
			guard ran.code == 0 else { return retried(file) }
		}
		let made = changes(file, ["\(head)~1..\(head)"], dev)
		landed(file, [id])
		put(file, "status", "done")
		Base.say("task \(id): done on \(dev) at \(head.prefix(9)), \(made) changed files recorded, no tree and no serve")
		return 0
	}
}

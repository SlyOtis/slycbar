import Foundation

public enum Tools {
	public static func running() -> Bool {
		Base.alive(Int(State.feed("pid").body) ?? 0)
	}
}

import Foundation
import Store

/// What both installs build an app bundle with: its Info.plist, the products placed and signed, the icon, the slybar link and the .env values.
public enum Bundler {
	public static func info(_ fields: [(String, String)]) -> String {
		var body = ""
		for (key, value) in fields {
			body += "  <key>\(key)</key>" + (value.hasPrefix("<") ? value : "<string>\(value)</string>") + "\n"
		}
		return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\"><dict>\n" + body + "</dict></plist>\n"
	}

	public static func common(_ id: String, _ name: String, _ exe: String, _ type: String) -> [(String, String)] {
		[("CFBundleIdentifier", id), ("CFBundleName", name), ("CFBundleExecutable", exe), ("CFBundlePackageType", type), ("CFBundleShortVersionString", "1.0"),
			("CFBundleVersion", String(Int(Base.now))), ("CFBundleInfoDictionaryVersion", "6.0"), ("LSMinimumSystemVersion", "14.0")]
	}

	public static func place(_ product: String, _ target: String) -> Bool {
		let fm = FileManager.default
		try? fm.createDirectory(atPath: (target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		try? fm.removeItem(atPath: target)
		return (try? fm.copyItem(atPath: Base.here + "/.build/release/" + product, toPath: target)) != nil
	}

	public static let register = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
	public static let sign = "slyed"

	public static func icon(_ png: String, _ icns: String) {
		let set = Base.cache + "/icon.iconset"
		try? FileManager.default.removeItem(atPath: set)
		try? FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
		for size in [16, 32, 128, 256, 512] {
			Base.run("/usr/bin/sips", ["-z", String(size), String(size), png, "--out", set + "/icon_\(size)x\(size).png"])
			Base.run("/usr/bin/sips", ["-z", String(size * 2), String(size * 2), png, "--out", set + "/icon_\(size)x\(size)@2x.png"])
		}
		Base.run("/usr/bin/iconutil", ["-c", "icns", set, "-o", icns])
	}

	public static func shim() {
		let old = Base.home + "/.local/bin/slybar"
		try? FileManager.default.removeItem(atPath: old)
		try? FileManager.default.createSymbolicLink(atPath: old, withDestinationPath: Side.slycbar.bin)
	}

	public static func given() -> String {
		var given: [String: String] = [:]
		for line in Base.read(Base.here + "/.env").split(separator: "\n") {
			let pair = line.split(separator: "=", maxSplits: 1).map(String.init)
			if pair.count == 2, !pair[0].hasPrefix("#"), !pair[1].isEmpty {
				given[pair[0]] = pair[1]
			}
		}
		return given.keys.sorted().map { "<key>" + $0 + "</key><string>" + (given[$0] ?? "") + "</string>" }.joined()
	}

	/// A store a newer build has stepped further than this one knows is refused, so an older build is not installed over it.
	public static func refused() -> Int32? {
		guard let kept = Store(reading: Index.database), kept.version > (Store.cluster(Index.database) == nil ? Store.migrations.count : Store.tables.count) else { return nil }
		return Base.fail("install: \(Index.database) is at step \(kept.version) and this build knows \(Store.cluster(Index.database) == nil ? Store.migrations.count : Store.tables.count), a build with a lower store step is not installed")
	}
}

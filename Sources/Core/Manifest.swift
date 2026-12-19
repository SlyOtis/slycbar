import AudioToolbox
import Foundation
import Kit
import ImageIO

enum Manifest {
	static let kinds: [String: String] = [
		"png": "image", "jpg": "image", "jpeg": "image", "gif": "image", "webp": "image", "avif": "image", "heic": "image", "svg": "image", "ico": "image",
		"mp3": "audio", "wav": "audio", "ogg": "audio", "m4a": "audio", "aac": "audio", "flac": "audio", "aif": "audio", "aiff": "audio", "opus": "audio",
		"mp4": "video", "mov": "video", "webm": "video", "m4v": "video",
		"ttf": "font", "otf": "font", "woff": "font", "woff2": "font",
		"md": "markdown", "mdx": "markdown",
		"json": "data", "yaml": "data", "yml": "data", "toml": "data", "csv": "data", "xml": "data", "plist": "data",
	]

	static func get(_ folder: String) -> Json? {
		guard let walker = FileManager.default.enumerator(atPath: folder) else { return nil }
		var paths: [String] = []
		for case let path as String in walker {
			let name = (path as NSString).lastPathComponent
			if name.hasPrefix(".") || Index.skipped.contains(name) {
				walker.skipDescendants()
				continue
			}
			paths.append(path)
		}
		var files: [Json] = []
		var bytes = 0
		for path in paths.sorted() {
			var info = stat()
			guard stat(folder + "/" + path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { continue }
			let ext = (path as NSString).pathExtension.lowercased()
			let kind = kinds[ext] ?? (Parse.language(path) != nil ? "code" : "other")
			var entry: Json = ["path": path, "name": ext.isEmpty ? path : String(path.dropLast(ext.count + 1)), "bytes": Int(info.st_size), "kind": kind]
			let url = URL(fileURLWithPath: folder + "/" + path)
			if kind == "image", ext != "svg", let source = CGImageSourceCreateWithURL(url as CFURL, nil), let found = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
				entry["width"] = found[kCGImagePropertyPixelWidth]
				entry["height"] = found[kCGImagePropertyPixelHeight]
			}
			if kind == "audio" {
				var id: AudioFileID?
				if AudioFileOpenURL(url as CFURL, .readPermission, 0, &id) == noErr, let id {
					var seconds = 0.0
					var size = UInt32(MemoryLayout<Double>.size)
					if AudioFileGetProperty(id, kAudioFilePropertyEstimatedDuration, &size, &seconds) == noErr { entry["seconds"] = (seconds * 1000).rounded() / 1000 }
					var format = AudioStreamBasicDescription()
					size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
					if AudioFileGetProperty(id, kAudioFilePropertyDataFormat, &size, &format) == noErr {
						entry["rate"] = Int(format.mSampleRate)
						entry["channels"] = Int(format.mChannelsPerFrame)
					}
					AudioFileClose(id)
				}
			}
			bytes += Int(info.st_size)
			files.append(entry)
		}
		return ["folder": folder, "count": files.count, "bytes": bytes, "names": files.compactMap { $0["name"] as? String }.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }, "files": files] as Json
	}

	static func run(_ args: [String], _ here: String) -> Int32 {
		let given = args.first ?? "."
		guard let found = get(((given.hasPrefix("/") ? given : here + "/" + given) as NSString).standardizingPath) else { return Base.fail("index: cannot read \(given)", 1) }
		Base.say(Base.text(found))
		return 0
	}
}

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

final class Files: NSObject, WKURLSchemeHandler {
	func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
		guard let url = task.request.url, url.host == "file", let handle = FileHandle(forReadingAtPath: url.path) else {
			task.didFailWithError(URLError(.fileDoesNotExist))
			return
		}
		defer { handle.closeFile() }
		let size = handle.seekToEndOfFile()
		let type = UTType(filenameExtension: (url.path as NSString).pathExtension)?.preferredMIMEType ?? "application/octet-stream"
		var from: UInt64 = 0
		var to = size == 0 ? 0 : size - 1
		var status = 200
		var fields = ["Content-Type": type, "Accept-Ranges": "bytes"]
		if let range = task.request.value(forHTTPHeaderField: "Range"), range.hasPrefix("bytes="), size > 0 {
			let parts = range.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
			from = min(UInt64(parts.first ?? "") ?? 0, size - 1)
			to = min(parts.count > 1 ? UInt64(parts[1]) ?? size - 1 : size - 1, min(size - 1, from + 4194303))
			status = 206
			fields["Content-Range"] = "bytes \(from)-\(to)/\(size)"
		}
		handle.seek(toFileOffset: from)
		let data = size == 0 ? Data() : handle.readData(ofLength: Int(to - from + 1))
		fields["Content-Length"] = String(data.count)
		task.didReceive(HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: fields)!)
		task.didReceive(data)
		task.didFinish()
	}

	func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

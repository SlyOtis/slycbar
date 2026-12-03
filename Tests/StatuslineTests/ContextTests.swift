import Foundation
import Testing
@testable import Core

@Test func contextAndReports() throws {
	let fm = FileManager.default
	let fx = "/tmp/slycbar-context-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: fx) }
	try fm.createDirectory(atPath: fx, withIntermediateDirectories: true)
	let log = fx + "/s.jsonl"
	let rows = [
		"{\"type\":\"assistant\",\"message\":{\"usage\":{\"input_tokens\":10,\"cache_creation_input_tokens\":200,\"cache_read_input_tokens\":300000,\"output_tokens\":5}}}",
		"{\"type\":\"user\",\"message\":{\"content\":\"hi\"}}",
		"{\"type\":\"assistant\",\"isSidechain\":true,\"message\":{\"usage\":{\"input_tokens\":1,\"cache_creation_input_tokens\":1,\"cache_read_input_tokens\":999999,\"output_tokens\":5}}}",
		"{\"type\":\"assistant\",\"message\":{\"usage\":{\"input_tokens\":4,\"cache_creation_input_tokens\":96,\"cache_read_input_tokens\":450000,\"output_tokens\":5}}}",
	]
	try (rows.joined(separator: "\n") + "\n").write(toFile: log, atomically: true, encoding: .utf8)
	#expect(Context.size(log) == 450100)
	#expect(Context.size(fx + "/none.jsonl") == 0)
	#expect(Context.limit("context.compact") > Context.limit("context.clear"))
	#expect(Context.limit("context.clear") > 0)
	#expect(Reports.file("12", 3).hasSuffix("/12/reports/3.md"))
}

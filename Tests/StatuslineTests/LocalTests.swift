import Foundation
import Testing
import Kit
@testable import SlycbarCore

@Suite("Local")
struct LocalTests {
	@Test func aLoadedModelCarriesItsMemoryItsGpuShareAndWhenItUnloads() {
		let body = """
		{"models": [{"name": "qwen3:8b", "model": "qwen3:8b", "size": 8589934592, "size_vram": 6442450944, "context_length": 4096,
		"details": {"parameter_size": "8.2B", "quantization_level": "Q4_K_M"}, "expires_at": "2026-12-30T14:38:31.837531+01:00"}]}
		"""
		let found = Local.loaded(body: body)
		#expect(found.count == 1)
		#expect(found[0]["name"] as? String == "qwen3:8b")
		#expect(found[0]["kb"] as? Int == 8388608)
		#expect(found[0]["gpu"] as? Int == 75)
		#expect((found[0]["until"] as? NSNumber)?.intValue == 1798637911)
		#expect(found[0]["params"] as? String == "8.2B")
		#expect(Local.loaded(body: "{\"models\": []}").isEmpty)
		#expect(Local.loaded(body: "").isEmpty)
	}

	@Test func theModelsOnDiskAreCountedWithTheirSize() {
		let held = Local.held(body: "{\"models\": [{\"name\": \"a\", \"size\": 2048}, {\"name\": \"b\", \"size\": 1024}]}")
		#expect(held.count == 2)
		#expect(held.kb == 3)
	}

	@Test func aClientIsAProcessConnectedToThePortAndTheServerIsNot() {
		let lsof = "p1920\ncollama\nf12\nn127.0.0.1:11434->127.0.0.1:60001\np500\ncclaude\nf9\nn127.0.0.1:60001->127.0.0.1:11434\nf10\nn127.0.0.1:60002->127.0.0.1:11434\n"
		let found = Local.clients(lsof: lsof, port: "11434")
		#expect(found.count == 1)
		#expect(found[0].pid == "500")
		#expect(found[0].name == "claude")
	}

	@Test func unloadingAsksOllamaToKeepTheModelForNoTime() {
		let sent = Base.parse(String(decoding: Local.parting("qwen3:8b"), as: UTF8.self))
		#expect(sent?["model"] as? String == "qwen3:8b")
		#expect((sent?["keep_alive"] as? NSNumber)?.intValue == 0)
	}

	@Test func theHostIsOllamaHostWithoutSchemeAndWithThePort() {
		#expect(Local.host([:]) == "127.0.0.1:11434")
		#expect(Local.host(["OLLAMA_HOST": "http://0.0.0.0:8000"]) == "127.0.0.1:8000")
		#expect(Local.host(["OLLAMA_HOST": "192.168.1.5"]) == "192.168.1.5:11434")
	}
}

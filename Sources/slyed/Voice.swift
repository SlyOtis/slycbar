import AppKit
import AVFoundation

final class Voice: ObservableObject {
	static let model = "lfm3-audio:2b"

	@Published var recording = false
	@Published var status = ""
	var address: () -> String = { "" }
	var engine: AVAudioEngine?
	var file: AVAudioFile?
	var path = ""

	func start() {
		guard !recording else { return }
		recording = true
		status = ""
		AVCaptureDevice.requestAccess(for: .audio) { granted in
			DispatchQueue.main.async {
				guard self.recording else { return }
				guard granted else {
					self.recording = false
					self.status = "The microphone is not allowed to Slyed: System Settings, Privacy and Security, Microphone"
					return
				}
				self.begin()
			}
		}
	}

	func begin() {
		let engine = AVAudioEngine()
		let from = engine.inputNode.outputFormat(forBus: 0)
		guard from.sampleRate > 0, let to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false), let converter = AVAudioConverter(from: from, to: to) else {
			recording = false
			status = "No microphone input is available"
			return
		}
		let folder = cache + "/inspector"
		try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		let format = DateFormatter()
		format.dateFormat = "yyyyMMdd-HHmmss"
		let target = folder + "/voice-" + format.string(from: Date()) + ".wav"
		let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
		guard let written = try? AVAudioFile(forWriting: URL(fileURLWithPath: target), settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false) else {
			recording = false
			status = "The recording could not be written to " + folder
			return
		}
		engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: from) { buffer, _ in
			let room = AVAudioFrameCount(Double(buffer.frameLength) * 16000 / from.sampleRate) + 64
			guard let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room) else { return }
			var given = false
			var failed: NSError?
			converter.convert(to: out, error: &failed) { _, state in
				if given {
					state.pointee = .noDataNow
					return nil
				}
				given = true
				state.pointee = .haveData
				return buffer
			}
			if failed == nil, out.frameLength > 0 {
				try? written.write(from: out)
			}
		}
		do {
			try engine.start()
		} catch {
			engine.inputNode.removeTap(onBus: 0)
			recording = false
			status = "The microphone did not start: " + error.localizedDescription
			try? FileManager.default.removeItem(atPath: target)
			return
		}
		self.engine = engine
		file = written
		path = target
	}

	func stop(_ done: @escaping (String?) -> Void) {
		guard recording else {
			done(nil)
			return
		}
		recording = false
		engine?.inputNode.removeTap(onBus: 0)
		engine?.stop()
		engine = nil
		file = nil
		let target = path
		path = ""
		guard !target.isEmpty else {
			done(nil)
			return
		}
		let base = address()
		guard let url = URL(string: base + "/v1/audio/transcriptions"), let audio = FileManager.default.contents(atPath: target) else {
			try? FileManager.default.removeItem(atPath: target)
			status = "Ollama does not answer at " + base
			done(nil)
			return
		}
		status = "Transcribing"
		let boundary = "slyed-" + UUID().uuidString
		var body = Data()
		for (name, value) in [("model", Voice.model), ("language", "en"), ("response_format", "json"), ("temperature", "0")] {
			body.append(Data(("--" + boundary + "\r\nContent-Disposition: form-data; name=\"" + name + "\"\r\n\r\n" + value + "\r\n").utf8))
		}
		body.append(Data(("--" + boundary + "\r\nContent-Disposition: form-data; name=\"file\"; filename=\"" + (target as NSString).lastPathComponent + "\"\r\nContent-Type: audio/wav\r\n\r\n").utf8))
		body.append(audio)
		body.append(Data(("\r\n--" + boundary + "--\r\n").utf8))
		var request = URLRequest(url: url)
		request.httpMethod = "POST"
		request.timeoutInterval = 120
		request.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
		request.httpBody = body
		DispatchQueue.global().async {
			let ran = URLSession.shared.synchronous(request)
			try? FileManager.default.removeItem(atPath: target)
			var heard: String?
			var said = ""
			if let response = ran.response as? HTTPURLResponse, let data = ran.data {
				if response.statusCode != 200 {
					said = "Ollama refused the transcription: " + String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
				} else if let found = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let text = found["text"] as? String {
					heard = text.trimmingCharacters(in: .whitespacesAndNewlines)
				} else {
					said = "Ollama sent an unreadable transcription"
				}
			} else {
				said = "Ollama does not answer at " + base
			}
			DispatchQueue.main.async {
				self.status = said
				done(heard)
			}
		}
	}
}

extension URLSession {
	func synchronous(_ request: URLRequest) -> (data: Data?, response: URLResponse?) {
		let wait = DispatchSemaphore(value: 0)
		var out: (data: Data?, response: URLResponse?) = (nil, nil)
		dataTask(with: request) { data, response, _ in
			out = (data, response)
			wait.signal()
		}.resume()
		wait.wait()
		return out
	}
}

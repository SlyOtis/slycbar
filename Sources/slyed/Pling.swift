import AppKit
import SwiftUI
import AVKit
import CoreAudio

enum Pling {
	static let engine = AVAudioEngine()
	static let player = AVAudioPlayerNode()
	static let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
	static let notes: [String: [Double]] = ["draft": [392], "open": [440], "doing": [523.25], "staged": [587.33], "review": [659.25, 783.99], "testing": [698.46], "blocked": [440, 349.23], "done": [523.25, 659.25, 783.99], "question": [659.25, 880], "waiting": [587.33, 739.99]]

	static var meeting: Bool {
		var device = AudioDeviceID(0)
		var size = UInt32(MemoryLayout<AudioDeviceID>.size)
		var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
		guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return false }
		var running = UInt32(0)
		size = UInt32(MemoryLayout<UInt32>.size)
		address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
		return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr && running != 0
	}

	static func play(_ name: String) {
		guard !meeting, let notes = notes[name] else { return }
		let rate = format.sampleRate
		let step = Int(rate * 0.11)
		let tail = Int(rate * 0.5)
		let count = step * (notes.count - 1) + tail
		guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), let samples = buffer.floatChannelData?[0] else { return }
		buffer.frameLength = AVAudioFrameCount(count)
		for at in 0..<count { samples[at] = 0 }
		for (n, pitch) in notes.enumerated() {
			for at in 0..<tail {
				let time = Double(at) / rate
				let wave = sin(2 * .pi * pitch * time) + 0.25 * sin(4 * .pi * pitch * time)
				samples[n * step + at] += Float(0.09 * min(1, time / 0.012) * exp(-time * 9) * wave)
			}
		}
		if player.engine == nil {
			engine.attach(player)
			engine.connect(player, to: engine.mainMixerNode, format: format)
		}
		if !engine.isRunning {
			try? engine.start()
		}
		player.scheduleBuffer(buffer)
		player.play()
	}
}

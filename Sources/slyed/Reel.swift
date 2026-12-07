import AppKit
import SwiftUI
import AVKit

struct Reel: View {
	let path: String
	@State private var player = AVPlayer()

	var body: some View {
		VideoPlayer(player: player)
			.onAppear { player.replaceCurrentItem(with: AVPlayerItem(url: URL(fileURLWithPath: path))) }
			.onChange(of: path) { _, next in player.replaceCurrentItem(with: AVPlayerItem(url: URL(fileURLWithPath: next))) }
			.onDisappear { player.pause() }
	}
}

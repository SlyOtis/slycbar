import AppKit
import SwiftUI
import AVKit

struct Reel: NSViewRepresentable {
	let path: String

	func makeNSView(context: Context) -> AVPlayerView {
		let view = AVPlayerView()
		view.controlsStyle = .floating
		view.showsFullScreenToggleButton = true
		view.allowsMagnification = true
		view.allowsPictureInPicturePlayback = true
		view.player = AVPlayer(url: URL(fileURLWithPath: path))
		return view
	}

	func updateNSView(_ view: AVPlayerView, context: Context) {
		guard (view.player?.currentItem?.asset as? AVURLAsset)?.url.path != path else { return }
		view.player?.replaceCurrentItem(with: AVPlayerItem(url: URL(fileURLWithPath: path)))
	}

	static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
		view.player?.pause()
	}
}

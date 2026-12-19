import AppKit
import SwiftUI

final class Live: ObservableObject {
	@Published var cards: [Card] = []
	@Published var feeds: [Feed] = []
	@Published var focus: [String: String] = [:]
	@Published var repos: [String] = []
	@Published var trees: [String: String] = [:]
	@Published var commits: [Commit] = []
	@Published var moves: [Move] = []
}

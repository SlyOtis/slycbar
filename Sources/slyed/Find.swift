import AppKit
import SwiftUI

struct Find: Identifiable, Equatable {
	let id: Int
	let source: String
	let kind: String
	let title: String
	let url: String
	let link: String
	let image: String
	let score: Int
	let description: String
	let language: String
	let topics: [String]
	var mark: String
	let note: String
	let first: String
	let history: [Int]
	let growth: Double
}

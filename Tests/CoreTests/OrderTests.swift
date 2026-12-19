import Testing
@testable import Core
@testable import Kit

@Test func orderComposeKeepsTheWordsAloneWithoutAbout() {
	#expect(Order.compose("  build the thing \n", about: []) == "build the thing")
}

@Test func orderComposeListsWhatTheOrderPointsAt() {
	let text = Order.compose("build the thing", about: [(label: "Folder", value: "Sources/Core"), (label: "File", value: ""), (label: "Project", value: "slycbar")])
	#expect(text == "build the thing\n\nWhat the order points at:\n- Folder: Sources/Core\n- Project: slycbar")
}

@Test func orderSplitTakesTheAboutFlagsOut() {
	let parts = Order.split(["fix", "--about", "Folder: Sources/Core", "the", "--about", "File: a: b.swift", "bug"])
	#expect(parts.words == "fix the bug")
	#expect(parts.about.map(\.label) == ["Folder", "File"])
	#expect(parts.about.map(\.value) == ["Sources/Core", "a: b.swift"])
}

@Test func orderSplitDropsAnAboutWithoutALabel() {
	let parts = Order.split(["fix", "--about", "nothing", "it"])
	#expect(parts.words == "fix it")
	#expect(parts.about.isEmpty)
}

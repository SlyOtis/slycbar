// swift-tools-version: 6.0
import PackageDescription

let package = Package(
	name: "slycbar",
	platforms: [.macOS(.v14)],
	products: [
		.executable(name: "slycbar", targets: ["slycbar"]),
		.executable(name: "slycbarapp", targets: ["slycbarapp"]),
		.executable(name: "widget", targets: ["widget"]),
	],
	dependencies: [
		.package(url: "git@github.com:SlyOtis/slycore.git", from: "1.0.0"),
	],
	targets: [
		.target(name: "Statusline", dependencies: [.product(name: "Store", package: "slycore")]),
		.target(name: "Space"),
		.target(name: "SlycbarCore", dependencies: [.product(name: "Kit", package: "slycore"), "Space", .product(name: "Store", package: "slycore")]),
		.executableTarget(name: "slycbar", dependencies: ["Statusline", "Space", "SlycbarCore"]),
		.target(name: "tray", dependencies: [.product(name: "Store", package: "slycore"), .product(name: "Chrome", package: "slycore")]),
		.executableTarget(name: "slycbarapp", dependencies: ["tray", .product(name: "Store", package: "slycore")]),
		.executableTarget(name: "widget", swiftSettings: [.unsafeFlags(["-application-extension"])], linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]),
		.testTarget(name: "StatuslineTests", dependencies: ["Statusline", "Space", "SlycbarCore", .product(name: "Store", package: "slycore"), .product(name: "Kit", package: "slycore"), "slycbar"]),
	],
	swiftLanguageModes: [.v5]
)

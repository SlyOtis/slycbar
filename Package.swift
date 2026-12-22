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
	targets: [
		.target(name: "Store"),
		.target(name: "Kit", dependencies: ["Store"]),
		.target(name: "Chrome"),
		.testTarget(name: "KitTests", dependencies: ["Kit", "Store"]),
		.target(name: "Statusline", dependencies: ["Store"]),
		.target(name: "Space"),
		.target(name: "SlycbarCore", dependencies: ["Kit", "Space", "Store"]),
		.executableTarget(name: "slycbar", dependencies: ["Statusline", "Space", "SlycbarCore"]),
		.target(name: "tray", dependencies: ["Store", "Chrome"]),
		.executableTarget(name: "slycbarapp", dependencies: ["tray", "Store"]),
		.executableTarget(name: "widget", swiftSettings: [.unsafeFlags(["-application-extension"])], linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]),
		.testTarget(name: "StatuslineTests", dependencies: ["Statusline", "Space", "SlycbarCore", "Store", "Kit", "tray", "slycbar"]),
	],
	swiftLanguageModes: [.v5]
)

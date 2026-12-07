import AppKit
import SwiftUI

struct Entry {
	let name: String
	let languages: [String: String]
	let check: String
	let install: String
	let run: String
	let options: [String: Any]?

	init?(_ json: [String: Any]) {
		guard let name = json["name"] as? String, let languages = json["languages"] as? [String: String], let check = json["check"] as? String, let install = json["install"] as? String, let run = json["run"] as? String else { return nil }
		self.name = name
		self.languages = languages
		self.check = check
		self.install = install
		self.run = run
		options = json["options"] as? [String: Any]
	}
}

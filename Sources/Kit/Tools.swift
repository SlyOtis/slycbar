import Foundation
import Store

public enum Tools {
	public static let defaults: Json = ["font": "Liga Roboto Mono", "ligatures": true, "smoothing": true, "traces": true, "accent": "#b4632f", "read": "#56a8f5", "edited": "#ef8221", "wrote": "#6aab73",
		"context.compact": 400000.0, "context.clear": 150000.0, "agents": true, "meters": true, "stats": true, "warp": true, "chat": true, "graph": false, "drawing": false, "hide.answered": true, "sounds": true, "idle.ask": 30.0, "width": 214.0, "scale": 1.1, "split.preview": 0.5, "split.sides": 0.5, "split.review": 0.5, "split.board": 0.5, "zoom": 1.2, "accept": "cmd+return", "reject": "opt+return", "ask": "ctrl+return",
		"bare": false, "workers": 3.0, "claude.program": "claude", "model.judge": "haiku", "model.planner": "haiku,sonnet,opus", "model.lead": "haiku,sonnet,opus", "model.tester": "haiku,sonnet,opus", "model.worker": "haiku,sonnet,opus", "model.reviewer": "haiku,sonnet,opus", "ollama.address": "http://127.0.0.1:11434", "ollama.context": 32768.0,
		"timeout.planner": 10.0, "timeout.lead": 10.0, "timeout.tester": 10.0, "timeout.worker": 60.0, "timeout.reviewer": 15.0, "timeout.grace": 30.0, "loop.sendbacks": 5.0, "loop.runs": 0.0,
		"memory.owner": "Martin Ottersland", "memory.jobs": 6.0, "memory.batch": 12.0, "memory.roots": Base.home + "/Projects", "memory.state": Base.claude + "/state/memory", "memory.table": false,
		"vectors": true, "vectors.address": "http://127.0.0.1:11434", "vectors.model": "nomic-embed-text", "vectors.memory": true, "vectors.tasks": false, "vectors.symbols": false, "vectors.design": false]

	public static func standard(_ key: String) -> Any? {
		defaults[key] ?? (key.hasPrefix("zoom.code.") || key.hasPrefix("zoom.preview.") ? 1.0 as Any? : key.hasPrefix("split.") ? 0.5 as Any? : nil)
	}

	public static func stored(_ key: String) -> String? {
		Index.open()?.rows("SELECT value FROM settings WHERE key = ?", [key]).first?.text(0)
	}

	public static func text(_ key: String) -> String {
		stored(key).flatMap { $0.isEmpty ? nil : $0 } ?? defaults[key] as? String ?? ""
	}

	public static func number(_ key: String) -> Double {
		stored(key).flatMap { Double($0) } ?? defaults[key] as? Double ?? 0
	}

	public static func flag(_ key: String) -> Bool {
		stored(key).map { $0 == "true" } ?? defaults[key] as? Bool ?? false
	}
}

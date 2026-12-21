import Foundation
import Store
import Testing
@testable import Core
@testable import Kit

func parse(_ path: String, _ text: String) -> Parsed {
	Parse.run(path, Data(text.utf8))
}

func names(_ parsed: Parsed, _ kind: String) -> [String] {
	parsed.symbols.filter { $0.kind == kind }.map { ($0.container.map { $0 + "." } ?? "") + $0.name }
}

@Test func goDeclarationsAndImports() {
	let parsed = parse("internal/handler/a.go", """
	package handler

	import (
		"fmt"
		db "example.com/app/internal/db"
	)
	import "os"

	// func Commented() {}
	const (
		Alpha = 1
		beta  = 2
	)

	type Server struct {
		name string
	}

	func (s *Server) Start() error {
		return nil
	}

	func Build(x int) string {
		s := "func Fake() {}"
		return s
	}
	""")
	#expect(names(parsed, "package") == ["handler"])
	#expect(names(parsed, "function") == ["Build"])
	#expect(names(parsed, "method") == ["Server.Start"])
	#expect(names(parsed, "type") == ["Server"])
	#expect(names(parsed, "const") == ["Alpha", "beta"])
	#expect(parsed.symbols.first { $0.name == "Build" }?.exported == true)
	#expect(parsed.symbols.first { $0.name == "beta" }?.exported == false)
	let start = parsed.symbols.first { $0.name == "Start" }
	#expect(start?.line == 19 && start?.end == 21)
	#expect(parsed.imports.map(\.raw) == ["fmt", "example.com/app/internal/db", "os"])
}

@Test func typescriptAndVue() {
	let ts = parse("web/src/a.ts", """
	import { ref } from 'vue'
	import type { Foo } from "./foo"
	export * from './bar'
	const lazy = () => import('./lazy')
	export function load(id: string) {
		function inner() {}
		return id
	}
	export const useStore = defineStore('s', () => {
		const local = 1
		return {}
	})
	export const LIMIT = 5
	export class Repo {
		private secret = 1
		async fetch(id: string) {}
	}
	// function ghost() {}
	""")
	#expect(names(ts, "function") == ["lazy", "load"])
	#expect(names(ts, "const").contains("useStore"))
	#expect(!names(ts, "function").contains("inner"))
	#expect(!names(ts, "const").contains("local"))
	#expect(names(ts, "const").contains("LIMIT"))
	#expect(names(ts, "method") == ["Repo.fetch"])
	#expect(!names(ts, "function").contains("ghost"))
	#expect(Set(ts.imports.map(\.raw)) == ["vue", "./foo", "./bar", "./lazy"])

	let vue = parse("web/src/page_actions.vue", """
	<template>
	  <MarButton @click="save(1)">{{ label }}</MarButton>
	</template>
	<script setup lang="ts">
	import { ref } from 'vue'
	import MarButton from './MarButton.vue'
	function save(n: number) {}
	</script>
	""")
	#expect(names(vue, "component") == ["PageActions"])
	#expect(names(vue, "function") == ["save"])
	#expect(vue.imports.map(\.raw) == ["vue", "./MarButton.vue"])
	let view = String(decoding: vue.view, as: UTF8.self)
	#expect(view.contains("MarButton") && view.contains("save(1)") && view.contains("label"))
}

@Test func swiftDeclarations() {
	let parsed = parse("Sources/Core/A.swift", """
	import Foundation
	@testable import Core

	public struct Box {
		static let size = 3
		private var hidden = 1
		func open() -> Int {
			let inner = 2
			func nested() {}
			return inner
		}
		init(a: Int) {}
	}

	extension Box {
		func shut() {}
	}

	protocol Shape {
		func area() -> Double
	}

	func free(_ x: Int) {}
	let top = "func Fake() {}"
	""")
	#expect(Set(parsed.imports.map(\.raw)) == ["Foundation", "Core"])
	#expect(names(parsed, "type") == ["Box", "Box", "Shape"])
	#expect(names(parsed, "method").contains("Box.open") && names(parsed, "method").contains("Box.shut") && names(parsed, "method").contains("Box.init"))
	#expect(names(parsed, "method").contains("Shape.area"))
	#expect(!names(parsed, "function").contains("nested"))
	#expect(names(parsed, "function") == ["free"])
	#expect(names(parsed, "const").contains("Box.size"))
	#expect(!names(parsed, "const").contains("Box.inner"))
	#expect(names(parsed, "const").contains("top"))
	#expect(parsed.symbols.first { $0.name == "hidden" }?.exported == false)
	#expect(parsed.symbols.first { $0.name == "open" }?.end == 11)
}

@Test func rustDeclarationsAndUses() {
	let parsed = parse("src/lib.rs", """
	use std::collections::HashMap;
	use crate::store::{Db, query::Run};
	mod store;

	pub struct Index { id: u32 }

	impl<T> Index<T> {
		pub fn new() -> Self { Index }
		fn hidden(&self) {}
	}

	impl Display for Index {
		fn fmt(&self) {}
	}

	pub const LIMIT: usize = 3;
	const RAW: &str = r#"fn fake() {}"#;
	pub async fn run() {}
	macro_rules! shout { () => {} }
	""")
	#expect(Set(parsed.imports.map(\.raw)) == ["std::collections::HashMap", "crate::store::Db", "crate::store::query::Run", "mod store"])
	#expect(names(parsed, "type") == ["Index"])
	#expect(names(parsed, "method") == ["Index.new", "Index.hidden", "Index.fmt"])
	#expect(names(parsed, "function") == ["run", "shout"])
	#expect(names(parsed, "const") == ["LIMIT", "RAW"])
	#expect(parsed.symbols.first { $0.name == "hidden" }?.exported == false)
}

@Test func sqlAndShell() {
	let sql = parse("database/base/V1__a.sql", """
	-- CREATE TABLE ghost (id int);
	CREATE TABLE IF NOT EXISTS public.employee (
		id uuid primary key
	);
	CREATE OR REPLACE FUNCTION claimius.get_thing(x int) RETURNS int AS $$
	BEGIN
		RETURN 1;
	END;
	$$ LANGUAGE plpgsql;
	CREATE VIEW v_people AS SELECT * FROM employee;
	""")
	#expect(names(sql, "table") == ["public.employee"])
	#expect(names(sql, "sql_function") == ["claimius.get_thing"])
	#expect(names(sql, "view") == ["v_people"])
	#expect(sql.symbols.first { $0.name == "employee" }?.end == 4)
	#expect(sql.symbols.first { $0.name == "get_thing" }?.end == 9)

	let shell = parse("scripts/run.sh", """
	#!/bin/bash
	source ./lib.sh
	# build() { }
	build() {
		echo "x () {"
	}
	function deploy-it {
		:
	}
	""")
	#expect(names(shell, "function") == ["build", "deploy-it"])
	#expect(shell.imports.map(\.raw) == ["./lib.sh"])

	let nested = parse("scripts/hurl.sh", """
	count="$(grep -cE '^(GET|POST) ' "$file")"
	cat <<'EOF'
	it's "open
	EOF
	size=$(wc -c < "$file" | tr -d ' ')
	out="$(run_one "$file")"
	bash "$here/lib.sh" do_thing
	""")
	let view = String(decoding: nested.view, as: UTF8.self).components(separatedBy: "\n")
	#expect(view[2].trimmingCharacters(in: .whitespaces).isEmpty)
	#expect(view[5].contains("run_one"))
	#expect(view[6].contains("do_thing"))
	#expect(nested.imports.map(\.raw) == ["$here/lib.sh"])
}

@Test func indexResolvesMembersAndShellCalls() throws {
	let fm = FileManager.default
	let root = NSTemporaryDirectory() + "slycbar-members-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: root) }
	func put(_ path: String, _ text: String) {
		try? fm.createDirectory(atPath: (root + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		fm.createFile(atPath: root + "/" + path, contents: Data(text.utf8))
	}
	put("web/a.ts", "export function value() { return 1 }\n")
	put("web/b.ts", "export const y = (globalThis as any).value\n")
	put("web/c.ts", "import * as a from './a'\nexport const z = a.value()\n")
	put("web/d.ts", "export class Box {\n\tcount() { return 1 }\n}\n")
	put("web/e.ts", "export const n = (b: any) => b.count()\n")
	put("scripts/lib.sh", "do_thing() {\n\techo x\n}\nusage() {\n\techo lib\n}\n\"$@\"\n")
	put("scripts/other.sh", "usage() {\n\techo other\n}\n")
	put("scripts/run.sh", "here=\"$(dirname \"$0\")\"\nsource \"$here/lib.sh\"\nout=\"$(do_thing)\"\nbash \"$here/lib.sh\" usage\n")

	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	defer {
		try? fm.removeItem(atPath: root + "-db")
	}
	_ = try #require(Index.refresh(root, full: true))
	let store = try #require(Index.open())
	func target(_ path: String, _ name: String) -> [String] {
		store.rows("SELECT coalesce(t.path, '-') FROM refs r JOIN files f ON f.id = r.file_id LEFT JOIN symbols s ON s.id = r.symbol_id LEFT JOIN files t ON t.id = s.file_id WHERE f.path = ? AND r.name = ? ORDER BY r.line", [path, name]).map { $0.text(0) }
	}
	#expect(target("web/b.ts", "value") == ["-"])
	#expect(target("web/c.ts", "value") == ["web/a.ts"])
	#expect(target("web/e.ts", "count") == ["web/d.ts"])
	#expect(target("scripts/run.sh", "do_thing") == ["scripts/lib.sh"])
	#expect(target("scripts/run.sh", "usage") == ["scripts/lib.sh"])
	let unused = store.rows("SELECT s.name FROM symbol_uses u JOIN symbols s ON s.id = u.symbol_id JOIN files f ON f.id = s.file_id WHERE u.unused = 1 AND f.path = 'scripts/lib.sh'")
	#expect(unused.isEmpty)
}

@Test func storeMigratesOnce() throws {
	let dir = NSTemporaryDirectory() + "slycbar-store-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let path = dir + "/x.db"
	let first = try #require(Store(path, postgres: false))
	#expect(first.version == Store.migrations.count)
	let project = first.rows("INSERT INTO projects (root, state, at) VALUES ('/x', '', '2026-01-01T00:00:00Z') RETURNING id").first?.int(0) ?? 0
	#expect(first.exec("INSERT INTO files (project_id, path, language, hash, size, mtime, lines, indexed_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)", [project, "a.go", "go", "h", 1, 2.5, 3, "t"]))
	#expect(first.rows("SELECT path, mtime FROM files").first?.text(0) == "a.go")
	let more = Store.migrations + ["CREATE TABLE extra (id INTEGER PRIMARY KEY, title TEXT NOT NULL)"]
	let second = try #require(Store(path, migrations: more, postgres: false))
	#expect(second.version == more.count)
	#expect(second.rows("SELECT count(*) FROM files").first?.int(0) == 1)
	#expect(Store(path, migrations: [], postgres: false) == nil)
}

@Test func indexOpensOneStorePerPathWhenManyAsk() throws {
	let dir = NSTemporaryDirectory() + "slycbar-open-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let path = dir + "/a/slycbar.db"
	let other = dir + "/b/slycbar.db"
	let lock = NSLock()
	var opened: [Store?] = []
	DispatchQueue.concurrentPerform(iterations: 8) { _ in
		let store = Index.open(path)
		lock.lock()
		opened.append(store)
		lock.unlock()
	}
	let first = try #require(opened.first ?? nil)
	#expect(opened.count == 8 && opened.allSatisfy { $0 === first })
	let second = try #require(Index.open(other))
	#expect(second !== first)
	#expect(Index.open(path) === first)
}

@Test func indexRunsFindsAndRefreshes() throws {
	let fm = FileManager.default
	let root = NSTemporaryDirectory() + "slycbar-index-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: root) }
	func put(_ path: String, _ text: String) {
		try? fm.createDirectory(atPath: (root + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		fm.createFile(atPath: root + "/" + path, contents: Data(text.utf8))
	}
	put("go.mod", "module example.com/app\n\ngo 1.22\n")
	put("internal/db/db.go", "package db\n\nfunc GetThing() int { return 1 }\n")
	put("cmd/main.go", "package main\n\nimport \"example.com/app/internal/db\"\n\nfunc main() {\n\t_ = db.GetThing()\n}\n")
	put("web/a.ts", "import { x } from './b'\nexport const y = x\n")
	put("web/b.ts", "export const x = 1\n")
	put("node_modules/skip/index.js", "export const skipped = 1\n")

	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	defer {
		try? fm.removeItem(atPath: root + "-db")
	}
	let first = try #require(Index.refresh(root))
	#expect(first.files == 5 && first.added == 5 && first.created)
	let store = try #require(Index.open())
	let own = Index.project(store, root) ?? 0
	let defs = store.rows("SELECT f.path FROM symbols s JOIN files f ON f.id = s.file_id WHERE s.name = 'GetThing' AND f.project_id = \(own)")
	#expect(defs.map { $0.text(0) } == ["internal/db/db.go"])
	let refs = store.rows("SELECT f.path, r.line, r.symbol_id IS NOT NULL FROM refs r JOIN files f ON f.id = r.file_id WHERE r.name = 'GetThing' AND f.project_id = \(own)")
	#expect(refs.map { $0.text(0) + ":" + String($0.int(1)) } == ["cmd/main.go:6"])
	#expect(refs.first?.int(2) == 1)
	let goImport = store.rows("SELECT to_dir FROM imports i JOIN files f ON f.id = i.file_id WHERE f.path = 'cmd/main.go' AND f.project_id = \(own)")
	#expect(goImport.first?.text(0) == "internal/db")
	let tsImport = store.rows("SELECT t.path FROM imports i JOIN files f ON f.id = i.file_id JOIN files t ON t.id = i.to_file_id WHERE f.path = 'web/a.ts' AND f.project_id = \(own)")
	#expect(tsImport.first?.text(0) == "web/b.ts")
	func counts(_ sql: String) -> [Int] {
		guard let row = store.rows(sql).first else { return [] }
		return row.indices.map { row.int($0) }
	}
	#expect(counts("SELECT u.refs, u.files, u.callers, u.outside FROM symbol_uses u JOIN symbols s ON s.id = u.symbol_id WHERE s.name = 'GetThing' AND s.file_id IN (SELECT id FROM files WHERE project_id = \(own))") == [1, 1, 1, 1])
	#expect(counts("SELECT u.importers, u.used_by, u.refs_in FROM file_uses u JOIN files f ON f.id = u.file_id WHERE f.path = 'internal/db/db.go' AND f.project_id = \(own)") == [1, 1, 1])
	#expect(counts("SELECT used_by, refs_in, importers, files FROM dir_uses WHERE dir = 'internal' AND project_id = \(own)") == [1, 1, 1, 1])
	#expect(counts("SELECT count(*) FROM file_links l JOIN files a ON a.id = l.from_id JOIN files b ON b.id = l.to_id WHERE a.path = 'web/a.ts' AND a.project_id = \(own) AND b.path = 'web/b.ts' AND l.imports = 1") == [1])

	let again = try #require(Index.refresh(root))
	#expect(again.added == 0 && again.changed == 0 && again.removed == 0)

	put("internal/db/db.go", "package db\n\nfunc GetThing() int { return 1 }\n\nfunc GetOther() int { return GetThing() }\n")
	put("web/c.ts", "export const z = 1\n")
	let third = try #require(Index.refresh(root))
	#expect(third.changed == 1 && third.added == 1)
	let more = store.rows("SELECT f.path, r.line FROM refs r JOIN files f ON f.id = r.file_id WHERE r.name = 'GetThing' AND f.project_id = \(own) ORDER BY f.path, r.line")
	#expect(more.map { $0.text(0) + ":" + String($0.int(1)) } == ["cmd/main.go:6", "internal/db/db.go:5"])
	#expect(counts("SELECT u.refs, u.files, u.callers, u.outside FROM symbol_uses u JOIN symbols s ON s.id = u.symbol_id WHERE s.name = 'GetThing' AND s.file_id IN (SELECT id FROM files WHERE project_id = \(own))") == [2, 2, 2, 1])
	#expect(counts("SELECT u.calls FROM symbol_uses u JOIN symbols s ON s.id = u.symbol_id WHERE s.name = 'GetOther' AND s.file_id IN (SELECT id FROM files WHERE project_id = \(own))") == [1])

	put("cmd/main.go", "package main\n\nfunc main() {\n\t_ = GetOther()\n}\n")
	_ = try #require(Index.refresh(root))
	let late = store.rows("SELECT f.path FROM refs r JOIN files f ON f.id = r.file_id WHERE r.name = 'GetOther' AND f.project_id = \(own)")
	#expect(late.map { $0.text(0) } == ["cmd/main.go"])
	try fm.removeItem(atPath: root + "/web/c.ts")
	let last = try #require(Index.refresh(root))
	#expect(last.removed == 1)
}

@Test func swiftRefsStayInTheirTarget() throws {
	let fm = FileManager.default
	let root = NSTemporaryDirectory() + "slycbar-targets-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: root) }
	func put(_ path: String, _ text: String) {
		try? fm.createDirectory(atPath: (root + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		fm.createFile(atPath: root + "/" + path, contents: Data(text.utf8))
	}
	put("Sources/Alpha/A.swift", "func alphaOnly() {}\nfunc alphaViaImport() {}\n")
	put("Sources/Beta/B.swift", "func betaRun() {\n\talphaOnly()\n\tbetaDeep()\n}\n")
	put("Sources/Beta/Deep/D.swift", "func betaDeep() {}\n")
	put("Sources/Gamma/G.swift", "import Alpha\n\nfunc gammaRun() {\n\talphaViaImport()\n}\n")

	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	_ = try #require(Index.refresh(root, full: true))
	let store = try #require(Index.open())
	func target(_ path: String, _ name: String) -> [String] {
		store.rows("SELECT coalesce(t.path, '-') FROM refs r JOIN files f ON f.id = r.file_id LEFT JOIN symbols s ON s.id = r.symbol_id LEFT JOIN files t ON t.id = s.file_id WHERE f.path = ? AND r.name = ? ORDER BY r.line", [path, name]).map { $0.text(0) }
	}
	#expect(target("Sources/Beta/B.swift", "alphaOnly") == ["-"])
	#expect(target("Sources/Beta/B.swift", "betaDeep") == ["Sources/Beta/Deep/D.swift"])
	#expect(target("Sources/Gamma/G.swift", "alphaViaImport") == ["Sources/Alpha/A.swift"])
}

@Test func manifestDependencies() {
	let mod = parse("go.mod", "module example.com/app\n\ngo 1.22\n\nrequire github.com/labstack/echo/v4 v4.12.0\n\nrequire (\n\tgithub.com/uptrace/bun v1.2.5 // indirect\n)\n")
	#expect(mod.deps.map { "\($0.name)@\($0.version):\($0.line)" } == ["github.com/labstack/echo/v4@v4.12.0:5", "github.com/uptrace/bun@v1.2.5:8"])
	let npm = parse("web/package.json", "{\n  \"name\": \"web\",\n  \"dependencies\": {\n    \"vue\": \"^3.5.0\"\n  },\n  \"devDependencies\": {\n    \"vite\": \"6.0.1\"\n  }\n}\n")
	#expect(npm.deps.map { "\($0.name)@\($0.version):\($0.line)" } == ["vue@^3.5.0:4", "vite@6.0.1:7"])
	let cargo = parse("Cargo.toml", "[package]\nname = \"tool\"\n\n[dependencies]\nserde = { version = \"1.0\", features = [\"derive\"] }\nanyhow = \"1\"\n")
	#expect(cargo.deps.map { "\($0.name)@\($0.version)" } == ["serde@1.0", "anyhow@1"])
	let swift = parse("Package.swift", "let package = Package(name: \"x\", dependencies: [\n\t.package(url: \"https://github.com/ChimeHQ/SwiftTreeSitter\", from: \"0.25.0\"),\n\t.package(url: \"https://github.com/tree-sitter/tree-sitter-go.git\", exact: \"0.23.1\"),\n])\n")
	#expect(swift.deps.map { "\($0.name)@\($0.version):\($0.line)" } == ["SwiftTreeSitter@0.25.0:2", "tree-sitter-go@0.23.1:3"])
}

@Test func importUsesAndSharedLiterals() {
	let go = parse("internal/a.go", """
	package a

	import (
		"os"
		"github.com/labstack/echo/v4"
		db "example.com/app/internal/db"
	)

	func Run() {
		e := echo.New()
		e.Use(echo.Logger())
		key := os.Getenv("NIMP_TOKEN")
		_ = db.Open(key, 3600, "it's here")
	}
	""")
	#expect(go.imports.map(\.uses) == [1, 2, 1])
	#expect(go.literals.map { "\($0.kind):\($0.value):\($0.line)" } == ["string:NIMP_TOKEN:12", "number:3600:13", "string:it's here:13"])
	let ts = parse("web/src/b.ts", """
	import {
		ref,
		computed as made,
	} from 'vue'
	import Thing from './thing'
	// const skipped = 'comment'
	const a = ref(1)
	const b = made(() => a.value + ref(2))
	export const c = new Thing('vue')
	""")
	#expect(ts.imports.map(\.uses) == [3, 1])
	#expect(ts.literals.map(\.value) == ["vue"])
}

@Test func docsListHeadings() {
	let found = Docs.headings("""
	---
	title: x
	---
	# One
	text
	## Two ##
	```
	# not a heading
	```
	Three
	=====
	#hashtag
	Four
	----
	- item
	---
	""")
	#expect(found.map { "\($0.level):\($0.line):\($0.text)" } == ["1:4:One", "2:6:Two", "1:10:Three", "2:13:Four"])
}

@Test func indexRecordsGeneratedAndDocDrift() throws {
	let fm = FileManager.default
	let root = NSTemporaryDirectory() + "slycbar-docs-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: root) }
	func put(_ path: String, _ text: String) {
		try? fm.createDirectory(atPath: (root + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		fm.createFile(atPath: root + "/" + path, contents: Data(text.utf8))
	}
	put("docs/api.md", "<!-- GENERATED by scripts/render.py from data/*.yaml. Do not edit by hand. -->\n# API\n")
	put("docs/own.md", "# Own\n")
	put("docs/guide.md", "Run `src/b.go` and `Helper()`, then `missing/none.go` and see [own](../docs/own.md).\n```\n`src/ignored.go`\n```\n")
	put("gen/a.go", "// Code generated by tool. DO NOT EDIT.\npackage gen\n")
	put("src/b.go", "package src\n\nfunc Helper() int { return 1 }\n")
	put("src/ignored.go", "package src\n")

	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	_ = try #require(Index.refresh(root, full: true))
	let store = try #require(Index.open())
	let project = try #require(Index.project(store, root))
	let marked = store.rows("SELECT path, generated FROM files WHERE project_id = ? AND generated != '' ORDER BY path", [project])
	#expect(marked.map { $0.text(0) } == ["docs/api.md", "gen/a.go"])
	#expect(marked.map { $0.text(1) } == ["GENERATED by scripts/render.py from data/*.yaml. Do not edit by hand.", "Code generated by tool. DO NOT EDIT."])
	#expect(Parse.generated(Array("package x\n// @generated\n".utf8)) == "@generated")
	#expect(Parse.generated(Array("# a generated list of words\n".utf8)).isEmpty)

	#expect(Docs.baseline(root) == 0)
	let kept = store.rows("SELECT doc, kind, target FROM doc_baselines WHERE project_id = ? ORDER BY doc, kind, target", [project])
	#expect(kept.map { $0.text(0) + " " + $0.text(1) + " " + $0.text(2) } == ["docs/guide.md path docs/own.md", "docs/guide.md path src/b.go", "docs/guide.md symbol Helper"])
	#expect(Docs.stale(store, project, root).found.isEmpty)

	put("src/b.go", "package src\n\nfunc Renamed() int { return 1 }\n")
	try fm.removeItem(atPath: root + "/docs/own.md")
	_ = try #require(Index.refresh(root))
	let drifted = Docs.stale(store, project, root)
	#expect(drifted.total == 3)
	#expect(drifted.found.map { $0.text(3) + ":" + $0.text(6) }.sorted() == ["Helper:gone", "docs/own.md:gone", "src/b.go:changed"])
}

@Test func manifestListsFolderFiles() throws {
	let fm = FileManager.default
	let root = NSTemporaryDirectory() + "slycbar-manifest-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: root) }
	try fm.createDirectory(atPath: root + "/pack/.hidden", withIntermediateDirectories: true)
	try fm.createDirectory(atPath: root + "/pack/node_modules", withIntermediateDirectories: true)
	fm.createFile(atPath: root + "/pack/one.png", contents: Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="))
	fm.createFile(atPath: root + "/pack/node_modules/skip.js", contents: Data("x".utf8))
	fm.createFile(atPath: root + "/pack/.hidden/skip.txt", contents: Data("x".utf8))
	fm.createFile(atPath: root + "/pack/notes.md", contents: Data("# n\n".utf8))
	fm.createFile(atPath: root + "/pack/run.sh", contents: Data("echo\n".utf8))
	func le(_ value: Int, _ size: Int) -> [UInt8] { (0..<size).map { UInt8((value >> (8 * $0)) & 255) } }
	let wav = Array("RIFF".utf8) + le(36 + 16000, 4) + Array("WAVEfmt ".utf8) + le(16, 4) + le(1, 2) + le(1, 2) + le(8000, 4) + le(16000, 4) + le(2, 2) + le(16, 2) + Array("data".utf8) + le(16000, 4) + [UInt8](repeating: 0, count: 16000)
	fm.createFile(atPath: root + "/pack/tick.wav", contents: Data(wav))

	let found = try #require(Manifest.get(root + "/pack"))
	let files = try #require(found["files"] as? [Json])
	#expect(found["names"] as? [String] == ["notes", "one", "run", "tick"])
	#expect(files.map { $0["kind"] as? String ?? "" } == ["markdown", "image", "code", "audio"])
	#expect(files[1]["width"] as? Int == 1 && files[1]["height"] as? Int == 1)
	#expect(files[3]["seconds"] as? Double == 1.0 && files[3]["rate"] as? Int == 8000 && files[3]["channels"] as? Int == 1)
	#expect(found["count"] as? Int == 4)
	#expect(Manifest.get(root + "/none") == nil)
}

@Test func envFilesKeepNamesNeverValues() throws {
	let env = parse(".env.example", "DATABASE_URL=postgres://user:hunter2@host/db\nexport API_TOKEN='s3cr3t-value'\n# COMMENTED=1\nPLAIN = spaced\n")
	#expect(env.language == "env")
	#expect(names(env, "const") == ["DATABASE_URL", "API_TOKEN", "PLAIN"])
	let text = String(decoding: try JSONEncoder().encode(env), as: UTF8.self)
	#expect(!text.contains("hunter2") && !text.contains("s3cr3t") && !text.contains("spaced"))
	#expect(env.literals.isEmpty && env.view.isEmpty && env.imports.isEmpty && env.refs.isEmpty)
	#expect(Parse.language(".env") == "env" && Parse.language("api/.env.tst") == "env")

	let fm = FileManager.default
	let root = NSTemporaryDirectory() + "slycbar-env-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: root) }
	try fm.createDirectory(atPath: root, withIntermediateDirectories: true)
	let body = "SECRET_KEY=topsecretvalue\nPUBLIC_NAME=visible\n"
	fm.createFile(atPath: root + "/.env.tst", contents: Data(body.utf8))
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	_ = try #require(Index.refresh(root, full: true))
	let store = try #require(Index.open())
	let project = try #require(Index.project(store, root))
	let kept = store.rows("SELECT s.kind, s.name, s.container, s.signature FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND f.path = '.env.tst' ORDER BY s.line", [project])
	#expect(kept.map { $0.text(0) + ":" + $0.text(1) } == ["const:SECRET_KEY", "const:PUBLIC_NAME"])
	#expect(kept.allSatisfy { !$0.text(3).contains("topsecretvalue") && !$0.text(3).contains("visible") })
	#expect(store.rows("SELECT count(*) FROM literals l JOIN files f ON f.id = l.file_id WHERE f.project_id = ? AND f.path = '.env.tst'", [project]).first?.int(0) == 0)
	#expect(store.rows("SELECT generated FROM files WHERE project_id = ? AND path = '.env.tst'", [project]).first?.text(0) == "")
	let cached = try #require(Cache.get(store, Index.digest(Data(body.utf8)), ".env.tst"))
	let stored = String(decoding: try JSONEncoder().encode(cached), as: UTF8.self)
	#expect(!stored.contains("topsecretvalue") && !stored.contains("visible"))
	let packed = store.rows("SELECT parsed, view FROM parse_cache WHERE hash = ?", [Index.digest(Data(body.utf8))])
	#expect(packed.count == 1 && packed[0].data(1).isEmpty)
}

@Test func fileTypesAreRecognised() {
	#expect(Parse.language(".github/workflows/ci.yml") == "workflow")
	#expect(Parse.language("ops/docker-compose.dev.yml") == "compose" && Parse.language("compose.yaml") == "compose")
	#expect(Parse.language("deploy/values.yaml") == "yaml" && Parse.language("a/b.json") == "json" && Parse.language("c.toml") == "toml" && Parse.language("Info.plist") == "plist")
	#expect(Parse.language("Dockerfile") == "docker" && Parse.language("api/Dockerfile.dev") == "docker")
	#expect(Parse.language("justfile") == "just" && Parse.language("Makefile") == "make" && Parse.language(".gitignore") == "ignore")
	#expect(Parse.language("package-lock.json") == nil && Parse.language("pnpm-lock.yaml") == nil && Parse.language("Package.resolved") == nil)
}

@Test func jsonKeepsTheTopTwoLevels() {
	let json = parse("web/config.json", "{\n  \"name\": \"x\",\n  \"build\": {\n    \"out\": \"dist\",\n    \"deep\": {\n      \"hidden\": 1\n    }\n  },\n  \"list\": [1, 2]\n}\n")
	#expect(json.symbols.map { ($0.container ?? "") + "|" + $0.name } == ["|name", "|build", "build|out", "build|deep", "|list"])
	#expect(json.symbols.first { $0.name == "build" }?.end == 8 && json.symbols.first { $0.name == "deep" }?.end == 7)
	#expect(json.symbols.allSatisfy { $0.kind == "key" && !$0.signature.contains("dist") })
	let tsconfig = parse("web/tsconfig.json", "{\n  // comment { \"ghost\": 1 }\n  \"compilerOptions\": {\n    \"paths\": { \"@/*\": [\"src/*\"] }\n  }\n}\n")
	#expect(tsconfig.symbols.map(\.signature) == ["compilerOptions", "compilerOptions.paths", "compilerOptions.paths.@/*"])
}

@Test func packageJsonScriptsDependenciesAndWorkspaces() {
	let npm = parse("package.json", "{\n  \"name\": \"mono\",\n  \"workspaces\": [\"packages/*\"],\n  \"scripts\": {\n    \"build\": \"node scripts/build.mjs --out dist\",\n    \"ship\": \"just release\"\n  },\n  \"dependencies\": {\n    \"vue\": \"^3.5.0\"\n  }\n}\n")
	#expect(names(npm, "package") == ["mono", "mono.packages/*"])
	#expect(npm.imports.map(\.raw) == ["scripts/build.mjs"])
	#expect(npm.refs.map(\.name) == ["release"])
	#expect(npm.deps.map(\.name) == ["vue"])
	#expect(npm.symbols.filter { $0.kind == "key" }.map(\.signature) == ["name", "workspaces", "scripts", "scripts.build", "scripts.ship", "dependencies", "dependencies.vue"])
	let pnpm = parse("pnpm-workspace.yaml", "packages:\n  - 'apps/*'\n  - packages/*\n")
	#expect(names(pnpm, "package") == ["apps/*", "packages/*"])
}

@Test func yamlKeepsTheTopTwoLevels() {
	let yaml = parse("deploy/values.yaml", "replicas: 2\nimage:\n  repo: nginx\n  tag: latest\n  pull:\n    policy: always\nlist:\n  - a\n  - b: 1\n")
	#expect(yaml.symbols.map { ($0.container ?? "") + "|" + $0.name } == ["|replicas", "|image", "image|repo", "image|tag", "image|pull", "|list", "list|b"])
	#expect(yaml.symbols.first { $0.name == "image" }?.end == 6)
	#expect(yaml.symbols.allSatisfy { !$0.signature.contains("nginx") })
}

@Test func tomlTablesAndKeys() {
	let toml = parse("config/app.toml", "title = \"x\"\n[server]\nport = 80\n[server.tls]\ncert = \"a\"\n[a.b.c]\nx = 1\n")
	#expect(toml.symbols.map(\.signature) == ["title", "server", "server.port", "server.tls"])
	#expect(toml.symbols.first { $0.name == "server" }?.end == 3)
}

@Test func plistKeys() {
	let plist = parse("App/Info.plist", "<?xml version=\"1.0\"?>\n<plist version=\"1.0\">\n<dict>\n\t<key>CFBundleName</key>\n\t<string>x</string>\n\t<key>NSAppTransportSecurity</key>\n\t<dict>\n\t\t<key>NSAllowsArbitraryLoads</key>\n\t\t<true/>\n\t\t<key>NSExceptionDomains</key>\n\t\t<dict>\n\t\t\t<key>hidden</key>\n\t\t\t<string>x</string>\n\t\t</dict>\n\t</dict>\n</dict>\n</plist>\n")
	#expect(plist.symbols.map(\.signature) == ["CFBundleName", "NSAppTransportSecurity", "NSAppTransportSecurity.NSAllowsArbitraryLoads", "NSAppTransportSecurity.NSExceptionDomains"])
}

@Test func justfileRecipesAndDependencies() {
	let just = parse("justfile", "set dotenv-load\n\nversion := \"1\"\n\ndefault: build\n\nbuild: lint test\n    swift build\n    bash scripts/ship.sh\n\ntest *args:\n    swift test\n\ndeploy bump='patch': build\n    just test\n")
	#expect(names(just, "function") == ["default", "build", "test", "deploy"])
	#expect(names(just, "const") == ["version"])
	#expect(just.refs.map { "\($0.name):\($0.line)" } == ["build:5", "lint:7", "test:7", "build:14", "test:15"])
	#expect(just.imports.map(\.raw) == ["scripts/ship.sh"])
	#expect(just.symbols.first { $0.name == "build" }.map { ($0.line, $0.end) }! == (7, 9))
	#expect(just.symbols.filter { $0.kind == "function" }.allSatisfy { !$0.exported })
}

@Test func makefileTargetsAndVariables() {
	let make = parse("Makefile", "CC = gcc\n.PHONY: all\nall: app docs\n\t$(CC) -o app main.c\n\tbash scripts/x.sh\napp: main.o\n\t@echo built\n")
	#expect(names(make, "variable") == ["CC"])
	#expect(names(make, "function") == ["all", "app"])
	#expect(make.refs.map(\.name) == ["app", "docs", "main.o"])
	#expect(make.imports.map(\.raw) == ["scripts/x.sh"])
}

@Test func dockerfileStagesPortsAndEnvNames() throws {
	let docker = parse("Dockerfile", "ARG NODE=20\nFROM node:${NODE} AS build\nENV PORT=3000 MODE=prod\nCOPY package.json ./\nRUN pnpm install && \\\n\tbash scripts/build.sh\nFROM nginx AS web\nCOPY --from=build /app/dist /usr/share/nginx/html\nEXPOSE 80 443/tcp\n")
	#expect(names(docker, "component") == ["build", "web"])
	#expect(docker.symbols.filter { $0.kind == "const" }.map { ($0.container ?? "") + "|" + $0.name } == ["|NODE", "build|PORT", "build|MODE", "web|80", "web|443"])
	#expect(docker.refs.map(\.name) == ["build"])
	#expect(docker.imports.map(\.raw) == ["scripts/build.sh"])
	#expect(docker.symbols.first { $0.name == "build" }.map { ($0.line, $0.end) }! == (2, 6))
	let text = String(decoding: try JSONEncoder().encode(docker), as: UTF8.self)
	#expect(!text.contains("3000") && !text.contains("prod"))
}

@Test func composeServicesPortsAndEnvNames() throws {
	let compose = parse("docker-compose.yml", "services:\n  db:\n    image: postgres\n    ports:\n      - \"5432:5432\"\n    environment:\n      POSTGRES_PASSWORD: secretvalue\n      POSTGRES_DB: app\n  api:\n    build: .\n    depends_on:\n      - db\n    env_file:\n      - .env\n    environment:\n      - API_KEY=abc123\n      - DEBUG\n    ports:\n      - \"8080:80\"\n")
	#expect(compose.language == "compose")
	#expect(names(compose, "component") == ["db", "api"])
	#expect(compose.symbols.filter { $0.kind == "const" }.map { ($0.container ?? "") + "|" + $0.name } == ["db|5432", "db|POSTGRES_PASSWORD", "db|POSTGRES_DB", "api|API_KEY", "api|DEBUG", "api|8080"])
	#expect(compose.refs.map(\.name) == ["db"])
	#expect(compose.imports.map(\.raw) == [".env"])
	let text = String(decoding: try JSONEncoder().encode(compose), as: UTF8.self)
	#expect(!text.contains("secretvalue") && !text.contains("abc123"))
}

@Test func workflowJobsStepsAndRecipes() {
	let flow = parse(".github/workflows/ci.yml", "name: ci\non: push\nenv:\n  CI: \"1\"\njobs:\n  build:\n    runs-on: macos-latest\n    env:\n      TOKEN_NAME: x\n    steps:\n      - uses: actions/checkout@v4\n      - name: Test\n        run: |\n          just test\n          bash scripts/lint.sh\n  ship:\n    needs: [build]\n    steps:\n      - run: just ship\n")
	#expect(flow.language == "workflow")
	#expect(flow.symbols.filter { $0.kind == "function" }.map { ($0.container ?? "") + "|" + $0.name } == ["|build", "build|actions/checkout@v4", "build|Test", "|ship", "ship|just ship"])
	#expect(flow.symbols.filter { $0.kind == "const" }.map { ($0.container ?? "") + "|" + $0.name } == ["|CI", "build|TOKEN_NAME"])
	#expect(flow.refs.map(\.name) == ["test", "build", "ship"])
	#expect(flow.imports.map(\.raw) == ["scripts/lint.sh"])
	#expect(flow.symbols.first { $0.name == "Test" }.map { ($0.line, $0.end) }! == (12, 15))
}

@Test func markdownHeadingsAndIgnoreFiles() {
	let md = parse("docs/guide.md", "# Guide\n\ntext\n\n## Install\n\n### Mac\n\n## Use\n")
	#expect(md.symbols.map { ($0.container ?? "") + "|" + $0.name } == ["|Guide", "Guide|Install", "Install|Mac", "Guide|Use"])
	#expect(md.symbols.allSatisfy { $0.kind == "heading" })
	#expect(md.symbols.first { $0.name == "Install" }?.end == 8 && md.symbols.first { $0.name == "Guide" }?.end == 9)
	let ignore = parse(".gitignore", "node_modules\n.build\n")
	#expect(ignore.language == "ignore" && ignore.symbols.isEmpty && ignore.lines == 3)
}

@Test func variablesAreSeparatedFromConstants() {
	let swift = parse("Sources/A.swift", "var counter = 0\nlet limit = 1\nstruct S {\n\tvar mutable = 1\n\tlet fixed = 2\n}\n")
	#expect(names(swift, "variable") == ["counter", "S.mutable"] && names(swift, "const") == ["limit", "S.fixed"])
	let ts = parse("web/a.ts", "export let a = 1\nvar b = 2\nconst c = 3\nexport const f = () => 1\n")
	#expect(names(ts, "variable") == ["a", "b"] && names(ts, "const") == ["c"] && names(ts, "function") == ["f"])
	let go = parse("p/a.go", "package p\nvar V = 1\nconst C = 2\nvar (\n\tA = 1\n\tB = 2\n)\n")
	#expect(names(go, "variable") == ["V", "A", "B"] && names(go, "const") == ["C"])
	let rust = parse("src/lib.rs", "static mut COUNT: u32 = 0;\nstatic NAME: &str = \"x\";\nconst MAX: u32 = 1;\n")
	#expect(names(rust, "variable") == ["COUNT"] && names(rust, "const") == ["NAME", "MAX"])
}

@Test func packagesAndProductsOfManifests() {
	let swift = parse("Package.swift", "let package = Package(name: \"slybar\", products: [\n\t.executable(name: \"slybar\", targets: [\"slybar\"]),\n\t.library(name: \"Core\", targets: [\"Core\"]),\n], targets: [\n\t.target(name: \"Core\"),\n\t.executableTarget(name: \"slybar\", dependencies: [\"Core\"]),\n])\n")
	#expect(names(swift, "package") == ["slybar"] && names(swift, "product") == ["slybar", "Core"] && names(swift, "module") == ["Core", "slybar"])
	let cargo = parse("Cargo.toml", "[workspace]\nmembers = [\n  \"crates/a\",\n  \"crates/b\"\n]\n\n[package]\nname = \"tool\"\n\n[[bin]]\nname = \"toolbin\"\n")
	#expect(names(cargo, "package") == ["crates/a", "crates/b", "tool"] && names(cargo, "product") == ["tool.toolbin"])
}

@Test func environmentReadsBecomeRefs() {
	let swift = parse("Sources/A.swift", "func f() {\n\t_ = ProcessInfo.processInfo.environment[\"API_URL\"]\n\t_ = Base.env[\"HOME_DIR\"]\n}\n")
	#expect(swift.refs.map { "\($0.name):\($0.line)" } == ["API_URL:2", "HOME_DIR:3"])
	let ts = parse("web/a.ts", "const a = process.env.API_URL\nconst b = import.meta.env.VITE_X\nconst c = process.env['Z_Y']\n")
	#expect(ts.refs.map { "\($0.name):\($0.line)" } == ["API_URL:1", "VITE_X:2", "Z_Y:3"])
	let go = parse("p/a.go", "package p\nfunc f() {\n\t_ = os.Getenv(\"DB_URL\")\n}\n")
	#expect(go.refs.map { "\($0.name):\($0.line)" } == ["DB_URL:3"])
	let rust = parse("src/lib.rs", "fn f() {\n\tlet _ = std::env::var(\"HOME_X\");\n}\n")
	#expect(rust.refs.map { "\($0.name):\($0.line)" } == ["HOME_X:2"])
}

@Test func indexLinksConfigIntoCodeAndRecordsDirectories() throws {
	let fm = FileManager.default
	let root = NSTemporaryDirectory() + "slycbar-config-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer { try? fm.removeItem(atPath: root) }
	func put(_ path: String, _ text: String) {
		try? fm.createDirectory(atPath: (root + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		fm.createFile(atPath: root + "/" + path, contents: Data(text.utf8))
	}
	put(".env.example", "API_URL=https://example.test/hunter2\n")
	put("Sources/App/Main.swift", "import Foundation\nfunc go() {\n\t_ = ProcessInfo.processInfo.environment[\"API_URL\"]\n}\n")
	put("justfile", "build: lint\n\tbash scripts/ship.sh\nlint:\n\techo\n")
	put("scripts/ship.sh", "echo\n")
	put(".github/workflows/ci.yml", "jobs:\n  b:\n    steps:\n      - run: just build\n")

	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	let first = try #require(Index.refresh(root, full: true))
	#expect(first.files == 5 && first.added == 5)
	let store = try #require(Index.open())
	let project = try #require(Index.project(store, root))
	func targets(_ path: String, _ name: String) -> [String] {
		store.rows("SELECT coalesce(t.path, '-') FROM refs r JOIN files f ON f.id = r.file_id LEFT JOIN symbols s ON s.id = r.symbol_id LEFT JOIN files t ON t.id = s.file_id WHERE f.project_id = ? AND f.path = ? AND r.name = ? ORDER BY r.line", [project, path, name]).map { $0.text(0) }
	}
	#expect(targets("Sources/App/Main.swift", "API_URL") == [".env.example"])
	#expect(targets("justfile", "lint") == ["justfile"])
	#expect(targets(".github/workflows/ci.yml", "build") == ["justfile"])
	let shipped = store.rows("SELECT t.path FROM imports i JOIN files f ON f.id = i.file_id JOIN files t ON t.id = i.to_file_id WHERE f.project_id = ? AND f.path = 'justfile'", [project])
	#expect(shipped.map { $0.text(0) } == ["scripts/ship.sh"])
	let folders = store.rows("SELECT s.name, s.container, s.signature FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.kind = 'directory' ORDER BY s.line", [project])
	#expect(folders.map { ($0.has(1) ? $0.text(1) : "") + "|" + $0.text(0) } == ["|.github", ".github|workflows", "|Sources", "Sources|App", "|scripts"])
	#expect(folders.map { $0.text(2) } == [".github", ".github/workflows", "Sources", "Sources/App", "scripts"])
	#expect(store.rows("SELECT count(*) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.signature LIKE '%hunter2%'", [project]).first?.int(0) == 0)

	let again = try #require(Index.refresh(root))
	#expect(again.added == 0 && again.changed == 0 && again.removed == 0 && again.files == 5)
	#expect(store.rows("SELECT count(*) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.kind = 'directory'", [project]).first?.int(0) == 5)
	put("docs/new.md", "# New\n")
	_ = try #require(Index.refresh(root))
	#expect(store.rows("SELECT count(*) FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND s.kind = 'directory'", [project]).first?.int(0) == 6)
	#expect(store.rows("SELECT s.name FROM symbols s JOIN files f ON f.id = s.file_id WHERE f.project_id = ? AND f.path = 'docs/new.md'", [project]).map { $0.text(0) } == ["New"])
}

@Test func parseCacheServesTheSameContentAcrossCheckouts() throws {
	let fm = FileManager.default
	let token = "CacheMark\(UInt32.random(in: 0..<1_000_000))"
	let content = "package pkg\n\nfunc \(token)() {}\n"
	let one = NSTemporaryDirectory() + "slycbar-cache-a-\(getpid())-\(UInt32.random(in: 0..<100000))"
	let two = NSTemporaryDirectory() + "slycbar-cache-b-\(getpid())-\(UInt32.random(in: 0..<100000))"
	defer {
		try? fm.removeItem(atPath: one)
		try? fm.removeItem(atPath: two)
	}
	for root in [one, two] {
		try fm.createDirectory(atPath: root + "/pkg", withIntermediateDirectories: true)
		fm.createFile(atPath: root + "/pkg/a.go", contents: Data(content.utf8))
	}
	Index.database = NSTemporaryDirectory() + "slycbar-tests-\(getpid())/slycbar.db"
	_ = try #require(Index.refresh(one, full: true))
	let store = try #require(Index.open())
	let hash = Index.digest(Data(content.utf8))
	var held = try #require(Cache.get(store, hash, "pkg/a.go"))
	#expect(names(held, "function") == [token] && !held.view.isEmpty)
	held.symbols.append(Sym(kind: "function", name: token + "Marked", container: nil, line: 3, end: 3, exported: true, signature: "marker"))
	Cache.put(store, [(hash, "pkg/a.go", held)])
	func found(_ root: String) -> [String] {
		store.rows("SELECT s.name FROM symbols s JOIN files f ON f.id = s.file_id JOIN projects p ON p.id = f.project_id WHERE p.root = ? AND f.path = 'pkg/a.go' AND s.kind = 'function' ORDER BY s.name", [root]).map { $0.text(0) }
	}
	#expect(found(one) == [token])
	_ = try #require(Index.refresh(two, full: true))
	#expect(found(two) == [token, token + "Marked"])
	fm.createFile(atPath: two + "/pkg/a.go", contents: Data("package pkg\n\nfunc \(token)Other() {}\n".utf8))
	_ = try #require(Index.refresh(two))
	#expect(found(two) == [token + "Other"])
	fm.createFile(atPath: two + "/pkg/a.go", contents: Data(content.utf8))
	_ = try #require(Index.refresh(two))
	#expect(found(two) == [token, token + "Marked"])
	#expect(Cache.get(store, hash, "other/b.go") == nil)
}

@Test func aStoreOutsideTheHomeDoesNotReadTheRealHome() throws {
	#expect(Tools.apart("/tmp/x/slycbar.db", [:], "/Users/a"))
	#expect(Tools.apart("/Users/a/.slycbar/slycbar.db", ["SLYCBAR_DB": "/tmp/x/slycbar.db"], "/Users/a"))
	#expect(!Tools.apart("/Users/a/.slycbar/slycbar.db", [:], "/Users/a"))
	#expect(!Tools.apart("/tmp/x/slycbar.db", ["SLYCBAR_DB": "/tmp/x/slycbar.db", "SLYCBAR_CACHE": "/tmp/x/cache"], "/Users/a"))

	let dir = NSTemporaryDirectory() + "slycbar-apart-\(getpid())-\(UInt32.random(in: 0..<1_000_000))"
	defer { try? FileManager.default.removeItem(atPath: dir) }
	let store = try #require(Store(dir + "/slycbar.db", postgres: false))
	Tools.take(store, [])
	#expect(store.rows("SELECT count(*) FROM legacy_files").first?.int(0) == 0)
	#expect(store.rows("SELECT count(*) FROM transcript_tallies").first?.int(0) == 0)
	#expect(store.rows("SELECT count(*) FROM accounts").first?.int(0) == 0)
}

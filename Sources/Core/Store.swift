import Foundation
import SQLite3

typealias Row = [Any?]

extension Array where Element == Any? {
	func int(_ at: Int) -> Int { (self[at] as? Int64).map(Int.init) ?? 0 }
	func real(_ at: Int) -> Double { self[at] as? Double ?? 0 }
	func text(_ at: Int) -> String { self[at] as? String ?? "" }
	func has(_ at: Int) -> Bool { self[at] != nil }
	func data(_ at: Int) -> Data { self[at] as? Data ?? Data() }
}

final class Store {
	static let migrations: [String] = [
		"""
		CREATE TABLE files (
			id INTEGER PRIMARY KEY,
			path TEXT NOT NULL UNIQUE,
			language TEXT NOT NULL,
			hash TEXT NOT NULL,
			size INTEGER NOT NULL,
			mtime REAL NOT NULL,
			lines INTEGER NOT NULL,
			indexed_at TEXT NOT NULL
		);
		CREATE TABLE symbols (
			id INTEGER PRIMARY KEY,
			file_id INTEGER NOT NULL REFERENCES files(id) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			name TEXT NOT NULL,
			container TEXT,
			line INTEGER NOT NULL,
			end_line INTEGER NOT NULL,
			exported INTEGER NOT NULL,
			signature TEXT NOT NULL
		);
		CREATE INDEX symbols_name ON symbols(name);
		CREATE INDEX symbols_file ON symbols(file_id, line);
		CREATE TABLE imports (
			id INTEGER PRIMARY KEY,
			file_id INTEGER NOT NULL REFERENCES files(id) ON DELETE CASCADE,
			raw TEXT NOT NULL,
			line INTEGER NOT NULL,
			to_file_id INTEGER REFERENCES files(id) ON DELETE SET NULL,
			to_dir TEXT,
			to_module TEXT
		);
		CREATE INDEX imports_file ON imports(file_id);
		CREATE INDEX imports_to_file ON imports(to_file_id);
		CREATE INDEX imports_to_dir ON imports(to_dir);
		CREATE TABLE refs (
			id INTEGER PRIMARY KEY,
			file_id INTEGER NOT NULL REFERENCES files(id) ON DELETE CASCADE,
			line INTEGER NOT NULL,
			name TEXT NOT NULL,
			qualified INTEGER NOT NULL,
			symbol_id INTEGER REFERENCES symbols(id) ON DELETE SET NULL
		);
		CREATE INDEX refs_name ON refs(name);
		CREATE INDEX refs_file ON refs(file_id, line);
		CREATE INDEX refs_symbol ON refs(symbol_id);
		CREATE TABLE index_runs (
			id INTEGER PRIMARY KEY,
			commit_sha TEXT NOT NULL,
			started_at TEXT NOT NULL,
			seconds REAL NOT NULL,
			files INTEGER NOT NULL,
			added INTEGER NOT NULL,
			changed INTEGER NOT NULL,
			removed INTEGER NOT NULL,
			symbols INTEGER NOT NULL,
			imports INTEGER NOT NULL,
			refs INTEGER NOT NULL
		);
		""",
		"""
		CREATE TABLE index_run_files (
			run_id INTEGER NOT NULL REFERENCES index_runs(id) ON DELETE CASCADE,
			path TEXT NOT NULL,
			change TEXT NOT NULL
		);
		CREATE INDEX index_run_files_run ON index_run_files(run_id);
		CREATE INDEX index_run_files_path ON index_run_files(path);
		CREATE TABLE tasks (
			id INTEGER PRIMARY KEY,
			slug TEXT NOT NULL,
			file TEXT NOT NULL,
			words TEXT NOT NULL,
			created_at TEXT NOT NULL
		);
		CREATE TABLE task_fields (
			task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
			key TEXT NOT NULL,
			value TEXT NOT NULL,
			place INTEGER NOT NULL,
			PRIMARY KEY (task_id, key)
		);
		CREATE INDEX task_fields_value ON task_fields(key, value);
		CREATE TABLE task_revisions (
			id INTEGER PRIMARY KEY,
			task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
			agent TEXT NOT NULL,
			at TEXT NOT NULL,
			key TEXT NOT NULL,
			from_value TEXT,
			to_value TEXT
		);
		CREATE INDEX task_revisions_task ON task_revisions(task_id, id);
		CREATE TABLE task_questions (
			id INTEGER PRIMARY KEY,
			task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
			label TEXT NOT NULL,
			text TEXT NOT NULL,
			asked_by TEXT NOT NULL,
			asked_at TEXT NOT NULL,
			answer TEXT,
			answered_by TEXT,
			answered_at TEXT
		);
		CREATE INDEX task_questions_task ON task_questions(task_id, label);
		CREATE TABLE task_sections (
			id INTEGER PRIMARY KEY,
			task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
			heading TEXT NOT NULL,
			body TEXT NOT NULL,
			agent TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX task_sections_task ON task_sections(task_id, heading);
		CREATE TABLE task_notes (
			id INTEGER PRIMARY KEY,
			task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
			n INTEGER NOT NULL,
			agent TEXT NOT NULL,
			state TEXT NOT NULL,
			commit_sha TEXT NOT NULL,
			line TEXT NOT NULL,
			body TEXT NOT NULL,
			at TEXT NOT NULL,
			UNIQUE (task_id, n)
		);
		CREATE TABLE task_changes (
			id INTEGER PRIMARY KEY,
			task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
			commit_sha TEXT NOT NULL,
			author TEXT NOT NULL,
			at TEXT NOT NULL,
			subject TEXT NOT NULL,
			path TEXT NOT NULL,
			added INTEGER NOT NULL,
			removed INTEGER NOT NULL,
			UNIQUE (task_id, commit_sha, path)
		);
		CREATE INDEX task_changes_path ON task_changes(path);
		CREATE TABLE task_change_symbols (
			change_id INTEGER NOT NULL REFERENCES task_changes(id) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			name TEXT NOT NULL,
			line INTEGER NOT NULL,
			end_line INTEGER NOT NULL
		);
		CREATE INDEX task_change_symbols_change ON task_change_symbols(change_id);
		CREATE INDEX task_change_symbols_name ON task_change_symbols(name);
		CREATE TABLE task_links (
			task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
			rel TEXT NOT NULL,
			target TEXT NOT NULL,
			commit_sha TEXT NOT NULL,
			at TEXT NOT NULL,
			PRIMARY KEY (task_id, rel, target)
		);
		CREATE INDEX task_links_target ON task_links(rel, target);
		""",
		"""
		ALTER TABLE files ADD COLUMN dir TEXT GENERATED ALWAYS AS (coalesce(nullif(rtrim(rtrim(path, replace(path, '/', '')), '/'), ''), '.')) VIRTUAL;
		CREATE INDEX files_dir ON files(dir);
		ALTER TABLE refs ADD COLUMN caller_id INTEGER REFERENCES symbols(id) ON DELETE SET NULL;
		CREATE INDEX refs_caller ON refs(caller_id);
		CREATE INDEX task_changes_commit ON task_changes(commit_sha);
		ALTER TABLE index_runs ADD COLUMN task_changes INTEGER NOT NULL DEFAULT 0;
		CREATE TABLE symbol_uses (
			symbol_id INTEGER PRIMARY KEY,
			refs INTEGER NOT NULL,
			files INTEGER NOT NULL,
			callers INTEGER NOT NULL,
			outside INTEGER NOT NULL,
			calls INTEGER NOT NULL,
			tasks INTEGER NOT NULL,
			unused INTEGER NOT NULL
		);
		CREATE INDEX symbol_uses_refs ON symbol_uses(refs);
		CREATE TABLE file_uses (
			file_id INTEGER PRIMARY KEY,
			importers INTEGER NOT NULL,
			imports INTEGER NOT NULL,
			refs_in INTEGER NOT NULL,
			refs_out INTEGER NOT NULL,
			used_by INTEGER NOT NULL,
			uses INTEGER NOT NULL,
			unused INTEGER NOT NULL,
			tasks INTEGER NOT NULL,
			commits INTEGER NOT NULL
		);
		CREATE TABLE dir_uses (
			dir TEXT PRIMARY KEY,
			depth INTEGER NOT NULL,
			files INTEGER NOT NULL,
			symbols INTEGER NOT NULL,
			refs_in INTEGER NOT NULL,
			refs_out INTEGER NOT NULL,
			used_by INTEGER NOT NULL,
			uses INTEGER NOT NULL,
			importers INTEGER NOT NULL,
			unused INTEGER NOT NULL,
			tasks INTEGER NOT NULL
		);
		CREATE TABLE file_links (
			from_id INTEGER NOT NULL,
			to_id INTEGER NOT NULL,
			refs INTEGER NOT NULL,
			imports INTEGER NOT NULL,
			PRIMARY KEY (from_id, to_id)
		) WITHOUT ROWID;
		CREATE INDEX file_links_to ON file_links(to_id);
		CREATE TABLE file_pairs (
			a_id INTEGER NOT NULL,
			b_id INTEGER NOT NULL,
			tasks INTEGER NOT NULL,
			commits INTEGER NOT NULL,
			PRIMARY KEY (a_id, b_id)
		) WITHOUT ROWID;
		CREATE INDEX file_pairs_b ON file_pairs(b_id);
		""",
		"""
		CREATE TABLE task_board_revisions (
			id INTEGER PRIMARY KEY,
			key TEXT NOT NULL,
			agent TEXT NOT NULL,
			at TEXT NOT NULL,
			from_value TEXT,
			to_value TEXT
		);
		CREATE INDEX task_board_revisions_key ON task_board_revisions(key, id);
		""",
		"""
		CREATE TABLE task_steps (
			task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
			n INTEGER NOT NULL,
			path TEXT NOT NULL,
			line INTEGER NOT NULL,
			symbol TEXT NOT NULL,
			what TEXT NOT NULL,
			PRIMARY KEY (task_id, n)
		);
		CREATE INDEX task_steps_path ON task_steps(path);
		CREATE INDEX task_steps_symbol ON task_steps(symbol);
		""",
		"""
		CREATE TABLE task_gates (
			id INTEGER PRIMARY KEY,
			task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
			ran TEXT NOT NULL,
			exit INTEGER NOT NULL,
			cause TEXT NOT NULL,
			head TEXT NOT NULL,
			output TEXT NOT NULL,
			status TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX task_gates_task ON task_gates(task_id, id);
		CREATE TABLE task_outcomes (
			task_id INTEGER PRIMARY KEY REFERENCES tasks(id) ON DELETE CASCADE,
			seconds INTEGER,
			turns INTEGER NOT NULL,
			gate_runs INTEGER NOT NULL,
			gate_first TEXT NOT NULL,
			reopens INTEGER NOT NULL,
			rejections INTEGER NOT NULL,
			lines_added INTEGER NOT NULL,
			lines_removed INTEGER NOT NULL,
			first_pass INTEGER,
			at TEXT NOT NULL
		);
		CREATE TABLE task_outcome_models (
			task_id INTEGER NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
			agent TEXT NOT NULL,
			model TEXT NOT NULL,
			input INTEGER NOT NULL,
			output INTEGER NOT NULL,
			cache_write INTEGER NOT NULL,
			cache_read INTEGER NOT NULL,
			turns INTEGER NOT NULL,
			PRIMARY KEY (task_id, agent, model)
		);
		ALTER TABLE task_questions ADD COLUMN why TEXT NOT NULL DEFAULT '';
		ALTER TABLE task_questions ADD COLUMN shape TEXT NOT NULL DEFAULT 'text';
		ALTER TABLE task_questions ADD COLUMN choices TEXT NOT NULL DEFAULT '';
		""",
		"""
		CREATE TABLE dependencies (
			id INTEGER PRIMARY KEY,
			file_id INTEGER NOT NULL REFERENCES files(id) ON DELETE CASCADE,
			source TEXT NOT NULL,
			name TEXT NOT NULL,
			version TEXT NOT NULL,
			line INTEGER NOT NULL
		);
		CREATE INDEX dependencies_name ON dependencies(name);
		CREATE INDEX dependencies_file ON dependencies(file_id);
		ALTER TABLE imports ADD COLUMN uses INTEGER NOT NULL DEFAULT 0;
		ALTER TABLE imports ADD COLUMN dependency_id INTEGER REFERENCES dependencies(id) ON DELETE SET NULL;
		CREATE INDEX imports_dependency ON imports(dependency_id);
		CREATE TABLE literals (
			id INTEGER PRIMARY KEY,
			file_id INTEGER NOT NULL REFERENCES files(id) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			value TEXT NOT NULL,
			line INTEGER NOT NULL
		);
		CREATE INDEX literals_value ON literals(value);
		CREATE INDEX literals_file ON literals(file_id);
		CREATE TABLE dependency_uses (
			dependency_id INTEGER PRIMARY KEY,
			files INTEGER NOT NULL,
			imports INTEGER NOT NULL,
			uses INTEGER NOT NULL
		);
		CREATE TABLE literal_uses (
			kind TEXT NOT NULL,
			value TEXT NOT NULL,
			places INTEGER NOT NULL,
			files INTEGER NOT NULL,
			PRIMARY KEY (kind, value)
		) WITHOUT ROWID;
		CREATE TABLE index_run_uses (
			run_id INTEGER NOT NULL,
			path TEXT NOT NULL,
			refs_in INTEGER NOT NULL,
			used_by INTEGER NOT NULL,
			importers INTEGER NOT NULL,
			PRIMARY KEY (run_id, path)
		) WITHOUT ROWID;
		CREATE INDEX index_run_uses_path ON index_run_uses(path);
		UPDATE files SET hash = '', mtime = 0;
		""",
		"""
		CREATE TABLE memory_records (
			ref TEXT PRIMARY KEY,
			t TEXT NOT NULL,
			q TEXT NOT NULL,
			linked_at TEXT NOT NULL
		);
		CREATE TABLE memory_links (
			ref TEXT NOT NULL REFERENCES memory_records(ref) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			target TEXT NOT NULL,
			path TEXT NOT NULL,
			PRIMARY KEY (ref, kind, target, path)
		) WITHOUT ROWID;
		CREATE INDEX memory_links_target ON memory_links(kind, target);
		CREATE INDEX memory_links_path ON memory_links(path);
		""",
		"""
		CREATE TABLE changelog_targets (
			id INTEGER PRIMARY KEY CHECK (id = 1),
			folder TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE TABLE changelog_entries (
			id INTEGER PRIMARY KEY,
			version TEXT NOT NULL UNIQUE,
			description TEXT NOT NULL,
			written_path TEXT,
			written_at TEXT,
			at TEXT NOT NULL
		);
		CREATE TABLE changelog_items (
			entry_id INTEGER NOT NULL REFERENCES changelog_entries(id) ON DELETE CASCADE,
			task_id INTEGER NOT NULL,
			included INTEGER NOT NULL,
			PRIMARY KEY (entry_id, task_id)
		);
		CREATE TABLE changelog_lines (
			id INTEGER PRIMARY KEY,
			entry_id INTEGER NOT NULL REFERENCES changelog_entries(id) ON DELETE CASCADE,
			n INTEGER NOT NULL,
			text TEXT NOT NULL,
			route TEXT NOT NULL,
			task_id INTEGER,
			origin TEXT NOT NULL,
			status TEXT NOT NULL,
			comment TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX changelog_lines_entry ON changelog_lines(entry_id, n);
		""",
		"""
		CREATE TABLE design_boards (
			id INTEGER PRIMARY KEY,
			name TEXT NOT NULL UNIQUE,
			kind TEXT NOT NULL,
			round INTEGER NOT NULL,
			at TEXT NOT NULL
		);
		CREATE TABLE design_images (
			id INTEGER PRIMARY KEY,
			board_id INTEGER NOT NULL REFERENCES design_boards(id) ON DELETE CASCADE,
			name TEXT NOT NULL,
			source TEXT NOT NULL,
			hash TEXT NOT NULL,
			width INTEGER NOT NULL,
			height INTEGER NOT NULL,
			image BLOB NOT NULL,
			thumb BLOB NOT NULL,
			palette TEXT NOT NULL,
			note TEXT NOT NULL,
			round INTEGER NOT NULL,
			at TEXT NOT NULL,
			UNIQUE (board_id, hash)
		);
		CREATE INDEX design_images_source ON design_images(board_id, source);
		CREATE TABLE design_pins (
			id INTEGER PRIMARY KEY,
			image_id INTEGER NOT NULL REFERENCES design_images(id) ON DELETE CASCADE,
			n INTEGER NOT NULL,
			x REAL NOT NULL,
			y REAL NOT NULL,
			w REAL NOT NULL,
			h REAL NOT NULL,
			text TEXT NOT NULL,
			status TEXT NOT NULL,
			round INTEGER NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX design_pins_image ON design_pins(image_id, n);
		CREATE TABLE design_concepts (
			id INTEGER PRIMARY KEY,
			name TEXT NOT NULL UNIQUE,
			chosen INTEGER NOT NULL,
			palette TEXT NOT NULL,
			spec TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE TABLE design_concept_images (
			concept_id INTEGER NOT NULL REFERENCES design_concepts(id) ON DELETE CASCADE,
			image_id INTEGER NOT NULL REFERENCES design_images(id) ON DELETE CASCADE,
			takes TEXT NOT NULL,
			PRIMARY KEY (concept_id, image_id)
		);
		""",
		"""
		CREATE TABLE memory_candidates (
			id INTEGER PRIMARY KEY,
			store TEXT NOT NULL,
			q TEXT NOT NULL,
			a TEXT NOT NULL,
			c TEXT NOT NULL,
			k TEXT NOT NULL,
			session TEXT NOT NULL,
			transcript TEXT NOT NULL,
			turn TEXT NOT NULL,
			near TEXT NOT NULL,
			status TEXT NOT NULL,
			ref TEXT NOT NULL,
			reason TEXT NOT NULL,
			at TEXT NOT NULL,
			decided_at TEXT
		);
		CREATE INDEX memory_candidates_status ON memory_candidates(status, id);
		CREATE TABLE memory_modes (
			id INTEGER PRIMARY KEY CHECK (id = 1),
			auto INTEGER NOT NULL,
			at TEXT NOT NULL
		);
		""",
		"""
		CREATE TABLE session_questions (
			id INTEGER PRIMARY KEY,
			session TEXT NOT NULL,
			label TEXT NOT NULL,
			point TEXT NOT NULL,
			text TEXT NOT NULL,
			asked_at TEXT NOT NULL,
			answer TEXT,
			answered_by TEXT,
			answered_at TEXT,
			UNIQUE (session, label)
		);
		ALTER TABLE task_questions ADD COLUMN session TEXT NOT NULL DEFAULT '';
		ALTER TABLE task_questions ADD COLUMN point TEXT NOT NULL DEFAULT '';
		CREATE INDEX task_questions_session ON task_questions(session, label);
		""",
		"""
		CREATE TABLE slide_nodes (
			id TEXT PRIMARY KEY,
			deck TEXT NOT NULL,
			kind TEXT NOT NULL,
			parent TEXT NOT NULL,
			name TEXT NOT NULL,
			text TEXT NOT NULL,
			reason TEXT NOT NULL,
			uses INTEGER NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX slide_nodes_deck ON slide_nodes(deck, kind);
		CREATE TABLE slide_links (
			from_id TEXT NOT NULL,
			kind TEXT NOT NULL,
			to_id TEXT NOT NULL,
			deck TEXT NOT NULL,
			reason TEXT NOT NULL,
			PRIMARY KEY (from_id, kind, to_id)
		) WITHOUT ROWID;
		CREATE INDEX slide_links_to ON slide_links(to_id, kind);
		CREATE INDEX slide_links_deck ON slide_links(deck);
		CREATE TABLE slide_journal (
			id INTEGER PRIMARY KEY,
			deck TEXT NOT NULL,
			ops TEXT NOT NULL,
			before TEXT NOT NULL,
			after TEXT NOT NULL,
			by TEXT NOT NULL,
			state TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX slide_journal_deck ON slide_journal(deck, id);
		""",
		"""
		DROP TABLE slide_journal;
		DROP TABLE slide_links;
		DROP TABLE slide_nodes;
		"""
	]

	let path: String
	private var db: OpaquePointer?

	init?(_ path: String, migrations: [String] = Store.migrations) {
		self.path = path
		try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { return nil }
		sqlite3_busy_timeout(db, 10000)
		_ = run("PRAGMA journal_mode = WAL")
		_ = run("PRAGMA synchronous = NORMAL")
		_ = run("PRAGMA foreign_keys = ON")
		guard migrate(migrations) else { return nil }
	}

	deinit {
		sqlite3_close(db)
	}

	var version: Int {
		rows("PRAGMA user_version").first?.int(0) ?? 0
	}

	var error: String {
		String(cString: sqlite3_errmsg(db))
	}

	private func migrate(_ steps: [String]) -> Bool {
		let current = version
		guard current <= steps.count else { return false }
		for (at, sql) in steps.enumerated() where at >= current {
			guard run("BEGIN IMMEDIATE") else { return false }
			guard run(sql), run("PRAGMA user_version = \(at + 1)") else {
				_ = run("ROLLBACK")
				return false
			}
			guard run("COMMIT") else { return false }
		}
		return true
	}

	@discardableResult
	func run(_ sql: String) -> Bool {
		sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
	}

	private func bind(_ stmt: OpaquePointer?, _ args: [Any?]) {
		let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
		for (at, arg) in args.enumerated() {
			let slot = Int32(at + 1)
			switch arg {
			case let value as Int: sqlite3_bind_int64(stmt, slot, Int64(value))
			case let value as Int64: sqlite3_bind_int64(stmt, slot, value)
			case let value as Bool: sqlite3_bind_int64(stmt, slot, value ? 1 : 0)
			case let value as Double: sqlite3_bind_double(stmt, slot, value)
			case let value as String: sqlite3_bind_text(stmt, slot, value, -1, transient)
			case let value as Data: _ = value.withUnsafeBytes { sqlite3_bind_blob(stmt, slot, $0.baseAddress, Int32($0.count), transient) }
			default: sqlite3_bind_null(stmt, slot)
			}
		}
	}

	private func prepare(_ sql: String, _ args: [Any?]) -> OpaquePointer? {
		var stmt: OpaquePointer?
		guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
		bind(stmt, args)
		return stmt
	}

	func many(_ sql: String, _ all: [[Any?]]) {
		var stmt: OpaquePointer?
		guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
		defer { sqlite3_finalize(stmt) }
		for args in all {
			sqlite3_reset(stmt)
			sqlite3_clear_bindings(stmt)
			bind(stmt, args)
			sqlite3_step(stmt)
		}
	}

	@discardableResult
	func exec(_ sql: String, _ args: [Any?] = []) -> Bool {
		guard let stmt = prepare(sql, args) else { return false }
		defer { sqlite3_finalize(stmt) }
		return sqlite3_step(stmt) == SQLITE_DONE
	}

	var last: Int {
		Int(sqlite3_last_insert_rowid(db))
	}

	func rows(_ sql: String, _ args: [Any?] = []) -> [Row] {
		guard let stmt = prepare(sql, args) else { return [] }
		defer { sqlite3_finalize(stmt) }
		var out: [Row] = []
		while sqlite3_step(stmt) == SQLITE_ROW {
			var row: Row = []
			for at in 0..<sqlite3_column_count(stmt) {
				switch sqlite3_column_type(stmt, at) {
				case SQLITE_INTEGER: row.append(sqlite3_column_int64(stmt, at))
				case SQLITE_FLOAT: row.append(sqlite3_column_double(stmt, at))
				case SQLITE_TEXT: row.append(String(cString: sqlite3_column_text(stmt, at)))
				case SQLITE_BLOB: row.append(Data(bytes: sqlite3_column_blob(stmt, at), count: Int(sqlite3_column_bytes(stmt, at))))
				default: row.append(nil)
				}
			}
			out.append(row)
		}
		return out
	}

	func transaction(_ body: () -> Void) {
		run("BEGIN IMMEDIATE")
		body()
		run("COMMIT")
	}
}

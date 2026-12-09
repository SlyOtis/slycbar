import Foundation
import SQLite3

public typealias Row = [Any?]

public extension Array where Element == Any? {
	func int(_ at: Int) -> Int { (self[at] as? Int64).map(Int.init) ?? 0 }
	func real(_ at: Int) -> Double { self[at] as? Double ?? 0 }
	func text(_ at: Int) -> String { self[at] as? String ?? "" }
	func has(_ at: Int) -> Bool { self[at] != nil }
	func data(_ at: Int) -> Data { self[at] as? Data ?? Data() }
}

public final class Store {
	public static let migrations: [String] = [
		"""
		CREATE TABLE projects (
			id INTEGER PRIMARY KEY,
			root TEXT NOT NULL UNIQUE,
			state TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE TABLE project_systems (
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			system TEXT NOT NULL,
			state TEXT NOT NULL,
			at TEXT NOT NULL,
			PRIMARY KEY (project_id, system)
		);
		CREATE TABLE project_rules (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			target TEXT NOT NULL,
			systems TEXT NOT NULL,
			at TEXT NOT NULL,
			UNIQUE (project_id, kind, target)
		);
		CREATE TABLE files (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			path TEXT NOT NULL,
			language TEXT NOT NULL,
			hash TEXT NOT NULL,
			size INTEGER NOT NULL,
			mtime REAL NOT NULL,
			lines INTEGER NOT NULL,
			indexed_at TEXT NOT NULL,
			dir TEXT GENERATED ALWAYS AS (coalesce(nullif(rtrim(rtrim(path, replace(path, '/', '')), '/'), ''), '.')) VIRTUAL,
			UNIQUE (project_id, path)
		);
		CREATE INDEX files_dir ON files(project_id, dir);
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
		CREATE TABLE imports (
			id INTEGER PRIMARY KEY,
			file_id INTEGER NOT NULL REFERENCES files(id) ON DELETE CASCADE,
			raw TEXT NOT NULL,
			line INTEGER NOT NULL,
			to_file_id INTEGER REFERENCES files(id) ON DELETE SET NULL,
			to_dir TEXT,
			to_module TEXT,
			uses INTEGER NOT NULL DEFAULT 0,
			dependency_id INTEGER REFERENCES dependencies(id) ON DELETE SET NULL
		);
		CREATE INDEX imports_file ON imports(file_id);
		CREATE INDEX imports_to_file ON imports(to_file_id);
		CREATE INDEX imports_to_dir ON imports(to_dir);
		CREATE INDEX imports_dependency ON imports(dependency_id);
		CREATE TABLE refs (
			id INTEGER PRIMARY KEY,
			file_id INTEGER NOT NULL REFERENCES files(id) ON DELETE CASCADE,
			line INTEGER NOT NULL,
			name TEXT NOT NULL,
			qualified INTEGER NOT NULL,
			symbol_id INTEGER REFERENCES symbols(id) ON DELETE SET NULL,
			caller_id INTEGER REFERENCES symbols(id) ON DELETE SET NULL
		);
		CREATE INDEX refs_name ON refs(name);
		CREATE INDEX refs_file ON refs(file_id, line);
		CREATE INDEX refs_symbol ON refs(symbol_id);
		CREATE INDEX refs_caller ON refs(caller_id);
		CREATE TABLE literals (
			id INTEGER PRIMARY KEY,
			file_id INTEGER NOT NULL REFERENCES files(id) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			value TEXT NOT NULL,
			line INTEGER NOT NULL
		);
		CREATE INDEX literals_value ON literals(value);
		CREATE INDEX literals_file ON literals(file_id);
		CREATE TABLE index_runs (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			commit_sha TEXT NOT NULL,
			started_at TEXT NOT NULL,
			seconds REAL NOT NULL,
			files INTEGER NOT NULL,
			added INTEGER NOT NULL,
			changed INTEGER NOT NULL,
			removed INTEGER NOT NULL,
			symbols INTEGER NOT NULL,
			imports INTEGER NOT NULL,
			refs INTEGER NOT NULL,
			task_changes INTEGER NOT NULL DEFAULT 0
		);
		CREATE INDEX index_runs_project ON index_runs(project_id, id);
		CREATE TABLE index_run_files (
			run_id INTEGER NOT NULL REFERENCES index_runs(id) ON DELETE CASCADE,
			path TEXT NOT NULL,
			change TEXT NOT NULL
		);
		CREATE INDEX index_run_files_run ON index_run_files(run_id);
		CREATE INDEX index_run_files_path ON index_run_files(path);
		CREATE TABLE index_run_uses (
			run_id INTEGER NOT NULL REFERENCES index_runs(id) ON DELETE CASCADE,
			path TEXT NOT NULL,
			refs_in INTEGER NOT NULL,
			used_by INTEGER NOT NULL,
			importers INTEGER NOT NULL,
			PRIMARY KEY (run_id, path)
		) WITHOUT ROWID;
		CREATE INDEX index_run_uses_path ON index_run_uses(path);
		CREATE TABLE symbol_uses (
			symbol_id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			refs INTEGER NOT NULL,
			files INTEGER NOT NULL,
			callers INTEGER NOT NULL,
			outside INTEGER NOT NULL,
			calls INTEGER NOT NULL,
			tasks INTEGER NOT NULL,
			unused INTEGER NOT NULL
		);
		CREATE INDEX symbol_uses_refs ON symbol_uses(project_id, refs);
		CREATE TABLE file_uses (
			file_id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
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
		CREATE INDEX file_uses_project ON file_uses(project_id);
		CREATE TABLE dir_uses (
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			dir TEXT NOT NULL,
			depth INTEGER NOT NULL,
			files INTEGER NOT NULL,
			symbols INTEGER NOT NULL,
			refs_in INTEGER NOT NULL,
			refs_out INTEGER NOT NULL,
			used_by INTEGER NOT NULL,
			uses INTEGER NOT NULL,
			importers INTEGER NOT NULL,
			unused INTEGER NOT NULL,
			tasks INTEGER NOT NULL,
			PRIMARY KEY (project_id, dir)
		);
		CREATE TABLE file_links (
			from_id INTEGER NOT NULL,
			to_id INTEGER NOT NULL,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			refs INTEGER NOT NULL,
			imports INTEGER NOT NULL,
			PRIMARY KEY (from_id, to_id)
		) WITHOUT ROWID;
		CREATE INDEX file_links_to ON file_links(to_id);
		CREATE INDEX file_links_project ON file_links(project_id);
		CREATE TABLE file_pairs (
			a_id INTEGER NOT NULL,
			b_id INTEGER NOT NULL,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			tasks INTEGER NOT NULL,
			commits INTEGER NOT NULL,
			PRIMARY KEY (a_id, b_id)
		) WITHOUT ROWID;
		CREATE INDEX file_pairs_b ON file_pairs(b_id);
		CREATE INDEX file_pairs_project ON file_pairs(project_id);
		CREATE TABLE dependency_uses (
			dependency_id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			files INTEGER NOT NULL,
			imports INTEGER NOT NULL,
			uses INTEGER NOT NULL
		);
		CREATE INDEX dependency_uses_project ON dependency_uses(project_id);
		CREATE TABLE literal_uses (
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			value TEXT NOT NULL,
			places INTEGER NOT NULL,
			files INTEGER NOT NULL,
			PRIMARY KEY (project_id, kind, value)
		) WITHOUT ROWID;
		CREATE TABLE tasks (
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			id INTEGER NOT NULL,
			slug TEXT NOT NULL,
			file TEXT NOT NULL,
			words TEXT NOT NULL,
			created_at TEXT NOT NULL,
			PRIMARY KEY (project_id, id)
		);
		CREATE TABLE task_fields (
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			key TEXT NOT NULL,
			value TEXT NOT NULL,
			place INTEGER NOT NULL,
			PRIMARY KEY (project_id, task_id, key),
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE INDEX task_fields_value ON task_fields(project_id, key, value);
		CREATE TABLE task_revisions (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			agent TEXT NOT NULL,
			at TEXT NOT NULL,
			key TEXT NOT NULL,
			from_value TEXT,
			to_value TEXT,
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE INDEX task_revisions_task ON task_revisions(project_id, task_id, id);
		CREATE TABLE task_board_revisions (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			key TEXT NOT NULL,
			agent TEXT NOT NULL,
			at TEXT NOT NULL,
			from_value TEXT,
			to_value TEXT
		);
		CREATE INDEX task_board_revisions_key ON task_board_revisions(project_id, key, id);
		CREATE TABLE task_questions (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			label TEXT NOT NULL,
			text TEXT NOT NULL,
			asked_by TEXT NOT NULL,
			asked_at TEXT NOT NULL,
			answer TEXT,
			answered_by TEXT,
			answered_at TEXT,
			why TEXT NOT NULL DEFAULT '',
			shape TEXT NOT NULL DEFAULT 'text',
			choices TEXT NOT NULL DEFAULT '',
			session TEXT NOT NULL DEFAULT '',
			point TEXT NOT NULL DEFAULT '',
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE INDEX task_questions_task ON task_questions(project_id, task_id, label);
		CREATE INDEX task_questions_session ON task_questions(session, label);
		CREATE TABLE session_questions (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			session TEXT NOT NULL,
			label TEXT NOT NULL,
			point TEXT NOT NULL,
			text TEXT NOT NULL,
			asked_at TEXT NOT NULL,
			answer TEXT,
			answered_by TEXT,
			answered_at TEXT,
			UNIQUE (project_id, session, label)
		);
		CREATE TABLE task_sections (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			heading TEXT NOT NULL,
			body TEXT NOT NULL,
			agent TEXT NOT NULL,
			at TEXT NOT NULL,
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE INDEX task_sections_task ON task_sections(project_id, task_id, heading);
		CREATE TABLE task_notes (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			n INTEGER NOT NULL,
			agent TEXT NOT NULL,
			state TEXT NOT NULL,
			commit_sha TEXT NOT NULL,
			line TEXT NOT NULL,
			body TEXT NOT NULL,
			at TEXT NOT NULL,
			UNIQUE (project_id, task_id, n),
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE TABLE task_changes (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			commit_sha TEXT NOT NULL,
			author TEXT NOT NULL,
			at TEXT NOT NULL,
			subject TEXT NOT NULL,
			path TEXT NOT NULL,
			added INTEGER NOT NULL,
			removed INTEGER NOT NULL,
			UNIQUE (project_id, task_id, commit_sha, path),
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE INDEX task_changes_path ON task_changes(project_id, path);
		CREATE INDEX task_changes_commit ON task_changes(project_id, commit_sha);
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
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			rel TEXT NOT NULL,
			target TEXT NOT NULL,
			commit_sha TEXT NOT NULL,
			at TEXT NOT NULL,
			PRIMARY KEY (project_id, task_id, rel, target),
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE INDEX task_links_target ON task_links(project_id, rel, target);
		CREATE TABLE task_steps (
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			n INTEGER NOT NULL,
			path TEXT NOT NULL,
			line INTEGER NOT NULL,
			symbol TEXT NOT NULL,
			what TEXT NOT NULL,
			PRIMARY KEY (project_id, task_id, n),
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE INDEX task_steps_path ON task_steps(project_id, path);
		CREATE INDEX task_steps_symbol ON task_steps(project_id, symbol);
		CREATE TABLE task_gates (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			ran TEXT NOT NULL,
			exit INTEGER NOT NULL,
			cause TEXT NOT NULL,
			head TEXT NOT NULL,
			output TEXT NOT NULL,
			status TEXT NOT NULL,
			at TEXT NOT NULL,
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE INDEX task_gates_task ON task_gates(project_id, task_id, id);
		CREATE TABLE task_outcomes (
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			seconds INTEGER,
			turns INTEGER NOT NULL,
			gate_runs INTEGER NOT NULL,
			gate_first TEXT NOT NULL,
			reopens INTEGER NOT NULL,
			rejections INTEGER NOT NULL,
			lines_added INTEGER NOT NULL,
			lines_removed INTEGER NOT NULL,
			first_pass INTEGER,
			at TEXT NOT NULL,
			PRIMARY KEY (project_id, task_id),
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE TABLE task_outcome_models (
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			agent TEXT NOT NULL,
			model TEXT NOT NULL,
			input INTEGER NOT NULL,
			output INTEGER NOT NULL,
			cache_write INTEGER NOT NULL,
			cache_read INTEGER NOT NULL,
			turns INTEGER NOT NULL,
			PRIMARY KEY (project_id, task_id, agent, model),
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE TABLE memory_records (
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			ref TEXT NOT NULL,
			t TEXT NOT NULL,
			q TEXT NOT NULL,
			linked_at TEXT NOT NULL,
			PRIMARY KEY (project_id, ref)
		);
		CREATE TABLE memory_links (
			project_id INTEGER NOT NULL,
			ref TEXT NOT NULL,
			kind TEXT NOT NULL,
			target TEXT NOT NULL,
			path TEXT NOT NULL,
			PRIMARY KEY (project_id, ref, kind, target, path),
			FOREIGN KEY (project_id, ref) REFERENCES memory_records(project_id, ref) ON DELETE CASCADE
		) WITHOUT ROWID;
		CREATE INDEX memory_links_target ON memory_links(project_id, kind, target);
		CREATE INDEX memory_links_path ON memory_links(project_id, path);
		CREATE TABLE memory_candidates (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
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
		CREATE INDEX memory_candidates_status ON memory_candidates(project_id, status, id);
		CREATE TABLE memory_modes (
			project_id INTEGER PRIMARY KEY REFERENCES projects(id) ON DELETE CASCADE,
			auto INTEGER NOT NULL,
			at TEXT NOT NULL
		);
		CREATE TABLE changelog_targets (
			project_id INTEGER PRIMARY KEY REFERENCES projects(id) ON DELETE CASCADE,
			folder TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE TABLE changelog_entries (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			version TEXT NOT NULL,
			description TEXT NOT NULL,
			written_path TEXT,
			written_at TEXT,
			at TEXT NOT NULL,
			UNIQUE (project_id, version)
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
		CREATE TABLE design_boards (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			name TEXT NOT NULL,
			kind TEXT NOT NULL,
			round INTEGER NOT NULL,
			at TEXT NOT NULL,
			UNIQUE (project_id, name)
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
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			name TEXT NOT NULL,
			chosen INTEGER NOT NULL,
			palette TEXT NOT NULL,
			spec TEXT NOT NULL,
			at TEXT NOT NULL,
			UNIQUE (project_id, name)
		);
		CREATE TABLE design_concept_images (
			concept_id INTEGER NOT NULL REFERENCES design_concepts(id) ON DELETE CASCADE,
			image_id INTEGER NOT NULL REFERENCES design_images(id) ON DELETE CASCADE,
			takes TEXT NOT NULL,
			PRIMARY KEY (concept_id, image_id)
		);
		CREATE TABLE scout_sources (
			id INTEGER PRIMARY KEY,
			kind TEXT NOT NULL,
			name TEXT NOT NULL,
			query TEXT NOT NULL,
			active INTEGER NOT NULL,
			at TEXT NOT NULL,
			UNIQUE (kind, name)
		);
		CREATE TABLE scout_items (
			id INTEGER PRIMARY KEY,
			key TEXT NOT NULL UNIQUE,
			source TEXT NOT NULL,
			kind TEXT NOT NULL,
			title TEXT NOT NULL,
			url TEXT NOT NULL,
			link TEXT NOT NULL,
			image TEXT NOT NULL,
			score INTEGER NOT NULL,
			description TEXT NOT NULL,
			language TEXT NOT NULL,
			topics TEXT NOT NULL,
			readme TEXT NOT NULL,
			hash TEXT NOT NULL,
			mark TEXT NOT NULL,
			note TEXT NOT NULL,
			first_seen TEXT NOT NULL,
			last_seen TEXT NOT NULL
		);
		CREATE INDEX scout_items_source ON scout_items(source, last_seen);
		CREATE TABLE scout_scores (
			item_id INTEGER NOT NULL REFERENCES scout_items(id) ON DELETE CASCADE,
			day TEXT NOT NULL,
			score INTEGER NOT NULL,
			PRIMARY KEY (item_id, day)
		);
		CREATE TABLE scout_runs (
			id INTEGER PRIMARY KEY,
			at TEXT NOT NULL,
			seconds REAL NOT NULL,
			fresh INTEGER NOT NULL,
			changed INTEGER NOT NULL,
			same INTEGER NOT NULL,
			failed TEXT NOT NULL
		);
		INSERT INTO scout_sources (kind, name, query, active, at) VALUES
			('reddit', 'ClaudeAI', '', 1, '2026-12-05T00:00:00Z'),
			('reddit', 'ClaudeCode', '', 1, '2026-12-05T00:00:00Z'),
			('reddit', 'AI_Agents', '', 1, '2026-12-05T00:00:00Z'),
			('reddit', 'LocalLLaMA', '', 1, '2026-12-05T00:00:00Z'),
			('reddit', 'ChatGPTCoding', '', 1, '2026-12-05T00:00:00Z'),
			('reddit', 'mcp', '', 1, '2026-12-05T00:00:00Z'),
			('reddit', 'MachineLearning', '', 1, '2026-12-05T00:00:00Z'),
			('reddit', 'programming', '', 1, '2026-12-05T00:00:00Z'),
			('github', 'ai-agents', 'topic:ai-agents', 1, '2026-12-05T00:00:00Z'),
			('github', 'claude-code', 'topic:claude-code', 1, '2026-12-05T00:00:00Z'),
			('github', 'mcp', 'topic:mcp', 1, '2026-12-05T00:00:00Z'),
			('github', 'llm', 'topic:llm', 1, '2026-12-05T00:00:00Z'),
			('github', 'agent-memory', 'topic:agent-memory', 1, '2026-12-05T00:00:00Z'),
			('github', 'coding-agent', 'topic:coding-agent', 1, '2026-12-05T00:00:00Z');
		""",
		"""
		DROP TABLE memory_links;
		DROP TABLE memory_records;
		CREATE TABLE memory_records (
			id INTEGER PRIMARY KEY,
			project_id INTEGER REFERENCES projects(id) ON DELETE CASCADE,
			n TEXT NOT NULL,
			t TEXT NOT NULL,
			p TEXT NOT NULL DEFAULT '',
			c TEXT NOT NULL DEFAULT '',
			k TEXT NOT NULL DEFAULT '',
			q TEXT NOT NULL,
			a TEXT NOT NULL,
			s TEXT NOT NULL DEFAULT '',
			graph TEXT NOT NULL DEFAULT 'knowledge',
			decision TEXT NOT NULL DEFAULT '',
			replaced_by INTEGER REFERENCES memory_records(id) ON DELETE SET NULL,
			linked_at TEXT NOT NULL DEFAULT ''
		);
		CREATE UNIQUE INDEX memory_records_n ON memory_records(coalesce(project_id, 0), n);
		CREATE INDEX memory_records_t ON memory_records(project_id, t);
		ALTER TABLE memory_candidates DROP COLUMN store;
		CREATE TABLE links (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			source_kind TEXT NOT NULL,
			source_id INTEGER NOT NULL,
			rel TEXT NOT NULL,
			target_kind TEXT NOT NULL,
			target TEXT NOT NULL,
			path TEXT NOT NULL DEFAULT '',
			commit_sha TEXT NOT NULL DEFAULT '',
			at TEXT NOT NULL,
			UNIQUE (project_id, source_kind, source_id, rel, target_kind, target, path)
		);
		CREATE INDEX links_target ON links(project_id, target_kind, target);
		CREATE INDEX links_path ON links(project_id, path);
		CREATE INDEX links_source ON links(source_kind, source_id);
		CREATE VIRTUAL TABLE search USING fts5(kind UNINDEXED, ref UNINDEXED, title, body, tokenize = 'porter unicode61');
		CREATE TABLE vectors (
			hash TEXT PRIMARY KEY,
			model TEXT NOT NULL,
			size INTEGER NOT NULL,
			vector BLOB NOT NULL,
			at TEXT NOT NULL
		) WITHOUT ROWID;
		CREATE TABLE packs (
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			commit_sha TEXT NOT NULL,
			body TEXT NOT NULL,
			at TEXT NOT NULL,
			PRIMARY KEY (project_id, kind)
		);
		""",
		"""
		CREATE TABLE plans (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			title TEXT NOT NULL,
			task_id INTEGER,
			commit_sha TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX plans_project ON plans(project_id);
		CREATE TABLE plan_nodes (
			id INTEGER PRIMARY KEY,
			plan_id INTEGER NOT NULL REFERENCES plans(id) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			name TEXT NOT NULL,
			note TEXT NOT NULL,
			target_kind TEXT NOT NULL,
			target TEXT NOT NULL,
			state TEXT NOT NULL,
			UNIQUE (plan_id, name)
		);
		CREATE TABLE evaluations (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			session TEXT NOT NULL,
			question TEXT NOT NULL,
			answer TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX evaluations_project ON evaluations(project_id, at);
		INSERT INTO scout_sources (kind, name, query, active, at) VALUES
			('trending', 'daily', '', 1, '2026-12-07T00:00:00Z'),
			('trending', 'weekly', '', 1, '2026-12-07T00:00:00Z');
		""",
		"""
		ALTER TABLE memory_candidates ADD COLUMN graph TEXT NOT NULL DEFAULT 'knowledge';
		ALTER TABLE memory_candidates ADD COLUMN decision TEXT NOT NULL DEFAULT '';
		""",
		"""
		ALTER TABLE tasks ADD COLUMN parent TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN depends TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN relations TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN title TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN type TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN domain TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN size TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN status TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN tree TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN session TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN review TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN blocked_from TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN retries TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN github TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN assignee TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN description TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN tags TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN scope TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN repos TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN skills TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN base TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN commits TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN updated_at TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN images TEXT NOT NULL DEFAULT '';
		ALTER TABLE tasks ADD COLUMN fanout TEXT NOT NULL DEFAULT '';
		UPDATE tasks SET
			parent = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'parent'), ''),
			depends = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'depends'), ''),
			relations = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'relations'), ''),
			title = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'title'), ''),
			type = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'type'), ''),
			domain = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'domain'), ''),
			size = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'size'), ''),
			status = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'status'), ''),
			tree = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'tree'), ''),
			session = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'session'), ''),
			review = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'review'), ''),
			blocked_from = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'blocked_from'), ''),
			retries = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'retries'), ''),
			github = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'github'), ''),
			assignee = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'assignee'), ''),
			description = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'description'), ''),
			tags = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'tags'), ''),
			scope = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'scope'), ''),
			repos = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'repos'), ''),
			skills = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'skills'), ''),
			base = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'base'), ''),
			commits = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'commits'), ''),
			updated_at = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'updated_at'), ''),
			images = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'images'), ''),
			fanout = coalesce((SELECT value FROM task_fields f WHERE f.project_id = tasks.project_id AND f.task_id = tasks.id AND f.key = 'fanout'), '');
		DROP TABLE task_fields;
		CREATE INDEX tasks_status ON tasks(project_id, status);
		CREATE INDEX tasks_tree ON tasks(project_id, tree);
		CREATE INDEX tasks_session ON tasks(project_id, session);
		CREATE TABLE questions (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			task_id INTEGER,
			session TEXT NOT NULL DEFAULT '',
			label TEXT NOT NULL,
			point TEXT NOT NULL DEFAULT '',
			text TEXT NOT NULL,
			asked_by TEXT NOT NULL DEFAULT '',
			asked_at TEXT NOT NULL,
			answer TEXT,
			answered_by TEXT,
			answered_at TEXT,
			why TEXT NOT NULL DEFAULT '',
			shape TEXT NOT NULL DEFAULT 'text',
			choices TEXT NOT NULL DEFAULT '',
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE INDEX questions_task ON questions(project_id, task_id);
		CREATE UNIQUE INDEX questions_session ON questions(project_id, session, label) WHERE task_id IS NULL;
		INSERT INTO questions (project_id, task_id, session, label, point, text, asked_by, asked_at, answer, answered_by, answered_at, why, shape, choices)
			SELECT project_id, task_id, session, label, point, text, asked_by, asked_at, answer, answered_by, answered_at, why, shape, choices FROM task_questions ORDER BY id;
		INSERT INTO questions (project_id, task_id, session, label, point, text, asked_at, answer, answered_by, answered_at)
			SELECT project_id, NULL, session, label, point, text, asked_at, answer, answered_by, answered_at FROM session_questions ORDER BY id;
		DROP TABLE task_questions;
		DROP TABLE session_questions;
		INSERT OR IGNORE INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at)
			SELECT project_id, 'task', task_id, CASE rel WHEN 'file' THEN 'changes' ELSE rel END, CASE rel WHEN 'file' THEN 'file' ELSE 'task' END, target, CASE rel WHEN 'file' THEN target ELSE '' END, commit_sha, at FROM task_links;
		DROP TABLE task_links;
		INSERT OR IGNORE INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at)
			SELECT e.project_id, 'changelog_entry', i.entry_id, CASE i.included WHEN 1 THEN 'includes' ELSE 'excludes' END, 'task', i.task_id, '', '', e.at FROM changelog_items i JOIN changelog_entries e ON e.id = i.entry_id;
		DROP TABLE changelog_items;
		INSERT OR IGNORE INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at)
			SELECT c.project_id, 'concept', x.concept_id, 'takes', 'image', x.image_id, x.takes, '', c.at FROM design_concept_images x JOIN design_concepts c ON c.id = x.concept_id;
		DROP TABLE design_concept_images;
		""",
		"""
		CREATE TABLE commits (
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			sha TEXT NOT NULL,
			branch TEXT NOT NULL,
			parent TEXT NOT NULL,
			at TEXT NOT NULL,
			PRIMARY KEY (project_id, sha)
		) WITHOUT ROWID;
		CREATE INDEX commits_at ON commits(project_id, at);
		CREATE TABLE blobs (
			id INTEGER PRIMARY KEY,
			hash TEXT NOT NULL UNIQUE,
			language TEXT NOT NULL,
			size INTEGER NOT NULL,
			lines INTEGER NOT NULL,
			parsed_at TEXT NOT NULL
		);
		CREATE TABLE trees (
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			commit_sha TEXT NOT NULL,
			path TEXT NOT NULL,
			blob_id INTEGER NOT NULL REFERENCES blobs(id),
			PRIMARY KEY (project_id, commit_sha, path)
		) WITHOUT ROWID;
		CREATE INDEX trees_blob ON trees(blob_id);
		CREATE TABLE symbol_keys (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			key TEXT NOT NULL,
			UNIQUE (project_id, key)
		);
		CREATE TABLE blob_symbols (
			blob_id INTEGER NOT NULL REFERENCES blobs(id) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			name TEXT NOT NULL,
			container TEXT,
			line INTEGER NOT NULL,
			end_line INTEGER NOT NULL,
			signature TEXT NOT NULL,
			body TEXT NOT NULL
		);
		CREATE INDEX blob_symbols_blob ON blob_symbols(blob_id);
		CREATE INDEX blob_symbols_name ON blob_symbols(name);
		ALTER TABLE symbols ADD COLUMN key_id INTEGER REFERENCES symbol_keys(id);
		CREATE INDEX symbols_key ON symbols(key_id);
		CREATE TABLE task_contexts (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			session TEXT NOT NULL,
			tool TEXT NOT NULL,
			target TEXT NOT NULL,
			transcript TEXT NOT NULL,
			start INTEGER NOT NULL,
			length INTEGER NOT NULL,
			at TEXT NOT NULL,
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE INDEX task_contexts_task ON task_contexts(project_id, task_id);
		CREATE TABLE solutions (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			plan_id INTEGER REFERENCES plans(id) ON DELETE SET NULL,
			commit_sha TEXT NOT NULL,
			contexts INTEGER NOT NULL,
			tools TEXT NOT NULL,
			at TEXT NOT NULL,
			UNIQUE (project_id, task_id, commit_sha),
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE TABLE recurrences (
			id INTEGER PRIMARY KEY,
			hash TEXT NOT NULL UNIQUE,
			tokens INTEGER NOT NULL,
			count INTEGER NOT NULL,
			sample TEXT NOT NULL
		);
		CREATE TABLE recurrence_uses (
			recurrence_id INTEGER NOT NULL REFERENCES recurrences(id) ON DELETE CASCADE,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			path TEXT NOT NULL,
			line INTEGER NOT NULL,
			end_line INTEGER NOT NULL,
			PRIMARY KEY (recurrence_id, project_id, path, line)
		) WITHOUT ROWID;
		CREATE INDEX recurrence_uses_path ON recurrence_uses(project_id, path);
		""",
		"""
		ALTER TABLE files ADD COLUMN generated TEXT NOT NULL DEFAULT '';
		UPDATE files SET mtime = 0;
		CREATE TABLE doc_baselines (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			doc TEXT NOT NULL,
			line INTEGER NOT NULL,
			kind TEXT NOT NULL,
			target TEXT NOT NULL,
			state TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX doc_baselines_project ON doc_baselines(project_id, doc);
		ALTER TABLE design_boards ADD COLUMN findings INTEGER NOT NULL DEFAULT 0;
		UPDATE design_boards SET findings = coalesce((SELECT max(p.n) FROM design_pins p JOIN design_images i ON i.id = p.image_id WHERE i.board_id = design_boards.id), 0);
		ALTER TABLE design_images ADD COLUMN tab BLOB NOT NULL DEFAULT x'';
		ALTER TABLE design_images ADD COLUMN small TEXT NOT NULL DEFAULT '';
		ALTER TABLE design_concepts ADD COLUMN entry TEXT NOT NULL DEFAULT '';
		CREATE TABLE design_ledger (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			subject TEXT NOT NULL,
			image_id INTEGER REFERENCES design_images(id) ON DELETE CASCADE,
			source TEXT NOT NULL,
			licence TEXT NOT NULL,
			author TEXT NOT NULL,
			at TEXT NOT NULL,
			UNIQUE (project_id, kind, subject)
		);
		CREATE INDEX design_ledger_image ON design_ledger(image_id);
		INSERT INTO design_ledger (project_id, kind, subject, image_id, source, licence, author, at)
			SELECT b.project_id, 'image', CAST(i.id AS TEXT), i.id, i.source, '', '', i.at FROM design_images i JOIN design_boards b ON b.id = i.board_id;
		CREATE TABLE design_rules (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			category TEXT NOT NULL,
			pattern TEXT NOT NULL,
			style TEXT NOT NULL,
			colour TEXT NOT NULL,
			type TEXT NOT NULL,
			effects TEXT NOT NULL,
			decision TEXT NOT NULL,
			anti TEXT NOT NULL,
			severity TEXT NOT NULL,
			reason TEXT NOT NULL,
			confidence REAL,
			at TEXT NOT NULL,
			UNIQUE (project_id, category)
		);
		""",
		"""
		CREATE TABLE memory_private (
			store TEXT PRIMARY KEY,
			at TEXT NOT NULL
		) WITHOUT ROWID;
		CREATE TABLE memory_proofs (
			record_id INTEGER PRIMARY KEY REFERENCES memory_records(id) ON DELETE CASCADE,
			rule TEXT NOT NULL,
			what TEXT NOT NULL,
			model TEXT NOT NULL,
			command TEXT NOT NULL,
			covers TEXT NOT NULL,
			commit_sha TEXT NOT NULL,
			stale INTEGER NOT NULL DEFAULT 0,
			at TEXT NOT NULL
		);
		CREATE TABLE evaluation_runs (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			bench TEXT NOT NULL,
			ran TEXT NOT NULL,
			numbers TEXT NOT NULL,
			verdict TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX evaluation_runs_bench ON evaluation_runs(project_id, bench, at);
		ALTER TABLE changelog_entries ADD COLUMN not_before TEXT NOT NULL DEFAULT '';
		CREATE TABLE task_accepts (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			who TEXT NOT NULL,
			reason TEXT NOT NULL,
			head TEXT NOT NULL,
			at TEXT NOT NULL,
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE INDEX task_accepts_task ON task_accepts(project_id, task_id, id);
		CREATE TABLE task_properties (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL,
			task_id INTEGER NOT NULL,
			name TEXT NOT NULL,
			says TEXT NOT NULL,
			commit_sha TEXT NOT NULL,
			agent TEXT NOT NULL,
			at TEXT NOT NULL,
			UNIQUE (project_id, name),
			FOREIGN KEY (project_id, task_id) REFERENCES tasks(project_id, id) ON DELETE CASCADE
		);
		CREATE TABLE task_property_blobs (
			property_id INTEGER NOT NULL REFERENCES task_properties(id) ON DELETE CASCADE,
			path TEXT NOT NULL,
			blob TEXT NOT NULL,
			PRIMARY KEY (property_id, path)
		) WITHOUT ROWID;
		CREATE INDEX task_property_blobs_path ON task_property_blobs(path);
		CREATE TABLE task_suites (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			head TEXT NOT NULL,
			ran TEXT NOT NULL,
			exit INTEGER NOT NULL,
			output TEXT NOT NULL,
			status TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX task_suites_head ON task_suites(project_id, head, id);
		CREATE TABLE task_schedules (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			due TEXT NOT NULL,
			every INTEGER NOT NULL DEFAULT 0,
			agent TEXT NOT NULL,
			at TEXT NOT NULL,
			ran_at TEXT
		);
		CREATE INDEX task_schedules_due ON task_schedules(project_id, ran_at, due);
		CREATE TRIGGER task_revisions_append BEFORE UPDATE ON task_revisions BEGIN
			SELECT RAISE(ABORT, 'task_revisions is append only');
		END;
		CREATE TRIGGER task_revisions_keep BEFORE DELETE ON task_revisions WHEN EXISTS (SELECT 1 FROM tasks WHERE project_id = OLD.project_id AND id = OLD.task_id) BEGIN
			SELECT RAISE(ABORT, 'task_revisions is append only');
		END;
		""",
		"""
		ALTER TABLE questions ADD COLUMN suggestion TEXT;
		""",
		"""
		ALTER TABLE questions ADD COLUMN options TEXT;
		ALTER TABLE questions ADD COLUMN summary TEXT;
		ALTER TABLE questions ADD COLUMN unchecked TEXT;
		""",
		"""
		CREATE TABLE hosts (
			host TEXT PRIMARY KEY,
			version TEXT NOT NULL,
			at TEXT NOT NULL
		) WITHOUT ROWID;
		""",
		"""
		CREATE TABLE settings (
			key TEXT PRIMARY KEY,
			value TEXT NOT NULL,
			at TEXT NOT NULL
		) WITHOUT ROWID;
		""",
		"""
		CREATE TABLE transcript_tallies (
			path TEXT PRIMARY KEY,
			size INTEGER NOT NULL,
			changed INTEGER NOT NULL,
			input REAL NOT NULL,
			cache_write REAL NOT NULL,
			cache_read REAL NOT NULL,
			output REAL NOT NULL
		) WITHOUT ROWID;
		""",
		"""
		CREATE TABLE legacy_files (
			path TEXT PRIMARY KEY,
			at TEXT NOT NULL
		) WITHOUT ROWID;
		""",
		"""
		ALTER TABLE questions ADD COLUMN command TEXT NOT NULL DEFAULT '';
		ALTER TABLE questions ADD COLUMN link TEXT NOT NULL DEFAULT '';
		ALTER TABLE questions ADD COLUMN outcome TEXT;
		ALTER TABLE questions ADD COLUMN delivered TEXT;
		""",
		"""
		ALTER TABLE questions ADD COLUMN context TEXT NOT NULL DEFAULT '';
		ALTER TABLE questions ADD COLUMN turn TEXT NOT NULL DEFAULT '';
		""",
		"""
		CREATE TABLE project_facts (
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			key TEXT NOT NULL,
			name TEXT NOT NULL,
			kind TEXT NOT NULL,
			value TEXT NOT NULL,
			PRIMARY KEY (project_id, key, name)
		) WITHOUT ROWID;
		""",
		"""
		CREATE TABLE accounts (
			email TEXT PRIMARY KEY,
			name TEXT NOT NULL,
			org TEXT NOT NULL,
			plan TEXT NOT NULL,
			active INTEGER NOT NULL DEFAULT 0
		) WITHOUT ROWID;
		CREATE TABLE account_usage (
			email TEXT PRIMARY KEY REFERENCES accounts(email) ON DELETE CASCADE,
			five_pct REAL,
			five_reset INTEGER,
			seven_pct REAL,
			seven_reset INTEGER,
			fable_pct REAL,
			fable_reset INTEGER,
			credits_pct REAL,
			credits_used REAL,
			credits_limit REAL,
			credits_currency TEXT,
			credits_places INTEGER,
			polled_at INTEGER,
			due INTEGER,
			retry INTEGER,
			wait INTEGER,
			error TEXT
		) WITHOUT ROWID;
		""",
		"""
		CREATE TABLE statusline_sessions (
			session TEXT PRIMARY KEY,
			dir TEXT,
			model TEXT,
			cost REAL,
			duration_ms REAL,
			context_pct REAL,
			five_pct REAL,
			five_reset INTEGER,
			seven_pct REAL,
			seven_reset INTEGER,
			input_at REAL,
			mode TEXT,
			tokens_in REAL,
			tokens_out REAL,
			scanner INTEGER,
			agents_running INTEGER,
			agents_at INTEGER
		) WITHOUT ROWID;
		CREATE INDEX statusline_sessions_input ON statusline_sessions(input_at);
		CREATE TABLE statusline_files (
			session TEXT NOT NULL REFERENCES statusline_sessions(session) ON DELETE CASCADE,
			path TEXT NOT NULL,
			read_to INTEGER NOT NULL,
			PRIMARY KEY (session, path)
		) WITHOUT ROWID;
		CREATE TABLE statusline_messages (
			session TEXT NOT NULL REFERENCES statusline_sessions(session) ON DELETE CASCADE,
			message TEXT NOT NULL,
			tokens_in REAL NOT NULL,
			tokens_out REAL NOT NULL,
			PRIMARY KEY (session, message)
		) WITHOUT ROWID;
		CREATE TABLE statusline_background (
			session TEXT NOT NULL REFERENCES statusline_sessions(session) ON DELETE CASCADE,
			id TEXT NOT NULL,
			kind TEXT NOT NULL,
			launched_at TEXT NOT NULL,
			status TEXT NOT NULL,
			status_at TEXT NOT NULL,
			place INTEGER NOT NULL,
			PRIMARY KEY (session, id)
		) WITHOUT ROWID;
		""",
		"""
		UPDATE questions SET why = '' WHERE why LIKE 'asked in the chat of session %';
		""",
		"""
		INSERT OR IGNORE INTO links (project_id, source_kind, source_id, rel, target_kind, target, path, commit_sha, at)
			SELECT project_id, 'question', id, 'asks', 'task', CAST(task_id AS TEXT), '', '', asked_at FROM questions WHERE task_id IS NOT NULL;
		""",
		"""
		ALTER TABLE questions ADD COLUMN skipped_at TEXT;
		CREATE TABLE reviews (
			id INTEGER PRIMARY KEY,
			kind TEXT NOT NULL DEFAULT 'plan',
			title TEXT NOT NULL DEFAULT '',
			session TEXT NOT NULL DEFAULT '',
			dir TEXT NOT NULL DEFAULT '',
			state TEXT NOT NULL DEFAULT 'open',
			round INTEGER NOT NULL DEFAULT 1,
			head TEXT NOT NULL DEFAULT '',
			view TEXT NOT NULL DEFAULT 'sides',
			label TEXT NOT NULL DEFAULT '',
			plan_id INTEGER REFERENCES plans(id) ON DELETE SET NULL,
			gated INTEGER NOT NULL DEFAULT 0,
			verdict TEXT NOT NULL DEFAULT '',
			sent_at TEXT,
			rev INTEGER NOT NULL DEFAULT 0,
			created_at TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX reviews_session ON reviews(session, gated);
		CREATE INDEX reviews_plan ON reviews(plan_id);
		CREATE UNIQUE INDEX reviews_sheet ON reviews(kind, dir) WHERE kind = 'questions';
		CREATE UNIQUE INDEX reviews_live ON reviews(kind, session) WHERE kind = 'live';
		CREATE TABLE review_changes (
			id INTEGER PRIMARY KEY,
			review_id INTEGER NOT NULL REFERENCES reviews(id) ON DELETE CASCADE,
			n INTEGER NOT NULL,
			title TEXT NOT NULL DEFAULT '',
			why TEXT NOT NULL DEFAULT '',
			path TEXT NOT NULL,
			base TEXT,
			proposed TEXT NOT NULL,
			diff TEXT NOT NULL DEFAULT '',
			keys TEXT NOT NULL DEFAULT '',
			status TEXT NOT NULL DEFAULT 'pending',
			edited INTEGER NOT NULL DEFAULT 0,
			commit_sha TEXT NOT NULL DEFAULT '',
			UNIQUE (review_id, n)
		);
		CREATE INDEX review_changes_path ON review_changes(path);
		CREATE TABLE review_comments (
			id INTEGER PRIMARY KEY,
			review_id INTEGER NOT NULL REFERENCES reviews(id) ON DELETE CASCADE,
			scope TEXT NOT NULL,
			change_n INTEGER,
			side TEXT,
			line INTEGER,
			end_line INTEGER,
			text TEXT NOT NULL DEFAULT '',
			question INTEGER NOT NULL DEFAULT 0,
			answer TEXT,
			sent INTEGER NOT NULL DEFAULT 0,
			status TEXT,
			source TEXT
		);
		CREATE INDEX review_comments_review ON review_comments(review_id, scope, change_n, id);
		CREATE TABLE review_hunks (
			review_id INTEGER NOT NULL REFERENCES reviews(id) ON DELETE CASCADE,
			n INTEGER NOT NULL,
			label TEXT NOT NULL,
			change_n INTEGER NOT NULL,
			path TEXT NOT NULL,
			side TEXT NOT NULL,
			line INTEGER NOT NULL,
			end_line INTEGER NOT NULL,
			added INTEGER NOT NULL,
			removed INTEGER NOT NULL,
			PRIMARY KEY (review_id, n)
		) WITHOUT ROWID;
		CREATE TABLE review_watches (
			review_id INTEGER NOT NULL REFERENCES reviews(id) ON DELETE CASCADE,
			name TEXT NOT NULL,
			path TEXT NOT NULL,
			PRIMARY KEY (review_id, name)
		) WITHOUT ROWID;
		CREATE TABLE review_focus (
			review_id INTEGER NOT NULL REFERENCES reviews(id) ON DELETE CASCADE,
			n INTEGER NOT NULL,
			hunk TEXT NOT NULL,
			PRIMARY KEY (review_id, n)
		) WITHOUT ROWID;
		CREATE TABLE review_groups (
			id INTEGER PRIMARY KEY,
			review_id INTEGER NOT NULL REFERENCES reviews(id) ON DELETE CASCADE,
			n INTEGER NOT NULL,
			title TEXT NOT NULL,
			collapsed INTEGER NOT NULL DEFAULT 0,
			UNIQUE (review_id, n)
		);
		CREATE TABLE review_group_hunks (
			group_id INTEGER NOT NULL REFERENCES review_groups(id) ON DELETE CASCADE,
			n INTEGER NOT NULL,
			hunk TEXT NOT NULL,
			PRIMARY KEY (group_id, n)
		) WITHOUT ROWID;
		CREATE TABLE review_reminders (
			session TEXT PRIMARY KEY,
			at TEXT NOT NULL
		) WITHOUT ROWID;
		""",
		"""
		CREATE TABLE feeds (
			name TEXT PRIMARY KEY,
			body TEXT NOT NULL,
			at TEXT NOT NULL
		) WITHOUT ROWID;
		""",
		"""
		ALTER TABLE tasks DROP COLUMN file;
		DELETE FROM links WHERE target_kind = 'file' AND (path LIKE '.claude/tasks/%' OR path LIKE '%/.claude/tasks/%');
		""",
		"""
		ALTER TABLE accounts ADD COLUMN subscription TEXT NOT NULL DEFAULT '';
		ALTER TABLE accounts ADD COLUMN subscribed_at TEXT NOT NULL DEFAULT '';
		""",
		"""
		UPDATE OR IGNORE project_rules SET target = (SELECT key FROM scout_items WHERE CAST(id AS TEXT) = project_rules.target) WHERE kind = 'item' AND target IN (SELECT CAST(id AS TEXT) FROM scout_items);
		INSERT INTO feeds (name, body, at)
		SELECT 'scout', json_group_array(json(item)), strftime('%Y-%m-%dT%H:%M:%SZ', 'now') FROM (
			SELECT json_object('key', key, 'source', source, 'kind', kind, 'title', title, 'url', url, 'link', link, 'image', image, 'score', score, 'description', description, 'language', language, 'topics', topics, 'readme', readme, 'first_seen', first_seen, 'last_seen', last_seen, 'week', week) AS item FROM (
				SELECT i.*, i.score - COALESCE(
					(SELECT s.score FROM scout_scores s WHERE s.item_id = i.id AND s.day = (SELECT max(t.day) FROM scout_scores t WHERE t.item_id = i.id AND t.day <= date('now', '-7 days'))),
					(SELECT s.score FROM scout_scores s WHERE s.item_id = i.id AND s.day = (SELECT min(t.day) FROM scout_scores t WHERE t.item_id = i.id)),
					i.score) AS week
				FROM scout_items i WHERE i.mark = '' AND i.note = '' AND i.image NOT IN (SELECT source FROM design_images)
				ORDER BY week DESC, i.score DESC
			)
		) WHERE true HAVING count(*) > 0
		ON CONFLICT (name) DO UPDATE SET body = excluded.body, at = excluded.at;
		DELETE FROM scout_scores WHERE item_id IN (SELECT id FROM scout_items WHERE mark = '' AND note = '' AND image NOT IN (SELECT source FROM design_images));
		DELETE FROM scout_items WHERE mark = '' AND note = '' AND image NOT IN (SELECT source FROM design_images);
		CREATE TABLE account_switches (
			id INTEGER PRIMARY KEY,
			email TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX account_switches_at ON account_switches(at);
		""",
		"""
		CREATE TABLE improve_runs (
			id INTEGER PRIMARY KEY,
			project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
			since REAL NOT NULL,
			seconds REAL NOT NULL,
			transcripts INTEGER NOT NULL,
			calls INTEGER NOT NULL,
			dropped INTEGER NOT NULL,
			review_id INTEGER REFERENCES reviews(id) ON DELETE SET NULL,
			report TEXT NOT NULL,
			at TEXT NOT NULL
		);
		CREATE INDEX improve_runs_project ON improve_runs(project_id, id);
		CREATE TABLE improve_findings (
			id INTEGER PRIMARY KEY,
			run_id INTEGER NOT NULL REFERENCES improve_runs(id) ON DELETE CASCADE,
			kind TEXT NOT NULL,
			key TEXT NOT NULL,
			title TEXT NOT NULL,
			count INTEGER NOT NULL,
			sessions INTEGER NOT NULL,
			seconds REAL NOT NULL,
			tokens REAL NOT NULL,
			examples TEXT NOT NULL,
			extra TEXT NOT NULL,
			status TEXT NOT NULL,
			proposal_kind TEXT NOT NULL,
			proposal_name TEXT NOT NULL,
			proposal_path TEXT NOT NULL,
			proposal_code TEXT NOT NULL
		);
		CREATE INDEX improve_findings_run ON improve_findings(run_id, id);
		""",
		"""
		CREATE TABLE parse_cache (
			hash TEXT NOT NULL,
			key TEXT NOT NULL,
			version INTEGER NOT NULL,
			parsed BLOB NOT NULL,
			view BLOB,
			at TEXT NOT NULL,
			PRIMARY KEY (hash, key, version)
		) WITHOUT ROWID;
		CREATE INDEX parse_cache_version ON parse_cache(version);
		CREATE INDEX parse_cache_at ON parse_cache(at);
		""",
		"""
		DROP INDEX tasks_session;
		ALTER TABLE tasks DROP COLUMN parent;
		ALTER TABLE tasks DROP COLUMN depends;
		ALTER TABLE tasks DROP COLUMN relations;
		ALTER TABLE tasks DROP COLUMN session;
		ALTER TABLE tasks DROP COLUMN review;
		ALTER TABLE tasks DROP COLUMN commits;
		ALTER TABLE tasks DROP COLUMN images;
		ALTER TABLE tasks DROP COLUMN repos;
		ALTER TABLE tasks DROP COLUMN assignee;
		"""
	]

	static let carrying = 28

	static var homes: [String] {
		Set([NSHomeDirectory(), ProcessInfo.processInfo.environment["HOME"] ?? ""].filter { !$0.isEmpty }).map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
	}

	static func resolved(_ path: String) -> String {
		let url = URL(fileURLWithPath: path)
		return url.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(url.lastPathComponent).path
	}

	public static func live(_ path: String) -> Bool {
		let kept = resolved(path)
		return homes.contains { kept == resolved($0 + "/.slycbar/slycbar.db") || kept == resolved($0 + "/.slycbar/pg") }
	}

	public static var installed: Bool {
		let running = URL(fileURLWithPath: Bundle.main.executablePath ?? CommandLine.arguments[0]).resolvingSymlinksInPath().path
		return homes.contains { running == resolved($0 + "/.local/bin/slybar") || running == resolved($0 + "/Applications/Slyed.app/Contents/MacOS/slyed") }
	}

	static func mismatch(_ path: String, _ at: Int, _ knows: Int) {
		let way = at < knows ? "only the installed slybar migrates the live store, just install does that" : "this build is older than the live store, just install brings the matching build"
		FileHandle.standardError.write(Data("store: \(path) is at step \(at) and this build knows \(knows); \(way)\n".utf8))
	}

	public let path: String
	public let reading: Bool
	public private(set) var held = false
	public private(set) var refused = false
	private var db: OpaquePointer?
	private var failed = false
	private let lock = NSRecursiveLock()

	public init?(_ path: String, wait: Int32 = 10000, migrations: [String] = Store.migrations) {
		self.path = path
		self.reading = false
		let owns = !Store.live(path) || Store.installed
		if owns {
			try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		}
		guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX | (owns ? SQLITE_OPEN_CREATE : 0), nil) == SQLITE_OK else { return nil }
		sqlite3_busy_timeout(db, wait)
		if !owns, version != migrations.count {
			Store.mismatch(path, version, migrations.count)
			held = true
			_ = run("PRAGMA query_only = ON")
			return
		}
		_ = run("PRAGMA journal_mode = WAL")
		_ = run("PRAGMA synchronous = NORMAL")
		_ = run("PRAGMA foreign_keys = ON")
		guard migrate(migrations) else { return nil }
	}

	public init?(reading path: String) {
		self.path = path
		self.reading = true
		guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { return nil }
		sqlite3_busy_timeout(db, 2000)
	}

	deinit {
		sqlite3_close(db)
	}

	public var version: Int {
		rows("PRAGMA user_version").first?.int(0) ?? 0
	}

	public var error: String {
		String(cString: sqlite3_errmsg(db))
	}

	private func carried() -> Bool {
		let keys = GraphStore.relational.keys.sorted()
		let held = rows("SELECT project_id, id, " + keys.joined(separator: ", ") + " FROM tasks WHERE " + keys.map { "\($0) NOT IN ('', '[]')" }.joined(separator: " OR "))
		guard !held.isEmpty else { return true }
		guard let home = GraphStore.home(path), let graph = GraphStore(home) else { return false }
		return graph.carry(held, keys)
	}

	private func migrate(_ steps: [String]) -> Bool {
		let current = version
		guard current <= steps.count else { return false }
		for (at, sql) in steps.enumerated() where at >= current {
			guard run("BEGIN IMMEDIATE") else { return false }
			guard version <= at else {
				run("COMMIT")
				continue
			}
			guard at != Store.carrying || carried() else {
				_ = run("ROLLBACK")
				return false
			}
			guard run(sql), run("PRAGMA user_version = \(at + 1)") else {
				_ = run("ROLLBACK")
				return false
			}
			guard run("COMMIT") else { return false }
		}
		return true
	}

	@discardableResult
	public func run(_ sql: String) -> Bool {
		lock.lock()
		defer { lock.unlock() }
		guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
			noted()
			return false
		}
		return true
	}

	private func noted() {
		if sqlite3_errcode(db) == SQLITE_READONLY { refused = true }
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

	@discardableResult
	public func many(_ sql: String, _ all: [[Any?]]) -> Bool {
		lock.lock()
		defer { lock.unlock() }
		var stmt: OpaquePointer?
		guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
			noted()
			failed = true
			return false
		}
		defer { sqlite3_finalize(stmt) }
		var done = true
		for args in all {
			sqlite3_reset(stmt)
			sqlite3_clear_bindings(stmt)
			bind(stmt, args)
			if sqlite3_step(stmt) != SQLITE_DONE { done = false }
		}
		if !done {
			failed = true
			noted()
		}
		return done
	}

	@discardableResult
	public func exec(_ sql: String, _ args: [Any?] = []) -> Bool {
		lock.lock()
		defer { lock.unlock() }
		guard let stmt = prepare(sql, args) else {
			noted()
			failed = true
			return false
		}
		defer { sqlite3_finalize(stmt) }
		guard sqlite3_step(stmt) == SQLITE_DONE else {
			noted()
			failed = true
			return false
		}
		return true
	}

	public var last: Int {
		Int(sqlite3_last_insert_rowid(db))
	}

	public func rows(_ sql: String, _ args: [Any?] = []) -> [Row] {
		lock.lock()
		defer { lock.unlock() }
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

	@discardableResult
	public func transaction(_ body: () -> Void) -> Bool {
		lock.lock()
		defer { lock.unlock() }
		guard run("BEGIN IMMEDIATE") else { return false }
		failed = false
		body()
		guard !failed, run("COMMIT") else {
			run("ROLLBACK")
			return false
		}
		return true
	}
}

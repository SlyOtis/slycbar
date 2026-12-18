---
name: slycbar
description: Drives slycbar, the Claude Code statusline, menu bar tray, desktop widget and Slyed, its code editor, on this Mac, through its slybar cli and its MCP tools. Use when asked to open a file or folder in Slyed, to show or highlight an exact line or range of a file to the user, in plan mode to put the intended changes before the user as real proposed file contents for review in Slyed, wait for the review, read back their decisions, comments, questions and guidance and revise the plan, to compare two files side by side, to open the tray, to read the Claude accounts with their 5h, 7d and fable limits, the running sessions or the machine's cpu, memory and disk, to switch or refresh a Claude account, to see which running sessions are working, blocked or idle and why, to read what a session last said, send it a message or wait for it to reach a state, or to rebuild and reinstall slycbar.
allowed-tools: Bash(slybar *), mcp__plugin_slycbar_slycbar__review_open, mcp__plugin_slycbar_slycbar__review_status, mcp__plugin_slycbar_slycbar__review_wait
---

# slycbar

One cli, `slybar <command>`. It prints json or plain lines on stdout and errors on stderr.

## Show the user a spot in a file

Slyed: see every change before it lands.

`slybar edit <path> [line] [end]` opens the file in Slyed and brings it forward.

1. With `line` the cursor lands on that line, centred in the view.
2. With `line` and `end` the whole range is selected, which is how a range is highlighted for the user.
3. A relative path is read from the current directory. A folder opens as the sidebar root.

```
slybar edit src/main.rs 120 134
```

Find the lines first, with a search or a read, then pass the numbers; Slyed does not search for text given on the command line.

## Watch and drive the running sessions

Every running Claude Code session is `working`, `blocked` or `idle`: working while it reports busy, blocked when its last turn ends in a dialog or a `Q<n>` it asked has no answer after it, idle otherwise. Slyed's board shows the state beside each session, lists the blocked ones first, and notifies when one turns blocked.

```
slybar agents list                               every session: name, state, pid, folder, the tasks it holds
slybar agents get <agent>                        one session with its log path and each open question
slybar agents explain <agent>                    why it is in that state
slybar agents read <agent> [n]                   the last n things it said, 3 by default
slybar agents prompt <agent> <text>              the text sent to the session as a message
slybar agents wait <agent> <state>... [seconds]  returns when it reaches one of the states; exit 3 when the seconds pass, 600 by default
```

`<agent>` is a session name, a pid or the start of a session id. A message is sent only on the user's word or as a skill says, never to steer another session's work on the session's own judgment.

## Put a plan of changes up for review

A plan is real proposed file contents, never prose alone. Slyed, the slycbar editor, cuts every change into its diff hunks with git and shows them in one native diff view, side by side or as a single column, with the review panel below it. Nothing touches the target files; the user accepts or rejects each hunk, with or without a comment, Slyed stores it all in the review, a row in the store and not a file, and the agent revises or applies what was accepted.

### In plan mode

1. Research, then put the intended changes up with the slycbar MCP tool `review_open` (`mcp__plugin_slycbar_slycbar__review_open`): `title`, and `changes`, each with `title`, `why`, the absolute target `path` and the full proposed `contents`, or `proposed`, the absolute path of a file that holds them. slycbar keeps each proposed text in the review and returns the review id. Without the MCP tool: `slybar review - <<'EOF'` with the same json on stdin.
2. Wait with `review_wait` and the review id (`slybar review <id> wait [seconds]`), for 1 to 3600 seconds, 600 by default; any other number is refused. It returns when the user sends the review, with `state` `sent` or `approved`, or with `waited` set when nothing came.
3. On `sent`, read every comment with `review_status` (`slybar review <id> status`). Answer each question in that comment's `answer` field, rewrite the proposals, and call `review_open` again with the same `plan`, the review id, the revised `changes`, and the `comments` with their answers (`slybar review <id> put` with the review on stdin). The round goes up by one and the state back to `open`; a change whose proposed contents did not change keeps its status. Then wait again.
4. Call ExitPlanMode only when every change is accepted or the state is `approved`. The plugin's hook on ExitPlanMode refuses it while the review is open, with the counts and what to do; when the session never put a plan up, it refuses once with a reminder and lets the second call through, for a plan that changes no file. `SLYCBAR_PLAN=off` in the environment or in the checkout's `.env` turns the hook off.
5. Apply exactly what was accepted.
6. When the user asks to see only some of the changes, read `hunks` in `review_status`, a list with one entry per hunk (`hunk`, `change`, `path`, `side`, `line`, `end`, `added`, `removed`), null until Slyed has cut the review. Work out which hunks they mean from the two sides at those lines, then call `review_open` with the review id and either `focus`, a list of hunk numbers, or `groups`, each with `title`, `hunks` and `collapsed`. Hunks in focus or in an open group are shown open and want a verdict; every other hunk is one collapsed line, and the review is done when the hunks in focus are decided.
7. When the user asks for single view or side by side, call `review_open` with the review id and `view` `single` or `sides`.
8. When the user asks to compare two files, two versions of an api or two applications, put the comparison up the same way: one change per pair of files with `base` the left file, `proposed` the right file, `path` the right file and no `contents`, after bringing both sides to the same shape where that removes noise, such as sorted keys and one formatting for json, and for two folders one change per file that differs. Then sort the hunks into `groups` by what they mean, collapse the groups the user did not ask about, and send them.
9. The user can select lines in the diff, in one or several hunks, and ask about them. The question arrives as a message with the path, the lines, the selected rows and the commits that touched them, and in a review also as a comment on that change with `question` true, `side`, `line` and `end`. Answer it by setting `answer` on that comment and calling `review_open` with the review id and that change as only its `path` and its `comments`; Slyed shows the question and the answer under those lines. A comment of your own with `side`, `line`, `end` and `text` is shown the same way, as a note under the lines it is about.
10. `slybar review <id> verify` has an independent reviewer read the plan, every change as its current and its proposed lines, and writes what it finds as `blocker:` and `nit:` comments marked `by` `verify` on the changes, with a verdict of `pass` or `block` for the round. A plan keeps `head`, the commit it was put up on; `review_status` reports `current` and sets `stale` true when the checkout has moved to another commit since.
11. `slybar review live` stores a live review given on stdin for its session, and `slybar review <id> judge` and `cut` take json on stdin from Slyed, the judgement and the hunks it cut; the agent calls none of the three.

The session is found by itself: `review_open` and `slybar review` walk up their parent processes to the Claude Code session and write its id as `session` and its folder as `dir`.

### The review

A review is one row in the store with its changes, comments, focus and groups. There is no plan file under the cache and no hunks file.

```
{
  "id": 12,
  "title": "Rename the config loader",
  "session": "<session id, name, pid or messaging socket path>",
  "dir": "/abs/project",
  "state": "open",
  "round": 1,
  "comments": [{"text": "keep the old flag one release", "question": false, "change": 2}],
  "changes": [
    {
      "title": "Read the config from one place",
      "why": "two loaders read the same file differently",
      "path": "/abs/path/to/target.yml",
      "proposed": "<the proposed text>",
      "base": "<the left text>",
      "status": "pending",
      "comments": [
        {"side": "proposed", "line": 12, "end": 14, "text": "this drops the env override"},
        {"side": "change", "text": "why not in the loader itself?", "question": true, "answer": "the loader is shared with the cli"}
      ]
    }
  ]
}
```

1. `path` is absolute. `proposed` is the text: given as `contents`, or as the absolute path of an existing file whose text is read in. `base` is optional, the left text, given as the absolute path of an existing file, when it is not the target's current contents. A target that does not exist yet is shown against an empty left side.
2. `status` is `pending`, `accepted` or `rejected`, set by the user.
3. A change's `comments` hold line comments (`side` `base` or `proposed`, `line`, `end`) and feedback on the change as a whole (`side` `change`). The top level `comments` hold guidance and questions on the plan as a whole, with `change` naming the change it was written at. Any comment may carry `question` true, which wants an `answer`, and `sent` true once it went out.
4. `state` is `open` while the user reviews, `sent` when the review went to the session, `revising` while a separate run revises the plan, and `approved` when every change was accepted at send.
5. Putting the review again, with `review_open` or `put`, makes Slyed read it again.
6. `focus` is a list of hunk numbers such as `1.4`; `groups` is a list of `{title, hunks, collapsed}` shown in that order in place of the file order, with the hunks in no group last under Everything else, collapsed. An empty `focus` and no `groups` puts every hunk in focus.
7. `view` is `sides`, the default, or `single`. A change's `diff` lists how git aligns it: one of `histogram` (the default), `patience`, `minimal`, `myers`, and any of `ignore-all-space`, `ignore-space-change`, `ignore-space-at-eol`, `ignore-blank-lines`, `ignore-cr-at-eol`.

### In Slyed

A review opens in the diff view on the first pending hunk in focus: the hunk in focus is drawn at full strength and the others dimmed, each under a head with its number, status and comment, grouped under its file or its group. Below it the review panel shows the hunk's number, the change's title and path, the why of that hunk, the comments, a text field for a comment on the hunk, previous and next, the single and side by side switch, and reject and accept. A verdict moves to the next pending hunk in focus; when the last one is decided the review goes back to the session by itself, `approved` when every hunk in focus was accepted and `sent` otherwise.

The panel under a diff is the one input for everything sent to the agent: in a review it switches between review, where the text is a comment that goes with accept or reject, and ask, where the text is a question; under a comparison or a file diff, and under the editor after Send to agent, it asks about the selected lines, shown as a tag, or about the change in focus.

Keys: ⇧⌘R open the review; ⌥↓ and ⌥↑, or ⌥⌘] and ⌥⌘[, next and previous hunk; accept, reject and ask are the settings `accept`, `reject` and `ask`, set on the Keys section of the Settings page or with `slybar settings`, by default `cmd+return`, `opt+return` and `ctrl+return`; ⌘+ and ⌘− text size.

## Compare two files

`slybar compare <path> <path>` opens the two files in the diff view side by side, the first on the left, read only, with next and previous over the differences and the hunks out of focus blurred. A relative path is read from the current directory.

## Read state

1. `slybar state` prints one json object: `accounts` (each with `email`, `name`, `active`, and `five`, `seven`, `fable` as `{pct, reset}`), `sessions` (each running Claude session with `pid`, `name`, `dir`, `status`, `cpu`, `kb`), `resources.check` (`cpu`, `mem`, `disk`) and `resources.rows`. An account also carries `subscription` and `subscribed`.
2. `slybar refresh [email]` polls the usage of one account, or of all.
3. `slybar resources` rereads cpu, memory and what can be closed; `slybar scan` scans the disk.
4. The tray keeps its state in the store, in no file: the `feeds` rows `state`, `warp`, `impact`, `resources`, `space`, `doctor`, the pid rows and `lock`, and the table `account_switches`; an account holds `subscription` and `subscribed_at`. The one file is `~/.cache/slycbar/state.json`, the body of the `state` feed, which the tray writes because the widget cannot reach the PostgreSQL socket and reads that file.

## Act

1. `slybar open` shows the tray.
2. `slybar use <email>` switches the signed in Claude account. Only on the user's word.
3. `slybar free <target>...` kills or removes a row the tray lists. Only on the user's word for that exact target.
4. `slybar install` rebuilds and reinstalls the widget, the tray and Slyed, makes Slyed the default for text and source files, and migrates the live store with the installed binary, printing `store: <path> moved from step N to M`. A SQLite live store stays SQLite and install prints `store: <path> stays SQLite, slybar install --cutover or slybar store cutover moves it to PostgreSQL`; `slybar install --cutover` runs `slybar store cutover` after the migration and exits 1 when it is refused. Any other argument is a usage error. It refuses to install a build older than the store.
5. `slybar plugin install` installs the skills, the guard hook and the `slycbar` MCP server (`slybar mcp`, stdio) with `review_open`, `review_status` and `review_wait` for the one host it finds, and lists the hosts when it finds several; `--claude`, `--codex`, `--gemini`, `--opencode`, `--desktop`, `--chatgpt` and `--antigravity` and `--cursor` pick the host. Claude Code gets the two plugins `slycbar@slycbar` and `slycbar-init@slycbar`, both at user scope, the first switched off there and the second on; Codex and ChatGPT desktop get `~/.agents/skills`, `~/.codex/config.toml` and `~/.codex/hooks.json`; Gemini CLI an extension with its hooks; opencode and Antigravity the skills and the server; Cursor a local plugin under `~/.cursor/plugins/local/slycbar` with the skills and an `mcp.json`; Claude Desktop the server. It exits 1 and names the step when a `claude plugin` step fails. `slybar plugin status` says whether each installed host is current, and for Claude Code prints for each of the two plugins the version Claude Code has installed, the version generated under `~/.slycbar/plugin`, and whether it is on at user level and in the current folder.

## Switch slycbar on or off in a folder

`slybar project on|off` sets whether slycbar runs in a folder, a git repo or not.

1. A folder with no recorded state gets one on-or-off question on session start and on prompt submit, put to the user with the `AskUserQuestion` tool and never as plain text: "Is slycbar on or off in <root>?", the header `slycbar` and exactly the options `On` and `Off`. The answer is recorded with `slybar project on --root <root>` or `slybar project off --root <root>`.
2. Where the state is off every hook is silent and every MCP tool answers `slycbar is off in <root>`.
3. `slybar project on` writes `enabledPlugins` `slycbar@slycbar` `true` to the folder's `.claude/settings.local.json` and `slybar project off` writes `false`; neither touches the user settings. When the installed plugin is not the one this checkout carries, `on` first runs the install of `slybar plugin install --claude` itself, and exits 1 naming the step when one fails, with the state and the settings already written. It then prints how the plugin is loaded into the running session, `/reload-plugins` or a restart with `claude --continue`.

Claude Code runs slycbar as two plugins from one marketplace. `slycbar-init@slycbar`, the initiator, is on at user level and holds no skill and no MCP server, only `slybar guard --init` on SessionStart, UserPromptSubmit, Stop and PostToolUse of `Agent` and `Task`: it asks the on-or-off question, says once how to load the full plugin where the folder is on and the session has not loaded it, and says when to clear the context; where the folder is off it prints nothing. `slycbar@slycbar`, the full plugin with the skills, the MCP server and every hook, is off at user level and on only in the folders `slybar project on` switched it on in; in a session that has it loaded the initiator prints nothing.

## Slyed

Slyed is native: the editor, the diff view and the previews are AppKit and SwiftUI views. A markdown, html or svg file opens with its preview beside the code, and images, pdf, video and audio open in place. The markdown preview is an editor: an edit made in it is written back into the file's text. Settings is a page over the content area, opened from the Slyed menu as Settings… (⌘,), with its own search field and the sections Editor, Sidebar, Agents, Memory, Vectors, Local models, Store and Keys. A value is stored in the store, read and written with `slybar settings [key [value]]`, and an environment variable named on a row wins over it.

The menu bar holds Slyed, File, Edit, Navigate, Review, View, Window and Help. View opens the pages: Board ⌘1, Questions ⌘2, Worktrees ⌘3, Project Settings ⌘4, Inspiration ⌘5, Changelog ⌘6, Designer ⌘7, Memory ⌘8, Git ⌘9 and Process ⌘I, and holds Project ⇧⌘P, Code Graph ⌃⌘G, Show Architecture ⌃⌘A, the diff modes, Open Side by Side… ⌥⌘B, Close Side by Side ⌃⌥⌘B, Enter Full Screen ⌃⌘F and the zoom items. Help holds Slyed Help ⌘?, Keyboard Shortcuts ⌃⌘/ and Report ⌃⌘E.

Keys: ⌘K or ⌃K search in actions, files, symbols and text, ⇧⌘O go to file, ⌘E recent, ⌘L line, ⌘B declaration, ⌘[ and ⌘] back and forward, ⇧⌘D inline diff with the change marks in the gutter, ⌃⇧⌘D side by side diff, ⇧⌘M comment to the agent on the selected lines, ⇧⌘K plan an order, ⌥⌘K mention to Claude Code.

1. Selecting lines shows a Send to agent button; the comment goes to the agent on that file with the path, the line range, the selected code and the uncommitted change there.
2. The inline diff marks every change in the gutter while the file stays editable, and a click on a mark reverts or keeps that change. Side by side shows the base read only on the left and the file editable on the right.
3. A Claude Code proposal from `/ide` opens editable with its changes marked; accept returns the text as edited.
4. Editing keys: ⌘D duplicate line, ⌘Y delete line, ⇧⌥↑ and ⇧⌥↓ move lines, ⌘/ comment, ⌥↑ and ⌥↓ grow and shrink the selection, ⌃G add the next occurrence, ⌃⌘G every occurrence, ⌘-click on empty text adds another caret, ⌃− and ⌃= fold and unfold, ⌥⌘L format.
5. Holding ⌘ or ⌃ over a name underlines it and shows its declaration and documentation from the language server or the index; ⌘-click or ⌃-click on it jumps to the definition, and a menu lists the places when there are several.
6. The zoom control at the bottom right sets the text size per file type and stores it in the settings; its full screen button, or ⌃⌘F, fills the window and esc closes it.
7. Edit menu: Find… ⌘F, Find Next ⌘G, Find Previous ⇧⌘G and Replace… ⌥⌘F, in Slyed's own find bar. The bar counts the matches; the replace field of an editable file takes Replace, which replaces the selected match and goes to the next, and All, which replaces every match in one edit.
8. File menu: New File… ⌘N, New Folder… ⇧⌘N, Open…, Open Recent, Open as a Project…, Close Project, Save, Save All, Reload File from Disk ⌥⌘R, Resync Project ⌃⌘R, Reindex Project ⌃⌘I and Reveal in Finder. An open file with no unsaved edits is read again when it changes on disk; the lines that came in are marked in the editor for a few seconds and the status line names them, and with unsaved edits they are kept and the status line says so.
9. The ⋮ menu of a file or folder holds New File…, New Folder…, Open, Open in Default App, Open Side by Side on a file while another is open, Go Into This Folder, Open as a Project and Index Now on a folder, Cut, Copy, Paste, Rename…, Duplicate, Move to…, Move to Trash, Delete…, File Settings… or Folder Settings…, Refresh, Reset…, Show Architecture, Copy Path, Copy Relative Path, Copy Name and Reveal in Finder. Backspace or Delete on a selected tree row opens the delete dialog.
10. Open Side by Side… ⌥⌘B puts a second file beside the open one, and Close Side by Side ⌃⌥⌘B closes it.
11. ⇧⌘S or ⌃⇧S shows and hides the sidebar.
12. The questions panel (⌘2) lists the memory drafts as the Drafts kind beside Questions and Todos.
13. The owl button opens the Process page, ⌘I: the flow of the project as stages with their statistics as graphs along each row, the four top boxes plan, spec, architecture and design with their revisions, what runs now, the run history and performance for 7, 14, 30 or 90 days, the process review with its proposed definition changes, and the measurements. The page can be narrowed to one project.
14. An idle session is asked after `idle.ask` minutes, 30 by default, to answer in one line `waiting:`, `in use:` or `done:`. The answer is shown under the session in the sidebar. A session that answered `done:` gets a close button, which sends the process SIGTERM on the second click, and the session's menu holds Close Session… and Hide.

The sidebar lists an open review plan with its state, round, totals and the status, line counts and comments of each change, then every running Claude session with the files it read or edited. The project's ⋮ menu holds Code Graph, which shows the project's code graph below the editor as a 2D layered drawing with a dashed line for every `imports`, `calls` and `uses` edge, Generate Changelog, which opens the Changelog, Designer, Inspiration, Project Settings, Git, Go to Parent Folder, Go Up To, Open Folder…, Close This Project while several are open, and Index Now, which runs `slybar index` for its project; a folder's ⋮ menu holds Index Now too, and the ⋮ menu of a file or folder holds Show Architecture, which shows what the index holds of it, its symbols with their callers and calls. File and symbol lookup run from an index at `~/.cache/slycbar/editor/index.sqlite`. A file type Slyed has no rules for is logged in `~/.cache/slycbar/editor/unknown.log`.

## Language servers

`slybar server <path>` prints the language server Slyed uses for that file as json: `server`, `installed`, and the `install` command. `slybar server <path> install` installs it when it is missing, through brew where a formula exists, and prints the same json.

For a file type the catalogue does not know, `server` is `null` and `brew` lists the Homebrew formulae whose name fits the extension. Before opening a file for the user with `slybar edit`, run `slybar server <path> install` so completion, hover, diagnostics and formatting work when it opens. The catalogue is `editor/servers.json`; an entry of the same name in `~/.slycbar/servers.json` replaces it and a new name adds a server.

## Find where a symbol is defined and used

`slybar index` scans the project's files with code only, no AI, and keeps the files, their symbols, their imports and every use of a symbol's name in the one shared store `~/.slycbar/slycbar.db` (env `SLYCBAR_DB`). It also records HEAD: every blob is parsed once by its git hash, through a parse cache keyed by content, language and scanner version, and kept per commit. Besides code and markdown it indexes the config of a project: env files (the names only, never a value), json, yaml, toml, plist, justfiles, Makefiles, Dockerfiles, compose files and workflows, with the directories, packages, products and scripts they declare, and the env reads and recipe calls that tie code to them. A variable is a symbol kind of its own.

```
slybar index [--full]       build or refresh by file hash
slybar index find <symbol>  every definition and every reference as file:line; Type.member narrows it
slybar index deps <file>    what the file imports and which files import it
slybar index deps --outside the dependencies the manifests declare with the files that import them, and the modules imported that no manifest declares
slybar index uses [<symbol>|<file>|<folder>] [--limit n]   how a symbol, a file, a folder, a dependency or a shared value is used: callers, files, folders, tasks that changed it, the rulings in memory linked to it, and for a file or folder its owners from git: the people by commits, and the bus factor, how few of them made 80% of the commits; with no argument the most used symbols, files and folders, unused exports, files changed together and shared values
slybar index tests [<file>...] [--json]   the test files a change reaches through the file links of the index, with the hops and the file it is reached through; with no file, the files git reports as changed or untracked
slybar index history [n|--all]            the commits the index has recorded for the project; --all walks every commit of HEAD that is not kept yet, in batches, and keeps each changed file's content in the graph store
slybar index checkout <path> [<commit>]   the file as the commit held it, raw to stdout, from the graph store alone; a commit is a hash or a prefix of 4 or more digits
slybar index checkout --tree <commit> <folder>   the tree of the commit written into an absent or empty folder
slybar index revisions <path>             the commits that changed the file: commit, time, author, subject, a deleted file marked
slybar index at <sha> find <symbol>       the symbols as they were at a recorded commit
slybar index at <sha> files [dir]         the files as they were at a recorded commit
slybar index log <symbol> [--limit n]     the recorded commits in which the symbol's content changed
slybar index repeats [--min n] [--limit n] [--json]   token sequences that recur across files, at least --min tokens (40 by default), each with its places
slybar index stat           counts per language and kind, the last run
slybar index toc <file.md> [--json]       the headings of a markdown file: level, line, text
slybar index generated [<path>...] [--json]   the files carrying a generated marker, with the marker
slybar index manifest [<folder>]          json of every file under the folder: path, name, bytes, kind, and the size of an image or the length of an audio file
slybar index baseline       records every path and symbol the markdown files of the project name, and whether each exists
slybar index drift [--json] the names the markdown files make that changed since the baseline, as doc:line, kind, target and change; exit 1 when there is no baseline
```

Markdown files are indexed like code files, as language `markdown`, which is what `baseline` reads.

`slybar index` also links the memory records to the files, symbols, routes, tasks and commits they name.

```
slybar memory link [--all]                  link the records not yet linked, or every one
slybar memory search [<terms>] --file <path> --symbol <name>   the records linked to that file or symbol, or those of the terms that are
```

```
slybar ask "<question>" [--kind k,k] [--top n] [--json]   what the graph holds that answers it: files, symbols, records, tasks, plans, boxes and designs
slybar memory challenged [--json]                         the memory drafts waiting because a revision of what a record touches came after it
slybar memory vectorize                                   embeds what the vectors switches cover, in batches, resumable
slybar memory judge --drafts [--store repo|--all]         the judge model decides the waiting drafts, challenges included
```

`ask` scores the names, the text and, when vectors are on, the meaning of each node, then spreads a personalised rank over its neighbourhood two hops out; `--json` gives `kind`, `id`, `score`, `why`, `edges`, `path`, `line` and `ref`. Every memory record is a node, with `from` edges to its session and turn, `replaces` to the record it supersedes and `touches` to the files, symbols, tasks, commits and boxes it names. A later revision of what it touches, a commit, a box put or a task change, raises a `challenged by` edge: the judge model keeps the record, revises it or retires it when certain, and otherwise leaves a draft that `memory accept` revises and `memory reject` leaves; an uncertain retire is done with `memory drop`. While the graph store is on, `memory vectorize` writes the vectors to PostgreSQL and the SQLite vector blobs are not written. The settings `vectors.memory`, `vectors.tasks`, `vectors.symbols` and `vectors.design` switch what is embedded: the records; the tasks, plans, specs and architecture; the code symbols; the design, concepts and images. All but the first are off by default, and `vectors` is the master switch. `slybar memory search` of plain words reads through the same ranking.

```
slybar memory store --q <question> --a <answer> [--sem syn,syn] ...   one record; --sem adds synonyms the search also matches
slybar memory store --term <word> --a <meaning> [--sem syn,syn]       a glossary record, the question "What does <word> mean in this project?" in the glossary domain
slybar memory glossary [<terms>] [--json]                             the glossary terms with their meanings, or those the terms match
slybar memory private [on|off] [--store repo|global]                  on: the store's records link only into its own index and no other store's record links into it; with no word it says which
slybar memory verify                                                  every proof with its check and its state, current or stale once a file it covers changed
slybar memory verify <rule> --what <text> --check <command> --covers <path,path> [--model name]   records the proof that a rule holds: the command that checks it and the files it covers, stale once they change
```

Run `slybar index` before `find`, `deps` or `uses` when files changed since the last run. A reference is every identifier with the symbol's name, so a name defined in many places lists every use of all of them; `->n` ties a reference to the numbered definition when one is certain and `->?` when it is not.

## The graph store

Nodes, edges, revisions, file revisions with their content, names, texts and vectors live in a PostgreSQL 18 cluster that slycbar runs itself, beside the SQLite store until `slybar store cutover` moves that too. Tasks need it: every `slybar tasks` command is refused in one line while it is not kept.

```
slybar store start|stop|status [--json]   starts or stops the cluster; status prints cluster (absent, stopped, down, running), home, socket, version, owner, the counts of nodes, edges, revisions, blobs, file_revisions and blob_bytes, and vectors on or off
slybar store migrate                      opens the store and the cluster and prints each step it moved
slybar store import [--dry]               with SLYCBAR_STORE naming a cluster folder, copies every table of the SQLite file into that cluster's schema and prints one line per table, `<name>  sqlite N  postgres M  copied|kept|would copy|failed: <error>`; --dry copies nothing, a table whose fingerprint already matches is `kept`, exit 1 when a table failed; refused for the live store
slybar store cutover                      moves the live store from the SQLite file to PostgreSQL, only by the installed slybar
```

1. Prerequisites: `brew install postgresql@18 pgvector`. Without pgvector the `vectors` table is not made.
2. The cluster is `~/.slycbar/pg`, made on first need, on a unix socket only, with no TCP. `SLYCBAR_PG` names another folder; a database other than the live `~/.slycbar/slycbar.db` has no graph store unless `SLYCBAR_PG` is set. `slybar store stop` leaves a `stopped` marker in the folder, so the tray and every process leave the cluster stopped until `slybar store start`.
3. The tray runs the owner of the cluster; a process finding no owner starts the cluster and connects itself.
4. Only the installed binaries, the cli at its installed path and the app's executable, migrate the live store and the live cluster. A binary built from the tree that finds either at another step prints one line and opens it without migrating. `slybar install` and `slybar store migrate` migrate explicitly, and only the installed slybar cuts over.
5. The cut-over copies every table with no lock, prints `store: writes to <path> are held from here until the store is marked PostgreSQL`, takes the SQLite write lock, copies again only the tables whose fingerprint differs (the count and the largest integer and timestamp of each column), and compares every table. On any difference it prints `store: <table> differs between SQLite and PostgreSQL` and SQLite stays the store. Otherwise it writes the mark `~/.slycbar/pg/store`, renames `slycbar.db` with its `-wal` and `-shm` to `.before-postgres`, and prints `store: N tables copied to PostgreSQL at <home>, writes were held for S s, <path> is kept as <path>.before-postgres`; run again it says the store is kept in PostgreSQL already.
6. Every store open reads the mark. A process holding the SQLite file, such as the tray, Slyed, `slybar mcp` and the loop, closes it at its next call after the mark and goes on in PostgreSQL; a write already past that check is refused and prints `store: <path> is kept in PostgreSQL now, this write was refused`. Only a process of the installed build does this, so `just install` and a restart of the tray, Slyed and every `slybar mcp` come before `slybar store cutover`.
7. `SLYCBAR_STORE` naming a cluster folder opens a store other than the live one on PostgreSQL; it is the scratch switch of `import` and the tests, and the live path ignores it. `SLYCBAR_PG` may name a database after `#`, `<folder>#<name>`.
8. An env file's content is never stored, only its revision row; a file over 1500000 bytes is not held.

## Keep the four boxes

The plan, the spec, the architecture and the design are revisioned boxes in the graph. Architecture and design belong to the project, plan and spec to a plan and take its id.

```
slybar box list [--json]                                   every box with its revision
slybar box show <kind> [<id>] [--at <revision>] [--json]   the text, or as it stood at a revision; a plan names the commits landed under it
slybar box put <kind> [<id>] [--who <who>]                 the text read from stdin, one new revision with its diff
slybar box revisions <kind> [<id>] [--json]                revision, time, who, commit, lines added and removed
slybar box diff <kind> [<id>] <from> <to>                  the unified diff between two revisions
slybar box new plan "<title>"                              a plan with its spec, prints the plan id
```

`--who` names the putter; `SLYCBAR_FROM=slyed` makes it `user`, which is what Slyed sets, and an agent's put carries its session. A put by the user marks every task in `doing` or `review` under the box, and every box derived from it, `stale since` that revision, and sends a message to the session holding the task; a put by a session or an agent marks the same edges and sends none. `slybar tasks brief` carries every spec that governs the task, the architecture and a `changed` line with the diffs since the revision the task last saw, then drops the marks. `slybar tasks plan` writes the plan and its spec through the same box. The design box follows `slybar design`, and the architecture box governs every task.

## Run the loop

`slybar loop on|off` switches the standing loop per project; absent means off. The tray runs `slybar loop tick` and the loop starts agents within the `workers` limit counted over every project.

```
slybar loop status [--here]               the ladder, the caps and the daily runs, per plan the count of tasks in each stage and the landed commits, per task its stage and its send backs, the `waits` lines, what runs with role, model and time against its cap, the last ten runs with outcome and reason, and the statistics per role and model
slybar loop runs [--here] [--plan n] [--task n] [--json]   every run, of every project or with --here of this one, as tab separated lines of project, role, task, model, rung, start, end, outcome, reason, tokens in, tokens out, tool calls and turns, or one json object per line, which carries `cache_write` and `cache_read` beside `tokens_in`; `runs: none` when there is none; a bad option exits 2
slybar loop step                          one pass in this project: harvests finished runs and starts what is free
slybar loop agent list|show <role> [--at <revision>]|put <role> [--who <who>]|accept <role>
```

1. The roles are planner, lead, tester, worker and reviewer. A definition is a box revision per role, seeded from `.claude/agents/task.md` for the worker, or from a built in text when the repo has none, and only when none is stored, so a project keeps its stored definition until `slybar loop agent put <role>`. A change made automatically over one made by anyone else is a proposal, `agent:<role>~<n>`, kept beside the definition until `slybar loop agent accept <role>`.
2. The lead divides a plan into tasks with a `Look` section, the tester writes the `Criteria` section as `C1`, `C2` lines, the worker builds, the reviewer runs the gate first and then marks each criterion pass or fail with a cause: `code`, `criteria`, `missing tool`, `change needed elsewhere`, `model` or `environment`. A plan whose tasks the planner drafted, a plan of one task too, first gets one lead run in `check` mode: it writes a `Look` for every task, may change a task's words, scope and trace, add tasks, and merge one task into another, which gets a `Merged` section. A fail returns to the lead, who writes the `Revision` section and may change the scope, the sections and the tasks the task depends on. `slybar tasks brief` carries `Look`, `Criteria` and `Revision`.
2.1. A fail whose causes are all `criteria` goes to the tester, not the lead, and the worker is not run again. The tester gets only the failed criteria with the reviewer's note on each and answers each with a replacement under the same id or a drop; the passed criteria keep their id and text. The reviewer then runs on the same commit and judges only the replaced criteria, or all of them when the tree head moved since its last review. A criterion that failed twice with the cause `criteria` since the tester last wrote them all is dropped by the loop and noted in the section `Criteria dropped`; when no criterion would be left, the tester writes them all again, and when only dropped ones failed the review passes. A fail with any other cause still goes to the lead. A criterion is a command with the result it gives, or a statement checked in the diff of the task's commits against its base; it never depends on `git status` or `git diff HEAD` after a commit, a fixed line number, a literal input or count the task did not name, or the exact number of tests.
3. Each role starts on the first rung of its model list, `model.planner`, `model.lead`, `model.tester`, `model.worker` and `model.reviewer`, `haiku,sonnet,opus` by default. A worker moves up a rung when the review names `model` or one criterion fails twice with `code` on the rung; the other roles after two unparsed replies in a row. Any role moves up a rung after a run that timed out with the cause `model`.
4. A rung `ollama:<model>` runs Claude Code against the local server at `ollama.address` with a context of `ollama.context`, 32768 at least. No local rung is in the default list, and an unreachable address starts no run and prints `waits:`.
5. A running worker whose task is marked `stale since` is stopped, its run ends as `stale`, and the task is started again from a fresh brief. A plan put up for review in Slyed starts only once approved.
6. Every run is a node with its role, model, rung, tokens, tool calls and outcome; the Process page draws them. `slybar tasks plan` records its planner run as one, with its tool calls and the path of its log, and the process review records its own model call as a run of role `reviewer`, mode `process`, with its tokens, cache write and read, turns, tool calls and log; both show in `slybar loop runs` and `slybar tasks cost`.
7. A run past the cap of its role gets SIGTERM and is marked `stopped`; one still there `timeout.grace` seconds later gets SIGKILL. It ends with the outcome `timeout` and the cause `environment`, or `model` when the same role on the same task already timed out on that rung, and the task goes to the lead with the timeout as the result. The caps are the settings `timeout.planner` 10, `timeout.lead` 10, `timeout.tester` 10, `timeout.worker` 60 and `timeout.reviewer` 15 minutes, fractions allowed, and `timeout.grace` 30 seconds; 0 on a cap means none.
8. A task's `slybar tasks serve` is run by the loop and a refusal is tried again at the next step. A second refusal with the same reason turns the reviewer run into a fail with the criterion `serve`, with the cause `change needed elsewhere` for a refusal that says the branch does not merge or a file is outside the scope, `environment` for a held gate lock or a branch that does not check out, and `code` for the rest, and the task goes to the lead. After a serve the loop deletes `refs/slyed/<run id>` of every run of the task.
9. The setting `loop.sendbacks`, 5 by default, is how many times the lead may revise one task. The next send back blocks the task with a question to the user that names each criterion that failed and its causes, with three options: the task is wrong, the criteria are wrong, stop the task. The count starts again at the block, so an answered task is worked again, and the other tasks go on. `loop status` shows `sent back N of L` per task, and `, M in all` once a block restarted the count.
10. The setting `loop.runs`, 0 by default and then off, caps the runs started per project in a local day; at the ceiling no run starts, and `waits` names it and the time runs start again, the next local midnight.
11. A done task of the loop is in the stage `land` unless the project fact `local` is true. While a served task awaits landing the loop fetches origin/main once a minute, and lands the task with `slybar tasks land` when its branch is on origin/main. The loop pushes nothing unless the project fact `push` is true, set with `slybar project facts`: then it runs `git push origin main` for a served task whose branch is on main, when the integration branch is main, once for each pair of heads after a refusal, and lands in the same step.
12. `loop status` ends its `waits` list with what the loop waits on: a plan whose review is not approved in Slyed, a blocked task and the question it waits on, a refused serve, a served task that waits for the user's push of main, is landed at the next step, or whose land was refused at origin/main until it moves, the daily ceiling, and `all N worker slots are busy`. A rung on an unreachable ollama address is told only by `loop step`, as `waits:`.

## Review the process of a closed task

```
slybar review process task|plan <id> [--json]   reviews one closed task or plan
slybar review process --list [--json]           one line of counts per stored review
slybar review process --list task|plan <id> [--json]   that review in full: the wrong entries, the findings with their proposals, the drafts, the proposals and the trail
slybar review process --accept <proposal>       writes a proposed role definition as the role's new revision, by the user; refused when the role moved since the proposal's base
slybar review process --reject <proposal>
```

The trail is read by code: the task's facts, its runs, the transcripts of its sessions and its subagents, with failed calls, empty searches, refusals, corrections and retries that worked. One judge-model call names what was wrong, missing or weak, and every entry must cite a line of the trail or is dropped and counted. Facts become waiting memory drafts, repeated sequences and weaknesses become improve findings with the top scout hits, and a weak role definition becomes a proposal; nothing is applied. A proposal that would drop a `slybar` command the replaced text named is not made. It needs `improve` on for the project. It runs in the background when a task turns `done` with the project fact `improve` true, and when every task of a plan is done and landed with that fact true or with the loop on for the project.

## Retrieve what a part needs and draw it

`slybar graph` ties the store's data, memory records, files, symbols, dependencies, tasks and plans, into one graph, and retrieves from it or draws it at any point. The graph is one layered hierarchy: every node of every scope has its place in it, project, package (a directory holding a manifest that declares dependencies), folder, file, symbol. A dependency sits under the package that declares it, and a plan's nodes sit under the plan.

```
slybar graph find <terms|/regexp/> [--file path] [--symbol name] [--task id] [--top n] [--store repo|global|--all]   the memory records, files, symbols, tasks and plans matching, and what they tie to one step out
slybar graph box <file|dir|symbol>   one box with its neighbours
slybar graph repo                    the packages, folders, files, symbols and the dependencies used
slybar graph work [--top n]         the worktrees, tasks and last n sessions, 6 by default, with their model, the tools each called, the commands run and the files read and edited
slybar graph external                the integrations only
slybar graph all                     every project in the store
slybar graph plan new <title> [--task id]   prints the plan id
slybar graph plan node <plan> <name> [--kind k] [--note text] [--file path|--symbol name|--dependency name|--task id] [--state planned|built]
slybar graph plan edge <plan> <from name> <to name> [--rel label]
slybar graph plan drop <plan>
slybar graph plan list
slybar graph plan <id>               draws the plan; planned nodes are dashed
```

Every graph command takes `--json`, `--d2` or `--mermaid`, `--out <path>`, `--limit n` and `--depth n`, the number of layers kept below the scope's root; `--limit` and `--depth` keep the ancestors of what they keep. `--limit` keeps the projects, packages and folders first, then the files and the functions, methods and types that have an edge besides `contains`, by their number of edges, then such constants, and last the symbols with no such edge. `--render` with `--d2 --out <path.d2>` runs `d2` and writes the svg beside it, and needs `brew install d2`.

The json has `title`, `root`, `nodes` and `edges`. A node has `id`, `kind`, `label`, `parent`, `layer`, `form` (a symbol's kind: function, method, type, const), `note`, `path`, `line` and `state`. An edge has `from`, `to`, `rel` and `weight`. Between two symbols the edge runs from the symbol holding a reference to the symbol referenced, with `rel` `calls` when the target is a function, a method or an sql function and `uses` when it is anything else, a type or a constant, and the weight is the number of references. A `kind` is also `solution`, how a task was solved, on the task's graph, and `recurrence`, a repeated sequence, on a file's box. `graph find --task` adds `read` edges to what the task's sessions read. D2 and Mermaid nest by `parent`.

Planning writes the node graph: the parts of a plan are recorded with `plan node` and `plan edge` as the plan is made.

## Read a task's trail

```
slybar tasks context <id>   what the sessions of the task looked up and read, the session of every run of the task and its own session, named in `lookups from sessions a, b`
slybar tasks solution <id>  the chain of how the task was solved, from its recorded changes
```

## Control the worktrees

```
slybar project worktrees [--all] [--json]   every linked worktree of the repo, or of every project with --all
slybar project worktrees drop <path>...     removes each worktree, or prunes the record of a prunable one
```

Each worktree lists its branch, head, date, subject, ahead and behind the primary checkout, merged, dirty count, prunable, its task and status, and stale: prunable, or clean and merged with no task that is not done. `drop` runs `git worktree remove` for each path and `git worktree prune` for a prunable record, never forced; git's refusal on a dirty or locked worktree is printed and the branch is kept. Slyed shows them in the Worktrees dialog, View menu, ⌘3.

## Draft a changelog entry from a change

```
slybar changelog draft <commit|range|#task> [--version v] [--path dir]... [--json]   proposes the lines of one changelog entry from one change
slybar changelog write <version>                                                      writes the entry
slybar changelog propose <version> [--changes <folder>]                               proposes the lines of a version from [{"text","route","task"}] on stdin, or from a folder of files whose `bump:` is patch, minor or major and whose body is the line; the highest bump is reported
slybar changelog entry <version> [--description text] [--not-before YYYY-MM-DD[THH:MM]|none]   sets the entry's description and the local time before which `write` is refused; `none` lifts it
```

`.claude/changelog.json` `{parsers, order, kinds}` replaces the built in groups: each parser matches a commit `message` or `body` and puts it in a `group` or skips it.

Commits are grouped the way git-cliff groups them: Features, Bug Fixes, Refactor, Documentation, Performance, Styling, Testing, Miscellaneous Tasks, Security, Revert, Other. Merges, version bumps and dependency chores are skipped, and `--path` keeps only what is under those folders. The lines arrive pending in Slyed's Changelog dialog to accept or reject; a change with nothing a user can see proposes no line and says why. `#task` must be quoted in zsh. `write` adds a compare link to the previous `v` tag when the origin is on GitHub.

The json has `version`, `lines` (each `id`, `text`, `route`, `task`, `group`), `skipped` and `material` (`commits`, `files`, `cut`).

In Slyed the same draft runs from a task card's menu on the board (Draft Changelog Item), from the sparkles button on a commit in the Git panel, and from a task or commit in the Changelog dialog's range part.

## Find what repeats in the sessions

```
slybar improve [--since <days>] [--plan]   the repo's session transcripts and task store of the last days, 7 by default: repeated command sequences and lookups, refused commands, questions asked again, slow commands, polling, redone and reopened tasks, failed gates, each with a proposed script, skill or memory record; --plan puts the proposals up for review in Slyed
slybar improve history [<run>]             every run: findings, those still repeating, those accepted; with a run id, that run's stored report
```

The project fact `improve` set to true, with `slybar project facts improve true`, makes `slybar tasks next` start a run in the background once a day.

## Evaluate the session

```
slybar evaluate                                      the five questions, numbered, each with the command that records its answer
slybar evaluate answer <n> <text...> [--session id]  stores one answer for the repo of the current directory
slybar evaluate list [--all] [--json]                the answers
slybar evaluate search [--top n] [--json]            ranks the scouted items on the words of this repo's answers of the last 30 days
slybar evaluate method [--json]                      how `search` takes its words and how scout ranks, with the weights
slybar evaluate bench <name> --ran <text> --verdict <word> [--num key=value,key=value]   keeps one run of a bench with its numbers
slybar evaluate runs [<name>] [--all] [--json]       the kept runs, newest first, with a count per verdict
slybar evaluate skills [<path>...] [--json]          checks each skill folder: the frontmatter name is the folder, the description is set and under 1024 characters, every `references/`, `scripts/`, `assets/`, `templates/` and `fixtures/` path it names exists, and each fixture's `.check` lines hold on its `.input`
slybar evaluate adversarial [--json]                 plants adversarial records in a scratch memory store and reports each case held or broken
slybar evaluate audio <folder> [--json]              flags audio files that are empty, silent, clipped, with a silent tail or a near duplicate of another
slybar evaluate d2 <file.d2>... [--json]             validates each diagram with `d2`
slybar evaluate verify [<ref|rule>...] [--sync] [--json]   runs the check of each memory proof, kept as a run; `--sync` records the covered files again after a pass
```

`skills`, `adversarial`, `audio`, `d2` and `verify` exit 1 when they find a problem. The words of the answers are also part of what `slybar improve` searches Scout with. The scout skill carries the process.

## Hold a project to what it declares

```
slybar guard sizes                          each file of `sizes` against its byte budget
slybar guard registry                       the json list of `registry` against its shape, and its `unique` key
slybar guard pr <body-file> [--title text]  a pull request title and body against `pr`
```

`.claude/guard.json` declares `sizes {path: bytes}`, `registry {file, items, shape, unique}` and `pr {title: {pattern, max}, body: {max, sections: [{name, max}], match, forbid, boxes}}`. Each command prints the problems and exits 1 when it finds one, and exits 2 when the project declares none of that kind.

With no command `slybar guard` is the hook the plugin installs, and it also acts on what the session runs:

1. A `git push` the session runs first runs the project's `gate` fact, once for the same HEAD and working tree, and is refused with the last lines of its output when the gate fails.
2. A `gh pr create` or `gh pr edit` is refused when its title or body breaks the shape `pr` declares; `create` is refused too when the title or body is not given with `--title` and `--body` or `--body-file`, since a body from stdin or `--fill` cannot be checked. When `.claude/guard.json` declares no `pr`, nothing is checked.
3. A file whose extension is a key of the `format` fact is run through that command after an edit, and a failure is told to the session.

## Collect and judge a design

```
slybar design [--json]                             the boards, concepts, ledger and the images of the project
slybar design add <file|url>... [--board name] [--note text] [--source where] [--licence l] [--author a]
slybar design shot <url|file.html>... [--board name] [--note text] [--width px] [--height px] [--screen <symbol|name>]   a screenshot of a page through a Chromium browser, 1280 by 800 by default, onto the `screens` board; --screen ties it to that screen and stores the url as the screen's capture target
slybar design tie <image> <screen>                  moves the stored match of an image to another screen
slybar design capture <task>                        for a frontend task that holds no image: captures the screens its changed files draw, when none of them has an image newer than the task's start; a screen with no capture target is written to the task as the section `Screens without a capture target`
slybar design graph [--json]                        the screens with their components, newest image and revision count
slybar design finding <pin> | --n <number> [--board name] [--status resolved|present|partial|unverified] [--text t]
slybar design finding import <report.json> [--image id]
slybar design fix [<number>...] [--board name]      the findings to fix: those named, or every one present or partial; exit 1 when none
slybar design round [--board name] [--findings n,n] the next round: the findings named, or every one not resolved, turn unverified
slybar design concept <name> [--add id,id] [--remove id,id] [--take <image>=palette,type,layout,motion,components] [--entry <json|file>] [--choose] [--drop]
slybar design spec <concept> --set <json|tokens file>|--build [--tokens file] [--rule id,id]
slybar design get [--concept name]                  the chosen concept's spec
slybar design ledger [image|font|icon [<subject>] [--source s] [--licence l] [--author a]]   the source, licence and author of what the design uses
slybar design ledger drop <font|icon> <subject>
slybar design ledger check                          exit 1 for an entry with no source or no licence, and for a font a spec uses that the ledger does not hold
slybar design rules [import <file.csv|file.json>|search <word>... [--limit n]|check]   the rule catalogue; `check` exits 1 when a rule is malformed
```

Every design command is refused with exit 3 while the designer is off for the project; `slybar project on design` turns it on.

Every command that changes the design also writes the graph: screen, component, image, board and finding nodes, with the edges `shows`, `built from`, `drawn by`, `on` and `produced`. The design box follows the chosen concept, the captures and the findings as a new revision, by `user` when the change comes from Slyed, which marks the frontend tasks in `doing` or `review` `stale since` it and messages their session; the design box governs the frontend tasks. `capture` runs when a frontend task turns `done` and the designer is on.

## Keep long output out of the context

```
slybar compress wrap -- <command>   runs the command and prints a long output of a known family, such as go, hurl, smig, lint, tests, grep and git, shortened with an id
slybar compress get <id>            the whole output kept under that id
slybar compress stats               the outputs kept and the tokens saved per kind
slybar compress check               every pipeline run again on the outputs kept for it: bytes before and after, the percent cut; exit 1 when a pipeline names an unknown step or cuts under 20%
slybar compress discover [--since days] [dir]   the transcripts of the last days, 30 by default: the outputs over budget and the tokens compressing them would have saved
```

A family is a declared pipeline: `{name, match, steps}`, the command matched by a regular expression and the steps run in order, a step a word or `{step, ...options}`. The built in ones are go, hurl, smig, lint, tests, grep, status, gitlog, diff, lock and log; `~/.slycbar/pipelines.json` holds the user's own, and one of the same name replaces the built in.

## Recipes

### Add a `slybar` subcommand

1. `Sources/Core/Core.swift`: add `case "<name>": return <Area>.run(rest)` to the switch in `Core.run`, and the name with its arguments to the `usage` string above it.
2. `Sources/Core/<Area>.swift`: the area holds `static let usage` and `static func run(_ args: [String]) -> Int32`, a switch on `args.first` with one case per subcommand and `default: return Base.fail(usage, 2)`, as `Agents.swift` does.
3. `Tests/CoreTests/<Area>Tests.swift`: `@Test` functions with `#expect` on the area's functions, as `GuardTests.swift` does.
4. `skills/slycbar/SKILL.md`: the command with one line of what it prints, under the section that owns the concern.
5. `just test`, then `just install`, so the `slybar` on the path is the new build.

### Add a page to Slyed

1. `Sources/slyed/Shell.swift`: the screen name and its title in `Shell.titles`, and a `case "<name>": <Name>Section(model: model, ...)` in the `switch model.screen` that draws the pages, and a `case "<name>": <Name>Bar(model: model, ...)` in `var bar` when the page has controls for the title row.
2. `Sources/slyed/<Name>Section.swift`: the view, ending in `.modifier(Screen(model: model))` as `ScoutSection.swift` does; `Sources/slyed/Screen.swift` is the modifier.
3. `Sources/slyed/Host.swift`: an `@objc func <name>Panel(_ sender: Any?)` that calls `openScreen("<name>")`, beside `scoutPanel`.
4. `Sources/slyed/Host.swift`: the item `("<Title>", #selector(<name>Panel(_:)), "<key>", .command)` in the `View` list of `add("View", ...)`.
5. `Sources/slyed/Host.swift`: the loader, a `case "<name>": load<Name>()` in `loadScreen`, which `openScreen` and `changed` call; a page with nothing to load takes the `default`.
6. `just install`, then open the page from the View menu.

### Add a store migration step

1. `Sources/Store/Store.swift`: append one string, the SQL of the step, to `Store.migrations`. `migrate` runs each step at or past `PRAGMA user_version` in its own transaction and sets `user_version` to the step's position, so the position is its identity.
2. An earlier step is never edited, reordered or removed: a store already past it does not run it again, and a store whose `user_version` is above the step count is refused. Step 29 dropped the columns of a task that are edges of the graph store now, and the graph store has its own steps in `GraphStore.migrations`, run the same way. The PostgreSQL schema of the store is `Store.tables`, steps appended to in the same way, each run as a DO block with its position kept in the table `version`.
3. Rehearse on a copy: copy `~/.slycbar/slycbar.db` to a fresh file and run a command that opens the store, such as `slybar memory glossary`, with `SLYCBAR_DB` set to the copy; `sqlite3 <copy> "PRAGMA user_version"` is then the new step count.
4. `just test`, then `just install`.

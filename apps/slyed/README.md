<p align="center"><img src="../../editor/icon.png" width="160" alt="The Slyed owl with its brain open and the languages above it"></p>

<h1 align="center">Slyed</h1>

<p align="center"><b>Slyed</b> is said like <i>sled</i>: /slɛd/</p>

<p align="center">A native code editor for working with Claude Code: plans reviewed hunk by hunk, a board of tasks run by agents in worktrees, a memory of what you ruled, an index of the code, and every session's files beside the editor.</p>

---

Slyed is where the work happens, and it is everything that is not monitoring or cleaning. A plan arrives as real proposed file contents and you accept or reject every hunk; the approved plan becomes tasks that agents build in their own worktrees and merge back; what you decide is remembered so no session asks it twice. The status line, the tray, the widget, the accounts and limits and the resources with the Storage doctor are [slycbar](../slycbar/README.md), its sibling.

## What it does

| Part | What it does |
| --- | --- |
| Editor | AppKit and SwiftUI throughout: tree-sitter highlighting, language servers, inline and side by side diff, git, live markdown, html and svg previews, and images, pdf, video and audio in place. Claude Code connects with `/ide`. |
| Plan review | `review_open` puts a plan up as full file contents; Slyed splits it into hunks numbered 1.1, 1.2 and you accept, reject or comment on each, and ask questions on selected lines. |
| Board | Tasks from an approved plan, queued by domain, built by agents in git worktrees and merged as soon as they build: `slyed tasks`. |
| Memory | Your rulings and answers as records, searched before any question is put to you: `slyed memory`. |
| Index and graph | Symbols, imports and uses of every file, by code and no AI, and a graph store on PostgreSQL with revisions: `slyed index`, `slyed graph`. |
| Process | The flow of a project as stages with their numbers, the four boxes plan, spec, architecture and design, and a review of each closed task. |
| Warp and changes | The WARP button in the status row, or the menu item Warp Through History, replays the git history of what is open, by who did what, on a full screen overlay Slyed draws itself from `slyed changes <path> [display]`. `slyed warp [email] [display]` does the same for the Claude sessions. The first run asks for screen recording. |
| Guards | `slyed guard` holds the docs, the git push gate, the pull request shape, fence, budget, orient, compress, format, review snap and memory hooks, and is silent where Slyed is off. The repeated call guard, the poll note and the clear guard steer a session and run here, in the tasks part, where Slyed is on. |
| MCP | The `slyed` server: `review_open`, `review_status`, `review_wait`, `plan`, `run`, `ask` and `answer`. |

## Install

Slyed lives in the same checkout as slycbar and shares its store.

```
git clone https://github.com/SlyOtis/slycbar.git
cd slycbar
cp .env.example .env
just install-slyed
slyed plugin install
```

`just install-slyed` builds and places `~/Applications/Slyed.app`, makes it the default for text and source files, puts the cli at `~/.local/bin/slyed`, and starts the launch agent `no.slytech.slyed`, which keeps Slyed in the background at login: it owns the store's connections, ticks the loop and fetches pull requests. It migrates the store, and `slyed install --cutover` moves it from SQLite to PostgreSQL.

## The plugin, per repo and per session

`slyed plugin install` installs two plugins for Claude Code from the `slycbar` marketplace:

1. `slyed-init@slycbar`, on at user level, carries one hook and nothing else: in a folder never asked about it asks once whether Slyed is on there.
2. `slyed@slycbar`, the full plugin with the skills, the MCP server and the hooks for memory, tasks, review, docs and the pull request rules, is off at user level and on only where you said yes.

```
slyed project on --root ~/Projects/app     on in one repo, in its .claude/settings.local.json
slyed project off --root ~/Projects/app    off there; every hook is silent
slyed project off --session <id>           silent for one running session, from its next event
slyed project on --session <id>            back on for that session
slyed plugin status                        installed, generated and switched, here and at user level
```

Installing it takes the old single plugin over: every folder that had `slycbar@slycbar` on gets `slyed@slycbar` with the same value, and the old `slycbar-init` is removed.

## The cli

```
slyed edit <path> [line] [end]      open a file in the editor, on a line or with a range selected
slyed compare <a> <b>               two files side by side, hunk by hunk
slyed review <id> [status|wait]     a plan under review
slyed tasks <command>               the board
slyed memory <command>              the memory
slyed index|graph|code <command>    the code index and the graph store
slyed changes <path> [display]      the git history of a path as the overlay's json
slyed warp [email] [display]        the replay of the Claude sessions as the overlay's json
slyed agents prompt <agent> <text>  a message into a running session
slyed project [on|off]              Slyed in this folder
slyed server <path> [install]       the language server for a file
slyed store start|stop|status|migrate|cutover
slyed plugin install|status         the plugins, see above
slyed install [--cutover]           build and install Slyed.app and the cli
```

A slycbar command given to `slyed`, such as `slyed state`, is handed to `slycbar`.

## Keys

⌘K searches actions, files, symbols and text, ⇧⌘O goes to a file, ⌘L to a line, ⌘B to a declaration. ⇧⌘D marks every change against git in the gutter, ⌃⇧⌘D shows it side by side, ⇧⌘M sends selected lines to the agent on that file, ⇧⌘K plans an order. The pages are ⌘1 to ⌘9: board, questions, worktrees, project, inspiration, changelog, designer, memory and git.

## License

MIT, see [LICENSE](../../LICENSE). Made by Martin Ottersland ([SlyOtis](https://github.com/SlyOtis)).

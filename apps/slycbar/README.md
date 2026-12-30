<p align="center"><img src="../../assets/slycbar/icon.png" width="160" alt="The slycbar owl: shades, a handlebar mustache and a crown of meters"></p>

<h1 align="center">slycbar</h1>

<p align="center"><b>sly · cee · bar</b>, said like <i>Zanzibar</i>: /ˈslaɪ siː bɑːr/</p>

<p align="center">The monitor for Claude Code on your Mac: a status line, a menu bar tray, a desktop widget, every agent account you are logged in to with its limits, and the resources with their cleanup.</p>

---

slycbar watches. It is the owl in the menu bar that knows how much of your Claude week is left, which session is stuck, which dev server has eaten 14 GB, and when the disk is too full to write. slycbar only monitors, cleans and shows the overview: the status line, the tray, the widget, the accounts and limits as they show there, the resources and the Storage doctor with their cleanup. Everything else, the editor, the plans, the tasks, memory and the guards that steer a session, is [Slyed](https://github.com/SlyOtis/slyed), its sibling.

## What it does

| Part | What it does |
| --- | --- |
| Status line | A thin table under the Claude Code prompt: where you are, and one cell per fact about the session: mode, context, tokens, cache, cost, time, limits, lines, Remote Control, shells and agents. |
| Tray | `slycbar.app` in the menu bar: every Claude account with its 5h, 7d and fable limits and the agent subscriptions in one group, every running session by status with the models Ollama has loaded and what is connected to it, and cpu, memory and disk with what can be closed. |
| Widget | A desktop widget, medium or large, with every running Claude session. |
| Subscriptions | `slycbar subscriptions` finds every agent this Mac is logged in to: Claude, Codex, Gemini CLI, Antigravity, Cursor, GitHub Copilot, opencode, pi, Continue, Cline and Ollama, with the account, the plan and the limits where a source gives them: Codex from its usage api, refreshed by `slycbar subscriptions refresh` at most every 180 s. No token is ever printed. |
| Accounts | Several Claude logins kept in the keychain; a click switches Claude Code between them without a new login and without losing a session. |
| Space | `slycbar space` finds what takes disk, memory and cpu and turns what can go into copyable commands. Nothing is removed for you. |
| Machine guard | `slycbar guard` refuses a write when the disk is full and tells a session once in ten minutes when cpu, memory or disk is over its limit. The repeated call guard, the poll note and the clear guard steer a session and run in `slyed guard`. |

## Install

slycbar is the repo [SlyOtis/slycbar](https://github.com/SlyOtis/slycbar) and Slyed is its own repo, [SlyOtis/slyed](https://github.com/SlyOtis/slyed). Each is installed on its own. They share neither store nor marketplace and hand no command to each other: slycbar works without Slyed, and an unknown command prints the usage and exits 2.

With brew:

```
brew install --cask slyotis/slytech/slycbar
```

It needs Apple silicon and macOS 14 or later; on a fresh Homebrew run `brew trust slyotis/slytech` first. From a checkout:

```
git clone https://github.com/SlyOtis/slycbar.git
cd slycbar
cp .env.example .env
just install
slycbar plugin install
```

`just install` runs `slycbar install`, which builds and places `~/Applications/slycbar.app` with the tray and the widget, the cli at `~/.local/bin/slycbar`, and the launch agent `no.slytech.slycbar` that keeps the tray running, and records the checkout in `~/.slycbar/home`. It also points the Claude Code status line at `slycbar statusline` when it ran the old `slybar statusline`, and leaves `~/.local/bin/slybar` as a link so old hooks and scripts keep working. After the first install, add the widget again from the widget gallery under slycbar.

The status line, in `~/.claude/settings.json`:

```json
"statusLine": {
  "type": "command",
  "command": "~/.local/bin/slycbar statusline",
  "padding": 0,
  "refreshInterval": 5
},
"subagentStatusLine": {
  "type": "command",
  "command": "~/.local/bin/slycbar statusline --agents"
}
```

## The plugin, per repo and per session

`slycbar plugin install` installs `slycbar@slycbar`: every skill under the repo's `skills/`, `slycbar` and `space-n-resources`, and the machine guard above, with no MCP server, so it costs a session nothing until a hook has something to say. It lists only `slycbar@slycbar` in `~/.slycbar/plugin`, the marketplace `slycbar`, and drops Slyed's entries from its `marketplace.json` without deleting their folders. It is on at user level, because the machine is the same in every folder.

```
slycbar plugin off --root ~/Projects/quiet    off in one repo, in its .claude/settings.local.json
slycbar plugin on --root ~/Projects/quiet     on again
slycbar plugin off --session <id>             silent for one running session, from its next event
slycbar plugin on --session <id>              back on for that session
slycbar plugin status                         installed, generated and switched, here and at user level
```

A folder switch takes effect in a running session with `/reload-plugins`. `--codex`, `--gemini`, `--chatgpt` and the other host flags put the skills and the guard where that host reads them.

## The cli

```
slycbar state                         accounts, subscriptions, local, sessions and resources as json
slycbar local [--json]                every model runtime that runs, with its loaded models and connected processes
slycbar local unload <model>          take a loaded model out of memory
slycbar subscriptions [--json]        every agent account found on this Mac
slycbar subscriptions refresh         ask the usage api of the agents that have one, at most every 180 s
slycbar refresh [email]               read the limits of one Claude account, or of all
slycbar use <email>                   switch the signed in Claude account
slycbar login                         add a Claude account
slycbar forget <email>                drop an account that is not in use
slycbar agents list|get|read|wait|explain   the running sessions and their state
slycbar open                          show the tray
slycbar space <command>               disk, memory and cpu analysis
slycbar statusline                    the status line, run by Claude Code
slycbar plugin install|status|on|off  the plugin, see above
slycbar install                       build and install slycbar.app and the cli; from a packed app, only set up
slycbar pack <dir>                    build a release slycbar.app into <dir>
slycbar uninstall                     remove the launch agent and the cli link a packed install made
```

`slycbar settings`, `slycbar agents prompt` and `slycbar tasks ...` do not exist; sending a message into a session goes through `slyed`.

## Limits and accounts

Every Claude login is kept in the macOS keychain under the service `slycbar` and never leaves the machine. The limits are read from the endpoints Claude Code uses, which are not documented and can change. Codex limits are read from the Codex usage api at `https://chatgpt.com/backend-api/wham/usage` with the token in `~/.codex/auth.json`, and from the newest Codex session log when that is newer; Cursor has no usage api, so slycbar shows its account and plan and says so.

The tray refreshes when the panel opens, for the Claude accounts that are due and for the subscriptions, and again on the Refresh button, which reads every Claude account. An account card or a Codex row shimmers while its limits are being read. A Claude account with no 5h value says `no 5h window` when the read succeeded and `unknown` when it did not.

## License

MIT, see [LICENSE](../../LICENSE). Made by Martin Ottersland ([SlyOtis](https://github.com/SlyOtis)).

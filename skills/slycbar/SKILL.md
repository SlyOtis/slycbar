---
name: slycbar
description: Drives slycbar, the monitor of Claude Code on this Mac, through its slycbar cli: the status line, the menu bar tray, the desktop widget, the Claude accounts with their 5h, 7d and fable limits, every other agent account the Mac is logged in to, the running sessions, cpu, memory and disk with their cleanup, and the disk, cpu and memory guard. Use when asked to read the Claude accounts or their limits, to switch or refresh a Claude account, to list the agent subscriptions on this Mac, to see which running sessions are working, blocked or idle and why, to read what a session last said, send it a message or wait for it to reach a state, to open the tray, to switch the slycbar plugin off or on in a folder or a session, or to rebuild and reinstall slycbar.
allowed-tools: Bash(slycbar *)
---

# slycbar

slycbar is said "sly-cee-bar", like Zanzibar. slycbar only monitors, cleans and shows the overview: the status line, the tray, the widget, the accounts and limits, the resources and the Storage doctor. One cli, `slycbar <command>`. It prints json in a pipe or plain lines in a terminal on stdout, and errors on stderr. Everything else, the editor, the board, memory, the index, plan review and the guards that steer a session, is Slyed, the `slyed` skill and the `slyed` cli; a Slyed command given to `slycbar` is handed to `slyed`.

## Read state

1. `slycbar state` prints one json object: `accounts` (each Claude account with `email`, `name`, `active`, `subscription`, `subscribed`, and `five`, `seven`, `fable` as `{pct, reset}`), `subscriptions` (every other agent account, as below), `sessions` (each running Claude session with `pid`, `name`, `dir`, `status`, `cpu`, `kb`), `resources.check` (`cpu`, `mem`, `disk`) and `resources.rows`.
2. `slycbar refresh [email]` polls the usage of one Claude account, or of all.
3. `slycbar resources` rereads cpu, memory and what can be closed; `slycbar scan` scans the disk. What can be freed is the `space-n-resources` skill.
4. The tray keeps its state in the store: the `feeds` rows `state`, `resources`, `space`, `doctor`, the pid rows and `lock`, and the table `account_switches`. The one file is `~/.cache/slycbar/state.json`, the body of the `state` feed, which the widget reads.

## Agent subscriptions

`slycbar subscriptions [--json]` lists every agent this Mac is logged in to, one row each with `agent`, `account`, `plan`, `limits` (each `{label, pct, reset}`), `path` (where the login was found) and `note`. It reads where each login lives and never prints a token.

| Agent | Read from | Limits |
| --- | --- | --- |
| Claude | the keychain item `Claude Code-credentials` and the store | 5h, 7d and fable from the usage endpoint |
| Codex | `~/.codex/auth.json`, the plan from the id token's claims | 5h and 7d from the newest `~/.codex/sessions` rollout, once one exists |
| Gemini CLI | `~/.gemini/google_accounts.json`, `oauth_creds.json`, `settings.json` | none local |
| Antigravity | the app and its `state.vscdb` | none local |
| Cursor | `cursorAuth/cachedEmail` and the membership in its `state.vscdb` | none local |
| GitHub Copilot | `~/.config/github-copilot/apps.json` or `hosts.json` | none local |
| opencode, pi | the providers in their `auth.json` | none local |
| Continue, Cline | the providers that hold an api key | billed by usage |
| Ollama | `~/.ollama/models` | local models |

An agent that is not installed is left out. The tray shows the rows after Claude under Agent subscriptions.

## Watch and drive the running sessions

Every running Claude Code session is `working`, `blocked` or `idle`: working while it reports busy, blocked when its last turn ends in a dialog or a `Q<n>` it asked has no answer after it, idle otherwise.

```
slycbar agents list                               every session: name, state, pid, folder, the tasks it holds
slycbar agents get <agent>                        one session with its log path and each open question
slycbar agents explain <agent>                    why it is in that state
slycbar agents read <agent> [n]                   the last n things it said, 3 by default
slycbar agents prompt <agent> <text>              the text sent to the session as a message
slycbar agents wait <agent> <state>... [seconds]  returns when it reaches one of the states; exit 3 when the seconds pass, 600 by default
```

`<agent>` is a session name, a pid or the start of a session id. A message is sent only on the user's word or as a skill says, never to steer another session's work on the session's own judgment. Watching a session is slycbar's; `agents prompt`, a message into a session, is Slyed's work and is answered here until it moves to the `slyed` cli.

## Act

1. `slycbar open` shows the tray.
2. `slycbar use <email>` switches the signed in Claude account. Only on the user's word.
3. `slycbar free <target>...` kills or removes a row the tray lists. Only on the user's word for that exact target.
4. `slycbar install` builds and installs `~/Applications/slycbar.app` with the tray and the widget, the cli at `~/.local/bin/slycbar`, the link `~/.local/bin/slybar` that hands every old call to the cli that owns it, and the launch agent `no.slytech.slycbar`. It points the Claude Code status line at `slycbar statusline` when it ran `slybar statusline`. The widget is added again from the gallery under slycbar after the first install of slycbar.app.

## The plugin

`slycbar plugin install [--claude] [--codex] [--gemini] [--opencode] [--desktop] [--chatgpt] [--antigravity] [--cursor]` installs the `slycbar@slycbar` plugin: the skills `slycbar` and `space-n-resources` and the guard below, with no MCP server. For Claude Code it is on at user level. `slycbar plugin status` says whether it is current.

The guard today is `slycbar guard` on `PreToolUse`, `PostToolUse` of `Agent` and `Task`, `PostToolUseFailure`, `UserPromptSubmit` and `Stop`. Item 1 is the machine guard, slycbar's own, monitoring and cleaning. Items 2 to 4 steer a session and are Slyed's work; they run here until they move to `slyed guard`.

1. A write is refused while the disk is under its limit, and once in ten minutes a session is told when cpu, memory or disk is over its limit.
2. The same call five times in a row is refused, three times is named, and the same call failing three times in a row is told once.
3. A `Bash` command that sleeps 5 seconds or more, or loops around a sleep, is refused; a wait is the command itself in the background.
4. The clear guard says `clear now` or `compact now` from the size of the session's context and the plan usage.

Switch it where it is not wanted:

```
slycbar plugin off [--root path]     enabledPlugins slycbar@slycbar false in the folder's .claude/settings.local.json; /reload-plugins applies it
slycbar plugin on [--root path]      the same, true
slycbar plugin off --session <id>    every slycbar hook returns at once for that session, from its next event
slycbar plugin on --session <id>     the hooks run again for that session
```

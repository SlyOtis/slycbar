---
name: slycbar
description: Drives slycbar, the monitor of Claude Code on this Mac, through its slycbar cli: the status line, the menu bar tray, the desktop widget, the Claude accounts with their 5h, 7d and fable limits, every other agent account the Mac is logged in to, the model runtimes running on it, the running sessions, cpu, memory and disk with their cleanup, and the disk, cpu and memory guard. Use when asked to read the Claude accounts or their limits, to switch or refresh a Claude account, to list the agent subscriptions on this Mac, to see which models Ollama has loaded and what is connected to it or to unload one, to see which running sessions are working, blocked or idle and why, to read what a session last said, send it a message or wait for it to reach a state, to open the tray, to switch the slycbar plugin off or on in a folder or a session, or to rebuild and reinstall slycbar.
allowed-tools: Bash(slycbar *)
---

# slycbar

slycbar is said "sly-cee-bar", like Zanzibar. slycbar only monitors, cleans and shows the overview: the status line, the tray, the widget, the accounts and limits, the resources and the Storage doctor. One cli, `slycbar <command>`. It prints json in a pipe or plain lines in a terminal on stdout, and errors on stderr. Everything else, the editor, the board, memory, the index, plan review and the guards that steer a session, is Slyed, the `slyed` skill and the `slyed` cli. The two share nothing and hand no command to each other: an unknown `slycbar` command prints the usage and exits 2.

## Read state

1. `slycbar state` prints one json object: `accounts` (each Claude account with `email`, `name`, `active`, `subscription`, `subscribed`, and `five`, `seven`, `fable` as `{pct, reset}`), `subscriptions` (every other agent account, as below), `local` (every model runtime that runs, as below), `sessions` (each running Claude session with `pid`, `name`, `dir`, `status`, `since`, `cpu`, `kb`), `resources.check` (`cpu`, `mem`, `disk`) and `resources.rows`.
2. `slycbar refresh [email]` polls the usage of one Claude account, or of all.
3. `slycbar resources` rereads cpu, memory and what can be closed; `slycbar scan` scans the disk. What can be freed is the `space-n-resources` skill.
4. slycbar keeps plain files in `~/.slycbar` and no database: `accounts.json` (the accounts, their usage, the one in use and when each was left), `state/<name>` for `state`, `resources`, `space`, `doctor`, `subscriptions.usage`, the pids and `lock`, where the modification time says when it was read, and `statusline/<session>.json` with `<session>.tokens` for the status line. `SLYCBAR_DIR` moves the folder. `~/.cache/slycbar/state.json` is a copy of `state/state`, which the widget reads.

## Agent subscriptions

`slycbar subscriptions [--json]` lists the agents where a plan was read, one row each with `agent`, `account`, `plan`, `limits` (each `{label, pct, reset}`), `path` (where the login was found), `note` and `live` (true when the agent has a usage api that `slycbar subscriptions refresh` asks). It reads where each login lives and never prints a token.

`slycbar subscriptions refresh` asks the usage api of the agents that have one and writes the limits to `~/.slycbar/state/subscriptions.usage`. It asks at most once in 180 s and prints `skipped, asked <n> s ago` inside that time. A failed reply keeps the old limits and records the error. Claude is not asked here, `slycbar refresh` does that.

| Agent | Read from | Limits |
| --- | --- | --- |
| Claude | the keychain item `Claude Code-credentials` and `~/.slycbar/accounts.json`, the plan from its plan and subscription | 5h, 7d and fable from the usage endpoint |
| Codex | `~/.codex/auth.json`, the plan from the id token's `chatgpt_plan_type`; a login with only an api key is left out | 5h and 7d from the usage api `https://chatgpt.com/backend-api/wham/usage`, called with the access token of `~/.codex/auth.json`; the newest `~/.codex/sessions` rollout is used when it is newer than the stored reply or no reply is stored |
| Cursor | `cursorAuth/cachedEmail` and the membership `stripeMembershipType` in its `state.vscdb` | none: Cursor has no usage api and no local source, so the row says so in `note` |

An agent that is not installed is left out. The tray shows the rows after the Claude accounts in the same group, AI accounts, as one line each when the group is collapsed.

The tray refreshes when the panel opens: the Claude accounts read more than 180 s ago, one after the other, and `slycbar subscriptions refresh`. The Refresh button in the panel refreshes every Claude account and the subscriptions. While a reply is awaited the account card and each `live` subscription row show a shimmer. A Claude account without a 5h value shows `no 5h window` when its last read succeeded and `unknown` when it failed or none was made.

Each Claude account is asked for at the usage api with its own login, every 180 s, in use or not, and a reading is kept only when the profile of that login names the account. What a session sends to the status line never changes an account. A login that is refused waits 5 to 60 minutes between tries, and `slycbar login` replaces it.

## Watch and drive the running sessions

Every running Claude Code session is `working`, `blocked` or `idle`: working while it reports busy, blocked when its last turn ends in a dialog or a `Q<n>` it asked has no answer after it, idle otherwise.

```
slycbar agents list                               every session: name, state, pid, folder, the idle-check answer
slycbar agents get <agent>                        one session with its log path and each open question
slycbar agents explain <agent>                    why it is in that state
slycbar agents read <agent> [n]                   the last n things it said, 3 by default
slycbar agents wait <agent> <state>... [seconds]  returns when it reaches one of the states; exit 3 when the seconds pass, 600 by default
```

`<agent>` is a session name, a pid or the start of a session id. A message is sent only on the user's word or as a skill says, never to steer another session's work on the session's own judgment. Watching a session is slycbar's; a message into a session goes through `slyed`, and `slycbar` has no command for it.

## Local models

`slycbar local [--json]` lists every model runtime that answers on this Mac, one row each with `name`, `version`, `host`, `installed` (the models on disk), `kb` (their size on disk), `models` (each loaded model with `name`, `kb` in memory, `gpu` as the percent of it on the gpu, `ctx`, `until` as the epoch second it unloads, `params` and `quant`) and `clients` (each process that holds a connection to the runtime, with `pid`, `name` and `command`). A runtime that does not answer is left out.

`slycbar local unload <model>` takes a loaded model out of memory; on disk it stays.

| Runtime | Read from |
| --- | --- |
| Ollama | `/api/version`, `/api/tags` and `/api/ps` on `OLLAMA_HOST`, `127.0.0.1:11434` when it is not set; the clients from `lsof` on that port |

The tray shows each runtime at the end of the AI sessions group: a line with its version and the models on disk, a row per loaded model and a row per connected process.

## Act

1. `slycbar open` shows the tray.
2. `slycbar use <email>` switches the signed in Claude account. Only on the user's word.
3. `slycbar free <target>...` kills or removes a row the tray lists: the target of a resource or space row, the pid of a running Claude session, the pid of a process connected to a model runtime, or `model <name>` to unload a loaded model. Only on the user's word for that exact target.
4. Rebuild and reinstall is `just install` in the slycbar repo, the checkout `~/.slycbar/home` names, which runs `slycbar install`. Slyed is its own repo and is rebuilt from there. `slycbar install` builds and installs `~/Applications/slycbar.app` with the tray and the widget, the cli at `~/.local/bin/slycbar`, the link `~/.local/bin/slybar`, which runs `slycbar` only, and the launch agent `no.slytech.slycbar`. It points the Claude Code status line at `slycbar statusline` when it ran `slybar statusline`. The widget is added again from the gallery under slycbar after the first install of slycbar.app.

## The plugin

`slycbar plugin install [--claude] [--codex] [--gemini] [--opencode] [--desktop] [--chatgpt] [--antigravity] [--cursor]` installs the `slycbar@slycbar` plugin: every skill folder under the repo's `skills/` and the guard below, with no MCP server. It lists only `slycbar@slycbar` in the marketplace folder `~/.slycbar/plugin`, the marketplace `slycbar`, which is slycbar's alone, and drops Slyed's entries from its `marketplace.json` without deleting their folders. For Claude Code it is on at user level. `slycbar plugin status` says whether it is current.

The guard is `slycbar guard` on `UserPromptSubmit`, `Stop`, `PreToolUse` of `Edit`, `Write`, `MultiEdit`, `NotebookEdit`, `Bash`, `mcp__.*`, `Agent` and `Task`, and `PostToolUse` of `Agent` and `Task`. It is the machine guard, slycbar's own, monitoring and cleaning, and holds item 1 only. The guards that steer a session are Slyed's and run in `slyed guard`, in the tasks part of Slyed, where Slyed is on in the folder; `slyed project off` silences them and `slycbar plugin off` does not.

1. A write is refused while the disk is under its hard floor, and once in ten minutes a session is told when cpu, memory or disk is over its limit.

Switch it where it is not wanted:

```
slycbar plugin off [--root path]     enabledPlugins slycbar@slycbar false in the folder's .claude/settings.local.json; /reload-plugins applies it
slycbar plugin on [--root path]      the same, true
slycbar plugin off --session <id>    every slycbar hook returns at once for that session, from its next event
slycbar plugin on --session <id>     the hooks run again for that session
```

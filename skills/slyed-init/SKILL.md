---
name: slyed-init
description: Sets a project up for the tasks system and for Slyed, storing the project's facts, installing the upstream skills of each language it holds and writing its agents, held to the clean-code skill, and its own skills under the project's .claude folder from what the repo actually contains. Aligns a hand written agent the same way. Use when a repo is to be initialised for tasks, when the project's facts are missing or out of date, when a project needs its task and specialist agents created or aligned, or when the user says init, set up or onboard this project.
argument-hint: "[show|write]"
allowed-tools: Bash(bash */skills/slyed-init/scripts/*), Bash(git *), Bash(just --list), Read, Grep, Glob, Edit, Write, Skill
---

# slyed-init

The generic part of the tasks system ships with the plugin. This skill sets the part that is the project's own: its facts in the store, its agents and its skills inside the project's `.claude` folder, so `slyed tasks` and Slyed find them. It writes files there on its own standing permission, and nothing outside `.claude`.

This skill is part of the full plugin `slycbar@slycbar`, which a session loads only in a folder where `slyed project on` switched it on; the initiator plugin `slycbar-init@slycbar`, on at user level, only asks whether slycbar is used in a folder.

## What it writes

1. The project's facts, kept in the store where `slyed tasks` reads them, read with `slyed project facts` and written with `slyed project facts -` from json on stdin:
   - `branch`: the working branch every worktree is cut from and merged back into; the default branch of the repo when it is not set.
   - `remote`: the remote the work lands on; the first remote of the repo when it is not set, and a repo with none is local.
   - `base`: the branch of that remote a task branch is measured against and landed on; what `git symbolic-ref refs/remotes/<remote>/HEAD` names, else the default branch.
   - `gate`: the one command that must pass before a tree is merged.
   - `dev`: the command that serves the primary checkout.
   - `links`: paths a worktree links from the primary checkout and never builds itself.
   - `cut`: commands run inside a worktree when it is cut, with `MAIN` and `TREE` set to the two checkouts.
   - `after`: `{paths, say, run, restart}` entries, a command to hand over when a merge touched those paths; `restart` true stops the dev command so it is started again.
   - `images`: paths whose change needs a design image on the task, in its `images` field, before `slyed tasks ready` passes.
   - `stop`: commands `slyed tasks close` runs when the work is closed.
   - `remove`: commands `slyed tasks close remove` runs in their place when what they stopped is to go too.
   - `sizes`: per size `s`, `m`, `l`, `xl`, `{turns, model, effort}` over the defaults of 30, 60, 100 and 150 turns; the budget `slyed tasks brief` hands an agent.
   - `retries`: failed gate runs of cause code before the task is blocked on a question, 3 by default.
   - `sparse`: true cuts a worktree with only the task's scope and `gate_paths` checked out.
   - `gate_paths`: paths the gate needs in a sparse worktree.
   - `improve`: true lets `slyed tasks next` start `slyed improve` in the background once a day.
   - `regrade`, `fanout`, `mutate`, `grade`: true turns on `slyed tasks regrade`, `fanout`, `mutate`, and the refusal of `done` for a size l or xl task whose diff misses a step or a scope entry.
   - `format`: `{extension: command}`, the command `slyed guard` runs on a file of that extension after an edit and tells the session when it fails.
   - `labels`: true or `{open, sent, approved}`, the labels Slyed puts on the pull request of the branch as a review plan's state changes, `review/open`, `review/sent` and `review/approved` by default.
   - `expire`: days a doing task may stay quiet with no live session before `slyed tasks` sets it back to draft and keeps its branch, 14 by default.
   - `slots`: how many gate runs may hold the gate lock at once, 1 by default.
   - `gate_args`: true runs the gate of a task with the test files its change reaches appended as arguments, and `slyed tasks gate --all` runs the whole suite.
   - `ledger`: true makes `slyed tasks scope` and `steps` print which recorded property covers each scope entry, `NO RULE` for one that none covers, and the seams between the planned steps.
   - `wave`: the most tasks in one wave of `slyed tasks fanout waves`, 3 by default.
2. `.claude/agents/task.md`, the orchestrator of one unit of work, `.claude/agents/docs.md`, the only writer of markdown and markup documentation, and one specialist agent per surface the repo has. Each is rendered from `templates/` by `scripts/agents.sh`.
   The specialist of a language names the `clean-code` skill of the Slyed plugin with its file for that language, and the upstream skills installed for it under `.claude/skills/`, listed in `.claude/skills/upstream.json`. An agent that already exists and was written by hand is kept and aligned, not rewritten.
3. The project's agents and rules in the store, mapped in the first time the loop opens the project: `slyed loop on`, `slyed loop agent|rule ...`, `slyed loop step`, or Slyed's project page calling `slyed loop status --here --json`. Each `.claude/agents/*.md` becomes an `agent` node, and `CLAUDE.md` plus each `.claude/rules/**/*.md` a `rule` node whose id is its path relative to the repo, all with `who` `import`. An empty file is skipped and each import runs once per project, so a file added later is not picked up; `slyed loop rule put <id>` adds or revises one.
4. A repo skill for each procedure the repo has that no plugin skill covers.
5. The project's index in the store `~/.slycbar/slycbar.db`, built by `slyed index`: its files, symbols, imports and references, that `slyed index find <symbol>` and `slyed index deps <file>` read. With the graph store running it also keeps the commits and the content of each file revision, which `slyed index history --all` fills for the commits before.

## Process

1. `bash <this skill's base directory>/scripts/facts.sh` prints the justfile recipes, the surfaces by folder and file type, the agents and skills already there, and the facts held in the store, or the proposed ones when none are held. `facts.sh write` stores the proposed facts when none are held, a held fact is changed with `slyed project facts <key> <json>`, and the index is built with `slyed index` itself. The script exits 1 when `slyed` is not on PATH.
2. Read the repo's `CLAUDE.md` and its rules before writing an agent: an agent restates none of them, it points to them.
3. One specialist per surface with its own language, tooling or contract, named for the surface. A surface with fewer than a handful of files gets no agent of its own.
4. `bash <this skill's base directory>/scripts/agents.sh spokes` lists each language the repo holds with its files, its top folders, its `clean-code` file and its upstream skills, and `agents.sh skills` installs those skills into `.claude/skills/` at the commits it pins and writes `.claude/skills/upstream.json`; a skill already there that did not come from upstream is refused and named, and one that needs the network or `gh` stops the step, which is run again.
5. `bash <this skill's base directory>/scripts/agents.sh task|docs|specialist <name> [language]` writes the agent from its template with the working rules (`templates/rules.md`) already in it, and lists the placeholders left: description, owned paths, rule files, gate, lookup scripts. A specialist given a language, or named for one, comes with its Clean code section filled, the index and file of the `clean-code` skill and the upstream skills installed for it, and the upstream specialist of that language below it. Those are filled from the repo and nothing else in the template is reworded, so an agent states in its own text what the hooks enforce. Each agent file is written as the `agent-markdown` skill says: a description that says what it owns and when it is launched, the contract it must not break, the mechanism it must reuse, the gate it runs, and what it returns. `model` and `effort` are set to the least that does the job; the orchestrator traces and delegates and writes no application code.
5.1. `agents.sh align <agent> [language]` brings an agent written by hand in line without rewording it: the old clean-code pointers are repointed to the plugin's skill, a Clean code section and the upstream specialist are added when missing, and what it still lacks (a closing report, tools that carry Agent or SendMessage) is printed as `align` lines for the writer to settle.
6. After the agents are written, `slyed loop status --here --json` is run so the agents and rules are in the store.
7. The index in `~/.slycbar/slycbar.db` is what every agent reads to locate where a function is defined and used before it changes one; `slyed tasks serve` refreshes it after a merge, and `slyed index` from the project root refreshes it between.
8. The `task` agent sets each task's paths with `slyed tasks scope` and its planned changes with `slyed tasks steps` before `slyed tasks tree`, groups tasks into as few worktrees as the work allows, hands each surface to its specialist and every documentation change to `docs`, one brief per surface and per task, never two tasks in one brief, a bulk edit by `bulk.sh`, holds each diff to its task's scope, and returns per task `merged` or `stopped`, with every worktree removal command as a `remove:` line.
9. An agent's input is `slyed tasks brief <id> --for <agent>`. Its proof is `slyed tasks gate <id>`, at most three runs, and a bug needs a test that fails at its base. Its hand back is `slyed tasks report <id> put <agent> <state> <commit|-> "<sentence>"` with the full report on stdin, ending with a `not looked:` line for what it did not read. Its turn budget is the one the brief prints from the task's size, never a number written in the agent.
10. Everything deterministic an agent would otherwise spell out is a script beside the skill that owns it.

## Verification

`slyed store status` prints cluster `running`, every specialist names the `clean-code` index and its language file and every upstream skill it names is under `.claude/skills/`, `slyed project facts` prints the stored facts, `slyed index stat` prints the counts, `slyed tasks board` runs clean, and every path an agent names exists.

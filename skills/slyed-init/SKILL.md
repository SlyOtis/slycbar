---
name: slyed-init
description: Sets a project up for the tasks system and for Slyed, storing the project's facts and writing its agents and its own skills under the project's .claude folder from what the repo actually contains. Use when a repo is to be initialised for tasks, when the project's facts are missing or out of date, when a project needs its task and specialist agents created or aligned, or when the user says init, set up or onboard this project.
argument-hint: "[show|write]"
allowed-tools: Bash(bash */skills/slyed-init/scripts/*), Bash(git *), Bash(just --list), Read, Grep, Glob, Edit, Write, Skill
---

# slyed-init

The generic part of the tasks system ships with the plugin. This skill sets the part that is the project's own: its facts in the store, its agents and its skills inside the project's `.claude` folder, so `slybar tasks` and Slyed find them. It writes files there on its own standing permission, and nothing outside `.claude`.

This skill is part of the full plugin `slycbar@slycbar`, which a session loads only in a folder where `slybar project on` switched it on; the initiator plugin `slycbar-init@slycbar`, on at user level, only asks whether slycbar is used in a folder.

## What it writes

1. The project's facts, kept in the store where `slybar tasks` reads them, read with `slybar project facts` and written with `slybar project facts -` from json on stdin:
   - `branch`: the working branch every worktree is cut from and merged back into.
   - `gate`: the one command that must pass before a tree is merged.
   - `dev`: the command that serves the primary checkout.
   - `links`: paths a worktree links from the primary checkout and never builds itself.
   - `cut`: commands run inside a worktree when it is cut, with `MAIN` and `TREE` set to the two checkouts.
   - `after`: `{paths, say, run, restart}` entries, a command to hand over when a merge touched those paths; `restart` true stops the dev command so it is started again.
   - `images`: paths whose change needs a design image on the task, in its `images` field, before `slybar tasks ready` passes.
   - `stop`: commands `slybar tasks close` runs when the work is closed.
   - `remove`: commands `slybar tasks close remove` runs in their place when what they stopped is to go too.
   - `sizes`: per size `s`, `m`, `l`, `xl`, `{turns, model, effort}` over the defaults of 30, 60, 100 and 150 turns; the budget `slybar tasks brief` hands an agent.
   - `retries`: failed gate runs of cause code before the task is blocked on a question, 3 by default.
   - `sparse`: true cuts a worktree with only the task's scope and `gate_paths` checked out.
   - `gate_paths`: paths the gate needs in a sparse worktree.
   - `improve`: true lets `slybar tasks next` start `slybar improve` in the background once a day.
   - `regrade`, `fanout`, `mutate`, `grade`: true turns on `slybar tasks regrade`, `fanout`, `mutate`, and the refusal of `done` for a size l or xl task whose diff misses a step or a scope entry.
   - `format`: `{extension: command}`, the command `slybar guard` runs on a file of that extension after an edit and tells the session when it fails.
   - `labels`: true or `{open, sent, approved}`, the labels Slyed puts on the pull request of the branch as a review plan's state changes, `review/open`, `review/sent` and `review/approved` by default.
   - `expire`: days a doing task may stay quiet with no live session before `slybar tasks` sets it back to draft and keeps its branch, 14 by default.
   - `slots`: how many gate runs may hold the gate lock at once, 1 by default.
   - `gate_args`: true runs the gate of a task with the test files its change reaches appended as arguments, and `slybar tasks gate --all` runs the whole suite.
   - `ledger`: true makes `slybar tasks scope` and `steps` print which recorded property covers each scope entry, `NO RULE` for one that none covers, and the seams between the planned steps.
   - `wave`: the most tasks in one wave of `slybar tasks fanout waves`, 3 by default.
2. `.claude/agents/task.md`, the orchestrator of one unit of work, `.claude/agents/docs.md`, the only writer of markdown and markup documentation, and one specialist agent per surface the repo has. Each is rendered from `templates/` by `scripts/agents.sh`.
3. The project's agents and rules in the store, mapped in the first time the loop opens the project: `slybar loop on`, `slybar loop agent|rule ...`, `slybar loop step`, or Slyed's project page calling `slybar loop status --here --json`. Each `.claude/agents/*.md` becomes an `agent` node, and `CLAUDE.md` plus each `.claude/rules/**/*.md` a `rule` node whose id is its path relative to the repo, all with `who` `import`. An empty file is skipped and each import runs once per project, so a file added later is not picked up; `slybar loop rule put <id>` adds or revises one.
4. A repo skill for each procedure the repo has that no plugin skill covers.
5. The project's index in the store `~/.slycbar/slycbar.db`, built by `slybar index`: its files, symbols, imports and references, that `slybar index find <symbol>` and `slybar index deps <file>` read. With the graph store running it also keeps the commits and the content of each file revision, which `slybar index history --all` fills for the commits before.

## Process

1. `bash <this skill's base directory>/scripts/facts.sh` prints the justfile recipes, the surfaces by folder and file type, the agents and skills already there, and the facts held in the store, or the proposed ones when none are held. `facts.sh write` stores the proposed facts when none are held, a held fact is changed with `slybar project facts <key> <json>`, and the index is built with `slybar index` itself. The script exits 1 when `slybar` is not on PATH.
2. Read the repo's `CLAUDE.md` and its rules before writing an agent: an agent restates none of them, it points to them.
3. One specialist per surface with its own language, tooling or contract, named for the surface. A surface with fewer than a handful of files gets no agent of its own.
4. `bash <this skill's base directory>/scripts/agents.sh task|docs|specialist <name>` writes the agent from its template with the working rules (`templates/rules.md`) already in it, and lists the placeholders left: description, owned paths, rule files, gate, lookup scripts. Those are filled from the repo and nothing else in the template is reworded, so an agent states in its own text what the hooks enforce. Each agent file is written as the `agent-markdown` skill says: a description that says what it owns and when it is launched, the contract it must not break, the mechanism it must reuse, the gate it runs, and what it returns. `model` and `effort` are set to the least that does the job; the orchestrator traces and delegates and writes no application code.
5. After the agents are written, `slybar loop status --here --json` is run so the agents and rules are in the store.
6. The index in `~/.slycbar/slycbar.db` is what every agent reads to locate where a function is defined and used before it changes one; `slybar tasks serve` refreshes it after a merge, and `slybar index` from the project root refreshes it between.
7. The `task` agent sets each task's paths with `slybar tasks scope` and its planned changes with `slybar tasks steps` before `slybar tasks tree`, groups tasks into as few worktrees as the work allows, hands each surface to its specialist and every documentation change to `docs`, one brief per surface and per task, never two tasks in one brief, a bulk edit by `bulk.sh`, holds each diff to its task's scope, and returns per task `merged` or `stopped`, with every worktree removal command as a `remove:` line.
8. An agent's input is `slybar tasks brief <id> --for <agent>`. Its proof is `slybar tasks gate <id>`, at most three runs, and a bug needs a test that fails at its base. Its hand back is `slybar tasks report <id> put <agent> <state> <commit|-> "<sentence>"` with the full report on stdin, ending with a `not looked:` line for what it did not read. Its turn budget is the one the brief prints from the task's size, never a number written in the agent.
9. Everything deterministic an agent would otherwise spell out is a script beside the skill that owns it.

## Verification

`slybar store status` prints cluster `running`, `slybar project facts` prints the stored facts, `slybar index stat` prints the counts, `slybar tasks board` runs clean, and every path an agent names exists.

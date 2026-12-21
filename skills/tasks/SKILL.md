---
name: tasks
description: Moves work through a repo as tasks in the slycbar store, one row per task named `<id>-<slug>` with a kind and a domain, queued by domain with one domain in focus, built in git worktrees cut from the working branch and merged back as soon as they build. Use when the user hands over a task, a bug or a list of them, when the user names the domain to focus on, when a task is to be picked up, built or served, when a running task must give way to one in front of it, when an agent reports, when a question to the user must be recorded on a task or its answer written back, when a merged branch is to be cleaned up, or when the user asks what is in motion or what is next, and when a board is to be cleaned up or a repo moved onto this skill from a tasks system of its own.
argument-hint: "[board|next [n]|focus <domain>|take <title> <slug> <kind> <domain>|scope <id>|steps <id>|align <id>|label <id> <kind> <domain> [size]|stop <id>|tree <id> [id ...]|gate <id> [--all|--claims]|serve [id ...]|pass [--at|--in|--every|--list|--cancel]|accept <id> <who> \"<reason>\"|activity <id> [n]|fanout waves [limit]|ledger [<id>|drift]|context <id> [--show n]|ask <id> <Q> <words>|answer <id> <Q> <words>|section <id> <heading>|show <id>|brief <id>|land <id>|audit|upgrade]"
allowed-tools: Bash(slyed tasks *), Bash(git *), Agent, SendMessage, TaskStop, Read, Grep, Glob
---

# tasks

The board is local: one store row per task of the primary checkout, named `<id>-<slug>`. The `slyed` cli owns every state change and the order of the work, so the board is read with `slyed tasks board` and the next task with `slyed tasks next`, never restated from memory. The skill is used where the plugin is installed and a repo keeps no tasks system of its own beside it. What differs between repos is not in this skill: the working branch, the gate, the dev command, what a worktree links and runs when it is cut, and what to run after a merge are the project's facts in the store, read with `slyed project facts` and written by the `slyed-init` skill, and the agents that build are the repo's own under `.claude/agents/`.

## The commands

Run from inside the repo as `slyed tasks <command>`.

```
board                              the focus, every open task in queue order, every worktree, the removal command of each worktree no longer needed, what the primary checkout serves, the head of the working branch; a reader that closes the pipe, as `| head` does, ends it with exit 0
next [n]                           the focus, the queue, the next n tasks to pick up, a waits: line per task behind an unfinished depends, an overlaps: line per task whose scope meets a doing task, a stop: line per running task that sits behind the first, a resume: line per doing task whose session is not alive, how many documentation tasks are held, a clear: line when no task is doing, in review or in testing, an improve: line when a daily improve run was started, a withdrawn: line per question that no task holds and whose session has ended, which goes unanswered for a day and is then closed
focus [<domain>|none]              the domain worked first, kept in the store; with no argument the one set
take "<title>" <slug> <feature|bug|check> <domain> [words] [--size s|m|l|xl] [--anyway]   the task stored as the row `<id>-<slug>` holding the title and the words, written once, numbered after the last, the handle printed, then next; refused when the slug is held, the title is a task's or is in the git history, or an open task has a title 60% alike, unless --anyway; a follows: line names a task of the last seven days that it resembles
plan "<the order in words>"        Claude Code in plan mode plans the order; the plan and its spec are stored as boxes (`slyed box`) and its draft tasks with their depends as tasks, and all are put up for review in Slyed; prints `review: <id>`; its planner run is recorded with its tool calls and a log path
run [<plan id>]                    once every hunk of the plan is approved in Slyed, a worker on each draft task of the plan's first wave, at most 3 running, a waits: line per draft that waits
scope <id> [path|glob ...]         the repo relative paths the task owns, or the ones set when none is given; the authority tree, serve, next and brief read
steps <id>                         the planned changes read from stdin, one `path:line symbol what` per line, `-` for no symbol; with no stdin the ones held
align <id>                         the open tasks, and those done in the last 14 days, that share a file or a symbol with the task
label <id> <feature|bug|check> <domain> [s|m|l|xl]   the kind, the domain and the size of a task that exists
stop <id>                          a doing task back to draft, its tree and what is uncommitted there kept, its session emptied
tree <id> [id ...]                 the worktree ../<repo>-<slug> of the first id on its branch, cut from the working branch; refused for a task without a scope or a Trace section; the `links` of the facts linked from the primary checkout, or node_modules, vendor, target and .venv when it names none, with `sparse` only the scope and `gate_paths` checked out, the `cut` commands run, the gate run once at the base as baseline; every id named turns doing there; a stopped task is taken up in the tree it left
gate <id> [--cause code|env|data|scope] [--all|--claims]   the gate run in the task's tree under a lock, the result stored with the HEAD it ran on; a failure that also failed at the baseline is cause env; a bug that passes is proved against its base, see When a task is done; with `gate_args` on the gate gets only the test files the change reaches unless `--all` runs the whole suite; `--claims` checks only the ledger properties the task holds, without the gate
accept <id> <who> "<reason of at least 6 words>"   an `unproved` gate at the task's HEAD taken as proof without a failing test, by <who> and with the reason kept; the gate then reads `accepted` and serve lets the task through
serve [id ...]                     refused for a tree with uncommitted changes, with a file outside the scope of its tasks (`.claude/` and `test/` aside) or without a gate pass at its HEAD; then the primary checkout on the working branch with the newest origin/main and those branches merged; each task's commits from its base recorded with their files and the symbols each hunk touches, its graph updated at the merged commit, which is recorded as `landed in` on the task and its plan; every other task in `doing` or `review` whose scope owns a file of those commits is marked `stale since` that commit and its session told with a `stale task N since commit <sha>` line; the tasks turn done through pass
pass                               every task in testing turns done
pass --at <iso>|--in <n>m|h|d [--every <n>m|h|d]   the pass scheduled once at a time in the future, or repeating; `next` and `board` run it when it is due
pass --list|--cancel               the scheduled passes, or every pending one cancelled
ask <id|session> <Q<n>> <words> --why "<at least 6 words>" [--about <topic>] [--shape text|yes-no|choice] [--choices "a|b"] --option <answer> --option <answer> --option <answer> --summary "<one line>" [--unchecked "<line>" ...] [--anyway]   the question stored on the task, or on the session when the id is a session id, the task blocked on it; exactly three --option and a --summary, a question never names its task in its text; refused when the same question was answered before in the store or in memory, which prints that answer, unless --anyway; the answers of near questions are printed; a question that opens with "this replaces Q<n>" closes that Q<n>; a Q<n> line in a reply is stored as a question only when it holds at least 20 characters and a question mark
answer <id|session> <Q<n>> <words> the answer stored on the question, the task unblocked when none is left; it runs where tasks are off
questions [status|wait [seconds]]  every open question put before the user in Slyed, printing `review <id>`, then its state; `status` and `wait` make the review row of the sheet when it is missing; a question skipped in Slyed stays skipped until it is un-skipped there
links                              the link rows of every question filled, counted per kind
report <id> [n]                   the full report n of a task, the latest when n is left out
report <id> put <agent> <state> <commit|-> "<sentence>"   the full report read from stdin stored as a note of the task, one line printed; `done` is refused for a size l or xl task while a step or a scope entry is untouched by its diff, when `grade` is on
reports [id ...]                   every report: task, number, agent, time, commit, state, one sentence
brief <id> [--for <agent>]         the input of an agent, at most 8000 bytes, with the words, the specs and the sections Stopped, Trace, Look, Criteria and Revision kept whole: the task, a `commit:` line (one line, no trailer, `#<issue>: <subject>` when the task holds a GitHub issue, the subject alone otherwise), its budget, words, questions, review rejections, results, scope, steps, the instruction files, the code and the memory the graph ranks for the task and its scope, every spec that governs it and the architecture, the sections Trace, Look, Criteria and Revision, earlier changes to the same files and symbols, related tasks, and a `changed` line for each box, task or file marked `stale since` that it has not read, which the brief then clears; with --for the scope, steps and rules cut to those the agent's definition names
cost [id]                          tokens in, cache write and cache read apart, tokens out, turns, seconds, gate runs, rejections and lines per task from the session logs and the closed runs of the loop on the task, a run whose session is the task's counted once, the models of one task with an id; the runs of a plan with no task are in no row
agents                             per agent that a task names: tasks, done, first pass rate, rejections, tokens
wait [id|status|all] [seconds]     returns at the first change of a task or a status in the store, 1 to 3600 seconds, 300 by default, exit 1 when none
activity <id> [n] [--json]         the last n revisions of the task, 50 by default: time, agent, key and the value before and after
context <id> [--json] [--show n]   what the sessions of the task looked up and read, per tool, the session of every run of the task in start order and then its own session, named in `lookups from sessions a, b`; `--json` holds `sessions` and a `session` on each lookup; `--show n` prints lookup n
ledger [<id>]                      the properties recorded, each with the files it covers and whether it holds or is stale
ledger drift                       the covered files that changed since their property was recorded, exit 1 when any
ledger <id> add <name> "<what it keeps, at least 6 words>" <path ...>   a property of the task, the blob of each file at the task's HEAD
ledger <id> sync <name>            the property recorded again at the HEAD once the recheck passes
ledger <id> retire <name>          the property removed
regrade [days]                     with `regrade` on: the gate run again at the last commit of every task done in the last days, 7 by default, in a detached worktree
fanout <id> <n>                    with `fanout` on: n trees of one task, 2 to 6, each cut from the working branch; gate runs in each, serve takes the one that passed with the fewest changed lines and prints the removal of the others
fanout waves [limit]               the draft tasks in waves of at most limit, 3 by default or `wave` of the facts: a task after what it depends on, none beside a task whose scope it meets, those that wait on a task in no wave as blocked
mutate <id> [most]                 with `mutate` on: the operators of up to most changed source lines flipped one at a time in a detached worktree, and each mutant the gate still passes is printed as surviving; 8 by default
continue (slyed continue)           the work picked back up from the board in a fresh session: a task doing under a session that is gone goes back to draft, the open tasks are listed and the ones ready for an agent named
board --open                       Slyed opened on the board, filtered to this project
rebranch <id> <number>             the branch renamed to the issue number unless it is on origin
backfill                           the change records of tasks that hold none, from their branch, the merges and the commit subjects naming their number
light <id>                         the light path of a size s task: the work already committed on the working branch, the gate run once there, the commit recorded and the task done; no tree, no Trace section, no serve loop
ready                              whether the work on the working branch may be pushed: every done task merged, with a Result section, a served: line, an issue, and an image where the facts ask for one; a task the loop marked done, whose last reviewer run passed and which holds a `landed in` commit, needs no Result section and no served: line
land <id>                          once its branch is on origin/main: the worktree and the branch removed, the tree line emptied
close [stop|remove|keep] [--apply]   a preview of what it would do, nothing changed; with `--apply` every clean worktree whose tasks are done removed, the dev command stopped, the repo's stop or remove commands run
get <id> <key>, put <id> <key> [value], path <id>   one field read or written, each write a revision by $SLYCBAR_AGENT or session; the handle `<id>-<slug>`
section <id> <heading>             the section read from stdin stored on the task with its agent: Trace, Scope, Stopped, Docs, Result, Review; with stdin a terminal, the latest text of the heading printed, exit 1 when the task holds none
rows [--keys <key,key>] [--json]   every task in one call: id, the number of open questions as `asked`, and every field or the keys named, as tab separated lines or, with --json, a list of objects of strings; a list field reads `[a, b]`; the key `commits` lists the commits the task landed in, which for a done task are its commits
show <id>                          the task whole: fields, words, questions, sections, notes, changes with the symbols they touch, the commits it landed in as `landed`, graph, revisions; a symbol's definitions and references are slyed index find <name>
audit                              what a tasks system of the repo's own left behind, every open task against its branch and what is merged, every worktree and task branch with what holds it, temporary files
upgrade                            every old task file and its reports taken into the store, fields, questions, answers and sections, the files left as they are; the kinds moved, the open tasks that have no domain, the focus file taken into the store, then backfill
```

## The task file

The fields of a task, in lcp's order with `domain` after `type`: `id`, `parent`, `depends`, `relations`, `plan`, `title`, `type`, `domain`, `size` (`s`, `m`, `l` or `xl`, which sets the turn budget, and the model and effort when `sizes` names them), `status`, `tree`, `session`, `review`, `blocked_from`, `retries` (the failed gate runs of cause code, reset when a question is raised), `github`, `assignee`, `description`, `tags`, `scope`, `repos`, `skills`, `base`, `commits`, `created_at`, `updated_at`, `images`; questions are rows of their own. `parent`, `depends`, `relations`, `plan`, `session`, `review`, `commits`, `images`, `repos` and `assignee` are edges of the graph store, written and read by `get`, `put` and `show` like the other fields, so every `slyed tasks` command needs the store and is refused in one line while `slyed store status` is not running (`SLYCBAR_PG` names its folder). A task is its store row, named `<id>-<slug>`, and `take` and `path` print that handle; the title and the user's words are written once by `take`, and nothing writes to them afterwards. No task `.md` file is written or read, except by `upgrade` and the one-time import. `images` holds design image ids: `slyed design add <file> --board screens`, then `slyed tasks put <id> images [<image id>]`. `type` is the kind, `feature`, `bug` or `check`. `domain` is the layer the work lives in: `frontend`, `data`, `access`, `backend` or `documentation`. The two are the labels of a task: Slyed shows them on its card, and a task that touches two layers is two tasks joined by `depends`. `status` is `draft` when taken or stopped, `doing` in a tree, `review` when committed and not merged, `testing` while merged and unproven, `done` once proven, `blocked` with `blocked_from` while a question is open. `tree` is the branch; the worktree is found from it. `session` is the name of the agent that holds the task. The builder writes the sections `Trace`, `Scope`, `Stopped`, `Docs` and `Result` with `section`, and the loop writes `Look`, `Criteria`, `Criteria dropped`, `Merged` and `Revision` (see the `slycbar` skill, Run the loop); `Docs` is written by the `docs` agent, one line per documentation file of the task with its path and whether it was written, partly written or rejected; every answered question keeps its answer, and the `Review` section holds every rejection that came back from a review in Slyed. A change to the title, description or scope of a task in `doing` or `review`, a `Criteria` section written for it, or an answer to one of its questions marks it `stale since` that revision and tells its session, unless the session itself wrote it; the next `brief` carries the change. A frontend task turning `done` has the screens it changed captured when the designer is on.

## Who does what

| Surface or step | Owner | Code or AI |
|---|---|---|
| Taking in, labelling, queue, focus, `next`, `board`, `ready`, `land`, `close`, `audit`, `upgrade` | `slyed tasks` | code only |
| Cutting a tree, serving a branch, the removal lines | `slyed tasks tree`, `serve` | code only |
| The gate and its retries, the proof of a bug, the brief of an agent, the cost of a task | `slyed tasks gate`, `brief`, `cost` | code only |
| A route or table lookup, a scope of tests, any repo script | the repo's justfile and `.claude/skills/*/scripts` | code only |
| The same edit in many files | `bash <this skill>/scripts/bulk.sh` | code only, the expression is the only judgment |
| Grouping, trace, scope, split, reading a diff, the report | `task` agent | AI |
| One surface's code (its folder, language or contract) | the specialist `slyed-init` wrote for it | AI |
| A test that proves what was added | `tester` | AI |
| Every `.md` and markup file, `.nimpress` page, instruction file, with its review in Slyed | `docs` agent | AI |
| What is built and what the user reads | the user, in Slyed | the user |

An agent's own definition states how it works (reads before acting, no `.md` writes outside `docs`, no trailer, no deploy words, one task per brief, bulk edits by script, turn budget); a hook that refuses it is a defect in the definition.

## Briefs

1. One brief per surface and per task. Two tasks are never in one brief, and a brief never spans two repositories or two unrelated areas; the second task is launched when the first has returned and been committed.
2. The same change across many files is a `bulk.sh` run (dry run, then `-w`), never one Edit per file; the brief names the expression, not the files one by one.
3. A doc change of any task is a brief to `docs`, with the paths and the facts; it records each file in the `Docs` section of the task.
4. The input of an agent is `slyed tasks brief <id> --for <agent>`, never a brief written by hand: it carries the task's words, answers, scope, steps, rule files, indexed code, earlier changes and memory, and the budget of its size. The orchestrator adds to it only the pattern to copy with file and line and the contract it must not break, and nothing from another task.

## The queue

1. The order is the domain in focus, then `frontend`, `data`, `access`, `backend`; inside a domain bugs before features, then the lower id. What the user sees comes first so it can be looked at while the layers behind it are built.
1.1. A domain outside these is taken in by `take` and `label` with a warning and queues after `documentation`.
2. The user names the focus and `slyed tasks focus` records it. It moves that domain to the front and changes nothing else.
3. `documentation` is taken in, labelled and kept up to date like every other task, is worked by the `docs` agent, and is picked up only when no task of another domain is open, a blocked one included.
4. A task taken in while another runs is weighed at once: `slyed tasks take` ends in `slyed tasks next`, and each `stop:` line names a running task whose domain sits behind the one that now waits. That agent is stopped, `slyed tasks stop <id>` is run, and the task in front is picked up. Which session holds which task, and whether it is working, blocked or idle, is `slycbar agents list` (the `slycbar` skill). A stopped task keeps its tree and returns to its place in the queue. A `resume:` line names a doing task whose session is no longer alive: it is taken up again with `slyed tasks tree <id>`.
5. A blocked task holds only itself. The queue moves past it. A task that waits on an unfinished `depends` or overlaps the scope of a doing task is not named next; `next` says which with a `waits:` or an `overlaps:` line.
5.1. With `slyed loop on` in a project the tray takes the plans through lead, tester, worker and reviewer on its own, within the `workers` limit; the commands, roles and model lists are in the `slycbar` skill, Run the loop.

## Taking a task in

6. Every piece of work becomes a task before anything else: `slyed tasks take` with the user's words as they were said, the kind and the domain. A list is one task per item in the order given. A request from Slyed's request window arrives as a task already taken, with its path.
7. Planning is best effort and asks nothing. The planner sets the kind and the domain, splits what crosses layers into one task per domain joined by `depends`, and writes what it assumed into the task file. An assumption is corrected when the task is picked up, by the one who then reads the code.

## Picking a task up

8. The task `slyed tasks next` names is the one picked up, and only then is its code read to the end of the call chain, its `Trace` section written, its paths set with `slyed tasks scope` and its planned changes with `slyed tasks steps`; `slyed tasks align` names the tasks that share a file or a symbol with it, and `slyed tasks label` gives it a size.
9. Questions arise here and are held to what the domain cannot settle from the code. Each is recorded with `slyed tasks ask`, the queue moves on, and `slyed tasks answer` writes the ruling back so it is never asked twice.
   - `frontend`: a name the user will read, and a component that no page and no library has. Layout, spacing and behaviour follow the nearest page that does the same job, without a question. Data, a claim or an endpoint the page lacks is not a question: it is a task taken in for that domain, and the page is built against what exists.
   - `data`: a name of a table, a column or a value, and a change that drops or rewrites stored rows.
   - `access`: who may read or write. Access is never assumed, so an undecided holder or level is always asked.
   - `backend`: a change to a deployed contract. Everything behind the contract follows the nearest handler that does the same job.
   - `documentation`: nothing. It is written from what was built.
   - A `bug` asks only when the behaviour that was meant cannot be read from the code, the task or an earlier ruling; the trace is the answer otherwise.
10. `slyed tasks tree` cuts the worktree and refuses a task that has no scope or no `Trace` section. Tasks on the same files share one tree; a task that shares nothing with an open tree gets its own. The gate is run once at the base of a new tree, so a later failure that also fails there is told apart as `env`.

## When a task is done

11. A tree is served as soon as every task in it is committed and `slyed tasks gate <id>`, which runs the `gate` fact of the project, has passed at its HEAD: `slyed tasks serve` with every id of that tree. `serve` refuses a tree whose gate has not passed at its HEAD, with uncommitted changes, or with a file outside the scope of its tasks. A branch that does not merge leaves the working branch where it was.
11.1. A `bug` proves itself: when the gate passes, the tests the diff added or changed are copied onto the base in a detached worktree and the gate must fail there, else the result is `unproved` and the task is not served. A bug with no base or no test in its diff is `unproved` too.
11.2. A failed gate of cause `code` counts a retry, at most `retries` of the facts, 3 by default. A task whose last two failures printed the same output, or that spent its retries, is blocked on a question `slyed tasks` asks itself; its answer returns it to draft. A failure that also fails at the baseline is told as `env` and counts no retry.
12. What the finished task changed for the layers behind it is written into their tasks before the next is picked up: a task that exists is updated in place, a need no task holds is taken in with its domain. A `backend` task that needs something from a layer in front of it takes that in the same way, and `slyed tasks next` then puts it first.
13. A finished task that changed what a reader is told has a `documentation` task, taken in or updated, and left in the queue.
14. `slyed tasks serve` removes the worktree of each branch it merged, once every task on that branch is done and the tree is clean. `slyed tasks serve` and `slyed tasks board` print the removal command of any other worktree no longer needed; that line is handed to the user as it is and never run.
15. A rejection in the `Review` section is the next thing built for that task: only the rejected spots, each answered in a `Review` section.
16. `slyed tasks ready` before a push, and the push itself runs the `gate` fact first through `slyed guard` and is refused when it fails, `slyed tasks land <id>` once the branch is on `origin/main`.

## Cleaning up and migrating

17. `slyed tasks audit` first, read to its end. It changes nothing.
18. A repo that still has `.claude/skills/tasks` ran a tasks system of its own. That folder goes, on the user's word, and every file `audit` lists as naming its scripts is brought to the commands above; the task files stay.
19. `slyed tasks upgrade` moves the kinds, and each open task it lists with no domain is read and given one with `label`.
20. Each open task is weighed against the code, not against its status: the diff of its branch from its `base`, and for a branch that is gone `git log` on the working branch for its id, its issue number and the files its words name. What the code shows as built and merged is written as the `Result` section with the commits that show it and landed with `land`, or set `done` with `put` when no branch is left. What is half built stays open with what remains written in the task. What the code and the task both leave undecided is asked, once, as one list.
21. A task that remains gets its place in the queue: a kind, a domain, and `depends` where one waits on another.
22. A worktree or branch `audit` shows with no task, or with every task done, is named to the user with its last commit and what is uncommitted in it. Its removal command is handed over and never run, and one with uncommitted changes or commits off the working branch is never called stale without the user's word.
23. Temporary files and folders `audit` lists under left behind are handed to the user as one removal command.

## Reports

An agent hands back through `slyed tasks report <id> put <agent> <state> <commit|-> "<one sentence>"` with its full report on stdin. The full report is stored as note `<n>` of the task in the store, and the command prints the one line the agent ends with: `#<id> <state> <commit> <sentence> (slyed tasks report <id> <n>)`. That line is the whole hand back; the session reads a full report with `slyed tasks report <id> [n]` only when it needs one, and `slyed tasks reports` is the index of all of them.

## Hand over

A task is named `#<id>` as a markdown link to its file. Per task: its kind, its domain, its state, its tree and what waits on the user, then every removal command that is due.

The session is told once, by `slyed guard`, when it can clear. The conversation is worth keeping only while it holds what no file does; the signal says `/clear` is for the user to type, and that `slyed continue` in the fresh session picks the work back up from the board, or `slyed tasks board --open` opens Slyed on the board of this project. The signal speaks once per crossing of a threshold, and only where a board holds the work. What it rests on:

- `next` prints its `clear:` line.
- No agent the session launched is still out.
- Every piece of work the user named is a task file, with the words as they were said.
- Every answer the user gave is written back with `answer`, and every question still open is on its task with `ask`.
- Every removal command that was due has been handed over.

The signal does not wait for the user to ask. `slyed guard` reads the session context from the transcript on every prompt, every stop and every agent hand back, and prints `slyed context:` into the prompt and `compact now` or `clear now` to the user; the statusline shows it as the `session` cell. `clear now` is shown when the context is over `context.clear` and `next` prints its `clear:` line; `compact now` when it is over `context.compact` and `clear now` does not hold. The session hands the user `/clear` or `/compact` alone in a code block. The thresholds are `slyed settings context.clear` and `context.compact`, tokens.

What the session learned and no task holds, a ruling or a way the repo works, is written where it belongs first; a clear is never offered to lose it.

# slycbar: open work

slycbar is the monitor: the status line, the menu bar tray with its overview, the widget, the Claude accounts and agent subscriptions with their limits, resources, the Storage doctor and its cleanup, and the disk, cpu and memory guard. Everything else is Slyed's and is listed in `~/Projects/slytech/slyed/TODO.md`. Numbers are the ids the old Slyed board gave them.

## In progress

1. #74 to #77: the split, below.

## To do

7. #29 Idle sessions are asked in a loop whether they still wait or are in use, and are closed from the tray.
8. #4 Every json and loose state file of slycbar moves into the store.
9. Codex usage: confirm the `wham/usage` reply fields against a fresh `codex` login (the login on this Mac is from 2025-08-08 and answers 401).

## The split into separate repos (#69)

Where it stands: worktree `/Users/slyotis/Projects/slytech/slycbar-split`, branch `split/seams`, one commit `0af3df83` (the `Chrome` target, slyedapp imports it), built, not tested or merged. Next is seam 3 of #74. The plan copy is in `/private/tmp/claude-501/-Users-slyotis-Projects-slytech-slycbar/b7424e37-c783-433b-9b3a-5180320f5369/scratchpad/plan.txt` and `steps.txt` (board rows are `project_id=3`). `bulk.sh` is at `skills/tasks/scripts/bulk.sh`. `Scout.swift` near line 455 reads `Core.usages`.

10. #74 Cut the seams in this repo: shared `Kit` and `Store` with no side in them, a `Chrome` target out of `tray`, the machine commands in `SlycbarCore`, tests per owner.
11. #75 `slycore` (`~/Projects/slytech/slycore`, `SlyOtis/slycore`, private): `Store`, `Kit` and `Chrome` with their history, released as v1.0.0.
12. #76 `slyed` (`~/Projects/slytech/slyed`, `SlyOtis/slyed`, private): a clone of main with the slycbar side removed, on slycore v1.0.0.
13. #77 slycbar trimmed to the monitor, on slycore v1.0.0, with `version.json`.
14. #78 Each repo has its own justfile, install, `.env`, version file and deploy recipe.
15. #79 Each repo builds and installs only its own plugins into the shared marketplace.
16. #80 The docs of both repos say they are separate repos.
17. #81 The mitosis profile and the project registrations follow the two repos; both installed and proven from clean.

## Done in this round

18. #61 Storage doctor fills its window and uses icon buttons. #62 the doomsday viewer and #63 Celery Man moved to `~/Projects/experiments`. #64 the docs state the split. #65 the store tests are reliable under load. #66 the clear, repeated call and poll guards are Slyed's. #68 warp and changes are Slyed's. #71 agent subscriptions list only what has a plan, collapsed by default. #73 docs are written without a Slyed review. #83 usage refresh on panel open with a shimmer and a per account schedule. #85 numbered lists keep their start in read mode. #82 tests no longer import the real home's files into a scratch store. The disk group rows use `Round` icon buttons (copy, run) and the card type styles. #67 `agents prompt` is a slyed command that slycbar hands off. #72 `warp` is in the slyed usage line and Slyed's Warp menu runs the replay. The tray keeps one width and the account bars line up.

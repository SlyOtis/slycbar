# Clean bash

The user's own points for bash on top of the `bash-defensive-patterns` skill `slyed-init` installs under `.claude/skills/`, and `coding-standards` under it, for scripts under `scripts/`, a skill's `scripts/` and hooks. `~/.slycbar/plugin/slyed/skills/clean-code/SKILL.md`, `stack.md` and `skills.md` hold first and are not restated; `answers.md` 7.1 holds for a command handed to the user. What follows is what the skill does not say or says otherwise, and where they differ this file wins.

1. `#!/usr/bin/env bash` and `set -euo pipefail` at the top, `-E` only where the script sets an `ERR` trap; a hook that must never fail its caller uses `set -uo pipefail` and exits 0 on its own errors.
2. Bash, jq, sed and awk only, however long the script grows (`stack.md`). JSON is read and written with `jq`, never with `grep` or string building.
3. One script per concern, with subcommands in one `case` when it has several, each printing one line per fact as tab separated fields a later `cut` or `awk` can read. No log levels, timestamps or colour in that output.
4. Never a command kept in a variable.
5. A path is absolute or built from the script's own directory, `$(cd "$(dirname "$0")" && pwd)`, never from the caller's working directory.
6. macOS and BSD tools: no `sed -i` without its suffix argument, no GNU-only flags and no dependency on GNU coreutils; `find` and `date` are probed before relied on (`skills.md`).
7. A script that cannot reach its source says so on stderr and exits non zero; an empty result is never reported for a failure.
8. No `sleep` and no poll loop; a wait is one blocking command (`tools.md` 14).
9. The gate: `bash -n` passes, `shellcheck` passes where the repo runs it, and the script is run in the foreground on a sample input that shows each subcommand's output.

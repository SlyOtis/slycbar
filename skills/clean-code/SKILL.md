---
name: clean-code
description: The clean-code standard as an index, how code is written, named, changed and held to its contracts, and what each language adds on top. Use before writing or reviewing code in any repo and language, when briefing an agent that writes code, and when a repo's code agents are built or aligned by slyed-init.
---

# clean-code

An index. Read the files the task touches, not all of them. A point keeps one number across the files, so `clean-code 4` names one rule.

| File | Read it for | Points |
|---|---|---|
| `references/writing.md` | every change | 1 to 7 |
| `references/names.md` | a new or renamed function, type, column, route, field or value | 8, 9 |
| `references/contracts.md` | a change to an API or a shared mechanism, a removal or a replacement | 10 to 13 |
| `references/mechanism.md` | before changing how something works | 14 to 20 |
| `references/<language>.md` | the language written: `go`, `rust`, `typescript`, `svelte`, `swift`, `sql`, `bash` | its own |

## What ranks over what

1. The repo's own `CLAUDE.md` and `.claude/rules/`.
2. This index and its files, with the global `stack.md` for what the stack rules out.
3. The upstream language skills the repo installed, listed in its `.claude/skills/upstream.json`.
4. The `coding-standards` skill under all of them.

An upstream skill is generic and never edited; where a higher layer says otherwise, the higher layer wins.

## Per repo

`slyed-init` writes one code agent per language under the repo's `.claude/agents/`. Each points here, to its language file, to the installed skills of that language and to the repo rules for it, and restates none of them.

## Briefing an agent that writes code

21. A brief names the contract it must not break, the mechanism it must reuse and the data it must not touch. It carries only the user's current order and the recipes that prove it (`tools.md` 12).
22. An agent report that names a new endpoint, column, SQL function or name is a stop: it is handed to the user before it is committed.

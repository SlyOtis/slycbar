---
name: scout
description: Searches the pages and APIs that track popular repos, Reddit, GitHub search and GitHub trending, for repos worth learning from, and ranks them on the session's own evaluation of what did not work. Use when asked for inspiration repos, popular or trending repos, what tools exist for a gap or a missing tool, to scout, to evaluate the session, and at the end of a unit of work to record what got in the way.
argument-hint: "[terms]"
allowed-tools: Bash(slyed scout *), Bash(slyed evaluate *)
---

# scout

A session meets friction it cannot fix from inside: a tool it lacked, a place it stopped, a structure that was in the way. Scout lists the repos that popular-repo pages and APIs carry and keeps the ones that were marked, kept, analysed or added, and the evaluation turns the session's friction into the words that rank them, so what is read is what the work needed.

## When to use it

1. Asked for inspiration repos, popular or trending repos, or what tools exist for a gap.
2. At the end of a unit of work, to run the evaluation.
3. Not for a question about this repo's own code, which is `slyed index` and `slyed graph`.

## The evaluation

1. `slyed evaluate` prints five questions, numbered, each with the command that records its answer: what did not work for you, where did you stop, what was in the way, what tools are you missing, what should be restructured or optimized.
2. Answer each from the session's own work, honestly, with `slyed evaluate answer <n> <text...>`. An answer names the thing that failed or was missing, in the words a repo that solves it would use.
3. `slyed evaluate search` ranks the scouted items on the words of this repo's answers of the last 30 days.
4. Read what is worth reading with `slyed scout show <id|key>`, and `slyed scout analyse <id|key>` for the repos that may answer a gap: it clones the repo and writes a findings note.
5. Mark every item read with `slyed scout mark <id|key>... seen|look|analysed|dropped`, and keep one without a mark with `slyed scout keep <id|key>...`. A key is such as `github:owner/name`.

`slyed improve` searches Scout with the same words, and `slyed review process` attaches the top three hits to each finding of a closed task.

## Commands

```
slyed scout [--json] [--limit n] [--sort week]         the items, each with its score gained in the week as `+N week`; --sort week orders them by that gain
slyed scout fetch [--force]                            reads every active source once a day and replaces the one feed row with the fetched list and each item's week gain; only items that were marked, kept, analysed or added are kept as items
slyed scout search <terms|/regexp/> [--source s] [--mark m] [--top n]
slyed scout show <id|key>
slyed scout keep <id|key>...                           keeps the item as one the user acted on, so a fetch updates it
slyed scout mark <id|key>... seen|look|analysed|dropped|none
slyed scout analyse <id|key>                           clones the repo and writes a findings note
slyed scout add <url|owner/name>...                    keeps the repo from GitHub as an item marked `look`
slyed scout sources                                    the sources
slyed scout source add <reddit|github|trending> <name> [--query q]
slyed scout source drop <id>
slyed evaluate                                         the five questions
slyed evaluate answer <n> <text...> [--session id]     stores one answer for the repo of the current directory
slyed evaluate list [--all] [--json]
slyed evaluate search [--top n] [--json]
slyed evaluate method [--json]                         how the words are taken and how an item is ranked, with the weights
slyed evaluate bench <name> --ran <text> --verdict <word> [--num key=value,key=value]   keeps one run of a bench
slyed evaluate runs [<name>] [--all] [--json]          the kept runs, newest first
slyed evaluate skills [<path>...] [--json]             checks each skill folder's frontmatter, the paths it names and its fixtures
slyed evaluate adversarial [--json]                    plants adversarial records in a scratch memory store, each case held or broken
slyed evaluate audio <folder> [--json]                 flags empty, silent, clipped and duplicate audio files
slyed evaluate d2 <file.d2>... [--json]                validates each diagram with d2
slyed evaluate verify [<ref|rule>...] [--sync] [--json]   runs the check of each memory proof
```

`skills`, `adversarial`, `audio`, `d2` and `verify` exit 1 when they find a problem. The gain is the item's score now less its score at the latest snapshot a week or more old, or its first snapshot when it is younger.

## Sources

1. `reddit`: a subreddit as the name; needs `slyed scout reddit login`.
2. `github`: a search query as `--query`, `topic:<name>` by default.
3. `trending`: GitHub's trending page; the name is `daily`, `weekly` or `monthly`, `--query` a language. `trending daily` and `trending weekly` are seeded.

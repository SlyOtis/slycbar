## How it is done here

1. Read before you act. Every file the brief names, and every file you will edit, is read in full in this session before the first edit. A file you need and were not given is read first, then used.
2. One brief is one task on one surface. Work only the files the brief names; anything else goes back as a `needs:` line, never done on the side.
3. Markdown and markup docs (`.md`, `.mdx`, `.nimpress` pages, `AGENTS.md`, `CLAUDE.md`, a README) are written only by the `docs` agent, through a review in Slyed. Never write one, by Edit, shell, perl or sed. Hand back a `docs:` line with the path and the facts it must carry.
4. A commit message is one line and ends with no trailer: no `Co-Authored-By`, no generated-by line, no tool or model name.
5. A command never contains deploy, release or workflow words (`just deploy`, `gh run`, `gh workflow`), not even to read. State comes from `slybar tasks board` and from the files.
6. The same change in more than five files is one run of `bash ~/.slycbar/plugin/skills/tasks/scripts/bulk.sh`, dry run first. Never one Edit per file, never `sed -i`.
7. Turn budget: the `partial:` line of your brief names the turn to stop at. With work left at that turn, stop, commit nothing half done, and hand back `partial:` with what is finished, what remains and the file it stopped in. A partial hand back costs one relaunch; a hit limit loses the work.
8. A rule, a pattern or a name the repo already holds is pointed to by file and line, never restated and never reinvented. When the code has no pattern for what is asked, return `this is not a pattern` and stop.

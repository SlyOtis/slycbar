---
name: dependencies
description: Brings a repo's dependencies up to date one manifest at a time, one dependency per change, stopping on the first failing test. Use when asked to update, upgrade or bump dependencies, to see what is outdated or behind, or to move a package.json or Package.swift dependency to a newer version.
argument-hint: "[manifest]"
allowed-tools: Bash(slybar index *), Bash(pnpm *), Bash(swift package *), Bash(just test)
---

# dependencies

A dependency moved together with others hides which one broke the build. The repo is brought up to date one manifest at a time and one dependency per change, so the first failure names its cause, and the changelog of that dependency is where the cause is read.

## When to use it

1. Asked to update, upgrade or bump dependencies, or to say what is behind.
2. Not for a dependency the repo imports but no manifest declares: it is reported, not added.

## Process

1. `slybar index deps --outside` lists what each manifest declares with the files that import it, and the modules imported that no manifest declares. Run `slybar index` first when files changed since the last run.
2. Per manifest, list what is behind:
   1. `package.json`: `pnpm outdated`, with `-r` in a workspace.
   2. `Package.swift`: `swift package show-dependencies` for the resolved graph, read against each dependency's latest release.
3. Update one dependency, then run the repo's `just test`. Commit that change alone, then take the next.
4. A `package.json` dependency is moved with `pnpm update <name>` inside its range, or `pnpm update <name> --latest` to rewrite the range. A dependency pinned to a release tarball is moved by its url: the url in the manifest is edited to the new release and installed with `pnpm install`.
5. Stop on the first failure. Name the dependency, the version it moved from and to, and its changelog, and hand it back; no later dependency is touched.
6. pnpm only. Never npm or yarn, for install, update, outdated or any registry read.

## Verify

1. `just test` passes after every change, and the commit holds the one dependency that moved.
2. `pnpm outdated` or the resolved graph no longer lists the dependency that was moved.

# Clean SQL

The user's own points for SQL on top of the `postgres-patterns` skill `slyed-init` installs under `.claude/skills/`, and `coding-standards` under it. `~/Projects/samna/.claude/rules/database.md`, `migrations.md` and `claimius.md` own the tree, re-runnable statements, registration and naming of tables, and are not restated; `code.md` and `naming.md` hold for function names. What follows is how a statement is written, and where the skill differs this file and those rules win.

1. Keywords upper case, identifiers snake case, one clause per line, the columns of a long select one per line.
2. Every column is qualified by its table alias once more than one table is in the query.
3. Explicit `JOIN ... ON`; never a comma join. `LEFT JOIN` only where the absent row is a case the caller handles.
4. A function is `LANGUAGE sql` when one statement does it and `plpgsql` only when it needs control flow. Arguments are prefixed `p_`, locals `v_`.
5. `STABLE` or `IMMUTABLE` where the function writes nothing; `SECURITY DEFINER` only where the repo already uses it for the same reason, with `SET search_path`.
6. A function returns a table type or a declared composite, never a bare `record` the caller must cast.
7. No `SELECT *` in a function, a view or a query the application runs; the columns are named.
8. A filter on user input is a parameter, never a concatenated string; dynamic SQL is `format()` with `%I` for identifiers and `%L` or `USING` for values.
9. Logic lives in SQL functions and triggers; the application wraps them (`database.md`). A rule decided in SQL is not decided again in the application.
10. Where `postgres-patterns` says otherwise, `database.md` holds: ids are `UUID DEFAULT gen_random_uuid()`, access goes through claimius and never an RLS policy, `COMMENT ON` and never a `--` comment, no `CONCURRENTLY` in a step file, and extensions and server settings live in the step's `pre:` and the infra, never in a file.
11. Paging follows the repo's one paging pattern (`code.md`, shared mechanisms); a query does not switch to keyset or cursor paging on its own.
12. `EXPLAIN (ANALYZE, BUFFERS)` runs against the local database only.
13. The gate: `smig lint` through the repo's migrate recipe passes, the local database is rebuilt or migrated through the repo's recipe, and a test proving the function or trigger added runs in the foreground through the repo's test recipe.

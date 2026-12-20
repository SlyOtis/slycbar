# Clean Rust

The user's own points for Rust on top of the `rust-patterns` and `rust-testing` skills `slyed-init` installs under `.claude/skills/`, and `coding-standards` under them. `~/.slycbar/plugin/slyed/skills/clean-code/SKILL.md` hold first and are not restated. What follows is what the skills do not say or say otherwise, and where they differ this file wins.

1. A library crate defines one error enum with `thiserror`; a binary converts it once at the command boundary instead of adding `anyhow` context at each layer. No `expect` outside tests and `main` start-up, the same as `unwrap`.
2. Shared state is wired once at start-up, held in the framework's state (`State<...>` in Tauri or axum) and borrowed by the handler; nothing builds a pool, client or service inside a call.
3. A lock is never held across an `.await`.
4. SQL goes through the crate the repo already uses (`sqlx` with `query!` or `query_as!` where the schema allows), never string-built queries.
5. A model owns its own reads and writes as `impl` methods; a service orchestrates models and providers; a command or handler only maps input and output.
6. No `unsafe` unless the repo already has the same block for the same reason, and no `// SAFETY:` or `/// # Safety` comment beside it. No doc comment and no doc test: behaviour is proved by a test.
7. The gate: `cargo fmt --check`, `cargo clippy -- -D warnings` and the repo's build recipe pass, and a test proving the behaviour added runs in the foreground through the repo's test recipe with the test's name.

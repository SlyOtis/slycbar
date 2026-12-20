# Clean Go

The user's own points for Go on top of the `golang-patterns` and `golang-testing` skills `slyed-init` installs under `.claude/skills/`, and `coding-standards` under them. `~/.slycbar/plugin/slyed/skills/clean-code/SKILL.md` hold first and are not restated; `database.md` holds for Bun. What follows is what the skills do not say or say otherwise, and where they differ this file wins.

1. A package is named for what it holds, singular and lower case, and owns one concern. No `util`, `common`, `helpers` or `misc` package.
2. Handlers are package level functions taking the framework context. They bind and validate through the shared body and query packages the repo already imports (nimbody's `Bind`, `query.ValidateQueryParams`), respond through its envelope, and hold no business logic: the service function decides, the db package reads and writes. No repository layer the repo does not have.
3. A dependency is a field of the struct that uses it or a package level value set once in `main`; nothing is constructed inside a call.
4. The status is decided in the handler with `errors.Is` or `errors.As` inline, never in a helper that maps errors to statuses. No panic outside `main`.
5. Exported names only where another package uses them. Receivers are one or two letters, the same across a type's methods.
6. No `interface` until a second implementation exists or a test needs one.
7. Generated code, vendored code and `go.sum` are never hand edited.
8. The gate: `gofmt` clean, `go vet` clean, the repo's build recipe passes, and a test under the repo's test tree proves the behaviour added, run in the foreground through the repo's test recipe with the test's name. `staticcheck`, `golangci-lint` and `-race` run where a recipe runs them; no Makefile or linter config is added.

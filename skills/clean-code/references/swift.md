# Clean Swift

The user's own points for Swift on top of the `swift-concurrency-6-2` and `swiftui-patterns` skills `slyed-init` installs under `.claude/skills/`, and `coding-standards` under them. `~/.slycbar/plugin/slyed/skills/clean-code/SKILL.md` hold first and are not restated. What follows is what the skills do not say or say otherwise, and where they differ this file wins.

1. A type owns one concern and is named for it. A `struct` by default; a `class` only for identity or reference semantics the code needs.
2. Errors are a typed `enum` conforming to `Error`, thrown and caught where the user sees the result. No `try!`, no force unwrap `!`, no `fatalError` outside unreachable start-up; an optional is unwrapped with `guard let` and an early return.
3. Access is the narrowest that compiles: `private` by default, `internal` where the module needs it, `public` only in a package's API.
4. Layout goes through stacks, grids and flexible frames, never fixed point sizes (`code.md` on layouts).
5. Dependencies come through Swift Package Manager as the repo's `Package.swift` declares them.
6. The build settings are the repo's; a change does not switch on MainActor inference, strict concurrency or another upcoming feature the skills recommend.
7. The gate: the repo's build recipe (`swift build` or `xcodebuild` through `just`) passes with no new warning, and a test in `Tests/` proving the behaviour added runs in the foreground through the repo's test recipe.

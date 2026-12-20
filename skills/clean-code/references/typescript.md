# Clean TypeScript and Vue

The user's own points for TypeScript and Vue on top of the `typescript-patterns`, `vue-patterns` and `vite-patterns` skills `slyed-init` installs under `.claude/skills/`, and `coding-standards` under them. `~/.slycbar/plugin/slyed/skills/clean-code/SKILL.md`, `naming.md`, `stack.md` and `layout.md` hold first and are not restated. What follows is what the skills do not say or say otherwise, and where they differ this file wins.

1. `tsconfig.json`, the lint config and `vite.config.*` are the repo's; a change does not add the compiler flags, plugins or options the skills recommend.
2. Types of what the server sends are imported from the one place the repo keeps them, generated from the served spec where the repo does so, never redeclared beside a component. No runtime schema library the repo does not already use.
3. A component renders; a composable (`useX`) holds state and calls; no Pinia store where the repo has none. A request goes through the repo's api client, never `fetch` inside a component.
4. A region of a page is a component of the library the repo uses, `@nimling/components-nimtech` where it does; an app does not build its own button, input, modal, page, header or grid (`layout.md`).
5. Styles are scoped and relative (`code.md` on layouts), and take their values from the library's tokens; no colour, spacing or radius literal.
6. No `utils/` or `helpers/` module; a function lives with the feature that uses it.
7. No floating promise; a failure is handled where the user sees it.
8. pnpm only, through the repo's recipes (`stack.md`); never `npx`.
9. The gate: the repo's type check (`vue-tsc --noEmit` or `tsc --noEmit`), lint and build recipes pass, and a test or browser story proving the behaviour added runs in the foreground through the repo's test recipe.

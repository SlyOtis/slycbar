# Clean Svelte

The output contract of a Svelte spoke. `~/.slycbar/plugin/slyed/skills/clean-code/SKILL.md`, `naming.md`, `stack.md` and `layout.md` hold first, and the installed `typescript-patterns` skill with `typescript.md` beside this file hold for every script block. No upstream skill covers Svelte, so what follows is whole.

1. Svelte 5 runes only: `$state`, `$derived`, `$effect`, `$props`, `$bindable`. No `export let`, no `$:` statement, no store where a rune serves.
2. `<script lang="ts">` in every component; props are typed through `$props()` with an interface.
3. `$derived` for every value computed from state; `$effect` only for a side effect outside the component (the DOM, a subscription, a timer) and it returns its own cleanup.
4. A component renders; state shared between components lives in a `.svelte.ts` module with runes; a call to a backend goes through the repo's typed wrapper (`invoke` wrappers in a Tauri app, the api client in a web app), never inline in markup.
5. Components are grouped by feature, one component per file, named for what it shows.
6. Snippets and `{@render}` over slots.
7. Styles are scoped and relative (`code.md` on layouts) and take the design system's tokens; the repo's `DESIGN.md` or the component library decides the look, never the component.
8. Event handlers are attributes (`onclick`), never `on:click`.
9. pnpm only, through the repo's recipes (`stack.md`).
10. The gate: `svelte-check` and the repo's build recipe pass, and a test or browser story proving the behaviour added runs in the foreground through the repo's test recipe.

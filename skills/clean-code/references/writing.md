# Writing

Every change.

1. No comments.
2. Match existing patterns and helpers before writing new code.
3. No backwards compatibility and no fallbacks. A rename applies everywhere.
4. No sidelined logic: no parallel function, wrapper helper, `XStrict`, `XV2`, `XNew` or `XHelper` sibling, no new file for a helper that pairs with an existing one. A suffix the codebase does not already use is forbidden.
5. An upgrade modifies the existing function in place and propagates to every call site. When its file may not be touched, the change is inlined at the call sites.
6. A dependency is wired once where the program starts and held by what uses it; a call passes only what varies per request.
7. Layouts are relative: flexbox or grid, a fraction, a percentage, `fr`, clamped with `min-*`, `max-*` or `clamp()`. Never an absolute pixel size.


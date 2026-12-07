---
name: accessibility
description: Checks the accessibility of a native macOS app window or a web page with nimon, from the accessibility tree and the render, and reports each finding with its element, frame and number. Use when asked to check accessibility, contrast, control sizes, clipped text, reduced motion, aria or accessible names of an app or a page.
argument-hint: "<app|url>"
allowed-tools: Bash(nimon *), Bash(command -v nimon)
---

# accessibility

Accessibility is measured, not judged: the accessibility tree an app reports, the colours sampled from its render and the elements a page exposes either meet a number or they do not. `nimon` takes those measurements deterministically, so every finding is a fact with a place, and nothing is scored by a model.

## When to use it

1. Asked to check the accessibility, contrast, control sizes or reduced motion of a native macOS app or of a web page.
2. Not for a question about the app's own code, which is `slybar index` and `slybar graph`.

## Process

1. `command -v nimon`. When it prints nothing, say that `nimon` is not installed and stop; no other tool stands in for it.
2. A native app: `nimon desktop design <app> --json`, with `--window <title>` for a window other than the frontmost. It exits 1 when there is a finding and writes the tree, the png and `<app>/design/<window>.findings.json` under the nimon store. Keep the findings whose `check` is one of:
   1. `contrast`: text under 4.5:1, sampled from the render.
   2. `control size`: a control under 24 pt on a side.
   3. `clipped text`: a text element whose frame leaves its parent.
   4. `motion`: with the system reduce motion setting on, a render that changes between two captures `--interval` apart, with the share of pixels that changed. With the setting off it is listed as skipped, never as a finding.
3. The other checks it prints, overlap, spacing step and alignment, are design findings, not accessibility, and are left out.
4. A finding is confirmed in the tree with `nimon desktop expect <app> <role:name> --visible --enabled`, which exits 1 when the element does not hold.
5. A web page: `nimon open <url>`, then `nimon inspect a11y` for every interactive element and its accessible name, and `nimon prep page <url> --a11y` for every accessibility and aria finding with the selector of its element. Keep `text contrast`, text under 4.5:1 or under 3:1 for large text, and `control size`, an interactive element under 24 by 24 css px, each with its box and number.
6. Reduced motion on a page: `nimon emulate --motion reduce`, then `nimon still --for 4s`. A page that is still animating when `--for` passes does not honour the setting. `nimon emulate --clear` returns the browser to its own.
7. Report each finding as its check, element, frame and number, as the command printed them, one line each, grouped by check.
8. What a check did not cover is reported as not checked, never guessed: `motion` listed as skipped by `nimon desktop design`, text over a background image in `text contrast`, and a link set inline in text in `control size`.

## Commands

```
nimon desktop design <app> [--window title] [--tokens file] [--step pt] [--interval 500ms] --json   clipped text, overlap, control size, spacing, alignment, contrast and motion; exit 1 on a finding
nimon desktop expect <app> <target> [--text s] [--visible] [--enabled]            the element is in the tree; exit 1 when it does not hold
nimon inspect a11y                                                                every interactive element of the page and its accessible name
nimon prep page [route|url] [--a11y]                                              the page report with text contrast and control size, written under <store>/<host>/prep
nimon emulate --motion reduce|no-preference | --clear                             prefers-reduced-motion for the page
nimon still [--for 4s]                                                            waits until animations, transitions and spinners have finished
```

## Verify

1. Every reported finding carries an element, a frame and a number from a nimon output, never from a reading of the screenshot.
2. A finding is run again after a fix with the same command, and the number of its check goes down.

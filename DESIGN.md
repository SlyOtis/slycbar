---
name: Slyed
description: A dark, quiet instrument panel: translucent panes over the desktop, one copper accent.
colors:
  accent: "rgb(180, 99, 47)"
  fg: "rgba(255, 255, 255, 0.92)"
  dim: "rgba(255, 255, 255, 0.6)"
  line: "rgba(255, 255, 255, 0.08)"
  hover: "rgba(255, 255, 255, 0.1)"
  pane: "rgba(0, 0, 0, 0.28)"
  tile: "rgba(255, 255, 255, 0.04)"
  well: "rgba(255, 255, 255, 0.06)"
  good: "rgb(107, 199, 143)"
  bad: "rgb(255, 125, 110)"
  warn: "rgb(235, 189, 84)"
  info: "rgb(87, 168, 245)"
  busy: "rgb(242, 166, 107)"
typography:
  title:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 600
  body:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: 400
  label:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: 500
  secondary:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "11px"
    fontWeight: 400
  caption:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "10px"
    fontWeight: 400
  chip:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "9.5px"
    fontWeight: 400
  section-head:
    fontFamily: "SF Pro, system-ui, sans-serif"
    fontSize: "10px"
    fontWeight: 500
    letterSpacing: "0.6px"
  code:
    fontFamily: "SF Mono, ui-monospace, monospace"
    fontSize: "12px"
    fontWeight: 400
rounded:
  chip: "4px"
  row: "6px"
  group: "8px"
  card: "10px"
  float: "14px"
spacing:
  page: "10px"
  header-gap: "7px"
  grid-gap: "8px"
  row-gap: "6px"
  rhythm: "4px"
  tile: "6px"
components:
  screen:
    backgroundColor: "{colors.pane}"
    textColor: "{colors.fg}"
    rounded: "{rounded.card}"
    padding: "10px"
  tile:
    backgroundColor: "{colors.tile}"
    textColor: "{colors.fg}"
    rounded: "{rounded.row}"
    padding: "6px"
  tile-description:
    textColor: "{colors.dim}"
    typography: "{typography.secondary}"
  field:
    backgroundColor: "{colors.well}"
    textColor: "{colors.fg}"
    typography: "{typography.code}"
    rounded: "{rounded.row}"
    padding: "3px 6px"
  toggles:
    backgroundColor: "{colors.tile}"
    rounded: "{rounded.group}"
  icon:
    textColor: "{colors.dim}"
  icon-on:
    textColor: "{colors.accent}"
  icon-hover:
    textColor: "#ffffff"
  glass:
    textColor: "{colors.fg}"
    rounded: "{rounded.float}"
    padding: "10px"
---

# Design System: Slyed

## Overview

**Creative North Star: "A dark, quiet instrument panel: translucent panes over the desktop, one copper accent."**

Slyed is a native macOS editor and control surface, built in SwiftUI and AppKit, dark only. Its mode is Operate: dense, scannable and quiet. Every colour and radius is a token on `enum Ink` (`Sources/slyed/Ink.swift`), and a view never writes a raw colour or radius.

Pages are black-tinted panes laid over the desktop. Content sits in faint tiles on the pane, and the only colour that is not white or black at some opacity is copper, which marks what is on, chosen or the user's.

**Key Characteristics:**
- Dark only, system font, small type (9.5 to 13 pt).
- Tonal layering on pages, material only on floating panels.
- One accent, user-settable as `accent` in `~/.slycbar/settings.json`.
- Every control carries a tip.

## Colors

White and black at fixed opacities for structure, one copper accent, five state colours.

### Primary
- **Copper** (`accent`, rgb 0.706, 0.388, 0.184): what is on, chosen or the user's, and the icon at the head of a page. Default value; the user can change it. One accent only.

### Neutral
- **Text** (`fg`, white 92%): all primary text.
- **Dim Text** (`dim`, white 60%): descriptions, subtitles, section heads, idle icons.
- **Line** (`line`, white 8%): 1 pt borders and dividers.
- **Hover** (`hover`, white 10%): hover state.
- **Pane** (`pane`, black 28%): a page.
- **Tile** (`tile`, white 4%): a card or row on a page.
- **Well** (`well`, white 6%): an input field.

### State
- **Good** (`good`): accepted, added.
- **Bad** (`bad`): rejected, removed, danger.
- **Warn** (`warn`): asked, waiting.
- **Info** (`info`): in work.
- **Busy** (`busy`): a busy session.

### Named Rules
**The One Accent Rule.** Copper is the only accent. A second accent is never introduced.

**The Colour Plus Rule.** State is colour plus a symbol or a word, never colour alone.

## Typography

**Body Font:** the system font (SF) everywhere.
**Label/Mono Font:** SF Mono for code, paths and shortcuts.

**Character:** small, even and quiet; hierarchy comes from weight, `dim` and case, not size jumps. Numbers use monospaced digits. Sidebar text is multiplied by the user's `scale`.

### Hierarchy
- **Title** (semibold, 13 pt): page title.
- **Body** (regular, 12 pt): body text and control labels; medium for a tile's label.
- **Secondary** (regular, 11 pt, `dim`): secondary text and descriptions.
- **Caption** (10 pt): captions and counts.
- **Chip** (9.5 pt): chips.
- **Section head** (medium, 10 pt, tracking 0.6, uppercase, `dim`): the head above a grid of tiles.

## Layout

A page is the `Screen` modifier (`Sources/slyed/Screen.swift`): padding 10, `pane` fill, `card` radius, 1 pt `line` border, content aligned top leading.

Its first row is the header, spacing 7: accent SF Symbol at 12 pt, title, a `dim` 11 pt subtitle, a spacer, the page's controls, and the close `xmark` `Icon` last. Below it is one ScrollView. In it, each section is a section head followed by an adaptive grid of tiles (minimum 240 pt, spacing 8 across and 6 down). A tile is padding 6, `tile` fill, `row` radius: the label, a `dim` description, and the control at the trailing edge. Vertical rhythm is 4 to 6.

A bottom input area is the `Dock` modifier: 1 pt `line` on its top edge and 6 pt top padding.

Settings (`Tuning.swift`) and the project page (`ProjectSection.swift`) are the reference pages.

## Elevation & Depth

Flat tonal layering on pages: `pane` under `tile` under `well`, separated by 1 pt `line`, no shadows. Only floating panels (`Glass`, the git and request sheets) use material: `ultraThinMaterial`, `float` radius, a gradient hairline border and one shadow (black 35 to 45%, radius 16 to 28).

### Named Rules
**The Flat Page Rule.** A page never carries a shadow. Shadow and material mark a floating panel and nothing else.

## Shapes

Radii are the `Ink` scale: `chip` 4, `row` 6, `group` 8, `card` 10, `float` 14. A page is `card`, a tile or field is `row`, a segmented group is `group`, a floating panel is `float`, a colour swatch is `chip`. Borders are 1 pt `line`.

## Components

### Icon
A plain symbol button: `dim`, white on hover, accent when on, and always with a tip.

### Toggles
A segmented group: `tile` fill, `group` radius, 1 pt `line` border.

### Pill, Badge
Compact chips for counts and state, 9.5 pt.

### Verdict
Accept in `good`, reject in `bad`.

### Switches and fields
Booleans are mini switches. Text fields are plain, in a `well`, SF Mono at 12 pt.

### Tile
Label, a `dim` description, the control at the trailing edge; see Layout.

## Do's and Don'ts

### Do:
- **Do** build every page with `Screen` and the same header row.
- **Do** give every control a tip.
- **Do** show state as colour plus a symbol or a word.
- **Do** take every colour and radius from `Ink`.

### Don't:
- **Don't** write a raw `Color(red:…)` or a numeric `cornerRadius` in a view.
- **Don't** add a second accent.
- **Don't** put a shadow on a page.
- **Don't** use a side stripe as an accent.
- **Don't** use a floating sheet for what is a page; Settings is a page.

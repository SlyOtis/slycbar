<p align="center">
  <img src="assets/slycbar/icon.png" width="140" alt="slycbar">
</p>

<h1 align="center">slycbar</h1>

<p align="center"><b>sly · cee · bar</b>, said like <i>Zanzibar</i>. The monitor for Claude Code on macOS.</p>

slycbar is the status line, the menu bar tray, the desktop widget, the Claude accounts and every other agent subscription on the Mac with their limits, the resources and the Storage doctor with their cleanup, and the disk, cpu and memory guard. What each part does, the cli and the plugin are in [apps/slycbar](apps/slycbar/README.md).

Slyed, the editor, plan review, the tasks, memory, the index and graphs and the `slyed` MCP server, is its own repo, [SlyOtis/slyed](https://github.com/SlyOtis/slyed). The two share one store under `~/.slycbar`, whose schema is slycore's, and one plugin marketplace folder, `~/.slycbar/plugin`. A Slyed command given to `slycbar` is handed to `slyed`, and a slycbar command given to `slyed` to `slycbar`, so both are installed for that to work.

## Requirements

- macOS 14 or newer
- A Swift 6 toolchain, from Xcode or the command line tools
- [just](https://github.com/casey/just)
- A code signing certificate named `slyed` in the login keychain; a self signed one made in Keychain Access is enough, and it keeps the permissions macOS grants across rebuilds
- ssh access to GitHub on the first build, which fetches [slycore](https://github.com/SlyOtis/slycore) from `git@github.com:SlyOtis/slycore.git`
- `git`, and `claude` for adding accounts and for the Claude Code plugin

## Install

```
git clone https://github.com/SlyOtis/slycbar.git
cd slycbar
cp .env.example .env
just install
slycbar plugin install
```

`just install` runs `swift run -c release slycbar install`, which builds and writes `~/Applications/slycbar.app` with the tray and the widget, the cli at `~/.local/bin/slycbar` and the launch agent `no.slytech.slycbar`, and records the checkout in `~/.slycbar/home`. The installed cli finds its skills through that file, so keep the clone where it is. `.env` is read at install time; every value is optional and `.env.example` lists them.

`slycbar plugin install` writes only `slycbar@slycbar` into `~/.slycbar/plugin`, the marketplace `slycbar`, and keeps Slyed's entries there. The plugin carries every skill folder under `skills/`.

To update, `git pull` and `just install` again, then `slycbar plugin install` when `slycbar plugin status` says a host is behind.

## Coming from `slybar`

`~/.local/bin/slybar` stays as a link to `slycbar`. A machine command runs in `slycbar`, any other is handed to `slyed`, and a call through the old name that is handed on says the new name on stderr.

## Development

```
just build        # release build
just test         # swift test, with SLYBAR_HOME pinned to the checkout
just dev state    # run the slycbar cli without installing
```

The version is in `version.json`, and `just deploy` releases it.

## Layout

| Path | What |
| --- | --- |
| `Sources/slycbar` | the cli |
| `Sources/SlycbarCore` | the commands: install, state, subscriptions, the machine guard and the plugin |
| `Sources/Statusline` | the status line |
| `Sources/Space` | the disk, memory and cpu analysis |
| `Sources/tray`, `Sources/slycbarapp` | the menu bar tray and the app that runs it |
| `Sources/widget` | the desktop widget |
| `Tests/StatuslineTests` | the tests |
| `skills/` | the skills the plugin carries: `slycbar` and `space-n-resources` |
| `assets/slycbar/` | the logo and the tray icon |
| `apps/slycbar/` | what each part does, the cli and the plugin |

The store, the base the commands run on and the shared AppKit pieces come from [slycore](https://github.com/SlyOtis/slycore), its products `Store`, `Kit` and `Chrome`, depended on by tag from 1.0.0 in `Package.swift` and never linked by path.

## License and credit

MIT, see [LICENSE](LICENSE). Made by Martin Ottersland ([SlyOtis](https://github.com/SlyOtis)). Copy it, use it and change it, and keep the credit. Issues and pull requests that make a part reusable on its own are welcome.

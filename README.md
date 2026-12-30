<p align="center">
  <img src="assets/slycbar/icon.png" width="140" alt="slycbar">
</p>

<h1 align="center">slycbar</h1>

<p align="center"><b>sly · cee · bar</b>, said like <i>Zanzibar</i>. The monitor for Claude Code on macOS.</p>

slycbar is the status line, the menu bar tray, the desktop widget, the Claude accounts and every other agent subscription on the Mac with their limits, the running sessions and the models Ollama has loaded, the resources and the Storage doctor with their cleanup, and the disk, cpu and memory guard. What each part does, the cli and the plugin are in [apps/slycbar](apps/slycbar/README.md).

Slyed, the editor, plan review, the tasks, memory, the index and graphs and the `slyed` MCP server, is its own repo, [SlyOtis/slyed](https://github.com/SlyOtis/slyed). The two share no code and nothing at runtime. slycbar uses no database: `~/.slycbar` holds its files, `accounts.json` with the accounts and their limits, `state/` with what the tray last read and `statusline/` with a record and a token list per session, and the `~/.slycbar/plugin` marketplace, which lists only `slycbar@slycbar`. Slyed keeps its own store and marketplace in `~/.slyed`. Neither cli hands a command to the other: an unknown command prints the usage and exits 2.

## Requirements

- macOS 14 or newer
- A Swift 6 toolchain, from Xcode or the command line tools
- [just](https://github.com/casey/just)
- A code signing certificate named `slyed` in the login keychain; a self signed one made in Keychain Access is enough, and it keeps the permissions macOS grants across rebuilds
- `git`, and `claude` for adding accounts and for the Claude Code plugin

## Install

With brew:

```
brew install --cask slyotis/slytech/slycbar
```

It needs Apple silicon and macOS 14 or later. On a fresh Homebrew, run `brew trust slyotis/slytech` first. The cask's postflight runs `slycbar install`, which from the packed app only sets up the `~/.local/bin/slycbar` link to the helper in the app, the status line command and the launch agent. `slycbar uninstall` removes the launch agent and that link.

From a checkout:

```
git clone https://github.com/SlyOtis/slycbar.git
cd slycbar
cp .env.example .env
just install
slycbar plugin install
```

`just install` runs `swift run -c release slycbar install`, which builds and writes `~/Applications/slycbar.app` with the tray and the widget, the cli at `~/.local/bin/slycbar` and the launch agent `no.slytech.slycbar`, and records the checkout in `~/.slycbar/home`. The installed cli finds its skills through that file, so keep the clone where it is. `.env` is read at install time; every value is optional and `.env.example` lists them.

`slycbar plugin install` lists only `slycbar@slycbar` in `~/.slycbar/plugin`, the marketplace `slycbar`, and drops Slyed's entries from its `marketplace.json` without deleting their folders. The plugin carries every skill folder under `skills/`.

To update, `git pull` and `just install` again, then `slycbar plugin install` when `slycbar plugin status` says a host is behind.

## Coming from `slybar`

`~/.local/bin/slybar` stays as a link that runs `slycbar` only.

## Development

```
just build        # release build
just test         # swift test, with SLYBAR_HOME pinned to the checkout
just dev state    # run the slycbar cli without installing
```

`slycbar pack <dir>` builds a release `slycbar.app` into `<dir>`, with the cli at `Contents/Helpers/slycbar` and the skills and `version.json` in `Contents/Resources`, signed ad hoc.

The version is in `version.json`. `just deploy` bumps it, tags and publishes a GitHub release with sbump, then runs `bash packaging/release.sh` on this Mac. The script builds the app with `slycbar pack` into `.build/dist`, zips it, uploads `slycbar-<version>-arm64.zip` to the release with `gh release upload`, and writes `Casks/slycbar.rb` with the version and sha256 into the public tap repo [SlyOtis/homebrew-slytech](https://github.com/SlyOtis/homebrew-slytech) over your own git access. The cask's source is `packaging/homebrew/Casks/slycbar.rb`, so changes go there.

## Layout

| Path | What |
| --- | --- |
| `Sources/slycbar` | the cli |
| `Sources/SlycbarCore` | the commands: install, state, subscriptions, local, the machine guard and the plugin |
| `Sources/Statusline` | the status line |
| `Sources/Space` | the disk, memory and cpu analysis |
| `Sources/tray`, `Sources/slycbarapp` | the menu bar tray and the app that runs it |
| `Sources/widget` | the desktop widget |
| `Sources/Store`, `Sources/Kit`, `Sources/Chrome` | the files under `~/.slycbar`, the base the commands run on and the shared AppKit pieces |
| `Tests/StatuslineTests`, `Tests/KitTests` | the tests |
| `skills/` | the skills the plugin carries: `slycbar` and `space-n-resources` |
| `assets/slycbar/` | the logo and the tray icon |
| `apps/slycbar/` | what each part does, the cli and the plugin |

The code for the files, the base the commands run on and the shared AppKit pieces are this repo's own targets `Store`, `Kit` and `Chrome` under `Sources/`, declared in `Package.swift`. Slyed carries its own copy; the two share no code.

## License and credit

MIT, see [LICENSE](LICENSE). Made by Martin Ottersland ([SlyOtis](https://github.com/SlyOtis)). Copy it, use it and change it, and keep the credit. Issues and pull requests that make a part reusable on its own are welcome.

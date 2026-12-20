<p align="center">
  <img src="assets/slycbar/icon.png" width="140" alt="slycbar">
  &nbsp;&nbsp;&nbsp;&nbsp;
  <img src="editor/icon.png" width="140" alt="Slyed">
</p>

<h1 align="center">slycbar &amp; Slyed</h1>

<p align="center">Two owls for Claude Code on macOS, built from one Swift package.</p>

| | Said | What it is | Read |
| --- | --- | --- | --- |
| **slycbar** | *sly · cee · bar*, like Zanzibar | The monitor: the status line, the menu bar tray, the desktop widget, every agent account on the Mac with its limits, the resources and the Storage doctor with their cleanup. | [apps/slycbar](apps/slycbar/README.md) |
| **Slyed** | like *sled* | Everything else: the native editor, plan review hunk by hunk, the board of tasks run by agents, memory, the code index, the warp and changes overlays, the guards that steer a session and the `slyed` MCP server. | [apps/slyed](apps/slyed/README.md) |

The split: slycbar only monitors, cleans and shows the overview; whatever else a session or a project needs is Slyed.

Each has its own app, its own cli, its own plugin and its own logo, and each is switched on or off per repo and per session. They share one store under `~/.slycbar`, and a command given to the wrong cli is handed to the right one.

## Requirements

- macOS 14 or newer
- A Swift 6 toolchain, from Xcode or the command line tools
- [just](https://github.com/casey/just) and `pnpm`
- A code signing certificate named `slyed` in the login keychain; a self signed one made in Keychain Access is enough, and it keeps the permissions macOS grants across rebuilds
- Network on the first build, which fetches the tree-sitter grammars
- `git`, and `claude` for adding accounts and for the Claude Code plugins

## Install both

```
git clone https://github.com/SlyOtis/slycbar.git
cd slycbar
cp .env.example .env
just install
slycbar plugin install
slyed plugin install
```

`just install` runs `just install-slycbar` and `just install-slyed`. The clis read their skills and `editor/servers.json` from the checkout, so keep the clone where it is. To update, `git pull` and `just install` again, then the plugin installs when `slycbar plugin status` or `slyed plugin status` says a host is behind. `.env` is read at install time; every value is optional and `.env.example` lists them.

## Coming from `slybar`

The one cli `slybar` is now two. `~/.local/bin/slybar` stays as a link: a machine command runs in `slycbar`, any other in `slyed`, and each call says the new name on stderr. The old `slycbar@slycbar` plugin with everything in it becomes `slyed@slycbar`, and `slycbar@slycbar` is now the small monitoring plugin.

## Layout

| Path | What |
| --- | --- |
| `Sources/slycbar`, `Sources/slycbarapp`, `Sources/tray`, `Sources/widget`, `Sources/Statusline`, `Sources/Space` | slycbar: the cli, the app, the tray, the widget, the status line and the resources |
| `Sources/slyed`, `Sources/slyedapp`, `editor/` | Slyed: the cli, the app, the warp and changes overlays and its web assets |
| `Sources/Core`, `Sources/Kit`, `Sources/Store` | what both share: the commands, the base and the store |
| `skills/` | the skills; `slycbar` and `space-n-resources` go to the slycbar plugin, the rest to Slyed |
| `assets/slycbar/`, `editor/icon.png` | the two logos |

## Development

```
just build        # release build of both
just test         # swift test
just dev state    # run the slycbar cli without installing
just ed tasks     # run the slyed cli without installing
```

## License and credit

MIT, see [LICENSE](LICENSE). Made by Martin Ottersland ([SlyOtis](https://github.com/SlyOtis)). Copy it, use it and change it, and keep the credit. Issues and pull requests that make a part reusable on its own are welcome.

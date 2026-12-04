# ofme-launch

A single shell script that runs a Windows game through Proton, with support for
OnlineFix and FreeTP multiplayer fixes. Drop it next to the game's `.exe` and run it.

It handles the same fix setup as the
[OnlineFix Linux Launcher](https://github.com/ZzEdovec/onlinefix-linux), without the GUI.

## Features

- Picks a Proton build for you: proton-cachyos if installed, otherwise the latest
  Proton-GE (downloaded if needed). Steam's own builds, like Proton Experimental, also work.
- Sets up OnlineFix / FreeTP: DLL overrides, `SteamFix.ini` patches and the Photon
  launcher fix
- Installs the game's redistributables (Visual C++, .NET, DirectX...) on first
  launch, the same way Steam does
- Adds the game to your application menu or to Steam, with its real name, icon and artwork
- Runs in the Steam Linux Runtime when the Proton build asks for it

## Requirements

- Steam (OnlineFix needs it running)
- `bash`, `curl`, `python3`
- Optional: `icoextract` or `icoutils`, and ImageMagick, for game icons

## Installation

Download the script into the game folder and make it executable:

```bash
cd /path/to/game
curl -LO https://github.com/ASOwnerYT/ofme-launcher/releases/latest/download/ofme-launch.sh
chmod +x ofme-launch.sh
```

The script updates itself when a new release comes out (checked at most once a
day). Set `AUTO_UPDATE=0` to turn that off, or run `--update` to update by hand.
Keep your settings in `ofme-launch.conf` (see [Configuration](#configuration)):
an update replaces the script, but the old copy is saved to `.ofme/ofme-launch.sh.bak`.

## Usage

```bash
./ofme-launch.sh
```

| Option | Description |
| --- | --- |
| `--proton NAME` | Use an installed Proton build, e.g. `experimental` or `"Proton 10.0"` |
| `--list-proton` | List installed Proton builds |
| `--add-to-menu` | Add the game to the application menu |
| `--add-to-steam` | Add the game to Steam as a non-Steam game (Steam restarts) |
| `--update` | Update the script to the latest release |
| `--version` | Show the script's version |
| `--debug` | Show Wine output and save a log to `.ofme/last-run.log` |
| `--dry-run` | Show what would happen without doing it |
| `--help` | Show help |

Any other arguments are passed to the game. Put `--` before game arguments that
look like the options above.

Everything the launcher creates goes in `.ofme/` inside the game folder.
Proton's files and the Wine prefix are in `.ofme/compat` (the prefix is
`.ofme/compat/pfx`). Delete `.ofme/compat` to reset the prefix, or `.ofme`
to start completely fresh.

## Configuration

Settings are at the top of the script. To keep them across updates, put them in
`ofme-launch.conf` next to the script instead:

```bash
GAME_EXE="Binaries/Win64/MyGame.exe"
GAME_ARGS=(-windowed)
WRAPPER=(gamemoderun mangohud)
PROTON_VERSION="experimental"
USE_WAYLAND=1
```

Commonly used settings:

| Setting | Default | Description |
| --- | --- | --- |
| `GAME_EXE` | auto | Executable to run, relative to the game folder |
| `PROTON_VERSION` | auto | Installed Proton build to use, by name |
| `PROTON_DIR` | auto | Path to a Proton build, if it's somewhere unusual |
| `STEAM_RUNTIME` | `auto` | Set to `off` to run Proton without the Steam Linux Runtime |
| `INSTALL_REDISTS` | `1` | Install the game's redistributables on first launch |
| `GAME_APP_ID` | auto | The game's Steam app ID, used for its name and artwork |
| `STEAM_OVERLAY` | `0` | Load the Steam overlay |
| `AUTO_UPDATE` | `1` | Update the script automatically |
| `EXTRA_ENV` | none | Extra environment variables, e.g. `(DXVK_HUD=fps)` |

The script documents every setting next to its default.

## Credits

Fix handling is based on the
[OnlineFix Linux Launcher](https://github.com/ZzEdovec/onlinefix-linux) by ZzEdovec.
Proton-GE is by [GloriousEggroll](https://github.com/GloriousEggroll/proton-ge-custom).

## License

[MIT](LICENSE)

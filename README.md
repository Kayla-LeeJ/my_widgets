<p align="center">
  <img src="docs/banner.svg" alt="my_widgets banner" width="100%">
</p>

<p align="center">
  <a href="https://github.com/Kayla-LeeJ/my_widgets/actions/workflows/checks.yml"><img src="https://github.com/Kayla-LeeJ/my_widgets/actions/workflows/checks.yml/badge.svg" alt="Checks"></a>
  <a href="https://github.com/Kayla-LeeJ/my_widgets/releases/latest"><img src="https://img.shields.io/github/v/release/Kayla-LeeJ/my_widgets?label=release" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/Rainmeter-4.5%2B-555" alt="Rainmeter 4.5+">
  <img src="https://img.shields.io/badge/Windows-10%20%7C%2011-555" alt="Windows 10 | 11">
</p>

A set of [Rainmeter](https://www.rainmeter.net/) widgets for Windows: hardware monitoring, weather, now playing, a Valheim server card and a game launcher that finds installed games on its own. All cards share one look and one settings file.

Plus a **Pokémon events** widget: countdowns for current and upcoming events, Mystery Gift codes and ranked seasons across the Pokémon games you pick, from a shared list that updates itself daily.

## Screenshots

<table align="center">
  <tr>
    <td rowspan="3" valign="top"><img src="docs/screenshots/themes.gif" alt="GPU, network, CPU and drives cards cycling through the five colour themes" width="260"></td>
    <td><img src="docs/screenshots/valheim.png" alt="Valheim server card" width="340"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/nowplaying.png" alt="Now Playing card" width="340"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/weather.png" alt="Weather card" width="340"></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/screenshots/game-dock.png" alt="Game dock with two rows of game icons" width="479"></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/screenshots/pokemon-events.png" alt="Pokemon events widget with Pokopia, Legends: Z-A, Pokemon GO and TCG Pocket columns of event cards and countdowns" width="620"></td>
  </tr>
</table>

## Widgets

| Widget | Shows |
|---|---|
| **CPU** | Usage, package temperature, hottest core. Values turn amber and red past configurable thresholds. |
| **GPU** | Load, core and hot-spot temperature, VRAM use. |
| **Drives** | Temperature and used space for up to three drives. |
| **Network** | Download and upload speed on the active adapter. |
| **Weather** | Current conditions and a 3-day forecast from open-meteo.com. The background follows the actual sunrise, sunset, moon phase and weather. |
| **Now Playing** | Clock, date, and the track in Windows' media controls (Spotify, browsers, Media Player), with play/pause/skip. |
| **Links** | YouTube and Spotify shortcuts next to Now Playing. |
| **Valheim** | Status of a local Valheim dedicated server: online/offline, players, crossplay join code (click to copy). Start and stop buttons. |
| **Game Dock** | Every installed Steam, Battle.net and Epic game, rescanned every minute. A dot marks games that are running. |
| **Pokémon events** | Current and upcoming events for the Pokémon games you pick, each in its own column with the game's official logo and artwork. Countdowns, Mystery Gift codes (click to copy), progress bars and a glow on an event's last day. See [Pokémon events](#pokémon-events). |

Right-click any widget and choose **Theme** to switch all of them between Midnight, Sakura, Forest, Ocean and Mono.

## Requirements

| | |
|---|---|
| Windows 10 or 11 | |
| [Rainmeter](https://www.rainmeter.net/) 4.5 or later | |
| Windows PowerShell 5.1 | Included with Windows |
| [LibreHardwareMonitor](https://github.com/LibreHardwareMonitor/LibreHardwareMonitor/releases) | For the CPU, GPU and Drives cards |
| Steam, Battle.net, Epic Games Launcher | Optional, for the Game Dock |
| Valheim Dedicated Server (Steam) | Optional, for the Valheim card |
| Thunderstore Mod Manager | Optional, for the dock's modded Valheim launcher |

The weather data needs no API key.

## Install

### From a release

1. Install Rainmeter.
2. Download the latest `my_widgets_x.y.z.rmskin` from [Releases](https://github.com/Kayla-LeeJ/my_widgets/releases/latest) and open it.
3. Click **Install**. The Weather card loads automatically; load the others from **Manage** (see [Load the widgets](#load-the-widgets)).

Installing a newer `.rmskin` later keeps your `MyVariables.inc`.

### From source

```bash
git clone https://github.com/Kayla-LeeJ/my_widgets.git
```

Link the skin into Rainmeter's skins folder so the repo and your desktop stay the same files. In PowerShell, from the repo folder:

```powershell
New-Item -ItemType Junction -Path "$([Environment]::GetFolderPath('MyDocuments'))\Rainmeter\Skins\SystemMonitor" -Target "$PWD\SystemMonitor"
```

Copying the `SystemMonitor` folder into `Documents\Rainmeter\Skins` also works, but then needs repeating after each `git pull`.

## Setup

### LibreHardwareMonitor

1. Run LibreHardwareMonitor as administrator.
2. Enable **Options > Remote Web Server > Run** (port `8085`).
3. Enable **Options > Run On Windows Startup** and **Start Minimized**.

### Settings

Defaults live in `SystemMonitor/@Resources/Variables.inc`. Your own values go in `MyVariables.inc` in the same folder, which overrides the defaults and is ignored by git, so your location and hardware stay out of the repo.

The setup script fills it in:

```powershell
powershell -ExecutionPolicy Bypass -File .\Setup.ps1
```

It reads your CPU, GPU and drive sensor IDs from LibreHardwareMonitor, matches drives to their letters, looks up coordinates for a city you enter, saves everything to `MyVariables.inc` and refreshes Rainmeter.

| Option | |
|---|---|
| `-WhatIf` | Show the changes without saving |
| `-City "Tokyo"` | Skip the city prompt |
| `-Units fahrenheit` | Temperature units for the weather card |
| `-Pokemon` / `-SkipPokemon` | Set up the [Pokémon events](#pokémon-events) widget without asking, or skip it |

Other settings you may want to override in `MyVariables.inc` (under a `[Variables]` line):

| Setting | Default | |
|---|---|---|
| `Theme` | `Midnight` | Also set by the right-click menu |
| `DockColumns` | `9` | Game Dock icons per row |
| `DockHide` | *(empty)* | Games to leave out, by name or Steam app ID: `Outlast,Wallpaper Engine` |
| `CpuWarm`, `CpuHot`, ... | | Temperature thresholds, see the Thresholds section of `Variables.inc` |

### Load the widgets

Right-click the Rainmeter tray icon, open **Manage**, expand **SystemMonitor**, and load each widget. Drag them into place.

## Pokémon events

A separate widget in [`PokemonEvents`](PokemonEvents): a small PowerShell window, not a Rainmeter skin, that sits on the desktop the same way (Win+D leaves it in place). It isn't in the `.rmskin`, so get it from source.

**Start it** with the setup script, which also adds it to Windows startup:

```powershell
powershell -ExecutionPolicy Bypass -File .\Setup.ps1 -Pokemon
```

or on its own:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File .\PokemonEvents\widget.ps1
```

**Pick your games** in the window that opens the first time: Pokopia, Legends: Z-A, Scarlet & Violet, Champions, HOME, UNITE, GO, TCG Pocket, Sleep, Masters EX, the World Championships and the Trading Card Game. You can also switch off event types you don't care about (Spotlight Hours, Ranked, ...). Right-click the widget and choose **Choose games & event types** to change them later.

On a card: hover for an **x** that hides that event (e.g. a gift you've claimed; **Hidden events** in the right-click menu brings it back). Drag to move, drag an edge to resize; more games than fit side by side wrap onto more rows.

**Where the events come from.** A [GitHub Action](.github/workflows/pokemon-feed.yml) runs Claude once a day with the instructions in [`feed-task.md`](PokemonEvents/feed-task.md). It researches every game, the list is checked by [`Test-Feed.ps1`](PokemonEvents/Test-Feed.ps1) and committed as [`PokemonEvents/feed/events.json`](PokemonEvents/feed/events.json). Each widget downloads that file about once an hour (and from **Reload list**), so there is nothing to set up. Events that follow your own clock, like Pokopia events or GO Community Days, are stored without a time zone and shown in yours.

Your picks and the widget's position are saved next to it in `settings.json` and `state.json`, which aren't committed.

| `settings.json` | |
|---|---|
| `games`, `hiddenKinds` | Written by the game picker |
| `feed` | `false` stops downloading the shared list, for when something else writes `events.json` next to the widget (for example your own Claude scheduled task following `feed-task.md`) |
| `feedUrl` | Download a different list, e.g. from your fork |

**Running the feed in a fork:** add a `CLAUDE_CODE_OAUTH_TOKEN` secret (from `claude setup-token`) and run **Pokemon events feed** from the Actions tab once. Point your widgets at your copy with `feedUrl`.

**Adding a game:** add it to `$script:Catalog` in `widget.ps1` and to the catalog in `feed-task.md` with the same id. Its logo and background go in `PokemonEvents/art/brand` as `<id>-logo.png` and `<id>-bg.jpg`; without them the widget draws a title and a plain sky.

## Game Dock

`ScanGames.ps1` runs every 60 seconds. It reads Steam's library manifests, Battle.net's uninstall entries and Epic's install manifests, and rewrites `Dock/Games.inc` only when the list of games changes. Icons come from Steam's CDN or from the game's executable and are cached in `@Resources/Icons/auto`. Both are generated per PC and not committed.

To give a game a custom icon, launch command or badge, add it to the `$custom` table at the top of [`ScanGames.ps1`](SystemMonitor/@Resources/ScanGames.ps1).

## Themes

Themes are files in [`SystemMonitor/@Resources/Themes`](SystemMonitor/@Resources/Themes) that set ten colour variables. To add one, copy an existing file, change the colours (`R,G,B` or `R,G,B,alpha`) and set `Theme=YourTheme` in `MyVariables.inc`. To list it in the right-click menu, add a `ContextTitle`/`ContextAction` pair in `Common.inc`, `Dock/Dock.ini` and `Links/Links.ini`.

## Repository layout

```text
Setup.ps1                     setup script
tools/Build-Rmskin.ps1        builds the .rmskin installer
tools/RMSKIN.bmp              installer header image
.github/workflows/            checks on push, release on tag, Claude GitHub App
docs/                         banner and screenshots
SystemMonitor/                the Rainmeter skin
├── @Resources/
│   ├── Variables.inc         defaults
│   ├── MyVariables.inc       your settings (not committed)
│   ├── Themes/               colour themes
│   ├── Common.inc, Helper.inc, LHM.inc
│   ├── DeskHelper.ps1        local helper for Now Playing and the Valheim card (port 8086)
│   ├── ScanGames.ps1         game detection for the dock
│   ├── StartValheim.ps1      starts Valheim with a Thunderstore profile
│   ├── StopValheimServer.ps1 stops the server cleanly so the world is saved
│   ├── Weather.lua, Helpers.lua
│   └── Icons/, Images/
├── CPU/ GPU/ Drives/ Network/
├── Weather/ NowPlaying/ Links/
├── Valheim/
└── Dock/
PokemonEvents/                the Pokémon events widget (not part of the .rmskin)
├── widget.ps1                the widget, its game picker and the game catalog
├── feed/events.json          the shared event list (updated daily by the workflow)
├── feed-task.md              what Claude does to update it
├── Test-Feed.ps1             checks the list before it's committed
└── art/brand/                each game's official logo and background
```

## Troubleshooting

**CPU, GPU or Drives cards are empty.** LibreHardwareMonitor isn't running or its web server is off. If <http://localhost:8085> doesn't load, the widgets can't read it either. If it loads, run `Setup.ps1` to refresh the sensor IDs.

**Now Playing doesn't update.** The card talks to `DeskHelper.ps1` on port 8086. Refresh the Now Playing skin to restart it, and check nothing else uses that port.

**The Valheim card never shows players or a join code.** The server needs to write a log: add `-logFile` to its `start_headless_server.bat`.

**The Pokémon widget's "Updated ... ago" turns orange.** The shared list is more than two days old: check the latest **Pokemon events feed** run in the Actions tab. The widget keeps showing the last list it downloaded.

**A game is missing from the dock.** The dock rescans every minute, and Steam games appear once fully downloaded. Check `DockHide` if a game should be there but isn't.

## Releasing

```bash
git tag v1.1.0
```

```bash
git push origin v1.1.0
```

The Release workflow builds `my_widgets_1.1.0.rmskin` and publishes it on the Releases page. To build locally: `.\tools\Build-Rmskin.ps1 -Version 1.1.0` (output in `dist\`).

## License

[MIT](LICENSE). Game logos and artwork (in `SystemMonitor/@Resources/Icons` and `Images`, `PokemonEvents/art/brand`, and the icons and Pokémon pictures the widgets download) belong to their respective owners, such as Blizzard Entertainment, Iron Gate, Lazy Bear Games, and The Pokémon Company, Nintendo and their partners, and are not covered by the MIT license. Pokémon pictures come from the [PokeAPI sprites](https://github.com/PokeAPI/sprites) collection.

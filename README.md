# Map Search

A searchable view over the map pool of the current server or channel in ManiaPlanet 4 (Trackmania 2), built as an Openplanet plugin for players and mappers who need to find a map without scrolling the game dialog.

![ManiaPlanet 4](https://img.shields.io/badge/ManiaPlanet-4-informational)
![Openplanet 1.29](https://img.shields.io/badge/Openplanet-1.29-informational)
![Status: v0.1.6-dev](https://img.shields.io/badge/status-v0.1.5--dev-yellow)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

![Map Search quick panel over the SELECT NEXT MAP dialog](docs/img/window-server.webp)

**Install:** copy the `map-search-dev` folder into `Openplanet4\Plugins`, enable developer mode, then press <kbd>Alt</kbd>+<kbd>M</kbd> in game. Details in [Quick start](#quick-start).

> [!WARNING]
> Development build `v0.1.6-dev`: it is **not** on the official Openplanet plugin list, and unsigned plugin folders require developer mode in Openplanet. Requirements: ManiaPlanet 4 and Openplanet 1.29.

[Features](#features) | [Quick start](#quick-start) | [How it works](#how-it-works) | [Usage](#usage) | [Settings](#settings) | [Known limitations](#known-limitations) | [Technical reference](#technical-reference) | [Architecture](#architecture) | [Contributing](#contributing) | [License](#license)

## Features

- **Two separate sources.** `SERVER PLAYLIST` never reads the local map folder; `LOCAL MAP POOL` never pretends to be the server list.
- **Search as you type.** Case-insensitive over name, UID and author, with pre-lowered keys and a cached filter; only visible rows are drawn (`UI::ListClipper`), so 400 maps cost the same as 10.
- **Favourites.** Star a map from any source, filter with `Favourites only`, and keep the set across sessions in `map-search-favourites.json`.
- **Page scan and auto-scan.** `Scan pages` walks every page of the open dialog and caches it per channel; auto-scan does it once per opened dialog (on by default).
- **Vote set and Vote jump.** Opens the map's page, selects the cell, then presses the dialog's own `ButtonOk` (set next map) or `ButtonJumpNow` (jump to map); every click is logged.
- **Google Sheet import.** `Import sheet` loads a shared Google Sheet as CSV into the pool and caches it for the session; `Reload sheet` downloads again.
- **Compact mode and Cover dialog.** Hide the details card for a full-width list, or pin the window over `SELECT NEXT MAP`; cover mode restores the previous geometry on exit.
- **Four themes.** Classic, Dashboard (default), Galaxy and Custom, with Galaxy opacity sliders and Custom button colour pickers.
- **Keyboard navigation.** Arrows move the selection, <kbd>Enter</kbd> votes, <kbd>Ctrl</kbd>+<kbd>F</kbd> focuses search, and the hotkeys are configurable.
- **About & Support.** A small window with the version, author and GitHub, Discord and Donate buttons.

## Quick start

1. Install **Openplanet 1.29** for ManiaPlanet 4.
2. Copy the `map-search-dev` folder into `Openplanet4\Plugins`.
3. Enable developer mode (unsigned plugin folders need it) and start the game.
4. Open the window from `Openplanet -> Map Search` or press <kbd>Alt</kbd>+<kbd>M</kbd>. Press <kbd>Alt</kbd>+<kbd>V</kbd> to open the in-game `SELECT NEXT MAP` dialog.

## How it works

There are two modes and they are deliberately not mixed: a local map folder and a server playlist look identical once merged, so the window always says which one it shows.

### Server playlist

Reads `CGameCtnApp.Network`, downcasts `ServerInfo` to `CGameCtnNetServerInfo` and lists `ChallengeNames`, the names the connected server announces. `NbChallenges` is the server's own counter. It never reads the local map folder: if the server announces no names, the window says so instead of falling back silently.

### Local map pool

Reads `CGameCtnApp.ChallengeInfos`: every map this machine can load, with `NameForUi` / `Name`, `MapUid` and `AuthorNickName`. It is not the server playlist, even when it has hundreds of entries.

Both modes also merge the optional extra list file and the Google Sheet rows already imported this session; the details card names the source of each entry.

| Mode | Data source | What it returns | Limitations |
|---|---|---|---|
| `SERVER PLAYLIST` | Server info (`ChallengeNames`) and the open dialog | The announced playlist, plus pages scanned from `SELECT NEXT MAP` | Channels often announce nothing |
| `LOCAL MAP POOL` | `ChallengeInfos` | Every installed map | Not the server playlist |

### The SELECT NEXT MAP dialog

Optional and server mode only (`Read page`, off by default). The dialog is a control tree: `CGameMenuFrame` -> `FrameList` -> `CControlPager` (page counter "1 / 10") -> `CControlListCard` (one `CControlFrame` per map cell with name, author and environment labels). The plugin reads the visible page and finds map cells by structure, not by translated captions.

`Scan pages` walks every page by setting `CControlListCard.CurrentPage` (the only write) and restores the original page afterwards. The result is cached per channel, in memory. `Close dialog` calls the menu's own Back action, the same as ESC. If the plugin opened the dialog itself with <kbd>Alt</kbd>+<kbd>V</kbd>, it closes it again after a completed scan.

> [!NOTE]
> The scan cache is per session and lives in memory only. Nothing is written to disk, so after a restart one `Scan pages` rebuilds it.

The plugin logs one `[mapsearch] net ...` line when the connection state changes, and with `Debug logging` one scan summary line whenever the result changes.

![Map Search in local map pool mode](docs/img/window-local.png)

## Usage

1. Join a server, or stay in the editor for the local pool.
2. Press <kbd>Alt</kbd>+<kbd>M</kbd> to show the window, then pick `SERVER PLAYLIST` or `LOCAL MAP POOL`.
3. Type in the search field (<kbd>Ctrl</kbd>+<kbd>F</kbd> focuses it). The list narrows by name, UID or author; the counter shows matches over all maps.
4. Open `SELECT NEXT MAP` (<kbd>Alt</kbd>+<kbd>V</kbd>) and press `Scan pages` once for the channel. Auto-scan does this for you when it is on and the dialog has several pages.
5. Select a row and check the details card: author, source and UID. The split between list and details is drag-adjustable.
6. Press `Vote set` to make the map the next one, or `Vote jump` to jump to it.
7. Keep a map with `Favourite`, or share it with `Copy name` / `Copy UID`.

![Details card with vote actions](docs/img/details-vote.png)

| Shortcut | Action |
|---|---|
| <kbd>Alt</kbd>+<kbd>M</kbd> | Show or hide the window (second key configurable) |
| <kbd>Alt</kbd>+<kbd>V</kbd> | Open `SELECT NEXT MAP` (second key configurable) |
| <kbd>Ctrl</kbd>+<kbd>F</kbd> | Focus the search field |
| <kbd>Up</kbd> / <kbd>Down</kbd> | Move the selection |
| <kbd>Enter</kbd> | Vote set next map for the selection |
| Double-click | Same as <kbd>Enter</kbd> |

> [!WARNING]
> Voting goes through the game dialog: the plugin clicks the dialog's own controls, and any confirmation the game shows is yours to accept.

## Settings

All settings live in `Openplanet -> Settings -> Plugins -> Map Search`, grouped into General, Sources, Controls, Appearance, Advanced and About.

| Setting | Default | Description |
|---|---|---|
| UI Theme | Dashboard | Skin: Classic, Dashboard, Galaxy or Custom. |
| Glass Opacity | 0.45 | Galaxy only: window tint strength (0.15 - 0.80). |
| Button opacity | 0.14 | Galaxy only: frost strength of buttons, tabs and rows (0.05 - 0.60). |
| Button colour | 0.11, 0.11, 0.13 | Black only: button and row base colour. |
| Button hover colour | 0.17, 0.17, 0.20 | Black only: hover colour. |
| Button active colour | 0.22, 0.22, 0.26 | Black only: pressed colour. |
| Button text colour | 0.93, 0.93, 0.95 | Black only: main text colour. |
| Name colours | on | Draw the ManiaPlanet colour codes in map names; off shows plain text. |
| Compact list | off | Hide the details card and move the actions to one row under the list. Also in the toolbar. |
| Show window | off | Show the Map Search window. Also from the Openplanet menu. |
| Open on start | off | Open the window when the plugin loads. |
| Block Outside Background | off | Open the window as a modal popup that blocks clicks outside it. |
| Auto-scan the map dialog | on | Scan every page once when a multi-page `SELECT NEXT MAP` dialog opens. |
| Cover the map dialog | off | Open the window on top of `SELECT NEXT MAP`, sized to cover it. |
| Toggle window key | M | Alt + key shows or hides the window. |
| Open map dialog key | V | Alt + key opens `SELECT NEXT MAP`. |
| Map source | ServerPlaylist | Server playlist or local map pool, picked from the dropdown. The tabs switch it too. |
| Read the open map dialog too | on | Server mode: add the visible dialog page to the list (toolbar `Read page`). On by default because channels often announce an empty server list. |
| Extra map list file | empty | File in the plugin storage folder with one map name per line; `#` starts a comment. |
| Google Sheet URL | empty | Link used by `Import sheet`. Edit, export and gviz links are accepted; the sheet must be shared with "Anyone with the link". |
| Sheet column | 0 | 0 = use the `Map name` header or the first non-empty cell; 1 or more = that column (1 = first). |
| Debug logging | off | Log a scan summary whenever the result changes. |
| Show advanced settings | off | Show developer tools such as `Dump dialog`. |
| About & Support window | off | Show the About window with version, author and support links. |
| Block Outside Background (About) | off | Open the About window as a modal popup. |
| GitHub URL | https://github.com/tomekdot | Target of the `Open GitHub` button; empty disables it. |
| Discord URL | https://discord.me/pursuit | Target of the `Open Discord` button. |
| Donate URL | https://www.paypal.me/tomekdot | Target of the `Donate` button. |

## Known limitations

- **Voting goes through the game dialog.** The plugin clicks the dialog's own map cell and action buttons; it cannot skip the dialog. Confirm the game's dialog if one appears.
- **The channel playlist only exists in the dialog.** Channels do not announce their map list (`ChallengeNames` is empty), so the dialog has to be open once for a scan. Workaround: open `SELECT NEXT MAP`, then `Scan pages`.
- **Authors are only known for the map highlighted in the game.** The dialog does not expose an author per row, so the AUTHOR column appears only when a source (local pool, server info, scan cache) has one.
- **The scan cache is per session.** It is not written to disk, so it starts over after a restart. Workaround: rescan once.
- **A vote needs the map's page.** The page is looked up in the scan cache or on the open dialog page; otherwise `Vote set` and `Vote jump` refuse. Workaround: `Scan pages` first.
- **Favourites are keyed by the cleaned map name.** Renaming a map loses its star. Workaround: favourite it again.
- **No backend copy of the server list exists yet.** Everything is read from the game. The model is source-agnostic (`g_entries`), so a web source can be added without touching the UI.
- **The Google Sheet import is session-only.** One download per URL per session, nothing persisted. Workaround: `Reload sheet` after a restart.

## Technical reference

<details>
<summary>Game API paths (for developers)</summary>

**Server playlist**

| Path | Type |
|---|---|
| `CGameCtnApp.Network` | `CGameCtnNetwork@` |
| `CGameCtnNetwork.ServerInfo` | `CGameNetServerInfo@` (downcast to `CGameCtnNetServerInfo`) |
| `CGameCtnNetServerInfo.ChallengeNames` | `MwFastBuffer<wstring>` - the list the connected server announces |
| `CGameCtnNetServerInfo.NbChallenges` | `uint` - the server's own counter |

`MwFastBuffer` is a value type: check `.Length`, index with `[i]`, never null-check the buffer.

**Local map pool**

| Path | Type |
|---|---|
| `CGameCtnApp.ChallengeInfos` | `MwFastBuffer<CGameCtnChallengeInfo@>` |
| `CGameCtnChallengeInfo.NameForUi` / `Name` | `wstring` (read-only) |
| `CGameCtnChallengeInfo.MapUid` / `AuthorNickName` | `string` / `wstring` (read-only) |

**The open SELECT NEXT MAP dialog**

| Path | Type |
|---|---|
| `CGameCtnApp.ActiveMenus` | `MwFastBuffer<CGameMenu@>` |
| `CGameCtnApp.Switcher.ModuleStack` | modules; one of them may be `CGameCtnMenus` |
| `CGameManiaPlanet.MenuManager` | cast to `CGameCtnMenus` - the primary way to reach the menu module |
| `CGameCtnMenus.InGameDialogs` / `Dialogs` / `SystemDialogs` / `Menus` | `CGameMenu@` |
| `CGameMenu.CurrentFrame` | `CGameMenuFrame@` |
| `CGameMenuFrame` (a `CControlContainer`) | `Childs: MwFastArray<CControlBase@>` |
| `CControlBase.Nod` | `CMwNod@` - `IdName` is the Gbx control id (`FrameList`, `LabelMapName`, `LabelAuthor`, `ButtonOk`, `ButtonJumpNow`, `ButtonCancel`, ...) |
| `CControlListItem` (`Str1..Str7`) | per-item data attached through `Nod` |
| `CControlPager.LabelPageCounter` | `CControlLabel@` - the "1 / 10" counter |
| `CControlListCard.CurrentPage` | `uint` - the only field the plugin writes (the original page is restored) |
| `CGameCtnMenus.SelectedChallengeInfo` | `CGameCtnChallengeInfo@` - read-only, used to verify a vote selection |
| `CPlugTree` / `CPlugTreeGenText.Text` | the map cells are a Gbx scene, so their text lives in scene generators |

Server mode only, off by default. It reads the visible page of `SELECT NEXT MAP`, so it can never be the whole playlist.

</details>

## Architecture

| File | Responsibility |
|---|---|
| `src/Main.as` | Entry points, menu items, hotkeys, 3 s refresh timer, dialog opener and unwind, cover mode, dev reload marker |
| `src/Config.as` | All settings (`S_*`), grouped into Openplanet settings categories |
| `src/Maps.as` | `MapEntry` model, dedupe, `RefreshAll()` orchestration, search state and the cached filter |
| `src/NativeMaps.as` | Source adapters (server, local pool, list file), control-tree walk, page scan, channel cache, ManiaPlanet text-code stripping, debug dump |
| `src/Favourites.as` | Favourite set persisted to `map-search-favourites.json` and the session-only `Favourites only` flag |
| `src/Sheet.as` | Google Sheets URL normalization, CSV parser and the per-session sheet cache |
| `src/Theme.as` | `ThemePalette` for the four themes, spacing and typography tokens, shared widgets |
| `src/Vote.as` | The vote adapter - the only code that calls `OnAction()` on game controls |
| `src/UI.as` | Window layout, results list, details card, compact actions, keyboard navigation, auto-scan, About window |

## Contributing

- English for code, comments, UI strings and docs. ASCII only in `.as` sources and this README.
- The plugin never writes memory offsets and never synthesizes input. It only pages the dialog list card (restoring the original page) and clicks the dialog's own controls during a vote.
- ManiaPlanet colour/style codes (`$i`, `$o`, `$fff`, ...) are stripped before matching and kept only for the coloured details card.
- During development, drop a `.agent-reload` file into the plugin folder and `AgentReloadLoop` reloads the plugin.
- To report a bug, include the ManiaPlanet and Openplanet versions, the steps to reproduce, and the `[mapsearch]` lines from `Openplanet.log`. Use `Open GitHub` or `Open Discord` in `About & Support` (the URLs are configurable in Settings -> About).

## License

MIT - see `LICENSE`.

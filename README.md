# Map Search

A searchable view over the **map pool of the current server or channel** in ManiaPlanet (MP4 / Trackmania 2), built as an Openplanet plugin.

Status: **v0.1.0-dev.** It reads the map list of the current server or channel, searches it, copies names/UIDs, and can open the map's page in the game dialog and cast the vote that is already on screen. It is a dev build and is **not** on the official Openplanet plugin list.

Requirements: **ManiaPlanet 4** (Trackmania 2 / MP4) and **Openplanet 1.29** with developer mode enabled for unsigned plugins.

---

## Where the list comes from

Two modes, deliberately **not** mixed, because a local map folder and a server playlist look identical once merged:

### Mode 1: `Server playlist`

| Path | Type |
|---|---|
| `CGameCtnApp.Network` | `CGameCtnNetwork@` |
| `CGameCtnNetwork.ServerInfo` | `CGameNetServerInfo@` (downcast below) |
| `CGameCtnNetServerInfo.ChallengeNames` | `MwFastBuffer<wstring>` - the list the connected server announces |
| `CGameCtnNetServerInfo.NbChallenges` | `uint` - the server's own counter |

Never reads the local map folder. If the server announces no names, the window says so instead of falling back silently.

### Mode 2: `Local map pool`

| Path | Type |
|---|---|
| `CGameCtnApp.ChallengeInfos` | `MwFastBuffer<CGameCtnChallengeInfo@>` |
| `CGameCtnChallengeInfo.NameForUi` / `Name` | `wstring` (read-only) |
| `CGameCtnChallengeInfo.MapUid` / `AuthorNickName` | `string` / `wstring` (read-only) |

This is every map this machine can load. It is **not** the server playlist, even when it has hundreds of entries, so it is a separate mode.

### Optional: the open map dialog

| Path | Type |
|---|---|
| `CGameCtnApp.ActiveMenus` | `MwFastBuffer<CGameMenu@>` |
| `CGameCtnApp.Switcher.ModuleStack` | modules; one of them is `CGameCtnMenus` |
| `CGameCtnMenus.InGameDialogs` / `Dialogs` / `SystemDialogs` / `Menus` | `CGameMenu@` |
| `CGameMenu.CurrentFrame` | `CGameMenuFrame@` |
| `CGameMenuFrame` (a `CControlContainer`) | `Childs: MwFastArray<CControlBase@>` |
| `CControlBase.Nod` | `CMwNod@` - `IdName` is the Gbx control id (`FrameList`, `LabelMapName`, ...) |
| `CControlListItem` (`Str1..Str7`) | per-item data attached through `Nod` |
| `CPlugTree` / `CPlugTreeGenText.Text` | the map cells are a Gbx scene, so their text lives in scene generators |

Server mode only, off by default. It reads the **visible page** of `SELECT NEXT MAP`, so it can never be the whole playlist.

## What works now

- Two separate modes: server playlist (pure server data) and local map pool.
- Case-insensitive search over name, UID and author, with pre-lowered keys and a cached filtered list.
- Only the visible rows are drawn (`UI::ListClipper`), so a 400 map list costs the same as a 10 map list.
- `Scan pages` walks every page of the open `SELECT NEXT MAP` dialog and caches the result per server for the session.
- `Vote` opens the map's page, selects the map cell and presses the OK action, with one log line per click.
- `Copy name` and `Copy UID`.
- Optional offline list: set *Extra map list file* (e.g. `map-list.txt`) in the plugin settings, one map name per line.
- Hotkeys: `Alt+M` toggles the window, `Alt+V` opens the in-game map dialog (both configurable).
- One `[mapsearch] net ...` log line whenever the connection state changes, and a debug line when *Debug logging* is on (only when the result changes).

## Known limitations

- **Voting goes through the game dialog.** It opens the map's page, clicks the map cell and the `ButtonOk` action. It never touches `ButtonCancel` or `ButtonJumpNow`, and the game's own confirmation is left to the player.
- **The channel playlist only exists in the dialog.** Channels do not announce their map list to the client (`ChallengeNames` is empty), so the dialog has to be open once for a scan.
- **Authors are only known for the map highlighted in the game.** The dialog does not expose an author per row, so the AUTHOR column appears only when a source (local pool, server info, scan cache) has one.
- **The scan cache is per session.** It is not written to disk, so it starts over after a restart.
- **A backend copy of the server list** does not exist yet. The model is source-agnostic (`g_entries`), so a web source can be added without touching the UI.

## Installing

1. Install **Openplanet 1.29** for ManiaPlanet 4.
2. Copy the `map-search-dev` folder into `Openplanet4\Plugins`.
3. Enable developer mode (unsigned plugin folders need it) and start the game.
4. Open the window from **Openplanet -> Map Search** or with `Alt+M`.

## Architecture

| File | Responsibility |
|---|---|
| `src/Main.as` | Entry points, menu item, refresh timer, dev reload marker |
| `src/Config.as` | Settings (`S_*`) |
| `src/Maps.as` | Map model (`MapEntry`), dedupe, search state |
| `src/NativeMaps.as` | Source adapters, dialog and page scan, ManiaPlanet text-code stripping |
| `src/Theme.as` | `ThemePalette` (Classic / Dashboard / Glass / Black) and shared widgets |
| `src/Vote.as` | Vote adapter - the only code that calls `OnAction()` |
| `src/UI.as` | Window layout |

## License

MIT - see `LICENSE`.

## Notes

- Code, comments and UI strings are English. ASCII only in `.as` sources.
- The plugin never writes memory offsets and never synthesizes input.
- ManiaPlanet colour/style codes (`$i`, `$o`, `$fff`, ...) are stripped before matching.

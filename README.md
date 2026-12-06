# Map Search

A searchable view over the **map pool of the current server or channel** in ManiaPlanet (MP4 / Trackmania 2), built as an Openplanet plugin.

Status: **v0.1.0-dev - read-only.** The window lists and filters maps and copies names/UIDs. It does **not** vote or click for you yet.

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
- `Copy name` and `Copy UID`.
- Optional offline list: set *Extra map list file* (e.g. `map-list.txt`) in the plugin settings, one map name per line.
- One `[mapsearch] net ...` log line whenever the connection state changes, and a debug line when *Debug logging* is on (only when the result changes).

## What is not done yet

- **Voting is implemented but not yet verified in game.** `Vote.as` opens the map's page, clicks the map cell button, then clicks the `ButtonOk` action. The two clicks and their outcome are logged. It never touches `ButtonCancel` or `ButtonJumpNow`.
- **Reading every page of the dialog.** `Scan pages` walks all pages of the list card and caches the result per server for the session. It is not written to disk, so it starts over after a restart.
- **A backend copy of the server list.** The model is source-agnostic (`g_entries`), so a web source can be added without touching the UI.

## Installing

Copy the `map-search-dev` folder into `Openplanet4/Plugins`, load a signature mode that allows unsigned folders (Developer), then open the window from **Openplanet -> Map Search**.

## Architecture

| File | Responsibility |
|---|---|
| `src/Main.as` | Entry points, menu item, refresh timer, dev reload marker |
| `src/Config.as` | Settings (`S_*`) |
| `src/Maps.as` | Map model (`MapEntry`), dedupe, search state |
| `src/NativeMaps.as` | Read-only source adapters + ManiaPlanet text-code stripping |
| `src/UI.as` | Window layout |

## Notes

- Code, comments and UI strings are English. ASCII only in `.as` sources.
- The plugin never writes memory offsets and never synthesizes input.
- ManiaPlanet colour/style codes (`$i`, `$o`, `$fff`, ...) are stripped before matching.

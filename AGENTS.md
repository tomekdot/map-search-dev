# Map Search - project rules

Openplanet plugin for **ManiaPlanet 4 (MP4 / Trackmania 2)**, Openplanet 1.29.x,
AngelScript. Sibling projects: `goaladvent-dev`, `event-calendar-dev`.

## Hard constraints (this build)

- No global `I2S()`; use `tostring(int)`.
- No `UI::TextColored()`; use `UI::PushStyleColor(UI::Col::Text, ...)`.
- No char literals (`'-'`); use byte values.
- No fixed-size local array initializers; use `array<T>()`.
- No `UI::IsItemHovered()`, no `UI::CalcTextSize()` (use `UI::MeasureString`).
- **No `&inout` on primitive types** (`int`, `uint`, `bool`, `float`, ...).
  This build rejects it: "Only object types that support object handles can use
  &inout. Use &in or &out instead". Use a module-level counter or return a value.
  `&in` on strings is fine; `&inout` on arrays works.
- `MwFastBuffer` / `MwFastArray` are **value types**: bound-check `.Length`,
  never null-check the buffer. Index with `[i]`.
- `Json::Value` must be coerced to `string` after a type check.
- English for code, comments, UI strings and docs. ASCII only in `src/*.as`.

## Safety rules

- **Read-only except narrow writes.** The plugin may set
  `CControlListCard.CurrentPage` to walk pages (the original page is restored).
  `OnAction()` is allowed only in `Vote.as` (the map cell button, `ButtonOk`,
  `ButtonJumpNow`), in the opener's `ClickVerifiedGoToMapAction()` in
  `Main.as` for the verified `CallVote go to map` action, and on the map
  dialog pager's own `ArrowPrev`/`ArrowNext` buttons in `NativeMaps.as` for
  page walking (the list card reports one page, so the pager arrows are the
  only working page control; one click per rendered page, every click logged).
  Never on Cancel or on an unverified control. The opener may click that one
  control only after the live `CGameControlCardGeneric` entry string
  (`StrInt1`) was matched, one click per control, and it must abort when the
  expected control is missing. The vote actions are the player's own choices,
  requested from the window with the map already verified. Every click is
  logged.
- Closing a dialog is allowed only through the menu's own `Back()` action
  (the same action as ESC, i.e. `ButtonCancel` for the map dialog), and only
  while the frame identity check proves it is the frame the plugin opened or
  tracks. Never call generic validate/yes handlers.
- `CGameMenu.CurrentFocusedControl` is **read-only** in this build
  (`c:1` in `Openplanet4.json`). Assigning to it does not compile, so there is
  no "focus this map" action; do not re-add one.
- Never hardcode memory offsets. This plugin does not use `Dev::` at all.
- Never kill `ManiaPlanet.exe` during a live play session. Edit `.as` files, then
  write `.agent-reload` and let `AgentReloadLoop` reload the plugin.
- A brand-new plugin folder is only picked up when Openplanet scans the Plugins
  folder, which happens on game start. Reloading a *new* folder at runtime would
  need `Meta::LoadPlugin`, which no loaded plugin calls - ask for a game restart
  instead of hot-loading it.

## API ground truth

Verify every native and class member against:

- `%OPENPLANET_HOME%\OpenplanetCore.json` - `UI::`, `IO::`, `Text::`,
  `Time::`, `Meta::`, `MwFastBuffer`/`MwFastArray` behaviours.
- `%OPENPLANET_HOME%\Openplanet4.json` - game classes under
  `ns.Game` and `ns.Control` (walk the `p` parent chain for inherited members).

The live dialog tree is described in `README.md`. If a member disappears after a
game update, check the JSON before changing the code.

## Verification

AngelScript has no offline compiler. After edits:

1. Static pass: brace balance, ASCII check, and every `X.Member` against the JSON.
2. Write `.agent-reload`, wait, then grep `Openplanet.log` for the exact
   `Loaded plugin 'map-search-dev'` line and for `ERR :`.
3. A clean load only proves compilation. Confirm the window actually lists maps
   while the **SELECT NEXT MAP** dialog is open (the debug line prints
   `dialog=... live=...` when `S_Debug` is on).

## Repository conventions

- Conventional Commits, English body, `Version:` line when the version changes.
- Version lives in `info.toml` and `README.md`; bump both together.
- Git identity is the global `tomekdot` / GitHub noreply address.

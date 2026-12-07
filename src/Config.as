// Map Search - ManiaPlanet 4 / Openplanet 1.29
// A searchable view over the map pool of the current server or channel.
// Code, comments and UI strings are English by project convention.
//
// Every setting carries a category, so Openplanet renders the settings tab
// bar: General, Sources, Controls, Appearance, Advanced, About.

// --- General --------------------------------------------------------------

[Setting category="General" name="Show window" description="Show the Map Search window. Also toggleable from the Openplanet menu."]
bool S_ShowWindow = false;

[Setting category="General" name="Show in main menu" description="Add a Map Search entry to Openplanet's main menu bar, like Event Calendar does. Off keeps it in the Openplanet menu only."]
bool S_ShowInMainMenu = true;

[Setting category="General" name="Open on start" description="Open the Map Search window when the plugin loads."]
bool S_ShowOnStart = false;

[Setting category="General" name="Block Outside Background" description="Open the Map Search window as a modal popup that blocks clicks outside it."]
bool S_BlockOutsideBackground = false;

[Setting category="General" name="Cover the map dialog" description="When the SELECT NEXT MAP dialog appears, open the Map Search window on top of it, sized to cover it. Leaving cover mode restores the previous window size and position. Independent of Block Outside Background."]
bool S_CoverDialog = false;

// --- Sources --------------------------------------------------------------

// Two separate sources, never mixed. The radio buttons in the window switch
// between them and persist the choice here.
//   MapSource::ServerPlaylist - CGameCtnNetServerInfo.ChallengeNames, the list
//                               the connected server announces. Pure server data.
//   MapSource::LocalMapPool    - CGameCtnApp.ChallengeInfos, every map this
//                               machine can load. Useful offline or in the editor.
enum MapSource { ServerPlaylist = 0, LocalMapPool = 1 }

[Setting category="Sources" name="Map source" description="Server playlist: only the maps the connected server announces. Local map pool: every map installed on this machine. Switch it with the radio buttons in the window."]
MapSource S_SourceMode = MapSource::ServerPlaylist;

[Setting category="Sources" name="Read the open map dialog too" description="Server mode only: also read map names from the open SELECT NEXT MAP dialog. On by default, because channels often announce an empty ServerInfo list."]
bool S_UseDialogScan = true;

[Setting category="Sources" name="Auto-scan the map dialog" description="When the SELECT NEXT MAP dialog opens on a multi-page list, scan every page once automatically. Turn off to scan only when you press Scan pages."]
bool S_AutoScanDialog = true;

[Setting category="Sources" name="Extra map list file" description="Optional file in the plugin storage folder with one map name per line. Leave empty to disable."]
string S_MapListFile = "";

[Setting category="Sources" name="Google Sheet URL" description="Google Sheets link used by Import sheet. Edit, export and gviz links are all accepted and normalized to the CSV endpoint. The sheet must be shared with 'Anyone with the link'."]
string S_SheetUrl = "";

[Setting category="Sources" name="Sheet column" description="0 = auto: use the 'Map name' header when the sheet has one, otherwise the first non-empty cell. 1 or more = that column number (1 = first column), which wins over the header detection." min=0 max=40]
int S_SheetColumn = 0;

// --- Controls -------------------------------------------------------------

// The modifier is fixed (Alt); the dropdown picks the second key.
// Both hotkeys are ignored while a text field has keyboard focus.
[Setting category="Controls" name="Toggle window key" description="Alt + this key shows or hides the Map Search window. Default: Alt+M."]
UI::Key S_ToggleWindowKey = UI::Key::M;

[Setting category="Controls" name="Open map dialog key" description="Alt + this key opens the in-game SELECT NEXT MAP dialog. Default: Alt+V."]
UI::Key S_OpenDialogKey = UI::Key::V;

// --- Appearance -----------------------------------------------------------

// One dropdown selects the whole skin, like goaladvent-dev: there is no
// separate "galaxy on" toggle.
//   Classic   - stock Openplanet look.
//   Dashboard - dark matte shell (default).
//   Galaxy    - transparent window with frosted controls.
//   Custom    - pure black shell, driven by the button colour pickers below.
enum UiTheme { Classic, Dashboard, Galaxy, Custom }

[Setting category="Appearance" name="UI Theme" description="Classic matches the stock Openplanet look. Dashboard is a dark matte shell. Galaxy makes the window transparent; the two opacity sliders below only apply to Galaxy. Custom is a pure black shell with configurable button colours."]
UiTheme S_Theme = UiTheme::Dashboard;

[Setting category="Appearance" name="Glass Opacity" description="Galaxy theme only: window tint strength. Lower values let more of the game show through." min=0.15 max=0.80 if="S_Theme Galaxy"]
float S_GlassOpacity = 0.45f;

[Setting category="Appearance" name="Button opacity" description="Galaxy theme only: frost strength of buttons, tabs and rows." min=0.05 max=0.60 if="S_Theme Galaxy"]
float S_ButtonOpacity = 0.14f;

// Custom theme only. Theme.as reads these through g_palette, so the pickers
// change the buttons, rows, tabs and text colour instead of being dead rows.
[Setting category="Appearance" name="Button colour" description="Galaxy and Custom themes: button and row base colour." color]
vec4 S_ButtonColour = vec4(0.11, 0.11, 0.13, 1.0);

[Setting category="Appearance" name="Button hover colour" description="Galaxy and Custom themes: button and row hover colour." color]
vec4 S_ButtonHoverColour = vec4(0.17, 0.17, 0.20, 1.0);

[Setting category="Appearance" name="Button active colour" description="Galaxy and Custom themes: button and row pressed colour." color]
vec4 S_ButtonActiveColour = vec4(0.22, 0.22, 0.26, 1.0);

[Setting category="Appearance" name="Button text colour" description="Galaxy and Custom themes: main text colour." color]
vec4 S_ButtonTextColour = vec4(0.93, 0.93, 0.95, 1.0);

[Setting category="Appearance" name="Accent colour" description="Galaxy and Custom themes: fill of primary buttons (Scan pages, Vote set) and the active tab accent." color]
vec4 S_AccentColour = vec4(0.24, 0.48, 0.85, 1.0);

[Setting category="Appearance" name="Accent text colour" description="Galaxy and Custom themes: label colour on primary buttons. It is replaced automatically when it would not contrast with the accent." color]
vec4 S_AccentTextColour = vec4(0.95, 0.96, 0.98, 1.0);

[Setting category="Appearance" name="Name colours" description="Draw the ManiaPlanet colour codes embedded in map names ($fff, $f04, ...) instead of plain text. Off keeps every name plain."]
bool S_NameColours = true;

[Setting category="Appearance" name="Compact list" description="Hide the map details card so the results table uses the full window width. The details actions stay reachable in a one-line row under the list. Also toggleable from the window toolbar."]
bool S_CompactList = false;

[Setting category="Appearance" name="Mini quick panel" description="Show a really small quick panel instead of the dashboard: search, a short map list and the Favourite / Vote set / Vote jump actions. No tabs, header, details card or footer. Also toggleable from the window toolbar; turn it off here when the window is already in mini mode."]
bool S_MiniMode = false;

// --- Advanced -------------------------------------------------------------

[Setting category="Advanced" name="Debug logging" description="Print a one-line scan summary to the Openplanet log whenever the result changes."]
bool S_Debug = false;

[Setting category="Advanced" name="Show advanced settings" description="Show developer tools in the Map Search window, such as the Dump dialog button."]
bool S_Advanced = false;

// Menu automation is experimental: in this build ShowMenu(InGameDialogs) does
// not open a menu when none is shown, and a half-opened menu stack can break the
// game's own ESC handling. Off by default, so Alt+V never touches the game
// unless the user opts in.
[Setting category="Advanced" name="Experimental menu automation" description="Let Alt+V drive the game menu to open the map dialog. Off by default: in this build it can leave the menu stack half-open and break ESC. Open SELECT NEXT MAP with the game menu instead."]
bool S_MenuAutomation = false;

// --- About ----------------------------------------------------------------

[Setting category="About" name="About & Support window" description="Show the About & Support window with version, author and support links."]
bool S_ShowAbout = false;

[Setting category="About" name="Block Outside Background (About)" description="Open the About & Support window as a modal popup that blocks clicks outside it."]
bool S_BlockOutsideAbout = false;

// Support links. The About & Support window renders one button per URL and
// opens it with OpenBrowserURL(); an empty value disables its button.
[Setting category="About" name="GitHub URL" description="Opened by the GitHub button in About & Support."]
string S_SupportGithubUrl = "https://github.com/tomekdot";

[Setting category="About" name="Discord URL" description="Opened by the Discord button in About & Support."]
string S_SupportDiscordUrl = "https://discord.me/pursuit";

[Setting category="About" name="Donate URL" description="Opened by the Donate button in About & Support."]
string S_SupportDonateUrl = "https://www.paypal.me/tomekdot";

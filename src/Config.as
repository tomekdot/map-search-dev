// Map Search - ManiaPlanet 4 / Openplanet 1.29
// A searchable view over the map pool of the current server or channel.
// Code, comments and UI strings are English by project convention.

// Two separate sources, never mixed. The radio buttons in the window switch
// between them and persist the choice here.
//   SOURCE_SERVER_PLAYLIST - CGameCtnNetServerInfo.ChallengeNames, the list the
//                            connected server announces. Pure server data.
//   SOURCE_LOCAL_POOL      - CGameCtnApp.ChallengeInfos, every map this machine
//                            can load. Useful offline or in the editor.
const int SOURCE_SERVER_PLAYLIST = 0;
const int SOURCE_LOCAL_POOL = 1;

[Setting category="General" name="Show window" description="Show the Map Search window. Also toggleable from the Openplanet menu."]
bool S_ShowWindow = false;

[Setting category="General" name="Open on start" description="Open the Map Search window when the plugin loads."]
bool S_ShowOnStart = false;

[Setting category="Sources" name="Map source" description="0 = server playlist: only the maps the connected server announces. 1 = local map pool: every map installed on this machine. Switch it with the radio buttons in the window."]
int S_SourceMode = SOURCE_SERVER_PLAYLIST;

[Setting category="Sources" name="Read the open map dialog too" description="Server mode only: also read map names from the open SELECT NEXT MAP dialog. Off by default so the list stays exactly the server playlist."]
bool S_UseDialogScan = false;

[Setting category="Sources" name="Extra map list file" description="Optional file in the plugin storage folder with one map name per line. Leave empty to disable."]
string S_MapListFile = "";

[Setting category="Advanced" name="Debug logging" description="Print a one-line scan summary to the Openplanet log whenever the result changes."]
bool S_Debug = false;

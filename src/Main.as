// Map Search - entry points.
// The window lives in RenderInterface(), because Openplanet suppresses Render()
// during active driving and the map list is most useful inside a server.

const string PLUGIN_VERSION = "0.1.0-dev";
const string RELOAD_MARKER = "C:/Users/tomekdot/Openplanet4/Plugins/map-search-dev/.agent-reload";

Meta::Plugin@ g_selfPlugin;
uint64 g_lastRefreshMs = 0;

void Main() {
    @g_selfPlugin = Meta::ExecutingPlugin();
    if (S_ShowOnStart) S_ShowWindow = true;
    startnew(AgentReloadLoop);

    RefreshAll();
    LogPoolSample();
    print("[mapsearch] Loaded " + PLUGIN_VERSION + ". mode=" + tostring(S_SourceMode) +
          " dialog=" + tostring(S_UseDialogScan) +
          " connected=" + tostring(g_serverConnected) +
          " serverInfo=" + tostring(g_serverInfoFound) +
          " announced=" + tostring(g_serverChallengeCount) +
          " names=" + tostring(g_serverNameCount) +
          " maps=" + tostring(g_entries.Length) + ".");
}

// Settings changed in the Openplanet panel take effect on the next refresh.
void OnSettingsChanged() {
    RefreshAll();
}

// Dev loop: the local QA script drops a marker file to reload the plugin, so
// iterating on the UI does not need menu clicks or a game restart.
void AgentReloadLoop() {
    while (true) {
        sleep(1000);
        if (IO::FileExists(RELOAD_MARKER)) {
            IO::Delete(RELOAD_MARKER);
            if (g_selfPlugin !is null) Meta::ReloadPlugin(g_selfPlugin);
            return;
        }
    }
}

void RenderMenu() {
    if (UI::MenuItem("Map Search", "", S_ShowWindow)) S_ShowWindow = !S_ShowWindow;
    UI::SetItemTooltip("Search the map pool of the current server or channel.");
}

void RenderInterface() {
    // The page scanner and the vote adapter run on their own timers, so closing
    // the window in the middle of either does not leave the dialog half-driven.
    UpdatePageScan();
    UpdateVote();

    if (!S_ShowWindow) return;

    // The server map pool changes rarely; a 3 s scan keeps the idle frame cheap
    // while still picking up a new playlist quickly.
    uint64 now = Time::Now;
    if (now - g_lastRefreshMs > 3000) {
        g_lastRefreshMs = now;
        RefreshAll();
    }

    UI::SetNextWindowSize(460, 600, UI::Cond::FirstUseEver);
    if (UI::Begin("Map Search###mapsearch", S_ShowWindow)) {
        DrawMapSearchWindow();
    }
    UI::End();
}

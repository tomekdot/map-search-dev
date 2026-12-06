// Map Search - shared map model.
//
// Every source (the game's own server map list, the open SELECT NEXT MAP
// dialog, an offline text file) pushes entries here through AddEntry(), so the
// UI never talks to the game directly and a new source only needs one function.
//
// Read-only by design: this file stores strings, nothing else.

class MapEntry {
    string name;
    string uid;
    string author;
    string source;   // "server", "dialog" or "list"
    // Pre-lowered copies: filtering must not allocate per frame.
    string nameLower;
    string uidLower;
    string authorLower;
}

array<MapEntry@> g_entries;
array<string> g_entryNamesLower;
array<MapEntry@> g_filtered;

string g_scanStatus = "Nothing scanned yet";
string g_lastScanLog = "";

void ClearEntries() {
    g_entries.RemoveRange(0, g_entries.Length);
    g_entryNamesLower.RemoveRange(0, g_entryNamesLower.Length);
    g_filtered.RemoveRange(0, g_filtered.Length);
}

int IndexOfEntry(const string &in name) {
    string n = name.ToLower();
    for (uint i = 0; i < g_entryNamesLower.Length; i++) {
        if (g_entryNamesLower[i] == n) return int(i);
    }
    return -1;
}

// New sources fill in what they know. A later source can upgrade an entry with
// a UID or an author name, but never overwrites an existing value.
void AddEntry(const string &in name, const string &in uid,
              const string &in author, const string &in source) {
    string clean = name.Trim();
    if (clean.Length < 2) return;
    // ChallengeInfos also yields folder entries ("Campaigns\", "BackUp\"), which
    // are not maps.
    if (clean.EndsWith("\\")) return;

    int found = IndexOfEntry(clean);
    if (found >= 0) {
        MapEntry@ existing = g_entries[found];
        if (existing.uid.Length == 0 && uid.Length > 0) {
            existing.uid = uid;
            existing.uidLower = uid.ToLower();
        }
        if (existing.author.Length == 0 && author.Length > 0) {
            existing.author = author;
            existing.authorLower = author.ToLower();
        }
        return;
    }

    MapEntry@ entry = MapEntry();
    entry.name = clean;
    entry.uid = uid;
    entry.author = author;
    entry.source = source;
    entry.nameLower = clean.ToLower();
    entry.uidLower = uid.ToLower();
    entry.authorLower = author.ToLower();
    g_entries.InsertLast(entry);
    g_entryNamesLower.InsertLast(entry.nameLower);
}

// Rebuilds the whole list from the selected source. The two modes are kept
// strictly separate: server mode never reads the local map pool and the local
// pool never pretends to be the server playlist. Cheap enough to run every few
// seconds for a few hundred maps, and it never touches game state.
void RefreshAll() {
    ClearEntries();

    int primary = 0;
    int dialogCount = 0;
    int channelCount = 0;

    if (S_SourceMode == SOURCE_LOCAL_POOL) {
        int before = int(g_entries.Length);
        LoadLocalPool();
        primary = int(g_entries.Length) - before;
    } else {
        LoadServerPlaylist();

        // Accumulated channel maps belong to one server, so a different server
        // must not inherit them.
        string key = CurrentServerKey();
        if (g_scanItemsServer.Length > 0 && key != g_scanItemsServer) {
            g_scanItems.RemoveRange(0, g_scanItems.Length);
            g_scanItemsServer = "";
            g_pageScanStatus = "";
        }

        // The dialog scan always runs: it reads the visible page and also feeds
        // the page scanner.
        ScanMapDialog();
        if (S_UseDialogScan) {
            int dialogBefore = int(g_entries.Length);
            AddDialogNames();
            dialogCount = int(g_entries.Length) - dialogBefore;
        }

        int channelBefore = int(g_entries.Length);
        AddScannedItems();
        channelCount = int(g_entries.Length) - channelBefore;
        primary = int(g_entries.Length);
    }

    LoadExtraList();

    if (S_SourceMode == SOURCE_LOCAL_POOL) {
        g_scanStatus = "Local map pool: " + tostring(primary) +
                       " maps installed on this machine (not the server playlist)";
    } else if (!g_serverConnected) {
        g_scanStatus = "Server playlist: no network connection";
    } else if (!g_serverInfoFound) {
        g_scanStatus = "Server playlist: not connected to a server";
    } else if (channelCount > 0) {
        g_scanStatus = "Channel scan: " + tostring(channelCount) + " maps from " +
                       tostring(g_pageScanPages) + " pages";
        if (g_serverName.Length > 0) g_scanStatus += " of " + g_serverName;
        if (dialogCount > 0) g_scanStatus += " | current page +" + tostring(dialogCount);
    } else if (g_serverNameCount > 0) {
        g_scanStatus = "Server playlist: " + tostring(g_serverNameCount) + " maps";
        if (g_serverName.Length > 0) g_scanStatus += " from " + g_serverName;
    } else {
        g_scanStatus = "Server playlist: the server announced nothing";
        if (g_serverName.Length > 0) g_scanStatus += " (" + g_serverName + ")";
        g_scanStatus += ". Open SELECT NEXT MAP and press Scan pages.";
    }

    RebuildFilter();

    LogNetStateOnce();

    if (S_Debug) {
        string line = "mode=" + tostring(S_SourceMode) +
                      " entries=" + tostring(g_entries.Length) +
                      " channel=" + tostring(channelCount) +
                      " dialog=" + tostring(dialogCount) +
                      " announced=" + tostring(g_serverChallengeCount) +
                      " names=" + tostring(g_serverNameCount) +
                      " page=" + tostring(g_dialogPage + 1) + "/" + tostring(g_dialogPageCount) +
                      " cards=" + tostring(g_dialogPageItems.Length);
        if (line != g_lastScanLog) {
            g_lastScanLog = line;
            print("[mapsearch] " + line);
        }
    }
}

// --- search state ---------------------------------------------------------

string g_query = "";
string g_selectedName = "";

// The filtered list is rebuilt only when the query or the entry list changes,
// so drawing 400 rows costs no string allocations.
void RebuildFilter() {
    g_filtered.RemoveRange(0, g_filtered.Length);
    string q = g_query.ToLower();
    for (uint i = 0; i < g_entries.Length; i++) {
        MapEntry@ entry = g_entries[i];
        if (q.Length == 0 || entry.nameLower.Contains(q) ||
            entry.uidLower.Contains(q) || entry.authorLower.Contains(q)) {
            g_filtered.InsertLast(entry);
        }
    }
}

int CountMatches() {
    return int(g_filtered.Length);
}

void OnQueryChanged() {
    RebuildFilter();
}

MapEntry@ SelectedEntry() {
    if (g_selectedName.Length == 0) return null;
    int idx = IndexOfEntry(g_selectedName);
    if (idx < 0) return null;
    return g_entries[idx];
}

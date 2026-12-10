// Map Search - shared map model.
//
// Every source (the game's own server map list, the open SELECT NEXT MAP
// dialog, an offline text file) pushes entries here through AddEntry(), so the
// UI never talks to the game directly and a new source only needs one function.
//
// Read-only by design: this file stores strings, nothing else.

class MapEntry {
    string name;        // cleaned display text: search key, tooltip and clipboard
    string rawName;     // original text with ManiaPlanet colour codes intact
    string uid;
    string author;      // cleaned
    string rawAuthor;
    string source;      // "server", "dialog", "channel", "local" or "list"
    // Pre-lowered copies: filtering must not allocate per frame.
    string nameLower;
    string uidLower;
    string authorLower;
}

array<MapEntry@> g_entries;
array<string> g_entryNamesLower;
array<MapEntry@> g_filtered;
// Lowered name -> index in g_entries, so AddEntry is O(1) per map instead of a
// linear scan over every entry (which made a full refresh O(n^2)).
dictionary g_entryIndex;
// The list as it was before the current rebuild, so a refresh that finds the
// same maps can be thrown away instead of churning the UI.
array<MapEntry@> g_prevEntries;
dictionary g_prevIndex;
// ClearEntries() empties the filtered list too, so the refresh must keep its
// own copy: restoring only the entries would leave "12 maps, 0 shown" until
// the query changed.
array<MapEntry@> g_prevFiltered;

string g_scanStatus = "Nothing scanned yet";
string g_lastScanLog = "";
// Last server key the status line was written for, so a channel switch can
// drop a stale scan message without touching any cache.
string g_lastChannelKey = "";

void ClearEntries() {
    g_entries.RemoveRange(0, g_entries.Length);
    g_entryNamesLower.RemoveRange(0, g_entryNamesLower.Length);
    g_filtered.RemoveRange(0, g_filtered.Length);
    g_entryIndex.DeleteAll();
}

// Same maps, same order, same metadata? Then the rebuild changed nothing the
// UI can show, and swapping it in would only reset hover, scroll and row
// identity every few seconds.
bool EntriesEqual(const array<MapEntry@> &in a, const array<MapEntry@> &in b) {
    if (a.Length != b.Length) return false;
    for (uint i = 0; i < a.Length; i++) {
        MapEntry@ x = a[i];
        MapEntry@ y = b[i];
        if (x is null || y is null) return false;
        if (x.name != y.name || x.uid != y.uid || x.author != y.author ||
            x.source != y.source) return false;
    }
    return true;
}

int IndexOfEntry(const string &in name) {
    string n = name.ToLower();
    if (!g_entryIndex.Exists(n)) return -1;
    return int(g_entryIndex[n]);
}

// New sources fill in what they know. A later source can upgrade an entry with
// a UID or an author name, but never overwrites an existing value.
// rawName / rawAuthor keep the game's colour codes for the details card; the
// name and author arguments are already cleaned and stay the search key.
void AddEntry(const string &in name, const string &in uid,
              const string &in author, const string &in source,
              const string &in rawName = "", const string &in rawAuthor = "") {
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
        if (existing.rawName.Length == 0 && rawName.Length > 0) existing.rawName = rawName;
        if (existing.rawAuthor.Length == 0 && rawAuthor.Length > 0) existing.rawAuthor = rawAuthor;
        return;
    }

    MapEntry@ entry = MapEntry();
    entry.name = clean;
    entry.rawName = rawName.Length > 0 ? rawName : clean;
    entry.uid = uid;
    entry.author = author;
    entry.rawAuthor = rawAuthor.Length > 0 ? rawAuthor : author;
    entry.source = source;
    entry.nameLower = clean.ToLower();
    entry.uidLower = uid.ToLower();
    entry.authorLower = author.ToLower();
    g_entryIndex[entry.nameLower] = int(g_entries.Length);
    g_entries.InsertLast(entry);
    g_entryNamesLower.InsertLast(entry.nameLower);
}

// Rebuilds the whole list from the selected source. The two modes are kept
// strictly separate: server mode never reads the local map pool and the local
// pool never pretends to be the server playlist. Cheap enough to run every few
// seconds for a few hundred maps, and it never touches game state.
void RefreshAll() {
    // Keep the current list alive: the rebuild below may find exactly the same
    // maps, and swapping it in would reset hover, scroll and row identity every
    // few seconds (the visible "jump" while the panel is open).
    g_prevEntries = g_entries;
    g_prevIndex = g_entryIndex;
    g_prevFiltered = g_filtered;
    ClearEntries();

    int primary = 0;
    int dialogCount = 0;
    int channelCount = 0;

    if (S_SourceMode == MapSource::LocalMapPool) {
        int before = int(g_entries.Length);
        LoadLocalPool();
        primary = int(g_entries.Length) - before;
    } else {
        LoadServerPlaylist();

        // The scan cache is per channel: AddScannedItems() reads the cache of
        // the channel we are on, so switching back restores its list. A switch
        // only clears the status line of the previous scan.
        string key = CurrentServerKey();
        if (key != g_lastChannelKey) {
            g_lastChannelKey = key;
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
    LoadSheetCache();

    // Nothing the UI can show changed? Keep the old objects and the filtered
    // list as they are - the status text below is cheap, the list churn is not.
    bool same = EntriesEqual(g_entries, g_prevEntries);
    if (same) {
        g_entries = g_prevEntries;
        g_entryIndex = g_prevIndex;
        g_filtered = g_prevFiltered;
    }
    g_prevEntries.RemoveRange(0, g_prevEntries.Length);
    g_prevIndex.DeleteAll();
    g_prevFiltered.RemoveRange(0, g_prevFiltered.Length);

    if (S_SourceMode == MapSource::LocalMapPool) {
        g_scanStatus = "Local map pool: " + tostring(primary) +
                       " maps installed on this machine (not the server playlist)";
    } else if (!g_serverConnected) {
        g_scanStatus = "Server playlist: no network connection";
    } else if (!g_serverInfoFound) {
        g_scanStatus = "Server playlist: not connected to a server";
    } else if (channelCount > 0) {
        int pages = CurrentChannelPageCount();
        if (pages <= 0) pages = g_pageScanPages;
        g_scanStatus = "Channel scan: " + tostring(channelCount) + " maps from " +
                       tostring(pages) + " pages";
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

    if (!same) RebuildFilter();

    LogNetStateOnce();

    if (S_Debug) {
        string line = "mode=" + tostring(int(S_SourceMode)) +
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
// True when at least one visible entry has an author. The game dialog only
// exposes the author of the highlighted map, so most dialog rows have none and
// an always-empty AUTHOR column is just noise. It is sticky on purpose: once
// the column appeared it stays, so the table does not jump between two and
// three columns every time the highlighted map changes.
bool g_anyAuthor = false;

void RebuildFilter() {
    g_filtered.RemoveRange(0, g_filtered.Length);
    string q = g_query.ToLower();
    for (uint i = 0; i < g_entries.Length; i++) {
        MapEntry@ entry = g_entries[i];
        // Source-independent: favourites filter both playlist and local pool.
        if (g_favouritesOnly && !IsFavourite(entry.nameLower)) continue;
        if (q.Length == 0 || entry.nameLower.Contains(q) ||
            entry.uidLower.Contains(q) || entry.authorLower.Contains(q)) {
            g_filtered.InsertLast(entry);
            if (entry.author.Length > 0) g_anyAuthor = true;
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
    // The selection always stores an entry's own name, so an exact compare is
    // enough - no ToLower allocation on every frame.
    for (uint i = 0; i < g_entries.Length; i++) {
        if (g_entries[i].name == g_selectedName) return g_entries[i];
    }
    return null;
}

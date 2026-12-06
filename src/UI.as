// Map Search window: header, source switch, search field, result list and a
// details card. The only game-changing action is the Vote button, which is
// handled by Vote.as.

void DrawMapSearchWindow() {
    UI::PushFontSize(18.0f);
    UI::Text("MAP SEARCH");
    UI::PopFontSize();
    UI::SameLine();
    UI::TextDisabled("  server playlist or local map pool");

    UI::Separator();

    // The two sources are separate on purpose: the server playlist is what the
    // server has, the local pool is what this machine has. Mixing them hid that
    // difference, so they are switched instead of merged.
    int previousMode = S_SourceMode;
    if (UI::RadioButton("Server playlist", S_SourceMode == SOURCE_SERVER_PLAYLIST))
        S_SourceMode = SOURCE_SERVER_PLAYLIST;
    UI::SameLine();
    if (UI::RadioButton("Local map pool", S_SourceMode == SOURCE_LOCAL_POOL))
        S_SourceMode = SOURCE_LOCAL_POOL;
    if (S_SourceMode != previousMode) RefreshAll();

    // The channel playlist only exists in the SELECT NEXT MAP dialog, so the
    // dialog tools live here instead of being buried in the Openplanet panel.
    if (S_SourceMode == SOURCE_SERVER_PLAYLIST) {
        bool dialogRead = UI::Checkbox("Read the open dialog page", S_UseDialogScan);
        if (dialogRead != S_UseDialogScan) {
            S_UseDialogScan = dialogRead;
            RefreshAll();
        }
        UI::SameLine();
        UI::BeginDisabled(g_listCard is null || g_dialogPageCount <= 1 || g_pageScanActive);
        if (UI::Button("Scan pages")) StartPageScan();
        UI::EndDisabled();
        UI::SameLine();
        UI::BeginDisabled(!g_dialogFound);
        if (UI::Button("Dump dialog")) DumpDialogTree();
        UI::EndDisabled();
        if (g_pageScanStatus.Length > 0) UI::TextDisabled(g_pageScanStatus);
    }

    UI::Separator();

    UI::SetNextItemWidth(-1.0f);
    string previous = g_query;
    g_query = UI::InputText("##query", g_query);
    if (g_query != previous) OnQueryChanged();

    if (UI::Button("Refresh")) RefreshAll();
    UI::SameLine();
    if (UI::Button("Clear")) {
        g_query = "";
        OnQueryChanged();
    }
    UI::SameLine();
    UI::Text(tostring(CountMatches()) + " / " + tostring(g_entries.Length) + " maps");

    UI::TextDisabled(g_scanStatus);

    UI::BeginChild("##results", vec2(0, -118), true);
    if (g_filtered.Length == 0) {
        if (g_entries.Length == 0) {
            if (S_SourceMode == SOURCE_LOCAL_POOL) {
                UI::TextDisabled("No maps in the local pool.");
                UI::TextWrapped("This mode lists the maps installed on this "
                                "machine, not the server playlist.");
            } else if (!g_serverConnected || !g_serverInfoFound) {
                UI::TextDisabled("No server playlist.");
                UI::TextWrapped("Join a server that announces its map list, then "
                                "press Refresh. Use the local map pool mode to "
                                "search maps installed on this machine.");
            } else if (g_listCard is null) {
                UI::TextDisabled("Channel playlist is only in the game dialog.");
                UI::TextWrapped("Open SELECT NEXT MAP, then press Scan pages. The "
                                "channel does not announce its list to the client, "
                                "so the dialog is the only place it exists.");
            } else {
                UI::TextDisabled("The channel playlist is empty.");
            }
        } else {
            UI::TextDisabled("No map matches the current query.");
        }
    } else {
        // ListClipper draws only the rows that are on screen, so a 400 map list
        // costs the same as a 10 map list.
        UI::ListClipper clipper(int(g_filtered.Length));
        while (clipper.Step()) {
            for (int row = clipper.DisplayStart; row < clipper.DisplayEnd; row++) {
                MapEntry@ entry = g_filtered[row];
                bool selected = entry.name == g_selectedName;
                UI::PushID(row);
                string label = entry.name;
                if (entry.author.Length > 0) label += "   - " + entry.author;
                if (UI::Selectable(label, selected)) g_selectedName = entry.name;
                UI::PopID();
            }
        }
    }
    UI::EndChild();

    UI::Separator();

    MapEntry@ sel = SelectedEntry();
    if (sel is null) {
        UI::TextDisabled("Select a map to see its details.");
        return;
    }

    UI::PushFontSize(16.0f);
    UI::Text(sel.name);
    UI::PopFontSize();
    string meta = "source: " + sel.source;
    if (sel.author.Length > 0) meta += "   |   author: " + sel.author;
    UI::TextDisabled(meta);
    if (sel.uid.Length > 0) UI::TextDisabled(sel.uid);

    if (UI::Button("Copy name")) IO::SetClipboard(sel.name);
    UI::SameLine();
    if (UI::Button("Copy UID")) IO::SetClipboard(sel.uid);
    UI::SameLine();
    UI::BeginDisabled(sel is null || g_listCard is null || g_voteActive ||
                      g_pageScanActive);
    if (UI::Button("Vote")) StartVote(sel.name);
    UI::EndDisabled();
    if (g_voteStatus.Length > 0) UI::TextDisabled(g_voteStatus);
}

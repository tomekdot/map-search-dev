// Map Search window: one dashboard layout.
//
//   header card   plugin title, tagline and the live mode / page status
//   tab row       SERVER PLAYLIST | LOCAL MAP POOL, a segmented control
//   toolbar       search field, refresh / clear, dialog tools, scan status
//   workspace     results list on the left, details card on the right
//   footer        state dot + short status, version on the right
//
// Colours come from Theme.as through g_palette and the named wrappers only.
// Main.as pushes the dashboard style around the window, so this file never
// pushes it again - but every colour and style var pushed here is popped here.

const float HEADER_H = 62.0f;
const float TAB_H = 28.0f;
const float FOOTER_H = 22.0f;
const float DETAIL_RATIO = 0.42f;
const float SPLIT_W = 8.0f;

// The list/details split is drag-adjustable and kept for the session.
float g_detailRatio = DETAIL_RATIO;
float g_splitStartRatio = DETAIL_RATIO;
bool g_splitDragging = false;

// Set at the top of DrawMapSearchWindow, so key handling knows whether the
// window (or one of its children) owns the keyboard.
bool g_windowFocused = false;

// Auto-scan latch: at most one scan per opened dialog, never a loop.
bool g_hadListCard = false;
bool g_autoScanArmed = false;

// --- small text helpers ---------------------------------------------------

// Uppercase caption used for "MAPS" and "MAP DETAILS". Brighter than plain
// muted text so the section titles stay readable on the glass panel.
void SectionLabel(const string &in text) {
    UI::PushFontSize(FS_LABEL);
    TextTone(MixCol(TextMuted(), TextMain(), 0.55f), text);
    UI::PopFontSize();
}

// One numbered step in an empty state: short lines beat a paragraph.
void StepLine(int number, const string &in text) {
    UI::PushFontSize(FS_BODY);
    TextTone(TextMuted(), tostring(number) + ". " + text);
    UI::PopFontSize();
}

// Shortens a string with "..." until it fits maxW at the given font size.
// UI::CalcTextSize does not exist in this build, so the width comes from
// UI::MeasureString and a binary search keeps the result tight.
string FitText(const string &in text, float maxW, float size) {
    if (UI::MeasureString(text, null, size).x <= maxW) return text;
    int lo = 0;
    int hi = int(text.Length);
    while (lo < hi) {
        int mid = (lo + hi + 1) / 2;
        if (UI::MeasureString(text.SubStr(0, mid) + "...", null, size).x <= maxW) lo = mid;
        else hi = mid - 1;
    }
    return text.SubStr(0, lo) + "...";
}

// Right edge of the current row, drawn on the window draw list. No item is
// submitted, so the layout cursor is untouched and the next widget starts on
// a new line as usual.
void RightAlignedText(const string &in text, const vec4 &in col, float size) {
    vec2 pos = UI::GetCursorScreenPos();
    float rowW = UI::GetContentRegionAvail().x;
    vec2 sz = UI::MeasureString(text, null, size);
    UI::GetWindowDrawList().AddText(vec2(pos.x + rowW - sz.x, pos.y), col, text, null, size);
}

string SourceModeLabel() {
    if (S_SourceMode == SOURCE_LOCAL_POOL) return "LOCAL MAP POOL";
    return "SERVER PLAYLIST";
}

// MapEntry.source is a short machine tag; the details card shows prose.
string SourceLabel(const string &in source) {
    if (source == "server") return "Server playlist";
    if (source == "dialog") return "Game dialog";
    if (source == "channel") return "Channel scan";
    if (source == "local") return "Local map pool";
    if (source == "list") return "List file";
    if (source == "sheet") return "Google Sheet";
    return source;
}

// --- ManiaPlanet name colours --------------------------------------------
// Ported from goaladvent-dev/src/UI.as (MpIsHexTriplet, MpHexDigit, MpColour,
// DrawMpSpan, DrawMpName), where this formatting is verified in game. Map
// Search keeps a cleaned copy of every name for search and clipboard, and the
// raw copy only for these coloured spans.

bool MpIsHexTriplet(const string &in s) {
    if (s.Length != 3) return false;
    for (int i = 0; i < 3; i++) {
        string c = s.SubStr(i, 1);
        if (!(c == "0" || c == "1" || c == "2" || c == "3" || c == "4" ||
              c == "5" || c == "6" || c == "7" || c == "8" || c == "9" ||
              c == "a" || c == "b" || c == "c" || c == "d" || c == "e" || c == "f" ||
              c == "A" || c == "B" || c == "C" || c == "D" || c == "E" || c == "F")) return false;
    }
    return true;
}

int MpHexDigit(const string &in s, int index) {
    string c = s.SubStr(index, 1).ToLower();
    if (c == "0") return 0;
    if (c == "1") return 1;
    if (c == "2") return 2;
    if (c == "3") return 3;
    if (c == "4") return 4;
    if (c == "5") return 5;
    if (c == "6") return 6;
    if (c == "7") return 7;
    if (c == "8") return 8;
    if (c == "9") return 9;
    if (c == "a") return 10;
    if (c == "b") return 11;
    if (c == "c") return 12;
    if (c == "d") return 13;
    if (c == "e") return 14;
    return 15;
}

vec4 MpColour(const string &in hex) {
    return vec4(float(MpHexDigit(hex, 0)) / 15.0f,
                float(MpHexDigit(hex, 1)) / 15.0f,
                float(MpHexDigit(hex, 2)) / 15.0f, 1.0f);
}

bool DrawMpSpan(const string &in text, const vec4 &in colour, bool first) {
    if (text.Length == 0) return first;
    if (!first) UI::SameLine(0, 0);
    UI::PushStyleColor(UI::Col::Text, colour);
    UI::Text(text);
    UI::PopStyleColor();
    return false;
}

void DrawMpName(const string &in raw, const vec4 &in fallback) {
    vec4 colour = fallback;
    bool first = true;
    int len = int(raw.Length);
    int i = 0;
    while (i < len) {
        if (raw.SubStr(i, 1) != "$") {
            int start = i;
            while (i < len && raw.SubStr(i, 1) != "$") i++;
            first = DrawMpSpan(raw.SubStr(start, i - start), colour, first);
            continue;
        }
        if (i + 1 < len && raw.SubStr(i + 1, 1) == "$") {
            first = DrawMpSpan("$", colour, first);
            i += 2;
            continue;
        }
        if (i + 3 < len && MpIsHexTriplet(raw.SubStr(i + 1, 3))) {
            colour = MpColour(raw.SubStr(i + 1, 3));
            i += 4;
            continue;
        }
        if (i + 1 < len) {
            string control = raw.SubStr(i + 1, 1).ToLower();
            if (control == "z") colour = fallback;
            i += 2;
            continue;
        }
        i++;
    }
}

// --- header card ----------------------------------------------------------

void DrawHeaderCard() {
    UI::PushStyleColor(UI::Col::ChildBg, g_palette.headerBg);
    UI::PushStyleVar(UI::StyleVar::WindowPadding, vec2(12, 8));
    int flags = UI::WindowFlags::NoScrollbar | UI::WindowFlags::NoScrollWithMouse;
    if (UI::BeginChild("##header", vec2(0, HEADER_H), UI::ChildFlags::None, flags)) {
        vec2 start = UI::GetCursorScreenPos();
        float rowW = UI::GetContentRegionAvail().x;

        UI::PushFontSize(FS_TITLE);
        TextTone(TextMain(), "MAP SEARCH");
        UI::PopFontSize();
        UI::PushFontSize(FS_LABEL);
        TextTone(TextMuted(), "server playlist or local map pool");
        UI::PopFontSize();

        // The page counter only means something for the game dialog, so the
        // local pool mode shows the mode alone.
        string status = SourceModeLabel();
        if (S_SourceMode == SOURCE_SERVER_PLAYLIST) {
            status += "  |  ";
            if (g_dialogPageCount > 0) {
                status += "page " + tostring(g_dialogPage + 1) + " / " +
                          tostring(g_dialogPageCount);
            } else {
                status += "no dialog";
            }
        }
        vec2 sz = UI::MeasureString(status, null, FS_LABEL);
        UI::GetWindowDrawList().AddText(vec2(start.x + rowW - sz.x, start.y + 3.0f),
                                       TextMuted(), status, null, FS_LABEL);
    }
    UI::EndChild();
    UI::PopStyleVar();
    UI::PopStyleColor();
}

// --- source tabs ----------------------------------------------------------

// One segmented tab. The active one is a soft tinted fill with a 2 px accent
// bar on its bottom edge; inactive ones are flat text that lights up on hover.
void SourceTabButton(int mode, const string &in label, const vec4 &in tint,
                     float width, vec2 pos) {
    bool active = S_SourceMode == mode;
    vec4 fill = vec4(tint.x * 0.20f, tint.y * 0.20f, tint.z * 0.20f, 0.90f);
    vec4 labelCol = active ? tint : TextMuted();
    // Classic keeps the stock tab fill and text so the row matches Openplanet.
    if (ClassicTheme()) {
        fill = g_palette.tabActiveBg;
        labelCol = active ? g_palette.tabActiveText : TextMuted();
    }

    UI::PushStyleVar(UI::StyleVar::FrameBorderSize, 0.0f);
    UI::PushStyleColor(UI::Col::Button, active ? fill : vec4(0.0f, 0.0f, 0.0f, 0.0f));
    UI::PushStyleColor(UI::Col::ButtonHovered, active ? fill : g_palette.tabHoverBg);
    UI::PushStyleColor(UI::Col::ButtonActive, active ? fill : g_palette.tabHoverBg);
    UI::PushStyleColor(UI::Col::Text, labelCol);
    if (UI::Button(label + "##srctab" + tostring(mode), vec2(width, TAB_H))) {
        if (S_SourceMode != mode) {
            S_SourceMode = mode;
            RefreshAll();
        }
    }
    if (active && !ClassicTheme()) {
        UI::GetWindowDrawList().AddRectFilled(
            vec4(pos.x, pos.y + TAB_H - 2.0f, width, 2.0f), tint);
    }
    UI::PopStyleColor(4);
    UI::PopStyleVar();
}

void DrawSourceTabs() {
    vec2 rowPos = UI::GetCursorScreenPos();
    float rowW = UI::GetContentRegionAvail().x;
    float gap = 4.0f;
    float tabW = (rowW - gap) * 0.5f;
    if (tabW < 80.0f) tabW = 80.0f;

    vec2 firstPos = UI::GetCursorScreenPos();
    SourceTabButton(SOURCE_SERVER_PLAYLIST, "SERVER PLAYLIST", Gold(), tabW, firstPos);
    UI::SameLine(0, gap);
    vec2 secondPos = UI::GetCursorScreenPos();
    SourceTabButton(SOURCE_LOCAL_POOL, "LOCAL MAP POOL", Teal(), tabW, secondPos);

    // A single hairline under the row turns the two buttons into one bar.
    UI::GetWindowDrawList().AddLine(vec2(rowPos.x, rowPos.y + TAB_H + 1.0f),
                                   vec2(rowPos.x + rowW, rowPos.y + TAB_H + 1.0f),
                                   g_palette.tileEdge, 1.0f);
    UI::Dummy(vec2(0, 2.0f));
}

// --- toolbar --------------------------------------------------------------

void DrawToolbar() {
    // Search row. UI::InputTextWithHint does not exist in this build, so the
    // hint is drawn on the window draw list while the field is empty.
    // The two filter checkboxes sit next to the field, so its width reserves
    // room for them (frame square + label + spacing).
    float xW = UI::MeasureString("x", null, FS_BODY).x + 26.0f;
    float favW = UI::MeasureString("Favourites only", null, FS_BODY).x + UI::GetFrameHeight() + 8.0f;
    float compactW = UI::MeasureString("Compact", null, FS_BODY).x + UI::GetFrameHeight() + 8.0f;
    UI::SetNextItemWidth(-(xW + 8.0f + favW + compactW + 24.0f));

    // Ctrl+F focuses the field. SetKeyboardFocusHere must sit immediately
    // before the input it targets.
    if ((UI::IsKeyDown(UI::Key::LeftCtrl) || UI::IsKeyDown(UI::Key::RightCtrl)) &&
        UI::IsKeyPressed(UI::Key::F) && UI::IsWindowFocused()) {
        UI::SetKeyboardFocusHere(0);
    }
    string previous = g_query;
    g_query = UI::InputText("##query", g_query);
    if (g_query != previous) OnQueryChanged();
    if (g_query.Length == 0 && !UI::IsItemActive()) {
        vec4 field = UI::GetItemRect();
        float hintH = UI::MeasureString("Search maps...", null, FS_BODY).y;
        UI::GetWindowDrawList().AddText(
            vec2(field.x + 9.0f, field.y + (field.w - hintH) * 0.5f),
            TextMuted(), "Search maps...", null, FS_BODY);
    }
    UI::SameLine(0, 8.0f);
    UI::BeginDisabled(g_query.Length == 0);
    if (GlassButton("x", vec2(xW, 0))) {
        g_query = "";
        OnQueryChanged();
    }
    UI::EndDisabled();
    UI::SetItemTooltip("Clear search");

    // Both filters are source-independent: they run in RebuildFilter() over
    // the entries of whichever mode is active.
    UI::SameLine(0, 12.0f);
    bool favOnly = UI::Checkbox("Favourites only", g_favouritesOnly);
    if (favOnly != g_favouritesOnly) {
        g_favouritesOnly = favOnly;
        RebuildFilter();
    }
    UI::SameLine(0, 8.0f);
    bool compact = UI::Checkbox("Compact", S_CompactList);
    if (compact != S_CompactList) S_CompactList = compact;

    if (GlassButton("Refresh")) RefreshAll();
    UI::SameLine();
    if (GlassButton("Clear")) {
        g_query = "";
        OnQueryChanged();
    }

    // Sheet import: Import uses the session cache when it has the URL, Reload
    // always downloads again.
    UI::SameLine();
    UI::BeginDisabled(S_SheetUrl.Length == 0 || g_sheetImportActive);
    if (GlassButton("Import sheet")) StartSheetImport(false);
    UI::EndDisabled();
    if (S_SheetUrl.Length == 0) UI::SetItemTooltip("Set the Google Sheet URL in Settings -> Sources.");
    UI::SameLine();
    UI::BeginDisabled(S_SheetUrl.Length == 0 || g_sheetImportActive || !HasCachedSheet());
    if (GlassButton("Reload sheet")) StartSheetImport(true);
    UI::EndDisabled();
    if (!HasCachedSheet()) UI::SetItemTooltip("Nothing cached yet: Import sheet downloads it once.");

    // The channel playlist only exists in the SELECT NEXT MAP dialog, so the
    // dialog tools get their own row instead of being squeezed next to Refresh.
    if (S_SourceMode == SOURCE_SERVER_PLAYLIST) {
        bool dialogRead = UI::Checkbox("Read page", S_UseDialogScan);
        if (dialogRead != S_UseDialogScan) {
            S_UseDialogScan = dialogRead;
            RefreshAll();
        }
        UI::SameLine();
        bool canScan = g_listCard !is null && g_dialogPageCount > 1 &&
                       !g_pageScanActive && !g_voteActive;
        UI::BeginDisabled(!canScan);
        if (AccentButton("Scan pages", Gold())) StartPageScan();
        if (g_listCard is null) UI::SetItemTooltip("Open SELECT NEXT MAP first");
        else if (g_dialogPageCount <= 1) UI::SetItemTooltip("The dialog reports a single page");
        UI::EndDisabled();

        UI::SameLine();
        if (GlassButton("Close dialog")) CloseTopDialog();
        UI::SetItemTooltip("Close the topmost in-game dialog with its own Back action");

        if (S_Advanced) {
            UI::SameLine();
            UI::BeginDisabled(!g_dialogFound);
            if (GlassButton("Dump dialog")) DumpDialogTree();
            UI::EndDisabled();
        }

        // Mirrors the General setting. Turning it on while a dialog is already
        // open enters cover mode immediately.
        UI::SameLine();
        bool cover = UI::Checkbox("Cover dialog", S_CoverDialog);
        if (cover != S_CoverDialog) {
            S_CoverDialog = cover;
            if (cover && g_listCard !is null) {
                S_ShowWindow = true;
                EnterCoverMode();
            } else if (!cover) {
                ExitCoverMode();
            }
        }
    }

    if (g_pageScanActive) {
        float fraction = g_pageScanPages > 0
                             ? float(g_pageScanPage) / float(g_pageScanPages)
                             : 0.0f;
        UI::ProgressBar(fraction, vec2(-1, 16),
                        tostring(g_pageScanPage) + " / " + tostring(g_pageScanPages) + " pages");
    }

    UI::PushFontSize(FS_BODY);
    TextToneWrapped(TextMuted(), g_scanStatus);
    if (g_pageScanStatus.Length > 0) TextToneWrapped(TextMuted(), g_pageScanStatus);
    if (g_sheetStatus.Length > 0) {
        vec4 sheetCol = g_sheetError ? Crimson()
                        : (g_sheetImportActive ? Gold() : TextMuted());
        TextToneWrapped(sheetCol, g_sheetStatus);
    }
    UI::PopFontSize();
}

// --- workspace: results list ---------------------------------------------

// Each situation names its own cause and the next step, as short numbered
// lines instead of one dense paragraph.
void DrawEmptyState() {
    if (g_entries.Length == 0) {
        if (S_SourceMode == SOURCE_LOCAL_POOL) {
            TextTone(TextMuted(), "No maps in the local pool.");
            StepLine(1, "Install maps, then press Refresh.");
            StepLine(2, "Or switch to the server playlist tab.");
        } else if (!g_serverConnected || !g_serverInfoFound) {
            TextTone(TextMuted(), "No server playlist.");
            StepLine(1, "Join a server that announces its map list.");
            StepLine(2, "Press Refresh.");
            StepLine(3, "Or search the local map pool instead.");
        } else if (g_listCard is null) {
            TextTone(TextMuted(), "Channel playlist is only in the game dialog.");
            StepLine(1, "Open SELECT NEXT MAP.");
            StepLine(2, "Press Scan pages.");
            StepLine(3, "Every page is cached until the dialog closes.");
        } else {
            TextTone(TextMuted(), "The channel playlist is empty.");
        }
    } else {
        TextTone(TextMuted(), "No map matches the current query.");
        StepLine(1, "Clear the search field.");
        StepLine(2, "Try a shorter part of the name, author or UID.");
    }
}

void DrawResultsList(float width, float height) {
    UI::PushStyleColor(UI::Col::ChildBg, g_palette.panelBg);
    if (UI::BeginChild("##results", vec2(width, height), true)) {
        SectionLabel("MAPS   " + tostring(CountMatches()) + " / " + tostring(g_entries.Length));
        UI::Separator();

        if (g_filtered.Length == 0) {
            DrawEmptyState();
        } else {
            // ListClipper draws only the rows that are on screen, so a 400 map
            // list costs the same as a 10 map list.
            int flags = UI::TableFlags::RowBg | UI::TableFlags::ScrollY |
                        UI::TableFlags::NoSavedSettings;
            // A narrow fixed star column keeps the marker visible without
            // eating the name column; the author column is optional.
            int columns = g_anyAuthor ? 3 : 2;
            if (UI::BeginTable("##maplist", columns, flags)) {
                UI::TableSetupColumn("*", UI::TableColumnFlags::WidthFixed, 18.0f);
                UI::TableSetupColumn("NAME", UI::TableColumnFlags::WidthStretch);
                if (g_anyAuthor) {
                    UI::TableSetupColumn("AUTHOR", UI::TableColumnFlags::WidthFixed, 110.0f);
                }
                UI::TableHeadersRow();
                UI::ListClipper clipper(int(g_filtered.Length));
                while (clipper.Step()) {
                    for (int row = clipper.DisplayStart; row < clipper.DisplayEnd; row++) {
                        MapEntry@ entry = g_filtered[row];
                        bool selected = entry.name == g_selectedName;
                        UI::TableNextRow();
                        if (selected) {
                            UI::TableSetBgColor(UI::TableBgTarget::RowBg0, g_palette.tileActive);
                            UI::TableSetBgColor(UI::TableBgTarget::RowBg1, g_palette.tileActive);
                        }
                        UI::TableSetColumnIndex(0);
                        if (IsFavourite(entry.nameLower)) {
                            UI::PushStyleColor(UI::Col::Text, Gold());
                            UI::Text("*");
                            UI::PopStyleColor();
                        } else {
                            UI::PushStyleColor(UI::Col::Text, TextMuted());
                            UI::Text("-");
                            UI::PopStyleColor();
                        }
                        UI::TableSetColumnIndex(1);
                        UI::PushID(row);
                        // Voting stays an explicit action: a single click only
                        // selects, a double click or Enter votes.
                        if (UI::Selectable(entry.name, selected,
                                           UI::SelectableFlags::AllowDoubleClick)) {
                            g_selectedName = entry.name;
                            if (UI::IsMouseDoubleClicked(UI::MouseButton::Left)) TryVoteSelected();
                        }
                        UI::PopID();
                        if (!g_anyAuthor) continue;
                        UI::TableSetColumnIndex(2);
                        UI::PushFontSize(FS_BODY);
                        TextTone(TextMuted(), entry.author.Length > 0
                                              ? FitText(entry.author, 96.0f, FS_BODY)
                                              : "-");
                        UI::PopFontSize();
                    }
                }
                UI::EndTable();
            }
        }
    }
    UI::EndChild();
    UI::PopStyleColor();
}

// --- workspace: details card ---------------------------------------------

void DetailRow(const string &in label, const string &in value) {
    UI::PushFontSize(FS_LABEL);
    TextTone(TextMuted(), label);
    UI::PopFontSize();
    UI::PushFontSize(FS_BODY);
    if (value.Length > 0) UI::TextWrapped(value);
    else TextTone(TextMuted(), "-");
    UI::PopFontSize();
    UI::Dummy(vec2(0, 2.0f));
}

// Same row, but the value keeps its ManiaPlanet colours.
void DetailRowMp(const string &in label, const string &in raw, const vec4 &in fallback) {
    UI::PushFontSize(FS_LABEL);
    TextTone(TextMuted(), label);
    UI::PopFontSize();
    UI::PushFontSize(FS_BODY);
    if (raw.Length > 0) DrawMpName(raw, fallback);
    else TextTone(TextMuted(), "-");
    UI::PopFontSize();
    UI::Dummy(vec2(0, 2.0f));
}

vec4 VoteStatusColour() {
    if (g_voteStatus.StartsWith("Vote sent")) return Emerald();
    if (g_voteStatus.StartsWith("Vote stopped")) return Crimson();
    if (g_voteActive) return Gold();
    return TextMuted();
}

bool SelectedVisible() {
    for (uint i = 0; i < g_filtered.Length; i++) {
        if (g_filtered[i].name == g_selectedName) return true;
    }
    return false;
}

void DrawDetailsCard(float width, float height) {
    UI::PushStyleColor(UI::Col::ChildBg, g_palette.panelBg);
    if (UI::BeginChild("##details", vec2(width, height), true)) {
        SectionLabel("MAP DETAILS");
        UI::Separator();

        MapEntry@ sel = SelectedEntry();
        bool hasSel = sel !is null;
        if (!hasSel) {
            UI::Dummy(vec2(0, 4.0f));
            TextToneWrapped(TextMuted(), "Select a map in the list.");
        } else {
            if (g_query.Length > 0 && !SelectedVisible()) {
                UI::PushFontSize(FS_LABEL);
                TextToneWrapped(Gold(), "Hidden by the current search. Clear the query to see it in the list.");
                UI::PopFontSize();
            }
            UI::PushFontSize(FS_TITLE);
            // Coloured spans need the raw name; a name too wide for the card
            // falls back to wrapped plain text so nothing is clipped.
            if (sel.rawName.Length > 0 &&
                UI::MeasureString(sel.name, null, FS_TITLE).x <= UI::GetContentRegionAvail().x) {
                DrawMpName(sel.rawName, TextMain());
            } else {
                UI::TextWrapped(sel.name);
            }
            UI::PopFontSize();
            UI::Dummy(vec2(0, 4.0f));
            // The dialog exposes the author only for the map highlighted in the
            // game, so it is shown when that map is the selected one.
            string authorText = sel.rawAuthor.Length > 0 ? sel.rawAuthor : sel.author;
            if (authorText.Length == 0 && g_infoAuthor.Length > 0 &&
                g_infoMapName.ToLower() == sel.name.ToLower()) {
                authorText = g_infoAuthor;
            }
            DetailRowMp("AUTHOR", authorText, TextMuted());
            if (authorText.Length == 0 && S_SourceMode == SOURCE_SERVER_PLAYLIST) {
                UI::PushFontSize(FS_LABEL);
                TextToneWrapped(TextMuted(), "The game dialog only shows the author of the map selected in the game, not for every row.");
                UI::PopFontSize();
            }
            DetailRow("SOURCE", SourceLabel(sel.source));
            DetailRow("UID", sel.uid);
        }

        UI::Dummy(vec2(0, 6.0f));
        UI::BeginDisabled(!hasSel);
        if (GlassButton("Copy name") && hasSel) IO::SetClipboard(sel.name);
        UI::EndDisabled();
        UI::SameLine();
        bool hasUid = false;
        if (hasSel) hasUid = sel.uid.Length > 0;
        UI::BeginDisabled(!hasUid);
        if (GlassButton("Copy UID") && hasUid) IO::SetClipboard(sel.uid);
        UI::EndDisabled();

        bool fav = hasSel && IsFavourite(sel.nameLower);
        UI::SameLine();
        UI::BeginDisabled(!hasSel);
        if (GlassButton(fav ? "Remove favourite" : "Favourite") && hasSel) {
            ToggleFavourite(sel.nameLower);
            if (g_favouritesOnly) RebuildFilter();
        }
        UI::EndDisabled();

        // Two distinct actions on their own line: the details card is narrow,
        // so five buttons in one row would overflow.
        // Set next map is gold (the default), jump to map stays neutral.
        UI::BeginDisabled(!hasSel || g_listCard is null ||
                          g_voteActive || g_pageScanActive);
        if (AccentButton("Vote set", Gold()) && hasSel) StartVote(sel.name);
        UI::SameLine();
        if (GlassButton("Vote jump") && hasSel) StartVoteJump(sel.name);
        UI::EndDisabled();

        if (g_voteStatus.Length > 0) {
            UI::Dummy(vec2(0, 2.0f));
            UI::PushFontSize(FS_LABEL);
            TextToneWrapped(VoteStatusColour(), g_voteStatus);
            UI::PopFontSize();
        }
    }
    UI::EndChild();
    UI::PopStyleColor();
}

// --- workspace: two columns ----------------------------------------------

// Compact view: the details card is hidden, so the same actions live in one
// row under the full-width list.
void DrawCompactActions() {
    MapEntry@ sel = SelectedEntry();
    bool hasSel = sel !is null;

    UI::BeginDisabled(!hasSel);
    if (GlassButton("Copy name") && hasSel) IO::SetClipboard(sel.name);
    UI::EndDisabled();
    UI::SameLine();
    bool hasUid = hasSel && sel.uid.Length > 0;
    UI::BeginDisabled(!hasUid);
    if (GlassButton("Copy UID") && hasUid) IO::SetClipboard(sel.uid);
    UI::EndDisabled();
    UI::SameLine();
    bool fav = hasSel && IsFavourite(sel.nameLower);
    UI::BeginDisabled(!hasSel);
    if (GlassButton(fav ? "Remove favourite" : "Favourite") && hasSel) {
        ToggleFavourite(sel.nameLower);
        if (g_favouritesOnly) RebuildFilter();
    }
    UI::EndDisabled();

    // One row in compact mode, where the list spans the full window.
    UI::SameLine();
    UI::BeginDisabled(!hasSel || g_listCard is null || g_voteActive || g_pageScanActive);
    if (AccentButton("Vote set", Gold()) && hasSel) StartVote(sel.name);
    UI::SameLine();
    if (GlassButton("Vote jump") && hasSel) StartVoteJump(sel.name);
    UI::EndDisabled();

    if (g_voteStatus.Length > 0) {
        UI::SameLine();
        UI::PushFontSize(FS_LABEL);
        TextTone(VoteStatusColour(), FitText(g_voteStatus, 220.0f, FS_LABEL));
        UI::PopFontSize();
    }
}

void DrawWorkspace() {
    vec2 avail = UI::GetContentRegionAvail();
    float bodyH = avail.y - (FOOTER_H + 6.0f);
    if (bodyH < 120.0f) bodyH = 120.0f;

    // Compact: no details card, the list spans the window and one action row
    // under it keeps Copy / Favourite / Vote reachable.
    if (S_CompactList) {
        float actionH = UI::GetFrameHeight() + 8.0f;
        DrawResultsList(avail.x, bodyH - actionH);
        DrawCompactActions();
        return;
    }

    float contentW = avail.x - SPLIT_W;
    if (contentW < 260.0f) contentW = 260.0f;
    float detailW = contentW * g_detailRatio;
    if (detailW < 170.0f) detailW = 170.0f;
    if (detailW > contentW - 140.0f) detailW = contentW - 140.0f;
    float listW = contentW - detailW;
    if (listW < 120.0f) listW = 120.0f;

    DrawResultsList(listW, bodyH);
    UI::SameLine(0, 0);

    // Drag handle between the two panes. InvisibleButton keeps it out of the
    // layout's visual language while IsItemActive + GetMouseDragDelta drive the
    // ratio; the start ratio is latched so the drag never compounds.
    UI::InvisibleButton("##split", vec2(SPLIT_W, bodyH));
    vec4 splitRect = UI::GetItemRect();
    UI::GetWindowDrawList().AddRectFilled(
        vec4(splitRect.x + SPLIT_W * 0.5f - 1.0f, splitRect.y + bodyH * 0.5f - 18.0f,
             2.0f, 36.0f),
        g_palette.tileEdge);
    if (UI::IsItemActive()) {
        if (!g_splitDragging) {
            g_splitDragging = true;
            g_splitStartRatio = g_detailRatio;
        }
        vec2 delta = UI::GetMouseDragDelta(UI::MouseButton::Left);
        float ratio = g_splitStartRatio - delta.x / contentW;
        if (ratio < 0.25f) ratio = 0.25f;
        if (ratio > 0.70f) ratio = 0.70f;
        g_detailRatio = ratio;
    } else {
        g_splitDragging = false;
    }

    UI::SameLine(0, 0);
    DrawDetailsCard(detailW, bodyH);
}

// --- footer ---------------------------------------------------------------

void DrawFooter() {
    string text = "Ready";
    vec4 dot = TextMuted();
    vec4 textCol = TextMuted();
    if (g_pageScanActive) {
        text = "Scanning pages...";
        dot = Gold();
        textCol = Gold();
    } else if (g_voteActive) {
        text = "Vote in progress...";
        dot = Gold();
        textCol = Gold();
    } else if (g_entries.Length > 0) {
        text = "Playlist loaded";
        dot = Emerald();
    }

    UI::PushFontSize(FS_LABEL);
    vec2 start = UI::GetCursorScreenPos();
    float rowW = UI::GetContentRegionAvail().x;
    float textH = UI::MeasureString("X", null, FS_LABEL).y;

    UI::GetWindowDrawList().AddCircleFilled(vec2(start.x + 4.0f, start.y + textH * 0.5f),
                                           3.0f, dot);
    UI::Dummy(vec2(14.0f, textH));
    UI::SameLine(0, 0);

    string right = "v" + PLUGIN_VERSION;
    float rightW = UI::MeasureString(right, null, FS_LABEL).x;
    float textW = rowW - rightW - 20.0f;
    if (textW < 40.0f) textW = 40.0f;
    TextTone(textCol, FitText(text, textW, FS_LABEL));

    UI::GetWindowDrawList().AddText(vec2(start.x + rowW - rightW, start.y),
                                   TextMuted(), right, null, FS_LABEL);
    UI::PopFontSize();
}

// --- keyboard navigation --------------------------------------------------

void MoveSelection(int delta) {
    if (g_filtered.Length == 0) return;
    int current = -1;
    for (uint i = 0; i < g_filtered.Length; i++) {
        if (g_filtered[i].name == g_selectedName) { current = int(i); break; }
    }
    int next = current < 0 ? 0 : current + delta;
    if (next < 0) next = 0;
    if (next >= int(g_filtered.Length)) next = int(g_filtered.Length) - 1;
    g_selectedName = g_filtered[next].name;
}

// Shared guard for Enter and double click: a map is selected, no scan or vote
// is running and the dialog list exists. StartVote() re-checks the rest.
void TryVoteSelected() {
    if (g_selectedName.Length == 0) return;
    if (g_pageScanActive || g_voteActive) return;
    if (g_listCard is null) return;
    MapEntry@ sel = SelectedEntry();
    if (sel is null) return;
    StartVote(sel.name);
}

// Enter votes, Up/Down move the selection. Only when the window owns the
// keyboard and no text field wants it (Ctrl+F focus, search box).
void HandleListKeys() {
    if (!g_windowFocused) return;
    if (UI::WantCaptureKeyboard()) return;
    if (g_pageScanActive || g_voteActive) return;
    if (UI::IsKeyPressed(UI::Key::DownArrow)) MoveSelection(1);
    else if (UI::IsKeyPressed(UI::Key::UpArrow)) MoveSelection(-1);
    else if (UI::IsKeyPressed(UI::Key::Enter)) TryVoteSelected();
}

// --- auto scan ------------------------------------------------------------

// One automatic page scan per opened dialog. It only calls the existing
// StartPageScan() entry point, so the paging logic stays in NativeMaps.as.
void AutoScanTick() {
    bool hasCard = g_listCard !is null;
    if (hasCard && !g_hadListCard) g_autoScanArmed = true;
    if (!hasCard) g_autoScanArmed = false;
    g_hadListCard = hasCard;

    if (!S_AutoScanDialog || !g_autoScanArmed) return;
    if (g_dialogPageCount <= 1 || g_pageScanActive || g_voteActive) return;
    g_autoScanArmed = false;
    StartPageScan();
}

// --- about & support ------------------------------------------------------

// One support link: disabled with a hint when its URL setting is empty.
void SupportLinkButton(const string &in label, const string &in url) {
    UI::BeginDisabled(url.Length == 0);
    if (GlassButton(label, vec2(-1, 0)) && url.Length > 0) OpenBrowserURL(url);
    if (url.Length > 0) UI::SetItemTooltip(url);
    else UI::SetItemTooltip("No URL configured. Set it in Settings -> Support.");
    UI::EndDisabled();
}

void DrawAboutContent() {
    UI::PushFontSize(FS_TITLE);
    TextTone(TextMain(), "MAP SEARCH");
    UI::PopFontSize();
    UI::PushFontSize(FS_LABEL);
    TextTone(TextMuted(), "v" + PLUGIN_VERSION + " | by tomekdot");
    UI::PopFontSize();
    UI::Separator();
    UI::PushFontSize(FS_BODY);
    TextToneWrapped(TextMuted(), "A searchable view over the map pool of the current server or channel in ManiaPlanet 4.");
    UI::PopFontSize();
    UI::Dummy(vec2(0, 6));

    SectionLabel("SUPPORT");
    SupportLinkButton("Open GitHub", S_SupportGithubUrl);
    SupportLinkButton("Open Discord", S_SupportDiscordUrl);
    SupportLinkButton("Donate", S_SupportDonateUrl);
}

void RenderAboutWindow() {
    if (S_BlockOutsideAbout) {
        if (!S_ShowAbout) return;
        UI::SetNextWindowSize(380, 280, UI::Cond::FirstUseEver);
        UI::OpenPopup("About & Support###mapsearchaboutmodal");
        if (UI::BeginPopupModal("About & Support###mapsearchaboutmodal", S_ShowAbout,
                               UI::WindowFlags::NoSavedSettings)) {
            DrawAboutContent();
            UI::EndPopup();
        }
        return;
    }

    UI::SetNextWindowSize(380, 280, UI::Cond::FirstUseEver);
    if (UI::Begin("About & Support###mapsearchabout", S_ShowAbout)) {
        DrawAboutContent();
    }
    UI::End();
}

// --- entry point ----------------------------------------------------------

void DrawMapSearchWindow() {
    g_windowFocused = UI::IsWindowFocused(UI::FocusedFlags::RootAndChildWindows);
    HandleListKeys();
    DrawHeaderCard();
    DrawSourceTabs();
    DrawToolbar();
    DrawWorkspace();
    DrawFooter();
}

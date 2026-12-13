// Map Search window: two layouts.
//
// Dashboard (default):
//   header card   plugin title, tagline and the live mode / page status
//   tab row       SERVER PLAYLIST | LOCAL MAP POOL, a segmented control
//   toolbar       search field, refresh / clear, dialog tools, scan status
//   workspace     results list on the left, details card on the right
//   footer        state dot + short status, version on the right
//
// Mini quick panel (S_MiniMode): one search row, a short results list, one
// action row (Favourite / Vote set / Vote jump) and a one-line status. Both
// layouts read and write the same state, so they can never disagree.
//
// Colours come from Theme.as through g_palette and the named wrappers only.
// Main.as pushes the dashboard style around the window, so this file never
// pushes it again - but every colour and style var pushed here is popped here.

const float FOOTER_H = 24.0f;
const float DETAIL_RATIO = 0.42f;
const float SPLIT_W = 8.0f;
const float SPLIT_GRIP_H = 36.0f;

// Workspace minimums: measured limits, not spacing tokens. Neither panel may
// collapse; when the window is too narrow for both, the split goes even.
const float MIN_CONTENT_W = 260.0f;
const float MIN_LIST_W = 120.0f;
const float MIN_DETAIL_W = 170.0f;
const float MIN_LIST_NEXT_TO_DETAIL_W = 140.0f;

// Fixed widths that the brief names as magic numbers.
const float STAR_COL_W = 18.0f;
const float SEARCH_MIN_W = 120.0f;

// Empty state and footer geometry.
const float STEP_DOT_R = 7.0f;
const float HINT_INSET = 9.0f;
const float CHIP_TEXT_INSET = 9.0f;
const float FOOTER_VERSION_GAP = 24.0f;
const float MIN_FOOTER_TEXT_W = 40.0f;
const float STATUS_DOT_R = 3.0f;
const float MIN_TAB_W = 80.0f;
const float TAB_ACCENT_H = 2.0f;
const float HAIRLINE_GAP = 2.0f;
const float SPLIT_GRIP_W = 2.0f;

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
// Identity of the channel list that was already auto-scanned. A page scan
// recreates the dialog card, which re-arms the latch; without this key the
// plugin would scan again forever, emptying and refilling the list on repeat.
string g_lastAutoScanKey = "";

// --- small text helpers ---------------------------------------------------

// Uppercase caption used for "MAPS" and "MAP DETAILS". Brighter than plain
// muted text so the section titles stay readable on the glass panel.
void SectionLabel(const string &in text) {
    UI::PushFontSize(FS_LABEL);
    TextTone(MixCol(TextMuted(), TextMain(), 0.55f), text);
    UI::PopFontSize();
}

// Header inside a panel: strong label, optional counter, then a rule that
// separates it from the panel frame and the rows below.
void PanelHeader(const string &in label, const string &in counter) {
    UI::PushFontSize(FS_LABEL);
    TextTone(TextMain(), label);
    if (counter.Length > 0) {
        UI::SameLine(0, GAP_CONTROL);
        TextTone(TextMuted(), counter);
    }
    UI::PopFontSize();
    UI::Separator();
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

// --- layout measurement ---------------------------------------------------

// Width of a button with the given label at the current style. The size is
// measured with the font the widget is actually drawn with (the window font,
// not the FS_BODY constant): measuring with a different size made every slot
// too narrow, so the wrap test passed for controls that then drew over each
// other.
float ButtonWidth(const string &in label) {
    vec2 pad = UI::GetStyleVarVec2(UI::StyleVar::FramePadding);
    return UI::MeasureString(label).x + pad.x * 2.0f + 2.0f;
}

// Width of a checkbox: frame square + inner spacing + label.
float CheckboxWidth(const string &in label) {
    return UI::MeasureString(label).x + UI::GetFrameHeight() + SP_XS;
}

// --- toolbar row helper ---------------------------------------------------
// One budget per visual row. ToolbarBegin() starts a new row: the previous row
// left the cursor on the next line, so its first control lands there too. Every
// following control announces its measured width and gets SameLine only when it
// still fits - otherwise it starts a new line. This is the single place that
// knows about rows; groups never reset the budget in the middle of a line.
float g_toolbarRowW = 0.0f;
float g_toolbarUsed = 0.0f;
bool g_toolbarFirst = true;

void ToolbarBegin() {
    g_toolbarRowW = UI::GetContentRegionAvail().x;
    g_toolbarUsed = 0.0f;
    g_toolbarFirst = true;
}

void ToolbarSlot(float width) {
    if (g_toolbarFirst) {
        g_toolbarFirst = false;
        g_toolbarUsed = width;
        return;
    }
    if (g_toolbarUsed + GAP_CONTROL + width > g_toolbarRowW) {
        // No SameLine(): the next item starts a new line.
        g_toolbarUsed = width;
        return;
    }
    UI::SameLine(0, GAP_CONTROL);
    g_toolbarUsed += GAP_CONTROL + width;
}

// Thin vertical rule between groups; when it does not fit, the row simply
// breaks and the next control starts the new line.
void ToolbarSeparator() {
    if (g_toolbarFirst) return;
    float w = GAP_GROUP * 2.0f + 1.0f;
    if (g_toolbarUsed + w > g_toolbarRowW) {
        g_toolbarFirst = true;
        return;
    }
    UI::SameLine(0, GAP_GROUP);
    vec2 pos = UI::GetCursorScreenPos();
    float h = UI::GetFrameHeight();
    UI::GetWindowDrawList().AddLine(vec2(pos.x, pos.y + SP_XS),
                                   vec2(pos.x, pos.y + h - SP_XS),
                                   g_palette.panelBorder, 1.0f);
    UI::Dummy(vec2(1.0f, h));
    g_toolbarUsed += w;
}

// --- status chip ----------------------------------------------------------

// Dot plus short text on a soft pill, right-aligned in the row that starts at
// rowStart. Drawn on the window draw list, so the layout cursor is untouched.
void StatusChipAt(vec2 rowStart, const vec4 &in dotCol, const string &in text) {
    float textH = UI::MeasureString("X", null, FS_LABEL).y;
    float h = textH + SP_S;
    float w = UI::MeasureString(text, null, FS_LABEL).x + SP_M + 10.0f;
    float rowW = UI::GetContentRegionAvail().x;
    float x = rowStart.x + rowW - w;
    if (x < rowStart.x) x = rowStart.x;

    UI::GetWindowDrawList().AddRectFilled(vec4(x, rowStart.y, w, h),
                                         g_palette.chipBg, h * 0.5f);
    UI::GetWindowDrawList().AddCircleFilled(
        vec2(x + SP_S + 2.0f, rowStart.y + h * 0.5f), STATUS_DOT_R, dotCol);
    UI::GetWindowDrawList().AddText(
        vec2(x + SP_S + CHIP_TEXT_INSET, rowStart.y + (h - textH) * 0.5f),
        TextMain(), text, null, FS_LABEL);
}

string SourceModeLabel() {
    if (S_SourceMode == MapSource::LocalMapPool) return "LOCAL MAP POOL";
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
    // One control row plus its padding. A fixed height left a dead strip
    // between the header and the tabs and let the text sit off-centre.
    float bandH = UI::GetFrameHeight() + SP_S * 2.0f;
    UI::PushStyleColor(UI::Col::ChildBg, g_palette.headerBg);
    UI::PushStyleVar(UI::StyleVar::WindowPadding, vec2(SP_M, SP_S));
    int flags = UI::WindowFlags::NoScrollbar | UI::WindowFlags::NoScrollWithMouse;
    if (UI::BeginChild("##header", vec2(0, bandH), UI::ChildFlags::None, flags)) {
        vec2 start = UI::GetCursorScreenPos();

        // One low row. The window title already says "Map Search", so the
        // header carries the live context: which mode is active and how many
        // maps it has, two-toned instead of one grey sentence.
        UI::PushFontSize(FS_BODY);
        TextTone(TextMain(),
                 S_SourceMode == MapSource::LocalMapPool ? "Local map pool" : "Server playlist");
        UI::PopFontSize();
        UI::SameLine(0, SP_S);
        UI::PushFontSize(FS_LABEL);
        TextTone(TextMuted(), tostring(g_entries.Length) + " maps");
        UI::PopFontSize();

        // The mode chip would repeat the active tab, so it is dropped and only
        // the dialog state stays - and only in server mode, where it means
        // something. Dot: blue when connected and loaded, red when connected
        // but nothing is loaded yet, idle grey when offline, busy while a
        // scan or vote runs.
        if (S_SourceMode == MapSource::ServerPlaylist) {
            string status = "no dialog";
            bool loaded = g_entries.Length > 0 || g_dialogPageCount > 0;
            vec4 dot = IdleCol();
            if (OnServer()) dot = loaded ? ConnectedCol() : ErrorCol();
            if (g_dialogPageCount > 0) {
                status = "dialog page " + tostring(g_dialogPage + 1) + " / " +
                         tostring(g_dialogPageCount);
            }
            if (g_pageScanActive || g_voteActive) dot = BusyCol();
            StatusChipAt(start, dot, status);
        }
    }
    UI::EndChild();
    UI::PopStyleVar();
    UI::PopStyleColor();
}

// --- source tabs ----------------------------------------------------------

// One segmented tab. The active one is a soft tinted fill with a 2 px accent
// bar on its bottom edge; inactive ones are flat text that lights up on hover.
// One segmented tab. Active: strong text, a soft tinted fill and a calm 2 px
// accent bar (the full accent is reserved for primary actions). Inactive:
// readable tinted text that lights up with a visible hover fill.
void SourceTabButton(MapSource mode, const string &in label, const vec4 &in tint,
                     float width, float height, vec2 pos) {
    bool active = S_SourceMode == mode;
    vec4 fill = TintFill(tint);
    vec4 labelCol = active ? TextMain() : MixCol(TextMuted(), tint, 0.30f);
    vec4 accent = MixCol(tint, TextMuted(), 0.45f);
    // Classic keeps the stock tab fill and text so the row matches Openplanet.
    if (ClassicTheme()) {
        fill = g_palette.tabActiveBg;
        labelCol = active ? g_palette.tabActiveText : TextMuted();
        accent = tint;
    }

    UI::PushStyleVar(UI::StyleVar::FrameBorderSize, 0.0f);
    UI::PushStyleColor(UI::Col::Button, active ? fill : NoColour());
    UI::PushStyleColor(UI::Col::ButtonHovered, active ? fill : g_palette.tabHoverBg);
    UI::PushStyleColor(UI::Col::ButtonActive, active ? fill : g_palette.tabHoverBg);
    UI::PushStyleColor(UI::Col::Text, labelCol);
    if (UI::Button(label + "##srctab" + tostring(int(mode)), vec2(width, height))) {
        if (S_SourceMode != mode) {
            S_SourceMode = mode;
            RefreshAll();
        }
    }
    if (active && !ClassicTheme()) {
        UI::GetWindowDrawList().AddRectFilled(
            vec4(pos.x, pos.y + height - TAB_ACCENT_H, width, TAB_ACCENT_H), accent);
    }
    UI::PopStyleColor(4);
    UI::PopStyleVar();
}

void DrawSourceTabs() {
    vec2 rowPos = UI::GetCursorScreenPos();
    float rowW = UI::GetContentRegionAvail().x;
    float gap = SP_XS;
    float tabW = (rowW - gap) * 0.5f;
    if (tabW < MIN_TAB_W) tabW = MIN_TAB_W;
    // Exactly one control row: the button is sized with the same height the
    // accent bar and the hairline use, so the label can never spill out of it.
    float tabH = UI::GetFrameHeight() + SP_XS;

    vec2 firstPos = UI::GetCursorScreenPos();
    SourceTabButton(MapSource::ServerPlaylist, "SERVER PLAYLIST", Gold(), tabW, tabH, firstPos);
    UI::SameLine(0, gap);
    vec2 secondPos = UI::GetCursorScreenPos();
    SourceTabButton(MapSource::LocalMapPool, "LOCAL MAP POOL", Teal(), tabW, tabH, secondPos);

    // A single hairline under the row turns the two buttons into one bar.
    UI::GetWindowDrawList().AddLine(vec2(rowPos.x, rowPos.y + tabH + 1.0f),
                                   vec2(rowPos.x + rowW, rowPos.y + tabH + 1.0f),
                                   g_palette.tileEdge, 1.0f);
    UI::Dummy(vec2(0, HAIRLINE_GAP));
}

// --- toolbar --------------------------------------------------------------

// Real condition for the Close dialog button: an InGameDialogs frame is open.
// g_listCard only covers the map list and g_dialogFound only the map dialog,
// but the button also exists to unwind a half-open menu. Guarded because the
// cached menu handle can be dead after a menu rebuild.
bool InGameDialogOpen() {
    bool open = false;
    try {
        if (g_ctnMenus !is null && g_ctnMenus.InGameDialogs !is null) {
            open = g_ctnMenus.InGameDialogs.CurrentFrame !is null;
        }
    } catch {
        open = false;
    }
    return open;
}

// Shared by the toolbar and the empty state so both show the same condition.
bool CanScanPages() {
    return g_listCard !is null && g_dialogPageCount > 1 &&
           !g_pageScanActive && !g_voteActive;
}

string ScanDisabledReason() {
    if (g_listCard is null) return "Open SELECT NEXT MAP first.";
    if (g_dialogPageCount <= 1) return "The dialog reports a single page.";
    if (g_pageScanActive) return "A page scan is already running.";
    if (g_voteActive) return "Wait for the vote to finish.";
    return "";
}

// Display-only shortening of g_scanStatus: Maps.as owns the full sentence for
// the log and the empty state owns the instruction, so the toolbar shows just
// the short state.
string ScanStatusDisplay(const string &in status) {
    string s = status;
    int cut = s.IndexOf(". Open SELECT NEXT MAP");
    if (cut >= 0) s = s.SubStr(0, cut);
    s = s.Replace(" (not the server playlist)", "");
    return s;
}

vec4 ScanStatusColour(const string &in status) {
    if (status.Contains("no network") || status.Contains("not connected") ||
        status.Contains("announced nothing")) return IdleCol();
    if (status.StartsWith("Channel scan:") || status.StartsWith("Server playlist:") ||
        status.StartsWith("Local map pool:")) return ReadyCol();
    return TextMuted();
}

// The one status zone under the toolbar: scan state, page scan progress and
// sheet import share it, each with a state colour instead of a hardcoded one.
void DrawStatusZone() {
    UI::Dummy(vec2(0, SP_XS));
    UI::Separator();
    UI::PushFontSize(FS_BODY);
    TextToneWrapped(ScanStatusColour(g_scanStatus), ScanStatusDisplay(g_scanStatus));
    if (g_pageScanStatus.Length > 0) {
        TextToneWrapped(g_pageScanActive ? BusyCol() : TextMuted(), g_pageScanStatus);
    }
    if (g_sheetStatus.Length > 0) {
        vec4 sheetCol = g_sheetError ? ErrorCol()
                        : (g_sheetImportActive ? BusyCol() : TextMuted());
        TextToneWrapped(sheetCol, g_sheetStatus);
    }
    UI::PopFontSize();
}

// One-line search field plus its single clear button. The hint is hand-drawn
// because UI::InputTextWithHint does not exist. Shared by the dashboard
// toolbar and the mini quick panel, so both edit the same g_query.
void DrawSearchRow() {
    ToolbarBegin();
    float xW = ButtonWidth("x");
    float searchW = UI::GetContentRegionAvail().x - xW - GAP_CONTROL;
    if (searchW < SEARCH_MIN_W) searchW = SEARCH_MIN_W;

    ToolbarSlot(searchW);
    UI::SetNextItemWidth(searchW);
    // Ctrl+F focuses the field. SetKeyboardFocusHere must sit immediately
    // before the input it targets.
    if ((UI::IsKeyDown(UI::Key::LeftCtrl) || UI::IsKeyDown(UI::Key::RightCtrl)) &&
        UI::IsKeyPressed(UI::Key::F) && UI::IsWindowFocused()) {
        UI::SetKeyboardFocusHere(0);
    }
    string previous = g_query;
    // No contour around the field in the themed layouts: the fill alone marks
    // it, like the Galaxy controls in event-calendar-dev. Classic keeps the
    // stock frame.
    bool framed = ClassicTheme();
    if (!framed) UI::PushStyleVar(UI::StyleVar::FrameBorderSize, 0.0f);
    g_query = UI::InputText("##query", g_query);
    if (!framed) UI::PopStyleVar();
    if (g_query != previous) OnQueryChanged();
    if (g_query.Length == 0 && !UI::IsItemActive()) {
        vec4 field = UI::GetItemRect();
        float hintH = UI::MeasureString("Search maps...", null, FS_BODY).y;
        UI::GetWindowDrawList().AddText(
            vec2(field.x + HINT_INSET, field.y + (field.w - hintH) * 0.5f),
            TextMuted(), "Search maps...", null, FS_BODY);
    }
    // Accent ring while the field owns the keyboard: same accent as the
    // selected row, so the active target is obvious at a glance.
    if (UI::IsItemActive()) {
        vec4 fr = UI::GetItemRect();
        UI::GetWindowDrawList().AddRect(
            vec4(fr.x - 1.0f, fr.y - 1.0f, fr.z + 2.0f, fr.w + 2.0f),
            AccentCol(), 3.0f, 1.5f);
    }

    ToolbarSlot(xW);
    if (ActionButton("x", g_query.Length > 0, "Nothing to clear.",
                     ButtonLevel::Ghost, vec2(xW, 0))) {
        g_query = "";
        OnQueryChanged();
    }
}

// The favourites filter has exactly one state (g_favouritesOnly, read by
// RebuildFilter), so every layout uses this one toggle instead of its own copy.
void FavouritesOnlyToggle() {
    bool favOnly = ThemedCheckbox("Favourites only", g_favouritesOnly);
    if (favOnly != g_favouritesOnly) {
        g_favouritesOnly = favOnly;
        RebuildFilter();
    }
}

void DrawToolbar() {
    // --- Row 1: search field + its single clear button ---
    DrawSearchRow();

    // --- Row 2 onwards: one budget for every group, so the groups share the
    // row while they fit and wrap as whole units when they do not. A group
    // never restarts the budget mid-row (that was what drew the dialog tools
    // on top of the view toggles).
    ToolbarBegin();

    // View group.
    ToolbarSlot(CheckboxWidth("Favourites only"));
    FavouritesOnlyToggle();
    ToolbarSlot(CheckboxWidth("Compact"));
    bool compact = ThemedCheckbox("Compact", S_CompactList);
    if (compact != S_CompactList) S_CompactList = compact;
    ToolbarSlot(CheckboxWidth("Mini"));
    // The mini layout has no toolbar, so this box is the fast way in; the
    // Appearance setting is the way back out.
    bool mini = ThemedCheckbox("Mini", S_MiniMode);
    if (mini != S_MiniMode) S_MiniMode = mini;

    ToolbarSeparator();

    // Data group.
    ToolbarSlot(ButtonWidth("Refresh"));
    if (SecondaryButton("Refresh")) RefreshAll();

    // Sheet import: Import uses the session cache when it has the URL, Reload
    // always downloads again.
    bool canImport = S_SheetUrl.Length > 0 && !g_sheetImportActive;
    string importReason = S_SheetUrl.Length == 0
        ? "Set the Google Sheet URL in Settings -> Sources."
        : "Import already running.";
    ToolbarSlot(ButtonWidth("Import sheet"));
    if (ActionButton("Import sheet", canImport, importReason, ButtonLevel::Secondary)) {
        StartSheetImport(false);
    }

    bool canReload = canImport && HasCachedSheet();
    string reloadReason = !HasCachedSheet()
        ? "Nothing cached yet: Import sheet downloads it once."
        : importReason;
    ToolbarSlot(ButtonWidth("Reload sheet"));
    if (ActionButton("Reload sheet", canReload, reloadReason, ButtonLevel::Ghost)) {
        StartSheetImport(true);
    }

    // --- Game dialog group: server playlist mode only ---
    if (S_SourceMode == MapSource::ServerPlaylist) {
        ToolbarSeparator();

        ToolbarSlot(CheckboxWidth("Read page"));
        bool dialogRead = ThemedCheckbox("Read page", S_UseDialogScan);
        if (dialogRead != S_UseDialogScan) {
            S_UseDialogScan = dialogRead;
            RefreshAll();
        }

        // Mirrors the General setting. Turning it on while a dialog is already
        // open enters cover mode immediately.
        ToolbarSlot(CheckboxWidth("Cover dialog"));
        bool cover = ThemedCheckbox("Cover dialog", S_CoverDialog);
        if (cover != S_CoverDialog) {
            S_CoverDialog = cover;
            if (cover && g_listCard !is null) {
                S_ShowWindow = true;
                EnterCoverMode();
            } else if (!cover) {
                ExitCoverMode();
            }
        }

        ToolbarSeparator();

        // Scan pages is the only primary action in this context.
        ToolbarSlot(ButtonWidth("Scan pages"));
        if (ActionButton("Scan pages", CanScanPages(), ScanDisabledReason(),
                         ButtonLevel::Primary)) {
            StartPageScan();
        }

        bool hasDialog = InGameDialogOpen();
        ToolbarSlot(ButtonWidth("Close dialog"));
        if (ActionButton("Close dialog", hasDialog, "No in-game dialog is open.",
                         ButtonLevel::Secondary)) {
            CloseTopDialog();
        }
        if (hasDialog) UI::SetItemTooltip("Close the topmost in-game dialog with its own Back action");

        if (S_Advanced) {
            ToolbarSlot(ButtonWidth("Dump dialog"));
            if (ActionButton("Dump dialog", g_dialogFound,
                             "Open the SELECT NEXT MAP dialog first.",
                             ButtonLevel::Ghost)) {
                DumpDialogTree();
            }
        }
    }

    if (g_pageScanActive) {
        float fraction = g_pageScanPages > 0
                             ? float(g_pageScanPage) / float(g_pageScanPages)
                             : 0.0f;
        UI::ProgressBar(fraction, vec2(-1, SP_L),
                        tostring(g_pageScanPage) + " / " + tostring(g_pageScanPages) + " pages");
    }

    DrawStatusZone();
}

// --- workspace: results list ---------------------------------------------

// One numbered step: a filled circle with the number, then the text. Drawn on
// the window draw list as part of the centred block.
// Filled dot with the step number, drawn at a cursor position that is already
// in screen coordinates. The caller indents the text with a Dummy, so the dot
// and its sentence always move together.
void DrawStepDot(vec2 pos, int number, float textH) {
    float cy = pos.y + textH * 0.5f;
    UI::GetWindowDrawList().AddCircleFilled(vec2(pos.x + STEP_DOT_R, cy),
                                           STEP_DOT_R, g_palette.chipBg);
    string n = tostring(number);
    vec2 nSize = UI::MeasureString(n, null, FS_LABEL);
    UI::GetWindowDrawList().AddText(
        vec2(pos.x + STEP_DOT_R - nSize.x * 0.5f, cy - nSize.y * 0.5f),
        TextMuted(), n, null, FS_LABEL);
}

// Centred empty state: short title, numbered steps and an optional primary
// action. Everything is placed through the normal cursor flow, so a long step
// wraps inside the panel instead of running past its edge, and the numbered
// dots stay attached to their text: mixing panel-relative and screen-relative
// coordinates was what pushed the dots and the first words off the left side.
// Returns true when the action was pressed.
bool EmptyState(const string &in title, const string &in step1 = "",
                const string &in step2 = "", const string &in step3 = "",
                const string &in buttonLabel = "", bool buttonEnabled = true,
                const string &in buttonReason = "") {
    array<string>@ steps = array<string>();
    if (step1.Length > 0) steps.InsertLast(step1);
    if (step2.Length > 0) steps.InsertLast(step2);
    if (step3.Length > 0) steps.InsertLast(step3);

    float avail = UI::GetContentRegionAvail().x;
    float dotW = STEP_DOT_R * 2.0f + GAP_CONTROL;
    float blockW = UI::MeasureString(title, null, FS_TITLE).x;
    for (uint i = 0; i < steps.Length; i++) {
        float w = dotW + UI::MeasureString(steps[i], null, FS_LABEL).x;
        if (w > blockW) blockW = w;
    }
    // A block wider than the panel is left-aligned and wraps instead of
    // sticking out on both sides.
    if (blockW > avail - SP_M * 2.0f) blockW = avail - SP_M * 2.0f;
    float padX = (avail - blockW) * 0.5f;
    if (padX < 0.0f) padX = 0.0f;

    float titleH = UI::MeasureString("X", null, FS_TITLE).y;
    float lineH = UI::MeasureString("X", null, FS_LABEL).y + SP_S;
    float buttonH = buttonLabel.Length > 0 ? UI::GetFrameHeight() + GAP_CONTROL : 0.0f;

    // Roughly vertical: bias the block slightly above the exact middle, which
    // reads better than a dead-centre block in a list panel.
    float blockH = titleH + GAP_CONTROL + lineH * float(steps.Length) + buttonH;
    float top = (UI::GetContentRegionAvail().y - blockH) * 0.40f;
    if (top < GAP_SECTION) top = GAP_SECTION;

    UI::Dummy(vec2(0, top));
    UI::PushFontSize(FS_TITLE);
    if (padX > 0.0f) {
        UI::Dummy(vec2(padX, 0));
        UI::SameLine(0, 0);
    }
    TextToneWrapped(TextMain(), title);
    UI::PopFontSize();

    for (uint i = 0; i < steps.Length; i++) {
        UI::Dummy(vec2(0, SP_XS));
        if (padX > 0.0f) {
            UI::Dummy(vec2(padX, 0));
            UI::SameLine(0, 0);
        }
        vec2 dotPos = UI::GetCursorScreenPos();
        float textH = UI::MeasureString(steps[i], null, FS_LABEL).y;
        DrawStepDot(dotPos, int(i) + 1, textH);
        UI::Dummy(vec2(dotW, 0));
        UI::SameLine(0, 0);
        UI::PushFontSize(FS_LABEL);
        TextToneWrapped(TextMuted(), steps[i]);
        UI::PopFontSize();
    }

    if (buttonLabel.Length == 0) return false;
    UI::Dummy(vec2(0, SP_XS));
    float bw = ButtonWidth(buttonLabel) + SP_M * 2.0f;
    float pad = (avail - bw) * 0.5f;
    if (pad > 0.0f) {
        UI::Dummy(vec2(pad, 0));
        UI::SameLine(0, 0);
    }
    return ActionButton(buttonLabel, buttonEnabled, buttonReason,
                        ButtonLevel::Primary, vec2(bw, 0));
}

// Each situation names its own cause and the next step. The primary button
// only repeats what the step text already says, so no new action is added.
void DrawEmptyState() {
    if (g_entries.Length == 0) {
        if (S_SourceMode == MapSource::LocalMapPool) {
            if (EmptyState("No maps in the local pool.",
                           "Install maps, then press Refresh.",
                           "Or switch to the server playlist tab.",
                           "", "Refresh")) RefreshAll();
        } else if (!g_serverConnected || !g_serverInfoFound) {
            if (EmptyState("No server playlist.",
                           "Join a server that announces its map list.",
                           "Press Refresh.",
                           "Or search the local map pool instead.", "Refresh")) RefreshAll();
        } else if (g_listCard is null) {
            if (EmptyState("Channel playlist is only in the game dialog.",
                           "Open SELECT NEXT MAP.",
                           "Pages are read automatically, or press Scan pages.",
                           "The result is cached per channel until it changes.",
                           "Scan pages", CanScanPages(), ScanDisabledReason())) {
                StartPageScan();
            }
        } else {
            EmptyState("The channel playlist is empty.");
        }
    } else {
        if (EmptyState("No map matches the current query.",
                       "Clear the search field.",
                       "Try a shorter part of the name, author or UID.",
                       "", "Clear search")) {
            g_query = "";
            OnQueryChanged();
        }
    }
}

// Favourite marker: a gold dot; a non-favourite keeps only a nearly invisible
// dot so the column stays aligned without reading as a dash.
void DrawFavouriteDot(bool favourite) {
    vec2 p = UI::GetCursorScreenPos();
    float colW = UI::GetContentRegionAvail().x;
    float cy = p.y + UI::GetTextLineHeight() * 0.5f;
    vec2 centre = vec2(p.x + colW * 0.5f, cy);
    if (favourite) {
        UI::GetWindowDrawList().AddCircleFilled(centre, 3.5f, Gold());
    } else {
        UI::GetWindowDrawList().AddCircleFilled(
            centre, 1.5f, MixCol(TextMuted(), g_palette.panelBg, 0.65f));
    }
}

void DrawResultsList(float width, float height) {
    UI::PushStyleColor(UI::Col::ChildBg, g_palette.panelBg);
    UI::PushStyleColor(UI::Col::Border, g_palette.panelBorder);
    if (UI::BeginChild("##results", vec2(width, height), true)) {
        PanelHeader("MAPS", tostring(CountMatches()) + " / " + tostring(g_entries.Length));

        if (g_filtered.Length == 0) {
            DrawEmptyState();
        } else {
            // ListClipper draws only the rows that are on screen, so a 400 map
            // list costs the same as a 10 map list.
            int flags = UI::TableFlags::RowBg | UI::TableFlags::ScrollY |
                        UI::TableFlags::NoSavedSettings;
            int columns = g_anyAuthor ? 3 : 2;
            // A gentle hover and a clear selected row: Header is transparent so
            // the tileActive row fill below shows through.
            UI::PushStyleColor(UI::Col::Header, NoColour());
            UI::PushStyleColor(UI::Col::HeaderHovered, g_palette.tileHover);
            UI::PushStyleColor(UI::Col::HeaderActive, g_palette.tileActive);
            // Exact size so the table fills the child and owns the scrollbar:
            // with both scrolling, each one shrinks the other's width every
            // frame and the list flickers, especially after a resolution change.
            vec2 tableSize = UI::GetContentRegionAvail();
            vec2 tableOuter = vec2(tableSize.x > 0 ? tableSize.x : 0,
                                  tableSize.y > 0 ? tableSize.y : 0);
            if (UI::BeginTable("##maplist", columns, flags, tableOuter)) {
                UI::TableSetupColumn("", UI::TableColumnFlags::WidthFixed, STAR_COL_W);
                UI::TableSetupColumn("NAME", UI::TableColumnFlags::WidthStretch, 3.0f);
                if (g_anyAuthor) {
                    UI::TableSetupColumn("AUTHOR", UI::TableColumnFlags::WidthStretch, 1.0f);
                }
                UI::TableHeadersRow();
                UI::ListClipper clipper(int(g_filtered.Length));
                while (clipper.Step()) {
                    for (int row = clipper.DisplayStart; row < clipper.DisplayEnd; row++) {
                        MapEntry@ entry = g_filtered[row];
                        bool selected = entry.name == g_selectedName;
                        UI::TableNextRow();
                        if (selected) {
                            UI::TableSetBgColor(UI::TableBgTarget::RowBg0, SelectionFill());
                            UI::TableSetBgColor(UI::TableBgTarget::RowBg1, SelectionFill());
                        }
                        UI::TableSetColumnIndex(0);
                        DrawFavouriteDot(IsFavourite(entry.nameLower));
                        UI::TableSetColumnIndex(1);
                        UI::PushID(row);
                        // Keep the Selectable for click / double-click /
                        // selection, but when ManiaPlanet colours are on, make
                        // its plain label transparent and paint the coloured
                        // name over the same row: same glyphs, same width, so
                        // the overlay covers the hidden label exactly. The
                        // clip rect stops it at this cell's edge, never in the
                        // AUTHOR column.
                        bool colourName = S_NameColours && entry.rawName.Length > 0;
                        float nameW = UI::GetContentRegionAvail().x;
                        if (colourName) UI::PushStyleColor(UI::Col::Text, NoColour());
                        // Voting stays an explicit action: a single click only
                        // selects, a double click or Enter votes.
                        if (UI::Selectable(entry.name, selected,
                                           UI::SelectableFlags::AllowDoubleClick)) {
                            g_selectedName = entry.name;
                            if (UI::IsMouseDoubleClicked(UI::MouseButton::Left)) TryVoteSelected();
                        }
                        if (colourName) UI::PopStyleColor();
                        vec4 rowRect = UI::GetItemRect();
                        UI::PopID();
                        if (colourName) {
                            UI::SameLine(0, 0);
                            UI::SetCursorScreenPos(vec2(rowRect.x, rowRect.y));
                            UI::GetWindowDrawList().PushClipRect(
                                vec4(rowRect.x, rowRect.y, nameW, rowRect.w), true);
                            DrawMpName(entry.rawName, TextMain());
                            UI::GetWindowDrawList().PopClipRect();
                        }
                        if (!g_anyAuthor) continue;
                        UI::TableSetColumnIndex(2);
                        UI::PushFontSize(FS_BODY);
                        // Truncate to the real column width, so the author can
                        // never be clipped by the window edge.
                        float authorW = UI::GetContentRegionAvail().x;
                        TextTone(TextMuted(), entry.author.Length > 0
                                              ? FitText(entry.author, authorW, FS_BODY)
                                              : "-");
                        UI::PopFontSize();
                    }
                }
                UI::EndTable();
            }
            UI::PopStyleColor(3);
        }
    }
    UI::EndChild();
    UI::PopStyleColor(2);
}

// --- workspace: details card ---------------------------------------------

void DetailRow(const string &in label, const string &in value) {
    UI::PushFontSize(FS_LABEL);
    TextTone(TextMuted(), label);
    UI::PopFontSize();
    UI::PushFontSize(FS_BODY);
    // Wrapped, so a long UID can never leave the panel.
    if (value.Length > 0) UI::TextWrapped(value);
    else TextTone(TextDim(), "-");
    UI::PopFontSize();
    UI::Dummy(vec2(0, SP_S));
}

// Same row, but the value keeps its ManiaPlanet colours. A value too wide for
// the card falls back to wrapped plain text instead of drawing past the edge.
void DetailRowMp(const string &in label, const string &in raw, const vec4 &in fallback) {
    UI::PushFontSize(FS_LABEL);
    TextTone(TextMuted(), label);
    UI::PopFontSize();
    UI::PushFontSize(FS_BODY);
    if (raw.Length > 0) {
        string plain = StripManiaCodes(raw);
        if (S_NameColours &&
            UI::MeasureString(plain, null, FS_BODY).x <= UI::GetContentRegionAvail().x) {
            DrawMpName(raw, fallback);
        } else {
            UI::TextWrapped(plain);
        }
    } else {
        TextTone(TextDim(), "-");
    }
    UI::PopFontSize();
    UI::Dummy(vec2(0, SP_S));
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

// Shared by the details card and the compact action row. The map dialog has to
// be open: the game sends a call vote only from its own dialog, and this build
// gives no safe way to open that dialog from a script.
bool CanVoteNow(bool hasSel) {
    return hasSel && g_listCard !is null && !g_voteActive && !g_pageScanActive;
}

string VoteDisabledReason(bool hasSel) {
    if (!hasSel) return "Select a map first.";
    if (g_listCard is null) return "Open SELECT NEXT MAP first.";
    if (g_voteActive) return "Wait for the vote to finish.";
    if (g_pageScanActive) return "Wait for the page scan to finish.";
    return "";
}

// No selection: a centred hint with a short rule under it. The action row
// below stays visible (disabled) so the card never jumps.
void DrawNoSelectionHint() {
    UI::Dummy(vec2(0, SP_L));
    vec2 rowStart = UI::GetCursorScreenPos();
    float avail = UI::GetContentRegionAvail().x;
    string hint = "Select a map in the list";
    float w = UI::MeasureString(hint, null, FS_BODY).x;
    float pad = (avail - w) * 0.5f;
    if (pad > 0) {
        UI::Dummy(vec2(pad, 0));
        UI::SameLine(0, 0);
    }
    TextTone(TextMuted(), hint);
    float textH = UI::MeasureString("X", null, FS_BODY).y;
    float cx = rowStart.x + avail * 0.5f;
    UI::GetWindowDrawList().AddLine(vec2(cx - SP_XL, rowStart.y + textH + SP_XS),
                                   vec2(cx + SP_XL, rowStart.y + textH + SP_XS),
                                   g_palette.panelBorder, 1.0f);
    UI::Dummy(vec2(0, SP_M));
}

// Favourite toggle and the two vote actions. Shared by the details card, the
// compact action row and the mini quick panel, so the labels, levels and
// disabled reasons can never drift apart. Call it inside a ToolbarBegin row.
void DrawFavouriteVoteButtons(MapEntry@ sel, bool hasSel) {
    bool fav = hasSel && IsFavourite(sel.nameLower);
    string favLabel = fav ? "Remove favourite" : "Favourite";
    bool canVote = CanVoteNow(hasSel);
    string voteReason = VoteDisabledReason(hasSel);

    ToolbarSlot(ButtonWidth(favLabel));
    if (ActionButton(favLabel, hasSel, "Select a map first.", ButtonLevel::Secondary)) {
        ToggleFavourite(sel.nameLower);
        if (g_favouritesOnly) RebuildFilter();
    }

    // The only primary action of this context.
    ToolbarSlot(ButtonWidth("Vote set"));
    if (ActionButton("Vote set", canVote, voteReason, ButtonLevel::Primary)) {
        StartVote(sel.name);
    }

    ToolbarSlot(ButtonWidth("Vote jump"));
    if (ActionButton("Vote jump", canVote, voteReason, ButtonLevel::Secondary)) {
        StartVoteJump(sel.name);
    }
}

// The one action set: the details card and the compact row draw the same
// buttons, in the same order, with the same levels. ToolbarBegin/Slot wraps
// them when the card is narrow.
void DrawMapActionButtons(MapEntry@ sel, bool hasSel) {
    bool hasUid = hasSel && sel.uid.Length > 0;

    ToolbarBegin();

    ToolbarSlot(ButtonWidth("Copy name"));
    if (ActionButton("Copy name", hasSel, "Select a map first.", ButtonLevel::Secondary)) {
        IO::SetClipboard(sel.name);
    }

    ToolbarSlot(ButtonWidth("Copy UID"));
    if (ActionButton("Copy UID", hasUid, "The selected map has no UID.",
                     ButtonLevel::Secondary)) {
        IO::SetClipboard(sel.uid);
    }

    DrawFavouriteVoteButtons(sel, hasSel);
}

void DrawDetailsCard(float width, float height) {
    UI::PushStyleColor(UI::Col::ChildBg, g_palette.panelBg);
    UI::PushStyleColor(UI::Col::Border, g_palette.panelBorder);
    if (UI::BeginChild("##details", vec2(width, height), true)) {
        PanelHeader("MAP DETAILS", "");

        MapEntry@ sel = SelectedEntry();
        bool hasSel = sel !is null;
        if (!hasSel) {
            DrawNoSelectionHint();
        } else {
            if (g_query.Length > 0 && !SelectedVisible()) {
                UI::PushFontSize(FS_LABEL);
                TextToneWrapped(Gold(), "Hidden by the current search. Clear the query to see it in the list.");
                UI::PopFontSize();
            }
            UI::PushFontSize(FS_TITLE);
            // Coloured spans need the raw name; a name too wide for the card
            // falls back to wrapped plain text so nothing is clipped.
            if (S_NameColours && sel.rawName.Length > 0 &&
                UI::MeasureString(sel.name, null, FS_TITLE).x <= UI::GetContentRegionAvail().x) {
                DrawMpName(sel.rawName, TextMain());
            } else {
                UI::TextWrapped(sel.name);
            }
            UI::PopFontSize();
            UI::Dummy(vec2(0, SP_XS));
            // The dialog exposes the author only for the map highlighted in the
            // game, so it is shown when that map is the selected one.
            string authorText = sel.rawAuthor.Length > 0 ? sel.rawAuthor : sel.author;
            if (authorText.Length == 0 && g_infoAuthor.Length > 0 &&
                g_infoMapName.ToLower() == sel.name.ToLower()) {
                authorText = g_infoAuthor;
            }
            DetailRowMp("AUTHOR", authorText, TextMuted());
            if (authorText.Length == 0 && S_SourceMode == MapSource::ServerPlaylist) {
                UI::PushFontSize(FS_LABEL);
                TextToneWrapped(TextMuted(), "The game dialog only shows the author of the map selected in the game, not for every row.");
                UI::PopFontSize();
            }
            DetailRow("SOURCE", SourceLabel(sel.source));
            DetailRow("UID", sel.uid);
        }

        UI::Dummy(vec2(0, SP_S));
        DrawMapActionButtons(sel, hasSel);

        // One fixed place for the vote status: under the actions.
        if (g_voteStatus.Length > 0) {
            UI::Dummy(vec2(0, HAIRLINE_GAP));
            UI::PushFontSize(FS_LABEL);
            TextToneWrapped(VoteStatusColour(), g_voteStatus);
            UI::PopFontSize();
        }
    }
    UI::EndChild();
    UI::PopStyleColor(2);
}

// --- workspace: two columns ----------------------------------------------

// Compact view: the details card is hidden, so the same actions live in one
// row under the full-width list - same set, order and levels as the card.
void DrawCompactActions() {
    MapEntry@ sel = SelectedEntry();
    bool hasSel = sel !is null;
    DrawMapActionButtons(sel, hasSel);

    // Truncated to the width that is really free after the buttons.
    if (g_voteStatus.Length > 0) {
        UI::SameLine(0, GAP_CONTROL);
        float freeW = UI::GetContentRegionAvail().x - GAP_CONTROL;
        if (freeW < MIN_FOOTER_TEXT_W) freeW = MIN_FOOTER_TEXT_W;
        UI::PushFontSize(FS_LABEL);
        TextTone(VoteStatusColour(), FitText(g_voteStatus, freeW, FS_LABEL));
        UI::PopFontSize();
    }
}

void DrawWorkspace() {
    vec2 avail = UI::GetContentRegionAvail();
    // The footer is drawn after the workspace: reserve it plus one gap and
    // never inflate past what is left, so a wrapped toolbar cannot push the
    // footer out of the window.
    float bodyH = avail.y - (FOOTER_H + GAP_CONTROL);
    if (bodyH < 0.0f) bodyH = 0.0f;

    // Compact: no details card, the list spans the window and one action row
    // under it keeps Copy / Favourite / Vote reachable.
    if (S_CompactList) {
        float actionH = UI::GetFrameHeight() + GAP_CONTROL;
        float listH = bodyH - actionH;
        if (listH < 0.0f) listH = 0.0f;
        DrawResultsList(avail.x, listH);
        DrawCompactActions();
        return;
    }

    float contentW = avail.x - SPLIT_W;
    if (contentW < MIN_CONTENT_W) contentW = MIN_CONTENT_W;

    // Clamp both panels: prefer 170 / 140, fall back to 170 / 120, and if even
    // that cannot fit split evenly instead of letting one panel collapse.
    float minDetail = MIN_DETAIL_W;
    float minList = MIN_LIST_NEXT_TO_DETAIL_W;
    if (minDetail + minList > contentW) minList = MIN_LIST_W;
    if (minDetail + minList > contentW) {
        minDetail = contentW * 0.5f;
        minList = contentW * 0.5f;
    }
    float detailW = contentW * g_detailRatio;
    if (detailW < minDetail) detailW = minDetail;
    if (detailW > contentW - minList) detailW = contentW - minList;
    float listW = contentW - detailW;

    DrawResultsList(listW, bodyH);
    UI::SameLine(0, 0);

    // Drag handle between the two panes. InvisibleButton keeps it out of the
    // layout's visual language while IsItemActive + GetMouseDragDelta drive the
    // ratio; the start ratio is latched so the drag never compounds.
    UI::InvisibleButton("##split", vec2(SPLIT_W, bodyH));
    vec4 splitRect = UI::GetItemRect();
    bool splitHover = UI::IsMouseHoveringRect(vec2(splitRect.x, splitRect.y),
                                             vec2(splitRect.x + splitRect.z,
                                                  splitRect.y + splitRect.w));
    if (splitHover || UI::IsItemActive()) UI::SetMouseCursor(UI::MouseCursor::ResizeEW);

    // Rest: visible but quiet; hover: brighter; dragging: brightest.
    vec4 gripCol = g_palette.panelBorder;
    if (UI::IsItemActive()) gripCol = BusyCol();
    else if (splitHover) gripCol = MixCol(g_palette.panelBorder, TextMain(), 0.45f);
    UI::GetWindowDrawList().AddRectFilled(
        vec4(splitRect.x + SPLIT_W * 0.5f - SPLIT_GRIP_W * 0.5f,
             splitRect.y + bodyH * 0.5f - SPLIT_GRIP_H * 0.5f,
             SPLIT_GRIP_W, SPLIT_GRIP_H),
        gripCol);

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

// Width of a status chip for the given text.
float ChipWidth(const string &in text) {
    return UI::MeasureString(text, null, FS_LABEL).x + SP_M + 10.0f;
}

// Draws one chip at (x, y) and returns the x for the next chip. Chips are the
// footer's badges: a coloured dot plus a short value.
float DrawChipAt(float x, float y, const vec4 &in dotCol, const string &in text) {
    float textH = UI::MeasureString("X", null, FS_LABEL).y;
    float h = textH + SP_S;
    float w = ChipWidth(text);
    UI::GetWindowDrawList().AddRectFilled(vec4(x, y, w, h), g_palette.chipBg, h * 0.5f);
    UI::GetWindowDrawList().AddCircleFilled(
        vec2(x + SP_S + 2.0f, y + h * 0.5f), STATUS_DOT_R, dotCol);
    UI::GetWindowDrawList().AddText(
        vec2(x + SP_S + CHIP_TEXT_INSET, y + (h - textH) * 0.5f),
        TextMain(), text, null, FS_LABEL);
    return x + w + SP_XS;
}

void DrawFooter() {
    // A badge row like the one in the user's README header: overall state,
    // map count, dialog page, scan progress and the live callvote, then the
    // version on the right. All values are read-only.
    string text = "Ready";
    vec4 dot = IdleCol();
    if (g_sheetError) {
        text = "Sheet import failed";
        dot = ErrorCol();
    } else if (g_voteStatus.StartsWith("Vote stopped")) {
        text = "Vote failed";
        dot = ErrorCol();
    } else if (g_pageScanActive) {
        text = "Scanning pages...";
        dot = BusyCol();
    } else if (g_voteActive) {
        text = "Vote in progress...";
        dot = BusyCol();
    } else if (S_SourceMode == MapSource::ServerPlaylist && g_dialogPageCount == 0) {
        text = "No dialog open";
    } else if (g_entries.Length > 0) {
        text = "Playlist loaded";
        dot = ReadyCol();
    }

    UI::PushFontSize(FS_LABEL);
    vec2 start = UI::GetCursorScreenPos();
    float rowW = UI::GetContentRegionAvail().x;
    float textH = UI::MeasureString("X", null, FS_LABEL).y;

    string right = "v" + PLUGIN_VERSION;
    float rightW = UI::MeasureString(right, null, FS_LABEL).x;
    float limit = start.x + rowW - rightW - FOOTER_VERSION_GAP;

    float x = DrawChipAt(start.x, start.y, dot, text);
    if (x < limit) {
        x = DrawChipAt(x, start.y, ReadyCol(),
                       tostring(g_entries.Length) + " maps");
    }
    if (g_dialogPageCount > 0 && x < limit) {
        x = DrawChipAt(x, start.y, IdleCol(),
                       "dialog " + tostring(g_dialogPage + 1) + "/" +
                       tostring(g_dialogPageCount));
    }
    if (g_pageScanActive && x < limit) {
        x = DrawChipAt(x, start.y, BusyCol(),
                       "scan " + tostring(g_pageScanPage) + "/" +
                       tostring(g_pageScanPages));
    }
    if (VoteStateActive() && x < limit) {
        x = DrawChipAt(x, start.y, BusyCol(),
                       "vote " + tostring(VoteStateYes()) + " / " +
                       tostring(VoteStateNo()));
    }

    UI::Dummy(vec2(0, textH + SP_S));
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

// Shared guard for Enter and double click: a map is selected, the map dialog is
// open and no scan or vote is running. StartVote() re-checks the rest.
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
    if (!hasCard) {
        g_autoScanArmed = false;
        // A really closed dialog (no pager at all) gets a fresh scan when it
        // reopens, even if the page count is unchanged: the previous scan may
        // have failed. Mid-scan page transitions keep the pager, so this can
        // not restart a running scan.
        if (g_dialogPageCount == 0 && !g_pageScanActive) g_lastAutoScanKey = "";
    }
    g_hadListCard = hasCard;

    if (!S_AutoScanDialog || !g_autoScanArmed) return;
    if (g_dialogPageCount <= 1 || g_pageScanActive || g_voteActive) return;
    // One scan per channel list. Scanning flips pages, and every page change
    // recreates the card, so re-arming on that alone would restart the scan
    // immediately: the map list would empty and refill forever.
    string key = CurrentServerKey() + "|" + tostring(g_dialogPageCount) + "|" +
                 tostring(g_serverChallengeCount);
    if (key == g_lastAutoScanKey) {
        g_autoScanArmed = false;
        return;
    }
    g_lastAutoScanKey = key;
    g_autoScanArmed = false;
    StartPageScan();
}

// --- about & support ------------------------------------------------------

// One support link: disabled with a hint when its URL setting is empty.
void SupportLinkButton(const string &in label, const string &in url) {
    UI::BeginDisabled(url.Length == 0);
    if (SecondaryButton(label, vec2(-1, 0)) && url.Length > 0) OpenBrowserURL(url);
    if (url.Length > 0) UI::SetItemTooltip(url);
    else UI::SetItemTooltip("No URL configured. Set it in Settings -> About.");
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
    UI::Dummy(vec2(0, SP_S));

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

// --- mini quick panel -----------------------------------------------------
// A really small window for changing the map: search, a short list and the
// three essential actions. No tabs, header card, details card or footer. It
// reads and writes the same state as the dashboard (g_query, g_filtered,
// g_selectedName), so both layouts always agree.

// Short results list: the same clipper pattern as the dashboard table, but
// two columns only (favourite dot, name) so a row stays readable at 380 px.
void DrawMiniResultsList(float height) {
    UI::PushStyleColor(UI::Col::ChildBg, g_palette.panelBg);
    UI::PushStyleColor(UI::Col::Border, g_palette.panelBorder);
    if (UI::BeginChild("##miniresults", vec2(0, height), true)) {
        if (g_filtered.Length == 0) {
            UI::PushFontSize(FS_LABEL);
            TextTone(TextMuted(), g_entries.Length == 0 ? "No maps." : "No match.");
            UI::PopFontSize();
        } else {
            int flags = UI::TableFlags::RowBg | UI::TableFlags::ScrollY |
                        UI::TableFlags::NoSavedSettings;
            UI::PushStyleColor(UI::Col::Header, NoColour());
            UI::PushStyleColor(UI::Col::HeaderHovered, g_palette.tileHover);
            UI::PushStyleColor(UI::Col::HeaderActive, g_palette.tileActive);
            // Give the table an exact size: it fills the child, so the child
            // never overflows. Otherwise both the child and the table grow
            // scrollbars, each one shrinking the other's width every frame -
            // the map list flickers, especially after a resolution change.
            vec2 tableSize = UI::GetContentRegionAvail();
            vec2 tableOuter = vec2(tableSize.x > 0 ? tableSize.x : 0,
                                  tableSize.y > 0 ? tableSize.y : 0);
            if (UI::BeginTable("##minimaplist", 2, flags, tableOuter)) {
                UI::TableSetupColumn("", UI::TableColumnFlags::WidthFixed, STAR_COL_W);
                UI::TableSetupColumn("NAME", UI::TableColumnFlags::WidthStretch, 1.0f);
                UI::ListClipper clipper(int(g_filtered.Length));
                while (clipper.Step()) {
                    for (int row = clipper.DisplayStart; row < clipper.DisplayEnd; row++) {
                        MapEntry@ entry = g_filtered[row];
                        bool selected = entry.name == g_selectedName;
                        UI::TableNextRow();
                        if (selected) {
                            UI::TableSetBgColor(UI::TableBgTarget::RowBg0, SelectionFill());
                            UI::TableSetBgColor(UI::TableBgTarget::RowBg1, SelectionFill());
                        }
                        UI::TableSetColumnIndex(0);
                        DrawFavouriteDot(IsFavourite(entry.nameLower));
                        UI::TableSetColumnIndex(1);
                        UI::PushID(row);
                        // A single click only selects; the vote stays an
                        // explicit action in the row below (or Enter).
                        if (UI::Selectable(entry.name, selected)) g_selectedName = entry.name;
                        UI::PopID();
                    }
                }
                UI::EndTable();
            }
            UI::PopStyleColor(3);
        }
    }
    UI::EndChild();
    UI::PopStyleColor(2);
}

// The three essential actions, through the same shared helper as the details
// card, so labels, levels and disabled reasons are identical.
void DrawMiniActions() {
    MapEntry@ sel = SelectedEntry();
    bool hasSel = sel !is null;
    ToolbarBegin();
    DrawFavouriteVoteButtons(sel, hasSel);
}

// One short line under the actions: the same priority order as the footer,
// trimmed to a single line.
void DrawMiniStatus() {
    string text = tostring(g_filtered.Length) + " maps";
    vec4 col = TextMuted();
    if (g_voteActive) {
        text = g_voteStatus.Length > 0 ? g_voteStatus : "Vote in progress...";
        col = VoteStatusColour();
    } else if (g_voteStatus.StartsWith("Vote stopped")) {
        text = g_voteStatus;
        col = VoteStatusColour();
    } else if (g_pageScanActive) {
        text = "Scanning pages " + tostring(g_pageScanPage) + "/" + tostring(g_pageScanPages);
        col = BusyCol();
    } else if (S_SourceMode == MapSource::ServerPlaylist && g_dialogPageCount == 0) {
        text = "No dialog open";
        col = IdleCol();
    } else if (g_filtered.Length != g_entries.Length) {
        text = tostring(g_filtered.Length) + " / " + tostring(g_entries.Length) + " maps";
    }
    UI::PushFontSize(FS_LABEL);
    TextTone(col, FitText(text, UI::GetContentRegionAvail().x, FS_LABEL));
    UI::PopFontSize();
}

void DrawMiniLayout() {
    DrawSearchRow();
    UI::Dummy(vec2(0, SP_XS));
    // Same filter as the dashboard, on its own line so it fits at 380 px.
    FavouritesOnlyToggle();
    UI::Dummy(vec2(0, SP_XS));

    // Reserve the action row and the status line, so the list shrinks with
    // the window instead of pushing them out of it. At a narrow panel width
    // the three actions wrap to a second line, so reserve one row per line
    // the toolbar will actually use; otherwise "Vote jump" is drawn below the
    // window edge.
    float frameH = UI::GetFrameHeight();
    float rowW = UI::GetContentRegionAvail().x;
    // The longest possible labels, so the estimate can only add a row - never
    // hide one.
    float actionsW = ButtonWidth("Remove favourite") + GAP_CONTROL +
                     ButtonWidth("Vote set") + GAP_CONTROL +
                     ButtonWidth("Vote jump");
    int actionRows = actionsW <= rowW ? 1 : 2;
    float statusH = UI::MeasureString("X", null, FS_LABEL).y;
    float actionsH = frameH * actionRows + (actionRows - 1) * SP_S;
    float listH = UI::GetContentRegionAvail().y -
                  (actionsH + SP_XS + statusH + GAP_CONTROL);
    // Whole pixels: at a fractional UI scale the measured heights are
    // fractional, and a child that changes height by a fraction of a pixel
    // makes its scrollbar appear and disappear - the map list flickers.
    listH = Math::Floor(listH);
    if (listH < Math::Floor(frameH * 2.0f)) listH = Math::Floor(frameH * 2.0f);

    DrawMiniResultsList(listH);
    DrawMiniActions();
    DrawMiniStatus();
}

// --- entry point ----------------------------------------------------------

void DrawMapSearchWindow() {
    g_windowFocused = UI::IsWindowFocused(UI::FocusedFlags::RootAndChildWindows);
    HandleListKeys();
    if (S_MiniMode) {
        DrawMiniLayout();
        return;
    }
    DrawHeaderCard();
    DrawSourceTabs();
    DrawToolbar();
    DrawWorkspace();
    DrawFooter();
}

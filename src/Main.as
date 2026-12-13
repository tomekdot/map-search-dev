// Map Search - entry points.
// The window lives in RenderInterface(), because Openplanet suppresses Render()
// during active driving and the map list is most useful inside a server.

const string PLUGIN_VERSION = "0.1.7-dev";
const string RELOAD_MARKER_NAME = ".agent-reload";
const string WINDOW_POPUP_ID = "Map Search###mapsearchmodal";

Meta::Plugin@ g_selfPlugin;
uint64 g_lastRefreshMs = 0;
// Last Mini mode the window was sized for, so a switch resizes it once.
int g_lastMiniMode = -1;

// The marker lives next to the plugin sources, wherever Openplanet has them.
// No absolute path, so the same code works on any machine.
string ReloadMarkerPath() {
    Meta::Plugin@ plugin = Meta::ExecutingPlugin();
    string base = "";
    if (plugin !is null) base = plugin.SourcePath;
    if (base.Length == 0) base = IO::FromStorageFolder("");
    if (!base.EndsWith("/") && !base.EndsWith("\\")) base += "/";
    return base + RELOAD_MARKER_NAME;
}

void Main() {
    @g_selfPlugin = Meta::ExecutingPlugin();
    if (S_ShowOnStart) S_ShowWindow = true;
    LoadFavourites();
    startnew(AgentReloadLoop);

    RefreshAll();
    LogPoolSample();
    // Palette values are computed on demand, so refresh before reporting them:
    // the shell alpha is what decides whether the game HUD can shine through.
    RefreshPalette();
    print("[mapsearch] theme=" + tostring(int(S_Theme)) +
          " glass=" + tostring(GlassAlpha()) +
          " windowBg.a=" + tostring(g_palette.windowBg.w) +
          " panelBg.a=" + tostring(g_palette.panelBg.w) + ".");
    print("[mapsearch] Loaded " + PLUGIN_VERSION + ". mode=" + tostring(int(S_SourceMode)) +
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
    string marker = ReloadMarkerPath();
    while (true) {
        sleep(1000);
        if (IO::FileExists(marker)) {
            IO::Delete(marker);
            if (g_selfPlugin !is null) Meta::ReloadPlugin(g_selfPlugin);
            return;
        }
    }
}

bool HotkeyAltHeld() {
    return UI::IsKeyDown(UI::Key::LeftAlt) || UI::IsKeyDown(UI::Key::RightAlt);
}

void ToggleMapSearchWindow() {
    S_ShowWindow = !S_ShowWindow;
}

// Opens the in-game SELECT NEXT MAP dialog through the game's own menu
// callbacks, one step per settle period.
//
// Path A (vote):
//   1 ShowMenu(InGameDialogs) -> 2 DialogInGameMenu_OnAdvanced
//   -> 3 DialogInGameMenuAdvanced_OnVote -> 4 wait until the list appears
//
// Path B (server settings, only when path A produced no map list):
//   6 ShowMenu(InGameDialogs) -> 7 DialogInGameMenu_OnServerSettings
//   -> 8 find the CGameControlCardGeneric whose live entry string contains
//        "go to map" (the game's own CallVote action), click its button once
//   -> 4 wait until the list appears
//
// Every step is logged, and the sequence stops when a step throws. Once the
// list appears the plugin remembers that it opened the dialog, so it can close
// it again after the page scan.
//
// Unwind: the frame on InGameDialogs at the start is remembered. If a step does
// not change the frame, or the list never appears, Back() is called at most
// OPEN_MAX_BACKS times - and only while the current frame is NOT the original
// one - so a half-opened menu is closed again without ever backing out of a
// dialog the user had open before us.
const int OPEN_SETTLE_MS = 250;
const int OPEN_MAX_BACKS = 3;
const int OPEN_MAX_LIST_TRIES = 12;
const int OPEN_MAX_CARD_TRIES = 12;
// The game's own action string on the ButtonChangeMap card (Stack: StrInt1).
const string GO_TO_MAP_MATCH = "go to map";
int g_openStep = 0;
int g_openTries = 0;
uint64 g_openLastMs = 0;
CGameMenuFrame@ g_openOriginalFrame = null;
bool g_openOriginalKnown = false;
CGameMenuFrame@ g_openStepFrame = null;
bool g_openPendingCheck = false;
int g_openBacks = 0;
// Path B bookkeeping: at most one server settings attempt per opener run.
bool g_openServerPathPending = false;
bool g_openServerPathStarted = false;
// The verified card click: at most one control per opener run.
CGameControlCardGeneric@ g_openCard = null;
CControlButton@ g_openCardButton = null;
string g_openCardEntry = "";
string g_openCardEntryField = "";
CControlBase@ g_openClickedCtl = null;
int g_openScanBudget = 0;

void OpenMapDialog() {
    // Refused on purpose. Verified live in this build: ShowMenu(InGameDialogs)
    // does not open the dialog when no game menu is on screen. It leaves the
    // menu half-open instead and ESC stops working until the game restarts.
    // There is no other scriptable way to open SELECT NEXT MAP, so the vote is
    // only available while the player has that dialog open. Do not re-enable
    // this path - the step machine below stays as documentation of the tried
    // route, but nothing calls it any more.
    print("[mapsearch] open dialog: refused (ShowMenu breaks ESC in this build); " +
          "open SELECT NEXT MAP with the game menu.");
}

void LogOpenStep(const string &in what, bool ok) {
    print("[mapsearch] open dialog: " + what + "=" + tostring(ok));
}

string FrameTag(CGameMenuFrame@ frame) {
    if (frame is null) return "null";
    return "'" + frame.IdName + "'";
}

void StartOpenUnwind(const string &in reason) {
    print("[mapsearch] open dialog: unwinding (" + reason + ").");
    g_openBacks = 0;
    g_openPendingCheck = false;
    g_openStep = 5;
}

// On failure, print what the game actually put on screen: the frame id and a
// bounded control dump. Without it the log only says "did not appear", which
// cannot tell a wrong callback from a wrong menu.
void DumpOpenFailure(CGameMenu@ dialogs) {
    if (dialogs is null) return;
    print("[mapsearch] open dialog: no map list, current frame " +
          FrameTag(dialogs.CurrentFrame) + ".");
    if (dialogs.CurrentFrame is null) return;
    g_dumpLines = 0;
    DumpControlTree(dialogs.CurrentFrame, 0);
    print("[mapsearch] open dialog: dump end, " + tostring(g_dumpLines) + " controls.");
}

bool ContainsGoToMap(const string &in text) {
    return text.ToLower().Contains(GO_TO_MAP_MATCH);
}

CControlEntry@ FindEntryControl(CControlBase@ node) {
    if (node is null) return null;
    CControlEntry@ entry = cast<CControlEntry>(node);
    if (entry !is null) return entry;
    CControlContainer@ container = cast<CControlContainer>(node);
    if (container is null) return null;
    for (uint i = 0; i < container.Childs.Length; i++) {
        CControlEntry@ found = FindEntryControl(container.Childs[i]);
        if (found !is null) return found;
    }
    return null;
}

// The clickable button inside the card. ButtonCancel is skipped by name: the
// opener must never press it, even when it is the only button in the card.
CControlButton@ FindCardButton(CControlBase@ node) {
    if (node is null) return null;
    CControlButton@ button = cast<CControlButton>(node);
    if (button !is null) {
        if (button.Nod !is null && button.Nod.IdName == "ButtonCancel") return null;
        return button;
    }
    CControlContainer@ container = cast<CControlContainer>(node);
    if (container is null) return null;
    for (uint i = 0; i < container.Childs.Length; i++) {
        CControlButton@ found = FindCardButton(container.Childs[i]);
        if (found !is null) return found;
    }
    return null;
}

// Walks the open frame and remembers the first card whose live entry string
// says "go to map". StrInt1 is the documented field (Nod Explorer shows it as
// EntryString1, Stack: StrInt1); Str1 and an inner CControlEntry are only
// fallbacks for another dialog variant. The field that matched is kept so the
// log says exactly what was verified before the click.
void FindGoToMapCard(CControlBase@ node, int depth) {
    if (node is null || g_openCardButton !is null) return;
    if (depth > MAX_CONTROL_DEPTH || g_openScanBudget <= 0) return;
    g_openScanBudget--;

    CGameControlCardGeneric@ card = cast<CGameControlCardGeneric>(node);
    if (card !is null) {
        string entry = string(card.StrInt1);
        string field = "StrInt1";
        if (entry.Length == 0) {
            entry = string(card.Str1);
            field = "Str1";
        }
        if (entry.Length == 0) {
            CControlEntry@ innerEntry = FindEntryControl(card);
            if (innerEntry !is null) {
                entry = string(innerEntry.String);
                field = "CControlEntry.String";
            }
        }
        if (ContainsGoToMap(entry)) {
            CControlButton@ button = FindCardButton(card);
            if (button !is null) {
                @g_openCard = card;
                @g_openCardButton = button;
                g_openCardEntry = entry;
                g_openCardEntryField = field;
                return;
            }
        }
    }

    CControlContainer@ container = cast<CControlContainer>(node);
    if (container is null) return;
    for (uint i = 0; i < container.Childs.Length; i++) {
        FindGoToMapCard(container.Childs[i], depth + 1);
    }
}

// The opener's only OnAction() call site. It runs only on the button of a card
// whose live entry string was just matched against "go to map", never on
// ButtonCancel, and never twice on the same control.
bool ClickVerifiedGoToMapAction(CControlBase@ button, const string &in entry) {
    if (button is null) {
        print("[mapsearch] open dialog: no button to click.");
        return false;
    }
    if (!ContainsGoToMap(entry)) {
        print("[mapsearch] open dialog: refusing to click, entry '" + entry +
              "' is not the go to map action.");
        return false;
    }
    string idName = "";
    if (button.Nod !is null) idName = button.Nod.IdName;
    if (idName == "ButtonCancel") {
        print("[mapsearch] open dialog: refusing to click ButtonCancel.");
        return false;
    }
    if (g_openClickedCtl is button) {
        print("[mapsearch] open dialog: refusing to click the same control twice.");
        return false;
    }
    if (idName.Length == 0) {
        print("[mapsearch] open dialog: button has no Nod id; the verified card entry is the only proof.");
    }
    try {
        button.OnAction();
    } catch {
        print("[mapsearch] open dialog: OnAction threw on '" + idName + "'.");
        return false;
    }
    @g_openClickedCtl = button;
    print("[mapsearch] open dialog: clicked '" + idName +
          "' for the verified go to map action (entry='" + entry + "').");
    return true;
}

void UpdateOpenDialog() {
    if (g_openStep == 0) return;
    uint64 now = Time::Now;
    if (g_openLastMs != 0 && now - g_openLastMs < OPEN_SETTLE_MS) return;
    g_openLastMs = now;

    CollectReachableMenus();
    if (g_ctnMenus is null) {
        print("[mapsearch] open dialog: no CGameCtnMenus.");
        g_openStep = 0;
        return;
    }
    CGameMenu@ dialogs = g_ctnMenus.InGameDialogs;
    if (dialogs is null) {
        print("[mapsearch] open dialog: no InGameDialogs menu.");
        g_openStep = 0;
        return;
    }
    CGameCtnApp@ app = GetApp();
    if (app is null) {
        g_openStep = 0;
        return;
    }

    if (!g_openOriginalKnown && g_openStep == 1) {
        @g_openOriginalFrame = dialogs.CurrentFrame;
        g_openOriginalKnown = true;
        print("[mapsearch] open dialog: original frame " + FrameTag(g_openOriginalFrame) + ".");
    }

    // The callback ran on the previous tick; the game had a settle period to
    // switch the frame. No change (and no list) means the step went nowhere.
    if (g_openPendingCheck) {
        if (dialogs.CurrentFrame is g_openStepFrame && g_listCard is null) {
            StartOpenUnwind("the previous step did not change the dialog frame");
            return;
        }
        g_openPendingCheck = false;
    }

    if (g_openStep == 1) {
        @g_openStepFrame = dialogs.CurrentFrame;
        bool ok = false;
        try {
            app.ShowMenu(dialogs);
            ok = true;
        } catch {
            ok = false;
        }
        LogOpenStep("show menu", ok);
        if (!ok) { StartOpenUnwind("show menu failed"); return; }
        g_openPendingCheck = true;
        g_openStep = 2;
        return;
    }

    if (g_openStep == 2) {
        @g_openStepFrame = dialogs.CurrentFrame;
        bool ok = false;
        try {
            g_ctnMenus.DialogInGameMenu_OnAdvanced();
            ok = true;
        } catch {
            ok = false;
        }
        LogOpenStep("advanced", ok);
        if (!ok) { StartOpenUnwind("advanced failed"); return; }
        g_openPendingCheck = true;
        g_openStep = 3;
        return;
    }

    if (g_openStep == 3) {
        @g_openStepFrame = dialogs.CurrentFrame;
        bool ok = false;
        try {
            g_ctnMenus.DialogInGameMenuAdvanced_OnVote();
            ok = true;
        } catch {
            ok = false;
        }
        LogOpenStep("vote", ok);
        if (!ok) { StartOpenUnwind("vote failed"); return; }
        g_openPendingCheck = true;
        g_openTries = 0;
        g_openStep = 4;
        return;
    }

    if (g_openStep == 4) {
        // Keep the dialog handles fresh even while the window is hidden: the
        // 3 s refresh in RenderInterface only runs while the window is shown.
        // Skipped while a page scan or vote holds those same handles.
        if (!g_pageScanActive && !g_voteActive) ScanMapDialog();
        if (g_listCard !is null) {
            print("[mapsearch] open dialog: map list appeared.");
            g_dialogOpenedByUs = true;
            g_openStep = 0;
            return;
        }
        g_openTries++;
        if (g_openTries > OPEN_MAX_LIST_TRIES) {
            DumpOpenFailure(dialogs);
            if (!g_openServerPathPending) {
                g_openServerPathPending = true;
                print("[mapsearch] open dialog: the vote path produced no map list, " +
                      "trying the server settings path after unwinding.");
                StartOpenUnwind("the vote path produced no map list");
            } else {
                StartOpenUnwind("the map list did not appear");
            }
        }
        return;
    }

    if (g_openStep == 5) {
        if (dialogs.CurrentFrame is g_openOriginalFrame) {
            // "null is null" is not proof that the menu was restored: when
            // ShowMenu opened nothing, there is nothing to unwind or to build on.
            if (g_openOriginalFrame is null && g_openBacks == 0) {
                print("[mapsearch] open dialog: nothing was opened (frame is still null), stopping.");
                g_openStep = 0;
                return;
            }
            if (g_openServerPathPending && !g_openServerPathStarted) {
                g_openServerPathStarted = true;
                print("[mapsearch] open dialog: back at the original frame, " +
                      "starting the server settings path.");
                g_openStep = 6;
                return;
            }
            print("[mapsearch] open dialog: back at the original frame, unwind done.");
            g_openStep = 0;
            return;
        }
        if (g_openBacks >= OPEN_MAX_BACKS) {
            print("[mapsearch] open dialog: unwind stopped after " + tostring(g_openBacks) +
                  " Back() calls; current frame " + FrameTag(dialogs.CurrentFrame) +
                  " is not the original " + FrameTag(g_openOriginalFrame) + ".");
            g_openStep = 0;
            return;
        }
        // The identity guard above already proved this frame is not the one
        // that was open before we started.
        try {
            dialogs.Back();
            g_openBacks++;
            print("[mapsearch] open dialog: unwind Back() " +
                  tostring(g_openBacks) + " / " + tostring(OPEN_MAX_BACKS) + ".");
        } catch {
            print("[mapsearch] open dialog: unwind Back() threw, stopping.");
            g_openStep = 0;
        }
        return;
    }

    if (g_openStep == 6) {
        // The menu is usually still open after the unwind, so ShowMenu may not
        // change the frame; this step deliberately has no pending check.
        bool ok = false;
        try {
            app.ShowMenu(dialogs);
            ok = true;
        } catch {
            ok = false;
        }
        LogOpenStep("show menu (server path)", ok);
        if (!ok) { StartOpenUnwind("show menu failed on the server path"); return; }
        g_openStep = 7;
        return;
    }

    if (g_openStep == 7) {
        @g_openStepFrame = dialogs.CurrentFrame;
        bool ok = false;
        try {
            g_ctnMenus.DialogInGameMenu_OnServerSettings();
            ok = true;
        } catch {
            ok = false;
        }
        LogOpenStep("server settings", ok);
        if (!ok) { StartOpenUnwind("server settings failed"); return; }
        g_openPendingCheck = true;
        g_openTries = 0;
        g_openStep = 8;
        return;
    }

    // Path B's click. The card is located by its live entry string, not by a
    // translated caption or a remembered pointer, and the click itself goes
    // through ClickVerifiedGoToMapAction().
    if (g_openStep == 8) {
        if (dialogs.CurrentFrame is null) {
            StartOpenUnwind("the server settings frame is gone");
            return;
        }
        g_openScanBudget = MAX_CONTROLS;
        @g_openCard = null;
        @g_openCardButton = null;
        g_openCardEntry = "";
        g_openCardEntryField = "";
        FindGoToMapCard(dialogs.CurrentFrame, 0);

        if (g_openCardButton is null) {
            g_openTries++;
            if (g_openTries <= 3 || g_openTries % 4 == 0) {
                print("[mapsearch] open dialog: no go to map card yet, try " +
                      tostring(g_openTries) + " / " + tostring(OPEN_MAX_CARD_TRIES) + ".");
            }
            if (g_openTries > OPEN_MAX_CARD_TRIES) {
                DumpOpenFailure(dialogs);
                StartOpenUnwind("the go to map card did not appear");
            }
            return;
        }

        print("[mapsearch] open dialog: go to map card found, " +
              g_openCardEntryField + "='" + g_openCardEntry + "'.");
        if (!ClickVerifiedGoToMapAction(g_openCardButton, g_openCardEntry)) {
            StartOpenUnwind("the go to map card could not be clicked");
            return;
        }
        // The click should open the map list; step 4 waits for it and gives up
        // for good when it does not appear (the server path is not retried).
        g_openTries = 0;
        g_openStep = 4;
        return;
    }
}

// Press edges only: UI::IsKeyPressed is true on the frame a key goes down, so
// holding the combination fires once. Ignored while a text field has focus.
void HandleHotkeys() {
    if (UI::WantCaptureKeyboard()) return;
    if (!HotkeyAltHeld()) return;
    if (UI::IsKeyPressed(S_ToggleWindowKey)) ToggleMapSearchWindow();
    if (UI::IsKeyPressed(S_OpenDialogKey)) OpenMapDialog();
}

void RenderMenu() {
    // When the entry is in the main menu bar, do not repeat it in the
    // Openplanet dropdown (same rule as event-calendar-dev).
    if (!S_ShowInMainMenu) {
        if (UI::MenuItem(Icons::MapO + " Map Search", "", S_ShowWindow)) S_ShowWindow = !S_ShowWindow;
        UI::SetItemTooltip("Search the map pool of the current server or channel.");
    }
    if (UI::MenuItem("Open map dialog")) OpenMapDialog();
    UI::SetItemTooltip("Open the in-game SELECT NEXT MAP dialog.");
    if (UI::MenuItem("About & Support", "", S_ShowAbout)) S_ShowAbout = !S_ShowAbout;
    UI::SetItemTooltip("Version, author and support links.");
}

// Entry in Openplanet's main menu bar (like "Event Calendar").
void RenderMenuMain() {
    if (!S_ShowInMainMenu) return;
    if (UI::MenuItem(Icons::MapO + " Map Search", "", S_ShowWindow)) S_ShowWindow = !S_ShowWindow;
    UI::SetItemTooltip("Search the map pool of the current server or channel.");
}

// --- cover mode -----------------------------------------------------------
// When S_CoverDialog is on and the SELECT NEXT MAP dialog appears, the window
// opens on top of it and is pinned to the dialog's frame rect. The normal
// window geometry is remembered so leaving cover mode restores it exactly.
// Independent of S_BlockOutsideBackground: cover mode is about position, not
// about blocking clicks outside.

bool g_coverMode = false;
bool g_coverRestore = false;
bool g_coverGeometryValid = false;
vec2 g_coverSavedPos = vec2(90, 70);
vec2 g_coverSavedSize = vec2(720, 540);
bool g_coverHadListCard = false;
bool g_coverRectLogged = false;
// Whether the window was already open before cover mode opened it, so leaving
// cover mode can put it back exactly as it was (closed stays closed).
bool g_coverWindowWasOpen = false;

void EnterCoverMode() {
    if (g_coverMode) return;
    g_coverMode = true;
    g_coverRestore = false;
    print("[mapsearch] cover: entering over the map dialog.");
}

void ExitCoverMode() {
    if (!g_coverMode) return;
    g_coverMode = false;
    if (g_coverWindowWasOpen) {
        g_coverRestore = g_coverGeometryValid;
        print("[mapsearch] cover: leaving, restoring the saved window geometry.");
    } else {
        // The window only existed for cover mode, so it goes away with it.
        S_ShowWindow = false;
        g_coverRestore = false;
        print("[mapsearch] cover: leaving, closing the window (it was closed before).");
    }
}

// Latches on the null -> non-null transition of the list card, like
// AutoScanTick(): a dialog the user already had open does not reopen a window
// they closed on purpose.
void UpdateCoverMode() {
    bool hasCard = g_listCard !is null;
    if (!hasCard) {
        if (g_coverMode) ExitCoverMode();
        g_coverHadListCard = false;
        return;
    }
    if (S_CoverDialog && !g_coverMode && !g_coverHadListCard) {
        g_coverWindowWasOpen = S_ShowWindow;
        S_ShowWindow = true;
        EnterCoverMode();
    }
    if (!S_CoverDialog && g_coverMode) ExitCoverMode();
    g_coverHadListCard = true;
}

vec4 OpaqueWindowBg() {
    return vec4(g_palette.windowBg.x, g_palette.windowBg.y, g_palette.windowBg.z, 1.0f);
}

// (x, y, width, height) of the dialog in screen coordinates, or a zero vec4
// when the control rect is not usable. BoxMin / BoxMax are the control's own
// rectangle; a degenerate or off-screen rect means the coordinate space does
// not match the window's, so the caller falls back to a fixed size.
vec4 DialogCoverRect() {
    CControlBase@ ctrl = g_bestFrame;
    if (ctrl is null) @ctrl = g_listCard;
    if (ctrl is null) return vec4(0.0f, 0.0f, 0.0f, 0.0f);

    vec2 min = vec2(0, 0);
    vec2 max = vec2(0, 0);
    try {
        min = ctrl.BoxMin;
        max = ctrl.BoxMax;
    } catch {
        return vec4(0.0f, 0.0f, 0.0f, 0.0f);
    }
    float w = max.x - min.x;
    float h = max.y - min.y;
    float screenW = float(Display::GetWidth());
    float screenH = float(Display::GetHeight());

    if (!g_coverRectLogged) {
        g_coverRectLogged = true;
        print("[mapsearch] cover: dialog rect min=(" + tostring(min.x) + ", " + tostring(min.y) +
              ") max=(" + tostring(max.x) + ", " + tostring(max.y) + ") screen=" +
              tostring(screenW) + "x" + tostring(screenH) + ".");
    }

    bool plausible = min.x > -32.0f && min.y > -32.0f &&
                     w >= 200.0f && h >= 150.0f &&
                     max.x <= screenW + 32.0f && max.y <= screenH + 32.0f;
    if (!plausible) {
        print("[mapsearch] cover: rect does not look like screen coordinates, covering the full game viewport.");
        return vec4(0.0f, 0.0f, 0.0f, 0.0f);
    }

    float margin = 4.0f;
    float x = min.x - margin; if (x < 0) x = 0;
    float y = min.y - margin; if (y < 0) y = 0;
    float x2 = max.x + margin; if (x2 > screenW) x2 = screenW;
    float y2 = max.y + margin; if (y2 > screenH) y2 = screenH;
    return vec4(x, y, x2 - x, y2 - y);
}

// One window, two hosts: a normal window or a modal popup that blocks clicks
// outside it. Both keep the same content, size and X close button.
void RenderMapSearchWindow() {
    if (g_coverMode) {
        vec4 rect = DialogCoverRect();
        if (rect.z >= 200.0f && rect.w >= 150.0f) {
            UI::SetNextWindowPos(int(rect.x), int(rect.y), UI::Cond::Always);
            UI::SetNextWindowSize(int(rect.z), int(rect.w), UI::Cond::Always);
        } else {
            // Resolution-independent fallback: fill the whole game viewport.
            // The dialog rect is not usable in this build (BoxMin/BoxMax read -1).
            // Display:: gives pixels, while window coordinates are in overlay
            // units, so the pixel size is divided by UI::GetScale() (e.g. 0.85):
            // without that the cover only filled 85% of the screen.
            float scale = UI::GetScale();
            if (scale <= 0.01f) scale = 1.0f;
            float margin = 0.0f;
            float w = float(Display::GetWidth()) / scale;
            float h = float(Display::GetHeight()) / scale;
            if (w < 320.0f) w = 320.0f;
            if (h < 240.0f) h = 240.0f;
            UI::SetNextWindowPos(int(margin), int(margin), UI::Cond::Always);
            UI::SetNextWindowSize(int(w), int(h), UI::Cond::Always);
        }
    } else if (g_coverRestore) {
        // One Always frame puts the window back where it was before cover mode.
        UI::SetNextWindowPos(int(g_coverSavedPos.x), int(g_coverSavedPos.y), UI::Cond::Always);
        UI::SetNextWindowSize(int(g_coverSavedSize.x), int(g_coverSavedSize.y), UI::Cond::Always);
        g_coverRestore = false;
    } else if (S_MiniMode) {
        // The mini quick panel is a really small window; the layout in UI.as
        // shrinks its list to whatever height is left.
        UI::SetNextWindowSize(380, 240, UI::Cond::FirstUseEver);
    } else {
        UI::SetNextWindowSize(720, 540, UI::Cond::FirstUseEver);
        UI::SetNextWindowPos(90, 70, UI::Cond::FirstUseEver);
    }
    if (!g_coverMode) {
        if (S_MiniMode) UI::SetNextWindowSizeConstraints(300, 180, 900, 600);
        else UI::SetNextWindowSizeConstraints(520, 380, 1600, 1200);
    }

    // FirstUseEver only sizes a window that was never created, and ImGui
    // remembers the dashboard size. One Always frame per Mini switch resizes
    // the existing window; afterwards the user is free to resize again.
    int miniMode = S_MiniMode ? 1 : 0;
    if (g_lastMiniMode < 0) {
        g_lastMiniMode = miniMode;
    } else if (!g_coverMode && g_lastMiniMode != miniMode) {
        g_lastMiniMode = miniMode;
        UI::SetNextWindowSize(S_MiniMode ? 380 : 720, S_MiniMode ? 240 : 540,
                              UI::Cond::Always);
    }

    // The shell comes from the palette: opaque in Classic / Dashboard / Custom,
    // frosted in Galaxy, exactly like event-calendar-dev. Cover mode replaces the
    // game dialog, so it is forced opaque there.
    UI::PushStyleColor(UI::Col::WindowBg,
                       g_coverMode ? OpaqueWindowBg() : g_palette.windowBg);
    if (S_BlockOutsideBackground) {
        UI::PushStyleColor(UI::Col::PopupBg,
                           g_coverMode ? OpaqueWindowBg() : g_palette.windowBg);
    }

    // Soft window chrome for both layouts: light rounding, no outline and no
    // separate title band (see PushWindowChrome). Cover mode keeps it too -
    // its opaque background is pushed above.
    PushWindowChrome();

    bool drawn = false;
    if (S_BlockOutsideBackground) {
        UI::OpenPopup(WINDOW_POPUP_ID);
        if (UI::BeginPopupModal(WINDOW_POPUP_ID, S_ShowWindow, UI::WindowFlags::NoSavedSettings)) {
            drawn = true;
            DrawMapSearchWindow();
            UI::EndPopup();
        }
    } else {
        bool open = UI::Begin("Map Search###mapsearch", S_ShowWindow);
        if (open) {
            drawn = true;
            // A position remembered from a bigger display can bring the window
            // back pinned to an edge, where it cannot be grabbed. Pull it into
            // the viewport (next frame) when it is mostly off-screen.
            vec2 pos = UI::GetWindowPos();
            vec2 size = UI::GetWindowSize();
            float scale = UI::GetScale();
            if (scale <= 0.01f) scale = 1.0f;
            float vw = float(Display::GetWidth()) / scale;
            float vh = float(Display::GetHeight()) / scale;
            if (!g_coverRestore &&
                (pos.x + size.x < 120.0f || pos.x > vw - 120.0f ||
                 pos.y < 0.0f || pos.y > vh - 80.0f)) {
                UI::SetNextWindowPos(90, 70, UI::Cond::Always);
            }
            DrawMapSearchWindow();
        }
        UI::End();
    }

    if (drawn && !g_coverMode) {
        g_coverSavedPos = UI::GetWindowPos();
        g_coverSavedSize = UI::GetWindowSize();
        g_coverGeometryValid = true;
    }

    // Pop in reverse push order: the chrome was pushed after the window colours,
    // so it must come off first. Popping the window colours first ate the
    // chrome's colour and left its style vars on the stack.
    PopWindowChrome();
    if (S_BlockOutsideBackground) UI::PopStyleColor();
    UI::PopStyleColor();
}

void RenderInterface() {
    // Before the early returns below, so Alt+M also reopens a closed window.
    HandleHotkeys();

    // The page scanner and the vote adapter run on their own timers, so closing
    // the window in the middle of either does not leave the dialog half-driven.
    UpdateOpenDialog();
    UpdatePageScan();
    UpdateVote();

    // Temporary: dump the live dialog tree once per load so the pager layout
    // (and why CurrentPage does not move) is visible in the log.
    if (!g_autoDumped && g_bestFrame !is null) {
        g_autoDumped = true;
        DumpDialogTree();
    }

    // The server map pool changes rarely; a 3 s scan keeps the idle frame
    // cheap while still picking up a new playlist quickly. It is skipped
    // while a page scan or vote runs, because RefreshAll re-scans the
    // dialog and resets the shared handles those state machines hold.
    // Cover mode also needs the dialog state while the window is still
    // hidden, so the scan runs whenever the window is shown OR cover is on.
    if (S_ShowWindow || S_CoverDialog) {
        uint64 now = Time::Now;
        if (!g_pageScanActive && !g_voteActive && now - g_lastRefreshMs > 3000) {
            g_lastRefreshMs = now;
            RefreshAll();
        }
    }
    UpdateCoverMode();

    if (S_ShowWindow) {
        AutoScanTick();

        // The palette and every pushed colour must wrap the window call: the
        // window background is painted inside Begin, so pushing afterwards
        // changes nothing.
        RefreshPalette();
        PushDashboardStyle();
        RenderMapSearchWindow();
        PopDashboardStyle();
    }

    if (S_ShowAbout) {
        RefreshPalette();
        PushDashboardStyle();
        RenderAboutWindow();
        PopDashboardStyle();
    }
}

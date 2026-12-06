// Map Search - source adapters (read-only apart from dialog paging).
//
// Mode "Server playlist":
//   Source 1a: CGameCtnApp.Network -> CGameCtnNetwork.ServerInfo
//              -> CGameCtnNetServerInfo.ChallengeNames / NbChallenges
//              The list a server announces in its info packet. Channels often
//              announce nothing, so source 2 is the real one in practice.
//   Source 2:  the open SELECT NEXT MAP dialog.
//              CGameMenuFragment structure, verified live:
//                CGameMenuFrame
//                  FrameContent / FrameTitle   CControlLabel "Select next map"
//                  FrameActions                CGameControlCardGeneric, each
//                                              with CControlEntry 'ButtonOk',
//                                              'ButtonJumpNow', 'ButtonCancel'
//                                              and a CControlButton
//                  FrameMapInfo                CControlLabel name, author, env
//                  FrameList
//                    CControlPager 'ListCard'  ArrowPrev / ArrowNext buttons and
//                                              a counter label "1 / 10"
//                    CControlListCard          one CControlFrame per map cell,
//                                              each with three CControlLabel
//                                              (name, author, environment) and
//                                              one CControlButton
//
// Mode "Local map pool":
//   CGameCtnApp.ChallengeInfos : MwFastBuffer<CGameCtnChallengeInfo@>
//   This is the local Maps folder, including folder entries, and never the
//   server playlist.
//
// Nothing here calls OnAction(), synthesizes input or casts a vote. Paging the
// list card is the only write, and it is restored when a page scan finishes.

const int MAX_CONTROL_DEPTH = 20;
const int MAX_CONTROLS = 5000;
const int MIN_DIALOG_NAMES = 3;

// --- model ---------------------------------------------------------------

class ScanItem {
    string name;
    string author;
    int page = 0;
}

class DialogScan {
    array<ScanItem@> items;
    CControlListCard@ listCard = null;
    bool hasPager = false;
    int page = 0;
    int pageCount = 0;
}

int g_dialogPage = 0;
int g_dialogPageCount = 0;
bool g_dialogFound = false;
CGameMenuFrame@ g_bestFrame = null;
CControlListCard@ g_listCard = null;

// Current page of the dialog, and everything collected so far by the page scan.
array<ScanItem@> g_dialogPageItems;
array<ScanItem@> g_scanItems;
string g_scanItemsServer = "";

// --- page scan -----------------------------------------------------------

const int PAGE_SETTLE_MS = 130;

bool g_pageScanActive = false;
bool g_pageScanWaiting = false;
int g_pageScanPage = 0;
int g_pageScanPages = 0;
int g_pageScanOriginal = 0;
uint64 g_pageScanLastMs = 0;
string g_pageScanStatus = "";

// --- text helpers --------------------------------------------------------

// ManiaPlanet text codes: "$i", "$o", "$fff", "$<", "$>" and quoted literals.
// A code is either up to three hex digits or a single letter / angle bracket,
// so both "$z" (named colour) and "$09f" (custom colour) are removed.
// They are not part of a map name, so strip them before matching and display.
bool IsStyleCodeTail(uint8 c) {
    if (c == 60 || c == 62) return true;
    if (c >= 65 && c <= 90) return true;
    if (c >= 97 && c <= 122) return true;
    return false;
}

string StripManiaCodes(const string &in raw) {
    string result = "";
    int n = raw.Length;
    int i = 0;
    while (i < n) {
        uint8 c = raw[i];
        if (c != 36) {
            result += raw.SubStr(i, 1);
            i++;
            continue;
        }
        i++;
        if (i >= n) break;
        uint8 q = raw[i];
        if (q == 39 || q == 34) {
            i++;
            continue;
        }
        int digits = 0;
        while (i < n && digits < 3) {
            uint8 h = raw[i];
            bool hex = (h >= 48 && h <= 57) || (h >= 65 && h <= 70) ||
                       (h >= 97 && h <= 102);
            if (!hex) break;
            i++;
            digits++;
        }
        if (digits == 0 && i < n && IsStyleCodeTail(raw[i])) i++;
    }
    return result.Trim();
}

bool IsMetadataWord(const string &in low) {
    // Exact single tokens that appear in dialog cards around the map name.
    if (low == "race" || low == "platform" || low == "puzzle" || low == "stunts") return true;
    if (low == "tech" || low == "speed" || low == "dirt" || low == "ice") return true;
    if (low == "fullspeed" || low == "endurance" || low == "training") return true;
    if (low == "beginner" || low == "intermediate" || low == "advanced") return true;
    if (low == "easy" || low == "normal" || low == "hard" || low == "expert") return true;
    if (low == "day" || low == "night" || low == "sunrise" || low == "sunset") return true;
    if (low == "solo" || low == "multiplayer" || low == "author") return true;
    if (low == "gold" || low == "silver" || low == "bronze") return true;
    return false;
}

bool LooksLikeMapName(const string &in text) {
    string t = text.Trim();
    if (t.Length < 2) return false;

    string low = t.ToLower();
    if (IsMetadataWord(low)) return false;
    if (low == "ok" || low == "cancel" || low == "back" || low == "close") return false;
    if (low == "button" || low == "arrowprev" || low == "arrownext") return false;
    if (low.Contains("vote") || low.Contains("refresh")) return false;
    if (low.Contains("select next") || low.Contains("jump to")) return false;
    if (low.Contains("next page") || low.Contains("prev page")) return false;
    if (low.StartsWith("page ") || low.StartsWith("pages ")) return false;

    // Pure page counters and numbers: "1 / 10", "12", "50%".
    int digits = 0;
    for (int i = 0; i < t.Length; i++) {
        uint8 c = t[i];
        if (c >= 48 && c <= 57) { digits++; continue; }
        if (c == 32 || c == 47 || c == 37 || c == 46 || c == 44) continue;
        if (c == 43 || c == 45) return true;
        return true;
    }
    return digits == 0;
}

// --- source: server playlist ---------------------------------------------

bool g_serverInfoFound = false;
bool g_serverConnected = false;
string g_serverName = "";
string g_serverLogin = "";
int g_serverChallengeCount = 0;
int g_serverNameCount = 0;
bool g_poolLogged = false;

string CurrentServerKey() {
    if (g_serverLogin.Length > 0) return g_serverLogin;
    if (g_serverName.Length > 0) return g_serverName;
    return "";
}

void LoadServerPlaylist() {
    g_serverInfoFound = false;
    g_serverConnected = false;
    g_serverName = "";
    g_serverLogin = "";
    g_serverChallengeCount = 0;
    g_serverNameCount = 0;

    CGameCtnApp@ app = GetApp();
    if (app is null || app.Network is null) return;

    g_serverConnected = true;

    CGameCtnNetServerInfo@ info = cast<CGameCtnNetServerInfo>(app.Network.ServerInfo);
    if (info is null) return;

    g_serverInfoFound = true;
    g_serverName = StripManiaCodes(string(info.ServerName));
    g_serverLogin = string(info.ServerLogin);
    g_serverChallengeCount = int(info.NbChallenges);
    g_serverNameCount = int(info.ChallengeNames.Length);

    for (uint i = 0; i < info.ChallengeNames.Length; i++) {
        AddEntry(StripManiaCodes(string(info.ChallengeNames[i])), "", "", "server");
    }
}

// One diagnostic line per state change: shows whether the server info really is
// a connected server and whether it announced any map names at all.
string g_lastNetSignature = "";

void LogNetStateOnce() {
    string sig = "no-app";
    CGameCtnApp@ app = GetApp();
    if (app !is null) {
        CGameCtnNetwork@ net = app.Network;
        if (net is null) {
            sig = "no-network";
        } else {
            CGameCtnNetServerInfo@ info = cast<CGameCtnNetServerInfo>(net.ServerInfo);
            if (info is null) {
                sig = "no-serverinfo";
            } else {
                sig = "online=" + tostring(info.IsOnline) +
                      " server=" + tostring(info.IsServer) +
                      " name='" + string(info.ServerName) + "'" +
                      " login='" + string(info.ServerLogin) + "'" +
                      " players=" + tostring(info.PlayerCount) +
                      " announced=" + tostring(info.NbChallenges) +
                      " names=" + tostring(info.ChallengeNames.Length) +
                      " state='" + info.GameStateName + "'";
            }
        }
    }
    if (sig != g_lastNetSignature) {
        g_lastNetSignature = sig;
        print("[mapsearch] net " + sig);
    }
}

// --- source: local map pool ----------------------------------------------

void LoadLocalPool() {
    CGameCtnApp@ app = GetApp();
    if (app is null) return;
    for (uint i = 0; i < app.ChallengeInfos.Length; i++) {
        CGameCtnChallengeInfo@ info = app.ChallengeInfos[i];
        if (info is null) continue;
        // NameForUi is already the display name; the raw Name can carry style
        // codes, so it is only a fallback and gets cleaned.
        string name = string(info.NameForUi);
        if (name.Length == 0) name = StripManiaCodes(string(info.Name));
        AddEntry(name, info.MapUid, StripManiaCodes(string(info.AuthorNickName)), "local");
    }
    LogPoolSample();
}

// One-time proof of where the local pool comes from: a real local map has a file
// name and a path on disk, a server-sent map does not.
void LogPoolSample() {
    if (g_poolLogged) return;
    CGameCtnApp@ app = GetApp();
    if (app is null || app.ChallengeInfos.Length == 0) return;

    g_poolLogged = true;
    print("[mapsearch] local pool sample: " + tostring(app.ChallengeInfos.Length) + " entries.");
    int logged = 0;
    for (uint i = 0; i < app.ChallengeInfos.Length && logged < 3; i++) {
        CGameCtnChallengeInfo@ info = app.ChallengeInfos[i];
        if (info is null) continue;
        logged++;
        print("[mapsearch]  '" + string(info.NameForUi) + "'" +
              " file='" + string(info.FileName) + "'" +
              " path='" + string(info.Path) + "'" +
              " collection='" + info.CollectionName + "'");
    }
}

// --- control tree walk ---------------------------------------------------

// This build rejects &inout on primitive types ("Only object types that support
// object handles can use &inout"), so the walk budget is a module-level counter
// reset before every frame scan.
int g_scanBudget = 0;

// A map cell is a CControlFrame whose children are three CControlLabel (map
// name, author, environment) plus a CControlButton. The labels are ordered, so
// the first non-empty text is the map name and the second one the author.
void ReadCardCell(CControlBase@ cell, DialogScan@ scan) {
    if (cell is null || scan is null) return;
    CControlContainer@ container = cast<CControlContainer>(cell);
    if (container is null) return;

    array<string> texts;
    for (uint i = 0; i < container.Childs.Length; i++) {
        CControlLabel@ label = cast<CControlLabel>(container.Childs[i]);
        if (label is null) continue;
        string text = StripManiaCodes(string(label.Label));
        if (text.Length > 0) texts.InsertLast(text);
    }
    if (texts.Length == 0) return;

    ScanItem@ item = ScanItem();
    item.name = texts[0];
    if (texts.Length > 1) item.author = texts[1];
    scan.items.InsertLast(item);
}

void ReadListCard(CControlListCard@ card, DialogScan@ scan) {
    if (card is null || scan is null) return;
    CControlContainer@ container = cast<CControlContainer>(card);
    if (container is null) return;
    int page = int(card.CurrentPage);
    uint before = scan.items.Length;
    for (uint i = 0; i < container.Childs.Length; i++) {
        ReadCardCell(container.Childs[i], scan);
    }
    for (uint i = before; i < scan.items.Length; i++) {
        scan.items[i].page = page;
    }
}

void ScanControlTree(CControlBase@ ctrl, DialogScan@ scan, int depth) {
    if (ctrl is null || scan is null || depth > MAX_CONTROL_DEPTH) return;
    if (g_scanBudget <= 0) return;
    g_scanBudget--;

    // The map list is the list card with the most cells. Reading it does not
    // depend on language or on translated button captions.
    CControlListCard@ card = cast<CControlListCard>(ctrl);
    if (card !is null) {
        DialogScan@ probe = DialogScan();
        ReadListCard(card, probe);
        if (probe.items.Length > 0 && probe.items.Length >= scan.items.Length) {
            scan.items.RemoveRange(0, scan.items.Length);
            for (uint i = 0; i < probe.items.Length; i++) {
                scan.items.InsertLast(probe.items[i]);
            }
            @scan.listCard = card;
        }
    }

    // Page counter: "1 / 10". The label can carry style codes, so it is cleaned.
    CControlPager@ pager = cast<CControlPager>(ctrl);
    if (pager !is null) {
        scan.hasPager = true;
        CControlLabel@ counter = pager.LabelPageCounter;
        if (counter !is null) {
            string text = StripManiaCodes(string(counter.Label));
            array<string>@ parts = text.Split("/");
            if (parts.Length == 2) {
                int shown = Text::ParseInt(parts[0].Trim(), 10);
                int total = Text::ParseInt(parts[1].Trim(), 10);
                if (total > 0) {
                    scan.page = shown > 0 ? shown - 1 : 0;
                    scan.pageCount = total;
                }
            }
        }
    }

    CControlContainer@ container = cast<CControlContainer>(ctrl);
    if (container !is null) {
        for (uint i = 0; i < container.Childs.Length; i++) {
            ScanControlTree(container.Childs[i], scan, depth + 1);
        }
    }
}

// Reachable menus are collected into one module-level array so no array handle
// is passed around; AngelScript array parameters are easy to get wrong.
array<CGameMenu@> g_scanMenus;

void AddMenuIfNew(CGameMenu@ menu) {
    if (menu is null) return;
    for (uint i = 0; i < g_scanMenus.Length; i++) {
        if (g_scanMenus[i] is menu) return;
    }
    g_scanMenus.InsertLast(menu);
}

void CollectReachableMenus() {
    g_scanMenus.RemoveRange(0, g_scanMenus.Length);

    CGameCtnApp@ app = GetApp();
    if (app is null) return;

    for (uint i = 0; i < app.ActiveMenus.Length; i++) {
        AddMenuIfNew(app.ActiveMenus[i]);
    }

    if (app.Switcher is null) return;
    for (uint i = 0; i < app.Switcher.ModuleStack.Length; i++) {
        CMwNod@ module = app.Switcher.ModuleStack[i];
        if (module is null) continue;
        CGameCtnMenus@ ctn = cast<CGameCtnMenus>(module);
        if (ctn is null) continue;
        AddMenuIfNew(ctn.InGameDialogs);
        AddMenuIfNew(ctn.Dialogs);
        AddMenuIfNew(ctn.SystemDialogs);
        AddMenuIfNew(ctn.Menus);
    }
}

// Locates the map dialog and reads the page that is on screen. The dialog with
// the most map cells wins, so this does not guess from translated captions.
void ScanMapDialog() {
    g_dialogPage = 0;
    g_dialogPageCount = 0;
    g_dialogFound = false;
    @g_bestFrame = null;
    @g_listCard = null;
    g_dialogPageItems.RemoveRange(0, g_dialogPageItems.Length);

    CollectReachableMenus();
    if (g_scanMenus.Length == 0) return;

    DialogScan@ best = null;
    CGameMenuFrame@ bestFrame = null;
    for (uint i = 0; i < g_scanMenus.Length; i++) {
        CGameMenu@ menu = g_scanMenus[i];
        if (menu is null) continue;
        CGameMenuFrame@ frame = menu.CurrentFrame;
        if (frame is null) continue;

        DialogScan@ scan = DialogScan();
        g_scanBudget = MAX_CONTROLS;
        ScanControlTree(frame, scan, 0);
        if (scan.items.Length == 0) continue;

        if (best is null) {
            @best = scan;
            @bestFrame = frame;
            continue;
        }
        bool scanBetter = false;
        if (scan.hasPager != best.hasPager) scanBetter = scan.hasPager;
        else scanBetter = scan.items.Length > best.items.Length;
        if (scanBetter) {
            @best = scan;
            @bestFrame = frame;
        }
    }

    if (best is null) return;
    g_dialogFound = true;
    g_dialogPage = best.page;
    g_dialogPageCount = best.pageCount;
    @g_bestFrame = bestFrame;
    @g_listCard = best.listCard;
    for (uint i = 0; i < best.items.Length; i++) {
        g_dialogPageItems.InsertLast(best.items[i]);
    }
}

void AddDialogNames() {
    for (uint i = 0; i < g_dialogPageItems.Length; i++) {
        AddEntry(g_dialogPageItems[i].name, "", g_dialogPageItems[i].author, "dialog");
    }
}

// The accumulated result of the page scan belongs to one server only.
void AddScannedItems() {
    for (uint i = 0; i < g_scanItems.Length; i++) {
        AddEntry(g_scanItems[i].name, "", g_scanItems[i].author, "channel");
    }
}

// --- page scan: walk every page of the dialog list ------------------------

int FindScanItem(const string &in name) {
    for (uint i = 0; i < g_scanItems.Length; i++) {
        if (g_scanItems[i].name == name) return int(i);
    }
    return -1;
}

void StartPageScan() {
    if (g_voteActive) {
        g_pageScanStatus = "Wait for the vote to finish.";
        return;
    }
    if (g_listCard is null) {
        g_pageScanStatus = "Open the SELECT NEXT MAP dialog first.";
        return;
    }
    if (g_dialogPageCount <= 1) {
        g_pageScanStatus = "The dialog reports " + tostring(g_dialogPageCount) + " page(s).";
        return;
    }
    if (g_pageScanActive) {
        g_pageScanStatus = "Already scanning.";
        return;
    }

    g_scanItems.RemoveRange(0, g_scanItems.Length);
    g_scanItemsServer = CurrentServerKey();
    g_pageScanOriginal = int(g_listCard.CurrentPage);
    g_pageScanPage = 0;
    g_pageScanPages = g_dialogPageCount;
    g_pageScanWaiting = false;
    g_pageScanLastMs = 0;
    g_pageScanActive = true;
    g_pageScanStatus = "Scanning " + tostring(g_pageScanPages) + " pages...";
}

void FinishPageScan(const string &in reason) {
    if (g_listCard !is null && g_pageScanOriginal >= 0) {
        g_listCard.CurrentPage = uint(g_pageScanOriginal);
    }
    g_pageScanActive = false;
    g_pageScanWaiting = false;
    g_pageScanStatus = "Scanned " + tostring(g_scanItems.Length) + " maps from " +
                       tostring(g_pageScanPages) + " pages (" + reason + ").";
    RefreshAll();
}

// Driven from every frame while a scan is running: set a page, wait a few frames
// for the game to rebuild the cells, read them, then move on. The page the user
// was on is restored at the end.
void UpdatePageScan() {
    if (!g_pageScanActive) return;
    uint64 now = Time::Now;
    if (g_pageScanLastMs != 0 && now - g_pageScanLastMs < PAGE_SETTLE_MS) return;
    g_pageScanLastMs = now;

    if (g_listCard is null || g_bestFrame is null) {
        FinishPageScan("dialog closed");
        return;
    }

    if (g_pageScanWaiting) {
        ScanMapDialog();
        for (uint i = 0; i < g_dialogPageItems.Length; i++) {
            if (FindScanItem(g_dialogPageItems[i].name) < 0) {
                g_scanItems.InsertLast(g_dialogPageItems[i]);
            }
        }
        g_pageScanWaiting = false;
        g_pageScanPage++;
        if (g_pageScanPage >= g_pageScanPages) {
            FinishPageScan("complete");
            return;
        }
    }

    g_listCard.CurrentPage = uint(g_pageScanPage);
    g_pageScanWaiting = true;
}

// --- debug dump ----------------------------------------------------------
// Printed on demand and once per load when a dialog is found. Every line is:
// indent + control class + IdName + label, with [map] marking map cells.

const int MAX_DUMP_LINES = 160;
int g_dumpLines = 0;
bool g_autoDumped = false;

string DumpIndent(int depth) {
    string indent = "";
    for (int i = 0; i < depth && i < 14; i++) indent += "  ";
    return indent;
}

void DumpControlTree(CControlBase@ ctrl, int depth) {
    if (ctrl is null) return;
    if (depth > MAX_CONTROL_DEPTH || g_dumpLines >= MAX_DUMP_LINES) return;
    g_dumpLines++;

    string typeName = "?";
    const Reflection::MwClassInfo@ info = Reflection::TypeOf(ctrl);
    if (info !is null) typeName = info.Name;

    string idName = "";
    if (ctrl.Nod !is null) idName = ctrl.Nod.IdName;

    string prefix = "[mapsearch] " + DumpIndent(depth) + typeName;
    if (idName.Length > 0) prefix += " '" + idName + "'";

    CControlLabel@ label = cast<CControlLabel>(ctrl);
    if (label !is null) {
        string text = string(label.Label);
        print(prefix + " := " + text + (LooksLikeMapName(StripManiaCodes(text)) ? "  [map]" : ""));
    } else {
        CControlButton@ button = cast<CControlButton>(ctrl);
        if (button !is null) {
            string caption = string(button.Label);
            print(prefix + " := " + caption);
        } else {
            print(prefix);
        }
    }

    CControlContainer@ container = cast<CControlContainer>(ctrl);
    if (container !is null) {
        for (uint i = 0; i < container.Childs.Length; i++) {
            DumpControlTree(container.Childs[i], depth + 1);
        }
    }
}

void DumpDialogTree() {
    g_dumpLines = 0;
    if (g_bestFrame is null) {
        g_pageScanStatus = "Dump: no map dialog found.";
        return;
    }
    print("[mapsearch] Dump: map dialog tree, page " + tostring(g_dialogPage + 1) +
          "/" + tostring(g_dialogPageCount) + ", " +
          tostring(g_dialogPageItems.Length) + " cells parsed.");
    DumpControlTree(g_bestFrame, 0);
    print("[mapsearch] Dump end: " + tostring(g_dumpLines) + " controls.");

    for (uint i = 0; i < g_dialogPageItems.Length && i < 5; i++) {
        print("[mapsearch]  cell '" + g_dialogPageItems[i].name + "' by '" +
              g_dialogPageItems[i].author + "' page=" + tostring(g_dialogPageItems[i].page));
    }
    g_pageScanStatus = "Dumped " + tostring(g_dumpLines) + " controls, " +
                       tostring(g_dialogPageItems.Length) + " cells to the log.";
}

// --- source: offline text file -------------------------------------------

void LoadExtraList() {
    if (S_MapListFile.Length == 0) return;
    string path = IO::FromStorageFolder(S_MapListFile);
    if (!IO::FileExists(path)) return;

    IO::File file(path, IO::FileMode::Read);
    string content = file.ReadToEnd();
    file.Close();
    if (content.Length == 0) return;

    array<string>@ lines = content.Split("\n");
    for (uint i = 0; i < lines.Length; i++) {
        string line = lines[i].Trim();
        if (line.Length == 0) continue;
        if (line.StartsWith("#")) continue;
        AddEntry(line, "", "", "list");
    }
}

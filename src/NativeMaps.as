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
    string rawName;
    string author;
    string rawAuthor;
    int page = 0;
}

class DialogScan {
    array<ScanItem@> items;
    CControlListCard@ listCard = null;
    CControlPager@ pager = null;
    bool hasPager = false;
    int page = 0;
    int pageCount = 0;
    // FrameMapInfo shows these for the map highlighted in the game, so they are
    // the only per-map author source the dialog offers.
    string infoName;
    string infoAuthor;
}

// One scan cache per server/channel. The page scan result belongs to exactly
// one server, so switching channels restores that channel's cached list
// instead of clearing it. The cap bounds memory over a long session; a lookup
// touches its entry, so the oldest (least recently used) channel drops first.
class ChannelCache {
    string key;
    array<ScanItem@> items;
    int pageCount = 0;
}

const int MAX_CHANNEL_CACHES = 20;
array<ChannelCache@> g_channelCaches;

ChannelCache@ GetChannelCache(const string &in key, bool create) {
    for (uint i = 0; i < g_channelCaches.Length; i++) {
        if (g_channelCaches[i].key != key) continue;
        ChannelCache@ hit = g_channelCaches[i];
        if (i + 1 < g_channelCaches.Length) {
            g_channelCaches.RemoveAt(i);
            g_channelCaches.InsertLast(hit);
        }
        return hit;
    }
    if (!create) return null;

    ChannelCache@ cache = ChannelCache();
    cache.key = key;
    while (int(g_channelCaches.Length) >= MAX_CHANNEL_CACHES) {
        g_channelCaches.RemoveAt(0);
    }
    g_channelCaches.InsertLast(cache);
    return cache;
}

ChannelCache@ CurrentChannelCache() {
    return GetChannelCache(CurrentServerKey(), true);
}

ChannelCache@ FindCurrentChannelCache() {
    return GetChannelCache(CurrentServerKey(), false);
}

int CurrentChannelPageCount() {
    ChannelCache@ cache = FindCurrentChannelCache();
    return cache is null ? 0 : cache.pageCount;
}

int g_dialogPage = 0;
int g_dialogPageCount = 0;
bool g_dialogFound = false;
CGameMenuFrame@ g_bestFrame = null;
CGameMenu@ g_bestMenu = null;
CControlListCard@ g_listCard = null;
// The dialog's pager, the only control the game itself uses to change pages.
CControlPager@ g_pager = null;
// FrameMapInfo of the highlighted map: the only author source in the dialog.
string g_infoMapName = "";
string g_infoAuthor = "";
// True when the plugin opened the map dialog itself, so it may close it again.
bool g_dialogOpenedByUs = false;

// Current page of the dialog, and everything collected so far by the page scan.
array<ScanItem@> g_dialogPageItems;

// --- page scan -----------------------------------------------------------

const int PAGE_SETTLE_MS = 130;
// A page flip animates: the counter and the cells can still show the old page
// for a few frames. Act and read only after the page stayed put this many ticks.
const int PAGE_STABLE_TICKS = 3;
// A page that never renders must end the scan instead of looping forever.
const int PAGE_SCAN_MAX_TRIES = 10;

bool g_pageScanActive = false;
bool g_pageScanWaiting = false;
// True while walking the dialog back to the page the user was on.
bool g_pageScanRestoring = false;
int g_pageScanPage = 0;
int g_pageScanPages = 0;
int g_pageScanOriginal = 0;
// Stall counter while driving the dialog pager: settled pages without the
// wanted page rendering. A page that never renders ends the scan instead of
// looping.
int g_pageScanStall = 0;
// The page the dialog showed on the previous tick and how many ticks it has
// stayed there. A flip animates and the counter lags, so the scan neither
// clicks nor reads until the page has settled (PAGE_STABLE_TICKS).
int g_pageScanObservedPage = -1;
int g_pageScanStableTicks = 0;
// Temporary diagnostic counter: proves the scan driver runs at all.
int g_pageScanTicks = 0;
uint64 g_pageScanLastMs = 0;
string g_pageScanStatus = "";
// The channel the running scan writes into, latched at start: a channel
// switch mid-scan must not mix its maps into the new channel's cache.
string g_pageScanKey = "";
// Maps collected by the running scan. They stay here until the scan finishes,
// so the cache keeps serving the list the user already sees: clearing it at
// start would empty the panel on every scan ("the list disappears, then comes
// back from zero").
array<ScanItem@> g_pageScanItems;


// --- text helpers --------------------------------------------------------

// ManiaPlanet text codes: "$i", "$o", "$fff", "$<", "$>" and quoted literals.
// A code is either one to three hex digits (colour) or a single letter / angle
// bracket (named style), so both "$z" (named colour) and "$09f" (custom colour)
// are removed. "$$" is an escaped literal dollar and survives as one "$".
// Codes can repeat back to back, e.g. "$f$f" or "$444B$555a".
// They are not part of a map name, so strip them before matching and display.
bool IsHexDigit(uint8 c) {
    return (c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102);
}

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
    int keepFrom = 0;   // start of the pending literal span
    while (i < n) {
        if (raw[i] != 36) { i++; continue; }

        // Flush the literal text before the code in one substring.
        if (i > keepFrom) result += raw.SubStr(keepFrom, i - keepFrom);
        i++;
        if (i >= n) { keepFrom = i; break; }

        // "$$" is an escaped dollar, not a code.
        if (raw[i] == 36) {
            result += "$";
            i++;
            keepFrom = i;
            continue;
        }

        uint8 q = raw[i];
        // Quoted literal: drop the quote marker, keep the text.
        if (q == 39 || q == 34) {
            i++;
            keepFrom = i;
            continue;
        }
        // Colour: one to three hex digits, greedily.
        int digits = 0;
        while (i < n && digits < 3 && IsHexDigit(raw[i])) {
            i++;
            digits++;
        }
        // Named style: one letter or an angle bracket.
        if (digits == 0 && i < n && IsStyleCodeTail(raw[i])) i++;
        keepFrom = i;
    }
    if (keepFrom < n) result += raw.SubStr(keepFrom, n - keepFrom);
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

// True when the game is actually on a server or channel. A Network object
// alone is not enough: in the menu the server info exists but is empty, so
// the login or name must be there too.
bool OnServer() {
    return g_serverConnected && (g_serverLogin.Length > 0 || g_serverName.Length > 0);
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
        string raw = string(info.ChallengeNames[i]);
        AddEntry(StripManiaCodes(raw), "", "", "server", raw, "");
    }
}

// Live callvote state, read-only from CGameNetwork. Used by the footer; the
// plugin never casts or answers a vote outside the map dialog's own controls.
bool VoteStateActive() {
    CGameCtnApp@ app = GetApp();
    if (app is null || app.Network is null) return false;
    return app.Network.InCallvote;
}

int VoteStateYes() {
    CGameCtnApp@ app = GetApp();
    if (app is null || app.Network is null) return 0;
    return int(app.Network.VoteNbYes);
}

int VoteStateNo() {
    CGameCtnApp@ app = GetApp();
    if (app is null || app.Network is null) return 0;
    return int(app.Network.VoteNbNo);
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
        // NameForUi is already the display name, but it can still carry colour
        // codes; the raw Name is only a fallback. Both are cleaned through the
        // same stripper, and the raw text is kept for the coloured details card.
        string rawName = string(info.NameForUi);
        if (rawName.Length == 0) rawName = string(info.Name);
        string rawAuthor = string(info.AuthorNickName);
        AddEntry(StripManiaCodes(rawName), info.MapUid, StripManiaCodes(rawAuthor),
                 "local", rawName, rawAuthor);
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

    // Both forms are kept: the cleaned one is the search key and the raw one
    // preserves the game's colour codes for the details card.
    array<string> texts;
    array<string> raws;
    for (uint i = 0; i < container.Childs.Length; i++) {
        CControlLabel@ label = cast<CControlLabel>(container.Childs[i]);
        if (label is null) continue;
        string raw = string(label.Label);
        string text = StripManiaCodes(raw);
        if (text.Length > 0) {
            texts.InsertLast(text);
            raws.InsertLast(raw);
        }
    }
    if (texts.Length == 0) return;

    ScanItem@ item = ScanItem();
    item.name = texts[0];
    item.rawName = raws[0];
    if (texts.Length > 1) {
        item.author = texts[1];
        item.rawAuthor = raws[1];
    }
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

    // FrameMapInfo carries the name and author of the map highlighted in the
    // game. The ids are stable, unlike translated captions.
    CControlLabel@ infoLabel = cast<CControlLabel>(ctrl);
    if (infoLabel !is null && ctrl.Nod !is null) {
        string idName = ctrl.Nod.IdName;
        if (idName == "LabelMapName") scan.infoName = StripManiaCodes(string(infoLabel.Label));
        else if (idName == "LabelAuthor") scan.infoAuthor = StripManiaCodes(string(infoLabel.Label));
    }

    // Page counter: "1 / 10". The label can carry style codes, so it is cleaned.
    CControlPager@ pager = cast<CControlPager>(ctrl);
    if (pager !is null) {
        scan.hasPager = true;
        @scan.pager = pager;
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
CGameCtnMenus@ g_ctnMenus = null;

void AddMenuIfNew(CGameMenu@ menu) {
    if (menu is null) return;
    for (uint i = 0; i < g_scanMenus.Length; i++) {
        if (g_scanMenus[i] is menu) return;
    }
    g_scanMenus.InsertLast(menu);
}

void CollectReachableMenus() {
    g_scanMenus.RemoveRange(0, g_scanMenus.Length);
    // Drop the old module first: after a menu rebuild the cached handle can be
    // dead, and Alt+V or the dump would call into it.
    @g_ctnMenus = null;

    CGameCtnApp@ app = GetApp();
    if (app is null) return;

    for (uint i = 0; i < app.ActiveMenus.Length; i++) {
        AddMenuIfNew(app.ActiveMenus[i]);
    }

    // The menu module lives on CGameManiaPlanet.MenuManager. Searching the
    // switcher stack for it failed on every attempt (ctn=false in the log),
    // which is why Alt+V never reached a callback.
    CGameManiaPlanet@ mp = cast<CGameManiaPlanet>(app);
    if (mp !is null && mp.MenuManager !is null) {
        CGameCtnMenus@ manager = cast<CGameCtnMenus>(mp.MenuManager);
        if (manager !is null) {
            @g_ctnMenus = manager;
            AddMenuIfNew(manager.InGameDialogs);
            AddMenuIfNew(manager.Dialogs);
            AddMenuIfNew(manager.SystemDialogs);
            AddMenuIfNew(manager.Menus);
        }
    }

    if (app.Switcher is null) return;
    for (uint i = 0; i < app.Switcher.ModuleStack.Length; i++) {
        CMwNod@ module = app.Switcher.ModuleStack[i];
        if (module is null) continue;
        CGameCtnMenus@ ctn = cast<CGameCtnMenus>(module);
        if (ctn is null) continue;
        @g_ctnMenus = ctn;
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
    @g_bestMenu = null;
    @g_listCard = null;
    @g_pager = null;
    g_infoMapName = "";
    g_infoAuthor = "";
    g_dialogPageItems.RemoveRange(0, g_dialogPageItems.Length);

    CollectReachableMenus();
    if (g_scanMenus.Length == 0) return;

    DialogScan@ best = null;
    CGameMenuFrame@ bestFrame = null;
    CGameMenu@ bestMenu = null;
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
            @bestMenu = menu;
            continue;
        }
        bool scanBetter = false;
        if (scan.hasPager != best.hasPager) scanBetter = scan.hasPager;
        else scanBetter = scan.items.Length > best.items.Length;
        if (scanBetter) {
            @best = scan;
            @bestFrame = frame;
            @bestMenu = menu;
        }
    }

    if (best is null) {
        // The dialog is gone (closed by the user or the game): nothing to close later.
        g_dialogOpenedByUs = false;
        return;
    }
    g_dialogFound = true;
    g_dialogPage = best.page;
    g_dialogPageCount = best.pageCount;
    @g_bestFrame = bestFrame;
    @g_bestMenu = bestMenu;
    @g_listCard = best.listCard;
    @g_pager = best.pager;
    for (uint i = 0; i < best.items.Length; i++) {
        g_dialogPageItems.InsertLast(best.items[i]);
    }

    // The highlighted map's author is the only author the dialog exposes. Attach
    // it to the matching entry on this page and to the cached scan result, so it
    // does not vanish on the next refresh.
    g_infoMapName = best.infoName;
    g_infoAuthor = best.infoAuthor;
    if (best.infoName.Length > 0 && best.infoAuthor.Length > 0) {
        string want = best.infoName.ToLower();
        for (uint i = 0; i < best.items.Length; i++) {
            if (best.items[i].name.ToLower() == want && best.items[i].author.Length == 0) {
                best.items[i].author = best.infoAuthor;
                best.items[i].rawAuthor = best.infoAuthor;
            }
        }
        ChannelCache@ cache = CurrentChannelCache();
        for (uint i = 0; i < cache.items.Length; i++) {
            if (cache.items[i].name.ToLower() == want && cache.items[i].author.Length == 0) {
                cache.items[i].author = best.infoAuthor;
                cache.items[i].rawAuthor = best.infoAuthor;
            }
        }
    }
}

void AddDialogNames() {
    for (uint i = 0; i < g_dialogPageItems.Length; i++) {
        AddEntry(g_dialogPageItems[i].name, "", g_dialogPageItems[i].author, "dialog",
                 g_dialogPageItems[i].rawName, g_dialogPageItems[i].rawAuthor);
    }
}

// The accumulated result of the page scan belongs to one server only: it is
// read back from that server's cache, never from another channel's.
void AddScannedItems() {
    ChannelCache@ cache = FindCurrentChannelCache();
    if (cache is null) return;
    for (uint i = 0; i < cache.items.Length; i++) {
        AddEntry(cache.items[i].name, "", cache.items[i].author, "channel",
                 cache.items[i].rawName, cache.items[i].rawAuthor);
    }
}

// --- page scan: walk every page of the dialog list ------------------------

int FindScanItem(const string &in name, int page) {
    for (uint i = 0; i < g_pageScanItems.Length; i++) {
        if (g_pageScanItems[i].name == name && g_pageScanItems[i].page == page) return int(i);
    }
    return -1;
}

// Page of a map in the current channel's scan cache, then on the open dialog
// page. Used by the vote adapter.
int FindScanItemPage(const string &in name) {
    string want = name.ToLower();
    ChannelCache@ cache = FindCurrentChannelCache();
    if (cache !is null) {
        for (uint i = 0; i < cache.items.Length; i++) {
            if (cache.items[i].name.ToLower() == want) return cache.items[i].page;
        }
    }
    for (uint i = 0; i < g_dialogPageItems.Length; i++) {
        if (g_dialogPageItems[i].name.ToLower() == want) return g_dialogPageItems[i].page;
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

    g_pageScanKey = CurrentServerKey();
    // Nothing is cleared here: the previous scan of this channel stays visible
    // until the new one has at least one page, so pressing Scan pages does not
    // blank the map list. The result is swapped in by FinishPageScan().
    g_pageScanItems.RemoveRange(0, g_pageScanItems.Length);
    g_pageScanOriginal = g_dialogPage;
    g_pageScanPage = 0;
    g_pageScanPages = g_dialogPageCount;
    g_pageScanWaiting = false;
    g_pageScanRestoring = false;
    g_pageScanStall = 0;
    g_pageScanObservedPage = -1;
    g_pageScanStableTicks = 0;
    g_pageScanLastMs = 0;
    g_pageScanTicks = 0;
    g_pageScanActive = true;
    g_pageScanStatus = "Scanning " + tostring(g_pageScanPages) + " pages...";
    print("[mapsearch] scan start: pages=" + tostring(g_pageScanPages) +
          " fromDialogPage=" + tostring(g_dialogPage + 1) + " key='" +
          g_pageScanKey + "'");
}

// Emergency exit: closes the topmost in-game dialog with its own Back action
// (what ESC is supposed to do). Used by the "Close dialog" button, so a menu
// left half-open by the opener can be unwound without ESC.
void CloseTopDialog() {
    CollectReachableMenus();
    if (g_ctnMenus is null || g_ctnMenus.InGameDialogs is null) {
        print("[mapsearch] close top dialog: no in-game menu.");
        return;
    }
    CGameMenu@ menu = g_ctnMenus.InGameDialogs;
    if (menu.CurrentFrame is null) {
        print("[mapsearch] close top dialog: no frame on the in-game menu.");
        return;
    }
    try {
        menu.Back();
        print("[mapsearch] close top dialog: Back() called.");
    } catch {
        print("[mapsearch] close top dialog: Back() threw.");
    }
}

// Closes the map dialog through the menu's own Back action (the same action as
// ESC), and only while the frame we know is still the current one. Never used on
// any other dialog: the identity check must pass first.
void CloseMapDialog() {
    if (g_bestMenu is null || g_bestFrame is null) {
        print("[mapsearch] close dialog: nothing tracked.");
        return;
    }
    if (g_bestMenu.CurrentFrame !is g_bestFrame) {
        print("[mapsearch] close dialog: frame changed, not closing.");
        return;
    }
    try {
        g_bestMenu.Back();
        print("[mapsearch] close dialog: Back() called.");
    } catch {
        print("[mapsearch] close dialog: Back() threw.");
    }
}

void FinishPageScan(const string &in reason) {
    g_pageScanWaiting = false;
    g_pageScanStall = 0;
    g_pageScanObservedPage = -1;
    g_pageScanStableTicks = 0;

    // Commit the staged pages only when the scan actually collected something.
    // A scan that died before its first page keeps the channel's previous list
    // instead of replacing it with nothing.
    int staged = int(g_pageScanItems.Length);
    if (staged > 0) {
        ChannelCache@ cache = GetChannelCache(g_pageScanKey, true);
        cache.items.RemoveRange(0, cache.items.Length);
        for (uint i = 0; i < g_pageScanItems.Length; i++) {
            cache.items.InsertLast(g_pageScanItems[i]);
        }
        cache.pageCount = g_pageScanPages;
        g_pageScanStatus = "Scanned " + tostring(staged) + " maps from " +
                           tostring(g_pageScanPages) + " pages (" + reason + ").";
    } else {
        ChannelCache@ current = FindCurrentChannelCache();
        int kept = current is null ? 0 : int(current.items.Length);
        g_pageScanStatus = "Scan found no maps (" + reason + "); keeping " +
                           tostring(kept) + " cached.";
    }
    g_pageScanItems.RemoveRange(0, g_pageScanItems.Length);
    print("[mapsearch] scan finish: " + g_pageScanStatus);
    bool closedDialog = false;
    // If this plugin opened the dialog itself, close it again once the scan is
    // done - the user never has to press ESC.
    if (g_dialogOpenedByUs && reason == "complete") {
        CloseMapDialog();
        g_dialogOpenedByUs = false;
        closedDialog = true;
    }
    // Walk the dialog back to the page the user was on. The scan stays active
    // until the pager gets there, so the restore cannot fight the scan driver.
    if (!closedDialog && g_dialogFound && g_listCard !is null &&
        g_dialogPage != g_pageScanOriginal) {
        g_pageScanRestoring = true;
        return;
    }
    EndPageScan();
    RefreshAll();
}

// Clears every page scan flag once the scan and its page restore are done.
void EndPageScan() {
    g_pageScanActive = false;
    g_pageScanWaiting = false;
    g_pageScanRestoring = false;
    g_pageScanStall = 0;
    g_pageScanObservedPage = -1;
    g_pageScanStableTicks = 0;
}

// The pager's own arrow button. The ButtonPrevPage/ButtonNextPage properties
// are not bound in this dialog build, so the pager's child buttons are matched
// by label (the live tree shows ArrowPrev / ArrowNext) as a fallback.
CControlButton@ PagerArrow(bool next) {
    if (g_pager is null) return null;
    CControlButton@ button = null;
    if (next) @button = g_pager.ButtonNextPage;
    else @button = g_pager.ButtonPrevPage;
    if (button !is null) return button;

    CControlContainer@ container = cast<CControlContainer>(g_pager);
    if (container is null) return null;
    string exact = next ? "arrownext" : "arrowprev";
    string loose = next ? "next" : "prev";
    CControlButton@ looseMatch = null;
    for (uint i = 0; i < container.Childs.Length; i++) {
        CControlButton@ child = cast<CControlButton>(container.Childs[i]);
        if (child is null) continue;
        string label = string(child.Label).ToLower();
        if (label == exact) return child;
        if (looseMatch is null && label.IndexOf(loose) >= 0) @looseMatch = child;
    }
    return looseMatch;
}

// Drives the dialog to another page. The list card in this build reports one
// page and its page functions do not flip the dialog, so the pager's own
// ArrowPrev/ArrowNext buttons are the only working control. Exactly one click
// per call, never a Cancel or validate control, and every click is logged.
// Returns true when the click was sent (the caller then waits for the page to
// settle before doing anything else).
bool DrivePagerToward(int target) {
    if (g_dialogPage == target) return true;
    if (g_pager is null) {
        print("[mapsearch] scan: no pager in the dialog.");
        return false;
    }
    bool next = g_dialogPage < target;
    CControlButton@ button = PagerArrow(next);
    if (button is null) {
        print("[mapsearch] scan: pager arrow not found.");
        return false;
    }
    string label = string(button.Label);
    try {
        button.OnAction();
        print("[mapsearch] scan: pager arrow '" + label + "' clicked for page " +
              tostring(target + 1) + ".");
        return true;
    } catch {
        print("[mapsearch] scan: pager arrow OnAction threw.");
        return false;
    }
}

// Driven from every frame while a scan is running: set a page, wait a few frames
// for the game to rebuild the cells, read them, then move on. Only the page that
// was asked for is collected - if the game still shows the previous one, the
// read is retried instead of silently losing that page. The page the user was
// on is restored at the end.
void UpdatePageScan() {
    if (!g_pageScanActive) return;
    uint64 now = Time::Now;
    if (g_pageScanLastMs != 0 && now - g_pageScanLastMs < PAGE_SETTLE_MS) return;
    g_pageScanLastMs = now;

    g_pageScanTicks++;

    // Re-read the dialog before deciding it is gone: a page flip recreates the
    // controls, so a cached handle being null must not abort a running scan.
    ScanMapDialog();
    if (g_listCard is null || g_bestFrame is null) {
        FinishPageScan("dialog closed");
        return;
    }

    // How long the dialog has been showing the same page. A flip animates and
    // the counter/cells lag behind it, so neither a click nor a read happens
    // until the page has settled - clicking every tick flipped the dialog back
    // and forth (the counter flashed 1/2/3) and skipped pages.
    if (g_dialogPage != g_pageScanObservedPage) {
        g_pageScanObservedPage = g_dialogPage;
        g_pageScanStableTicks = 0;
    } else {
        g_pageScanStableTicks++;
    }
    bool settled = g_pageScanStableTicks >= PAGE_STABLE_TICKS;
    if (g_pageScanTicks <= 12 || g_pageScanTicks % 25 == 0) {
        print("[mapsearch] scan page " + tostring(g_dialogPage + 1) + "/" +
              tostring(g_dialogPageCount) + " stable=" + tostring(g_pageScanStableTicks) +
              " target=" + tostring(g_pageScanPage + 1) + " settled=" +
              tostring(settled));
    }

    if (g_pageScanRestoring) {
        if (g_dialogPage == g_pageScanOriginal && settled) {
            EndPageScan();
            RefreshAll();
            return;
        }
        if (!settled) return;
        g_pageScanStall++;
        if (g_pageScanStall > PAGE_SCAN_MAX_TRIES) {
            EndPageScan();
            RefreshAll();
            return;
        }
        DrivePagerToward(g_pageScanOriginal);
        g_pageScanStableTicks = 0;
        return;
    }

    if (g_pageScanWaiting) {
        if (!settled) return;
        if (g_dialogPage != g_pageScanPage) {
            // Settled on the wrong page: at most one click per settled page,
            // so the dialog can never be pushed past the wanted one.
            g_pageScanStall++;
            if (g_pageScanStall > PAGE_SCAN_MAX_TRIES) {
                FinishPageScan("page " + tostring(g_pageScanPage + 1) + " did not render");
                return;
            }
            if (!DrivePagerToward(g_pageScanPage) && g_pageScanStall > 2) {
                FinishPageScan("pager unavailable");
                return;
            }
            g_pageScanStableTicks = 0;
            return;
        }

        // The wanted page is rendered and settled: collect it.
        for (uint i = 0; i < g_dialogPageItems.Length; i++) {
            if (FindScanItem(g_dialogPageItems[i].name, g_dialogPageItems[i].page) < 0) {
                g_pageScanItems.InsertLast(g_dialogPageItems[i]);
            }
        }
        g_pageScanWaiting = false;
        g_pageScanStall = 0;
        g_pageScanPage++;
        g_pageScanStatus = "Scanning page " + tostring(g_pageScanPage) + " of " +
                            tostring(g_pageScanPages) + "...";
        if (g_pageScanPage >= g_pageScanPages) {
            FinishPageScan("complete");
            return;
        }
    }

    // Ask for the next page. The page just read is stable, so one click is
    // enough; the next read waits for the new page to settle.
    if (!settled) return;
    g_pageScanWaiting = true;
    g_pageScanStall = 0;
    DrivePagerToward(g_pageScanPage);
    g_pageScanStableTicks = 0;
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

    // Every reachable menu, so the log shows whether a second frame with the
    // visible cells exists (and why the scan picked the one it did).
    CollectReachableMenus();
    for (uint i = 0; i < g_scanMenus.Length; i++) {
        CGameMenu@ menu = g_scanMenus[i];
        if (menu is null) continue;
        CGameMenuFrame@ frame = menu.CurrentFrame;
        if (frame is null) {
            print("[mapsearch] menu " + tostring(i) + ": no current frame.");
            continue;
        }
        DialogScan@ probe = DialogScan();
        g_scanBudget = MAX_CONTROLS;
        ScanControlTree(frame, probe, 0);
        string frameId = frame.Nod !is null ? frame.IdName : "?";
        print("[mapsearch] menu " + tostring(i) + ": frame='" + frameId +
              "' cells=" + tostring(probe.items.Length) +
              " page=" + tostring(probe.page + 1) + "/" + tostring(probe.pageCount) +
              " pager=" + tostring(probe.hasPager));
    }

    // DialogList_Nods is a separate read-only buffer on CGameCtnMenus. If it
    // keeps entries after the dialog closes, the channel list could be read
    // without the window being open, so it is dumped first.
    CollectReachableMenus();
    DumpListNods();

    if (g_bestFrame is null) {
        g_pageScanStatus = "Dump: no map dialog found (list nods printed above).";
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

void DumpListNods() {
    if (g_ctnMenus is null) {
        print("[mapsearch] DialogList_Nods: no CGameCtnMenus module.");
        return;
    }
    CGameCtnMenus@ menus = g_ctnMenus;
    print("[mapsearch] DialogList_Nods: " + tostring(menus.DialogList_Nods.Length) + " entries.");
    for (uint i = 0; i < menus.DialogList_Nods.Length && i < 40; i++) {
        CMwNod@ nod = menus.DialogList_Nods[i];
        if (nod is null) {
            print("[mapsearch]  [" + tostring(i) + "] null");
            continue;
        }
        string typeName = "?";
        const Reflection::MwClassInfo@ info = Reflection::TypeOf(nod);
        if (info !is null) typeName = info.Name;

        string line = "[" + tostring(i) + "] " + typeName + " '" + nod.IdName + "'";
        CControlListItem@ item = cast<CControlListItem>(nod);
        if (item !is null) {
            line += " str1='" + item.Str1 + "' str2='" + item.Str2 +
                    "' str3='" + item.Str3 + "'";
        }
        print("[mapsearch]  " + line);
    }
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
        AddEntry(StripManiaCodes(line), "", "", "list", line, "");
    }
}


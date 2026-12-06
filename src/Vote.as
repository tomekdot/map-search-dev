// Map Search - vote adapter.
//
// This is the only file that calls OnAction(). It performs at most two clicks:
//   1. the map cell button on the map's page inside CControlListCard
//   2. the CControlButton next to the 'ButtonOk' entry in FrameActions
//
// It never touches ButtonCancel or ButtonJumpNow, never clicks the same control
// twice, and aborts when the expected control is missing. Every step is logged,
// and the game's own confirmation dialog (if any) is left to the user.

const int VOTE_SETTLE_MS = 150;

bool g_voteActive = false;
int g_voteStep = 0;              // 1 page set, 2 click map, 3 click OK
string g_voteTarget = "";
int g_voteTargetPage = -1;
uint64 g_voteLastMs = 0;
string g_voteStatus = "";
bool g_voteMapClicked = false;
bool g_voteOkClicked = false;

// The map cells are direct children of the list card: one CControlFrame per
// cell, holding three CControlLabel (name, author, environment) and one
// CControlButton. The first non-empty label is the map name.
CControlButton@ FindCellButton(const string &in name) {
    if (g_listCard is null) return null;
    CControlContainer@ container = cast<CControlContainer>(g_listCard);
    if (container is null) return null;

    string want = name.ToLower();
    for (uint i = 0; i < container.Childs.Length; i++) {
        CControlBase@ cell = container.Childs[i];
        if (cell is null) continue;
        CControlContainer@ cellBox = cast<CControlContainer>(cell);
        if (cellBox is null) continue;

        string first = "";
        CControlButton@ button = null;
        for (uint k = 0; k < cellBox.Childs.Length; k++) {
            CControlBase@ child = cellBox.Childs[k];
            if (child is null) continue;
            CControlLabel@ label = cast<CControlLabel>(child);
            if (label !is null) {
                string text = StripManiaCodes(string(label.Label));
                if (first.Length == 0 && text.Length > 0) first = text;
                continue;
            }
            CControlButton@ b = cast<CControlButton>(child);
            if (b !is null) @button = b;
        }
        if (button !is null && first.ToLower() == want) return button;
    }
    return null;
}

// Finds the button that belongs to a named action entry. FrameActions holds one
// CGameControlCardGeneric per action, each with a CControlButton, a
// CControlEntry (IdName 'ButtonOk', 'ButtonJumpNow' or 'ButtonCancel') and a
// CControlQuad. The button in the same card as the entry is the clickable one.
CControlBase@ FindActionControl(CControlBase@ node, const string &in entryId) {
    if (node is null) return null;
    CControlContainer@ container = cast<CControlContainer>(node);
    if (container is null) return null;

    CControlEntry@ entry = null;
    CControlButton@ button = null;
    for (uint i = 0; i < container.Childs.Length; i++) {
        CControlBase@ child = container.Childs[i];
        if (child is null) continue;
        CControlEntry@ e = cast<CControlEntry>(child);
        if (e !is null && e.Nod !is null && e.Nod.IdName == entryId) @entry = e;
        CControlButton@ b = cast<CControlButton>(child);
        if (b !is null) @button = b;
    }
    if (entry !is null) {
        if (button !is null) return button;
        return entry;
    }

    for (uint i = 0; i < container.Childs.Length; i++) {
        CControlBase@ found = FindActionControl(container.Childs[i], entryId);
        if (found !is null) return found;
    }
    return null;
}

bool ClickControl(CControlBase@ ctrl, const string &in what) {
    if (ctrl is null) return false;
    try {
        ctrl.OnAction();
        print("[mapsearch] vote: clicked " + what + ".");
        return true;
    } catch {
        print("[mapsearch] vote: " + what + " threw on OnAction.");
        return false;
    }
}

void FinishVote(const string &in reason) {
    g_voteActive = false;
    g_voteStatus = "Vote stopped: " + reason;
    print("[mapsearch] vote stopped: " + reason + " target='" + g_voteTarget +
          "' mapClicked=" + tostring(g_voteMapClicked) +
          " okClicked=" + tostring(g_voteOkClicked));
}

int FindTargetPage(const string &in name) {
    string want = name.ToLower();
    for (uint i = 0; i < g_scanItems.Length; i++) {
        if (g_scanItems[i].name.ToLower() == want) return g_scanItems[i].page;
    }
    for (uint i = 0; i < g_dialogPageItems.Length; i++) {
        if (g_dialogPageItems[i].name.ToLower() == want) return g_dialogPageItems[i].page;
    }
    return -1;
}

// One vote attempt per call. The map page is opened first, then the cell is
// clicked, then the OK action. Nothing is clicked twice.
void StartVote(const string &in name) {
    if (g_voteActive) return;
    if (g_pageScanActive) {
        g_voteStatus = "Wait for the page scan to finish.";
        return;
    }
    if (g_listCard is null) {
        g_voteStatus = "Open SELECT NEXT MAP first.";
        return;
    }

    int page = FindTargetPage(name);
    if (page < 0) {
        g_voteStatus = "Map not in the scanned list. Press Scan pages first.";
        return;
    }

    g_voteTarget = name;
    g_voteTargetPage = page;
    g_voteActive = true;
    g_voteMapClicked = false;
    g_voteOkClicked = false;
    g_voteLastMs = 0;

    if (int(g_listCard.CurrentPage) != page) {
        g_listCard.CurrentPage = uint(page);
        g_voteStep = 1;
        g_voteStatus = "Opening page " + tostring(page + 1) + "...";
    } else {
        g_voteStep = 2;
        g_voteStatus = "Map is on the open page.";
    }
    print("[mapsearch] vote start: '" + name + "' page=" + tostring(page + 1));
}

// Driven from every frame while a vote is running. One step per settle period.
void UpdateVote() {
    if (!g_voteActive) return;
    uint64 now = Time::Now;
    if (g_voteLastMs != 0 && now - g_voteLastMs < VOTE_SETTLE_MS) return;
    g_voteLastMs = now;

    if (g_listCard is null || g_bestFrame is null) {
        FinishVote("dialog closed");
        return;
    }

    if (g_voteStep == 1) {
        ScanMapDialog();
        if (g_listCard is null) { FinishVote("dialog closed"); return; }
        if (int(g_listCard.CurrentPage) != g_voteTargetPage) {
            g_listCard.CurrentPage = uint(g_voteTargetPage);
            return;
        }
        g_voteStep = 2;
        return;
    }

    if (g_voteStep == 2) {
        ScanMapDialog();
        CControlButton@ cell = FindCellButton(g_voteTarget);
        if (cell is null) {
            FinishVote("map cell not found on page " + tostring(g_voteTargetPage + 1));
            return;
        }
        if (!ClickControl(cell, "map cell")) {
            FinishVote("map cell has no action");
            return;
        }
        g_voteMapClicked = true;
        g_voteStep = 3;
        g_voteStatus = "Map selected. Preparing the vote...";
        return;
    }

    if (g_voteStep == 3) {
        CControlBase@ ok = FindActionControl(g_bestFrame, "ButtonOk");
        if (ok is null) {
            FinishVote("OK action not found");
            return;
        }
        if (!ClickControl(ok, "OK action")) {
            FinishVote("OK action has no action");
            return;
        }
        g_voteOkClicked = true;
        g_voteActive = false;
        g_voteStatus = "Vote sent. Confirm it in the game dialog if one appears.";
        print("[mapsearch] vote done: '" + g_voteTarget + "'.");
        return;
    }
}

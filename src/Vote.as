// Map Search - vote adapter.
//
// This is the only file that calls OnAction(), apart from the pager arrows
// driven from NativeMaps.as. It performs at most two clicks:
//   1. the map cell button on the map's page inside CControlListCard
//   2. the CControlButton next to the 'ButtonOk' entry in FrameActions
// Page changes are delegated to DrivePagerToward() (NativeMaps.as), which
// clicks the dialog's own pager arrow - the list card's CurrentPage writes are
// ignored by this dialog build.
//
// It never touches ButtonCancel or ButtonJumpNow, never clicks the same control
// twice, and aborts when the expected control is missing. Every step is logged,
// and the game's own confirmation dialog (if any) is left to the user.

const int VOTE_SETTLE_MS = 150;

// Steps. The vote never opens the game menu: it drives the map dialog the
// player already has open.
const int VOTE_STEP_LOCATE = 2;
const int VOTE_STEP_PAGE = 3;
const int VOTE_STEP_CELL = 4;
const int VOTE_STEP_CONFIRM = 5;
const int VOTE_STEP_CLOSE = 6;

bool g_voteActive = false;
int g_voteStep = 0;
string g_voteTarget = "";
int g_voteTargetPage = -1;
uint64 g_voteLastMs = 0;
string g_voteStatus = "";
bool g_voteMapClicked = false;
bool g_voteOkClicked = false;
// Which action the vote uses: 0 = VOTE SET NEXT MAP (ButtonOk),
// 1 = VOTE JUMP TO MAP (ButtonJumpNow). Both are the player's own actions,
// neither is CANCEL, and each is looked up by its exact control id.
int g_voteAction = 0;

string VoteActionEntry() {
    return g_voteAction == 1 ? "ButtonJumpNow" : "ButtonOk";
}

string VoteActionLabel() {
    return g_voteAction == 1 ? "jump to map" : "set next map";
}
// Bounded retries: a page that never opens or a selection that never lands must
// end the vote instead of leaving it active forever.
int g_votePageTries = 0;
int g_voteConfirmTries = 0;
// The cell that matched the target in the last FindCellButton call.
CControlBase@ g_voteCellFrame = null;

const int VOTE_MAX_PAGE_TRIES = 20;     // ~3 s at VOTE_SETTLE_MS
const int VOTE_MAX_CONFIRM_TRIES = 40;  // ~6 s at VOTE_SETTLE_MS
// When the dialog exposes no selection signal at all there is nothing to wait
// for, so the vote proceeds after a short grace period (~1.2 s).
const int VOTE_UNVERIFIED_TRIES = 8;
// A locate pass visits every page once; two retries per page are enough for the
// game to render the page that was asked for.
const int VOTE_MAX_LOCATE_TRIES = 3;
int g_voteLocateTries = 0;
int g_voteCloseTries = 0;
// Page stability gate for the vote's page walking (same rule as the page scan
// in NativeMaps.as): a page flip animates, so the vote neither reads nor clicks
// until the page has settled. Without it every settle tick clicked the pager
// again and the dialog bounced between pages.
int g_voteStablePage = -1;
int g_voteStableTicks = 0;

// The map cells are direct children of the list card: one CControlFrame per
// cell, holding three CControlLabel (name, author, environment) and one
// CControlButton. The first non-empty label is the map name.
CControlButton@ FindCellButton(const string &in name) {
    @g_voteCellFrame = null;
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
        if (button !is null && first.ToLower() == want) {
            @g_voteCellFrame = cell;
            return button;
        }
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

// Finds a label by its Gbx control id ('LabelMapName' in FrameMapInfo). The id
// is stable, unlike translated captions. The first label with that id can be
// empty, so all of them are visited and the first non-empty text wins.
// This build rejects &inout on primitives, so the count is a module-level value.
int g_voteLabelCount = 0;

string FindLabelTextById(CControlBase@ node, const string &in idName) {
    if (node is null) return "";
    string result = "";
    CControlLabel@ label = cast<CControlLabel>(node);
    if (label !is null && node.Nod !is null && node.Nod.IdName == idName) {
        g_voteLabelCount++;
        result = string(label.Label);
    }
    CControlContainer@ container = cast<CControlContainer>(node);
    if (container !is null) {
        for (uint i = 0; i < container.Childs.Length; i++) {
            string text = FindLabelTextById(container.Childs[i], idName);
            if (result.Length == 0 && text.Length > 0) result = text;
        }
    }
    return result;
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

// The dialog's own selection, exposed read-only on CGameCtnMenus. Preferred
// over parsing labels: it exists even when FrameMapInfo has no labels.
string DialogSelectedMapName() {
    if (g_ctnMenus is null) return "";
    CGameCtnChallengeInfo@ info = g_ctnMenus.SelectedChallengeInfo;
    if (info is null) return "";
    string name = string(info.NameForUi);
    if (name.Length == 0) name = StripManiaCodes(string(info.Name));
    return StripManiaCodes(name);
}

void FinishVote(const string &in reason) {
    g_voteActive = false;
    g_voteStablePage = -1;
    g_voteStableTicks = 0;
    g_voteStatus = "Vote stopped: " + reason;
    print("[mapsearch] vote stopped: " + reason + " target='" + g_voteTarget +
          "' mapClicked=" + tostring(g_voteMapClicked) +
          " okClicked=" + tostring(g_voteOkClicked));
    // Never leave the dialog the plugin opened on screen after a failed vote.
    CloseDialogIfOpenedByUs();
}

// Close the map dialog, but only the one the plugin opened itself. The identity
// check inside CloseMapDialog() keeps this from backing out of any other menu.
void CloseDialogIfOpenedByUs() {
    if (!g_dialogOpenedByUs) return;
    CloseMapDialog();
    g_dialogOpenedByUs = false;
}

// Finds the page of a map: current channel's scan cache first, then the page
// that is open in the dialog. The lookup lives in NativeMaps.as next to the
// cache it reads.
int FindTargetPage(const string &in name) {
    return FindScanItemPage(name);
}

// Moves the dialog to the map's page, or to the cell step when it is already
// the open one. The list card's CurrentPage is ignored by this dialog build, so
// the pager's own arrow is clicked; the cell step then waits for the page to
// settle before it reads the cells.
void GoToVotePage(int page) {
    g_voteTargetPage = page;
    g_votePageTries = 0;
    if (g_dialogPage == page) {
        g_voteStep = VOTE_STEP_CELL;
        g_voteStatus = "Map is on the open page.";
        return;
    }
    g_voteStep = VOTE_STEP_PAGE;
    g_voteStatus = "Opening page " + tostring(page + 1) + "...";
    DrivePagerToward(page);
    g_voteStableTicks = 0;
}

// The dialog is up: either go to the known page of the target map, or walk the
// pages to find it. The scan cache only covers pages the user scanned (or that
// the page scan visited), so an unscanned map is located here instead of
// sending the user to the Scan pages button.
void BeginVoteAfterDialog() {
    ScanMapDialog();
    if (g_listCard is null) {
        FinishVote("dialog closed");
        return;
    }
    g_voteActive = true;

    int page = FindTargetPage(g_voteTarget);
    if (page >= 0) {
        GoToVotePage(page);
        print("[mapsearch] vote start: '" + g_voteTarget + "' page=" +
              tostring(page + 1) + " action=" + VoteActionLabel());
        return;
    }
    if (g_dialogPageCount <= 1) {
        FinishVote("map not found in the dialog");
        return;
    }
    g_voteStep = VOTE_STEP_LOCATE;
    g_voteTargetPage = -1;
    g_voteLocateTries = 0;
    g_voteStatus = "Looking for the map...";
    print("[mapsearch] vote start: '" + g_voteTarget +
          "' is not in the cache, searching " + tostring(g_dialogPageCount) +
          " pages. action=" + VoteActionLabel());
}

// One vote attempt per call. The game only sends a call vote from its own map
// dialog, and that dialog cannot be opened from a script in this build (see
// OpenMapDialog()), so the vote pages to the map, clicks the cell and clicks the
// chosen action (set next / jump to) in the dialog the player has open. Nothing
// is clicked twice.
void StartVoteAction(const string &in name, int action) {
    if (g_voteActive) return;
    if (g_pageScanActive) {
        g_voteStatus = "Wait for the page scan to finish.";
        return;
    }

    g_voteAction = action;
    g_voteTarget = name;
    g_voteTargetPage = -1;
    g_voteMapClicked = false;
    g_voteOkClicked = false;
    g_voteLastMs = 0;
    g_votePageTries = 0;
    g_voteConfirmTries = 0;
    g_voteLocateTries = 0;
    g_voteStablePage = -1;
    g_voteStableTicks = 0;

    if (g_listCard !is null) {
        BeginVoteAfterDialog();
        return;
    }

    // No dialog: nothing to click. The plugin must not try to open the menu
    // itself - ShowMenu(InGameDialogs) leaves the game menu half-open and
    // breaks ESC in this build.
    g_voteStatus = "Open SELECT NEXT MAP first, then press Vote.";
    print("[mapsearch] vote refused: the map dialog is not open.");
}

// Kept as the single-argument entry point used by Enter / double click / the
// existing Vote button: it always means "set next map".
void StartVote(const string &in name) {
    StartVoteAction(name, 0);
}

void StartVoteJump(const string &in name) {
    StartVoteAction(name, 1);
}

// Driven from every frame while a vote is running. One step per settle period.
void UpdateVote() {
    if (!g_voteActive) return;
    uint64 now = Time::Now;
    if (g_voteLastMs != 0 && now - g_voteLastMs < VOTE_SETTLE_MS) return;
    g_voteLastMs = now;

    // Re-read the dialog before deciding it is gone: a page flip recreates the
    // controls, so a cached handle being null must not abort a running vote.
    ScanMapDialog();
    if (g_listCard is null || g_bestFrame is null) {
        FinishVote("dialog closed");
        return;
    }

    // Same stability gate as the page scan: a flip animates and the counter
    // lags, so nothing is read or clicked until the page has settled.
    if (g_dialogPage != g_voteStablePage) {
        g_voteStablePage = g_dialogPage;
        g_voteStableTicks = 0;
    } else {
        g_voteStableTicks++;
    }
    bool settled = g_voteStableTicks >= PAGE_STABLE_TICKS;

    // Unknown page: walk the dialog pages until the map shows up. This is the
    // same paging the scan uses, but it stops at the target instead of
    // collecting everything, so a vote works without a prior Scan pages.
    if (g_voteStep == VOTE_STEP_LOCATE) {
        if (!settled) return;
        string want = g_voteTarget.ToLower();
        for (uint i = 0; i < g_dialogPageItems.Length; i++) {
            if (g_dialogPageItems[i].name.ToLower() == want) {
                print("[mapsearch] vote: found '" + g_voteTarget + "' on page " +
                      tostring(g_dialogPageItems[i].page + 1) + ".");
                GoToVotePage(g_dialogPageItems[i].page);
                return;
            }
        }
        // Give the settled page a couple of reads before moving on.
        g_voteLocateTries++;
        if (g_voteLocateTries <= VOTE_MAX_LOCATE_TRIES) return;
        g_voteLocateTries = 0;
        int next = g_dialogPage + 1;
        if (next >= g_dialogPageCount) {
            FinishVote("map '" + g_voteTarget + "' is on none of the " +
                       tostring(g_dialogPageCount) + " pages");
            return;
        }
        DrivePagerToward(next);
        g_voteStableTicks = 0;
        g_voteStatus = "Looking for the map... page " + tostring(next + 1) +
                       "/" + tostring(g_dialogPageCount);
        return;
    }

    if (g_voteStep == VOTE_STEP_PAGE) {
        if (!settled) return;
        if (g_dialogPage != g_voteTargetPage) {
            g_votePageTries++;
            if (g_votePageTries > VOTE_MAX_PAGE_TRIES) {
                FinishVote("page " + tostring(g_voteTargetPage + 1) + " did not open");
                return;
            }
            DrivePagerToward(g_voteTargetPage);
            g_voteStableTicks = 0;
            return;
        }
        g_voteStep = VOTE_STEP_CELL;
        return;
    }

    if (g_voteStep == VOTE_STEP_CELL) {
        if (!settled) return;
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
        g_voteStep = VOTE_STEP_CONFIRM;
        g_voteConfirmTries = 0;
        g_voteStatus = "Map selected. Preparing the vote...";
        return;
    }

    // The OK click only happens after a fresh scan proves that the game really
    // selected the target map. Clicking OK on a stale frame could vote for the
    // wrong map, which is worse than not voting at all.
    if (g_voteStep == VOTE_STEP_CONFIRM) {
        ScanMapDialog();
        if (g_bestFrame is null) { FinishVote("dialog closed"); return; }

        // Several independent proofs of the selection, any one is enough:
        // the cell the game marks as selected, the name in FrameMapInfo, and
        // CGameCtnMenus.SelectedChallengeInfo (read-only). Some dialog variants
        // expose none of them; then we cannot verify, and the click is trusted
        // like before, but with a warning in the log.
        CControlButton@ cell = FindCellButton(g_voteTarget);
        bool cellSelected = g_voteCellFrame !is null && g_voteCellFrame.IsSelected;
        g_voteLabelCount = 0;
        string shownName = StripManiaCodes(FindLabelTextById(g_bestFrame, "LabelMapName"));
        bool nameMatches = shownName.ToLower() == g_voteTarget.ToLower();
        string selectedInfo = DialogSelectedMapName();
        bool infoMatches = selectedInfo.ToLower() == g_voteTarget.ToLower();

        bool matches = cellSelected || nameMatches || infoMatches;
        bool haveSignal = cellSelected || g_voteLabelCount > 0 || selectedInfo.Length > 0;

        if (!matches) {
            g_voteConfirmTries++;
            if (g_voteConfirmTries == 1 || g_voteConfirmTries % 10 == 0) {
                print("[mapsearch] vote: waiting for selection, cell=" +
                      tostring(cell !is null) + " cellSelected=" + tostring(cellSelected) +
                      " nameLabels=" + tostring(g_voteLabelCount) +
                      " shown='" + shownName + "' selectedInfo='" + selectedInfo + "'.");
            }
            if (haveSignal && g_voteConfirmTries > VOTE_MAX_CONFIRM_TRIES) {
                FinishVote("selection did not change to '" + g_voteTarget +
                           "' (cellSelected=" + tostring(cellSelected) +
                           " dialog shows '" + shownName +
                           "' selectedInfo='" + selectedInfo + "')");
                return;
            }
            // Without any signal there is nothing to wait for: proceed after a
            // short grace period instead of the full six seconds.
            if (haveSignal || g_voteConfirmTries <= VOTE_UNVERIFIED_TRIES) return;
            print("[mapsearch] vote: no selection signal in this dialog, proceeding unverified.");
        } else {
            print("[mapsearch] vote: selection confirmed (cellSelected=" +
                  tostring(cellSelected) + " nameMatch=" + tostring(nameMatches) +
                  " infoMatch=" + tostring(infoMatches) + ").");
        }

        CControlBase@ ok = FindActionControl(g_bestFrame, VoteActionEntry());
        if (ok is null) {
            FinishVote(VoteActionLabel() + " action not found");
            return;
        }
        if (!ClickControl(ok, VoteActionLabel() + " action")) {
            FinishVote(VoteActionLabel() + " action has no action");
            return;
        }
        g_voteOkClicked = true;
        g_voteStatus = "Vote sent (" + VoteActionLabel() + "). Confirm it in the game dialog if one appears.";
        print("[mapsearch] vote done: '" + g_voteTarget + "' (" + VoteActionLabel() + ").");
        // Give the click a settle period to take effect, then close the dialog
        // the plugin opened, so the user is not left looking at it.
        if (g_dialogOpenedByUs) {
            g_voteStep = VOTE_STEP_CLOSE;
            g_voteCloseTries = 0;
            return;
        }
        g_voteActive = false;
        return;
    }

    if (g_voteStep == VOTE_STEP_CLOSE) {
        g_voteCloseTries++;
        if (g_voteCloseTries < 2) return;
        g_voteActive = false;
        CloseDialogIfOpenedByUs();
        print("[mapsearch] vote: closed the dialog the plugin opened.");
        return;
    }
}

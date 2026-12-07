// Map Search - Google Sheets import.
//
// The URL is normalized to the CSV endpoint that actually works for
// link-shared sheets: /gviz/tq?tqx=out:csv (the plain /export?format=csv
// endpoint answers HTTP 401 for them). Edit, export and gviz links are all
// accepted because only the sheet id and the gid are read from the input.
//
// One download per URL per session: the parsed rows are cached, and the 3 s
// RefreshAll() re-applies them without touching the network. "Reload sheet"
// forces a fresh download. Errors are stored in g_sheetStatus (shown in the
// window) and logged once per attempt, never per frame.

class SheetMap {
    string name;
    string uid;
    string author;
}

class SheetCacheEntry {
    string url;
    array<SheetMap@> maps;
}

array<SheetCacheEntry@> g_sheetCache;

bool g_sheetImportActive = false;
bool g_sheetError = false;
string g_sheetStatus = "";

// --- URL ------------------------------------------------------------------

// Accepts the normal edit URL, an export URL and an already-CSV gviz URL.
// Non-Google URLs are kept verbatim, so any public CSV mirror works too.
string NormalizeSheetUrl(const string &in raw) {
    string url = raw.Trim();
    if (url.Length == 0) return "";
    int marker = url.IndexOf("/d/");
    if (marker < 0) return url;

    int start = marker + 3;
    int end = start;
    while (end < url.Length) {
        string c = url.SubStr(end, 1);
        if (c == "/" || c == "?" || c == "#") break;
        end++;
    }
    string id = url.SubStr(start, end - start);
    if (id.Length == 0) return "";

    string gid = "";
    int g = url.IndexOf("gid=");
    if (g >= 0) {
        int gs = g + 4;
        int ge = gs;
        while (ge < url.Length) {
            string c = url.SubStr(ge, 1);
            if (c == "&" || c == "#") break;
            ge++;
        }
        gid = url.SubStr(gs, ge - gs);
    }

    string result = "https://docs.google.com/spreadsheets/d/" + id + "/gviz/tq?tqx=out:csv";
    if (gid.Length > 0) result += "&gid=" + gid;
    return result;
}

// --- CSV ------------------------------------------------------------------

// One parsed CSV row. A class around the cell array keeps the parser on the
// well-trodden array<handle-to-class> pattern instead of nested template arrays.
class CsvRow {
    array<string> cells;
}

// Minimal RFC 4180 reader: quoted fields may hold commas, doubled quotes and
// line breaks. Linear in the input size.
array<CsvRow@> ParseCsv(const string &in text) {
    array<CsvRow@> rows;
    CsvRow@ row = CsvRow();
    string field = "";
    bool quoted = false;
    int i = 0;
    int n = text.Length;
    // Skip a UTF-8 BOM so a header cell at column 0 still matches.
    if (n >= 3 && text[0] == 239 && text[1] == 187 && text[2] == 191) i = 3;
    while (i < n) {
        uint8 c = text[i];
        if (quoted) {
            if (c == 34) {
                if (i + 1 < n && text[i + 1] == 34) {
                    field += "\"";
                    i += 2;
                    continue;
                }
                quoted = false;
                i++;
                continue;
            }
            field += text.SubStr(i, 1);
            i++;
            continue;
        }
        if (c == 34 && field.Length == 0) {
            quoted = true;
            i++;
            continue;
        }
        if (c == 44) {
            row.cells.InsertLast(field);
            field = "";
            i++;
            continue;
        }
        if (c == 10 || c == 13) {
            if (c == 13 && i + 1 < n && text[i + 1] == 10) i++;
            i++;
            row.cells.InsertLast(field);
            field = "";
            rows.InsertLast(row);
            @row = CsvRow();
            continue;
        }
        field += text.SubStr(i, 1);
        i++;
    }
    if (field.Length > 0 || row.cells.Length > 0) {
        row.cells.InsertLast(field);
        rows.InsertLast(row);
    }
    return rows;
}

int FindColumnByHeader(const array<string> &in header, const string &in wanted) {
    for (uint i = 0; i < header.Length; i++) {
        if (header[i].Trim().ToLower() == wanted) return int(i);
    }
    return -1;
}

// Counter cells like "1" or "3.5/5" are not map names.
bool IsNumericCell(const string &in text) {
    bool anyDigit = false;
    for (int i = 0; i < text.Length; i++) {
        uint8 c = text[i];
        if (c >= 48 && c <= 57) { anyDigit = true; continue; }
        if (c == 32 || c == 43 || c == 45 || c == 44 || c == 46 || c == 47 || c == 37) continue;
        return false;
    }
    return anyDigit;
}

// Turns the CSV into map records. The "Map name" header wins over the default
// column 0 (which is usually a counter), an explicit S_SheetColumn wins over
// both, and "UID" / "Author login" columns are attached when present.
array<SheetMap@> BuildSheetMaps(const string &in csv) {
    array<SheetMap@> result;
    array<CsvRow@> rows = ParseCsv(csv);
    if (rows.Length == 0) return result;

    int headerRow = -1;
    int mapCol = -1;
    int uidCol = -1;
    int authorCol = -1;
    for (uint r = 0; r < rows.Length && r < 5; r++) {
        CsvRow@ header = rows[r];
        int m = FindColumnByHeader(header.cells, "map name");
        if (m < 0) continue;
        headerRow = int(r);
        mapCol = m;
        uidCol = FindColumnByHeader(header.cells, "uid");
        authorCol = FindColumnByHeader(header.cells, "author login");
        break;
    }

    if (S_SheetColumn > 0) mapCol = S_SheetColumn - 1;
    if (mapCol < 0) {
        int start = headerRow >= 0 ? headerRow + 1 : 0;
        for (int r = start; r < int(rows.Length) && mapCol < 0; r++) {
            CsvRow@ row = rows[r];
            for (uint c = 0; c < row.cells.Length; c++) {
                if (row.cells[c].Trim().Length > 0) { mapCol = int(c); break; }
            }
        }
    }
    if (mapCol < 0) return result;

    for (uint r = 0; r < rows.Length; r++) {
        if (int(r) == headerRow) continue;
        CsvRow@ row = rows[r];
        if (mapCol >= int(row.cells.Length)) continue;
        string cell = row.cells[mapCol].Trim();
        if (cell.Length == 0 || IsNumericCell(cell)) continue;

        string clean = StripManiaCodes(cell).Trim();
        if (clean.Length < 2) continue;

        SheetMap@ item = SheetMap();
        item.name = clean;
        if (uidCol >= 0 && uidCol < int(row.cells.Length)) item.uid = row.cells[uidCol].Trim();
        if (authorCol >= 0 && authorCol < int(row.cells.Length)) {
            item.author = StripManiaCodes(row.cells[authorCol]).Trim();
        }
        result.InsertLast(item);
    }
    return result;
}

// --- cache & import -------------------------------------------------------

SheetCacheEntry@ GetCachedSheet(const string &in url) {
    if (url.Length == 0) return null;
    for (uint i = 0; i < g_sheetCache.Length; i++) {
        if (g_sheetCache[i].url == url) return g_sheetCache[i];
    }
    return null;
}

bool HasCachedSheet() {
    return GetCachedSheet(NormalizeSheetUrl(S_SheetUrl)) !is null;
}

void ApplySheetMaps(const array<SheetMap@> &in maps) {
    for (uint i = 0; i < maps.Length; i++) {
        AddEntry(maps[i].name, maps[i].uid, maps[i].author, "sheet");
    }
}

// Called from RefreshAll(): re-applies the cached rows for the configured URL
// so a refresh never needs the network.
void LoadSheetCache() {
    SheetCacheEntry@ cached = GetCachedSheet(NormalizeSheetUrl(S_SheetUrl));
    if (cached is null) return;
    ApplySheetMaps(cached.maps);
}

// force = false uses the session cache when it has this URL; force = true
// always downloads again ("Reload sheet").
void StartSheetImport(bool force) {
    if (g_sheetImportActive) return;
    string url = NormalizeSheetUrl(S_SheetUrl);
    if (url.Length == 0) {
        g_sheetError = true;
        g_sheetStatus = "Sheet: set a Google Sheet URL first (Settings -> Sources).";
        return;
    }
    if (!force) {
        SheetCacheEntry@ cached = GetCachedSheet(url);
        if (cached !is null) {
            g_sheetError = false;
            g_sheetStatus = "Sheet: " + tostring(cached.maps.Length) + " maps from the session cache.";
            ApplySheetMaps(cached.maps);
            RefreshAll();
            return;
        }
    }
    g_sheetImportActive = true;
    g_sheetError = false;
    g_sheetStatus = "Sheet: downloading...";
    startnew(ImportSheetCoroutine, url);
}

// The request is a coroutine: yield until Finished(), then read the body once.
void ImportSheetCoroutine(const string &in url) {
    Net::HttpRequest@ req = null;
    try {
        @req = Net::HttpGet(url);
    } catch {
        @req = null;
    }
    if (req is null) {
        g_sheetImportActive = false;
        g_sheetError = true;
        g_sheetStatus = "Sheet: could not start the request.";
        print("[mapsearch] sheet: could not start the request.");
        return;
    }
    while (!req.Finished()) yield();

    int code = req.ResponseCode();
    if (code != 200) {
        string err = req.Error();
        g_sheetImportActive = false;
        g_sheetError = true;
        if (code == 401) {
            g_sheetStatus = "Sheet: HTTP 401 - not public. Share -> Anyone with the link.";
        } else if (code == 404) {
            g_sheetStatus = "Sheet: HTTP 404 - wrong URL.";
        } else if (code == 0 && err.Length > 0) {
            g_sheetStatus = "Sheet: no response (" + err + ").";
        } else {
            g_sheetStatus = "Sheet: HTTP " + tostring(code) + ".";
        }
        print("[mapsearch] sheet: HTTP " + tostring(code) +
              (err.Length > 0 ? " (" + err + ")" : "") + " for " + url);
        return;
    }

    array<SheetMap@> maps = BuildSheetMaps(req.String());
    SheetCacheEntry@ entry = GetCachedSheet(url);
    if (entry is null) {
        @entry = SheetCacheEntry();
        entry.url = url;
        g_sheetCache.InsertLast(entry);
    }
    entry.maps = maps;

    g_sheetImportActive = false;
    g_sheetError = false;
    g_sheetStatus = "Sheet: " + tostring(maps.Length) + " maps imported.";
    print("[mapsearch] sheet: " + tostring(maps.Length) + " maps from " + url);
    // The next RefreshAll() applies the cache; no game-state walk from a
    // coroutine while a page scan or vote may be running.
}

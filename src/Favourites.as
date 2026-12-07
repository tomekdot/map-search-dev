// Map Search - favourites.
//
// A favourite is a cleaned, lowercased map name - exactly the key the entry
// list dedupes on (MapEntry.nameLower), so it survives a source change: the
// same map favourited from the server playlist is still a favourite in the
// local map pool.
//
// Persistence is append-only: the file is a JSON object and a save only
// replaces its own "favourites" array, so keys written by a newer build are
// kept. A missing, empty or malformed file simply means "no favourites"; it
// never throws and never resets anything else.

const string FAVOURITES_FILE = "map-search-favourites.json";

// nameLower -> true. A dictionary is the set; values are never read.
dictionary g_favourites;

// Session-only filter: show only favourited maps. Works for every source
// because it is applied in RebuildFilter(), after the entries are collected.
bool g_favouritesOnly = false;

string FavouritesPath() {
    return IO::FromStorageFolder(FAVOURITES_FILE);
}

bool IsFavourite(const string &in nameLower) {
    if (nameLower.Length == 0) return false;
    return g_favourites.Exists(nameLower);
}

void LoadFavourites() {
    g_favourites.DeleteAll();
    string path = FavouritesPath();
    if (!IO::FileExists(path)) return;

    Json::Value@ root = null;
    try {
        @root = Json::FromFile(path);
    } catch {
        @root = null;
    }
    if (root is null || root.GetType() != Json::Type::Object) return;
    if (!root.HasKey("favourites")) return;

    Json::Value@ arr = root["favourites"];
    if (arr is null || arr.GetType() != Json::Type::Array) return;
    for (uint i = 0; i < arr.Length; i++) {
        Json::Value@ item = arr[i];
        if (item is null || item.GetType() != Json::Type::String) continue;
        string key = string(item).Trim().ToLower();
        if (key.Length > 0) g_favourites[key] = true;
    }
}

void SaveFavourites() {
    string path = FavouritesPath();

    // Read the existing object first so unknown keys survive this save.
    Json::Value@ root = null;
    if (IO::FileExists(path)) {
        try {
            @root = Json::FromFile(path);
        } catch {
            @root = null;
        }
    }
    if (root is null || root.GetType() != Json::Type::Object) @root = Json::Object();

    array<string>@ keys = g_favourites.GetKeys();
    keys.SortAsc();
    Json::Value@ arr = Json::Array();
    for (uint i = 0; i < keys.Length; i++) arr.Add(keys[i]);
    root["favourites"] = arr;

    try {
        Json::ToFile(path, root, true);
    } catch {
        // A read-only storage folder must not break the window.
    }
}

// Adds or removes one favourite and persists the set.
void ToggleFavourite(const string &in nameLower) {
    if (nameLower.Length == 0) return;
    if (g_favourites.Exists(nameLower)) g_favourites.Delete(nameLower);
    else g_favourites[nameLower] = true;
    SaveFavourites();
}

int FavouriteCount() {
    return int(g_favourites.GetKeys().Length);
}

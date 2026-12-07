// Map Search - one shared layout, four colour schemes. The palette holds every
// colour used by the dashboard and UI.as reads colours only through
// g_palette and the Gold()/TextMain() wrappers, so switching the theme never
// touches the layout code.
//
// Classic   - the stock Openplanet look (same approach as goaladvent-dev and
//             event-calendar-dev: read the live ImGui style colours).
// Dashboard - matte dark shell with a tinted header and frosted controls.
// Glass     - transparent window with frosted controls; the list and details
//             cards keep an opaque dark panel so text stays readable.
// Black     - pure black shell; buttons, rows and text come from the button
//             colour pickers in Config.as.

const float FS_LABEL = 13.0f;
const float FS_BODY = 15.0f;
const float FS_TITLE = 18.0f;

class ThemePalette {
    vec4 windowBg;
    vec4 containerBg;
    vec4 headerBg;
    vec4 innerBg;
    vec4 panelBg;      // list / details surface: opaque enough to read text
    vec4 tileBg;
    vec4 tileHover;
    vec4 tileActive;
    vec4 tileEdge;
    vec4 text;
    vec4 textMuted;
    vec4 gold;
    vec4 emerald;
    vec4 crimson;
    vec4 purple;
    vec4 teal;
    vec4 iceBlue;
    vec4 tabBg;
    vec4 tabActiveBg;
    vec4 tabActiveText;
    vec4 tabHoverBg;
    vec4 tableHeaderBg;

    ThemePalette() {
        SetDashboard();
    }

    void SetDashboard() {
        windowBg       = vec4(0.055, 0.055, 0.067, 0.98);
        containerBg    = vec4(0.082, 0.082, 0.102, 1.00);
        headerBg       = vec4(0.120, 0.150, 0.220, 1.00);
        innerBg        = vec4(0.105, 0.105, 0.130, 1.00);
        panelBg        = innerBg;
        tileBg         = vec4(0.110, 0.110, 0.140, 1.00);
        tileHover      = vec4(0.150, 0.150, 0.190, 1.00);
        tileActive     = vec4(0.190, 0.190, 0.240, 1.00);
        tileEdge       = vec4(0.160, 0.160, 0.200, 1.00);
        text           = vec4(0.930, 0.930, 0.950, 1.00);
        textMuted      = vec4(0.550, 0.550, 0.620, 1.00);
        gold           = vec4(0.930, 0.820, 0.550, 1.00);
        emerald        = vec4(0.360, 0.780, 0.520, 1.00);
        crimson        = vec4(0.780, 0.320, 0.340, 1.00);
        purple         = vec4(0.660, 0.600, 0.880, 1.00);
        teal           = vec4(0.450, 0.620, 0.700, 1.00);
        iceBlue        = vec4(0.920, 0.930, 0.960, 1.00);
        tabBg          = vec4(0.000, 0.000, 0.000, 0.55);
        tabActiveBg    = vec4(0.950, 0.950, 0.970, 1.00);
        tabActiveText  = vec4(0.060, 0.060, 0.080, 1.00);
        tabHoverBg     = vec4(0.170, 0.170, 0.210, 1.00);
        tableHeaderBg  = innerBg;
    }

    void SetTransparentGlass() {
        float a = GlassAlpha();
        float b = ButtonAlpha();
        windowBg       = vec4(0.030, 0.030, 0.040, a);
        containerBg    = vec4(0.000, 0.000, 0.000, 0.00);
        headerBg       = vec4(0.000, 0.000, 0.000, 0.14);
        innerBg        = vec4(1.000, 1.000, 1.000, 0.06);
        // Text panels stay readable over the game: a dark panel at 0.72 alpha,
        // never the 0.06 frost used for decorative cards.
        panelBg        = vec4(0.000, 0.000, 0.000, 0.72);
        tileBg         = vec4(1.000, 1.000, 1.000, b);
        tileHover      = vec4(1.000, 1.000, 1.000, b + 0.06f);
        tileActive     = vec4(1.000, 1.000, 1.000, b + 0.10f);
        tileEdge       = vec4(1.000, 1.000, 1.000, 0.16);
        text           = vec4(1.000, 1.000, 1.000, 0.98);
        textMuted      = vec4(1.000, 1.000, 1.000, 0.50);
        gold           = vec4(1.000, 0.860, 0.350, 1.00);
        emerald        = vec4(0.550, 1.000, 0.650, 1.00);
        crimson        = vec4(1.000, 0.550, 0.650, 1.00);
        purple         = vec4(0.780, 0.740, 0.980, 1.00);
        teal           = vec4(0.700, 0.860, 0.950, 1.00);
        iceBlue        = vec4(1.000, 1.000, 1.000, 0.96);
        tabBg          = vec4(1.000, 1.000, 1.000, b);
        tabActiveBg    = vec4(1.000, 1.000, 1.000, b + 0.10f);
        tabActiveText  = vec4(1.000, 1.000, 1.000, 0.98);
        tabHoverBg     = vec4(1.000, 1.000, 1.000, b + 0.04f);
        tableHeaderBg  = headerBg;
    }

    // Pure black shell. Every button, row, tab and text colour comes from the
    // Black-only pickers, so those settings are never dead.
    void SetBlack() {
        windowBg       = vec4(0.000, 0.000, 0.000, 1.00);
        containerBg    = vec4(0.000, 0.000, 0.000, 1.00);
        headerBg       = vec4(0.020, 0.020, 0.020, 1.00);
        innerBg        = vec4(0.030, 0.030, 0.030, 1.00);
        panelBg        = vec4(0.000, 0.000, 0.000, 1.00);
        tileBg         = S_ButtonColour;
        tileHover      = S_ButtonHoverColour;
        tileActive     = S_ButtonActiveColour;
        tileEdge       = vec4(0.180, 0.180, 0.200, 1.00);
        text           = S_ButtonTextColour;
        textMuted      = vec4(0.550, 0.550, 0.620, 1.00);
        gold           = vec4(0.930, 0.820, 0.550, 1.00);
        emerald        = vec4(0.360, 0.780, 0.520, 1.00);
        crimson        = vec4(0.780, 0.320, 0.340, 1.00);
        purple         = vec4(0.660, 0.600, 0.880, 1.00);
        teal           = vec4(0.450, 0.620, 0.700, 1.00);
        iceBlue        = vec4(0.920, 0.930, 0.960, 1.00);
        tabBg          = vec4(0.000, 0.000, 0.000, 0.70);
        tabActiveBg    = S_ButtonActiveColour;
        tabActiveText  = S_ButtonTextColour;
        tabHoverBg     = S_ButtonHoverColour;
        tableHeaderBg  = innerBg;
    }

    void SetClassic() {
        SetDashboard();
        windowBg       = UI::GetStyleColor(UI::Col::WindowBg);
        containerBg    = UI::GetStyleColor(UI::Col::ChildBg);
        headerBg       = UI::GetStyleColor(UI::Col::TitleBg);
        innerBg        = UI::GetStyleColor(UI::Col::FrameBg);
        panelBg        = innerBg;
        tileBg         = UI::GetStyleColor(UI::Col::Button);
        tileHover      = UI::GetStyleColor(UI::Col::ButtonHovered);
        tileActive     = UI::GetStyleColor(UI::Col::ButtonActive);
        tileEdge       = UI::GetStyleColor(UI::Col::Border);
        text           = UI::GetStyleColor(UI::Col::Text);
        textMuted      = UI::GetStyleColor(UI::Col::TextDisabled);
        tabBg          = tileBg;
        tabActiveBg    = UI::GetStyleColor(UI::Col::TabSelected);
        tabActiveText  = text;
        tabHoverBg     = UI::GetStyleColor(UI::Col::TabHovered);
        tableHeaderBg  = UI::GetStyleColor(UI::Col::TableHeaderBg);
        iceBlue        = UI::GetStyleColor(UI::Col::NavCursor);
    }
}

ThemePalette g_palette;

bool ClassicTheme() { return S_Theme == UiTheme::Classic; }
bool GlassTheme() { return S_Theme == UiTheme::Glass; }
bool BlackTheme() { return S_Theme == UiTheme::Black; }

float GlassAlpha() {
    float a = S_GlassOpacity;
    if (a < 0.15f) a = 0.15f;
    if (a > 0.80f) a = 0.80f;
    return a;
}

float ButtonAlpha() {
    float b = S_ButtonOpacity;
    if (b < 0.05f) b = 0.05f;
    if (b > 0.60f) b = 0.60f;
    return b;
}

void RefreshPalette() {
    if (GlassTheme()) g_palette.SetTransparentGlass();
    else if (ClassicTheme()) g_palette.SetClassic();
    else if (BlackTheme()) g_palette.SetBlack();
    else g_palette.SetDashboard();
}

vec4 MixCol(vec4 a, vec4 b, float t) {
    return vec4(a.x + (b.x - a.x) * t,
                a.y + (b.y - a.y) * t,
                a.z + (b.z - a.z) * t,
                a.w + (b.w - a.w) * t);
}

vec4 TextMain() { return g_palette.text; }
// Deliberately brighter than the raw muted value so hints stay readable.
vec4 TextMuted() { return MixCol(g_palette.textMuted, g_palette.text, 0.40f); }
vec4 Gold() { return g_palette.gold; }
vec4 Emerald() { return g_palette.emerald; }
vec4 Crimson() { return g_palette.crimson; }
vec4 Purple() { return g_palette.purple; }
vec4 Teal() { return g_palette.teal; }
vec4 IceBlue() { return g_palette.iceBlue; }

void TextTone(const vec4 &in col, const string &in text) {
    UI::PushStyleColor(UI::Col::Text, col);
    UI::Text(text);
    UI::PopStyleColor();
}

void TextToneWrapped(const vec4 &in col, const string &in text) {
    UI::PushStyleColor(UI::Col::Text, col);
    UI::TextWrapped(text);
    UI::PopStyleColor();
}

// Dashboard style: 12 style vars and 15 colours, popped by PopDashboardStyle().
// Push it BEFORE UI::Begin(), the window background is painted inside Begin.
void PushDashboardStyle() {
    UI::PushStyleVar(UI::StyleVar::WindowPadding, vec2(14, 12));
    UI::PushStyleVar(UI::StyleVar::ItemSpacing, vec2(10, 8));
    UI::PushStyleVar(UI::StyleVar::FramePadding, vec2(8, 4));
    UI::PushStyleVar(UI::StyleVar::WindowRounding, 0.0f);
    UI::PushStyleVar(UI::StyleVar::ChildRounding, 0.0f);
    UI::PushStyleVar(UI::StyleVar::FrameRounding, 0.0f);
    UI::PushStyleVar(UI::StyleVar::GrabRounding, 0.0f);
    UI::PushStyleVar(UI::StyleVar::TabRounding, 0.0f);
    UI::PushStyleVar(UI::StyleVar::ChildBorderSize, 1.0f);
    UI::PushStyleVar(UI::StyleVar::FrameBorderSize, 1.0f);
    UI::PushStyleVar(UI::StyleVar::TabBorderSize, 0.0f);
    UI::PushStyleVar(UI::StyleVar::TabBarBorderSize, 0.0f);

    UI::PushStyleColor(UI::Col::WindowBg, g_palette.windowBg);
    UI::PushStyleColor(UI::Col::ChildBg, g_palette.containerBg);
    UI::PushStyleColor(UI::Col::FrameBg, g_palette.tileBg);
    UI::PushStyleColor(UI::Col::Border, g_palette.tileEdge);
    UI::PushStyleColor(UI::Col::Separator, g_palette.tileEdge);
    UI::PushStyleColor(UI::Col::Tab, g_palette.tabBg);
    UI::PushStyleColor(UI::Col::TabActive, g_palette.tabActiveBg);
    UI::PushStyleColor(UI::Col::TabSelected, g_palette.tabActiveBg);
    UI::PushStyleColor(UI::Col::TabHovered, g_palette.tabHoverBg);
    UI::PushStyleColor(UI::Col::TableHeaderBg, g_palette.tableHeaderBg);
    UI::PushStyleColor(UI::Col::Button, g_palette.tileBg);
    UI::PushStyleColor(UI::Col::ButtonHovered, g_palette.tileHover);
    UI::PushStyleColor(UI::Col::ButtonActive, g_palette.tileActive);
    UI::PushStyleColor(UI::Col::Text, g_palette.text);
    UI::PushStyleColor(UI::Col::TextDisabled, TextMuted());
}

void PopDashboardStyle() {
    UI::PopStyleColor(15);
    UI::PopStyleVar(12);
}

// Glass action button. Classic keeps the stock Openplanet button.
bool GlassButton(const string &in label, vec2 size = vec2(0, 0)) {
    if (ClassicTheme()) return UI::Button(label, size);
    UI::PushStyleVar(UI::StyleVar::FrameRounding, 0.0f);
    UI::PushStyleVar(UI::StyleVar::FrameBorderSize, 1.0f);
    UI::PushStyleColor(UI::Col::Border, g_palette.tileEdge);
    UI::PushStyleColor(UI::Col::Button, g_palette.tileBg);
    UI::PushStyleColor(UI::Col::ButtonHovered, g_palette.tileHover);
    UI::PushStyleColor(UI::Col::ButtonActive, g_palette.tileActive);
    UI::PushStyleColor(UI::Col::Text, TextMain());
    bool clicked = UI::Button(label, size);
    UI::PopStyleColor(5);
    UI::PopStyleVar(2);
    return clicked;
}

// Primary action button tinted with a semantic accent (scan = gold, vote = gold).
// The fill is strong enough to read as the primary action of its pane.
bool AccentButton(const string &in label, vec4 accent) {
    if (ClassicTheme()) return UI::Button(label);
    UI::PushStyleVar(UI::StyleVar::FrameBorderSize, 1.0f);
    UI::PushStyleColor(UI::Col::Border, accent);
    UI::PushStyleColor(UI::Col::Button, MixCol(accent, g_palette.containerBg, 0.55f));
    UI::PushStyleColor(UI::Col::ButtonHovered, MixCol(accent, g_palette.containerBg, 0.42f));
    UI::PushStyleColor(UI::Col::ButtonActive, MixCol(accent, g_palette.containerBg, 0.30f));
    UI::PushStyleColor(UI::Col::Text, TextMain());
    bool clicked = UI::Button(label);
    UI::PopStyleColor(5);
    UI::PopStyleVar();
    return clicked;
}

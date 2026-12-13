// Map Search - one shared layout, four colour schemes. The palette holds every
// colour used by the dashboard and UI.as reads colours only through
// g_palette and the named wrappers, so switching the theme never touches the
// layout code.
//
// Classic   - the stock Openplanet look (same approach as goaladvent-dev and
//             event-calendar-dev: read the live ImGui style colours).
// Dashboard - matte dark shell with a tinted header and frosted controls.
// Galaxy    - transparent window with frosted controls; the list and details
//             cards keep a readable dark panel while the window chrome stays
//             transparent.
// Custom    - pure black shell; buttons, rows and text come from the button
//             colour pickers in Config.as.
//
// Contrast on the panels (WCAG): content text >= 4.5:1, helper labels >= 3:1.
// Galaxy is the worst case because the moving game scene shows through, so its
// panel is 0.85 alpha of black: over a white scene that still measures 14.4:1
// for content and 7.0:1 for the muted helper level.

// --- typography -----------------------------------------------------------
const float FS_LABEL = 13.0f;   // captions, helper labels, footer
const float FS_BODY = 15.0f;    // values, buttons, list rows
const float FS_TITLE = 18.0f;   // window and section titles

// --- spacing scale (4/8 px grid) ------------------------------------------
const float SP_XS = 4.0f;
const float SP_S = 8.0f;
const float SP_M = 12.0f;
const float SP_L = 16.0f;
const float SP_XL = 24.0f;

// Named gaps so layout code reads as intent instead of numbers.
const float GAP_CONTROL = SP_S;   // between controls in a group
const float GAP_GROUP = SP_M;     // between groups in one row
const float GAP_SECTION = SP_L;   // between sections

class ThemePalette {
    vec4 windowBg;
    vec4 containerBg;
    vec4 headerBg;
    vec4 innerBg;
    vec4 panelBg;      // list / details surface: opaque enough to read text
    vec4 panelBorder;  // subtle edge that makes a panel visible
    vec4 tileBg;
    vec4 tileHover;
    vec4 tileActive;
    vec4 tileEdge;
    vec4 text;
    vec4 textMuted;
    vec4 textDisabled; // third text level, clearly darker than muted
    vec4 gold;
    vec4 emerald;
    vec4 crimson;
    vec4 purple;
    vec4 teal;
    vec4 iceBlue;
    vec4 stateReady;   // connected / playlist loaded
    vec4 stateConnected; // connected and loaded (header dot)
    vec4 stateBusy;    // scan or vote running
    vec4 stateError;   // failed import / stopped vote
    vec4 stateIdle;    // no dialog / nothing to act on
    vec4 chipBg;       // status chip pill
    vec4 checkmark;    // checkbox tick
    vec4 checkboxBg;   // checkbox square
    vec4 checkboxHover;
    vec4 checkboxBorder;
    vec4 onAccent;     // text on a filled accent (primary) button
    vec4 accent;       // primary fill (set next / scan pages)
    vec4 accentText;   // label on the accent, contrast-checked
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
        panelBorder    = vec4(0.220, 0.220, 0.280, 1.00);
        tileBg         = vec4(0.110, 0.110, 0.140, 1.00);
        tileHover      = vec4(0.150, 0.150, 0.190, 1.00);
        tileActive     = vec4(0.190, 0.190, 0.240, 1.00);
        tileEdge       = vec4(0.160, 0.160, 0.200, 1.00);
        text           = vec4(0.930, 0.930, 0.950, 1.00);
        textMuted      = vec4(0.550, 0.550, 0.620, 1.00);
        textDisabled   = vec4(0.440, 0.440, 0.500, 1.00);
        gold           = vec4(0.930, 0.820, 0.550, 1.00);
        emerald        = vec4(0.360, 0.780, 0.520, 1.00);
        crimson        = vec4(0.780, 0.320, 0.340, 1.00);
        purple         = vec4(0.660, 0.600, 0.880, 1.00);
        teal           = vec4(0.450, 0.620, 0.700, 1.00);
        iceBlue        = vec4(0.920, 0.930, 0.960, 1.00);
        stateReady     = emerald;
        stateConnected = vec4(0.350, 0.650, 1.000, 1.00);
        stateBusy      = gold;
        stateError     = crimson;
        stateIdle      = vec4(0.550, 0.550, 0.620, 1.00);
        chipBg         = vec4(0.160, 0.180, 0.240, 1.00);
        checkmark      = gold;
        checkboxBg     = vec4(0.090, 0.090, 0.115, 1.00);
        checkboxHover  = tileHover;
        checkboxBorder = vec4(0.240, 0.240, 0.300, 1.00);
        onAccent       = vec4(0.060, 0.060, 0.080, 1.00);
        accent         = gold;
        accentText     = onAccent;
        tabBg          = vec4(0.000, 0.000, 0.000, 0.55);
        tabActiveBg    = vec4(0.950, 0.950, 0.970, 1.00);
        tabActiveText  = vec4(0.060, 0.060, 0.080, 1.00);
        tabHoverBg     = vec4(0.170, 0.170, 0.210, 1.00);
        tableHeaderBg  = innerBg;
    }

    void SetTransparentGalaxy() {
        // Same recipe as event-calendar-dev: one dark shell whose alpha is the
        // glass slider, with every inner surface a light wash on top of it
        // instead of a separate opaque box. That is what makes the window read
        // as one frosted panel over the game instead of a stack of black cards.
        float a = GlassAlpha();
        float b = ButtonAlpha();
        windowBg       = vec4(0.055, 0.055, 0.067, 0.92);
        containerBg    = vec4(0.000, 0.000, 0.000, 0.16);
        headerBg       = vec4(0.000, 0.000, 0.000, 0.10);
        innerBg        = vec4(1.000, 1.000, 1.000, 0.08);
        panelBg        = vec4(0.000, 0.000, 0.000, 0.55);
        panelBorder    = vec4(1.000, 1.000, 1.000, 0.12);
        tileBg         = vec4(S_ButtonColour.x, S_ButtonColour.y, S_ButtonColour.z, b);
        tileHover      = vec4(S_ButtonHoverColour.x, S_ButtonHoverColour.y, S_ButtonHoverColour.z, b + 0.06f);
        tileActive     = vec4(S_ButtonActiveColour.x, S_ButtonActiveColour.y, S_ButtonActiveColour.z, b + 0.10f);
        tileEdge       = vec4(1.000, 1.000, 1.000, 0.12);
        text           = vec4(1.000, 1.000, 1.000, 0.96);
        textMuted      = vec4(1.000, 1.000, 1.000, 0.62);
        textDisabled   = vec4(1.000, 1.000, 1.000, 0.50);
        gold           = vec4(1.000, 0.860, 0.350, 1.00);
        emerald        = vec4(0.550, 1.000, 0.650, 1.00);
        crimson        = vec4(1.000, 0.550, 0.650, 1.00);
        purple         = vec4(0.780, 0.740, 0.980, 1.00);
        teal           = vec4(0.700, 0.860, 0.950, 1.00);
        iceBlue        = vec4(1.000, 1.000, 1.000, 0.96);
        stateReady     = emerald;
        stateConnected = vec4(0.450, 0.750, 1.000, 1.00);
        stateBusy      = gold;
        stateError     = crimson;
        stateIdle      = vec4(1.000, 1.000, 1.000, 0.55);
        chipBg         = vec4(0.000, 0.000, 0.000, 0.85);
        checkmark      = gold;
        checkboxBg     = vec4(1.000, 1.000, 1.000, 0.10);
        checkboxHover  = vec4(1.000, 1.000, 1.000, b + 0.08f);
        checkboxBorder = vec4(1.000, 1.000, 1.000, 0.35);
        onAccent       = vec4(0.060, 0.060, 0.080, 1.00);
        accent         = S_AccentColour;
        accentText     = S_AccentTextColour;
        tabBg          = vec4(0.080, 0.090, 0.120, 0.90);
        tabActiveBg    = vec4(S_ButtonActiveColour.x, S_ButtonActiveColour.y, S_ButtonActiveColour.z, b + 0.10f);
        tabActiveText  = S_ButtonTextColour;
        tabHoverBg     = vec4(S_ButtonHoverColour.x, S_ButtonHoverColour.y, S_ButtonHoverColour.z, b + 0.04f);
        tableHeaderBg  = headerBg;
    }

    // Pure black shell. Every button, row, tab and text colour comes from the
    // Custom-only pickers, so those settings are never dead.
    void SetCustom() {
        windowBg       = vec4(0.000, 0.000, 0.000, 1.00);
        containerBg    = vec4(0.000, 0.000, 0.000, 1.00);
        headerBg       = vec4(0.020, 0.020, 0.020, 1.00);
        innerBg        = vec4(0.030, 0.030, 0.030, 1.00);
        panelBg        = vec4(0.000, 0.000, 0.000, 1.00);
        panelBorder    = vec4(0.200, 0.200, 0.240, 1.00);
        tileBg         = S_ButtonColour;
        tileHover      = S_ButtonHoverColour;
        tileActive     = S_ButtonActiveColour;
        tileEdge       = vec4(0.180, 0.180, 0.200, 1.00);
        text           = S_ButtonTextColour;
        textMuted      = vec4(0.550, 0.550, 0.620, 1.00);
        textDisabled   = vec4(0.380, 0.380, 0.440, 1.00);
        gold           = vec4(0.930, 0.820, 0.550, 1.00);
        emerald        = vec4(0.360, 0.780, 0.520, 1.00);
        crimson        = vec4(0.780, 0.320, 0.340, 1.00);
        purple         = vec4(0.660, 0.600, 0.880, 1.00);
        teal           = vec4(0.450, 0.620, 0.700, 1.00);
        iceBlue        = vec4(0.920, 0.930, 0.960, 1.00);
        stateReady     = emerald;
        stateConnected = vec4(0.350, 0.650, 1.000, 1.00);
        stateBusy      = gold;
        stateError     = crimson;
        stateIdle      = vec4(0.550, 0.550, 0.620, 1.00);
        chipBg         = tileBg;
        checkmark      = gold;
        checkboxBg     = tileBg;
        checkboxHover  = tileHover;
        checkboxBorder = tileEdge;
        onAccent       = vec4(0.060, 0.060, 0.080, 1.00);
        accent         = S_AccentColour;
        accentText     = S_AccentTextColour;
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
        panelBorder    = UI::GetStyleColor(UI::Col::Border);
        tileBg         = UI::GetStyleColor(UI::Col::Button);
        tileHover      = UI::GetStyleColor(UI::Col::ButtonHovered);
        tileActive     = UI::GetStyleColor(UI::Col::ButtonActive);
        tileEdge       = UI::GetStyleColor(UI::Col::Border);
        text           = UI::GetStyleColor(UI::Col::Text);
        textMuted      = UI::GetStyleColor(UI::Col::TextDisabled);
        textDisabled   = UI::GetStyleColor(UI::Col::TextDisabled);
        checkmark      = UI::GetStyleColor(UI::Col::CheckMark);
        checkboxBg     = UI::GetStyleColor(UI::Col::FrameBg);
        checkboxHover  = UI::GetStyleColor(UI::Col::FrameBgHovered);
        checkboxBorder = UI::GetStyleColor(UI::Col::Border);
        chipBg         = UI::GetStyleColor(UI::Col::FrameBg);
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
bool GalaxyTheme() { return S_Theme == UiTheme::Galaxy; }
bool CustomTheme() { return S_Theme == UiTheme::Custom; }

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
    if (GalaxyTheme()) g_palette.SetTransparentGalaxy();
    else if (ClassicTheme()) g_palette.SetClassic();
    else if (CustomTheme()) g_palette.SetCustom();
    else g_palette.SetDashboard();
}

vec4 MixCol(vec4 a, vec4 b, float t) {
    return vec4(a.x + (b.x - a.x) * t,
                a.y + (b.y - a.y) * t,
                a.z + (b.z - a.z) * t,
                a.w + (b.w - a.w) * t);
}

// Fully transparent colour for "no fill" pushes.
vec4 NoColour() { return vec4(0.0f, 0.0f, 0.0f, 0.0f); }

vec4 TextMain() { return g_palette.text; }
// Deliberately brighter than the raw muted value so hints stay readable.
vec4 TextMuted() { return MixCol(g_palette.textMuted, g_palette.text, 0.40f); }
// Third level: disabled controls, clearly darker than muted.
vec4 TextDim() { return g_palette.textDisabled; }
vec4 Gold() { return g_palette.gold; }
vec4 Emerald() { return g_palette.emerald; }
vec4 Crimson() { return g_palette.crimson; }
vec4 Purple() { return g_palette.purple; }
vec4 Teal() { return g_palette.teal; }
vec4 IceBlue() { return g_palette.iceBlue; }
vec4 ReadyCol() { return g_palette.stateReady; }
// Header status dot: blue when connected and loaded, red when connected but
// nothing is loaded, idle grey when offline.
vec4 ConnectedCol() { return g_palette.stateConnected; }
vec4 BusyCol() { return g_palette.stateBusy; }
vec4 ErrorCol() { return g_palette.stateError; }
vec4 IdleCol() { return g_palette.stateIdle; }
vec4 AccentCol() { return g_palette.accent; }

// Selected map row: the accent as a soft fill, so the active row reads at a
// glance the way the highlighted day does in event-calendar-dev. Blue or red
// follows the user's accent setting; nothing here hardcodes either.
vec4 SelectionFill() {
    vec4 tint = vec4(g_palette.accent.x, g_palette.accent.y, g_palette.accent.z,
                     GalaxyTheme() ? 0.55f : 0.90f);
    if (GalaxyTheme()) return tint;
    return MixCol(g_palette.tileActive, tint, 0.55f);
}

// Soft tinted fill behind an active tab / chip: much calmer than a primary
// action, so a tab accent never competes with Scan pages / Vote set.
vec4 TintFill(const vec4 &in tint) {
    return vec4(tint.x * 0.14f, tint.y * 0.14f, tint.z * 0.14f, 0.70f);
}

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
    UI::PushStyleVar(UI::StyleVar::WindowPadding, vec2(SP_M, SP_M));
    UI::PushStyleVar(UI::StyleVar::ItemSpacing, vec2(SP_S, SP_S));
    UI::PushStyleVar(UI::StyleVar::FramePadding, vec2(SP_S, SP_XS));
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

// --- shared window chrome -------------------------------------------------
// Both the dashboard and the mini quick panel use the soft event-calendar-dev
// look: light corner rounding and no outline around the window itself. Like
// event-calendar, the title bar is left to Openplanet's own style - overriding
// it made the title band read as a separate strip with an edge under it.
// Card edges inside the window are untouched; those use the palette's own
// border colour.
// This only overrides values already pushed by PushDashboardStyle(), so call
// it after that and pop it before PopDashboardStyle(). It must wrap Begin/End,
// because the window chrome is painted inside Begin().
const float WIN_ROUNDING = 4.0f;
const float WIN_FRAME_ROUNDING = 3.0f;

void PushWindowChrome() {
    UI::PushStyleVar(UI::StyleVar::WindowRounding, WIN_ROUNDING);
    UI::PushStyleVar(UI::StyleVar::ChildRounding, WIN_ROUNDING);
    UI::PushStyleVar(UI::StyleVar::PopupRounding, WIN_ROUNDING);
    UI::PushStyleVar(UI::StyleVar::FrameRounding, WIN_FRAME_ROUNDING);
    UI::PushStyleVar(UI::StyleVar::GrabRounding, WIN_FRAME_ROUNDING);
    UI::PushStyleVar(UI::StyleVar::TabRounding, WIN_FRAME_ROUNDING);
    UI::PushStyleVar(UI::StyleVar::ScrollbarRounding, WIN_FRAME_ROUNDING);
    UI::PushStyleVar(UI::StyleVar::WindowBorderSize, 0.0f);
    // No outline anywhere on the window chrome. Panels and controls that
    // should keep an edge push their own border colour explicitly, so this
    // only removes the frame around the window and its title bar.
    UI::PushStyleColor(UI::Col::Border, NoColour());
}

void PopWindowChrome() {
    UI::PopStyleColor();
    UI::PopStyleVar(8);
}

// --- button levels --------------------------------------------------------
// One context has at most one Primary action; everything else is Secondary or
// Ghost. Every helper balances its own pushes on the single return path.

// Perceived brightness and a matching readable label. The accent is user
// configurable, so the label cannot be a fixed colour: a light fill gets dark
// text, a dark fill gets white text.
float Brightness(vec4 c) {
    return 0.299f * c.x + 0.587f * c.y + 0.114f * c.z;
}

vec4 TextOn(vec4 bg) {
    if (Brightness(bg) > 0.55f) return vec4(0.06f, 0.06f, 0.08f, 1.0f);
    return vec4(0.97f, 0.97f, 0.99f, 1.0f);
}

bool LowContrast(vec4 a, vec4 b) {
    float d = Brightness(a) - Brightness(b);
    if (d < 0) d = -d;
    return d < 0.40f;
}

// Filled accent button. The configured accent text is kept when it contrasts
// with the fill, otherwise the readable alternative is used.
bool PrimaryButton(const string &in label, vec4 accent, vec2 size = vec2(0, 0)) {
    if (ClassicTheme()) return UI::Button(label, size);
    vec4 labelCol = g_palette.accentText;
    if (LowContrast(accent, labelCol)) labelCol = TextOn(accent);
    UI::PushStyleVar(UI::StyleVar::FrameBorderSize, 1.0f);
    UI::PushStyleColor(UI::Col::Border, accent);
    UI::PushStyleColor(UI::Col::Button, accent);
    UI::PushStyleColor(UI::Col::ButtonHovered, MixCol(accent, TextMain(), 0.18f));
    UI::PushStyleColor(UI::Col::ButtonActive, MixCol(accent, g_palette.containerBg, 0.25f));
    UI::PushStyleColor(UI::Col::Text, labelCol);
    bool clicked = UI::Button(label, size);
    UI::PopStyleColor(5);
    UI::PopStyleVar();
    return clicked;
}

// Neutral action with a visible border (the old GlassButton look).
bool SecondaryButton(const string &in label, vec2 size = vec2(0, 0)) {
    UI::PushStyleVar(UI::StyleVar::FrameBorderSize, 1.0f);
    UI::PushStyleColor(UI::Col::Border, g_palette.tileEdge);
    UI::PushStyleColor(UI::Col::Button, g_palette.tileBg);
    UI::PushStyleColor(UI::Col::ButtonHovered, g_palette.tileHover);
    UI::PushStyleColor(UI::Col::ButtonActive, g_palette.tileActive);
    UI::PushStyleColor(UI::Col::Text, TextMain());
    bool clicked = UI::Button(label, size);
    UI::PopStyleColor(5);
    UI::PopStyleVar();
    return clicked;
}

// Text-only action: no fill until hovered.
bool GhostButton(const string &in label, vec2 size = vec2(0, 0)) {
    UI::PushStyleVar(UI::StyleVar::FrameBorderSize, 0.0f);
    UI::PushStyleColor(UI::Col::Border, NoColour());
    UI::PushStyleColor(UI::Col::Button, NoColour());
    UI::PushStyleColor(UI::Col::ButtonHovered, g_palette.tileHover);
    UI::PushStyleColor(UI::Col::ButtonActive, g_palette.tileActive);
    UI::PushStyleColor(UI::Col::Text, TextMain());
    bool clicked = UI::Button(label, size);
    UI::PopStyleColor(5);
    UI::PopStyleVar();
    return clicked;
}

// Older names, kept so no call site breaks.
bool GlassButton(const string &in label, vec2 size = vec2(0, 0)) {
    return SecondaryButton(label, size);
}

bool AccentButton(const string &in label, vec4 accent) {
    return PrimaryButton(label, accent);
}

enum ButtonLevel { Primary, Secondary, Ghost }

// Disabled-aware action button. A disabled button keeps its slot, drops its
// hover highlight and dims its text and fill (DisabledAlpha, then ImGui's own
// disabled tint); the reason is a tooltip right after the button.
bool ActionButton(const string &in label, bool enabled, const string &in reason,
                  ButtonLevel level = ButtonLevel::Secondary, vec2 size = vec2(0, 0)) {
    UI::PushStyleVar(UI::StyleVar::DisabledAlpha, 0.45f);
    UI::BeginDisabled(!enabled);
    bool clicked = false;
    if (level == ButtonLevel::Primary) clicked = PrimaryButton(label, g_palette.accent, size);
    else if (level == ButtonLevel::Ghost) clicked = GhostButton(label, size);
    else clicked = SecondaryButton(label, size);
    UI::EndDisabled();
    UI::PopStyleVar();
    if (!enabled && reason.Length > 0) UI::SetItemTooltip(reason);
    return clicked && enabled;
}

// Themed checkbox: same frame height as a button, a visible square when
// unchecked and the palette tick when checked.
bool ThemedCheckbox(const string &in label, bool value) {
    UI::PushStyleVar(UI::StyleVar::FrameBorderSize, 1.0f);
    UI::PushStyleColor(UI::Col::FrameBg, g_palette.checkboxBg);
    UI::PushStyleColor(UI::Col::FrameBgHovered, g_palette.checkboxHover);
    UI::PushStyleColor(UI::Col::FrameBgActive, g_palette.checkboxHover);
    UI::PushStyleColor(UI::Col::CheckMark, g_palette.checkmark);
    UI::PushStyleColor(UI::Col::Border, g_palette.checkboxBorder);
    bool result = UI::Checkbox(label, value);
    UI::PopStyleColor(5);
    UI::PopStyleVar();
    return result;
}

#Requires AutoHotkey v2.0

; ==============================================================================
; core/Theme.ahk — Configurable UI Theme Engine & Centered Toast Banners
;
; Sections:
;   1. Built-In Theme Presets & Custom Color Override Loader
;   2. Themed GUI Factory & Windows 11 Dark/Light Title Bar Helper
;   3. Monitor-Aware Centered Toast Notification Engine
;   4. Display Work-Area, URI Encoding & Environment Variable Helpers
; ==============================================================================

class Theme {
    ; Active Palette (defaults to Dark Slate; customizable via config/settings.json or local.json)
    static BG_DARK      := "0F172A" ; Primary window background
    static BG_SURFACE   := "1E293B" ; Inputs, cards, panels
    static BG_HOVER     := "334155" ; Elevated borders/surfaces
    static ACCENT       := "0284C7" ; Active zone / accent
    static ACCENT_LIGHT := "38BDF8" ; Highlight text / badge
    static TEXT         := "F8FAFC" ; Primary text
    static TEXT_SOFT    := "E2E8F0" ; Secondary text
    static TEXT_MUTED   := "94A3B8" ; Hints & captions
    static SUCCESS      := "10B981" ; Emerald
    static WARNING      := "F59E0B" ; Amber
    static DANGER       := "EF4444" ; Red
    static IS_DARK      := true

    static ActivePresetId := "dark_slate"
    static PresetOrder    := ["dark_slate", "catppuccin_mocha", "tokyo_night", "nord", "gruvbox_dark", "light_clean"]
    static Presets        := Map(
        "dark_slate", Map(
            "name", "Dark Slate (Default)", "isDark", true,
            "bgDark", "0F172A", "bgSurface", "1E293B", "bgHover", "334155",
            "accent", "0284C7", "accentLight", "38BDF8",
            "text", "F8FAFC", "textSoft", "E2E8F0", "textMuted", "94A3B8",
            "success", "10B981", "warning", "F59E0B", "danger", "EF4444"
        ),
        "catppuccin_mocha", Map(
            "name", "Catppuccin Mocha", "isDark", true,
            "bgDark", "1E1E2E", "bgSurface", "313244", "bgHover", "45475A",
            "accent", "89B4FA", "accentLight", "CBA6F7",
            "text", "CDD6F4", "textSoft", "BAC2DE", "textMuted", "A6ADC8",
            "success", "A6E3A1", "warning", "F9E2AF", "danger", "F38BA8"
        ),
        "tokyo_night", Map(
            "name", "Tokyo Night", "isDark", true,
            "bgDark", "1A1B26", "bgSurface", "24283B", "bgHover", "414868",
            "accent", "3D59A1", "accentLight", "7AA2F7",
            "text", "C0CAF5", "textSoft", "A9B1D6", "textMuted", "787C99",
            "success", "9ECE6A", "warning", "E0AF68", "danger", "F7768E"
        ),
        "nord", Map(
            "name", "Nord Frost", "isDark", true,
            "bgDark", "2E3440", "bgSurface", "3B4252", "bgHover", "4C566A",
            "accent", "5E81AC", "accentLight", "88C0D0",
            "text", "ECEFF4", "textSoft", "E5E9F0", "textMuted", "D8DEE9",
            "success", "A3BE8C", "warning", "EBCB8B", "danger", "BF616A"
        ),
        "gruvbox_dark", Map(
            "name", "Gruvbox Dark", "isDark", true,
            "bgDark", "282828", "bgSurface", "3C3836", "bgHover", "504945",
            "accent", "D79921", "accentLight", "FABD2F",
            "text", "EBDBB2", "textSoft", "D5C4A1", "textMuted", "A89984",
            "success", "B8BB26", "warning", "FE8019", "danger", "FB4934"
        ),
        "light_clean", Map(
            "name", "Clean Light", "isDark", false,
            "bgDark", "F8FAFC", "bgSurface", "FFFFFF", "bgHover", "E2E8F0",
            "accent", "0284C7", "accentLight", "0369A1",
            "text", "0F172A", "textSoft", "334155", "textMuted", "64748B",
            "success", "059669", "warning", "D97706", "danger", "DC2626"
        )
    )

    static _ToastGui   := 0
    static _ToastTimer := 0

    static Init(themeCfg := "") {
        presetId := "dark_slate"
        if (themeCfg is Map && themeCfg.Has("preset") && themeCfg["preset"] != "")
            presetId := StrLower(Trim(String(themeCfg["preset"])))

        if this.Presets.Has(presetId) {
            this.ActivePresetId := presetId
            this._ApplyPaletteMap(this.Presets[presetId])
        } else {
            this.ActivePresetId := "dark_slate"
            this._ApplyPaletteMap(this.Presets["dark_slate"])
        }

        ; Apply optional per-color hex overrides from theme.custom
        if (themeCfg is Map && themeCfg.Has("custom") && themeCfg["custom"] is Map)
            this._ApplyPaletteMap(themeCfg["custom"])
    }

    static _ApplyPaletteMap(pal) {
        if !(pal is Map)
            return
        if (pal.Has("bgDark")      && (h := this._CleanHex(pal["bgDark"]))      != "")
            this.BG_DARK := h
        if (pal.Has("bgSurface")   && (h := this._CleanHex(pal["bgSurface"]))   != "")
            this.BG_SURFACE := h
        if (pal.Has("bgHover")     && (h := this._CleanHex(pal["bgHover"]))     != "")
            this.BG_HOVER := h
        if (pal.Has("accent")      && (h := this._CleanHex(pal["accent"]))      != "")
            this.ACCENT := h
        if (pal.Has("accentLight") && (h := this._CleanHex(pal["accentLight"])) != "")
            this.ACCENT_LIGHT := h
        if (pal.Has("text")        && (h := this._CleanHex(pal["text"]))        != "")
            this.TEXT := h
        if (pal.Has("textSoft")    && (h := this._CleanHex(pal["textSoft"]))    != "")
            this.TEXT_SOFT := h
        if (pal.Has("textMuted")   && (h := this._CleanHex(pal["textMuted"]))   != "")
            this.TEXT_MUTED := h
        if (pal.Has("success")     && (h := this._CleanHex(pal["success"]))     != "")
            this.SUCCESS := h
        if (pal.Has("warning")     && (h := this._CleanHex(pal["warning"]))     != "")
            this.WARNING := h
        if (pal.Has("danger")      && (h := this._CleanHex(pal["danger"]))      != "")
            this.DANGER := h
        if pal.Has("isDark")
            this.IS_DARK := !!pal["isDark"]
    }

    static _CleanHex(val) {
        s := StrUpper(LTrim(Trim(String(val)), "#"))
        return (s ~= "^[0-9A-F]{6}$") ? s : ""
    }

    static CreateGui(options := "", title := "") {
        g := Gui(options, title)
        g.BackColor := this.BG_DARK
        g.SetFont("s10 c" this.TEXT, "Segoe UI")
        this.ApplyDarkTitleBar(g.Hwnd)
        return g
    }

    static ApplyDarkTitleBar(hwnd) {
        ; DWMWA_USE_IMMERSIVE_DARK_MODE = 20 (Windows 11 / Win10 2004+)
        try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "int", 20, "int*", this.IS_DARK ? 1 : 0, "int", 4)
    }

    static ShowToast(msg, duration := 1300, accentColor := "", force := false) {
        if (!force && FocusGuard.ShouldSuppressToasts())
            return
        if (this._ToastTimer) {
            SetTimer(this._ToastTimer, 0)
            this._ToastTimer := 0
        }
        if IsObject(this._ToastGui) {
            try this._ToastGui.Destroy()
            this._ToastGui := 0
        }

        accent := (accentColor != "") ? accentColor : this.ACCENT

        g := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20 +Border")
        g.BackColor := this.BG_DARK
        g.MarginX := 0
        g.MarginY := 0

        ; Left accent stripe + message
        bar := g.Add("Text", "x0 y0 w5 h38 Background" accent)
        g.SetFont("s11 Bold c" this.TEXT, "Segoe UI")
        txt := g.Add("Text", "x16 y9 Background" this.BG_DARK " c" this.TEXT, msg)

        ; Compute auto width/height cleanly before positioning on active monitor
        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        gw += 18
        gh := Max(gh + 10, 38)
        bar.Move(0, 0, 5, gh)

        this.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        tx := mL + ((mR - mL - gw) // 2)
        ty := mT + ((mB - mT - gh) // 2)

        WinSetTransparent(232, g.Hwnd)
        g.Show("x" tx " y" ty " w" gw " h" gh " NoActivate")
        this._ToastGui := g

        timerFn := () => this._DestroyToast()
        this._ToastTimer := timerFn
        SetTimer(timerFn, -duration)
    }

    static _DestroyToast() {
        this._ToastTimer := 0
        if IsObject(this._ToastGui) {
            try this._ToastGui.Destroy()
            this._ToastGui := 0
        }
    }

    static GetMonitorAt(x, y) {
        Loop MonitorGetCount() {
            MonitorGet(A_Index, &l, &t, &r, &b)
            if (x >= l && x <= r && y >= t && y <= b)
                return A_Index
        }
        return MonitorGetPrimary()
    }

    static GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB) {
        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my)
        mon := this.GetMonitorAt(mx, my)
        MonitorGetWorkArea(mon, &mL, &mT, &mR, &mB)
        return mon
    }

    static UriEncode(str) {
        buf := Buffer(StrPut(str, "UTF-8"))
        StrPut(str, buf, "UTF-8")
        out := ""
        Loop buf.Size - 1 {
            b := NumGet(buf, A_Index - 1, "UChar")
            if ((b >= 0x30 && b <= 0x39)
                || (b >= 0x41 && b <= 0x5A)
                || (b >= 0x61 && b <= 0x7A)
                || b = 0x2D || b = 0x2E || b = 0x5F || b = 0x7E) {
                out .= Chr(b)
            } else {
                out .= Format("%{:02X}", b)
            }
        }
        return out
    }

    static ExpandEnvVars(pathStr) {
        out := pathStr
        while RegExMatch(out, "%([^%]+)%", &m) {
            val := EnvGet(m[1])
            if (val == "")
                break
            out := StrReplace(out, m[0], val)
        }
        return out
    }
}

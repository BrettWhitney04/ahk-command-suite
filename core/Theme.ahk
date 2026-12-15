#Requires AutoHotkey v2.0

; ==============================================================================
; core/Theme.ahk — Configurable Win11 Theme Engine, Native Dark Controls,
;                  Overflow Hover Tooltips & Centered Toast Notification System
;
; Sections:
;   1. Curated 16-Theme Library & Configurable Style Properties
;   2. ThemedGui Subclass, Windows 11 DWM Chrome & UxTheme Dark Control Engine
;   3. Monitor-Aware Centered Toast Notification Engine
;   4. Automatic Overflow Hover Tooltips (Edit, Text, ListView, Combo, Button)
;   5. Display Work-Area, URI Encoding & Environment Variable Helpers
; ==============================================================================

class ThemedGui extends Gui {
    Add(args*) {
        ctrl := super.Add(args*)
        if (args.Length >= 1)
            Theme.RegisterControl(this.Hwnd, ctrl, String(args[1]))
        if (args.Length >= 1)
            Theme.StyleControl(ctrl, String(args[1]))
        return ctrl
    }

    Show(options := "") {
        res := super.Show(options)
        if !InStr(options, "Hide")
            Theme.ApplyWindowEffects(this.Hwnd)
        return res
    }

    Destroy() {
        try Theme.UnregisterGui(this.Hwnd)
        return super.Destroy()
    }
}

class Theme {
    ; --- 1. CURATED 16-THEME LIBRARY & STYLE PROPERTIES ---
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

    ; Configurable Windows 11 styling properties (saved under theme.* in config/local.json)
    static Corners            := "rounded" ; rounded | subtle | sharp
    static AccentBorder       := true
    static WindowOpacity      := 248       ; 200..255 (248 = 97% sleek translucency)
    static NativeDarkControls := true

    static ActivePresetId := "dark_slate"
    static PresetOrder    := [
        "dark_slate", "midnight_obsidian", "catppuccin_mocha", "tokyo_night",
        "dracula", "one_dark_pro", "nord", "rose_pine",
        "everforest_dark", "kanagawa_wave", "monokai_pro", "gruvbox_dark",
        "cyberpunk_neon", "synthwave_84", "light_clean", "rose_pine_dawn"
    ]
    static Presets        := Map(
        "dark_slate", Map(
            "name", "Dark Slate (Default)", "isDark", true,
            "bgDark", "0F172A", "bgSurface", "1E293B", "bgHover", "334155",
            "accent", "0284C7", "accentLight", "38BDF8",
            "text", "F8FAFC", "textSoft", "E2E8F0", "textMuted", "94A3B8",
            "success", "10B981", "warning", "F59E0B", "danger", "EF4444"
        ),
        "midnight_obsidian", Map(
            "name", "Midnight Obsidian (OLED)", "isDark", true,
            "bgDark", "09090B", "bgSurface", "18181B", "bgHover", "27272A",
            "accent", "06B6D4", "accentLight", "22D3EE",
            "text", "FAFAFA", "textSoft", "E4E4E7", "textMuted", "A1A1AA",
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
        "dracula", Map(
            "name", "Dracula", "isDark", true,
            "bgDark", "282A36", "bgSurface", "343746", "bgHover", "44475A",
            "accent", "BD93F9", "accentLight", "FF79C6",
            "text", "F8F8F2", "textSoft", "E2E2DC", "textMuted", "6272A4",
            "success", "50FA7B", "warning", "FFB86C", "danger", "FF5555"
        ),
        "one_dark_pro", Map(
            "name", "One Dark Pro", "isDark", true,
            "bgDark", "21252B", "bgSurface", "282C34", "bgHover", "3E4451",
            "accent", "61AFEF", "accentLight", "C678DD",
            "text", "ABB2BF", "textSoft", "D7DAE0", "textMuted", "7F848E",
            "success", "98C379", "warning", "E5C07B", "danger", "E06C75"
        ),
        "nord", Map(
            "name", "Nord Frost", "isDark", true,
            "bgDark", "2E3440", "bgSurface", "3B4252", "bgHover", "4C566A",
            "accent", "5E81AC", "accentLight", "88C0D0",
            "text", "ECEFF4", "textSoft", "E5E9F0", "textMuted", "D8DEE9",
            "success", "A3BE8C", "warning", "EBCB8B", "danger", "BF616A"
        ),
        "rose_pine", Map(
            "name", "Rosé Pine", "isDark", true,
            "bgDark", "191724", "bgSurface", "1F1D2E", "bgHover", "26233A",
            "accent", "EBBCBA", "accentLight", "C4A7E7",
            "text", "E0DEF4", "textSoft", "C9C7DC", "textMuted", "908CAA",
            "success", "9CCFD8", "warning", "F6C177", "danger", "EB6F92"
        ),
        "everforest_dark", Map(
            "name", "Everforest Dark", "isDark", true,
            "bgDark", "272E33", "bgSurface", "2E383C", "bgHover", "414B50",
            "accent", "A7C080", "accentLight", "83C092",
            "text", "D3C6AA", "textSoft", "C5B89C", "textMuted", "859289",
            "success", "A7C080", "warning", "DBBC7F", "danger", "E67E80"
        ),
        "kanagawa_wave", Map(
            "name", "Kanagawa Wave", "isDark", true,
            "bgDark", "1F1F28", "bgSurface", "2A2A37", "bgHover", "363646",
            "accent", "7E9CD8", "accentLight", "957FB8",
            "text", "DCD7BA", "textSoft", "C8C093", "textMuted", "727169",
            "success", "76946A", "warning", "E6C384", "danger", "C34043"
        ),
        "monokai_pro", Map(
            "name", "Monokai Pro", "isDark", true,
            "bgDark", "2D2A2E", "bgSurface", "383539", "bgHover", "49464A",
            "accent", "FF6188", "accentLight", "FFD866",
            "text", "FCFCFA", "textSoft", "DFDFDD", "textMuted", "939293",
            "success", "A9DC76", "warning", "FC9867", "danger", "FF6188"
        ),
        "gruvbox_dark", Map(
            "name", "Gruvbox Dark", "isDark", true,
            "bgDark", "282828", "bgSurface", "3C3836", "bgHover", "504945",
            "accent", "D79921", "accentLight", "FABD2F",
            "text", "EBDBB2", "textSoft", "D5C4A1", "textMuted", "A89984",
            "success", "B8BB26", "warning", "FE8019", "danger", "FB4934"
        ),
        "cyberpunk_neon", Map(
            "name", "Cyberpunk Neon", "isDark", true,
            "bgDark", "0B0A16", "bgSurface", "16142B", "bgHover", "262247",
            "accent", "EC4899", "accentLight", "22D3EE",
            "text", "F8FAFC", "textSoft", "E2E8F0", "textMuted", "94A3B8",
            "success", "34D399", "warning", "FBBF24", "danger", "FB7185"
        ),
        "synthwave_84", Map(
            "name", "Synthwave '84", "isDark", true,
            "bgDark", "1B1429", "bgSurface", "261B3B", "bgHover", "3A2A57",
            "accent", "F92AAD", "accentLight", "36F9F6",
            "text", "F4EEFF", "textSoft", "DDD3EE", "textMuted", "9A86B8",
            "success", "72F1B8", "warning", "FEDE5D", "danger", "FE4450"
        ),
        "light_clean", Map(
            "name", "Clean Light", "isDark", false,
            "bgDark", "F8FAFC", "bgSurface", "FFFFFF", "bgHover", "E2E8F0",
            "accent", "0284C7", "accentLight", "0369A1",
            "text", "0F172A", "textSoft", "334155", "textMuted", "64748B",
            "success", "059669", "warning", "D97706", "danger", "DC2626"
        ),
        "rose_pine_dawn", Map(
            "name", "Rosé Pine Dawn (Light)", "isDark", false,
            "bgDark", "FAF4ED", "bgSurface", "FFFAF3", "bgHover", "F2E9E1",
            "accent", "D7827E", "accentLight", "907AA9",
            "text", "575279", "textSoft", "6E6A86", "textMuted", "9893A5",
            "success", "286983", "warning", "EA9D34", "danger", "B4637A"
        )
    )

    static _ToastGui   := 0
    static _ToastTimer := 0

    ; Overflow hover tooltip state
    static _GuiRegistry      := Map()
    static _ControlRegistry  := Map()
    static _HoverHooked      := false
    static _HoverTipGui      := 0
    static _HoverTipKey      := ""
    static _HoverTipGuiOwner := 0
    static _HoverTimerFn     := 0
    static _HoverWatchFn     := 0
    static _LastMouseX       := -99999
    static _LastMouseY       := -99999

    static Init(themeCfg := "") {
        this.Corners            := "rounded"
        this.AccentBorder       := true
        this.WindowOpacity      := 248
        this.NativeDarkControls := true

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

        if (themeCfg is Map) {
            ; Apply optional per-color hex overrides from theme.custom
            if (themeCfg.Has("custom") && themeCfg["custom"] is Map)
                this._ApplyPaletteMap(themeCfg["custom"])
            if (themeCfg.Has("corners")) {
                c := StrLower(Trim(String(themeCfg["corners"])))
                if (c == "rounded" || c == "subtle" || c == "sharp")
                    this.Corners := c
            }
            if (themeCfg.Has("accentBorder"))
                this.AccentBorder := !!themeCfg["accentBorder"]
            if (themeCfg.Has("opacity")) {
                try {
                    op := Integer(themeCfg["opacity"])
                    this.WindowOpacity := Max(200, Min(255, op))
                }
            }
            if (themeCfg.Has("nativeDarkControls"))
                this.NativeDarkControls := !!themeCfg["nativeDarkControls"]
        }

        this.ApplyAppDarkMode()
        this._EnsureHoverHooks()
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

    ; --- 2. THEMED GUI FACTORY, WIN11 DWM CHROME & UXTHEME DARK CONTROLS ---

    static CreateGui(options := "", title := "") {
        g := ThemedGui(options, title)
        g.BackColor := this.BG_DARK
        g.SetFont("s10 c" this.TEXT, "Segoe UI")
        this.ApplyWindowChrome(g.Hwnd)
        this._GuiRegistry[g.Hwnd] := true
        this._EnsureHoverHooks()
        return g
    }

    static HexToColorRef(hexStr) {
        h := this._CleanHex(hexStr)
        if (h == "")
            return 0
        r := Integer("0x" SubStr(h, 1, 2))
        g := Integer("0x" SubStr(h, 3, 2))
        b := Integer("0x" SubStr(h, 5, 2))
        return (b << 16) | (g << 8) | r
    }

    static ApplyAppDarkMode() {
        try {
            hMod := DllCall("GetModuleHandle", "str", "uxtheme.dll", "ptr")
            if !hMod
                hMod := DllCall("LoadLibrary", "str", "uxtheme.dll", "ptr")
            if !hMod
                return
            ; UxTheme SetPreferredAppMode (#135): 2 = ForceDark, 3 = ForceLight; FlushMenuThemes (#136)
            if (pSetMode := DllCall("GetProcAddress", "ptr", hMod, "ptr", 135, "ptr"))
                DllCall(pSetMode, "int", this.IS_DARK ? 2 : 3)
            if (pFlush := DllCall("GetProcAddress", "ptr", hMod, "ptr", 136, "ptr"))
                DllCall(pFlush)
        }
    }

    static ApplyDarkTitleBar(hwnd) {
        this.ApplyWindowChrome(hwnd)
    }

    static ApplyWindowChrome(hwnd, isFloatingCard := false) {
        if !hwnd
            return
        ; 20 = DWMWA_USE_IMMERSIVE_DARK_MODE
        try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "int", 20, "int*", this.IS_DARK ? 1 : 0, "int", 4)

        ; 33 = DWMWA_WINDOW_CORNER_PREFERENCE (1 = Sharp/DoNotRound, 2 = Round, 3 = RoundSmall)
        cornerPref := (this.Corners == "sharp") ? 1 : (this.Corners == "subtle" ? 3 : 2)
        try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "int", 33, "int*", cornerPref, "int", 4)

        ; 34 = DWMWA_BORDER_COLOR
        borderRef := this.HexToColorRef(this.AccentBorder ? this.ACCENT : this.BG_HOVER)
        try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "int", 34, "uint*", borderRef, "int", 4)

        if !isFloatingCard {
            ; 35 = DWMWA_CAPTION_COLOR, 36 = DWMWA_TEXT_COLOR
            capRef := this.HexToColorRef(this.BG_DARK)
            txtRef := this.HexToColorRef(this.TEXT)
            try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "int", 35, "uint*", capRef, "int", 4)
            try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "int", 36, "uint*", txtRef, "int", 4)
        }
    }

    static ApplyWindowEffects(hwnd) {
        if !hwnd
            return
        this.ApplyWindowChrome(hwnd)
        if (this.WindowOpacity < 255) {
            try WinSetTransparent(this.WindowOpacity, "ahk_id " hwnd)
        }
    }

    static StyleControl(ctrl, ctrlType) {
        if !this.NativeDarkControls || !IsObject(ctrl)
            return
        t := StrLower(Trim(String(ctrlType)))
        isDark := this.IS_DARK

        switch t {
            case "button":
                try DllCall("uxtheme\SetWindowTheme", "ptr", ctrl.Hwnd, "wstr", isDark ? "DarkMode_Explorer" : "Explorer", "ptr", 0)
            case "edit":
                try DllCall("uxtheme\SetWindowTheme", "ptr", ctrl.Hwnd, "wstr", isDark ? "DarkMode_Explorer" : "Explorer", "ptr", 0)
            case "combobox", "dropdownlist", "ddl":
                try DllCall("uxtheme\SetWindowTheme", "ptr", ctrl.Hwnd, "wstr", isDark ? "DarkMode_CFD" : "CFD", "ptr", 0)
            case "listview":
                try DllCall("uxtheme\SetWindowTheme", "ptr", ctrl.Hwnd, "wstr", isDark ? "DarkMode_Explorer" : "Explorer", "ptr", 0)
                try {
                    hdrHwnd := SendMessage(0x101F, 0, 0, ctrl.Hwnd) ; LVM_GETHEADER
                    if hdrHwnd
                        DllCall("uxtheme\SetWindowTheme", "ptr", hdrHwnd, "wstr", isDark ? "DarkMode_ItemsView" : "ItemsView", "ptr", 0)
                }
        }
    }

    ; --- 3. MONITOR-AWARE CENTERED TOAST NOTIFICATION ENGINE ---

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
        this.ApplyWindowChrome(g.Hwnd, true)

        ; Left accent stripe + message
        bar := g.Add("Text", "x0 y0 w5 h38 Background" accent)
        g.SetFont("s11 Bold c" this.TEXT, "Segoe UI")
        g.Add("Text", "x16 y9 Background" this.BG_DARK " c" this.TEXT, msg)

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

    ; --- 4. AUTOMATIC OVERFLOW HOVER TOOLTIPS ---

    static _EnsureHoverHooks() {
        if this._HoverHooked
            return
        this._HoverHooked := true
        OnMessage(0x0200, (wParam, lParam, msg, hwnd) => this._OnMouseMove(hwnd))
        OnMessage(0x0201, (*) => this.HideHoverTip())
        OnMessage(0x0100, (*) => this.HideHoverTip())
    }

    static RegisterControl(guiHwnd, ctrl, ctrlType) {
        if !guiHwnd || !IsObject(ctrl)
            return
        this._GuiRegistry[guiHwnd] := true
        this._ControlRegistry[ctrl.Hwnd] := {
            guiHwnd: guiHwnd,
            ctrl:    ctrl,
            type:    StrLower(Trim(String(ctrlType)))
        }
    }

    static UnregisterGui(guiHwnd) {
        if !guiHwnd
            return
        if this._GuiRegistry.Has(guiHwnd)
            this._GuiRegistry.Delete(guiHwnd)

        toRemove := []
        for cHwnd, info in this._ControlRegistry {
            if (info.guiHwnd == guiHwnd)
                toRemove.Push(cHwnd)
        }
        for _, cHwnd in toRemove
            this._ControlRegistry.Delete(cHwnd)

        if (this._HoverTipGuiOwner == guiHwnd)
            this.HideHoverTip()
    }

    static IsTextOverflowing(hwnd, text, availW, availH := 0, multiLine := false) {
        strTxt := String(text)
        if (strTxt == "" || availW <= 0 || !hwnd)
            return false

        hdc := DllCall("GetDC", "ptr", hwnd, "ptr")
        if !hdc
            return false
        hOldFont := 0
        try {
            hFont := SendMessage(0x0031, 0, 0, hwnd) ; WM_GETFONT
            if hFont
                hOldFont := DllCall("SelectObject", "ptr", hdc, "ptr", hFont, "ptr")

            rc := Buffer(16, 0)
            if !multiLine {
                ; DT_CALCRECT (0x400) | DT_NOPREFIX (0x800) | DT_SINGLELINE (0x20) = 0x0C20
                DllCall("DrawTextW", "ptr", hdc, "wstr", strTxt, "int", -1, "ptr", rc.Ptr, "uint", 0x0C20)
                reqW := NumGet(rc, 8, "int")
                return reqW > availW
            } else {
                ; DT_CALCRECT (0x400) | DT_NOPREFIX (0x800) | DT_WORDBREAK (0x10) = 0x0C10
                NumPut("int", availW, rc, 8)
                DllCall("DrawTextW", "ptr", hdc, "wstr", strTxt, "int", -1, "ptr", rc.Ptr, "uint", 0x0C10)
                reqH := NumGet(rc, 12, "int")
                return (availH > 0) && (reqH > availH)
            }
        } finally {
            if hOldFont
                DllCall("SelectObject", "ptr", hdc, "ptr", hOldFont, "ptr")
            DllCall("ReleaseDC", "ptr", hwnd, "ptr", hdc)
        }
    }

    static GetOverflowInfoAtPoint(winHwnd, ctrlHwnd, mx, my) {
        if !ctrlHwnd
            return 0
        info := 0
        if this._ControlRegistry.Has(ctrlHwnd) {
            info := this._ControlRegistry[ctrlHwnd]
        } else {
            parentHwnd := DllCall("GetParent", "ptr", ctrlHwnd, "ptr")
            if (parentHwnd && this._ControlRegistry.Has(parentHwnd))
                info := this._ControlRegistry[parentHwnd]
        }
        if !IsObject(info)
            return 0

        cHwnd := info.ctrl.Hwnd
        switch info.type {
            case "listview":
                pt := Buffer(8, 0)
                NumPut("int", mx, "int", my, pt, 0)
                DllCall("ScreenToClient", "ptr", cHwnd, "ptr", pt.Ptr)
                cx := NumGet(pt, 0, "int")
                cy := NumGet(pt, 4, "int")

                lvhti := Buffer(24, 0)
                NumPut("int", cx, "int", cy, lvhti, 0)
                SendMessage(0x1039, 0, lvhti.Ptr, cHwnd) ; LVM_SUBITEMHITTEST
                rowIdx0 := NumGet(lvhti, 12, "int")
                colIdx0 := NumGet(lvhti, 16, "int")
                if (rowIdx0 < 0 || colIdx0 < 0)
                    return 0

                cellTxt := ""
                try cellTxt := info.ctrl.GetText(rowIdx0 + 1, colIdx0 + 1)
                if (cellTxt == "")
                    return 0
                colW := SendMessage(0x101D, colIdx0, 0, cHwnd) ; LVM_GETCOLUMNWIDTH
                if (InStr(cellTxt, "`n") || this.IsTextOverflowing(cHwnd, cellTxt, Max(16, colW - 14), 0, false)) {
                    return {
                        text:    cellTxt,
                        key:     cHwnd "|" (rowIdx0 + 1) "|" (colIdx0 + 1),
                        guiHwnd: info.guiHwnd
                    }
                }

            case "edit":
                style := 0
                try style := WinGetStyle("ahk_id " cHwnd)
                if (style & 0x20) ; ES_PASSWORD
                    return 0
                val := ""
                try val := info.ctrl.Value
                if (val == "")
                    return 0
                rc := Buffer(16, 0)
                DllCall("GetClientRect", "ptr", cHwnd, "ptr", rc.Ptr)
                cw := NumGet(rc, 8, "int")
                ch := NumGet(rc, 12, "int")
                isMulti := !!(style & 0x4) ; ES_MULTILINE
                if isMulti {
                    if this.IsTextOverflowing(cHwnd, val, Max(16, cw - 20), Max(16, ch - 4), true)
                        return {text: val, key: String(cHwnd), guiHwnd: info.guiHwnd}
                } else {
                    if this.IsTextOverflowing(cHwnd, val, Max(16, cw - 8), 0, false)
                        return {text: val, key: String(cHwnd), guiHwnd: info.guiHwnd}
                }

            case "text":
                val := ""
                try val := info.ctrl.Value
                if (Trim(val, " `t`r`n") == "")
                    return 0
                rc := Buffer(16, 0)
                DllCall("GetClientRect", "ptr", cHwnd, "ptr", rc.Ptr)
                cw := NumGet(rc, 8, "int")
                ch := NumGet(rc, 12, "int")
                if (cw <= 10 || ch <= 10)
                    return 0
                if (ch >= 28) {
                    if this.IsTextOverflowing(cHwnd, val, cw, ch, true)
                        return {text: val, key: String(cHwnd), guiHwnd: info.guiHwnd}
                } else {
                    if (InStr(val, "`n") || this.IsTextOverflowing(cHwnd, val, cw, 0, false))
                        return {text: val, key: String(cHwnd), guiHwnd: info.guiHwnd}
                }

            case "combobox", "dropdownlist", "ddl":
                val := ""
                try val := info.ctrl.Text
                if (val == "")
                    return 0
                rc := Buffer(16, 0)
                DllCall("GetClientRect", "ptr", cHwnd, "ptr", rc.Ptr)
                cw := NumGet(rc, 8, "int")
                if this.IsTextOverflowing(cHwnd, val, Max(16, cw - 24), 0, false)
                    return {text: val, key: String(cHwnd), guiHwnd: info.guiHwnd}

            case "button":
                val := ""
                try val := StrReplace(info.ctrl.Text, "&&", "&")
                if (val == "")
                    return 0
                rc := Buffer(16, 0)
                DllCall("GetClientRect", "ptr", cHwnd, "ptr", rc.Ptr)
                cw := NumGet(rc, 8, "int")
                if this.IsTextOverflowing(cHwnd, val, Max(16, cw - 12), 0, false)
                    return {text: val, key: String(cHwnd), guiHwnd: info.guiHwnd}
        }
        return 0
    }

    static _OnMouseMove(hwnd) {
        if !hwnd
            return
        rootHwnd := DllCall("GetAncestor", "ptr", hwnd, "uint", 2, "ptr") ; GA_ROOT
        if (!rootHwnd || !this._GuiRegistry.Has(rootHwnd))
            return

        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my)
        if (Abs(mx - this._LastMouseX) <= 3 && Abs(my - this._LastMouseY) <= 3 && IsObject(this._HoverTipGui))
            return
        this._LastMouseX := mx
        this._LastMouseY := my

        if IsObject(this._HoverTipGui) {
            MouseGetPos(, , &curWin, &curCtrl, 2)
            curHit := (curWin && this._GuiRegistry.Has(curWin) && curCtrl) ? this.GetOverflowInfoAtPoint(curWin, curCtrl, mx, my) : 0
            if (!IsObject(curHit) || curHit.key != this._HoverTipKey)
                this.HideHoverTip()
        }

        if (this._HoverTimerFn)
            SetTimer(this._HoverTimerFn, 0)
        this._HoverTimerFn := () => this._CheckHoverTip()
        SetTimer(this._HoverTimerFn, -350)
    }

    static _CheckHoverTip() {
        this._HoverTimerFn := 0
        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my, &winHwnd, &ctrlHwnd, 2)
        if (!winHwnd || !this._GuiRegistry.Has(winHwnd) || !ctrlHwnd) {
            this.HideHoverTip()
            return
        }
        hit := this.GetOverflowInfoAtPoint(winHwnd, ctrlHwnd, mx, my)
        if !IsObject(hit) {
            this.HideHoverTip()
            return
        }
        if (IsObject(this._HoverTipGui) && this._HoverTipKey == hit.key)
            return
        this._ShowHoverTip(hit.text, mx, my, hit.key, hit.guiHwnd)
    }

    static _ShowHoverTip(fullText, mx, my, key, ownerGuiHwnd) {
        this.HideHoverTip()

        dispTxt := (StrLen(fullText) > 1200) ? (SubStr(fullText, 1, 1200) "`r`n...(truncated)") : fullText
        needWrap := !!InStr(dispTxt, "`n")

        g := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20 +Border")
        g.BackColor := this.BG_SURFACE
        g.MarginX := 10
        g.MarginY := 8
        g.SetFont("s9 c" this.TEXT, "Segoe UI")
        this.ApplyWindowChrome(g.Hwnd, true)

        if !needWrap {
            g.Add("Text", "xm ym +0x80 Background" this.BG_SURFACE " c" this.TEXT, dispTxt)
            g.Show("AutoSize Hide")
            g.GetPos(, , &gw, &gh)
            if (gw > 460) {
                g.Destroy()
                needWrap := true
            }
        }

        if needWrap {
            g := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20 +Border")
            g.BackColor := this.BG_SURFACE
            g.MarginX := 10
            g.MarginY := 8
            g.SetFont("s9 c" this.TEXT, "Segoe UI")
            this.ApplyWindowChrome(g.Hwnd, true)
            g.Add("Text", "xm ym w440 +0x80 Background" this.BG_SURFACE " c" this.TEXT, dispTxt)
            g.Show("AutoSize Hide")
        }

        prevDhw := A_DetectHiddenWindows
        DetectHiddenWindows(true)
        try WinGetPos(, , &physW, &physH, "ahk_id " g.Hwnd)
        catch {
            physW := 320
            physH := 60
        } finally {
            DetectHiddenWindows(prevDhw)
        }
        mon := this.GetMonitorAt(mx, my)
        MonitorGetWorkArea(mon, &mL, &mT, &mR, &mB)

        tx := mx + 14
        ty := my + 20
        if (tx + physW > mR - 8)
            tx := Max(mL + 8, mR - physW - 8)
        if (ty + physH > mB - 8)
            ty := Max(mT + 8, my - physH - 14)

        WinSetTransparent(246, g.Hwnd)
        g.Show("x" tx " y" ty " AutoSize NoActivate")

        this._HoverTipGui      := g
        this._HoverTipKey      := key
        this._HoverTipGuiOwner := ownerGuiHwnd
        this._HoverWatchFn     := () => this._WatchHoverTip()
        SetTimer(this._HoverWatchFn, 180)
    }

    static _WatchHoverTip() {
        if !IsObject(this._HoverTipGui) {
            if (this._HoverWatchFn) {
                SetTimer(this._HoverWatchFn, 0)
                this._HoverWatchFn := 0
            }
            return
        }
        if (this._HoverTipGuiOwner && !WinExist("ahk_id " this._HoverTipGuiOwner)) {
            this.HideHoverTip()
            return
        }
        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my, &winHwnd, &ctrlHwnd, 2)
        if (!winHwnd || !this._GuiRegistry.Has(winHwnd) || !ctrlHwnd) {
            this.HideHoverTip()
            return
        }
        hit := this.GetOverflowInfoAtPoint(winHwnd, ctrlHwnd, mx, my)
        if (!IsObject(hit) || hit.key != this._HoverTipKey)
            this.HideHoverTip()
    }

    static HideHoverTip() {
        if (this._HoverTimerFn) {
            SetTimer(this._HoverTimerFn, 0)
            this._HoverTimerFn := 0
        }
        if (this._HoverWatchFn) {
            SetTimer(this._HoverWatchFn, 0)
            this._HoverWatchFn := 0
        }
        if IsObject(this._HoverTipGui) {
            try this._HoverTipGui.Destroy()
            this._HoverTipGui := 0
        }
        this._HoverTipKey      := ""
        this._HoverTipGuiOwner := 0
    }

    ; --- 5. DISPLAY WORK-AREA, URI ENCODING & ENV HELPERS ---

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

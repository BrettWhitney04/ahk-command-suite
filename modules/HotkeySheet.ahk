#Requires AutoHotkey v2.0

; ==============================================================================
; modules/HotkeySheet.ahk — Live Hotkey Cheat Sheet & Conflict Finder
;
; Sections:
;   1. Initialization & Global Shortcut (Win+Alt+/ or Win+Alt+?)
;   2. Live Binding Collector & Conflict Detector (Commands + Built-ins + MX)
;   3. Searchable Cheat Sheet GUI & Markdown Exporter
; ==============================================================================

class HotkeySheet {
    ; --- 1. STATE & INITIALIZATION ---
    static SettingsRef   := 0
    static ActiveProfile := "home"
    static _Gui          := 0
    static _SearchCtrl   := 0
    static _FilterCtrl   := 0
    static _ListCtrl     := 0
    static _BannerCtrl   := 0
    static _Data         := 0
    static _VisibleRows  := []

    static Init(settingsRef, activeProfile := "home") {
        this.SettingsRef   := settingsRef
        this.ActiveProfile := activeProfile

        Hotkey("#!/",  (*) => this.Toggle())
        Hotkey("#+!/", (*) => this.Toggle())

        CommandPalette.RegisterCommand(
            "Hotkey Cheat Sheet & Conflict Finder",
            (*) => this.Toggle(),
            "Suite & Settings / Diagnostics",
            "Win+Alt+/ (?)",
            "View all active shortcuts, F13-F24 Macro Keys keys, and duplicate hotkey conflicts"
        )
    }

    static Toggle(*) {
        try UsageTracker.Record("CMD", "Hotkey Cheat Sheet & Conflict Finder")
        if IsObject(this._Gui) {
            this.Close()
            return
        }
        this.Open()
    }

    static Close(*) {
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
    }

    ; --- 2. LIVE BINDING COLLECTOR & CONFLICT DETECTOR ---

    static CollectBindings(settingsMap := 0, activeProfile := "") {
        prof := (activeProfile != "") ? activeProfile : this.ActiveProfile
        rawItems := []

        ; 1. Registered Command Palette commands with shortcuts (skip bang hints like '%', '=')
        for _, cmd in CommandPalette.Commands {
            sc := Trim(String(cmd.shortcut))
            if (sc == "" || sc == "%" || sc == "%:" || sc == "$" || sc == "=")
                continue
            rawItems.Push({
                shortcut:   sc,
                action:     cmd.name,
                section:    cmd.category,
                source:     "Command",
                isConflict: false,
                normList:   this._SplitShortcutVariants(sc)
            })
        }

        ; 2. Core suite hotkeys/mouse chords not registered inside CommandPalette.Commands
        coreList := [
            {shortcut: "Ctrl+Alt+Space",               action: "Open / Toggle Command Palette",             section: "Suite & Settings"},
            {shortcut: "Win+Alt+W",                    action: "Open Fuzzy Window Switcher (#windows)",     section: "Windows & Layout"},
            {shortcut: "Win+Alt+Scroll",               action: "Adjust Hovered Window Opacity",             section: "Windows & Layout"},
            {shortcut: "Shift+Drag",                   action: "FancyZones: Snap Window to Zone",           section: "Windows & Layout / FancyZones"},
            {shortcut: "Ctrl+Shift+Drag",              action: "FancyZones: Span Window Across Zones",      section: "Windows & Layout / FancyZones"},
            {shortcut: "Win+Alt+Numpad (1-9)",         action: "FancyZones: Snap Active Window to Zone #",  section: "Windows & Layout / FancyZones"},
            {shortcut: "Ctrl+Backspace",               action: "Delete Previous Word cleanly (Win32 Edit)", section: "Clipboard, Files & Text"}
        ]
        if (prof == "home")
            coreList.Push({shortcut: "Ctrl+Alt+T", action: "Toggle Click-Through Overlay (Home alias)", section: "Windows & Layout / Window Controls"})
        else if (prof == "work")
            coreList.Push({shortcut: "CapsLock",   action: "Work CapsLock Quick Action Macro",          section: "Work & Support"})

        for _, c in coreList {
            rawItems.Push({
                shortcut:   c.shortcut,
                action:     c.action,
                section:    c.section,
                source:     "Core Hotkey",
                isConflict: false,
                normList:   this._SplitShortcutVariants(c.shortcut)
            })
        }

        ; 3. Macro Keys (F13-F24) active bindings from settings.json/local.json
        mkKey := (settingsMap is Map) ? (settingsMap.Has("macroKeys") ? "macroKeys" : (settingsMap.Has("mxMaster") ? "mxMaster" : "")) : ""
        if (mkKey != "" && settingsMap[mkKey] is Map) {
            mx := settingsMap[mkKey]
            merged := Map()
            if (mx.Has("shared") && mx["shared"] is Map) {
                for k, v in mx["shared"]
                    merged[StrUpper(Trim(String(k)))] := Trim(String(v))
            }
            if (mx.Has(prof) && mx[prof] is Map) {
                for k, v in mx[prof]
                    merged[StrUpper(Trim(String(k)))] := Trim(String(v))
            }
            Loop 12 {
                keyName := "F" (12 + A_Index)
                if !merged.Has(keyName) || merged[keyName] == ""
                    continue
                actName := merged[keyName]
                rawItems.Push({
                    shortcut:   keyName,
                    action:     "Macro Keys: " actName,
                    section:    "Macro Keys (F13-F24)",
                    source:     "Macro " StrUpper(prof),
                    isConflict: false,
                    normList:   this._SplitShortcutVariants(keyName)
                })
            }
        }

        ; Detect duplicate normalized key chords
        usageMap := Map()
        for idx, item in rawItems {
            for _, norm in item.normList {
                if (norm == "")
                    continue
                if !usageMap.Has(norm)
                    usageMap[norm] := []
                usageMap[norm].Push(idx)
            }
        }

        conflicts := []
        for norm, idxList in usageMap {
            if (idxList.Length > 1) {
                conflicts.Push(norm " (" idxList.Length "×)")
                for _, itemIdx in idxList
                    rawItems[itemIdx].isConflict := true
            }
        }

        return {bindings: rawItems, conflicts: conflicts}
    }

    static _SplitShortcutVariants(sc) {
        s := Trim(String(sc))
        if (s == "")
            return []
        ; Keep "Win+Alt+/ (?)" together as one hotkey instead of splitting on "/"
        sNoQuestion := RegExReplace(s, "\s*\(\?\)\s*$", "")
        parts := InStr(sNoQuestion, " / ") ? StrSplit(sNoQuestion, " / ") : [sNoQuestion]
        out := []
        for _, p in parts {
            norm := this._NormalizeShortcut(p)
            if (norm != "")
                out.Push(norm)
        }
        return out
    }

    static _NormalizeShortcut(raw) {
        s := StrLower(Trim(String(raw)))
        if (s == "")
            return ""
        hasCtrl  := false
        hasShift := false
        hasAlt   := false
        hasWin   := false
        keyPart  := ""

        for _, tok in StrSplit(s, "+") {
            t := Trim(tok)
            if (t == "ctrl" || t == "control")
                hasCtrl := true
            else if (t == "shift")
                hasShift := true
            else if (t == "alt")
                hasAlt := true
            else if (t == "win" || t == "lwin" || t == "rwin")
                hasWin := true
            else
                keyPart .= (keyPart != "" ? "+" : "") t
        }

        out := ""
        if hasCtrl
            out .= "ctrl+"
        if hasShift
            out .= "shift+"
        if hasAlt
            out .= "alt+"
        if hasWin
            out .= "win+"
        return out keyPart
    }

    ; --- 3. SEARCHABLE CHEAT SHEET GUI ---

    static Open(*) {
        if IsObject(this._Gui) {
            try {
                this._Gui.Show()
                this._SearchCtrl.Focus()
                return
            }
        }

        this._Data := this.CollectBindings(this.SettingsRef, this.ActiveProfile)

        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — Live Hotkey Cheat Sheet")
        g.MarginX := 14
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w420", "Hotkey Cheat Sheet  (" StrUpper(this.ActiveProfile) " Profile)")

        cCount := this._Data.conflicts.Length
        cColor := (cCount > 0) ? Theme.DANGER : Theme.SUCCESS
        g.SetFont("s10 Bold c" cColor, "Segoe UI")
        this._BannerCtrl := g.Add("Text", "x+10 ym+2 w310 Right c" cColor,
            this._Data.bindings.Length " bindings  •  " cCount " conflict" (cCount == 1 ? "" : "s"))

        ; Search + Section filter
        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        this._SearchCtrl := g.Add("Edit", "xm y+10 w480 h26 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
        try SendMessage(0x1501, 1, StrPtr("Filter shortcuts, actions, or F13-F24..."), this._SearchCtrl.Hwnd)

        sections := ["All Sections", "Conflicts Only"]
        seenSec := Map()
        for _, b in this._Data.bindings {
            topSec := InStr(b.section, " / ") ? SubStr(b.section, 1, InStr(b.section, " / ") - 1) : b.section
            if !seenSec.Has(topSec) {
                seenSec[topSec] := true
                sections.Push(topSec)
            }
        }
        g.SetFont("s9 c" Theme.TEXT, "Segoe UI")
        this._FilterCtrl := g.Add("DropDownList", "x+10 yp w250 Choose1", sections)

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+10 w740 r16 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["Shortcut", "Action", "Section", "Source / Conflict"])
        lv.ModifyCol(1, 155)
        lv.ModifyCol(2, 275)
        lv.ModifyCol(3, 185)
        lv.ModifyCol(4, 102)
        this._ListCtrl := lv

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        copyBtn  := g.Add("Button", "xm y+10 w145 h28", "Copy Markdown")
        refreshBtn := g.Add("Button", "x+8 yp w100 h28", "Refresh")
        closeBtn := g.Add("Button", "x+407 yp w80 h28", "Close")

        this._Gui := g

        this._SearchCtrl.OnEvent("Change", (*) => this._RenderRows())
        this._FilterCtrl.OnEvent("Change", (*) => this._RenderRows())
        copyBtn.OnEvent("Click",    (*) => this._CopyMarkdown())
        refreshBtn.OnEvent("Click", (*) => (this._Data := this.CollectBindings(this.SettingsRef, this.ActiveProfile), this._RenderRows()))
        closeBtn.OnEvent("Click",   (*) => this.Close())
        g.OnEvent("Escape",         (*) => this.Close())
        g.OnEvent("Close",          (*) => this.Close())

        this._RenderRows()

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        g.Show("x" (mL + (mR - mL - gw) // 2) " y" (mT + Max(30, (mB - mT - gh) // 3)))
        this._SearchCtrl.Focus()
    }

    static _RenderRows() {
        if !IsObject(this._ListCtrl) || !IsObject(this._Data)
            return
        q := StrLower(Trim(this._SearchCtrl.Value))
        secFilter := this._FilterCtrl.Text
        this._VisibleRows := []

        lv := this._ListCtrl
        lv.Opt("-Redraw")
        lv.Delete()
        for _, b in this._Data.bindings {
            if (secFilter == "Conflicts Only" && !b.isConflict)
                continue
            if (secFilter != "All Sections" && secFilter != "Conflicts Only") {
                topSec := InStr(b.section, " / ") ? SubStr(b.section, 1, InStr(b.section, " / ") - 1) : b.section
                if (topSec != secFilter)
                    continue
            }
            if (q != "" && !InStr(StrLower(b.shortcut " " b.action " " b.section " " b.source), q))
                continue

            statusTxt := b.isConflict ? (b.source " [DUP]") : b.source
            lv.Add(, b.shortcut, b.action, b.section, statusTxt)
            this._VisibleRows.Push(b)
        }
        lv.Opt("+Redraw")

        cCount := this._Data.conflicts.Length
        this._BannerCtrl.Opt("c" (cCount > 0 ? Theme.DANGER : Theme.SUCCESS))
        this._BannerCtrl.Value := this._VisibleRows.Length " shown  •  " cCount " conflict" (cCount == 1 ? "" : "s")
    }

    static _CopyMarkdown(*) {
        bt := Chr(96)
        out := "# AHK Command Suite Hotkeys (" StrUpper(this.ActiveProfile) " Profile)`r`n`r`n"
        out .= "| Shortcut | Action | Section | Source |`r`n|---|---|---|---|`r`n"
        for _, b in this._VisibleRows {
            flag := b.isConflict ? " [CONFLICT]" : ""
            out .= "| " bt b.shortcut bt " | " b.action " | " b.section " | " b.source flag " |`r`n"
        }
        A_Clipboard := out
        Theme.ShowToast("Copied " this._VisibleRows.Length " hotkey(s) as Markdown", 1500, Theme.SUCCESS)
    }
}

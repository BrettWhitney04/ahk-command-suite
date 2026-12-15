#Requires AutoHotkey v2.0

; ==============================================================================
; core/UsageTracker.ahk — Local-Only Usage Analytics (What You Use vs. Ignore)
;
; Sections:
;   1. State, Initialization & Legacy palette_usage.json Migration
;   2. Usage Recording, Persistence & Query Helpers
;   3. Usage Analytics Dashboard GUI (Most Used / Unused / By Type)
; ==============================================================================

class UsageTracker {
    ; --- 1. STATE & INITIALIZATION ---
    static StatsPath   := ""
    static Items       := Map() ; "KIND|Name" -> Map("kind", ..., "name", ..., "count", int, "firstUsed", ..., "lastUsed", ...)
    static _Dirty      := false
    static _BoundFlush := 0
    static _Gui        := 0
    static _SearchCtrl := 0
    static _ListCtrl   := 0
    static _PreviewCtrl := 0
    static _CountCtrl  := 0
    static _ViewMode   := "MOST" ; MOST | UNUSED | TYPES
    static _Rows       := []
    static _BtnMost    := 0
    static _BtnUnused  := 0
    static _BtnTypes   := 0

    static Init(statsPath, legacyPalettePath := "") {
        this.StatsPath := (statsPath != "") ? Theme.ExpandEnvVars(String(statsPath)) : ""
        this._BoundFlush := (*) => this.Flush()
        this._Load(legacyPalettePath)

        OnExit((*) => (this.Flush(), 0))

        CommandPalette.RegisterCommand(
            "Diagnostics: Usage Analytics Dashboard...",
            (*) => this.OpenDashboard(),
            "Suite & Settings / Diagnostics",
            "",
            "See most-used commands, hotstrings, bangs & MX keys alongside unused tools"
        )
        CommandPalette.RegisterCommand(
            "Diagnostics: Reset Usage Analytics",
            (*) => this.ConfirmAndReset(),
            "Suite & Settings / Diagnostics",
            "",
            "Clear local usage analytics counters (config/usage_stats.json)"
        )
    }

    static _Load(legacyPalettePath := "") {
        this.Items := Map()
        loadedAny := false

        if (this.StatsPath != "" && FileExist(this.StatsPath)) {
            try {
                data := Json.LoadFile(this.StatsPath)
                if (data is Map && data.Has("items") && data["items"] is Map) {
                    for rawKey, rawEntry in data["items"] {
                        if !(rawEntry is Map)
                            continue
                        cnt := 0
                        try cnt := Integer(rawEntry.Has("count") ? rawEntry["count"] : 0)
                        if (cnt <= 0)
                            continue
                        kind := rawEntry.Has("kind") ? String(rawEntry["kind"]) : this._KindFromKey(String(rawKey))
                        name := rawEntry.Has("name") ? String(rawEntry["name"]) : this._NameFromKey(String(rawKey))
                        key := this._MakeKey(kind, name)
                        this.Items[key] := Map(
                            "kind",      kind,
                            "name",      name,
                            "count",     cnt,
                            "firstUsed", rawEntry.Has("firstUsed") ? String(rawEntry["firstUsed"]) : "",
                            "lastUsed",  rawEntry.Has("lastUsed")  ? String(rawEntry["lastUsed"])  : ""
                        )
                    }
                    loadedAny := true
                }
            }
        }

        ; One-time migration from legacy config/palette_usage.json if usage_stats.json doesn't exist yet
        if (!loadedAny && legacyPalettePath != "") {
            legPath := Theme.ExpandEnvVars(String(legacyPalettePath))
            if FileExist(legPath) {
                try {
                    leg := Json.LoadFile(legPath)
                    if (leg is Map) {
                        today := FormatTime(, "yyyy-MM-dd")
                        for k, v in leg {
                            cnt := 0
                            try cnt := Integer(v)
                            if (cnt <= 0)
                                continue
                            kStr := String(k)
                            kind := this._KindFromKey(kStr)
                            name := this._NameFromKey(kStr)
                            key := this._MakeKey(kind, name)
                            this.Items[key] := Map(
                                "kind",      kind,
                                "name",      name,
                                "count",     cnt,
                                "firstUsed", today,
                                "lastUsed",  today
                            )
                        }
                        if (this.Items.Count > 0)
                            this.Flush(true)
                    }
                }
            }
        }
    }

    static _MakeKey(kind, name) {
        return StrUpper(Trim(String(kind))) "|" Trim(String(name))
    }

    static _KindFromKey(key) {
        sep := InStr(key, "|")
        return sep ? StrUpper(SubStr(key, 1, sep - 1)) : "CMD"
    }

    static _NameFromKey(key) {
        sep := InStr(key, "|")
        return sep ? SubStr(key, sep + 1) : key
    }

    ; --- 2. RECORDING, PERSISTENCE & QUERY HELPERS ---

    static Record(kind, name, flushNow := false) {
        cleanKind := StrUpper(Trim(String(kind)))
        cleanName := Trim(String(name))
        if (cleanKind == "" || cleanName == "")
            return 0

        key := this._MakeKey(cleanKind, cleanName)
        nowDate := FormatTime(, "yyyy-MM-dd")
        nowTs   := FormatTime(, "yyyy-MM-dd HH:mm")

        if this.Items.Has(key) {
            entry := this.Items[key]
            entry["count"] := entry["count"] + 1
            entry["lastUsed"] := nowTs
            if (entry["firstUsed"] == "")
                entry["firstUsed"] := nowDate
        } else {
            this.Items[key] := Map(
                "kind",      cleanKind,
                "name",      cleanName,
                "count",     1,
                "firstUsed", nowDate,
                "lastUsed",  nowTs
            )
        }

        this._Dirty := true
        if flushNow
            this.Flush(true)
        else if IsObject(this._BoundFlush)
            SetTimer(this._BoundFlush, -1000)

        return this.Items[key]["count"]
    }

    static GetCount(kind, name) {
        key := this._MakeKey(kind, name)
        return this.Items.Has(key) ? this.Items[key]["count"] : 0
    }

    static Flush(force := false) {
        if (!force && !this._Dirty)
            return true
        if (this.StatsPath == "")
            return false
        try {
            SplitPath(this.StatsPath, , &dir)
            if (dir != "" && !DirExist(dir))
                DirCreate(dir)
            payload := Map(
                "updatedAt", FormatTime(, "yyyy-MM-dd HH:mm:ss"),
                "items",     this.Items
            )
            Json.SaveFile(this.StatsPath, payload, 2)
            this._Dirty := false
            return true
        }
        return false
    }

    static ConfirmAndReset(*) {
        if (this.Items.Count == 0) {
            Theme.ShowToast("Usage analytics is already empty", 1400, Theme.ACCENT)
            return
        }
        res := MsgBox(
            "Reset all local usage analytics counters (" this.Items.Count " tracked items)?",
            "Reset Usage Analytics",
            "YesNo Icon? 4096"
        )
        if (res == "Yes")
            this.Clear(true)
    }

    static Clear(showToast := true) {
        this.Items := Map()
        this._Dirty := true
        this.Flush(true)
        if IsObject(this._Gui)
            this._RefreshDashboard()
        if showToast
            Theme.ShowToast("Usage analytics reset", 1400, Theme.ACCENT)
    }

    static GetMostUsed(limit := 0) {
        arr := []
        for _, entry in this.Items
            arr.Push(entry)

        ; In-place insertion sort descending by count, then ascending alphabetically
        n := arr.Length
        i := 2
        while (i <= n) {
            cur := arr[i]
            j := i - 1
            while (j >= 1 && (arr[j]["count"] < cur["count"]
                || (arr[j]["count"] == cur["count"] && StrCompare(arr[j]["name"], cur["name"], "Logical") > 0))) {
                arr[j + 1] := arr[j]
                j -= 1
            }
            arr[j + 1] := cur
            i += 1
        }

        if (limit > 0 && arr.Length > limit) {
            trimmed := []
            Loop limit
                trimmed.Push(arr[A_Index])
            return trimmed
        }
        return arr
    }

    static GetUnusedItems() {
        unused := []
        for _, cmd in CommandPalette.Commands {
            if (this.GetCount("CMD", cmd.name) == 0) {
                unused.Push({
                    kind:     "CMD",
                    name:     cmd.name,
                    category: cmd.category,
                    shortcut: cmd.shortcut
                })
            }
        }
        for _, hs in HotstringEngine.Entries {
            if (this.GetCount("HS", hs.trigger) == 0) {
                unused.Push({
                    kind:     "HS",
                    name:     hs.trigger,
                    category: hs.category,
                    shortcut: hs.description
                })
            }
        }
        return unused
    }

    static GetTypeBreakdown() {
        buckets := Map()
        for _, entry in this.Items {
            k := entry["kind"]
            if !buckets.Has(k)
                buckets[k] := Map("kind", k, "unique", 0, "total", 0)
            buckets[k]["unique"] += 1
            buckets[k]["total"]  += entry["count"]
        }
        arr := []
        for _, b in buckets
            arr.Push(b)

        n := arr.Length
        i := 2
        while (i <= n) {
            cur := arr[i]
            j := i - 1
            while (j >= 1 && arr[j]["total"] < cur["total"]) {
                arr[j + 1] := arr[j]
                j -= 1
            }
            arr[j + 1] := cur
            i += 1
        }
        return arr
    }

    static BuildMarkdownSummary() {
        most   := this.GetMostUsed(15)
        unused := this.GetUnusedItems()
        types  := this.GetTypeBreakdown()

        totalExec := 0
        for _, t in types
            totalExec += t["total"]

        out := "# AHK Command Suite Usage Analytics`r`n"
        out .= "- **Generated:** " FormatTime(, "yyyy-MM-dd HH:mm") "`r`n"
        out .= "- **Tracked items:** " this.Items.Count " (" totalExec " total triggers)`r`n"
        out .= "- **Unused commands/hotstrings:** " unused.Length "`r`n`r`n"

        out .= "## Breakdown by Type`r`n"
        if (types.Length == 0) {
            out .= "- _(No usage recorded yet)_`r`n"
        } else {
            for _, t in types
                out .= "- **" t["kind"] "**: " t["total"] " triggers across " t["unique"] " unique items`r`n"
        }

        out .= "`r`n## Top 15 Most Used`r`n"
        if (most.Length == 0) {
            out .= "- _(No usage recorded yet)_`r`n"
        } else {
            for idx, item in most
                out .= idx ". [" item["kind"] "] **" item["name"] "** — " item["count"] "× (last: " item["lastUsed"] ")`r`n"
        }

        out .= "`r`n## Unused Commands & Hotstrings (" unused.Length ")`r`n"
        bt := Chr(96)
        for idx, u in unused {
            if (idx > 25) {
                out .= "- _...and " (unused.Length - 25) " more_`r`n"
                break
            }
            out .= "- [" u.kind "] " bt u.name bt " (" u.category ")`r`n"
        }
        return out
    }

    ; --- 3. USAGE ANALYTICS DASHBOARD GUI ---

    static OpenDashboard(*) {
        this.Flush()
        if IsObject(this._Gui) {
            try {
                this._Gui.Show()
                this._RefreshDashboard()
                return
            }
        }

        this._ViewMode := "MOST"
        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — Usage Analytics")
        g.MarginX := 14
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w480", "Suite Usage Analytics")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        this._CountCtrl := g.Add("Text", "x+10 ym+4 w220 Right c" Theme.TEXT_MUTED, "")

        ; View filter buttons (flat buttons instead of Win32 Tab3 for clean dark-mode styling)
        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        this._BtnMost   := g.Add("Button", "xm y+10 w125 h26", "Most Used")
        this._BtnUnused := g.Add("Button", "x+6 yp w135 h26", "Unused / Cold")
        this._BtnTypes  := g.Add("Button", "x+6 yp w125 h26", "By Type")

        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        this._SearchCtrl := g.Add("Edit", "x+12 yp w307 h26 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
        try SendMessage(0x1501, 1, StrPtr("Filter items..."), this._SearchCtrl.Hwnd)

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+10 w710 r13 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["Type", "Name / Trigger", "Count / Category", "Details / Last Used"])
        lv.ModifyCol(1, 64)
        lv.ModifyCol(2, 260)
        lv.ModifyCol(3, 140)
        lv.ModifyCol(4, 222)
        this._ListCtrl := lv

        g.SetFont("s9 c" Theme.TEXT_MUTED, "Consolas")
        this._PreviewCtrl := g.Add("Edit", "xm y+8 w710 h96 +ReadOnly +Multi +VScroll Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200")

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        copyBtn  := g.Add("Button", "xm y+10 w130 h28", "Copy Summary")
        resetBtn := g.Add("Button", "x+8 yp w110 h28", "Reset Stats")
        closeBtn := g.Add("Button", "x+382 yp w80 h28", "Close")

        this._Gui := g

        this._BtnMost.OnEvent("Click",   (*) => this._SwitchView("MOST"))
        this._BtnUnused.OnEvent("Click", (*) => this._SwitchView("UNUSED"))
        this._BtnTypes.OnEvent("Click",  (*) => this._SwitchView("TYPES"))
        this._SearchCtrl.OnEvent("Change", (*) => this._RefreshDashboard())
        lv.OnEvent("ItemFocus", (*) => this._UpdatePreview())
        lv.OnEvent("Click",     (*) => this._UpdatePreview())
        copyBtn.OnEvent("Click", (*) => (
            A_Clipboard := this.BuildMarkdownSummary(),
            Theme.ShowToast("Usage summary copied to clipboard", 1500, Theme.SUCCESS)
        ))
        resetBtn.OnEvent("Click", (*) => this.ConfirmAndReset())
        closeBtn.OnEvent("Click", (*) => this._CloseGui())
        g.OnEvent("Escape",       (*) => this._CloseGui())
        g.OnEvent("Close",        (*) => this._CloseGui())

        this._RefreshDashboard()

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        g.Show("x" (mL + (mR - mL - gw) // 2) " y" (mT + Max(30, (mB - mT - gh) // 3)))
    }

    static _CloseGui() {
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
    }

    static _SwitchView(mode) {
        this._ViewMode := mode
        this._RefreshDashboard()
    }

    static _RefreshDashboard() {
        if !IsObject(this._ListCtrl)
            return
        q := StrLower(Trim(this._SearchCtrl.Value))
        this._Rows := []

        this._BtnMost.Text   := (this._ViewMode == "MOST"   ? "▸ " : "") "Most Used"
        this._BtnUnused.Text := (this._ViewMode == "UNUSED" ? "▸ " : "") "Unused / Cold"
        this._BtnTypes.Text  := (this._ViewMode == "TYPES"  ? "▸ " : "") "By Type"

        if (this._ViewMode == "MOST") {
            for _, item in this.GetMostUsed() {
                if (q != "" && !InStr(StrLower(item["kind"] " " item["name"]), q))
                    continue
                this._Rows.Push({
                    col1: item["kind"],
                    col2: item["name"],
                    col3: item["count"] "×",
                    col4: "Last: " item["lastUsed"],
                    preview: "[" item["kind"] "] " item["name"] "`r`nCount:      " item["count"] " uses`r`nFirst Used: " item["firstUsed"] "`r`nLast Used:  " item["lastUsed"]
                })
            }
            this._CountCtrl.Value := this._Rows.Length " tracked items"
        } else if (this._ViewMode == "UNUSED") {
            for _, u in this.GetUnusedItems() {
                if (q != "" && !InStr(StrLower(u.kind " " u.name " " u.category), q))
                    continue
                this._Rows.Push({
                    col1: u.kind,
                    col2: u.name,
                    col3: u.category,
                    col4: u.shortcut != "" ? u.shortcut : "(0 uses)",
                    preview: "Unused [" u.kind "]: " u.name "`r`nFolder: " u.category (u.shortcut != "" ? "`r`nInfo:   " u.shortcut : "") "`r`nTotal recorded uses: 0"
                })
            }
            this._CountCtrl.Value := this._Rows.Length " unused items"
        } else {
            for _, b in this.GetTypeBreakdown() {
                if (q != "" && !InStr(StrLower(b["kind"]), q))
                    continue
                this._Rows.Push({
                    col1: b["kind"],
                    col2: this._DescribeKind(b["kind"]),
                    col3: b["total"] " triggers",
                    col4: b["unique"] " unique items",
                    preview: "Type: " b["kind"] " — " this._DescribeKind(b["kind"]) "`r`nTotal Triggers: " b["total"] "`r`nUnique Items:   " b["unique"]
                })
            }
            this._CountCtrl.Value := this._Rows.Length " categories"
        }

        lv := this._ListCtrl
        lv.Opt("-Redraw")
        lv.Delete()
        for _, r in this._Rows
            lv.Add(, r.col1, r.col2, r.col3, r.col4)
        lv.Opt("+Redraw")

        if (this._Rows.Length > 0) {
            lv.Modify(1, "Select Focus Vis")
            this._UpdatePreview(1)
        } else {
            this._PreviewCtrl.Value := (this._ViewMode == "MOST")
                ? "No usage events recorded yet. Run commands, hotstrings, bangs, or macro keys to populate stats."
                : "No items match the current filter."
        }
    }

    static _DescribeKind(kind) {
        switch kind {
            case "CMD":  return "Command Palette & Hotkey Commands"
            case "HS":   return "Dynamic Hotstrings"
            case "BANG": return "Palette Search Bangs (%, $, =, #, @)"
            case "MX":   return "Macro Keys (F13-F24)"
            case "HK":   return "Built-In Hotkeys"
            default:     return kind
        }
    }

    static _UpdatePreview(forcedRow := 0) {
        if !IsObject(this._ListCtrl) || !IsObject(this._PreviewCtrl)
            return
        row := forcedRow ? forcedRow : this._ListCtrl.GetNext(0, "Focused")
        if (row >= 1 && row <= this._Rows.Length)
            this._PreviewCtrl.Value := this._Rows[row].preview
    }
}

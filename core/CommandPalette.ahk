#Requires AutoHotkey v2.0

; ==============================================================================
; core/CommandPalette.ahk — Unified Ctrl+Alt+Space Launcher with Folders
;
; Sections:
;   1. State, Initialization & Registration APIs
;   2. Palette GUI Construction (Header + Profile Toggle Button, Search, List, Preview)
;   3. Folder Browser & Global Multi-Token Search Engine
;   4. Keyboard Navigation, Preview & Execution (Enter = Run/Paste, Ctrl+Enter = Copy)
; ==============================================================================

class CommandPalette {
    ; --- 1. STATE, INITIALIZATION & REGISTRATION APIS ---
    static Commands        := []      ; Registered command objects
    static SearchProviders := []      ; Dynamic item providers (e.g. Scratchpad History)
    static ActiveProfile   := "home"
    static IsManualProfile := false
    static OnToggleProfile := 0       ; Callback invoked when clicking Profile Toggle button

    static _Gui            := 0
    static _PrevHwnd       := 0
    static _Filtered       := []
    static _Mode           := "ALL"   ; ALL | CMD | HS | PAD
    static _CurrentFolder  := ""      ; Empty = root folder list; non-empty = inside folder
    static _SearchCtrl     := 0
    static _ListCtrl       := 0
    static _PreviewCtrl    := 0
    static _BreadcrumbCtrl := 0
    static _BackBtn        := 0
    static _CountCtrl      := 0

    static Init(activeProfile, isManual := false) {
        this.ActiveProfile := activeProfile
        this.IsManualProfile := isManual
        Hotkey("^!Space", (*) => this.Toggle())
        Hotkey("#!w",     (*) => this.Open("#"))

        ; Scoped keyboard navigation while palette window is active
        HotIf((*) => this.IsActive())
        Hotkey("Down",   (*) => this._MoveSelection(1))
        Hotkey("Up",     (*) => this._MoveSelection(-1))
        Hotkey("PgDn",   (*) => this._MoveSelection(8))
        Hotkey("PgUp",   (*) => this._MoveSelection(-8))
        Hotkey("Enter",  (*) => this._ExecuteSelected(false))
        Hotkey("^Enter", (*) => this._ExecuteSelected(true))
        Hotkey("Tab",    (*) => this._CycleMode())
        HotIf()

        ; Backspace goes up one folder ONLY when search input is empty and inside a folder
        HotIf((*) => this.CanGoBackOnBackspace())
        Hotkey("BackSpace", (*) => this._GoBackToFolders())
        HotIf()
    }

    static IsActive() {
        return IsObject(this._Gui) && WinActive("ahk_id " this._Gui.Hwnd)
    }

    static CanGoBackOnBackspace() {
        return this.IsActive() && this._CurrentFolder != "" && IsObject(this._SearchCtrl) && this._SearchCtrl.Value == ""
    }

    static RegisterCommand(name, action, category := "General", shortcut := "", description := "", copyValue := "") {
        for idx, cmd in this.Commands {
            if (cmd.name == name) {
                this.Commands[idx] := {
                    name: name,
                    action: action,
                    category: category,
                    shortcut: shortcut,
                    description: description,
                    copyValue: copyValue
                }
                return
            }
        }
        this.Commands.Push({
            name: name,
            action: action,
            category: category,
            shortcut: shortcut,
            description: description,
            copyValue: copyValue
        })
    }

    static RegisterSearchProvider(fn) {
        this.SearchProviders.Push(fn)
    }

    ; --- 2. PALETTE GUI CONSTRUCTION ---

    static Toggle(*) {
        if IsObject(this._Gui) {
            this.Close()
            return
        }
        this.Open()
    }

    static Open(initialQuery := "") {
        if IsObject(this._Gui)
            this.Close()

        try this._PrevHwnd := WinGetID("A")
        catch
            this._PrevHwnd := 0

        this._Mode := "ALL"
        this._CurrentFolder := ""

        g := Theme.CreateGui("+AlwaysOnTop -Caption +Border +ToolWindow", "AHK Command Palette")
        g.MarginX := 14
        g.MarginY := 12

        ; Header Row: Profile Badge + One-Click Profile Toggle Button
        g.SetFont("s10 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        modeSuffix := this.IsManualProfile ? " [MANUAL]" : ""
        g.Add("Text", "xm ym+3 w340", "AHK SUITE  •  " StrUpper(this.ActiveProfile) " PROFILE" modeSuffix)

        otherProf := (this.ActiveProfile == "work") ? "HOME" : "WORK"
        toggleBtn := g.Add("Button", "x+10 ym w140 h24", "Switch → " otherProf)
        toggleBtn.OnEvent("Click", (*) => this._HandleProfileToggle())

        this._CountCtrl := g.Add("Text", "x+10 ym+4 w220 Right c" Theme.TEXT_MUTED, "")

        ; Search Input (typing searches across all folders immediately; '= ...' runs inline calculator)
        g.SetFont("s12 c" Theme.TEXT, "Segoe UI")
        this._SearchCtrl := g.Add("Edit", "xm y+10 w720 h30 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", initialQuery)
        try SendMessage(0x1501, 1, StrPtr("Search or browse folders...   (> cmds | / hotstrings | # windows | @ pad | = calc)"), this._SearchCtrl.Hwnd)

        ; Breadcrumb / Folder Bar + Permanent Prefix Legend
        g.SetFont("s9 Bold c" Theme.TEXT_SOFT, "Segoe UI")
        this._BackBtn := g.Add("Button", "xm y+8 w76 h24 Disabled", "← Folders")
        this._BackBtn.OnEvent("Click", (*) => this._GoBackToFolders())
        this._BreadcrumbCtrl := g.Add("Text", "x+10 yp+4 w300 c" Theme.TEXT_MUTED, "Folders  •  Mode: ALL  [Tab]")
        g.SetFont("s8 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "x+8 yp+1 w326 Right c" Theme.TEXT_MUTED, "> Cmd  •  / HS  •  # Win  •  @ Pad  •  = Calc")

        ; Results ListView
        g.SetFont("s10 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+8 w720 r12 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["Type", "Folder / Name", "Category / Count", "Details / Shortcut"])
        lv.ModifyCol(1, 56)
        lv.ModifyCol(2, 200)
        lv.ModifyCol(3, 150)
        lv.ModifyCol(4, 290)
        this._ListCtrl := lv

        ; Live Preview Pane
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Consolas")
        this._PreviewCtrl := g.Add("Edit", "xm y+8 w720 h92 +ReadOnly +Multi +VScroll Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200")

        ; Footer Hints
        g.SetFont("s8 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+8 w720", "Enter: Open Folder / Run / Paste   •   Ctrl+Enter: Copy Only   •   Backspace: Back   •   Tab: Filter   •   Esc: Back / Close")

        this._Gui := g

        ; Wire Events
        this._SearchCtrl.OnEvent("Change", (*) => this._Populate(this._SearchCtrl.Value))
        lv.OnEvent("DoubleClick", (*) => this._ExecuteSelected(false))
        lv.OnEvent("ItemFocus",   (*) => this._UpdatePreview())
        lv.OnEvent("Click",       (*) => this._UpdatePreview())
        g.OnEvent("Escape",       (*) => this._HandleEscape())
        g.OnEvent("Close",        (*) => this.Close())

        this._Populate(initialQuery)

        ; Center on the monitor containing the mouse cursor
        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        px := mL + ((mR - mL - gw) // 2)
        py := mT + Max(40, ((mB - mT - gh) // 3))
        g.Show("x" px " y" py)
        this._SearchCtrl.Focus()
        if (initialQuery != "")
            SendMessage(0xB1, StrLen(initialQuery), StrLen(initialQuery), this._SearchCtrl.Hwnd)
    }

    static Close(*) {
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
    }

    static _HandleProfileToggle() {
        this.Close()
        if IsObject(this.OnToggleProfile)
            this.OnToggleProfile.Call()
    }

    static _HandleEscape() {
        ; If inside a folder with no search text, Esc backs out to Folders; otherwise closes palette
        if (this._CurrentFolder != "" && IsObject(this._SearchCtrl) && Trim(this._SearchCtrl.Value) == "") {
            this._GoBackToFolders()
            return
        }
        this.Close()
    }

    static _GoBackToFolders() {
        if (this._CurrentFolder == "")
            return
        this._CurrentFolder := ""
        this._Populate(this._SearchCtrl.Value)
        this._SearchCtrl.Focus()
    }

    ; --- 3. FOLDER BROWSER & GLOBAL MULTI-TOKEN SEARCH ENGINE ---

    static _CycleMode() {
        hasProviders := this.SearchProviders.Length > 0
        switch this._Mode {
            case "ALL": this._Mode := "CMD"
            case "CMD": this._Mode := "HS"
            case "HS":  this._Mode := "WIN"
            case "WIN": this._Mode := hasProviders ? "PAD" : "ALL"
            default:    this._Mode := "ALL"
        }
        this._CurrentFolder := ""
        this._Populate(this._SearchCtrl.Value)
    }

    static _CollectOpenWindows() {
        wins := []
        palHwnd := IsObject(this._Gui) ? this._Gui.Hwnd : 0
        for _, hwnd in WinGetList() {
            if (hwnd == palHwnd)
                continue
            try {
                cls := WinGetClass(hwnd)
                if (cls ~= "WorkerW|Progman|Shell_TrayWnd|AutoHotkeyGUI")
                    continue
                exStyle := WinGetExStyle(hwnd)
                if (exStyle & 0x80) || (exStyle & 0x20) ; ToolWindow or click-through overlay
                    continue
                title := Trim(WinGetTitle(hwnd))
                if (title == "")
                    continue
                cloaked := 0
                DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "int", 14, "int*", &cloaked, "int", 4)
                if cloaked
                    continue

                proc := WinGetProcessName(hwnd)
                appName := RegExReplace(proc, "i)\.exe$", "")
                isMin := (WinGetMinMax(hwnd) == -1)
                detail := appName (isMin ? "  (Minimized)" : "")
                preview := "[Open Window  •  " proc "]`r`n" title "`r`n`r`nEnter: Switch to Window   |   Ctrl+Enter: Switch && Pull to Center Spotlight"

                wins.Push({
                    kind: "WIN",
                    title: title,
                    category: "Open Windows",
                    detail: detail,
                    preview: preview,
                    searchText: title " " appName " " proc " window switch",
                    onEnter: this._MakeWindowFocusCallback(hwnd, false),
                    onCopy: this._MakeWindowFocusCallback(hwnd, true)
                })
            }
        }
        return wins
    }

    static _MakeWindowFocusCallback(hwnd, pullToCenter := false) {
        return (*) => this._ActivateWindow(hwnd, pullToCenter)
    }

    static _ActivateWindow(hwnd, pullToCenter := false) {
        if !WinExist("ahk_id " hwnd) {
            Theme.ShowToast("Window no longer exists", 1200, Theme.WARNING)
            return
        }
        try {
            if (WinGetMinMax("ahk_id " hwnd) == -1)
                WinRestore("ahk_id " hwnd)
            WinActivate("ahk_id " hwnd)
            if pullToCenter {
                WinWaitActive("ahk_id " hwnd, , 0.5)
                FancyZones.SwapWithCenter()
            }
        }
    }

    static _CollectAllItems(effectiveMode) {
        all := []

        if (effectiveMode == "ALL" || effectiveMode == "CMD") {
            for _, cmd in this.Commands {
                all.Push({
                    kind: "CMD",
                    title: cmd.name,
                    category: cmd.category,
                    detail: (cmd.shortcut != "" ? "[" cmd.shortcut "] " : "") cmd.description,
                    preview: cmd.name (cmd.shortcut != "" ? "   (" cmd.shortcut ")" : "") "`r`nFolder: " cmd.category (cmd.description != "" ? "`r`n`r`n" cmd.description : ""),
                    searchText: cmd.name " " cmd.category " " cmd.shortcut " " cmd.description,
                    ref: cmd
                })
            }
        }

        if (effectiveMode == "ALL" || effectiveMode == "HS") {
            for _, hs in HotstringEngine.Entries {
                all.Push({
                    kind: "HS",
                    title: hs.trigger,
                    category: hs.category,
                    detail: hs.description,
                    preview: "[" hs.sourceLabel " Hotstring: " hs.trigger "]`r`n" HotstringEngine.GetPreviewText(hs),
                    searchText: hs.trigger " " hs.category " " hs.description " " hs.text,
                    ref: hs
                })
            }
        }

        if (effectiveMode == "ALL" || effectiveMode == "WIN") {
            for _, w in this._CollectOpenWindows()
                all.Push(w)
        }

        if (effectiveMode == "ALL" || effectiveMode == "PAD") {
            for _, providerFn in this.SearchProviders {
                try {
                    for _, d in providerFn.Call()
                        all.Push(d)
                }
            }
        }

        return all
    }

    static _Populate(rawQuery) {
        if !IsObject(this._ListCtrl)
            return

        q := Trim(rawQuery)

        ; MODE C: Live Inline Calculator ('= 12500 * 3%' or '= 482.50 + 195.25')
        if (SubStr(q, 1, 1) == "=") {
            this._PopulateCalculator(Trim(SubStr(q, 2)))
            return
        }

        effectiveMode := this._Mode
        if (SubStr(q, 1, 1) == ">") {
            effectiveMode := "CMD"
            q := Trim(SubStr(q, 2))
        } else if (SubStr(q, 1, 1) == "/") {
            effectiveMode := "HS"
            q := Trim(SubStr(q, 2))
        } else if (SubStr(q, 1, 1) == "#") {
            effectiveMode := "WIN"
            q := Trim(SubStr(q, 2))
        } else if (SubStr(q, 1, 1) == "@") {
            effectiveMode := "PAD"
            q := Trim(SubStr(q, 2))
        }

        allItems := this._CollectAllItems(effectiveMode)
        this._Filtered := []

        ; MODE A: Empty Search -> Folder Browser (or direct list in WIN / PAD mode)
        if (q == "") {
            if (effectiveMode == "WIN") {
                this._BackBtn.Opt("+Disabled")
                this._BreadcrumbCtrl.Value := "Open Windows  •  Mode: WIN  [Tab]"
                for _, item in allItems
                    this._Filtered.Push(item)
            } else if (effectiveMode == "PAD") {
                this._BackBtn.Opt("+Disabled")
                this._BreadcrumbCtrl.Value := "Scratchpad History  •  Mode: PAD  [Tab]"
                for _, item in allItems
                    this._Filtered.Push(item)
            } else if (this._CurrentFolder == "") {
                this._BuildRootFolderList(allItems, effectiveMode)
            } else {
                this._BuildInsideFolderList(allItems, this._CurrentFolder, effectiveMode)
            }
        } else {
            ; MODE B: Active Search -> Instant global search across all folders
            this._BackBtn.Opt("+Disabled")
            this._BreadcrumbCtrl.Value := "Search Results  •  Mode: " effectiveMode

            tokens := StrSplit(StrLower(q), " ")
            exactMatches := []
            otherMatches := []
            lowerQ := StrLower(q)

            for _, item in allItems {
                if this._MatchesAll(StrLower(item.searchText), tokens) {
                    if (StrLower(item.title) == lowerQ || InStr(StrLower(item.title), lowerQ) == 1)
                        exactMatches.Push(item)
                    else
                        otherMatches.Push(item)
                }
            }
            for _, m in exactMatches
                this._Filtered.Push(m)
            for _, m in otherMatches
                this._Filtered.Push(m)
        }

        this._RenderList()
    }

    static _BuildRootFolderList(allItems, effectiveMode) {
        this._BackBtn.Opt("+Disabled")
        this._BreadcrumbCtrl.Value := "Folders  •  Mode: " effectiveMode "  [Tab]"

        ; Group items by category preserving preferred display order
        preferredOrder := [
            "Work", "Helpdesk", "Home", "Network", "Bookmarks", "Open Windows", "FancyZones", "Window", "Clipboard", "Text", "Utilities", "Suite",
            "Greetings & Sign-Offs", "Customer Responses", "Dynamic Notes & Internal",
            "Date & Time", "Scratchpad History"
        ]

        grouped := Map()
        for _, item in allItems {
            cat := item.category
            if !grouped.Has(cat)
                grouped[cat] := []
            grouped[cat].Push(item)
        }

        orderedCats := []
        seen := Map()
        for _, pCat in preferredOrder {
            if grouped.Has(pCat) {
                orderedCats.Push(pCat)
                seen[pCat] := true
            }
        }
        for cat in grouped {
            if !seen.Has(cat)
                orderedCats.Push(cat)
        }

        for _, cat in orderedCats {
            items := grouped[cat]
            sampleNames := ""
            previewLines := "Folder: " cat " (" items.Length " item" (items.Length == 1 ? "" : "s") ")`r`n"
            for idx, it in items {
                if (idx <= 5)
                    sampleNames .= (idx > 1 ? ", " : "") it.title
                if (idx <= 8)
                    previewLines .= "  • " it.title (it.detail != "" ? "  —  " it.detail : "") "`r`n"
            }
            if (items.Length > 8)
                previewLines .= "  ...and " (items.Length - 8) " more"

            this._Filtered.Push({
                kind: "DIR",
                title: cat,
                category: items.Length " item" (items.Length == 1 ? "" : "s"),
                detail: sampleNames,
                preview: RTrim(previewLines, "`r`n"),
                folderName: cat
            })
        }
    }

    static _BuildInsideFolderList(allItems, folderName, effectiveMode) {
        this._BackBtn.Opt("-Disabled")
        this._BreadcrumbCtrl.Value := "Folders  ›  " folderName "  (Mode: " effectiveMode ")"

        this._Filtered.Push({
            kind: "BACK",
            title: "..  (Back to Folders)",
            category: "Navigation",
            detail: "Press Enter or Backspace to return to all folders",
            preview: "Return to root folder list."
        })

        for _, item in allItems {
            if (item.category == folderName)
                this._Filtered.Push(item)
        }
    }

    static _RenderList() {
        lv := this._ListCtrl
        lv.Opt("-Redraw")
        lv.Delete()
        for _, item in this._Filtered {
            badge := (item.kind == "DIR") ? "DIR" : ((item.kind == "BACK") ? "←" : item.kind)
            lv.Add(, badge, item.title, item.category, item.detail)
        }
        lv.Opt("+Redraw")

        itemCount := (this._CurrentFolder != "" && this._Filtered.Length > 0 && this._Filtered[1].kind == "BACK")
            ? (this._Filtered.Length - 1)
            : this._Filtered.Length
        unit := (this._CurrentFolder == "" && Trim(this._SearchCtrl.Value) == "") ? "folder" : "item"
        this._CountCtrl.Value := itemCount " " unit (itemCount == 1 ? "" : "s")

        if (this._Filtered.Length > 0) {
            ; When entering a folder, focus the first real item (row 2) if available
            startRow := (this._Filtered.Length >= 2 && this._Filtered[1].kind == "BACK") ? 2 : 1
            lv.Modify(startRow, "Select Focus Vis")
            this._UpdatePreview(startRow)
        } else if (this._Mode == "PAD") {
            this._PreviewCtrl.Value := "No saved Scratchpad history entries yet. Save a contact in Support Scratchpad (Ctrl+Shift+Space) to search them here."
        } else {
            this._PreviewCtrl.Value := "No matching commands, hotstrings, or history items."
        }
    }

    static _MatchesAll(haystack, tokens) {
        for _, tok in tokens {
            if (tok != "" && !InStr(haystack, tok))
                return false
        }
        return true
    }

    ; --- LIVE INLINE CALCULATOR ('= expr', supports +, -, *, /, ^, %, (), commas) ---

    static _PopulateCalculator(expr) {
        this._Filtered := []
        this._BackBtn.Opt("+Disabled")
        this._BreadcrumbCtrl.Value := "Calculator  •  Enter: Paste   |   Ctrl+Enter: Copy"

        if (expr == "") {
            this._RenderList()
            this._PreviewCtrl.Value := "Type a math expression after '=' — e.g.:`r`n  = 12500 * 3%`r`n  = 240 * 15% + 12`r`n  = (482.50 + 195.25) / 2"
            return
        }

        try {
            val := this.EvalMath(expr)
            plain := this._FormatCalcNumber(val)
            money := this._FormatCurrency(val)

            previewTxt := "Expression:  " expr "`r`nResult:      " plain "`r`nCurrency:    " money
            this._Filtered.Push({
                kind: "CALC",
                title: plain,
                category: "Calculator",
                detail: "= " expr "   (Enter: Paste | Ctrl+Enter: Copy)",
                preview: previewTxt,
                onEnter: this._MakeCalcPasteCallback(plain),
                onCopy: this._MakeCalcCopyCallback(plain)
            })
            this._Filtered.Push({
                kind: "CALC",
                title: money,
                category: "Currency",
                detail: "Formatted USD   (Enter: Paste | Ctrl+Enter: Copy)",
                preview: previewTxt,
                onEnter: this._MakeCalcPasteCallback(money),
                onCopy: this._MakeCalcCopyCallback(money)
            })
            this._RenderList()
        } catch as err {
            this._RenderList()
            this._PreviewCtrl.Value := "Calculating: " expr "`r`n(" err.Message ")"
        }
    }

    static _MakeCalcPasteCallback(valStr) {
        return (*) => HotstringEngine.PasteText(valStr)
    }

    static _MakeCalcCopyCallback(valStr) {
        return (*) => (
            A_Clipboard := valStr,
            Theme.ShowToast("Copied: " valStr, 1300, Theme.SUCCESS)
        )
    }

    static _FormatCalcNumber(val) {
        if (Abs(val - Round(val)) < 1e-9)
            return String(Round(val))
        s := Format("{:.6f}", val)
        s := RTrim(s, "0")
        return RTrim(s, ".")
    }

    static _FormatCurrency(val) {
        neg := (val < 0) ? "-" : ""
        absStr := Format("{:.2f}", Abs(val))
        parts := StrSplit(absStr, ".")
        intPart := RegExReplace(parts[1], "(\d)(?=(\d{3})+$)", "$1,")
        return neg "$" intPart "." parts[2]
    }

    static EvalMath(expr) {
        ; Strip commas & dollar signs so users can paste amounts like '$12,500 * 3%'
        clean := RegExReplace(expr, "[\s,$]+", "")
        if (clean == "")
            throw Error("Empty expression")
        pos := 1
        len := StrLen(clean)
        result := this._CalcAddSub(clean, &pos, len)
        if (pos <= len)
            throw Error("Unexpected character '" SubStr(clean, pos, 1) "'")
        return result
    }

    static _CalcAddSub(s, &pos, len) {
        val := this._CalcMulDiv(s, &pos, len)
        while (pos <= len) {
            ch := SubStr(s, pos, 1)
            if (ch == "+") {
                pos++
                val += this._CalcMulDiv(s, &pos, len)
            } else if (ch == "-") {
                pos++
                val -= this._CalcMulDiv(s, &pos, len)
            } else {
                break
            }
        }
        return val
    }

    static _CalcMulDiv(s, &pos, len) {
        val := this._CalcPower(s, &pos, len)
        while (pos <= len) {
            ch := SubStr(s, pos, 1)
            if (ch == "*" || ch == "x" || ch == "X") {
                pos++
                val *= this._CalcPower(s, &pos, len)
            } else if (ch == "/") {
                pos++
                rhs := this._CalcPower(s, &pos, len)
                if (rhs == 0)
                    throw Error("Division by zero")
                val /= rhs
            } else {
                break
            }
        }
        return val
    }

    static _CalcPower(s, &pos, len) {
        val := this._CalcUnary(s, &pos, len)
        if (pos <= len && SubStr(s, pos, 1) == "^") {
            pos++
            exp := this._CalcPower(s, &pos, len)
            val := val ** exp
        }
        return val
    }

    static _CalcUnary(s, &pos, len) {
        if (pos <= len) {
            ch := SubStr(s, pos, 1)
            if (ch == "+") {
                pos++
                return this._CalcUnary(s, &pos, len)
            }
            if (ch == "-") {
                pos++
                return -this._CalcUnary(s, &pos, len)
            }
        }
        return this._CalcPrimary(s, &pos, len)
    }

    static _CalcPrimary(s, &pos, len) {
        if (pos > len)
            throw Error("Incomplete expression")

        if (SubStr(s, pos, 1) == "(") {
            pos++
            val := this._CalcAddSub(s, &pos, len)
            if (pos > len || SubStr(s, pos, 1) != ")")
                throw Error("Missing closing ')'")
            pos++
        } else if RegExMatch(s, "A)(?:\d+\.?\d*|\.\d+)", &m, pos) {
            val := Float(m[0])
            pos += m.Len
        } else {
            throw Error("Expected number at '" SubStr(s, pos, 1) "'")
        }

        ; Trailing '%' converts value to percentage (e.g. 3% -> 0.03)
        while (pos <= len && SubStr(s, pos, 1) == "%") {
            pos++
            val /= 100.0
        }
        return val
    }

    ; --- 4. KEYBOARD NAVIGATION, PREVIEW & EXECUTION ---

    static _MoveSelection(delta) {
        if !IsObject(this._ListCtrl) || this._Filtered.Length == 0
            return
        cur := this._ListCtrl.GetNext(0, "Focused")
        if (cur == 0)
            cur := 1
        next := Max(1, Min(this._Filtered.Length, cur + delta))
        this._ListCtrl.Modify(0, "-Select -Focus")
        this._ListCtrl.Modify(next, "Select Focus Vis")
        this._UpdatePreview(next)
    }

    static _UpdatePreview(forcedRow := 0) {
        if !IsObject(this._ListCtrl) || !IsObject(this._PreviewCtrl)
            return
        row := forcedRow ? forcedRow : this._ListCtrl.GetNext(0, "Focused")
        if (row >= 1 && row <= this._Filtered.Length)
            this._PreviewCtrl.Value := this._Filtered[row].preview
    }

    static _ExecuteSelected(copyOnly := false) {
        if !IsObject(this._ListCtrl) || this._Filtered.Length == 0
            return
        row := this._ListCtrl.GetNext(0, "Focused")
        if (row < 1)
            row := 1
        if (row > this._Filtered.Length)
            return

        selected := this._Filtered[row]

        ; Folder navigation stays open inside the palette
        if (selected.kind == "DIR") {
            this._CurrentFolder := selected.folderName
            this._Populate("")
            this._SearchCtrl.Focus()
            return
        }
        if (selected.kind == "BACK") {
            this._GoBackToFolders()
            return
        }

        prevHwnd := this._PrevHwnd
        this.Close()

        ; Copy-only mode (Ctrl+Enter) copies resolved text (or pulls window to Center Spotlight)
        if copyOnly {
            if (selected.kind == "HS") {
                HotstringEngine.ExecuteEntry(selected.ref, true)
                return
            }
            if (selected.HasProp("onCopy") && IsObject(selected.onCopy)) {
                try selected.onCopy.Call()
                return
            }
            if (selected.kind == "CMD" && selected.ref.HasProp("copyValue") && selected.ref.copyValue != "") {
                A_Clipboard := selected.ref.copyValue
                Theme.ShowToast("Copied URL: " selected.ref.copyValue, 1400, Theme.SUCCESS)
                return
            }
            A_Clipboard := selected.title
            Theme.ShowToast("Copied: " selected.title, 1200)
            return
        }

        ; Restore focus to the window the user was in before opening the palette
        if (prevHwnd && WinExist("ahk_id " prevHwnd)) {
            try {
                WinActivate("ahk_id " prevHwnd)
                WinWaitActive("ahk_id " prevHwnd, , 0.5)
                Sleep(60)
            }
        }

        if (selected.kind == "HS") {
            HotstringEngine.ExecuteEntry(selected.ref)
        } else if (selected.kind == "CMD") {
            try selected.ref.action.Call()
        } else if (selected.HasProp("onEnter") && IsObject(selected.onEnter)) {
            try selected.onEnter.Call()
        }
    }
}

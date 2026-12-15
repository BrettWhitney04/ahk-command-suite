#Requires AutoHotkey v2.0

; ==============================================================================
; core/CommandPalette.ahk — Unified Ctrl+Alt+Space Launcher with Folders
;
; Sections:
;   1. State, Initialization & Registration APIs
;   2. Palette GUI Construction (Header + Profile Toggle Button, Search, List, Preview)
;   3. Folder Browser, Global Search, Live Calculator (=) & Documents Search (%)
;   4. Keyboard Navigation, Preview & Execution (Enter = Run/Open, Ctrl+Enter = Copy)
; ==============================================================================

class CommandPalette {
    ; --- 1. STATE, INITIALIZATION & REGISTRATION APIS ---
    static Commands        := []      ; Registered command objects
    static SearchProviders := []      ; Dynamic item providers (e.g. Scratchpad History)
    static ActiveProfile   := "home"
    static IsManualProfile := false
    static OnToggleProfile := 0       ; Callback invoked when clicking Profile Toggle button
    static DocumentsDir    := ""      ; Defaults to A_MyDocuments (auto-supports OneDrive redirection)
    static OnDocumentsDirChange := 0  ; Callback invoked when user changes/resets default folder
    static SearchAliases   := Map()   ; Lowercase alias -> directory path for %alias: quick switch
    static _AliasOrder     := []      ; Primary aliases listed in the %: folder picker GUI
    static UsagePath         := ""      ; Optional gitignored JSON file for command/hotstring frequency
    static UsageStats        := Map()   ; Usage key ("CMD|Name" / "HS|Trigger") -> execution count
    static MaxFrequent       := 12      ; Max entries displayed inside ★ Frequently Used folder
    static LocalSettingsPath := ""      ; Path to gitignored config/local.json for palette layout
    static OnOpenConfig      := 0       ; Callback invoked when clicking Configure button
    static FolderOrder       := []      ; Custom folder ordering
    static HiddenFolders     := Map()   ; folderPath -> 1
    static HiddenItems       := Map()   ; "KIND|Name" -> 1
    static PinnedItems       := []      ; Ordered list of "KIND|Name"
    static PinnedLookup      := Map()   ; "KIND|Name" -> 1
    static FolderOverrides   := Map()   ; "KIND|Name" -> target folder path
    static IsPinned          := false   ; Keep Command Palette open after executing items
    static SavedX            := ""      ; Remembered screen X after header drag
    static SavedY            := ""      ; Remembered screen Y after header drag

    static _Gui             := 0
    static _PrevHwnd        := 0
    static _Filtered        := []
    static _Mode            := "ALL"   ; ALL | CMD | HS | WIN | PAD
    static _ActiveTab       := "ALL"   ; STARRED | WORK | HOME | CLIP | WIN | NET | HS | ALL
    static _TabDefs         := []
    static _TabBtns         := []
    static _PinBtn          := 0
    static _HeaderTitleCtrl := 0
    static _CurrentFolder   := ""      ; Empty = root folder list; non-empty = inside folder
    static _SearchCtrl      := 0
    static _ListCtrl        := 0
    static _PreviewCtrl     := 0
    static _BreadcrumbCtrl  := 0
    static _BackBtn         := 0
    static _CountCtrl       := 0
    static _SessionBangs    := Map()
    static _DragHooked      := false
    static _DragPollFn      := 0

    static _DocCache       := []      ; Cached Documents index (refreshed once per Open or folder switch)
    static _DocCacheDir    := ""      ; Tracks which directory _DocCache currently holds
    static _DocCacheDirty  := true
    static _DocMaxFiles    := 2500
    static _DocMaxDepth    := 6
    static _DocDisplayCap  := 100
    static _DocSkipDirs    := Map(
        ".git", 1, "node_modules", 1, ".venv", 1, "venv", 1, "__pycache__", 1,
        ".vs", 1, ".vscode", 1, ".idea", 1, "bin", 1, "obj", 1, "dist", 1, "build", 1,
        "my music", 1, "my pictures", 1, "my videos", 1
    )

    static Init(activeProfile, isManual := false, documentsDir := "", searchDirs := "", usagePath := "") {
        this.ActiveProfile := activeProfile
        this.IsManualProfile := isManual
        this.DocumentsDir := (documentsDir != "") ? RTrim(Theme.ExpandEnvVars(String(documentsDir)), "\") : RTrim(A_MyDocuments, "\")
        this.UsagePath := (usagePath != "") ? Theme.ExpandEnvVars(String(usagePath)) : ""
        this._LoadUsageStats()
        this._DocCache := []
        this._DocCacheDir := ""
        this._DocCacheDirty := true
        this._BuildSearchAliases(searchDirs)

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
        Hotkey("!Enter", (*) => this._ExecuteSelected(false, true))
        Hotkey("^Space", (*) => this._PreviewSelectedFile())
        Hotkey("F3",     (*) => this._PreviewSelectedFile())
        Hotkey("Tab",    (*) => this._CycleMode())
        Hotkey("^1",     (*) => this._SelectTabByIndex(1))
        Hotkey("^2",     (*) => this._SelectTabByIndex(2))
        Hotkey("^3",     (*) => this._SelectTabByIndex(3))
        Hotkey("^4",     (*) => this._SelectTabByIndex(4))
        Hotkey("^5",     (*) => this._SelectTabByIndex(5))
        Hotkey("^6",     (*) => this._SelectTabByIndex(6))
        Hotkey("^7",     (*) => this._SelectTabByIndex(7))
        HotIf()

        this._EnsureDragHooks()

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
        this._ActiveTab := "ALL"
        this._CurrentFolder := ""
        this._DocCacheDirty := true
        this._SessionBangs := Map()

        g := Theme.CreateGui("+AlwaysOnTop -Caption +Border +ToolWindow", "AHK Command Palette")
        g.MarginX := 16
        g.MarginY := 14

        ; Header Row: Drag Handle Title + Pin Button + Profile Toggle + Configure Button
        g.SetFont("s11 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        modeSuffix := this.IsManualProfile ? " [MANUAL]" : ""
        this._HeaderTitleCtrl := g.Add("Text", "xm ym+3 w340 +0x100", "AHK COMMAND SUITE  •  " StrUpper(this.ActiveProfile) " PROFILE" modeSuffix)

        this._PinBtn := g.Add("Button", "x+8 ym w84 h28", this.IsPinned ? "Pinned " Chr(0x2713) : "Pin")
        this._PinBtn.OnEvent("Click", (*) => this._TogglePin())

        otherProf := (this.ActiveProfile == "work") ? "HOME" : "WORK"
        toggleBtn := g.Add("Button", "x+8 ym w136 h28", "Switch → " otherProf)
        toggleBtn.OnEvent("Click", (*) => this._HandleProfileToggle())

        cfgBtn := g.Add("Button", "x+8 ym w100 h28", "Configure")
        cfgBtn.OnEvent("Click", (*) => this._HandleOpenConfig())

        this._CountCtrl := g.Add("Text", "x+8 ym+5 w208 Right +0x100 c" Theme.TEXT_MUTED, "")

        ; Search Input ('%' Docs, '&' Recent Files, '$' Clipboard, '=' Calc/TZ/Dates/Secrets)
        g.SetFont("s13 c" Theme.TEXT, "Segoe UI")
        this._SearchCtrl := g.Add("Edit", "xm y+10 w900 h34 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", initialQuery)
        try SendMessage(0x1501, 1, StrPtr("Search or browse...  (> cmds | / hs | # wins | @ pad | % docs | & rec | $ clip | = calc)"), this._SearchCtrl.Hwnd)

        ; 1-Click Category Tabs Bar (Ctrl+1..Ctrl+7)
        profTab := (this.ActiveProfile == "work")
            ? {id: "WORK", label: "Work"}
            : {id: "HOME", label: "Home"}
        this._TabDefs := [
            {id: "STARRED", label: "★ Starred",    w: 126},
            {id: profTab.id, label: profTab.label, w: 118},
            {id: "CLIP",    label: "Clip && Text", w: 130},
            {id: "WIN",     label: "Windows",      w: 124},
            {id: "NET",     label: "Files && Net", w: 124},
            {id: "HS",      label: "Hotstrings",   w: 124},
            {id: "ALL",     label: "All",          w: 118}
        ]
        this._TabBtns := []
        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        for idx, td in this._TabDefs {
            posOpt := (idx == 1) ? ("xm y+8 w" td.w " h26") : ("x+6 yp w" td.w " h26")
            tb := g.Add("Button", posOpt, td.label)
            tb.OnEvent("Click", this._MakeTabClickHandler(td.id))
            this._TabBtns.Push(tb)
        }
        this._UpdateTabButtons()

        ; Breadcrumb / Folder Bar + Permanent Prefix Legend
        g.SetFont("s9 Bold c" Theme.TEXT_SOFT, "Segoe UI")
        this._BackBtn := g.Add("Button", "xm y+8 w84 h26 Disabled", "← Up")
        this._BackBtn.OnEvent("Click", (*) => this._GoBackToFolders())
        this._BreadcrumbCtrl := g.Add("Text", "x+10 yp+4 w320 c" Theme.TEXT_MUTED, "Folders  •  Mode: ALL  [Tab]")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "x+8 yp+1 w478 Right c" Theme.TEXT_MUTED, "> Cmd • / HS • # Win • @ Pad • % Docs • && Rec • $ Clip • = Calc")

        ; Results ListView
        g.SetFont("s10 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+8 w900 r14 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["Type", "Folder / Name", "Category / Count", "Details / Shortcut"])
        lv.ModifyCol(1, 64)
        lv.ModifyCol(2, 260)
        lv.ModifyCol(3, 185)
        lv.ModifyCol(4, 365)
        this._ListCtrl := lv

        ; Live Preview Pane
        g.SetFont("s10 c" Theme.TEXT_MUTED, "Consolas")
        this._PreviewCtrl := g.Add("Edit", "xm y+8 w900 h115 +ReadOnly +Multi +VScroll Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200")

        ; Footer Hints
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+8 w900", "Enter: Open / Run   •   Ctrl+Space / F3: Quick Preview   •   Ctrl+Enter: Copy   •   Ctrl+1-7: Tabs   •   Drag Header: Move")

        this._Gui := g

        ; Wire Events
        this._SearchCtrl.OnEvent("Change", (*) => this._Populate(this._SearchCtrl.Value))
        lv.OnEvent("DoubleClick", (*) => this._ExecuteSelected(false))
        lv.OnEvent("ItemFocus",   (*) => this._UpdatePreview())
        lv.OnEvent("Click",       (*) => this._UpdatePreview())
        g.OnEvent("Escape",       (*) => this._HandleEscape())
        g.OnEvent("Close",        (*) => this.Close())

        this._Populate(initialQuery)

        ; Show at remembered drag position (if valid on-screen) or centered on cursor monitor
        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        if !this._IsSavedPosValid(gw, gh, &px, &py) {
            Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
            px := mL + Max(10, ((mR - mL - gw) // 2))
            py := mT + Max(24, ((mB - mT - gh) // 3))
        }
        g.Show("x" px " y" py)
        this._SearchCtrl.Focus()
        if (initialQuery != "")
            SendMessage(0xB1, StrLen(initialQuery), StrLen(initialQuery), this._SearchCtrl.Hwnd)
    }

    static Close(*) {
        if (this._DragPollFn) {
            SetTimer(this._DragPollFn, 0)
            this._DragPollFn := 0
        }
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
        this._PinBtn := 0
        this._HeaderTitleCtrl := 0
        this._TabBtns := []
    }

    static _EnsureDragHooks() {
        if this._DragHooked
            return
        this._DragHooked := true
        OnMessage(0x0201, (wParam, lParam, msg, hwnd) => this._OnLButtonDown(hwnd))
        OnMessage(0x0203, (wParam, lParam, msg, hwnd) => this._OnLButtonDblClick(hwnd))
        OnMessage(0x00A3, (wParam, lParam, msg, hwnd) => this._OnLButtonDblClick(hwnd))
    }

    static _IsHeaderHwnd(hwnd) {
        if !IsObject(this._Gui) || !hwnd
            return false
        if (IsObject(this._HeaderTitleCtrl) && hwnd == this._HeaderTitleCtrl.Hwnd)
            return true
        if (IsObject(this._CountCtrl) && hwnd == this._CountCtrl.Hwnd)
            return true
        if (hwnd == this._Gui.Hwnd) {
            try {
                CoordMode("Mouse", "Screen")
                MouseGetPos(, &my)
                WinGetPos(, &wy, , , "ahk_id " this._Gui.Hwnd)
                return (my - wy <= 48)
            }
        }
        return false
    }

    static _OnLButtonDown(hwnd) {
        if !this._IsHeaderHwnd(hwnd)
            return
        PostMessage(0xA1, 2, 0, , "ahk_id " this._Gui.Hwnd)
        if (this._DragPollFn)
            SetTimer(this._DragPollFn, 0)
        this._DragPollFn := () => this._CaptureDragPosition()
        SetTimer(this._DragPollFn, 120)
    }

    static _CaptureDragPosition() {
        if GetKeyState("LButton", "P")
            return
        if (this._DragPollFn) {
            SetTimer(this._DragPollFn, 0)
            this._DragPollFn := 0
        }
        if !IsObject(this._Gui)
            return
        try {
            WinGetPos(&nx, &ny, , , "ahk_id " this._Gui.Hwnd)
            this.SavedX := nx
            this.SavedY := ny
            this.SaveLayoutConfig()
        }
    }

    static _OnLButtonDblClick(hwnd) {
        if !this._IsHeaderHwnd(hwnd)
            return
        this.SavedX := ""
        this.SavedY := ""
        this.SaveLayoutConfig()
        if IsObject(this._Gui) {
            this._Gui.GetPos(, , &gw, &gh)
            Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
            px := mL + Max(10, ((mR - mL - gw) // 2))
            py := mT + Max(24, ((mB - mT - gh) // 3))
            try WinMove(px, py, , , "ahk_id " this._Gui.Hwnd)
        }
        Theme.ShowToast("Control Panel centered", 1200, Theme.ACCENT)
    }

    static _IsSavedPosValid(gw, gh, &outX := 0, &outY := 0) {
        if (this.SavedX == "" || this.SavedY == "")
            return false
        try {
            sx := Integer(this.SavedX)
            sy := Integer(this.SavedY)
        } catch {
            return false
        }
        testX := sx + 60
        testY := sy + 24
        Loop MonitorGetCount() {
            MonitorGetWorkArea(A_Index, &mL, &mT, &mR, &mB)
            if (testX >= mL && testX <= mR && testY >= mT && testY <= mB) {
                outX := sx
                outY := sy
                return true
            }
        }
        return false
    }

    static _TogglePin() {
        this.IsPinned := !this.IsPinned
        if IsObject(this._PinBtn)
            this._PinBtn.Text := this.IsPinned ? ("Pinned " Chr(0x2713)) : "Pin"
        this.SaveLayoutConfig()
        Theme.ShowToast(
            this.IsPinned ? "Control Panel Pinned (stays open after running tools)" : "Control Panel Unpinned",
            1500,
            this.IsPinned ? Theme.SUCCESS : Theme.ACCENT
        )
    }

    static _MakeTabClickHandler(tabId) {
        return (*) => this._SelectTab(tabId)
    }

    static _SelectTabByIndex(idx) {
        if (idx >= 1 && idx <= this._TabDefs.Length)
            this._SelectTab(this._TabDefs[idx].id)
    }

    static _SelectTab(tabId) {
        this._ActiveTab := tabId
        this._CurrentFolder := ""
        this._UpdateTabButtons()
        if IsObject(this._SearchCtrl) {
            this._Populate(this._SearchCtrl.Value)
            this._SearchCtrl.Focus()
        }
    }

    static _UpdateTabButtons() {
        for idx, td in this._TabDefs {
            if (idx <= this._TabBtns.Length && IsObject(this._TabBtns[idx]))
                this._TabBtns[idx].Text := (this._ActiveTab == td.id ? "▸ " : "") td.label
        }
    }

    static _HandleProfileToggle() {
        this.Close()
        if IsObject(this.OnToggleProfile)
            this.OnToggleProfile.Call()
    }

    static _HandleOpenConfig() {
        this.Close()
        if IsObject(this.OnOpenConfig)
            this.OnOpenConfig.Call()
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
        if (this._CurrentFolder == "__FREQ__" || this._CurrentFolder == "__PINNED__") {
            this._CurrentFolder := ""
        } else {
            lastSep := InStr(this._CurrentFolder, " / ", , -1)
            newParent := lastSep ? SubStr(this._CurrentFolder, 1, lastSep - 1) : ""
            tabRoot := this._GetTabRootFolder(this._ActiveTab)
            this._CurrentFolder := (tabRoot != "" && newParent == tabRoot) ? "" : newParent
        }
        this._Populate(this._SearchCtrl.Value)
        this._SearchCtrl.Focus()
    }

    ; --- PALETTE LAYOUT CUSTOMIZATION (ORDER / HIDE / PIN / MOVE) ---

    static InitLayoutConfig(cfgMap := "", localSettingsPath := "") {
        this.LocalSettingsPath := localSettingsPath
        this.FolderOrder := []
        this.HiddenFolders := Map()
        this.HiddenItems := Map()
        this.PinnedItems := []
        this.PinnedLookup := Map()
        this.FolderOverrides := Map()
        this.IsPinned := false
        this.SavedX := ""
        this.SavedY := ""

        if !(cfgMap is Map)
            return

        if cfgMap.Has("pinned")
            this.IsPinned := !!cfgMap["pinned"]
        if cfgMap.Has("posX") && (cfgMap["posX"] != "") {
            try this.SavedX := Integer(cfgMap["posX"])
        }
        if cfgMap.Has("posY") && (cfgMap["posY"] != "") {
            try this.SavedY := Integer(cfgMap["posY"])
        }

        if (cfgMap.Has("folderOrder") && cfgMap["folderOrder"] is Array) {
            seenOrder := Map()
            for _, rawF in cfgMap["folderOrder"] {
                f := this._NormalizeSpecialOrFolder(rawF)
                if (f != "" && !seenOrder.Has(f)) {
                    this.FolderOrder.Push(f)
                    seenOrder[f] := 1
                }
            }
        }
        if (cfgMap.Has("hiddenFolders") && cfgMap["hiddenFolders"] is Array) {
            for _, rawHf in cfgMap["hiddenFolders"] {
                hf := this._NormalizeSpecialOrFolder(rawHf)
                if (hf != "")
                    this.HiddenFolders[hf] := 1
            }
        }
        if (cfgMap.Has("hiddenItems") && cfgMap["hiddenItems"] is Array) {
            for _, rawHi in cfgMap["hiddenItems"] {
                hi := Trim(String(rawHi))
                if (hi != "" && hi != "CMD|Command Palette: Configure Layout & Folders...")
                    this.HiddenItems[hi] := 1
            }
        }
        if (cfgMap.Has("pinnedItems") && cfgMap["pinnedItems"] is Array) {
            for _, rawPin in cfgMap["pinnedItems"] {
                pk := Trim(String(rawPin))
                if (pk != "" && !this.PinnedLookup.Has(pk)) {
                    this.PinnedItems.Push(pk)
                    this.PinnedLookup[pk] := 1
                }
            }
        }
        if (cfgMap.Has("folderOverrides") && cfgMap["folderOverrides"] is Map) {
            for k, v in cfgMap["folderOverrides"] {
                cleanK := Trim(String(k))
                cleanV := Trim(String(v))
                if (cleanK != "" && cleanV != "")
                    this.FolderOverrides[cleanK] := this._NormalizeFolderPath(cleanV)
            }
        }
    }

    static _NormalizeSpecialOrFolder(raw) {
        s := Trim(String(raw))
        if (s == "")
            return ""
        if (s == "★ Frequently Used" || s == "__FREQ__")
            return "★ Frequently Used"
        if (s == "Open Windows")
            return "Open Windows"
        return this._NormalizeFolderPath(s)
    }

    static ExportLayoutConfig() {
        orderArr := []
        for _, f in this.FolderOrder
            orderArr.Push(f)

        hfArr := []
        for f, _ in this.HiddenFolders
            hfArr.Push(f)

        hiArr := []
        for k, _ in this.HiddenItems
            hiArr.Push(k)

        pinArr := []
        for _, k in this.PinnedItems
            pinArr.Push(k)

        ovMap := Map()
        for k, v in this.FolderOverrides
            ovMap[k] := v

        return Map(
            "pinned",          this.IsPinned,
            "posX",            this.SavedX,
            "posY",            this.SavedY,
            "folderOrder",     orderArr,
            "hiddenFolders",   hfArr,
            "hiddenItems",     hiArr,
            "pinnedItems",     pinArr,
            "folderOverrides", ovMap
        )
    }

    static SaveLayoutConfig() {
        if (this.LocalSettingsPath == "")
            return false
        localCfg := Map()
        if FileExist(this.LocalSettingsPath) {
            try {
                loaded := Json.LoadFile(this.LocalSettingsPath)
                if (loaded is Map)
                    localCfg := loaded
            }
        }
        localCfg["palette"] := this.ExportLayoutConfig()
        try {
            SplitPath(this.LocalSettingsPath, , &dir)
            if (dir != "" && !DirExist(dir))
                DirCreate(dir)
            Json.SaveFile(this.LocalSettingsPath, localCfg, 2)
            try NotifyInternalFileWrite(this.LocalSettingsPath)
            return true
        } catch as err {
            Theme.ShowToast("Could not save palette config: " err.Message, 2200, Theme.DANGER)
        }
        return false
    }

    static ResetLayoutConfig(saveNow := true) {
        this.FolderOrder := []
        this.HiddenFolders := Map()
        this.HiddenItems := Map()
        this.PinnedItems := []
        this.PinnedLookup := Map()
        this.FolderOverrides := Map()
        this.IsPinned := false
        this.SavedX := ""
        this.SavedY := ""
        if saveNow
            this.SaveLayoutConfig()
    }

    static MakeItemKey(kind, name) {
        return StrUpper(Trim(String(kind))) "|" Trim(String(name))
    }

    static GetEffectiveCategory(kind, name, defaultCat, effectiveMode := "ALL") {
        key := this.MakeItemKey(kind, name)
        if this.FolderOverrides.Has(key)
            return this.FolderOverrides[key]
        normCat := this._NormalizeFolderPath(defaultCat)
        if (StrUpper(String(kind)) == "HS" && effectiveMode == "ALL" && normCat != "Hotstrings" && SubStr(normCat, 1, 13) != "Hotstrings / ")
            return "Hotstrings / " normCat
        return normCat
    }

    static IsFolderHidden(folderPath) {
        if (folderPath == "__FREQ__" || folderPath == "★ Frequently Used")
            return this.HiddenFolders.Has("★ Frequently Used")
        if (folderPath == "Open Windows")
            return this.HiddenFolders.Has("Open Windows")
        norm := this._NormalizeFolderPath(folderPath)
        if this.HiddenFolders.Has(norm)
            return true
        parts := StrSplit(norm, " / ")
        prefix := ""
        for idx, seg in parts {
            prefix .= (idx > 1 ? " / " : "") seg
            if this.HiddenFolders.Has(prefix)
                return true
        }
        return false
    }

    static IsItemHidden(kind, name, effectiveCat := "") {
        key := this.MakeItemKey(kind, name)
        if (key == "CMD|Command Palette: Configure Layout & Folders...")
            return false
        if this.HiddenItems.Has(key)
            return true
        if (effectiveCat != "" && this.IsFolderHidden(effectiveCat))
            return true
        return false
    }

    static IsItemPinned(kind, name) {
        return this.PinnedLookup.Has(this.MakeItemKey(kind, name))
    }

    static TogglePinItem(kind, name, saveNow := true) {
        key := this.MakeItemKey(kind, name)
        if this.PinnedLookup.Has(key) {
            this.PinnedLookup.Delete(key)
            idx := this.PinnedItems.Length
            while (idx >= 1) {
                if (this.PinnedItems[idx] == key)
                    this.PinnedItems.RemoveAt(idx)
                idx -= 1
            }
            if saveNow
                this.SaveLayoutConfig()
            return false
        }
        if this.HiddenItems.Has(key)
            this.HiddenItems.Delete(key)
        this.PinnedLookup[key] := 1
        this.PinnedItems.Push(key)
        if saveNow
            this.SaveLayoutConfig()
        return true
    }

    static ToggleHideItem(kind, name, saveNow := true) {
        key := this.MakeItemKey(kind, name)
        if (key == "CMD|Command Palette: Configure Layout & Folders...") {
            Theme.ShowToast("Cannot hide Configure Layout", 1600, Theme.WARNING)
            return false
        }
        if this.HiddenItems.Has(key) {
            this.HiddenItems.Delete(key)
            isNowHidden := false
        } else {
            this.HiddenItems[key] := 1
            if this.PinnedLookup.Has(key) {
                this.PinnedLookup.Delete(key)
                idx := this.PinnedItems.Length
                while (idx >= 1) {
                    if (this.PinnedItems[idx] == key)
                        this.PinnedItems.RemoveAt(idx)
                    idx -= 1
                }
            }
            isNowHidden := true
        }
        if saveNow
            this.SaveLayoutConfig()
        return isNowHidden
    }

    static ToggleHideFolder(folderPath, saveNow := true) {
        norm := this._NormalizeSpecialOrFolder(folderPath)
        if (norm == "")
            return false
        if this.HiddenFolders.Has(norm) {
            this.HiddenFolders.Delete(norm)
            isNowHidden := false
        } else {
            this.HiddenFolders[norm] := 1
            isNowHidden := true
        }
        if saveNow
            this.SaveLayoutConfig()
        return isNowHidden
    }

    static SetItemFolderOverride(kind, name, newFolder, saveNow := true) {
        key := this.MakeItemKey(kind, name)
        clean := Trim(String(newFolder))
        if (clean == "") {
            if this.FolderOverrides.Has(key)
                this.FolderOverrides.Delete(key)
        } else {
            this.FolderOverrides[key] := this._NormalizeFolderPath(clean)
        }
        if saveNow
            this.SaveLayoutConfig()
    }

    static GetDefaultPreferredOrder() {
        return [
            "Work & Support", "Home", "Network", "Windows & Layout", "Clipboard, Files & Text", "Hotstrings", "Suite & Settings",
            "Bookmarks", "Open Windows",
            "Work & Support / Ticket Timer", "Work & Support / Scratchpad & Queues",
            "Work & Support / Helpdesk & Macros", "Work & Support / Work Apps & Cleanup",
            "Windows & Layout / Workspaces", "Windows & Layout / FancyZones",
            "Windows & Layout / FancyZones / Zone Presets", "Windows & Layout / Window Controls",
            "Clipboard, Files & Text / Documents Search (%)", "Clipboard, Files & Text / Clipboard & OCR",
            "Clipboard, Files & Text / Text & Utilities",
            "Hotstrings / Greetings & Sign-Offs", "Hotstrings / Support Responses", "Hotstrings / Dynamic Notes & Internal",
            "Hotstrings / Date & Time",
            "Bookmarks / Pinned Folders",
            "Suite & Settings / Diagnostics", "Suite & Settings / Power & System", "Suite & Settings / Suite Tools", "Suite & Settings / Color Themes",
            "Greetings & Sign-Offs", "Support Responses", "Dynamic Notes & Internal",
            "Date & Time", "Scratchpad History"
        ]
    }

    static _GetParentFolderPath(folderPath) {
        sep := InStr(folderPath, " / ", , -1)
        return sep ? SubStr(folderPath, 1, sep - 1) : ""
    }

    static _SortFolderPathsByRule(paths) {
        ordered := []
        seen := Map()
        pathMap := Map()
        for _, p in paths
            pathMap[p] := 1

        for _, pCat in this.FolderOrder {
            if (pathMap.Has(pCat) && !seen.Has(pCat)) {
                ordered.Push(pCat)
                seen[pCat] := true
            }
        }
        for _, pCat in this.GetDefaultPreferredOrder() {
            if (pathMap.Has(pCat) && !seen.Has(pCat)) {
                ordered.Push(pCat)
                seen[pCat] := true
            }
        }

        remaining := []
        for p, _ in pathMap {
            if !seen.Has(p)
                remaining.Push(p)
        }
        nRem := remaining.Length
        i := 2
        while (i <= nRem) {
            cur := remaining[i]
            j := i - 1
            while (j >= 1 && StrCompare(remaining[j], cur, "Logical") > 0) {
                remaining[j + 1] := remaining[j]
                j -= 1
            }
            remaining[j + 1] := cur
            i += 1
        }
        for _, p in remaining
            ordered.Push(p)
        return ordered
    }

    static GetOrderedSiblingFolders(parentPath := "", includeHidden := false) {
        normParent := (parentPath == "") ? "" : this._NormalizeFolderPath(parentPath)
        prefix := (normParent == "") ? "" : (normParent " / ")
        prefixLen := StrLen(prefix)

        siblingSet := Map()
        addCatPrefixes := (catPath) => (
            (catPath != "" && (normParent == "" || SubStr(catPath, 1, prefixLen) == prefix))
                ? this._CollectChildFromFullPath(catPath, normParent, prefixLen, siblingSet)
                : ""
        )

        for _, cmd in this.Commands
            addCatPrefixes(this.GetEffectiveCategory("CMD", cmd.name, cmd.category, "ALL"))
        for _, hs in HotstringEngine.Entries
            addCatPrefixes(this.GetEffectiveCategory("HS", hs.trigger, hs.category, "ALL"))
        for _, fPath in this.FolderOverrides
            addCatPrefixes(this._NormalizeFolderPath(fPath))
        if (normParent == "")
            siblingSet["Open Windows"] := 1

        candidates := []
        for fPath, _ in siblingSet {
            if (!includeHidden && this.IsFolderHidden(fPath))
                continue
            candidates.Push(fPath)
        }
        return this._SortFolderPathsByRule(candidates)
    }

    static _CollectChildFromFullPath(fullPath, normParent, prefixLen, targetSet) {
        if (normParent != "" && fullPath == normParent)
            return
        rem := SubStr(fullPath, prefixLen + 1)
        slashPos := InStr(rem, " / ")
        childName := slashPos ? SubStr(rem, 1, slashPos - 1) : rem
        if (childName != "")
            targetSet[(normParent == "") ? childName : (normParent " / " childName)] := 1
    }

    static MoveFolderInOrder(folderPath, delta, saveNow := true) {
        norm := this._NormalizeSpecialOrFolder(folderPath)
        if (norm == "" || norm == "★ Frequently Used")
            return false
        parentPath := this._GetParentFolderPath(norm)
        siblings := this.GetOrderedSiblingFolders(parentPath, true)
        idx := 0
        for i, s in siblings {
            if (s == norm) {
                idx := i
                break
            }
        }
        if (idx == 0)
            return false
        targetIdx := idx + delta
        if (targetIdx < 1 || targetIdx > siblings.Length)
            return false

        tmp := siblings[idx]
        siblings[idx] := siblings[targetIdx]
        siblings[targetIdx] := tmp

        newOrder := []
        for _, existing in this.FolderOrder {
            if (this._GetParentFolderPath(existing) != parentPath)
                newOrder.Push(existing)
        }
        for _, s in siblings
            newOrder.Push(s)
        this.FolderOrder := newOrder

        if saveNow
            this.SaveLayoutConfig()
        return true
    }

    ; --- USAGE TRACKING (★ Frequently Used) & NESTED FOLDER HELPERS ---

    static _LoadUsageStats() {
        this.UsageStats := Map()
        if (this.UsagePath == "" || !FileExist(this.UsagePath))
            return
        try {
            loaded := Json.LoadFile(this.UsagePath)
            if (loaded is Map) {
                for k, v in loaded {
                    try {
                        cnt := Integer(v)
                        if (cnt > 0)
                            this.UsageStats[String(k)] := cnt
                    }
                }
            }
        }
    }

    static _SaveUsageStats() {
        if (this.UsagePath == "")
            return false
        try {
            SplitPath(this.UsagePath, , &dir)
            if (dir != "" && !DirExist(dir))
                DirCreate(dir)
            Json.SaveFile(this.UsagePath, this.UsageStats, 2)
            return true
        }
        return false
    }

    static _GetItemUsageKey(item) {
        if !(item is Object) || !item.HasProp("kind")
            return ""
        if (item.kind == "CMD" || item.kind == "HS")
            return item.kind "|" item.title
        return ""
    }

    static _GetUsageCount(item) {
        key := this._GetItemUsageKey(item)
        if (key == "")
            return 0
        if (UsageTracker.StatsPath != "")
            return UsageTracker.GetCount(item.kind, item.title)
        return this.UsageStats.Has(key) ? this.UsageStats[key] : 0
    }

    static RecordUsage(item) {
        key := this._GetItemUsageKey(item)
        if (key == "")
            return 0
        if (UsageTracker.StatsPath != "")
            return UsageTracker.Record(item.kind, item.title)
        cur := this.UsageStats.Has(key) ? this.UsageStats[key] : 0
        this.UsageStats[key] := cur + 1
        this._SaveUsageStats()
        return this.UsageStats[key]
    }

    static _RecordSessionBang(bangChar) {
        if (bangChar == "" || this._SessionBangs.Has(bangChar))
            return
        this._SessionBangs[bangChar] := true
        try UsageTracker.Record("BANG", bangChar)
    }

    static ClearUsageStats(showToast := true) {
        this.UsageStats := Map()
        this._SaveUsageStats()
        if (UsageTracker.StatsPath != "")
            UsageTracker.Clear(false)
        if IsObject(this._Gui) {
            if (this._CurrentFolder == "__FREQ__")
                this._CurrentFolder := ""
            this._Populate(this._SearchCtrl.Value)
        }
        if showToast
            Theme.ShowToast("Frequently Used stats reset", 1400, Theme.ACCENT)
    }

    static _NormalizeFolderPath(cat) {
        raw := Trim(String(cat))
        if (raw == "")
            return "General"
        parts := StrSplit(raw, "/")
        clean := []
        for _, p in parts {
            seg := Trim(p)
            if (seg != "")
                clean.Push(seg)
        }
        if (clean.Length == 0)
            return "General"
        joined := ""
        for idx, seg in clean
            joined .= (idx > 1 ? " / " : "") seg
        return joined
    }

    static _SortByUsageDesc(arr, prioritizePinned := false) {
        n := arr.Length
        if (n <= 1)
            return
        i := 2
        while (i <= n) {
            cur := arr[i]
            curPin := (prioritizePinned && cur.HasProp("isPinned") && cur.isPinned) ? 1 : 0
            curCnt := this._GetUsageCount(cur)
            j := i - 1
            while (j >= 1) {
                jPin := (prioritizePinned && arr[j].HasProp("isPinned") && arr[j].isPinned) ? 1 : 0
                jCnt := this._GetUsageCount(arr[j])
                if (jPin < curPin || (jPin == curPin && jCnt < curCnt)) {
                    arr[j + 1] := arr[j]
                    j -= 1
                } else {
                    break
                }
            }
            arr[j + 1] := cur
            i += 1
        }
    }

    static _CloneForFrequent(item, cnt) {
        clone := {
            kind: item.kind,
            title: item.title,
            category: item.category,
            detail: "[" cnt "x] " item.detail,
            preview: item.preview,
            searchText: item.searchText,
            isPinned: item.HasProp("isPinned") ? item.isPinned : false
        }
        if item.HasProp("ref")
            clone.ref := item.ref
        if item.HasProp("onEnter")
            clone.onEnter := item.onEnter
        if item.HasProp("onCopy")
            clone.onCopy := item.onCopy
        return clone
    }

    static _GetFrequentItems(allItems) {
        hits := []
        for _, item in allItems {
            cnt := this._GetUsageCount(item)
            if (cnt > 0)
                hits.Push(item)
        }
        this._SortByUsageDesc(hits)
        res := []
        for idx, item in hits {
            if (idx > this.MaxFrequent)
                break
            res.Push(this._CloneForFrequent(item, this._GetUsageCount(item)))
        }
        return res
    }

    static _GetPinnedItemsList(allItems) {
        if (this.PinnedItems.Length == 0)
            return []
        byKey := Map()
        for _, item in allItems {
            k := this._GetItemUsageKey(item)
            if (k != "")
                byKey[k] := item
        }
        res := []
        for _, pk in this.PinnedItems {
            if byKey.Has(pk)
                res.Push(byKey[pk])
        }
        return res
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

    static _CollectAllItems(effectiveMode, includeHidden := false) {
        all := []

        if (effectiveMode == "ALL" || effectiveMode == "CMD") {
            for _, cmd in this.Commands {
                effCat := this.GetEffectiveCategory("CMD", cmd.name, cmd.category, effectiveMode)
                if (!includeHidden && this.IsItemHidden("CMD", cmd.name, effCat))
                    continue
                isPin := this.IsItemPinned("CMD", cmd.name)
                det := (isPin ? "★ " : "") (cmd.shortcut != "" ? "[" cmd.shortcut "] " : "") cmd.description
                all.Push({
                    kind: "CMD",
                    title: cmd.name,
                    category: effCat,
                    detail: det,
                    preview: (isPin ? "[★ Pinned] " : "") cmd.name (cmd.shortcut != "" ? "   (" cmd.shortcut ")" : "") "`r`nFolder: " effCat (cmd.description != "" ? "`r`n`r`n" cmd.description : ""),
                    searchText: cmd.name " " effCat " " cmd.shortcut " " cmd.description,
                    isPinned: isPin,
                    ref: cmd
                })
            }
        }

        if (effectiveMode == "ALL" || effectiveMode == "HS") {
            for _, hs in HotstringEngine.Entries {
                hsCat := this.GetEffectiveCategory("HS", hs.trigger, hs.category, effectiveMode)
                if (!includeHidden && this.IsItemHidden("HS", hs.trigger, hsCat))
                    continue
                isPin := this.IsItemPinned("HS", hs.trigger)
                det := (isPin ? "★ " : "") hs.description
                all.Push({
                    kind: "HS",
                    title: hs.trigger,
                    category: hsCat,
                    detail: det,
                    preview: "[" hs.sourceLabel " Hotstring: " hs.trigger (isPin ? "  •  ★ Pinned" : "") "]`r`n" HotstringEngine.GetPreviewText(hs),
                    searchText: hs.trigger " " hsCat " " hs.description " " hs.text,
                    isPinned: isPin,
                    ref: hs
                })
            }
        }

        if (effectiveMode == "ALL" || effectiveMode == "WIN") {
            if (includeHidden || effectiveMode != "ALL" || !this.IsFolderHidden("Open Windows")) {
                for _, w in this._CollectOpenWindows()
                    all.Push(w)
            }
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
            this._RecordSessionBang("=")
            this._PopulateCalculator(Trim(SubStr(q, 2)))
            return
        }

        ; MODE D: Documents Folder Quick Search ('%handbook' or '%report form')
        if (SubStr(q, 1, 1) == "%") {
            this._RecordSessionBang("%")
            this._PopulateDocuments(Trim(SubStr(q, 2)))
            return
        }

        ; MODE E: RAM-Only Clipboard History Search ('$invoice')
        if (SubStr(q, 1, 1) == "$") {
            this._RecordSessionBang("$")
            this._PopulateClipboardHistory(Trim(SubStr(q, 2)))
            return
        }

        ; MODE F: Recent Downloads, Desktop & Screenshots ('&query')
        if (SubStr(q, 1, 1) == "&") {
            this._RecordSessionBang("&")
            this._PopulateRecentFiles(Trim(SubStr(q, 2)))
            return
        }

        effectiveMode := this._Mode
        if (SubStr(q, 1, 1) == ">") {
            this._RecordSessionBang(">")
            effectiveMode := "CMD"
            q := Trim(SubStr(q, 2))
        } else if (SubStr(q, 1, 1) == "/") {
            this._RecordSessionBang("/")
            effectiveMode := "HS"
            q := Trim(SubStr(q, 2))
        } else if (SubStr(q, 1, 1) == "#") {
            this._RecordSessionBang("#")
            effectiveMode := "WIN"
            q := Trim(SubStr(q, 2))
        } else if (SubStr(q, 1, 1) == "@") {
            this._RecordSessionBang("@")
            effectiveMode := "PAD"
            q := Trim(SubStr(q, 2))
        }

        allItems := this._CollectAllItems(effectiveMode)
        this._Filtered := []

        ; MODE A: Empty Search -> Active Category Tab / Folder Browser (or direct list in WIN / PAD mode)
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
            } else if (effectiveMode == "ALL" && this._ActiveTab == "STARRED") {
                this._BuildStarredTabView(allItems)
            } else if (effectiveMode == "ALL" && this._ActiveTab != "ALL") {
                tabItems := this._FilterItemsForTab(allItems, this._ActiveTab)
                tabRoot := this._GetTabRootFolder(this._ActiveTab)
                effPath := (this._CurrentFolder != "") ? this._CurrentFolder : tabRoot
                this._BuildFolderView(tabItems, effPath, effectiveMode, tabRoot)
            } else {
                this._BuildFolderView(allItems, this._CurrentFolder, effectiveMode)
            }
        } else {
            ; MODE B: Active Search -> Instant global search across all folders (usage boosts rank)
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
            this._SortByUsageDesc(exactMatches, true)
            this._SortByUsageDesc(otherMatches, true)
            for _, m in exactMatches
                this._Filtered.Push(m)
            for _, m in otherMatches
                this._Filtered.Push(m)
        }

        this._RenderList()
    }

    static _GetTabRootFolder(tabId) {
        switch tabId {
            case "WORK": return "Work & Support"
            case "HOME": return "Home"
            case "CLIP": return "Clipboard, Files & Text"
            case "HS":   return "Hotstrings"
            default:     return ""
        }
    }

    static _MatchesTab(item, tabId) {
        cat := this._NormalizeFolderPath(item.category)
        switch tabId {
            case "WORK":
                return (cat == "Work & Support" || SubStr(cat, 1, 17) == "Work & Support / ")
            case "HOME":
                return (cat == "Home" || SubStr(cat, 1, 7) == "Home / ")
            case "CLIP":
                return (cat == "Clipboard, Files & Text" || SubStr(cat, 1, 26) == "Clipboard, Files & Text / ")
            case "WIN":
                return (cat == "Windows & Layout" || SubStr(cat, 1, 19) == "Windows & Layout / " || cat == "Open Windows")
            case "NET":
                return (cat == "Network" || SubStr(cat, 1, 10) == "Network / "
                    || cat == "Bookmarks" || SubStr(cat, 1, 12) == "Bookmarks / "
                    || cat == "Clipboard, Files & Text / Documents Search (%)")
            case "HS":
                return (item.kind == "HS" || cat == "Hotstrings" || SubStr(cat, 1, 13) == "Hotstrings / ")
        }
        return true
    }

    static _FilterItemsForTab(allItems, tabId) {
        res := []
        for _, item in allItems {
            if this._MatchesTab(item, tabId)
                res.Push(item)
        }
        return res
    }

    static _BuildStarredTabView(allItems) {
        this._BackBtn.Opt("+Disabled")
        this._BreadcrumbCtrl.Value := "★ Starred  •  Pinned + Frequently Used  (Ctrl+1)"
        seen := Map()
        for _, pItem in this._GetPinnedItemsList(allItems) {
            k := this._GetItemUsageKey(pItem)
            if (k != "")
                seen[k] := true
            this._Filtered.Push(pItem)
        }
        for _, fItem in this._GetFrequentItems(allItems) {
            k := this._GetItemUsageKey(fItem)
            if (k != "" && seen.Has(k))
                continue
            if (k != "")
                seen[k] := true
            this._Filtered.Push(fItem)
        }
    }

    static _BuildFolderView(allItems, currentPath, effectiveMode, tabRoot := "") {
        if (currentPath == "__PINNED__") {
            this._BackBtn.Opt("-Disabled")
            this._BreadcrumbCtrl.Value := "Folders  ›  ★ Pinned  (Mode: " effectiveMode ")"
            this._Filtered.Push({
                kind: "BACK",
                title: "..  (Back to Folders)",
                category: "Navigation",
                detail: "Press Enter or Backspace to return to folders",
                preview: "Return to root folder list."
            })
            for _, item in this._GetPinnedItemsList(allItems)
                this._Filtered.Push(item)
            return
        }

        if (currentPath == "__FREQ__") {
            this._BackBtn.Opt("-Disabled")
            this._BreadcrumbCtrl.Value := "Folders  ›  ★ Frequently Used  (Mode: " effectiveMode ")"
            this._Filtered.Push({
                kind: "BACK",
                title: "..  (Back to Folders)",
                category: "Navigation",
                detail: "Press Enter or Backspace to return to folders",
                preview: "Return to root folder list."
            })
            for _, item in this._GetFrequentItems(allItems)
                this._Filtered.Push(item)
            return
        }

        if (currentPath == "") {
            this._BackBtn.Opt("+Disabled")
            this._BreadcrumbCtrl.Value := "Folders  •  Mode: " effectiveMode "  [Tab]"

            if (this._ActiveTab == "ALL") {
                pinned := this._GetPinnedItemsList(allItems)
                if (pinned.Length > 0) {
                    pinNames := ""
                    pinPrev := "Folder: ★ Pinned (" pinned.Length " item" (pinned.Length == 1 ? "" : "s") ")`r`n"
                    for idx, it in pinned {
                        if (idx <= 5)
                            pinNames .= (idx > 1 ? ", " : "") it.title
                        if (idx <= 8)
                            pinPrev .= "  • " it.title "`r`n"
                    }
                    this._Filtered.Push({
                        kind: "DIR",
                        title: "★ Pinned",
                        category: pinned.Length " item" (pinned.Length == 1 ? "" : "s"),
                        detail: pinNames,
                        preview: RTrim(pinPrev, "`r`n"),
                        folderName: "__PINNED__"
                    })
                }

                if !this.IsFolderHidden("★ Frequently Used") {
                    freq := this._GetFrequentItems(allItems)
                    if (freq.Length > 0) {
                        freqNames := ""
                        freqPrev := "Folder: ★ Frequently Used (" freq.Length " item" (freq.Length == 1 ? "" : "s") ")`r`n"
                        for idx, it in freq {
                            if (idx <= 5)
                                freqNames .= (idx > 1 ? ", " : "") it.title
                            if (idx <= 8)
                                freqPrev .= "  • " it.title "  (" this._GetUsageCount(it) "×)`r`n"
                        }
                        this._Filtered.Push({
                            kind: "DIR",
                            title: "★ Frequently Used",
                            category: freq.Length " item" (freq.Length == 1 ? "" : "s"),
                            detail: freqNames,
                            preview: RTrim(freqPrev, "`r`n"),
                            folderName: "__FREQ__"
                        })
                    }
                }
            }
        } else if (tabRoot != "" && currentPath == tabRoot) {
            this._BackBtn.Opt("+Disabled")
            this._BreadcrumbCtrl.Value := "Tab: " tabRoot "  •  Folders"
        } else {
            this._BackBtn.Opt("-Disabled")
            displayPath := StrReplace(currentPath, " / ", "  ›  ")
            this._BreadcrumbCtrl.Value := "Folders  ›  " displayPath "  (Mode: " effectiveMode ")"
            lastSep := InStr(currentPath, " / ", , -1)
            parentLabel := lastSep ? SubStr(currentPath, 1, lastSep - 1) : "Folders"
            this._Filtered.Push({
                kind: "BACK",
                title: "..  (Up to " parentLabel ")",
                category: "Navigation",
                detail: "Press Enter or Backspace to go up one folder",
                preview: "Return to " parentLabel "."
            })
        }

        prefix := (currentPath == "") ? "" : (currentPath " / ")
        prefixLen := StrLen(prefix)
        childGroups := Map()
        childNames := Map()
        directItems := []

        for _, item in allItems {
            normCat := this._NormalizeFolderPath(item.category)
            if (currentPath != "" && normCat == currentPath) {
                directItems.Push(item)
            } else if (currentPath == "" || SubStr(normCat, 1, prefixLen) == prefix) {
                rem := SubStr(normCat, prefixLen + 1)
                slashPos := InStr(rem, " / ")
                childName := slashPos ? SubStr(rem, 1, slashPos - 1) : rem
                childFull := (currentPath == "") ? childName : (currentPath " / " childName)
                if !childGroups.Has(childFull) {
                    childGroups[childFull] := []
                    childNames[childFull] := childName
                }
                childGroups[childFull].Push(item)
            }
        }

        orderedFolders := []
        seen := Map()
        for _, pCat in this.FolderOrder {
            if (childGroups.Has(pCat) && !seen.Has(pCat)) {
                orderedFolders.Push(pCat)
                seen[pCat] := true
            }
        }
        for _, pCat in this.GetDefaultPreferredOrder() {
            if (childGroups.Has(pCat) && !seen.Has(pCat)) {
                orderedFolders.Push(pCat)
                seen[pCat] := true
            }
        }
        remaining := []
        for fPath in childGroups {
            if !seen.Has(fPath)
                remaining.Push(fPath)
        }
        ; Sort remaining folders alphabetically by display name
        nRem := remaining.Length
        i := 2
        while (i <= nRem) {
            cur := remaining[i]
            j := i - 1
            while (j >= 1 && StrCompare(childNames[remaining[j]], childNames[cur], "Logical") > 0) {
                remaining[j + 1] := remaining[j]
                j -= 1
            }
            remaining[j + 1] := cur
            i += 1
        }
        for _, fPath in remaining
            orderedFolders.Push(fPath)

        for _, fPath in orderedFolders {
            cName := childNames[fPath]
            items := childGroups[fPath]
            ; Discover direct sub-folder names to preview alongside items
            subSet := Map()
            sampleNames := ""
            previewLines := "Folder: " fPath " (" items.Length " item" (items.Length == 1 ? "" : "s") ")`r`n"
            fPrefix := fPath " / "
            fPrefixLen := StrLen(fPrefix)
            for _, it in items {
                nCat := this._NormalizeFolderPath(it.category)
                if (SubStr(nCat, 1, fPrefixLen) == fPrefix) {
                    sRem := SubStr(nCat, fPrefixLen + 1)
                    sPos := InStr(sRem, " / ")
                    sName := sPos ? SubStr(sRem, 1, sPos - 1) : sRem
                    if !subSet.Has(sName)
                        subSet[sName] := 0
                    subSet[sName] += 1
                }
            }
            if (subSet.Count > 0) {
                subIdx := 0
                for sName, sCnt in subSet {
                    subIdx += 1
                    if (subIdx <= 5)
                        sampleNames .= (sampleNames != "" ? ", " : "") "[Folder] " sName
                    if (subIdx <= 6)
                        previewLines .= "  ▸ [Folder] " sName " (" sCnt ")`r`n"
                }
            }
            for idx, it in items {
                if (idx <= 5 && subSet.Count == 0)
                    sampleNames .= (idx > 1 ? ", " : "") it.title
                if (idx <= 8)
                    previewLines .= "  • " it.title (it.detail != "" ? "  —  " it.detail : "") "`r`n"
            }
            if (items.Length > 8)
                previewLines .= "  ...and " (items.Length - 8) " more"

            this._Filtered.Push({
                kind: "DIR",
                title: cName,
                category: items.Length " item" (items.Length == 1 ? "" : "s"),
                detail: sampleNames,
                preview: RTrim(previewLines, "`r`n"),
                folderName: fPath
            })
        }

        for _, item in directItems
            this._Filtered.Push(item)
    }

    static _RenderList() {
        lv := this._ListCtrl
        lv.Opt("-Redraw")
        lv.Delete()
        for _, item in this._Filtered {
            if (item.kind == "DIR")
                badge := "DIR"
            else if (item.kind == "BACK")
                badge := "←"
            else if (item.kind == "DOC_JUMP")
                badge := "DIR→"
            else if (item.kind == "FILE_ACT")
                badge := "SET"
            else
                badge := item.kind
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
        } else if (this._ActiveTab == "STARRED") {
            this._PreviewCtrl.Value := "No pinned or frequently used items yet. Pin tools inside Configure or run commands to populate Starred."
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

    ; --- LIVE INLINE CALCULATOR ('= expr'), BUSINESS-DAY LOOKUP & TIMEZONE CONVERTER ---

    static _PopulateCalculator(expr) {
        this._Filtered := []
        if IsObject(this._BackBtn)
            this._BackBtn.Opt("+Disabled")
        if IsObject(this._BreadcrumbCtrl)
            this._BreadcrumbCtrl.Value := "Calculator / Dates / Timezones  •  Enter: Paste  |  Ctrl+Enter: Copy"

        if (expr == "") {
            if IsObject(this._ListCtrl)
                this._RenderList()
            if IsObject(this._PreviewCtrl)
                this._PreviewCtrl.Value := "Type math, date offset, timezone, unit conversion, or secret after '=' — e.g.:`r`n  Math:       = 1450 * 2.9% + 0.30   |   = (482.50 + 195.25) / 2`r`n  Units:      = 72f to c   |   = 5 mi to km   |   = 2.5 gb to mb   |   = 180 lb to kg`r`n  Timezones:  = 2pm est   |   = 10:30am pst   |   = now utc`r`n  Dates/SLA:  = +10bd   |   = +3bd   |   = +2w`r`n  Secrets:    = pass 20   |   = phrase 4   |   = uuid   |   = pin 6"
            return
        }

        if this._TryPopulateDateOffset(expr)
            return
        if this._TryPopulateTimezone(expr)
            return
        if this._TryPopulateUnitConvert(expr)
            return
        if this._TryPopulateSecretGen(expr)
            return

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
            if IsObject(this._ListCtrl)
                this._RenderList()
        } catch as err {
            if IsObject(this._ListCtrl)
                this._RenderList()
            if IsObject(this._PreviewCtrl)
                this._PreviewCtrl.Value := "Calculating: " expr "`r`n(" err.Message ")"
        }
    }

    static _TryPopulateDateOffset(expr) {
        if !RegExMatch(Trim(expr), "i)^([+-]?\d+)\s*(bd|bus|d|day|days|w|wk|wks|week|weeks)$", &m)
            return false

        offset := Integer(m[1])
        unitLower := StrLower(m[2])
        if (unitLower == "bd" || unitLower == "bus") {
            targetTs := HotstringEngine._AddBusinessDays(A_Now, offset)
            unitDesc := "business day" (Abs(offset) == 1 ? "" : "s")
        } else if (SubStr(unitLower, 1, 1) == "w") {
            targetTs := DateAdd(A_Now, offset * 7, "Days")
            unitDesc := "week" (Abs(offset) == 1 ? "" : "s")
        } else {
            targetTs := DateAdd(A_Now, offset, "Days")
            unitDesc := "calendar day" (Abs(offset) == 1 ? "" : "s")
        }

        usDate   := FormatTime(targetTs, "MM/dd/yyyy")
        isoDate  := FormatTime(targetTs, "yyyy-MM-dd")
        longDate := FormatTime(targetTs, "dddd, MMM d, yyyy")
        signTxt  := (offset >= 0 ? "+" : "") offset " " unitDesc
        prevTxt  := "Date Lookup (" signTxt " from today)`r`nUS:    " usDate "`r`nISO:   " isoDate "`r`nFull:  " longDate

        for _, row in [
            {val: usDate,   cat: "Date (US)",   det: signTxt "  (Enter: Paste | Ctrl+Enter: Copy)"},
            {val: isoDate,  cat: "Date (ISO)",  det: signTxt "  (Enter: Paste | Ctrl+Enter: Copy)"},
            {val: longDate, cat: "Date (Full)", det: signTxt "  (Enter: Paste | Ctrl+Enter: Copy)"}
        ] {
            this._Filtered.Push({
                kind: "CALC",
                title: row.val,
                category: row.cat,
                detail: row.det,
                preview: prevTxt,
                onEnter: this._MakeCalcPasteCallback(row.val),
                onCopy: this._MakeCalcCopyCallback(row.val)
            })
        }

        if IsObject(this._ListCtrl)
            this._RenderList()
        return true
    }

    static _GetLocalTzInfo(&localOffsetMin, &isUsDst, &localAbbr) {
        tzi := Buffer(172, 0)
        tzState := DllCall("kernel32\GetTimeZoneInformation", "ptr", tzi.Ptr, "uint")
        bias := NumGet(tzi, 0, "Int")
        stdBias := NumGet(tzi, 84, "Int")
        dayBias := NumGet(tzi, 168, "Int")
        activeBias := bias + (tzState == 2 ? dayBias : stdBias)
        localOffsetMin := -activeBias
        isUsDst := (tzState == 2)

        switch localOffsetMin {
            case -240: localAbbr := "EDT"
            case -300: localAbbr := isUsDst ? "CDT" : "EST"
            case -360: localAbbr := isUsDst ? "MDT" : "CST"
            case -420: localAbbr := isUsDst ? "PDT" : "MST"
            case -480: localAbbr := "PST"
            case 0:    localAbbr := "UTC"
            default:
                hrs := localOffsetMin / 60
                localAbbr := "UTC" (hrs >= 0 ? "+" : "") (Abs(hrs - Round(hrs)) < 1e-6 ? Round(hrs) : Format("{:.1f}", hrs))
        }
    }

    static _FormatMinutesAs12h(totalMin, tzLabel := "", showDayDelta := true) {
        dayDelta := Integer(Floor(totalMin / 1440.0))
        normMin := Mod(totalMin, 1440)
        if (normMin < 0)
            normMin += 1440
        hr24 := normMin // 60
        minPart := Mod(normMin, 60)
        ampm := (hr24 >= 12) ? "PM" : "AM"
        hr12 := Mod(hr24, 12)
        if (hr12 == 0)
            hr12 := 12
        dayNote := (showDayDelta && dayDelta != 0) ? (" (" (dayDelta > 0 ? "+" : "") dayDelta "d)") : ""
        return Format("{}:{:02} {}", hr12, minPart, ampm) (tzLabel != "" ? " " tzLabel : "") dayNote
    }

    static _TryPopulateTimezone(expr) {
        clean := Trim(expr)
        isNow := false
        if RegExMatch(clean, "i)^now\s+(et|est|edt|ct|cst|cdt|mt|mst|mdt|pt|pst|pdt|utc|gmt)$", &nm) {
            isNow := true
            tzKey := StrLower(nm[1])
        } else if RegExMatch(clean, "i)^(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\s*(et|est|edt|ct|cst|cdt|mt|mst|mdt|pt|pst|pdt|utc|gmt)$", &tm) {
            hr := Integer(tm[1])
            mn := (tm[2] != "") ? Integer(tm[2]) : 0
            ampm := StrLower(tm[3])
            if (mn > 59)
                return false
            if (ampm != "") {
                if (hr < 1 || hr > 12)
                    return false
                if (ampm == "pm" && hr != 12)
                    hr += 12
                else if (ampm == "am" && hr == 12)
                    hr := 0
            } else if (hr > 23) {
                return false
            }
            tzKey := StrLower(tm[4])
        } else {
            return false
        }

        this._GetLocalTzInfo(&localOff, &isUsDst, &localAbbr)

        useDst := isUsDst
        if (SubStr(tzKey, 2) == "st")
            useDst := false
        else if (SubStr(tzKey, 2) == "dt")
            useDst := true

        switch tzKey {
            case "est": srcOff := -300, srcAbbr := "EST"
            case "edt": srcOff := -240, srcAbbr := "EDT"
            case "et":  srcOff := useDst ? -240 : -300, srcAbbr := useDst ? "EDT" : "EST"
            case "cst": srcOff := -360, srcAbbr := "CST"
            case "cdt": srcOff := -300, srcAbbr := "CDT"
            case "ct":  srcOff := useDst ? -300 : -360, srcAbbr := useDst ? "CDT" : "CST"
            case "mst": srcOff := -420, srcAbbr := "MST"
            case "mdt": srcOff := -360, srcAbbr := "MDT"
            case "mt":  srcOff := useDst ? -360 : -420, srcAbbr := useDst ? "MDT" : "MST"
            case "pst": srcOff := -480, srcAbbr := "PST"
            case "pdt": srcOff := -420, srcAbbr := "PDT"
            case "pt":  srcOff := useDst ? -420 : -480, srcAbbr := useDst ? "PDT" : "PST"
            default:    srcOff := 0,    srcAbbr := StrUpper(tzKey)
        }

        if isNow {
            utcNow := A_NowUTC
            utcMin := Integer(FormatTime(utcNow, "H")) * 60 + Integer(FormatTime(utcNow, "m"))
        } else {
            srcMin := hr * 60 + mn
            utcMin := srcMin - srcOff
        }

        etOff := useDst ? -240 : -300
        ctOff := useDst ? -300 : -360
        mtOff := useDst ? -360 : -420
        ptOff := useDst ? -420 : -480

        srcStr   := this._FormatMinutesAs12h(utcMin + srcOff, srcAbbr, false)
        localStr := this._FormatMinutesAs12h(utcMin + localOff, localAbbr, !isNow)
        utcStr   := this._FormatMinutesAs12h(utcMin, "UTC", !isNow)
        etStr    := this._FormatMinutesAs12h(utcMin + etOff, "ET", false)
        ctStr    := this._FormatMinutesAs12h(utcMin + ctOff, "CT", false)
        mtStr    := this._FormatMinutesAs12h(utcMin + mtOff, "MT", false)
        ptStr    := this._FormatMinutesAs12h(utcMin + ptOff, "PT", false)
        allUsStr := etStr " | " ctStr " | " mtStr " | " ptStr

        prevTxt := (isNow ? "Current Time in " srcAbbr : "Time Conversion (" srcStr ")")
            . "`r`nLocal (" localAbbr "): " localStr
            . "`r`nUS Zones:      " allUsStr
            . "`r`nUTC:           " utcStr

        rows := isNow
            ? [
                {val: srcStr,   cat: "Time (" srcAbbr ")",   det: "Current time in " srcAbbr "  (Enter: Paste | Ctrl+Enter: Copy)"},
                {val: localStr, cat: "Local (" localAbbr ")", det: "Your local time  (Enter: Paste | Ctrl+Enter: Copy)"},
                {val: allUsStr, cat: "All US Zones",          det: "4-zone summary  (Enter: Paste | Ctrl+Enter: Copy)"},
                {val: utcStr,   cat: "UTC",                   det: "Coordinated Universal Time"}
            ]
            : [
                {val: localStr, cat: "Local (" localAbbr ")", det: "Converted from " srcStr "  (Enter: Paste | Ctrl+Enter: Copy)"},
                {val: allUsStr, cat: "All US Zones",          det: "4-zone summary  (Enter: Paste | Ctrl+Enter: Copy)"},
                {val: utcStr,   cat: "UTC",                   det: "Converted from " srcStr}
            ]

        for _, r in rows {
            this._Filtered.Push({
                kind: "CALC",
                title: r.val,
                category: r.cat,
                detail: r.det,
                preview: prevTxt,
                onEnter: this._MakeCalcPasteCallback(r.val),
                onCopy: this._MakeCalcCopyCallback(r.val)
            })
        }

        if IsObject(this._ListCtrl)
            this._RenderList()
        return true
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
            expVal := this._CalcPower(s, &pos, len)
            val := val ** expVal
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

    ; --- DOCUMENTS FOLDER QUICK SEARCH ('%filename', '%alias:', '%C:\path\', '%:' picker) ---

    static _BuildSearchAliases(searchDirs := "") {
        docsPath := RTrim(A_MyDocuments, "\")
        dlPath   := RTrim(EnvGet("USERPROFILE") "\Downloads", "\")
        dtPath   := RTrim(A_Desktop, "\")
        homePath := RTrim(EnvGet("USERPROFILE"), "\")

        this.SearchAliases := Map(
            "docs",      docsPath,
            "dl",        dlPath,
            "downloads", dlPath,
            "dt",        dtPath,
            "desktop",   dtPath,
            "home",      homePath
        )
        this._AliasOrder := ["docs", "dl", "dt", "home"]

        if (searchDirs is Map) {
            for alias, rawPath in searchDirs {
                key := StrLower(Trim(String(alias)))
                expanded := RTrim(Theme.ExpandEnvVars(Trim(String(rawPath))), "\")
                if (key == "" || expanded == "")
                    continue
                this.SearchAliases[key] := expanded
                if !this._ArrayHas(this._AliasOrder, key)
                    this._AliasOrder.Push(key)
            }
        }
    }

    static _ArrayHas(arr, val) {
        for _, v in arr {
            if (v == val)
                return true
        }
        return false
    }

    static SetDocumentsDir(newDir, persist := true, showToast := true) {
        cleaned := RTrim(Theme.ExpandEnvVars(Trim(String(newDir))), "\")
        this.DocumentsDir := (cleaned != "") ? cleaned : RTrim(A_MyDocuments, "\")
        this._DocCache := []
        this._DocCacheDir := ""
        this._DocCacheDirty := true

        if (persist && IsObject(this.OnDocumentsDirChange))
            try this.OnDocumentsDirChange.Call(cleaned)

        if showToast
            Theme.ShowToast("% Search folder: " this.DocumentsDir, 1800, Theme.SUCCESS)
    }

    static ChooseDocumentsDir(reopenPalette := false) {
        startDir := DirExist(this.DocumentsDir) ? this.DocumentsDir : A_MyDocuments
        chosen := DirSelect("*" startDir, 3, "Choose Default Folder for % File Search")
        if (chosen == "")
            return
        this.SetDocumentsDir(chosen, true, true)
        if reopenPalette
            this.Open("%")
    }

    static ResetDocumentsDir(reopenPalette := false) {
        this.SetDocumentsDir("", true, true)
        if reopenPalette
            this.Open("%")
    }

    static _EnsureDocumentsCache(targetDir := "") {
        rootDir := (targetDir != "")
            ? RTrim(targetDir, "\")
            : ((this.DocumentsDir != "") ? this.DocumentsDir : RTrim(A_MyDocuments, "\"))
        if (StrLen(targetDir) == 3 && SubStr(targetDir, 2, 2) == ":\")
            rootDir := targetDir

        if (!this._DocCacheDirty && this._DocCache.Length > 0 && this._DocCacheDir == rootDir)
            return

        this._DocCache := []
        this._DocCacheDir := rootDir
        this._DocCacheDirty := false

        if !DirExist(rootDir)
            return

        this._ScanDocumentsDir(rootDir, RTrim(rootDir, "\"), 0)
        if (this._DocCache.Length > 1)
            this._SortDocsByModifiedDesc(this._DocCache, 1, this._DocCache.Length)
    }

    static _ScanDocumentsDir(dirPath, rootDir, depth) {
        if (depth > this._DocMaxDepth || this._DocCache.Length >= this._DocMaxFiles)
            return

        cleanDir := RTrim(dirPath, "\")
        rootPrefixLen := StrLen(rootDir) + 2
        Loop Files, cleanDir "\*", "FD" {
            if (this._DocCache.Length >= this._DocMaxFiles)
                break
            ; Skip hidden/system files & folders (Windows puts 'My Music/Pictures/Videos' junctions in Documents)
            if (InStr(A_LoopFileAttrib, "H") || InStr(A_LoopFileAttrib, "S"))
                continue

            name := A_LoopFileName
            lowerName := StrLower(name)

            if (InStr(A_LoopFileAttrib, "D") > 0) {
                if (this._DocSkipDirs.Has(lowerName) || SubStr(name, 1, 1) == ".")
                    continue
                this._ScanDocumentsDir(A_LoopFileFullPath, rootDir, depth + 1)
            } else {
                if (lowerName == "desktop.ini" || lowerName == "thumbs.db" || SubStr(name, 1, 2) == "~$")
                    continue

                relPath := SubStr(A_LoopFileFullPath, rootPrefixLen)
                lastSlash := InStr(relPath, "\", , -1)
                folder := lastSlash ? SubStr(relPath, 1, lastSlash - 1) : this._FolderLeafName(rootDir)

                bytes := A_LoopFileSize
                if (bytes < 1024)
                    sizeText := bytes " B"
                else if (bytes < 1048576)
                    sizeText := Format("{:.1f} KB", bytes / 1024)
                else
                    sizeText := Format("{:.1f} MB", bytes / 1048576)

                modRaw := A_LoopFileTimeModified
                modDisplay := FormatTime(modRaw, "yyyy-MM-dd HH:mm")

                this._DocCache.Push({
                    name: name,
                    lowerName: lowerName,
                    relPath: relPath,
                    lowerRelPath: StrLower(relPath),
                    folder: folder,
                    fullPath: A_LoopFileFullPath,
                    sizeText: sizeText,
                    modified: modRaw,
                    modDisplay: modDisplay
                })
            }
        }
    }

    static _SortDocsByModifiedDesc(arr, left, right) {
        if (left >= right)
            return
        pivot := arr[(left + right) // 2].modified
        i := left
        j := right
        while (i <= j) {
            while (StrCompare(arr[i].modified, pivot) > 0)
                i++
            while (StrCompare(arr[j].modified, pivot) < 0)
                j--
            if (i <= j) {
                tmp := arr[i]
                arr[i] := arr[j]
                arr[j] := tmp
                i++
                j--
            }
        }
        if (left < j)
            this._SortDocsByModifiedDesc(arr, left, j)
        if (i < right)
            this._SortDocsByModifiedDesc(arr, i, right)
    }

    static _FolderLeafName(dirPath) {
        clean := RTrim(dirPath, "\")
        if !InStr(clean, "\")
            return clean
        return SubStr(clean, InStr(clean, "\", , -1) + 1)
    }

    static _SplitDirectPathAndQuery(rawPathStr, &foundDir, &remQuery) {
        s := Trim(rawPathStr)
        foundDir := ""
        remQuery := ""

        whole := (StrLen(s) > 3) ? RTrim(s, "\") : s
        if DirExist(whole) {
            foundDir := whole
            return
        }

        pos := InStr(s, " ", , -1)
        while (pos > 3) {
            candRaw := SubStr(s, 1, pos - 1)
            cand := (StrLen(candRaw) > 3) ? RTrim(candRaw, "\") : candRaw
            if DirExist(cand) {
                foundDir := cand
                remQuery := Trim(SubStr(s, pos + 1))
                return
            }
            pos := InStr(candRaw, " ", , -1)
        }
    }

    static _ResolveDocumentTarget(rawQuery, &targetDir, &filterQuery, &targetLabel, &errMsg) {
        targetDir := (this.DocumentsDir != "") ? this.DocumentsDir : RTrim(A_MyDocuments, "\")
        filterQuery := Trim(rawQuery)
        targetLabel := this._FolderLeafName(targetDir)
        errMsg := ""

        if RegExMatch(filterQuery, "i)^([A-Z]:\\.*)$", &dm) {
            this._SplitDirectPathAndQuery(dm[1], &foundDir, &remQuery)
            if (foundDir != "") {
                targetDir := foundDir
                filterQuery := remQuery
                targetLabel := this._FolderLeafName(foundDir)
                return true
            }
            errMsg := "Folder not found:`r`n" dm[1] "`r`n`r`nTip: Separate folder and filename query with a space (e.g. %C:\Temp\ report), or type '%:' to switch folders."
            return false
        }

        if RegExMatch(filterQuery, "i)^([A-Za-z0-9_-]+):(.*)$", &am) {
            aliasKey := StrLower(am[1])
            if this.SearchAliases.Has(aliasKey) {
                targetDir := this.SearchAliases[aliasKey]
                filterQuery := Trim(am[2])
                targetLabel := "%" aliasKey ": (" this._FolderLeafName(targetDir) ")"
                return true
            }
            aliasList := ""
            for idx, a in this._AliasOrder
                aliasList .= (idx > 1 ? ", " : "") "%" a ":"
            errMsg := "Unknown folder alias '%" am[1] ":'`r`n`r`nAvailable aliases: " aliasList "`r`nOr type '%:' to pick/switch folders."
            return false
        }

        return true
    }

    static _PopulateDocumentPicker() {
        this._Filtered := []
        if IsObject(this._BackBtn)
            this._BackBtn.Opt("+Disabled")
        if IsObject(this._BreadcrumbCtrl)
            this._BreadcrumbCtrl.Value := "Switch % Search Folder  •  Enter: Select"

        this._Filtered.Push({
            kind: "FILE_ACT",
            title: "Choose Default Search Folder…",
            category: "Default Folder",
            detail: "Current: " this.DocumentsDir,
            preview: "Open Windows folder picker and save your default '%' search directory to config\local.json.`r`n`r`nCurrent default:`r`n  " this.DocumentsDir,
            onEnter: (*) => this.ChooseDocumentsDir(true)
        })
        this._Filtered.Push({
            kind: "FILE_ACT",
            title: "Reset Default to Documents",
            category: "Default Folder",
            detail: "Auto-detect (" A_MyDocuments ")",
            preview: "Reset default '%' search directory back to Windows Documents (auto-supports OneDrive redirection):`r`n  " A_MyDocuments,
            onEnter: (*) => this.ResetDocumentsDir(true)
        })

        for _, alias in this._AliasOrder {
            if !this.SearchAliases.Has(alias)
                continue
            dir := this.SearchAliases[alias]
            this._Filtered.Push({
                kind: "DOC_JUMP",
                title: "%" alias ":",
                category: "Quick Switch",
                detail: dir,
                preview: "Switch search to: " dir "`r`n`r`nTip: Type '%" alias ": <filename>' directly anytime, or type any drive path like '%C:\Temp\ <filename>'.",
                jumpText: "%" alias ": "
            })
        }

        if IsObject(this._ListCtrl)
            this._RenderList()
        if IsObject(this._CountCtrl)
            this._CountCtrl.Value := this._Filtered.Length " folder options"
    }

    static _PopulateDocuments(query) {
        raw := Trim(query)
        if (raw == ":") {
            this._PopulateDocumentPicker()
            return
        }

        ok := this._ResolveDocumentTarget(raw, &targetDir, &q, &targetLabel, &errMsg)
        if !ok {
            this._Filtered := []
            if IsObject(this._BackBtn)
                this._BackBtn.Opt("+Disabled")
            if IsObject(this._BreadcrumbCtrl)
                this._BreadcrumbCtrl.Value := "Documents (%)  •  Type %: to switch folder"
            if IsObject(this._ListCtrl)
                this._RenderList()
            if IsObject(this._CountCtrl)
                this._CountCtrl.Value := "0 files"
            if IsObject(this._PreviewCtrl)
                this._PreviewCtrl.Value := errMsg
            return
        }

        this._EnsureDocumentsCache(targetDir)
        this._Filtered := []

        if IsObject(this._BackBtn)
            this._BackBtn.Opt("+Disabled")
        if IsObject(this._BreadcrumbCtrl)
            this._BreadcrumbCtrl.Value := "% " targetLabel "  •  Type %: to switch folder"

        matched := []

        if (q == "") {
            totalMatches := this._DocCache.Length
            cap := Min(this._DocDisplayCap, totalMatches)
            Loop cap
                matched.Push(this._DocCache[A_Index])
        } else {
            lowerQ := StrLower(q)
            tokens := StrSplit(lowerQ, " ")
            prefixMatches := []
            nameMatches   := []
            pathMatches   := []

            for _, doc in this._DocCache {
                if (InStr(doc.lowerName, lowerQ) == 1)
                    prefixMatches.Push(doc)
                else if this._MatchesAll(doc.lowerName, tokens)
                    nameMatches.Push(doc)
                else if this._MatchesAll(doc.lowerRelPath, tokens)
                    pathMatches.Push(doc)
            }

            totalMatches := prefixMatches.Length + nameMatches.Length + pathMatches.Length
            for _, d in prefixMatches {
                if (matched.Length >= this._DocDisplayCap)
                    break
                matched.Push(d)
            }
            for _, d in nameMatches {
                if (matched.Length >= this._DocDisplayCap)
                    break
                matched.Push(d)
            }
            for _, d in pathMatches {
                if (matched.Length >= this._DocDisplayCap)
                    break
                matched.Push(d)
            }
        }

        for _, doc in matched {
            this._Filtered.Push({
                kind: "FILE",
                title: doc.name,
                category: doc.folder,
                detail: doc.sizeText "  •  " SubStr(doc.modDisplay, 1, 10),
                filePath: doc.fullPath,
                preview: "[Document  •  " doc.relPath "]`r`nPath:     " doc.fullPath "`r`nSize:     " doc.sizeText "   |   Modified: " doc.modDisplay "`r`n`r`nEnter: Open File   |   Ctrl+Space / F3: Quick Preview   |   Ctrl+Enter: Copy Path   |   Alt+Enter: Explorer",
                onEnter: this._MakeDocOpenCallback(doc.fullPath, doc.name),
                onCopy: this._MakeDocCopyPathCallback(doc.fullPath, doc.name),
                onReveal: this._MakeDocRevealCallback(doc.fullPath)
            })
        }

        if IsObject(this._ListCtrl)
            this._RenderList()

        if IsObject(this._CountCtrl) {
            this._CountCtrl.Value := (totalMatches > this._Filtered.Length)
                ? (this._Filtered.Length " of " totalMatches " files")
                : (totalMatches " file" (totalMatches == 1 ? "" : "s"))
        }

        if (this._Filtered.Length == 0 && IsObject(this._PreviewCtrl)) {
            if !DirExist(targetDir)
                this._PreviewCtrl.Value := "Folder not found:`r`n" targetDir "`r`n`r`nType '%:' to choose a different folder."
            else
                this._PreviewCtrl.Value := "No matching files found in:`r`n" targetDir "`r`n`r`nType '%:' to switch folders."
        }
    }

    static _MakeDocOpenCallback(fullPath, name) {
        return (*) => this._OpenDocument(fullPath, name)
    }

    static _OpenDocument(fullPath, name) {
        if !FileExist(fullPath) {
            Theme.ShowToast("File not found: " name, 1800, Theme.WARNING)
            return
        }
        try {
            Run('"' fullPath '"')
        } catch as err {
            Theme.ShowToast("Could not open " name ": " err.Message, 2200, Theme.DANGER)
        }
    }

    static _MakeDocCopyPathCallback(fullPath, name) {
        return (*) => (
            A_Clipboard := fullPath,
            Theme.ShowToast("Copied path: " name, 1400, Theme.SUCCESS)
        )
    }

    static _MakeDocRevealCallback(fullPath) {
        return (*) => this._RevealDocument(fullPath)
    }

    static _RevealDocument(fullPath) {
        if !FileExist(fullPath) {
            Theme.ShowToast("File no longer exists", 1600, Theme.WARNING)
            return
        }
        try Run('explorer.exe /select,"' fullPath '"')
    }

    static _TryPopulateUnitConvert(expr) {
        conv := UnitConverter.TryConvert(expr)
        if !IsObject(conv)
            return false

        prev := conv.fromDisplay "  =  " conv.display (conv.altDisplay != "" ? "`r`nDecimal SI: " conv.altDisplay : "") "`r`n`r`nEnter: Paste   |   Ctrl+Enter: Copy"
        this._Filtered.Push({
            kind: "UNIT",
            title: conv.display,
            category: "Unit Convert",
            detail: conv.fromDisplay " -> " (conv.altDisplay != "" ? "Binary (1024-based)" : conv.toLabel) "   (Enter: Paste)",
            preview: prev,
            onEnter: this._MakeCalcPasteCallback(conv.display),
            onCopy: this._MakeCalcCopyCallback(conv.display)
        })

        if (conv.altFmt != "") {
            siDisp := conv.altFmt " " conv.toLabel
            this._Filtered.Push({
                kind: "UNIT",
                title: siDisp,
                category: "Unit Convert (SI)",
                detail: conv.fromDisplay " -> Decimal SI (1000-based)   (Enter: Paste)",
                preview: prev,
                onEnter: this._MakeCalcPasteCallback(siDisp),
                onCopy: this._MakeCalcCopyCallback(siDisp)
            })
        } else {
            this._Filtered.Push({
                kind: "UNIT",
                title: conv.formatted,
                category: "Number Only",
                detail: "Numeric value without unit label   (Enter: Paste)",
                preview: prev,
                onEnter: this._MakeCalcPasteCallback(conv.formatted),
                onCopy: this._MakeCalcCopyCallback(conv.formatted)
            })
        }

        if IsObject(this._ListCtrl)
            this._RenderList()
        if IsObject(this._CountCtrl)
            this._CountCtrl.Value := this._Filtered.Length " conversion" (this._Filtered.Length == 1 ? "" : "s")
        return true
    }

    ; --- SECRET-SAFE INLINE GENERATORS ('= pass', '= phrase', '= uuid', '= pin', '= hex') ---

    static _TryPopulateSecretGen(expr) {
        if !RegExMatch(Trim(expr), "i)^(uuid|guid|pass|pw|password|pin|phrase|passphrase|hex)(?:\s+(\d+))?$", &m)
            return false

        cmd := StrLower(m[1])
        arg := (m[2] != "") ? Integer(m[2]) : 0

        if (cmd == "uuid" || cmd == "guid") {
            u1 := SecretGen.GenerateUuidV4()
            u2 := StrUpper(u1)
            this._PushSecretGenRow(u1, "UUID v4", "Random RFC 4122 lowercase UUID", u1)
            this._PushSecretGenRow(u2, "UUID v4 (UPPER)", "Random RFC 4122 uppercase UUID", u2)
        } else if (cmd == "pass" || cmd == "pw" || cmd == "password") {
            len := (arg > 0) ? arg : 20
            pSym := SecretGen.GeneratePassword(len, true)
            pAlp := SecretGen.GeneratePassword(len, false)
            this._PushSecretGenRow(pSym, "Strong Password (" len ")", "Mixed case, digits & symbols", pSym)
            this._PushSecretGenRow(pAlp, "Alphanumeric (" len ")", "Symbols excluded (safe for legacy forms)", pAlp)
        } else if (cmd == "pin") {
            len := (arg > 0) ? arg : 6
            pin := SecretGen.GeneratePin(len)
            this._PushSecretGenRow(pin, "Numeric PIN (" len ")", "Cryptographic random PIN", pin)
        } else if (cmd == "phrase" || cmd == "passphrase") {
            cnt := (arg > 0) ? arg : 4
            ph := SecretGen.GeneratePassphrase(cnt, "-", true)
            phPlain := SecretGen.GeneratePassphrase(cnt, "-", false)
            this._PushSecretGenRow(ph, "Passphrase (" cnt "w + digits)", "Memorable diceware-style passphrase", ph)
            this._PushSecretGenRow(phPlain, "Passphrase (" cnt "w words)", "Hyphenated lowercase words", phPlain)
        } else if (cmd == "hex") {
            bytes := (arg > 0) ? arg : 16
            hx := SecretGen.GenerateHexToken(bytes)
            this._PushSecretGenRow(hx, "Hex Token (" bytes "B)", (bytes * 2) "-char cryptographic hex token", hx)
        }

        if IsObject(this._ListCtrl)
            this._RenderList()
        if IsObject(this._CountCtrl)
            this._CountCtrl.Value := this._Filtered.Length " generated"
        return true
    }

    static _PushSecretGenRow(val, catLabel, desc, previewVal) {
        prev := catLabel "`r`n" previewVal "`r`n`r`nEnter: Paste directly   |   Ctrl+Enter: Secret Copy (bypasses Clipboard History & auto-clears in 45s)"
        this._Filtered.Push({
            kind: "GEN",
            title: val,
            category: catLabel,
            detail: desc "   (Ctrl+Enter: Secret Copy)",
            preview: prev,
            onEnter: this._MakeCalcPasteCallback(val),
            onCopy: this._MakeSecretCopyCallback(val, catLabel)
        })
    }

    static _MakeSecretCopyCallback(val, label) {
        return (*) => SecretGen.CopySecret(val, label, 45)
    }

    ; --- RECENT FILES SEARCH ('&query' across Downloads, Desktop & Screenshots) ---

    static _PopulateRecentFiles(query) {
        this._Filtered := []
        if IsObject(this._BackBtn)
            this._BackBtn.Opt("+Disabled")
        if IsObject(this._BreadcrumbCtrl)
            this._BreadcrumbCtrl.Value := "Recent Files (&)  •  Downloads / Desktop / Screenshots  •  Enter: Open"

        files := RecentFiles.CollectRecentFiles(120)
        q := Trim(query)
        tokens := (q != "") ? StrSplit(StrLower(q), " ") : []

        for _, f in files {
            if (tokens.Length > 0 && !this._MatchesAll(f.lowerName " " StrLower(f.sourceLabel), tokens))
                continue
            det := f.sizeText "  •  " f.ageText
            prev := "[Recent File  •  " f.sourceLabel "]`r`nPath:     " f.fullPath "`r`nSize:     " f.sizeText "   |   Modified: " f.ageText "`r`n`r`nEnter: Open File   |   Ctrl+Space / F3: Quick Preview   |   Ctrl+Enter: Copy Path   |   Alt+Enter: Explorer"
            this._Filtered.Push({
                kind: "FILE",
                title: f.name,
                category: f.sourceLabel,
                detail: det,
                filePath: f.fullPath,
                preview: prev,
                onEnter: this._MakeDocOpenCallback(f.fullPath, f.name),
                onCopy: this._MakeDocCopyPathCallback(f.fullPath, f.name),
                onReveal: this._MakeDocRevealCallback(f.fullPath)
            })
        }

        if IsObject(this._ListCtrl)
            this._RenderList()
        if IsObject(this._CountCtrl)
            this._CountCtrl.Value := this._Filtered.Length " recent file" (this._Filtered.Length == 1 ? "" : "s")
        if (this._Filtered.Length == 0 && IsObject(this._PreviewCtrl))
            this._PreviewCtrl.Value := "No matching recent files in Downloads, Desktop, or Screenshots."
    }

    ; --- RAM-ONLY CLIPBOARD HISTORY SEARCH ('$query') ---

    static _PopulateClipboardHistory(query) {
        this._Filtered := []
        if IsObject(this._BackBtn)
            this._BackBtn.Opt("+Disabled")
        if IsObject(this._BreadcrumbCtrl)
            this._BreadcrumbCtrl.Value := "Clipboard ($)  •  Enter: Paste  |  Ctrl+Enter: Clean Line  |  Alt+Enter: Copy Back"

        q := Trim(query)
        tokens := (q != "") ? StrSplit(StrLower(q), " ") : []

        for _, entry in ClipboardHistory.Entries {
            if (tokens.Length > 0 && !this._MatchesAll(StrLower(entry.text), tokens))
                continue
            dispTitle := (StrLen(entry.oneLine) > 68) ? (SubStr(entry.oneLine, 1, 65) "...") : entry.oneLine
            det := entry.charCount " chars" (entry.lineCount > 1 ? "  •  " entry.lineCount " lines" : "")
            prev := "[Clipboard History  •  " entry.time "  •  " entry.charCount " chars]`r`n" entry.preview "`r`n`r`nEnter: Paste   |   Ctrl+Enter: Clean Single-Line Paste   |   Alt+Enter: Copy Back"

            this._Filtered.Push({
                kind: "CLIP",
                title: dispTitle,
                category: entry.time,
                detail: det,
                preview: prev,
                onEnter: this._MakeClipPasteCallback(entry.text),
                onCopy: this._MakeClipCleanPasteCallback(entry.text),
                onReveal: this._MakeClipCopyBackCallback(entry.text)
            })
        }

        if IsObject(this._ListCtrl)
            this._RenderList()

        if IsObject(this._CountCtrl)
            this._CountCtrl.Value := this._Filtered.Length " clip" (this._Filtered.Length == 1 ? "" : "s")

        if (this._Filtered.Length == 0 && IsObject(this._PreviewCtrl)) {
            if (ClipboardHistory.Entries.Length == 0)
                this._PreviewCtrl.Value := "RAM clipboard history is empty. Copy text (or run Win+Alt+X OCR) to search it here."
            else
                this._PreviewCtrl.Value := "No matching entries in RAM clipboard history."
        }
    }

    static _MakeClipPasteCallback(txt) {
        return (*) => HotstringEngine.PasteText(txt)
    }

    static _MakeClipCleanPasteCallback(txt) {
        return (*) => this._PasteCleanToLastWindow(txt)
    }

    static _MakeClipCopyBackCallback(txt) {
        return (*) => ClipboardHistory.CopyBack(txt)
    }

    static _PasteCleanToLastWindow(txt) {
        if (this._PrevHwnd && WinExist("ahk_id " this._PrevHwnd)) {
            try {
                WinActivate("ahk_id " this._PrevHwnd)
                WinWaitActive("ahk_id " this._PrevHwnd, , 0.5)
                Sleep(60)
            }
        }
        HotstringEngine.PasteText(ClipboardHistory.GetCleanSingleLine(txt))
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

    static _ExecuteSelected(copyOnly := false, revealOnly := false) {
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
        if (selected.kind == "DOC_JUMP") {
            this._SearchCtrl.Value := selected.jumpText
            SendMessage(0xB1, StrLen(selected.jumpText), StrLen(selected.jumpText), this._SearchCtrl.Hwnd)
            this._Populate(selected.jumpText)
            this._SearchCtrl.Focus()
            return
        }

        prevHwnd := this._PrevHwnd
        palHwnd := IsObject(this._Gui) ? this._Gui.Hwnd : 0
        stayOpen := this.IsPinned
        if !stayOpen
            this.Close()

        ; Record execution count for ★ Frequently Used (HS records inside HotstringEngine.ExecuteEntry)
        if (!revealOnly && !(UsageTracker.StatsPath != "" && selected.kind == "HS"))
            this.RecordUsage(selected)

        ; Reveal-in-Explorer mode (Alt+Enter on Documents items)
        if revealOnly {
            if (selected.HasProp("onReveal") && IsObject(selected.onReveal))
                try selected.onReveal.Call()
            return
        }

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

        ; Open document files or folder picker actions directly without stealing focus back to prevHwnd
        if (selected.kind == "FILE" || selected.kind == "FILE_ACT") {
            if (selected.HasProp("onEnter") && IsObject(selected.onEnter))
                try selected.onEnter.Call()
            return
        }

        ; Restore focus to the target window (or top non-palette app when pinned) before pasting/executing
        targetHwnd := this._FindTargetWindow(prevHwnd, palHwnd)
        if (targetHwnd && WinExist("ahk_id " targetHwnd)) {
            try {
                WinActivate("ahk_id " targetHwnd)
                WinWaitActive("ahk_id " targetHwnd, , 0.5)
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

        if (stayOpen && IsObject(this._Gui) && selected.kind == "HS")
            try this._Gui.Show("NoActivate")
    }

    static _PreviewSelectedFile() {
        if PaletteConfig.IsModuleDisabled("quick_preview") {
            Theme.ShowToast("Quick File Preview module is disabled", 1500, Theme.WARNING)
            return
        }
        if !IsObject(this._ListCtrl) || this._Filtered.Length == 0
            return
        row := this._ListCtrl.GetNext(0, "Focused")
        if (row < 1)
            row := 1
        if (row > this._Filtered.Length)
            return

        selected := this._Filtered[row]
        if (selected.kind == "BACK") {
            if IsObject(QuickPreview._Gui)
                QuickPreview.Close()
            else
                Theme.ShowToast("Select a folder, tool, hotstring, or file to Quick Preview", 1600, Theme.WARNING)
            return
        }

        previewItems := []
        targetIdx := 0
        for idx, item in this._Filtered {
            if (item.kind == "BACK")
                continue
            qpEntry := this._BuildQuickPreviewItem(item)
            if IsObject(qpEntry) {
                previewItems.Push(qpEntry)
                if (idx == row)
                    targetIdx := previewItems.Length
            }
        }

        if (previewItems.Length == 0 || targetIdx == 0) {
            if IsObject(QuickPreview._Gui)
                QuickPreview.Close()
            return
        }

        QuickPreview.TogglePaletteItems(previewItems, targetIdx)
    }

    static _BuildQuickPreviewItem(item) {
        if (item.kind == "FILE" && item.HasProp("filePath") && item.filePath != "") {
            return {
                isPaletteCard: false,
                key: "FILE|" item.filePath,
                filePath: item.filePath
            }
        }

        if (item.kind == "DIR")
            return this._BuildFolderDeepPreview(item)

        if (item.kind == "CMD" && item.HasProp("ref"))
            return this._BuildCommandDeepPreview(item.ref, item.category)

        if (item.kind == "HS" && item.HasProp("ref")) {
            hs := item.ref
            txt := "Trigger:      " hs.trigger "`r`n"
                . "Source:       " hs.sourceLabel "  •  " hs.category "`r`n"
                . "Type:         " hs.type (hs.immediate ? " (Immediate '*')" : " (Space/Enter ending)") "`r`n"
                . (hs.description != "" ? "Description:  " hs.description "`r`n" : "")
                . "------------------------------------------------------------------------------`r`n"
                . "Template / Expansion:`r`n"
                . StrReplace(HotstringEngine.GetPreviewText(hs), "`n", "`r`n") "`r`n`r`n"
                . "Example:`r`n"
                . "  Type '" hs.trigger "'" (hs.immediate ? "" : " followed by Space") " in any app — or press Enter here to expand at the cursor.`r`n"
                . "  Ctrl+Enter in the palette copies the expanded output to your clipboard."

            return {
                isPaletteCard: true,
                key: "HS|" hs.trigger,
                title: "Hotstring: " hs.trigger,
                metaLine: "HOTSTRING  •  " hs.sourceLabel "  •  " hs.category,
                text: txt,
                canCopyText: true,
                copyValue: hs.trigger,
                openLabel: "Expand (Enter)",
                onOpen: this._MakePaletteHotstringRunCb(hs)
            }
        }

        txt := item.HasProp("preview") && item.preview != "" ? item.preview : item.title
        copyVal := (item.kind == "CALC" || item.kind == "UNIT") ? item.title : ""
        openLbl := (item.kind == "WIN") ? "Switch (Enter)" : (item.kind == "CLIP" ? "Paste (Enter)" : "Run (Enter)")
        return {
            isPaletteCard: true,
            key: item.kind "|" item.title,
            title: item.title,
            metaLine: item.kind "  •  " item.category (item.detail != "" ? "  •  " item.detail : ""),
            text: txt,
            canCopyText: true,
            copyValue: copyVal,
            openLabel: openLbl,
            onOpen: this._MakePaletteGenericRunCb(item)
        }
    }

    static _BuildFolderDeepPreview(dirItem) {
        fPath := dirItem.HasProp("folderName") ? dirItem.folderName : dirItem.title
        allItems := this._CollectAllItems("ALL", false)
        matched := []
        subCounts := Map()

        if (fPath == "__PINNED__") {
            matched := this._GetPinnedItemsList(allItems)
        } else if (fPath == "__FREQ__") {
            matched := this._GetFrequentItems(allItems)
        } else {
            fPrefix := fPath " / "
            fPrefixLen := StrLen(fPrefix)
            for _, it in allItems {
                nCat := this._NormalizeFolderPath(it.category)
                if (nCat == fPath) {
                    matched.Push(it)
                } else if (SubStr(nCat, 1, fPrefixLen) == fPrefix) {
                    matched.Push(it)
                    rem := SubStr(nCat, fPrefixLen + 1)
                    sPos := InStr(rem, " / ")
                    sName := sPos ? SubStr(rem, 1, sPos - 1) : rem
                    subCounts[sName] := (subCounts.Has(sName) ? subCounts[sName] : 0) + 1
                }
            }
        }

        dispFolder := (fPath == "__PINNED__") ? "★ Pinned" : (fPath == "__FREQ__" ? "★ Frequently Used" : fPath)
        out := "Control Panel Folder: " dispFolder "`r`n"
        out .= "Total Items:          " matched.Length " item" (matched.Length == 1 ? "" : "s") "`r`n"
        out .= "------------------------------------------------------------------------------`r`n"

        if (subCounts.Count > 0) {
            out .= "Subfolders:`r`n"
            for sName, sCnt in subCounts
                out .= "  ▸ [Folder] " sName " (" sCnt " items)`r`n"
            out .= "`r`n"
        }

        out .= "Tools & Items Inside:`r`n"
        cap := 60
        for idx, it in matched {
            if (idx > cap) {
                out .= "  ...and " (matched.Length - cap) " more items`r`n"
                break
            }
            scTxt := (it.kind == "CMD" && it.HasProp("ref") && it.ref.shortcut != "") ? ("  [" it.ref.shortcut "]") : ""
            descTxt := (it.kind == "CMD" && it.HasProp("ref") && it.ref.description != "") ? ("`r`n      " it.ref.description) : ""
            out .= "  " Format("{:2}", idx) ". [" it.kind "] " it.title scTxt descTxt "`r`n"
        }
        if (matched.Length == 0)
            out .= "  (No visible items in this folder.)`r`n"

        out .= "`r`nTip: Press Enter here to open '" dispFolder "' inside the Command Palette."

        return {
            isPaletteCard: true,
            key: "DIR|" fPath,
            title: "Folder: " dispFolder,
            metaLine: "FOLDER  •  " matched.Length " items  •  Control Panel",
            text: RTrim(out, "`r`n"),
            canCopyText: true,
            copyValue: dispFolder,
            openLabel: "Open Folder",
            onOpen: this._MakePaletteDirOpenCb(fPath)
        }
    }

    static _BuildCommandDeepPreview(cmd, effCat) {
        uses := this._GetUsageCount({kind: "CMD", title: cmd.name})
        out := "Command:      " cmd.name "`r`n"
        out .= "Folder:       " effCat "`r`n"
        out .= "Shortcut:     " (cmd.shortcut != "" ? cmd.shortcut : "(Run from Command Palette)") "`r`n"
        out .= "Usage Count:  " uses " run" (uses == 1 ? "" : "s") "`r`n"
        out .= "------------------------------------------------------------------------------`r`n"
        out .= "What It Does:`r`n  " (cmd.description != "" ? cmd.description : "Executes " cmd.name ".") "`r`n`r`n"
        out .= "Example:`r`n  " this._GetCommandExample(cmd)

        return {
            isPaletteCard: true,
            key: "CMD|" cmd.name,
            title: cmd.name,
            metaLine: "COMMAND  •  " effCat (cmd.shortcut != "" ? "  •  " cmd.shortcut : ""),
            text: out,
            canCopyText: true,
            copyValue: cmd.copyValue,
            openLabel: "Run (Enter)",
            onOpen: this._MakePaletteCmdRunCb(cmd)
        }
    }

    static _GetCommandExample(cmd) {
        n := StrLower(cmd.name " " cmd.category)
        if InStr(n, "quick preview")
            return "Select a PDF, image, code file, or ZIP in File Explorer (or inside % Documents / & Recent Files) and press Ctrl+Space. Use PgUp/PgDn for PDF pages and Ctrl+Wheel to zoom."
        if InStr(n, "fancyzones") || InStr(n, "zone") || InStr(n, "swap") || InStr(n, "focus expand")
            return "Hold Shift while dragging a window titlebar to snap it into a monitor zone (Ctrl+Shift+Drag spans multiple zones). Use Win+Alt+Enter to swap a side window into center focus."
        if InStr(n, "workspace")
            return "Arrange your work or home windows across your monitors, click 'Capture Open Windows' to save their exact positions/apps, then relaunch your entire layout in one click."
        if InStr(n, "clipboard queue")
            return "Enable Queue Mode (Win+Shift+C), press Ctrl+C on 3 items in a row (name, email, ticket #), then press Win+Shift+V three times to paste them in first-in, first-out order."
        if InStr(n, "clipboard history")
            return "Open '$' in Command Palette (or Win+Alt+C), type a word to filter recent RAM clips, press Enter to paste as-is or Ctrl+Enter to clean-paste on a single line."
        if InStr(n, "ocr")
            return "Press Win+Alt+X, drag a selection rectangle around unselectable text inside an error popup, screenshot, or PDF scan — Windows OCR copies it straight to your clipboard."
        if InStr(n, "text transformer")
            return "Copy messy text, press Win+Alt+T, and pick a live-preview transform such as 'Extract Emails', 'Pretty Print JSON', 'Sort & Deduplicate Lines', or 'Clean Whitespace'."
        if InStr(n, "grammar")
            return "Select a draft reply or copy text and press Win+Shift+G to flag typos, double words, sentence spacing, and odd capitalizations offline via Windows Spellcheck."
        if InStr(n, "recent files")
            return "Press Win+Alt+R (or type '&' in the Command Palette) to see your newest Downloads, Desktop files, and Screenshots sorted by newest first — press Ctrl+Space to Quick Preview any file."
        if InStr(n, "documents") || InStr(n, "%filename")
            return "Type '% invoice' to search Documents recursively, '%docs: report' or '%dl: setup' for folder aliases, or '%:' to switch your default folder."
        if InStr(n, "qr code")
            return "Highlight or copy a URL, Wi-Fi note, or phone number and press Win+Alt+J to pop up an offline high-contrast QR code you can scan with your phone or save as PNG."
        if InStr(n, "secret") || InStr(n, "password") || InStr(n, "uuid")
            return "Run Secret Studio (or type '= pass 20' / '= phrase 4' / '= uuid') to copy a cryptographic password that bypasses clipboard history and auto-clears cleanly."
        if InStr(n, "hash") || InStr(n, "checksum")
            return "Open File Checksum Verifier, drop any downloaded installer onto it, and paste the publisher's expected SHA-256/MD5 string to verify an exact match."
        if InStr(n, "clean url")
            return "Copy a tracking link like 'https://site.com/page?utm_source=x&fbclid=123', run Clean URL, and get 'https://site.com/page' pasted cleanly."
        if InStr(n, "pinned") && InStr(n, "folder")
            return "Save your frequent project, forms, or repo folders once so you can launch them in File Explorer, VS Code, or Windows Terminal with one action."
        if InStr(n, "network") || InStr(n, "ping") || InStr(n, "dns")
            return "Type a hostname/IP (e.g. 1.1.1.1 or internal host) and optional port (443) to run Ping, TCP Port Check, DNS Lookup, or inspect active IPv4/gateway/DNS."
        if InStr(n, "quick notes")
            return "Press Win+Alt+N to toggle a 3-slot persistent dark sticky pad — jot down error codes, phone numbers, or checklist items without opening Notepad."
        if InStr(n, "process") || InStr(n, "hung")
            return "Press Win+Alt+K to filter running processes by name/PID/memory and end frozen tasks, or Ctrl+Alt+Backspace to force-close an unresponsive active window."
        if InStr(n, "backup")
            return "Export a portable ZIP containing local.json, workspaces.json, quick_notes.json, and hotstrings before switching PCs or testing major edits."
        if InStr(n, "configure") || InStr(n, "module")
            return "Open Configure to reorder top-level folders, hide tools you never use, pin favorites to ★ Starred, or disable entire modules (like OCR or Work tools) on/off."
        if InStr(n, "theme:") || InStr(n, "style:")
            return "Switches the dark/light palette, Windows 11 corner rounding, accent border, or opacity across every suite GUI and persists your choice to config/local.json."
        if InStr(n, "focus mode")
            return "Toggles manual Do-Not-Disturb focus mode (Win+Alt+G) to pause hotstrings and toast popups cleanly during presentations or gaming."
        if InStr(n, "hotstring manager")
            return "Press Ctrl+Alt+A to create new JSON hotstrings with interactive {{prompt:Label}} dialogs and {{date+5bd:MM/dd/yyyy}} business-day tokens."
        if InStr(n, "scratchpad")
            return "Press Ctrl+Shift+Space on a call to log Caller Name, Ticket #, Issue, and Notes with a live timer, or press Win+Alt+E over an email signature to auto-fill fields."
        if InStr(n, "ticket timer")
            return "Press Ctrl+Alt+T when starting a ticket to show a click-through mini-HUD timer (even before you have a Ticket # via #PENDING) and log billable minutes to CSV."
        if InStr(n, "follow-up")
            return "Press Win+Alt+Q to keep a persistent callback checklist — it auto-detects Ticket IDs from your clipboard for 1-click ticket opening."
        if InStr(n, "review") || InStr(n, "brag log")
            return "Press Win+Alt+L to record wins, metrics, and SOP updates anytime during the year, then export a grouped Markdown summary at review time."
        if InStr(n, "usage") || InStr(n, "crash") || InStr(n, "health") || InStr(n, "unused")
            return "Inspect which tools you rely on most, review unused tools to discover hidden helpers, or copy a redacted bug report from error_log.json."
        if InStr(n, "keep-awake") || InStr(n, "reminder") || InStr(n, "phone") || InStr(n, "mask")
            return "Quick utility action: keep your Home PC awake during downloads, set a floating countdown toast, format phone numbers, or mask IDs to last-4 digits."
        if (cmd.copyValue != "")
            return "Press Enter to open '" cmd.name "', or press Ctrl+Enter in the Command Palette to copy '" cmd.copyValue "' directly to your clipboard."
        return "Press Enter in the Command Palette (or click Run above) to launch '" cmd.name "'" (cmd.shortcut != "" ? ", or press " cmd.shortcut " anytime." : ".")
    }

    static _MakePaletteDirOpenCb(folderName) {
        return (*) => this._EnterFolderFromPreview(folderName)
    }

    static _EnterFolderFromPreview(folderName) {
        if IsObject(this._Gui) {
            this._CurrentFolder := folderName
            this._Populate("")
            try this._Gui.Show()
            try this._SearchCtrl.Focus()
        } else {
            this.Open()
            this._CurrentFolder := folderName
            this._Populate("")
        }
    }

    static _MakePaletteCmdRunCb(cmd) {
        return (*) => this._RunCmdFromPreview(cmd)
    }

    static _RunCmdFromPreview(cmd) {
        palHwnd := IsObject(this._Gui) ? this._Gui.Hwnd : 0
        prevHwnd := this._PrevHwnd
        if !this.IsPinned
            this.Close()
        this.RecordUsage({kind: "CMD", title: cmd.name})
        targetHwnd := this._FindTargetWindow(prevHwnd, palHwnd)
        if (targetHwnd && WinExist("ahk_id " targetHwnd)) {
            try {
                WinActivate("ahk_id " targetHwnd)
                WinWaitActive("ahk_id " targetHwnd, , 0.5)
                Sleep(60)
            }
        }
        try cmd.action.Call()
    }

    static _MakePaletteHotstringRunCb(hs) {
        return (*) => this._RunHotstringFromPreview(hs)
    }

    static _RunHotstringFromPreview(hs) {
        palHwnd := IsObject(this._Gui) ? this._Gui.Hwnd : 0
        prevHwnd := this._PrevHwnd
        if !this.IsPinned
            this.Close()
        targetHwnd := this._FindTargetWindow(prevHwnd, palHwnd)
        if (targetHwnd && WinExist("ahk_id " targetHwnd)) {
            try {
                WinActivate("ahk_id " targetHwnd)
                WinWaitActive("ahk_id " targetHwnd, , 0.5)
                Sleep(60)
            }
        }
        HotstringEngine.ExecuteEntry(hs)
        if (this.IsPinned && IsObject(this._Gui))
            try this._Gui.Show("NoActivate")
    }

    static _MakePaletteGenericRunCb(item) {
        return (*) => this._RunGenericFromPreview(item)
    }

    static _RunGenericFromPreview(item) {
        if (item.kind == "DOC_JUMP") {
            if !IsObject(this._Gui)
                this.Open()
            this._SearchCtrl.Value := item.jumpText
            SendMessage(0xB1, StrLen(item.jumpText), StrLen(item.jumpText), this._SearchCtrl.Hwnd)
            this._Populate(item.jumpText)
            this._SearchCtrl.Focus()
            return
        }
        if !this.IsPinned
            this.Close()
        this.RecordUsage(item)
        if (item.HasProp("onEnter") && IsObject(item.onEnter))
            try item.onEnter.Call()
    }

    static _FindTargetWindow(preferredHwnd, palHwnd := 0) {
        if (preferredHwnd && preferredHwnd != palHwnd && WinExist("ahk_id " preferredHwnd))
            return preferredHwnd
        for _, hwnd in WinGetList() {
            if (hwnd == palHwnd)
                continue
            try {
                cls := WinGetClass(hwnd)
                if (cls ~= "WorkerW|Progman|Shell_TrayWnd|AutoHotkeyGUI")
                    continue
                exStyle := WinGetExStyle(hwnd)
                if (exStyle & 0x80) || (exStyle & 0x20)
                    continue
                if (WinGetMinMax(hwnd) == -1)
                    continue
                if (Trim(WinGetTitle(hwnd)) != "")
                    return hwnd
            }
        }
        return 0
    }
}

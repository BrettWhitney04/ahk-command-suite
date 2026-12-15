#Requires AutoHotkey v2.0

; ==============================================================================
; modules/PaletteConfig.ahk — Command Palette Configuration Mode
;
; Sections:
;   1. State, Feature Pack Catalog, Initialization & Public Opener
;   2. Dashboard List Population (Folders / Tools & Commands / Modules On-Off)
;   3. Actions, local.json Persistence & Move-to-Folder Modal
; ==============================================================================

class PaletteConfig {
    ; --- 1. STATE & FEATURE PACK CATALOG ---
    static ModuleCatalog := [
        {id: "hotstring_engine",   name: "Hotstrings & JSON Manager",       group: "Core Input",    desc: "Dynamic :X: text expansions, prompts, business-day math & Ctrl+Alt+A"},
        {id: "fancy_zones",        name: "FancyZones Window Snapping",      group: "Windows",       desc: "Shift+Drag zones, Numpad snap, Swap-to-Center & Focus Expand"},
        {id: "workspace_launcher", name: "Workspace Layout Launcher",       group: "Windows",       desc: "Save, capture, and launch multi-monitor app/URL window layouts"},
        {id: "window_clipboard",   name: "Window & Clipboard Controls",     group: "Windows",       desc: "Always-on-Top, Center, Opacity, Click-Through, Privacy Mode, Clean Paste, Ctrl+BS"},
        {id: "clipboard_history",  name: "RAM Clipboard History ($)",       group: "Clipboard",     desc: "Searchable in-memory clipboard history (Win+Alt+C / $)"},
        {id: "clipboard_queue",    name: "Clipboard Queue (FIFO)",          group: "Clipboard",     desc: "Sequential multi-copy & FIFO paste (Win+Shift+C / Win+Shift+V)"},
        {id: "text_transformer",   name: "Smart Text Transformer",          group: "Text & Edit",   desc: "Extract emails/phones/URLs, dedupe/sort lines, format JSON (Win+Alt+T)"},
        {id: "grammar_checker",    name: "Grammar & Spell Checker",         group: "Text & Edit",   desc: "Offline Windows spellcheck + grammar/caps rules & optional LanguageTool (Win+Shift+G)"},
        {id: "screen_ocr",         name: "Windows 11 Screen OCR",           group: "Capture",       desc: "Drag selection box over any text/image on screen to copy (Win+Alt+X)"},
        {id: "qr_code",            name: "Offline QR Code Popup",           group: "Capture",       desc: "Generate offline QR code from selection/clipboard + PNG save (Win+Alt+J)"},
        {id: "recent_files",       name: "Recent Files Grabber (&)",        group: "Files & Web",   desc: "Browse recent Downloads, Desktop & Screenshots (Win+Alt+R / &)"},
        {id: "quick_preview",      name: "Quick File Preview (Peek)",       group: "Files & Web",   desc: "Instant file preview in File Explorer & Palette (Ctrl+Space / F3)"},
        {id: "file_hasher",        name: "File Checksum Verifier",          group: "Files & Web",   desc: "Drag-and-drop SHA-256 / MD5 hash comparison"},
        {id: "url_cleaner",        name: "Clean URL Tracker Stripper",      group: "Files & Web",   desc: "Strip UTM, fbclid, gclid & tracking query parameters"},
        {id: "folder_bookmarks",   name: "Pinned Project Folders",          group: "Files & Web",   desc: "Open favorite folders in Explorer, VS Code, or Terminal"},
        {id: "secret_gen",         name: "Secret / Password Studio",        group: "Security",      desc: "Cryptographic passwords, passphrases, PINs & UUIDs (= pass / = uuid)"},
        {id: "net_tools",          name: "Network & Port Checker",          group: "System",        desc: "Ping, TCP port test, DNS lookup, adapter info & Flush DNS"},
        {id: "quick_notes",        name: "Quick Notes Scratchpad",          group: "Notes",         desc: "3-slot persistent sticky notes window (Win+Alt+N)"},
        {id: "process_killer",     name: "Process Killer",                  group: "System",        desc: "Search & end processes or force-close hung apps (Win+Alt+K / Ctrl+Alt+BS)"},
        {id: "power_actions",      name: "Power & Display Actions",         group: "System",        desc: "Turn off monitors, lock screen, sleep, or empty Recycle Bin"},
        {id: "backup_manager",     name: "Backup / Restore Setup ZIP",      group: "System",        desc: "Export/restore local configs, hotstrings & layouts as a portable ZIP"},
        {id: "utilities",          name: "General Utilities",               group: "Tools",         desc: "Phone formatter, ID mask, countdown reminder & Home Keep-Awake"},
        {id: "daily_nudge",        name: "Daily Unused-Tool Tips",          group: "Diagnostics",   desc: "Gentle once-per-day card reminding you about tools you haven't tried"}
    ]

    static DisabledModules := Map() ; lowercase moduleId -> 1
    static OnRequestReload := 0
    static _ModulesDirty   := false

    static _Gui        := 0
    static _MoveGui    := 0
    static _ViewMode   := "FOLDERS" ; FOLDERS | ITEMS | MODULES
    static _SearchCtrl := 0
    static _ListCtrl   := 0
    static _CountCtrl  := 0
    static _InfoCtrl   := 0
    static _BtnFolders := 0
    static _BtnItems   := 0
    static _BtnModules := 0
    static _Act1       := 0
    static _Act2       := 0
    static _Act3       := 0
    static _Act4       := 0
    static _Rows       := []

    static Init(disabledList := "") {
        this.DisabledModules := Map()
        this._ModulesDirty := false
        if (disabledList is Array) {
            for _, rawId in disabledList {
                clean := StrLower(Trim(String(rawId)))
                if (clean != "")
                    this.DisabledModules[clean] := 1
            }
        }

        CommandPalette.OnOpenConfig := (*) => this.Open()
        CommandPalette.RegisterCommand(
            "Command Palette: Configure Layout & Folders...",
            (*) => this.Open(),
            "Suite & Settings / Suite Tools",
            "",
            "Hide/unhide folders & tools, reorder folders, pin favorites, move items, or toggle modules on/off"
        )
        CommandPalette.RegisterCommand(
            "Suite Modules: Enable / Disable Tools...",
            (*) => this.Open("MODULES"),
            "Suite & Settings / Suite Tools",
            "",
            "Toggle optional suite modules & feature packs on or off (saves to config/local.json)"
        )
    }

    static IsModuleDisabled(modId) {
        return this.DisabledModules.Has(StrLower(Trim(String(modId))))
    }

    static ExportDisabledModules() {
        arr := []
        for _, m in this.ModuleCatalog {
            if this.DisabledModules.Has(m.id)
                arr.Push(m.id)
        }
        return arr
    }

    static SaveDisabledModules() {
        path := CommandPalette.LocalSettingsPath
        if (path == "")
            return false
        localCfg := Map()
        if FileExist(path) {
            try {
                loaded := Json.LoadFile(path)
                if (loaded is Map)
                    localCfg := loaded
            }
        }
        localCfg["disabledModules"] := this.ExportDisabledModules()
        try {
            SplitPath(path, , &dir)
            if (dir != "" && !DirExist(dir))
                DirCreate(dir)
            Json.SaveFile(path, localCfg, 2)
            try NotifyInternalFileWrite(path)
            return true
        } catch as err {
            Theme.ShowToast("Could not save module settings: " err.Message, 2200, Theme.DANGER)
        }
        return false
    }

    static ToggleModule(modId, saveNow := true) {
        clean := StrLower(Trim(String(modId)))
        if (clean == "")
            return false
        if this.DisabledModules.Has(clean) {
            this.DisabledModules.Delete(clean)
            nowDisabled := false
        } else {
            this.DisabledModules[clean] := 1
            nowDisabled := true
        }
        this._ModulesDirty := true
        if saveNow
            this.SaveDisabledModules()
        return nowDisabled
    }

    static EnableAllModules(saveNow := true) {
        this.DisabledModules := Map()
        this._ModulesDirty := true
        if saveNow
            this.SaveDisabledModules()
    }

    static Open(initialTab := "FOLDERS") {
        up := StrUpper(String(initialTab))
        this._ViewMode := (up == "ITEMS" || up == "MODULES") ? up : "FOLDERS"
        if IsObject(this._Gui) {
            try {
                this._Gui.Show()
                this._RefreshList()
                return
            }
        }

        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — Configure Command Palette")
        g.MarginX := 14
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w510", "Configure Command Palette Layout")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        this._CountCtrl := g.Add("Text", "x+10 ym+4 w220 Right c" Theme.TEXT_MUTED, "")

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        this._BtnFolders := g.Add("Button", "xm y+10 w165 h26", "Folders (Order && Hide)")
        this._BtnItems   := g.Add("Button", "x+6 yp w185 h26", "Tools (Pin / Hide / Move)")
        this._BtnModules := g.Add("Button", "x+6 yp w155 h26", "Modules (On/Off)")

        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        this._SearchCtrl := g.Add("Edit", "x+8 yp w215 h26 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
        try SendMessage(0x1501, 1, StrPtr("Filter items..."), this._SearchCtrl.Hwnd)

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+10 w740 r14 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["Status", "Folder Path", "Items", "Order"])
        this._ListCtrl := lv

        g.SetFont("s8 c" Theme.TEXT_MUTED, "Segoe UI")
        this._InfoCtrl := g.Add("Text", "xm y+6 w740 c" Theme.TEXT_MUTED, "Changes auto-save to config/local.json. Hide folders/items, reorder folders, pin favorites, or toggle modules.")

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        this._Act1 := g.Add("Button", "xm y+8 w130 h28", "Move Up ↑")
        this._Act2 := g.Add("Button", "x+8 yp w130 h28", "Move Down ↓")
        this._Act3 := g.Add("Button", "x+8 yp w140 h28", "Hide / Unhide")
        this._Act4 := g.Add("Button", "x+8 yp w150 h28", "Reset Folder Order")

        saveOpenBtn := g.Add("Button", "xm y+10 w170 h28", "Save && Open Palette")
        resetAllBtn := g.Add("Button", "x+8 yp w140 h28", "Reset All Layout")
        closeBtn    := g.Add("Button", "x+342 yp w80 h28", "Close")

        this._Gui := g

        this._BtnFolders.OnEvent("Click", (*) => this._SwitchTab("FOLDERS"))
        this._BtnItems.OnEvent("Click",   (*) => this._SwitchTab("ITEMS"))
        this._BtnModules.OnEvent("Click", (*) => this._SwitchTab("MODULES"))
        this._SearchCtrl.OnEvent("Change", (*) => this._RefreshList())
        lv.OnEvent("DoubleClick", (*) => this._OnDoubleClickRow())
        this._Act1.OnEvent("Click", (*) => this._HandleAction(1))
        this._Act2.OnEvent("Click", (*) => this._HandleAction(2))
        this._Act3.OnEvent("Click", (*) => this._HandleAction(3))
        this._Act4.OnEvent("Click", (*) => this._HandleAction(4))
        saveOpenBtn.OnEvent("Click", (*) => this._SaveAndOpenPalette())
        resetAllBtn.OnEvent("Click", (*) => this._ConfirmResetAll())
        closeBtn.OnEvent("Click",    (*) => this._Close())
        g.OnEvent("Escape",          (*) => this._Close())
        g.OnEvent("Close",           (*) => this._Close())

        this._RefreshList()

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        g.Show("x" (mL + (mR - mL - gw) // 2) " y" (mT + Max(30, (mB - mT - gh) // 3)))
    }

    static _Close() {
        if IsObject(this._MoveGui) {
            try this._MoveGui.Destroy()
            this._MoveGui := 0
        }
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
    }

    static _SwitchTab(mode) {
        this._ViewMode := mode
        this._RefreshList()
    }

    ; --- 2. LIST POPULATION ---

    static _RefreshList(selectKey := "") {
        if !IsObject(this._ListCtrl)
            return

        q := StrLower(Trim(this._SearchCtrl.Value))
        this._Rows := []

        this._BtnFolders.Text := (this._ViewMode == "FOLDERS" ? "▸ " : "") "Folders (Order && Hide)"
        this._BtnItems.Text   := (this._ViewMode == "ITEMS"   ? "▸ " : "") "Tools (Pin / Hide / Move)"
        this._BtnModules.Text := (this._ViewMode == "MODULES" ? "▸ " : "") "Modules (On/Off)"

        lv := this._ListCtrl
        lv.Opt("-Redraw")
        lv.Delete()

        if (this._ViewMode == "FOLDERS") {
            this._Act1.Text := "Move Up ↑"
            this._Act2.Text := "Move Down ↓"
            this._Act3.Text := "Hide / Unhide"
            this._Act4.Text := "Reset Folder Order"
            this._InfoCtrl.Value := "Changes auto-save to config/local.json. Hide folders/items, reorder folders, pin favorites, or move tools to custom folders."

            lv.ModifyCol(1, 96,  "Status")
            lv.ModifyCol(2, 392, "Folder Path")
            lv.ModifyCol(3, 72,  "Items")
            lv.ModifyCol(4, 158, "Order")

            folderCounts := this._BuildFolderCounts()
            entries := this._BuildOrderedFolderEntries(folderCounts)

            for _, e in entries {
                if (q != "" && !InStr(StrLower(e.path " " e.status), q))
                    continue
                this._Rows.Push(e)
                lv.Add(, e.status, e.path, e.countTxt, e.orderTxt)
            }
            this._CountCtrl.Value := this._Rows.Length " folders"
        } else if (this._ViewMode == "MODULES") {
            this._Act1.Text := "Enable / Disable"
            this._Act2.Text := "Enable All"
            this._Act3.Text := "Apply && Reload"
            this._Act4.Text := "Save Changes"
            this._InfoCtrl.Value := "Disable unused modules to remove their hotkeys, commands, and tray menus (click 'Apply & Reload' when ready)."

            lv.ModifyCol(1, 96,  "Status")
            lv.ModifyCol(2, 208, "Module / Feature Pack")
            lv.ModifyCol(3, 118, "Group")
            lv.ModifyCol(4, 296, "What It Provides")

            disabledCnt := 0
            for _, m in this.ModuleCatalog {
                isOff := this.IsModuleDisabled(m.id)
                if isOff
                    disabledCnt += 1
                stTxt := isOff ? "Disabled" : "Enabled"
                if (q != "" && !InStr(StrLower(stTxt " " m.name " " m.group " " m.desc), q))
                    continue
                row := {
                    id: m.id,
                    key: m.id,
                    name: m.name,
                    group: m.group,
                    desc: m.desc,
                    status: stTxt
                }
                this._Rows.Push(row)
                lv.Add(, row.status, row.name, row.group, row.desc)
            }
            this._CountCtrl.Value := this._Rows.Length " modules (" disabledCnt " off)"
        } else {
            this._Act1.Text := "★ Pin / Unpin"
            this._Act2.Text := "Hide / Unhide"
            this._Act3.Text := "Move to Folder..."
            this._Act4.Text := "Reset Item Folder"
            this._InfoCtrl.Value := "Pin favorites to ★ Starred/★ Pinned, hide unused commands, or move tools into custom folders (auto-saves)."

            lv.ModifyCol(1, 56,  "Type")
            lv.ModifyCol(2, 278, "Name / Trigger")
            lv.ModifyCol(3, 244, "Folder")
            lv.ModifyCol(4, 140, "Status")

            for _, cmd in CommandPalette.Commands {
                key := CommandPalette.MakeItemKey("CMD", cmd.name)
                effCat := CommandPalette.GetEffectiveCategory("CMD", cmd.name, cmd.category, "ALL")
                movedTag := CommandPalette.FolderOverrides.Has(key) ? " (moved)" : ""
                statusTxt := this._GetItemStatusText("CMD", cmd.name, effCat)
                if (q != "" && !InStr(StrLower("cmd " cmd.name " " effCat " " statusTxt), q))
                    continue
                row := {
                    kind: "CMD",
                    name: cmd.name,
                    folder: effCat,
                    key: key,
                    folderDisp: effCat movedTag,
                    status: statusTxt
                }
                this._Rows.Push(row)
                lv.Add(, "CMD", row.name, row.folderDisp, row.status)
            }

            for _, hs in HotstringEngine.Entries {
                key := CommandPalette.MakeItemKey("HS", hs.trigger)
                effCat := CommandPalette.GetEffectiveCategory("HS", hs.trigger, hs.category, "ALL")
                movedTag := CommandPalette.FolderOverrides.Has(key) ? " (moved)" : ""
                statusTxt := this._GetItemStatusText("HS", hs.trigger, effCat)
                if (q != "" && !InStr(StrLower("hs " hs.trigger " " effCat " " statusTxt), q))
                    continue
                row := {
                    kind: "HS",
                    name: hs.trigger,
                    folder: effCat,
                    key: key,
                    folderDisp: effCat movedTag,
                    status: statusTxt
                }
                this._Rows.Push(row)
                lv.Add(, "HS", row.name, row.folderDisp, row.status)
            }
            this._CountCtrl.Value := this._Rows.Length " tools"
        }

        lv.Opt("+Redraw")

        if (this._Rows.Length > 0) {
            targetRow := 1
            if (selectKey != "") {
                for idx, r in this._Rows {
                    if (r.key == selectKey) {
                        targetRow := idx
                        break
                    }
                }
            }
            lv.Modify(targetRow, "Select Focus Vis")
        }
    }

    static _BuildFolderCounts() {
        counts := Map()
        incPath := (fullPath) => this._IncrementFolderAndAncestors(counts, fullPath)

        for _, cmd in CommandPalette.Commands
            incPath(CommandPalette.GetEffectiveCategory("CMD", cmd.name, cmd.category, "ALL"))
        for _, hs in HotstringEngine.Entries
            incPath(CommandPalette.GetEffectiveCategory("HS", hs.trigger, hs.category, "ALL"))
        return counts
    }

    static _IncrementFolderAndAncestors(counts, fullPath) {
        parts := StrSplit(CommandPalette._NormalizeFolderPath(fullPath), " / ")
        prefix := ""
        for idx, seg in parts {
            prefix .= (idx > 1 ? " / " : "") seg
            counts[prefix] := (counts.Has(prefix) ? counts[prefix] : 0) + 1
        }
    }

    static _BuildOrderedFolderEntries(folderCounts) {
        entries := []

        freqHidden := CommandPalette.IsFolderHidden("★ Frequently Used")
        entries.Push({
            path: "★ Frequently Used",
            key: "SPECIAL|__FREQ__",
            status: freqHidden ? "Hidden" : "Visible",
            countTxt: "auto",
            orderTxt: "Auto (Top)",
            movable: false
        })

        this._AppendChildFoldersRecursive("", 0, folderCounts, entries)
        return entries
    }

    static _AppendChildFoldersRecursive(parentPath, depth, folderCounts, entries) {
        siblings := CommandPalette.GetOrderedSiblingFolders(parentPath, true)
        totalSib := siblings.Length
        for idx, fPath in siblings {
            if CommandPalette.HiddenFolders.Has(fPath)
                statusTxt := "Hidden"
            else if CommandPalette.IsFolderHidden(fPath)
                statusTxt := "Hidden (Parent)"
            else
                statusTxt := "Visible"

            cnt := (fPath == "Open Windows") ? "live" : String(folderCounts.Has(fPath) ? folderCounts[fPath] : 0)
            ordTxt := (depth == 0 ? "#" idx " Root" : "#" idx " Subfolder") " (" idx "/" totalSib ")"

            entries.Push({
                path: fPath,
                key: fPath,
                status: statusTxt,
                countTxt: cnt,
                orderTxt: ordTxt,
                movable: true
            })

            if (fPath != "Open Windows")
                this._AppendChildFoldersRecursive(fPath, depth + 1, folderCounts, entries)
        }
    }

    static _GetItemStatusText(kind, name, effCat) {
        if CommandPalette.IsItemPinned(kind, name)
            return "★ Pinned"
        key := CommandPalette.MakeItemKey(kind, name)
        if CommandPalette.HiddenItems.Has(key)
            return "Hidden"
        if CommandPalette.IsFolderHidden(effCat)
            return "Hidden (Folder)"
        return "Active"
    }

    static _GetSelectedRowObj() {
        if !IsObject(this._ListCtrl) || this._Rows.Length == 0
            return 0
        row := this._ListCtrl.GetNext(0, "Focused")
        if (row < 1 || row > this._Rows.Length)
            return 0
        return this._Rows[row]
    }

    ; --- 3. ACTIONS, PERSISTENCE & MOVE-TO-FOLDER MODAL ---

    static _OnDoubleClickRow() {
        if (this._ViewMode == "FOLDERS")
            this._HandleAction(3)
        else
            this._HandleAction(1)
    }

    static _HandleAction(btnNum) {
        if (this._ViewMode == "MODULES") {
            if (btnNum == 2) {
                this.EnableAllModules(true)
                this._RefreshList()
                Theme.ShowToast("All modules enabled — click 'Apply & Reload'", 1600, Theme.SUCCESS)
                return
            }
            if (btnNum == 3) {
                this.SaveDisabledModules()
                this._Close()
                if IsObject(this.OnRequestReload)
                    this.OnRequestReload.Call()
                return
            }
            if (btnNum == 4) {
                this.SaveDisabledModules()
                Theme.ShowToast("Module settings saved to config/local.json", 1500, Theme.SUCCESS)
                return
            }
            sel := this._GetSelectedRowObj()
            if !IsObject(sel) {
                Theme.ShowToast("Select a module first", 1300, Theme.WARNING)
                return
            }
            nowOff := this.ToggleModule(sel.id, true)
            this._RefreshList(sel.key)
            Theme.ShowToast((nowOff ? "Disabled '" : "Enabled '") sel.name "' — click Apply & Reload", 1700, nowOff ? Theme.WARNING : Theme.SUCCESS)
            return
        }

        if (this._ViewMode == "FOLDERS") {
            if (btnNum == 4) {
                CommandPalette.FolderOrder := []
                CommandPalette.SaveLayoutConfig()
                this._RefreshList()
                Theme.ShowToast("Folder order reset to default", 1500, Theme.ACCENT)
                return
            }
            sel := this._GetSelectedRowObj()
            if !IsObject(sel) {
                Theme.ShowToast("Select a folder first", 1300, Theme.WARNING)
                return
            }
            if (btnNum == 1 || btnNum == 2) {
                if !sel.movable {
                    Theme.ShowToast("★ Frequently Used stays at the top (use Hide/Unhide to toggle)", 1700, Theme.WARNING)
                    return
                }
                delta := (btnNum == 1) ? -1 : 1
                if CommandPalette.MoveFolderInOrder(sel.path, delta, true) {
                    this._RefreshList(sel.key)
                } else {
                    Theme.ShowToast(btnNum == 1 ? "Already first in this group" : "Already last in this group", 1200, Theme.ACCENT)
                }
            } else if (btnNum == 3) {
                nowHidden := CommandPalette.ToggleHideFolder(sel.path, true)
                this._RefreshList(sel.key)
                Theme.ShowToast((nowHidden ? "Hidden folder: " : "Shown folder: ") sel.path, 1400, nowHidden ? Theme.WARNING : Theme.SUCCESS)
            }
            return
        }

        ; ITEMS view
        sel := this._GetSelectedRowObj()
        if !IsObject(sel) {
            Theme.ShowToast("Select a command or hotstring first", 1300, Theme.WARNING)
            return
        }

        if (btnNum == 1) {
            nowPinned := CommandPalette.TogglePinItem(sel.kind, sel.name, true)
            this._RefreshList(sel.key)
            Theme.ShowToast((nowPinned ? "★ Pinned: " : "Unpinned: ") sel.name, 1400, Theme.ACCENT)
        } else if (btnNum == 2) {
            nowHidden := CommandPalette.ToggleHideItem(sel.kind, sel.name, true)
            this._RefreshList(sel.key)
            if (sel.key != "CMD|Command Palette: Configure Layout & Folders...")
                Theme.ShowToast((nowHidden ? "Hidden: " : "Unhidden: ") sel.name, 1400, nowHidden ? Theme.WARNING : Theme.SUCCESS)
        } else if (btnNum == 3) {
            this._PromptMoveItem(sel)
        } else if (btnNum == 4) {
            if !CommandPalette.FolderOverrides.Has(sel.key) {
                Theme.ShowToast("Item is already in its default folder", 1300, Theme.ACCENT)
                return
            }
            CommandPalette.SetItemFolderOverride(sel.kind, sel.name, "", true)
            this._RefreshList(sel.key)
            Theme.ShowToast("Restored default folder for " sel.name, 1400, Theme.SUCCESS)
        }
    }

    static _PromptMoveItem(item) {
        if IsObject(this._MoveGui) {
            try this._MoveGui.Destroy()
            this._MoveGui := 0
        }

        allFolders := this._CollectAllFolderChoices()
        m := Theme.CreateGui("+AlwaysOnTop +Owner" this._Gui.Hwnd, "Move Tool to Folder")
        m.MarginX := 14
        m.MarginY := 12

        m.SetFont("s10 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        m.Add("Text", "xm ym w360", "Move: " item.name)
        m.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        m.Add("Text", "xm y+6 w360", "Pick an existing folder or type a new folder path ('Parent / Sub'):")

        m.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        cb := m.Add("ComboBox", "xm y+8 w360 Background" Theme.BG_SURFACE " c" Theme.TEXT, allFolders)
        cb.Text := item.folder

        m.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        moveBtn   := m.Add("Button", "xm y+12 w110 h28 Default", "Move")
        cancelBtn := m.Add("Button", "x+8 yp w90 h28", "Cancel")

        this._MoveGui := m

        closeMove := (*) => this._CloseMoveModal()
        doMove    := (*) => this._ConfirmMoveItem(item, cb)

        moveBtn.OnEvent("Click",   doMove)
        cancelBtn.OnEvent("Click", closeMove)
        m.OnEvent("Escape",        closeMove)
        m.OnEvent("Close",         closeMove)

        m.Show("AutoSize Hide")
        m.GetPos(, , &mw, &mh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        m.Show("x" (mL + (mR - mL - mw) // 2) " y" (mT + (mB - mT - mh) // 2))
        cb.Focus()
    }

    static _CloseMoveModal() {
        if IsObject(this._MoveGui) {
            try this._MoveGui.Destroy()
            this._MoveGui := 0
        }
    }

    static _ConfirmMoveItem(item, cb) {
        target := Trim(cb.Text)
        if (target == "") {
            Theme.ShowToast("Folder name cannot be empty", 1500, Theme.WARNING)
            return
        }
        CommandPalette.SetItemFolderOverride(item.kind, item.name, target, true)
        this._CloseMoveModal()
        this._RefreshList(item.key)
        Theme.ShowToast("Moved to '" CommandPalette._NormalizeFolderPath(target) "'", 1500, Theme.SUCCESS)
    }

    static _CollectAllFolderChoices() {
        folderSet := Map()
        for _, cmd in CommandPalette.Commands
            this._AddFolderAndParentsToSet(folderSet, CommandPalette.GetEffectiveCategory("CMD", cmd.name, cmd.category, "ALL"))
        for _, hs in HotstringEngine.Entries
            this._AddFolderAndParentsToSet(folderSet, CommandPalette.GetEffectiveCategory("HS", hs.trigger, hs.category, "ALL"))
        for _, fPath in CommandPalette.FolderOverrides
            this._AddFolderAndParentsToSet(folderSet, CommandPalette._NormalizeFolderPath(fPath))

        arr := []
        for fPath, _ in folderSet
            arr.Push(fPath)
        return CommandPalette._SortFolderPathsByRule(arr)
    }

    static _AddFolderAndParentsToSet(folderSet, normPath) {
        parts := StrSplit(CommandPalette._NormalizeFolderPath(normPath), " / ")
        prefix := ""
        for idx, seg in parts {
            prefix .= (idx > 1 ? " / " : "") seg
            folderSet[prefix] := 1
        }
    }

    static _SaveAndOpenPalette() {
        CommandPalette.SaveLayoutConfig()
        this._Close()
        CommandPalette.Open()
    }

    static _ConfirmResetAll() {
        res := MsgBox(
            "Reset all Command Palette customizations (hidden folders/tools, custom folder order, pinned favorites, and moved folders)?",
            "Reset Command Palette Layout",
            "YesNo Icon? 4096"
        )
        if (res == "Yes") {
            CommandPalette.ResetLayoutConfig(true)
            this._RefreshList()
            Theme.ShowToast("Command Palette layout reset to default", 1500, Theme.ACCENT)
        }
    }
}

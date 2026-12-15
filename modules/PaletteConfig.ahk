#Requires AutoHotkey v2.0

; ==============================================================================
; modules/PaletteConfig.ahk — Command Palette Configuration Mode
;
; Sections:
;   1. State, Initialization & Public Opener
;   2. Dashboard List Population (Folders vs. Tools & Commands)
;   3. Folder Ordering, Hide/Unhide, Pin Favorites & Move-to-Folder Modal
; ==============================================================================

class PaletteConfig {
    ; --- 1. STATE & INITIALIZATION ---
    static _Gui        := 0
    static _MoveGui    := 0
    static _ViewMode   := "FOLDERS" ; FOLDERS | ITEMS
    static _SearchCtrl := 0
    static _ListCtrl   := 0
    static _CountCtrl  := 0
    static _InfoCtrl   := 0
    static _BtnFolders := 0
    static _BtnItems   := 0
    static _Act1       := 0
    static _Act2       := 0
    static _Act3       := 0
    static _Act4       := 0
    static _Rows       := []

    static Init() {
        CommandPalette.OnOpenConfig := (*) => this.Open()
        CommandPalette.RegisterCommand(
            "Command Palette: Configure Layout & Folders...",
            (*) => this.Open(),
            "Suite & Settings / Suite Tools",
            "",
            "Hide/unhide folders & tools, reorder folders, pin favorites, or move items to custom folders"
        )
    }

    static Open(initialTab := "FOLDERS") {
        this._ViewMode := (StrUpper(String(initialTab)) == "ITEMS") ? "ITEMS" : "FOLDERS"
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
        this._BtnFolders := g.Add("Button", "xm y+10 w195 h26", "Folders (Order && Hide)")
        this._BtnItems   := g.Add("Button", "x+6 yp w245 h26", "Tools && Commands (Pin / Hide / Move)")

        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        this._SearchCtrl := g.Add("Edit", "x+10 yp w284 h26 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
        try SendMessage(0x1501, 1, StrPtr("Filter folders or tools..."), this._SearchCtrl.Hwnd)

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+10 w740 r14 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["Status", "Folder Path", "Items", "Order"])
        this._ListCtrl := lv

        g.SetFont("s8 c" Theme.TEXT_MUTED, "Segoe UI")
        this._InfoCtrl := g.Add("Text", "xm y+6 w740 c" Theme.TEXT_MUTED, "Changes auto-save to config/local.json. Hide folders/items, reorder folders, pin favorites, or move tools to custom folders.")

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
        this._BtnItems.Text   := (this._ViewMode == "ITEMS"   ? "▸ " : "") "Tools && Commands (Pin / Hide / Move)"

        lv := this._ListCtrl
        lv.Opt("-Redraw")
        lv.Delete()

        if (this._ViewMode == "FOLDERS") {
            this._Act1.Text := "Move Up ↑"
            this._Act2.Text := "Move Down ↓"
            this._Act3.Text := "Hide / Unhide"
            this._Act4.Text := "Reset Folder Order"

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
        } else {
            this._Act1.Text := "★ Pin / Unpin"
            this._Act2.Text := "Hide / Unhide"
            this._Act3.Text := "Move to Folder..."
            this._Act4.Text := "Reset Item Folder"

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

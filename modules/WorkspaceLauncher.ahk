#Requires AutoHotkey v2.0

; ==============================================================================
; modules/WorkspaceLauncher.ahk — Multi-Monitor Workspace Launcher & Capture Setup
;
; Sections:
;   1. State, Initialization & JSON Persistence (gitignored config\workspaces.json)
;   2. Visual Workspace Manager & 1-Click 'Capture Open Windows' Setup GUI
;   3. Multi-Monitor Zone Resolution, Capture & Reuse-or-Launch Window Snapper
; ==============================================================================

class WorkspaceLauncher {
    ; --- 1. STATE, INITIALIZATION & JSON PERSISTENCE ---
    static WorkspacesPath := ""
    static Workspaces     := [] ; Array of Map("name", ..., "presetId", ..., "items", [...])
    static _ManagerGui    := 0

    static Init(workspacesPath := "") {
        this.WorkspacesPath := workspacesPath
        this.LoadFromFile(this.WorkspacesPath)
        this._SyncPaletteCommands()
    }

    static LoadFromFile(filePath) {
        this.Workspaces := []
        if (filePath == "" || !FileExist(filePath))
            return
        try {
            loaded := Json.LoadFile(filePath)
            if (loaded is Map && loaded.Has("workspaces") && loaded["workspaces"] is Array) {
                for _, ws in loaded["workspaces"] {
                    if (ws is Map && ws.Has("name"))
                        this.Workspaces.Push(this._NormalizeWorkspace(ws))
                }
            }
        }
    }

    static SaveToFile(filePath := "") {
        targetPath := (filePath != "") ? filePath : this.WorkspacesPath
        if (targetPath == "")
            return false
        try {
            Json.SaveFile(targetPath, Map("workspaces", this.Workspaces), 2)
            try NotifyInternalFileWrite(targetPath)
            return true
        } catch as err {
            Theme.ShowToast("Failed to save workspaces: " err.Message, 2200, Theme.DANGER)
            return false
        }
    }

    static _NormalizeWorkspace(ws) {
        items := []
        if (ws.Has("items") && ws["items"] is Array) {
            for _, it in ws["items"] {
                if !(it is Map)
                    continue
                normItem := Map(
                    "label",      it.Has("label")      ? String(it["label"])                 : "App",
                    "type",       it.Has("type")       ? String(it["type"])                  : "app",
                    "target",     it.Has("target")     ? String(it["target"])                : "",
                    "process",    it.Has("process")    ? String(it["process"])               : "",
                    "titleMatch", it.Has("titleMatch") ? String(it["titleMatch"])            : "",
                    "monitor",    it.Has("monitor")    ? Max(0, Integer(it["monitor"]))      : 0,
                    "zone",       (it.Has("zone") && it["zone"] != "") ? String(it["zone"])  : "1"
                )
                if (it.Has("rect") && it["rect"] is Map) {
                    r := it["rect"]
                    normItem["rect"] := Map(
                        "x", r.Has("x") ? Float(r["x"]) : 0.0,
                        "y", r.Has("y") ? Float(r["y"]) : 0.0,
                        "w", r.Has("w") ? Float(r["w"]) : 1.0,
                        "h", r.Has("h") ? Float(r["h"]) : 1.0
                    )
                }
                items.Push(normItem)
            }
        }
        presetId := (ws.Has("presetId") && ws["presetId"] != "") ? String(ws["presetId"]) : FancyZones.ActivePresetId
        return Map(
            "name",     Trim(String(ws["name"])),
            "presetId", presetId,
            "items",    items
        )
    }

    static _CloneItem(it) {
        copyIt := Map()
        for k, v in it {
            if (k == "rect" && v is Map) {
                rCopy := Map()
                for rk, rv in v
                    rCopy[rk] := rv
                copyIt[k] := rCopy
            } else {
                copyIt[k] := v
            }
        }
        return copyIt
    }

    static _SyncPaletteCommands() {
        ; Remove stale workspace launch commands so renamed/deleted workspaces stay clean
        idx := CommandPalette.Commands.Length
        while (idx >= 1) {
            if (SubStr(CommandPalette.Commands[idx].name, 1, 18) == "Workspace: Launch ")
                CommandPalette.Commands.RemoveAt(idx)
            idx -= 1
        }

        CommandPalette.RegisterCommand(
            "Workspaces: Setup / Capture Layout...",
            (*) => this.OpenManager(),
            "Windows & Layout / Workspaces",
            "",
            "Capture open windows across monitors or visually assign apps & URLs to zones"
        )

        for _, ws in this.Workspaces {
            presetName := FancyZones.Presets.Has(ws["presetId"]) ? FancyZones.Presets[ws["presetId"]].name : ws["presetId"]
            cnt := ws["items"].Length
            CommandPalette.RegisterCommand(
                "Workspace: Launch " ws["name"],
                this._MakeLaunchCallback(ws["name"]),
                "Windows & Layout / Workspaces",
                "",
                "Launch & snap " cnt " window" (cnt == 1 ? "" : "s") " across monitors (" presetName ")"
            )
        }
    }

    static _MakeLaunchCallback(wsName) {
        return (*) => this.LaunchWorkspace(wsName)
    }

    ; --- 2. VISUAL WORKSPACE MANAGER & 'CAPTURE OPEN WINDOWS' SETUP GUI ---

    static GetMonitorOptions() {
        opts := []
        prim := MonitorGetPrimary()
        Loop MonitorGetCount() {
            MonitorGet(A_Index, &l, &t, &r, &b)
            isPrim := (A_Index == prim)
            opts.Push({
                idx: A_Index,
                label: "Mon " A_Index " (" (r - l) "x" (b - t) ")" (isPrim ? " [Primary]" : "")
            })
        }
        opts.Push({idx: 0, label: "Auto (Current Monitor)"})
        return opts
    }

    static BuildZoneChoices(presetZones) {
        choices := []
        for zi, z in presetZones
            choices.Push({key: String(zi), label: zi ": " z.label})
        choices.Push({key: "full",   label: "Full Screen (100%)"})
        choices.Push({key: "left",   label: "Left Half (50%)"})
        choices.Push({key: "right",  label: "Right Half (50%)"})
        choices.Push({key: "top",    label: "Top Half (50%)"})
        choices.Push({key: "bottom", label: "Bottom Half (50%)"})
        choices.Push({key: "exact",  label: "Exact Captured"})
        return choices
    }

    static FormatZoneLabel(zKey, presetZones) {
        key := StrLower(Trim(String(zKey)))
        switch key {
            case "full":   return "Full Screen"
            case "left":   return "Left Half"
            case "right":  return "Right Half"
            case "top":    return "Top Half"
            case "bottom": return "Bottom Half"
            case "exact":  return "Exact Captured"
        }
        if IsInteger(key) && (presetZones is Array) && presetZones.Length > 0 {
            idx := Max(1, Min(presetZones.Length, Integer(key)))
            return idx ": " presetZones[idx].label
        }
        return String(zKey)
    }

    static ResolveItemRect(item, presetZones) {
        zKey := (item is Map && item.Has("zone")) ? StrLower(Trim(String(item["zone"]))) : "1"
        switch zKey {
            case "full":   return {x: 0.0, y: 0.0, w: 1.0, h: 1.0}
            case "left":   return {x: 0.0, y: 0.0, w: 0.5, h: 1.0}
            case "right":  return {x: 0.5, y: 0.0, w: 0.5, h: 1.0}
            case "top":    return {x: 0.0, y: 0.0, w: 1.0, h: 0.5}
            case "bottom": return {x: 0.0, y: 0.5, w: 1.0, h: 0.5}
            case "exact":
                if (item.Has("rect") && item["rect"] is Map) {
                    r := item["rect"]
                    return {
                        x: r.Has("x") ? Float(r["x"]) : 0.0,
                        y: r.Has("y") ? Float(r["y"]) : 0.0,
                        w: r.Has("w") ? Float(r["w"]) : 1.0,
                        h: r.Has("h") ? Float(r["h"]) : 1.0
                    }
                }
                return {x: 0.0, y: 0.0, w: 1.0, h: 1.0}
        }
        if IsInteger(zKey) && (presetZones is Array) && presetZones.Length > 0 {
            idx := Max(1, Min(presetZones.Length, Integer(zKey)))
            z := presetZones[idx]
            return {x: z.x, y: z.y, w: z.w, h: z.h}
        }
        return {x: 0.0, y: 0.0, w: 1.0, h: 1.0}
    }

    static OpenManager(*) {
        if IsObject(this._ManagerGui) {
            try this._ManagerGui.Destroy()
            this._ManagerGui := 0
        }

        g := Theme.CreateGui("+AlwaysOnTop +ToolWindow", "Workspace Layout Manager")
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "w640", "Workspace Layout Manager  •  Setup & Launcher")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+2 w640", "Supports multiple displays of different sizes — captures monitor + zone/layout automatically.")

        ; Row 1: Saved Workspace Selector + Delete + Launch Now
        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        g.Add("Text", "xm y+10", "Load Saved Workspace:")
        wsDrop := g.Add("DropDownList", "xm y+3 w370 Background" Theme.BG_SURFACE " c" Theme.TEXT)
        delWsBtn    := g.Add("Button", "x+8 yp-1 w110 h26 -Tabstop Disabled", "Delete Layout")
        launchWsBtn := g.Add("Button", "x+8 yp w144 h26 -Tabstop", "Launch Now")

        ; Row 2: Workspace Name & FancyZones Preset
        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        g.Add("Text", "xm y+10 w300", "Workspace Name:")
        g.Add("Text", "x+14 yp w326", "FancyZones Preset (optional layout):")

        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        nameEdit := g.Add("Edit", "xm y+3 w300 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")

        presetLabels := []
        presetIds := []
        defaultPresetIdx := 1
        for idx, pid in FancyZones.PresetOrder {
            presetIds.Push(pid)
            presetLabels.Push(FancyZones.Presets[pid].name)
            if (pid == FancyZones.ActivePresetId)
                defaultPresetIdx := idx
        }
        presetDrop := g.Add("DropDownList", "x+14 yp w326 Background" Theme.BG_SURFACE " c" Theme.TEXT " Choose" defaultPresetIdx, presetLabels)

        ; Row 3: Setup Phase Buttons
        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        captureBtn := g.Add("Button", "xm y+12 w210 h30 -Tabstop", "Capture Open Windows")
        addItemBtn := g.Add("Button", "x+8 yp w165 h30 -Tabstop", "+ Add App / URL")
        previewBtn := g.Add("Button", "x+8 yp w140 h30 -Tabstop", "Preview Zones")

        ; Items ListView (Multi-Monitor columns)
        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+10 w640 r10 -Multi +LV0x10000 Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200", ["Monitor", "Zone / Layout", "Label", "Type", "Target / App"])
        lv.ModifyCol(1, 78)
        lv.ModifyCol(2, 125)
        lv.ModifyCol(3, 145)
        lv.ModifyCol(4, 48)
        lv.ModifyCol(5, 224)

        ; Row 4: Inline Monitor + Zone Assignment & Row Removal
        monOpts := this.GetMonitorOptions()
        monLabels := []
        for _, mo in monOpts
            monLabels.Push(mo.label)

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        g.Add("Text", "xm y+10", "Monitor:")
        monAssignDrop  := g.Add("DropDownList", "x+6 yp-3 w175 -Tabstop Background" Theme.BG_SURFACE " c" Theme.TEXT " Choose1", monLabels)
        g.Add("Text", "x+10 yp+3", "Zone:")
        zoneAssignDrop := g.Add("DropDownList", "x+6 yp-3 w175 -Tabstop Background" Theme.BG_SURFACE " c" Theme.TEXT)
        assignBtn      := g.Add("Button", "x+8 yp-1 w80 h26 -Tabstop", "Apply")
        removeRowBtn   := g.Add("Button", "x+6 yp w86 h26 -Tabstop", "Remove")

        ; Bottom Action Bar
        saveBtn       := g.Add("Button", "xm y+14 w150 h32 Default", "Save Workspace")
        saveLaunchBtn := g.Add("Button", "x+8 yp w150 h32 -Tabstop", "Save && Launch")
        closeBtn      := g.Add("Button", "x+8 yp w110 h32 -Tabstop", "Close")

        state := {
            items: [],
            editingIdx: 0,
            zoneChoices: []
        }

        GetSelectedPresetId() {
            idx := presetDrop.Value
            return (idx >= 1 && idx <= presetIds.Length) ? presetIds[idx] : FancyZones.ActivePresetId
        }

        GetPresetZones(pid) {
            return FancyZones.Presets.Has(pid) ? FancyZones.Presets[pid].zones : FancyZones.Zones
        }

        RefreshZoneAssignDrop() {
            pid := GetSelectedPresetId()
            state.zoneChoices := this.BuildZoneChoices(GetPresetZones(pid))
            zLabels := []
            for _, zc in state.zoneChoices
                zLabels.Push(zc.label)
            zoneAssignDrop.Delete()
            if (zLabels.Length > 0) {
                zoneAssignDrop.Add(zLabels)
                zoneAssignDrop.Choose(1)
            }
        }

        RefreshItemsList() {
            pid := GetSelectedPresetId()
            zones := GetPresetZones(pid)
            lv.Opt("-Redraw")
            lv.Delete()
            for _, it in state.items {
                mIdx := it.Has("monitor") ? Integer(it["monitor"]) : 0
                monTxt := (mIdx >= 1) ? ("Mon " mIdx) : "Auto"
                zTxt := this.FormatZoneLabel(it["zone"], zones)
                lv.Add(, monTxt, zTxt, it["label"], StrUpper(it["type"]), it["target"])
            }
            lv.Opt("+Redraw")
            if (state.items.Length > 0)
                lv.Modify(1, "Select Focus Vis")
        }

        SyncInlineDropdownsToRow(row) {
            if (row < 1 || row > state.items.Length)
                return
            it := state.items[row]
            mIdx := it.Has("monitor") ? Integer(it["monitor"]) : 0
            for i, mo in monOpts {
                if (mo.idx == mIdx) {
                    monAssignDrop.Choose(i)
                    break
                }
            }
            zKey := StrLower(String(it["zone"]))
            for i, zc in state.zoneChoices {
                if (zc.key == zKey) {
                    zoneAssignDrop.Choose(i)
                    break
                }
            }
        }

        RefreshWorkspaceDrop(selectName := "") {
            opts := ["<New Workspace>"]
            chosen := 1
            for idx, ws in this.Workspaces {
                opts.Push(ws["name"] " (" ws["items"].Length " windows)")
                if (selectName != "" && ws["name"] == selectName)
                    chosen := idx + 1
            }
            wsDrop.Delete()
            wsDrop.Add(opts)
            wsDrop.Choose(chosen)
        }

        LoadWorkspaceIntoForm(idx) {
            if (idx <= 1 || idx - 1 > this.Workspaces.Length) {
                state.editingIdx := 0
                state.items := []
                nameEdit.Value := ""
                delWsBtn.Opt("+Disabled")
                RefreshItemsList()
                return
            }
            wsIdx := idx - 1
            ws := this.Workspaces[wsIdx]
            state.editingIdx := wsIdx
            nameEdit.Value := ws["name"]
            for pIdx, pid in presetIds {
                if (pid == ws["presetId"]) {
                    presetDrop.Choose(pIdx)
                    break
                }
            }
            RefreshZoneAssignDrop()
            state.items := []
            for _, it in ws["items"]
                state.items.Push(this._CloneItem(it))
            delWsBtn.Opt("-Disabled")
            RefreshItemsList()
            if (state.items.Length > 0)
                SyncInlineDropdownsToRow(1)
        }

        CaptureOpenWindows() {
            pid := GetSelectedPresetId()
            captured := this.CaptureCurrentWindows(pid, g.Hwnd)
            if (captured.Length == 0) {
                Theme.ShowToast("No open app windows found to capture", 1600, Theme.WARNING)
                return
            }
            state.items := captured
            if (Trim(nameEdit.Value) == "")
                nameEdit.Value := "Workday Layout"
            RefreshItemsList()
            SyncInlineDropdownsToRow(1)
            Theme.ShowToast("Captured " captured.Length " open window(s) across displays!", 1800, Theme.SUCCESS)
        }

        OpenAddItemDialog(editRow := 0) {
            pid := GetSelectedPresetId()
            zChoices := this.BuildZoneChoices(GetPresetZones(pid))
            zLabels := []
            for _, zc in zChoices
                zLabels.Push(zc.label)

            existing := (editRow >= 1 && editRow <= state.items.Length) ? state.items[editRow] : 0

            dlg := Theme.CreateGui("+AlwaysOnTop +ToolWindow +Owner" g.Hwnd, IsObject(existing) ? "Edit Workspace Item" : "Add App / URL to Workspace")
            dlg.MarginX := 16
            dlg.MarginY := 12

            dlg.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
            dlg.Add("Text", "xm", "Label (e.g. Browser, Mail, VS Code):")
            dlg.SetFont("s10 c" Theme.TEXT, "Segoe UI")
            lblEdit := dlg.Add("Edit", "xm y+3 w380 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", IsObject(existing) ? existing["label"] : "")

            dlg.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
            dlg.Add("Text", "xm y+10", "Target (URL starting with https:// or full .exe path):")
            dlg.SetFont("s10 c" Theme.TEXT, "Segoe UI")
            tgtEdit := dlg.Add("Edit", "xm y+3 w292 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", IsObject(existing) ? existing["target"] : "")
            browseBtn := dlg.Add("Button", "x+6 yp-1 w82 h26 -Tabstop", "Browse...")

            dlg.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
            dlg.Add("Text", "xm y+10 w185", "Target Monitor:")
            dlg.Add("Text", "x+10 yp w185", "Zone / Layout:")

            defMonChoose := 1
            if IsObject(existing) {
                exMon := existing.Has("monitor") ? Integer(existing["monitor"]) : 0
                for mi, mo in monOpts {
                    if (mo.idx == exMon) {
                        defMonChoose := mi
                        break
                    }
                }
            }
            defZoneChoose := 1
            if IsObject(existing) {
                exZ := StrLower(String(existing["zone"]))
                for zi, zc in zChoices {
                    if (zc.key == exZ) {
                        defZoneChoose := zi
                        break
                    }
                }
            }

            dlg.SetFont("s10 c" Theme.TEXT, "Segoe UI")
            mDrop := dlg.Add("DropDownList", "xm y+3 w185 Background" Theme.BG_SURFACE " c" Theme.TEXT " Choose" defMonChoose, monLabels)
            zDrop := dlg.Add("DropDownList", "x+10 yp w185 Background" Theme.BG_SURFACE " c" Theme.TEXT " Choose" defZoneChoose, zLabels)

            dlg.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
            dlg.Add("Text", "xm y+10", "Window Title Keyword (optional — distinguishes multiple windows):")
            dlg.SetFont("s10 c" Theme.TEXT, "Segoe UI")
            tmEdit := dlg.Add("Edit", "xm y+3 w380 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", IsObject(existing) ? existing["titleMatch"] : "")

            okBtn     := dlg.Add("Button", "xm y+14 w185 h30 Default", IsObject(existing) ? "Update Item" : "Add Item")
            cancelBtn := dlg.Add("Button", "x+10 yp w185 h30", "Cancel")

            browseBtn.OnEvent("Click", (*) => (
                picked := FileSelect(3, A_ProgramFiles, "Select Application (.exe)", "Applications (*.exe)"),
                (picked != "" ? tgtEdit.Value := picked : "")
            ))
            okBtn.OnEvent("Click", (*) => SaveDlgItem())
            cancelBtn.OnEvent("Click", (*) => dlg.Destroy())
            dlg.OnEvent("Escape", (*) => dlg.Destroy())
            dlg.OnEvent("Close",  (*) => dlg.Destroy())

            dlg.Show("Center")
            lblEdit.Focus()

            SaveDlgItem() {
                tgt := Trim(tgtEdit.Value)
                if (tgt == "") {
                    Theme.ShowToast("Enter a URL or application path", 1400, Theme.WARNING)
                    return
                }
                lbl := Trim(lblEdit.Value)
                isUrl := (tgt ~= "i)^https?://") > 0
                if (lbl == "")
                    lbl := isUrl ? RegExReplace(tgt, "i)^https?://([^/]+).*$", "$1") : RegExReplace(tgt, "^.*\\", "")

                procName := ""
                if !isUrl && RegExMatch(tgt, "i)([^\\/:*?\x22<>|]+\.exe)$", &pm)
                    procName := pm[1]

                chosenMonIdx := monOpts[Max(1, mDrop.Value)].idx
                chosenZKey := zChoices[Max(1, zDrop.Value)].key

                newItem := Map(
                    "label",      lbl,
                    "type",       isUrl ? "url" : "app",
                    "target",     tgt,
                    "process",    procName,
                    "titleMatch", Trim(tmEdit.Value),
                    "monitor",    chosenMonIdx,
                    "zone",       chosenZKey
                )
                if (IsObject(existing) && existing.Has("rect"))
                    newItem["rect"] := existing["rect"]

                if (IsObject(existing) && editRow >= 1)
                    state.items[editRow] := newItem
                else
                    state.items.Push(newItem)

                dlg.Destroy()
                RefreshItemsList()
            }
        }

        ApplyInlineMonitorAndZone() {
            row := lv.GetNext(0, "Focused")
            if (row < 1 || row > state.items.Length)
                return
            state.items[row]["monitor"] := monOpts[Max(1, monAssignDrop.Value)].idx
            state.items[row]["zone"] := state.zoneChoices[Max(1, zoneAssignDrop.Value)].key
            RefreshItemsList()
            lv.Modify(row, "Select Focus Vis")
        }

        RemoveSelectedRow() {
            row := lv.GetNext(0, "Focused")
            if (row < 1 || row > state.items.Length)
                return
            state.items.RemoveAt(row)
            RefreshItemsList()
        }

        SaveCurrentWorkspace(andLaunch := false) {
            wsName := Trim(nameEdit.Value)
            if (wsName == "") {
                Theme.ShowToast("Enter a Workspace Name first", 1500, Theme.WARNING)
                return
            }
            if (state.items.Length == 0) {
                Theme.ShowToast("Capture or add at least one app/URL first", 1600, Theme.WARNING)
                return
            }

            wsObj := this._NormalizeWorkspace(Map(
                "name", wsName,
                "presetId", GetSelectedPresetId(),
                "items", state.items
            ))

            targetIdx := state.editingIdx
            if (targetIdx < 1 || targetIdx > this.Workspaces.Length) {
                for i, existingWs in this.Workspaces {
                    if (StrLower(existingWs["name"]) == StrLower(wsName)) {
                        targetIdx := i
                        break
                    }
                }
            }
            if (targetIdx >= 1 && targetIdx <= this.Workspaces.Length)
                this.Workspaces[targetIdx] := wsObj
            else {
                this.Workspaces.Push(wsObj)
                targetIdx := this.Workspaces.Length
            }
            state.editingIdx := targetIdx

            if this.SaveToFile() {
                this._SyncPaletteCommands()
                RefreshWorkspaceDrop(wsName)
                delWsBtn.Opt("-Disabled")
                Theme.ShowToast("Saved workspace: " wsName, 1600, Theme.SUCCESS)
                if andLaunch {
                    g.Destroy()
                    this._ManagerGui := 0
                    this.LaunchWorkspace(wsObj)
                }
            }
        }

        DeleteSelectedWorkspace() {
            if (state.editingIdx < 1 || state.editingIdx > this.Workspaces.Length)
                return
            wsName := this.Workspaces[state.editingIdx]["name"]
            res := MsgBox("Delete saved workspace '" wsName "'?", "Delete Workspace", "YesNo Icon? 4096")
            if (res == "No")
                return
            this.Workspaces.RemoveAt(state.editingIdx)
            this.SaveToFile()
            this._SyncPaletteCommands()
            RefreshWorkspaceDrop()
            LoadWorkspaceIntoForm(1)
            Theme.ShowToast("Deleted workspace: " wsName, 1400)
        }

        LaunchFromManager() {
            if (state.items.Length == 0) {
                Theme.ShowToast("No windows or apps to launch", 1400, Theme.WARNING)
                return
            }
            wsTmp := this._NormalizeWorkspace(Map(
                "name", Trim(nameEdit.Value) != "" ? Trim(nameEdit.Value) : "Preview",
                "presetId", GetSelectedPresetId(),
                "items", state.items
            ))
            g.Destroy()
            this._ManagerGui := 0
            this.LaunchWorkspace(wsTmp)
        }

        PreviewPresetZones() {
            pid := GetSelectedPresetId()
            if (pid != FancyZones.ActivePresetId)
                FancyZones.SetPreset(pid, false, false)
            FancyZones.PreviewZones(1200)
        }

        ; Wire Events
        wsDrop.OnEvent("Change",       (*) => LoadWorkspaceIntoForm(wsDrop.Value))
        presetDrop.OnEvent("Change",   (*) => (RefreshZoneAssignDrop(), RefreshItemsList()))
        captureBtn.OnEvent("Click",    (*) => CaptureOpenWindows())
        addItemBtn.OnEvent("Click",    (*) => OpenAddItemDialog(0))
        previewBtn.OnEvent("Click",    (*) => PreviewPresetZones())
        lv.OnEvent("Click",            (*) => SyncInlineDropdownsToRow(lv.GetNext(0, "Focused")))
        lv.OnEvent("ItemFocus",        (*) => SyncInlineDropdownsToRow(lv.GetNext(0, "Focused")))
        lv.OnEvent("DoubleClick",      (*) => (r := lv.GetNext(0, "Focused"), (r >= 1 ? OpenAddItemDialog(r) : "")))
        assignBtn.OnEvent("Click",     (*) => ApplyInlineMonitorAndZone())
        removeRowBtn.OnEvent("Click",  (*) => RemoveSelectedRow())
        saveBtn.OnEvent("Click",       (*) => SaveCurrentWorkspace(false))
        saveLaunchBtn.OnEvent("Click", (*) => SaveCurrentWorkspace(true))
        launchWsBtn.OnEvent("Click",   (*) => LaunchFromManager())
        delWsBtn.OnEvent("Click",      (*) => DeleteSelectedWorkspace())
        closeBtn.OnEvent("Click",      (*) => (g.Destroy(), this._ManagerGui := 0))
        g.OnEvent("Escape",            (*) => (g.Destroy(), this._ManagerGui := 0))
        g.OnEvent("Close",             (*) => (g.Destroy(), this._ManagerGui := 0))

        RefreshZoneAssignDrop()
        RefreshWorkspaceDrop()
        if (this.Workspaces.Length > 0) {
            wsDrop.Choose(2)
            LoadWorkspaceIntoForm(2)
        }

        this._ManagerGui := g
        g.Show("Center")
    }

    ; --- 3. MULTI-MONITOR CAPTURE, LAUNCH & GEOMETRY ZONE DETECTOR ---

    static CaptureCurrentWindows(presetId := "", excludeHwnd := 0) {
        pid := (presetId != "" && FancyZones.Presets.Has(presetId)) ? presetId : FancyZones.ActivePresetId
        zones := FancyZones.Presets.Has(pid) ? FancyZones.Presets[pid].zones : FancyZones.Zones
        if (zones.Length == 0)
            return []

        rawWindows := []
        procCounts := Map()

        for _, hwnd in WinGetList() {
            if (hwnd == excludeHwnd)
                continue
            try {
                if (WinGetMinMax(hwnd) == -1)
                    continue
                cls := WinGetClass(hwnd)
                if (cls ~= "WorkerW|Progman|Shell_TrayWnd|AutoHotkeyGUI")
                    continue
                exStyle := WinGetExStyle(hwnd)
                if (exStyle & 0x80) || (exStyle & 0x20)
                    continue
                title := Trim(WinGetTitle(hwnd))
                if (title == "")
                    continue
                cloaked := 0
                DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "int", 14, "int*", &cloaked, "int", 4)
                if cloaked
                    continue

                procName := WinGetProcessName(hwnd)
                procPath := procName
                try procPath := WinGetProcessPath(hwnd)

                WinGetPos(&wx, &wy, &ww, &wh, hwnd)
                if (ww < 120 || wh < 80)
                    continue

                cx := wx + (ww // 2)
                cy := wy + (wh // 2)
                mon := Theme.GetMonitorAt(cx, cy)
                MonitorGetWorkArea(mon, &mL, &mT, &mR, &mB)
                mW := Max(1, mR - mL)
                mH := Max(1, mB - mT)

                rx := Max(0.0, Min(1.0, (wx - mL) / mW))
                ry := Max(0.0, Min(1.0, (wy - mT) / mH))
                rw := Max(0.05, Min(1.0, ww / mW))
                rh := Max(0.05, Min(1.0, wh / mH))
                nx := Max(0.0, Min(1.0, (cx - mL) / mW))
                ny := Max(0.0, Min(1.0, (cy - mT) / mH))

                ; Auto-classify layout cleanly even on secondary monitors of different sizes/aspect ratios
                if (rw >= 0.88 && rh >= 0.88) {
                    zKey := "full"
                } else if ((mW / mH) < 2.2) {
                    if (rx < 0.08 && rw >= 0.42 && rw <= 0.58 && rh >= 0.85)
                        zKey := "left"
                    else if (rx >= 0.42 && rw >= 0.42 && rw <= 0.58 && rh >= 0.85)
                        zKey := "right"
                    else if (ry < 0.08 && rh >= 0.42 && rh <= 0.58 && rw >= 0.85)
                        zKey := "top"
                    else if (ry >= 0.42 && rh >= 0.42 && rh <= 0.58 && rw >= 0.85)
                        zKey := "bottom"
                    else
                        zKey := "exact"
                } else {
                    zKey := String(this.DetectZoneForPoint(nx, ny, zones))
                }

                lowProc := StrLower(procName)
                procCounts[lowProc] := procCounts.Has(lowProc) ? (procCounts[lowProc] + 1) : 1

                rawWindows.Push({
                    mon: mon,
                    zone: zKey,
                    rect: Map("x", Round(rx, 4), "y", Round(ry, 4), "w", Round(rw, 4), "h", Round(rh, 4)),
                    title: title,
                    procName: procName,
                    lowProc: lowProc,
                    procPath: procPath
                })
            }
        }

        items := []
        for _, w in rawWindows {
            appShort := RegExReplace(w.procName, "i)\.exe$", "")
            titleKw := ""
            if (procCounts[w.lowProc] > 1) {
                shortT := (StrLen(w.title) > 28) ? SubStr(w.title, 1, 28) : w.title
                titleKw := shortT
            }
            dispTitle := (StrLen(w.title) > 34) ? (SubStr(w.title, 1, 31) "...") : w.title
            items.Push(Map(
                "label",      appShort " — " dispTitle,
                "type",       "app",
                "target",     w.procPath,
                "process",    w.procName,
                "titleMatch", titleKw,
                "monitor",    w.mon,
                "zone",       w.zone,
                "rect",       w.rect
            ))
        }
        return items
    }

    static DetectZoneForPoint(nx, ny, presetZones) {
        if !(presetZones is Array) || (presetZones.Length == 0)
            return 1

        bestIdx := 0
        smallestArea := 999.0
        for idx, z in presetZones {
            if (nx >= z.x && nx <= (z.x + z.w) && ny >= z.y && ny <= (z.y + z.h)) {
                area := z.w * z.h
                if (area < smallestArea) {
                    smallestArea := area
                    bestIdx := idx
                }
            }
        }
        if (bestIdx > 0)
            return bestIdx

        ; Fallback: nearest zone center
        bestDist := 999999.0
        bestIdx := 1
        for idx, z in presetZones {
            dx := nx - (z.x + z.w / 2)
            dy := ny - (z.y + z.h / 2)
            dist := (dx * dx) + (dy * dy)
            if (dist < bestDist) {
                bestDist := dist
                bestIdx := idx
            }
        }
        return bestIdx
    }

    static LaunchWorkspace(wsNameOrObj) {
        ws := ""
        if (wsNameOrObj is Map) {
            ws := wsNameOrObj
        } else {
            targetName := StrLower(Trim(String(wsNameOrObj)))
            for _, candidate in this.Workspaces {
                if (StrLower(candidate["name"]) == targetName) {
                    ws := candidate
                    break
                }
            }
        }
        if !(ws is Map) {
            Theme.ShowToast("Workspace not found", 1600, Theme.WARNING)
            return
        }

        presetId := ws.Has("presetId") ? String(ws["presetId"]) : ""
        if (presetId != "" && presetId != FancyZones.ActivePresetId && FancyZones.Presets.Has(presetId))
            FancyZones.SetPreset(presetId, false, false)

        targetZones := (presetId != "" && FancyZones.Presets.Has(presetId))
            ? FancyZones.Presets[presetId].zones
            : FancyZones.Zones

        usedHwnds := Map()
        snapped := 0

        for _, it in ws["items"] {
            rect   := this.ResolveItemRect(it, targetZones)
            monIdx := it.Has("monitor") ? Integer(it["monitor"]) : 0
            tgt    := it.Has("target") ? String(it["target"]) : ""
            itType := it.Has("type") ? String(it["type"]) : "app"
            proc   := it.Has("process") ? String(it["process"]) : ""
            tMatch := it.Has("titleMatch") ? String(it["titleMatch"]) : ""

            if (proc == "" && itType == "app" && RegExMatch(tgt, "i)([^\\/:*?\x22<>|]+\.exe)$", &pm))
                proc := pm[1]

            hwnd := this._FindReusableWindow(itType, proc, tMatch, usedHwnds)
            if hwnd {
                try {
                    if (WinGetMinMax("ahk_id " hwnd) == -1)
                        WinRestore("ahk_id " hwnd)
                    FancyZones.SnapToRect(rect.x, rect.y, rect.w, rect.h, "ahk_id " hwnd, monIdx)
                    usedHwnds[hwnd] := true
                    snapped++
                }
                continue
            }

            if (tgt == "")
                continue

            ; Launch and wait up to 4.5s for the newly opened window
            beforeHwnds := Map()
            for _, h in WinGetList()
                beforeHwnds[h] := true

            try {
                Run(tgt)
            } catch {
                continue
            }

            foundNew := 0
            Loop 30 {
                Sleep(150)
                foundNew := this._FindNewWindow(beforeHwnds, usedHwnds, itType == "app" ? proc : "")
                if foundNew
                    break
            }

            ; Fallback if URL opened inside an existing unclaimed browser window
            if (!foundNew && itType == "url") {
                try {
                    act := WinGetID("A")
                    if (act && !usedHwnds.Has(act) && !(WinGetClass("ahk_id " act) ~= "WorkerW|Progman|Shell_TrayWnd|AutoHotkeyGUI"))
                        foundNew := act
                }
            }

            if foundNew {
                try {
                    if (WinGetMinMax("ahk_id " foundNew) == -1)
                        WinRestore("ahk_id " foundNew)
                    FancyZones.SnapToRect(rect.x, rect.y, rect.w, rect.h, "ahk_id " foundNew, monIdx)
                    usedHwnds[foundNew] := true
                    snapped++
                }
            }
        }

        Theme.ShowToast("Workspace '" ws["name"] "' ready (" snapped " snapped)", 2000, Theme.SUCCESS)
    }

    static _FindReusableWindow(itType, procName, titleMatch, usedHwnds) {
        if (itType == "url" && titleMatch == "")
            return 0
        lowProc := StrLower(procName)
        lowMatch := StrLower(titleMatch)

        for _, hwnd in WinGetList() {
            if usedHwnds.Has(hwnd)
                continue
            try {
                cls := WinGetClass(hwnd)
                if (cls ~= "WorkerW|Progman|Shell_TrayWnd|AutoHotkeyGUI")
                    continue
                exStyle := WinGetExStyle(hwnd)
                if (exStyle & 0x80) || (exStyle & 0x20)
                    continue
                title := Trim(WinGetTitle(hwnd))
                if (title == "")
                    continue
                cloaked := 0
                DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "int", 14, "int*", &cloaked, "int", 4)
                if cloaked
                    continue

                if (itType == "app" && lowProc != "") {
                    p := StrLower(WinGetProcessName(hwnd))
                    if (p != lowProc)
                        continue
                }
                if (lowMatch != "" && !InStr(StrLower(title), lowMatch))
                    continue

                return hwnd
            }
        }
        return 0
    }

    static _FindNewWindow(beforeHwnds, usedHwnds, expectedProc := "") {
        lowExpected := StrLower(expectedProc)
        for _, hwnd in WinGetList() {
            if (beforeHwnds.Has(hwnd) || usedHwnds.Has(hwnd))
                continue
            try {
                cls := WinGetClass(hwnd)
                if (cls ~= "WorkerW|Progman|Shell_TrayWnd|AutoHotkeyGUI")
                    continue
                exStyle := WinGetExStyle(hwnd)
                if (exStyle & 0x80) || (exStyle & 0x20)
                    continue
                if (Trim(WinGetTitle(hwnd)) == "")
                    continue
                cloaked := 0
                DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "int", 14, "int*", &cloaked, "int", 4)
                if cloaked
                    continue
                if (lowExpected != "" && StrLower(WinGetProcessName(hwnd)) != lowExpected)
                    continue
                return hwnd
            }
        }
        return 0
    }
}

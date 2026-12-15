#Requires AutoHotkey v2.0

; ==============================================================================
; modules/FolderBookmarks.ahk — Pinned Project & Favorite Folder Launcher
;
; Sections:
;   1. Initialization & Dynamic Palette Sync
;   2. Settings/Local Override Persistence & Folder Open Helpers
;   3. Dark-Themed Launcher & Manager GUI
; ==============================================================================

class FolderBookmarks {
    ; --- 1. INITIALIZATION ---
    static Folders           := [] ; Array of {name, path, expanded, source}
    static ActiveProfile     := "home"
    static LocalSettingsPath := ""
    static SettingsRef       := 0
    static OnOpenVSCode      := 0
    static _Gui              := 0
    static _SearchCtrl       := 0
    static _ListCtrl         := 0
    static _Filtered         := []

    static Init(settingsMap, activeProfile, localSettingsPath := "") {
        this.SettingsRef       := settingsMap
        this.ActiveProfile     := activeProfile
        this.LocalSettingsPath := localSettingsPath
        this.Folders           := this.ParseFoldersFromSettings(settingsMap, activeProfile)

        CommandPalette.RegisterCommand(
            "Pinned Folders: Open in Explorer / VS Code / Terminal...",
            (*) => this.OpenManager(),
            "Bookmarks / Pinned Folders",
            "",
            "Launch or manage favorite project/work folders (Explorer, VS Code, Terminal)"
        )
        this._SyncPaletteCommands()
    }

    static ParseFoldersFromSettings(settingsMap, activeProfile) {
        out := []
        seen := Map()
        if !(settingsMap is Map) || !settingsMap.Has("pinnedFolders") || !(settingsMap["pinnedFolders"] is Map)
            return out

        pf := settingsMap["pinnedFolders"]
        for _, section in ["shared", activeProfile] {
            if (!pf.Has(section) || !(pf[section] is Array))
                continue
            for _, item in pf[section] {
                if !(item is Map) || !item.Has("name") || !item.Has("path")
                    continue
                name := Trim(String(item["name"]))
                rawPath := Trim(String(item["path"]))
                expanded := RTrim(Theme.ExpandEnvVars(rawPath), "\")
                if (name == "" || expanded == "")
                    continue
                k := StrLower(name)
                if seen.Has(k) {
                    out[seen[k]] := {name: name, path: rawPath, expanded: expanded, source: section}
                } else {
                    out.Push({name: name, path: rawPath, expanded: expanded, source: section})
                    seen[k] := out.Length
                }
            }
        }
        return out
    }

    static _SyncPaletteCommands() {
        idx := CommandPalette.Commands.Length
        while (idx >= 1) {
            if (SubStr(CommandPalette.Commands[idx].name, 1, 8) == "Folder: ")
                CommandPalette.Commands.RemoveAt(idx)
            idx -= 1
        }

        for _, f in this.Folders {
            CommandPalette.RegisterCommand(
                "Folder: " f.name,
                this._MakeOpenExplorerCb(f.expanded),
                "Bookmarks / Pinned Folders",
                "",
                f.expanded "  (Enter: Explorer | Ctrl+Enter: Copy Path)",
                f.expanded
            )
        }
    }

    static _MakeOpenExplorerCb(folderPath) {
        return (*) => this.OpenInExplorer(folderPath)
    }

    ; --- 2. FOLDER OPEN & LOCAL PERSISTENCE HELPERS ---

    static OpenInExplorer(folderPath) {
        if !DirExist(folderPath) {
            Theme.ShowToast("Folder not found: " folderPath, 1800, Theme.WARNING)
            return false
        }
        try {
            Run('explorer.exe "' folderPath '"')
            return true
        }
        return false
    }

    static OpenInVSCode(folderPath) {
        if !DirExist(folderPath) {
            Theme.ShowToast("Folder not found: " folderPath, 1800, Theme.WARNING)
            return false
        }
        if IsObject(this.OnOpenVSCode) {
            try this.OnOpenVSCode.Call(folderPath)
            return true
        }
        try {
            Run('code.cmd "' folderPath '"', , "Hide")
            return true
        }
        return this.OpenInExplorer(folderPath)
    }

    static OpenInTerminal(folderPath) {
        if !DirExist(folderPath) {
            Theme.ShowToast("Folder not found: " folderPath, 1800, Theme.WARNING)
            return false
        }
        try {
            Run('wt.exe -d "' folderPath '"')
            return true
        } catch {
            try {
                Run('cmd.exe /k cd /d "' folderPath '"')
                return true
            }
        }
        return false
    }

    static SaveProfileFolders(folderArray, localPath, profName) {
        if (localPath == "")
            return false

        localCfg := Map()
        if FileExist(localPath) {
            try {
                loaded := Json.LoadFile(localPath)
                if (loaded is Map)
                    localCfg := loaded
            }
        }

        if (!localCfg.Has("pinnedFolders") || !(localCfg["pinnedFolders"] is Map))
            localCfg["pinnedFolders"] := Map()

        cleanArr := []
        for _, f in folderArray {
            if (f is Map)
                cleanArr.Push(Map("name", String(f["name"]), "path", String(f["path"])))
            else
                cleanArr.Push(Map("name", f.name, "path", f.path))
        }
        localCfg["pinnedFolders"][profName] := cleanArr

        try {
            Json.SaveFile(localPath, localCfg, 2)
            try NotifyInternalFileWrite(localPath)
            return true
        }
        return false
    }

    ; --- 3. LAUNCHER & MANAGER GUI ---

    static OpenManager(*) {
        try UsageTracker.Record("CMD", "Pinned Folders: Open in Explorer / VS Code / Terminal...")
        if IsObject(this._Gui) {
            try {
                this._Gui.Show()
                this._RenderList()
                this._SearchCtrl.Focus()
                return
            }
        }

        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — Pinned Project & Favorite Folders")
        g.MarginX := 14
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w500", "Pinned Project & Favorite Folders  (" StrUpper(this.ActiveProfile) ")")

        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        this._SearchCtrl := g.Add("Edit", "xm y+10 w660 h26 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
        try SendMessage(0x1501, 1, StrPtr("Filter pinned folders..."), this._SearchCtrl.Hwnd)

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+8 w660 r10 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["Name", "Path", "Status"])
        lv.ModifyCol(1, 165)
        lv.ModifyCol(2, 415)
        lv.ModifyCol(3, 56)
        this._ListCtrl := lv

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        expBtn  := g.Add("Button", "xm y+10 w90 h28 Default", "Explorer")
        codeBtn := g.Add("Button", "x+6 yp w85 h28", "VS Code")
        termBtn := g.Add("Button", "x+6 yp w85 h28", "Terminal")
        copyBtn := g.Add("Button", "x+6 yp w85 h28", "Copy Path")
        addBtn  := g.Add("Button", "x+14 yp w95 h28", "+ Add Folder")
        delBtn  := g.Add("Button", "x+6 yp w75 h28", "Remove")
        closeBtn := g.Add("Button", "x+22 yp w80 h28", "Close")

        this._Gui := g

        this._SearchCtrl.OnEvent("Change", (*) => this._RenderList())
        lv.OnEvent("DoubleClick", (*) => this._RunAction("explorer"))
        expBtn.OnEvent("Click",   (*) => this._RunAction("explorer"))
        codeBtn.OnEvent("Click",  (*) => this._RunAction("vscode"))
        termBtn.OnEvent("Click",  (*) => this._RunAction("terminal"))
        copyBtn.OnEvent("Click",  (*) => this._RunAction("copy"))
        addBtn.OnEvent("Click",   (*) => this._AddFolderPrompt())
        delBtn.OnEvent("Click",   (*) => this._RemoveSelected())
        closeBtn.OnEvent("Click", (*) => this.Close())
        g.OnEvent("Escape",       (*) => this.Close())
        g.OnEvent("Close",        (*) => this.Close())

        this._RenderList()

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        g.Show("x" (mL + (mR - mL - gw) // 2) " y" (mT + Max(30, (mB - mT - gh) // 3)))
        this._SearchCtrl.Focus()
    }

    static Close(*) {
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
    }

    static _RenderList() {
        if !IsObject(this._ListCtrl)
            return
        q := StrLower(Trim(this._SearchCtrl.Value))
        this._Filtered := []

        lv := this._ListCtrl
        lv.Opt("-Redraw")
        lv.Delete()
        for _, f in this.Folders {
            if (q != "" && !InStr(StrLower(f.name " " f.expanded), q))
                continue
            status := DirExist(f.expanded) ? "OK" : "Missing"
            this._Filtered.Push(f)
            lv.Add(, f.name, f.expanded, status)
        }
        lv.Opt("+Redraw")

        if (this._Filtered.Length > 0)
            lv.Modify(1, "Select Focus Vis")
    }

    static _RunAction(actionType) {
        if !IsObject(this._ListCtrl) || this._Filtered.Length == 0
            return
        row := this._ListCtrl.GetNext(0, "Focused")
        if (row < 1 || row > this._Filtered.Length)
            return
        f := this._Filtered[row]

        switch actionType {
            case "explorer":
                this.Close()
                this.OpenInExplorer(f.expanded)
            case "vscode":
                this.Close()
                this.OpenInVSCode(f.expanded)
            case "terminal":
                this.Close()
                this.OpenInTerminal(f.expanded)
            case "copy":
                A_Clipboard := f.expanded
                Theme.ShowToast("Copied: " f.expanded, 1400, Theme.SUCCESS)
        }
    }

    static _AddFolderPrompt() {
        chosen := DirSelect("*" A_MyDocuments, 3, "Pick Folder to Pin (" StrUpper(this.ActiveProfile) ")")
        if (chosen == "")
            return
        SplitPath(RTrim(chosen, "\"), &defName)
        ib := InputBox("Enter a short display name for:`n" chosen, "Pin Favorite Folder", "w380 h135", defName)
        if (ib.Result != "OK" || Trim(ib.Value) == "")
            return

        cleanName := Trim(ib.Value)
        this.Folders.Push({name: cleanName, path: chosen, expanded: RTrim(chosen, "\"), source: this.ActiveProfile})
        this._PersistCurrentProfileFolders()
        this._SyncPaletteCommands()
        this._RenderList()
        Theme.ShowToast("Pinned folder: " cleanName, 1400, Theme.SUCCESS)
    }

    static _RemoveSelected() {
        if !IsObject(this._ListCtrl) || this._Filtered.Length == 0
            return
        row := this._ListCtrl.GetNext(0, "Focused")
        if (row < 1 || row > this._Filtered.Length)
            return
        target := this._Filtered[row]
        if (target.source == "shared") {
            Theme.ShowToast("Shared folders live in settings.json; remove profile folders here", 1800, Theme.WARNING)
            return
        }
        idx := this.Folders.Length
        while (idx >= 1) {
            if (this.Folders[idx].name == target.name && this.Folders[idx].source != "shared")
                this.Folders.RemoveAt(idx)
            idx -= 1
        }
        this._PersistCurrentProfileFolders()
        this._SyncPaletteCommands()
        this._RenderList()
    }

    static _PersistCurrentProfileFolders() {
        profList := []
        for _, f in this.Folders {
            if (f.source != "shared")
                profList.Push(f)
        }
        this.SaveProfileFolders(profList, this.LocalSettingsPath, this.ActiveProfile)
    }
}

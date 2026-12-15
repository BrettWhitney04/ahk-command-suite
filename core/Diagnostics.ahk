#Requires AutoHotkey v2.0

; ==============================================================================
; core/Diagnostics.ahk — AHK Crash / Error Logger & Suite Health Check
;
; Sections:
;   1. State, Initialization & OnError Global Hook (PII-Free Bug Reports)
;   2. Crash Log Persistence, AI Bug Report Builder & Log Viewer GUI
;   3. Suite Health Check (JSON Validation, Conflicts, Paths & Summary GUI)
; ==============================================================================

class Diagnostics {
    ; --- 1. STATE & GLOBAL ONERROR HOOK ---
    static LogPath        := ""
    static SuiteDir       := ""
    static ActiveProfile  := "home"
    static SettingsRef    := 0
    static Entries        := []
    static MaxEntries     := 100
    static _HandlingError := false
    static _LogGui        := 0
    static _LogList       := 0
    static _LogPreview    := 0
    static _HealthGui     := 0
    static _HealthList    := 0
    static _HealthPreview := 0
    static _HealthBanner  := 0
    static _HealthResults := []

    static Init(logPath, suiteDir, activeProfile, settingsRef) {
        this.LogPath := (logPath != "") ? Theme.ExpandEnvVars(String(logPath)) : ""
        this.SuiteDir := RTrim(String(suiteDir), "\")
        this.ActiveProfile := activeProfile
        this.SettingsRef := settingsRef
        this._LoadErrors()

        OnError((err, mode) => this.HandleError(err, mode))

        CommandPalette.RegisterCommand(
            "Diagnostics: Crash & Error Log...",
            (*) => this.OpenErrorLogViewer(),
            "Suite & Settings / Diagnostics",
            "",
            "View logged AHK runtime errors and copy a ready-to-paste AI bug report"
        )
        CommandPalette.RegisterCommand(
            "Diagnostics: Copy AI Bug Report",
            (*) => this.CopyAiBugReport(),
            "Suite & Settings / Diagnostics",
            "",
            "Copy recent logged AHK errors & suite environment as Markdown"
        )
        CommandPalette.RegisterCommand(
            "Diagnostics: Suite Health Check",
            (*) => this.OpenHealthCheck(),
            "Suite & Settings / Diagnostics",
            "",
            "Verify JSON configs, hotkey conflicts, duplicate triggers, and configured paths"
        )
    }

    static HandleError(err, mode) {
        if this._HandlingError
            return 0
        this._HandlingError := true
        try {
            whatStr  := ""
            fileStr  := ""
            lineNum  := 0
            msgStr   := ""
            extraStr := ""
            stackStr := ""

            try whatStr  := String(err.What)
            try fileStr  := String(err.File)
            try lineNum  := Integer(err.Line)
            try msgStr   := String(err.Message)
            try extraStr := String(err.Extra)
            try stackStr := String(err.Stack)

            this.RecordManualError(whatStr, fileStr, lineNum, msgStr, stackStr, String(mode), extraStr)
            try Theme.ShowToast("AHK Error logged — open Crash Log to copy report", 2400, Theme.DANGER)
        } finally {
            this._HandlingError := false
        }
        return 1
    }

    ; --- 2. ERROR LOG PERSISTENCE & AI BUG REPORT VIEWER ---

    static RecordManualError(what, filePath, lineNum, message, stack := "", mode := "Return", extra := "") {
        activeApp := ""
        try activeApp := WinGetProcessName("A")

        entry := Map(
            "timestamp",  FormatTime(, "yyyy-MM-dd HH:mm:ss"),
            "mode",       String(mode),
            "profile",    this.ActiveProfile,
            "ahkVersion", A_AhkVersion,
            "osVersion",  A_OSVersion,
            "what",       String(what),
            "file",       this._RelativizePath(String(filePath)),
            "line",       Integer(lineNum),
            "message",    String(message),
            "extra",      String(extra),
            "stack",      this._RelativizePath(String(stack)),
            "activeApp",  activeApp
        )

        this.Entries.InsertAt(1, entry)
        while (this.Entries.Length > this.MaxEntries)
            this.Entries.Pop()

        this._SaveErrors()
        if IsObject(this._LogGui)
            this._RefreshErrorList()
    }

    static _RelativizePath(txt) {
        out := txt
        if (this.SuiteDir != "")
            out := StrReplace(out, this.SuiteDir "\", "")
        return out
    }

    static _LoadErrors() {
        this.Entries := []
        if (this.LogPath == "" || !FileExist(this.LogPath))
            return
        try {
            data := Json.LoadFile(this.LogPath)
            if (data is Map && data.Has("errors") && data["errors"] is Array) {
                for _, item in data["errors"] {
                    if (item is Map)
                        this.Entries.Push(item)
                }
            }
        }
    }

    static _SaveErrors() {
        if (this.LogPath == "")
            return false
        try {
            SplitPath(this.LogPath, , &dir)
            if (dir != "" && !DirExist(dir))
                DirCreate(dir)
            Json.SaveFile(this.LogPath, Map("errors", this.Entries), 2)
            return true
        }
        return false
    }

    static ClearErrorLog(showToast := true) {
        this.Entries := []
        this._SaveErrors()
        if IsObject(this._LogGui)
            this._RefreshErrorList()
        if showToast
            Theme.ShowToast("Crash & error log cleared", 1400, Theme.ACCENT)
    }

    static BuildAiBugReport(maxCount := 10) {
        out := "## AHK Command Suite Bug Report`r`n"
        out .= "- **AHK Version:** " A_AhkVersion "`r`n"
        out .= "- **OS:** " A_OSVersion "`r`n"
        out .= "- **Profile:** " this.ActiveProfile "`r`n"
        out .= "- **Theme:** " Theme.ActivePresetId "`r`n"
        out .= "- **Monitors:** " MonitorGetCount() "`r`n"
        out .= "- **Logged Errors:** " this.Entries.Length "`r`n`r`n"

        if (this.Entries.Length == 0) {
            out .= "_No errors currently logged in config/error_log.json._`r`n"
            return out
        }

        limit := Min(maxCount, this.Entries.Length)
        Loop limit {
            e := this.Entries[A_Index]
            loc := (e.Has("file") ? e["file"] : "?") ":" (e.Has("line") ? e["line"] : "0")
            out .= "### " A_Index ". " (e.Has("timestamp") ? e["timestamp"] : "") " — ``" loc "```r`n"
            out .= "- **Message:** " (e.Has("message") ? e["message"] : "") "`r`n"
            if (e.Has("what") && e["what"] != "")
                out .= "- **What:** " e["what"] "`r`n"
            if (e.Has("extra") && e["extra"] != "")
                out .= "- **Extra:** " e["extra"] "`r`n"
            out .= "- **Mode / App:** " (e.Has("mode") ? e["mode"] : "") " / " (e.Has("activeApp") ? e["activeApp"] : "") "`r`n"
            if (e.Has("stack") && Trim(String(e["stack"])) != "")
                out .= "```````r`n" RTrim(String(e["stack"]), "`r`n") "`r`n```````r`n"
            out .= "`r`n"
        }
        return out
    }

    static CopyAiBugReport(*) {
        A_Clipboard := this.BuildAiBugReport()
        Theme.ShowToast("AI Bug Report copied (" Min(10, this.Entries.Length) " error(s))", 1600, Theme.SUCCESS)
    }

    static OpenErrorLogViewer(*) {
        if IsObject(this._LogGui) {
            try {
                this._LogGui.Show()
                this._RefreshErrorList()
                return
            }
        }

        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — Crash & Error Log")
        g.MarginX := 14
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w500", "AHK Runtime Crash & Error Log")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+4 w710", "Strict privacy: captures stack trace, file, line & active app .exe only (no clipboard or window titles).")

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+10 w710 r10 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["Time", "Location", "Message"])
        lv.ModifyCol(1, 145)
        lv.ModifyCol(2, 235)
        lv.ModifyCol(3, 306)
        this._LogList := lv

        g.SetFont("s9 c" Theme.TEXT_MUTED, "Consolas")
        this._LogPreview := g.Add("Edit", "xm y+8 w710 h140 +ReadOnly +Multi +VScroll Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200")

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        copyBtn  := g.Add("Button", "xm y+10 w165 h28", "Copy AI Bug Report")
        clearBtn := g.Add("Button", "x+8 yp w105 h28", "Clear Log")
        closeBtn := g.Add("Button", "x+352 yp w80 h28", "Close")

        this._LogGui := g

        lv.OnEvent("ItemFocus", (*) => this._UpdateErrorPreview())
        lv.OnEvent("Click",     (*) => this._UpdateErrorPreview())
        copyBtn.OnEvent("Click",  (*) => this.CopyAiBugReport())
        clearBtn.OnEvent("Click", (*) => this.ClearErrorLog(true))
        closeBtn.OnEvent("Click", (*) => this._CloseLogGui())
        g.OnEvent("Escape",       (*) => this._CloseLogGui())
        g.OnEvent("Close",        (*) => this._CloseLogGui())

        this._RefreshErrorList()

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        g.Show("x" (mL + (mR - mL - gw) // 2) " y" (mT + Max(30, (mB - mT - gh) // 3)))
    }

    static _CloseLogGui() {
        if IsObject(this._LogGui) {
            try this._LogGui.Destroy()
            this._LogGui := 0
        }
    }

    static _RefreshErrorList() {
        if !IsObject(this._LogList)
            return
        lv := this._LogList
        lv.Opt("-Redraw")
        lv.Delete()
        for _, e in this.Entries {
            ts  := e.Has("timestamp") ? e["timestamp"] : ""
            loc := (e.Has("file") ? e["file"] : "?") ":" (e.Has("line") ? e["line"] : "0")
            msg := e.Has("message") ? e["message"] : ""
            lv.Add(, ts, loc, msg)
        }
        lv.Opt("+Redraw")

        if (this.Entries.Length > 0) {
            lv.Modify(1, "Select Focus Vis")
            this._UpdateErrorPreview(1)
        } else {
            this._LogPreview.Value := "No runtime errors logged. Everything has run cleanly!"
        }
    }

    static _UpdateErrorPreview(forcedRow := 0) {
        if !IsObject(this._LogList) || !IsObject(this._LogPreview)
            return
        row := forcedRow ? forcedRow : this._LogList.GetNext(0, "Focused")
        if (row < 1 || row > this.Entries.Length)
            return
        e := this.Entries[row]
        txt := "Time:    " (e.Has("timestamp") ? e["timestamp"] : "") "   |   Profile: " (e.Has("profile") ? e["profile"] : "") "`r`n"
        txt .= "Location:" (e.Has("file") ? " " e["file"] : " ?") ":" (e.Has("line") ? e["line"] : "0") "   (" (e.Has("what") ? e["what"] : "") ")`r`n"
        txt .= "App/Mode:" (e.Has("activeApp") ? " " e["activeApp"] : " unknown") "   [" (e.Has("mode") ? e["mode"] : "") "]`r`n"
        txt .= "Message: " (e.Has("message") ? e["message"] : "") "`r`n"
        if (e.Has("extra") && e["extra"] != "")
            txt .= "Extra:   " e["extra"] "`r`n"
        if (e.Has("stack") && e["stack"] != "")
            txt .= "`r`nStack:`r`n" StrReplace(String(e["stack"]), "`n", "`r`n")
        this._LogPreview.Value := txt
    }

    ; --- 3. SUITE HEALTH CHECK & SELF-TEST ---

    static RunHealthCheck() {
        results := []

        ; 1. JSON Config & Hotstring Files
        this._CheckJsonFile(this.SuiteDir "\config\settings.json", "settings.json", results, true)
        this._CheckJsonFile(this.SuiteDir "\config\local.json", "local.json (override)", results, false)
        this._CheckJsonFile(this.SuiteDir "\config\hotstrings\shared.json", "hotstrings/shared.json", results, true)
        this._CheckJsonFile(this.SuiteDir "\config\hotstrings\work.json", "hotstrings/work.json", results, true)
        this._CheckJsonFile(this.SuiteDir "\config\hotstrings\local.json", "hotstrings/local.json", results, false)
        this._CheckJsonFile(this.SuiteDir "\config\workspaces.json", "workspaces.json", results, false)

        ; 2. Duplicate Hotstring Triggers
        trigSeen := Map()
        dups := []
        for _, hs in HotstringEngine.Entries {
            k := StrLower(hs.trigger)
            if trigSeen.Has(k)
                dups.Push(hs.trigger)
            else
                trigSeen[k] := true
        }
        if (dups.Length == 0)
            results.Push({status: "PASS", area: "Hotstring Triggers", detail: HotstringEngine.Entries.Length " loaded triggers, 0 duplicates"})
        else
            results.Push({status: "WARN", area: "Hotstring Triggers", detail: dups.Length " duplicate trigger(s): " this._JoinArray(dups, ", ")})

        ; 3. Live Hotkey Conflicts
        try {
            hkData := HotkeySheet.CollectBindings(this.SettingsRef, this.ActiveProfile)
            if (hkData.conflicts.Length == 0)
                results.Push({status: "PASS", area: "Hotkey Conflicts", detail: hkData.bindings.Length " active bindings, 0 conflicts"})
            else
                results.Push({status: "WARN", area: "Hotkey Conflicts", detail: hkData.conflicts.Length " duplicate binding(s): " this._JoinArray(hkData.conflicts, ", ")})
        } catch as err {
            results.Push({status: "WARN", area: "Hotkey Conflicts", detail: "Could not scan bindings: " err.Message})
        }

        ; 4. Configured Paths
        this._CheckPath(CommandPalette.DocumentsDir, "Documents Search (%)", true, results, false)

        if (this.SettingsRef is Map && this.SettingsRef.Has("suite") && this.SettingsRef["suite"] is Map) {
            vsCmd := this.SettingsRef["suite"].Has("vsCodeCommand") ? String(this.SettingsRef["suite"]["vsCodeCommand"]) : "code"
            vsOk := this._CheckCommandExists(vsCmd) || FileExist(EnvGet("LOCALAPPDATA") "\Programs\Microsoft VS Code\Code.exe")
            results.Push({
                status: vsOk ? "PASS" : "WARN",
                area:   "VS Code CLI",
                detail: vsOk ? ("Found '" vsCmd "' or Code.exe") : ("'" vsCmd "' not found in PATH or default install location")
            })
        }

        if (this.SettingsRef is Map && this.SettingsRef.Has("profiles") && this.SettingsRef["profiles"] is Map && this.SettingsRef["profiles"].Has(this.ActiveProfile)) {
            profCfg := this.SettingsRef["profiles"][this.ActiveProfile]
            if (profCfg is Map) {
                if (this.ActiveProfile == "home" && profCfg.Has("shootsDir") && profCfg["shootsDir"] != "") {
                    sd := Theme.ExpandEnvVars(String(profCfg["shootsDir"]))
                    SplitPath(RTrim(sd, "\"), , &sdParent)
                    this._CheckPath(DirExist(sd) ? sd : sdParent, "Home Shoots Parent Dir", true, results, true)
                }
                if (this.ActiveProfile == "work") {
                    if (profCfg.Has("notepadPlusPlusPath") && profCfg["notepadPlusPlusPath"] != "")
                        this._CheckPath(Theme.ExpandEnvVars(String(profCfg["notepadPlusPlusPath"])), "Notepad++ Path", false, results, true)
                    if (profCfg.Has("downloadsCleanupDir") && profCfg["downloadsCleanupDir"] != "")
                        this._CheckPath(Theme.ExpandEnvVars(String(profCfg["downloadsCleanupDir"])), "Downloads Cleanup Dir", true, results, true)
                    if (profCfg.Has("ticketLogPath") && profCfg["ticketLogPath"] != "") {
                        SplitPath(Theme.ExpandEnvVars(String(profCfg["ticketLogPath"])), , &logDir)
                        this._CheckPath(logDir, "Ticket Log Folder", true, results, true)
                    }
                }
            }
        }

        ; 5. Runtime Summary
        MonitorGetWorkArea(MonitorGetPrimary(), &pL, &pT, &pR, &pB)
        results.Push({
            status: "PASS",
            area:   "Environment & Runtime",
            detail: "Profile=" StrUpper(this.ActiveProfile) " | Theme=" Theme.ActivePresetId " | Monitors=" MonitorGetCount() " (" (pR - pL) "x" (pB - pT) " primary) | Cmds=" CommandPalette.Commands.Length " | LoggedErrors=" this.Entries.Length
        })
        return results
    }

    static _CheckJsonFile(fullPath, label, results, required := true) {
        if !FileExist(fullPath) {
            if required
                results.Push({status: "FAIL", area: "JSON: " label, detail: "Required file missing: " fullPath})
            else
                results.Push({status: "PASS", area: "JSON: " label, detail: "Optional file not present (skipped)"})
            return
        }
        try {
            Json.LoadFile(fullPath)
            results.Push({status: "PASS", area: "JSON: " label, detail: "Valid JSON"})
        } catch as err {
            results.Push({status: "FAIL", area: "JSON: " label, detail: "Invalid JSON: " err.Message})
        }
    }

    static _CheckPath(targetPath, label, isDir, results, warnOnly := true) {
        ok := isDir ? (targetPath != "" && DirExist(targetPath)) : (targetPath != "" && FileExist(targetPath))
        if ok
            results.Push({status: "PASS", area: label, detail: targetPath})
        else
            results.Push({status: warnOnly ? "WARN" : "FAIL", area: label, detail: "Missing: " targetPath})
    }

    static _CheckCommandExists(cmdName) {
        if (cmdName == "")
            return false
        if FileExist(cmdName)
            return true
        try {
            rc := RunWait(A_ComSpec ' /c where "' cmdName '" >nul 2>&1', , "Hide")
            return (rc == 0)
        }
        return false
    }

    static _JoinArray(arr, sep := ", ") {
        out := ""
        for idx, v in arr
            out .= (idx > 1 ? sep : "") v
        return out
    }

    static OpenHealthCheck(*) {
        if IsObject(this._HealthGui) {
            try {
                this._HealthGui.Show()
                this._RefreshHealthCheck()
                return
            }
        }

        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — Suite Health Check")
        g.MarginX := 14
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w360", "Suite Health Check & Self-Test")
        g.SetFont("s10 Bold c" Theme.SUCCESS, "Segoe UI")
        this._HealthBanner := g.Add("Text", "x+10 ym+2 w340 Right c" Theme.SUCCESS, "")

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+10 w710 r12 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["Status", "Check Area", "Details"])
        lv.ModifyCol(1, 68)
        lv.ModifyCol(2, 210)
        lv.ModifyCol(3, 408)
        this._HealthList := lv

        g.SetFont("s9 c" Theme.TEXT_MUTED, "Consolas")
        this._HealthPreview := g.Add("Edit", "xm y+8 w710 h76 +ReadOnly +Multi +VScroll Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200")

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        rerunBtn := g.Add("Button", "xm y+10 w110 h28", "Re-Run")
        copyBtn  := g.Add("Button", "x+8 yp w125 h28", "Copy Report")
        closeBtn := g.Add("Button", "x+387 yp w80 h28", "Close")

        this._HealthGui := g

        lv.OnEvent("ItemFocus", (*) => this._UpdateHealthPreview())
        lv.OnEvent("Click",     (*) => this._UpdateHealthPreview())
        rerunBtn.OnEvent("Click", (*) => this._RefreshHealthCheck())
        copyBtn.OnEvent("Click",  (*) => this._CopyHealthReport())
        closeBtn.OnEvent("Click", (*) => this._CloseHealthGui())
        g.OnEvent("Escape",       (*) => this._CloseHealthGui())
        g.OnEvent("Close",        (*) => this._CloseHealthGui())

        this._RefreshHealthCheck()

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        g.Show("x" (mL + (mR - mL - gw) // 2) " y" (mT + Max(30, (mB - mT - gh) // 3)))
    }

    static _CloseHealthGui() {
        if IsObject(this._HealthGui) {
            try this._HealthGui.Destroy()
            this._HealthGui := 0
        }
    }

    static _RefreshHealthCheck() {
        this._HealthResults := this.RunHealthCheck()
        passCnt := 0, warnCnt := 0, failCnt := 0

        lv := this._HealthList
        lv.Opt("-Redraw")
        lv.Delete()
        for _, r in this._HealthResults {
            if (r.status == "PASS")
                passCnt += 1
            else if (r.status == "WARN")
                warnCnt += 1
            else
                failCnt += 1
            lv.Add(, r.status, r.area, r.detail)
        }
        lv.Opt("+Redraw")

        bannerColor := (failCnt > 0) ? Theme.DANGER : ((warnCnt > 0) ? Theme.WARNING : Theme.SUCCESS)
        this._HealthBanner.Opt("c" bannerColor)
        this._HealthBanner.Value := passCnt " PASS  •  " warnCnt " WARN  •  " failCnt " FAIL"

        if (this._HealthResults.Length > 0) {
            lv.Modify(1, "Select Focus Vis")
            this._UpdateHealthPreview(1)
        }
    }

    static _UpdateHealthPreview(forcedRow := 0) {
        if !IsObject(this._HealthList) || !IsObject(this._HealthPreview)
            return
        row := forcedRow ? forcedRow : this._HealthList.GetNext(0, "Focused")
        if (row >= 1 && row <= this._HealthResults.Length) {
            r := this._HealthResults[row]
            this._HealthPreview.Value := "[" r.status "] " r.area "`r`n" r.detail
        }
    }

    static _CopyHealthReport(*) {
        out := "## AHK Command Suite Health Check (" this.ActiveProfile ")`r`n`r`n"
        for _, r in this._HealthResults
            out .= "- **[" r.status "]** " r.area ": " r.detail "`r`n"
        A_Clipboard := out
        Theme.ShowToast("Health check report copied", 1400, Theme.SUCCESS)
    }
}

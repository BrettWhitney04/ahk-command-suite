#Requires AutoHotkey v2.0

; ==============================================================================
; modules/ProcessKiller.ahk — Quick Process Killer / Unfreeze App (Win+Alt+K)
;
; Sections:
;   1. Protected Process Safety List & Global Shortcuts (Win+Alt+K / Ctrl+Alt+BS)
;   2. Process Enumeration (tasklist CSV + Active Window Title Matching)
;   3. Force-Kill Operations & Searchable GUI
; ==============================================================================

class ProcessKiller {
    ; --- 1. PROTECTED SAFETY LIST & INITIALIZATION ---
    static ProtectedProcesses := Map(
        "system",           1,
        "system idle process", 1,
        "idle",             1,
        "csrss.exe",        1,
        "wininit.exe",      1,
        "winlogon.exe",     1,
        "services.exe",     1,
        "lsass.exe",        1,
        "smss.exe",         1,
        "dwm.exe",          1,
        "svchost.exe",      1,
        "explorer.exe",     1,
        "taskmgr.exe",      1,
        "autohotkey64.exe", 1,
        "autohotkey32.exe", 1,
        "autohotkey.exe",   1
    )

    static _Gui        := 0
    static _SearchCtrl := 0
    static _ListCtrl   := 0
    static _CountCtrl  := 0
    static _AllProcs   := []
    static _Filtered   := []

    static Init() {
        Hotkey("#!k",          (*) => this.Open())
        Hotkey("^!BackSpace",  (*) => this.KillForegroundApp())

        CommandPalette.RegisterCommand(
            "Process Killer: Search & Kill Running App...",
            (*) => this.Open(),
            "Suite & Settings / Suite Tools",
            "Win+Alt+K",
            "Search running processes & windows to force-kill frozen apps safely"
        )
        CommandPalette.RegisterCommand(
            "Process Killer: Force-Kill Hung Foreground App",
            (*) => this.KillForegroundApp(),
            "Suite & Settings / Suite Tools",
            "Ctrl+Alt+BackSpace",
            "Confirm and force-kill the currently focused application"
        )
    }

    static IsProtectedProcess(procName) {
        return this.ProtectedProcesses.Has(StrLower(Trim(String(procName))))
    }

    ; --- 2. PROCESS ENUMERATION (TASKLIST CSV + WINDOW TITLES) ---

    static ListUserProcesses() {
        winTitlesByPid := Map()
        for _, hwnd in WinGetList() {
            try {
                pid := WinGetPID(hwnd)
                title := Trim(WinGetTitle(hwnd))
                if (title != "" && !winTitlesByPid.Has(pid))
                    winTitlesByPid[pid] := title
            }
        }

        tmpCsv := A_Temp "\ahk_proc_list_" A_TickCount ".csv"
        try FileDelete(tmpCsv)
        try RunWait(A_ComSpec ' /c tasklist /FO CSV /NH > "' tmpCsv '"', , "Hide")

        procs := []
        if FileExist(tmpCsv) {
            raw := ""
            try raw := FileRead(tmpCsv, "UTF-8")
            try FileDelete(tmpCsv)

            for _, line in StrSplit(StrReplace(raw, "`r`n", "`n"), "`n") {
                cols := this._ParseCsvLine(line)
                if (cols.Length < 5)
                    continue
                procName := Trim(cols[1])
                if (procName == "" || this.IsProtectedProcess(procName))
                    continue
                pid := 0
                try pid := Integer(Trim(cols[2]))
                if (pid <= 4 || pid == DllCall("GetCurrentProcessId", "uint"))
                    continue
                mem := Trim(cols[5])
                title := winTitlesByPid.Has(pid) ? winTitlesByPid[pid] : ""
                procs.Push({
                    name:  procName,
                    pid:   pid,
                    mem:   mem,
                    title: title
                })
            }
        }

        ; Sort windowed processes first, then alphabetically by process name
        n := procs.Length
        i := 2
        while (i <= n) {
            cur := procs[i]
            curHasWin := (cur.title != "")
            j := i - 1
            while (j >= 1) {
                prev := procs[j]
                prevHasWin := (prev.title != "")
                moveRight := false
                if (!prevHasWin && curHasWin)
                    moveRight := true
                else if (prevHasWin == curHasWin && StrCompare(prev.name, cur.name, "Logical") > 0)
                    moveRight := true
                if !moveRight
                    break
                procs[j + 1] := prev
                j -= 1
            }
            procs[j + 1] := cur
            i += 1
        }
        return procs
    }

    static _ParseCsvLine(line) {
        cols := []
        s := Trim(line)
        if (s == "")
            return cols
        pos := 1
        while RegExMatch(s, '"((?:[^"]|"")*)"(?:,|$)', &m, pos) {
            cols.Push(StrReplace(m[1], '""', '"'))
            pos := m.Pos + m.Len
        }
        return cols
    }

    ; --- 3. KILL OPERATIONS & SEARCHABLE GUI ---

    static KillPid(pid, procName := "") {
        if (procName != "" && this.IsProtectedProcess(procName)) {
            Theme.ShowToast("Blocked: protected Windows process (" procName ")", 1800, Theme.WARNING)
            return false
        }
        if (pid <= 4 || pid == DllCall("GetCurrentProcessId", "uint"))
            return false

        try ProcessClose(pid)
        Sleep(120)
        if ProcessExist(pid) {
            try RunWait("taskkill /F /PID " pid, , "Hide")
            Sleep(120)
        }
        return !ProcessExist(pid)
    }

    static KillByName(procName) {
        if this.IsProtectedProcess(procName) {
            Theme.ShowToast("Blocked: protected Windows process (" procName ")", 1800, Theme.WARNING)
            return false
        }
        try RunWait('taskkill /F /IM "' procName '"', , "Hide")
        Sleep(120)
        return !ProcessExist(procName)
    }

    static KillForegroundApp(*) {
        try UsageTracker.Record("CMD", "Process Killer: Force-Kill Hung Foreground App")
        try hwnd := WinGetID("A")
        catch {
            Theme.ShowToast("No active window found", 1400, Theme.WARNING)
            return
        }
        try {
            pid := WinGetPID("ahk_id " hwnd)
            proc := WinGetProcessName("ahk_id " hwnd)
            title := WinGetTitle("ahk_id " hwnd)
        } catch {
            return
        }

        if this.IsProtectedProcess(proc) {
            Theme.ShowToast("Protected process cannot be force-killed: " proc, 2000, Theme.WARNING)
            return
        }

        res := MsgBox(
            "Force-kill the active application?`n`nProcess: " proc " (PID " pid ")`nWindow: " title "`n`nUnsaved work in that app will be lost.",
            "Force-Kill Hung App",
            "YesNo Icon! 4096"
        )
        if (res != "Yes")
            return

        if this.KillPid(pid, proc)
            Theme.ShowToast("Killed " proc " (PID " pid ")", 1600, Theme.SUCCESS)
        else
            Theme.ShowToast("Could not terminate " proc " (may need admin rights)", 2200, Theme.DANGER)
    }

    static Open(*) {
        try UsageTracker.Record("CMD", "Process Killer: Search & Kill Running App...")
        if IsObject(this._Gui) {
            try {
                this._Gui.Show()
                this._ReloadProcesses()
                this._SearchCtrl.Focus()
                return
            }
        }

        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — Quick Process Killer")
        g.MarginX := 14
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w430", "Quick Process Killer")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        this._CountCtrl := g.Add("Text", "x+10 ym+4 w250 Right c" Theme.TEXT_MUTED, "")

        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        this._SearchCtrl := g.Add("Edit", "xm y+10 w700 h28 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
        try SendMessage(0x1501, 1, StrPtr("Filter process name, PID, or window title..."), this._SearchCtrl.Hwnd)

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+8 w700 r13 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["Process", "PID", "Memory", "Window Title"])
        lv.ModifyCol(1, 180)
        lv.ModifyCol(2, 72)
        lv.ModifyCol(3, 95)
        lv.ModifyCol(4, 330)
        this._ListCtrl := lv

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        killPidBtn := g.Add("Button", "xm y+10 w140 h28", "Kill Selected PID")
        killAllBtn := g.Add("Button", "x+8 yp w165 h28", "Kill All Matching (.exe)")
        refreshBtn := g.Add("Button", "x+8 yp w95 h28", "Refresh")
        closeBtn   := g.Add("Button", "x+204 yp w80 h28", "Close")

        this._Gui := g

        this._SearchCtrl.OnEvent("Change", (*) => this._RenderList())
        killPidBtn.OnEvent("Click",        (*) => this._KillSelected(false))
        killAllBtn.OnEvent("Click",        (*) => this._KillSelected(true))
        lv.OnEvent("DoubleClick",          (*) => this._KillSelected(false))
        refreshBtn.OnEvent("Click",        (*) => this._ReloadProcesses())
        closeBtn.OnEvent("Click",          (*) => this.Close())
        g.OnEvent("Escape",                (*) => this.Close())
        g.OnEvent("Close",                 (*) => this.Close())

        this._ReloadProcesses()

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

    static _ReloadProcesses() {
        this._AllProcs := this.ListUserProcesses()
        this._RenderList()
    }

    static _RenderList() {
        if !IsObject(this._ListCtrl)
            return
        q := StrLower(Trim(this._SearchCtrl.Value))
        this._Filtered := []

        lv := this._ListCtrl
        lv.Opt("-Redraw")
        lv.Delete()
        for _, p in this._AllProcs {
            if (q != "" && !InStr(StrLower(p.name " " p.pid " " p.title), q))
                continue
            this._Filtered.Push(p)
            lv.Add(, p.name, p.pid, p.mem, p.title)
        }
        lv.Opt("+Redraw")

        this._CountCtrl.Value := this._Filtered.Length " processes"
        if (this._Filtered.Length > 0)
            lv.Modify(1, "Select Focus Vis")
    }

    static _KillSelected(allMatching := false) {
        if !IsObject(this._ListCtrl) || this._Filtered.Length == 0
            return
        row := this._ListCtrl.GetNext(0, "Focused")
        if (row < 1 || row > this._Filtered.Length)
            return
        p := this._Filtered[row]

        if allMatching {
            res := MsgBox("Force-kill ALL instances of '" p.name "'?", "Confirm Kill All", "YesNo Icon! 4096")
            if (res != "Yes")
                return
            ok := this.KillByName(p.name)
            Theme.ShowToast(ok ? ("Killed all " p.name) : ("Failed to kill " p.name), 1500, ok ? Theme.SUCCESS : Theme.DANGER)
        } else {
            ok := this.KillPid(p.pid, p.name)
            Theme.ShowToast(ok ? ("Killed " p.name " (PID " p.pid ")") : ("Failed (try running as Admin)"), 1500, ok ? Theme.SUCCESS : Theme.DANGER)
        }
        this._ReloadProcesses()
    }
}

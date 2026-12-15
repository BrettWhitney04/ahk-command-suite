#Requires AutoHotkey v2.0

; ==============================================================================
; profiles/work/TicketTimer.ahk — Work Ticket Timer, Pause/Resume, Mini-HUD & Summary
;
; Sections:
;   1. State & Initialization (CSV log path, hotkeys, palette commands)
;   2. Start / Stop & Pause / Resume Controls (Ctrl+Alt+T / Ctrl+Alt+Shift+T)
;   3. Live Click-Through Top-Center Mini-HUD Pill
;   4. Today's Ticket Log Summary Viewer (CSV parser & GUI)
; ==============================================================================

class TicketTimer {
    ; --- 1. STATE & INITIALIZATION ---
    static TicketLogPath    := ""
    static FallbackLogPath  := ""
    static UsingFallbackLog := false
    static IsTiming         := false
    static IsPaused         := false
    static StartTime        := 0
    static SegmentStartTime := 0
    static AccumulatedSec   := 0
    static ActiveTicket     := ""

    static _HudGui          := 0
    static _HudDotCtrl      := 0
    static _HudTextCtrl     := 0
    static _HudTimerFn      := 0
    static _HudColorState   := ""
    static _SummaryGui      := 0

    static Init(logPath := "", suiteDir := "") {
        this.FallbackLogPath := (suiteDir != "" ? suiteDir : A_ScriptDir) "\config\ticket_logs.csv"
        this.TicketLogPath := (logPath != "") ? logPath : this.FallbackLogPath
        this.UsingFallbackLog := false

        ; Never create a bogus C:\Users\<otherUser> folder when testing Work profile on another PC
        SplitPath(this.TicketLogPath, , &logDir)
        if RegExMatch(this.TicketLogPath, "i)^([A-Za-z]:\\Users\\[^\\]+)\\", &um) && !DirExist(um[1]) {
            this.TicketLogPath := this.FallbackLogPath
            this.UsingFallbackLog := true
        } else if (logDir != "" && !DirExist(logDir)) {
            try {
                DirCreate(logDir)
            } catch {
                this.TicketLogPath := this.FallbackLogPath
                this.UsingFallbackLog := true
            }
        }

        Hotkey("^!t",  (*) => this.Toggle())
        Hotkey("^!+t", (*) => this.TogglePause())

        CommandPalette.RegisterCommand("Ticket Timer: Start / Stop",    (*) => this.Toggle(),           "Work & Support / Ticket Timer", "Ctrl+Alt+T",       "Start or stop ticket timer with live top-center mini-HUD pill")
        CommandPalette.RegisterCommand("Ticket Timer: Pause / Resume",  (*) => this.TogglePause(),      "Work & Support / Ticket Timer", "Ctrl+Alt+Shift+T", "Pause or resume the active ticket timer (excludes paused time)")
        CommandPalette.RegisterCommand("Ticket Timer: Summary (Today / Week)", (*) => this.ShowTodaySummary(), "Work & Support / Ticket Timer", "",                 "Show Today, This Week, or All Time ticket logs with totals & avg time")
        CommandPalette.RegisterCommand("Open Ticket Log CSV Folder",    (*) => this.OpenLogFolder(),    "Work & Support / Ticket Timer", "",                 "Open folder containing ticket_logs.csv")
    }

    ; Reload safety hook called by Main.ahk so active timers are never silently lost
    static CanReload() {
        if !this.IsTiming
            return true
        res := MsgBox(
            "Timer is currently running for Ticket: " this.ActiveTicket "`n`nReloading or switching profiles will lose this timer. Continue anyway?",
            "Active Timer Warning",
            "YesNo Icon! 4096"
        )
        return (res == "Yes")
    }

    ; --- 2. START / STOP & PAUSE / RESUME CONTROLS ---

    static Toggle(*) {
        if (!this.IsTiming) {
            rawClip := Trim(A_Clipboard, " `t`r`n")
            ; Start with clipboard Ticket ID if it looks like a single-line ID; otherwise start as PENDING
            if (rawClip != "" && !InStr(rawClip, "`n") && StrLen(rawClip) <= 24) {
                this.StartForTicket(rawClip, true)
            } else {
                this.StartPending()
            }
        } else {
            this._StopAndLog()
        }
    }

    static StartPending(*) {
        if (this.IsTiming) {
            Theme.ShowToast("Timer already running for #" this.ActiveTicket, 2000, Theme.WARNING)
            return
        }
        this.ActiveTicket := "PENDING"
        this.StartTime := A_Now
        this.SegmentStartTime := A_Now
        this.AccumulatedSec := 0
        this.IsPaused := false
        this.IsTiming := true
        this._ShowHud()
        Theme.ShowToast("Timer STARTED (#PENDING — assign Ticket # when stopping)", 2200, Theme.ACCENT)
    }

    static AssignPendingTicket(ticket) {
        ticket := Trim(String(ticket), " `t`r`n")
        if (this.IsTiming && this.ActiveTicket == "PENDING" && ticket != "") {
            this.ActiveTicket := ticket
            this._UpdateHud()
        }
    }

    static StartForTicket(ticket, syncScratchpad := false) {
        ticket := Trim(String(ticket), " `t`r`n")
        if (ticket == "") {
            Theme.ShowToast("Enter or copy a Ticket # first!", 1600, Theme.WARNING)
            return
        }
        if (this.IsTiming) {
            Theme.ShowToast("Timer already running for #" this.ActiveTicket " (stop with Ctrl+Alt+T first)", 2200, Theme.WARNING)
            return
        }

        this.ActiveTicket := ticket
        this.StartTime := A_Now
        this.SegmentStartTime := A_Now
        this.AccumulatedSec := 0
        this.IsPaused := false
        this.IsTiming := true

        if syncScratchpad
            SupportScratchpad.SyncTicket(ticket)

        this._ShowHud()
        Theme.ShowToast("Timer STARTED: #" ticket (syncScratchpad ? " (Scratchpad synced)" : ""), 1900, Theme.SUCCESS)
    }

    static _StopAndLog() {
        durationSeconds := this.GetElapsedSeconds()
        startTs := this.StartTime
        ticket := this.ActiveTicket

        this._HideHud()
        this.IsTiming := false
        this.IsPaused := false
        this.AccumulatedSec := 0
        this.ActiveTicket := ""

        ; If timer started before Ticket # existed, ask for Ticket # (pre-filled from Scratchpad or Clipboard)
        if (ticket == "PENDING" || ticket == "") {
            suggested := SupportScratchpad.GetCurrentTicket()
            if (suggested == "") {
                clip := Trim(A_Clipboard, " `t`r`n")
                if (clip != "" && !InStr(clip, "`n") && StrLen(clip) <= 24)
                    suggested := clip
            }
            this._PromptTicketAndLog(suggested, startTs, durationSeconds)
            return
        }

        this.LogCompletedDuration(ticket, startTs, durationSeconds)
    }

    static _PromptTicketAndLog(defaultTicket, startTs, durationSeconds) {
        mins := Round(durationSeconds / 60, 2)
        g := Theme.CreateGui("+AlwaysOnTop +ToolWindow", "Assign Ticket # to Log Time")
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s11 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "w340", "Log Completed Timer (" mins " min)")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+2 w340", "Enter the Ticket # to save this time to ticket_logs.csv:")

        g.SetFont("s11 c" Theme.TEXT, "Segoe UI")
        tEdit := g.Add("Edit", "xm y+10 w340 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", defaultTicket)
        saveBtn := g.Add("Button", "xm y+12 w165 h30 Default", "Log to CSV")
        skipBtn := g.Add("Button", "x+10 yp w165 h30", "Discard")

        saveBtn.OnEvent("Click", (*) => DoAssign())
        skipBtn.OnEvent("Click", (*) => (g.Destroy(), Theme.ShowToast("Timer discarded", 1200)))
        g.OnEvent("Escape",      (*) => g.Destroy())
        g.OnEvent("Close",       (*) => g.Destroy())

        g.Show("Center")
        tEdit.Focus()
        if (defaultTicket != "")
            SendMessage(0xB1, 0, -1, tEdit.Hwnd)

        DoAssign() {
            tkt := Trim(tEdit.Value, " `t`r`n")
            if (tkt == "") {
                Theme.ShowToast("Enter a Ticket # first", 1500, Theme.WARNING)
                return
            }
            g.Destroy()
            SupportScratchpad.SyncTicket(tkt)
            this.LogCompletedDuration(tkt, startTs, durationSeconds)
        }
    }

    static LogCompletedDuration(ticket, startTs, durationSeconds) {
        ticket := Trim(String(ticket), " `t`r`n")
        if (ticket == "")
            return false

        durationMinutes := Round(Max(0, durationSeconds) / 60, 2)
        fmtStart := FormatTime(startTs, "yyyy-MM-dd HH:mm:ss")

        SplitPath(this.TicketLogPath, , &logDir)
        if (logDir != "" && !DirExist(logDir)) {
            try {
                DirCreate(logDir)
            } catch {
                this.TicketLogPath := this.FallbackLogPath
                this.UsingFallbackLog := true
                SplitPath(this.TicketLogPath, , &fbDir)
                if (fbDir != "" && !DirExist(fbDir))
                    try DirCreate(fbDir)
            }
        }

        if !FileExist(this.TicketLogPath) {
            try {
                FileAppend("Ticket ID,Start Time,Duration (Min)`n", this.TicketLogPath, "UTF-8")
            } catch as err {
                MsgBox("Critical Error: Could not create log file.`nPath: " this.TicketLogPath "`n`nDetails: " err.Message, "Ticket Timer Error", "16 4096")
                return false
            }
        }

        safeTicket := StrReplace(ticket, '"', '""')
        logEntry := '"' safeTicket '",' fmtStart "," durationMinutes "`n"
        try {
            FileAppend(logEntry, this.TicketLogPath, "UTF-8")
            suffix := this.UsingFallbackLog ? " [local CSV]" : ""
            Theme.ShowToast("Logged: #" ticket " (" durationMinutes "m)" suffix, 2400, Theme.SUCCESS)
            return true
        } catch as err {
            MsgBox("Error writing log. Is the CSV open in Excel?`n`nDetails: " err.Message, "Ticket Timer Error", "16 4096")
            return false
        }
    }

    static TogglePause(*) {
        if (!this.IsTiming) {
            Theme.ShowToast("No active Ticket Timer to pause", 1500, Theme.WARNING)
            return
        }

        if (!this.IsPaused) {
            this.AccumulatedSec += Max(0, DateDiff(A_Now, this.SegmentStartTime, "Seconds"))
            this.IsPaused := true
            if (this._HudTimerFn)
                SetTimer(this._HudTimerFn, 0)
            this._UpdateHud()
            Theme.ShowToast("Timer PAUSED: #" this.ActiveTicket, 1600, Theme.WARNING)
        } else {
            this.SegmentStartTime := A_Now
            this.IsPaused := false
            this._HudColorState := ""
            this._UpdateHud()
            if (this._HudTimerFn)
                SetTimer(this._HudTimerFn, 1000)
            Theme.ShowToast("Timer RESUMED: #" this.ActiveTicket, 1600, Theme.SUCCESS)
        }
    }

    static GetElapsedSeconds() {
        if (!this.IsTiming)
            return 0
        if (this.IsPaused)
            return this.AccumulatedSec
        return this.AccumulatedSec + Max(0, DateDiff(A_Now, this.SegmentStartTime, "Seconds"))
    }

    ; --- 3. LIVE CLICK-THROUGH TOP-CENTER MINI-HUD PILL ---

    static _ShowHud() {
        this._HideHud()

        g := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20 +Border")
        g.BackColor := Theme.BG_DARK
        g.MarginX := 12
        g.MarginY := 5

        g.SetFont("s10 Bold c" Theme.SUCCESS, "Segoe UI")
        this._HudDotCtrl := g.Add("Text", "xm ym+1 w16 Background" Theme.BG_DARK " c" Theme.SUCCESS, "●")

        g.SetFont("s10 Bold c" Theme.TEXT, "Consolas")
        measureSample := this._FormatHudLabel(3661, true)
        this._HudTextCtrl := g.Add("Text", "x+4 ym+1 Background" Theme.BG_DARK " c" Theme.TEXT, measureSample)
        this._HudColorState := "ok"

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        gw := Max(gw + 8, 220)
        MonitorGetWorkArea(MonitorGetPrimary(), &mL, &mT, &mR, &mB)
        hx := mL + ((mR - mL - gw) // 2)
        hy := mT + 8

        this._HudTextCtrl.Value := this._FormatHudLabel(0, false)

        ; Windows 11 rounded corners (DWMWA_WINDOW_CORNER_PREFERENCE = 33)
        try DllCall("dwmapi\DwmSetWindowAttribute", "ptr", g.Hwnd, "int", 33, "int*", 2, "int", 4)
        WinSetTransparent(228, g.Hwnd)
        g.Show("x" hx " y" hy " w" gw " h" gh " NoActivate")
        this._HudGui := g

        fn := () => this._UpdateHud()
        this._HudTimerFn := fn
        SetTimer(fn, 1000)
    }

    static _UpdateHud() {
        if (!this.IsTiming || !IsObject(this._HudGui))
            return

        elapsed := this.GetElapsedSeconds()
        this._HudTextCtrl.Value := this._FormatHudLabel(elapsed, this.IsPaused)

        if (this.IsPaused) {
            if (this._HudColorState != "paused") {
                this._HudColorState := "paused"
                this._HudDotCtrl.Value := "⏸"
                this._HudDotCtrl.SetFont("c" Theme.WARNING)
                this._HudTextCtrl.SetFont("c" Theme.TEXT_MUTED)
            }
            return
        }

        ; Dot color cues: Emerald (<15m) -> Amber (15-30m) -> Red (>30m)
        desiredState := (elapsed >= 1800) ? "danger" : (elapsed >= 900 ? "warn" : "ok")
        if (this._HudColorState != desiredState) {
            this._HudColorState := desiredState
            this._HudDotCtrl.Value := "●"
            dotColor := (desiredState == "danger") ? Theme.DANGER : (desiredState == "warn" ? Theme.WARNING : Theme.SUCCESS)
            this._HudDotCtrl.SetFont("c" dotColor)
            this._HudTextCtrl.SetFont("c" Theme.TEXT)
        }
    }

    static _FormatHudLabel(elapsedSec, isPaused := false) {
        hrs := elapsedSec // 3600
        mins := Mod(elapsedSec // 60, 60)
        secs := Mod(elapsedSec, 60)
        clock := (hrs > 0)
            ? Format("{:02}:{:02}:{:02}", hrs, mins, secs)
            : Format("{:02}:{:02}", mins, secs)

        displayTicket := (StrLen(this.ActiveTicket) > 18)
            ? SubStr(this.ActiveTicket, 1, 16) ".."
            : this.ActiveTicket
        return "#" displayTicket "  •  " clock (isPaused ? "  PAUSED" : "")
    }

    static _HideHud() {
        if (this._HudTimerFn) {
            SetTimer(this._HudTimerFn, 0)
            this._HudTimerFn := 0
        }
        if IsObject(this._HudGui) {
            try this._HudGui.Destroy()
            this._HudGui := 0
        }
        this._HudDotCtrl := 0
        this._HudTextCtrl := 0
    }

    ; --- 4. TODAY'S TICKET LOG SUMMARY VIEWER ---

    static OpenLogFolder(*) {
        SplitPath(this.TicketLogPath, , &dir)
        if DirExist(dir)
            Run('explorer.exe "' dir '"')
        else
            Theme.ShowToast("Log folder does not exist yet: " dir, 2200, Theme.WARNING)
    }

    static ShowTodaySummary(*) {
        if IsObject(this._SummaryGui) {
            try this._SummaryGui.Destroy()
            this._SummaryGui := 0
        }

        todayPrefix := FormatTime(, "yyyy-MM-dd")
        wday := Integer(FormatTime(, "WDay")) ; 1=Sun, 2=Mon..7=Sat
        daysSinceMon := (wday == 1) ? 6 : (wday - 2)
        weekStartPrefix := FormatTime(DateAdd(A_Now, -daysSinceMon, "Days"), "yyyy-MM-dd")

        ; Parse all logged CSV rows once so switching Today / This Week / All Time is instant
        allRows := []
        if FileExist(this.TicketLogPath) {
            try {
                raw := FileRead(this.TicketLogPath, "UTF-8")
                Loop Parse, raw, "`n", "`r" {
                    line := Trim(A_LoopField)
                    if (line == "" || InStr(line, "Ticket ID,Start Time") == 1)
                        continue
                    if RegExMatch(line, '^"?([^"]*)"?,((\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}:\d{2})),([0-9.]+)$', &m) {
                        allRows.Push({
                            ticket: m[1],
                            fullStart: m[2],
                            date: m[3],
                            time: m[4],
                            mins: Float(m[5])
                        })
                    }
                }
            }
        }

        if (this.IsTiming) {
            allRows.Push({
                ticket: this.ActiveTicket (this.IsPaused ? " (PAUSED)" : " (ACTIVE)"),
                fullStart: FormatTime(this.StartTime, "yyyy-MM-dd HH:mm:ss"),
                date: FormatTime(this.StartTime, "yyyy-MM-dd"),
                time: FormatTime(this.StartTime, "HH:mm:ss"),
                mins: Round(this.GetElapsedSeconds() / 60, 2)
            })
        }

        g := Theme.CreateGui("+AlwaysOnTop +ToolWindow", "Ticket Timer Summary")
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        headerCtrl := g.Add("Text", "w480", "Ticket Log Summary")

        ; Range toggle buttons (Today / This Week / All Time)
        g.SetFont("s9 c" Theme.TEXT, "Segoe UI")
        todayBtn := g.Add("Button", "xm y+8 w110 h26", "Today")
        weekBtn  := g.Add("Button", "x+8 yp w110 h26", "This Week")
        allBtn   := g.Add("Button", "x+8 yp w110 h26", "All Time")

        g.SetFont("s10 Bold c" Theme.SUCCESS, "Segoe UI")
        statsCtrl := g.Add("Text", "xm y+10 w480", "")

        g.SetFont("s10 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+8 w480 r13 Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200", ["Ticket #", "Date / Time", "Duration (Min)"])
        lv.ModifyCol(1, 195)
        lv.ModifyCol(2, 160)
        lv.ModifyCol(3, 105)

        copyBtn  := g.Add("Button", "xm y+12 w155 h30", "Copy Summary")
        dirBtn   := g.Add("Button", "x+10 yp w155 h30", "Open CSV Folder")
        closeBtn := g.Add("Button", "x+10 yp w150 h30", "Close")

        currentRange := "today"
        currentRows := []
        currentSummaryLine := ""

        todayBtn.OnEvent("Click", (*) => RenderRange("today"))
        weekBtn.OnEvent("Click",  (*) => RenderRange("week"))
        allBtn.OnEvent("Click",   (*) => RenderRange("all"))
        copyBtn.OnEvent("Click",  (*) => CopySummary())
        dirBtn.OnEvent("Click",   (*) => this.OpenLogFolder())
        closeBtn.OnEvent("Click", (*) => CloseSummary())
        g.OnEvent("Escape",       (*) => CloseSummary())
        g.OnEvent("Close",        (*) => CloseSummary())

        RenderRange("today")
        this._SummaryGui := g
        g.Show("Center")

        RenderRange(rangeKey) {
            currentRange := rangeKey
            currentRows := []
            totalMin := 0.0

            for _, r in allRows {
                include := (rangeKey == "all")
                    || (rangeKey == "today" && r.date == todayPrefix)
                    || (rangeKey == "week"  && StrCompare(r.date, weekStartPrefix) >= 0)
                if include {
                    currentRows.Push(r)
                    totalMin += r.mins
                }
            }

            totalMin := Round(totalMin, 2)
            totalHrs := Round(totalMin / 60, 2)
            avgMin := (currentRows.Length > 0) ? Round(totalMin / currentRows.Length, 2) : 0.0

            rangeTitle := (rangeKey == "today")
                ? ("Today  •  " todayPrefix)
                : ((rangeKey == "week") ? ("This Week  •  since " weekStartPrefix) : "All Time")
            headerCtrl.Value := "Ticket Log Summary  —  " rangeTitle

            currentSummaryLine := currentRows.Length " ticket" (currentRows.Length == 1 ? "" : "s")
                . "  •  " totalMin "m (" totalHrs "h)"
                . "  •  Avg: " avgMin "m"
            statsCtrl.Value := currentSummaryLine

            lv.Opt("-Redraw")
            lv.Delete()
            ; Show newest entries first
            Loop currentRows.Length {
                r := currentRows[currentRows.Length - A_Index + 1]
                whenTxt := (rangeKey == "today") ? r.time : (SubStr(r.date, 6) "  " SubStr(r.time, 1, 5))
                lv.Add(, r.ticket, whenTxt, Format("{:.2f}", r.mins))
            }
            if (currentRows.Length == 0)
                lv.Add(, "No tickets logged", "", "")
            lv.Opt("+Redraw")
        }

        CloseSummary() {
            if IsObject(this._SummaryGui) {
                try this._SummaryGui.Destroy()
                this._SummaryGui := 0
            }
        }

        CopySummary() {
            rangeLabel := (currentRange == "today") ? ("Today " todayPrefix) : ((currentRange == "week") ? ("Week of " weekStartPrefix) : "All Time")
            txt := "Ticket Summary (" rangeLabel "): " currentSummaryLine "`n"
            for _, r in currentRows
                txt .= "- #" r.ticket " @ " r.fullStart " — " Format("{:.2f}", r.mins) "m`n"
            A_Clipboard := RTrim(txt, "`n")
            Theme.ShowToast("Copied " rangeLabel " summary!", 1400, Theme.SUCCESS)
        }
    }
}

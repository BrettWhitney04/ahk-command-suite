#Requires AutoHotkey v2.0

; ==============================================================================
; profiles/work/Work.ahk — Generic Work & Support Profile Orchestrator
;
; Sections:
;   1. Config & Initialization (bootstraps TicketTimer, Scratchpad, Queue & Log)
;   2. Hotkeys & Command Palette Registration
;   3. Helpdesk Search, Hold Macros, App Launchers & CapsLock Click Macro
;   4. Downloads Folder Cleanup Utility (Preview + Recycle / Permanent Delete)
; ==============================================================================

class WorkProfile {
    ; --- 1. CONFIG & INITIALIZATION ---
    static HelpdeskName        := "Helpdesk"
    static TicketUrlTemplate   := "https://yourcompany.example.com/tickets/{id}"
    static SearchUrlTemplate   := "https://yourcompany.example.com/search?q={query}"
    static NewTicketUrl        := "https://yourcompany.example.com/tickets/new"
    static HoldNoteTemplate    := "Placed ticket on hold for {duration} — awaiting response."
    static CustomPortalUrl     := ""
    static NotepadPlusPlusPath := "C:\ProgramData\Microsoft\Windows\Start Menu\Programs\Notepad++.lnk"
    static DownloadsDir        := ""
    static DownloadsRemindTime := "16:45" ; 24h HH:mm (set "" in settings.json to disable)
    static _LastRemindDate     := ""
    static _CleanupGui         := 0
    static _RemindGui          := 0

    static _ClickX := ""
    static _ClickY := ""

    static Init(profileCfg, suiteDir) {
        ticketLogPath := suiteDir "\config\ticket_logs.csv"
        histPath := suiteDir "\config\scratchpad_history.json"
        queuePath := suiteDir "\config\followup_queue.json"
        careerPath := suiteDir "\config\career_log.json"
        maxHist := 50
        this.DownloadsDir := EnvGet("USERPROFILE") "\Downloads"

        if (profileCfg is Map) {
            if (profileCfg.Has("helpdesk") && profileCfg["helpdesk"] is Map) {
                hd := profileCfg["helpdesk"]
                if (hd.Has("name") && hd["name"] != "")
                    this.HelpdeskName := String(hd["name"])
                if (hd.Has("ticketUrl") && hd["ticketUrl"] != "")
                    this.TicketUrlTemplate := String(hd["ticketUrl"])
                if (hd.Has("searchUrl") && hd["searchUrl"] != "")
                    this.SearchUrlTemplate := String(hd["searchUrl"])
                if (hd.Has("newTicketUrl") && hd["newTicketUrl"] != "")
                    this.NewTicketUrl := String(hd["newTicketUrl"])
                if (hd.Has("holdNoteTemplate") && hd["holdNoteTemplate"] != "")
                    this.HoldNoteTemplate := String(hd["holdNoteTemplate"])
            }
            if (profileCfg.Has("customPortalUrl") && profileCfg["customPortalUrl"] != "")
                this.CustomPortalUrl := String(profileCfg["customPortalUrl"])
            if (profileCfg.Has("notepadPlusPlusPath") && profileCfg["notepadPlusPlusPath"] != "")
                this.NotepadPlusPlusPath := Theme.ExpandEnvVars(String(profileCfg["notepadPlusPlusPath"]))
            if (profileCfg.Has("downloadsCleanupDir") && profileCfg["downloadsCleanupDir"] != "")
                this.DownloadsDir := Theme.ExpandEnvVars(String(profileCfg["downloadsCleanupDir"]))
            if (profileCfg.Has("downloadsReminderTime"))
                this.DownloadsRemindTime := Trim(String(profileCfg["downloadsReminderTime"]))
            if (profileCfg.Has("ticketLogPath") && profileCfg["ticketLogPath"] != "") {
                tRel := Theme.ExpandEnvVars(String(profileCfg["ticketLogPath"]))
                ticketLogPath := RegExMatch(tRel, "^[A-Za-z]:\\") ? tRel : (suiteDir "\" tRel)
            }
            if (profileCfg.Has("scratchpadMaxHistory"))
                maxHist := Integer(profileCfg["scratchpadMaxHistory"])
            if (profileCfg.Has("scratchpadHistoryPath") && profileCfg["scratchpadHistoryPath"] != "") {
                histRel := Theme.ExpandEnvVars(String(profileCfg["scratchpadHistoryPath"]))
                histPath := RegExMatch(histRel, "^[A-Za-z]:\\") ? histRel : (suiteDir "\" histRel)
            }
            if (profileCfg.Has("followUpQueuePath") && profileCfg["followUpQueuePath"] != "") {
                qRel := Theme.ExpandEnvVars(String(profileCfg["followUpQueuePath"]))
                queuePath := RegExMatch(qRel, "^[A-Za-z]:\\") ? qRel : (suiteDir "\" qRel)
            }
            if (profileCfg.Has("careerLogPath") && profileCfg["careerLogPath"] != "") {
                cRel := Theme.ExpandEnvVars(String(profileCfg["careerLogPath"]))
                careerPath := RegExMatch(cRel, "^[A-Za-z]:\\") ? cRel : (suiteDir "\" cRel)
            }
        }

        ; Initialize sub-modules (all use WorkProfile.OpenTicket / SearchHelpdesk / OpenNewTicket)
        SupportScratchpad.Init(histPath, maxHist)
        TicketTimer.Init(ticketLogPath, suiteDir)
        FollowUpQueue.Init(queuePath)
        CareerLog.Init(careerPath)

        this._BindHotkeys()
        this._RegisterCommands()

        ; Start lightweight End-of-Day Downloads cleanup reminder watcher (only when configured & not manual test mode)
        if (this.DownloadsRemindTime != "" && !CommandPalette.IsManualProfile)
            SetTimer(() => this._CheckEodDownloadsReminder(), 30000)
    }

    ; Convenience accessors for Main.ahk & macro-key dispatcher
    static IsTiming => TicketTimer.IsTiming
    static CanReload() => TicketTimer.CanReload()
    static ToggleTicketTimer(*) => TicketTimer.Toggle()
    static TogglePauseTicketTimer(*) => TicketTimer.TogglePause()
    static ShowTodayTimerSummary(*) => TicketTimer.ShowTodaySummary()
    static ToggleSupportScratchpad(*) => SupportScratchpad.Toggle()
    static ToggleFollowUpQueue(*) => FollowUpQueue.Toggle()
    static ToggleCareerLog(*) => CareerLog.Toggle()

    ; --- 2. HOTKEYS & COMMAND PALETTE REGISTRATION ---

    static _BindHotkeys() {
        ; AHK modifiers: ^=Ctrl, !=Alt, +=Shift, #=Win (edit/comment out any hotkey below)
        ; Helpdesk Search & Hold Macros
        Hotkey("^+f",  (*) => this.SearchHelpdeskSelection())
        Hotkey("^+!1", (*) => this.SetHold("24 hours"))
        Hotkey("^+!2", (*) => this.SetHold("48 hours"))
        Hotkey("^+!3", (*) => this.SetHold("72 hours"))
        Hotkey("^+!4", (*) => this.SetHold("4 hours"))

        ; Work App & Web Launchers + Downloads Cleanup
        if (this.CustomPortalUrl != "")
            Hotkey("^+s", (*) => this.OpenCustomPortal())
        Hotkey("^+c",  (*) => Run("calc.exe"))
        Hotkey("^+a",  (*) => this.OpenNotepadPlusPlus())
        Hotkey("#!d",  (*) => this.OpenDownloadsCleanup())

        ; CapsLock Click Macro (hold >300ms saves coords; tap clicks & returns)
        Hotkey("CapsLock", (*) => this.HandleCapsLockClickMacro())
    }

    static _RegisterCommands() {
        CommandPalette.RegisterCommand("Search " this.HelpdeskName " Selection", (*) => this.SearchHelpdeskSelection(), "Work & Support / Helpdesk & Macros",   "Ctrl+Shift+F",     "Open ticket ID directly (numeric or key like SUP-123) or search helpdesk")
        CommandPalette.RegisterCommand("Ticket Hold Macro: 4 Hours",       (*) => this.SetHold("4 hours"),        "Work & Support / Helpdesk & Macros",   "Ctrl+Shift+Alt+4", "Insert configured 4-hour hold note or slash command")
        CommandPalette.RegisterCommand("Ticket Hold Macro: 24 Hours",      (*) => this.SetHold("24 hours"),       "Work & Support / Helpdesk & Macros",   "Ctrl+Shift+Alt+1", "Insert configured 24-hour hold note or slash command")
        CommandPalette.RegisterCommand("Ticket Hold Macro: 48 Hours",      (*) => this.SetHold("48 hours"),       "Work & Support / Helpdesk & Macros",   "Ctrl+Shift+Alt+2", "Insert configured 48-hour hold note or slash command")
        CommandPalette.RegisterCommand("Ticket Hold Macro: 72 Hours",      (*) => this.SetHold("72 hours"),       "Work & Support / Helpdesk & Macros",   "Ctrl+Shift+Alt+3", "Insert configured 72-hour hold note or slash command")
        if (this.CustomPortalUrl != "")
            CommandPalette.RegisterCommand("Open Custom Portal",           (*) => this.OpenCustomPortal(),        "Work & Support / Work Apps & Cleanup", "Ctrl+Shift+S",     "Open customPortalUrl configured in settings.json")
        CommandPalette.RegisterCommand("Open Calculator",                  (*) => Run("calc.exe"),                "Work & Support / Work Apps & Cleanup", "Ctrl+Shift+C",     "Launch Windows Calculator")
        CommandPalette.RegisterCommand("Open Notepad++",                   (*) => this.OpenNotepadPlusPlus(),     "Work & Support / Work Apps & Cleanup", "Ctrl+Shift+A",     "Launch Notepad++")
        CommandPalette.RegisterCommand("Clean Downloads Folder",           (*) => this.OpenDownloadsCleanup(),   "Work & Support / Work Apps & Cleanup", "Win+Alt+D",        "Preview and clear Downloads (Recycle Bin or Permanent Delete for sensitive files)")
    }

    ; --- 3. HELPDESK / PSA URL HELPERS, HOLD MACROS, LAUNCHERS & CAPSLOCK MACRO ---

    ; Matches numeric IDs (123456) and alphanumeric PSA/ITSM keys (SUP-1234, INC0012345)
    static IsTicketId(text) {
        s := Trim(String(text), " `t`r`n#")
        return (s ~= "i)^(\d{3,12}|[A-Z]{2,8}[-_]?\d{3,10})$") > 0
    }

    static OpenTicket(ticketId) {
        id := Trim(String(ticketId), " `t`r`n#")
        if (id == "" || this.TicketUrlTemplate == "") {
            Theme.ShowToast("Configure helpdesk.ticketUrl in config/local.json", 2000, Theme.WARNING)
            return
        }
        url := StrReplace(this.TicketUrlTemplate, "{id}", Theme.UriEncode(id))
        Run(url)
    }

    static SearchHelpdesk(query) {
        q := Trim(String(query), " `t`r`n")
        if (q == "" || this.SearchUrlTemplate == "") {
            Theme.ShowToast("Configure helpdesk.searchUrl in config/local.json", 2000, Theme.WARNING)
            return
        }
        url := StrReplace(this.SearchUrlTemplate, "{query}", Theme.UriEncode(q))
        Run(url)
    }

    static OpenNewTicket(*) {
        if (this.NewTicketUrl == "") {
            Theme.ShowToast("Configure helpdesk.newTicketUrl in config/local.json", 2000, Theme.WARNING)
            return
        }
        Run(this.NewTicketUrl)
    }

    static SearchHelpdeskSelection(*) {
        saved := ClipboardAll()
        A_Clipboard := ""
        SendInput("^c")
        if !ClipWait(1) {
            A_Clipboard := saved
            return
        }
        searchTerm := Trim(A_Clipboard, " `t`r`n")
        A_Clipboard := saved
        if (searchTerm == "")
            return

        if this.IsTicketId(searchTerm)
            this.OpenTicket(searchTerm)
        else
            this.SearchHelpdesk(searchTerm)
    }

    static SetHold(duration) {
        rendered := StrReplace(this.HoldNoteTemplate, "{duration}", duration)
        ; If configured as a slash command (e.g. "/hold for {duration}"), type with autocomplete pauses
        if (SubStr(rendered, 1, 1) == "/") {
            SendInput("/")
            Sleep(300)
            SendInput(SubStr(rendered, 2))
            Sleep(700)
            SendInput("{Enter}")
        } else {
            HotstringEngine.PasteText(rendered)
        }
    }

    static OpenCustomPortal(*) {
        if (this.CustomPortalUrl != "")
            Run(this.CustomPortalUrl)
    }

    static OpenNotepadPlusPlus(*) {
        if FileExist(this.NotepadPlusPlusPath)
            Run(this.NotepadPlusPlusPath)
        else
            Run("notepad++.exe")
    }

    static HandleCapsLockClickMacro() {
        holdDuration := 300
        KeyWait("CapsLock")
        if (A_TimeSinceThisHotkey > holdDuration) {
            CoordMode("Mouse", "Screen")
            MouseGetPos(&px, &py)
            this._ClickX := px
            this._ClickY := py
            Theme.ShowToast("Click Location Saved (" px ", " py ")", 1300, Theme.SUCCESS)
        } else {
            if (this._ClickX == "" || this._ClickY == "") {
                Theme.ShowToast("Hold CapsLock first to save click location", 1800, Theme.WARNING)
                return
            }
            CoordMode("Mouse", "Screen")
            MouseGetPos(&origX, &origY)
            MouseClick("left", this._ClickX, this._ClickY)
            MouseMove(origX, origY, 0)
        }
    }

    ; --- 4. DOWNLOADS FOLDER CLEANUP UTILITY ---

    static OpenDownloadsCleanup(*) {
        if IsObject(this._CleanupGui) {
            try this._CleanupGui.Destroy()
            this._CleanupGui := 0
        }

        targetDir := RTrim(this.DownloadsDir, "\")
        if !DirExist(targetDir) {
            Theme.ShowToast("Downloads folder not found: " targetDir, 2200, Theme.DANGER)
            return
        }

        ; Scan files & subfolders (skipping Windows system desktop.ini)
        items := []
        fileCount := 0
        dirCount := 0
        totalBytes := 0

        Loop Files, targetDir "\*", "FD" {
            if (StrLower(A_LoopFileName) == "desktop.ini")
                continue
            isDir := InStr(A_LoopFileAttrib, "D") > 0
            if isDir {
                dirCount++
                items.Push({path: A_LoopFileFullPath, name: "[DIR]  " A_LoopFileName, isDir: true, sizeText: "<Folder>", mod: A_LoopFileTimeModified})
            } else {
                fileCount++
                totalBytes += A_LoopFileSize
                kb := Round(A_LoopFileSize / 1024, 1)
                sizeTxt := (kb >= 1024) ? Format("{:.1f} MB", kb / 1024) : Format("{:.1f} KB", kb)
                items.Push({path: A_LoopFileFullPath, name: A_LoopFileName, isDir: false, sizeText: sizeTxt, mod: A_LoopFileTimeModified})
            }
        }

        if (items.Length == 0) {
            Theme.ShowToast("Downloads folder is already clean!", 1600, Theme.SUCCESS)
            return
        }

        totalMb := Format("{:.2f}", totalBytes / 1048576)

        g := Theme.CreateGui("+AlwaysOnTop +ToolWindow", "Downloads Folder Cleanup")
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "w520", "Downloads Folder Cleanup")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+2 w520", "Target: " targetDir)

        ; Extra warning banner when running in manual test mode on another PC (e.g. Home desktop)
        if CommandPalette.IsManualProfile {
            g.SetFont("s9 Bold c" Theme.WARNING, "Segoe UI")
            g.Add("Text", "xm y+6 w520", "⚠ MANUAL TEST MODE on " A_ComputerName " — verify this is the machine you want to clean!")
        }

        g.SetFont("s10 Bold c" Theme.TEXT, "Segoe UI")
        summary := fileCount " file" (fileCount == 1 ? "" : "s")
            . (dirCount > 0 ? "  •  " dirCount " folder" (dirCount == 1 ? "" : "s") : "")
            . "  •  " totalMb " MB"
        g.Add("Text", "xm y+8 w520", summary)

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+8 w520 r11 Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200", ["Name", "Size", "Modified"])
        lv.ModifyCol(1, 315)
        lv.ModifyCol(2, 85)
        lv.ModifyCol(3, 100)

        for _, it in items
            lv.Add(, it.name, it.sizeText, FormatTime(it.mod, "MM/dd HH:mm"))

        recycleBtn := g.Add("Button", "xm y+14 w150 h32", "Move to Recycle Bin")
        permBtn    := g.Add("Button", "x+8 yp w165 h32", "Permanent Delete")
        openBtn    := g.Add("Button", "x+8 yp w95 h32", "Open Folder")
        cancelBtn  := g.Add("Button", "x+8 yp w80 h32 Default", "Cancel")

        recycleBtn.OnEvent("Click", (*) => RunCleanup(false))
        permBtn.OnEvent("Click",    (*) => RunCleanup(true))
        openBtn.OnEvent("Click",    (*) => Run('explorer.exe "' targetDir '"'))
        cancelBtn.OnEvent("Click",  (*) => CloseCleanup())
        g.OnEvent("Escape",         (*) => CloseCleanup())
        g.OnEvent("Close",          (*) => CloseCleanup())

        this._CleanupGui := g
        g.Show("Center")

        CloseCleanup() {
            if IsObject(this._CleanupGui) {
                try this._CleanupGui.Destroy()
                this._CleanupGui := 0
            }
        }

        RunCleanup(permanent) {
            if permanent {
                res := MsgBox(
                    "PERMANENTLY delete " items.Length " item(s) in:`n" targetDir "`n`nThis bypasses the Recycle Bin and cannot be undone.",
                    "Confirm Permanent Delete",
                    "YesNo Icon! 4096"
                )
                if (res == "No")
                    return
            }

            CloseCleanup()
            deleted := 0
            skipped := 0

            for _, it in items {
                try {
                    if permanent {
                        if it.isDir
                            DirDelete(it.path, true)
                        else
                            FileDelete(it.path)
                    } else {
                        FileRecycle(it.path)
                    }
                    deleted++
                } catch {
                    skipped++
                }
            }

            actionWord := permanent ? "Permanently purged" : "Recycled"
            msg := actionWord " " deleted " item" (deleted == 1 ? "" : "s")
            if (skipped > 0)
                msg .= " (" skipped " skipped — file in use)"
            Theme.ShowToast(msg, 2400, skipped > 0 ? Theme.WARNING : Theme.SUCCESS)
        }
    }

    static _CountDownloadsItems() {
        targetDir := RTrim(this.DownloadsDir, "\")
        if !DirExist(targetDir)
            return 0
        count := 0
        Loop Files, targetDir "\*", "FD" {
            if (StrLower(A_LoopFileName) != "desktop.ini")
                count++
        }
        return count
    }

    static _CheckEodDownloadsReminder() {
        today := FormatTime(, "yyyy-MM-dd")
        if (this._LastRemindDate == today)
            return
        if (FormatTime(, "HH:mm") != this.DownloadsRemindTime)
            return

        this._LastRemindDate := today
        itemCount := this._CountDownloadsItems()
        if (itemCount > 0)
            this._ShowEodDownloadsPrompt(itemCount)
    }

    static _ShowEodDownloadsPrompt(itemCount) {
        if IsObject(this._RemindGui) {
            try this._RemindGui.Destroy()
            this._RemindGui := 0
        }

        try SoundBeep(880, 120)

        g := Theme.CreateGui("+AlwaysOnTop +ToolWindow", "End-of-Day Downloads Check")
        g.MarginX := 18
        g.MarginY := 14

        g.SetFont("s10 Bold c" Theme.WARNING, "Segoe UI")
        g.Add("Text", "w360", "🛡  END-OF-DAY DOWNLOADS CHECK  •  " FormatTime(, "h:mm tt"))
        g.SetFont("s11 c" Theme.TEXT, "Segoe UI")
        g.Add("Text", "xm y+8 w360", "You still have " itemCount " item" (itemCount == 1 ? "" : "s") " in your Downloads folder.")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+2 w360", "Clean up temporary and downloaded files before logging off.")

        cleanBtn  := g.Add("Button", "xm y+14 w140 h30 Default", "Open Cleanup")
        snoozeBtn := g.Add("Button", "x+8 yp w105 h30", "Snooze 15m")
        dismissBtn := g.Add("Button", "x+8 yp w99 h30", "Dismiss")

        cleanBtn.OnEvent("Click",   (*) => (CloseRemind(), this.OpenDownloadsCleanup()))
        snoozeBtn.OnEvent("Click",  (*) => (CloseRemind(), SetTimer(() => this._CheckSnoozedDownloads(), -900000), Theme.ShowToast("Downloads check snoozed 15m", 1400)))
        dismissBtn.OnEvent("Click", (*) => CloseRemind())
        g.OnEvent("Escape",         (*) => CloseRemind())
        g.OnEvent("Close",          (*) => CloseRemind())

        this._RemindGui := g
        g.Show("Center")

        CloseRemind() {
            if IsObject(this._RemindGui) {
                try this._RemindGui.Destroy()
                this._RemindGui := 0
            }
        }
    }

    static _CheckSnoozedDownloads() {
        cnt := this._CountDownloadsItems()
        if (cnt > 0)
            this._ShowEodDownloadsPrompt(cnt)
    }
}

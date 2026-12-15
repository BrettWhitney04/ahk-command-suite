#Requires AutoHotkey v2.0

; ==============================================================================
; modules/Utilities.ahk — Productivity & Text Formatting Utilities
;
; Sections:
;   1. Keep-Awake (Caffeine) Toggle via Win32 SetThreadExecutionState
;   2. Phone Formatter (555) 123-4567 & Sensitive ID Masker ****1234
;   3. Quick Countdown Reminder (Flexible duration parser + alert/snooze card)
; ==============================================================================

class Utilities {
    static KeepAwakeOn       := false
    static _AwakeTimerFn     := 0
    static OnKeepAwakeChange := 0
    static _ReminderGui      := 0
    static _ActiveReminders  := [] ; Array of {id, label, dueTime, timerFn}
    static _NextReminderId   := 1

    static Init(activeProfile := "home") {
        ; AHK modifiers: ^=Ctrl, !=Alt, +=Shift, #=Win (edit/comment out to customize)
        Hotkey("#!f", (*) => this.FormatPhoneNumber())
        Hotkey("#!m", (*) => this.MaskAccountNumber())

        if (activeProfile == "home") {
            CommandPalette.RegisterCommand("Keep-Awake (Caffeine): Toggle", (*) => this.ToggleKeepAwake(), "Clipboard, Files & Text / Text & Utilities", "", "Prevent Windows sleep & screen lock during exports/uploads (Home only)")
            OnExit((*) => this._DisableKeepAwake())
        }

        CommandPalette.RegisterCommand("Quick Countdown Reminder",           (*) => this.OpenReminderPrompt(), "Clipboard, Files & Text / Text & Utilities", "",          "Set a quick timer (e.g. '15m call customer' or '30s check export')")
        CommandPalette.RegisterCommand("Format Phone Number (555) 123-4567", (*) => this.FormatPhoneNumber(),  "Clipboard, Files & Text / Text & Utilities", "Win+Alt+F", "Format selected text (or clipboard) as (XXX) XXX-XXXX")
        CommandPalette.RegisterCommand("Mask Sensitive ID (****1234)",       (*) => this.MaskAccountNumber(),  "Clipboard, Files & Text / Text & Utilities", "Win+Alt+M", "Mask selected digits (or clipboard) down to **** + last 4 digits")
    }

    ; ==========================================================================
    ; 1. KEEP-AWAKE (CAFFEINE) TOGGLE
    ; ==========================================================================
    static ToggleKeepAwake(*) {
        if this.KeepAwakeOn {
            this._DisableKeepAwake()
            Theme.ShowToast("Keep-Awake OFF (normal sleep restored)", 1600)
        } else {
            this.KeepAwakeOn := true
            ; ES_CONTINUOUS (0x80000000) | ES_SYSTEM_REQUIRED (0x1) | ES_DISPLAY_REQUIRED (0x2)
            DllCall("kernel32\SetThreadExecutionState", "uint", 0x80000003)
            fn := () => DllCall("kernel32\SetThreadExecutionState", "uint", 0x80000003)
            this._AwakeTimerFn := fn
            SetTimer(fn, 45000)
            Theme.ShowToast("Keep-Awake ON — screen & sleep prevented", 1800, Theme.SUCCESS)
        }

        if IsObject(this.OnKeepAwakeChange)
            this.OnKeepAwakeChange.Call(this.KeepAwakeOn)
    }

    static _DisableKeepAwake() {
        if (this._AwakeTimerFn) {
            SetTimer(this._AwakeTimerFn, 0)
            this._AwakeTimerFn := 0
        }
        if this.KeepAwakeOn {
            this.KeepAwakeOn := false
            ; ES_CONTINUOUS (0x80000000) clears display/system lock
            DllCall("kernel32\SetThreadExecutionState", "uint", 0x80000000)
        }
    }

    ; ==========================================================================
    ; 2. PHONE FORMATTER & SENSITIVE ID MASKER
    ; ==========================================================================
    static FormatPhoneNumber(*) {
        res := this._CaptureSelectionOrClipboard()
        if (res.text == "") {
            Theme.ShowToast("No phone number selected or on clipboard", 1600, Theme.WARNING)
            return
        }

        digits := RegExReplace(res.text, "\D", "")
        if (StrLen(digits) == 11 && SubStr(digits, 1, 1) == "1")
            digits := SubStr(digits, 2)

        if (StrLen(digits) != 10) {
            Theme.ShowToast("Need 10 digits to format phone (found " StrLen(digits) ")", 1800, Theme.WARNING)
            return
        }

        formatted := "(" SubStr(digits, 1, 3) ") " SubStr(digits, 4, 3) "-" SubStr(digits, 7, 4)
        this._ApplyTextResult(formatted, res.fromSelection)
        Theme.ShowToast("Formatted: " formatted, 1400, Theme.SUCCESS)
    }

    static MaskAccountNumber(*) {
        res := this._CaptureSelectionOrClipboard()
        if (res.text == "") {
            Theme.ShowToast("No number selected or on clipboard", 1600, Theme.WARNING)
            return
        }

        digits := RegExReplace(res.text, "\D", "")
        if (StrLen(digits) < 4) {
            Theme.ShowToast("Need at least 4 digits to mask", 1600, Theme.WARNING)
            return
        }

        masked := "****" SubStr(digits, -4)
        this._ApplyTextResult(masked, res.fromSelection)
        Theme.ShowToast("Masked: " masked, 1400, Theme.SUCCESS)
    }

    static _CaptureSelectionOrClipboard() {
        saved := ClipboardAll()
        origClip := A_Clipboard
        A_Clipboard := ""
        SendInput("^c")
        if ClipWait(0.3) {
            sel := Trim(A_Clipboard, " `t`r`n")
            A_Clipboard := saved
            if (sel != "")
                return {text: sel, fromSelection: true}
        }
        A_Clipboard := saved
        return {text: Trim(origClip, " `t`r`n"), fromSelection: false}
    }

    static _ApplyTextResult(newText, pasteIntoActive) {
        if pasteIntoActive {
            HotstringEngine.PasteText(newText)
        } else {
            A_Clipboard := newText
        }
    }

    ; ==========================================================================
    ; 3. QUICK COUNTDOWN REMINDER (Supports e.g. '15m call back', '30s', '1h30m')
    ; ==========================================================================
    static OpenReminderPrompt(*) {
        if IsObject(this._ReminderGui) {
            try this._ReminderGui.Destroy()
            this._ReminderGui := 0
        }

        g := Theme.CreateGui("+AlwaysOnTop", "Quick Countdown Reminder")
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s11 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "w390", "Quick Countdown Reminder")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "w390 y+2", "Examples: '15m Call customer back', '45s Check export', '1h30m Follow up'")

        g.SetFont("s11 c" Theme.TEXT, "Segoe UI")
        inputEdit := g.Add("Edit", "xm y+10 w390 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")

        startBtn  := g.Add("Button", "xm y+12 w130 h30 Default", "Start Reminder")
        cancelBtn := g.Add("Button", "x+8 yp w90 h30", "Cancel")

        ; Show any active reminders below with a Clear All option
        if (this._ActiveReminders.Length > 0) {
            g.SetFont("s9 Bold c" Theme.TEXT_MUTED, "Segoe UI")
            g.Add("Text", "xm y+14 w390", "Active Reminders (" this._ActiveReminders.Length "):")
            g.SetFont("s9 c" Theme.TEXT_SOFT, "Consolas")
            listText := ""
            for _, rem in this._ActiveReminders {
                secsLeft := Max(0, DateDiff(rem.dueTime, A_Now, "Seconds"))
                mLeft := secsLeft // 60
                sLeft := Mod(secsLeft, 60)
                listText .= Format("• {:02}:{:02} left — {}`r`n", mLeft, sLeft, rem.label)
            }
            g.Add("Edit", "xm y+4 w390 h68 +ReadOnly +VScroll Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200", RTrim(listText, "`r`n"))
            clearRemBtn := g.Add("Button", "xm y+8 w150 h26", "Cancel All Reminders")
            clearRemBtn.OnEvent("Click", (*) => (this.CancelAllReminders(), ClosePrompt()))
        }

        startBtn.OnEvent("Click",  (*) => SubmitReminder())
        cancelBtn.OnEvent("Click", (*) => ClosePrompt())
        g.OnEvent("Escape",        (*) => ClosePrompt())
        g.OnEvent("Close",         (*) => ClosePrompt())

        this._ReminderGui := g
        g.Show("Center")
        inputEdit.Focus()

        ClosePrompt() {
            if IsObject(this._ReminderGui) {
                try this._ReminderGui.Destroy()
                this._ReminderGui := 0
            }
        }

        SubmitReminder() {
            raw := Trim(inputEdit.Value)
            if (raw == "")
                return
            parsed := this.ParseDurationInput(raw)
            if (parsed.seconds <= 0) {
                Theme.ShowToast("Couldn't parse duration — try '15m Call back' or '30s'", 2200, Theme.WARNING)
                return
            }
            ClosePrompt()
            this.ScheduleReminder(parsed.seconds, parsed.label)
        }
    }

    static ParseDurationInput(raw) {
        totalSec := 0
        rest := Trim(raw)

        ; Match leading duration token like 1h30m, 15m, 45s, 2h, or bare integer (minutes)
        if RegExMatch(rest, "i)^((?:\d+\s*[hms]\s*)+)(.*)$", &m) {
            durPart := m[1]
            label := Trim(m[2])
            pos := 1
            while RegExMatch(durPart, "i)(\d+)\s*([hms])", &tok, pos) {
                val := Integer(tok[1])
                unit := StrLower(tok[2])
                if (unit == "h")
                    totalSec += val * 3600
                else if (unit == "m")
                    totalSec += val * 60
                else if (unit == "s")
                    totalSec += val
                pos := tok.Pos + tok.Len
            }
            return {seconds: totalSec, label: (label != "" ? label : "Timer Done")}
        }

        if RegExMatch(rest, "^(\d+)\s*(.*)$", &m) {
            mins := Integer(m[1])
            label := Trim(m[2])
            return {seconds: mins * 60, label: (label != "" ? label : mins "m Reminder")}
        }

        return {seconds: 0, label: ""}
    }

    static ScheduleReminder(seconds, label) {
        id := this._NextReminderId++
        due := DateAdd(A_Now, seconds, "Seconds")
        fn := this._MakeReminderCallback(id, label)
        rem := {id: id, label: label, dueTime: due, timerFn: fn}
        this._ActiveReminders.Push(rem)
        SetTimer(fn, -(seconds * 1000))

        fmtDue := FormatTime(due, "h:mm:ss tt")
        Theme.ShowToast("Reminder set (" fmtDue "): " label, 2000, Theme.SUCCESS)
    }

    static _MakeReminderCallback(id, label) {
        return (*) => this._TriggerReminder(id, label)
    }

    static _TriggerReminder(id, label) {
        for idx, rem in this._ActiveReminders {
            if (rem.id == id) {
                this._ActiveReminders.RemoveAt(idx)
                break
            }
        }

        try SoundBeep(880, 140)
        try SoundBeep(1175, 180)

        g := Theme.CreateGui("+AlwaysOnTop +ToolWindow", "Reminder")
        g.MarginX := 18
        g.MarginY := 14

        g.SetFont("s10 Bold c" Theme.WARNING, "Segoe UI")
        g.Add("Text", "w340", "⏰  REMINDER  •  " FormatTime(, "h:mm tt"))
        g.SetFont("s12 Bold c" Theme.TEXT, "Segoe UI")
        g.Add("Text", "xm y+8 w340", label)

        dismissBtn := g.Add("Button", "xm y+16 w120 h30 Default", "Dismiss")
        snoozeBtn  := g.Add("Button", "x+10 yp w110 h30", "Snooze 5m")
        snooze15   := g.Add("Button", "x+8 yp w100 h30", "Snooze 15m")

        dismissBtn.OnEvent("Click", (*) => g.Destroy())
        snoozeBtn.OnEvent("Click",  (*) => (g.Destroy(), this.ScheduleReminder(300, label)))
        snooze15.OnEvent("Click",   (*) => (g.Destroy(), this.ScheduleReminder(900, label)))
        g.OnEvent("Escape",         (*) => g.Destroy())
        g.OnEvent("Close",          (*) => g.Destroy())

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        rx := mL + ((mR - mL - gw) // 2)
        ry := mT + ((mB - mT - gh) // 2)
        g.Show("x" rx " y" ry)
    }

    static CancelAllReminders(*) {
        for _, rem in this._ActiveReminders {
            try SetTimer(rem.timerFn, 0)
        }
        count := this._ActiveReminders.Length
        this._ActiveReminders := []
        Theme.ShowToast("Cancelled " count " reminder" (count == 1 ? "" : "s"), 1400)
    }
}

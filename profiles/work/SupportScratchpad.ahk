#Requires AutoHotkey v2.0

; ==============================================================================
; profiles/work/SupportScratchpad.ahk — Support Scratchpad + Live Call Capture
;
; Sections:
;   1. State & Initialization (JSON history path, Ctrl+Shift+Space, Ctrl+T stamp)
;   2. Dark-Slate Scratchpad GUI (Live Call Bar, Fields, Checkboxes, Actions)
;   3. Live Call Timer, Retroactive CSV Logging & Caret-Safe Timestamping
;   4. JSON Persistence, History Archiving & Timer Sync
;   5. Copy / Paste as Call Log, Follow-Up Queue & Palette Provider
; ==============================================================================

class SupportScratchpad {
    ; --- 1. STATE & INITIALIZATION ---
    static HistoryPath     := ""
    static MaxHistory      := 50

    static _Gui            := 0
    static _Fields         := Map()
    static _Checks         := Map()
    static _HistDrop       := 0
    static _CallBtn        := 0
    static _LogCallBtn     := 0
    static _Data           := Map("draft", Map(), "history", [])
    static _Visible        := false
    static _PrevHwnd       := 0

    ; Built-in live call capture timer (works even BEFORE you have a Ticket #!)
    static CallActive      := false
    static CallStartTime   := 0
    static CallDurationSec := 0
    static _CallTimerFn    := 0

    static Init(historyPath, maxHistory := 50) {
        this.HistoryPath := historyPath
        this.MaxHistory := Max(5, Integer(maxHistory))
        this._LoadData()

        Hotkey("^+Space", (*) => this.Toggle())
        Hotkey("#!e",     (*) => this.SmartFillFromSelection())

        ; Ctrl+T inserts a live [h:mm tt] timestamp at cursor while Scratchpad is active
        HotIf((*) => this.IsActive())
        Hotkey("^t", (*) => this.InsertTimestampAtCursor())
        HotIf()

        CommandPalette.RegisterCommand("Support Scratchpad",                 (*) => this.Toggle(),                 "Work & Support / Scratchpad & Queues", "Ctrl+Shift+Space", "Toggle Support Scratchpad with live call timer & JSON history")
        CommandPalette.RegisterCommand("Support Scratchpad: Smart Auto-Fill", (*) => this.SmartFillFromSelection(), "Work & Support / Scratchpad & Queues", "Win+Alt+E",        "Parse selected text or clipboard into Scratchpad fields (Name, Company, Email, Phone, Ticket #)")
        CommandPalette.RegisterSearchProvider(() => this.GetPaletteItems())
    }

    static IsActive() {
        return IsObject(this._Gui) && WinActive("ahk_id " this._Gui.Hwnd)
    }

    static GetCurrentTicket() {
        if (this._Fields.Count > 0 && this._Fields.Has("ticket"))
            return Trim(this._Fields["ticket"].Value, " `t`r`n")
        if (this._Data.Has("draft") && this._Data["draft"] is Map && this._Data["draft"].Has("ticket"))
            return Trim(String(this._Data["draft"]["ticket"]), " `t`r`n")
        return ""
    }

    ; --- 2. DARK-SLATE SCRATCHPAD GUI ---

    static Toggle(*) {
        if !IsObject(this._Gui)
            this._BuildGui()

        if (this._Visible && WinExist("ahk_id " this._Gui.Hwnd)) {
            this._SaveDraftOnly()
            this._Gui.Hide()
            this._Visible := false
        } else {
            try {
                curWin := WinGetID("A")
                if (curWin != this._Gui.Hwnd)
                    this._PrevHwnd := curWin
            }
            this._RefreshHistoryDropdown()
            this._Gui.Show()
            this._Visible := true
            this._Fields["company"].Focus()
        }
    }

    static OpenWithRecord(rec) {
        if !IsObject(this._Gui)
            this._BuildGui()
        this._ApplyRecordToFields(rec)
        this._SaveDraftOnly()
        this._RefreshHistoryDropdown()
        this._Gui.Show()
        this._Visible := true
        this._Fields["notes"].Focus()
    }

    static _BuildGui() {
        g := Theme.CreateGui("+AlwaysOnTop +ToolWindow", "Support Scratchpad")
        g.MarginX := 14
        g.MarginY := 10

        ; Live Call Capture Bar (works even before creating a helpdesk ticket)
        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        this._CallBtn    := g.Add("Button", "xm ym w136 h28 -Tabstop", "Start Call")
        this._LogCallBtn := g.Add("Button", "x+6 yp w114 h28 -Tabstop Disabled", "Log Call Time")
        newTktBtn        := g.Add("Button", "x+6 yp w110 h28 -Tabstop", "New Ticket")

        ; History selector bar (-Tabstop so Tab jumps cleanly between text fields)
        g.SetFont("s9 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm y+10", "History (JSON):")
        g.SetFont("s9 c" Theme.TEXT, "Segoe UI")
        this._HistDrop := g.Add("DropDownList", "xm y+4 w270 -Tabstop Background" Theme.BG_SURFACE " c" Theme.TEXT)
        loadBtn := g.Add("Button", "x+6 yp-1 w52 h24 -Tabstop", "Load")
        delBtn  := g.Add("Button", "x+4 yp w42 h24 -Tabstop", "Del")

        ; Support input fields with one-click Copy buttons (-Tabstop on Copy buttons for smooth Tab flow)
        fields := [
            {key: "company",    label: "Company / Account:"},
            {key: "contact",    label: "Contact Name:"},
            {key: "ticket",     label: "Ticket #:"},
            {key: "email",      label: "Email Address:"},
            {key: "phone",      label: "Phone Number:"},
            {key: "additional", label: "Issue / Summary:"}
        ]

        this._Fields := Map()
        for idx, f in fields {
            yOpt := (idx == 1) ? "xm y+10" : "xm y+6"
            g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
            g.Add("Text", yOpt, f.label)
            g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
            ed := g.Add("Edit", "xm y+2 w308 +Tabstop Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
            cp := g.Add("Button", "x+6 yp-1 w58 h26 -Tabstop", "Copy")
            this._Fields[f.key] := ed
            cp.OnEvent("Click", this._MakeFieldCopyHandler(f.key, RTrim(f.label, ":")))
        }

        ; If user types/pastes a Ticket # while a #PENDING TicketTimer is running, update the HUD live
        this._Fields["ticket"].OnEvent("Change", (*) => TicketTimer.AssignPendingTicket(this._Fields["ticket"].Value))

        ; Quick Verification Checkboxes + 1-Click Timestamp button (Ctrl+T)
        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        this._Checks := Map()
        this._Checks["verified"] := g.Add("CheckBox", "xm y+10 -Tabstop c" Theme.TEXT_SOFT, "Verified")
        this._Checks["admin"]    := g.Add("CheckBox", "x+14 yp -Tabstop c" Theme.TEXT_SOFT, "Admin")
        this._Checks["priority"] := g.Add("CheckBox", "x+14 yp -Tabstop c" Theme.TEXT_SOFT, "Priority")
        stampBtn := g.Add("Button", "x+18 yp-3 w112 h24 -Tabstop", "+ Time (Ctrl+T)")

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        g.Add("Text", "xm y+8", "Troubleshooting / Call Notes:")
        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        this._Fields["notes"] := g.Add("Edit", "xm y+2 w372 h140 +Tabstop +Multi +VScroll +WantReturn Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")

        ; Bottom Action Rows
        copyAllBtn := g.Add("Button", "xm y+12 w118 h30 -Tabstop", "Copy All")
        saveBtn    := g.Add("Button", "x+8 yp w118 h30 -Tabstop", "Save to History")
        clearBtn   := g.Add("Button", "x+8 yp w120 h30 -Tabstop", "New / Clear")

        callLogBtn := g.Add("Button", "xm y+8 w136 h30 -Tabstop", "Paste as Call Log")
        timerBtn   := g.Add("Button", "x+6 yp w114 h30 -Tabstop", "Start Timer")
        queueBtn   := g.Add("Button", "x+6 yp w110 h30 -Tabstop", "+ Follow-Up")

        ; Wire Events
        this._CallBtn.OnEvent("Click",    (*) => this.ToggleCallTimer())
        this._LogCallBtn.OnEvent("Click", (*) => this.LogCapturedCallTime())
        newTktBtn.OnEvent("Click",        (*) => WorkProfile.OpenNewTicket())
        stampBtn.OnEvent("Click",         (*) => this.InsertTimestampAtCursor())

        loadBtn.OnEvent("Click",    (*) => this._LoadSelectedHistory())
        delBtn.OnEvent("Click",     (*) => this._DeleteSelectedHistory())
        copyAllBtn.OnEvent("Click", (*) => this._CopyAll())
        saveBtn.OnEvent("Click",    (*) => this._SaveToHistory(true))
        clearBtn.OnEvent("Click",   (*) => this._ArchiveAndClear())
        callLogBtn.OnEvent("Click", (*) => this._PasteAsCallLog())
        timerBtn.OnEvent("Click",   (*) => this._StartTimerFromScratchpad())
        queueBtn.OnEvent("Click",   (*) => this._SendToFollowUpQueue())

        g.OnEvent("Close",  (*) => (this._SaveDraftOnly(), g.Hide(), this._Visible := false))
        g.OnEvent("Escape", (*) => (this._SaveDraftOnly(), g.Hide(), this._Visible := false))

        this._Gui := g
        this._ApplyRecordToFields(this._Data["draft"])
        this._RefreshHistoryDropdown()
    }

    static _MakeFieldCopyHandler(key, displayName := "") {
        lbl := (displayName != "") ? displayName : key
        return (*) => (
            A_Clipboard := this._Fields[key].Value,
            Theme.ShowToast("Copied " lbl, 900)
        )
    }

    ; --- 3. LIVE CALL TIMER, RETROACTIVE LOGGING & CARET-SAFE TIMESTAMPING ---

    static ToggleCallTimer(*) {
        if (!this.CallActive) {
            this.CallActive := true
            this.CallStartTime := A_Now
            this.CallDurationSec := 0

            ; If Phone field is blank and clipboard holds a 10-digit phone #, auto-fill & format it!
            if (Trim(this._Fields["phone"].Value) == "") {
                autoPhone := this._TryFormatPhone(A_Clipboard)
                if (autoPhone != "")
                    this._Fields["phone"].Value := autoPhone
            }

            this._AppendNoteLine("[" FormatTime(, "h:mm tt") " — Call Started]")
            this._CallBtn.Text := "End Call (00:00)"
            this._LogCallBtn.Opt("-Disabled")

            fn := () => this._TickCallTimer()
            this._CallTimerFn := fn
            SetTimer(fn, 1000)
            Theme.ShowToast("Call timer started", 1200, Theme.SUCCESS)
        } else {
            this._StopCallTimer(true)
        }
    }

    static _TickCallTimer() {
        if (!this.CallActive || !IsObject(this._CallBtn))
            return
        this.CallDurationSec := Max(0, DateDiff(A_Now, this.CallStartTime, "Seconds"))
        this._CallBtn.Text := "End Call (" this._FormatDuration(this.CallDurationSec) ")"
    }

    static _StopCallTimer(appendStamp := true) {
        if (this._CallTimerFn) {
            SetTimer(this._CallTimerFn, 0)
            this._CallTimerFn := 0
        }
        if (this.CallActive) {
            this.CallDurationSec := Max(0, DateDiff(A_Now, this.CallStartTime, "Seconds"))
            this.CallActive := false
            if IsObject(this._CallBtn)
                this._CallBtn.Text := "Start Call"
            if appendStamp {
                durStr := this._FormatDuration(this.CallDurationSec)
                this._AppendNoteLine("[" FormatTime(, "h:mm tt") " — Call Ended | " durStr "]")
                Theme.ShowToast("Call ended (" durStr ") — click 'Log Call Time' once you have Ticket #", 2400, Theme.ACCENT)
            }
        }
    }

    static LogCapturedCallTime(*) {
        if (this.CallActive)
            this._StopCallTimer(true)

        if (!this.CallStartTime) {
            Theme.ShowToast("Start a call first before logging call time", 1600, Theme.WARNING)
            return
        }

        tkt := Trim(this._Fields["ticket"].Value, " `t`r`n")
        if (tkt == "") {
            ; Open dark-slate prompt so you can enter/paste the newly created Ticket #
            clip := Trim(A_Clipboard, " `t`r`n")
            suggested := (clip != "" && !InStr(clip, "`n") && StrLen(clip) <= 24) ? clip : ""
            TicketTimer._PromptTicketAndLog(suggested, this.CallStartTime, this.CallDurationSec)
            return
        }

        if TicketTimer.LogCompletedDuration(tkt, this.CallStartTime, this.CallDurationSec) {
            this.CallStartTime := 0
            this.CallDurationSec := 0
            this._LogCallBtn.Opt("+Disabled")
        }
    }

    static _StartTimerFromScratchpad() {
        tkt := Trim(this._Fields["ticket"].Value, " `t`r`n")
        if (tkt != "")
            TicketTimer.StartForTicket(tkt, false)
        else
            TicketTimer.StartPending()
    }

    static InsertTimestampAtCursor(*) {
        if !this._Fields.Has("notes")
            return
        ed := this._Fields["notes"]
        selStart := 0
        selEnd := 0
        DllCall("SendMessage", "ptr", ed.Hwnd, "uint", 0x00B0, "uint*", &selStart, "uint*", &selEnd)
        ed.Focus()
        SendMessage(0x00B1, selStart, selEnd, ed.Hwnd)
        stamp := "[" FormatTime(, "h:mm tt") "] "
        SendMessage(0x00C2, 1, StrPtr(stamp), ed.Hwnd)
    }

    static _AppendNoteLine(lineText) {
        if !this._Fields.Has("notes")
            return
        ed := this._Fields["notes"]
        cur := ed.Value
        ed.Value := (Trim(cur) == "") ? (lineText "`r`n") : (RTrim(cur, "`r`n") "`r`n" lineText "`r`n")
        len := StrLen(ed.Value)
        SendMessage(0x00B1, len, len, ed.Hwnd)
    }

    static _FormatDuration(totalSec) {
        hrs := totalSec // 3600
        mins := Mod(totalSec // 60, 60)
        secs := Mod(totalSec, 60)
        return (hrs > 0) ? Format("{:02}:{:02}:{:02}", hrs, mins, secs) : Format("{:02}:{:02}", mins, secs)
    }

    static _TryFormatPhone(raw) {
        s := Trim(String(raw), " `t`r`n")
        if (s == "" || StrLen(s) > 22)
            return ""
        digits := RegExReplace(s, "\D", "")
        if (StrLen(digits) == 11 && SubStr(digits, 1, 1) == "1")
            digits := SubStr(digits, 2)
        if (StrLen(digits) != 10)
            return ""
        return "(" SubStr(digits, 1, 3) ") " SubStr(digits, 4, 3) "-" SubStr(digits, 7, 4)
    }

    static ParseContactText(rawText) {
        raw := Trim(String(rawText), " `t`r`n")
        res := Map("company", "", "contact", "", "ticket", "", "email", "", "phone", "", "additional", "")
        if (raw == "")
            return res

        ; 1. Email address
        if RegExMatch(raw, "([A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,})", &em)
            res["email"] := em[1]

        ; 2. Ticket # (labeled or #digits)
        if RegExMatch(raw, "i)(?:ticket|case|ref|inc)\s*#?\s*:?\s*(\d{4,10})\b", &tm)
            res["ticket"] := tm[1]
        else if RegExMatch(raw, "#(\d{4,10})\b", &tm)
            res["ticket"] := tm[1]

        ; 3. US Phone number (skip IDs immediately prefixed by '#')
        pos := 1
        while RegExMatch(raw, "(?:\+?1[\s.\-]?)?(?:\(\d{3}\)|\d{3})[\s.\-]?\d{3}[\s.\-]?\d{4}\b", &pm, pos) {
            before := (pm.Pos > 1) ? SubStr(raw, pm.Pos - 1, 1) : ""
            if (before != "#" && !(before ~= "[A-Za-z0-9]")) {
                fmtPhone := this._TryFormatPhone(pm[0])
                if (fmtPhone != "") {
                    res["phone"] := fmtPhone
                    break
                }
            }
            pos := pm.Pos + pm.Len
        }

        ; 4. Explicit labeled lines & signature fallbacks
        sigCompany := ""
        sigContact := ""
        norm := StrReplace(raw, "`r`n", "`n")
        Loop Parse, norm, "`n" {
            line := Trim(A_LoopField, " `t")
            if (line == "")
                continue

            if RegExMatch(line, "i)^(?:company|organization|org|customer|client|account|business)\s*:\s*(.+)$", &m) {
                if (res["company"] == "")
                    res["company"] := Trim(m[1])
                continue
            }
            if RegExMatch(line, "i)^(?:caller\s*name|contact\s*name|requester\s*name|requester|caller|contact|name|from)\s*:\s*(.+)$", &m) {
                if (res["contact"] == "") {
                    cleanedName := RegExReplace(m[1], "\s*<[^>]+>\s*", "")
                    cleanedName := Trim(RegExReplace(cleanedName, "\s*\([^)]*@[^)]*\)\s*", ""), ' "`'<>')
                    if (cleanedName != "" && !InStr(cleanedName, "@"))
                        res["contact"] := cleanedName
                }
                continue
            }
            if RegExMatch(line, "i)^(?:subject|issue(?:\s*reported)?|summary|re)\s*:\s*(.+)$", &m) {
                if (res["additional"] == "")
                    res["additional"] := Trim(m[1])
                continue
            }

            ; Signature heuristics (ignore lines containing email, URL, phone, #ticket, or label:)
            if (InStr(line, "@") || (line ~= "i)https?://|www\.") || InStr(line, ":"))
                continue
            if (this._TryFormatPhone(line) != "" || (line ~= "(?:\(\d{3}\)|\d{3})[\s.\-]?\d{3}[\s.\-]?\d{4}"))
                continue
            if (line ~= "#\d{4,10}")
                continue

            if (sigCompany == "" && StrLen(line) <= 65 && (line ~= "i)\b(?:LLC|Inc\.?|Corp\.?|Corporation|Ltd\.?|Co\.|Group|Services|Solutions|Systems|Technologies|Partners|Consulting|Medical|Dental|Law|Enterprises)\b")) {
                sigCompany := line
                continue
            }
            if (sigContact == "" && (line ~= "^[A-Z][A-Za-z'’\-]+(?:\s+[A-Z]\.?)?\s+[A-Z][A-Za-z'’\-]+$") && StrLen(line) <= 45) {
                sigContact := line
                continue
            }
        }

        if (res["company"] == "" && sigCompany != "")
            res["company"] := sigCompany
        if (res["contact"] == "" && sigContact != "" && sigContact != res["company"])
            res["contact"] := sigContact

        return res
    }

    static SmartFillFromSelection(*) {
        try UsageTracker.Record("CMD", "Support Scratchpad: Smart Auto-Fill")
        raw := ""
        try {
            HotstringEngine.IsPasting := true
            saved := ClipboardAll()
            A_Clipboard := ""
            SendInput("^c")
            if ClipWait(0.35, 0)
                raw := A_Clipboard
            A_Clipboard := saved
            if (Trim(raw, " `t`r`n") == "")
                raw := A_Clipboard
        } catch {
            try raw := A_Clipboard
        } finally {
            HotstringEngine.IgnoreClipboardUntil := A_TickCount + 350
            try HotstringEngine.IsPasting := false
        }

        parsed := this.ParseContactText(raw)
        filledLabels := []
        labelMap := Map(
            "company", "Company",
            "contact", "Contact",
            "ticket",  "Ticket #",
            "email",   "Email",
            "phone",   "Phone",
            "additional", "Issue"
        )
        for _, k in ["company", "contact", "ticket", "email", "phone", "additional"] {
            if (parsed[k] != "")
                filledLabels.Push(labelMap[k])
        }

        if (filledLabels.Length == 0) {
            Theme.ShowToast("No contact info detected to auto-fill", 1600, Theme.WARNING)
            return
        }

        if !IsObject(this._Gui)
            this._BuildGui()

        ; Archive current record first if incoming text belongs to a different Ticket #
        curRec := this._ReadFieldsAsRecord()
        curTkt := curRec.Has("ticket") ? Trim(String(curRec["ticket"])) : ""
        if (parsed["ticket"] != "" && curTkt != "" && parsed["ticket"] != curTkt && this._RecordHasContent(curRec)) {
            this.ArchiveRecord(curRec)
            for _, ctrl in this._Fields
                ctrl.Value := ""
            for _, chk in this._Checks
                chk.Value := 0
        }

        for _, k in ["company", "contact", "ticket", "email", "phone", "additional"] {
            if (parsed[k] != "" && this._Fields.Has(k))
                this._Fields[k].Value := parsed[k]
        }

        this._SaveDraftOnly()
        this._RefreshHistoryDropdown()
        this._Gui.Show()
        this._Visible := true
        if (Trim(this._Fields["company"].Value) == "")
            this._Fields["company"].Focus()
        else
            this._Fields["notes"].Focus()

        summary := ""
        for idx, lbl in filledLabels
            summary .= (idx > 1 ? ", " : "") lbl
        Theme.ShowToast("Auto-filled: " summary, 1800, Theme.SUCCESS)
    }

    ; --- 4. JSON PERSISTENCE, HISTORY ARCHIVING & TIMER SYNC ---

    static _ReadFieldsAsRecord() {
        rec := Map()
        for k, ctrl in this._Fields
            rec[k] := ctrl.Value
        for k, chk in this._Checks
            rec[k] := chk.Value ? 1 : 0
        return rec
    }

    static _ApplyRecordToFields(rec) {
        if !(rec is Map)
            return
        for k, ctrl in this._Fields
            ctrl.Value := rec.Has(k) ? String(rec[k]) : ""
        for k, chk in this._Checks
            chk.Value := (rec.Has(k) && rec[k]) ? 1 : 0
    }

    static _RecordHasContent(rec) {
        if !(rec is Map)
            return false
        for k, v in rec {
            if (k == "verified" || k == "admin" || k == "priority" || k == "id" || k == "timestamp")
                continue
            if (Trim(String(v)) != "")
                return true
        }
        return false
    }

    static _LoadData() {
        this._Data := Map("draft", Map(), "history", [])
        if (this.HistoryPath == "" || !FileExist(this.HistoryPath))
            return
        try {
            loaded := Json.LoadFile(this.HistoryPath)
            if (loaded is Map) {
                if (loaded.Has("draft") && loaded["draft"] is Map)
                    this._Data["draft"] := loaded["draft"]
                if (loaded.Has("history") && loaded["history"] is Array)
                    this._Data["history"] := loaded["history"]
            }
        }
    }

    static _PersistData() {
        if (this.HistoryPath != "")
            try Json.SaveFile(this.HistoryPath, this._Data, 2)
    }

    static _SaveDraftOnly() {
        if (this._Fields.Count == 0)
            return
        this._Data["draft"] := this._ReadFieldsAsRecord()
        this._PersistData()
    }

    static SyncTicket(ticket) {
        curRec := (this._Fields.Count > 0) ? this._ReadFieldsAsRecord() : this._Data["draft"]
        if !(curRec is Map)
            curRec := Map()

        curTicket := curRec.Has("ticket") ? Trim(String(curRec["ticket"])) : ""

        if (curTicket != "" && curTicket != ticket && this._RecordHasContent(curRec)) {
            this.ArchiveRecord(curRec)
            curRec := Map()
            for _, k in ["company", "contact", "ticket", "email", "phone", "additional", "notes"]
                curRec[k] := ""
            for _, ck in ["verified", "admin", "priority"]
                curRec[ck] := 0
        }

        curRec["ticket"] := ticket
        this._Data["draft"] := curRec
        if (this._Fields.Count > 0)
            this._ApplyRecordToFields(curRec)
        this._PersistData()
        this._RefreshHistoryDropdown()
    }

    static ArchiveRecord(rec) {
        if !(rec is Map) || !this._RecordHasContent(rec)
            return false

        snap := Map()
        for k, v in rec
            snap[k] := v
        snap["timestamp"] := FormatTime(, "yyyy-MM-dd HH:mm")
        snap["id"] := FormatTime(, "yyyyMMddHHmmss")

        hist := this._Data["history"]
        updatedExisting := false
        if (hist.Length > 0 && hist[1] is Map) {
            top := hist[1]
            tkt := snap.Has("ticket") ? String(snap["ticket"]) : ""
            comp := snap.Has("company") ? String(snap["company"]) : ""
            sameTicket := (tkt != "" && top.Has("ticket") && top["ticket"] == tkt)
            sameCompany := (tkt == "" && comp != "" && top.Has("company") && top["company"] == comp)
            if (sameTicket || sameCompany) {
                hist[1] := snap
                updatedExisting := true
            }
        }
        if !updatedExisting
            hist.InsertAt(1, snap)

        while (hist.Length > this.MaxHistory)
            hist.Pop()
        return updatedExisting
    }

    static _SaveToHistory(showToast := true) {
        rec := this._ReadFieldsAsRecord()
        if !this._RecordHasContent(rec) {
            if showToast
                Theme.ShowToast("Nothing to save", 1100, Theme.WARNING)
            return
        }

        updatedExisting := this.ArchiveRecord(rec)
        this._Data["draft"] := this._ReadFieldsAsRecord()
        this._PersistData()
        this._RefreshHistoryDropdown()

        if showToast
            Theme.ShowToast(updatedExisting ? "Updated history entry" : "Saved to scratchpad history", 1400, Theme.SUCCESS)
    }

    static _RefreshHistoryDropdown() {
        if !IsObject(this._HistDrop)
            return
        hist := this._Data["history"]
        labels := []
        for _, item in hist {
            if !(item is Map)
                continue
            ts   := item.Has("timestamp") ? String(item["timestamp"]) : ""
            tkt  := item.Has("ticket")    ? Trim(String(item["ticket"])) : ""
            comp := item.Has("company")   ? Trim(String(item["company"])) : ""
            cont := item.Has("contact")   ? Trim(String(item["contact"])) : ""
            parts := ts
            if (tkt != "")
                parts .= " | #" tkt
            if (comp != "")
                parts .= " | " comp
            else if (cont != "")
                parts .= " | " cont
            labels.Push(parts)
        }
        this._HistDrop.Delete()
        if (labels.Length > 0) {
            this._HistDrop.Add(labels)
            this._HistDrop.Choose(1)
        }
    }

    static _LoadSelectedHistory() {
        idx := this._HistDrop.Value
        hist := this._Data["history"]
        if (idx < 1 || idx > hist.Length)
            return
        this._ApplyRecordToFields(hist[idx])
        this._SaveDraftOnly()
        Theme.ShowToast("Loaded history entry #" idx, 1100)
    }

    static _DeleteSelectedHistory() {
        idx := this._HistDrop.Value
        hist := this._Data["history"]
        if (idx < 1 || idx > hist.Length)
            return
        hist.RemoveAt(idx)
        this._PersistData()
        this._RefreshHistoryDropdown()
        Theme.ShowToast("Deleted history entry", 1100)
    }

    static _ArchiveAndClear() {
        if (this.CallActive)
            this._StopCallTimer(false)
        this.CallStartTime := 0
        this.CallDurationSec := 0
        if IsObject(this._LogCallBtn)
            this._LogCallBtn.Opt("+Disabled")

        rec := this._ReadFieldsAsRecord()
        if this._RecordHasContent(rec)
            this._SaveToHistory(false)

        for _, ctrl in this._Fields
            ctrl.Value := ""
        for _, chk in this._Checks
            chk.Value := 0
        this._SaveDraftOnly()
        Theme.ShowToast("Archived & cleared scratchpad", 1200)
        this._Fields["company"].Focus()
    }

    ; --- 5. COPY / PASTE AS CALL LOG, FOLLOW-UP QUEUE & PALETTE PROVIDER ---

    static _CopyAll() {
        rec := this._ReadFieldsAsRecord()
        A_Clipboard := this._FormatSummary(rec)
        this._SaveDraftOnly()
        Theme.ShowToast("All scratchpad info copied!", 1300, Theme.SUCCESS)
    }

    static _FormatSummary(rec) {
        g := (k) => (rec is Map && rec.Has(k)) ? String(rec[k]) : ""
        phoneVal := g("phone")
        fmtPhone := this._TryFormatPhone(phoneVal)
        if (fmtPhone != "")
            phoneVal := fmtPhone
        return "Company / Account: " g("company") "`n"
            . "Contact Name: " g("contact") "`n"
            . "Ticket #: " g("ticket") "`n"
            . "Email Address: " g("email") "`n"
            . "Phone Number: " phoneVal "`n"
            . "Issue / Summary: " g("additional") "`n"
            . "Troubleshooting / Call Notes: " g("notes")
    }

    static _PasteAsCallLog() {
        if (this.CallActive)
            this._StopCallTimer(true)

        rec := this._ReadFieldsAsRecord()
        this._SaveDraftOnly()

        comp  := Trim(rec["company"])
        name  := Trim(rec["contact"])
        email := rec["email"]
        phone := rec["phone"]
        fmtPhone := this._TryFormatPhone(phone)
        if (fmtPhone != "")
            phone := fmtPhone
        addl  := Trim(rec["additional"])
        notes := Trim(rec["notes"])

        verStr   := rec["verified"] ? "Yes" : "No"
        adminStr := rec["admin"]    ? "Yes" : "No"
        prioStr  := rec["priority"] ? "Yes" : "No"
        durLine  := (this.CallDurationSec > 0) ? ("Call Duration: " this._FormatDuration(this.CallDurationSec) "`n") : ""

        callLogText := "Source: Incoming phone call`n"
            . durLine
            . "Company: " comp "`n"
            . "Caller Name: " name "`n"
            . "Caller Verified (y/n): " verStr "`n"
            . "Email address: " email "`n"
            . "Call Back Number: " phone "`n"
            . "Admin or primary contact (y/n): " adminStr "`n"
            . "Priority / VIP (y/n): " prioStr "`n`n"
            . "Issue Reported:`n" (addl != "" ? addl "`n" : "") "`n"
            . "Troubleshooting Steps completed on call:`n" (notes != "" ? notes "`n" : "") "`n"
            . "Follow-Up Steps:"

        ; Hiding the active Scratchpad naturally returns focus to whichever window
        ; you were just clicked into (even if Scratchpad stayed open while you switched apps)
        padHwnd := this._Gui.Hwnd
        this._Gui.Hide()
        this._Visible := false
        WinWaitNotActive("ahk_id " padHwnd, , 0.5)
        Sleep(70)

        ; Only fall back to _PrevHwnd if Windows landed on the taskbar/desktop
        try {
            nowActive := WinGetID("A")
            nowCls := nowActive ? WinGetClass("ahk_id " nowActive) : ""
            if (!nowActive || (nowCls ~= "Shell_TrayWnd|WorkerW|Progman")) {
                if (this._PrevHwnd && WinExist("ahk_id " this._PrevHwnd)) {
                    WinActivate("ahk_id " this._PrevHwnd)
                    WinWaitActive("ahk_id " this._PrevHwnd, , 0.5)
                    Sleep(60)
                }
            }
        }
        HotstringEngine.PasteText(callLogText)
    }

    static _SendToFollowUpQueue() {
        rec := this._ReadFieldsAsRecord()
        if !this._RecordHasContent(rec) {
            Theme.ShowToast("Scratchpad is empty", 1200, Theme.WARNING)
            return
        }

        tkt  := Trim(rec["ticket"])
        comp := Trim(rec["company"])
        cont := Trim(rec["contact"])
        iss  := Trim(rec["additional"])

        parts := ""
        if (tkt != "")
            parts .= "#" tkt " - "
        if (comp != "")
            parts .= comp
        else if (cont != "")
            parts .= cont
        if (iss != "")
            parts .= (parts != "" && SubStr(parts, -2) != "- " ? ": " : "") iss

        if (Trim(parts) == "")
            parts := "Follow up with customer"

        FollowUpQueue.AddItem(parts)
        Theme.ShowToast("Added to Follow-Up Queue (Win+Alt+Q)", 1600, Theme.SUCCESS)
    }

    static GetPaletteItems() {
        items := []
        for _, rec in this._Data["history"] {
            if !(rec is Map)
                continue
            ts    := rec.Has("timestamp")  ? String(rec["timestamp"])  : ""
            comp  := rec.Has("company")    ? Trim(String(rec["company"]))    : ""
            cont  := rec.Has("contact")    ? Trim(String(rec["contact"]))    : ""
            tkt   := rec.Has("ticket")     ? Trim(String(rec["ticket"]))     : ""
            email := rec.Has("email")      ? Trim(String(rec["email"]))      : ""
            phone := rec.Has("phone")      ? Trim(String(rec["phone"]))      : ""
            addl  := rec.Has("additional") ? Trim(String(rec["additional"])) : ""
            notes := rec.Has("notes")      ? Trim(String(rec["notes"]))      : ""

            title := (comp != "" ? comp : (cont != "" ? cont : (tkt != "" ? "#" tkt : "Saved Contact")))
            detail := (tkt != "" ? "#" tkt "  •  " : "") (cont != "" && cont != title ? cont "  •  " : "") ts
            preview := "[Support Scratchpad  •  " ts "]`r`n" StrReplace(this._FormatSummary(rec), "`n", "`r`n")

            items.Push({
                kind: "PAD",
                title: title,
                category: "Scratchpad History",
                detail: detail,
                preview: preview,
                searchText: title " " comp " " cont " " tkt " " email " " phone " " addl " " notes " scratchpad history",
                onEnter: this._MakeOpenCallback(rec),
                onCopy: this._MakeCopyCallback(rec, title)
            })
        }
        return items
    }

    static _MakeOpenCallback(rec) {
        return (*) => this.OpenWithRecord(rec)
    }

    static _MakeCopyCallback(rec, title) {
        return (*) => (
            A_Clipboard := this._FormatSummary(rec),
            Theme.ShowToast("Copied contact: " title, 1400, Theme.SUCCESS)
        )
    }
}

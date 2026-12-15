#Requires AutoHotkey v2.0

; ==============================================================================
; profiles/work/FollowUpQueue.ahk — Persistent Ticket Follow-Up & Callback Queue
;
; Sections:
;   1. State & Initialization (JSON path, Win+Alt+Q hotkey, Command Palette)
;   2. Dark-Slate Follow-Up Queue Drawer GUI
;   3. Add, Toggle Done, Delete, Helpdesk Launch & Ticket Timer Integration
;   4. Persistent Local JSON Storage & Ticket # Auto-Extraction
; ==============================================================================

class FollowUpQueue {
    ; --- 1. STATE & INITIALIZATION ---
    static QueuePath       := ""
    static Items           := [] ; Array of Map("id", "ticket", "note", "done", "added")

    static _Gui            := 0
    static _HeaderCtrl     := 0
    static _InputCtrl      := 0
    static _ListCtrl       := 0
    static _Visible        := false
    static _DisplayedIdx   := [] ; Maps ListView row -> index in this.Items

    static Init(queuePath) {
        this.QueuePath := queuePath
        this._LoadData()

        Hotkey("#!q", (*) => this.Toggle())
        CommandPalette.RegisterCommand("Ticket Follow-Up Queue", (*) => this.Toggle(), "Work & Support / Scratchpad & Queues", "Win+Alt+Q", "Manage callbacks & ticket follow-ups with 1-click Helpdesk launch")
    }

    ; --- 2. DARK-SLATE FOLLOW-UP QUEUE DRAWER GUI ---

    static Toggle(*) {
        if !IsObject(this._Gui)
            this._BuildGui()

        if (this._Visible && WinExist("ahk_id " this._Gui.Hwnd)) {
            this._Gui.Hide()
            this._Visible := false
        } else {
            this._RefreshList()
            this._Gui.Show()
            this._Visible := true
            this._InputCtrl.Focus()
        }
    }

    static _BuildGui() {
        g := Theme.CreateGui("+AlwaysOnTop +ToolWindow", "Ticket Follow-Up Queue")
        g.MarginX := 14
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        this._HeaderCtrl := g.Add("Text", "w540", "Follow-Up Queue")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+2 w540", "Include #TicketID anywhere to enable 1-click ticket open & Timer start (double-click a row to open).")

        ; Quick-Add Row
        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        this._InputCtrl := g.Add("Edit", "xm y+10 w368 h28 +Tabstop Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
        try SendMessage(0x1501, 1, StrPtr("e.g. #123456 Call Alex @ 2pm  or  Follow up on escalated request"), this._InputCtrl.Hwnd)

        addBtn  := g.Add("Button", "x+6 yp-1 w74 h30 Default", "Add")
        clipBtn := g.Add("Button", "x+6 yp w86 h30 -Tabstop", "Clip #")

        ; Queue ListView
        g.SetFont("s10 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+10 w540 r11 -Multi +LV0x10000 Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200", ["Done", "Ticket #", "Follow-Up Note", "Added"])
        lv.ModifyCol(1, 46)
        lv.ModifyCol(2, 92)
        lv.ModifyCol(3, 294)
        lv.ModifyCol(4, 88)
        this._ListCtrl := lv

        ; Bottom Action Bar
        openBtn   := g.Add("Button", "xm y+12 w124 h30 -Tabstop", "Open Ticket")
        doneBtn   := g.Add("Button", "x+6 yp w98 h30 -Tabstop", "Toggle Done")
        timerBtn  := g.Add("Button", "x+6 yp w98 h30 -Tabstop", "Start Timer")
        delBtn    := g.Add("Button", "x+6 yp w86 h30 -Tabstop", "Delete")
        clearBtn  := g.Add("Button", "x+6 yp w104 h30 -Tabstop", "Clear Done")

        addBtn.OnEvent("Click",   (*) => this._AddFromInput())
        clipBtn.OnEvent("Click",  (*) => this._InsertClipboardTicket())
        lv.OnEvent("DoubleClick", (*) => this._OpenSelectedInHelpdesk())
        openBtn.OnEvent("Click",  (*) => this._OpenSelectedInHelpdesk())
        doneBtn.OnEvent("Click",  (*) => this._ToggleSelectedDone())
        timerBtn.OnEvent("Click", (*) => this._StartTimerFromSelected())
        delBtn.OnEvent("Click",   (*) => this._DeleteSelected())
        clearBtn.OnEvent("Click", (*) => this._ClearDone())

        g.OnEvent("Close",  (*) => (g.Hide(), this._Visible := false))
        g.OnEvent("Escape", (*) => (g.Hide(), this._Visible := false))

        this._Gui := g
        this._RefreshList()
    }

    ; --- 3. QUEUE ACTIONS (ADD, TOGGLE, HELPDESK LAUNCH, TIMER, DELETE) ---

    static _InsertClipboardTicket() {
        clip := Trim(A_Clipboard, " `t`r`n")
        if (clip == "") {
            Theme.ShowToast("Clipboard is empty", 1200, Theme.WARNING)
            return
        }
        prefix := (SubStr(clip, 1, 1) == "#") ? (clip " ") : ("#" clip " ")
        this._InputCtrl.Value := prefix this._InputCtrl.Value
        this._InputCtrl.Focus()
        len := StrLen(this._InputCtrl.Value)
        SendMessage(0xB1, len, len, this._InputCtrl.Hwnd)
    }

    static _AddFromInput() {
        raw := Trim(this._InputCtrl.Value)
        if (raw == "")
            return
        this.AddItem(raw)
        this._InputCtrl.Value := ""
        this._RefreshList()
        this._InputCtrl.Focus()
    }

    static AddItem(rawText) {
        ticket := this.ExtractTicketId(rawText)
        note := Trim(RegExReplace(rawText, "i)#?" ticket "\s*[-:–—]?\s*", "", , 1))
        if (note == "")
            note := rawText

        item := Map(
            "id", FormatTime(, "yyyyMMddHHmmss") "_" this.Items.Length,
            "ticket", ticket,
            "note", note,
            "done", 0,
            "added", FormatTime(, "MM/dd HH:mm")
        )
        this.Items.InsertAt(1, item)
        this._PersistData()
        return item
    }

    static _GetSelectedItemIndex() {
        if !IsObject(this._ListCtrl)
            return 0
        row := this._ListCtrl.GetNext(0, "Focused")
        if (row < 1 || row > this._DisplayedIdx.Length)
            return 0
        return this._DisplayedIdx[row]
    }

    static _OpenSelectedInHelpdesk() {
        idx := this._GetSelectedItemIndex()
        if !idx
            return
        item := this.Items[idx]
        tkt := item.Has("ticket") ? Trim(String(item["ticket"])) : ""
        if (tkt != "" && WorkProfile.IsTicketId(tkt)) {
            WorkProfile.OpenTicket(tkt)
        } else {
            note := item.Has("note") ? String(item["note"]) : ""
            WorkProfile.SearchHelpdesk(note)
        }
    }

    static _ToggleSelectedDone() {
        idx := this._GetSelectedItemIndex()
        if !idx
            return
        item := this.Items[idx]
        cur := (item.Has("done") && item["done"]) ? 1 : 0
        item["done"] := cur ? 0 : 1
        this._PersistData()
        this._RefreshList()
    }

    static _StartTimerFromSelected() {
        idx := this._GetSelectedItemIndex()
        if !idx
            return
        item := this.Items[idx]
        tkt := item.Has("ticket") ? Trim(String(item["ticket"])) : ""
        if (tkt == "") {
            Theme.ShowToast("No Ticket # on this follow-up item", 1500, Theme.WARNING)
            return
        }
        TicketTimer.StartForTicket(tkt, true)
    }

    static _DeleteSelected() {
        idx := this._GetSelectedItemIndex()
        if !idx
            return
        this.Items.RemoveAt(idx)
        this._PersistData()
        this._RefreshList()
    }

    static _ClearDone() {
        kept := []
        removed := 0
        for _, item in this.Items {
            if (item is Map && item.Has("done") && item["done"])
                removed++
            else
                kept.Push(item)
        }
        if (removed == 0) {
            Theme.ShowToast("No completed items to clear", 1200)
            return
        }
        this.Items := kept
        this._PersistData()
        this._RefreshList()
        Theme.ShowToast("Cleared " removed " completed follow-up" (removed == 1 ? "" : "s"), 1400, Theme.SUCCESS)
    }

    static _RefreshList() {
        if !IsObject(this._ListCtrl)
            return

        openIndices := []
        doneIndices := []
        for idx, item in this.Items {
            if !(item is Map)
                continue
            if (item.Has("done") && item["done"])
                doneIndices.Push(idx)
            else
                openIndices.Push(idx)
        }

        this._DisplayedIdx := []
        for _, i in openIndices
            this._DisplayedIdx.Push(i)
        for _, i in doneIndices
            this._DisplayedIdx.Push(i)

        this._HeaderCtrl.Value := "Follow-Up Queue  •  " openIndices.Length " open" (doneIndices.Length > 0 ? "  (" doneIndices.Length " done)" : "")

        lv := this._ListCtrl
        lv.Opt("-Redraw")
        lv.Delete()
        for _, idx in this._DisplayedIdx {
            item := this.Items[idx]
            isDone := (item.Has("done") && item["done"])
            badge := isDone ? "[✓]" : "[ ]"
            tkt := item.Has("ticket") && item["ticket"] != "" ? "#" item["ticket"] : "—"
            note := item.Has("note") ? String(item["note"]) : ""
            added := item.Has("added") ? String(item["added"]) : ""
            lv.Add(, badge, tkt, note, added)
        }
        lv.Opt("+Redraw")
    }

    ; --- 4. PERSISTENT JSON STORAGE & TICKET # EXTRACTION ---

    static ExtractTicketId(text) {
        ; Matches #123456, #SUP-1234, SUP-1234, INC0012345, or standalone 5-10 digit ticket IDs
        if RegExMatch(text, "i)#([A-Z]{2,8}[-_]?\d{3,10}|\d{3,12})\b", &m)
            return m[1]
        if RegExMatch(text, "i)(?:^|\s)([A-Z]{2,8}-\d{3,10}|INC\d{5,10})\b", &m)
            return m[1]
        if RegExMatch(text, "(?:^|\s)(\d{5,10})\b", &m)
            return m[1]
        return ""
    }

    static _LoadData() {
        this.Items := []
        if (this.QueuePath == "" || !FileExist(this.QueuePath))
            return
        try {
            loaded := Json.LoadFile(this.QueuePath)
            if (loaded is Map && loaded.Has("items") && loaded["items"] is Array)
                this.Items := loaded["items"]
        }
    }

    static _PersistData() {
        if (this.QueuePath != "")
            try Json.SaveFile(this.QueuePath, Map("items", this.Items), 2)
    }
}

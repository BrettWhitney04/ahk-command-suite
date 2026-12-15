#Requires AutoHotkey v2.0

; ==============================================================================
; profiles/work/CareerLog.ahk — Year-End Review, Wins, Stats & SOP Log (Win+Alt+L)
;
; Sections:
;   1. State & Initialization (JSON path, Win+Alt+L hotkey, categories)
;   2. Dark-Slate Capture & Review Browser GUI (Category, Ticket #, Filter, Preview)
;   3. Entry CRUD, Filtering, Helpdesk Ticket Launch & Markdown Review Export
;   4. Persistent Local JSON Storage (gitignored)
; ==============================================================================

class CareerLog {
    ; --- 1. STATE & INITIALIZATION ---
    static LogPath         := ""
    static Entries         := [] ; Array of Map("id", "date", "category", "ticket", "note")
    static Categories     := [
        "Win / Kudos",
        "Stat / Metric",
        "SOP / Process Gap",
        "Ticket Reopen / Lesson",
        "Project / Help",
        "Note / Reminder"
    ]

    static _Gui          := 0
    static _Visible      := false
    static _HeaderCtrl   := 0
    static _CatDrop      := 0
    static _TicketEdit   := 0
    static _NoteEdit     := 0
    static _FilterDrop   := 0
    static _SearchEdit   := 0
    static _ListCtrl     := 0
    static _PreviewCtrl  := 0
    static _DisplayedIdx := []

    static Init(logPath) {
        this.LogPath := logPath
        this._LoadData()

        Hotkey("#!l", (*) => this.Toggle())
        CommandPalette.RegisterCommand("Year-End Review / Brag Log", (*) => this.Toggle(), "Work & Support / Scratchpad & Queues", "Win+Alt+L", "Log wins, stats, SOP gaps & ticket reopens; export grouped review doc")
    }

    ; --- 2. DARK-SLATE CAPTURE & REVIEW BROWSER GUI ---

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
            this._NoteEdit.Focus()
        }
    }

    static _BuildGui() {
        g := Theme.CreateGui("+AlwaysOnTop +ToolWindow", "Year-End Review & Brag Log")
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        this._HeaderCtrl := g.Add("Text", "w620", "Year-End Review & Career Log")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+2 w620", "Capture wins, stats, SOP gaps, and ticket reopens in 2 seconds — export grouped Markdown anytime.")

        ; Quick-Capture Row: Category + Optional Ticket # + Clip #
        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        g.Add("Text", "xm y+10 w210", "Category:")
        g.Add("Text", "x+10 yp w150", "Ticket # (optional):")

        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        this._CatDrop := g.Add("DropDownList", "xm y+3 w210 +Tabstop Background" Theme.BG_SURFACE " c" Theme.TEXT " Choose1", this.Categories)
        this._TicketEdit := g.Add("Edit", "x+10 yp w140 +Tabstop Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
        clipBtn := g.Add("Button", "x+6 yp-1 w70 h26 -Tabstop", "Clip #")
        padBtn  := g.Add("Button", "x+6 yp w106 h26 -Tabstop", "Scratchpad #")

        ; Entry Note Box + Save Button
        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        g.Add("Text", "xm y+8", "Details (what happened, impact, stat, or SOP link):")
        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        this._NoteEdit := g.Add("Edit", "xm y+3 w620 h66 +Tabstop +Multi +VScroll +WantReturn Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")

        saveBtn := g.Add("Button", "xm y+8 w140 h30 Default", "Save Entry")
        clearBtn := g.Add("Button", "x+8 yp w90 h30 -Tabstop", "Clear")

        ; Filter & Search Bar
        g.SetFont("s9 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm y+14 w620", "Saved Entries:")

        filterOpts := ["All Categories"]
        for _, c in this.Categories
            filterOpts.Push(c)

        g.SetFont("s9 c" Theme.TEXT, "Segoe UI")
        this._FilterDrop := g.Add("DropDownList", "xm y+4 w190 -Tabstop Background" Theme.BG_SURFACE " c" Theme.TEXT " Choose1", filterOpts)
        this._SearchEdit := g.Add("Edit", "x+8 yp w422 h24 -Tabstop Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
        try SendMessage(0x1501, 1, StrPtr("Filter entries by keyword, date, or ticket #..."), this._SearchEdit.Hwnd)

        ; Entries ListView
        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+8 w620 r10 -Multi +LV0x10000 Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200", ["Date", "Category", "Ticket #", "Summary"])
        lv.ModifyCol(1, 86)
        lv.ModifyCol(2, 148)
        lv.ModifyCol(3, 82)
        lv.ModifyCol(4, 282)
        this._ListCtrl := lv

        ; Selected Entry Preview
        g.SetFont("s9 c" Theme.TEXT_SOFT, "Consolas")
        this._PreviewCtrl := g.Add("Edit", "xm y+8 w620 h64 +ReadOnly +Multi +VScroll Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200")

        ; Bottom Action Row
        exportCopyBtn := g.Add("Button", "xm y+12 w160 h30 -Tabstop", "Copy Review (Markdown)")
        exportFileBtn := g.Add("Button", "x+8 yp w160 h30 -Tabstop", "Export Review .md File")
        openZdBtn     := g.Add("Button", "x+8 yp w130 h30 -Tabstop", "Open Ticket #")
        delBtn        := g.Add("Button", "x+8 yp w138 h30 -Tabstop", "Delete Selected")

        ; Wire Events
        clipBtn.OnEvent("Click",       (*) => this._FillTicketFromClipboard())
        padBtn.OnEvent("Click",        (*) => this._FillTicketFromScratchpad())
        saveBtn.OnEvent("Click",       (*) => this._SaveFromForm())
        clearBtn.OnEvent("Click",      (*) => (this._TicketEdit.Value := "", this._NoteEdit.Value := "", this._NoteEdit.Focus()))
        this._FilterDrop.OnEvent("Change", (*) => this._RefreshList())
        this._SearchEdit.OnEvent("Change", (*) => this._RefreshList())
        lv.OnEvent("ItemFocus",        (*) => this._UpdatePreview())
        lv.OnEvent("Click",            (*) => this._UpdatePreview())
        lv.OnEvent("DoubleClick",      (*) => this._OpenSelectedTicket())
        exportCopyBtn.OnEvent("Click", (*) => this.CopyMarkdownReport())
        exportFileBtn.OnEvent("Click", (*) => this.ExportMarkdownFile())
        openZdBtn.OnEvent("Click",     (*) => this._OpenSelectedTicket())
        delBtn.OnEvent("Click",        (*) => this._DeleteSelected())

        g.OnEvent("Close",  (*) => (g.Hide(), this._Visible := false))
        g.OnEvent("Escape", (*) => (g.Hide(), this._Visible := false))

        this._Gui := g
        this._RefreshList()
    }

    ; --- 3. ENTRY CRUD, FILTERING, HELPDESK LAUNCH & MARKDOWN EXPORT ---

    static _FillTicketFromClipboard() {
        clip := Trim(A_Clipboard, " `t`r`n#")
        if (clip != "" && !InStr(clip, "`n") && StrLen(clip) <= 24)
            this._TicketEdit.Value := clip
        else
            Theme.ShowToast("Clipboard does not look like a Ticket #", 1300, Theme.WARNING)
    }

    static _FillTicketFromScratchpad() {
        tkt := SupportScratchpad.GetCurrentTicket()
        if (tkt != "")
            this._TicketEdit.Value := tkt
        else
            Theme.ShowToast("No Ticket # in Support Scratchpad", 1300, Theme.WARNING)
    }

    static _SaveFromForm() {
        note := Trim(StrReplace(this._NoteEdit.Value, "`r`n", "`n"))
        if (note == "") {
            Theme.ShowToast("Enter some details first", 1300, Theme.WARNING)
            return
        }

        cat := this._CatDrop.Text
        if (cat == "")
            cat := this.Categories[1]
        tkt := Trim(this._TicketEdit.Value, " `t`r`n#")

        this.AddEntry(cat, note, tkt)
        this._TicketEdit.Value := ""
        this._NoteEdit.Value := ""
        this._RefreshList()
        this._NoteEdit.Focus()
        Theme.ShowToast("Logged to Review Log (" cat ")", 1500, Theme.SUCCESS)
    }

    static AddEntry(category, note, ticket := "") {
        entry := Map(
            "id", FormatTime(, "yyyyMMddHHmmss") "_" this.Entries.Length,
            "date", FormatTime(, "yyyy-MM-dd"),
            "category", String(category),
            "ticket", Trim(String(ticket), " `t`r`n#"),
            "note", String(note)
        )
        this.Entries.InsertAt(1, entry)
        this._PersistData()
        return entry
    }

    static _RefreshList() {
        if !IsObject(this._ListCtrl)
            return

        selectedCat := IsObject(this._FilterDrop) ? this._FilterDrop.Text : "All Categories"
        q := IsObject(this._SearchEdit) ? StrLower(Trim(this._SearchEdit.Value)) : ""

        this._DisplayedIdx := []
        for idx, item in this.Entries {
            if !(item is Map)
                continue
            cat := item.Has("category") ? String(item["category"]) : ""
            if (selectedCat != "All Categories" && cat != selectedCat)
                continue
            if (q != "") {
                hay := StrLower(
                    (item.Has("date") ? item["date"] : "") " "
                    . cat " "
                    . (item.Has("ticket") ? item["ticket"] : "") " "
                    . (item.Has("note") ? item["note"] : "")
                )
                if !InStr(hay, q)
                    continue
            }
            this._DisplayedIdx.Push(idx)
        }

        thisYear := FormatTime(, "yyyy")
        yearCount := 0
        for _, e in this.Entries {
            if (e is Map && e.Has("date") && SubStr(String(e["date"]), 1, 4) == thisYear)
                yearCount++
        }
        this._HeaderCtrl.Value := "Year-End Review & Career Log  •  " yearCount " in " thisYear " (" this.Entries.Length " total)"

        lv := this._ListCtrl
        lv.Opt("-Redraw")
        lv.Delete()
        for _, idx in this._DisplayedIdx {
            e := this.Entries[idx]
            dt  := e.Has("date")     ? String(e["date"])     : ""
            cat := e.Has("category") ? String(e["category"]) : ""
            tkt := (e.Has("ticket") && e["ticket"] != "") ? ("#" e["ticket"]) : "—"
            oneLine := RegExReplace(e.Has("note") ? String(e["note"]) : "", "[\r\n]+", " ")
            lv.Add(, dt, cat, tkt, oneLine)
        }
        lv.Opt("+Redraw")

        if (this._DisplayedIdx.Length > 0) {
            lv.Modify(1, "Select Focus Vis")
            this._UpdatePreview(1)
        } else {
            this._PreviewCtrl.Value := "No matching review entries yet."
        }
    }

    static _UpdatePreview(forcedRow := 0) {
        if !IsObject(this._ListCtrl) || !IsObject(this._PreviewCtrl)
            return
        row := forcedRow ? forcedRow : this._ListCtrl.GetNext(0, "Focused")
        if (row < 1 || row > this._DisplayedIdx.Length)
            return
        e := this.Entries[this._DisplayedIdx[row]]
        tkt := (e.Has("ticket") && e["ticket"] != "") ? ("  •  Ticket #" e["ticket"]) : ""
        hdr := "[" e["date"] "  •  " e["category"] tkt "]`r`n"
        this._PreviewCtrl.Value := hdr StrReplace(String(e["note"]), "`n", "`r`n")
    }

    static _OpenSelectedTicket() {
        if !IsObject(this._ListCtrl)
            return
        row := this._ListCtrl.GetNext(0, "Focused")
        if (row < 1 || row > this._DisplayedIdx.Length)
            return
        e := this.Entries[this._DisplayedIdx[row]]
        tkt := e.Has("ticket") ? Trim(String(e["ticket"])) : ""
        if (tkt != "" && WorkProfile.IsTicketId(tkt))
            WorkProfile.OpenTicket(tkt)
        else
            Theme.ShowToast("Selected entry has no valid Ticket #", 1300, Theme.WARNING)
    }

    static _DeleteSelected() {
        if !IsObject(this._ListCtrl)
            return
        row := this._ListCtrl.GetNext(0, "Focused")
        if (row < 1 || row > this._DisplayedIdx.Length)
            return
        idx := this._DisplayedIdx[row]
        res := MsgBox("Delete this review log entry?", "Delete Entry", "YesNo Icon? 4096")
        if (res == "No")
            return
        this.Entries.RemoveAt(idx)
        this._PersistData()
        this._RefreshList()
    }

    static BuildMarkdownReport(yearFilter := "") {
        titleYear := (yearFilter != "") ? yearFilter : FormatTime(, "yyyy")
        grouped := Map()
        totalIncluded := 0

        for _, e in this.Entries {
            if !(e is Map)
                continue
            dt := e.Has("date") ? String(e["date"]) : ""
            if (yearFilter != "" && SubStr(dt, 1, 4) != yearFilter)
                continue
            cat := e.Has("category") ? String(e["category"]) : "Note / Reminder"
            if !grouped.Has(cat)
                grouped[cat] := []
            grouped[cat].Push(e)
            totalIncluded++
        }

        md := "# Year-End Review & Career Log (" titleYear ")`n`n"
        md .= "_Generated " FormatTime(, "yyyy-MM-dd h:mm tt") " • " totalIncluded " entries_`n`n"

        for _, cat in this.Categories {
            if !grouped.Has(cat)
                continue
            items := grouped[cat]
            md .= "## " cat " (" items.Length ")`n`n"
            for _, e in items {
                dt := e.Has("date") ? String(e["date"]) : ""
                tkt := (e.Has("ticket") && e["ticket"] != "") ? (" ``[#" e["ticket"] "]``") : ""
                note := StrReplace(String(e["note"]), "`n", "`n  ")
                md .= "- **" dt "**" tkt " — " note "`n"
            }
            md .= "`n"
        }
        return RTrim(md, "`n") "`n"
    }

    static CopyMarkdownReport(*) {
        if (this.Entries.Length == 0) {
            Theme.ShowToast("No entries to export yet", 1400, Theme.WARNING)
            return
        }
        A_Clipboard := this.BuildMarkdownReport()
        Theme.ShowToast("Copied Year-End Review Markdown to clipboard!", 1800, Theme.SUCCESS)
    }

    static ExportMarkdownFile(*) {
        if (this.Entries.Length == 0) {
            Theme.ShowToast("No entries to export yet", 1400, Theme.WARNING)
            return
        }
        SplitPath(this.LogPath, , &dir)
        if (dir == "")
            dir := A_ScriptDir "\config"
        outPath := dir "\Year_End_Review_" FormatTime(, "yyyy") ".md"
        try {
            f := FileOpen(outPath, "w", "UTF-8-RAW")
            f.Write(this.BuildMarkdownReport())
            f.Close()
            Theme.ShowToast("Exported: Year_End_Review_" FormatTime(, "yyyy") ".md", 2000, Theme.SUCCESS)
            OpenFileInVSCode(outPath)
        } catch as err {
            Theme.ShowToast("Export failed: " err.Message, 2200, Theme.DANGER)
        }
    }

    ; --- 4. PERSISTENT LOCAL JSON STORAGE ---

    static _LoadData() {
        this.Entries := []
        if (this.LogPath == "" || !FileExist(this.LogPath))
            return
        try {
            loaded := Json.LoadFile(this.LogPath)
            if (loaded is Map && loaded.Has("entries") && loaded["entries"] is Array)
                this.Entries := loaded["entries"]
        }
    }

    static _PersistData() {
        if (this.LogPath != "")
            try Json.SaveFile(this.LogPath, Map("entries", this.Entries), 2)
    }
}

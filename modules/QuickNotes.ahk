#Requires AutoHotkey v2.0

; ==============================================================================
; modules/QuickNotes.ahk — Universal Quick Notes / Sticky Scratchpad (Win+Alt+N)
;
; Sections:
;   1. State, Initialization & Persistent 3-Slot JSON Storage
;   2. Dark-Themed Sticky Note GUI (Always-on-Top Pin, Timestamps, Copy All)
;   3. Auto-Save & Timestamp Insertion Helpers
; ==============================================================================

class QuickNotes {
    ; --- 1. STATE & STORAGE ---
    static NotesPath        := ""
    static ActiveProfile    := "home"
    static OnSendToCareerLog := 0 ; Optional Work callback to open Year-End Review / Brag Log
    static SlotNames        := ["Scratch", "Today", "Snippets"]
    static ActiveSlot       := 1
    static SlotTexts        := ["", "", ""]
    static IsPinned         := true
    static _Gui             := 0
    static _EditCtrl        := 0
    static _CountCtrl       := 0
    static _PinChk          := 0
    static _SlotBtns        := []
    static _BoundSave       := 0

    static Init(notesPath, activeProfile := "home") {
        this.NotesPath     := (notesPath != "") ? Theme.ExpandEnvVars(String(notesPath)) : ""
        this.ActiveProfile := activeProfile
        this._BoundSave    := (*) => this._SaveData()
        this._LoadData()

        Hotkey("#!n", (*) => this.Toggle())

        ; Ctrl+T inserts a live [h:mm tt] timestamp at cursor while Quick Notes is active
        HotIf((*) => this.IsActive())
        Hotkey("^t", (*) => this.InsertTimestampAtCursor())
        HotIf()

        OnExit((*) => (this._FlushSave(), 0))

        CommandPalette.RegisterCommand(
            "Quick Notes / Sticky Scratchpad",
            (*) => this.Toggle(),
            "Clipboard, Files & Text / Text & Utilities",
            "Win+Alt+N",
            "Toggle lightweight 3-slot persistent scratchpad / sticky note (Home & Work)"
        )
    }

    static IsActive() {
        return IsObject(this._Gui) && WinActive("ahk_id " this._Gui.Hwnd)
    }

    static _LoadData() {
        this.ActiveSlot := 1
        this.SlotTexts  := ["", "", ""]
        this.IsPinned   := true
        if (this.NotesPath == "" || !FileExist(this.NotesPath))
            return
        try {
            data := Json.LoadFile(this.NotesPath)
            if !(data is Map)
                return
            if data.Has("activeSlot") {
                try {
                    s := Integer(data["activeSlot"])
                    if (s >= 1 && s <= 3)
                        this.ActiveSlot := s
                }
            }
            if data.Has("pinned")
                this.IsPinned := !!data["pinned"]
            if (data.Has("slots") && data["slots"] is Array) {
                Loop Min(3, data["slots"].Length)
                    this.SlotTexts[A_Index] := String(data["slots"][A_Index])
            }
        }
    }

    static _SaveData() {
        if IsObject(this._EditCtrl) {
            try this.SlotTexts[this.ActiveSlot] := this._EditCtrl.Value
        }
        if (this.NotesPath == "")
            return false
        try {
            SplitPath(this.NotesPath, , &dir)
            if (dir != "" && !DirExist(dir))
                DirCreate(dir)
            payload := Map(
                "activeSlot", this.ActiveSlot,
                "pinned",     this.IsPinned,
                "updatedAt",  FormatTime(, "yyyy-MM-dd HH:mm:ss"),
                "slots",      this.SlotTexts
            )
            Json.SaveFile(this.NotesPath, payload, 2)
            return true
        }
        return false
    }

    static _FlushSave() {
        try SetTimer(this._BoundSave, 0)
        return this._SaveData()
    }

    ; --- 2. STICKY NOTE GUI ---

    static Toggle(*) {
        try UsageTracker.Record("CMD", "Quick Notes / Sticky Scratchpad")
        if IsObject(this._Gui) && WinExist("ahk_id " this._Gui.Hwnd) && DllCall("IsWindowVisible", "ptr", this._Gui.Hwnd) {
            this._HideGui()
            return
        }
        this.Open()
    }

    static Open(*) {
        if IsObject(this._Gui) {
            try {
                this._Gui.Show()
                this._EditCtrl.Focus()
                return
            }
        }

        pinOpt := this.IsPinned ? "+AlwaysOnTop" : "-AlwaysOnTop"
        g := Theme.CreateGui(pinOpt " +Resize +MinSize420x300", "Quick Notes")
        g.MarginX := 12
        g.MarginY := 10

        ; Header row: Slot buttons + Pin checkbox + char/line count
        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        this._SlotBtns := []
        Loop 3 {
            idx := A_Index
            pos := (idx == 1) ? "xm ym w96 h26" : "x+6 ym w96 h26"
            btn := g.Add("Button", pos, idx ": " this.SlotNames[idx])
            btn.OnEvent("Click", this._MakeSlotHandler(idx))
            this._SlotBtns.Push(btn)
        }

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        this._PinChk := g.Add("CheckBox", "x+14 ym+4 c" Theme.TEXT_SOFT (this.IsPinned ? " Checked" : ""), "Pin")
        this._CountCtrl := g.Add("Text", "x+8 ym+4 w130 Right c" Theme.TEXT_MUTED, "")

        ; Multi-line editable scratchpad
        g.SetFont("s10 c" Theme.TEXT, "Consolas")
        this._EditCtrl := g.Add("Edit", "xm y+10 w490 h260 +Multi +VScroll +WantTab Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", this.SlotTexts[this.ActiveSlot])

        ; Bottom action buttons
        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        timeBtn  := g.Add("Button", "xm y+10 w84 h28", "+ Time")
        copyBtn  := g.Add("Button", "x+6 yp w90 h28", "Copy All")
        clearBtn := g.Add("Button", "x+6 yp w76 h28", "Clear")

        bragBtn := 0
        if (this.ActiveProfile == "work") {
            bragBtn := g.Add("Button", "x+6 yp w108 h28", "→ Brag Log")
            bragBtn.OnEvent("Click", (*) => this._SendToBragLog())
        }

        hideBtn := g.Add("Button", (this.ActiveProfile == "work" ? "x+38 yp" : "x+152 yp") " w76 h28", "Hide")

        this._Gui := g

        this._PinChk.OnEvent("Click",   (*) => this._TogglePin())
        this._EditCtrl.OnEvent("Change", (*) => this._OnTextChange())
        timeBtn.OnEvent("Click",        (*) => this.InsertTimestampAtCursor())
        copyBtn.OnEvent("Click",        (*) => this._CopyAll())
        clearBtn.OnEvent("Click",       (*) => this._ClearSlot())
        hideBtn.OnEvent("Click",        (*) => this._HideGui())
        g.OnEvent("Escape",             (*) => this._HideGui())
        g.OnEvent("Close",              (*) => this._HideGui())
        g.OnEvent("Size",               (guiObj, minMax, w, h) => this._OnResize(minMax, w, h, [timeBtn, copyBtn, clearBtn, bragBtn, hideBtn]))

        this._RefreshSlotUi()

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        g.Show("x" (mL + (mR - mL - gw) // 2) " y" (mT + Max(30, (mB - mT - gh) // 3)))
        this._EditCtrl.Focus()
        SendMessage(0xB1, StrLen(this._EditCtrl.Value), StrLen(this._EditCtrl.Value), this._EditCtrl.Hwnd)
    }

    static _MakeSlotHandler(slotIdx) {
        return (*) => this.SwitchSlot(slotIdx)
    }

    static SwitchSlot(slotIdx) {
        if (slotIdx < 1 || slotIdx > 3 || slotIdx == this.ActiveSlot)
            return
        if IsObject(this._EditCtrl)
            this.SlotTexts[this.ActiveSlot] := this._EditCtrl.Value
        this.ActiveSlot := slotIdx
        if IsObject(this._EditCtrl) {
            this._EditCtrl.Value := this.SlotTexts[slotIdx]
            this._EditCtrl.Focus()
            SendMessage(0xB1, StrLen(this._EditCtrl.Value), StrLen(this._EditCtrl.Value), this._EditCtrl.Hwnd)
        }
        this._RefreshSlotUi()
        this._SaveData()
    }

    static _HideGui() {
        this._FlushSave()
        if IsObject(this._Gui)
            try this._Gui.Hide()
    }

    static _OnResize(minMax, w, h, footerCtrls) {
        if (minMax == -1 || !IsObject(this._EditCtrl))
            return
        editW := Max(380, w - 24)
        editH := Max(140, h - 94)
        this._EditCtrl.Move(, , editW, editH)
        btnY := editH + 54
        for _, c in footerCtrls {
            if IsObject(c)
                c.Move(, btnY)
        }
    }

    ; --- 3. HELPERS & ACTIONS ---

    static _OnTextChange() {
        this._UpdateCounter()
        if IsObject(this._BoundSave)
            SetTimer(this._BoundSave, -500)
    }

    static _RefreshSlotUi() {
        for idx, btn in this._SlotBtns
            btn.Text := (idx == this.ActiveSlot ? "▸ " : "") idx ": " this.SlotNames[idx]
        this._UpdateCounter()
    }

    static _UpdateCounter() {
        if !IsObject(this._EditCtrl) || !IsObject(this._CountCtrl)
            return
        val := this._EditCtrl.Value
        norm := StrReplace(val, "`r`n", "`n")
        StrReplace(norm, "`n", , , &nlCnt)
        lines := (val == "") ? 0 : (nlCnt + 1)
        this._CountCtrl.Value := StrLen(val) " chars • " lines " lines"
    }

    static _TogglePin() {
        this.IsPinned := !!this._PinChk.Value
        if IsObject(this._Gui)
            this._Gui.Opt(this.IsPinned ? "+AlwaysOnTop" : "-AlwaysOnTop")
        this._SaveData()
    }

    static FormatTimestampPrefix() {
        return "[" FormatTime(, "h:mm tt") "] "
    }

    static InsertTimestampAtCursor(*) {
        if !IsObject(this._EditCtrl)
            return
        stamp := this.FormatTimestampPrefix()
        SendMessage(0xC2, 1, StrPtr(stamp), this._EditCtrl.Hwnd) ; EM_REPLACESEL
        this._OnTextChange()
    }

    static _CopyAll(*) {
        txt := IsObject(this._EditCtrl) ? this._EditCtrl.Value : this.SlotTexts[this.ActiveSlot]
        if (Trim(txt, " `t`r`n") == "") {
            Theme.ShowToast("Note slot is empty", 1200, Theme.WARNING)
            return
        }
        A_Clipboard := txt
        Theme.ShowToast("Copied note to clipboard", 1300, Theme.SUCCESS)
    }

    static _ClearSlot(*) {
        cur := IsObject(this._EditCtrl) ? this._EditCtrl.Value : this.SlotTexts[this.ActiveSlot]
        if (cur == "")
            return
        if (StrLen(cur) > 30) {
            res := MsgBox("Clear '" this.SlotNames[this.ActiveSlot] "' note slot?", "Clear Quick Note", "YesNo Icon? 4096")
            if (res != "Yes")
                return
        }
        this.SlotTexts[this.ActiveSlot] := ""
        if IsObject(this._EditCtrl) {
            this._EditCtrl.Value := ""
            this._EditCtrl.Focus()
        }
        this._RefreshSlotUi()
        this._FlushSave()
    }

    static _SendToBragLog(*) {
        txt := IsObject(this._EditCtrl) ? Trim(this._EditCtrl.Value, " `t`r`n") : Trim(this.SlotTexts[this.ActiveSlot], " `t`r`n")
        if (txt != "")
            A_Clipboard := txt
        this._HideGui()
        if IsObject(this.OnSendToCareerLog) {
            try this.OnSendToCareerLog.Call()
            if (txt != "")
                Theme.ShowToast("Note copied — paste into Year-End Review / Brag Log", 1800, Theme.SUCCESS)
        }
    }
}

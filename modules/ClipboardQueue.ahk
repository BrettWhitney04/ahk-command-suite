#Requires AutoHotkey v2.0

; ==============================================================================
; modules/ClipboardQueue.ahk — Sequential Multi-Copy -> FIFO Multi-Paste
;
; Sections:
;   1. State, Initialization & Hotkeys (Win+Shift+C / Win+Shift+V)
;   2. FIFO Queue Operations & Click-Through Top-Center HUD Pill
;   3. Queue Preview / Manage GUI
; ==============================================================================

class ClipboardQueue {
    ; --- 1. STATE & INITIALIZATION ---
    static Active      := false
    static Items       := []
    static MaxItems    := 30
    static _HudGui     := 0
    static _HudText    := 0
    static _MgrGui     := 0
    static _MgrList    := 0
    static _MgrPreview := 0

    static Init() {
        this.Active := false
        this.Items  := []

        Hotkey("#+c", (*) => this.ToggleQueueMode())
        Hotkey("#+v", (*) => this.PasteNext())

        CommandPalette.RegisterCommand(
            "Clipboard Queue: Toggle Multi-Copy Mode",
            (*) => this.ToggleQueueMode(),
            "Clipboard, Files & Text / Clipboard & OCR",
            "Win+Shift+C",
            "Start/stop sequential copy queue — copy 1, 2, 3 then Win+Shift+V to paste in FIFO order"
        )
        CommandPalette.RegisterCommand(
            "Clipboard Queue: Paste Next Item (FIFO)",
            (*) => this.PasteNext(),
            "Clipboard, Files & Text / Clipboard & OCR",
            "Win+Shift+V",
            "Pop and paste the next item from Clipboard Queue"
        )
        CommandPalette.RegisterCommand(
            "Clipboard Queue: Preview / Manage Queue...",
            (*) => this.OpenManager(),
            "Clipboard, Files & Text / Clipboard & OCR",
            "",
            "View queued clipboard items, remove individual items, or clear queue"
        )
        CommandPalette.RegisterCommand(
            "Clipboard Queue: Clear & Stop",
            (*) => this.Clear(true, true),
            "Clipboard, Files & Text / Clipboard & OCR",
            "",
            "Empty Clipboard Queue and exit Multi-Copy mode"
        )
    }

    ; --- 2. FIFO QUEUE OPERATIONS & HUD PILL ---

    static Enqueue(txt) {
        if (txt == "")
            return false
        if (this.Items.Length >= this.MaxItems)
            return false
        this.Items.Push(String(txt))
        return true
    }

    static Dequeue() {
        if (this.Items.Length == 0)
            return ""
        return this.Items.RemoveAt(1)
    }

    static Clear(stopMode := true, showToast := true) {
        this.Items := []
        if stopMode
            this.Active := false
        this._UpdateHud()
        this._RefreshManager()
        if showToast
            Theme.ShowToast("Clipboard Queue cleared" (stopMode ? " (stopped)" : ""), 1400, Theme.ACCENT, true)
    }

    static ToggleQueueMode(*) {
        try UsageTracker.Record("CMD", "Clipboard Queue: Toggle Multi-Copy Mode")
        this.Active := !this.Active
        this._UpdateHud()
        this._RefreshManager()
        if this.Active
            Theme.ShowToast("Clipboard Queue ON — Ctrl+C items, then Win+Shift+V to paste", 1900, Theme.ACCENT, true)
        else
            Theme.ShowToast("Clipboard Queue OFF (" this.Items.Length " queued)", 1400, Theme.WARNING, true)
    }

    static OnCopied(txt) {
        if !this.Active
            return
        if !this.Enqueue(txt) {
            if (this.Items.Length >= this.MaxItems)
                Theme.ShowToast("Clipboard Queue full (" this.MaxItems " max)", 1500, Theme.WARNING, true)
            return
        }
        this._UpdateHud()
        this._RefreshManager()
    }

    static PasteNext(*) {
        try UsageTracker.Record("CMD", "Clipboard Queue: Paste Next Item (FIFO)")
        if (this.Items.Length == 0) {
            this.Active := false
            this._UpdateHud()
            Theme.ShowToast("Clipboard Queue is empty — press Win+Shift+C to record", 1600, Theme.WARNING, true)
            return
        }

        nextTxt := this.Dequeue()
        remCount := this.Items.Length
        if (remCount == 0)
            this.Active := false

        this._UpdateHud()
        this._RefreshManager()

        HotstringEngine.PasteText(nextTxt)

        if (remCount == 0)
            Theme.ShowToast("Clipboard Queue finished — all items pasted", 1500, Theme.SUCCESS, true)
    }

    static _UpdateHud() {
        if (!this.Active && this.Items.Length == 0) {
            if IsObject(this._HudGui) {
                try this._HudGui.Destroy()
                this._HudGui := 0
                this._HudText := 0
            }
            return
        }

        modeLabel := this.Active ? "CLIP QUEUE ON" : "CLIP QUEUE PAUSED"
        accentCol := this.Active ? Theme.ACCENT : Theme.WARNING
        msg := modeLabel ": " this.Items.Length " item" (this.Items.Length == 1 ? "" : "s") "  •  Win+Shift+V paste next  •  Win+Shift+C " (this.Active ? "stop" : "resume")

        if !IsObject(this._HudGui) {
            g := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20 +Border")
            g.BackColor := Theme.BG_DARK
            g.MarginX := 10
            g.MarginY := 5
            g.Add("Text", "x0 y0 w4 h28 Background" accentCol)
            g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
            t := g.Add("Text", "x12 y6 Background" Theme.BG_DARK " c" Theme.TEXT, msg)
            g.Show("AutoSize Hide")
            g.GetPos(, , &gw, &gh)
            MonitorGetWorkArea(MonitorGetPrimary(), &mL, &mT, &mR, &mB)
            px := mL + ((mR - mL - gw) // 2)
            py := mT + 8
            WinSetTransparent(225, g.Hwnd)
            g.Show("x" px " y" py " NoActivate")
            this._HudGui  := g
            this._HudText := t
        } else {
            this._HudText.Value := msg
            this._HudGui.Show("AutoSize NoActivate")
            this._HudGui.GetPos(, , &gw)
            MonitorGetWorkArea(MonitorGetPrimary(), &mL, &mT, &mR, &mB)
            this._HudGui.Move(mL + ((mR - mL - gw) // 2), mT + 8)
        }
    }

    ; --- 3. QUEUE PREVIEW / MANAGE GUI ---

    static OpenManager(*) {
        if IsObject(this._MgrGui) {
            try {
                this._MgrGui.Show()
                this._RefreshManager()
                return
            }
        }

        g := Theme.CreateGui("+AlwaysOnTop", "Clipboard Queue")
        g.MarginX := 14
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w520", "Clipboard Queue (FIFO Multi-Copy / Paste)")

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+10 w620 r10 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["#", "Preview", "Chars"])
        lv.ModifyCol(1, 44)
        lv.ModifyCol(2, 480)
        lv.ModifyCol(3, 72)
        this._MgrList := lv

        g.SetFont("s9 c" Theme.TEXT_MUTED, "Consolas")
        this._MgrPreview := g.Add("Edit", "xm y+8 w620 h90 +ReadOnly +Multi +VScroll Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200")

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        toggleBtn := g.Add("Button", "xm y+10 w140 h28", "Toggle Recording")
        pasteBtn  := g.Add("Button", "x+8 yp w110 h28", "Paste Next")
        delBtn    := g.Add("Button", "x+8 yp w125 h28", "Remove Selected")
        clearBtn  := g.Add("Button", "x+8 yp w105 h28", "Clear & Stop")
        closeBtn  := g.Add("Button", "x+28 yp w80 h28", "Close")

        this._MgrGui := g

        lv.OnEvent("ItemFocus",   (*) => this._UpdateMgrPreview())
        lv.OnEvent("Click",       (*) => this._UpdateMgrPreview())
        toggleBtn.OnEvent("Click", (*) => this.ToggleQueueMode())
        pasteBtn.OnEvent("Click",  (*) => (this._CloseManager(), this.PasteNext()))
        delBtn.OnEvent("Click",    (*) => this._RemoveSelected())
        clearBtn.OnEvent("Click",  (*) => this.Clear(true, true))
        closeBtn.OnEvent("Click",  (*) => this._CloseManager())
        g.OnEvent("Escape",        (*) => this._CloseManager())
        g.OnEvent("Close",         (*) => this._CloseManager())

        this._RefreshManager()

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        g.Show("x" (mL + (mR - mL - gw) // 2) " y" (mT + Max(30, (mB - mT - gh) // 3)))
    }

    static _CloseManager() {
        if IsObject(this._MgrGui) {
            try this._MgrGui.Destroy()
            this._MgrGui := 0
        }
    }

    static _RefreshManager() {
        if !IsObject(this._MgrGui) || !IsObject(this._MgrList)
            return
        lv := this._MgrList
        lv.Opt("-Redraw")
        lv.Delete()
        for idx, txt in this.Items {
            oneLine := ClipboardHistory.GetCleanSingleLine(txt)
            disp := (StrLen(oneLine) > 78) ? (SubStr(oneLine, 1, 75) "...") : oneLine
            lv.Add(, idx, disp, StrLen(txt))
        }
        lv.Opt("+Redraw")

        if (this.Items.Length > 0) {
            lv.Modify(1, "Select Focus Vis")
            this._UpdateMgrPreview(1)
        } else {
            this._MgrPreview.Value := "Queue is empty. Press Win+Shift+C to start recording copies in order."
        }
    }

    static _UpdateMgrPreview(forcedRow := 0) {
        if !IsObject(this._MgrList) || !IsObject(this._MgrPreview)
            return
        row := forcedRow ? forcedRow : this._MgrList.GetNext(0, "Focused")
        if (row >= 1 && row <= this.Items.Length)
            this._MgrPreview.Value := StrReplace(StrReplace(this.Items[row], "`r`n", "`n"), "`n", "`r`n")
    }

    static _RemoveSelected() {
        if !IsObject(this._MgrList)
            return
        row := this._MgrList.GetNext(0, "Focused")
        if (row >= 1 && row <= this.Items.Length) {
            this.Items.RemoveAt(row)
            this._UpdateHud()
            this._RefreshManager()
        }
    }
}

#Requires AutoHotkey v2.0

; ==============================================================================
; modules/ClipboardHistory.ahk — Searchable RAM-Only Clipboard History ($)
;
; Sections:
;   1. State & Initialization (OnClipboardChange, Win+Alt+C, Command Palette)
;   2. Clipboard Listener & PII-Safe In-Memory Ring Buffer (Max 30 items)
;   3. Text Cleaning & Clipboard Restore Helpers
; ==============================================================================

class ClipboardHistory {
    ; --- 1. STATE & INITIALIZATION ---
    static MaxItems    := 30
    static MaxChars    := 32768
    static Entries     := [] ; Array of {text, oneLine, preview, time, charCount, lineCount}
    static _IgnoreNext := false

    static Init() {
        this.Entries := []
        ; Seed with whatever text is already on the clipboard on startup / reload
        this._CaptureCurrentClipboard(0)
        OnClipboardChange((dataType) => this._OnChange(dataType))

        ; AHK modifiers: ^=Ctrl, !=Alt, +=Shift, #=Win
        Hotkey("#!c", (*) => this._OpenFromHotkey())

        CommandPalette.RegisterCommand("Clipboard History ($search)",        (*) => CommandPalette.Open("$"), "Clipboard, Files & Text / Clipboard & OCR", "Win+Alt+C", "Search RAM-only clipboard history (Enter paste, Ctrl+Enter clean line)")
        CommandPalette.RegisterCommand("Clipboard History: Clear All (RAM)", (*) => this.Clear(),             "Clipboard, Files & Text / Clipboard & OCR", "",          "Wipe all entries from RAM-only clipboard history")
    }

    static _OpenFromHotkey() {
        try UsageTracker.Record("CMD", "Clipboard History ($search)")
        CommandPalette.Open("$")
    }

    ; --- 2. CLIPBOARD LISTENER & IN-MEMORY RING BUFFER ---

    static _OnChange(dataType) {
        ; dataType 1 = text/files convertibly text; skip non-text & our own automated pastes
        if (dataType != 1 || HotstringEngine.IsPasting || A_TickCount < HotstringEngine.IgnoreClipboardUntil || this._IgnoreNext)
            return

        this._CaptureCurrentClipboard(0)
    }

    static _CaptureCurrentClipboard(attempt := 0) {
        txt := ""
        readOk := false
        try {
            txt := A_Clipboard
            readOk := true
        }
        if !readOk {
            if (attempt < 3)
                SetTimer(() => this._CaptureCurrentClipboard(attempt + 1), -60)
            return
        }
        if (Trim(txt, " `t`r`n") == "" || StrLen(txt) > this.MaxChars)
            return

        this.Record(txt)
    }

    static Record(txt) {
        if (Trim(txt, " `t`r`n") == "" || StrLen(txt) > this.MaxChars)
            return

        ; Deduplicate existing identical text (strictly case-sensitive match so casing edits stay fresh)
        idx := this.Entries.Length
        while (idx >= 1) {
            if (this.Entries[idx].text == txt)
                this.Entries.RemoveAt(idx)
            idx -= 1
        }

        normLines := StrReplace(txt, "`r`n", "`n")
        StrReplace(normLines, "`n", , , &nlCount)
        lineCount := nlCount + 1
        oneLine := this.GetCleanSingleLine(txt)
        ts := FormatTime(, "h:mm:ss tt")

        this.Entries.InsertAt(1, {
            text: txt,
            oneLine: oneLine,
            preview: StrReplace(normLines, "`n", "`r`n"),
            time: ts,
            charCount: StrLen(txt),
            lineCount: lineCount
        })

        while (this.Entries.Length > this.MaxItems)
            this.Entries.Pop()

        try ClipboardQueue.OnCopied(txt)
    }

    static Clear(*) {
        this.Entries := []
        Theme.ShowToast("Clipboard history cleared (RAM)", 1400, Theme.SUCCESS)
    }

    ; --- 3. TEXT CLEANING & RESTORE HELPERS ---

    static GetCleanSingleLine(txt) {
        cleaned := Trim(RegExReplace(String(txt), "[\r\n\t]+", " "))
        return RegExReplace(cleaned, " {2,}", " ")
    }

    static CopyBack(txt) {
        this._IgnoreNext := true
        try {
            A_Clipboard := txt
        } finally {
            SetTimer(() => (this._IgnoreNext := false), -200)
        }
        Theme.ShowToast("Restored to clipboard", 1300, Theme.SUCCESS)
    }
}

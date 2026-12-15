#Requires AutoHotkey v2.0

; ==============================================================================
; modules/TextTransformer.ahk — Smart Text Transformer & Extractor (Win+Alt+T)
;
; Sections:
;   1. Initialization, Global Shortcut & Action Registry
;   2. Pure Text Transformations (Extract, Lines, Join/Split, Encode, JSON)
;   3. Searchable Live-Preview Picker GUI
; ==============================================================================

class TextTransformer {
    ; --- 1. INITIALIZATION & ACTION CATALOG ---
    static Actions := [
        {id: "extract_emails",  name: "Extract: All Email Addresses",          cat: "Extract",  desc: "Pull unique email addresses (1 per line)"},
        {id: "extract_phones",  name: "Extract: All Phone Numbers",            cat: "Extract",  desc: "Pull & format unique US 10-digit phones (XXX) XXX-XXXX"},
        {id: "extract_urls",    name: "Extract: All URLs (http/https)",        cat: "Extract",  desc: "Pull unique web URLs (1 per line)"},
        {id: "extract_tickets", name: "Extract: Ticket / Case Numbers",        cat: "Extract",  desc: "Pull unique #12345 / Ticket 12345 / Case 12345 IDs"},
        {id: "dedupe_lines",    name: "Lines: Deduplicate (Keep Order)",       cat: "Lines",    desc: "Remove duplicate lines while keeping first occurrence"},
        {id: "sort_asc",        name: "Lines: Sort A -> Z",                    cat: "Lines",    desc: "Sort non-empty lines ascending (logical)"},
        {id: "sort_desc",       name: "Lines: Sort Z -> A",                    cat: "Lines",    desc: "Sort non-empty lines descending (logical)"},
        {id: "strip_blanks",    name: "Lines: Remove Blank Lines & Trim",      cat: "Lines",    desc: "Trim leading/trailing whitespace and drop empty lines"},
        {id: "bullet_lines",    name: "Lines: Add Bullet Points (- )",         cat: "Lines",    desc: "Prefix each non-empty line with '- '"},
        {id: "number_lines",    name: "Lines: Number Lines (1. 2. 3.)",        cat: "Lines",    desc: "Prefix each non-empty line with '1. ', '2. ', etc."},
        {id: "join_comma",      name: "List: Join Lines with Comma (, )",      cat: "List",     desc: "Collapse multi-line items into 'a, b, c'"},
        {id: "split_comma",     name: "List: Split Comma List into Lines",     cat: "List",     desc: "Expand 'a, b, c' onto separate lines"},
        {id: "url_encode",      name: "Web: URL Encode",                       cat: "Encode",   desc: "Percent-encode text for URLs / query strings"},
        {id: "url_decode",      name: "Web: URL Decode",                       cat: "Encode",   desc: "Decode %XX sequences & '+' into readable text"},
        {id: "clean_url",       name: "Web: Clean URL (Strip UTM / Tracking)", cat: "Encode",   desc: "Remove utm_*, fbclid, gclid, si & Amazon /ref= tracking"},
        {id: "json_pretty",     name: "JSON: Pretty-Print (Indent 2)",         cat: "JSON",     desc: "Validate and format JSON with 2-space indentation"},
        {id: "json_minify",     name: "JSON: Minify (Single Line)",            cat: "JSON",     desc: "Compact valid JSON onto a single line"}
    ]

    static _Gui        := 0
    static _PrevHwnd   := 0
    static _SourceText := ""
    static _FromSel    := false
    static _SearchCtrl := 0
    static _ListCtrl   := 0
    static _PreviewCtrl := 0
    static _Filtered   := []

    static Init() {
        Hotkey("#!t", (*) => this.Open())

        CommandPalette.RegisterCommand(
            "Smart Text Transformer (Extract / Sort / JSON / Clean)",
            (*) => this.Open(),
            "Clipboard, Files & Text / Text & Utilities",
            "Win+Alt+T",
            "Extract emails/phones/URLs/tickets, dedupe/sort lines, format JSON, or URL encode/decode"
        )
    }

    static IsActive() {
        return IsObject(this._Gui) && WinActive("ahk_id " this._Gui.Hwnd)
    }

    ; --- 2. PURE TEXT TRANSFORMATIONS ---

    static Transform(actionId, inputText) {
        txt := String(inputText)
        switch actionId {
            case "extract_emails":
                return this._ExtractUniqueRegex(txt, "[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}", true)
            case "extract_urls":
                return this._ExtractUniqueRegex(txt, "https?://[^\s<>`"'\)\]]+", false, (u) => RTrim(u, ".,;:!?)"))
            case "extract_phones":
                return this._ExtractPhones(txt)
            case "extract_tickets":
                return this._ExtractTickets(txt)
            case "dedupe_lines":
                return this._DedupeLines(txt)
            case "sort_asc":
                return this._SortLines(txt, false)
            case "sort_desc":
                return this._SortLines(txt, true)
            case "strip_blanks":
                return this._StripBlanks(txt)
            case "bullet_lines":
                return this._PrefixLines(txt, false)
            case "number_lines":
                return this._PrefixLines(txt, true)
            case "join_comma":
                return this._JoinComma(txt)
            case "split_comma":
                return this._SplitComma(txt)
            case "url_encode":
                return Theme.UriEncode(txt)
            case "url_decode":
                return this._UrlDecode(txt)
            case "clean_url":
                return UrlCleaner.CleanUrl(txt).cleaned
            case "json_pretty":
                parsed := Json.Parse(txt)
                return Json.Stringify(parsed, 2)
            case "json_minify":
                parsed := Json.Parse(txt)
                return Json.Stringify(parsed, 0)
            default:
                return txt
        }
    }

    static _ExtractUniqueRegex(txt, pattern, lowerKey := false, cleanFn := 0) {
        seen := Map()
        hits := []
        pos := 1
        while RegExMatch(txt, pattern, &m, pos) {
            val := IsObject(cleanFn) ? cleanFn.Call(m[0]) : m[0]
            k := lowerKey ? StrLower(val) : val
            if (val != "" && !seen.Has(k)) {
                seen[k] := true
                hits.Push(val)
            }
            pos := m.Pos + m.Len
        }
        return this._JoinLines(hits)
    }

    static _ExtractPhones(txt) {
        seen := Map()
        hits := []
        pos := 1
        while RegExMatch(txt, "(?:\+?1[\s.\-]?)?\(?\d{3}\)?[\s.\-]?\d{3}[\s.\-]?\d{4}\b", &m, pos) {
            digits := RegExReplace(m[0], "\D", "")
            if (StrLen(digits) == 11 && SubStr(digits, 1, 1) == "1")
                digits := SubStr(digits, 2)
            if (StrLen(digits) == 10) {
                fmt := "(" SubStr(digits, 1, 3) ") " SubStr(digits, 4, 3) "-" SubStr(digits, 7, 4)
                if !seen.Has(fmt) {
                    seen[fmt] := true
                    hits.Push(fmt)
                }
            }
            pos := m.Pos + m.Len
        }
        return this._JoinLines(hits)
    }

    static _ExtractTickets(txt) {
        seen := Map()
        hits := []
        pos := 1
        while RegExMatch(txt, "i)(?:#|ticket\s*#?:?\s*|case\s*#?:?\s*)(\d{4,10})\b", &m, pos) {
            id := m[1]
            if !seen.Has(id) {
                seen[id] := true
                hits.Push(id)
            }
            pos := m.Pos + m.Len
        }
        return this._JoinLines(hits)
    }

    static _GetCleanLines(txt, skipBlank := true) {
        norm := StrReplace(txt, "`r`n", "`n")
        norm := StrReplace(norm, "`r", "`n")
        out := []
        for _, line in StrSplit(norm, "`n") {
            trimmed := Trim(line, " `t")
            if (skipBlank && trimmed == "")
                continue
            out.Push(skipBlank ? trimmed : line)
        }
        return out
    }

    static _DedupeLines(txt) {
        seen := Map()
        hits := []
        for _, line in this._GetCleanLines(txt, true) {
            if !seen.Has(line) {
                seen[line] := true
                hits.Push(line)
            }
        }
        return this._JoinLines(hits)
    }

    static _SortLines(txt, desc := false) {
        arr := this._GetCleanLines(txt, true)
        n := arr.Length
        i := 2
        while (i <= n) {
            cur := arr[i]
            j := i - 1
            while (j >= 1 && (desc ? (StrCompare(arr[j], cur, "Logical") < 0) : (StrCompare(arr[j], cur, "Logical") > 0))) {
                arr[j + 1] := arr[j]
                j -= 1
            }
            arr[j + 1] := cur
            i += 1
        }
        return this._JoinLines(arr)
    }

    static _StripBlanks(txt) {
        return this._JoinLines(this._GetCleanLines(txt, true))
    }

    static _PrefixLines(txt, numbered := false) {
        arr := this._GetCleanLines(txt, true)
        out := []
        for idx, line in arr {
            clean := RegExReplace(line, "^(?:[-*•]|\d+[.)])\s+", "")
            out.Push((numbered ? (idx ". ") : "- ") clean)
        }
        return this._JoinLines(out)
    }

    static _JoinComma(txt) {
        arr := this._GetCleanLines(txt, true)
        out := ""
        for idx, line in arr
            out .= (idx > 1 ? ", " : "") line
        return out
    }

    static _SplitComma(txt) {
        out := []
        for _, part in StrSplit(txt, ",") {
            p := Trim(part, " `t`r`n")
            if (p != "")
                out.Push(p)
        }
        return this._JoinLines(out)
    }

    static _UrlDecode(str) {
        s := StrReplace(str, "+", " ")
        bytes := []
        i := 1
        len := StrLen(s)
        while (i <= len) {
            ch := SubStr(s, i, 1)
            if (ch == "%" && i + 2 <= len && RegExMatch(SubStr(s, i + 1, 2), "^[0-9A-Fa-f]{2}$")) {
                bytes.Push(Integer("0x" SubStr(s, i + 1, 2)))
                i += 3
            } else {
                buf := Buffer(StrPut(ch, "UTF-8") - 1)
                StrPut(ch, buf, buf.Size, "UTF-8")
                Loop buf.Size
                    bytes.Push(NumGet(buf, A_Index - 1, "UChar"))
                i += 1
            }
        }
        if (bytes.Length == 0)
            return ""
        outBuf := Buffer(bytes.Length + 1, 0)
        for idx, b in bytes
            NumPut("UChar", b, outBuf, idx - 1)
        return StrGet(outBuf, bytes.Length, "UTF-8")
    }

    static _JoinLines(arr) {
        out := ""
        for idx, line in arr
            out .= (idx > 1 ? "`r`n" : "") line
        return out
    }

    ; --- 3. CAPTURE & SEARCHABLE PICKER GUI ---

    static _CaptureSelectionOrClipboard() {
        try prevHwnd := WinGetID("A")
        catch
            prevHwnd := 0

        HotstringEngine.IsPasting := true
        sel := ""
        origClip := ""
        try {
            saved := ClipboardAll()
            origClip := A_Clipboard
            A_Clipboard := ""
            SendInput("^c")
            if ClipWait(0.25)
                sel := A_Clipboard
            A_Clipboard := saved
        } finally {
            HotstringEngine.IgnoreClipboardUntil := A_TickCount + 350
            HotstringEngine.IsPasting := false
        }

        if (Trim(sel, " `t`r`n") != "")
            return {text: sel, fromSel: true, prevHwnd: prevHwnd}
        return {text: origClip, fromSel: false, prevHwnd: prevHwnd}
    }

    static Open(*) {
        try UsageTracker.Record("CMD", "Smart Text Transformer (Extract / Sort / JSON / Clean)")
        if IsObject(this._Gui)
            this.Close()

        cap := this._CaptureSelectionOrClipboard()
        if (Trim(cap.text, " `t`r`n") == "") {
            Theme.ShowToast("Select text or copy something first", 1600, Theme.WARNING)
            return
        }

        this._SourceText := cap.text
        this._FromSel    := cap.fromSel
        this._PrevHwnd   := cap.prevHwnd

        g := Theme.CreateGui("+AlwaysOnTop -Caption +Border +ToolWindow", "Smart Text Transformer")
        g.MarginX := 14
        g.MarginY := 12

        srcTag := this._FromSel ? "Selection" : "Clipboard"
        g.SetFont("s10 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w430", "SMART TEXT TRANSFORMER  •  Source: " srcTag)
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "x+10 ym+2 w220 Right c" Theme.TEXT_MUTED, StrLen(this._SourceText) " chars input")

        g.SetFont("s11 c" Theme.TEXT, "Segoe UI")
        this._SearchCtrl := g.Add("Edit", "xm y+10 w660 h28 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
        try SendMessage(0x1501, 1, StrPtr("Filter transforms (extract, sort, dedupe, json, url, comma)..."), this._SearchCtrl.Hwnd)

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+8 w660 r9 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["Group", "Transform", "Description"])
        lv.ModifyCol(1, 76)
        lv.ModifyCol(2, 265)
        lv.ModifyCol(3, 295)
        this._ListCtrl := lv

        g.SetFont("s8 Bold c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+8 w660", "Live Output Preview:")
        g.SetFont("s9 c" Theme.TEXT_SOFT, "Consolas")
        this._PreviewCtrl := g.Add("Edit", "xm y+4 w660 h120 +ReadOnly +Multi +VScroll Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200")

        g.SetFont("s8 c" Theme.TEXT_MUTED, "Segoe UI")
        actHint := this._FromSel ? "Enter: Paste Replacement" : "Enter: Copy Result"
        g.Add("Text", "xm y+8 w660", actHint "   •   Ctrl+Enter: Copy Only   •   Esc: Cancel")

        this._Gui := g

        this._SearchCtrl.OnEvent("Change", (*) => this._RenderList())
        lv.OnEvent("DoubleClick", (*) => this._ExecuteSelected(false))
        lv.OnEvent("ItemFocus",   (*) => this._UpdatePreview())
        lv.OnEvent("Click",       (*) => this._UpdatePreview())
        g.OnEvent("Escape",       (*) => this.Close())
        g.OnEvent("Close",        (*) => this.Close())

        HotIf((*) => this.IsActive())
        Hotkey("Down",   (*) => this._MoveSelection(1))
        Hotkey("Up",     (*) => this._MoveSelection(-1))
        Hotkey("Enter",  (*) => this._ExecuteSelected(false))
        Hotkey("^Enter", (*) => this._ExecuteSelected(true))
        HotIf()

        this._RenderList()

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

    static _RenderList() {
        if !IsObject(this._ListCtrl)
            return
        q := StrLower(Trim(this._SearchCtrl.Value))
        this._Filtered := []

        lv := this._ListCtrl
        lv.Opt("-Redraw")
        lv.Delete()
        for _, act in this.Actions {
            if (q != "" && !InStr(StrLower(act.cat " " act.name " " act.desc), q))
                continue
            this._Filtered.Push(act)
            lv.Add(, act.cat, act.name, act.desc)
        }
        lv.Opt("+Redraw")

        if (this._Filtered.Length > 0) {
            lv.Modify(1, "Select Focus Vis")
            this._UpdatePreview(1)
        } else {
            this._PreviewCtrl.Value := "No matching transforms."
        }
    }

    static _MoveSelection(delta) {
        if !IsObject(this._ListCtrl) || this._Filtered.Length == 0
            return
        cur := this._ListCtrl.GetNext(0, "Focused")
        if (cur == 0)
            cur := 1
        next := Max(1, Min(this._Filtered.Length, cur + delta))
        this._ListCtrl.Modify(0, "-Select -Focus")
        this._ListCtrl.Modify(next, "Select Focus Vis")
        this._UpdatePreview(next)
    }

    static _UpdatePreview(forcedRow := 0) {
        if !IsObject(this._ListCtrl) || !IsObject(this._PreviewCtrl)
            return
        row := forcedRow ? forcedRow : this._ListCtrl.GetNext(0, "Focused")
        if (row < 1 || row > this._Filtered.Length)
            return
        act := this._Filtered[row]
        try {
            out := this.Transform(act.id, this._SourceText)
            this._PreviewCtrl.Value := (out != "") ? out : "(No matches / empty output)"
        } catch as err {
            this._PreviewCtrl.Value := "(Transform error: " err.Message ")"
        }
    }

    static _ExecuteSelected(copyOnly := false) {
        if !IsObject(this._ListCtrl) || this._Filtered.Length == 0
            return
        row := this._ListCtrl.GetNext(0, "Focused")
        if (row < 1)
            row := 1
        if (row > this._Filtered.Length)
            return
        act := this._Filtered[row]
        prevHwnd := this._PrevHwnd
        fromSel := this._FromSel
        this.Close()

        try {
            out := this.Transform(act.id, this._SourceText)
        } catch as err {
            Theme.ShowToast("Transform failed: " err.Message, 2000, Theme.DANGER)
            return
        }

        if (out == "") {
            Theme.ShowToast("No output from " act.name, 1500, Theme.WARNING)
            return
        }

        if (copyOnly || !fromSel) {
            A_Clipboard := out
            Theme.ShowToast("Copied: " act.name, 1400, Theme.SUCCESS)
            return
        }

        if (prevHwnd && WinExist("ahk_id " prevHwnd)) {
            try {
                WinActivate("ahk_id " prevHwnd)
                WinWaitActive("ahk_id " prevHwnd, , 0.5)
                Sleep(60)
            }
        }
        HotstringEngine.PasteText(out)
    }
}

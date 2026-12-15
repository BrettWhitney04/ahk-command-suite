#Requires AutoHotkey v2.0

; ==============================================================================
; modules/GrammarChecker.ahk — Hybrid Offline + LanguageTool Grammar & Spell Checker
;
; Sections:
;   1. State, Initialization, Global Shortcut (Win+Shift+G) & Capture Helpers
;   2. Windows Native ISpellChecker COM Engine (100% Offline, Zero Installs)
;   3. Offline Grammar, Punctuation & Style Rules
;   4. PII Detector, Online LanguageTool Client & Fix Applicator
;   5. Dark-Themed Review Popup GUI
; ==============================================================================

class GrammarChecker {
    ; --- 1. STATE, INITIALIZATION & CAPTURE ---
    static _SpellChecker   := 0
    static _SpellInitTried := false
    static _IgnoredWords   := Map()

    static _Gui            := 0
    static _PrevHwnd       := 0
    static _FromSel        := false
    static _ModeLabel      := "Offline"
    static _TextCtrl       := 0
    static _StatusCtrl     := 0
    static _ListCtrl       := 0
    static _SuggCtrl       := 0
    static _BtnAddDict     := 0
    static _Issues         := []

    static Init() {
        Hotkey("#+g", (*) => this.Open())

        CommandPalette.RegisterCommand(
            "Grammar & Spell Checker (Offline + LanguageTool)",
            (*) => this.Open(),
            "Clipboard, Files & Text / Text & Utilities",
            "Win+Shift+G",
            "Check selected text or clipboard offline with Windows Spellcheck + grammar rules, or run an optional LanguageTool deep check"
        )
    }

    static IsActive() {
        return IsObject(this._Gui) && WinActive("ahk_id " this._Gui.Hwnd)
    }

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

    ; --- 2. WINDOWS NATIVE ISPELLCHECKER COM ENGINE (OFFLINE) ---

    static _EnsureSpellChecker() {
        if this._SpellInitTried
            return this._SpellChecker
        this._SpellInitTried := true

        try {
            ; CLSID_SpellCheckerFactory / IID_ISpellCheckerFactory
            factory := ComObject("{7AB36653-1796-484B-BDFA-E74F1DB7C1DC}", "{8E018A9D-2415-4677-BF08-794EA61F94BB}")
            lang := "en-US"
            isSup := 0
            ComCall(4, factory, "wstr", lang, "int*", &isSup) ; IsSupported
            if !isSup
                return 0

            pChecker := 0
            ComCall(5, factory, "wstr", lang, "ptr*", &pChecker) ; CreateSpellChecker
            if pChecker
                this._SpellChecker := ComValue(13, pChecker) ; IUnknown wrapper auto-releases
        } catch {
            this._SpellChecker := 0
        }
        return this._SpellChecker
    }

    static AddWordToDictionary(word) {
        clean := Trim(String(word))
        if (clean == "")
            return false
        this._IgnoredWords[StrLower(clean)] := true
        checker := this._EnsureSpellChecker()
        if IsObject(checker) {
            try {
                ComCall(6, checker, "wstr", clean) ; ISpellChecker::Add
                return true
            }
        }
        return false
    }

    static _GetSpellSuggestions(word, maxCount := 5) {
        sugs := []
        checker := this._EnsureSpellChecker()
        if !IsObject(checker) || (word == "")
            return sugs

        try {
            pEnum := 0
            ComCall(5, checker, "wstr", word, "ptr*", &pEnum) ; ISpellChecker::Suggest
            if !pEnum
                return sugs
            enumObj := ComValue(13, pEnum)
            strPtrBuf := Buffer(A_PtrSize, 0)
            Loop maxCount {
                fetched := 0
                hr := ComCall(3, enumObj, "uint", 1, "ptr", strPtrBuf.Ptr, "uint*", &fetched) ; IEnumString::Next
                if (hr != 0 || fetched == 0)
                    break
                pStr := NumGet(strPtrBuf, 0, "ptr")
                if pStr {
                    s := StrGet(pStr, "UTF-16")
                    DllCall("ole32\CoTaskMemFree", "ptr", pStr)
                    if (s != "")
                        sugs.Push(s)
                }
            }
        }
        return sugs
    }

    static _IsValidDictionaryWord(word) {
        w := Trim(String(word))
        if (w == "")
            return false
        checker := this._EnsureSpellChecker()
        if !IsObject(checker)
            return true
        try {
            pErrEnum := 0
            ComCall(4, checker, "wstr", w, "ptr*", &pErrEnum) ; ISpellChecker::Check
            if !pErrEnum
                return true
            errEnum := ComValue(13, pErrEnum)
            pErr := 0
            hr := ComCall(3, errEnum, "ptr*", &pErr) ; IEnumSpellingError::Next
            if (hr != 0 || !pErr)
                return true
            ComValue(13, pErr) ; release IUnknown cleanly
            return false
        }
        return true
    }

    static _RunWindowsSpellCheck(txt, skipRanges) {
        issues := []
        checker := this._EnsureSpellChecker()
        if !IsObject(checker) || (txt == "")
            return issues

        try {
            pErrEnum := 0
            ComCall(4, checker, "wstr", txt, "ptr*", &pErrEnum) ; ISpellChecker::Check
            if !pErrEnum
                return issues
            errEnum := ComValue(13, pErrEnum)

            Loop 500 {
                pErr := 0
                hr := ComCall(3, errEnum, "ptr*", &pErr) ; IEnumSpellingError::Next
                if (hr != 0 || !pErr)
                    break
                errObj := ComValue(13, pErr)

                startIdx := 0
                errLen := 0
                act := 0
                pRepl := 0
                ComCall(3, errObj, "uint*", &startIdx) ; get_StartIndex
                ComCall(4, errObj, "uint*", &errLen)   ; get_Length
                ComCall(5, errObj, "int*",  &act)      ; get_CorrectiveAction
                ComCall(6, errObj, "ptr*",  &pRepl)    ; get_Replacement

                replStr := ""
                if pRepl {
                    replStr := StrGet(pRepl, "UTF-16")
                    DllCall("ole32\CoTaskMemFree", "ptr", pRepl)
                }

                if (errLen <= 0 || act == 0)
                    continue
                if this._IsInSkipRanges(startIdx, errLen, skipRanges)
                    continue

                word := SubStr(txt, startIdx + 1, errLen)
                if (this._IgnoredWords.Has(StrLower(word)))
                    continue
                if RegExMatch(word, "^[A-Z]{2,5}$") || RegExMatch(word, "[\d_]")
                    continue

                if (act == 3) { ; CORRECTIVE_ACTION_DELETE
                    issues.Push({
                        offset: startIdx,
                        length: errLen,
                        original: word,
                        replacement: "",
                        suggestions: [],
                        category: "Grammar",
                        message: "Repeated or extraneous word",
                        source: "Windows Spell",
                        isDelete: true
                    })
                    continue
                }

                sugs := []
                seen := Map()
                if (act == 2 && replStr != "") {
                    sugs.Push(replStr)
                    seen[replStr] := true
                }
                for _, s in this._GetSpellSuggestions(word, 5) {
                    if !seen.Has(s) {
                        sugs.Push(s)
                        seen[s] := true
                    }
                    if (sugs.Length >= 5)
                        break
                }

                firstFix := sugs.Length ? sugs[1] : ""
                issues.Push({
                    offset: startIdx,
                    length: errLen,
                    original: word,
                    replacement: firstFix,
                    suggestions: sugs,
                    category: "Spelling",
                    message: firstFix != "" ? ("Possible misspelling of '" firstFix "'") : "Unrecognized spelling",
                    source: "Windows Spell",
                    isDelete: false
                })
            }
        }
        return issues
    }

    ; --- 3. OFFLINE GRAMMAR, PUNCTUATION & STYLE RULES ---

    static CheckOffline(txt) {
        src := String(txt)
        if (Trim(src, " `t`r`n") == "")
            return []

        skipRanges := this._BuildSkipRanges(src)
        localIssues := this._RunLocalGrammarRules(src, skipRanges)
        spellIssues := this._RunWindowsSpellCheck(src, skipRanges)

        merged := []
        for _, li in localIssues
            merged.Push(li)

        ; Prefer local grammar suggestions when spellcheck overlaps exact/inner spans
        for _, si in spellIssues {
            overlaps := false
            spStart := si.offset
            spEnd := si.offset + si.length
            for _, li in localIssues {
                loStart := li.offset
                loEnd := li.offset + li.length
                if (spStart < loEnd && loStart < spEnd) {
                    overlaps := true
                    break
                }
            }
            if !overlaps
                merged.Push(si)
        }

        this._SortIssuesAsc(merged)
        return merged
    }

    static _BuildSkipRanges(txt) {
        ranges := []
        for _, pat in [
            "https?://[^\s<>`"'\)\]]+",
            "[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"
        ] {
            pos := 1
            while RegExMatch(txt, pat, &m, pos) {
                ranges.Push({start: m.Pos - 1, end: m.Pos - 1 + m.Len})
                pos := m.Pos + m.Len
            }
        }
        return ranges
    }

    static _IsInSkipRanges(offset0, len, skipRanges) {
        e0 := offset0 + len
        for _, r in skipRanges {
            if (offset0 < r.end && r.start < e0)
                return true
        }
        return false
    }

    static _MatchCase(template, repl) {
        if (template == "")
            return repl
        if (template == StrUpper(template) && StrLen(template) > 1)
            return StrUpper(repl)
        first := SubStr(template, 1, 1)
        if (first == StrUpper(first) && first != StrLower(first))
            return StrUpper(SubStr(repl, 1, 1)) SubStr(repl, 2)
        return repl
    }

    static _RunLocalGrammarRules(txt, skipRanges) {
        issues := []

        ; 1. Missing apostrophes in common contractions
        contractions := Map(
            "dont",     "don't",
            "cant",     "can't",
            "wont",     "won't",
            "didnt",    "didn't",
            "doesnt",   "doesn't",
            "isnt",     "isn't",
            "arent",    "aren't",
            "wasnt",    "wasn't",
            "werent",   "weren't",
            "hasnt",    "hasn't",
            "havent",   "haven't",
            "hadnt",    "hadn't",
            "shouldnt", "shouldn't",
            "wouldnt",  "wouldn't",
            "couldnt",  "couldn't",
            "youre",    "you're",
            "theyre",   "they're",
            "youve",    "you've",
            "weve",     "we've",
            "theyve",   "they've",
            "youll",    "you'll",
            "theyll",   "they'll",
            "thats",    "that's",
            "theres",   "there's",
            "heres",    "here's",
            "im",       "I'm",
            "ive",      "I've"
        )
        pos := 1
        while RegExMatch(txt, "\b(dont|cant|wont|didnt|doesnt|isnt|arent|wasnt|werent|hasnt|havent|hadnt|shouldnt|wouldnt|couldnt|youre|theyre|youve|weve|theyve|youll|theyll|thats|theres|heres|im|ive)\b", &m, pos) {
            off := m.Pos - 1
            if !this._IsInSkipRanges(off, m.Len, skipRanges) && !this._IgnoredWords.Has(StrLower(m[0])) {
                key := StrLower(m[0])
                baseFix := contractions[key]
                fix := (key == "im" || key == "ive") ? baseFix : this._MatchCase(m[0], baseFix)
                issues.Push({
                    offset: off,
                    length: m.Len,
                    original: m[0],
                    replacement: fix,
                    suggestions: [fix],
                    category: "Grammar",
                    message: "Missing apostrophe in contraction",
                    source: "Local Rule",
                    isDelete: false
                })
            }
            pos := m.Pos + m.Len
        }

        ; 2. Common grammar / phrase slips
        phraseRules := [
            {pat: "i)\b(could|would|should|must|might)\s+of\b",          fn: (m) => this._MatchCase(m[1], StrLower(m[1])) " have", sugs: 0, msg: "Use 'have' instead of 'of' after modal verb"},
            {pat: "i)\balot\b",                                            fn: (m) => this._MatchCase(m[0], "a lot"),               sugs: 0, msg: "'A lot' is always two words"},
            {pat: "i)\birregardless\b",                                    fn: (m) => this._MatchCase(m[0], "regardless"),          sugs: 0, msg: "Use standard 'regardless'"},
            {pat: "i)\bfor all intensive purposes\b",                      fn: (m) => this._MatchCase(m[0], "for all intents and purposes"), sugs: 0, msg: "Common eggcorn: 'for all intents and purposes'"},
            {pat: "i)\bin regards to\b",                                   fn: (m) => this._MatchCase(m[0], "regarding"),           sugs: ["regarding", "with regard to"], msg: "Prefer 'regarding' or 'with regard to'"}
        ]
        for _, rule in phraseRules {
            pos := 1
            while RegExMatch(txt, rule.pat, &m, pos) {
                off := m.Pos - 1
                if !this._IsInSkipRanges(off, m.Len, skipRanges) {
                    fix := rule.fn.Call(m)
                    sugList := IsObject(rule.sugs) ? rule.sugs : [fix]
                    issues.Push({
                        offset: off,
                        length: m.Len,
                        original: m[0],
                        replacement: fix,
                        suggestions: sugList,
                        category: "Grammar",
                        message: rule.msg,
                        source: "Local Rule",
                        isDelete: false
                    })
                }
                pos := m.Pos + m.Len
            }
        }

        ; 3. Repeated consecutive words ('the the')
        pos := 1
        while RegExMatch(txt, "i)\b([A-Za-z]{2,})[ \t]+\1\b", &m, pos) {
            off := m.Pos - 1
            if !this._IsInSkipRanges(off, m.Len, skipRanges) {
                issues.Push({
                    offset: off,
                    length: m.Len,
                    original: m[0],
                    replacement: m[1],
                    suggestions: [m[1]],
                    category: "Grammar",
                    message: "Repeated word '" m[1] "'",
                    source: "Local Rule",
                    isDelete: false
                })
            }
            pos := m.Pos + m.Len
        }

        ; 4. Standalone lowercase pronoun 'i'
        pos := 1
        while RegExMatch(txt, "(?<![A-Za-z0-9_'’])i(?![A-Za-z0-9_'’.\-])", &m, pos) {
            off := m.Pos - 1
            if !this._IsInSkipRanges(off, m.Len, skipRanges) {
                issues.Push({
                    offset: off,
                    length: 1,
                    original: "i",
                    replacement: "I",
                    suggestions: ["I"],
                    category: "Grammar",
                    message: "Capitalize the pronoun 'I'",
                    source: "Local Rule",
                    isDelete: false
                })
            }
            pos := m.Pos + m.Len
        }

        ; 5. Article 'a' vs 'an'
        pos := 1
        while RegExMatch(txt, "\b([Aa])\s+([aeiouAEIOU][A-Za-z]{1,})\b", &m, pos) {
            off := m.Pos - 1
            nxt := m[2]
            if (!this._IsInSkipRanges(off, m.Len, skipRanges) && !RegExMatch(nxt, "i)^(?:uni|use|user|usu|eu|one|once|url|usb|uk|ut|ouija)")) {
                fix := this._MatchCase(m[1], "an") " " nxt
                issues.Push({
                    offset: off,
                    length: m.Len,
                    original: m[0],
                    replacement: fix,
                    suggestions: [fix],
                    category: "Grammar",
                    message: "Use 'an' before vowel sound '" nxt "'",
                    source: "Local Rule",
                    isDelete: false
                })
            }
            pos := m.Pos + m.Len
        }
        pos := 1
        while RegExMatch(txt, "\b([Aa]n)\s+([bcdfgjklmnpqrstvwxyzBCDFGJKLMNPQRSTVWXYZ][A-Za-z]{1,})\b", &m, pos) {
            off := m.Pos - 1
            nxt := m[2]
            if (!this._IsInSkipRanges(off, m.Len, skipRanges)
                && !RegExMatch(nxt, "i)^(?:hour|honest|honor|heir|herb)")
                && !(nxt == StrUpper(nxt))) {
                fix := this._MatchCase(SubStr(m[1], 1, 1), "a") " " nxt
                issues.Push({
                    offset: off,
                    length: m.Len,
                    original: m[0],
                    replacement: fix,
                    suggestions: [fix],
                    category: "Grammar",
                    message: "Use 'a' before consonant sound '" nxt "'",
                    source: "Local Rule",
                    isDelete: false
                })
            }
            pos := m.Pos + m.Len
        }

        ; 6. Lowercase sentence start
        if RegExMatch(txt, "^[ \t]*([a-z][a-z'’]*)\b(?![./:\\@])", &mStart) {
            off := mStart.Pos(1) - 1
            if !this._IsInSkipRanges(off, mStart.Len(1), skipRanges) {
                fix := StrUpper(SubStr(mStart[1], 1, 1)) SubStr(mStart[1], 2)
                issues.Push({
                    offset: off,
                    length: mStart.Len(1),
                    original: mStart[1],
                    replacement: fix,
                    suggestions: [fix],
                    category: "Style",
                    message: "Capitalize the first word of the sentence",
                    source: "Local Rule",
                    isDelete: false
                })
            }
        }
        pos := 1
        while RegExMatch(txt, "([.!?][ \t]+)([a-z][a-z'’]*)\b(?![./:\\@])", &mSent, pos) {
            wordOff := mSent.Pos(2) - 1
            ctxStart := Max(1, mSent.Pos(1) - 6)
            ctx := SubStr(txt, ctxStart, mSent.Pos(1) - ctxStart + 1)
            if (!this._IsInSkipRanges(wordOff, mSent.Len(2), skipRanges)
                && !(ctx ~= "i)(?:e\.g|i\.e|etc|vs|mr|mrs|ms|dr|jr|sr)\.$")
                && !(ctx ~= "\d\.$")) {
                w := mSent[2]
                fix := StrUpper(SubStr(w, 1, 1)) SubStr(w, 2)
                issues.Push({
                    offset: wordOff,
                    length: mSent.Len(2),
                    original: w,
                    replacement: fix,
                    suggestions: [fix],
                    category: "Style",
                    message: "Capitalize the start of the sentence",
                    source: "Local Rule",
                    isDelete: false
                })
            }
            pos := mSent.Pos(2) + mSent.Len(2)
        }

        ; 7. Double spaces & space before punctuation
        pos := 1
        while RegExMatch(txt, "(?<=\S) {2,}(?=\S)", &mSp, pos) {
            off := mSp.Pos - 1
            if !this._IsInSkipRanges(off, mSp.Len, skipRanges) {
                issues.Push({
                    offset: off,
                    length: mSp.Len,
                    original: mSp[0],
                    replacement: " ",
                    suggestions: [" "],
                    category: "Spacing",
                    message: "Extra spaces between words",
                    source: "Local Rule",
                    isDelete: false
                })
            }
            pos := mSp.Pos + mSp.Len
        }
        pos := 1
        while RegExMatch(txt, "[ \t]+([,.;:!?])", &mPunc, pos) {
            off := mPunc.Pos - 1
            if !this._IsInSkipRanges(off, mPunc.Len, skipRanges) {
                issues.Push({
                    offset: off,
                    length: mPunc.Len,
                    original: mPunc[0],
                    replacement: mPunc[1],
                    suggestions: [mPunc[1]],
                    category: "Punctuation",
                    message: "Extra space before '" mPunc[1] "'",
                    source: "Local Rule",
                    isDelete: false
                })
            }
            pos := mPunc.Pos + mPunc.Len
        }

        ; 8. Weird capitalization (double leading caps, inverted Caps Lock, mid-word caps, stray ALL-CAPS)
        brandAllow := Map(
            "iPhone", 1, "iPad", 1, "iOS", 1, "iCloud", 1, "iMac", 1, "macOS", 1, "iPadOS", 1,
            "eBay", 1, "eSign", 1, "WiFi", 1, "AutoHotkey", 1, "PowerShell", 1, "JavaScript", 1,
            "TypeScript", 1, "GitHub", 1, "GitLab", 1, "LinkedIn", 1, "YouTube", 1, "OneDrive", 1,
            "SharePoint", 1, "QuickBooks", 1, "ConnectWise", 1, "ServiceNow", 1, "HaloPSA", 1,
            "Freshdesk", 1, "PayPal", 1, "DocuSign", 1, "WordPress", 1, "WhatsApp", 1, "ChatGPT", 1,
            "OpenAI", 1, "VMware", 1, "HyperV", 1, "BitLocker", 1, "FileZilla", 1, "ActiveDirectory", 1,
            "PowerToys", 1, "FancyZones", 1, "LanguageTool", 1, "MasterCard", 1, "FedEx", 1, "McAfee", 1,
            "LaTeX", 1, "MySQL", 1, "PostgreSQL", 1, "MongoDB", 1, "GraphQL", 1, "FastAPI", 1,
            "WinRT", 1, "WinUI", 1, "DirectX", 1, "OpenGL", 1, "WebView", 1, "OAuth", 1, "PhD", 1,
            "MHz", 1, "GHz", 1, "kHz", 1, "mAh", 1, "kWh", 1, "dBm", 1, "mRNA", 1, "pH", 1
        )
        capsAllow := Map(
            "HTTPS", 1, "MYSQL", 1, "OAUTH", 1, "ASCII", 1, "COVID", 1,
            "PENDING", 1, "ERROR", 1, "DEBUG", 1, "ALERT", 1, "ADMIN", 1
        )

        totalLetters := 0
        upperLetters := 0
        Loop Parse, txt {
            if (A_LoopField ~= "[A-Za-z]") {
                totalLetters += 1
                if (A_LoopField ~= "[A-Z]")
                    upperLetters += 1
            }
        }
        isMostlyCaps := (totalLetters >= 6 && (upperLetters / totalLetters) >= 0.65)

        pos := 1
        while RegExMatch(txt, "\b([A-Za-z]{2,})\b", &mCap, pos) {
            w := mCap[1]
            off := mCap.Pos(1) - 1
            pos := mCap.Pos(1) + mCap.Len(1)

            if (this._IsInSkipRanges(off, StrLen(w), skipRanges)
                || this._IgnoredWords.Has(StrLower(w))
                || brandAllow.Has(w)
                || capsAllow.Has(w)
                || RegExMatch(w, "^(?:Mc|Mac)[A-Z][a-z]+$")) {
                continue
            }

            lowerW := StrLower(w)
            titleW := StrUpper(SubStr(lowerW, 1, 1)) SubStr(lowerW, 2)
            atStart := this._IsAtSentenceStart(txt, off)

            if (RegExMatch(w, "^[A-Z]{2}[a-z]{1,}$") && !RegExMatch(w, "^[A-Z]{2,}e?s$") && this._IsValidDictionaryWord(lowerW)) {
                sugs := atStart ? [titleW, lowerW] : [lowerW, titleW]
                issues.Push({
                    offset: off,
                    length: StrLen(w),
                    original: w,
                    replacement: sugs[1],
                    suggestions: sugs,
                    category: "Capitalization",
                    message: "Accidental double capital letter",
                    source: "Local Rule",
                    isDelete: false
                })
            } else if (RegExMatch(w, "^[a-z][A-Z]{2,}$") && this._IsValidDictionaryWord(lowerW)) {
                sugs := atStart ? [titleW, lowerW] : [lowerW, titleW]
                issues.Push({
                    offset: off,
                    length: StrLen(w),
                    original: w,
                    replacement: sugs[1],
                    suggestions: sugs,
                    category: "Capitalization",
                    message: "Inverted capitalization (possible Caps Lock)",
                    source: "Local Rule",
                    isDelete: false
                })
            } else if (RegExMatch(w, "^(?:[a-z]+[A-Z][A-Za-z]*|[A-Z][a-z]+[A-Z][A-Za-z]*)$") && this._IsValidDictionaryWord(lowerW)) {
                sugs := (atStart || RegExMatch(w, "^[A-Z]")) ? [titleW, lowerW] : [lowerW, titleW]
                issues.Push({
                    offset: off,
                    length: StrLen(w),
                    original: w,
                    replacement: sugs[1],
                    suggestions: sugs,
                    category: "Capitalization",
                    message: "Unusual mid-word capitalization",
                    source: "Local Rule",
                    isDelete: false
                })
            } else if (!isMostlyCaps && RegExMatch(w, "^[A-Z]{5,}$") && this._IsValidDictionaryWord(lowerW)) {
                sugs := atStart ? [titleW, lowerW] : [lowerW, titleW]
                issues.Push({
                    offset: off,
                    length: StrLen(w),
                    original: w,
                    replacement: sugs[1],
                    suggestions: sugs,
                    category: "Capitalization",
                    message: "Unexpected ALL-CAPS word",
                    source: "Local Rule",
                    isDelete: false
                })
            }
        }

        return issues
    }

    static _IsAtSentenceStart(txt, offset0) {
        if (offset0 <= 0)
            return true
        before := SubStr(txt, 1, offset0)
        if (Trim(before, " `t`r`n") == "")
            return true
        if RegExMatch(before, "[.!?][ \t\r\n]+$")
            return true
        if RegExMatch(before, "\n[ \t]*$")
            return true
        return false
    }

    static _SortIssuesAsc(arr) {
        n := arr.Length
        i := 2
        while (i <= n) {
            cur := arr[i]
            j := i - 1
            while (j >= 1 && arr[j].offset > cur.offset) {
                arr[j + 1] := arr[j]
                j -= 1
            }
            arr[j + 1] := cur
            i += 1
        }
    }

    ; --- 4. PII DETECTOR, LANGUAGETOOL ONLINE CLIENT & FIX APPLICATOR ---

    static DetectPii(txt) {
        hits := []
        if RegExMatch(txt, "[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}")
            hits.Push("Email address")
        if RegExMatch(txt, "(?:\+?1[\s.\-]?)?\(?\d{3}\)?[\s.\-]?\d{3}[\s.\-]?\d{4}\b")
            hits.Push("Phone number")
        if RegExMatch(txt, "\b\d{3}-\d{2}-\d{4}\b")
            hits.Push("SSN pattern")
        if RegExMatch(txt, "\b(?:\d[ \-]?){13,19}\b")
            hits.Push("Long card/account digit sequence")
        if RegExMatch(txt, "i)\b(?:MID|TID|ACCT|Account|Ticket|Case)\s*#?\s*[A-Za-z0-9\-]{4,}\b")
            hits.Push("Ticket / Account ID")

        summary := ""
        for idx, h in hits
            summary .= (idx > 1 ? ", " : "") h
        return {hasPii: hits.Length > 0, summary: summary, count: hits.Length}
    }

    static ParseLanguageToolResponse(jsonStr, sourceTxt) {
        parsed := Json.Parse(jsonStr)
        issues := []
        if !(parsed is Map) || !parsed.Has("matches") || !(parsed["matches"] is Array)
            return issues

        for _, m in parsed["matches"] {
            if !(m is Map)
                continue
            off := m.Has("offset") ? Integer(m["offset"]) : 0
            len := m.Has("length") ? Integer(m["length"]) : 0
            if (len <= 0)
                continue
            orig := SubStr(sourceTxt, off + 1, len)
            if (this._IgnoredWords.Has(StrLower(orig)))
                continue

            sugs := []
            if (m.Has("replacements") && m["replacements"] is Array) {
                for _, r in m["replacements"] {
                    if (r is Map && r.Has("value")) {
                        v := String(r["value"])
                        sugs.Push(v)
                        if (sugs.Length >= 5)
                            break
                    }
                }
            }

            cat := "Grammar"
            if (m.Has("rule") && m["rule"] is Map && m["rule"].Has("category") && m["rule"]["category"] is Map && m["rule"]["category"].Has("name")) {
                rawCat := String(m["rule"]["category"]["name"])
                cat := InStr(StrLower(rawCat), "typo") ? "Spelling" : rawCat
            }
            msg := ""
            if (m.Has("shortMessage") && Trim(String(m["shortMessage"])) != "")
                msg := String(m["shortMessage"])
            else if m.Has("message")
                msg := String(m["message"])

            issues.Push({
                offset: off,
                length: len,
                original: orig,
                replacement: sugs.Length ? sugs[1] : "",
                suggestions: sugs,
                category: cat,
                message: msg,
                source: "LanguageTool",
                isDelete: false
            })
        }
        this._SortIssuesAsc(issues)
        return issues
    }

    static CheckOnlineLanguageTool(txt) {
        req := ComObject("WinHttp.WinHttpRequest.5.1")
        req.SetTimeouts(5000, 5000, 8000, 12000)
        req.Open("POST", "https://api.languagetool.org/v2/check", false)
        req.SetRequestHeader("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
        req.SetRequestHeader("Accept", "application/json")
        body := "text=" Theme.UriEncode(txt) "&language=en-US"
        req.Send(body)
        status := req.Status
        if (status != 200)
            throw Error("LanguageTool returned HTTP " status)
        return this.ParseLanguageToolResponse(req.ResponseText, txt)
    }

    static ApplySingleFix(txt, issue, chosenRepl) {
        return SubStr(txt, 1, issue.offset) . chosenRepl . SubStr(txt, issue.offset + issue.length + 1)
    }

    static ApplyAllFixes(txt, issues) {
        edits := []
        for _, it in issues {
            canDelete := it.HasProp("isDelete") && it.isDelete
            if (canDelete || it.replacement != "")
                edits.Push(it)
        }
        if (edits.Length == 0)
            return txt

        ; Sort descending by offset so earlier splices do not shift later offsets
        n := edits.Length
        i := 2
        while (i <= n) {
            cur := edits[i]
            j := i - 1
            while (j >= 1 && edits[j].offset < cur.offset) {
                edits[j + 1] := edits[j]
                j -= 1
            }
            edits[j + 1] := cur
            i += 1
        }

        out := txt
        lastAppliedStart := StrLen(out) + 1
        for _, e in edits {
            endOff := e.offset + e.length
            if (endOff > lastAppliedStart)
                continue ; skip overlapping issue
            out := SubStr(out, 1, e.offset) . e.replacement . SubStr(out, endOff + 1)
            lastAppliedStart := e.offset
        }
        return out
    }

    ; --- 5. DARK-THEMED REVIEW POPUP GUI ---

    static Open(*) {
        try UsageTracker.Record("CMD", "Grammar & Spell Checker (Offline + LanguageTool)")
        if IsObject(this._Gui)
            this.Close()

        cap := this._CaptureSelectionOrClipboard()
        this._FromSel   := cap.fromSel
        this._PrevHwnd  := cap.prevHwnd
        this._ModeLabel := "Offline"

        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — Grammar & Spell Checker")
        g.MarginX := 14
        g.MarginY := 12

        srcTag := this._FromSel ? "Selection" : (Trim(cap.text) != "" ? "Clipboard" : "Empty")
        g.SetFont("s10 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym+2 w430", "GRAMMAR && SPELL CHECKER  •  Source: " srcTag)
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        this._StatusCtrl := g.Add("Text", "x+10 ym+4 w272 Right c" Theme.TEXT_MUTED, "Checking offline...")

        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        this._TextCtrl := g.Add("Edit", "xm y+10 w712 h135 +Multi +VScroll Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", cap.text)

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        lv := g.Add("ListView", "xm y+8 w712 r7 -Multi +LV0x10000 Background" Theme.BG_DARK " c" Theme.TEXT_SOFT " -E0x200", ["Type", "Found", "Suggested Fix", "Explanation"])
        lv.ModifyCol(1, 82)
        lv.ModifyCol(2, 130)
        lv.ModifyCol(3, 150)
        lv.ModifyCol(4, 328)
        this._ListCtrl := lv

        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+12 w26", "Fix:")
        g.SetFont("s9 c" Theme.TEXT, "Segoe UI")
        this._SuggCtrl := g.Add("ComboBox", "x+6 yp-3 w230 Background" Theme.BG_SURFACE " c" Theme.TEXT)

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        btnApply   := g.Add("Button", "x+8 yp w96 h26", "Apply Fix")
        btnIgnore  := g.Add("Button", "x+6 yp w84 h26", "Ignore")
        btnDict    := g.Add("Button", "x+6 yp w106 h26", "Add to Dict")
        btnRecheck := g.Add("Button", "x+6 yp w138 h26", "Re-Check Offline")
        this._BtnAddDict := btnDict

        pasteOpts := "xm y+12 w150 h28" (this._FromSel ? " Default" : "")
        copyOpts  := "x+8 yp w130 h28" (!this._FromSel ? " Default" : "")
        btnPaste  := g.Add("Button", pasteOpts, "Fix All && Paste")
        btnCopy   := g.Add("Button", copyOpts,  "Fix All && Copy")
        btnOnline := g.Add("Button", "x+8 yp w170 h28", "Deep Check (Online)")
        btnClose  := g.Add("Button", "x+166 yp w80 h28", "Close")

        this._Gui := g

        lv.OnEvent("ItemFocus",     (*) => this._SyncSelectedIssue())
        lv.OnEvent("Click",         (*) => this._SyncSelectedIssue())
        lv.OnEvent("DoubleClick",   (*) => this._OnApplySingle())
        btnApply.OnEvent("Click",   (*) => this._OnApplySingle())
        btnIgnore.OnEvent("Click",  (*) => this._OnIgnoreIssue())
        btnDict.OnEvent("Click",    (*) => this._OnAddToDict())
        btnRecheck.OnEvent("Click", (*) => this._RunOfflineAndRender())
        btnPaste.OnEvent("Click",   (*) => this._OnFinishAll(true))
        btnCopy.OnEvent("Click",    (*) => this._OnFinishAll(false))
        btnOnline.OnEvent("Click",  (*) => this._OnDeepCheckOnline())
        btnClose.OnEvent("Click",   (*) => this.Close())
        g.OnEvent("Escape",         (*) => this.Close())
        g.OnEvent("Close",          (*) => this.Close())

        this._RunOfflineAndRender()

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        g.Show("x" (mL + (mR - mL - gw) // 2) " y" (mT + Max(30, (mB - mT - gh) // 3)))
        if (Trim(cap.text) == "")
            this._TextCtrl.Focus()
    }

    static Close(*) {
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
    }

    static _RunOfflineAndRender() {
        if !IsObject(this._TextCtrl)
            return
        this._ModeLabel := "Offline"
        this._Issues := this.CheckOffline(this._TextCtrl.Value)
        this._RenderIssues()
    }

    static _RenderIssues() {
        if !IsObject(this._ListCtrl)
            return
        lv := this._ListCtrl
        lv.Opt("-Redraw")
        lv.Delete()
        for _, it in this._Issues {
            fixDisp := (it.HasProp("isDelete") && it.isDelete) ? "(delete)" : (it.replacement != "" ? it.replacement : "(review)")
            lv.Add(, it.category, it.original, fixDisp, it.message)
        }
        lv.Opt("+Redraw")

        cnt := this._Issues.Length
        this._StatusCtrl.Value := cnt " issue" (cnt == 1 ? "" : "s") "  [" this._ModeLabel "]"

        if (cnt > 0) {
            lv.Modify(1, "Select Focus Vis")
            this._SyncSelectedIssue(1)
        } else {
            try this._SuggCtrl.Delete()
            this._SuggCtrl.Text := ""
            this._BtnAddDict.Opt("+Disabled")
        }
    }

    static _GetSelectedIndex() {
        if !IsObject(this._ListCtrl) || this._Issues.Length == 0
            return 0
        row := this._ListCtrl.GetNext(0, "Focused")
        return (row >= 1 && row <= this._Issues.Length) ? row : 0
    }

    static _SyncSelectedIssue(forcedRow := 0) {
        row := forcedRow ? forcedRow : this._GetSelectedIndex()
        if (row < 1 || row > this._Issues.Length)
            return
        it := this._Issues[row]
        try this._SuggCtrl.Delete()
        if (it.suggestions.Length > 0) {
            this._SuggCtrl.Add(it.suggestions)
            this._SuggCtrl.Text := it.suggestions[1]
        } else {
            this._SuggCtrl.Text := ""
        }
        if (it.category == "Spelling")
            this._BtnAddDict.Opt("-Disabled")
        else
            this._BtnAddDict.Opt("+Disabled")
    }

    static _OnApplySingle() {
        row := this._GetSelectedIndex()
        if (row == 0)
            return
        it := this._Issues[row]
        chosen := this._SuggCtrl.Text
        if (chosen == "" && !(it.HasProp("isDelete") && it.isDelete)) {
            Theme.ShowToast("Type or choose a replacement first", 1400, Theme.WARNING)
            return
        }
        this._TextCtrl.Value := this.ApplySingleFix(this._TextCtrl.Value, it, chosen)
        this._RunOfflineAndRender()
    }

    static _OnIgnoreIssue() {
        row := this._GetSelectedIndex()
        if (row == 0)
            return
        it := this._Issues[row]
        if (it.category == "Spelling")
            this._IgnoredWords[StrLower(it.original)] := true
        this._Issues.RemoveAt(row)
        this._RenderIssues()
    }

    static _OnAddToDict() {
        row := this._GetSelectedIndex()
        if (row == 0)
            return
        it := this._Issues[row]
        if (it.category != "Spelling")
            return
        this.AddWordToDictionary(it.original)
        Theme.ShowToast("Added '" it.original "' to Windows dictionary", 1500, Theme.SUCCESS)
        this._RunOfflineAndRender()
    }

    static _OnDeepCheckOnline() {
        txt := this._TextCtrl.Value
        if (Trim(txt, " `t`r`n") == "") {
            Theme.ShowToast("Enter or select text first", 1400, Theme.WARNING)
            return
        }
        pii := this.DetectPii(txt)
        if pii.hasPii {
            res := MsgBox(
                "Potential sensitive/PII data detected (" pii.summary ").`n`n"
                . "Sending this text to api.languagetool.org leaves your PC.`n"
                . "Continue with online check anyway?",
                "PII Warning — Online Grammar Check",
                "YesNo Icon! Default2 4096"
            )
            if (res != "Yes")
                return
        }

        this._StatusCtrl.Value := "Checking LanguageTool..."
        try {
            ltIssues := this.CheckOnlineLanguageTool(txt)
            this._ModeLabel := "LanguageTool"
            this._Issues := ltIssues
            this._RenderIssues()
            if (ltIssues.Length == 0)
                Theme.ShowToast("LanguageTool found 0 issues", 1500, Theme.SUCCESS)
        } catch as err {
            this._StatusCtrl.Value := this._Issues.Length " issue(s)  [Offline]"
            Theme.ShowToast("Online check failed: " err.Message, 2400, Theme.DANGER)
        }
    }

    static _OnFinishAll(pasteBack := true) {
        curText := this._TextCtrl.Value
        fixed := this.ApplyAllFixes(curText, this._Issues)
        prevHwnd := this._PrevHwnd
        this.Close()

        if (Trim(fixed, " `t`r`n") == "")
            return

        if (pasteBack && prevHwnd && WinExist("ahk_id " prevHwnd)) {
            try {
                WinActivate("ahk_id " prevHwnd)
                WinWaitActive("ahk_id " prevHwnd, , 0.5)
                Sleep(60)
            }
            HotstringEngine.PasteText(fixed)
        } else {
            HotstringEngine.IsPasting := true
            A_Clipboard := fixed
            HotstringEngine.IgnoreClipboardUntil := A_TickCount + 350
            HotstringEngine.IsPasting := false
            Theme.ShowToast("Fixed text copied to clipboard", 1500, Theme.SUCCESS)
        }
    }
}

#Requires AutoHotkey v2.0

; ==============================================================================
; modules/SecretGen.ahk — Secret-Safe Password, Passphrase & UUID Generator
;
; Sections:
;   1. Cryptographic RNG (Windows BCryptGenRandom) & Generators
;   2. Secret-Safe Clipboard Copy (Bypasses ClipboardHistory + Auto-Clear)
;   3. Generator Studio GUI & Command Registration
; ==============================================================================

class SecretGen {
    ; --- 1. CRYPTOGRAPHIC RNG & GENERATORS ---
    static _ClearTimer   := 0
    static _LastSecret   := ""
    static _Gui          := 0
    static _OutCtrl      := 0
    static _LenCtrl      := 0
    static _SymChk       := 0
    static _CurMode      := "PASS" ; PASS | PHRASE | UUID | HEX

    static _WordList := [
        "acorn", "amber", "anchor", "apple", "apricot", "atlas", "aurora", "autumn",
        "badger", "bamboo", "beacon", "berry", "birch", "blossom", "boulder", "breeze",
        "bridge", "brook", "cactus", "canyon", "carbon", "cedar", "cider", "cloud",
        "clover", "cobalt", "comet", "copper", "coral", "cougar", "creek", "crimson",
        "crystal", "cypress", "daisy", "dawn", "delta", "desert", "dolphin", "drift",
        "eagle", "echo", "ember", "emerald", "falcon", "fern", "fjord", "flame",
        "flint", "forest", "fossil", "frost", "galaxy", "garden", "garnet", "geyser",
        "glacier", "granite", "harbor", "harvest", "haven", "hazel", "horizon", "hunter",
        "indigo", "island", "ivory", "jasper", "juniper", "kayak", "kestrel", "kettle",
        "lagoon", "lantern", "larch", "laurel", "lemon", "lichen", "lilac", "linden",
        "lotus", "lunar", "magnet", "maple", "marble", "meadow", "meteor", "mineral",
        "mirror", "mist", "monarch", "monsoon", "mosaic", "nebula", "nectar", "nordic",
        "nutmeg", "oasis", "obsidian", "olive", "onyx", "orchid", "oriole", "osprey",
        "otter", "pebble", "pelican", "pepper", "phantom", "phoenix", "pinecone", "planet",
        "plover", "quartz", "quiver", "radish", "raven", "redwood", "ridge", "ripple",
        "river", "robin", "saffron", "sage", "salmon", "sapphire", "sequoia", "shadow"
    ]

    static Init() {
        CommandPalette.RegisterCommand(
            "Secret Gen: Generator Studio...",
            (*) => this.OpenStudio(),
            "Clipboard, Files & Text / Text & Utilities",
            "",
            "Interactive password, passphrase, UUID v4 & hex token generator (never saved to ClipboardHistory)"
        )
        CommandPalette.RegisterCommand(
            "Secret Gen: Strong Password (20 chars) -> Clipboard",
            (*) => this.CopySecret(this.GeneratePassword(20, true), "20-char password", 45),
            "Clipboard, Files & Text / Text & Utilities",
            "",
            "Generate a cryptographic 20-char password & copy secretly (auto-clears clipboard in 45s)"
        )
        CommandPalette.RegisterCommand(
            "Secret Gen: Alphanumeric Password (16 chars)",
            (*) => this.CopySecret(this.GeneratePassword(16, false), "16-char alphanumeric", 45),
            "Clipboard, Files & Text / Text & Utilities",
            "",
            "Generate a symbol-free 16-char password & copy secretly"
        )
        CommandPalette.RegisterCommand(
            "Secret Gen: Memorable Passphrase (4 words)",
            (*) => this.CopySecret(this.GeneratePassphrase(4, "-", true), "Passphrase", 45),
            "Clipboard, Files & Text / Text & Utilities",
            "",
            "Generate a 4-word diceware-style passphrase & copy secretly"
        )
        CommandPalette.RegisterCommand(
            "Secret Gen: UUID v4 -> Clipboard",
            (*) => this.CopySecret(this.GenerateUuidV4(), "UUID v4", 45),
            "Clipboard, Files & Text / Text & Utilities",
            "",
            "Generate a random RFC 4122 UUID v4 & copy cleanly"
        )
    }

    static RandomBytes(count) {
        buf := Buffer(count, 0)
        ; 0x2 = BCRYPT_USE_SYSTEM_PREFERRED_RNG
        rc := DllCall("bcrypt\BCryptGenRandom", "ptr", 0, "ptr", buf.Ptr, "uint", count, "uint", 2, "int")
        if (rc != 0)
            throw Error("BCryptGenRandom failed: " rc)
        return buf
    }

    static RandomInt(maxExclusive) {
        if (maxExclusive <= 1)
            return 0
        maxRange := 0x100000000
        limit := maxRange - Mod(maxRange, maxExclusive)
        while true {
            buf := this.RandomBytes(4)
            v := NumGet(buf, 0, "UInt")
            if (v < limit)
                return Mod(v, maxExclusive)
        }
    }

    static _RandomCharFrom(charset) {
        idx := this.RandomInt(StrLen(charset)) + 1
        return SubStr(charset, idx, 1)
    }

    static GeneratePassword(length := 20, useSymbols := true) {
        len := Max(6, Min(128, Integer(length)))
        upper  := "ABCDEFGHJKLMNPQRSTUVWXYZ"
        lower  := "abcdefghijkmnopqrstuvwxyz"
        digits := "23456789"
        syms   := "!@#$%^&*-_=+?"

        chars := [
            this._RandomCharFrom(upper),
            this._RandomCharFrom(lower),
            this._RandomCharFrom(digits)
        ]
        pool := upper lower digits
        if useSymbols {
            chars.Push(this._RandomCharFrom(syms))
            pool .= syms
        }

        while (chars.Length < len)
            chars.Push(this._RandomCharFrom(pool))

        ; Fisher-Yates shuffle via cryptographic RNG
        i := chars.Length
        while (i > 1) {
            j := this.RandomInt(i) + 1
            tmp := chars[i]
            chars[i] := chars[j]
            chars[j] := tmp
            i -= 1
        }

        out := ""
        for _, ch in chars
            out .= ch
        return out
    }

    static GeneratePin(length := 6) {
        len := Max(4, Min(32, Integer(length)))
        out := ""
        Loop len
            out .= this.RandomInt(10)
        return out
    }

    static GeneratePassphrase(wordCount := 4, sep := "-", addDigits := true) {
        cnt := Max(2, Min(12, Integer(wordCount)))
        nWords := this._WordList.Length
        words := []
        Loop cnt
            words.Push(this._WordList[this.RandomInt(nWords) + 1])

        out := ""
        for idx, w in words
            out .= (idx > 1 ? sep : "") w
        if addDigits
            out .= sep Format("{:02}", this.RandomInt(100))
        return out
    }

    static GenerateUuidV4() {
        buf := this.RandomBytes(16)
        bytes := []
        Loop 16
            bytes.Push(NumGet(buf, A_Index - 1, "UChar"))

        ; RFC 4122 version 4 & variant 1 (10xxxxxx)
        bytes[7] := (bytes[7] & 0x0F) | 0x40
        bytes[9] := (bytes[9] & 0x3F) | 0x80

        return Format(
            "{:02x}{:02x}{:02x}{:02x}-{:02x}{:02x}-{:02x}{:02x}-{:02x}{:02x}-{:02x}{:02x}{:02x}{:02x}{:02x}{:02x}",
            bytes[1], bytes[2], bytes[3], bytes[4],
            bytes[5], bytes[6], bytes[7], bytes[8],
            bytes[9], bytes[10], bytes[11], bytes[12],
            bytes[13], bytes[14], bytes[15], bytes[16]
        )
    }

    static GenerateHexToken(byteLen := 32) {
        cnt := Max(4, Min(128, Integer(byteLen)))
        buf := this.RandomBytes(cnt)
        out := ""
        Loop cnt
            out .= Format("{:02x}", NumGet(buf, A_Index - 1, "UChar"))
        return out
    }

    ; --- 2. SECRET-SAFE CLIPBOARD COPY (BYPASSES HISTORY & AUTO-CLEARS) ---

    static CopySecret(secret, label := "Secret", autoClearSec := 45) {
        if (secret == "")
            return false

        HotstringEngine.IsPasting := true
        HotstringEngine.IgnoreClipboardUntil := A_TickCount + 900
        ClipboardHistory._IgnoreNext := true
        try {
            A_Clipboard := secret
        } finally {
            SetTimer(() => this._ResetGuards(), -900)
        }

        if (this._ClearTimer) {
            SetTimer(this._ClearTimer, 0)
            this._ClearTimer := 0
        }
        this._LastSecret := secret
        if (autoClearSec > 0) {
            fn := () => this._ClearIfStillSecret(secret)
            this._ClearTimer := fn
            SetTimer(fn, -(autoClearSec * 1000))
        }

        note := (autoClearSec > 0) ? (" — clears in " autoClearSec "s") : ""
        Theme.ShowToast(label " copied (not saved to history" note ")", 1900, Theme.SUCCESS, true)
        return true
    }

    static _ResetGuards() {
        ClipboardHistory._IgnoreNext := false
        HotstringEngine.IsPasting := false
    }

    static _ClearIfStillSecret(expected) {
        this._ClearTimer := 0
        try {
            if (A_Clipboard == expected) {
                HotstringEngine.IsPasting := true
                ClipboardHistory._IgnoreNext := true
                A_Clipboard := ""
                SetTimer(() => this._ResetGuards(), -400)
                Theme.ShowToast("Secret auto-cleared from clipboard", 1200, Theme.ACCENT)
            }
        }
    }

    ; --- 3. GENERATOR STUDIO GUI ---

    static OpenStudio(*) {
        try UsageTracker.Record("CMD", "Secret Gen: Generator Studio...")
        if IsObject(this._Gui) {
            try {
                this._Gui.Show()
                this._Regenerate()
                return
            }
        }

        this._CurMode := "PASS"
        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — Secret Generator Studio")
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w500", "Secret-Safe Generator (Bypasses Clipboard History)")

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        bPass   := g.Add("Button", "xm y+10 w115 h26", "Password")
        bPhrase := g.Add("Button", "x+6 yp w115 h26", "Passphrase")
        bUuid   := g.Add("Button", "x+6 yp w115 h26", "UUID v4")
        bHex    := g.Add("Button", "x+6 yp w115 h26", "Hex Token")

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        g.Add("Text", "xm y+12 w95", "Length / Words:")
        this._LenCtrl := g.Add("Edit", "x+6 yp-3 w60 h24 Number Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", "20")
        this._SymChk  := g.Add("CheckBox", "x+16 yp+3 Checked", "Include Symbols / Digits")

        g.SetFont("s11 Bold c" Theme.ACCENT_LIGHT, "Consolas")
        this._OutCtrl := g.Add("Edit", "xm y+12 w480 h52 +Multi +ReadOnly Background" Theme.BG_SURFACE " c" Theme.ACCENT_LIGHT " -E0x200")

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        regenBtn := g.Add("Button", "xm y+12 w115 h28 Default", "Regenerate")
        copyBtn  := g.Add("Button", "x+8 yp w165 h28", "Secret Copy (45s clear)")
        closeBtn := g.Add("Button", "x+112 yp w80 h28", "Close")

        this._Gui := g

        bPass.OnEvent("Click",   (*) => (this._CurMode := "PASS",   this._LenCtrl.Value := "20", this._Regenerate()))
        bPhrase.OnEvent("Click", (*) => (this._CurMode := "PHRASE", this._LenCtrl.Value := "4",  this._Regenerate()))
        bUuid.OnEvent("Click",   (*) => (this._CurMode := "UUID",   this._Regenerate()))
        bHex.OnEvent("Click",    (*) => (this._CurMode := "HEX",    this._LenCtrl.Value := "32", this._Regenerate()))
        this._SymChk.OnEvent("Click", (*) => this._Regenerate())
        regenBtn.OnEvent("Click",     (*) => this._Regenerate())
        copyBtn.OnEvent("Click",      (*) => this.CopySecret(this._OutCtrl.Value, this._CurMode, 45))
        closeBtn.OnEvent("Click",     (*) => this._CloseStudio())
        g.OnEvent("Escape",           (*) => this._CloseStudio())
        g.OnEvent("Close",            (*) => this._CloseStudio())

        this._Regenerate()
        g.Show("Center")
    }

    static _CloseStudio() {
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
    }

    static _Regenerate() {
        if !IsObject(this._OutCtrl)
            return
        n := 20
        try n := Integer(Trim(this._LenCtrl.Value))
        sym := !!this._SymChk.Value

        switch this._CurMode {
            case "PASS":   val := this.GeneratePassword(n, sym)
            case "PHRASE": val := this.GeneratePassphrase(n, "-", sym)
            case "UUID":   val := this.GenerateUuidV4()
            case "HEX":    val := this.GenerateHexToken(n)
            default:       val := this.GeneratePassword(20, true)
        }
        this._OutCtrl.Value := val
    }
}

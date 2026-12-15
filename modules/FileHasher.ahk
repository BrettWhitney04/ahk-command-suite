#Requires AutoHotkey v2.0

; ==============================================================================
; modules/FileHasher.ahk — File Checksum / Hash Verifier (SHA-256 / MD5)
;
; Sections:
;   1. Initialization & Command Registration
;   2. Pure File Hash & Comparison Helpers (certutil)
;   3. Drag-and-Drop Checksum Verifier GUI
; ==============================================================================

class FileHasher {
    ; --- 1. INITIALIZATION ---
    static _Gui        := 0
    static _PathCtrl   := 0
    static _ShaCtrl    := 0
    static _Md5Ctrl    := 0
    static _ExpCtrl    := 0
    static _MatchCtrl  := 0
    static _CurSha256  := ""
    static _CurMd5     := ""

    static Init() {
        CommandPalette.RegisterCommand(
            "File Checksum / Hash Verifier (SHA-256 / MD5)...",
            (*) => this.Open(),
            "Clipboard, Files & Text / Documents Search (%)",
            "",
            "Compute SHA-256 & MD5 checksums for downloaded files and verify against expected hashes"
        )
    }

    ; --- 2. PURE HASHING & COMPARISON HELPERS ---

    static ComputeFileHash(filePath, algo := "SHA256") {
        p := Trim(String(filePath), ' `"')
        if (p == "" || !FileExist(p) || DirExist(p))
            return ""

        cleanAlgo := StrUpper(Trim(String(algo)))
        if !(cleanAlgo ~= "^(MD5|SHA1|SHA256|SHA384|SHA512)$")
            cleanAlgo := "SHA256"

        tmpOut := A_Temp "\ahk_hash_" A_TickCount ".txt"
        try FileDelete(tmpOut)
        RunWait(A_ComSpec ' /c certutil -hashfile "' p '" ' cleanAlgo ' > "' tmpOut '" 2>&1', , "Hide")

        hexHash := ""
        if FileExist(tmpOut) {
            raw := ""
            try raw := FileRead(tmpOut, "UTF-8")
            try FileDelete(tmpOut)
            lines := StrSplit(StrReplace(raw, "`r`n", "`n"), "`n")
            if (lines.Length >= 2) {
                cand := RegExReplace(Trim(lines[2]), "\s+", "")
                if (cand ~= "^[0-9a-fA-F]{32,128}$")
                    hexHash := StrLower(cand)
            }
        }
        return hexHash
    }

    static CompareHashes(actual, expected) {
        a := StrLower(RegExReplace(Trim(String(actual)), "\s+", ""))
        e := StrLower(RegExReplace(Trim(String(expected)), "\s+", ""))
        ; Strip common prefix tags like "sha256:" or "md5:"
        a := RegExReplace(a, "^(sha256|sha1|sha512|md5):", "")
        e := RegExReplace(e, "^(sha256|sha1|sha512|md5):", "")
        if (a == "" || e == "")
            return false
        return (a == e)
    }

    ; --- 3. DRAG-AND-DROP VERIFIER GUI ---

    static Open(initialPath := "") {
        try UsageTracker.Record("CMD", "File Checksum / Hash Verifier (SHA-256 / MD5)...")

        if (initialPath == "") {
            try {
                clipPath := Trim(String(A_Clipboard), ' `"`t`r`n')
                if (clipPath != "" && FileExist(clipPath) && !DirExist(clipPath))
                    initialPath := clipPath
            }
        }

        if IsObject(this._Gui) {
            try {
                this._Gui.Show()
                if (initialPath != "")
                    this._LoadFile(initialPath)
                return
            }
        }

        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — File Checksum Verifier")
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w560", "File Checksum / Hash Verifier  (Drag & Drop File Anywhere Here)")

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        g.Add("Text", "xm y+10 w60", "File:")
        this._PathCtrl := g.Add("Edit", "x+4 yp-3 w425 h25 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", initialPath)
        browseBtn := g.Add("Button", "x+8 yp-1 w95 h27", "Browse...")

        g.Add("Text", "xm y+14 w60", "SHA-256:")
        this._ShaCtrl := g.Add("Edit", "x+4 yp-3 w425 h25 +ReadOnly Background" Theme.BG_SURFACE " c" Theme.ACCENT_LIGHT " -E0x200")
        copyShaBtn := g.Add("Button", "x+8 yp-1 w95 h27", "Copy SHA")

        g.Add("Text", "xm y+10 w60", "MD5:")
        this._Md5Ctrl := g.Add("Edit", "x+4 yp-3 w425 h25 +ReadOnly Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200")
        copyMd5Btn := g.Add("Button", "x+8 yp-1 w95 h27", "Copy MD5")

        g.Add("Text", "xm y+14 w60", "Expected:")
        this._ExpCtrl := g.Add("Edit", "x+4 yp-3 w528 h25 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
        try SendMessage(0x1501, 1, StrPtr("Paste expected SHA-256 or MD5 hash here to verify..."), this._ExpCtrl.Hwnd)

        g.SetFont("s10 Bold c" Theme.TEXT_MUTED, "Segoe UI")
        this._MatchCtrl := g.Add("Text", "xm y+12 w360", "Select or drop a file to hash.")

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        rehashBtn := g.Add("Button", "x+60 yp-4 w95 h28", "Re-Hash")
        closeBtn  := g.Add("Button", "x+8 yp w80 h28", "Close")

        this._Gui := g

        browseBtn.OnEvent("Click",  (*) => this._BrowseFile())
        rehashBtn.OnEvent("Click",  (*) => this._LoadFile(this._PathCtrl.Value))
        copyShaBtn.OnEvent("Click", (*) => (this._CurSha256 != "" ? (A_Clipboard := this._CurSha256, Theme.ShowToast("SHA-256 copied", 1300, Theme.SUCCESS)) : ""))
        copyMd5Btn.OnEvent("Click", (*) => (this._CurMd5 != "" ? (A_Clipboard := this._CurMd5, Theme.ShowToast("MD5 copied", 1300, Theme.SUCCESS)) : ""))
        this._ExpCtrl.OnEvent("Change", (*) => this._UpdateMatchStatus())
        closeBtn.OnEvent("Click",   (*) => this.Close())
        g.OnEvent("DropFiles",      (guiObj, ctrlObj, fileArray, x, y) => (fileArray.Length > 0 ? this._LoadFile(fileArray[1]) : ""))
        g.OnEvent("Escape",         (*) => this.Close())
        g.OnEvent("Close",          (*) => this.Close())

        g.Show("Center")
        if (initialPath != "")
            this._LoadFile(initialPath)
    }

    static Close(*) {
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
    }

    static _BrowseFile() {
        chosen := FileSelect(3, A_Desktop, "Select File to Verify Checksum")
        if (chosen != "")
            this._LoadFile(chosen)
    }

    static _LoadFile(pathStr) {
        p := Trim(String(pathStr), ' `"')
        this._PathCtrl.Value := p
        if (p == "" || !FileExist(p) || DirExist(p)) {
            this._CurSha256 := ""
            this._CurMd5    := ""
            this._ShaCtrl.Value := ""
            this._Md5Ctrl.Value := ""
            this._MatchCtrl.Opt("c" Theme.WARNING)
            this._MatchCtrl.Value := "File not found."
            return
        }

        this._MatchCtrl.Opt("c" Theme.WARNING)
        this._MatchCtrl.Value := "Computing SHA-256 & MD5..."
        this._CurSha256 := this.ComputeFileHash(p, "SHA256")
        this._CurMd5    := this.ComputeFileHash(p, "MD5")
        this._ShaCtrl.Value := (this._CurSha256 != "") ? this._CurSha256 : "(0-byte file or error)"
        this._Md5Ctrl.Value := (this._CurMd5 != "") ? this._CurMd5 : "(0-byte file or error)"
        this._UpdateMatchStatus()
    }

    static _UpdateMatchStatus() {
        expectedHash := Trim(this._ExpCtrl.Value)
        if (expectedHash == "") {
            this._MatchCtrl.Opt("c" Theme.TEXT_MUTED)
            this._MatchCtrl.Value := (this._CurSha256 != "") ? "Ready — paste expected hash above to compare." : "Select or drop a file to hash."
            return
        }
        if (this._CurSha256 == "" && this._CurMd5 == "")
            return

        if this.CompareHashes(this._CurSha256, expectedHash) {
            this._MatchCtrl.Opt("c" Theme.SUCCESS)
            this._MatchCtrl.Value := "✓ MATCH (SHA-256 verified)"
        } else if this.CompareHashes(this._CurMd5, expectedHash) {
            this._MatchCtrl.Opt("c" Theme.SUCCESS)
            this._MatchCtrl.Value := "✓ MATCH (MD5 verified)"
        } else {
            this._MatchCtrl.Opt("c" Theme.DANGER)
            this._MatchCtrl.Value := "✗ MISMATCH — hash does not match expected"
        }
    }
}

#Requires AutoHotkey v2.0

; ==============================================================================
; modules/QrCodePopup.ahk — 100% Offline QR Code Generator Popup (Win+Alt+J)
;
; Sections:
;   1. Initialization, Global Hotkey & Live QR Popup GUI
;   2. Native GDI HBITMAP Renderer & PNG Exporter
;   3. Pure AHK v2 ISO/IEC 18004 Byte-Mode QR Encoder (V1-V10, EC-L)
; ==============================================================================

class QrCodePopup {
    ; --- 1. INITIALIZATION & POPUP GUI ---
    static _Gui      := 0
    static _PicCtrl  := 0
    static _EditCtrl := 0
    static _InfoCtrl := 0
    static _Hbm      := 0
    static _CurQr    := 0
    static _CurText  := ""

    static _GfExp    := []
    static _GfLog    := []
    static _GfReady  := false

    ; Version 1..10 EC-L spec: {dc, ec, b1, d1, b2, d2, align}
    static _VersionSpec := [
        {dc: 19,  ec: 7,  b1: 1, d1: 19,  b2: 0, d2: 0,  align: []},
        {dc: 34,  ec: 10, b1: 1, d1: 34,  b2: 0, d2: 0,  align: [6, 18]},
        {dc: 55,  ec: 15, b1: 1, d1: 55,  b2: 0, d2: 0,  align: [6, 22]},
        {dc: 80,  ec: 20, b1: 1, d1: 80,  b2: 0, d2: 0,  align: [6, 26]},
        {dc: 108, ec: 26, b1: 1, d1: 108, b2: 0, d2: 0,  align: [6, 30]},
        {dc: 136, ec: 18, b1: 2, d1: 68,  b2: 0, d2: 0,  align: [6, 34]},
        {dc: 156, ec: 20, b1: 2, d1: 78,  b2: 0, d2: 0,  align: [6, 22, 38]},
        {dc: 194, ec: 24, b1: 2, d1: 97,  b2: 0, d2: 0,  align: [6, 24, 42]},
        {dc: 232, ec: 30, b1: 2, d1: 116, b2: 0, d2: 0,  align: [6, 26, 46]},
        {dc: 274, ec: 18, b1: 2, d1: 68,  b2: 2, d2: 69, align: [6, 28, 50]}
    ]

    static Init() {
        Hotkey("#!j", (*) => this.OpenFromSelection())

        CommandPalette.RegisterCommand(
            "QR Code: Show for Selection / Clipboard",
            (*) => this.OpenFromSelection(),
            "Clipboard, Files & Text / Text & Utilities",
            "Win+Alt+J",
            "Generate an offline scannable QR code from selected text, clipboard, or live input"
        )
    }

    static OpenFromSelection(*) {
        try UsageTracker.Record("CMD", "QR Code: Show for Selection / Clipboard")
        txt := this._CaptureSelectionOrClipboard()
        if (txt == "")
            txt := "https://"
        this.Open(txt)
    }

    static _CaptureSelectionOrClipboard() {
        HotstringEngine.IsPasting := true
        sel := ""
        orig := ""
        try {
            saved := ClipboardAll()
            orig := A_Clipboard
            A_Clipboard := ""
            SendInput("^c")
            if ClipWait(0.25)
                sel := Trim(A_Clipboard, " `t`r`n")
            A_Clipboard := saved
        } finally {
            HotstringEngine.IgnoreClipboardUntil := A_TickCount + 350
            HotstringEngine.IsPasting := false
        }
        return (sel != "") ? sel : Trim(orig, " `t`r`n")
    }

    static Open(initialText := "") {
        if IsObject(this._Gui)
            this.Close()

        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — Offline QR Code")
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s11 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w220", "Scan to Phone (Offline)")
        g.SetFont("s8 c" Theme.TEXT_MUTED, "Segoe UI")
        this._InfoCtrl := g.Add("Text", "x+10 ym+3 w110 Right c" Theme.TEXT_MUTED, "")

        ; White container card framing the crisp QR image
        picBg := g.Add("Text", "xm y+10 w320 h320 BackgroundFFFFFF", "")
        this._PicCtrl := g.Add("Pic", "xp+10 yp+10 w300 h300 +0xE", "") ; SS_BITMAP (0xE)

        g.SetFont("s9 c" Theme.TEXT, "Segoe UI")
        this._EditCtrl := g.Add("Edit", "xm y+10 w320 r2 +Multi Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", initialText)

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        saveBtn  := g.Add("Button", "xm y+10 w100 h28", "Save PNG")
        copyBtn  := g.Add("Button", "x+8 yp w100 h28", "Copy Text")
        closeBtn := g.Add("Button", "x+32 yp w80 h28", "Close")

        this._Gui := g

        this._EditCtrl.OnEvent("Change", (*) => this._RenderToGui(this._EditCtrl.Value))
        saveBtn.OnEvent("Click",        (*) => this._PromptSavePng())
        copyBtn.OnEvent("Click",        (*) => (A_Clipboard := this._EditCtrl.Value, Theme.ShowToast("Copied QR text", 1200, Theme.SUCCESS)))
        closeBtn.OnEvent("Click",       (*) => this.Close())
        g.OnEvent("Escape",             (*) => this.Close())
        g.OnEvent("Close",              (*) => this.Close())

        this._RenderToGui(initialText)

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        g.Show("x" (mL + (mR - mL - gw) // 2) " y" (mT + Max(30, (mB - mT - gh) // 3)))
        this._EditCtrl.Focus()
    }

    static Close(*) {
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
        if (this._Hbm) {
            try DllCall("gdi32\DeleteObject", "ptr", this._Hbm)
            this._Hbm := 0
        }
        this._PicCtrl := 0
    }

    static _RenderToGui(txt) {
        this._CurText := txt
        if (txt == "") {
            this._CurQr := 0
            this._InfoCtrl.Value := "Type text below"
            return
        }
        try {
            qr := this.Encode(txt)
            this._CurQr := qr
            this._InfoCtrl.Value := "V" qr.version " (" qr.size "x" qr.size ")"
            newHbm := this.CreateQrHBitmap(qr, 300)
            oldHbm := SendMessage(0x0172, 0, newHbm, this._PicCtrl.Hwnd) ; STM_SETIMAGE
            if (oldHbm && oldHbm != newHbm)
                try DllCall("gdi32\DeleteObject", "ptr", oldHbm)
            if (this._Hbm && this._Hbm != oldHbm && this._Hbm != newHbm)
                try DllCall("gdi32\DeleteObject", "ptr", this._Hbm)
            this._Hbm := newHbm
        } catch as err {
            this._CurQr := 0
            this._InfoCtrl.Value := err.Message
        }
    }

    static _PromptSavePng(*) {
        if !IsObject(this._CurQr) {
            Theme.ShowToast("Nothing valid to save", 1400, Theme.WARNING)
            return
        }
        defPath := A_Desktop "\QR_" FormatTime(, "yyyyMMdd_HHmmss") ".png"
        outPath := FileSelect("S16", defPath, "Save QR Code as PNG", "PNG Image (*.png)")
        if (outPath == "")
            return
        if !RegExMatch(outPath, "i)\.png$")
            outPath .= ".png"
        if this.SaveQrPng(this._CurQr, outPath, 440)
            Theme.ShowToast("Saved QR PNG", 1500, Theme.SUCCESS)
        else
            Theme.ShowToast("Failed to save PNG", 1800, Theme.DANGER)
    }

    ; --- 2. NATIVE GDI HBITMAP RENDERER & PNG EXPORTER ---

    static CreateQrHBitmap(qrObj, targetPx := 300) {
        quiet := 4
        totalMods := qrObj.size + (quiet * 2)
        scale := Max(1, targetPx // totalMods)
        bmpPx := totalMods * scale
        offPx := Max(0, (targetPx - bmpPx) // 2)
        imgPx := Max(bmpPx, targetPx)

        ; 32bpp top-down DIB header (40 bytes BITMAPINFOHEADER)
        bi := Buffer(40, 0)
        NumPut("UInt", 40, bi, 0)
        NumPut("Int", imgPx, bi, 4)
        NumPut("Int", -imgPx, bi, 8) ; negative = top-down scanlines
        NumPut("UShort", 1, bi, 12)
        NumPut("UShort", 32, bi, 14)

        ppvBits := 0
        hdc := DllCall("user32\GetDC", "ptr", 0, "ptr")
        hbm := DllCall("gdi32\CreateDIBSection", "ptr", hdc, "ptr", bi.Ptr, "uint", 0, "ptr*", &ppvBits, "ptr", 0, "uint", 0, "ptr")
        DllCall("user32\ReleaseDC", "ptr", 0, "ptr", hdc)
        if (!hbm || !ppvBits)
            return 0

        ; Fill entire DIB white (0xFFFFFFFF)
        totalPixels := imgPx * imgPx
        DllCall("ntdll\RtlFillMemory", "ptr", ppvBits, "uptr", totalPixels * 4, "uchar", 0xFF)

        mods := qrObj.modules
        sz := qrObj.size
        stride := imgPx * 4

        Loop sz {
            r := A_Index - 1
            rowArr := mods[A_Index]
            Loop sz {
                c := A_Index - 1
                if (rowArr[A_Index] != 1)
                    continue
                x0 := offPx + ((c + quiet) * scale)
                y0 := offPx + ((r + quiet) * scale)
                Loop scale {
                    py := y0 + (A_Index - 1)
                    rowPtr := ppvBits + (py * stride) + (x0 * 4)
                    Loop scale
                        NumPut("UInt", 0xFF000000, rowPtr, (A_Index - 1) * 4)
                }
            }
        }
        return hbm
    }

    static SaveQrPng(qrObj, outPngPath, targetPx := 440) {
        quiet := 4
        totalMods := qrObj.size + (quiet * 2)
        scale := Max(2, targetPx // totalMods)
        imgPx := totalMods * scale

        ; Serialize module matrix as compact binary string
        rowsStr := ""
        for _, rowArr in qrObj.modules {
            for _, v in rowArr
                rowsStr .= v
            rowsStr .= "`n"
        }
        dataFile := A_Temp "\ahk_qr_mat_" A_TickCount ".txt"
        try FileDelete(dataFile)
        FileAppend(rowsStr, dataFile, "UTF-8")

        safeData := StrReplace(dataFile, "'", "''")
        safePng  := StrReplace(outPngPath, "'", "''")

        ps := "Add-Type -AssemblyName System.Drawing`n"
            . "$lines = (Get-Content '" safeData "' -Raw).Trim() -split [char]10`n"
            . "$sz = $lines.Count; $sc = " scale "; $q = " quiet "; $px = ($sz + 2*$q) * $sc`n"
            . "$bmp = New-Object System.Drawing.Bitmap($px, $px)`n"
            . "$g = [System.Drawing.Graphics]::FromImage($bmp); $g.Clear([System.Drawing.Color]::White)`n"
            . "$b = [System.Drawing.Brushes]::Black`n"
            . "for ($r = 0; $r -lt $sz; $r++) {`n"
            . "  $ln = $lines[$r].Trim()`n"
            . "  for ($c = 0; $c -lt $sz; $c++) {`n"
            . "    if ($ln[$c] -eq '1') { $g.FillRectangle($b, ($c+$q)*$sc, ($r+$q)*$sc, $sc, $sc) }`n"
            . "  }`n"
            . "}`n"
            . "$g.Dispose(); $bmp.Save('" safePng "', [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()`n"

        rc := RunWait("powershell.exe -NoProfile -WindowStyle Hidden -EncodedCommand " this._EncodeUtf16Base64(ps), , "Hide")
        try FileDelete(dataFile)
        return (rc == 0 && FileExist(outPngPath))
    }

    static _EncodeUtf16Base64(str) {
        charLen := StrLen(str)
        if (charLen == 0)
            return ""
        buf := Buffer((charLen + 1) * 2, 0)
        StrPut(str, buf, "UTF-16")
        rawBytes := charLen * 2
        outChars := 0
        DllCall("crypt32\CryptBinaryToStringW", "ptr", buf.Ptr, "uint", rawBytes, "uint", 0x40000001, "ptr", 0, "uint*", &outChars)
        if (outChars == 0)
            return ""
        outBuf := Buffer(outChars * 2, 0)
        DllCall("crypt32\CryptBinaryToStringW", "ptr", buf.Ptr, "uint", rawBytes, "uint", 0x40000001, "ptr", outBuf.Ptr, "uint*", &outChars)
        return StrGet(outBuf, "UTF-16")
    }

    ; --- 3. PURE AHK V2 ISO/IEC 18004 BYTE-MODE QR ENCODER (V1-V10, EC-L) ---

    static _InitGalois() {
        if this._GfReady
            return
        this._GfExp := []
        this._GfLog := []
        Loop 512
            this._GfExp.Push(0)
        Loop 256
            this._GfLog.Push(0)

        x := 1
        Loop 255 {
            i := A_Index - 1
            this._GfExp[i + 1] := x
            this._GfLog[x + 1] := i
            x <<= 1
            if (x & 0x100)
                x ^= 0x11D
        }
        Loop 257 {
            i := A_Index - 1
            this._GfExp[255 + i + 1] := this._GfExp[i + 1]
        }
        this._GfReady := true
    }

    static _GfMul(a, b) {
        if (a == 0 || b == 0)
            return 0
        return this._GfExp[this._GfLog[a + 1] + this._GfLog[b + 1] + 1]
    }

    static _RsGeneratorPoly(ecLen) {
        g := [1]
        Loop ecLen {
            deg := A_Index - 1
            factor := [1, this._GfExp[deg + 1]]
            nxt := []
            Loop g.Length + 1
                nxt.Push(0)
            for i, gVal in g {
                for j, fVal in factor
                    nxt[i + j - 1] ^= this._GfMul(gVal, fVal)
            }
            g := nxt
        }
        return g
    }

    static _RsComputeEc(dataArr, ecLen) {
        gen := this._RsGeneratorPoly(ecLen)
        work := []
        for _, b in dataArr
            work.Push(b)
        Loop ecLen
            work.Push(0)

        Loop dataArr.Length {
            i := A_Index
            coef := work[i]
            if (coef != 0) {
                Loop gen.Length {
                    j := A_Index
                    work[i + j - 1] ^= this._GfMul(gen[j], coef)
                }
            }
        }
        ec := []
        Loop ecLen
            ec.Push(work[dataArr.Length + A_Index])
        return ec
    }

    static Encode(text) {
        this._InitGalois()
        utfBuf := Buffer(StrPut(text, "UTF-8"))
        byteLen := StrPut(text, utfBuf, "UTF-8") - 1
        if (byteLen <= 0)
            throw Error("Empty input")
        if (byteLen > 271)
            throw Error("Text too long (" byteLen " bytes; max 271)")

        bytes := []
        Loop byteLen
            bytes.Push(NumGet(utfBuf, A_Index - 1, "UChar"))

        ver := 0
        spec := 0
        for idx, sp in this._VersionSpec {
            cntBits := (idx >= 10) ? 16 : 8
            totalBitsNeeded := 4 + cntBits + (byteLen * 8)
            if (totalBitsNeeded <= sp.dc * 8) {
                ver := idx
                spec := sp
                break
            }
        }
        if (ver == 0)
            throw Error("Too long (" byteLen " bytes; max 271)")

        ; Build bit stream: Byte Mode (0100), Count, UTF-8 Data, Terminator, Pad Codewords
        bits := []
        this._PushBits(bits, 0x4, 4)
        this._PushBits(bits, byteLen, (ver >= 10) ? 16 : 8)
        for _, b in bytes
            this._PushBits(bits, b, 8)

        maxBits := spec.dc * 8
        termLen := Min(4, maxBits - bits.Length)
        this._PushBits(bits, 0, termLen)
        while (Mod(bits.Length, 8) != 0)
            bits.Push(0)

        dataCw := []
        cwIdx := 1
        while (cwIdx <= bits.Length) {
            val := 0
            Loop 8 {
                val := (val << 1) | bits[cwIdx]
                cwIdx += 1
            }
            dataCw.Push(val)
        }

        padByte := 0xEC
        while (dataCw.Length < spec.dc) {
            dataCw.Push(padByte)
            padByte := (padByte == 0xEC) ? 0x11 : 0xEC
        }

        ; Split into RS blocks & compute EC per block
        dataBlocks := []
        ecBlocks   := []
        pos := 1
        Loop spec.b1 {
            blk := []
            Loop spec.d1 {
                blk.Push(dataCw[pos])
                pos += 1
            }
            dataBlocks.Push(blk)
            ecBlocks.Push(this._RsComputeEc(blk, spec.ec))
        }
        Loop spec.b2 {
            blk := []
            Loop spec.d2 {
                blk.Push(dataCw[pos])
                pos += 1
            }
            dataBlocks.Push(blk)
            ecBlocks.Push(this._RsComputeEc(blk, spec.ec))
        }

        ; Interleave Data codewords then EC codewords
        finalCw := []
        maxDataLen := Max(spec.d1, spec.d2)
        Loop maxDataLen {
            col := A_Index
            for _, blk in dataBlocks {
                if (col <= blk.Length)
                    finalCw.Push(blk[col])
            }
        }
        Loop spec.ec {
            col := A_Index
            for _, ecBlk in ecBlocks
                finalCw.Push(ecBlk[col])
        }

        ; Convert final interleaved codewords into flat bit list
        finalBits := []
        for _, cw in finalCw
            this._PushBits(finalBits, cw, 8)

        ; Place function patterns & try all 8 mask patterns
        size := 17 + (4 * ver)
        baseGrid := []
        reserved := []
        Loop size {
            rowG := []
            rowR := []
            Loop size {
                rowG.Push(0)
                rowR.Push(false)
            }
            baseGrid.Push(rowG)
            reserved.Push(rowR)
        }

        this._PlaceFinder(baseGrid, reserved, size, 0, 0)
        this._PlaceFinder(baseGrid, reserved, size, 0, size - 7)
        this._PlaceFinder(baseGrid, reserved, size, size - 7, 0)

        ; Timing patterns
        c := 8
        while (c <= size - 9) {
            v := (Mod(c, 2) == 0) ? 1 : 0
            baseGrid[7][c + 1] := v
            reserved[7][c + 1] := true
            baseGrid[c + 1][7] := v
            reserved[c + 1][7] := true
            c += 1
        }

        ; Alignment patterns
        for _, ar in spec.align {
            for _, ac in spec.align {
                if ((ar <= 8 && ac <= 8) || (ar <= 8 && ac >= size - 9) || (ar >= size - 9 && ac <= 8))
                    continue
                this._PlaceAlignment(baseGrid, reserved, ar, ac)
            }
        }

        ; Dark module + reserve format/version slots before placing data bits
        baseGrid[(4 * ver + 9) + 1][9] := 1
        reserved[(4 * ver + 9) + 1][9] := true
        this._ReserveFormatSlots(reserved, size)
        if (ver >= 7)
            this._PlaceVersionInfo(baseGrid, reserved, size, ver)

        this._PlaceDataBits(baseGrid, reserved, size, finalBits)

        bestMask := 0
        bestScore := 0x7FFFFFFF
        bestGrid := 0

        Loop 8 {
            mask := A_Index - 1
            cand := this._CloneGrid(baseGrid, size)
            this._ApplyMask(cand, reserved, size, mask)
            this._PlaceFormatInfo(cand, size, mask)
            score := this._EvalPenalty(cand, size)
            if (score < bestScore) {
                bestScore := score
                bestMask := mask
                bestGrid := cand
            }
        }

        return {version: ver, size: size, mask: bestMask, modules: bestGrid}
    }

    static _PushBits(arr, val, bitCount) {
        i := bitCount - 1
        while (i >= 0) {
            arr.Push((val >> i) & 1)
            i -= 1
        }
    }

    static _PlaceFinder(grid, res, size, topR, leftC) {
        dr := -1
        while (dr <= 7) {
            r := topR + dr
            if (r >= 0 && r < size) {
                dc := -1
                while (dc <= 7) {
                    c := leftC + dc
                    if (c >= 0 && c < size) {
                        isDark := (dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6)
                            && (dr == 0 || dr == 6 || dc == 0 || dc == 6 || (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4))
                        grid[r + 1][c + 1] := isDark ? 1 : 0
                        res[r + 1][c + 1] := true
                    }
                    dc += 1
                }
            }
            dr += 1
        }
    }

    static _PlaceAlignment(grid, res, centerR, centerC) {
        dr := -2
        while (dr <= 2) {
            dc := -2
            while (dc <= 2) {
                r := centerR + dr
                c := centerC + dc
                isDark := (Abs(dr) == 2 || Abs(dc) == 2 || (dr == 0 && dc == 0))
                grid[r + 1][c + 1] := isDark ? 1 : 0
                res[r + 1][c + 1] := true
                dc += 1
            }
            dr += 1
        }
    }

    static _ReserveFormatSlots(res, size) {
        Loop 9 {
            i := A_Index - 1
            if (i != 6) {
                res[9][i + 1] := true
                res[i + 1][9] := true
            }
        }
        Loop 8 {
            i := A_Index - 1
            res[9][(size - 8 + i) + 1] := true
        }
        Loop 7 {
            i := A_Index - 1
            res[(size - 7 + i) + 1][9] := true
        }
    }

    static _BchRemainder(val, poly, polyDegree, dataBits) {
        d := val
        hiBit := dataBits - 1
        i := hiBit
        while (i >= 0) {
            if (d & (1 << (i + polyDegree)))
                d ^= (poly << i)
            i -= 1
        }
        return d
    }

    static _PlaceFormatInfo(grid, size, mask) {
        ; EC-L = 01 (bits 14..13), generator 0x537 (deg 10), final XOR 0x5412
        fmtVal := (1 << 3) | mask
        rem := this._BchRemainder(fmtVal << 10, 0x537, 10, 5)
        bits := ((fmtVal << 10) | rem) ^ 0x5412

        getB(idx) => (bits >> idx) & 1

        Loop 6
            grid[9][A_Index] := getB(14 - (A_Index - 1))
        grid[9][8] := getB(8)
        grid[9][9] := getB(7)
        grid[8][9] := getB(6)
        Loop 6
            grid[(6 - A_Index) + 1][9] := getB(6 - A_Index)

        Loop 7
            grid[(size - 1 - (A_Index - 1)) + 1][9] := getB(14 - (A_Index - 1))
        Loop 8
            grid[9][(size - 8 + (A_Index - 1)) + 1] := getB(8 - A_Index)
    }

    static _PlaceVersionInfo(grid, res, size, ver) {
        rem := this._BchRemainder(ver << 12, 0x1F25, 12, 6)
        bits := (ver << 12) | rem
        Loop 18 {
            i := A_Index - 1
            v := (bits >> i) & 1
            a := size - 11 + Mod(i, 3)
            b := i // 3
            grid[a + 1][b + 1] := v
            res[a + 1][b + 1] := true
            grid[b + 1][a + 1] := v
            res[b + 1][a + 1] := true
        }
    }

    static _PlaceDataBits(grid, res, size, bitArr) {
        bitIdx := 1
        rightCol := size - 1
        dir := -1 ; upward first

        while (rightCol > 0) {
            if (rightCol == 6)
                rightCol -= 1 ; skip vertical timing column

            step := 0
            while (step < size) {
                r := (dir == -1) ? (size - 1 - step) : step
                Loop 2 {
                    c := rightCol - (A_Index - 1)
                    if !res[r + 1][c + 1] {
                        val := (bitIdx <= bitArr.Length) ? bitArr[bitIdx] : 0
                        grid[r + 1][c + 1] := val
                        bitIdx += 1
                    }
                }
                step += 1
            }
            dir := -dir
            rightCol -= 2
        }
    }

    static _CloneGrid(grid, size) {
        out := []
        Loop size {
            r := A_Index
            row := []
            Loop size
                row.Push(grid[r][A_Index])
            out.Push(row)
        }
        return out
    }

    static _ApplyMask(grid, res, size, mask) {
        Loop size {
            r := A_Index - 1
            Loop size {
                c := A_Index - 1
                if res[r + 1][c + 1]
                    continue
                invert := false
                switch mask {
                    case 0: invert := (Mod(r + c, 2) == 0)
                    case 1: invert := (Mod(r, 2) == 0)
                    case 2: invert := (Mod(c, 3) == 0)
                    case 3: invert := (Mod(r + c, 3) == 0)
                    case 4: invert := (Mod((r // 2) + (c // 3), 2) == 0)
                    case 5: invert := ((Mod(r * c, 2) + Mod(r * c, 3)) == 0)
                    case 6: invert := (Mod(Mod(r * c, 2) + Mod(r * c, 3), 2) == 0)
                    case 7: invert := (Mod(Mod(r + c, 2) + Mod(r * c, 3), 2) == 0)
                }
                if invert
                    grid[r + 1][c + 1] ^= 1
            }
        }
    }

    static _EvalPenalty(grid, size) {
        penalty := 0
        darkCount := 0

        ; Rule 1: 5+ consecutive same-color modules (row & col) + count dark modules
        Loop size {
            r := A_Index
            runColor := grid[r][1]
            runLen := 1
            if (runColor == 1)
                darkCount += 1
            c := 2
            while (c <= size) {
                v := grid[r][c]
                if (v == 1)
                    darkCount += 1
                if (v == runColor) {
                    runLen += 1
                } else {
                    if (runLen >= 5)
                        penalty += 3 + (runLen - 5)
                    runColor := v
                    runLen := 1
                }
                c += 1
            }
            if (runLen >= 5)
                penalty += 3 + (runLen - 5)
        }

        Loop size {
            c := A_Index
            runColor := grid[1][c]
            runLen := 1
            r := 2
            while (r <= size) {
                v := grid[r][c]
                if (v == runColor) {
                    runLen += 1
                } else {
                    if (runLen >= 5)
                        penalty += 3 + (runLen - 5)
                    runColor := v
                    runLen := 1
                }
                r += 1
            }
            if (runLen >= 5)
                penalty += 3 + (runLen - 5)
        }

        ; Rule 2: 2x2 uniform blocks
        Loop size - 1 {
            r := A_Index
            Loop size - 1 {
                c := A_Index
                v := grid[r][c]
                if (v == grid[r][c + 1] && v == grid[r + 1][c] && v == grid[r + 1][c + 1])
                    penalty += 3
            }
        }

        ; Rule 3: finder-like 1:1:3:1:1 patterns
        Loop size {
            r := A_Index
            Loop size - 10 {
                c := A_Index
                if (this._IsFinderLikeRow(grid, r, c))
                    penalty += 40
            }
        }
        Loop size {
            c := A_Index
            Loop size - 10 {
                r := A_Index
                if (this._IsFinderLikeCol(grid, r, c))
                    penalty += 40
            }
        }

        ; Rule 4: dark proportion deviation from 50%
        pct := (darkCount * 100.0) / (size * size)
        prev5 := Floor(pct / 5) * 5
        next5 := Ceil(pct / 5) * 5
        d1 := Abs(prev5 - 50) // 5
        d2 := Abs(next5 - 50) // 5
        penalty += Min(d1, d2) * 10
        return penalty
    }

    static _IsFinderLikeRow(g, r, c) {
        return (g[r][c]==1 && g[r][c+1]==0 && g[r][c+2]==1 && g[r][c+3]==1 && g[r][c+4]==1 && g[r][c+5]==0 && g[r][c+6]==1
             && g[r][c+7]==0 && g[r][c+8]==0 && g[r][c+9]==0 && g[r][c+10]==0)
            || (g[r][c]==0 && g[r][c+1]==0 && g[r][c+2]==0 && g[r][c+3]==0 && g[r][c+4]==1 && g[r][c+5]==0 && g[r][c+6]==1
             && g[r][c+7]==1 && g[r][c+8]==1 && g[r][c+9]==0 && g[r][c+10]==1)
    }

    static _IsFinderLikeCol(g, r, c) {
        return (g[r][c]==1 && g[r+1][c]==0 && g[r+2][c]==1 && g[r+3][c]==1 && g[r+4][c]==1 && g[r+5][c]==0 && g[r+6][c]==1
             && g[r+7][c]==0 && g[r+8][c]==0 && g[r+9][c]==0 && g[r+10][c]==0)
            || (g[r][c]==0 && g[r+1][c]==0 && g[r+2][c]==0 && g[r+3][c]==0 && g[r+4][c]==1 && g[r+5][c]==0 && g[r+6][c]==1
             && g[r+7][c]==1 && g[r+8][c]==1 && g[r+9][c]==0 && g[r+10][c]==1)
    }
}

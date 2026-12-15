#Requires AutoHotkey v2.0

; ==============================================================================
; modules/ScreenOcr.ahk — Windows 11 Native OCR Screen Text Grabber (Win+Alt+X)
;
; Sections:
;   1. State, Initialization & Hotkey Registration
;   2. Multi-Monitor Drag-Selection Overlay (Per-Monitor Physical Pixels)
;   3. RAM-Only Windows 11 WinRT OCR Worker (Powershell + Base64 Command)
; ==============================================================================

class ScreenOcr {
    ; --- 1. STATE & INITIALIZATION ---
    static _Capturing := false

    static Init() {
        ; AHK modifiers: ^=Ctrl, !=Alt, +=Shift, #=Win
        Hotkey("#!x", (*) => this.StartCapture())

        CommandPalette.RegisterCommand("Screen OCR: Grab Text from Screen", (*) => this.StartCapture(), "Clipboard, Files & Text / Clipboard & OCR", "Win+Alt+X", "Drag a box over any on-screen text to copy it via Windows 11 OCR")
    }

    ; --- 2. MULTI-MONITOR DRAG-SELECTION OVERLAY ---

    static StartCapture(*) {
        if this._Capturing
            return
        try UsageTracker.Record("CMD", "Screen OCR: Grab Text from Screen")
        this._Capturing := true

        overlayGui := 0
        hintGui    := 0
        selGui     := 0

        try {
            CoordMode("Mouse", "Screen")
            vx := SysGet(76) ; SM_XVIRTUALSCREEN
            vy := SysGet(77) ; SM_YVIRTUALSCREEN
            vw := SysGet(78) ; SM_CXVIRTUALSCREEN
            vh := SysGet(79) ; SM_CYVIRTUALSCREEN

            ; Dim virtual screen slightly to freeze visual focus & absorb clicks cleanly
            overlayGui := Gui("+AlwaysOnTop -Caption +ToolWindow -DPIScale")
            overlayGui.BackColor := "000000"
            WinSetTransparent(65, overlayGui.Hwnd)
            overlayGui.Show("x" vx " y" vy " w" vw " h" vh " NoActivate")

            ; Top-center hint banner on mouse monitor
            Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
            hintGui := Gui("+AlwaysOnTop -Caption +ToolWindow +Border -DPIScale")
            hintGui.BackColor := Theme.BG_DARK
            hintGui.MarginX := 14
            hintGui.MarginY := 6
            hintGui.SetFont("s10 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
            hintGui.Add("Text", "Background" Theme.BG_DARK " c" Theme.TEXT, "Drag a box around text to OCR   •   Esc to cancel")
            hintGui.Show("AutoSize Hide")
            hintGui.GetPos(, , &hw, &hh)
            hx := mL + ((mR - mL - hw) // 2)
            hy := mT + 14
            hintGui.Show("x" hx " y" hy " NoActivate")

            ; Wait for left mouse button press (or Esc / right-click cancel)
            cancelled := false
            while !GetKeyState("LButton", "P") {
                if (GetKeyState("Escape", "P") || GetKeyState("RButton", "P")) {
                    cancelled := true
                    break
                }
                Sleep(15)
            }
            if cancelled {
                this._DestroyOverlays(&overlayGui, &hintGui, &selGui)
                Theme.ShowToast("OCR cancelled", 1000)
                return
            }

            MouseGetPos(&startX, &startY)
            if IsObject(hintGui) {
                try hintGui.Destroy()
                hintGui := 0
            }

            selGui := Gui("+AlwaysOnTop -Caption +ToolWindow +Border -DPIScale")
            selGui.BackColor := Theme.ACCENT_LIGHT
            WinSetTransparent(95, selGui.Hwnd)

            curX := startX, curY := startY, curW := 0, curH := 0
            while GetKeyState("LButton", "P") {
                if GetKeyState("Escape", "P") {
                    cancelled := true
                    break
                }
                MouseGetPos(&mx, &my)
                nx := Min(startX, mx)
                ny := Min(startY, my)
                nw := Abs(mx - startX)
                nh := Abs(my - startY)
                if (nw != curW || nh != curH || nx != curX || ny != curY) {
                    curX := nx, curY := ny, curW := nw, curH := nh
                    if (curW >= 2 && curH >= 2) {
                        selGui.Show("x" curX " y" curY " w" curW " h" curH " NoActivate")
                        ToolTip(curW " × " curH)
                    }
                }
                Sleep(12)
            }

            ; Remove overlays completely before capturing screen pixels
            ToolTip()
            this._DestroyOverlays(&overlayGui, &hintGui, &selGui)
            Sleep(80)

            if cancelled || curW < 8 || curH < 8 {
                Theme.ShowToast("OCR cancelled (area too small)", 1100)
                return
            }

            this.RunOcrOnRegion(curX, curY, curW, curH)
        } finally {
            ToolTip()
            this._DestroyOverlays(&overlayGui, &hintGui, &selGui)
            this._Capturing := false
        }
    }

    static _DestroyOverlays(&overlayGui, &hintGui, &selGui) {
        if IsObject(selGui) {
            try selGui.Destroy()
            selGui := 0
        }
        if IsObject(hintGui) {
            try hintGui.Destroy()
            hintGui := 0
        }
        if IsObject(overlayGui) {
            try overlayGui.Destroy()
            overlayGui := 0
        }
    }

    ; --- 3. RAM-ONLY WINDOWS 11 WINRT OCR WORKER ---

    static RunOcrOnRegion(x, y, w, h) {
        Theme.ShowToast("Reading text (OCR)...", 1600, Theme.ACCENT)
        outFile := A_Temp "\ahk_ocr_" A_TickCount ".txt"
        try FileDelete(outFile)

        psScript := this.BuildOcrPsScript(x, y, w, h, outFile)
        b64 := this.EncodeUtf16Base64(psScript)

        try {
            RunWait('powershell.exe -NoProfile -WindowStyle Hidden -EncodedCommand ' b64, , "Hide")
        } catch as err {
            try FileDelete(outFile)
            Theme.ShowToast("OCR failed to launch: " err.Message, 2200, Theme.DANGER)
            return ""
        }

        ocrText := ""
        if FileExist(outFile) {
            try ocrText := FileRead(outFile, "UTF-8")
            try FileDelete(outFile)
        }

        ocrText := Trim(ocrText, " `t`r`n")
        if (ocrText == "") {
            Theme.ShowToast("No text detected in selected area", 1600, Theme.WARNING)
            return ""
        }

        ; Wait for any active toast to clear, copy OCR text to clipboard (feeds ClipboardHistory)
        A_Clipboard := ocrText
        norm := StrReplace(ocrText, "`r`n", "`n")
        StrReplace(norm, "`n", , , &nlCnt)
        lineCount := nlCnt + 1
        preview := RegExReplace(ocrText, "[\r\n]+", " ")
        if (StrLen(preview) > 48)
            preview := SubStr(preview, 1, 45) "..."
        Theme.ShowToast("OCR copied (" lineCount " line" (lineCount == 1 ? "" : "s") "): " preview, 2000, Theme.SUCCESS)
        return ocrText
    }

    static BuildOcrPsScript(x, y, w, h, outFile) {
        safeOut := StrReplace(outFile, "'", "''")
        return "Add-Type -AssemblyName System.Drawing`n"
            . "Add-Type -AssemblyName System.Runtime.WindowsRuntime`n"
            . "$dpi = Add-Type -MemberDefinition '[DllImport(`"user32.dll`")] public static extern IntPtr SetProcessDpiAwarenessContext(IntPtr v);' -Name 'OcrDpi' -Namespace 'Win32' -PassThru`n"
            . "try { $null = $dpi::SetProcessDpiAwarenessContext([IntPtr](-4)) } catch {}`n"
            . "$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation``1' })[0]`n"
            . "function Await($op, $type) { $t = $asTaskGeneric.MakeGenericMethod($type).Invoke($null, @($op)); $t.Wait(-1) | Out-Null; $t.Result }`n"
            . "$bmp = New-Object System.Drawing.Bitmap(" Integer(w) ", " Integer(h) ")`n"
            . "$g = [System.Drawing.Graphics]::FromImage($bmp)`n"
            . "$g.CopyFromScreen(" Integer(x) ", " Integer(y) ", 0, 0, $bmp.Size)`n"
            . "$g.Dispose()`n"
            . "if (" Integer(w) " -lt 240 -or " Integer(h) " -lt 180) {`n"
            . "  $b2 = New-Object System.Drawing.Bitmap((" Integer(w) " * 2), (" Integer(h) " * 2))`n"
            . "  $g2 = [System.Drawing.Graphics]::FromImage($b2)`n"
            . "  $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic`n"
            . "  $g2.DrawImage($bmp, 0, 0, $b2.Width, $b2.Height)`n"
            . "  $g2.Dispose(); $bmp.Dispose(); $bmp = $b2`n"
            . "}`n"
            . "$ms = New-Object System.IO.MemoryStream`n"
            . "$bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); $ms.Position = 0`n"
            . "$ras = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($ms)`n"
            . "$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType=WindowsRuntime]`n"
            . "$null = [Windows.Graphics.Imaging.SoftwareBitmap, Windows.Foundation, ContentType=WindowsRuntime]`n"
            . "$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType=WindowsRuntime]`n"
            . "$dec = Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($ras)) ([Windows.Graphics.Imaging.BitmapDecoder])`n"
            . "$sb = Await ($dec.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])`n"
            . "$eng = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()`n"
            . "$txt = ''`n"
            . "if ($eng) { $res = Await ($eng.RecognizeAsync($sb)) ([Windows.Media.Ocr.OcrResult]); $txt = ($res.Lines | ForEach-Object { $_.Text }) -join `"``r``n`" }`n"
            . "[System.IO.File]::WriteAllText('" safeOut "', $txt, (New-Object System.Text.UTF8Encoding($false)))`n"
            . "$ras.Dispose(); $ms.Dispose()`n"
    }

    static EncodeUtf16Base64(str) {
        charLen := StrLen(str)
        if (charLen == 0)
            return ""
        buf := Buffer((charLen + 1) * 2, 0)
        StrPut(str, buf, "UTF-16")
        rawBytes := charLen * 2
        outChars := 0
        ; 0x40000001 = CRYPT_STRING_BASE64 (0x1) | CRYPT_STRING_NOCRLF (0x40000000)
        DllCall("crypt32\CryptBinaryToStringW", "ptr", buf.Ptr, "uint", rawBytes, "uint", 0x40000001, "ptr", 0, "uint*", &outChars)
        if (outChars == 0)
            return ""
        outBuf := Buffer(outChars * 2, 0)
        DllCall("crypt32\CryptBinaryToStringW", "ptr", buf.Ptr, "uint", rawBytes, "uint", 0x40000001, "ptr", outBuf.Ptr, "uint*", &outChars)
        return StrGet(outBuf, "UTF-16")
    }
}

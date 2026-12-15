#Requires AutoHotkey v2.0

; ==============================================================================
; modules/QuickPreview.ahk — PowerToys Peek-Style Instant File & Palette Previewer
;
; Sections:
;   1. State, Initialization & Scoped Hotkeys (Explorer / Desktop / Zoom / Pan)
;   2. Windows Explorer (Multi-Tab) & Desktop Selection Reader
;   3. Resizable Preview Window, Navigation, Zoom & Drag-Pan Engine
;   4. Multi-Format Content Analyzer & High-DPI Margin-Trimmed WinRT PDF Renderer
;   5. GDI+ Bicubic Stage Renderer, Shell Thumbnails & Formatting Helpers
; ==============================================================================

class QuickPreview {
    ; --- 1. STATE & INITIALIZATION ---
    static _Gui         := 0
    static _TitleCtrl   := 0
    static _CounterCtrl := 0
    static _MetaCtrl    := 0
    static _EditCtrl    := 0
    static _PicCtrl     := 0
    static _PrevBtn     := 0
    static _NextBtn     := 0
    static _PrevPageBtn := 0
    static _NextPageBtn := 0
    static _OpenBtn     := 0
    static _RevealBtn   := 0
    static _CopyPathBtn := 0
    static _CopyTextBtn := 0
    static _ZoomFitBtn  := 0
    static _CloseBtn    := 0
    static _FooterCtrl  := 0

    static _CurrentPath     := ""
    static _CurrentItem     := 0
    static _FileList        := []
    static _CurrentIdx      := 0
    static _LastCanCopy     := false
    static _LastText        := ""
    static _LastCopyValue   := ""
    static _LastMetaBase    := ""
    static _PdfPageIdx      := 0
    static _PdfPageCount    := 0
    static _PdfCache        := Map() ; "lowerPath|modTime|pageIdx" -> {pngPath, pageCount}
    static _ExitHooked      := false
    static _DragHooked      := false

    ; Stage dimensions & zoom/pan state
    static _StageX          := 14
    static _StageY          := 68
    static _StageW          := 852
    static _StageH          := 510
    static _ResizeTimer     := 0

    static _ZoomSteps       := [1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0, 4.0]
    static _ZoomLevel       := 1.0
    static _TextFontSize    := 9.5
    static _PanX            := 0.5
    static _PanY            := 0.5
    static _CurrentImgSrc   := ""
    static _CachedThumbBmp  := 0
    static _ImgSrcW         := 0
    static _ImgSrcH         := 0
    static _IsImageMode     := false

    static _PanPollFn       := 0
    static _PanLastX        := 0
    static _PanLastY        := 0

    static _TextExts := Map(
        "txt", 1, "md", 1, "markdown", 1, "log", 1, "json", 1, "xml", 1, "csv", 1, "tsv", 1,
        "ini", 1, "cfg", 1, "conf", 1, "yaml", 1, "yml", 1, "toml", 1, "ahk", 1,
        "ps1", 1, "psm1", 1, "psd1", 1, "bat", 1, "cmd", 1, "sh", 1, "py", 1,
        "js", 1, "ts", 1, "jsx", 1, "tsx", 1, "mjs", 1, "cjs", 1, "html", 1, "htm", 1,
        "css", 1, "scss", 1, "less", 1, "sql", 1, "c", 1, "cpp", 1, "h", 1, "hpp", 1,
        "cs", 1, "java", 1, "kt", 1, "go", 1, "rs", 1, "rb", 1, "php", 1,
        "env", 1, "gitignore", 1, "reg", 1, "vbs", 1, "inf", 1, "nfo", 1, "srt", 1, "vtt", 1
    )
    static _NativeImageExts := Map("png", 1, "jpg", 1, "jpeg", 1, "bmp", 1, "gif", 1, "ico", 1, "tif", 1, "tiff", 1)
    static _ThumbImageExts  := Map("webp", 1, "heic", 1, "avif", 1, "svg", 1)
    static _ThumbMediaExts  := Map("mp4", 1, "mkv", 1, "mov", 1, "avi", 1, "webm", 1, "wmv", 1, "m4v", 1, "docx", 1, "xlsx", 1, "pptx", 1, "doc", 1, "xls", 1, "ppt", 1)

    static Init() {
        ; Instant Peek hotkey in File Explorer & Windows Desktop (ignores Edit controls like Rename / Address bar)
        HotIf((*) => this.IsExplorerOrDesktopActive())
        Hotkey("^Space", (*) => this.ToggleFromExplorer())
        HotIf()

        ; Modal navigation, actions & Ctrl+Wheel zoom while Quick Preview window is active
        HotIf((*) => this.IsActive())
        Hotkey("^Space",    (*) => this.Close())
        Hotkey("Space",     (*) => this.Close())
        Hotkey("Left",      (*) => this.Navigate(-1))
        Hotkey("Right",     (*) => this.Navigate(1))
        Hotkey("Enter",     (*) => this.OpenCurrentFile())
        Hotkey("!Enter",    (*) => this.RevealCurrentFile())
        Hotkey("^+c",       (*) => this.CopyCurrentPath())
        Hotkey("^WheelUp",   (*) => this.AdjustZoom(1))
        Hotkey("^WheelDown", (*) => this.AdjustZoom(-1))
        Hotkey("^=",         (*) => this.AdjustZoom(1))
        Hotkey("^-",         (*) => this.AdjustZoom(-1))
        Hotkey("^NumpadAdd", (*) => this.AdjustZoom(1))
        Hotkey("^NumpadSub", (*) => this.AdjustZoom(-1))
        Hotkey("^0",         (*) => this.ResetZoom())
        Hotkey("^Numpad0",   (*) => this.ResetZoom())
        HotIf()

        ; Wheel panning while viewing a zoomed image/PDF
        HotIf((*) => this.IsActive() && this.IsImageZoomed())
        Hotkey("WheelUp",    (*) => this.Pan(0, -0.14))
        Hotkey("WheelDown",  (*) => this.Pan(0, 0.14))
        Hotkey("+WheelUp",   (*) => this.Pan(-0.14, 0))
        Hotkey("+WheelDown", (*) => this.Pan(0.14, 0))
        HotIf()

        ; Multi-page PDF paging (only active when viewing a multi-page PDF)
        HotIf((*) => this.IsActive() && this._PdfPageCount > 1)
        Hotkey("PgUp", (*) => this.NavigatePdfPage(-1))
        Hotkey("PgDn", (*) => this.NavigatePdfPage(1))
        Hotkey("Up",   (*) => this.NavigatePdfPage(-1))
        Hotkey("Down", (*) => this.NavigatePdfPage(1))
        HotIf()

        this._EnsureDragPanHook()

        if !this._ExitHooked {
            this._ExitHooked := true
            OnExit((*) => this._ClearPdfCache())
        }

        CommandPalette.RegisterCommand(
            "Quick Preview: Peek Selected File (Explorer / Palette)",
            (*) => this.ToggleFromExplorer(),
            "Clipboard, Files & Text / Documents Search (%)",
            "Ctrl+Space",
            "PowerToys Peek-style instant preview for images, code/text, CSV, PDFs, ZIPs, folders & commands (Ctrl+Space in Explorer or Palette)"
        )
    }

    static IsActive() {
        return IsObject(this._Gui) && WinActive("ahk_id " this._Gui.Hwnd)
    }

    static IsImageZoomed() {
        return this._IsImageMode && this._ZoomLevel > 1.001
    }

    static IsExplorerOrDesktopActive() {
        try {
            hwnd := WinGetID("A")
            if !hwnd
                return false
            cls := WinGetClass("ahk_id " hwnd)
            if !(cls == "CabinetWClass" || cls == "ExploreWClass" || cls == "Progman" || cls == "WorkerW")
                return false
            ctrlHwnd := ControlGetFocus("A")
            if ctrlHwnd {
                ctrlCls := WinGetClass("ahk_id " ctrlHwnd)
                if (ctrlCls == "Edit" || InStr(ctrlCls, "RichEdit"))
                    return false
            }
            return true
        }
        return false
    }

    ; --- 2. WINDOWS EXPLORER (MULTI-TAB) & DESKTOP SELECTION READER ---

    static GetExplorerSelection(&fileList, &curIdx) {
        fileList := []
        curIdx := 0

        try hwnd := WinGetID("A")
        catch
            return ""
        if !hwnd
            return ""

        cls := WinGetClass("ahk_id " hwnd)
        shellApp := ComObject("Shell.Application")
        targetDoc := 0

        if (cls == "Progman" || cls == "WorkerW") {
            try {
                swHwnd := 0
                desktopWin := shellApp.Windows.FindWindowSW(0, 0, 8, &swHwnd, 1) ; SWC_DESKTOP=8, SWFO_NEEDDISPATCH=1
                if IsObject(desktopWin)
                    targetDoc := desktopWin.Document
            }
        } else if (cls == "CabinetWClass" || cls == "ExploreWClass") {
            activeTabHwnd := 0
            try activeTabHwnd := ControlGetHwnd("ShellTabWindowClass1", "ahk_id " hwnd)

            fallbackDoc := 0
            for win in shellApp.Windows {
                try {
                    if (win.HWND != hwnd)
                        continue
                    if !IsObject(fallbackDoc)
                        fallbackDoc := win.Document
                    if activeTabHwnd {
                        sb := ComObjQuery(win, "{6D5140C1-7436-11CE-8034-00AA006009FA}", "{000214E2-0000-0000-C000-000000000046}")
                        tabHwnd := 0
                        ComCall(3, sb, "ptr*", &tabHwnd) ; IShellBrowser::GetWindow
                        if (tabHwnd == activeTabHwnd) {
                            targetDoc := win.Document
                            break
                        }
                    } else {
                        targetDoc := win.Document
                        break
                    }
                }
            }
            if !IsObject(targetDoc)
                targetDoc := fallbackDoc
        }

        if !IsObject(targetDoc)
            return ""

        selPath := ""
        try {
            sel := targetDoc.SelectedItems()
            if (sel.Count == 0)
                return ""
            selPath := String(sel.Item(0).Path)
        } catch {
            return ""
        }
        if (selPath == "")
            return ""

        ; Collect sibling items in Explorer's current view order so Left/Right steps cleanly
        try {
            items := targetDoc.Folder.Items()
            lowerSel := StrLower(selPath)
            cap := 400
            for item in items {
                if (fileList.Length >= cap)
                    break
                p := ""
                try p := String(item.Path)
                if (p == "")
                    continue
                if (!FileExist(p) && !DirExist(p))
                    continue
                fileList.Push(p)
                if (StrLower(p) == lowerSel)
                    curIdx := fileList.Length
            }
        }

        if (fileList.Length == 0) {
            fileList := [selPath]
            curIdx := 1
        } else if (curIdx == 0) {
            fileList.InsertAt(1, selPath)
            curIdx := 1
        }
        return selPath
    }

    static ToggleFromExplorer(*) {
        if IsObject(this._Gui) {
            this.Close()
            return
        }
        fileList := []
        curIdx := 0
        selPath := this.GetExplorerSelection(&fileList, &curIdx)
        if (selPath == "") {
            Theme.ShowToast("Select a file or folder in Explorer to Quick Preview", 1700, Theme.WARNING)
            return
        }
        try UsageTracker.Record("CMD", "Quick Preview: Peek Selected File (Explorer / Palette)")
        this.Open(selPath, fileList, curIdx)
    }

    ; --- 3. RESIZABLE PREVIEW WINDOW, NAVIGATION, ZOOM & PAN ---

    static Toggle(filePath, fileList := "", curIdx := 0) {
        if (IsObject(this._Gui) && StrLower(this._CurrentPath) == StrLower(String(filePath))) {
            this.Close()
            return
        }
        this.Open(filePath, fileList, curIdx)
    }

    static Open(filePath, fileList := "", curIdx := 0) {
        cleanPath := Trim(String(filePath))
        if (cleanPath == "" || (!FileExist(cleanPath) && !DirExist(cleanPath))) {
            Theme.ShowToast("File not found for Quick Preview", 1600, Theme.WARNING)
            return
        }

        if (fileList is Array && fileList.Length > 0) {
            this._FileList := fileList.Clone()
            this._CurrentIdx := (curIdx >= 1 && curIdx <= this._FileList.Length)
                ? curIdx
                : this._FindIndexInList(cleanPath, this._FileList)
            if (this._CurrentIdx == 0) {
                this._FileList.InsertAt(1, cleanPath)
                this._CurrentIdx := 1
            }
        } else {
            this._BuildSiblingList(cleanPath, &sibs, &idx)
            this._FileList := sibs
            this._CurrentIdx := idx
        }

        if (StrLower(cleanPath) != StrLower(this._CurrentPath))
            this._ResetViewStateForNewItem()

        this._CurrentItem := 0
        this._CurrentPath := cleanPath
        if !IsObject(this._Gui)
            this._CreateGui()
        this._RenderCurrentItem()
    }

    static TogglePaletteItems(items, curIdx := 1) {
        if !(items is Array) || items.Length == 0
            return
        idx := Max(1, Min(items.Length, curIdx))
        targetKey := this._GetEntryKey(items[idx])
        curKey := IsObject(this._CurrentItem) ? this._GetEntryKey(this._CurrentItem) : StrLower(this._CurrentPath)
        if (IsObject(this._Gui) && targetKey != "" && targetKey == curKey) {
            this.Close()
            return
        }
        this.OpenPaletteItems(items, idx)
    }

    static OpenPaletteItems(items, curIdx := 1) {
        if !(items is Array) || items.Length == 0
            return
        idx := Max(1, Min(items.Length, curIdx))
        this._FileList := items.Clone()
        this._CurrentIdx := idx
        this._ResetViewStateForNewItem()
        this._ActivateEntry(this._FileList[idx])
        if !IsObject(this._Gui)
            this._CreateGui()
        this._RenderCurrentItem()
    }

    static _ActivateEntry(entry) {
        if (entry is String) {
            this._CurrentItem := 0
            this._CurrentPath := entry
            return
        }
        if (entry is Object && entry.HasProp("isPaletteCard") && entry.isPaletteCard) {
            this._CurrentItem := entry
            this._CurrentPath := entry.HasProp("filePath") ? String(entry.filePath) : ""
            return
        }
        if (entry is Object && entry.HasProp("filePath") && entry.filePath != "") {
            this._CurrentItem := 0
            this._CurrentPath := String(entry.filePath)
            return
        }
        this._CurrentItem := entry
        this._CurrentPath := ""
    }

    static _GetEntryKey(entry) {
        if (entry is String)
            return StrLower(entry)
        if (entry is Object) {
            if (entry.HasProp("key") && entry.key != "")
                return StrLower(String(entry.key))
            if (entry.HasProp("filePath") && entry.filePath != "")
                return StrLower(String(entry.filePath))
        }
        return ""
    }

    static _ResetViewStateForNewItem() {
        this._PdfPageIdx   := 0
        this._PdfPageCount := 0
        this._ZoomLevel    := 1.0
        this._PanX         := 0.5
        this._PanY         := 0.5
        this._ReleaseCachedThumb()
        this._CurrentImgSrc := ""
        this._ImgSrcW       := 0
        this._ImgSrcH       := 0
    }

    static Close(*) {
        this._StopDragPan()
        if (this._ResizeTimer) {
            SetTimer(this._ResizeTimer, 0)
            this._ResizeTimer := 0
        }
        this._ReleaseCachedThumb()
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
        this._TitleCtrl    := 0
        this._CounterCtrl  := 0
        this._MetaCtrl     := 0
        this._EditCtrl     := 0
        this._PicCtrl      := 0
        this._PrevBtn      := 0
        this._NextBtn      := 0
        this._PrevPageBtn  := 0
        this._NextPageBtn  := 0
        this._OpenBtn      := 0
        this._RevealBtn    := 0
        this._CopyPathBtn  := 0
        this._CopyTextBtn  := 0
        this._ZoomFitBtn   := 0
        this._CloseBtn     := 0
        this._FooterCtrl   := 0
        this._CurrentItem  := 0
        this._CurrentPath  := ""
        this._CurrentImgSrc := ""
        this._ImgSrcW      := 0
        this._ImgSrcH      := 0
        this._IsImageMode  := false
        this._PdfPageIdx   := 0
        this._PdfPageCount := 0
        this._ZoomLevel    := 1.0
        this._PanX         := 0.5
        this._PanY         := 0.5
        this._ClearPdfCache()
    }

    static Navigate(delta) {
        if (this._FileList.Length <= 1)
            return
        nextIdx := this._CurrentIdx + delta
        if (nextIdx < 1)
            nextIdx := this._FileList.Length
        else if (nextIdx > this._FileList.Length)
            nextIdx := 1

        nextEntry := this._FileList[nextIdx]
        if (nextEntry is String && !FileExist(nextEntry) && !DirExist(nextEntry)) {
            Theme.ShowToast("Item no longer exists on disk", 1300, Theme.WARNING)
            return
        }
        this._CurrentIdx := nextIdx
        this._ResetViewStateForNewItem()
        this._ActivateEntry(nextEntry)
        this._RenderCurrentItem()
    }

    static NavigatePdfPage(delta) {
        if (this._PdfPageCount <= 1)
            return
        nextPage := this._PdfPageIdx + delta
        if (nextPage < 0)
            nextPage := this._PdfPageCount - 1
        else if (nextPage >= this._PdfPageCount)
            nextPage := 0
        this._PdfPageIdx := nextPage
        this._ZoomLevel  := 1.0
        this._PanX       := 0.5
        this._PanY       := 0.5
        this._RenderCurrentItem()
    }

    static AdjustZoom(stepDelta) {
        if !IsObject(this._Gui)
            return
        if this._IsImageMode {
            curIdx := 1
            for idx, z in this._ZoomSteps {
                if (Abs(z - this._ZoomLevel) < 0.05) {
                    curIdx := idx
                    break
                }
            }
            nextIdx := Max(1, Min(this._ZoomSteps.Length, curIdx + stepDelta))
            if (nextIdx == curIdx)
                return
            this._ZoomLevel := this._ZoomSteps[nextIdx]
            if (this._ZoomLevel <= 1.001) {
                this._PanX := 0.5
                this._PanY := 0.5
            }
            this._RefreshImageStage()
            this._UpdateZoomIndicators()
        } else if IsObject(this._EditCtrl) {
            nextSize := Max(7.5, Min(24.0, this._TextFontSize + (stepDelta * 1.5)))
            if (Abs(nextSize - this._TextFontSize) < 0.05)
                return
            this._TextFontSize := nextSize
            this._EditCtrl.SetFont("s" this._TextFontSize, "Consolas")
            this._UpdateZoomIndicators()
        }
    }

    static ResetZoom(*) {
        if !IsObject(this._Gui)
            return
        if this._IsImageMode {
            this._ZoomLevel := 1.0
            this._PanX      := 0.5
            this._PanY      := 0.5
            this._RefreshImageStage()
            this._UpdateZoomIndicators()
        } else if IsObject(this._EditCtrl) {
            this._TextFontSize := 9.5
            this._EditCtrl.SetFont("s9.5", "Consolas")
            this._UpdateZoomIndicators()
        }
    }

    static Pan(dx, dy) {
        if (!this._IsImageMode || this._ZoomLevel <= 1.001)
            return
        this._PanX := Max(0.0, Min(1.0, this._PanX + dx))
        this._PanY := Max(0.0, Min(1.0, this._PanY + dy))
        this._RefreshImageStage()
    }

    static _UpdateZoomIndicators() {
        if !IsObject(this._MetaCtrl)
            return
        if this._IsImageMode {
            pct := Round(this._ZoomLevel * 100)
            if IsObject(this._ZoomFitBtn)
                this._ZoomFitBtn.Text := (this._ZoomLevel <= 1.001) ? "Fit" : (pct "%")
            this._MetaCtrl.Value := this._LastMetaBase (this._ZoomLevel > 1.001 ? "  •  Zoom " pct "% (Drag/Wheel to Pan, Ctrl+0 Reset)" : "")
        } else {
            pct := Round((this._TextFontSize / 9.5) * 100)
            if IsObject(this._ZoomFitBtn)
                this._ZoomFitBtn.Text := (pct == 100) ? "100%" : (pct "%")
            this._MetaCtrl.Value := this._LastMetaBase (pct != 100 ? "  •  Text " pct "%" : "")
        }
    }

    static _EnsureDragPanHook() {
        if this._DragHooked
            return
        this._DragHooked := true
        OnMessage(0x0201, (wParam, lParam, msg, hwnd) => this._OnLButtonDown(hwnd))
    }

    static _OnLButtonDown(hwnd) {
        if (!IsObject(this._Gui) || !IsObject(this._PicCtrl) || hwnd != this._PicCtrl.Hwnd)
            return
        if !this.IsImageZoomed()
            return
        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my)
        this._PanLastX := mx
        this._PanLastY := my
        this._StopDragPan()
        this._PanPollFn := () => this._PollDragPan()
        SetTimer(this._PanPollFn, 20)
    }

    static _PollDragPan() {
        if (!GetKeyState("LButton", "P") || !IsObject(this._Gui) || !this.IsImageZoomed()) {
            this._StopDragPan()
            return
        }
        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my)
        dx := mx - this._PanLastX
        dy := my - this._PanLastY
        if (dx == 0 && dy == 0)
            return
        this._PanLastX := mx
        this._PanLastY := my

        stepScale := 1.0 / (Max(1, this._StageW) * 0.65 * this._ZoomLevel)
        this._PanX := Max(0.0, Min(1.0, this._PanX - (dx * stepScale)))
        this._PanY := Max(0.0, Min(1.0, this._PanY - (dy * (1.0 / (Max(1, this._StageH) * 0.65 * this._ZoomLevel)))))
        this._RefreshImageStage()
    }

    static _StopDragPan() {
        if (this._PanPollFn) {
            SetTimer(this._PanPollFn, 0)
            this._PanPollFn := 0
        }
    }

    static OpenCurrentFile(*) {
        if IsObject(this._CurrentItem) {
            act := this._CurrentItem.HasProp("onOpen") ? this._CurrentItem.onOpen : 0
            this.Close()
            if IsObject(act)
                try act.Call()
            return
        }
        p := this._CurrentPath
        if (p == "")
            return
        this.Close()
        try Run('"' p '"')
        catch as err
            Theme.ShowToast("Could not open: " err.Message, 2000, Theme.DANGER)
    }

    static RevealCurrentFile(*) {
        if (IsObject(this._CurrentItem) && this._CurrentItem.HasProp("onReveal") && IsObject(this._CurrentItem.onReveal)) {
            rev := this._CurrentItem.onReveal
            this.Close()
            try rev.Call()
            return
        }
        p := this._CurrentPath
        if (p == "")
            return
        this.Close()
        if DirExist(p) {
            try Run('explorer.exe "' p '"')
        } else {
            try Run('explorer.exe /select,"' p '"')
        }
    }

    static CopyCurrentPath(*) {
        if IsObject(this._CurrentItem) {
            if (this._LastCopyValue != "") {
                A_Clipboard := this._LastCopyValue
                Theme.ShowToast("Copied: " this._LastCopyValue, 1400, Theme.SUCCESS)
                return
            }
            if (this._LastCanCopy && this._LastText != "") {
                this.CopyPreviewText()
                return
            }
            return
        }
        if (this._CurrentPath == "")
            return
        A_Clipboard := this._CurrentPath
        SplitPath(this._CurrentPath, &fn)
        Theme.ShowToast("Copied path: " fn, 1400, Theme.SUCCESS)
    }

    static CopyPreviewText(*) {
        if (!this._LastCanCopy || this._LastText == "")
            return
        A_Clipboard := this._LastText
        Theme.ShowToast("Copied preview text (" StrLen(this._LastText) " chars)", 1400, Theme.SUCCESS)
    }

    static _CreateGui() {
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        winW := Max(880, Min(1140, Round((mR - mL) * 0.72)))
        winH := Max(640, Min(900, Round((mB - mT) * 0.84)))
        this._StageW := winW - 28
        this._StageH := winH - 136

        g := Theme.CreateGui("+AlwaysOnTop +Resize +MinSize860x540", "AHK Command Suite — Quick Preview")
        g.MarginX := 14
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        this._TitleCtrl := g.Add("Text", "x14 y12 w" (winW - 160), "")
        g.SetFont("s9 Bold c" Theme.TEXT_MUTED, "Segoe UI")
        this._CounterCtrl := g.Add("Text", "x" (winW - 136) " y16 w122 Right c" Theme.TEXT_MUTED, "")

        g.SetFont("s8.5 c" Theme.TEXT_MUTED, "Segoe UI")
        this._MetaCtrl := g.Add("Text", "x14 y40 w" this._StageW " c" Theme.TEXT_MUTED, "")

        ; Overlapping stage controls: Edit for code/text/cards, Picture for high-DPI images/PDFs
        g.SetFont("s" this._TextFontSize " c" Theme.TEXT_SOFT, "Consolas")
        this._EditCtrl := g.Add(
            "Edit",
            "x" this._StageX " y" this._StageY " w" this._StageW " h" this._StageH " +ReadOnly +Multi +VScroll +HScroll Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200",
            ""
        )
        this._PicCtrl := g.Add(
            "Picture",
            "x" this._StageX " y" this._StageY " w" this._StageW " h" this._StageH " Hidden +0x200 Background" Theme.BG_SURFACE,
            ""
        )

        btnY := winH - 58
        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        this._PrevBtn     := g.Add("Button", "x14 y" btnY " w70 h28", "← Prev")
        this._NextBtn     := g.Add("Button", "x88 y" btnY " w70 h28", "Next →")
        this._PrevPageBtn := g.Add("Button", "x166 y" btnY " w58 h28 Hidden", "◀ Pg")
        this._NextPageBtn := g.Add("Button", "x228 y" btnY " w58 h28 Hidden", "Pg ▶")
        this._OpenBtn     := g.Add("Button", "x296 y" btnY " w102 h28", "Open (Enter)")
        this._RevealBtn   := g.Add("Button", "x404 y" btnY " w122 h28", "Explorer (Alt+Enter)")
        this._CopyPathBtn := g.Add("Button", "x532 y" btnY " w82 h28", "Copy Path")
        this._CopyTextBtn := g.Add("Button", "x620 y" btnY " w82 h28 Disabled", "Copy Text")
        this._ZoomFitBtn  := g.Add("Button", "x708 y" btnY " w58 h28", "Fit")
        this._CloseBtn    := g.Add("Button", "x" (winW - 84) " y" btnY " w70 h28", "Close")

        g.SetFont("s8.5 c" Theme.TEXT_MUTED, "Segoe UI")
        this._FooterCtrl := g.Add("Text", "x14 y" (winH - 24) " w" this._StageW, "←/→: Prev/Next   •   Ctrl+Wheel: Zoom (Drag: Pan, Ctrl+0: Reset)   •   PgUp/PgDn: PDF Pages   •   Space/Esc: Close")

        this._PrevBtn.OnEvent("Click",     (*) => this.Navigate(-1))
        this._NextBtn.OnEvent("Click",     (*) => this.Navigate(1))
        this._PrevPageBtn.OnEvent("Click", (*) => this.NavigatePdfPage(-1))
        this._NextPageBtn.OnEvent("Click", (*) => this.NavigatePdfPage(1))
        this._OpenBtn.OnEvent("Click",     (*) => this.OpenCurrentFile())
        this._RevealBtn.OnEvent("Click",   (*) => this.RevealCurrentFile())
        this._CopyPathBtn.OnEvent("Click", (*) => this.CopyCurrentPath())
        this._CopyTextBtn.OnEvent("Click", (*) => this.CopyPreviewText())
        this._ZoomFitBtn.OnEvent("Click",  (*) => this.ResetZoom())
        this._CloseBtn.OnEvent("Click",    (*) => this.Close())
        g.OnEvent("Size",                  (guiObj, minMax, w, h) => this._OnResize(minMax, w, h))
        g.OnEvent("Escape",                (*) => this.Close())
        g.OnEvent("Close",                 (*) => this.Close())

        this._Gui := g

        px := mL + Max(10, (mR - mL - winW) // 2)
        py := mT + Max(16, (mB - mT - winH) // 2)
        g.Show("x" px " y" py " w" winW " h" winH)
    }

    static _OnResize(minMax, w, h) {
        if (minMax == -1 || w <= 0 || h <= 0 || !IsObject(this._Gui))
            return

        this._StageW := Max(240, w - 28)
        this._StageH := Max(180, h - 136)

        try {
            this._TitleCtrl.Move(14, 12, Max(120, w - 160))
            this._CounterCtrl.Move(Max(14, w - 136), 16, 122)
            this._MetaCtrl.Move(14, 40, this._StageW)
            this._EditCtrl.Move(this._StageX, this._StageY, this._StageW, this._StageH)

            btnY := h - 58
            this._PrevBtn.Move(14, btnY, 70, 28)
            this._NextBtn.Move(88, btnY, 70, 28)
            this._PrevPageBtn.Move(166, btnY, 58, 28)
            this._NextPageBtn.Move(228, btnY, 58, 28)
            this._OpenBtn.Move(296, btnY, 102, 28)
            this._RevealBtn.Move(404, btnY, 122, 28)
            this._CopyPathBtn.Move(532, btnY, 82, 28)
            this._CopyTextBtn.Move(620, btnY, 82, 28)
            this._ZoomFitBtn.Move(708, btnY, 58, 28)
            this._CloseBtn.Move(Max(772, w - 84), btnY, 70, 28)
            this._FooterCtrl.Move(14, h - 24, this._StageW)
        }

        if this._IsImageMode {
            if (this._ResizeTimer)
                SetTimer(this._ResizeTimer, 0)
            this._ResizeTimer := () => this._DeferredResizeImageRefresh()
            SetTimer(this._ResizeTimer, -45)
        }
    }

    static _DeferredResizeImageRefresh() {
        this._ResizeTimer := 0
        if (IsObject(this._Gui) && this._IsImageMode)
            this._RefreshImageStage()
    }

    static _RenderCurrentItem() {
        if !IsObject(this._Gui)
            return

        hasNav := (this._FileList.Length > 1)
        this._PrevBtn.Opt(hasNav ? "-Disabled" : "+Disabled")
        this._NextBtn.Opt(hasNav ? "-Disabled" : "+Disabled")
        this._CounterCtrl.Value := this._FileList.Length > 0 ? (this._CurrentIdx " / " this._FileList.Length) : ""

        ; Palette item (Command / Folder / Hotstring / Clipboard / Scratchpad)
        if IsObject(this._CurrentItem) {
            it := this._CurrentItem
            this._TitleCtrl.Value := it.HasProp("title") ? it.title : "Preview"
            this._LastMetaBase    := it.HasProp("metaLine") ? it.metaLine : ""
            this._PdfPageCount    := 0
            this._PrevPageBtn.Visible := false
            this._NextPageBtn.Visible := false

            this._OpenBtn.Text := (it.HasProp("openLabel") && it.openLabel != "") ? it.openLabel : "Run (Enter)"
            this._OpenBtn.Opt((it.HasProp("onOpen") && IsObject(it.onOpen)) ? "-Disabled" : "+Disabled")

            hasRev := (it.HasProp("onReveal") && IsObject(it.onReveal))
            this._RevealBtn.Opt(hasRev ? "-Disabled" : "+Disabled")

            copyVal := it.HasProp("copyValue") ? String(it.copyValue) : ""
            this._LastCopyValue := copyVal
            this._CopyPathBtn.Text := "Copy Value"
            this._CopyPathBtn.Opt((copyVal != "" || (it.HasProp("canCopyText") && it.canCopyText)) ? "-Disabled" : "+Disabled")

            txt := it.HasProp("text") ? String(it.text) : ""
            canCopy := it.HasProp("canCopyText") ? !!it.canCopyText : (txt != "")
            this._LastCanCopy := canCopy
            this._LastText    := canCopy ? txt : ""
            this._CopyTextBtn.Opt(canCopy ? "-Disabled" : "+Disabled")

            this._IsImageMode   := false
            this._CurrentImgSrc := ""
            this._ImgSrcW       := 0
            this._ImgSrcH       := 0
            this._PicCtrl.Value    := ""
            this._PicCtrl.Visible  := false
            this._EditCtrl.Visible := true
            this._EditCtrl.SetFont("s" this._TextFontSize, "Consolas")
            this._EditCtrl.Value   := txt
            SendMessage(0x00B1, 0, 0, this._EditCtrl.Hwnd)
            this._EditCtrl.Focus()
            this._UpdateZoomIndicators()
            return
        }

        ; Standard File / Folder Preview
        p := this._CurrentPath
        SplitPath(p, &fileName, , &pExt)
        if (fileName == "")
            fileName := p

        this._OpenBtn.Text := "Open (Enter)"
        this._OpenBtn.Opt("-Disabled")
        this._RevealBtn.Opt("-Disabled")
        this._CopyPathBtn.Text := "Copy Path"
        this._CopyPathBtn.Opt("-Disabled")
        this._LastCopyValue := ""

        this._TitleCtrl.Value := fileName
        if (StrLower(pExt) == "pdf")
            this._MetaCtrl.Value := "PDF  •  Rendering & auto-trimming page " (this._PdfPageIdx + 1) "..."

        info := this.AnalyzeFile(p, true, this._PdfPageIdx)
        this._LastMetaBase := info.metaLine

        this._PdfPageCount := info.HasProp("pdfPages") ? info.pdfPages : 0
        showPdfNav := (this._PdfPageCount > 1)
        this._PrevPageBtn.Visible := showPdfNav
        this._NextPageBtn.Visible := showPdfNav

        this._LastCanCopy := info.canCopyText
        this._LastText    := info.canCopyText ? info.text : ""
        this._CopyTextBtn.Opt(info.canCopyText ? "-Disabled" : "+Disabled")

        this._ReleaseCachedThumb()
        if (info.mode == "IMAGE_FILE" || info.mode == "IMAGE_HBITMAP") {
            this._IsImageMode := true
            if (info.mode == "IMAGE_FILE") {
                this._CurrentImgSrc := (info.HasProp("renderPath") && info.renderPath != "") ? info.renderPath : p
                this._ImgSrcW := info.imgW
                this._ImgSrcH := info.imgH
            } else {
                this._CurrentImgSrc  := ""
                this._CachedThumbBmp := info.hBmp
                this._GetBitmapDimensions(info.hBmp, &tw, &th)
                this._ImgSrcW := tw
                this._ImgSrcH := th
            }

            this._EditCtrl.Visible := false
            this._PicCtrl.Visible  := true
            this._RefreshImageStage()
            this._PicCtrl.Focus()
        } else {
            this._IsImageMode   := false
            this._CurrentImgSrc := ""
            this._ImgSrcW       := 0
            this._ImgSrcH       := 0
            this._PicCtrl.Value    := ""
            this._PicCtrl.Visible  := false
            this._EditCtrl.Visible := true
            this._EditCtrl.SetFont("s" this._TextFontSize, "Consolas")
            this._EditCtrl.Value   := info.text
            SendMessage(0x00B1, 0, 0, this._EditCtrl.Hwnd)
            this._EditCtrl.Focus()
        }
        this._UpdateZoomIndicators()
    }

    static _RefreshImageStage() {
        if (!IsObject(this._Gui) || !IsObject(this._PicCtrl) || !this._IsImageMode)
            return

        srcW := this._ImgSrcW
        srcH := this._ImgSrcH
        if (srcW <= 0 || srcH <= 0)
            return

        maxW := Max(120, this._StageW - 8)
        maxH := Max(120, this._StageH - 8)
        this._CalcFittedBox(srcW, srcH, maxW, maxH, &fitW, &fitH)

        if (this._ZoomLevel <= 1.001) {
            drawW := fitW
            drawH := fitH
            cropX := 0, cropY := 0, cropW := srcW, cropH := srcH
        } else {
            ; Zoom expands viewport up to stage bounds, then crops proportionally around (PanX, PanY)
            drawW := Min(maxW, Max(1, Round(fitW * this._ZoomLevel)))
            drawH := Min(maxH, Max(1, Round(fitH * this._ZoomLevel)))
            fitScale := fitW / srcW
            visSrcW := drawW / (fitScale * this._ZoomLevel)
            visSrcH := drawH / (fitScale * this._ZoomLevel)
            cropW := Max(1, Min(srcW, Round(visSrcW)))
            cropH := Max(1, Min(srcH, Round(visSrcH)))
            cx := this._PanX * srcW
            cy := this._PanY * srcH
            cropX := Max(0, Min(srcW - cropW, Round(cx - (cropW / 2))))
            cropY := Max(0, Min(srcH - cropH, Round(cy - (cropH / 2))))
        }

        drawX := this._StageX + ((this._StageW - drawW) // 2)
        drawY := this._StageY + ((this._StageH - drawH) // 2)
        this._PicCtrl.Move(drawX, drawY, drawW, drawH)

        ; High-quality GDI+ bicubic crop/scale works uniformly for files and cached HBITMAPs
        outBmp := this._RenderGdipBitmap(this._CurrentImgSrc, this._CachedThumbBmp, cropX, cropY, cropW, cropH, drawW, drawH)
        if outBmp {
            try this._PicCtrl.Value := "HBITMAP:*" outBmp
            try DllCall("DeleteObject", "ptr", outBmp)
        } else if (this._CurrentImgSrc != "") {
            this._PicCtrl.Value := "*w" drawW " *h" drawH " " this._CurrentImgSrc
        } else if (this._CachedThumbBmp) {
            try this._PicCtrl.Value := "HBITMAP:*" this._CachedThumbBmp
        }
    }

    static _ReleaseCachedThumb() {
        if (this._CachedThumbBmp) {
            try DllCall("DeleteObject", "ptr", this._CachedThumbBmp)
            this._CachedThumbBmp := 0
        }
    }

    ; --- 4. MULTI-FORMAT CONTENT ANALYZER & WINRT PDF RENDERER ---

    static AnalyzeFile(filePath, includeThumbnails := true, pdfPageIdx := 0) {
        cleanPath := Trim(String(filePath))
        SplitPath(cleanPath, &name, &dir, &ext)
        lowerExt := StrLower(ext)

        if DirExist(cleanPath)
            return this._AnalyzeDirectory(cleanPath)

        if !FileExist(cleanPath) {
            return {
                mode: "TEXT",
                badge: "MISSING",
                metaLine: "File not found: " cleanPath,
                text: "File does not exist:`r`n" cleanPath,
                imgW: 0,
                imgH: 0,
                canCopyText: false
            }
        }

        sizeBytes := 0
        modRaw := ""
        creRaw := ""
        attr := ""
        try sizeBytes := FileGetSize(cleanPath)
        try modRaw    := FileGetTime(cleanPath, "M")
        try creRaw    := FileGetTime(cleanPath, "C")
        try attr      := FileGetAttrib(cleanPath)

        sizeTxt := this.FormatFileSize(sizeBytes)
        modTxt  := (modRaw != "") ? FormatTime(modRaw, "yyyy-MM-dd HH:mm") : "Unknown"
        creTxt  := (creRaw != "") ? FormatTime(creRaw, "yyyy-MM-dd HH:mm") : "Unknown"
        badge   := (lowerExt != "") ? StrUpper(lowerExt) : "FILE"
        baseMeta := badge "  •  " sizeTxt "  •  Modified " modTxt "  •  " dir

        ; 1. Native GDI+ images
        if this._NativeImageExts.Has(lowerExt) {
            if this.GetImageDimensions(cleanPath, &iw, &ih) {
                return {
                    mode: "IMAGE_FILE",
                    badge: badge,
                    metaLine: badge "  •  " iw " × " ih " px  •  " sizeTxt "  •  Modified " modTxt "  •  " dir,
                    text: "",
                    imgW: iw,
                    imgH: ih,
                    canCopyText: false
                }
            }
        }

        ; 2. Native WinRT multi-page PDF renderer (high-DPI + smart white-margin trim)
        pdfErr := ""
        if (includeThumbnails && lowerExt == "pdf") {
            pdfCnt := 0
            pngPath := this.RenderPdfPage(cleanPath, pdfPageIdx, &pdfCnt, &pdfErr)
            if (pngPath != "" && this.GetImageDimensions(pngPath, &iw, &ih)) {
                curPg := Min(Max(1, pdfPageIdx + 1), Max(1, pdfCnt))
                return {
                    mode: "IMAGE_FILE",
                    renderPath: pngPath,
                    pdfPages: pdfCnt,
                    pdfPage: curPg,
                    badge: "PDF",
                    metaLine: "PDF  •  Page " curPg " of " pdfCnt "  •  " sizeTxt "  •  Modified " modTxt "  •  " dir,
                    text: "",
                    imgW: iw,
                    imgH: ih,
                    canCopyText: false
                }
            }
        }

        ; 3. Modern images & Video/Office shell thumbnails
        if includeThumbnails && (this._ThumbImageExts.Has(lowerExt) || lowerExt == "pdf" || this._ThumbMediaExts.Has(lowerExt)) {
            hBmp := this.GetShellThumbnail(cleanPath, this._StageW - 12, this._StageH - 12, true)
            if hBmp {
                extraInfo := ""
                if (lowerExt == "pdf") {
                    pdfMeta := this.SniffPdfInfo(cleanPath)
                    if (pdfMeta.version != "" || pdfMeta.pages > 0)
                        extraInfo := "PDF " (pdfMeta.version != "" ? pdfMeta.version : "") (pdfMeta.pages > 0 ? " (~" pdfMeta.pages " pg)" : "") "  •  "
                }
                return {
                    mode: "IMAGE_HBITMAP",
                    hBmp: hBmp,
                    badge: badge,
                    metaLine: badge "  •  " extraInfo sizeTxt "  •  Modified " modTxt "  •  " dir,
                    text: "",
                    imgW: 0,
                    imgH: 0,
                    canCopyText: false
                }
            }
        }

        ; 4. ZIP archives
        if (lowerExt == "zip") {
            zipTxt := this._AnalyzeZipText(cleanPath, sizeTxt, modTxt)
            return {
                mode: "TEXT",
                badge: "ZIP",
                metaLine: "ZIP Archive  •  " sizeTxt "  •  Modified " modTxt "  •  " dir,
                text: zipTxt,
                imgW: 0,
                imgH: 0,
                canCopyText: true
            }
        }

        ; 5. Text / Code / Logs / CSV / TSV (or small extensionless text files)
        if this._TextExts.Has(lowerExt) || (lowerExt == "" && sizeBytes > 0 && sizeBytes <= 65536) {
            textRes := this._ReadTextPreview(cleanPath, lowerExt, sizeBytes)
            if textRes.isText {
                return {
                    mode: "TEXT",
                    badge: badge,
                    metaLine: baseMeta (textRes.truncated ? "  •  Showing first 64 KB" : ""),
                    text: textRes.text,
                    imgW: 0,
                    imgH: 0,
                    canCopyText: true
                }
            }
        }

        ; 6. PDF fallback / Media / Binary Metadata Card
        extraCard := ""
        if (lowerExt == "pdf") {
            pdfMeta := this.SniffPdfInfo(cleanPath)
            if (pdfMeta.version != "")
                extraCard .= "PDF Version:  " pdfMeta.version "`r`n"
            if (pdfMeta.pages > 0)
                extraCard .= "Pages (est):  " pdfMeta.pages "`r`n"
            if (pdfErr != "")
                extraCard .= "Note:         " pdfErr "`r`n"
            extraCard .= "Tip:          Press Enter to open in your default PDF viewer.`r`n"
        } else if (lowerExt == "exe" || lowerExt == "dll" || lowerExt == "msi") {
            try {
                ver := FileGetVersion(cleanPath)
                if (ver != "")
                    extraCard .= "File Version: " ver "`r`n"
            }
        }

        card := ""
            . "File Name:    " name "`r`n"
            . "Type:         " badge "`r`n"
            . "Size:         " sizeTxt " (" this._FormatWithCommas(sizeBytes) " bytes)`r`n"
            . "Modified:     " modTxt "`r`n"
            . "Created:      " creTxt "`r`n"
            . "Attributes:   " (attr != "" ? attr : "Normal") "`r`n"
            . extraCard
            . "Full Path:    " cleanPath "`r`n`r`n"
            . "(No inline thumbnail or text preview available for this binary format. Press Enter to open.)"

        return {
            mode: "TEXT",
            badge: badge,
            metaLine: baseMeta,
            text: card,
            imgW: 0,
            imgH: 0,
            canCopyText: false
        }
    }

    static _AnalyzeDirectory(dirPath) {
        folders := []
        files := []
        totalFileBytes := 0
        cap := 150

        Loop Files, RTrim(dirPath, "\") "\*", "DF" {
            if InStr(A_LoopFileAttrib, "H") || InStr(A_LoopFileAttrib, "S")
                continue
            if InStr(A_LoopFileAttrib, "D") {
                if (folders.Length < cap)
                    folders.Push(A_LoopFileName)
            } else {
                totalFileBytes += A_LoopFileSize
                if (files.Length < cap)
                    files.Push({name: A_LoopFileName, sizeText: this.FormatFileSize(A_LoopFileSize)})
            }
        }

        out := "Folder: " dirPath "`r`n"
        out .= "Items:  " folders.Length " subfolder" (folders.Length == 1 ? "" : "s") ", " files.Length " file" (files.Length == 1 ? "" : "s") " (" this.FormatFileSize(totalFileBytes) ")`r`n"
        out .= "------------------------------------------------------------------------------`r`n"

        for _, fd in folders
            out .= "  [DIR]   " fd "`r`n"
        for _, fl in files
            out .= "  [FILE]  " Format("{:-48}", fl.name) "  " fl.sizeText "`r`n"
        if (folders.Length == 0 && files.Length == 0)
            out .= "  (Empty folder)`r`n"

        return {
            mode: "TEXT",
            badge: "FOLDER",
            metaLine: "FOLDER  •  " folders.Length " dirs, " files.Length " files  •  " this.FormatFileSize(totalFileBytes) "  •  " dirPath,
            text: RTrim(out, "`r`n"),
            imgW: 0,
            imgH: 0,
            canCopyText: true
        }
    }

    static _AnalyzeZipText(zipPath, sizeTxt, modTxt) {
        out := "ZIP Archive (" sizeTxt ", modified " modTxt ")`r`n"
        out .= "------------------------------------------------------------------------------`r`n"
        count := 0
        cap := 200
        try {
            shellApp := ComObject("Shell.Application")
            ns := shellApp.NameSpace(zipPath)
            if IsObject(ns) {
                for item in ns.Items() {
                    count++
                    if (count <= cap) {
                        isDir := false
                        try isDir := item.IsFolder
                        sz := ""
                        if !isDir {
                            try {
                                if (item.Size > 0)
                                    sz := "  (" this.FormatFileSize(item.Size) ")"
                            }
                        }
                        out .= (isDir ? "  [DIR]   " : "  [FILE]  ") item.Name sz "`r`n"
                    }
                }
            }
        } catch as err {
            out .= "  (Could not inspect ZIP contents: " err.Message ")`r`n"
        }
        if (count == 0)
            out .= "  (Archive is empty or encrypted)`r`n"
        else if (count > cap)
            out .= "  ...and " (count - cap) " more entries`r`n"
        return RTrim(out, "`r`n")
    }

    static _ReadTextPreview(filePath, lowerExt, sizeBytes) {
        maxBytes := 65536
        try {
            ; Probe first 4 KB raw bytes for NUL bytes (0x00) to avoid binary files cleanly
            bf := FileOpen(filePath, "r")
            if !IsObject(bf)
                return {isText: false, text: "", truncated: false}
            probeLen := Min(4096, sizeBytes > 0 ? sizeBytes : 4096)
            if (probeLen > 0) {
                probeBuf := Buffer(probeLen, 0)
                bytesRead := bf.RawRead(probeBuf, probeLen)
                Loop bytesRead {
                    if (NumGet(probeBuf, A_Index - 1, "UChar") == 0) {
                        bf.Close()
                        return {isText: false, text: "", truncated: false}
                    }
                }
            }
            bf.Close()

            f := FileOpen(filePath, "r", "UTF-8-RAW")
            if !IsObject(f)
                return {isText: false, text: "", truncated: false}
            toRead := (sizeBytes > 0) ? Min(sizeBytes, maxBytes) : maxBytes
            raw := f.Read(toRead)
            f.Close()
        } catch {
            return {isText: false, text: "", truncated: false}
        }

        if (StrLen(raw) > 0 && Ord(SubStr(raw, 1, 1)) == 0xFEFF)
            raw := SubStr(raw, 2)

        truncated := (sizeBytes > maxBytes)
        if (lowerExt == "csv" || lowerExt == "tsv") {
            disp := this.FormatDelimitedPreview(raw, lowerExt == "tsv")
        } else {
            disp := StrReplace(raw, "`r`n", "`n")
            disp := StrReplace(disp, "`r", "`n")
            disp := StrReplace(disp, "`n", "`r`n")
        }

        if truncated
            disp .= "`r`n`r`n--- Preview truncated at 64 KB (total size: " this.FormatFileSize(sizeBytes) ") ---"

        return {isText: true, text: disp, truncated: truncated}
    }

    static FormatDelimitedPreview(raw, isTsv := false, maxRows := 120) {
        norm := StrReplace(raw, "`r`n", "`n")
        norm := StrReplace(norm, "`r", "`n")
        lines := StrSplit(norm, "`n")

        parsedRows := []
        colWidths := []
        Loop Min(lines.Length, maxRows) {
            rawLine := lines[A_Index]
            if (A_Index == lines.Length && Trim(rawLine) == "")
                continue
            cells := isTsv ? StrSplit(rawLine, "`t") : this._ParseCsvLine(rawLine)
            parsedRows.Push(cells)
            for cIdx, val in cells {
                w := Min(36, StrLen(val))
                while (colWidths.Length < cIdx)
                    colWidths.Push(0)
                if (w > colWidths[cIdx])
                    colWidths[cIdx] := w
            }
        }

        out := ""
        for rIdx, cells in parsedRows {
            rowStr := ""
            for cIdx, val in cells {
                cleanVal := (StrLen(val) > 36) ? (SubStr(val, 1, 33) "...") : val
                w := colWidths[cIdx]
                pad := ""
                if (StrLen(cleanVal) < w)
                    Loop (w - StrLen(cleanVal))
                        pad .= " "
                rowStr .= (cIdx > 1 ? " | " : "") cleanVal pad
            }
            out .= rowStr "`r`n"
            if (rIdx == 1 && parsedRows.Length > 1) {
                sep := ""
                for cIdx, w in colWidths {
                    sep .= (cIdx > 1 ? "-+-" : "")
                    Loop Max(1, w)
                        sep .= "-"
                }
                out .= sep "`r`n"
            }
        }
        return RTrim(out, "`r`n")
    }

    static _ParseCsvLine(line) {
        cells := []
        cur := ""
        inQuotes := false
        len := StrLen(line)
        i := 1
        while (i <= len) {
            ch := SubStr(line, i, 1)
            if (ch == '"') {
                if (inQuotes && i < len && SubStr(line, i + 1, 1) == '"') {
                    cur .= '"'
                    i += 2
                    continue
                }
                inQuotes := !inQuotes
            } else if (ch == "," && !inQuotes) {
                cells.Push(cur)
                cur := ""
            } else {
                cur .= ch
            }
            i++
        }
        cells.Push(cur)
        return cells
    }

    static SniffPdfInfo(pdfPath) {
        version := ""
        pages := 0
        try {
            f := FileOpen(pdfPath, "r", "CP0")
            if !IsObject(f)
                return {version: "", pages: 0}
            sample := f.Read(262144)
            f.Close()
            if RegExMatch(sample, "^%PDF-(\d+\.\d+)", &vm)
                version := vm[1]
            StrReplace(sample, "/Type /Page", "", , &c1)
            StrReplace(sample, "/Type/Page", "", , &c2)
            StrReplace(sample, "/Type /Pages", "", , &p1)
            StrReplace(sample, "/Type/Pages", "", , &p2)
            pages := Max(0, (c1 + c2) - (p1 + p2))
        }
        return {version: version, pages: pages}
    }

    static RenderPdfPage(pdfPath, pageIdx := 0, &pageCount := 0, &errReason := "") {
        pageCount := 0
        errReason := ""
        if !FileExist(pdfPath) {
            errReason := "File not found"
            return ""
        }

        modRaw := ""
        try modRaw := FileGetTime(pdfPath, "M")
        cacheKey := StrLower(pdfPath) "|" modRaw "|" pageIdx
        if this._PdfCache.Has(cacheKey) {
            cached := this._PdfCache[cacheKey]
            if FileExist(cached.pngPath) {
                pageCount := cached.pageCount
                return cached.pngPath
            }
            this._PdfCache.Delete(cacheKey)
        }

        stamp := A_TickCount "_" pageIdx
        outPng := A_Temp "\ahk_qp_pdf_" stamp ".png"
        metaFile := A_Temp "\ahk_qp_pdf_" stamp ".meta"
        try FileDelete(outPng)
        try FileDelete(metaFile)

        safePdf  := StrReplace(pdfPath, "'", "''")
        safePng  := StrReplace(outPng, "'", "''")
        safeMeta := StrReplace(metaFile, "'", "''")

        ; Render at high DPI via Windows.Data.Pdf and smart-trim empty white margins for readability
        psScript := "Add-Type -AssemblyName System.Drawing`n"
            . "Add-Type -AssemblyName System.Runtime.WindowsRuntime`n"
            . "$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType=WindowsRuntime]`n"
            . "$null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType=WindowsRuntime]`n"
            . "$null = [Windows.Data.Pdf.PdfPageRenderOptions, Windows.Data.Pdf, ContentType=WindowsRuntime]`n"
            . "$null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType=WindowsRuntime]`n"
            . "$asOp = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation``1' })[0]`n"
            . "$asAct = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' })[0]`n"
            . "function AwaitOp($op, $type) { $t = $asOp.MakeGenericMethod($type).Invoke($null, @($op)); $t.Wait(-1) | Out-Null; $t.Result }`n"
            . "function AwaitAct($act) { $t = $asAct.Invoke($null, @($act)); $t.Wait(-1) | Out-Null }`n"
            . "try {`n"
            . "  $file = AwaitOp ([Windows.Storage.StorageFile]::GetFileFromPathAsync('" safePdf "')) ([Windows.Storage.StorageFile])`n"
            . "  $doc = AwaitOp ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($file)) ([Windows.Data.Pdf.PdfDocument])`n"
            . "  $cnt = [int]$doc.PageCount`n"
            . "  if ($cnt -le 0) { throw 'PDF contains 0 pages' }`n"
            . "  $idx = [Math]::Max(0, [Math]::Min($cnt - 1, " Integer(pageIdx) "))`n"
            . "  $page = $doc.GetPage([uint32]$idx)`n"
            . "  $opt = New-Object Windows.Data.Pdf.PdfPageRenderOptions`n"
            . "  if ($page.Size.Height -ge $page.Size.Width) { $opt.DestinationHeight = [uint32]1600 } else { $opt.DestinationWidth = [uint32]1800 }`n"
            . "  $stream = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream`n"
            . "  AwaitAct ($page.RenderToStreamAsync($stream, $opt))`n"
            . "  $stream.Seek(0) | Out-Null`n"
            . "  $netStream = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($stream)`n"
            . "  $ms = New-Object System.IO.MemoryStream`n"
            . "  $netStream.CopyTo($ms); $ms.Position = 0`n"
            . "  $bmp = New-Object System.Drawing.Bitmap($ms)`n"
            . "  $tw = 100; $th = [Math]::Max(1, [int][Math]::Round(100.0 * $bmp.Height / [Math]::Max(1, $bmp.Width)))`n"
            . "  $thumb = New-Object System.Drawing.Bitmap($bmp, $tw, $th)`n"
            . "  $minX = $tw; $minY = $th; $maxX = -1; $maxY = -1`n"
            . "  for ($y = 0; $y -lt $th; $y++) { for ($x = 0; $x -lt $tw; $x++) {`n"
            . "    $c = $thumb.GetPixel($x, $y)`n"
            . "    if ($c.R -lt 246 -or $c.G -lt 246 -or $c.B -lt 246) {`n"
            . "      if ($x -lt $minX) { $minX = $x }; if ($x -gt $maxX) { $maxX = $x }`n"
            . "      if ($y -lt $minY) { $minY = $y }; if ($y -gt $maxY) { $maxY = $y }`n"
            . "    }`n"
            . "  } }`n"
            . "  $thumb.Dispose()`n"
            . "  $outBmp = $bmp`n"
            . "  if ($maxX -gt $minX -and $maxY -gt $minY) {`n"
            . "    $pad = 36`n"
            . "    $cx = [Math]::Max(0, [int][Math]::Floor(($minX / [double]$tw) * $bmp.Width) - $pad)`n"
            . "    $cy = [Math]::Max(0, [int][Math]::Floor(($minY / [double]$th) * $bmp.Height) - $pad)`n"
            . "    $cr = [Math]::Min($bmp.Width, [int][Math]::Ceiling((($maxX + 1) / [double]$tw) * $bmp.Width) + $pad)`n"
            . "    $cb = [Math]::Min($bmp.Height, [int][Math]::Ceiling((($maxY + 1) / [double]$th) * $bmp.Height) + $pad)`n"
            . "    $cw = $cr - $cx; $ch = $cb - $cy`n"
            . "    if ($cw -ge ($bmp.Width * 0.20) -and $ch -ge ($bmp.Height * 0.15) -and (($cw * $ch) -lt ($bmp.Width * $bmp.Height * 0.96))) {`n"
            . "      $rect = New-Object System.Drawing.Rectangle($cx, $cy, $cw, $ch)`n"
            . "      $outBmp = $bmp.Clone($rect, $bmp.PixelFormat)`n"
            . "      $bmp.Dispose()`n"
            . "    }`n"
            . "  }`n"
            . "  $outBmp.Save('" safePng "', [System.Drawing.Imaging.ImageFormat]::Png)`n"
            . "  $outBmp.Dispose(); $ms.Dispose(); $netStream.Dispose(); $stream.Dispose(); $page.Dispose()`n"
            . "  [System.IO.File]::WriteAllText('" safeMeta "', [string]$cnt, (New-Object System.Text.UTF8Encoding($false)))`n"
            . "} catch {`n"
            . "  $msg = $_.Exception.Message`n"
            . "  if ($_.Exception.InnerException) { $msg = $_.Exception.InnerException.Message }`n"
            . "  [System.IO.File]::WriteAllText('" safeMeta "', ('ERR:' + $msg), (New-Object System.Text.UTF8Encoding($false)))`n"
            . "}`n"

        b64 := this._EncodeUtf16Base64(psScript)
        try {
            RunWait('powershell.exe -NoProfile -WindowStyle Hidden -EncodedCommand ' b64, , "Hide")
        } catch as err {
            errReason := err.Message
            try FileDelete(outPng)
            try FileDelete(metaFile)
            return ""
        }

        metaTxt := ""
        if FileExist(metaFile) {
            try metaTxt := Trim(FileRead(metaFile, "UTF-8"), " `t`r`n")
            try FileDelete(metaFile)
        }

        if (SubStr(metaTxt, 1, 4) == "ERR:") {
            errReason := Trim(SubStr(metaTxt, 5))
            try FileDelete(outPng)
            return ""
        }

        if (metaTxt ~= "^\d+$" && FileExist(outPng)) {
            pageCount := Integer(metaTxt)
            this._PdfCache[cacheKey] := {pngPath: outPng, pageCount: pageCount}
            return outPng
        }

        try FileDelete(outPng)
        errReason := "PDF renderer produced no output"
        return ""
    }

    static _ClearPdfCache() {
        for _, entry in this._PdfCache {
            try FileDelete(entry.pngPath)
        }
        this._PdfCache := Map()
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

    ; --- 5. GDI+ BICUBIC STAGE RENDERER, SHELL THUMBNAILS & FORMATTING HELPERS ---

    static _RenderGdipBitmap(imgPath, srcHBmp, cropX, cropY, cropW, cropH, dstW, dstH) {
        if (dstW <= 0 || dstH <= 0 || cropW <= 0 || cropH <= 0)
            return 0
        hMod := DllCall("LoadLibrary", "str", "gdiplus.dll", "ptr")
        if !hMod
            return 0

        si := Buffer(24, 0)
        NumPut("UInt", 1, si, 0)
        token := 0
        if (DllCall("gdiplus\GdiplusStartup", "ptr*", &token, "ptr", si.Ptr, "ptr", 0) != 0)
            return 0

        pSrc := 0
        pOut := 0
        pGfx := 0
        hOutBmp := 0
        bgArgb := Integer("0xFF" Theme.BG_SURFACE)

        try {
            if (imgPath != "") {
                if (DllCall("gdiplus\GdipLoadImageFromFile", "wstr", imgPath, "ptr*", &pSrc) != 0 || !pSrc)
                    return 0
            } else if (srcHBmp) {
                if (DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "ptr", srcHBmp, "ptr", 0, "ptr*", &pSrc) != 0 || !pSrc)
                    return 0
            } else {
                return 0
            }

            if (DllCall("gdiplus\GdipCreateBitmapFromScan0", "int", dstW, "int", dstH, "int", 0, "int", 0x26200A, "ptr", 0, "ptr*", &pOut) != 0 || !pOut)
                return 0
            if (DllCall("gdiplus\GdipGetImageGraphicsContext", "ptr", pOut, "ptr*", &pGfx) != 0 || !pGfx)
                return 0

            DllCall("gdiplus\GdipGraphicsClear", "ptr", pGfx, "uint", bgArgb)
            DllCall("gdiplus\GdipSetInterpolationMode", "ptr", pGfx, "int", 7) ; HighQualityBicubic
            DllCall("gdiplus\GdipDrawImageRectRectI",
                "ptr", pGfx, "ptr", pSrc,
                "int", 0, "int", 0, "int", dstW, "int", dstH,
                "int", cropX, "int", cropY, "int", cropW, "int", cropH,
                "int", 2, "ptr", 0, "ptr", 0, "ptr", 0) ; UnitPixel = 2

            DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "ptr", pOut, "ptr*", &hOutBmp, "uint", bgArgb)
        } finally {
            if pGfx
                DllCall("gdiplus\GdipDeleteGraphics", "ptr", pGfx)
            if pOut
                DllCall("gdiplus\GdipDisposeImage", "ptr", pOut)
            if pSrc
                DllCall("gdiplus\GdipDisposeImage", "ptr", pSrc)
            DllCall("gdiplus\GdiplusShutdown", "ptr", token)
        }
        return hOutBmp
    }

    static GetImageDimensions(filePath, &w, &h) {
        w := 0, h := 0
        hMod := DllCall("LoadLibrary", "str", "gdiplus.dll", "ptr")
        if !hMod
            return false

        si := Buffer(24, 0)
        NumPut("UInt", 1, si, 0)
        token := 0
        if (DllCall("gdiplus\GdiplusStartup", "ptr*", &token, "ptr", si.Ptr, "ptr", 0) != 0)
            return false

        pImg := 0
        ok := false
        try {
            if (DllCall("gdiplus\GdipLoadImageFromFile", "wstr", filePath, "ptr*", &pImg) == 0 && pImg) {
                DllCall("gdiplus\GdipGetImageWidth",  "ptr", pImg, "uint*", &w)
                DllCall("gdiplus\GdipGetImageHeight", "ptr", pImg, "uint*", &h)
                DllCall("gdiplus\GdipDisposeImage", "ptr", pImg)
                ok := (w > 0 && h > 0)
            }
        } finally {
            DllCall("gdiplus\GdiplusShutdown", "ptr", token)
        }
        return ok
    }

    static GetShellThumbnail(filePath, maxW := 780, maxH := 440, thumbOnly := true) {
        iidBuf := Buffer(16, 0)
        if (DllCall("ole32\CLSIDFromString", "wstr", "{bcc18b79-ba16-442f-80c4-8a59c30c463b}", "ptr", iidBuf.Ptr) != 0)
            return 0

        pItem := 0
        hr := DllCall("shell32\SHCreateItemFromParsingName", "wstr", filePath, "ptr", 0, "ptr", iidBuf.Ptr, "ptr*", &pItem)
        if (hr != 0 || !pItem)
            return 0

        hBmp := 0
        flags := thumbOnly ? 0x09 : 0x01 ; SIIGBF_THUMBNAILONLY | SIIGBF_BIGGERSIZEOK
        size64 := (maxH << 32) | (maxW & 0xFFFFFFFF)
        try {
            ComCall(3, pItem, "int64", size64, "uint", flags, "ptr*", &hBmp) ; IShellItemImageFactory::GetImage
        } catch {
            hBmp := 0
        } finally {
            ObjRelease(pItem)
        }
        return hBmp
    }

    static _GetBitmapDimensions(hBmp, &w, &h) {
        w := 0, h := 0
        if !hBmp
            return false
        bm := Buffer(32, 0)
        if DllCall("GetObjectW", "ptr", hBmp, "int", 32, "ptr", bm.Ptr) {
            w := NumGet(bm, 4, "Int")
            h := NumGet(bm, 8, "Int")
            return (w > 0 && h > 0)
        }
        return false
    }

    static _CalcFittedBox(srcW, srcH, maxW, maxH, &outW, &outH) {
        if (srcW <= 0 || srcH <= 0) {
            outW := maxW
            outH := maxH
            return
        }
        scale := Min(1.0, maxW / srcW, maxH / srcH)
        outW := Max(1, Round(srcW * scale))
        outH := Max(1, Round(srcH * scale))
    }

    static _BuildSiblingList(filePath, &sibs, &idx) {
        sibs := []
        idx := 0
        SplitPath(filePath, , &parentDir)
        if (parentDir == "" || !DirExist(parentDir)) {
            sibs := [filePath]
            idx := 1
            return
        }

        lowerTarget := StrLower(filePath)
        cap := 300
        Loop Files, RTrim(parentDir, "\") "\*", "DF" {
            if (sibs.Length >= cap)
                break
            if InStr(A_LoopFileAttrib, "H") || InStr(A_LoopFileAttrib, "S")
                continue
            sibs.Push(A_LoopFileFullPath)
            if (StrLower(A_LoopFileFullPath) == lowerTarget)
                idx := sibs.Length
        }
        if (sibs.Length == 0) {
            sibs := [filePath]
            idx := 1
        } else if (idx == 0) {
            sibs.InsertAt(1, filePath)
            idx := 1
        }
    }

    static _FindIndexInList(targetPath, arr) {
        lowerT := StrLower(targetPath)
        for i, p in arr {
            if (p is String && StrLower(p) == lowerT)
                return i
        }
        return 0
    }

    static FormatFileSize(bytes) {
        if (bytes < 1024)
            return bytes " B"
        if (bytes < 1048576)
            return Round(bytes / 1024, 1) " KB"
        if (bytes < 1073741824)
            return Format("{:.1f} MB", bytes / 1048576)
        return Format("{:.2f} GB", bytes / 1073741824)
    }

    static _FormatWithCommas(numVal) {
        return RegExReplace(String(numVal), "(\d)(?=(\d{3})+$)", "$1,")
    }
}

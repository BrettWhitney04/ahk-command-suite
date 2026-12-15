#Requires AutoHotkey v2.0

; ==============================================================================
; modules/WindowClipboard.ahk — Window Management, Privacy Mode & Clipboard Tools
;
; Sections:
;   1. Initialization, Hotkeys & Mouse QoL (Titlebar close, Taskbar/Side volume)
;   2. Window Utilities (Always-on-Top, Center, Opacity Scroll, Click-Through)
;   3. Screen-Share Privacy Mode & Clipboard/Case Formatters (Plain, Clean, Case)
;   4. Win32 Edit Control QoL (Ctrl+Backspace previous-word delete, no 0x7F box)
; ==============================================================================

class WindowClipboard {
    static GhostHwnd        := 0
    static TitlePrefixOnPin := false
    static TitlePrefix      := "! "
    static _PrivacyHidden   := [] ; Windows minimized by Screen-Share Privacy Mode

    static Init(titlePrefixOnPin := false) {
        this.TitlePrefixOnPin := titlePrefixOnPin

        ; Window management hotkeys (AHK modifiers: ^=Ctrl, !=Alt, +=Shift, #=Win)
        ; Comment out or edit any Hotkey(...) line below to customize or disable it.
        Hotkey("#Space",      (*) => this.ToggleAlwaysOnTop())
        Hotkey("!t",          (*) => this.ToggleAlwaysOnTop())
        Hotkey("#c",          (*) => this.CenterActiveWindow())
        Hotkey("#!WheelUp",   (*) => this.AdjustHoverOpacity(20))
        Hotkey("#!WheelDown", (*) => this.AdjustHoverOpacity(-20))
        Hotkey("^!o",         (*) => this.ToggleClickThrough())
        Hotkey("#!h",         (*) => this.TogglePrivacyMode())

        ; Clipboard & text formatting hotkeys
        Hotkey("^+v",         (*) => this.PastePlainText())
        Hotkey("#!v",         (*) => this.PasteCleanSingleLine())
        Hotkey("#!u",         (*) => this.CycleSelectedCase())

        ; Mouse QoL: Middle-click titlebar closes window
        Hotkey("~MButton",    (*) => this.CloseWindowOnTitlebarClick())

        ; Mouse Side-Back + Scroll = Volume
        Hotkey("XButton1 & WheelUp",   (*) => Send("{Volume_Up 2}"))
        Hotkey("XButton1 & WheelDown", (*) => Send("{Volume_Down 2}"))
        Hotkey("XButton1",             (*) => Send("{XButton1}"))

        ; Taskbar scroll volume / middle-click mute (scoped cleanly with HotIf)
        HotIf((*) => this.MouseIsOver("ahk_class Shell_TrayWnd"))
        Hotkey("WheelUp",   (*) => Send("{Volume_Up 2}"))
        Hotkey("WheelDown", (*) => Send("{Volume_Down 2}"))
        Hotkey("MButton",   (*) => Send("{Volume_Mute}"))
        HotIf()

        ; Fix Ctrl+Backspace inserting a box (0x7F) in standard Win32 Edit controls
        ; (covers all AHK GUI text boxes + legacy Windows dialogs/Explorer rename)
        HotIf((*) => this.IsWin32EditFocused())
        Hotkey("^BackSpace", (*) => this.DeletePreviousWordInEdit())
        HotIf()

        this._RegisterCommands()
    }

    static _RegisterCommands() {
        CommandPalette.RegisterCommand("Toggle Always-on-Top",       (*) => this.ToggleAlwaysOnTop(),  "Windows & Layout / Window Controls",         "Win+Space / Alt+T", "Pin or unpin the active window above others")
        CommandPalette.RegisterCommand("Center Active Window",       (*) => this.CenterActiveWindow(), "Windows & Layout / Window Controls",         "Win+C",             "Resize & center active window on current monitor")
        CommandPalette.RegisterCommand("Toggle Click-Through Overlay", (*) => this.ToggleClickThrough(),   "Windows & Layout / Window Controls",         "Ctrl+Alt+O",        "Make active window ghosted & click-through, or restore it")
        CommandPalette.RegisterCommand("Screen-Share Privacy Mode",    (*) => this.TogglePrivacyMode(),    "Windows & Layout / Window Controls",         "Win+Alt+H",         "Minimize all windows except active one (toggle again to restore)")
        CommandPalette.RegisterCommand("Paste as Plain Text",          (*) => this.PastePlainText(),       "Clipboard, Files & Text / Clipboard & OCR",  "Ctrl+Shift+V",      "Strip rich formatting and paste plain text")
        CommandPalette.RegisterCommand("Clean Single-Line Paste",      (*) => this.PasteCleanSingleLine(), "Clipboard, Files & Text / Clipboard & OCR",  "Win+Alt+V",         "Strip line breaks, tabs & extra spaces and paste as one clean line")
        CommandPalette.RegisterCommand("Cycle Selected Text Case",     (*) => this.CycleSelectedCase(),    "Clipboard, Files & Text / Text & Utilities", "Win+Alt+U",         "Cycle selection between lower, UPPER, and Title Case")
    }

    static ToggleAlwaysOnTop(*) {
        try hwnd := WinGetID("A")
        catch
            return

        isTop := (WinGetExStyle(hwnd) & 0x8) != 0 ; WS_EX_TOPMOST
        if isTop {
            WinSetAlwaysOnTop(0, hwnd)
            if this.TitlePrefixOnPin {
                try {
                    curTitle := WinGetTitle(hwnd)
                    if (SubStr(curTitle, 1, StrLen(this.TitlePrefix)) == this.TitlePrefix)
                        WinSetTitle(SubStr(curTitle, StrLen(this.TitlePrefix) + 1), hwnd)
                }
            }
            Theme.ShowToast("Unpinned")
        } else {
            WinSetAlwaysOnTop(1, hwnd)
            if this.TitlePrefixOnPin {
                try {
                    curTitle := WinGetTitle(hwnd)
                    if (SubStr(curTitle, 1, StrLen(this.TitlePrefix)) != this.TitlePrefix)
                        WinSetTitle(this.TitlePrefix curTitle, hwnd)
                }
            }
            Theme.ShowToast("Pinned: Always on Top", 1300, Theme.SUCCESS)
        }
    }

    static CenterActiveWindow(*) {
        try hwnd := WinGetID("A")
        catch
            return
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        w := Min(1400, (mR - mL) - 80)
        h := Min(900,  (mB - mT) - 80)
        WinRestore("ahk_id " hwnd)
        WinMove(mL + ((mR - mL - w) // 2), mT + ((mB - mT - h) // 2), w, h, "ahk_id " hwnd)
    }

    static AdjustHoverOpacity(delta) {
        CoordMode("Mouse", "Screen")
        MouseGetPos(, , &hwnd)
        if !hwnd
            return
        try {
            if (WinGetClass(hwnd) ~= "WorkerW|Progman|Shell_TrayWnd")
                return
            cur := WinGetTransparent(hwnd)
            if (cur == "")
                cur := 255
            next := Max(45, Min(255, cur + delta)) ; Floor at 45 so window stays visible
            WinSetTransparent(next == 255 ? "Off" : next, hwnd)
            Theme.ShowToast("Opacity: " Round((next / 255) * 100) "%")
        } catch {
            Theme.ShowToast("Cannot adjust opacity on this window", 1300, Theme.WARNING)
        }
    }

    static ToggleClickThrough(*) {
        ; If a window is already ghosted, restore it immediately
        if (this.GhostHwnd && WinExist("ahk_id " this.GhostHwnd)) {
            try {
                WinSetExStyle("-0x20", "ahk_id " this.GhostHwnd) ; Remove WS_EX_TRANSPARENT
                WinSetAlwaysOnTop(0, "ahk_id " this.GhostHwnd)
                WinSetTransparent("Off", "ahk_id " this.GhostHwnd)
                Theme.ShowToast("Overlay Restored", 1400, Theme.SUCCESS)
            }
            this.GhostHwnd := 0
            return
        }

        try hwnd := WinGetID("A")
        catch
            return
        if !hwnd || (WinGetClass(hwnd) ~= "WorkerW|Progman|Shell_TrayWnd")
            return

        try {
            WinSetAlwaysOnTop(1, hwnd)
            WinSetExStyle("+0x20", hwnd) ; Add WS_EX_TRANSPARENT (click-through)
            cur := WinGetTransparent(hwnd)
            if (cur == "" || cur > 210)
                WinSetTransparent(180, hwnd) ; ~70% opacity
            this.GhostHwnd := hwnd
            Theme.ShowToast("Click-Through Overlay ON (Ctrl+Alt+O to restore)", 2000, Theme.ACCENT)
        } catch {
            Theme.ShowToast("Cannot ghost this window", 1400, Theme.WARNING)
        }
    }

    static PastePlainText(*) {
        if !A_Clipboard
            return
        saved := ClipboardAll()
        A_Clipboard := A_Clipboard ; Strips formatting while preserving plain string
        SendInput("^v")
        Sleep(120)
        A_Clipboard := saved
    }

    static PasteCleanSingleLine(*) {
        if !A_Clipboard
            return
        saved := ClipboardAll()
        cleaned := Trim(RegExReplace(A_Clipboard, "[\r\n\t]+", " "))
        cleaned := RegExReplace(cleaned, " {2,}", " ")
        A_Clipboard := cleaned
        SendInput("^v")
        Sleep(120)
        A_Clipboard := saved
    }

    static TogglePrivacyMode(*) {
        ; If windows were hidden by Privacy Mode, restore all of them
        if (this._PrivacyHidden.Length > 0) {
            try activeBefore := WinGetID("A")
            catch
                activeBefore := 0
            restored := 0
            for _, hwnd in this._PrivacyHidden {
                if WinExist("ahk_id " hwnd) {
                    try {
                        WinRestore("ahk_id " hwnd)
                        restored++
                    }
                }
            }
            this._PrivacyHidden := []
            if (activeBefore && WinExist("ahk_id " activeBefore))
                try WinActivate("ahk_id " activeBefore)
            Theme.ShowToast("Privacy Mode OFF — restored " restored " window" (restored == 1 ? "" : "s"), 1600, Theme.SUCCESS)
            return
        }

        try keepHwnd := WinGetID("A")
        catch
            return

        hidden := []
        for _, hwnd in WinGetList() {
            if (hwnd == keepHwnd)
                continue
            try {
                if (WinGetMinMax(hwnd) == -1)
                    continue
                cls := WinGetClass(hwnd)
                if (cls ~= "WorkerW|Progman|Shell_TrayWnd|AutoHotkeyGUI")
                    continue
                exStyle := WinGetExStyle(hwnd)
                if (exStyle & 0x80) || (exStyle & 0x20) ; ToolWindow or click-through overlay
                    continue
                if (WinGetTitle(hwnd) == "")
                    continue
                cloaked := 0
                DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "int", 14, "int*", &cloaked, "int", 4)
                if cloaked
                    continue
                WinMinimize("ahk_id " hwnd)
                hidden.Push(hwnd)
            }
        }

        if (hidden.Length == 0) {
            Theme.ShowToast("No other windows to hide", 1300)
            return
        }

        this._PrivacyHidden := hidden
        try WinActivate("ahk_id " keepHwnd)
        Theme.ShowToast("Privacy Mode ON — hid " hidden.Length " window" (hidden.Length == 1 ? "" : "s") " (Win+Alt+H to restore)", 2000, Theme.ACCENT)
    }

    static CycleSelectedCase(*) {
        saved := ClipboardAll()
        A_Clipboard := ""
        SendInput("^c")
        if !ClipWait(0.5) {
            A_Clipboard := saved
            return
        }
        txt := A_Clipboard
        if (txt == StrLower(txt))
            A_Clipboard := StrUpper(txt)
        else if (txt == StrUpper(txt))
            A_Clipboard := StrTitle(txt)
        else
            A_Clipboard := StrLower(txt)

        SendInput("^v")
        Sleep(120)
        A_Clipboard := saved
    }

    static CloseWindowOnTitlebarClick() {
        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my, &hwnd)
        if !hwnd
            return
        try {
            if (WinGetClass(hwnd) ~= "WorkerW|Progman|Shell_TrayWnd")
                return
            WinGetPos(&wx, &wy, &ww, &wh, hwnd)
            if (my >= wy && my <= wy + 36)
                PostMessage(0x0010, 0, 0, , "ahk_id " hwnd) ; WM_CLOSE
        }
    }

    static MouseIsOver(winTitle) {
        MouseGetPos(, , &win)
        return WinExist(winTitle " ahk_id " win)
    }

    ; --- 4. WIN32 EDIT CONTROL QOL (CTRL+BACKSPACE WORD DELETE) ---

    static IsWin32EditFocused() {
        try {
            ctrlHwnd := ControlGetFocus("A")
            if !ctrlHwnd
                return false
            return (WinGetClass("ahk_id " ctrlHwnd) == "Edit")
        }
        return false
    }

    static DeletePreviousWordInEdit(*) {
        try ctrlHwnd := ControlGetFocus("A")
        catch
            return
        if !ctrlHwnd
            return

        ; Respect read-only Edit boxes and handle password fields safely
        try {
            style := ControlGetStyle(ctrlHwnd)
            if (style & 0x800) ; ES_READONLY — ignore without inserting 0x7F
                return
            if (style & 0x20) { ; ES_PASSWORD — text cannot be read safely
                SendInput("^+{Left}{BackSpace}")
                return
            }
        }

        try {
            selStartBuf := Buffer(4, 0)
            selEndBuf   := Buffer(4, 0)
            SendMessage(0x00B0, selStartBuf.Ptr, selEndBuf.Ptr, ctrlHwnd) ; EM_GETSEL
            selStart := NumGet(selStartBuf, 0, "UInt")
            selEnd   := NumGet(selEndBuf,   0, "UInt")

            ; If a range is already highlighted, delete the active selection
            if (selEnd > selStart) {
                SendMessage(0x0303, 0, 0, ctrlHwnd) ; WM_CLEAR (undoable, fires EN_CHANGE, no clipboard)
                return
            }
            if (selStart == 0)
                return

            ; ControlGetText uses WM_GETTEXT (preserves \r\n matching EM_GETSEL offsets)
            text := ControlGetText(ctrlHwnd)
            if (selStart > StrLen(text)) {
                SendInput("^+{Left}{BackSpace}")
                return
            }

            delStart := this.ComputeWordDeleteStart(text, selStart)
            if (delStart < selStart) {
                SendMessage(0x00B1, delStart, selStart, ctrlHwnd) ; EM_SETSEL
                SendMessage(0x0303, 0, 0, ctrlHwnd)               ; WM_CLEAR (undoable, fires EN_CHANGE)
            }
        } catch {
            ; Fallback if cross-process message fails (e.g. elevated target)
            SendInput("^+{Left}{BackSpace}")
        }
    }

    static ComputeWordDeleteStart(text, caret) {
        if (caret <= 0)
            return 0
        pos := caret

        ; 1. Immediately after a line break: delete only that line break
        ch := SubStr(text, pos, 1)
        if (ch == "`n") {
            pos -= 1
            if (pos >= 1 && SubStr(text, pos, 1) == "`r")
                pos -= 1
            return pos
        }
        if (ch == "`r")
            return pos - 1

        ; 2. Skip trailing horizontal whitespace (spaces / tabs) on the current line
        while (pos >= 1) {
            c := SubStr(text, pos, 1)
            if (c == " " || c == "`t")
                pos -= 1
            else
                break
        }
        if (pos <= 0)
            return 0
        c := SubStr(text, pos, 1)
        if (c == "`n" || c == "`r")
            return pos

        ; 3. Delete one contiguous run of either word characters or punctuation
        isWord := (c ~= "[\p{L}\p{N}_]")
        while (pos >= 1) {
            c := SubStr(text, pos, 1)
            if (c == " " || c == "`t" || c == "`r" || c == "`n")
                break
            if (isWord ? !(c ~= "[\p{L}\p{N}_]") : (c ~= "[\p{L}\p{N}_]"))
                break
            pos -= 1
        }
        return pos
    }
}

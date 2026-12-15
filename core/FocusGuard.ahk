#Requires AutoHotkey v2.0

; ==============================================================================
; core/FocusGuard.ahk — Focus / Fullscreen Guard (Auto-Pause in Games & RDP)
;
; Sections:
;   1. State, Configuration Loader & Commands (Win+Alt+G)
;   2. Fullscreen & Guarded-App Detection (Exempting VS Code / Terminal)
;   3. Hotstring & Toast Suppression Policy
; ==============================================================================

class FocusGuard {
    ; --- 1. STATE & CONFIGURATION ---
    static ManualFocusOn             := false
    static AutoPauseFullscreen       := true
    static SuppressHotstringsInFocus := true
    static SuppressToastsInFocus     := true
    static GuardApps                 := Map()
    static ExemptFullscreenApps      := Map()
    static OnFocusStateChange        := 0

    static Init(cfg := "") {
        this.ManualFocusOn             := false
        this.AutoPauseFullscreen       := true
        this.SuppressHotstringsInFocus := true
        this.SuppressToastsInFocus     := true

        this.GuardApps := Map(
            "mstsc.exe", 1,
            "vmconnect.exe", 1,
            "parsec.exe", 1,
            "moonlight.exe", 1,
            "anydesk.exe", 1,
            "teamviewer.exe", 1
        )
        this.ExemptFullscreenApps := Map(
            "code.exe", 1,
            "windowsterminal.exe", 1
        )

        if (cfg is Map) {
            if cfg.Has("autoPauseFullscreen")
                this.AutoPauseFullscreen := !!cfg["autoPauseFullscreen"]
            if cfg.Has("suppressHotstringsInFocus")
                this.SuppressHotstringsInFocus := !!cfg["suppressHotstringsInFocus"]
            if cfg.Has("suppressToastsInFocus")
                this.SuppressToastsInFocus := !!cfg["suppressToastsInFocus"]
            if (cfg.Has("guardApps") && cfg["guardApps"] is Array) {
                this.GuardApps := Map()
                for _, app in cfg["guardApps"] {
                    a := StrLower(Trim(String(app)))
                    if (a != "")
                        this.GuardApps[a] := 1
                }
            }
            if (cfg.Has("exemptFullscreenApps") && cfg["exemptFullscreenApps"] is Array) {
                this.ExemptFullscreenApps := Map()
                for _, app in cfg["exemptFullscreenApps"] {
                    a := StrLower(Trim(String(app)))
                    if (a != "")
                        this.ExemptFullscreenApps[a] := 1
                }
            }
        }

        Hotkey("#!g", (*) => this.ToggleManualFocus())

        CommandPalette.RegisterCommand(
            "Focus Mode (DND): Toggle Manual Guard",
            (*) => this.ToggleManualFocus(),
            "Suite & Settings / Suite Tools",
            "Win+Alt+G",
            "Pause hotstrings and non-critical toasts manually (or restore normal mode)"
        )
        CommandPalette.RegisterCommand(
            "Focus Guard: Toggle Auto Fullscreen / RDP Pause",
            (*) => this.ToggleAutoFullscreen(),
            "Suite & Settings / Suite Tools",
            "",
            "Automatically suppress hotstrings/toasts inside fullscreen apps or Remote Desktop"
        )
    }

    static ToggleManualFocus(*) {
        try UsageTracker.Record("CMD", "Focus Mode (DND): Toggle Manual Guard")
        this.ManualFocusOn := !this.ManualFocusOn
        if IsObject(this.OnFocusStateChange) {
            try this.OnFocusStateChange.Call(this.ManualFocusOn)
        }
        Theme.ShowToast(
            this.ManualFocusOn ? "Focus Mode ON — hotstrings & toasts paused" : "Focus Mode OFF — normal automation restored",
            1700,
            this.ManualFocusOn ? Theme.WARNING : Theme.SUCCESS,
            true
        )
    }

    static ToggleAutoFullscreen(*) {
        try UsageTracker.Record("CMD", "Focus Guard: Toggle Auto Fullscreen / RDP Pause")
        this.AutoPauseFullscreen := !this.AutoPauseFullscreen
        Theme.ShowToast(
            "Auto Fullscreen / RDP Guard: " (this.AutoPauseFullscreen ? "ON" : "OFF"),
            1500,
            this.AutoPauseFullscreen ? Theme.SUCCESS : Theme.WARNING,
            true
        )
    }

    ; --- 2. FULLSCREEN & GUARDED-APP DETECTION ---

    static IsGuardedApp(hwnd := 0) {
        if (this.GuardApps.Count == 0)
            return false
        if !hwnd {
            try hwnd := WinGetID("A")
            catch
                return false
        }
        try {
            proc := StrLower(WinGetProcessName("ahk_id " hwnd))
            return this.GuardApps.Has(proc)
        }
        return false
    }

    static IsFullscreenWindow(hwnd := 0) {
        if !hwnd {
            try hwnd := WinGetID("A")
            catch
                return false
        }
        try {
            cls := WinGetClass("ahk_id " hwnd)
            if (cls ~= "^(WorkerW|Progman|Shell_TrayWnd|AutoHotkeyGUI)$")
                return false
            if (WinGetMinMax("ahk_id " hwnd) == -1)
                return false
            proc := StrLower(WinGetProcessName("ahk_id " hwnd))
            if this.ExemptFullscreenApps.Has(proc)
                return false

            WinGetPos(&wx, &wy, &ww, &wh, "ahk_id " hwnd)
            if (ww <= 0 || wh <= 0)
                return false
            mon := Theme.GetMonitorAt(wx + (ww // 2), wy + (wh // 2))
            MonitorGet(mon, &mL, &mT, &mR, &mB)
            return (wx <= mL + 2 && wy <= mT + 2 && (wx + ww) >= mR - 2 && (wy + wh) >= mB - 2)
        }
        return false
    }

    ; --- 3. SUPPRESSION POLICY ---

    static ShouldSuppressHotstrings() {
        if (this.ManualFocusOn && this.SuppressHotstringsInFocus)
            return true
        if (this.AutoPauseFullscreen && (this.IsGuardedApp() || this.IsFullscreenWindow()))
            return true
        return false
    }

    static ShouldSuppressToasts() {
        if (this.ManualFocusOn && this.SuppressToastsInFocus)
            return true
        if (this.AutoPauseFullscreen && (this.IsGuardedApp() || this.IsFullscreenWindow()))
            return true
        return false
    }
}

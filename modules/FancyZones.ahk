#Requires AutoHotkey v2.0

; ==============================================================================
; modules/FancyZones.ahk — Customizable Multi-Monitor FancyZones Engine
;
; Sections:
;   1. Preset Configuration Loader & Hotkey / Palette Registration
;   2. Preset Switcher & Active Preset Persistence (settings.json)
;   3. Zone Snapping, Cycling, Center Spotlight Swap & 70% Smart Focus Expand
;   4. Shift+Drag Single-Zone & Ctrl+Shift+Drag Multi-Zone Overlay Engine
; ==============================================================================

class FancyZones {
    static SettingsPath   := ""
    static Presets        := Map()
    static PresetOrder    := []
    static ActivePresetId := ""
    static Zones          := []
    static NumpadMap      := Map()
    static BorderComp     := {x: -7, y: 0, w: 14, h: 7}
    static OverlayGap     := 6

    static ZoneGuis         := []
    static TargetHwnd       := 0
    static AnchorZoneIdx    := 0
    static CurrentZoneCycle := 1
    static _PreviewTimer    := 0
    static OnPresetChanged  := 0
    static _FocusSaved      := Map() ; hwnd -> {x, y, w, h} for Smart Focus Expand toggle

    static Init(fzConfig, settingsPath := "") {
        this.SettingsPath := settingsPath
        this.Presets := Map()
        this.PresetOrder := []

        if (fzConfig is Map) {
            if (fzConfig.Has("overlayGap"))
                this.OverlayGap := Integer(fzConfig["overlayGap"])
            if (fzConfig.Has("borderCompensation") && fzConfig["borderCompensation"] is Map) {
                bc := fzConfig["borderCompensation"]
                this.BorderComp := {
                    x: bc.Has("x") ? Integer(bc["x"]) : -7,
                    y: bc.Has("y") ? Integer(bc["y"]) : 0,
                    w: bc.Has("w") ? Integer(bc["w"]) : 14,
                    h: bc.Has("h") ? Integer(bc["h"]) : 7
                }
            }
            if (fzConfig.Has("presets") && fzConfig["presets"] is Map) {
                ; Preferred order first, then any custom user presets
                preferred := ["halves_2col", "quad_2x2", "priority_3col", "thirds_3col", "classic_5zone", "grid_6zone", "quad_4col", "wide_focus"]
                seen := Map()
                for _, pid in preferred {
                    if fzConfig["presets"].Has(pid) {
                        this._LoadPreset(pid, fzConfig["presets"][pid])
                        seen[pid] := true
                    }
                }
                for pid, pObj in fzConfig["presets"] {
                    if !seen.Has(pid)
                        this._LoadPreset(pid, pObj)
                }
            }
        }

        ; Fallback default 2-column split if config missing
        if (this.PresetOrder.Length == 0) {
            this.Presets["halves_2col"] := {
                id: "halves_2col",
                name: "2-Column Split (50 | 50)",
                numpadMap: Map("4", 1, "7", 1, "6", 2, "9", 2),
                zones: [
                    {x: 0.00, y: 0.00, w: 0.50, h: 1.00, label: "Left Half"},
                    {x: 0.50, y: 0.00, w: 0.50, h: 1.00, label: "Right Half"}
                ]
            }
            this.PresetOrder.Push("halves_2col")
        }

        activeId := (fzConfig is Map && fzConfig.Has("activePreset")) ? String(fzConfig["activePreset"]) : this.PresetOrder[1]
        if !this.Presets.Has(activeId)
            activeId := this.PresetOrder[1]

        this.SetPreset(activeId, false, false)
        this._BindHotkeys()
        this._RegisterCommands()
    }

    static _LoadPreset(pid, pObj) {
        if !(pObj is Map) || !pObj.Has("zones") || !(pObj["zones"] is Array)
            return
        zones := []
        for _, z in pObj["zones"] {
            if (z is Map) {
                zones.Push({
                    x: Float(z["x"]),
                    y: Float(z["y"]),
                    w: Float(z["w"]),
                    h: Float(z["h"]),
                    label: z.Has("label") ? String(z["label"]) : "Zone " (zones.Length + 1)
                })
            }
        }
        nmap := Map()
        if (pObj.Has("numpadMap") && pObj["numpadMap"] is Map) {
            for k, v in pObj["numpadMap"]
                nmap[String(k)] := Integer(v)
        }
        this.Presets[pid] := {
            id: pid,
            name: pObj.Has("name") ? String(pObj["name"]) : pid,
            numpadMap: nmap,
            zones: zones
        }
        this.PresetOrder.Push(pid)
    }

    static _BindHotkeys() {
        ; AHK modifiers: ^=Ctrl, !=Alt, +=Shift, #=Win. Edit or comment out any line to customize.
        ; Win+Alt+Numpad 1..9 mapped dynamically via active preset's numpadMap
        Loop 9 {
            digit := String(A_Index)
            Hotkey("#!Numpad" digit, this._MakeNumpadHandler(digit))
        }

        ; Win+Alt+Left / Right to cycle zones
        Hotkey("#!Right", (*) => this.CycleZone(1))
        Hotkey("#!Left",  (*) => this.CycleZone(-1))

        ; Win+Alt+Up = Smart Focus Expand (70% centered toggle)
        Hotkey("#!Up",    (*) => this.ToggleFocusExpand())

        ; Win+Alt+Enter / Win+Alt+S = Swap active side window with Center Spotlight
        Hotkey("#!Enter", (*) => this.SwapWithCenter())
        Hotkey("#!s",     (*) => this.SwapWithCenter())

        ; Win+Alt+P / Win+Alt+] / Win+Alt+[ to switch FancyZones presets
        Hotkey("#!p", (*) => this.CyclePreset(1))
        Hotkey("#!]", (*) => this.CyclePreset(1))
        Hotkey("#![", (*) => this.CyclePreset(-1))

        ; Shift+Drag (Single Zone) & Ctrl+Shift+Drag (Multi-Zone Span)
        Hotkey("~LButton", (*) => this.HandleWindowDrag())
    }

    static _MakeNumpadHandler(digit) {
        return (*) => this.SnapByNumpad(digit)
    }

    static _RegisterCommands() {
        CommandPalette.RegisterCommand("FancyZones: Next Preset", (*) => this.CyclePreset(1), "Windows & Layout / FancyZones", "Win+Alt+P", "Cycle to the next window zone layout preset")
        CommandPalette.RegisterCommand("FancyZones: Previous Preset", (*) => this.CyclePreset(-1), "Windows & Layout / FancyZones", "Win+Alt+[", "Cycle to the previous zone layout preset")
        CommandPalette.RegisterCommand("FancyZones: Preview Active Layout", (*) => this.PreviewZones(1100), "Windows & Layout / FancyZones", "", "Briefly flash the current FancyZones overlay")
        CommandPalette.RegisterCommand("FancyZones: Next Zone", (*) => this.CycleZone(1), "Windows & Layout / FancyZones", "Win+Alt+Right", "Move active window to next zone")
        CommandPalette.RegisterCommand("FancyZones: Previous Zone", (*) => this.CycleZone(-1), "Windows & Layout / FancyZones", "Win+Alt+Left", "Move active window to previous zone")
        CommandPalette.RegisterCommand("FancyZones: Swap with Center Spotlight", (*) => this.SwapWithCenter(), "Windows & Layout / FancyZones", "Win+Alt+Enter", "Swap active side window with the window in Center Main")
        CommandPalette.RegisterCommand("FancyZones: Smart Focus Expand (70%)", (*) => this.ToggleFocusExpand(), "Windows & Layout / FancyZones", "Win+Alt+Up", "Toggle 70% wide-center focus view and restore previous size")

        for _, pid in this.PresetOrder {
            preset := this.Presets[pid]
            CommandPalette.RegisterCommand(
                "Zone Preset: " preset.name,
                this._MakePresetSwitcher(pid),
                "Windows & Layout / FancyZones / Zone Presets",
                "",
                "Switch FancyZones layout to " preset.name " (" preset.zones.Length " zones)"
            )
        }
    }

    static _MakePresetSwitcher(pid) {
        return (*) => this.SetPreset(pid, true, true)
    }

    static SetPreset(presetId, persist := true, showVisual := true) {
        if !this.Presets.Has(presetId)
            return false

        preset := this.Presets[presetId]
        this.ActivePresetId := presetId
        this.Zones := preset.zones
        this.NumpadMap := preset.numpadMap
        this.CurrentZoneCycle := Min(3, this.Zones.Length)

        if persist
            this._PersistActivePreset(presetId)

        if showVisual {
            this.PreviewZones(850)
            Theme.ShowToast("Preset: " preset.name, 1600, Theme.ACCENT)
        }
        if IsObject(this.OnPresetChanged)
            this.OnPresetChanged.Call(presetId)
        return true
    }

    static CyclePreset(step := 1) {
        if (this.PresetOrder.Length <= 1)
            return
        curIdx := 1
        for idx, pid in this.PresetOrder {
            if (pid == this.ActivePresetId) {
                curIdx := idx
                break
            }
        }
        nextIdx := curIdx + step
        if (nextIdx > this.PresetOrder.Length)
            nextIdx := 1
        else if (nextIdx < 1)
            nextIdx := this.PresetOrder.Length

        this.SetPreset(this.PresetOrder[nextIdx], true, true)
    }

    static _PersistActivePreset(presetId) {
        if (this.SettingsPath == "" || !FileExist(this.SettingsPath))
            return
        try {
            raw := FileRead(this.SettingsPath, "UTF-8")
            updated := RegExReplace(raw, '("activePreset"\s*:\s*)"[^"]*"', '$1"' presetId '"', &count, 1)
            if (count == 1 && updated != raw) {
                f := FileOpen(this.SettingsPath, "w", "UTF-8-RAW")
                f.Write(updated)
                f.Close()
                try NotifyInternalFileWrite(this.SettingsPath)
            }
        }
    }

    static SnapByNumpad(digit) {
        if this.NumpadMap.Has(digit) {
            this.SnapToZone(this.NumpadMap[digit])
        } else {
            idx := Integer(digit)
            if (idx >= 1 && idx <= this.Zones.Length)
                this.SnapToZone(idx)
        }
    }

    static SnapToZone(zoneIdx, hwnd := "A", monitorIdx := 0) {
        if !WinExist(hwnd) || (zoneIdx < 1 || zoneIdx > this.Zones.Length)
            return

        this.CurrentZoneCycle := zoneIdx
        z := this.Zones[zoneIdx]
        this.SnapToRect(z.x, z.y, z.w, z.h, hwnd, monitorIdx)
    }

    static SnapToRect(rx, ry, rw, rh, hwnd := "A", monitorIdx := 0) {
        if !WinExist(hwnd)
            return

        WinGetPos(&wx, &wy, &ww, &wh, hwnd)
        curMon := Theme.GetMonitorAt(wx + ww // 2, wy + wh // 2)
        monCount := MonitorGetCount()
        if (monitorIdx >= 1 && monitorIdx <= monCount)
            targetMon := monitorIdx
        else if (monitorIdx > monCount)
            targetMon := MonitorGetPrimary()
        else
            targetMon := curMon

        MonitorGetWorkArea(targetMon, &mLeft, &mTop, &mRight, &mBottom)
        mW := mRight - mLeft
        mH := mBottom - mTop
        tx := Round(mLeft + rx * mW) + this.BorderComp.x
        ty := Round(mTop  + ry * mH) + this.BorderComp.y
        tw := Round(rw    * mW)      + this.BorderComp.w
        th := Round(rh    * mH)      + this.BorderComp.h

        WinRestore(hwnd)
        WinMove(tx, ty, tw, th, hwnd)
        ; Re-apply once after crossing monitors so Windows 11 Per-Monitor DPI scaling settles cleanly
        if (targetMon != curMon) {
            Sleep(40)
            WinMove(tx, ty, tw, th, hwnd)
        }
    }

    static CycleZone(step) {
        if (this.Zones.Length == 0)
            return
        this.CurrentZoneCycle += step
        if (this.CurrentZoneCycle > this.Zones.Length)
            this.CurrentZoneCycle := 1
        else if (this.CurrentZoneCycle < 1)
            this.CurrentZoneCycle := this.Zones.Length

        this.SnapToZone(this.CurrentZoneCycle)
        Theme.ShowToast("Zone: " this.Zones[this.CurrentZoneCycle].label)
    }

    static GetCenterZoneIndex() {
        if (this.Zones.Length == 0)
            return 0
        bestIdx := 1
        bestScore := -9999.0
        for idx, z in this.Zones {
            centerDist := Abs((z.x + z.w / 2) - 0.5)
            area := z.w * z.h
            score := area - (centerDist * 2.0)
            if (score > bestScore) {
                bestScore := score
                bestIdx := idx
            }
        }
        return bestIdx
    }

    static SwapWithCenter(*) {
        try activeHwnd := WinGetID("A")
        catch
            return
        if !activeHwnd || (WinGetClass(activeHwnd) ~= "WorkerW|Progman|Shell_TrayWnd")
            return

        centerIdx := this.GetCenterZoneIndex()
        if !centerIdx
            return

        WinGetPos(&ax, &ay, &aw, &ah, activeHwnd)
        mon := Theme.GetMonitorAt(ax + aw // 2, ay + ah // 2)
        MonitorGetWorkArea(mon, &mL, &mT, &mR, &mB)
        mW := mR - mL
        mH := mB - mT

        cz := this.Zones[centerIdx]
        cLeft := Round(mL + cz.x * mW)
        cTop  := Round(mT + cz.y * mH)
        cW    := Round(cz.w * mW)
        cH    := Round(cz.h * mH)

        ; Find topmost normal visible window currently centered in the Center zone
        centerHwnd := 0
        for _, hwnd in WinGetList() {
            if (hwnd == activeHwnd)
                continue
            try {
                if (WinGetMinMax(hwnd) == -1)
                    continue
                cls := WinGetClass(hwnd)
                if (cls ~= "WorkerW|Progman|Shell_TrayWnd|AutoHotkeyGUI")
                    continue
                exStyle := WinGetExStyle(hwnd)
                if (exStyle & 0x80) || (exStyle & 0x20) ; WS_EX_TOOLWINDOW or WS_EX_TRANSPARENT
                    continue
                if (WinGetTitle(hwnd) == "")
                    continue
                ; Skip DWM-cloaked UWP/virtual-desktop windows (DWMWA_CLOAKED = 14)
                cloaked := 0
                DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "int", 14, "int*", &cloaked, "int", 4)
                if cloaked
                    continue

                WinGetPos(&wx, &wy, &ww, &wh, hwnd)
                if (ww < 120 || wh < 80)
                    continue
                cx := wx + ww // 2
                cy := wy + wh // 2
                if (cx >= cLeft && cx <= cLeft + cW && cy >= cTop && cy <= cTop + cH) {
                    centerHwnd := hwnd
                    break
                }
            }
        }

        ; Move active window into Center Spotlight
        WinRestore("ahk_id " activeHwnd)
        WinMove(
            cLeft + this.BorderComp.x,
            cTop  + this.BorderComp.y,
            cW    + this.BorderComp.w,
            cH    + this.BorderComp.h,
            "ahk_id " activeHwnd
        )
        this.CurrentZoneCycle := centerIdx

        ; Move previous center window into active window's former position
        if (centerHwnd && WinExist("ahk_id " centerHwnd)) {
            ; Only push old center window if active window wasn't already sitting in the exact center rect
            alreadyCenter := (Abs(ax - (cLeft + this.BorderComp.x)) < 40 && Abs(aw - (cW + this.BorderComp.w)) < 40)
            if !alreadyCenter {
                try {
                    WinRestore("ahk_id " centerHwnd)
                    WinMove(ax, ay, aw, ah, "ahk_id " centerHwnd)
                }
                Theme.ShowToast("Swapped to Center Spotlight", 1200, Theme.ACCENT)
                return
            }
        }
        Theme.ShowToast("Snapped to " cz.label, 1100)
    }

    static ToggleFocusExpand(*) {
        try hwnd := WinGetID("A")
        catch
            return
        if !hwnd || (WinGetClass(hwnd) ~= "WorkerW|Progman|Shell_TrayWnd")
            return

        if this._FocusSaved.Has(hwnd) {
            prev := this._FocusSaved[hwnd]
            this._FocusSaved.Delete(hwnd)
            try {
                WinRestore("ahk_id " hwnd)
                WinMove(prev.x, prev.y, prev.w, prev.h, "ahk_id " hwnd)
                Theme.ShowToast("Restored Previous Zone", 1100)
                return
            }
        }

        WinGetPos(&wx, &wy, &ww, &wh, hwnd)
        mon := Theme.GetMonitorAt(wx + ww // 2, wy + wh // 2)
        MonitorGetWorkArea(mon, &mL, &mT, &mR, &mB)
        mW := mR - mL
        mH := mB - mT

        this._FocusSaved[hwnd] := {x: wx, y: wy, w: ww, h: wh}

        ; 70% wide, 96% tall centered Focus view on the active monitor
        fw := Round(mW * 0.70)
        fh := Round(mH * 0.96)
        fx := mL + ((mW - fw) // 2)
        fy := mT + ((mH - fh) // 2)

        WinRestore("ahk_id " hwnd)
        WinMove(
            fx + this.BorderComp.x,
            fy + this.BorderComp.y,
            fw + this.BorderComp.w,
            fh + this.BorderComp.h,
            "ahk_id " hwnd
        )
        Theme.ShowToast("Focus Expand (70% Center)", 1200, Theme.ACCENT)
    }

    static HandleWindowDrag() {
        CoordMode("Mouse", "Screen")
        MouseGetPos(&startX, &startY, &hwnd)
        if !hwnd
            return
        try {
            if (WinGetClass(hwnd) ~= "WorkerW|Progman|Shell_TrayWnd")
                return
        } catch {
            return
        }

        while GetKeyState("LButton", "P") {
            MouseGetPos(&curX, &curY)
            if (Abs(curX - startX) > 10 || Abs(curY - startY) > 10) {
                if GetKeyState("Shift", "P") {
                    this.TargetHwnd := hwnd
                    this.AnchorZoneIdx := 0
                    this.ShowZones()
                    this._TrackDrag()
                    break
                }
            }
            Sleep(15)
        }
    }

    static _TrackDrag() {
        while GetKeyState("LButton", "P") {
            if !GetKeyState("Shift", "P") {
                this.HideZones()
                this.AnchorZoneIdx := 0
                return
            }

            hoveredIdx := this._GetHoveredZoneIndex()

            if GetKeyState("Ctrl", "P") {
                if (!this.AnchorZoneIdx && hoveredIdx)
                    this.AnchorZoneIdx := hoveredIdx
            } else {
                this.AnchorZoneIdx := 0
            }

            this._UpdateZoneHighlights(this.AnchorZoneIdx, hoveredIdx)
            Sleep(20)
        }

        hoveredIdx := this._GetHoveredZoneIndex()
        spanRect := this._GetSpanRect(this.AnchorZoneIdx, hoveredIdx)
        this.HideZones()
        this.AnchorZoneIdx := 0

        if (spanRect && this.TargetHwnd && WinExist("ahk_id " this.TargetHwnd)) {
            try {
                WinRestore("ahk_id " this.TargetHwnd)
                WinMove(
                    spanRect.x + this.BorderComp.x,
                    spanRect.y + this.BorderComp.y,
                    spanRect.w + this.BorderComp.w,
                    spanRect.h + this.BorderComp.h,
                    "ahk_id " this.TargetHwnd
                )
            }
        }
    }

    static _GetSpanRect(startIdx, endIdx) {
        if !endIdx || endIdx > this.ZoneGuis.Length
            return ""
        if (!startIdx || startIdx == endIdx || startIdx > this.ZoneGuis.Length) {
            item := this.ZoneGuis[endIdx]
            return {x: item.rawX, y: item.rawY, w: item.rawW, h: item.rawH}
        }

        z1 := this.ZoneGuis[startIdx]
        z2 := this.ZoneGuis[endIdx]

        minX := Min(z1.rawX, z2.rawX)
        minY := Min(z1.rawY, z2.rawY)
        maxR := Max(z1.rawX + z1.rawW, z2.rawX + z2.rawW)
        maxB := Max(z1.rawY + z1.rawH, z2.rawY + z2.rawH)

        return {x: minX, y: minY, w: maxR - minX, h: maxB - minY}
    }

    static _UpdateZoneHighlights(startIdx, endIdx) {
        span := this._GetSpanRect(startIdx, endIdx)
        for idx, item in this.ZoneGuis {
            active := false
            if (span) {
                cx := item.rawX + item.rawW // 2
                cy := item.rawY + item.rawH // 2
                active := (cx >= span.x && cx <= span.x + span.w && cy >= span.y && cy <= span.y + span.h)
            }
            item.gui.BackColor := active ? Theme.ACCENT : Theme.BG_SURFACE
            WinSetTransparent(active ? 185 : 125, item.gui.Hwnd)
        }
    }

    static PreviewZones(duration := 850) {
        if (this._PreviewTimer) {
            SetTimer(this._PreviewTimer, 0)
            this._PreviewTimer := 0
        }
        this.ShowZones()
        fn := () => (this._PreviewTimer := 0, this.HideZones())
        this._PreviewTimer := fn
        SetTimer(fn, -duration)
    }

    static ShowZones() {
        this.HideZones()
        Theme.GetMouseMonitorWorkArea(&mLeft, &mTop, &mRight, &mBottom)
        mW := mRight - mLeft
        mH := mBottom - mTop
        gap := this.OverlayGap

        for idx, z in this.Zones {
            rawX := Round(mLeft + z.x * mW)
            rawY := Round(mTop  + z.y * mH)
            rawW := Round(z.w   * mW)
            rawH := Round(z.h   * mH)

            x := rawX + gap
            y := rawY + gap
            w := rawW - (gap * 2)
            h := rawH - (gap * 2)

            g := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20")
            g.BackColor := Theme.BG_SURFACE
            g.SetFont("s16 Bold c" Theme.TEXT, "Segoe UI")
            g.Add("Text", "x0 y0 w" w " h" h " Center +0x200", idx "  •  " z.label)
            WinSetTransparent(130, g.Hwnd)
            g.Show("x" x " y" y " w" w " h" h " NoActivate")
            this.ZoneGuis.Push({
                gui: g,
                x: x, y: y, w: w, h: h,
                rawX: rawX, rawY: rawY, rawW: rawW, rawH: rawH
            })
        }
    }

    static _GetHoveredZoneIndex() {
        CoordMode("Mouse", "Screen")
        MouseGetPos(&mx, &my)
        for idx, item in this.ZoneGuis {
            if (mx >= item.rawX && mx <= item.rawX + item.rawW && my >= item.rawY && my <= item.rawY + item.rawH)
                return idx
        }
        return 0
    }

    static HideZones() {
        for item in this.ZoneGuis {
            try item.gui.Destroy()
        }
        this.ZoneGuis := []
    }
}

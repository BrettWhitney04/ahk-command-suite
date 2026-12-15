#Requires AutoHotkey v2.0

; ==============================================================================
; modules/PowerActions.ahk — Quick Power, Lock, Monitors-Off & Recycle Bin
;
; Sections:
;   1. Initialization & Command Palette Registration
;   2. Display / Lock / Sleep / Restart & Confirmed Recycle Bin Actions
; ==============================================================================

class PowerActions {
    ; --- 1. INITIALIZATION ---

    static Init() {
        CommandPalette.RegisterCommand(
            "Power: Turn Off Monitors Only (Keep PC Awake)",
            (*) => this.TurnOffMonitors(),
            "Suite & Settings / Power & System",
            "",
            "Put monitors to sleep immediately without sleeping or locking background tasks"
        )
        CommandPalette.RegisterCommand(
            "Power: Lock Screen",
            (*) => this.LockScreen(),
            "Suite & Settings / Power & System",
            "",
            "Lock Windows workstation immediately (LockWorkStation)"
        )
        CommandPalette.RegisterCommand(
            "Power: Empty Recycle Bin...",
            (*) => this.EmptyRecycleBin(),
            "Suite & Settings / Power & System",
            "",
            "Preview item count & size and permanently empty Windows Recycle Bin"
        )
        CommandPalette.RegisterCommand(
            "Power: Sleep PC...",
            (*) => this.SleepPc(),
            "Suite & Settings / Power & System",
            "",
            "Confirm and put the computer to sleep"
        )
        CommandPalette.RegisterCommand(
            "Power: Restart PC...",
            (*) => this.RestartPc(),
            "Suite & Settings / Power & System",
            "",
            "Confirm and restart Windows"
        )
    }

    ; --- 2. POWER & SYSTEM ACTIONS ---

    static TurnOffMonitors(*) {
        try UsageTracker.Record("CMD", "Power: Turn Off Monitors Only (Keep PC Awake)")
        ; Small delay lets the releasing Enter/hotkey keystroke finish before blanking displays
        Sleep(350)
        PostMessage(0x0112, 0xF170, 2, , "ahk_id 0xFFFF") ; WM_SYSCOMMAND -> SC_MONITORPOWER (2 = Off)
    }

    static LockScreen(*) {
        try UsageTracker.Record("CMD", "Power: Lock Screen")
        DllCall("user32\LockWorkStation")
    }

    static QueryRecycleBin() {
        ; SHQUERYRBINFO on 64-bit Windows: cbSize (4 bytes) + 4 pad + i64Size (8) + i64NumItems (8) = 24 bytes
        buf := Buffer(24, 0)
        NumPut("UInt", 24, buf, 0)
        bytes := 0
        items := 0
        try {
            hr := DllCall("shell32\SHQueryRecycleBinW", "ptr", 0, "ptr", buf.Ptr, "int")
            if (hr == 0) {
                bytes := NumGet(buf, 8, "Int64")
                items := NumGet(buf, 16, "Int64")
            }
        }
        return {items: items, bytes: bytes, sizeText: this._FormatBytes(bytes)}
    }

    static EmptyRecycleBin(*) {
        try UsageTracker.Record("CMD", "Power: Empty Recycle Bin...")
        info := this.QueryRecycleBin()
        if (info.items == 0 && info.bytes == 0) {
            Theme.ShowToast("Recycle Bin is already empty", 1400, Theme.ACCENT)
            return
        }
        res := MsgBox(
            "Permanently empty the Recycle Bin?`n`nItems: " info.items "`nSize: " info.sizeText,
            "Empty Recycle Bin",
            "YesNo Icon! 4096"
        )
        if (res != "Yes")
            return
        try {
            FileRecycleEmpty()
            Theme.ShowToast("Recycle Bin emptied (" info.sizeText " freed)", 1700, Theme.SUCCESS)
        } catch as err {
            Theme.ShowToast("Could not empty Recycle Bin: " err.Message, 2000, Theme.DANGER)
        }
    }

    static SleepPc(*) {
        try UsageTracker.Record("CMD", "Power: Sleep PC...")
        res := MsgBox("Put this PC to sleep now?", "Sleep PC", "YesNo Icon? 4096")
        if (res != "Yes")
            return
        DllCall("PowrProf\SetSuspendState", "int", 0, "int", 0, "int", 0)
    }

    static RestartPc(*) {
        try UsageTracker.Record("CMD", "Power: Restart PC...")
        res := MsgBox("Restart this PC now?`n`nUnsaved work in open apps may be lost.", "Restart PC", "YesNo Icon! 4096")
        if (res != "Yes")
            return
        Shutdown(2)
    }

    static _FormatBytes(bytes) {
        if (bytes >= 1073741824)
            return Round(bytes / 1073741824, 2) " GB"
        if (bytes >= 1048576)
            return Round(bytes / 1048576, 1) " MB"
        if (bytes >= 1024)
            return Round(bytes / 1024, 0) " KB"
        return bytes " B"
    }
}

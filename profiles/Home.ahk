#Requires AutoHotkey v2.0

; ==============================================================================
; profiles/Home.ahk — Home Desktop Profile (No Game Mode)
;
; Sections:
;   1. Profile Config, Hotkeys & Command Palette Registration
;   2. Photo Shoot Folder Builder (RAW / Selects / Exports / Drone)
;   3. System Launchers (Terminal, Snipping Tool) & Network Utilities (DNS, IP)
;   4. Highlighted Selection Google Search / Direct URL Opener (Ctrl+Alt+G)
; ==============================================================================

class HomeProfile {
    static ShootsDir := ""
    static BrowserAutoClose := true

    static Init(profileCfg) {
        defaultShoots := EnvGet("USERPROFILE") "\Pictures\Shoots"
        if (profileCfg is Map && profileCfg.Has("shootsDir") && profileCfg["shootsDir"] != "")
            this.ShootsDir := Theme.ExpandEnvVars(String(profileCfg["shootsDir"]))
        else
            this.ShootsDir := defaultShoots

        if (profileCfg is Map && profileCfg.Has("browserAutoCloseBrackets"))
            this.BrowserAutoClose := !!profileCfg["browserAutoCloseBrackets"]

        this._BindHotkeys()
        this._RegisterCommands()
    }

    static _BindHotkeys() {
        ; AHK modifiers: ^=Ctrl, !=Alt, +=Shift, #=Win (edit/comment out any hotkey below)
        ; Google search or open highlighted URL
        Hotkey("^!g", (*) => this.SearchOrOpenSelection())

        ; Keep Ctrl+Alt+T alias on Home for Click-Through Overlay muscle memory
        Hotkey("^!t", (*) => WindowClipboard.ToggleClickThrough())

        ; Browser auto-close brackets & quotes (scoped via HotIf)
        if this.BrowserAutoClose {
            HotIf((*) => WinActive("ahk_exe chrome.exe") || WinActive("ahk_exe msedge.exe") || WinActive("ahk_exe firefox.exe"))
            Hotkey("~(", (*) => Send("{)}{Left}"))
            Hotkey("~[", (*) => Send("]{Left}"))
            Hotkey('~"', (*) => Send('"{Left}'))
            HotIf()
        }
    }

    static _RegisterCommands() {
        CommandPalette.RegisterCommand("New Photo Shoot Folder",   (*) => this.CreateShootFolder(),     "Home",    "",           "Create dated RAW/Selects/Exports/Drone shoot folder")
        CommandPalette.RegisterCommand("Open Windows Terminal",    (*) => this.OpenTerminal(),          "Home",    "",           "Launch Windows Terminal (wt.exe)")
        CommandPalette.RegisterCommand("Open Snipping Tool",       (*) => this.OpenSnippingTool(),      "Home",    "",           "Launch Windows Snipping Tool")
        CommandPalette.RegisterCommand("Flush DNS Cache",          (*) => this.FlushDnsCache(),         "Network", "",           "Run ipconfig /flushdns silently")
        CommandPalette.RegisterCommand("Copy Public IP",           (*) => this.CopyPublicIP(),          "Network", "",           "Fetch public IPv4 via api.ipify.org and copy")
        CommandPalette.RegisterCommand("Copy Local IP",            (*) => this.CopyLocalIP(),           "Network", "",           "Copy local machine IPv4 address")
        CommandPalette.RegisterCommand("Search / Open Selection",  (*) => this.SearchOrOpenSelection(), "Home",    "Ctrl+Alt+G", "Open highlighted URL or search selection on Google")
    }

    static CreateShootFolder(*) {
        g := Theme.CreateGui("+AlwaysOnTop", "New Photo Shoot Folder")
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s11 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "w360", "New Photo Shoot Folder")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "w360 y+2", "Base: " this.ShootsDir)

        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        g.Add("Text", "xm y+10", "Client or shoot name:")
        nameEdit := g.Add("Edit", "w360 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")

        createBtn := g.Add("Button", "xm y+14 w175 h30 Default", "Create Folders")
        cancelBtn := g.Add("Button", "x+10 yp w175 h30", "Cancel")

        createBtn.OnEvent("Click", (*) => DoCreate())
        cancelBtn.OnEvent("Click", (*) => g.Destroy())
        g.OnEvent("Escape", (*) => g.Destroy())
        g.OnEvent("Close", (*) => g.Destroy())

        g.Show("Center")
        nameEdit.Focus()

        DoCreate() {
            rawName := Trim(nameEdit.Value)
            if (rawName == "")
                return
            g.Destroy()

            safeName := RegExReplace(rawName, '[\\/:*?"<>|]', "_")
            shootPath := this.ShootsDir "\" FormatTime(, "yyyy-MM-dd") "_" safeName

            try {
                for sub in ["RAW", "Selects", "Exports", "Drone"]
                    DirCreate(shootPath "\" sub)
                Run('explorer.exe "' shootPath '"')
                Theme.ShowToast("Created: " safeName, 1600, Theme.SUCCESS)
            } catch as err {
                Theme.ShowToast("Error creating folder: " err.Message, 2500, Theme.DANGER)
            }
        }
    }

    static OpenTerminal(*) {
        try {
            Run("wt.exe")
        } catch {
            Run("powershell.exe")
        }
    }

    static OpenSnippingTool(*) {
        try Run("ms-screenclip:")
    }

    static FlushDnsCache(*) {
        try {
            RunWait("ipconfig /flushdns", , "Hide")
            Theme.ShowToast("DNS Cache Flushed", 1400, Theme.SUCCESS)
        } catch as err {
            Theme.ShowToast("DNS flush failed: " err.Message, 2000, Theme.DANGER)
        }
    }

    static CopyPublicIP(*) {
        try {
            whr := ComObject("WinHttp.WinHttpRequest.5.1")
            whr.SetTimeouts(3000, 3000, 3000, 5000)
            whr.Open("GET", "https://api.ipify.org", false)
            whr.Send()
            ip := Trim(whr.ResponseText)
            if (ip != "") {
                A_Clipboard := ip
                Theme.ShowToast("Copied Public IP: " ip, 1800, Theme.SUCCESS)
            } else {
                Theme.ShowToast("Empty response from ipify.org", 1800, Theme.WARNING)
            }
        } catch as err {
            Theme.ShowToast("Failed to fetch Public IP", 2000, Theme.DANGER)
        }
    }

    static CopyLocalIP(*) {
        try {
            wmi := ComObjGet("winmgmts:\\.\root\cimv2")
            col := wmi.ExecQuery("SELECT IPAddress FROM Win32_NetworkAdapterConfiguration WHERE IPEnabled = True")
            for item in col {
                if IsObject(item.IPAddress) {
                    for addr in item.IPAddress {
                        if RegExMatch(addr, "^\d+\.\d+\.\d+\.\d+$") && addr != "127.0.0.1" {
                            A_Clipboard := addr
                            Theme.ShowToast("Copied Local IP: " addr, 1800, Theme.SUCCESS)
                            return
                        }
                    }
                }
            }
            Theme.ShowToast("No active IPv4 address found", 1800, Theme.WARNING)
        } catch {
            Theme.ShowToast("Could not query Local IP", 1800, Theme.DANGER)
        }
    }

    static SearchOrOpenSelection(*) {
        saved := ClipboardAll()
        A_Clipboard := ""
        SendInput("^c")
        if !ClipWait(0.4) {
            A_Clipboard := saved
            return
        }
        query := Trim(A_Clipboard, " `t`r`n")
        A_Clipboard := saved
        if (query == "")
            return

        if (query ~= "i)^(https?://|www\.)\S+$") {
            url := (query ~= "i)^https?://") ? query : "https://" query
            Run(url)
        } else {
            Run("https://www.google.com/search?q=" Theme.UriEncode(query))
        }
    }
}

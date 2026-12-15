#Requires AutoHotkey v2.0
#SingleInstance Force

CoordMode("Mouse", "Screen")
DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")

; ==============================================================================
; Main.ahk — Modular AutoHotkey v2 Suite Entry Point
;
; Quick Editing Guide (AHK v2 Hotkey Modifiers: ^=Ctrl, !=Alt, +=Shift, #=Win):
;   - Change config/presets/URLs/themes: edit config\settings.json or config\local.json
;   - Change hotkeys: each module binds its own hotkeys inside Init() or _BindHotkeys()
;   - Add a Command Palette action anywhere:
;       CommandPalette.RegisterCommand("My Action", (*) => Run("notepad.exe"), "General", "", "Description")
;   - Disable a feature: comment out its Hotkey(...) line or its Init() call in InitSuite()
;   - Save any .ahk or config\*.json file to auto-reload (guarded by JSON syntax check)
;
; Sections:
;   1. Module Includes & Global State
;   2. Suite Bootstrap & Profile Detection (Auto via A_ComputerName + Manual Toggle)
;   3. Programmable Macro Keys (F13-F24) Action Dispatcher
;   4. Profile Switcher, VS Code Opener & Safe Reload Helpers
;   5. System Tray Menu Builder (with Profile Switcher, Color Theme & FancyZones Presets)
;   6. Auto-Reload File Watcher (with JSON Syntax Guard & Timer Safety)
; ==============================================================================

; --- 1. MODULE INCLUDES & GLOBAL STATE ---

#Include core\Json.ahk
#Include core\Theme.ahk
#Include core\FocusGuard.ahk
#Include core\UsageTracker.ahk
#Include core\Diagnostics.ahk
#Include core\CommandPalette.ahk

#Include modules\FancyZones.ahk
#Include modules\HotstringEngine.ahk
#Include modules\HotstringManager.ahk
#Include modules\WindowClipboard.ahk
#Include modules\ClipboardHistory.ahk
#Include modules\ClipboardQueue.ahk
#Include modules\TextTransformer.ahk
#Include modules\GrammarChecker.ahk
#Include modules\ScreenOcr.ahk
#Include modules\RecentFiles.ahk
#Include modules\FileHasher.ahk
#Include modules\UrlCleaner.ahk
#Include modules\FolderBookmarks.ahk
#Include modules\UnitConverter.ahk
#Include modules\PowerActions.ahk
#Include modules\QrCodePopup.ahk
#Include modules\SecretGen.ahk
#Include modules\NetTools.ahk
#Include modules\WorkspaceLauncher.ahk
#Include modules\QuickNotes.ahk
#Include modules\HotkeySheet.ahk
#Include modules\ProcessKiller.ahk
#Include modules\BackupManager.ahk
#Include modules\PaletteConfig.ahk
#Include modules\Utilities.ahk

#Include profiles\Home.ahk
#Include profiles\work\TicketTimer.ahk
#Include profiles\work\SupportScratchpad.ahk
#Include profiles\work\FollowUpQueue.ahk
#Include profiles\work\CareerLog.ahk
#Include profiles\work\Work.ahk

Global SuiteDir          := A_ScriptDir
Global SettingsPath      := SuiteDir "\config\settings.json"
Global LocalSettingsPath := SuiteDir "\config\local.json"
Global Settings          := Map()
Global ActiveProfile     := "home"
Global IsManualProfile   := false
Global WatchedFiles      := Map()
Global EditNotified      := false

InitSuite()

; ==============================================================================
; 2. SUITE BOOTSTRAP & PROFILE DETECTION
;    Loads settings.json + optional local.json override, detects Home vs Work,
;    and initializes all core modules and the active profile.
; ==============================================================================

InitSuite() {
    Global SuiteDir, SettingsPath, LocalSettingsPath, Settings, ActiveProfile, IsManualProfile

    try {
        Settings := Json.LoadFile(SettingsPath)
    } catch as err {
        MsgBox("Failed to load config\settings.json:`n`n" err.Message, "AHK Command Suite Startup Error", "16 4096")
        ExitApp(1)
    }

    ; Deep-merge optional gitignored config\local.json (survives GitHub ZIP updates)
    if FileExist(LocalSettingsPath) {
        try {
            localOverride := Json.LoadFile(LocalSettingsPath)
            if (localOverride is Map)
                DeepMergeMaps(Settings, localOverride)
        } catch as err {
            Theme.ShowToast("Error in config\local.json: " err.Message, 3000, Theme.DANGER)
        }
    }

    ; Apply configured UI theme preset & optional hex color overrides before building GUIs
    Theme.Init(Settings.Has("theme") ? Settings["theme"] : "")
    FocusGuard.Init(Settings.Has("focusGuard") ? Settings["focusGuard"] : "")

    ActiveProfile := DetectProfile(Settings, &IsManualProfile)
    profileCfg := GetProfileConfig(Settings, ActiveProfile)
    repoUrl := (Settings.Has("suite") && Settings["suite"] is Map && Settings["suite"].Has("repoUrl"))
        ? String(Settings["suite"]["repoUrl"])
        : "https://github.com/BrettWhitney04/ahk-command-suite"

    ; 0. Crash & Error Logger + Suite-Wide Usage Analytics (PII-free, gitignored)
    Diagnostics.Init(SuiteDir "\config\error_log.json", SuiteDir, ActiveProfile, Settings)
    UsageTracker.Init(SuiteDir "\config\usage_stats.json", SuiteDir "\config\palette_usage.json")

    ; 1. Command Palette (Ctrl+Alt+Space) with nested folders, ★ Frequently Used & %/&/$ search
    docsDir := (profileCfg is Map && profileCfg.Has("documentsDir")) ? String(profileCfg["documentsDir"]) : ""
    searchDirs := (profileCfg is Map && profileCfg.Has("searchDirs")) ? profileCfg["searchDirs"] : ""
    CommandPalette.Init(ActiveProfile, IsManualProfile, docsDir, searchDirs, SuiteDir "\config\palette_usage.json")
    CommandPalette.InitLayoutConfig(Settings.Has("palette") ? Settings["palette"] : "", LocalSettingsPath)
    CommandPalette.OnToggleProfile := (*) => ToggleProfile()
    CommandPalette.OnDocumentsDirChange := (newDir) => SaveLocalDocumentsDir(newDir)

    ; 2. Hotstring Engine & Ctrl+Alt+A Manager (loads shared, work, and optional local JSON)
    HotstringEngine.Init(
        ActiveProfile,
        SuiteDir "\config\hotstrings\shared.json",
        SuiteDir "\config\hotstrings\work.json",
        SuiteDir "\config\hotstrings\local.json",
        repoUrl
    )

    ; 3. FancyZones Engine & Visual Workspace Launcher
    fzCfg := Settings.Has("fancyZones") ? Settings["fancyZones"] : Map()
    FancyZones.Init(fzCfg, SettingsPath)
    wsRel := (Settings.Has("suite") && Settings["suite"] is Map && Settings["suite"].Has("workspacesPath") && Settings["suite"]["workspacesPath"] != "")
        ? Theme.ExpandEnvVars(String(Settings["suite"]["workspacesPath"]))
        : "config\workspaces.json"
    wsPath := RegExMatch(wsRel, "^[A-Za-z]:\\") ? wsRel : (SuiteDir "\" wsRel)
    WorkspaceLauncher.Init(wsPath)

    ; 4. Window, Clipboard, Capture, File, Network & Productivity Utilities
    titlePrefixOnPin := (profileCfg is Map && profileCfg.Has("titlePrefixOnPin")) ? !!profileCfg["titlePrefixOnPin"] : false
    WindowClipboard.Init(titlePrefixOnPin)
    ClipboardHistory.Init()
    ClipboardQueue.Init()
    TextTransformer.Init()
    GrammarChecker.Init()
    ScreenOcr.Init()
    RecentFiles.Init()
    FileHasher.Init()
    UrlCleaner.Init()
    FolderBookmarks.Init(Settings, ActiveProfile, LocalSettingsPath)
    FolderBookmarks.OnOpenVSCode := (p) => OpenFileInVSCode(p)
    PowerActions.Init()
    QrCodePopup.Init()
    SecretGen.Init()
    NetTools.Init()
    QuickNotes.Init(SuiteDir "\config\quick_notes.json", ActiveProfile)
    ProcessKiller.Init()
    BackupManager.Init(SuiteDir)
    BackupManager.OnRequestReload := (*) => SafeReload()
    PaletteConfig.Init()
    Utilities.Init(ActiveProfile)

    ; 5. Active Machine Profile (Home vs Work)
    if (ActiveProfile == "work") {
        WorkProfile.Init(profileCfg, SuiteDir)
        QuickNotes.OnSendToCareerLog := (*) => WorkProfile.ToggleCareerLog()
    } else
        HomeProfile.Init(profileCfg)

    ; 6. Global Suite Hotkeys, Bookmarks Hub & Palette Commands
    Hotkey("^!r", (*) => SafeReload())
    Hotkey("^!e", (*) => OpenSuiteInVSCode())
    RegisterBookmarks(Settings, ActiveProfile)

    otherProf := (ActiveProfile == "work") ? "Home" : "Work"
    CommandPalette.RegisterCommand("Profile: Switch to " otherProf,              (*) => ToggleProfile(),                       "Suite & Settings / Suite Tools",              "",           "Toggle active profile between Home and Work for testing")
    if IsManualProfile
        CommandPalette.RegisterCommand("Profile: Reset to Auto-Detect",          (*) => SwitchProfile("auto"),                 "Suite & Settings / Suite Tools",              "",           "Return to automatic Home/Work detection via A_ComputerName")
    CommandPalette.RegisterCommand("Hotstring Manager (Add / Edit / Delete)",    (*) => HotstringManager.Open(),                  "Suite & Settings / Suite Tools",              "Ctrl+Alt+A", "Add, edit, delete, or sync JSON hotstrings to GitHub")
    CommandPalette.RegisterCommand("Search Documents Folder (%filename)",        (*) => CommandPalette.Open("%"),                "Clipboard, Files & Text / Documents Search (%)", "%",       "Search and open forms/files from your Documents folder")
    CommandPalette.RegisterCommand("Documents Search: Change Default Folder...", (*) => CommandPalette.ChooseDocumentsDir(true),  "Clipboard, Files & Text / Documents Search (%)", "%:",      "Pick default folder for %filename search (saves to config/local.json)")
    CommandPalette.RegisterCommand("Documents Search: Reset to Default",         (*) => CommandPalette.ResetDocumentsDir(false), "Clipboard, Files & Text / Documents Search (%)", "",        "Reset %filename search folder back to Windows Documents")
    CommandPalette.RegisterCommand("Command Palette: Reset Frequently Used Stats", (*) => CommandPalette.ClearUsageStats(),        "Suite & Settings / Suite Tools",              "",           "Clear local usage counts for ★ Frequently Used in Command Palette")
    CommandPalette.RegisterCommand("Reload AHK Suite",                           (*) => SafeReload(),                          "Suite & Settings / Suite Tools",              "Ctrl+Alt+R", "Reload Main.ahk (warns if Work Ticket Timer is running)")
    CommandPalette.RegisterCommand("Open Suite in VS Code",                      (*) => OpenSuiteInVSCode(),                   "Suite & Settings / Suite Tools",              "Ctrl+Alt+E", "Open the AHK Command Suite folder in VS Code")
    CommandPalette.RegisterCommand("Open settings.json in VS Code",              (*) => OpenFileInVSCode(SettingsPath),        "Suite & Settings / Suite Tools",              "",           "Edit machine profiles, FancyZones presets, and F13-F24 mappings")
    CommandPalette.RegisterCommand("Open / Create local.json Override",          (*) => OpenOrCreateLocalOverride(),           "Suite & Settings / Suite Tools",              "",           "Edit gitignored local.json overrides (survives GitHub ZIP updates)")
    for _, tid in Theme.PresetOrder {
        tName := Theme.Presets[tid]["name"]
        tag := (tid == Theme.ActivePresetId) ? " [Active]" : ""
        CommandPalette.RegisterCommand("Theme: " tName tag, MakeThemeSwitchHandler(tid), "Suite & Settings / Color Themes", "", "Switch UI color theme to " tName " (saves to config/local.json)")
    }
    for _, cOpt in [{id: "rounded", label: "Rounded (Win11)"}, {id: "subtle", label: "Subtle"}, {id: "sharp", label: "Sharp"}] {
        cTag := (Theme.Corners == cOpt.id) ? " [Active]" : ""
        CommandPalette.RegisterCommand("Style: Window Corners — " cOpt.label cTag, MakeThemeOptionHandler("corners", cOpt.id), "Suite & Settings / Color Themes", "", "Set Windows 11 window corner style (saves to config/local.json)")
    }
    borderTag := Theme.AccentBorder ? " [ON]" : " [OFF]"
    CommandPalette.RegisterCommand("Style: Toggle Accent Window Border" borderTag, (*) => UpdateThemeOption("accentBorder", !Theme.AccentBorder), "Suite & Settings / Color Themes", "", "Toggle glowing accent-colored window border (saves to config/local.json)")
    for _, oOpt in [{val: 255, label: "Opaque (100%)"}, {val: 248, label: "Sleek (97%)"}, {val: 237, label: "Translucent (93%)"}] {
        oTag := (Theme.WindowOpacity == oOpt.val) ? " [Active]" : ""
        CommandPalette.RegisterCommand("Style: Window Opacity — " oOpt.label oTag, MakeThemeOptionHandler("opacity", oOpt.val), "Suite & Settings / Color Themes", "", "Set window opacity across suite GUIs (saves to config/local.json)")
    }

    ; 7. Programmable Macro Keys (F13-F24) & Live Hotkey Cheat Sheet
    BindMacroKeys(Settings, ActiveProfile)
    HotkeySheet.Init(Settings, ActiveProfile)

    ; 8. System Tray Menu, Daily Unused-Tool Scheduler & Auto-Reload Watcher
    SetupTrayMenu()
    UsageTracker.StartNudgeScheduler()
    if (Settings.Has("suite") && Settings["suite"] is Map && Settings["suite"].Has("autoReloadOnEdit") && Settings["suite"]["autoReloadOnEdit"])
        StartAutoReloadWatcher()

    modeTag := IsManualProfile ? " [MANUAL]" : ""
    Theme.ShowToast(
        "AHK Command Suite Ready  •  " StrUpper(ActiveProfile) modeTag " (" HotstringEngine.Entries.Length " hotstrings)",
        1700,
        Theme.ACCENT
    )
}

DetectProfile(cfg, &isManual := false) {
    isManual := false
    for _, arg in A_Args {
        if RegExMatch(arg, "i)^--profile=(home|work)$", &m) {
            isManual := true
            return StrLower(m[1])
        }
    }

    comp := StrUpper(A_ComputerName)
    if (cfg.Has("profiles") && cfg["profiles"] is Map) {
        for _, profName in ["work", "home"] {
            if (cfg["profiles"].Has(profName) && cfg["profiles"][profName] is Map) {
                p := cfg["profiles"][profName]
                if (p.Has("computers") && p["computers"] is Array) {
                    for _, name in p["computers"] {
                        if (StrUpper(Trim(String(name))) == comp)
                            return profName
                    }
                }
            }
        }
    }

    if (cfg.Has("suite") && cfg["suite"] is Map && cfg["suite"].Has("defaultProfile")) {
        def := StrLower(String(cfg["suite"]["defaultProfile"]))
        if (def == "home" || def == "work")
            return def
    }
    return "home"
}

GetProfileConfig(cfg, profName) {
    if (cfg.Has("profiles") && cfg["profiles"] is Map && cfg["profiles"].Has(profName))
        return cfg["profiles"][profName]
    return Map()
}

DeepMergeMaps(base, override) {
    for k, v in override {
        if (base.Has(k) && base[k] is Map && v is Map)
            DeepMergeMaps(base[k], v)
        else
            base[k] := v
    }
}

RegisterBookmarks(cfg, activeProfile) {
    if !cfg.Has("bookmarks") || !(cfg["bookmarks"] is Map)
        return
    bm := cfg["bookmarks"]
    for _, section in ["shared", activeProfile] {
        if (bm.Has(section) && bm[section] is Array) {
            for _, item in bm[section] {
                if !(item is Map) || !item.Has("name") || !item.Has("url")
                    continue
                name := String(item["name"])
                url := String(item["url"])
                if (name != "" && url != "") {
                    CommandPalette.RegisterCommand(
                        name,
                        MakeUrlOpener(url),
                        "Bookmarks",
                        "",
                        url,
                        url
                    )
                }
            }
        }
    }
}

MakeUrlOpener(url) {
    return (*) => Run(url)
}

; ==============================================================================
; 3. PROGRAMMABLE MACRO KEYS (F13-F24) ACTION DISPATCHER
;    Reads macroKeys.shared + macroKeys.<profile> from settings.json and binds
;    each function key to a named suite action, 'send:<keys>', or 'run:<cmd>'.
; ==============================================================================

BindMacroKeys(cfg, activeProfile) {
    mkKey := cfg.Has("macroKeys") ? "macroKeys" : (cfg.Has("mxMaster") ? "mxMaster" : "")
    if (mkKey == "" || !(cfg[mkKey] is Map))
        return

    mx := cfg[mkKey]
    merged := Map()

    if (mx.Has("shared") && mx["shared"] is Map) {
        for k, v in mx["shared"]
            merged[StrUpper(String(k))] := String(v)
    }
    if (mx.Has(activeProfile) && mx[activeProfile] is Map) {
        for k, v in mx[activeProfile]
            merged[StrUpper(String(k))] := String(v)
    }

    Loop 12 {
        keyName := "F" (12 + A_Index) ; F13..F24
        if !merged.Has(keyName)
            continue
        actionName := Trim(merged[keyName])
        if (actionName == "")
            continue
        fn := ResolveMxAction(actionName, activeProfile)
        if IsObject(fn) {
            try Hotkey(keyName, WrapMxHandler(keyName, actionName, fn))
        }
    }
}

WrapMxHandler(keyName, actionName, fn) {
    return (*) => InvokeMxAction(keyName, actionName, fn)
}

InvokeMxAction(keyName, actionName, fn) {
    try UsageTracker.Record("MX", keyName " -> " actionName)
    fn.Call()
}

ResolveMxAction(actionName, activeProfile) {
    if (SubStr(actionName, 1, 5) == "send:") {
        seq := SubStr(actionName, 6)
        return (*) => SendInput(seq)
    }
    if (SubStr(actionName, 1, 4) == "run:") {
        cmd := SubStr(actionName, 5)
        return (*) => Run(cmd)
    }

    switch StrLower(actionName) {
        case "command_palette":       return (*) => CommandPalette.Toggle()
        case "window_switcher":       return (*) => CommandPalette.Open("#")
        case "search_documents":      return (*) => CommandPalette.Open("%")
        case "clipboard_history":     return (*) => CommandPalette.Open("$")
        case "clipboard_queue_toggle": return (*) => ClipboardQueue.ToggleQueueMode()
        case "clipboard_queue_paste":  return (*) => ClipboardQueue.PasteNext()
        case "text_transformer":      return (*) => TextTransformer.Open()
        case "grammar_check":         return (*) => GrammarChecker.Open()
        case "recent_files":          return (*) => RecentFiles.OpenInPalette()
        case "file_hasher":           return (*) => FileHasher.Open()
        case "clean_url":             return (*) => UrlCleaner.CleanFromSelectionOrClipboard()
        case "pinned_folders":        return (*) => FolderBookmarks.OpenManager()
        case "monitors_off":          return (*) => PowerActions.TurnOffMonitors()
        case "lock_screen":           return (*) => PowerActions.LockScreen()
        case "qr_code":               return (*) => QrCodePopup.OpenFromSelection()
        case "secret_gen":            return (*) => SecretGen.OpenStudio()
        case "net_tools":             return (*) => NetTools.Open()
        case "screen_ocr":            return (*) => ScreenOcr.StartCapture()
        case "quick_notes":           return (*) => QuickNotes.Toggle()
        case "focus_mode":            return (*) => FocusGuard.ToggleManualFocus()
        case "process_killer":        return (*) => ProcessKiller.Open()
        case "kill_hung_app":         return (*) => ProcessKiller.KillForegroundApp()
        case "backup_export":         return (*) => BackupManager.OpenExportDialog()
        case "palette_config":        return (*) => PaletteConfig.Open()
        case "hotkey_sheet":          return (*) => HotkeySheet.Toggle()
        case "crash_log":             return (*) => Diagnostics.OpenErrorLogViewer()
        case "usage_analytics":       return (*) => UsageTracker.OpenDashboard()
        case "unused_tool_tip":       return (*) => UsageTracker.ShowUnusedToolNudge(true)
        case "health_check":          return (*) => Diagnostics.OpenHealthCheck()
        case "workspace_manager":     return (*) => WorkspaceLauncher.OpenManager()
        case "hotstring_generator":   return (*) => HotstringManager.Open()
        case "zone_cycle_next":       return (*) => FancyZones.CycleZone(1)
        case "zone_cycle_prev":       return (*) => FancyZones.CycleZone(-1)
        case "zone_cycle_preset":     return (*) => FancyZones.CyclePreset(1)
        case "zone_preview":          return (*) => FancyZones.PreviewZones(900)
        case "zone_swap_center":      return (*) => FancyZones.SwapWithCenter()
        case "zone_focus_expand":     return (*) => FancyZones.ToggleFocusExpand()
        case "center_window":         return (*) => WindowClipboard.CenterActiveWindow()
        case "toggle_always_on_top":  return (*) => WindowClipboard.ToggleAlwaysOnTop()
        case "toggle_click_through":  return (*) => WindowClipboard.ToggleClickThrough()
        case "privacy_mode":          return (*) => WindowClipboard.TogglePrivacyMode()
        case "paste_plain_text":      return (*) => WindowClipboard.PastePlainText()
        case "clean_paste":           return (*) => WindowClipboard.PasteCleanSingleLine()
        case "cycle_case":            return (*) => WindowClipboard.CycleSelectedCase()
        case "format_phone":          return (*) => Utilities.FormatPhoneNumber()
        case "mask_account":          return (*) => Utilities.MaskAccountNumber()
        case "toggle_keep_awake":     return (activeProfile == "home") ? (*) => Utilities.ToggleKeepAwake() : ""
        case "quick_reminder":        return (*) => Utilities.OpenReminderPrompt()
        case "toggle_profile":        return (*) => ToggleProfile()
        case "volume_mute":           return (*) => Send("{Volume_Mute}")
        case "media_play_pause":      return (*) => Send("{Media_Play_Pause}")
        case "reload_suite":          return (*) => SafeReload()
        case "open_vscode":           return (*) => OpenSuiteInVSCode()

        ; Home actions
        case "snipping_tool":         return (*) => Run("ms-screenclip:")
        case "terminal":              return (*) => HomeProfile.OpenTerminal()
        case "shoot_folder":          return (activeProfile == "home") ? (*) => HomeProfile.CreateShootFolder() : ""
        case "flush_dns":             return (activeProfile == "home") ? (*) => HomeProfile.FlushDnsCache() : ""
        case "copy_public_ip":        return (activeProfile == "home") ? (*) => HomeProfile.CopyPublicIP() : ""
        case "search_or_open":        return (activeProfile == "home") ? (*) => HomeProfile.SearchOrOpenSelection() : ""

        ; Work actions
        case "support_scratchpad":    return (activeProfile == "work") ? (*) => WorkProfile.ToggleSupportScratchpad() : ""
        case "support_scratchpad_autofill":
        case "scratchpad_autofill":   return (activeProfile == "work") ? (*) => SupportScratchpad.SmartFillFromSelection() : ""
        case "followup_queue":        return (activeProfile == "work") ? (*) => WorkProfile.ToggleFollowUpQueue() : ""
        case "career_log":            return (activeProfile == "work") ? (*) => WorkProfile.ToggleCareerLog() : ""
        case "ticket_timer":          return (activeProfile == "work") ? (*) => WorkProfile.ToggleTicketTimer() : ""
        case "ticket_timer_pause":    return (activeProfile == "work") ? (*) => WorkProfile.TogglePauseTicketTimer() : ""
        case "ticket_summary":        return (activeProfile == "work") ? (*) => WorkProfile.ShowTodayTimerSummary() : ""
        case "clean_downloads":       return (activeProfile == "work") ? (*) => WorkProfile.OpenDownloadsCleanup() : ""
        case "helpdesk_search":       return (activeProfile == "work") ? (*) => WorkProfile.SearchHelpdeskSelection() : ""
        case "hold_4h":               return (activeProfile == "work") ? (*) => WorkProfile.SetHold("4 hours") : ""
        case "hold_24h":              return (activeProfile == "work") ? (*) => WorkProfile.SetHold("24 hours") : ""
        case "hold_48h":              return (activeProfile == "work") ? (*) => WorkProfile.SetHold("48 hours") : ""
        case "hold_72h":              return (activeProfile == "work") ? (*) => WorkProfile.SetHold("72 hours") : ""
    }
    return ""
}

; ==============================================================================
; 4. PROFILE SWITCHER, VS CODE OPENER & SAFE RELOAD HELPERS
;    Supports instant Home <-> Work relaunch for testing without stale hotkeys.
; ==============================================================================

ToggleProfile(*) {
    Global ActiveProfile
    SwitchProfile(ActiveProfile == "work" ? "home" : "work")
}

SwitchProfile(targetMode) {
    Global ActiveProfile
    if (ActiveProfile == "work" && !WorkProfile.CanReload())
        return

    arg := (targetMode == "home" || targetMode == "work") ? (" --profile=" targetMode) : ""
    Run('"' A_AhkPath '" "' A_ScriptFullPath '"' arg)
}

SafeReload(*) {
    Global ActiveProfile
    if (ActiveProfile == "work" && !WorkProfile.CanReload())
        return
    Reload()
}

OpenSuiteInVSCode(*) {
    Global SuiteDir
    OpenFileInVSCode(SuiteDir)
}

OpenFileInVSCode(targetPath) {
    Global Settings
    candidates := [
        EnvGet("LocalAppData") "\Programs\Microsoft VS Code\Code.exe",
        EnvGet("ProgramFiles") "\Microsoft VS Code\Code.exe",
        EnvGet("ProgramFiles(x86)") "\Microsoft VS Code\Code.exe",
        EnvGet("LocalAppData") "\Programs\Microsoft VS Code Insiders\Code - Insiders.exe",
        EnvGet("ProgramFiles") "\Microsoft VS Code Insiders\Code - Insiders.exe"
    ]

    if (Settings is Map && Settings.Has("suite") && Settings["suite"] is Map && Settings["suite"].Has("vsCodeCommand")) {
        custom := Theme.ExpandEnvVars(Trim(String(Settings["suite"]["vsCodeCommand"])))
        if (custom != "" && custom != "code" && FileExist(custom))
            candidates.InsertAt(1, custom)
    }

    for _, exePath in candidates {
        if FileExist(exePath) {
            Run('"' exePath '" "' targetPath '"')
            return
        }
    }

    try {
        Run('code.cmd "' targetPath '"', , "Hide")
    } catch {
        if DirExist(targetPath)
            Run('explorer.exe "' targetPath '"')
        else
            Run('notepad.exe "' targetPath '"')
        Theme.ShowToast("VS Code not found — opened with default app", 2000, Theme.WARNING)
    }
}

OpenOrCreateLocalOverride(*) {
    Global LocalSettingsPath, ActiveProfile
    if !FileExist(LocalSettingsPath) {
        starter := Map(
            "profiles", Map(
                ActiveProfile, Map(
                    "computers", [A_ComputerName]
                )
            )
        )
        try {
            Json.SaveFile(LocalSettingsPath, starter, 2)
            NotifyInternalFileWrite(LocalSettingsPath)
            Theme.ShowToast("Created config\local.json for " A_ComputerName, 1600, Theme.SUCCESS)
        } catch as err {
            Theme.ShowToast("Could not create local.json: " err.Message, 2200, Theme.DANGER)
            return
        }
    }
    OpenFileInVSCode(LocalSettingsPath)
}

; ==============================================================================
; 5. SYSTEM TRAY MENU BUILDER
;    Provides quick access to Profile Switcher, FancyZones presets, Work/Home
;    tools, Keep-Awake status, and Reload.
; ==============================================================================

SetupTrayMenu() {
    Global ActiveProfile, IsManualProfile
    modeTag := IsManualProfile ? " [MANUAL]" : ""
    A_IconTip := "AHK Command Suite | " StrUpper(ActiveProfile) modeTag " (" A_ComputerName ")"

    tray := A_TrayMenu
    tray.Delete()
    tray.Add("Profile: " StrUpper(ActiveProfile) modeTag " (" A_ComputerName ")", (*) => "")
    tray.Disable("1&")

    ; Switch Profile Submenu (for quick Home/Work testing)
    profMenu := Menu()
    autoLabel := "Auto-Detect (" A_ComputerName ")"
    profMenu.Add(autoLabel, (*) => SwitchProfile("auto"))
    profMenu.Add("Home Profile", (*) => SwitchProfile("home"))
    profMenu.Add("Work Profile", (*) => SwitchProfile("work"))
    if !IsManualProfile
        profMenu.Check(autoLabel)
    else if (ActiveProfile == "home")
        profMenu.Check("Home Profile")
    else
        profMenu.Check("Work Profile")
    tray.Add("Switch Profile", profMenu)

    tray.Add()
    tray.Add("Command Palette`tCtrl+Alt+Space", (*) => CommandPalette.Toggle())

    if (ActiveProfile == "work") {
        workMenu := Menu()
        workMenu.Add("Support Scratchpad`tCtrl+Shift+Space", (*) => WorkProfile.ToggleSupportScratchpad())
        workMenu.Add("Ticket Follow-Up Queue`tWin+Alt+Q", (*) => WorkProfile.ToggleFollowUpQueue())
        workMenu.Add("Year-End Review / Brag Log`tWin+Alt+L", (*) => WorkProfile.ToggleCareerLog())
        workMenu.Add()
        workMenu.Add("Ticket Timer Start/Stop`tCtrl+Alt+T", (*) => WorkProfile.ToggleTicketTimer())
        workMenu.Add("Ticket Timer Pause/Resume`tCtrl+Alt+Shift+T", (*) => WorkProfile.TogglePauseTicketTimer())
        workMenu.Add("Ticket Timer Summary (Today / Week)", (*) => WorkProfile.ShowTodayTimerSummary())
        workMenu.Add()
        workMenu.Add("Clean Downloads Folder`tWin+Alt+D", (*) => WorkProfile.OpenDownloadsCleanup())
        tray.Add("Work Tools", workMenu)
    } else {
        homeMenu := Menu()
        homeMenu.Add("New Photo Shoot Folder", (*) => HomeProfile.CreateShootFolder())
        keepAwakeLabel := "Keep-Awake (Caffeine)"
        homeMenu.Add(keepAwakeLabel, (*) => Utilities.ToggleKeepAwake())
        if Utilities.KeepAwakeOn
            homeMenu.Check(keepAwakeLabel)
        Utilities.OnKeepAwakeChange := (isOn) => (
            isOn ? homeMenu.Check(keepAwakeLabel) : homeMenu.Uncheck(keepAwakeLabel),
            A_IconTip := "AHK Command Suite | " StrUpper(ActiveProfile) modeTag " (" A_ComputerName ")" (isOn ? " [AWAKE]" : "")
        )
        tray.Add("Home Tools", homeMenu)
    }

    toolsMenu := Menu()
    toolsMenu.Add("Hotstring Manager`tCtrl+Alt+A", (*) => HotstringManager.Open())
    toolsMenu.Add("Recent Files (&)`tWin+Alt+R", (*) => RecentFiles.OpenInPalette())
    toolsMenu.Add("Pinned Folders...", (*) => FolderBookmarks.OpenManager())
    toolsMenu.Add("File Hash Verifier...", (*) => FileHasher.Open())
    toolsMenu.Add("Clipboard History`tWin+Alt+C", (*) => CommandPalette.Open("$"))
    toolsMenu.Add("Clipboard Queue`tWin+Shift+C", (*) => ClipboardQueue.ToggleQueueMode())
    toolsMenu.Add("Text Transformer`tWin+Alt+T", (*) => TextTransformer.Open())
    toolsMenu.Add("Grammar && Spell Checker`tWin+Shift+G", (*) => GrammarChecker.Open())
    toolsMenu.Add("QR Code Popup`tWin+Alt+J", (*) => QrCodePopup.OpenFromSelection())
    toolsMenu.Add("Secret / Password Studio...", (*) => SecretGen.OpenStudio())
    toolsMenu.Add("Screen OCR Grab`tWin+Alt+X", (*) => ScreenOcr.StartCapture())
    toolsMenu.Add("Quick Notes`tWin+Alt+N", (*) => QuickNotes.Toggle())
    toolsMenu.Add("Quick Countdown Reminder", (*) => Utilities.OpenReminderPrompt())
    toolsMenu.Add("Process Killer`tWin+Alt+K", (*) => ProcessKiller.Open())
    toolsMenu.Add("Network && Port Checker...", (*) => NetTools.Open())
    toolsMenu.Add("Screen-Share Privacy Mode`tWin+Alt+H", (*) => WindowClipboard.TogglePrivacyMode())
    tray.Add("Tools && Capture", toolsMenu)

    layoutMenu := Menu()
    layoutMenu.Add("Workspace Layouts...", (*) => WorkspaceLauncher.OpenManager())

    presetMenu := Menu()
    for _, pid in FancyZones.PresetOrder {
        p := FancyZones.Presets[pid]
        presetMenu.Add(p.name, MakeTrayPresetHandler(pid, presetMenu))
        if (pid == FancyZones.ActivePresetId)
            presetMenu.Check(p.name)
    }
    FancyZones.OnPresetChanged := (*) => RefreshTrayPresetChecks(presetMenu)
    layoutMenu.Add("FancyZones Preset", presetMenu)

    themeMenu := Menu()
    for _, tid in Theme.PresetOrder {
        tName := Theme.Presets[tid]["name"]
        themeMenu.Add(tName, MakeThemeSwitchHandler(tid))
        if (tid == Theme.ActivePresetId)
            themeMenu.Check(tName)
    }
    themeMenu.Add()
    styleMenu := Menu()
    for _, cOpt in [{id: "rounded", label: "Corners: Rounded (Win11)"}, {id: "subtle", label: "Corners: Subtle"}, {id: "sharp", label: "Corners: Sharp"}] {
        styleMenu.Add(cOpt.label, MakeThemeOptionHandler("corners", cOpt.id))
        if (Theme.Corners == cOpt.id)
            styleMenu.Check(cOpt.label)
    }
    styleMenu.Add()
    accentBorderLabel := "Accent Window Border"
    styleMenu.Add(accentBorderLabel, (*) => UpdateThemeOption("accentBorder", !Theme.AccentBorder))
    if Theme.AccentBorder
        styleMenu.Check(accentBorderLabel)
    styleMenu.Add()
    for _, oOpt in [{val: 255, label: "Opacity: Opaque (100%)"}, {val: 248, label: "Opacity: Sleek (97%)"}, {val: 237, label: "Opacity: Translucent (93%)"}] {
        styleMenu.Add(oOpt.label, MakeThemeOptionHandler("opacity", oOpt.val))
        if (Theme.WindowOpacity == oOpt.val)
            styleMenu.Check(oOpt.label)
    }
    themeMenu.Add("Window Style", styleMenu)
    layoutMenu.Add("Color Theme", themeMenu)
    layoutMenu.Add()

    focusLabel := "Focus Mode (DND)`tWin+Alt+G"
    layoutMenu.Add(focusLabel, (*) => FocusGuard.ToggleManualFocus())
    if FocusGuard.ManualFocusOn
        layoutMenu.Check(focusLabel)
    FocusGuard.OnFocusStateChange := (isOn) => (isOn ? layoutMenu.Check(focusLabel) : layoutMenu.Uncheck(focusLabel))

    diagMenu := Menu()
    diagMenu.Add("Hotkey Cheat Sheet`tWin+Alt+/", (*) => HotkeySheet.Toggle())
    diagMenu.Add("Usage Analytics...", (*) => UsageTracker.OpenDashboard())
    diagMenu.Add("Suggest an Unused Tool", (*) => UsageTracker.ShowUnusedToolNudge(true))
    nudgeLabel := "Daily Unused-Tool Tips"
    diagMenu.Add(nudgeLabel, (*) => UsageTracker.ToggleDailyNudge())
    if UsageTracker.NudgeEnabled
        diagMenu.Check(nudgeLabel)
    UsageTracker.OnNudgeToggle := (isOn) => (isOn ? diagMenu.Check(nudgeLabel) : diagMenu.Uncheck(nudgeLabel))
    diagMenu.Add()
    diagMenu.Add("Crash && Error Log...", (*) => Diagnostics.OpenErrorLogViewer())
    diagMenu.Add("Suite Health Check", (*) => Diagnostics.OpenHealthCheck())
    layoutMenu.Add("Diagnostics && Stats", diagMenu)

    layoutMenu.Add("Backup / Restore Setup...", (*) => BackupManager.OpenExportDialog())

    powerMenu := Menu()
    powerMenu.Add("Turn Off Monitors", (*) => PowerActions.TurnOffMonitors())
    powerMenu.Add("Lock Screen", (*) => PowerActions.LockScreen())
    powerMenu.Add("Empty Recycle Bin...", (*) => PowerActions.EmptyRecycleBin())
    powerMenu.Add("Sleep PC...", (*) => PowerActions.SleepPc())
    layoutMenu.Add("Power && System", powerMenu)

    layoutMenu.Add("Configure Command Palette...", (*) => PaletteConfig.Open())
    layoutMenu.Add("Reset Frequently Used Stats", (*) => CommandPalette.ClearUsageStats())
    tray.Add("Layouts && Appearance", layoutMenu)

    tray.Add()
    tray.Add("Open Suite in VS Code`tCtrl+Alt+E", (*) => OpenSuiteInVSCode())
    tray.Add("Reload Suite`tCtrl+Alt+R", (*) => SafeReload())
    tray.Add("Exit", (*) => ExitApp())
    tray.Default := "Command Palette`tCtrl+Alt+Space"
}

MakeThemeSwitchHandler(presetId) {
    return (*) => SwitchTheme(presetId)
}

MakeThemeOptionHandler(optKey, optVal) {
    return (*) => UpdateThemeOption(optKey, optVal)
}

SwitchTheme(presetId) {
    if !Theme.Presets.Has(presetId)
        return
    UpdateThemeOption("preset", presetId)
}

UpdateThemeOption(optKey, optVal) {
    Global LocalSettingsPath, ActiveProfile
    if (ActiveProfile == "work" && !WorkProfile.CanReload())
        return

    localCfg := Map()
    if FileExist(LocalSettingsPath) {
        try {
            loaded := Json.LoadFile(LocalSettingsPath)
            if (loaded is Map)
                localCfg := loaded
        }
    }
    if (!localCfg.Has("theme") || !(localCfg["theme"] is Map))
        localCfg["theme"] := Map()
    localCfg["theme"][optKey] := optVal

    try {
        Json.SaveFile(LocalSettingsPath, localCfg, 2)
        NotifyInternalFileWrite(LocalSettingsPath)
    } catch as err {
        Theme.ShowToast("Could not save theme setting: " err.Message, 2200, Theme.DANGER)
        return
    }
    Reload()
}

; Saves or clears profiles.<profile>.documentsDir in gitignored config\local.json (applied live without reload)
SaveLocalDocumentsDir(newDir) {
    Global LocalSettingsPath, ActiveProfile
    localCfg := Map()
    if FileExist(LocalSettingsPath) {
        try {
            loaded := Json.LoadFile(LocalSettingsPath)
            if (loaded is Map)
                localCfg := loaded
        }
    }
    if (!localCfg.Has("profiles") || !(localCfg["profiles"] is Map))
        localCfg["profiles"] := Map()
    if (!localCfg["profiles"].Has(ActiveProfile) || !(localCfg["profiles"][ActiveProfile] is Map))
        localCfg["profiles"][ActiveProfile] := Map()

    localCfg["profiles"][ActiveProfile]["documentsDir"] := newDir

    try {
        Json.SaveFile(LocalSettingsPath, localCfg, 2)
        NotifyInternalFileWrite(LocalSettingsPath)
    } catch as err {
        Theme.ShowToast("Could not save search folder: " err.Message, 2200, Theme.DANGER)
    }
}

MakeTrayPresetHandler(pid, menuObj) {
    return (itemName, *) => (
        FancyZones.SetPreset(pid, true, true),
        RefreshTrayPresetChecks(menuObj)
    )
}

RefreshTrayPresetChecks(menuObj) {
    for _, pid in FancyZones.PresetOrder {
        p := FancyZones.Presets[pid]
        if (pid == FancyZones.ActivePresetId)
            menuObj.Check(p.name)
        else
            menuObj.Uncheck(p.name)
    }
}

; ==============================================================================
; 6. AUTO-RELOAD FILE WATCHER
;    Watches .ahk source files and config/*.json; validates JSON before reload
;    and skips silent reloads while a Work Ticket Timer is running.
; ==============================================================================

StartAutoReloadWatcher() {
    Global WatchedFiles
    WatchedFiles := Map()
    SnapshotWatchedFiles()
    SetTimer(CheckSuiteUpdates, 1500)
}

SnapshotWatchedFiles() {
    Global SuiteDir, WatchedFiles
    files := [
        SuiteDir "\Main.ahk",
        SuiteDir "\config\settings.json",
        SuiteDir "\config\local.json",
        SuiteDir "\config\hotstrings\shared.json",
        SuiteDir "\config\hotstrings\work.json",
        SuiteDir "\config\hotstrings\local.json"
    ]
    for _, pattern in ["core\*.ahk", "modules\*.ahk", "profiles\*.ahk", "profiles\work\*.ahk"] {
        Loop Files, SuiteDir "\" pattern
            files.Push(A_LoopFileFullPath)
    }
    for _, f in files {
        if FileExist(f)
            WatchedFiles[f] := FileGetTime(f)
    }
}

; Called after internal JSON writes (preset switch / HotstringManager save) to avoid unnecessary reloads
NotifyInternalFileWrite(filePath) {
    Global WatchedFiles
    if (filePath != "" && FileExist(filePath))
        WatchedFiles[filePath] := FileGetTime(filePath)
}

CheckSuiteUpdates() {
    Global ActiveProfile, WatchedFiles, EditNotified
    for f, oldMod in WatchedFiles {
        if !FileExist(f)
            continue
        curMod := FileGetTime(f)
        if (curMod != oldMod) {
            WatchedFiles[f] := curMod

            ; Validate JSON before auto-reloading so a mid-edit typo never crashes the suite
            if (StrLower(SubStr(f, -5)) == ".json") {
                try {
                    Json.LoadFile(f)
                } catch as err {
                    SplitPath(f, &fname)
                    Theme.ShowToast("JSON error in " fname " — fix before reload", 2600, Theme.DANGER)
                    return
                }
            }

            if (ActiveProfile == "work" && WorkProfile.IsTiming) {
                if !EditNotified {
                    EditNotified := true
                    Theme.ShowToast("Suite/config updated — press Ctrl+Alt+R after Ticket Timer stops", 2600, Theme.WARNING)
                }
                return
            }
            Reload()
            return
        }
    }
}

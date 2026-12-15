#Requires AutoHotkey v2.0

; ==============================================================================
; modules/BackupManager.ahk — 1-Click Local Setup Backup & Restore (ZIP)
;
; Sections:
;   1. Whitelisted Local File Sets (Settings, State, Work PII)
;   2. ZIP Export / Inspect / Safe Whitelisted Restore Engine
;   3. Export & Restore GUIs
; ==============================================================================

class BackupManager {
    ; --- 1. WHITELISTED LOCAL FILES ---
    static SuiteDir := ""
    static OnRequestReload := 0
    static SettingsFiles := [
        "config\local.json",
        "config\hotstrings\local.json",
        "config\hotstrings_local.json"
    ]
    static StateFiles := [
        "config\workspaces.json",
        "config\quick_notes.json",
        "config\usage_stats.json",
        "config\palette_usage.json",
        "config\error_log.json"
    ]
    static WorkPiiFiles := [
        "config\scratchpad_history.json",
        "config\followup_queue.json",
        "config\career_log.json"
    ]

    static _Gui        := 0
    static _ChkSet     := 0
    static _ChkState   := 0
    static _ChkPii     := 0
    static _FolderCtrl := 0
    static _PreviewCtrl := 0
    static _StatusCtrl := 0

    static Init(suiteDir) {
        this.SuiteDir := RTrim(String(suiteDir), "\")

        CommandPalette.RegisterCommand(
            "Backup: Export Local Setup (.zip)...",
            (*) => this.OpenExportDialog(),
            "Suite & Settings / Suite Tools",
            "",
            "Bundle local overrides, workspaces, hotstrings, notes & stats into a portable ZIP"
        )
        CommandPalette.RegisterCommand(
            "Backup: Restore Local Setup from ZIP...",
            (*) => this.OpenRestoreDialog(),
            "Suite & Settings / Suite Tools",
            "",
            "Safely restore whitelisted config/*.json local files from a backup ZIP"
        )
    }

    static GetAllWhitelistedMap() {
        m := Map()
        for _, grp in [this.SettingsFiles, this.StateFiles, this.WorkPiiFiles] {
            for _, rel in grp
                m[StrLower(StrReplace(rel, "\", "/"))] := rel
        }
        return m
    }

    static CollectBackupFiles(includeSettings := true, includeState := true, includeWorkPii := false, baseDir := "") {
        root := (baseDir != "") ? RTrim(String(baseDir), "\") : this.SuiteDir
        candidates := []
        if includeSettings {
            for _, r in this.SettingsFiles
                candidates.Push(r)
        }
        if includeState {
            for _, r in this.StateFiles
                candidates.Push(r)
        }
        if includeWorkPii {
            for _, r in this.WorkPiiFiles
                candidates.Push(r)
        }

        found := []
        for _, rel in candidates {
            full := root "\" rel
            if FileExist(full) {
                sz := 0
                try sz := FileGetSize(full)
                found.Push({relPath: rel, fullPath: full, size: sz})
            }
        }
        return found
    }

    ; --- 2. ZIP EXPORT, INSPECT & WHITELISTED RESTORE ENGINE ---

    static ExportBackupZip(destZipPath, fileList) {
        if (fileList.Length == 0)
            return false

        SplitPath(destZipPath, , &destDir)
        if (destDir != "" && !DirExist(destDir))
            DirCreate(destDir)
        try FileDelete(destZipPath)

        manifest := []
        for _, item in fileList
            manifest.Push(Map("rel", StrReplace(item.relPath, "\", "/"), "full", item.fullPath))
        manifestPath := A_Temp "\ahk_backup_manifest_" A_TickCount ".json"
        Json.SaveFile(manifestPath, manifest, 2)

        safeManifest := StrReplace(manifestPath, "'", "''")
        safeZip      := StrReplace(destZipPath, "'", "''")
        ps := "Add-Type -AssemblyName System.IO.Compression`n"
            . "Add-Type -AssemblyName System.IO.Compression.FileSystem`n"
            . "$items = Get-Content '" safeManifest "' -Raw -Encoding UTF8 | ConvertFrom-Json`n"
            . "$zip = [System.IO.Compression.ZipFile]::Open('" safeZip "', [System.IO.Compression.ZipArchiveMode]::Create)`n"
            . "try {`n"
            . "  foreach ($it in $items) {`n"
            . "    if (Test-Path $it.full) { [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $it.full, $it.rel, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null }`n"
            . "  }`n"
            . "} finally { $zip.Dispose() }`n"

        rc := RunWait("powershell.exe -NoProfile -WindowStyle Hidden -EncodedCommand " this._EncodeUtf16Base64(ps), , "Hide")
        try FileDelete(manifestPath)
        return (rc == 0 && FileExist(destZipPath))
    }

    static InspectBackupZip(zipPath) {
        entries := []
        if !FileExist(zipPath)
            return entries

        outFile := A_Temp "\ahk_zip_inspect_" A_TickCount ".txt"
        try FileDelete(outFile)
        safeZip := StrReplace(zipPath, "'", "''")
        safeOut := StrReplace(outFile, "'", "''")

        ps := "Add-Type -AssemblyName System.IO.Compression`n"
            . "Add-Type -AssemblyName System.IO.Compression.FileSystem`n"
            . "$zip = [System.IO.Compression.ZipFile]::OpenRead('" safeZip "')`n"
            . "try {`n"
            . "  $names = $zip.Entries | ForEach-Object { $_.FullName }`n"
            . "  [System.IO.File]::WriteAllLines('" safeOut "', $names, (New-Object System.Text.UTF8Encoding($false)))`n"
            . "} finally { $zip.Dispose() }`n"

        RunWait("powershell.exe -NoProfile -WindowStyle Hidden -EncodedCommand " this._EncodeUtf16Base64(ps), , "Hide")

        whitelist := this.GetAllWhitelistedMap()
        if FileExist(outFile) {
            raw := ""
            try raw := FileRead(outFile, "UTF-8")
            try FileDelete(outFile)
            for _, line in StrSplit(StrReplace(raw, "`r`n", "`n"), "`n") {
                k := StrLower(Trim(StrReplace(line, "\", "/")))
                if whitelist.Has(k)
                    entries.Push(whitelist[k])
            }
        }
        return entries
    }

    static RestoreBackupZip(zipPath, targetSuiteDir := "") {
        root := (targetSuiteDir != "") ? RTrim(String(targetSuiteDir), "\") : this.SuiteDir
        if (!FileExist(zipPath) || root == "")
            return 0

        whitelist := this.GetAllWhitelistedMap()
        manifest := []
        for k, rel in whitelist
            manifest.Push(Map("key", k, "dest", root "\" rel))

        manifestPath := A_Temp "\ahk_restore_map_" A_TickCount ".json"
        cntFile      := A_Temp "\ahk_restore_cnt_" A_TickCount ".txt"
        Json.SaveFile(manifestPath, manifest, 2)
        try FileDelete(cntFile)

        safeZip      := StrReplace(zipPath, "'", "''")
        safeManifest := StrReplace(manifestPath, "'", "''")
        safeCnt      := StrReplace(cntFile, "'", "''")

        ps := "Add-Type -AssemblyName System.IO.Compression`n"
            . "Add-Type -AssemblyName System.IO.Compression.FileSystem`n"
            . "$mapList = Get-Content '" safeManifest "' -Raw -Encoding UTF8 | ConvertFrom-Json`n"
            . "$allow = @{}; foreach ($m in $mapList) { $allow[$m.key] = $m.dest }`n"
            . "$cnt = 0`n"
            . "$zip = [System.IO.Compression.ZipFile]::OpenRead('" safeZip "')`n"
            . "try {`n"
            . "  foreach ($e in $zip.Entries) {`n"
            . "    $k = $e.FullName.Replace('\','/').ToLowerInvariant()`n"
            . "    if ($allow.ContainsKey($k)) {`n"
            . "      $dest = $allow[$k]`n"
            . "      $dir = [System.IO.Path]::GetDirectoryName($dest)`n"
            . "      if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }`n"
            . "      [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dest, $true)`n"
            . "      $cnt++`n"
            . "    }`n"
            . "  }`n"
            . "} finally { $zip.Dispose() }`n"
            . "[System.IO.File]::WriteAllText('" safeCnt "', [string]$cnt)`n"

        RunWait("powershell.exe -NoProfile -WindowStyle Hidden -EncodedCommand " this._EncodeUtf16Base64(ps), , "Hide")
        restored := 0
        if FileExist(cntFile) {
            try restored := Integer(Trim(FileRead(cntFile, "UTF-8")))
            try FileDelete(cntFile)
        }
        try FileDelete(manifestPath)
        return restored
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

    ; --- 3. EXPORT & RESTORE GUIS ---

    static OpenExportDialog(*) {
        try UsageTracker.Record("CMD", "Backup: Export Local Setup (.zip)...")
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }

        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — Export Local Setup Backup")
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w520", "Export Local Setup Backup (.zip)")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+4 w520", "Bundles gitignored local configs so moving PCs or fresh installs take seconds.")

        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        this._ChkSet   := g.Add("CheckBox", "xm y+12 Checked", "Local overrides & local hotstrings (local.json, hotstrings/local.json)")
        this._ChkState := g.Add("CheckBox", "xm y+6 Checked",  "Workspace layouts, Quick Notes, Usage Stats & Crash Log")
        this._ChkPii   := g.Add("CheckBox", "xm y+6",          "Include Work Support Data (scratchpad_history, followup_queue, career_log)")

        g.SetFont("s9 Bold c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+12 w520", "Destination Folder:")
        g.SetFont("s9 c" Theme.TEXT, "Segoe UI")
        this._FolderCtrl := g.Add("Edit", "xm y+4 w420 h25 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", A_Desktop)
        browseBtn := g.Add("Button", "x+8 yp-1 w92 h27", "Browse...")

        this._StatusCtrl := g.Add("Text", "xm y+10 w520 c" Theme.TEXT_MUTED, "")
        g.SetFont("s9 c" Theme.TEXT_SOFT, "Consolas")
        this._PreviewCtrl := g.Add("Edit", "xm y+4 w520 h130 +ReadOnly +Multi +VScroll Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200")

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        exportBtn := g.Add("Button", "xm y+12 w140 h30 Default", "Create Backup ZIP")
        closeBtn  := g.Add("Button", "x+300 yp w80 h30", "Close")

        this._Gui := g

        this._ChkSet.OnEvent("Click",   (*) => this._RefreshExportPreview())
        this._ChkState.OnEvent("Click", (*) => this._RefreshExportPreview())
        this._ChkPii.OnEvent("Click",   (*) => this._RefreshExportPreview())
        browseBtn.OnEvent("Click",      (*) => this._PickExportFolder())
        exportBtn.OnEvent("Click",      (*) => this._DoExport())
        closeBtn.OnEvent("Click",       (*) => this._CloseExportGui())
        g.OnEvent("Escape",             (*) => this._CloseExportGui())
        g.OnEvent("Close",              (*) => this._CloseExportGui())

        this._RefreshExportPreview()
        g.Show("Center")
    }

    static _CloseExportGui() {
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
    }

    static _PickExportFolder() {
        chosen := DirSelect("*" this._FolderCtrl.Value, 3, "Select Backup Destination Folder")
        if (chosen != "")
            this._FolderCtrl.Value := chosen
    }

    static _RefreshExportPreview() {
        files := this.CollectBackupFiles(!!this._ChkSet.Value, !!this._ChkState.Value, !!this._ChkPii.Value)
        totalBytes := 0
        lines := ""
        for _, f in files {
            totalBytes += f.size
            kb := Round(f.size / 1024, 1)
            lines .= f.relPath "   (" kb " KB)`r`n"
        }
        this._StatusCtrl.Value := files.Length " existing file(s) • " Round(totalBytes / 1024, 1) " KB total"
        this._PreviewCtrl.Value := (lines != "") ? RTrim(lines, "`r`n") : "(No local config files exist yet for the checked groups)"
    }

    static _DoExport() {
        files := this.CollectBackupFiles(!!this._ChkSet.Value, !!this._ChkState.Value, !!this._ChkPii.Value)
        if (files.Length == 0) {
            Theme.ShowToast("No files found to back up", 1600, Theme.WARNING)
            return
        }
        destDir := RTrim(Trim(this._FolderCtrl.Value), "\")
        if (destDir == "")
            destDir := A_Desktop
        zipPath := destDir "\AHK-Command-Suite-Backup_" FormatTime(, "yyyy-MM-dd_HHmm") ".zip"

        if this.ExportBackupZip(zipPath, files) {
            this._CloseExportGui()
            Theme.ShowToast("Backup created (" files.Length " files)", 2000, Theme.SUCCESS)
            try Run('explorer.exe /select,"' zipPath '"')
        } else {
            Theme.ShowToast("Backup ZIP creation failed", 2000, Theme.DANGER)
        }
    }

    static OpenRestoreDialog(*) {
        try UsageTracker.Record("CMD", "Backup: Restore Local Setup from ZIP...")
        zipPath := FileSelect(3, A_Desktop, "Select AHK Command Suite Backup ZIP", "ZIP Archives (*.zip)")
        if (zipPath == "")
            return

        entries := this.InspectBackupZip(zipPath)
        if (entries.Length == 0) {
            MsgBox("No whitelisted config/*.json local backup files were found in:`n" zipPath, "Restore Local Setup", "Icon! 4096")
            return
        }

        listStr := ""
        for _, rel in entries
            listStr .= "  • " rel "`n"

        res := MsgBox(
            "Restore " entries.Length " local file(s) into " this.SuiteDir "?`n`n" listStr "`nExisting local files with matching names will be overwritten.",
            "Confirm Local Setup Restore",
            "YesNo Icon? 4096"
        )
        if (res != "Yes")
            return

        cnt := this.RestoreBackupZip(zipPath)
        if (cnt > 0) {
            rl := MsgBox("Restored " cnt " file(s).`n`nReload AHK Command Suite now to apply restored settings?", "Restore Complete", "YesNo Iconi 4096")
            if (rl == "Yes" && IsObject(this.OnRequestReload))
                this.OnRequestReload.Call()
        } else {
            Theme.ShowToast("Restore failed or 0 files extracted", 2000, Theme.DANGER)
        }
    }
}

#Requires AutoHotkey v2.0

; ==============================================================================
; modules/RecentFiles.ahk — Recent Downloads, Desktop & Screenshots Grabber (&)
;
; Sections:
;   1. Initialization & Command Palette Integration (Win+Alt+R / '&')
;   2. Multi-Folder Collector (Downloads, Desktop, Screenshots + OneDrive paths)
;   3. Sorting & Human-Friendly Age/Size Formatting
; ==============================================================================

class RecentFiles {
    ; --- 1. INITIALIZATION ---
    static ExtraDirs := []

    static Init(extraDirs := "") {
        this.ExtraDirs := []
        if (extraDirs is Array) {
            for _, d in extraDirs {
                expanded := RTrim(Theme.ExpandEnvVars(Trim(String(d))), "\")
                if (expanded != "")
                    this.ExtraDirs.Push(expanded)
            }
        }

        Hotkey("#!r", (*) => this.OpenInPalette())

        CommandPalette.RegisterCommand(
            "Recent Files: Downloads, Desktop & Screenshots (&)",
            (*) => this.OpenInPalette(),
            "Clipboard, Files & Text / Documents Search (%)",
            "Win+Alt+R",
            "List newest files across Downloads, Desktop & Screenshots (Enter open, Ctrl+Enter copy path, Alt+Enter Explorer)"
        )
    }

    static OpenInPalette(*) {
        try UsageTracker.Record("CMD", "Recent Files: Downloads, Desktop & Screenshots (&)")
        CommandPalette.Open("&")
    }

    ; --- 2. MULTI-FOLDER COLLECTOR ---

    static GetSourceFolders(extraList := "") {
        candidates := []
        userProf := RTrim(EnvGet("USERPROFILE"), "\")

        if (userProf != "")
            candidates.Push({label: "Downloads", dir: userProf "\Downloads"})
        if (A_Desktop != "")
            candidates.Push({label: "Desktop", dir: RTrim(A_Desktop, "\")})

        ; Check local Pictures\Screenshots + OneDrive redirected Screenshots folders
        ssRoots := [userProf, EnvGet("OneDrive"), EnvGet("OneDriveCommercial"), EnvGet("OneDriveConsumer")]
        for _, root in ssRoots {
            r := RTrim(root, "\")
            if (r != "")
                candidates.Push({label: "Screenshots", dir: r "\Pictures\Screenshots"})
        }

        for _, ex in this.ExtraDirs
            candidates.Push({label: "Custom", dir: ex})

        if (extraList is Array) {
            for _, ex in extraList {
                if (ex is Object && ex.HasProp("dir"))
                    candidates.Push({label: ex.HasProp("label") ? ex.label : "Folder", dir: RTrim(String(ex.dir), "\")})
                else if (ex != "")
                    candidates.Push({label: "Folder", dir: RTrim(String(ex), "\")})
            }
        }

        seen := Map()
        out := []
        for _, item in candidates {
            d := RTrim(item.dir, "\")
            if (d == "" || !DirExist(d))
                continue
            k := StrLower(d)
            if seen.Has(k)
                continue
            seen[k] := true
            out.Push({label: item.label, dir: d})
        }
        return out
    }

    static CollectRecentFiles(maxItems := 100, sourceFolders := "") {
        folders := (sourceFolders is Array) ? this._NormalizeSourceList(sourceFolders) : this.GetSourceFolders()
        files := []

        for _, src in folders {
            cleanDir := RTrim(src.dir, "\")
            if !DirExist(cleanDir)
                continue
            Loop Files, cleanDir "\*", "F" {
                if InStr(A_LoopFileAttrib, "H") || InStr(A_LoopFileAttrib, "S")
                    continue
                lowerName := StrLower(A_LoopFileName)
                if (lowerName == "desktop.ini" || lowerName == "thumbs.db")
                    continue
                if RegExMatch(lowerName, "\.(tmp|crdownload|part|opdownload)$")
                    continue

                files.Push({
                    name:        A_LoopFileName,
                    lowerName:   lowerName,
                    sourceLabel: src.label,
                    fullPath:    A_LoopFileFullPath,
                    modTime:     A_LoopFileTimeModified,
                    sizeBytes:   A_LoopFileSize,
                    sizeText:    this.FormatFileSize(A_LoopFileSize),
                    ageText:     this.FormatRelativeAge(A_LoopFileTimeModified)
                })
            }
        }

        if (files.Length > 1)
            this._SortByModifiedDesc(files, 1, files.Length)

        if (maxItems > 0 && files.Length > maxItems) {
            trimmed := []
            Loop maxItems
                trimmed.Push(files[A_Index])
            return trimmed
        }
        return files
    }

    static _NormalizeSourceList(arr) {
        out := []
        for _, x in arr {
            if (x is Object && x.HasProp("dir"))
                out.Push({label: x.HasProp("label") ? x.label : "Folder", dir: RTrim(String(x.dir), "\")})
            else
                out.Push({label: "Folder", dir: RTrim(String(x), "\")})
        }
        return out
    }

    ; --- 3. SORTING & FORMATTING ---

    static _SortByModifiedDesc(arr, left, right) {
        if (left >= right)
            return
        pivot := arr[(left + right) // 2].modTime
        i := left
        j := right
        while (i <= j) {
            while (StrCompare(arr[i].modTime, pivot) > 0)
                i++
            while (StrCompare(arr[j].modTime, pivot) < 0)
                j--
            if (i <= j) {
                tmp := arr[i]
                arr[i] := arr[j]
                arr[j] := tmp
                i++
                j--
            }
        }
        if (left < j)
            this._SortByModifiedDesc(arr, left, j)
        if (i < right)
            this._SortByModifiedDesc(arr, i, right)
    }

    static FormatFileSize(bytes) {
        if (bytes >= 1048576)
            return Round(bytes / 1048576, 1) " MB"
        if (bytes >= 1024)
            return Round(bytes / 1024, 0) " KB"
        return bytes " B"
    }

    static FormatRelativeAge(modTs) {
        try {
            secs := DateDiff(A_Now, modTs, "Seconds")
            if (secs < 60)
                return "just now"
            if (secs < 3600)
                return (secs // 60) "m ago"
            if (secs < 86400)
                return (secs // 3600) "h ago"
            days := secs // 86400
            if (days == 1)
                return "Yesterday"
            if (days < 7)
                return days "d ago"
            return FormatTime(modTs, "yyyy-MM-dd")
        }
        return ""
    }
}

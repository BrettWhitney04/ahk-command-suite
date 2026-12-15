#Requires AutoHotkey v2.0

; ==============================================================================
; modules/HotstringEngine.ahk — JSON Hotstring Loader (:X: + ClipboardAll Paste),
;                               Business-Day Math & Zero-Install GitHub Sync
; ==============================================================================

class HotstringEngine {
    static Entries       := []      ; Array of normalized entry objects
    static ByTrigger     := Map()   ; Lowercase trigger -> entry object
    static CycleIndices  := Map()   ; Lowercase trigger -> 1-based next index
    static LoadedFiles   := []      ; Array of {label, path, repoRelPath}
    static ActiveProfile := "home"
    static RepoUrl       := "https://github.com/BrettWhitney04/ahk-command-suite"
    static SharedPath    := ""
    static WorkPath      := ""
    static LocalPath     := ""
    static IsPasting            := false ; Guard read by ClipboardHistory to ignore automated pastes
    static IgnoreClipboardUntil := 0     ; Tick threshold after PasteText() finishes restoring clipboard
    static _HotIfCond          := (*) => !FocusGuard.ShouldSuppressHotstrings()

    static Init(activeProfile, sharedJsonPath, workJsonPath := "", localJsonPath := "", repoUrl := "") {
        this.Entries := []
        this.ByTrigger := Map()
        this.CycleIndices := Map()
        this.LoadedFiles := []
        this.ActiveProfile := activeProfile
        this.SharedPath := sharedJsonPath
        this.WorkPath := workJsonPath
        this.LocalPath := localJsonPath
        if (repoUrl != "")
            this.RepoUrl := RTrim(repoUrl, "/")

        if (sharedJsonPath != "") {
            this.LoadedFiles.Push({label: "Shared (hotstrings/shared.json)", path: sharedJsonPath, repoRelPath: "config/hotstrings/shared.json"})
            if FileExist(sharedJsonPath)
                this._LoadJsonFile(sharedJsonPath, "Shared")
        }

        if (workJsonPath != "") {
            this.LoadedFiles.Push({label: "Work (hotstrings/work.json)", path: workJsonPath, repoRelPath: "config/hotstrings/work.json"})
            if (activeProfile == "work" && FileExist(workJsonPath))
                this._LoadJsonFile(workJsonPath, "Work")
        }

        if (localJsonPath != "") {
            this.LoadedFiles.Push({label: "Local Only (hotstrings/local.json)", path: localJsonPath, repoRelPath: ""})
            if FileExist(localJsonPath)
                this._LoadJsonFile(localJsonPath, "Local")
        }

        Hotkey("^!a", (*) => HotstringManager.Open())
        CommandPalette.RegisterCommand(
            "Hotstrings: Sync to GitHub (Browser)",
            (*) => this.SyncToGitHubBrowser(),
            "Suite & Settings / Suite Tools",
            "",
            "Merge local hotstrings if any, copy JSON, and open GitHub web editor (zero installs)"
        )
    }

    static OpenGenerator(*) {
        HotstringManager.Open()
    }

    static _LoadJsonFile(filePath, sourceLabel) {
        try {
            data := Json.LoadFile(filePath)
        } catch as err {
            Theme.ShowToast("Hotstring JSON error: " err.Message, 3000, Theme.DANGER)
            return
        }

        if !(data is Map) || !data.Has("hotstrings") || !(data["hotstrings"] is Array)
            return

        for _, raw in data["hotstrings"] {
            if !(raw is Map) || !raw.Has("trigger")
                continue
            entry := this._NormalizeEntry(raw, filePath, sourceLabel)
            this._RegisterEntry(entry)
        }
    }

    static _NormalizeEntry(raw, sourceFile, sourceLabel) {
        trigger := String(raw["trigger"])
        options := raw.Has("options") ? String(raw["options"]) : ""
        category := raw.Has("category") ? String(raw["category"]) : "General"
        description := raw.Has("description") ? String(raw["description"]) : ""
        entryType := raw.Has("type") ? String(raw["type"]) : "text"
        text := raw.Has("text") ? String(raw["text"]) : ""
        variants := (raw.Has("variants") && raw["variants"] is Array) ? raw["variants"] : []

        if (description == "") {
            previewSrc := (entryType == "cycle" && variants.Length) ? String(variants[1]) : text
            clean := RegExReplace(previewSrc, "[\r\n]+", " ")
            description := SubStr(clean, 1, 52) (StrLen(clean) > 52 ? "..." : "")
        }

        return {
            trigger: trigger,
            options: options,
            category: category,
            description: description,
            type: entryType,
            text: text,
            variants: variants,
            sourceFile: sourceFile,
            sourceLabel: sourceLabel
        }
    }

    static _RegisterEntry(entry) {
        key := StrLower(entry.trigger)

        ; Build :X: hotstring options — explicitly pass '*' or '*0' so toggling Immediate OFF sticks live
        cleanOpts := StrReplace(StrReplace(entry.options, "X", ""), "x", "")
        hasStar := InStr(cleanOpts, "*") > 0
        cleanOpts := StrReplace(StrReplace(cleanOpts, "*0", ""), "*", "")
        starOpt := hasStar ? "*" : "*0"
        hsSpec := ":" starOpt cleanOpts "X:" entry.trigger

        if this.ByTrigger.Has(key) {
            for idx, existing in this.Entries {
                if (StrLower(existing.trigger) == key) {
                    this.Entries[idx] := entry
                    break
                }
            }
        } else {
            this.Entries.Push(entry)
        }
        this.ByTrigger[key] := entry

        fn := this._MakeCallback(entry)
        HotIf(this._HotIfCond)
        try {
            Hotstring(hsSpec, fn, "On")
        } catch as err {
            Theme.ShowToast("Failed to register '" entry.trigger "': " err.Message, 2500, Theme.DANGER)
        }
        HotIf()
    }

    static _UnregisterTrigger(trigger, options := "") {
        key := StrLower(trigger)
        if this.ByTrigger.Has(key) {
            existing := this.ByTrigger[key]
            if (options == "")
                options := existing.options
            this.ByTrigger.Delete(key)
        }
        if this.CycleIndices.Has(key)
            this.CycleIndices.Delete(key)

        for idx, item in this.Entries {
            if (StrLower(item.trigger) == key) {
                this.Entries.RemoveAt(idx)
                break
            }
        }

        cleanOpts := StrReplace(StrReplace(options, "X", ""), "x", "")
        hsSpec := ":" cleanOpts "X:" trigger
        HotIf(this._HotIfCond)
        try Hotstring(hsSpec, "Off")
        HotIf()
    }

    static _MakeCallback(entry) {
        return (*) => this.ExecuteEntry(entry)
    }

    static ExecuteEntry(entry, copyOnly := false) {
        try UsageTracker.Record("HS", entry.trigger)
        textToPaste := this.ResolveText(entry)
        if (textToPaste == "") {
            Theme.ShowToast("Hotstring '" entry.trigger "' resolved empty", 1600, Theme.WARNING)
            return
        }

        ; If the resolved text contains {{prompt:Field}} placeholders, show a quick fill-in-the-blank dialog
        if RegExMatch(textToPaste, "i)\{\{prompt:[^}]+\}\}") {
            this._PromptAndOutput(entry, textToPaste, copyOnly)
            return
        }

        if copyOnly {
            A_Clipboard := textToPaste
            Theme.ShowToast("Copied: " entry.trigger, 1400, Theme.SUCCESS)
        } else {
            this.PasteText(textToPaste)
        }
    }

    static _PromptAndOutput(entry, templateText, copyOnly := false) {
        try prevHwnd := WinGetID("A")
        catch
            prevHwnd := 0

        ; Collect unique prompt fields in order of appearance: {{prompt:Label}} or {{prompt:Label|Default}}
        fields := []
        seen := Map()
        pos := 1
        while RegExMatch(templateText, "i)\{\{prompt:([^}|]+)(?:\|([^}]*))?\}\}", &m, pos) {
            label := Trim(m[1])
            defVal := m[2]
            key := StrLower(label)
            if !seen.Has(key) {
                seen[key] := true
                fields.Push({label: label, defaultVal: defVal, key: key})
            }
            pos := m.Pos + m.Len
        }

        if (fields.Length == 0)
            return

        g := Theme.CreateGui("+AlwaysOnTop +ToolWindow", "Fill Template: " entry.trigger)
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s11 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "w380", "Fill In Template  •  " entry.trigger)
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "xm y+2 w380", entry.description)

        edits := []
        for idx, f in fields {
            yOpt := (idx == 1) ? "xm y+12" : "xm y+8"
            g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
            g.Add("Text", yOpt, f.label ":")
            g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
            ed := g.Add("Edit", "xm y+3 w380 +Tabstop Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", f.defaultVal)
            edits.Push({field: f, ctrl: ed})
        }

        okLabel := copyOnly ? "Copy Filled Text" : "Paste Template"
        okBtn     := g.Add("Button", "xm y+14 w185 h30 Default", okLabel)
        cancelBtn := g.Add("Button", "x+10 yp w185 h30 -Tabstop", "Cancel")

        okBtn.OnEvent("Click",     (*) => SubmitPrompt())
        cancelBtn.OnEvent("Click", (*) => g.Destroy())
        g.OnEvent("Escape",        (*) => g.Destroy())
        g.OnEvent("Close",         (*) => g.Destroy())

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        px := mL + ((mR - mL - gw) // 2)
        py := mT + Max(40, ((mB - mT - gh) // 3))
        g.Show("x" px " y" py)
        edits[1].ctrl.Focus()
        ; Highlight default text if present so typing replaces it immediately
        if (fields[1].defaultVal != "")
            SendMessage(0xB1, 0, -1, edits[1].ctrl.Hwnd)

        SubmitPrompt() {
            values := Map()
            for _, item in edits
                values[item.field.key] := item.ctrl.Value
            g.Destroy()

            finalText := this.ApplyPromptValues(templateText, values)

            if copyOnly {
                A_Clipboard := finalText
                Theme.ShowToast("Copied filled template: " entry.trigger, 1500, Theme.SUCCESS)
                return
            }

            if (prevHwnd && WinExist("ahk_id " prevHwnd)) {
                try {
                    WinActivate("ahk_id " prevHwnd)
                    WinWaitActive("ahk_id " prevHwnd, , 0.5)
                    Sleep(60)
                }
            }
            this.PasteText(finalText)
        }
    }

    static ApplyPromptValues(templateText, valuesMap) {
        out := templateText
        while RegExMatch(out, "i)\{\{prompt:([^}|]+)(?:\|[^}]*)?\}\}", &m) {
            key := StrLower(Trim(m[1]))
            rep := valuesMap.Has(key) ? String(valuesMap[key]) : ""
            out := StrReplace(out, m[0], rep)
        }
        return out
    }

    static ResolveText(entry) {
        if (entry.type == "cycle" && entry.variants.Length > 0) {
            key := StrLower(entry.trigger)
            idx := this.CycleIndices.Has(key) ? this.CycleIndices[key] : 1
            if (idx > entry.variants.Length)
                idx := 1
            chosen := String(entry.variants[idx])
            this.CycleIndices[key] := (idx >= entry.variants.Length) ? 1 : idx + 1
            return chosen
        }

        out := entry.text
        if (entry.type == "template" || InStr(out, "{{date") || InStr(out, "{{clipboard}}")) {
            ; Only touch A_Clipboard when {{clipboard}} is actually used (avoids extra clipboard lock on date hotstrings)
            if InStr(out, "{{clipboard}}") {
                clipText := Trim(A_Clipboard, " `t`r`n")
                out := StrReplace(out, "{{clipboard}}", clipText)
            }

            ; Resolve {{date:FORMAT}}, {{date+7d:FORMAT}}, {{date+5bd:FORMAT}} (preserving native platform tokens)
            while RegExMatch(out, "i)\{\{date(?:([+-]\d+)(bd|d))?:([^}]+)\}\}", &m) {
                offsetStr := m[1]
                unit := StrLower(m[2])
                fmt := Trim(m[3])
                targetTs := A_Now
                if (offsetStr != "") {
                    offset := Integer(offsetStr)
                    if (unit == "bd")
                        targetTs := this._AddBusinessDays(targetTs, offset)
                    else
                        targetTs := DateAdd(targetTs, offset, "Days")
                }
                out := StrReplace(out, m[0], FormatTime(targetTs, fmt))
            }
        }
        return out
    }

    static _AddBusinessDays(baseTs, businessDays) {
        ts := baseTs
        step := (businessDays >= 0) ? 1 : -1
        remaining := Abs(businessDays)
        while (remaining > 0) {
            ts := DateAdd(ts, step, "Days")
            wday := Integer(FormatTime(ts, "WDay")) ; 1 = Sunday, 7 = Saturday
            if (wday != 1 && wday != 7)
                remaining--
        }
        return ts
    }

    static GetPreviewText(entry) {
        if (entry.type == "cycle" && entry.variants.Length > 0) {
            out := "Cycles through " entry.variants.Length " variants:`r`n"
            for idx, v in entry.variants
                out .= idx ". " v "`r`n"
            return RTrim(out, "`r`n")
        }
        return StrReplace(entry.text, "`n", "`r`n")
    }

    ; Clipboard-safe paste helper using ClipboardAll() save/paste/restore
    static PasteText(text) {
        ; Let the target app finish processing hotstring backspaces & key releases (important for '*' immediate triggers)
        Sleep(40)
        KeyWait("Shift", "T0.2")

        this.IsPasting := true
        try {
            saved := ClipboardAll()
            A_Clipboard := ""
            Loop 30 {
                if (A_Clipboard == "")
                    break
                Sleep(10)
            }

            A_Clipboard := text
            if ClipWait(1, 0) { ; 0 = wait specifically for text on clipboard
                Sleep(40)       ; Let Windows 11 Clipboard History (Win+V) finish its hook before pasting
                SendInput("{Shift up}^v")
                Sleep(280)      ; Give WinUI3 Notepad / Electron apps time to consume the paste before restoring
            } else {
                Theme.ShowToast("Error: Clipboard timeout", 1800, Theme.DANGER)
            }
            A_Clipboard := saved
        } finally {
            this.IgnoreClipboardUntil := A_TickCount + 350
            this.IsPasting := false
        }
    }

    static GetCategories() {
        seen := Map()
        cats := []
        for _, entry in this.Entries {
            if !seen.Has(entry.category) {
                seen[entry.category] := true
                cats.Push(entry.category)
            }
        }
        if (cats.Length == 0)
            cats.Push("General")
        return cats
    }

    static SyncToGitHubBrowser(targetFilePath := "") {
        if (targetFilePath == "" || targetFilePath == this.LocalPath)
            targetFilePath := (this.ActiveProfile == "work" && this.WorkPath != "") ? this.WorkPath : this.SharedPath

        if (targetFilePath == "" || !FileExist(targetFilePath)) {
            Theme.ShowToast("Target hotstrings JSON not found", 1800, Theme.DANGER)
            return
        }

        ; If hotstrings/local.json has entries, offer to merge them into target JSON first
        if (this.LocalPath != "" && FileExist(this.LocalPath)) {
            try {
                localData := Json.LoadFile(this.LocalPath)
                if (localData is Map && localData.Has("hotstrings") && localData["hotstrings"] is Array && localData["hotstrings"].Length > 0) {
                    SplitPath(targetFilePath, &targetName)
                    res := MsgBox(
                        "You have " localData["hotstrings"].Length " entry/entries in hotstrings/local.json.`n`nMerge them into " targetName " before copying to GitHub?",
                        "Merge Local Hotstrings",
                        "YesNoCancel Icon? 4096"
                    )
                    if (res == "Cancel")
                        return
                    if (res == "Yes") {
                        merged := this._MergeLocalIntoFile(this.LocalPath, targetFilePath)
                        Theme.ShowToast("Merged " merged " local hotstring(s) into " targetName, 1600, Theme.SUCCESS)
                    }
                }
            }
        }

        try {
            rawJson := FileRead(targetFilePath, "UTF-8")
            A_Clipboard := rawJson
            relPath := (targetFilePath == this.WorkPath)
                ? "config/hotstrings/work.json"
                : "config/hotstrings/shared.json"
            editUrl := this.RepoUrl "/edit/main/" relPath
            Run(editUrl)
            Theme.ShowToast("JSON copied! In GitHub: Ctrl+A → Ctrl+V → Commit", 3200, Theme.ACCENT)
        } catch as err {
            Theme.ShowToast("GitHub sync failed: " err.Message, 2200, Theme.DANGER)
        }
    }

    static _MergeLocalIntoFile(localPath, targetPath) {
        localData := Json.LoadFile(localPath)
        targetData := Json.LoadFile(targetPath)
        localArr := localData["hotstrings"]
        targetArr := targetData["hotstrings"]

        mergedCount := 0
        for _, lItem in localArr {
            if !(lItem is Map) || !lItem.Has("trigger")
                continue
            lTrig := StrLower(String(lItem["trigger"]))
            foundIdx := 0
            for idx, tItem in targetArr {
                if (tItem is Map && tItem.Has("trigger") && StrLower(String(tItem["trigger"])) == lTrig) {
                    foundIdx := idx
                    break
                }
            }
            if (foundIdx > 0)
                targetArr[foundIdx] := lItem
            else
                targetArr.Push(lItem)
            mergedCount++
        }

        Json.SaveFile(targetPath, targetData, 2)
        try NotifyInternalFileWrite(targetPath)

        Json.SaveFile(localPath, Map("hotstrings", []), 2)
        try NotifyInternalFileWrite(localPath)
        return mergedCount
    }
}

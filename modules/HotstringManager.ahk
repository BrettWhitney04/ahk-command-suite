#Requires AutoHotkey v2.0

; ==============================================================================
; modules/HotstringManager.ahk — Ctrl+Alt+A Add / Edit / Delete / Sync GUI
; ==============================================================================

class HotstringManager {
    static _Gui := 0

    static Open(*) {
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }

        g := Theme.CreateGui("+AlwaysOnTop", "Hotstring Manager (JSON)")
        g.MarginX := 16
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "w460", "Hotstring Generator && Editor")
        g.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
        g.Add("Text", "w460 y+2", "Add, edit, or delete JSON hotstrings — activates live via :X: PasteText().")

        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        g.Add("Text", "xm y+10", "Target File:")
        fileLabels := []
        defaultIdx := 1
        for idx, f in HotstringEngine.LoadedFiles {
            fileLabels.Push(f.label)
            if (HotstringEngine.ActiveProfile == "work" && f.path == HotstringEngine.WorkPath)
                defaultIdx := idx
        }
        fileDrop := g.Add("DropDownList", "w460 Background" Theme.BG_SURFACE " c" Theme.TEXT " Choose" defaultIdx, fileLabels)

        g.Add("Text", "xm y+10", "Load Existing (Edit / Delete):")
        existingDrop := g.Add("DropDownList", "w460 Background" Theme.BG_SURFACE " c" Theme.TEXT)

        g.Add("Text", "xm y+10", "Trigger (word you type):")
        trigEdit := g.Add("Edit", "w300 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
        immCheck := g.Add("CheckBox", "x+14 yp+3 c" Theme.TEXT_SOFT, "Immediate (*)")

        g.Add("Text", "xm y+10", "Category:")
        cats := HotstringEngine.GetCategories()
        catCombo := g.Add("ComboBox", "w460 Background" Theme.BG_SURFACE " c" Theme.TEXT, cats)
        catCombo.Text := cats[1]

        g.Add("Text", "xm y+10", "Description (for Command Palette search):")
        descEdit := g.Add("Edit", "w460 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")

        bodyLabel := g.Add("Text", "xm y+10 w460", "Replacement Text:")

        ; 1-click dynamic token insert toolbar (inserts directly at cursor in Replacement Text)
        g.SetFont("s8 c" Theme.TEXT_SOFT, "Segoe UI")
        tokPromptBtn := g.Add("Button", "xm y+4 w86 h22 -Tabstop", "+ Prompt")
        tokDateBtn   := g.Add("Button", "x+4 yp w66 h22 -Tabstop", "+ Date")
        tokBdBtn     := g.Add("Button", "x+4 yp w88 h22 -Tabstop", "+ 5 Bus. Days")
        tokClipBtn   := g.Add("Button", "x+4 yp w82 h22 -Tabstop", "+ Clipboard")
        tokNameBtn   := g.Add("Button", "x+4 yp w122 h22 -Tabstop", "+ Name Prompt")

        g.SetFont("s10 c" Theme.TEXT, "Segoe UI")
        textEdit := g.Add("Edit", "xm y+6 w460 h145 +Multi +VScroll +WantReturn Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")

        saveBtn   := g.Add("Button", "xm y+14 w125 h32", "Save && Activate")
        deleteBtn := g.Add("Button", "x+6 yp w72 h32 Disabled", "Delete")
        clearBtn  := g.Add("Button", "x+6 yp w78 h32", "Clear")
        openBtn   := g.Add("Button", "x+6 yp w78 h32", "VS Code")
        syncBtn   := g.Add("Button", "x+6 yp w83 h32", "GitHub ↑")

        fileItems := []
        editingTrigger := ""
        editingOptions := ""
        editingType := "text"

        tokPromptBtn.OnEvent("Click", (*) => InsertPromptToken())
        tokDateBtn.OnEvent("Click",   (*) => InsertTokenAtCursor("{{date:MM/dd/yyyy}}"))
        tokBdBtn.OnEvent("Click",     (*) => InsertTokenAtCursor("{{date+5bd:MM/dd/yyyy}}"))
        tokClipBtn.OnEvent("Click",   (*) => InsertTokenAtCursor("{{clipboard}}"))
        tokNameBtn.OnEvent("Click",   (*) => InsertTokenAtCursor("{{prompt:Name}}"))

        fileDrop.OnEvent("Change",     (*) => RefreshExistingList())
        existingDrop.OnEvent("Change", (*) => LoadSelectedExisting())
        saveBtn.OnEvent("Click",       (*) => SaveHandler())
        deleteBtn.OnEvent("Click",     (*) => DeleteHandler())
        clearBtn.OnEvent("Click",      (*) => ResetForm())
        openBtn.OnEvent("Click",       (*) => OpenSelectedJson())
        syncBtn.OnEvent("Click",       (*) => SyncSelectedToGitHub())
        g.OnEvent("Escape",            (*) => CloseGen())
        g.OnEvent("Close",             (*) => CloseGen())

        this._Gui := g
        RefreshExistingList()
        g.Show("Center")
        trigEdit.Focus()

        CloseGen() {
            if IsObject(this._Gui) {
                try this._Gui.Destroy()
                this._Gui := 0
            }
        }

        InsertTokenAtCursor(tokenStr, forcedStart := -1, forcedEnd := -1) {
            ; Read previous caret/selection BEFORE Focus() (Focus() auto-selects all text in Win32 Edit!)
            selStart := forcedStart
            selEnd := forcedEnd
            if (selStart < 0) {
                selStart := 0
                selEnd := 0
                DllCall("SendMessage", "ptr", textEdit.Hwnd, "uint", 0x00B0, "uint*", &selStart, "uint*", &selEnd) ; EM_GETSEL
            }
            textEdit.Focus()
            SendMessage(0x00B1, selStart, selEnd, textEdit.Hwnd)       ; EM_SETSEL — restore exact caret
            SendMessage(0x00C2, 1, StrPtr(tokenStr), textEdit.Hwnd)    ; EM_REPLACESEL — insert at caret (undo-safe)
        }

        InsertPromptToken() {
            ; Save caret position before opening child prompt dialog
            savedStart := 0
            savedEnd := 0
            DllCall("SendMessage", "ptr", textEdit.Hwnd, "uint", 0x00B0, "uint*", &savedStart, "uint*", &savedEnd)

            pg := Theme.CreateGui("+AlwaysOnTop +ToolWindow +Owner" g.Hwnd, "Insert Interactive Prompt")
            pg.MarginX := 16
            pg.MarginY := 12

            pg.SetFont("s10 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
            pg.Add("Text", "w360", "Insert Interactive Prompt Token")
            pg.SetFont("s9 c" Theme.TEXT_MUTED, "Segoe UI")
            pg.Add("Text", "xm y+4 w360", "Field name (e.g. Admin Name, Issue, Request).`nOptional default: Label|Default (e.g. Method|email)")

            pg.SetFont("s10 c" Theme.TEXT, "Segoe UI")
            pEdit := pg.Add("Edit", "xm y+10 w360 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200")
            okBtn := pg.Add("Button", "xm y+12 w175 h30 Default", "Insert Token")
            caBtn := pg.Add("Button", "x+10 yp w175 h30", "Cancel")

            okBtn.OnEvent("Click", (*) => ApplyPromptInsert())
            caBtn.OnEvent("Click", (*) => pg.Destroy())
            pg.OnEvent("Escape",   (*) => pg.Destroy())
            pg.OnEvent("Close",    (*) => pg.Destroy())

            pg.Show("Center")
            pEdit.Focus()

            ApplyPromptInsert() {
                fieldSpec := Trim(pEdit.Value)
                pg.Destroy()
                if (fieldSpec == "")
                    return
                InsertTokenAtCursor("{{prompt:" fieldSpec "}}", savedStart, savedEnd)
            }
        }

        GetTargetInfo() {
            idx := fileDrop.Value
            if (idx < 1 || idx > HotstringEngine.LoadedFiles.Length)
                return ""
            return HotstringEngine.LoadedFiles[idx]
        }

        ResetForm() {
            editingTrigger := ""
            editingOptions := ""
            editingType := "text"
            trigEdit.Value := ""
            immCheck.Value := 0
            descEdit.Value := ""
            textEdit.Value := ""
            bodyLabel.Value := "Replacement Text:"
            deleteBtn.Opt("+Disabled")
            existingDrop.Choose(1)
            trigEdit.Focus()
        }

        RefreshExistingList(selectTrigger := "") {
            fileItems := []
            labels := ["<New Hotstring>"]
            info := GetTargetInfo()
            selectIdx := 1

            if (IsObject(info) && FileExist(info.path)) {
                try {
                    data := Json.LoadFile(info.path)
                    if (data is Map && data.Has("hotstrings") && data["hotstrings"] is Array) {
                        for _, item in data["hotstrings"] {
                            if !(item is Map) || !item.Has("trigger")
                                continue
                            fileItems.Push(item)
                            trig := String(item["trigger"])
                            desc := item.Has("description") ? String(item["description"]) : ""
                            shortDesc := StrLen(desc) > 42 ? SubStr(desc, 1, 42) "..." : desc
                            labels.Push(trig (shortDesc != "" ? "  —  " shortDesc : ""))
                            if (selectTrigger != "" && StrLower(trig) == StrLower(selectTrigger))
                                selectIdx := labels.Length
                        }
                    }
                }
            }

            existingDrop.Delete()
            existingDrop.Add(labels)
            existingDrop.Choose(selectIdx)

            if (selectIdx == 1) {
                editingTrigger := ""
                editingOptions := ""
                editingType := "text"
                deleteBtn.Opt("+Disabled")
                bodyLabel.Value := "Replacement Text:"
            }
        }

        LoadSelectedExisting() {
            sel := existingDrop.Value
            if (sel <= 1 || (sel - 1) > fileItems.Length) {
                ResetForm()
                return
            }

            item := fileItems[sel - 1]
            editingTrigger := String(item["trigger"])
            editingOptions := item.Has("options") ? String(item["options"]) : ""
            editingType := item.Has("type") ? String(item["type"]) : "text"

            trigEdit.Value := editingTrigger
            immCheck.Value := InStr(editingOptions, "*") ? 1 : 0
            catCombo.Text := item.Has("category") ? String(item["category"]) : "General"
            descEdit.Value := item.Has("description") ? String(item["description"]) : ""

            if (editingType == "cycle" && item.Has("variants") && item["variants"] is Array) {
                joined := ""
                for idx, v in item["variants"]
                    joined .= (idx > 1 ? "`r`n---`r`n" : "") String(v)
                textEdit.Value := joined
                bodyLabel.Value := "Cycle Variants (separate each variant with a line containing ---):"
            } else {
                body := item.Has("text") ? String(item["text"]) : ""
                textEdit.Value := StrReplace(body, "`n", "`r`n")
                bodyLabel.Value := "Replacement Text:"
            }

            deleteBtn.Opt("-Disabled")
        }

        OpenSelectedJson() {
            info := GetTargetInfo()
            if IsObject(info)
                OpenFileInVSCode(info.path)
        }

        SyncSelectedToGitHub() {
            info := GetTargetInfo()
            target := IsObject(info) ? info.path : ""
            HotstringEngine.SyncToGitHubBrowser(target)
        }

        DeleteHandler() {
            if (editingTrigger == "")
                return
            info := GetTargetInfo()
            if !IsObject(info)
                return

            res := MsgBox("Delete hotstring '" editingTrigger "' from " info.label "?", "Delete Hotstring", "YesNo Icon! 4096")
            if (res == "No")
                return

            try {
                data := Json.LoadFile(info.path)
                if !(data is Map) || !data.Has("hotstrings") || !(data["hotstrings"] is Array)
                    return

                arr := data["hotstrings"]
                removed := false
                for i, item in arr {
                    if (item is Map && item.Has("trigger") && StrLower(String(item["trigger"])) == StrLower(editingTrigger)) {
                        arr.RemoveAt(i)
                        removed := true
                        break
                    }
                }

                if !removed {
                    Theme.ShowToast("Trigger not found in JSON", 1800, Theme.WARNING)
                    return
                }

                Json.SaveFile(info.path, data, 2)
                try NotifyInternalFileWrite(info.path)

                deletedTrig := editingTrigger
                HotstringEngine._UnregisterTrigger(editingTrigger, editingOptions)
                ResetForm()
                RefreshExistingList()
                Theme.ShowToast("Deleted hotstring: " deletedTrig, 1700, Theme.SUCCESS)
            } catch as err {
                MsgBox("Failed to delete hotstring:`n`n" err.Message, "Delete Error", "16 4096")
            }
        }

        SaveHandler() {
            trigger := Trim(trigEdit.Value)
            category := Trim(catCombo.Text)
            desc := Trim(descEdit.Value)
            body := StrReplace(textEdit.Value, "`r`n", "`n")
            opts := immCheck.Value ? "*" : ""

            if (trigger == "" || Trim(body) == "") {
                Theme.ShowToast("Trigger and Replacement Text are required.", 2000, Theme.WARNING)
                return
            }
            if (category == "")
                category := "General"

            info := GetTargetInfo()
            if !IsObject(info) {
                Theme.ShowToast("Select a valid target JSON file.", 2000, Theme.DANGER)
                return
            }
            targetPath := info.path

            try {
                data := FileExist(targetPath) ? Json.LoadFile(targetPath) : Map("hotstrings", [])
                if !(data is Map)
                    data := Map("hotstrings", [])
                if !data.Has("hotstrings") || !(data["hotstrings"] is Array)
                    data["hotstrings"] := []

                arr := data["hotstrings"]
                existingIdx := 0
                for i, item in arr {
                    if (item is Map && item.Has("trigger") && StrLower(String(item["trigger"])) == StrLower(trigger)) {
                        existingIdx := i
                        break
                    }
                }

                isRenaming := (editingTrigger != "" && StrLower(editingTrigger) != StrLower(trigger))

                if (existingIdx > 0 && (editingTrigger == "" || isRenaming)) {
                    res := MsgBox("Trigger '" trigger "' already exists in " info.label ".`n`nOverwrite it?", "Update Hotstring", "YesNo Icon? 4096")
                    if (res == "No")
                        return
                }

                newObj := Map()
                newObj["trigger"] := trigger
                if (opts != "")
                    newObj["options"] := opts
                newObj["category"] := category

                if (editingType == "cycle") {
                    variants := []
                    for _, part in StrSplit(body, "`n---`n") {
                        cleaned := Trim(part, "`r`n")
                        if (cleaned != "")
                            variants.Push(cleaned)
                    }
                    if (variants.Length == 0) {
                        Theme.ShowToast("Enter at least one variant.", 1800, Theme.WARNING)
                        return
                    }
                    if (desc == "") {
                        clean := RegExReplace(variants[1], "[\r\n]+", " ")
                        desc := SubStr(clean, 1, 52) (StrLen(clean) > 52 ? "..." : "")
                    }
                    newObj["description"] := desc
                    newObj["type"] := "cycle"
                    newObj["variants"] := variants
                } else {
                    if (desc == "") {
                        clean := RegExReplace(body, "[\r\n]+", " ")
                        desc := SubStr(clean, 1, 52) (StrLen(clean) > 52 ? "..." : "")
                    }
                    newObj["description"] := desc
                    if (InStr(body, "{{date") || InStr(body, "{{clipboard}}") || InStr(body, "{{prompt:"))
                        newObj["type"] := "template"
                    newObj["text"] := body
                }

                if isRenaming {
                    for i, item in arr {
                        if (item is Map && item.Has("trigger") && StrLower(String(item["trigger"])) == StrLower(editingTrigger)) {
                            arr.RemoveAt(i)
                            if (existingIdx > i)
                                existingIdx--
                            break
                        }
                    }
                    HotstringEngine._UnregisterTrigger(editingTrigger, editingOptions)
                }

                if (existingIdx > 0)
                    arr[existingIdx] := newObj
                else
                    arr.Push(newObj)

                Json.SaveFile(targetPath, data, 2)
                try NotifyInternalFileWrite(targetPath)

                shouldActivate := (targetPath == HotstringEngine.SharedPath) || (targetPath == HotstringEngine.LocalPath) || (HotstringEngine.ActiveProfile == "work")
                if shouldActivate {
                    ; _RegisterEntry explicitly passes '*' or '*0' so option changes apply cleanly in-place
                    srcLabel := (targetPath == HotstringEngine.SharedPath) ? "Shared" : ((targetPath == HotstringEngine.LocalPath) ? "Local" : "Work")
                    entry := HotstringEngine._NormalizeEntry(newObj, targetPath, srcLabel)
                    HotstringEngine._RegisterEntry(entry)
                    Theme.ShowToast((editingTrigger != "" ? "Updated & activated: " : "Saved & activated: ") trigger, 1800, Theme.SUCCESS)
                } else {
                    Theme.ShowToast("Saved to Work JSON: " trigger, 1800, Theme.SUCCESS)
                }

                ResetForm()
                RefreshExistingList()
            } catch as err {
                MsgBox("Failed to save hotstring to JSON:`n`n" err.Message, "Save Error", "16 4096")
            }
        }
    }
}

#Requires AutoHotkey v2.0

; ==============================================================================
; modules/UrlCleaner.ahk — Clean URL Stripper (UTM / fbclid / gclid / Amazon ref)
;
; Sections:
;   1. Initialization & Selection/Clipboard Workflow
;   2. Pure Tracking Parameter & Amazon /ref= Stripper
; ==============================================================================

class UrlCleaner {
    ; --- 1. INITIALIZATION & SELECTION WORKFLOW ---
    static _ExactTrackingKeys := Map(
        "fbclid", 1, "gclid", 1, "gbraid", 1, "wbraid", 1, "dclid", 1, "msclkid", 1,
        "mc_cid", 1, "mc_eid", 1, "igshid", 1, "si", 1, "ref", 1, "ref_src", 1, "ref_url", 1,
        "spm", 1, "yclid", 1, "_hsenc", 1, "_hsmi", 1, "mkt_tok", 1, "vero_id", 1,
        "oly_enc_id", 1, "oly_anon_id", 1, "scid", 1, "s_kwcid", 1, "feature", 1,
        "pf_rd_r", 1, "pf_rd_p", 1, "pd_rd_r", 1, "pd_rd_w", 1, "pd_rd_wg", 1, "content-id", 1,
        "psc", 1, "qid", 1, "sr", 1, "tag", 1, "linkcode", 1, "camp", 1, "creative", 1
    )

    static Init() {
        CommandPalette.RegisterCommand(
            "Clean URL: Strip Tracking Params (UTM / fbclid / ref)",
            (*) => this.CleanFromSelectionOrClipboard(),
            "Clipboard, Files & Text / Text & Utilities",
            "",
            "Remove utm_*, fbclid, gclid, YouTube si & Amazon /ref=... tracking clutter from selection or clipboard"
        )
    }

    static CleanFromSelectionOrClipboard(*) {
        try UsageTracker.Record("CMD", "Clean URL: Strip Tracking Params (UTM / fbclid / ref)")
        HotstringEngine.IsPasting := true
        sel := ""
        orig := ""
        try {
            saved := ClipboardAll()
            orig := A_Clipboard
            A_Clipboard := ""
            SendInput("^c")
            if ClipWait(0.25)
                sel := Trim(A_Clipboard, " `t`r`n")
            A_Clipboard := saved
        } finally {
            HotstringEngine.IgnoreClipboardUntil := A_TickCount + 350
            HotstringEngine.IsPasting := false
        }

        fromSel := (sel != "")
        src := fromSel ? sel : Trim(orig, " `t`r`n")
        if (src == "") {
            Theme.ShowToast("No URL selected or on clipboard", 1500, Theme.WARNING)
            return
        }

        res := this.CleanUrl(src)
        if !res.valid {
            Theme.ShowToast("Selection/clipboard is not an http(s) URL", 1600, Theme.WARNING)
            return
        }

        if fromSel {
            if res.changed
                HotstringEngine.PasteText(res.cleaned)
        } else {
            A_Clipboard := res.cleaned
        }

        if res.changed
            Theme.ShowToast("Cleaned URL (removed " res.removedCount " tracker" (res.removedCount == 1 ? "" : "s") ")", 1500, Theme.SUCCESS)
        else
            Theme.ShowToast("URL already clean", 1300, Theme.ACCENT)
    }

    ; --- 2. PURE TRACKING STRIPPER ---

    static CleanUrl(rawInput) {
        url := Trim(String(rawInput), ' `t`r`n<>`"')
        if !(url ~= "i)^https?://\S+")
            return {cleaned: url, removedCount: 0, changed: false, valid: false}

        ; Split off #fragment
        frag := ""
        fragPos := InStr(url, "#")
        if fragPos {
            frag := SubStr(url, fragPos)
            url := SubStr(url, 1, fragPos - 1)
        }

        ; Split base vs ?query
        base := url
        query := ""
        qPos := InStr(url, "?")
        if qPos {
            base := SubStr(url, 1, qPos - 1)
            query := SubStr(url, qPos + 1)
        }

        removed := 0

        ; Clean Amazon /ref=... path suffix (e.g. /dp/B08.../ref=sr_1_3)
        if RegExMatch(base, "i)^https?://(?:www\.|smile\.)?amazon\.[a-z.]+") {
            if RegExMatch(base, "i)/ref=[^/?#]*$", &amzRef) {
                base := SubStr(base, 1, amzRef.Pos - 1)
                removed += 1
            }
        }

        keptParams := []
        if (query != "") {
            for _, pair in StrSplit(query, "&") {
                if (pair == "")
                    continue
                eqPos := InStr(pair, "=")
                rawKey := eqPos ? SubStr(pair, 1, eqPos - 1) : pair
                k := StrLower(Trim(rawKey))
                if this._IsTrackingParam(k)
                    removed += 1
                else
                    keptParams.Push(pair)
            }
        }

        newQuery := ""
        for idx, p in keptParams
            newQuery .= (idx > 1 ? "&" : "") p

        cleaned := base (newQuery != "" ? "?" newQuery : "") frag
        return {
            cleaned:      cleaned,
            removedCount: removed,
            changed:      (cleaned != Trim(String(rawInput), ' `t`r`n<>`"')),
            valid:        true
        }
    }

    static _IsTrackingParam(lowerKey) {
        if (SubStr(lowerKey, 1, 4) == "utm_")
            return true
        return this._ExactTrackingKeys.Has(lowerKey)
    }
}

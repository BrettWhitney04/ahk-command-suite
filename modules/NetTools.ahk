#Requires AutoHotkey v2.0

; ==============================================================================
; modules/NetTools.ahk — Quick Network, Port & Adapter Diagnostic Popup
;
; Sections:
;   1. Initialization & Command Registration
;   2. Safe Pure Network Checks (Ping, TCP Port, DNS Lookup, Adapter Summary)
;   3. Dark-Themed Diagnostic GUI
; ==============================================================================

class NetTools {
    ; --- 1. INITIALIZATION ---
    static _Gui        := 0
    static _HostCtrl   := 0
    static _PortCtrl   := 0
    static _OutCtrl    := 0
    static _StatusCtrl := 0

    static Init() {
        CommandPalette.RegisterCommand(
            "Network: Ping, Port Check & Adapter Info...",
            (*) => this.Open(),
            "Network",
            "",
            "Ping hosts, test TCP ports, resolve DNS, or inspect active IP/gateway/DNS"
        )
        CommandPalette.RegisterCommand(
            "Network: Copy Local Adapter Summary",
            (*) => this.CopyAdapterSummary(),
            "Network",
            "",
            "Gather active adapter IPv4, gateway & DNS servers and copy to clipboard"
        )
    }

    ; --- 2. SAFE PURE NETWORK CHECKS ---

    static IsValidHost(host) {
        h := Trim(String(host))
        if (h == "" || StrLen(h) > 253)
            return false
        return (h ~= "^[A-Za-z0-9.\-:]+$") != 0
    }

    static PingHost(host, count := 4) {
        h := Trim(String(host))
        if !this.IsValidHost(h)
            return {ok: false, host: h, output: "Invalid host/IP format.", avgMs: -1}

        n := Max(1, Min(8, Integer(count)))
        tmpOut := A_Temp "\ahk_ping_" A_TickCount ".txt"
        try FileDelete(tmpOut)
        rc := RunWait(A_ComSpec ' /c ping -n ' n ' -w 1500 ' h ' > "' tmpOut '" 2>&1', , "Hide")

        out := ""
        if FileExist(tmpOut) {
            try out := Trim(FileRead(tmpOut, "UTF-8"), " `t`r`n")
            try FileDelete(tmpOut)
        }
        avgMs := -1
        if RegExMatch(out, "i)Average\s*=\s*(\d+)\s*ms", &m)
            avgMs := Integer(m[1])
        return {ok: (rc == 0), host: h, output: out, avgMs: avgMs}
    }

    static TestTcpPort(host, port, timeoutMs := 2000) {
        h := Trim(String(host))
        if !this.IsValidHost(h)
            return {open: false, host: h, port: 0, latencyMs: 0, detail: "Invalid host/IP format"}

        p := 0
        try p := Integer(port)
        if (p < 1 || p > 65535)
            return {open: false, host: h, port: p, latencyMs: 0, detail: "Port must be 1..65535"}

        tMs := Max(200, Min(10000, Integer(timeoutMs)))
        outFile := A_Temp "\ahk_port_" A_TickCount ".txt"
        try FileDelete(outFile)
        safeHost := StrReplace(h, "'", "''")
        safeOut  := StrReplace(outFile, "'", "''")

        ps := "$sw = [System.Diagnostics.Stopwatch]::StartNew()`n"
            . "$c = New-Object System.Net.Sockets.TcpClient`n"
            . "try {`n"
            . "  $ar = $c.BeginConnect('" safeHost "', " p ", $null, $null)`n"
            . "  if (-not $ar.AsyncWaitHandle.WaitOne(" tMs ", $false)) { throw 'Timed out after " tMs "ms' }`n"
            . "  $c.EndConnect($ar); $sw.Stop()`n"
            . "  $msg = 'OPEN|' + $sw.ElapsedMilliseconds + '|Connected successfully'`n"
            . "} catch {`n"
            . "  $sw.Stop(); $msg = 'CLOSED|' + $sw.ElapsedMilliseconds + '|' + $_.Exception.Message`n"
            . "} finally { try { $c.Close() } catch {} }`n"
            . "[System.IO.File]::WriteAllText('" safeOut "', $msg, (New-Object System.Text.UTF8Encoding($false)))`n"

        RunWait("powershell.exe -NoProfile -WindowStyle Hidden -EncodedCommand " this._EncodeUtf16Base64(ps), , "Hide")

        raw := ""
        if FileExist(outFile) {
            try raw := Trim(FileRead(outFile, "UTF-8"), " `t`r`n")
            try FileDelete(outFile)
        }
        parts := StrSplit(raw, "|", , 3)
        isOpen := (parts.Length >= 1 && parts[1] == "OPEN")
        lat := (parts.Length >= 2) ? Integer(parts[2]) : 0
        det := (parts.Length >= 3) ? parts[3] : "No response"
        return {open: isOpen, host: h, port: p, latencyMs: lat, detail: det}
    }

    static ResolveDns(host) {
        h := Trim(String(host))
        if !this.IsValidHost(h)
            return {ok: false, ips: [], detail: "Invalid hostname format"}

        outFile := A_Temp "\ahk_dns_" A_TickCount ".txt"
        try FileDelete(outFile)
        safeHost := StrReplace(h, "'", "''")
        safeOut  := StrReplace(outFile, "'", "''")

        ps := "try {`n"
            . "  $ips = [System.Net.Dns]::GetHostAddresses('" safeHost "') | ForEach-Object { $_.IPAddressToString }`n"
            . "  [System.IO.File]::WriteAllLines('" safeOut "', $ips, (New-Object System.Text.UTF8Encoding($false)))`n"
            . "} catch {`n"
            . "  [System.IO.File]::WriteAllText('" safeOut "', 'ERR:' + $_.Exception.Message, (New-Object System.Text.UTF8Encoding($false)))`n"
            . "}`n"

        RunWait("powershell.exe -NoProfile -WindowStyle Hidden -EncodedCommand " this._EncodeUtf16Base64(ps), , "Hide")
        ips := []
        if FileExist(outFile) {
            raw := Trim(FileRead(outFile, "UTF-8"), " `t`r`n")
            try FileDelete(outFile)
            if (SubStr(raw, 1, 4) == "ERR:")
                return {ok: false, ips: [], detail: SubStr(raw, 5)}
            for _, line in StrSplit(StrReplace(raw, "`r`n", "`n"), "`n") {
                l := Trim(line)
                if (l != "")
                    ips.Push(l)
            }
        }
        return {ok: ips.Length > 0, ips: ips, detail: ips.Length " address(es)"}
    }

    static GetAdapterSummary() {
        outFile := A_Temp "\ahk_net_cfg_" A_TickCount ".txt"
        try FileDelete(outFile)
        safeOut := StrReplace(outFile, "'", "''")

        ps := "$lines = New-Object System.Collections.Generic.List[string]`n"
            . "$lines.Add('Computer: ' + $env:COMPUTERNAME)`n"
            . "try {`n"
            . "  $cfgs = Get-NetIPConfiguration | Where-Object { $_.IPv4Address -and $_.NetAdapter.Status -eq 'Up' }`n"
            . "  foreach ($c in $cfgs) {`n"
            . "    $ip = ($c.IPv4Address | ForEach-Object { $_.IPAddress + '/' + $_.PrefixLength }) -join ', '`n"
            . "    $gw = if ($c.IPv4DefaultGateway) { ($c.IPv4DefaultGateway | ForEach-Object { $_.NextHop }) -join ', ' } else { 'none' }`n"
            . "    $dns = ($c.DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses }) -join ', '`n"
            . "    $lines.Add(''); $lines.Add('Adapter: ' + $c.InterfaceAlias + ' (' + $c.InterfaceDescription + ')')`n"
            . "    $lines.Add('  IPv4:    ' + $ip); $lines.Add('  Gateway: ' + $gw); $lines.Add('  DNS:     ' + $dns)`n"
            . "  }`n"
            . "} catch { $lines.Add('Error querying NetIPConfiguration: ' + $_.Exception.Message) }`n"
            . "[System.IO.File]::WriteAllLines('" safeOut "', $lines, (New-Object System.Text.UTF8Encoding($false)))`n"

        RunWait("powershell.exe -NoProfile -WindowStyle Hidden -EncodedCommand " this._EncodeUtf16Base64(ps), , "Hide")

        summary := ""
        if FileExist(outFile) {
            try summary := Trim(FileRead(outFile, "UTF-8"), " `t`r`n")
            try FileDelete(outFile)
        }
        return (summary != "") ? summary : ("Computer: " A_ComputerName "`r`n(No active IPv4 adapters reported)")
    }

    static CopyAdapterSummary(*) {
        try UsageTracker.Record("CMD", "Network: Copy Local Adapter Summary")
        summary := this.GetAdapterSummary()
        A_Clipboard := summary
        Theme.ShowToast("Copied local adapter summary", 1500, Theme.SUCCESS)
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

    ; --- 3. DARK-THEMED DIAGNOSTIC GUI ---

    static Open(*) {
        try UsageTracker.Record("CMD", "Network: Ping, Port Check & Adapter Info...")
        if IsObject(this._Gui) {
            try {
                this._Gui.Show()
                this._HostCtrl.Focus()
                return
            }
        }

        g := Theme.CreateGui("+AlwaysOnTop", "AHK Command Suite — Network & Port Checker")
        g.MarginX := 14
        g.MarginY := 12

        g.SetFont("s12 Bold c" Theme.ACCENT_LIGHT, "Segoe UI")
        g.Add("Text", "xm ym w380", "Quick Network & Port Checker")
        g.SetFont("s9 Bold c" Theme.TEXT_MUTED, "Segoe UI")
        this._StatusCtrl := g.Add("Text", "x+10 ym+3 w290 Right c" Theme.TEXT_MUTED, "Ready")

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Segoe UI")
        g.Add("Text", "xm y+12 w50", "Host:")
        this._HostCtrl := g.Add("Edit", "x+4 yp-3 w380 h26 Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", "1.1.1.1")
        g.Add("Text", "x+14 yp+3 w40", "Port:")
        this._PortCtrl := g.Add("Edit", "x+4 yp-3 w80 h26 Number Background" Theme.BG_SURFACE " c" Theme.TEXT " -E0x200", "443")

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        pingBtn    := g.Add("Button", "xm y+10 w96 h28", "Ping (4x)")
        portBtn    := g.Add("Button", "x+6 yp w115 h28", "Test TCP Port")
        dnsBtn     := g.Add("Button", "x+6 yp w105 h28", "DNS Lookup")
        adapterBtn := g.Add("Button", "x+6 yp w110 h28", "Adapter Info")
        flushBtn   := g.Add("Button", "x+6 yp w95 h28", "Flush DNS")

        g.SetFont("s9 c" Theme.TEXT_SOFT, "Consolas")
        this._OutCtrl := g.Add("Edit", "xm y+10 w680 h230 +ReadOnly +Multi +VScroll Background" Theme.BG_SURFACE " c" Theme.TEXT_SOFT " -E0x200")

        g.SetFont("s9 Bold c" Theme.TEXT, "Segoe UI")
        copyBtn  := g.Add("Button", "xm y+10 w130 h28", "Copy Output")
        closeBtn := g.Add("Button", "x+470 yp w80 h28", "Close")

        this._Gui := g

        pingBtn.OnEvent("Click",    (*) => this._RunPing())
        portBtn.OnEvent("Click",    (*) => this._RunPortCheck())
        dnsBtn.OnEvent("Click",     (*) => this._RunDns())
        adapterBtn.OnEvent("Click", (*) => this._ShowAdapters())
        flushBtn.OnEvent("Click",   (*) => this._FlushDns())
        copyBtn.OnEvent("Click",    (*) => (A_Clipboard := this._OutCtrl.Value, Theme.ShowToast("Copied output", 1300, Theme.SUCCESS)))
        closeBtn.OnEvent("Click",   (*) => this.Close())
        g.OnEvent("Escape",         (*) => this.Close())
        g.OnEvent("Close",          (*) => this.Close())

        this._ShowAdapters()

        g.Show("AutoSize Hide")
        g.GetPos(, , &gw, &gh)
        Theme.GetMouseMonitorWorkArea(&mL, &mT, &mR, &mB)
        g.Show("x" (mL + (mR - mL - gw) // 2) " y" (mT + Max(30, (mB - mT - gh) // 3)))
        this._HostCtrl.Focus()
    }

    static Close(*) {
        if IsObject(this._Gui) {
            try this._Gui.Destroy()
            this._Gui := 0
        }
    }

    static _RunPing() {
        h := Trim(this._HostCtrl.Value)
        this._StatusCtrl.Opt("c" Theme.WARNING)
        this._StatusCtrl.Value := "Pinging " h "..."
        res := this.PingHost(h, 4)
        this._StatusCtrl.Opt("c" (res.ok ? Theme.SUCCESS : Theme.DANGER))
        this._StatusCtrl.Value := res.ok ? ("Reachable" (res.avgMs >= 0 ? " (avg " res.avgMs " ms)" : "")) : "Ping failed"
        this._OutCtrl.Value := StrReplace(res.output, "`n", "`r`n")
    }

    static _RunPortCheck() {
        h := Trim(this._HostCtrl.Value)
        p := Trim(this._PortCtrl.Value)
        this._StatusCtrl.Opt("c" Theme.WARNING)
        this._StatusCtrl.Value := "Testing " h ":" p "..."
        res := this.TestTcpPort(h, p, 2000)
        this._StatusCtrl.Opt("c" (res.open ? Theme.SUCCESS : Theme.DANGER))
        this._StatusCtrl.Value := res.open ? ("OPEN (" res.latencyMs " ms)") : "CLOSED / TIMED OUT"
        this._OutCtrl.Value := "TCP Check: " res.host ":" res.port "`r`nStatus:    " (res.open ? "OPEN" : "CLOSED") "`r`nLatency:   " res.latencyMs " ms`r`nDetail:    " res.detail
    }

    static _RunDns() {
        h := Trim(this._HostCtrl.Value)
        this._StatusCtrl.Opt("c" Theme.WARNING)
        this._StatusCtrl.Value := "Resolving " h "..."
        res := this.ResolveDns(h)
        this._StatusCtrl.Opt("c" (res.ok ? Theme.SUCCESS : Theme.DANGER))
        this._StatusCtrl.Value := res.ok ? res.detail : "DNS lookup failed"
        out := "DNS Lookup: " h "`r`n"
        if res.ok {
            for _, ip in res.ips
                out .= "  • " ip "`r`n"
        } else {
            out .= "Error: " res.detail
        }
        this._OutCtrl.Value := out
    }

    static _ShowAdapters() {
        this._StatusCtrl.Opt("c" Theme.ACCENT_LIGHT)
        this._StatusCtrl.Value := "Local Adapter Summary"
        this._OutCtrl.Value := StrReplace(this.GetAdapterSummary(), "`n", "`r`n")
    }

    static _FlushDns() {
        try RunWait("ipconfig /flushdns", , "Hide")
        this._StatusCtrl.Opt("c" Theme.SUCCESS)
        this._StatusCtrl.Value := "DNS Cache Flushed"
        this._OutCtrl.Value := "Successfully ran ipconfig /flushdns at " FormatTime(, "h:mm:ss tt")
    }
}

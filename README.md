# AHK Command Suite (AutoHotkey v2)

> A modular, dark-themed **Windows 11 productivity workbench** built in pure **AutoHotkey v2** — combining a Raycast-style Command Palette, customizable multi-monitor FancyZones, interactive JSON hotstrings, window & clipboard QoL tools, and an optional platform-agnostic Support / Helpdesk Pack in a single zero-install footprint.

[![AutoHotkey v2](https://img.shields.io/badge/AutoHotkey-v2.0%2B-334155?style=flat-square)](https://www.autohotkey.com/)
[![Platform](https://img.shields.io/badge/Windows-11%20%7C%2010-0ea5e9?style=flat-square)](#quick-start)
[![License: MIT](https://img.shields.io/badge/License-MIT-10b981?style=flat-square)](LICENSE)

[Highlights](#highlights) · [Quick Start](#quick-start) · [How-To Guides](#how-to-guides) · [Shortcuts](#key-shortcuts) · [Hotstrings](#dynamic-hotstring-tokens) · [Themes](#customizing-the-color-theme) · [Syncing](#syncing-across-computers-recommended-private-repo) · [Editing](#editing-by-hand-quick-code-map) · [FAQ](#privacy-security--faq) · [Disclaimer](#disclaimer--workplace-policy)

---

## Highlights

- **Unified Command Palette (`Ctrl+Alt+Space`)** — **Movable & Pinnable** dark-slate control panel (drag the header to move, double-click header to re-center, click **`Pin`** to keep open across multi-step workflows) with **1-Click Category Tabs** (`★ Starred`, `Home`/`Work`, `Clip & Text`, `Windows`, `Files & Net`, `Hotstrings`, `All`, or `Ctrl+1`–`Ctrl+7`), multi-level nested folders (`Parent / Child / Grandchild`), dynamic **`★ Pinned`** & **`★ Frequently Used`** lists + usage-weighted ranking, **Configuration Mode** (**`Configure`** button to reorder folders, hide/unhide folders or tools, pin favorites, move items into custom folders, or toggle individual **Modules On/Off**), global fuzzy search (`%` Documents & `%:` folder switcher, `&` Recent Downloads/Desktop/Screenshots, `$` RAM Clipboard History, `=` calculator / `72f to c` & `2.5 gb to mb` units / `2pm est` timezones / `+10bd` SLA dates / `pass` & `uuid` secret generators, `#` open windows, `@` scratchpad), `Ctrl+Enter` copy mode, `Alt+Enter` Explorer reveal, and 1-click **Home ↔ Work** profile toggling.
- **Custom FancyZones & Visual Multi-Monitor Workspaces** — Works cleanly across 16:9 / 16:10, dual displays of mixed sizes/DPIs, and ultrawide monitors with 8 JSON presets, `Shift+Drag` snap, `Ctrl+Shift+Drag` spanning, **Swap-to-Center Spotlight** (`Win+Alt+Enter`), **70% Smart Focus Expand** (`Win+Alt+Up`), plus a **Workspace Layout Launcher** with 1-click **Capture Open Windows**.
- **JSON Hotstring Engine + Live GUI Manager (`Ctrl+Alt+A`)** — Dynamic `:X:` hotstrings with clipboard-safe pasting, weekend-skipping business-day math (`{{date+5bd:MM/dd/yyyy}}`), interactive fill-in-the-blank modals (`{{prompt:Label|Default}}`), 1-click token toolbar, and zero-Git browser sync to GitHub.
- **Window, Capture, File & Clipboard QoL** — **Quick File & Palette Preview (`Ctrl+Space` / `F3`)** (PowerToys Peek–style resizable, zoomable previewer with `Ctrl+Wheel` zoom + drag-pan, high-DPI margin-trimmed multi-page PDF rendering via Windows WinRT, CSV tables, ZIP/folder listings, code/text, images, plus full Control Panel folder & command example previews), **Clipboard Queue** (`Win+Shift+C`/`Win+Shift+V` FIFO multi-copy/paste), **RAM Clipboard History** (`Win+Alt+C` / `$`), **Windows 11 Screen OCR** (`Win+Alt+X`), **Smart Text Transformer** (`Win+Alt+T`), **Hybrid Grammar & Spell Checker** (`Win+Shift+G` — 100% offline Windows Spellcheck + grammar rules by default, plus optional PII-guarded LanguageTool check), **Offline QR Code Popup** (`Win+Alt+J`), **Secret-Safe Password/Passphrase/UUID Generator** (bypasses history & auto-clears), **File Checksum Verifier** (`SHA-256`/`MD5`), **Clean URL Stripper**, **Quick Notes** (`Win+Alt+N`), **Pinned Project Folders**, Always-on-Top, Center Window, Click-Through Overlay, **Screen-Share Privacy Mode** (`Win+Alt+H`), and native Win32 `Ctrl+Backspace` fix.
- **Focus Guard, Diagnostics & System Tools** — **Focus / Fullscreen Guard** (`Win+Alt+G`, auto-pauses hotstrings/toasts in fullscreen apps or Remote Desktop), **Live Hotkey Cheat Sheet & Conflict Finder** (`Win+Alt+/`), **Usage Analytics** (**Most Used / Unused / By Type**) with non-intrusive **Daily Unused-Tool Tips**, **PII-Free Crash & Error Logger** (`Copy AI Bug Report`), **Suite Health Check**, **Quick Process Killer** (`Win+Alt+K`), **Network & Port Checker**, **Power & Display Actions** (**Turn Off Monitors**, **Lock**, **Empty Recycle Bin**), and **1-Click Local Setup ZIP Backup / Restore**.
- **Optional Work / Support Pack (Platform-Agnostic)** — Works with **ConnectWise Manage, Zendesk, Jira Service Management, Freshdesk, HaloPSA, ServiceNow**, or any web-based PSA/ticketing system via simple URL templates in JSON:
  - **Support Scratchpad (`Ctrl+Shift+Space`)** + **Smart Auto-Fill (`Win+Alt+E`)** to parse email signatures/headers into fields, live call timer (works even *before* a Ticket # exists), caret-safe `Ctrl+T` timestamps, JSON history searchable from Command Palette, and 1-click formatted Call Log paste.
  - **Ticket Timer (`Ctrl+Alt+T`)** with Pause/Resume, pre-ticket `#PENDING` capture, click-through top-center mini-HUD pill, CSV logging, and Today / This Week / All Time summary stats.
  - **Ticket Follow-Up Queue (`Win+Alt+Q`)** — Persistent callback checklist with numeric & alphanumeric Ticket ID auto-extraction (`#123456`, `SUP-1234`, `INC0012345`), 1-click ticket open, and Timer launch.
  - **Year-End Review / Brag Log (`Win+Alt+L`)** — Fast capture for wins, metrics, SOP gaps, and lessons learned with grouped Markdown export.
  - **Downloads Folder Cleanup (`Win+Alt+D`)** — Preview & purge downloaded files (Recycle Bin or Permanent Delete for sensitive files) with an optional End-of-Day reminder.
- **16 Built-In Themes + Native Windows 11 Styling** — Uses native Windows 11 dark controls (`uxtheme` dark buttons, dark ListView headers, dark scrollbars, dark dropdowns), rounded corners, glowing accent borders, and sleek optional translucency across 16 curated themes (**Dark Slate**, **Midnight Obsidian (OLED)**, **Catppuccin Mocha**, **Tokyo Night**, **Dracula**, **One Dark Pro**, **Nord Frost**, **Rosé Pine**, **Everforest Dark**, **Kanagawa Wave**, **Monokai Pro**, **Gruvbox Dark**, **Cyberpunk Neon**, **Synthwave '84**, **Clean Light**, and **Rosé Pine Dawn**), plus custom hex overrides in `config/local.json`.
- **Auto Home / Work Profile Switching + Machine-Local Overrides** — Automatically detects `Home` vs. `Work` from `%COMPUTERNAME%` and deep-merges gitignored `config/local.json` and `config/hotstrings/local.json` so your personal settings survive ZIP updates.

---

## Quick Start

> **Requirements:** Windows 10 or Windows 11 and **[AutoHotkey v2.0+](https://www.autohotkey.com/)** *(not compatible with AutoHotkey v1)*.

1. Install **[AutoHotkey v2.0+](https://www.autohotkey.com/)**.
2. Clone or download this repository as a ZIP and extract it anywhere (e.g., `Documents\ahk-command-suite`).
3. Double-click **`Main.ahk`**.
4. Press **`Ctrl+Alt+Space`** to open the Command Palette!

### Auto-Start with Windows (Optional)
1. Press **`Win+R`**, type `shell:startup`, and press **Enter**.
2. Right-click **`Main.ahk`** → **Create shortcut** (or drag it with **Right-Click** → *Create shortcuts here*) into that Startup folder.
3. The suite will launch silently in the System Tray every time you sign in.

### Configure Your Machines & Ticketing Platform (Recommended)
Run **`Open / Create local.json Override`** inside `Ctrl+Alt+Space` (or create gitignored `config/local.json`):

```json
{
  "profiles": {
    "home": {
      "computers": ["YOUR-HOME-PC-NAME"]
    },
    "work": {
      "computers": ["YOUR-WORK-LAPTOP-NAME"],
      "helpdesk": {
        "name": "ConnectWise",
        "ticketUrl": "https://na.myconnectwise.net/v4_6_release/services/system_io/Service/fv_sr100_request.rails?service_recid={id}",
        "searchUrl": "https://na.myconnectwise.net/v4_6_release/ConnectWise.aspx?q={query}",
        "newTicketUrl": "https://na.myconnectwise.net/v4_6_release/services/system_io/Service/fv_sr100_request.rails",
        "holdNoteTemplate": "Placed ticket on hold for {duration} — awaiting response."
      },
      "downloadsReminderTime": "16:45"
    }
  }
}
```

#### Quick URL Templates for Popular Platforms
Paste any of these into `profiles.work.helpdesk` in `config/local.json` (`{id}` supports both numeric IDs like `123456` and alphanumeric keys like `SUP-1234` or `INC0012345`):

| Platform | `ticketUrl` | `searchUrl` | `newTicketUrl` |
|---|---|---|---|
| **ConnectWise Manage** | `https://na.myconnectwise.net/v4_6_release/services/system_io/Service/fv_sr100_request.rails?service_recid={id}` | `https://na.myconnectwise.net/v4_6_release/ConnectWise.aspx?q={query}` | `https://na.myconnectwise.net/v4_6_release/services/system_io/Service/fv_sr100_request.rails` |
| **Jira Service Mgmt** | `https://yourcompany.atlassian.net/browse/{id}` | `https://yourcompany.atlassian.net/issues/?jql=text~"{query}"` | `https://yourcompany.atlassian.net/secure/CreateIssue!default.jspa` |
| **HaloPSA** | `https://yourcompany.halopsa.com/tickets?id={id}` | `https://yourcompany.halopsa.com/tickets?search={query}` | `https://yourcompany.halopsa.com/tickets?new=true` |
| **Freshdesk** | `https://yourcompany.freshdesk.com/a/tickets/{id}` | `https://yourcompany.freshdesk.com/a/search/tickets?term={query}` | `https://yourcompany.freshdesk.com/a/tickets/new` |
| **Zendesk** | `https://yourcompany.zendesk.com/agent/tickets/{id}` | `https://yourcompany.zendesk.com/agent/search/1?q={query}` | `https://yourcompany.zendesk.com/agent/tickets/new/1` |
| **ServiceNow** | `https://yourcompany.service-now.com/nav_to.do?uri=incident.do?sysparm_query=number={id}` | `https://yourcompany.service-now.com/now/nav/ui/search/0f8b85d0c7922010099a308dc7c2606a/params/search-term/{query}` | `https://yourcompany.service-now.com/nav_to.do?uri=incident.do?sys_id=-1` |

> Tip: If your ticketing app supports slash commands (e.g. `"/hold for {duration}"`), set `"holdNoteTemplate"` starting with `/` and `Ctrl+Shift+Alt+1..4` will type it as a slash macro; otherwise it pastes the clean note template. Not sure what your computer name is? Hover over the AHK tray icon or run `echo %COMPUTERNAME%`. You can also switch profiles anytime via the **Switch →** button in `Ctrl+Alt+Space` or the System Tray menu.

---

## Architecture

```text
ahk-command-suite/
├── Main.ahk                        # Entry point, profile detection, F13–F24 bindings, tray menu, auto-reload
├── config/
│   ├── settings.json               # Profiles, 8 FancyZones presets, FocusGuard, F13–F24 keys, bookmarks
│   ├── local.json                  # (gitignored, optional) Machine-local overrides
│   └── hotstrings/
│       ├── shared.json             # Date, time & business-day hotstrings (;iso, ;+3bd, ;+5bd, ...)
│       ├── work.json               # Sample Support/Helpdesk hotstrings with {{prompt:...}} tokens
│       └── local.json              # (gitignored, optional) Private local hotstrings
├── core/
│   ├── Json.ahk                    # Pure AHK v2 RFC 8259 JSON parser & pretty serializer
│   ├── Theme.ahk                   # 16-preset Theme engine, Win11 native dark controls, DWM chrome & toasts
│   ├── FocusGuard.ahk              # Auto-pause hotstrings/toasts in fullscreen apps, games & Remote Desktop
│   ├── UsageTracker.ahk            # Local-only analytics (Most Used, Unused/Cold, Bangs, Macro keys) & daily unused-tool nudges
│   ├── Diagnostics.ahk             # PII-free OnError Crash Logger, Copy AI Bug Report & Suite Health Check
│   └── CommandPalette.ahk          # Unified Ctrl+Alt+Space launcher, nested folders, %, &, $, = engines
├── modules/
│   ├── FancyZones.ahk              # Shift+Drag snapping, spanning, Swap-to-Center, Focus Expand & presets
│   ├── WorkspaceLauncher.ahk       # Multi-monitor mixed-size workspace layouts & Capture Open Windows
│   ├── HotstringEngine.ahk         # Dynamic :X: loader, ClipboardAll() paste, business-day math & prompts
│   ├── HotstringManager.ahk        # Ctrl+Alt+A GUI to add, edit, delete & sync hotstrings
│   ├── WindowClipboard.ahk         # Pin, center, opacity, overlay, Privacy Mode, paste/case tools & Ctrl+BS fix
│   ├── ClipboardHistory.ahk        # RAM-only searchable clipboard history (Win+Alt+C / $, seeds on reload)
│   ├── ClipboardQueue.ahk          # Sequential multi-copy -> FIFO multi-paste (Win+Shift+C / Win+Shift+V)
│   ├── TextTransformer.ahk         # Win+Alt+T live extractor/cleaner (emails, phones, URLs, sort, JSON, URL)
│   ├── GrammarChecker.ahk          # Win+Shift+G offline Windows Spellcheck + grammar rules & optional LanguageTool
│   ├── ScreenOcr.ahk               # Windows 11 native WinRT OCR drag capture (Win+Alt+X)
│   ├── QrCodePopup.ahk             # 100% offline ISO QR generator popup & PNG export (Win+Alt+J)
│   ├── RecentFiles.ahk             # Recent Downloads, Desktop & Screenshots grabber (Win+Alt+R / &)
│   ├── QuickPreview.ahk            # Resizable, zoomable Quick Preview for Explorer, multi-page PDFs & Palette (Ctrl+Space)
│   ├── SecretGen.ahk               # Cryptographic password, passphrase, PIN & UUID v4 gen (bypasses history)
│   ├── FileHasher.ahk              # Drag-and-drop SHA-256 / MD5 file checksum verifier
│   ├── UrlCleaner.ahk              # Strip UTM, fbclid, gclid, si & Amazon /ref= tracking parameters
│   ├── FolderBookmarks.ahk         # Pinned project/work folder launcher (Explorer, VS Code, Terminal)
│   ├── UnitConverter.ahk           # Inline '=' unit & storage converter (72f to c, 2.5 gb to mb, 5 mi to km)
│   ├── PowerActions.ahk            # Monitors Off, Lock Screen, Sleep, Restart & confirmed Recycle Bin empty
│   ├── QuickNotes.ahk              # Persistent 3-slot sticky note scratchpad (Win+Alt+N)
│   ├── HotkeySheet.ahk             # Live searchable Hotkey Cheat Sheet & conflict finder (Win+Alt+/)
│   ├── ProcessKiller.ahk           # Searchable Process Killer (Win+Alt+K) & hung-app kill (Ctrl+Alt+BS)
│   ├── NetTools.ahk                # Ping, TCP port check, DNS lookup, local adapter info & Flush DNS
│   ├── BackupManager.ahk           # 1-click portable local config ZIP backup & whitelisted restore
│   ├── PaletteConfig.ahk           # Command Palette Config Mode (folders, pins, moves & Module On/Off switches)
│   └── Utilities.ahk               # Home-only Keep-Awake (Caffeine), countdown reminder, phone & ID formatters
└── profiles/
    ├── Home.ahk                    # Photo shoot folder builder, terminal, snipping tool, DNS/IP, Ctrl+Alt+G search
    └── work/
        ├── Work.ahk                # Work orchestrator, helpdesk search, hold macros, Downloads cleanup
        ├── TicketTimer.ahk         # Ticket timer, pause/resume, #PENDING support, mini-HUD & CSV summary
        ├── SupportScratchpad.ahk   # Call scratchpad, live call timer, JSON history & formatted Call Log paste
        ├── FollowUpQueue.ahk       # Persistent callback & follow-up checklist (Win+Alt+Q)
        └── CareerLog.ahk           # Year-End Review / Brag Log with Markdown export (Win+Alt+L)
```

---

## Using the Command Palette

Press **`Ctrl+Alt+Space`** anywhere to open the Command Palette:

- **Category Tabs & Movable Panel:** Click **`★ Starred`**, **`Home`/`Work`**, **`Clip & Text`**, **`Windows`**, **`Files & Net`**, **`Hotstrings`**, or **`All`** (or press **`Ctrl+1`–`Ctrl+7`**) · Drag the header bar to reposition (auto-saved to `config/local.json`, double-click header to re-center) · Click **`Pin`** to keep open between actions · Press **`Ctrl+Space`** or **`F3`** on any file, PDF, folder, command, or hotstring to open resizable/zoomable **Quick Preview** (`Ctrl+Wheel` zoom, `PgUp`/`PgDn` PDF pages)
- **Search Prefixes:** `>` Commands · `/` Hotstrings · `#` Open Windows · `@` Scratchpad History · `%` Documents Search (`%:` folder picker) · `&` Recent Downloads/Desktop/Screenshots · `$` RAM Clipboard History · `=` Math (`482.5+195`), Units (`72f to c`, `2.5 gb to mb`), Timezones (`2pm est`), SLA Dates (`+10bd`), Secrets (`pass 20`, `uuid`)
- **`Enter`** — Enter folder, run command, expand hotstring, open file/bookmark, or focus window
- **`Ctrl+Enter`** — Copy hotstring/calculator result/secret (secret-safe), clean-paste clipboard item, copy file/bookmark path, or pull window into Center Spotlight
- **`Alt+Enter`** — Reveal selected Document/Recent file in Windows Explorer (or copy back clipboard entry)
- **`Tab`** — Cycle filter modes (`ALL` → `CMD` → `HS` → `WIN` → `PAD`)
- **`Backspace`** *(when search box is empty)* — Navigate up one folder level toward root (`← Up`)

---

## How-To Guides

### 1. Adding & Editing Hotstrings (with Interactive Prompts)

1. Press **`Ctrl+Alt+A`** to open the **Hotstring Manager**.
2. Choose **Target File**:
   - `shared.json` — active on both Home & Work profiles.
   - `work.json` — active only on the Work profile.
   - `local.json` — gitignored, stays private on this computer (survives ZIP updates).
3. Leave **Load Existing** on `<New Hotstring>` (or pick an existing trigger to edit/delete it).
4. Enter a **Trigger** (e.g., `checkin` or `;sig`). Check **Immediate (`*`)** if you want it to expand the instant you finish typing without pressing Space/Enter.
5. Type your **Replacement Text** and use the 1-click toolbar buttons above the box to insert dynamic tokens right at your cursor:
   - **`+ Prompt`** — opens a small builder asking for the Field Label & optional Default Value, inserting `{{prompt:Label|Default}}`.
   - **`+ Date`** / **`+ 5 Bus. Days`** — inserts live date or weekend-skipping business-day math.
   - **`+ Clipboard`** — pastes whatever is on your clipboard at expansion time.
   - **`+ Name Prompt`** — inserts `{{prompt:Name}}`.
6. Click **`Save & Activate`** — it saves to JSON and goes live immediately (no reload required).
7. *(Optional)* Click **`GitHub ↑`** to copy the merged JSON and open GitHub's web editor so you can commit changes from a work PC without Git installed.

### 2. Snapping Windows with FancyZones & Window Controls

- **Snap by Mouse:** Hold **`Shift`** while dragging any window — zone overlays appear on whichever monitor your cursor is on. Release the mouse inside a zone to snap.
- **Span Multiple Zones:** Hold **`Ctrl+Shift`** while dragging and sweep across two or more adjacent zones to span across them.
- **Snap by Keyboard:** Press **`Win+Alt+Numpad`** (e.g., `4`/`6` or `7`/`5`/`9`) or **`Win+Alt+Left/Right`** to cycle zones.
- **Swap with Center Spotlight:** Press **`Win+Alt+Enter`** (or `Win+Alt+S`) on any side window to swap it into the center zone.
- **Smart Focus Expand:** Press **`Win+Alt+Up`** to expand the active window to a 70% centered focus view; press again to restore its previous position.
- **Switch Layouts:** Press **`Win+Alt+P`** (or `Win+Alt+[` / `]`) to cycle through the 8 presets, or pick one from the System Tray / Command Palette.
- **Privacy & Overlays:** Press **`Win+Alt+H`** right before screen-sharing to minimize every window except the active one (press again to restore); press **`Ctrl+Alt+O`** to make the active window semi-transparent & click-through for referencing notes over another app.

### 3. Running a Support Call End-to-End (Work Profile)

1. **Before you even have a Ticket #:** Press **`Ctrl+Shift+Space`** to open **Support Scratchpad** and click **`Start Call`** — this starts a live call timer (and auto-formats a copied phone number into the Phone field).
2. **Capture details fast:** Press **`Tab`** to jump smoothly between Company, Contact, Ticket #, Email, Phone, Issue, and Notes. Tick **`Verified`**, **`Admin`**, or **`Priority`** as needed, and press **`Ctrl+T`** inside Notes anytime to drop a `[h:mm tt]` timestamp at your cursor.
3. **Create or link the ticket:** Click **`New Ticket`** to open your PSA/helpdesk's new-ticket page, then paste the new Ticket # into the Scratchpad (if a `#PENDING` Ticket Timer is running, it updates live!).
4. **Wrap up in 3 clicks:**
   - **`Paste as Call Log`** — hides Scratchpad and pastes a cleanly formatted call note straight into your ticket.
   - **`Log Call Time`** — appends the captured call duration straight to `config/ticket_logs.csv`.
   - **`+ Follow-Up`** — drops the contact & Ticket # straight into your Follow-Up Queue if a callback is needed.
5. Click **`New / Clear`** when done — the current entry is archived into searchable JSON history (`@` in Command Palette) before clearing.

### 4. Ticket Timer, Follow-Up Queue & Year-End Review Log (Work Profile)

- **Ticket Timer (`Ctrl+Alt+T`):**
  - Copy a Ticket # and press **`Ctrl+Alt+T`** to start timing with a click-through top-center mini-HUD pill (emerald <15m → amber 15–30m → red >30m).
  - Have a call before a Ticket # exists? Press **`Ctrl+Alt+T`** with anything else on your clipboard to start as **`#PENDING`** — it will prompt you for the Ticket # when you stop.
  - Press **`Ctrl+Alt+Shift+T`** to pause/resume (paused time is excluded from the logged total).
  - Open **`Ticket Timer: Summary (Today / Week)`** in `Ctrl+Alt+Space` or the System Tray to view Today, This Week, and All Time totals + average minutes per ticket.
- **Follow-Up Queue (`Win+Alt+Q`):**
  - Type a reminder with any ticket ID (`#123456 Call Alex @ 2pm` or `SUP-1234 Check logs`) — or click **`Clip #`** to prepend a copied Ticket # — and press **Enter**.
  - **Double-click** any row (or click **`Open Ticket`**) to jump straight to that ticket in your PSA/helpdesk, or click **`Start Timer`** to begin timing it immediately.
- **Year-End Review / Brag Log (`Win+Alt+L`):**
  - Pick a category (`Win / Kudos`, `Stat / Metric`, `SOP / Process Gap`, `Ticket Reopen / Lesson`, `Project / Help`, `Note / Reminder`), optionally click **`Clip #`** or **`Scratchpad #`**, jot down a quick note, and click **`Save Entry`**.
  - Filter/search entries anytime, double-click to reopen the linked ticket, or click **`Copy Review (Markdown)`** / **`Export Review .md File`** to generate a clean category-grouped Markdown report for performance reviews.

### 5. Adding Personal Bookmarks & Machine-Local Overrides

1. Press **`Ctrl+Alt+Space`** and run **`Open / Create local.json Override`**.
2. Add any personal overrides — they deep-merge over `config/settings.json` and are gitignored so ZIP updates never wipe them:

```json
{
  "theme": { "preset": "tokyo_night" },
  "bookmarks": {
    "shared": [
      { "name": "My Docs", "url": "https://docs.example.com/" }
    ]
  }
}
```

3. Save the file — the suite auto-reloads and your links appear under the **Bookmarks** folder in `Ctrl+Alt+Space` (`Enter` opens in browser, `Ctrl+Enter` copies the URL).

---

## Key Shortcuts

### Core Suite (Home & Work)

| Shortcut                                | Action                                                                                         |
| --------------------------------------- | ---------------------------------------------------------------------------------------------- |
| `Ctrl+Alt+Space`                        | Unified Command Palette (`>`, `/`, `#`, `@`, `%` docs, `&` recent, `$` clip, `=` math/units/TZ/SLA/secrets) |
| `Win+Alt+W`                             | Fuzzy Window Switcher (`Enter` focus, `Ctrl+Enter` pull to Center Spotlight)                   |
| `Win+Alt+R`                             | Recent Files Grabber (`&` in Palette across Downloads, Desktop & Screenshots)                  |
| `Win+Alt+C`                             | Searchable RAM-Only Clipboard History (`$` in Palette; seeds on reload)                        |
| `Win+Shift+C` / `Win+Shift+V`           | Toggle Clipboard Queue (multi-copy) / Paste Next queued item in FIFO order                     |
| `Win+Alt+T`                             | Smart Text Transformer (extract emails/phones/URLs/tickets, dedupe/sort, clean URL, JSON)     |
| `Win+Shift+G`                           | Grammar & Spell Checker (offline Windows Spellcheck + grammar rules, optional LanguageTool)    |
| `Win+Alt+X`                             | Windows 11 Screen OCR Text Grabber (drag box over any text/image to copy)                      |
| `Win+Alt+J`                             | Offline QR Code Popup (generate scannable QR from selection/clipboard + Save PNG)              |
| `Win+Alt+N`                             | Quick Notes (3-slot persistent sticky scratchpad, `Ctrl+T` timestamp, Pin toggle)              |
| `Win+Alt+G`                             | Toggle Focus Mode (DND — pauses hotstrings & toasts; auto-pauses in fullscreen/RDP)            |
| `Win+Alt+K` / `Ctrl+Alt+BackSpace`      | Quick Process Killer / Force-kill hung foreground app (with OS safety denylist)                |
| `Win+Alt+/` (`?`)                       | Live Hotkey Cheat Sheet & Conflict Finder (commands + `F13`–`F24` macro keys)                 |
| `Ctrl+Alt+A`                            | Hotstring Manager (Add, Edit, Delete, Token Toolbar, `GitHub ↑` Browser Sync)                  |
| `Ctrl+Alt+R`                            | Reload suite (also auto-reloads on `.ahk` / `.json` edits with JSON syntax guard)              |
| `Ctrl+Alt+E`                            | Open suite folder in VS Code                                                                   |
| `Shift+Drag` / `Ctrl+Shift+Drag`        | Snap window to FancyZone / Span across multiple FancyZones                                     |
| `Win+Alt+Numpad` / `Win+Alt+Left/Right` | Snap window to zone / Cycle zones                                                              |
| `Win+Alt+Enter` / `Win+Alt+S`           | Swap active side window with Center Spotlight                                                  |
| `Win+Alt+Up`                            | Smart Focus Expand (toggle 70% centered focus view & restore)                                  |
| `Win+Alt+P` / `Win+Alt+[/]`             | Switch FancyZones layout preset                                                                |
| `Win+Space` / `Alt+T`                   | Toggle Always-on-Top                                                                           |
| `Win+C`                                 | Center & resize active window on current monitor                                               |
| `Win+Alt+Scroll`                        | Adjust hovered window opacity                                                                  |
| `Ctrl+Alt+O` (`Ctrl+Alt+T` on Home)     | Toggle Click-Through Overlay                                                                   |
| `Win+Alt+H`                             | Screen-Share Privacy Mode (minimize all windows except active; press again to restore)         |
| `Ctrl+Shift+V`                          | Paste as Plain Text                                                                            |
| `Win+Alt+V`                             | Clean Single-Line Paste (strips newlines, tabs, extra spaces)                                  |
| `Win+Alt+U`                             | Cycle selected text case (`lower` → `UPPER` → `Title`)                                         |
| `Win+Alt+F`                             | Format phone number as `(555) 123-4567`                                                        |
| `Win+Alt+M`                             | Mask sensitive number / ID as `****1234`                                                       |
| `Ctrl+Backspace` *(Win32 Edit boxes)*   | Delete previous word cleanly instead of inserting `▯` (`0x7F`)                                 |
| `Middle-Click Titlebar`                 | Close hovered window                                                                           |
| `Taskbar Scroll` / `Middle-Click`       | System volume up/down & mute                                                                   |
| `Mouse Side-Back + Scroll`              | System volume up/down anywhere                                                                 |

### Home Profile

| Shortcut / Command | Action |
|---|---|
| `Ctrl+Alt+G` | Open highlighted URL or search highlighted text on Google |
| *Command Palette / Tray* | Keep-Awake (Caffeine) — strictly **Home-only** for corporate screen-lock compliance |
| *Command Palette / Tray* | Photo Shoot Folder Builder *(sample personal utility — swap out or remove in `profiles/Home.ahk`)* |
| *Command Palette* | Flush DNS Cache, Copy Public IP, Copy Local IP, Windows Terminal, Snipping Tool |

### Work / Support Profile

| Shortcut | Action |
|---|---|
| `Ctrl+Shift+Space` | Support Scratchpad (Live Call Timer, `Ctrl+T` timestamps, JSON history, Paste as Call Log, `+ Follow-Up`) |
| `Win+Alt+E` | Smart Auto-Fill into Support Scratchpad (parse email signature / ticket header from selection or clipboard) |
| `Ctrl+Alt+T` | Start/Stop Ticket Timer + top-center click-through HUD pill (supports `#PENDING` before Ticket # exists) |
| `Ctrl+Alt+Shift+T` | Pause / Resume active Ticket Timer (excludes paused time) |
| `Win+Alt+Q` | Ticket Follow-Up Queue (persistent callback checklist + 1-click ticket launch & Timer) |
| `Win+Alt+L` | Year-End Review / Brag Log (wins, metrics, SOP gaps, ticket reopens + grouped Markdown export) |
| `Ctrl+Shift+F` | Open selected Ticket # directly or search Helpdesk |
| `Win+Alt+D` | Clean Downloads Folder (preview + Recycle Bin or Permanent Delete for sensitive files; optional EOD reminder) |
| `Ctrl+Shift+Alt+1..4` | Helpdesk Hold Macros (24h / 48h / 72h / 4h) |
| `CapsLock` *(hold / tap)* | Hold >300ms to save screen coordinates; tap to click saved point & return cursor |

---

## Dynamic Hotstring Tokens

Use these inside any hotstring in `config/hotstrings/*.json` or insert them with one click in **`Ctrl+Alt+A`**:

| Token | Output |
|---|---|
| `{{date:MM/dd/yyyy}}` | Today's date in any AHK `FormatTime` format |
| `{{date+7d:yyyy-MM-dd}}` | Calendar days offset (`+7d`, `-14d`, etc.) |
| `{{date+5bd:MM/dd/yyyy}}` | Business days offset (automatically skips weekends) |
| `{{clipboard}}` | Inserts current clipboard contents |
| `{{prompt:Field Name}}` | Opens a themed fill-in modal before pasting |
| `{{prompt:Field Name\|Default}}` | Same modal, pre-filled with a default value (can even nest `{{clipboard}}` or `{{date+3bd:MM/dd/yyyy}}`) |

> Platform-native merge tokens (like `{{ticket.requester.first_name}}` or `[contactfirstname]`) are preserved untouched, so you can mix them freely with dynamic tokens if your PSA/helpdesk supports them.

### Included Starter Hotstrings
- **Shared (always active, expand immediately):** `;iso` (`YYYY-MM-DD`), `;today` (`MM/dd/yyyy`), `;time`, `;ts`, `;+1w`, `;+2w`, `;+3bd`, `;+5bd`
- **Work Profile samples (expand on Space/Enter):** `hello`, `signoff`, `incomecall`, `emailnote`, `escalate`, `holddate`, `needinfo`, `followup`, `scheduledcall`, `eta5bd`, `resolved` — try typing `escalate` + `Space` to see the interactive `{{prompt:...}}` modal in action!

---

## Syncing Across Computers (Recommended: Private Repo)

The easiest and safest way to customize this suite and keep it synced between your Home and Work PCs is to **copy it into your own private GitHub repository**:
- **Never put company URLs, computer names, or internal work snippets in a public repo** — a private repo lets you safely version-control your personal hotstrings, bookmarks, and layouts while keeping everything private.
- **Home / Personal PC:** Pull and push changes normally with Git.
- **Locked-Down Work Machine (Zero Git Required):**
  1. Store machine-specific overrides in gitignored **`config/local.json`** and local-only snippets in **`config/hotstrings/local.json`**.
  2. To pull updates, download a fresh ZIP from your private repo and extract over the folder — your local configs, hotstrings, scratchpad history, follow-up queue, career log, and CSV logs are never overwritten.
  3. To send new work hotstrings back to your private repo without installing Git, point `suite.repoUrl` in `config/settings.json` to your private repo, open **`Ctrl+Alt+A`** → click **`GitHub ↑`**: it merges local changes, copies clean JSON to your clipboard, and opens the GitHub web editor (`Ctrl+A` → `Ctrl+V` → **Commit changes**).

---

## Customizing the Color Theme & Window Style

Switch presets or window styling anytime via **`Ctrl+Alt+Space`** (`Theme: ...` / `Style: ...`) or **System Tray → Color Theme** (automatically saved to gitignored `config/local.json`):

- **Dark Themes:** `dark_slate` *(Default)*, `midnight_obsidian` *(OLED)*, `catppuccin_mocha`, `tokyo_night`, `dracula`, `one_dark_pro`, `nord`, `rose_pine`, `everforest_dark`, `kanagawa_wave`, `monokai_pro`, `gruvbox_dark`, `cyberpunk_neon`, `synthwave_84`
- **Light Themes:** `light_clean`, `rose_pine_dawn` *(automatically switches native controls & titlebars to light mode)*
- **Window Style Options:** Corners (`rounded`, `subtle`, `sharp`), glowing accent border (`accentBorder`: `true`/`false`), window opacity (`200`–`255`, default `248`), and native Windows 11 dark controls (`nativeDarkControls`: `true`/`false`).

Want your own custom palette? Override any hex color in `config/local.json` (leading `#` optional):

```json
{
  "theme": {
    "preset": "midnight_obsidian",
    "corners": "rounded",
    "accentBorder": true,
    "opacity": 248,
    "custom": {
      "accent": "#8B5CF6",
      "accentLight": "#A78BFA"
    }
  }
}
```

Supported keys: `bgDark`, `bgSurface`, `bgHover`, `accent`, `accentLight`, `text`, `textSoft`, `textMuted`, `success`, `warning`, `danger`, and `isDark` (`true`/`false`).

---

## Programmable Macro Keys (`F13`–`F24`)

Optional: if you use a programmable keyboard (QMK/VIA), macro pad, Stream Deck, or multi-button mouse, map buttons to `F13`–`F24` and assign any suite action in `config/settings.json` under `"macroKeys"` (see `DispatchMacroAction()` in `Main.ahk` for all available action names, or use `send:<keys>` / `run:<cmd>`). Profile keys override `"shared"` keys automatically. Every feature also has standard keyboard shortcuts out of the box.

---

## Privacy, Security & FAQ

- **100% Plain-Text & Zero Telemetry:** No compiled binaries, no background analytics, and no third-party dependencies. The only outbound network request in the entire suite is **`Copy Public IP`** (`https://api.ipify.org`), which only runs when you explicitly trigger it.
- **Hotkeys not working in Admin windows?** Windows UIPI prevents standard-privilege scripts from sending keys into elevated windows (like Task Manager or an Admin PowerShell). That is normal Windows security behavior; run `Main.ahk` as Administrator only if you specifically need hotkeys inside elevated apps.
- **How do I pause, switch profiles, or exit?** Right-click the green **`H`** icon in the System Tray to switch profiles, change themes/FancyZones presets, reload (`Ctrl+Alt+R`), or exit.
- **Why is Keep-Awake (Caffeine) only in the Home profile?** It is intentionally excluded from the Work profile so it never conflicts with corporate screen-lock or endpoint security policies.

---

## Editing by Hand (Quick Code Map)

Every file is plain, sectioned AutoHotkey v2 with comments explaining what each block does (AHK hotkey modifiers: `^` = Ctrl, `!` = Alt, `+` = Shift, `#` = Win):

| Want to change… | Where to look |
|---|---|
| Profiles, Helpdesk URLs, FancyZones, Themes, Macro Keys | `config/settings.json` or gitignored `config/local.json` |
| Hotstrings & interactive `{{prompt:...}}` templates | Press `Ctrl+Alt+A` or edit `config/hotstrings/*.json` |
| Global window/clipboard hotkeys or `Ctrl+Backspace` fix | `modules/WindowClipboard.ahk` (`Init()`) |
| FancyZones snap/expand/swap shortcuts | `modules/FancyZones.ahk` (`_BindHotkeys()`) |
| Home or Work shortcuts & features | `profiles/Home.ahk` or `profiles/work/*.ahk` (`_BindHotkeys()`) |
| Add a new Command Palette action | Call `CommandPalette.RegisterCommand(name, fn, category, shortcut, desc)` from any module |

> Saving any `.ahk` or `config/*.json` file automatically reloads the suite (with a JSON syntax guard so a typo won't crash it).

---

## Note on AI-Assisted Development & Easy Customization

This suite was designed, iterated on, and tested around real daily workflows, with the AutoHotkey v2 code written with the assistance of AI. Everything here is open-source and plain-text `.ahk`/`.json` — feel free to read, audit, fork, and adapt any module to fit your own setup.

> **New to AutoHotkey or don't know where to start?** Drop the whole repo into an AI coding agent like **Google Antigravity (AGY)**, **Claude Code**, **Cursor**, or **VS Code Copilot** and tell it what you want to change (your monitor layout, ticketing platform, hotstrings, or new workflow tools). Because the suite is modular and JSON-driven, an AI assistant can tailor it to your exact setup in minutes.

---

## Project Status & Updates

This project is shared **as-is** as a personal productivity setup turned public template. I may push occasional updates when I add something new for my own workflow, but realistically I probably won't actively maintain it or take feature requests — treat it as a clean starting point, fork it, and make it your own!

---

## Disclaimer & Workplace Policy

This project is shared simply because I thought others might find it useful. It is provided **"as-is"** under the MIT License with no warranty, and **I am not liable for any modifications, downstream uses, data loss, or issues resulting from running or adapting this code.**

> **Using on a work computer?** Check your company's IT, security, and acceptable-use policies first — depending on your organization's rules, third-party automation scripts like AutoHotkey may or may not be permitted on corporate devices. You are solely responsible for ensuring compliance with your workplace policies.

---

## License

Released under the [MIT License](LICENSE).

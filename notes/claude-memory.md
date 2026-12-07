---
name: sao-utils-ram-widget
description: User's custom SAO Utils 2 RAM monitor widget (com.ramscan.widget.monitor) — where it lives, how to install/update it, and the NERvService leak it was built around
metadata:
  type: project
---

On 2026-12-05 we built a detailed RAM monitor widget for SAO Utils 2 (Steam app 877280). The user is happy with v0.2.0: tabs Resumo/Processos/Histórico/Hardware with scrolling, resizable, data from the built-in WMI Data extension.

- Source copy: `SAO Utils 2\Dev\com.ramscan.widget.monitor`; installed copy: `SAO Utils 2\Packages\com.ramscan.widget.monitor`; installer file `Monitor de RAM.nvg` on the user's Desktop (zip with package.json at root).
- Loose folders in `Packages` are NOT loaded. A third-party package must be installed via Preferences → Extensions → Install NVG Package, with Dev Options → "Unknown Sources" enabled. After that, editing the installed files + restarting SAO Utils is enough to update.
- New widgets show under Widget Gallery → **Basic Widgets** (not Preset Widgets).
- WMI data source config needs `update.source: "ROOT\\CIMV2"` explicitly (empty = no data).
- The QML engine mishandles regex lookaheads (thousands separator produced "3..838"); avoid them.

**Why:** the user has frequent RAM problems. Root cause found: on the Steam account they use (no paid SAO Utils: Beta), NERvService.exe retries SteamAPI_Init for app 786520 every 5 s, leaking ~9.5 MB per failed attempt (~6–7 GB/hour). Restarting SAO Utils frees it.

**How to apply:** when changing the widget, edit the installed copy, sync to Dev, rebuild the .nvg, and ask the user to restart SAO Utils (closing it from here was blocked). Publishing to the Workshop would need the account that owns the Beta.

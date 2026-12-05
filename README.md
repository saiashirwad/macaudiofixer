# MacAudioFixer

A native macOS menu-bar audio priority manager written in **MoonBit** (using `UiNative`, `objc2`, and tiny CoreAudio/AppKit C/ObjC stubs).

Bluetooth headphones hijack your mic when they connect, dropping audio output into low-bitrate phone mode. MacAudioFixer keeps your highest-ranked connected input and output selected automatically—and lets you manage priorities directly from a fast anchored menu-bar popover.

## Features

- **Anchored Priority Popover:** Click the menu bar icon to inspect both live devices (`Input` and `Output`) and edit priorities in place without the menu closing after every click.
- **Direct Reordering:** Drag and drop rows to any slot, nudge up/down by one (`↑` / `↓` or `⌥↑` / `⌥↓`), or promote any device straight to `#1` (`⤒` or `⌘↑`).
- **Quarantined Blocked Tray:** Block unwanted devices (like AirPods Mic or monitor audio) out of the priority ladder into a collapsed `Blocked (N)` tray—never auto-selected, cleanly reversible.
- **Temporary Hold (Session Override):** Click any connected non-`#1` device (or switch quietly in macOS Control Center) to hold it until it disconnects or you click `Auto` / `Make #1`, without mutating your saved priority order.
- **Hijack Settle Guard:** Hardware connect/disconnect events and Bluetooth HFP switch attempts within the settle window snap back immediately; blocked devices are always rejected.
- **Day-2 Hygiene:** Hover/click `×` on offline ghost devices to forget them, with inline `Undo` (`⌘Z`), plus in-app `Launch at Login`, Option-click pause, and right-click quick menu.

## Build & Run

Requires [MoonBit](https://www.moonbitlang.com/) and macOS 14+ (Apple Silicon).

```sh
moon run - fetch-vendor < dev.mbtx   # fresh clone
moon run dev.mbtx check              # fmt, static checks (native+js), unit tests, C ASan/UBSan
moon run dev.mbtx install            # build, sign, install to /Applications, and launch
moon run dev.mbtx smoke              # CoreAudio bridge check, integration smoke, UI smoke
moon run dev.mbtx shots              # render offscreen Retina screenshots into .build/shots/
moon run dev.mbtx package 0.1.0      # build dist/MacAudioFixer-0.1.0-arm64.dmg
```

- Config: `~/.config/macaudiofixer/config.toml`
- LaunchAgent: `~/Library/LaunchAgents/app.macaudiofixer.plist`

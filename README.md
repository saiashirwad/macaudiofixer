# MacAudioFixer

A native macOS menu-bar audio priority manager written in **MoonBit** (using `UiNative`, `objc2`, and tiny CoreAudio/AppKit C/ObjC stubs).

Bluetooth headphones hijack your mic when they connect, dropping audio output into low-bitrate phone mode. MacAudioFixer keeps your highest-ranked connected input and output selected automatically—and lets you manage priorities directly from a fast anchored menu-bar popover.

## Quick controls

Click the menu bar icon to see the active microphone and output. Drag their sliders to adjust volume. Expand a device name to pick another connected device temporarily. **Back to auto** clears the hold. Disconnecting the held device also clears it.

Open **Device priorities** to drag devices into order. The first connected device in each list wins. Use **−** to block a device, **+** to restore it, and **⌘Z** to undo a recent edit. Hover over an offline device and press Delete to forget it.

Bluetooth and Bluetooth LE microphones move to the blocked list automatically. A lock marks connected headset inputs as **Output only**. The headphones remain available for playback. While automatic routing is running, only a temporary selection made in Quick Controls or the priority list overrides microphone order. Output changes from Control Center can still create a temporary hold.

MacAudioFixer reacts to changes in the macOS default route. It cannot prevent a momentary switch by macOS, override an app's explicit microphone choice or supply a replacement when every eligible microphone is offline or blocked. Option-click pauses automatic routing. Right-click for launch at login and other controls.

## Build & Run

Requires [MoonBit](https://www.moonbitlang.com/) and macOS 14+ (Apple Silicon).

```sh
moon run - fetch-vendor < dev.mbtx   # fresh clone
moon run dev.mbtx check              # fmt, static checks (native+js), unit tests
moon run dev.mbtx install            # build, sign, install to /Applications, and launch
moon run dev.mbtx smoke              # CoreAudio bridge check, integration smoke, UI smoke
moon run dev.mbtx shots              # render offscreen Retina screenshots into .build/shots/
moon run dev.mbtx package 0.1.0      # build dist/MacAudioFixer-0.1.0-arm64.dmg
```

- Config: `~/.config/macaudiofixer/config.toml`
- LaunchAgent: `~/Library/LaunchAgents/app.macaudiofixer.plist`

<table border="0">
  <tr>
    <td>
      <!-- VERSION -->v6.12.05
      <!-- DATE -->08-Dec-2026<br>
      macOS<br>
      <a href="https://landenlabs.com">Home</a>
    </td>
    <td>
      <a href="https://landenlabs.com">
        <img src="screens/landenlabs.webp" width="300" alt="LanDen Labs">
      </a>
    </td>
  </tr>
</table>

# MacWidgetTimer

![Platform](https://img.shields.io/badge/platform-macOS%2013%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![License](https://img.shields.io/badge/license-Apache-green)

A lightweight **timer, stopwatch and alarm desktop widget** for macOS. It sits on the desktop above the wallpaper and below your app windows. Each widget holds any mix of countdown timers, stopwatches and alarms, and each timer has its own color, sound, flash and notification settings. You can run several independent widgets, each with its own position per display, size and collapsed state.

**By [LanDen Labs](https://github.com/landenlabs) (2026)**

---

## Screenshots

**Widget on the desktop — countdown with progress bar, stopwatch, armed alarm**

![Widget](screens/widget-running.png)

**A countdown going off — red overtime, flashing border, ringing bell**

![Alert](screens/widget-alert.png)

**Collapsed — the title shows the most urgent timer**

![Collapsed](screens/widget-collapsed.png)

**Settings — widget appearance and position**

![Widget settings](screens/settings-widget.png)

**Settings — countdown timer**

![Countdown settings](screens/settings-countdown.png)

**Settings — alarm**

![Alarm settings](screens/settings-alarm.png)

**Settings — stopwatch**

![Stopwatch settings](screens/settings-stopwatch.png)

**About**

![About](screens/about.png)

---

## Features

- **Three timer types** in one widget:
  - **Countdown** — counts down from a set duration, then alerts. Optional auto-repeat (interval timer). After zero it shows the overtime (`+00:12`).
  - **Stopwatch** — counts up; start / pause / resume / reset; optional tenths of a second.
  - **Alarm** — rings at a time of day: once, every day, weekdays, weekends or chosen days. Snooze, and an "in 17h 08m" countdown to the next alarm.
- **Per-timer alerts** — macOS system sound or any sound file, optionally looping; flash the widget border; macOS notification; alert length from 5 s up to "until stopped".
- **Clickable widget** — click a row to start/pause/resume, turn an alarm on or off, or stop an alert. Right-click for timer actions, snooze, new timers and settings.
- **Collapse / expand** — click the title bar. When collapsed, the title shows the most urgent timer.
- **Drag to move** — drag the title bar, or use **Move / Resize…** from the menu bar or right-click menu.
- **Resize** — hover the widget and drag the bottom-right grip (or the right/bottom edge in Move / Resize mode) to scale it from 50% to 250%.
- **Timers survive a relaunch** — running timers and armed alarms are saved, so quitting, rebooting or sleeping doesn't lose them. Alerts missed by more than a minute (for example while the Mac was asleep) are not rung late.
- **Multiple widgets** — add as many independent timer groups as you like.
- **Appearance** — background color and opacity (down to fully transparent, with an optional text shadow), title bar, type icons and countdown progress bar can each be turned on or off.
- **Layer** — on the desktop (behind windows), or floating above all windows.
- **Multi-monitor aware** — a separate position is remembered for each display arrangement, and a screen-map picker in Settings lets you place the widget on any display.
- **Launch at Login**, menu bar icon turns into a red bell while anything is ringing, **Stop All Alerts** from the menu bar.
- Opening the app again (Finder, Spotlight, `open`) while it is running opens Settings.

---

## Requirements

- macOS 13 Ventura or later
- Xcode 15+ / Swift 5.9+ (to build from source)

---

## Installation

### Homebrew

```bash
brew install --cask landenlabs/tap/mac-widget-timer
```

Upgrade with `brew upgrade --cask mac-widget-timer`. If Homebrew says the tap isn't trusted, run `brew trust --tap landenlabs/tap` first.

### Download

Download `MacWidgetTimer-v<version>.dmg` from the [Releases](https://github.com/landenlabs/mac-widget-timer/releases) page, open it and drag `MacWidgetTimer.app` to Applications. The app is not notarized. On first launch, if macOS blocks it, open **System Settings > Privacy & Security** and click **Open Anyway**.

To build the same universal `.dmg` and `.zip` locally (output goes to `dist/`, nothing is installed):

```bash
Packaging/make_dist.sh
```

### Build from source

```bash
git clone https://github.com/landenlabs/mac-widget-timer.git
cd mac-widget-timer
./build_app.sh
```

This builds a release binary, packages it as `MacWidgetTimer.app`, installs it to `/Applications` and launches it. Set `INSTALL_DIR` to install somewhere else (`INSTALL_DIR=~/Applications ./build_app.sh`).

A real `.app` bundle is required for **Launch at Login** and **notifications**. macOS can relaunch only bundled apps at login, and `UNUserNotificationCenter` doesn't work in a bare executable. `swift run` works for development, but those two features are disabled there.

---

## Usage

The app runs as a **menu bar accessory**, with no Dock icon. After launch, look for the timer icon in the menu bar.

### On the widget

| Action | Result |
|--------|--------|
| **Click a timer row** | Countdown / stopwatch: start → pause → resume. Finished countdown: reset. Alarm: turn on / off. Ringing: stop the alert |
| **↺ button** (paused rows) | Reset the timer |
| **Click the title** | Collapse / expand |
| **Drag the title** | Move the widget |
| **Hover** | Shows ⚙ Settings, ⓘ About and the bottom-right resize grip |
| **Drag the resize grip** | Scale the whole widget (fonts and spacing) |
| **Right-click a row** | Start / Pause / Reset, Stop Alert, Snooze, Edit, Remove, plus the widget menu |
| **Right-click the widget** | New Timer ▸, Collapse, Move / Resize…, Settings…, About…, Remove Widget, Quit |

### Row icons

| Icon | Meaning (what a click does) |
|------|-----------------------------|
| ▶ | Start / resume |
| ⏸ | Pause |
| ↺ | Reset a finished countdown |
| 🔔 / 🔕 | Alarm on / off |
| 🔕 (red) | Ringing — click to stop |

### Status bar menu

| Item | Action |
|------|--------|
| **Stop All Alerts ⌘.** | Shown while anything is ringing |
| **‹Widget name› ▸** | Move / Resize…, Collapse / Expand, Settings…, Remove Widget |
| **Add Widget** | Creates a new widget and opens its settings |
| **Settings… ⌘,** / **About…** | Opens the Settings window |
| **Launch at Login** | Toggles automatic startup (installed app only) |
| **Quit ⌘Q** | Quits the app |

**Move / Resize mode** raises the widget above all windows with a dashed outline. Drag anywhere to move it, or drag the right edge, bottom edge or bottom-right corner to scale it. Choose **Done Moving** to put it back.

---

## Settings

Changes apply live and are saved automatically.

### Sidebar

The sidebar has **About**, then one section per widget containing a **Widget** row and one row per timer. Drag timer rows to reorder them.

| Bottom bar button | Action |
|-------------------|--------|
| **+** | Add a Countdown, Stopwatch or Alarm to the selected widget |
| **−** | Remove the selected timer, or the selected widget (if more than one exists) |
| **+ Widget** | Add a new independent widget |

### Widget panel

| Field | Description |
|-------|-------------|
| Name | Shown in the title bar, menu bar menu and sidebar |
| Layer | Desktop (behind windows) or Floating (above windows) |
| Collapsed | Show only the title bar |
| Background / Opacity | Panel fill color and transparency (0% = text only) |
| Size | Scale 50–250% (also set by dragging the resize grip) |
| Show | Title bar, timer type icons, countdown progress bar, text shadow |
| Position | Screen map and X / Y (left edge, top edge; origin = bottom-left of the main display) |
| Launch at login | Start automatically when you log in |

### Timer panel

| Field | Applies to | Description |
|-------|-----------|-------------|
| Name, Type, Color | all | Type can be switched at any time (resets the timer) |
| Status | all | Live value plus Start / Pause / Reset / Turn On buttons |
| Duration, Presets | countdown | Hours / minutes / seconds, or one-click presets 1m … 1h |
| Repeat | countdown | Restart automatically at zero |
| Format | countdown, stopwatch | `05:00` (auto), `00:05:00`, or `5m 00s` |
| Tenths | countdown, stopwatch | Show tenths of a second (redraws 10× a second) |
| Time, Repeat, Days | alarm | Time of day; Once / Every day / Weekdays / Weekends / Custom days |
| Snooze | alarm | Snooze length in minutes (right-click a ringing alarm → Snooze) |
| 24-hour time, Show time remaining | alarm | Display options |
| Sound, File…, Test | countdown, alarm | System sound, any audio file, or None |
| Repeat sound | countdown, alarm | Loop the sound for the whole alert |
| Alert length | countdown, alarm | 5 s … 5 min, or until stopped |
| Flash, Notification | countdown, alarm | Flash the widget border; post a macOS notification |

---

## Building from Source

```bash
swift build                 # debug build
swift test                  # unit tests for the timer engine (TimerCore)
swift run                   # run without a bundle (no login item / notifications)
./build_app.sh              # release .app, installed to /Applications and launched
swift Packaging/make_icon.swift   # regenerate Packaging/AppIcon.icns
```

Pushing a `v*` tag runs `.github/workflows/release.yml`, which builds a universal (arm64 + x86_64) app, ad-hoc signs it, and attaches a zip to a GitHub release.

---

## Project Structure

```
mac-widget-timer/
├── Package.swift
├── Sources/
│   ├── TimerCore/                  # Pure Swift, no AppKit — unit tested
│   │   ├── TimerEntry.swift        # Timer model: countdown / stopwatch / alarm state machine, scheduling
│   │   └── TimerFormat.swift       # Display text: durations, clock times, "in 3h 12m"
│   └── MacWidgetTimer/
│       ├── main.swift
│       ├── AppDelegate.swift       # Menu bar item, Settings window, one window manager per widget
│       ├── AppState.swift          # Widgets + persistence (settings.json, debounced saves)
│       ├── WidgetConfig.swift      # Per-widget settings, layer, per-display position key
│       ├── TimerEngine.swift       # 4 Hz tick, alerts: SoundPlayer, Notifier
│       ├── DesktopWindowManager.swift  # Desktop panel, drag / scale, Move / Resize mode, hover
│       ├── DragOverlayView.swift   # Cursors for Move / Resize mode
│       ├── TimerWidgetView.swift   # The widget (SwiftUI)
│       ├── SettingsView.swift      # Settings: sidebar, widget, timer editor, About, screen map
│       ├── LoginItem.swift         # SMAppService login item
│       ├── Version.swift
│       └── Resources/landen_labs_about.gif
├── Tests/TimerCoreTests/           # XCTest: timer state machine, alarms, snooze, formatting
├── Packaging/                      # Info.plist template, AppIcon.icns, make_icon.swift
├── screens/                        # README screenshots
├── build_app.sh / run.sh           # Build + install .app bundle
└── .github/workflows/release.yml   # Tagged release build
```

---

## Settings File

Settings are saved to `~/Library/Application Support/MacWidgetTimer/settings.json` (Settings → About → **Show in Finder**). The file holds every widget's appearance and position and every timer's configuration, plus its run state (start time, banked time, next alarm), so timers keep going across relaunches. Unknown or missing keys fall back to defaults. If the file can't be read, it is copied to `settings.unreadable.json` before defaults are written.

---

## Privacy

No network access, accounts, analytics or tracking. The only file written is the settings file above.

---

## License

Apache © [LanDen Labs](https://github.com/landenlabs) 2026

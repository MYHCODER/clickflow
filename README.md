# ClickFlow

[![Source checks](https://github.com/MYHCODER/clickflow/actions/workflows/checks.yml/badge.svg?branch=main)](https://github.com/MYHCODER/clickflow/actions/workflows/checks.yml) · [Releases](https://github.com/MYHCODER/clickflow/releases) · [MIT License](LICENSE)

<img src="Assets/ClickFlow.png" alt="" width="88" align="right">

A macOS auto-clicker with configurable global shortcuts, a menu bar control, and an emergency stop.

## Install

1. Download the source ZIP from GitHub or clone this repository on macOS 13 Ventura or newer.
2. Double-click **install.command**. If macOS blocks the script because it is downloaded, right-click it and choose **Open**, or run `bash install.command` from Terminal in the extracted directory.
3. If prompted to install Apple's Command Line Tools, run `xcode-select --install`, then rerun `install.command`. The tools include the Swift compiler. No paid developer account or extra packages are needed.
4. The installer builds and installs **~/Applications/ClickFlow.app** and launches it.
5. Click **Request Access**. Approve ClickFlow in **System Settings → Privacy & Security → Accessibility**; quit and reopen the app if macOS does not apply permission immediately.

The source ZIP builds locally and requires the Apple Swift toolchain. The automated check compiles the source for macOS 13 or later. Accessibility permission and simulated input require interactive verification.

## Controls

- **Toggle clicking:** `Control + Option + C` (default)
- **Emergency stop:** `Control + Option + X` (default)
- **Change either hotkey:** press its **Record** button, then press the desired key combination. Use `Esc` to cancel. Modifiers are required for ordinary keys, but F1–F20 may be used by themselves.
- **Click interval:** choose a numerical value and milliseconds, seconds, minutes, or hours. The minimum effective interval is 10 ms.
- **Mouse button:** left, right, or middle. Choose single or double clicks.
- **Position:** follow your cursor or specify fixed X/Y coordinates. **Pick a Point** captures the cursor location after a three-second countdown.
- **Repeat:** continuously until stopped, or a fixed number of click **actions**. One double-click counts as one action.
- **Start delay:** optional seconds before clicking begins.
- **Timing jitter:** random ±0–50% timing variation per action.
- **Advanced timing:** adjust mouse button press duration and separation between the two parts of a double-click.
- **Float window:** keep the main window above normal windows.
- **Menu bar:** start/stop, open the app, or quit from the menu bar icon.

All settings persist locally between launches. No network requests or analytics are included.

## Permission or shortcut problems

- **No clicks:** confirm Accessibility permission is enabled for `~/Applications/ClickFlow.app`. If you installed a new version, turn the toggle off and on again, then relaunch ClickFlow.
- **Global shortcut does nothing:** another program or macOS may have reserved it. Record a different key combination. Function keys may need the `Fn` key depending on Mac keyboard settings.
- **Fixed point lands in the wrong place:** use **Pick a Point** rather than manually entering coordinates, especially with multiple monitors.
- **Permission item is stale:** remove the old ClickFlow entry in Accessibility, relaunch, and request permission again.
- **The script won't open:** `cd` to the extracted directory in Terminal and run `bash install.command`.

## Source and privacy

`Sources/ClickFlow.swift` holds the SwiftUI interface, preferences, Carbon hotkey registration, and Core Graphics mouse injection. `Info.plist` defines the standalone app bundle. `install.command` compiles using Apple's Swift compiler and locally signs the generated app. Runtime dependencies are macOS frameworks, including SwiftUI, AppKit, Application Services, and Carbon. Settings stay on the Mac. The app does not record keystrokes or contact servers. The hotkey recorder only listens to key-down events while you actively click **Record**, and stops once a shortcut is set or you cancel.

Use responsibly; some games and other applications prohibit automated input.

## Version 1.0.1 fix

Fixed a Swift compiler error in the Carbon hotkey callback: `GetEventParameter` expects an `Int` for its buffer size. The installer now builds a new app before replacing any existing installation, so a failed compile does not overwrite the previously installed app. Existing preferences are not removed.

## Checks

GitHub Actions compiles the app without installing it. To verify the app interactively, grant Accessibility permission and check start, stop, and the emergency shortcut in a window where automated clicks are safe.

## Contributing and license

See the [contribution guide](CONTRIBUTING.md) for development and the [security policy](SECURITY.md) for private reporting.

Created by [MYHCODER](https://github.com/MYHCODER). Source and bundled assets are available under the [MIT License](LICENSE).

<img src="icon.png" width="96" alt="Dashboard Widget icon">

# Dashboard Widget

A small Mac widget that lists my local dashboards and opens them with one click. If a dashboard isn't running, the widget
starts it first.

## Using it
- **Show or hide the list:** open the app (for example from a desktop shortcut). Open it again to hide the list.
- **Open a dashboard:** click its name. A green dot means it is running.
- **Stop a dashboard:** click the stop icon beside it.
- **Move it:** drag it from anywhere.
- **More options:** right-click it, or use its menu bar icon, to keep it on top, open it at login or quit.

## Installing
Needs macOS 14 or later, Apple's Command Line Tools (`xcode-select --install`) and the control panel (a separate project).
```bash
./build.sh                                      # builds into /Applications and opens it
PANEL_DIR=~/path/to/control-panel ./build.sh    # if the panel is not in ~/Claude storage/control-panel
ln -s "/Applications/Dashboard Widget.app" ~/Desktop/"Dashboard Widget"    # optional desktop shortcut
```

## How it works
- The list comes from the control panel's `projects.json`: every tool with `"kind": "service"`, a `port` and a `url`.
  New dashboards appear by themselves.
- Starting and stopping go through the control panel's local server (`127.0.0.1:8765`), which the widget starts if needed.
- It only talks to this Mac. Dashboards open in a Chrome window, or the default browser if Chrome isn't installed.

## Files
`Widget.swift` (the app) · `build.sh` (build and install) · `make_icon.swift` (draws `AppIcon.icns`)

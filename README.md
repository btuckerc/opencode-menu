# OpenCode Monitor

A macOS menu bar app to monitor and control the OpenCode server.

## Features

- ○ / ✕ status indicator in menu bar (open circle = running, x = stopped)
- One-click open Web UI
- Start/Stop/Restart server controls
- View logs and edit config from menu
- Auto-starts on login
- Polls server status every 5 seconds

## Installation

```bash
./install.sh
```

This will:
- Build the Swift menu bar app
- Install it to /Applications
- Set up the Launch Agent to run `opencode serve` on login
- Add the menu bar app to Login Items

## Configuration

Edit `~/.config/opencode/server.json`:

```json
{
  "port": 4096,
  "hostname": "127.0.0.1",
  "workingDirectory": "~/Documents",
  "autoStart": true
}
```

## Usage

After installation:
1. The menu bar app starts automatically on login
2. Click ○ or ✕ in the menu bar to see status and controls
3. Select "Open Web UI" to open the OpenCode web interface
4. "View Logs" opens the server log file
5. "Edit Config" opens the config in TextEdit

## Build Only

```bash
./build.sh
```

This creates `build/OpenCode Monitor.app` without installing system-wide.

## Uninstall

```bash
./uninstall.sh
```

Removes the app, Launch Agent, and login item. Preserves config and logs.

## File Structure

```
OpenCodeMonitor/
├── OpenCodeMonitor/
│   ├── main.swift          # Swift source
│   └── Info.plist          # App metadata
├── com.opencode.server.plist   # Launch Agent template
├── install.sh              # Full installer
├── uninstall.sh            # Uninstaller
├── build.sh                # Build only
└── README.md               # This file
```

## Requirements

- macOS 13+ (Ventura or later)
- opencode installed and in PATH
- Xcode Command Line Tools (for Swift compilation)

## Troubleshooting

**App won't build:**
Make sure you have Xcode Command Line Tools: `xcode-select --install`

**Server won't start:**
Check logs: `cat ~/Library/Logs/opencode/server.log`

**Port already in use:**
Change the port in `~/.config/opencode/server.json` and restart

**Menu bar app not showing:**
Look for ○ or ✕ in the menu bar. If you have many menu bar icons, it might be hidden.

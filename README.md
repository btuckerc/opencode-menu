# OpenCode Monitor

A lightweight macOS menu bar app that keeps your [OpenCode](https://opencode.ai) server running and out of the way.

**What it does:**

- Shows server status in the menu bar (circle = running, X = stopped)
- Start, stop, or restart the server with one click
- Opens the web UI
- Auto-starts the server on login (optional)
- Auto-stops the server after a period of inactivity (saves resources)
- Checks for OpenCode updates and upgrades in place (supports mise, Homebrew, and curl installs)
- Logs everything to a single file you can open from the menu

Requires macOS 13+ and Xcode Command Line Tools (`xcode-select --install`).

## Can I run OpenCode only when I need it?

Yes. In **Edit Config**, set `autoStart` to `false` and relaunch OpenCode
Monitor. Start the server from the menu when you need it. Keep
`idleTimeoutMinutes` at `20` to stop it after 20 minutes without activity,
or set it to `0` for manual shutdown. These [settings](#config) control
the server separately from the menu bar app starting at login.

## Install

```bash
./install.sh
```

This builds the app, copies it to `/Applications`, sets up a Launch Agent, and adds it to Login Items.

## Build only

```bash
./build.sh
```

Output: `build/OpenCode Monitor.app`

## Uninstall

```bash
./uninstall.sh
```

Removes the app, Launch Agent, and login item. Your config and logs are kept.

## Config

Stored at `~/.config/opencode/server.json` (created on first install):

```json
{
  "port": 4096,
  "hostname": "127.0.0.1",
  "workingDirectory": "~/Documents",
  "autoStart": true,
  "idleTimeoutMinutes": 20
}
```

| Key | Default | Description |
|-----|---------|-------------|
| `port` | `4096` | Port the server listens on |
| `hostname` | `127.0.0.1` | Hostname to bind to |
| `workingDirectory` | `~/Documents` | Working directory for the server process |
| `autoStart` | `true` | Start the server automatically when the app launches |
| `idleTimeoutMinutes` | `20` | Stop the server after this many minutes of inactivity. Set to `0` to disable |

You can edit this file from the menu bar (Edit Config) or directly. Changes take effect on next app launch.

## Idle auto-stop

When `idleTimeoutMinutes` is set, the app watches the server's event stream for real activity (messages, session updates, etc.). If nothing happens for the configured duration, the server is stopped automatically.

The menu bar shows how long the server has been idle, like `idle 5m / 20m`.

## Logs

Logs are written to `~/Library/Logs/opencode/monitor.log`. You can open this file from the menu bar (View Logs).

The log covers server start/stop events, idle watcher status, update checks, and errors. It rotates at 512 KB.

## Troubleshooting

- **Build fails** -- make sure you have Xcode CLI tools: `xcode-select --install`
- **Build fails with "redefinition of module SwiftBridging"** -- your CLI tools have a known conflict. Fix it with: `sudo rm -rf /Library/Developer/CommandLineTools && xcode-select --install`
- **Server won't start** -- check `~/Library/Logs/opencode/monitor.log` for errors
- **Port conflict** -- change the port in `server.json` and restart the app

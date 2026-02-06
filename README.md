# OpenCode Monitor

A small macOS menu bar app that monitors and controls the [OpenCode](https://opencode.ai) server. Shows a status indicator (circle when running, X when stopped) and gives you quick access to start/stop the server, open the web UI, view logs, and edit config.

Requires macOS 13+ and Xcode Command Line Tools (`xcode-select --install`).

## Install

```bash
./install.sh
```

This builds the app, copies it to `/Applications`, sets up a Launch Agent for `opencode serve`, and adds it to Login Items.

## Build only

If you just want the `.app` bundle without installing:

```bash
./build.sh
```

Output goes to `build/OpenCode Monitor.app`.

## Uninstall

```bash
./uninstall.sh
```

Removes the app, Launch Agent, and login item. Config and logs are left in place.

## Config

The app reads from `~/.config/opencode/server.json` (created on first install if missing):

```json
{
  "port": 4096,
  "hostname": "127.0.0.1",
  "workingDirectory": "~/Documents",
  "autoStart": true
}
```

## Troubleshooting

- **Build fails** -- make sure you have Xcode CLI tools: `xcode-select --install`
- **Server won't start** -- check `~/Library/Logs/opencode/server.log`
- **Port conflict** -- change the port in `server.json` and restart

#!/bin/bash

set -e

echo "OpenCode Monitor Uninstaller"
echo "============================"
echo ""

RED='\033[0;31m'
GREEN='\033[0;32m'
NC='\033[0m'

# Stop and unload Launch Agent
echo "Stopping Launch Agent..."
launchctl unload "$HOME/Library/LaunchAgents/com.opencode.server.plist" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/com.opencode.server.plist"
echo -e "${GREEN}✓${NC} Launch Agent removed"

# Remove app
echo "Removing app..."
rm -rf "/Applications/OpenCode Monitor.app"
echo -e "${GREEN}✓${NC} App removed from Applications"

# Remove from login items
echo "Removing from Login Items..."
osascript -e 'tell application "System Events" to delete login item "OpenCode Monitor"' 2>/dev/null || true
echo -e "${GREEN}✓${NC} Removed from Login Items"

echo ""
echo -e "${GREEN}Uninstallation Complete!${NC}"
echo ""
echo "Note: Config and logs were not removed:"
echo "  • ~/.config/opencode/server.json"
echo "  • ~/Library/Logs/opencode/"
echo ""
echo "Remove these manually if desired."

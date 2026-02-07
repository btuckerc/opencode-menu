#!/bin/bash

set -e

echo "OpenCode Monitor Installer"
echo "=========================="
echo ""

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Get script directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$SCRIPT_DIR"

# Check if opencode is installed
if ! command -v opencode &>/dev/null; then
	echo -e "${RED}Error: opencode is not installed or not in PATH${NC}"
	echo "Please install opencode first: https://opencode.ai"
	exit 1
fi

echo -e "${GREEN}✓${NC} opencode found"

# Create directories
echo "Creating directories..."
mkdir -p "$HOME/Library/Logs/opencode"
mkdir -p "$HOME/Library/LaunchAgents"
mkdir -p "$HOME/.config/opencode"

# Check if config exists, if not create it
if [ ! -f "$HOME/.config/opencode/server.json" ]; then
	echo "Creating server config..."
	cat >"$HOME/.config/opencode/server.json" <<'EOF'
{
  "port": 4096,
  "hostname": "127.0.0.1",
  "workingDirectory": "~/Documents",
  "autoStart": true,
  "idleTimeoutMinutes": 20
}
EOF
	echo -e "${GREEN}✓${NC} Config created at ~/.config/opencode/server.json"
else
	echo -e "${YELLOW}!${NC} Config already exists at ~/.config/opencode/server.json"
fi

# Detect opencode path
OPENCODE_PATH=$(which opencode)
echo -e "${GREEN}✓${NC} opencode found at: $OPENCODE_PATH"

# Copy and configure Launch Agent
echo "Installing Launch Agent..."
PLIST_SOURCE="$PROJECT_DIR/com.opencode.server.plist"
PLIST_DEST="$HOME/Library/LaunchAgents/com.opencode.server.plist"

if [ -f "$PLIST_SOURCE" ]; then
	# Replace USER_HOME placeholder with actual home directory and opencode path
	sed -e "s|USER_HOME|$HOME|g" \
		-e "s|OPENCODE_PATH|$OPENCODE_PATH|g" \
		"$PLIST_SOURCE" >"$PLIST_DEST"
	echo -e "${GREEN}✓${NC} Launch Agent installed"
else
	echo -e "${RED}Error: Launch Agent plist not found at $PLIST_SOURCE${NC}"
	exit 1
fi

# Build the Swift app
echo ""
echo "Building OpenCode Monitor app..."
cd "$PROJECT_DIR"

# --- Toolchain checks ---

# Prefer xcrun swiftc (resolves through xcode-select, avoids toolchain conflicts)
if xcrun --find swiftc &>/dev/null; then
	SWIFTC="xcrun swiftc"
elif command -v swiftc &>/dev/null; then
	SWIFTC="swiftc"
else
	echo -e "${RED}Error: Swift compiler not found${NC}"
	echo "Install Xcode Command Line Tools: xcode-select --install"
	exit 1
fi

SWIFT_VERSION=$($SWIFTC --version 2>&1 | head -1)
echo -e "${GREEN}✓${NC} $SWIFT_VERSION"

# Check for the known SwiftBridging module conflict (duplicate modulemap definitions)
SWIFT_INCLUDE="/Library/Developer/CommandLineTools/usr/include/swift"
if [ -f "$SWIFT_INCLUDE/module.modulemap" ] && [ -f "$SWIFT_INCLUDE/bridging.modulemap" ]; then
	if grep -q 'module SwiftBridging' "$SWIFT_INCLUDE/module.modulemap" 2>/dev/null &&
		grep -q 'module SwiftBridging' "$SWIFT_INCLUDE/bridging.modulemap" 2>/dev/null; then
		echo -e "${RED}Error: Conflicting Swift module definitions detected${NC}"
		echo ""
		echo "  The file $SWIFT_INCLUDE/module.modulemap"
		echo "  conflicts with bridging.modulemap (both define 'SwiftBridging')."
		echo ""
		echo "  Fix by reinstalling Xcode Command Line Tools:"
		echo "    sudo rm -rf /Library/Developer/CommandLineTools"
		echo "    xcode-select --install"
		echo ""
		echo "  Or if you have Xcode.app installed, switch to it:"
		echo "    sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
		exit 1
	fi
fi

# Check macOS SDK is available
if ! xcrun --show-sdk-path &>/dev/null 2>&1; then
	echo -e "${RED}Error: macOS SDK not found${NC}"
	echo "Install Xcode Command Line Tools: xcode-select --install"
	exit 1
fi

# --- Build ---

# Create build directory
mkdir -p build

# Build Swift app
BUILD_LOG="build/build.log"

if $SWIFTC -O -o build/OpenCodeMonitor \
	OpenCodeMonitor/main.swift \
	-framework Cocoa \
	-framework ServiceManagement 2>"$BUILD_LOG"; then
	echo -e "${GREEN}✓${NC} Build successful"
	rm -f "$BUILD_LOG"
else
	echo -e "${RED}Error: Build failed${NC}"
	echo ""
	grep -E '^.*error:' "$BUILD_LOG" | head -5
	echo ""
	echo "Full build log: $BUILD_LOG"
	exit 1
fi

# Create app bundle structure
echo "Creating app bundle..."
APP_BUNDLE="$PROJECT_DIR/build/OpenCode Monitor.app"
rm -rf "$APP_BUNDLE"

mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

# Copy executable
cp build/OpenCodeMonitor "$APP_BUNDLE/Contents/MacOS/"

# Copy Info.plist
cp OpenCodeMonitor/Info.plist "$APP_BUNDLE/Contents/"

# Make executable
chmod +x "$APP_BUNDLE/Contents/MacOS/OpenCodeMonitor"

echo -e "${GREEN}✓${NC} App bundle created"

# Move to Applications
echo "Installing to Applications folder..."
rm -rf "/Applications/OpenCode Monitor.app"
cp -R "$APP_BUNDLE" "/Applications/"
echo -e "${GREEN}✓${NC} Installed to /Applications/OpenCode Monitor.app"

# Load Launch Agent
echo ""
echo "Loading Launch Agent..."
launchctl unload "$PLIST_DEST" 2>/dev/null || true
launchctl load "$PLIST_DEST"

if [ $? -eq 0 ]; then
	echo -e "${GREEN}✓${NC} Launch Agent loaded"
else
	echo -e "${YELLOW}!${NC} Failed to load Launch Agent (you may need to log out and back in)"
fi

# Add to login items
echo ""
echo "Adding to Login Items..."
osascript -e 'tell application "System Events" to make login item at end with properties {path:"/Applications/OpenCode Monitor.app", hidden:false}' 2>/dev/null || true
echo -e "${GREEN}✓${NC} Added to Login Items"

echo ""
echo "=========================="
echo -e "${GREEN}Installation Complete!${NC}"
echo ""
echo "OpenCode Monitor is now:"
echo "  • Installed in /Applications"
echo "  • Added to Login Items (will start on next login)"
echo "  • Monitoring port 4096 (or from ~/.config/opencode/server.json)"
echo ""
echo "Launch Agent Status:"
launchctl list | grep com.opencode.server || echo "  (not running - will start on next login)"
echo ""
echo "You can start the menu bar app now:"
echo "  open '/Applications/OpenCode Monitor.app'"
echo ""
echo "To uninstall, run: ./uninstall.sh"
